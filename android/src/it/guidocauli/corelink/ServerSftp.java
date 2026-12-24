// ServerSftp — Core:Link — Guido Cauli <guido.cauli@gmail.com>
//
// Un server SFTP versione 3 (draft-ietf-secsh-filexfer-02) su un canale già
// aperto e già cifrato: qui niente SSH, i byte passano sul Bluetooth. Dall'altra
// parte c'è sshfs -o passive. Niente classi di Android: si prova anche sul PC.
//
// Licenza GPL-3.0
package it.guidocauli.corelink;

import java.io.BufferedOutputStream;
import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.EOFException;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.io.RandomAccessFile;
import java.nio.charset.StandardCharsets;
import java.nio.file.DirectoryNotEmptyException;
import java.nio.file.FileAlreadyExistsException;
import java.nio.file.Files;
import java.nio.file.NoSuchFileException;
import java.nio.file.StandardCopyOption;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

public final class ServerSftp {
    /** Quello che il server fa sapere all'app. */
    public interface Ascolto {
        /** Un file è stato scritto, creato, spostato o cancellato. */
        void cambiato(File f);

        /** Byte passati, nei due sensi. */
        void traffico(long letti, long scritti);
    }

    private static final int INIT = 1, VERSION = 2, OPEN = 3, CLOSE = 4, READ = 5, WRITE = 6, LSTAT = 7, FSTAT = 8,
            SETSTAT = 9, FSETSTAT = 10, OPENDIR = 11, READDIR = 12, REMOVE = 13, MKDIR = 14, RMDIR = 15, REALPATH = 16,
            STAT = 17, RENAME = 18, READLINK = 19, SYMLINK = 20, STATUS = 101, HANDLE = 102, DATA = 103, NAME = 104,
            ATTRS = 105, EXTENDED = 200, EXTENDED_REPLY = 201;
    private static final int OK = 0, EOF = 1, NO_SUCH_FILE = 2, PERMISSION_DENIED = 3, FAILURE = 4, BAD_MESSAGE = 5,
            OP_UNSUPPORTED = 8;
    private static final int F_READ = 1, F_WRITE = 2, F_APPEND = 4, F_CREAT = 8, F_TRUNC = 16, F_EXCL = 32;
    private static final int A_SIZE = 1, A_UIDGID = 2, A_PERM = 4, A_TIME = 8, A_EXT = 0x80000000;
    /** Il pacchetto più lungo accettato (OpenSSH: 256 KiB) e la lettura più lunga. */
    private static final int MASSIMO = 256 * 1024 + 1024, LETTURA = 128 * 1024, MANIGLIE = 256;

    private final DataInputStream in;
    private final DataOutputStream out;
    private final Radici radici;
    private final boolean solaLettura;
    private final Ascolto ascolto;
    private final Map<Integer, Maniglia> maniglie = new HashMap<>();
    private int prossima = 1;

    private static final class Maniglia {
        File file;
        RandomAccessFile raf;
        boolean scrive, accoda, modificato;
        long data = -1; // data di modifica da mettere alla chiusura
        List<File> voci; // cartella
        List<String> nomi;
        int letta;
    }

    public ServerSftp(InputStream in, OutputStream out, Radici radici, boolean solaLettura, Ascolto ascolto) {
        this.in = new DataInputStream(in);
        this.out = new DataOutputStream(new BufferedOutputStream(out, 32 * 1024));
        this.radici = radici;
        this.solaLettura = solaLettura;
        this.ascolto = ascolto;
    }

    /** Serve finché il canale resta aperto. */
    public void servi() throws IOException {
        try {
            byte[] p = pacchetto();
            if (p == null) return;
            Lettore l = new Lettore(p);
            if (l.uno() != INIT) throw new IOException("SFTP: manca INIT");
            Scrittore v = new Scrittore(VERSION);
            v.intero(3);
            v.testo("posix-rename@openssh.com");
            v.testo("1");
            v.testo("statvfs@openssh.com");
            v.testo("2");
            v.testo("fsync@openssh.com");
            v.testo("1");
            manda(v);
            while ((p = pacchetto()) != null) {
                rispondi(new Lettore(p));
            }
        } finally {
            for (Maniglia m : maniglie.values()) chiudi(m);
            maniglie.clear();
        }
    }

    // un pacchetto, o null se il canale si è chiuso
    private byte[] pacchetto() throws IOException {
        int n;
        // si risponde a tutto quello che è in attesa prima di aspettare altro
        try {
            if (in.available() == 0) out.flush();
            n = in.readInt();
        } catch (EOFException e) {
            return null;
        }
        if (n < 1 || n > MASSIMO) throw new IOException("SFTP: pacchetto di " + n + " byte");
        byte[] b = new byte[n];
        in.readFully(b);
        ascolto.traffico(n + 4, 0);
        return b;
    }

    private void manda(Scrittore s) throws IOException {
        byte[] b = s.byteArray();
        out.writeInt(b.length);
        out.write(b);
        ascolto.traffico(0, b.length + 4);
    }

    /** Un errore da riferire con il suo codice SFTP. */
    private static final class Rifiuto extends IOException {
        private static final long serialVersionUID = 1;
        final int codice;

        Rifiuto(int codice, String motivo) {
            super(motivo);
            this.codice = codice;
        }
    }

    private void rispondi(Lettore l) throws IOException {
        int tipo = l.uno();
        int id;
        try {
            id = l.intero();
        } catch (IOException e) {
            throw new IOException("SFTP: pacchetto senza numero");
        }
        Scrittore r;
        try {
            r = esegui(tipo, id, l);
        } catch (Rifiuto e) {
            r = stato(id, e.codice, e.getMessage());
        } catch (NoSuchFileException | java.io.FileNotFoundException e) {
            r = stato(id, NO_SUCH_FILE, "No such file");
        } catch (java.nio.file.AccessDeniedException | SecurityException e) {
            r = stato(id, PERMISSION_DENIED, "Permission denied");
        } catch (IOException | RuntimeException e) {
            r = stato(id, FAILURE, String.valueOf(e.getMessage()));
        }
        manda(r);
    }

    private static Scrittore stato(int id, int codice, String motivo) {
        Scrittore s = new Scrittore(STATUS);
        s.intero(id);
        s.intero(codice);
        s.testo(motivo == null ? "" : motivo);
        s.testo("en");
        return s;
    }

    private Scrittore esegui(int tipo, int id, Lettore l) throws IOException {
        switch (tipo) {
            case OPEN: {
                String p = l.testo();
                int f = l.intero();
                return apri(id, p, f);
            }
            case CLOSE: {
                Maniglia m = maniglie.remove(numero(l));
                if (m == null) throw new Rifiuto(FAILURE, "bad handle");
                chiudi(m);
                return stato(id, OK, "");
            }
            case READ: {
                Maniglia m = file(l);
                long da = l.lungo();
                int n = l.intero();
                if (da < 0 || n < 0) throw new Rifiuto(BAD_MESSAGE, "bad range");
                byte[] b = new byte[Math.min(n, LETTURA)];
                m.raf.seek(da);
                int letti = 0;
                while (letti < b.length) {
                    int k = m.raf.read(b, letti, b.length - letti);
                    if (k < 0) break;
                    letti += k;
                }
                if (letti == 0 && n > 0) return stato(id, EOF, "End of file");
                Scrittore s = new Scrittore(DATA);
                s.intero(id);
                s.byteArray(b, letti);
                return s;
            }
            case WRITE: {
                Maniglia m = file(l);
                long da = l.lungo();
                byte[] b = l.dati();
                if (!m.scrive) throw new Rifiuto(PERMISSION_DENIED, "read only handle");
                if (da < 0) throw new Rifiuto(BAD_MESSAGE, "bad offset");
                m.raf.seek(m.accoda ? m.raf.length() : da);
                m.raf.write(b);
                m.modificato = true;
                m.data = -1;
                return stato(id, OK, "");
            }
            case LSTAT:
            case STAT: {
                Radici.Voce v = trova(l.testo());
                Scrittore s = new Scrittore(ATTRS);
                s.intero(id);
                attributi(s, v.file);
                return s;
            }
            case FSTAT: {
                Maniglia m = maniglia(l);
                Scrittore s = new Scrittore(ATTRS);
                s.intero(id);
                attributi(s, m.file);
                return s;
            }
            case SETSTAT: {
                Radici.Voce v = trova(l.testo());
                cambiaAttributi(modificabile(v), null, l);
                return stato(id, OK, "");
            }
            case FSETSTAT: {
                Maniglia m = maniglia(l);
                if (m.raf == null) throw new Rifiuto(FAILURE, "not a file");
                if (solaLettura) throw new Rifiuto(PERMISSION_DENIED, "read only");
                cambiaAttributi(m.file, m, l);
                return stato(id, OK, "");
            }
            case OPENDIR: {
                Radici.Voce v = trova(l.testo());
                Maniglia m = new Maniglia();
                m.voci = new ArrayList<>();
                m.nomi = new ArrayList<>();
                if (v.file == null) {
                    for (Map.Entry<String, File> e : radici.voci().entrySet()) {
                        m.nomi.add(e.getKey());
                        m.voci.add(e.getValue());
                    }
                } else {
                    if (!v.file.isDirectory()) throw new Rifiuto(FAILURE, "not a directory");
                    File[] f = v.file.listFiles();
                    // Android nega Android/data e Android/obb
                    if (f == null) throw new Rifiuto(PERMISSION_DENIED, "Permission denied");
                    for (File x : f) {
                        // un collegamento che porta fuori non si potrebbe aprire
                        if (Files.isSymbolicLink(x.toPath()) && !dentro(x)) continue;
                        m.nomi.add(x.getName());
                        m.voci.add(x);
                    }
                }
                return nuova(id, m);
            }
            case READDIR: {
                Maniglia m = maniglia(l);
                if (m.voci == null) throw new Rifiuto(FAILURE, "not a directory");
                if (m.letta >= m.voci.size()) return stato(id, EOF, "");
                Scrittore s = new Scrittore(NAME);
                s.intero(id);
                int fine = Math.min(m.voci.size(), m.letta + 100);
                s.intero(fine - m.letta);
                for (; m.letta < fine; m.letta++) {
                    String n = m.nomi.get(m.letta);
                    s.testo(n);
                    s.testo(n); // la riga di "ls -l": nessuno la legge
                    attributi(s, m.voci.get(m.letta));
                }
                return s;
            }
            case REMOVE: {
                File f = modificabile(trova(l.testo()));
                if (f.isDirectory()) throw new Rifiuto(FAILURE, "is a directory");
                Files.delete(f.toPath());
                ascolto.cambiato(f);
                return stato(id, OK, "");
            }
            case MKDIR: {
                File f = nuovo(l.testo());
                try {
                    Files.createDirectory(f.toPath());
                } catch (FileAlreadyExistsException e) {
                    throw new Rifiuto(FAILURE, "File exists");
                }
                return stato(id, OK, "");
            }
            case RMDIR: {
                File f = modificabile(trova(l.testo()));
                if (!f.isDirectory()) throw new Rifiuto(FAILURE, "not a directory");
                try {
                    Files.delete(f.toPath());
                } catch (DirectoryNotEmptyException e) {
                    throw new Rifiuto(FAILURE, "Directory not empty");
                }
                return stato(id, OK, "");
            }
            case REALPATH: {
                String p = Radici.normale(l.testo());
                Scrittore s = new Scrittore(NAME);
                s.intero(id);
                s.intero(1);
                s.testo(p);
                s.testo(p);
                s.intero(0); // senza attributi
                return s;
            }
            case RENAME:
                return sposta(id, l.testo(), l.testo(), false);
            case EXTENDED:
                return estesa(id, l.testo(), l);
            case READLINK:
            case SYMLINK:
            default:
                return stato(id, OP_UNSUPPORTED, "Operation unsupported");
        }
    }

    private Scrittore estesa(int id, String quale, Lettore l) throws IOException {
        switch (quale) {
            case "posix-rename@openssh.com":
                return sposta(id, l.testo(), l.testo(), true);
            case "fsync@openssh.com": {
                Maniglia m = file(l);
                m.raf.getFD().sync();
                return stato(id, OK, "");
            }
            case "statvfs@openssh.com": {
                Radici.Voce v = trova(l.testo());
                File f = v.file == null ? radici.prima() : v.file;
                long b = 4096;
                Scrittore s = new Scrittore(EXTENDED_REPLY);
                s.intero(id);
                s.lungo(b);
                s.lungo(b);
                s.lungo(f == null ? 0 : f.getTotalSpace() / b);
                s.lungo(f == null ? 0 : f.getFreeSpace() / b);
                s.lungo(f == null ? 0 : f.getUsableSpace() / b);
                s.lungo(0);
                s.lungo(0);
                s.lungo(0);
                s.lungo(0);
                s.lungo(solaLettura ? 1 : 0);
                s.lungo(255);
                return s;
            }
            default:
                return stato(id, OP_UNSUPPORTED, "Operation unsupported");
        }
    }

    private Scrittore apri(int id, String p, int f) throws IOException {
        boolean scrive = (f & (F_WRITE | F_APPEND)) != 0;
        if ((scrive || (f & (F_CREAT | F_TRUNC)) != 0) && solaLettura) throw new Rifiuto(PERMISSION_DENIED, "read only");
        if (maniglie.size() >= MANIGLIE) throw new Rifiuto(FAILURE, "too many open files");
        Radici.Voce v = radici.risolvi(p);
        if (v.file == null) throw new Rifiuto(FAILURE, "is a directory");
        boolean cera = v.file.exists();
        if (cera && v.file.isDirectory()) throw new Rifiuto(FAILURE, "is a directory");
        if (!cera && (f & F_CREAT) == 0) throw new Rifiuto(NO_SUCH_FILE, "No such file");
        if (cera && (f & F_CREAT) != 0 && (f & F_EXCL) != 0) throw new Rifiuto(FAILURE, "File exists");
        if (!cera) {
            File su = v.file.getParentFile();
            if (su == null || !su.isDirectory()) throw new Rifiuto(NO_SUCH_FILE, "No such file");
        } else if (!(scrive ? v.file.canWrite() : v.file.canRead())) {
            throw new Rifiuto(PERMISSION_DENIED, "Permission denied");
        }
        Maniglia m = new Maniglia();
        m.file = v.file;
        m.scrive = scrive;
        m.accoda = (f & F_APPEND) != 0;
        // un file da creare senza scriverci: si crea e si apre in lettura
        try {
            m.raf = new RandomAccessFile(v.file, scrive || !cera ? "rw" : "r");
        } catch (java.io.FileNotFoundException e) {
            // il nome non va bene per la scheda (FAT: ? : * …) o manca il permesso
            throw new Rifiuto(PERMISSION_DENIED, "Permission denied");
        }
        if (scrive && (f & F_TRUNC) != 0) m.raf.setLength(0);
        m.modificato = !cera || (f & F_TRUNC) != 0;
        return nuova(id, m);
    }

    private Scrittore nuova(int id, Maniglia m) throws IOException {
        if (maniglie.size() >= MANIGLIE) throw new Rifiuto(FAILURE, "too many open files");
        int n = prossima++;
        maniglie.put(n, m);
        Scrittore s = new Scrittore(HANDLE);
        s.intero(id);
        s.byteArray(new byte[] {(byte) (n >> 24), (byte) (n >> 16), (byte) (n >> 8), (byte) n}, 4);
        return s;
    }

    private Scrittore sposta(int id, String da, String a, boolean sostituisci) throws IOException {
        File x = modificabile(trova(da)), y = nuovo(a);
        if (!sostituisci && y.exists() && !stesso(x, y)) throw new Rifiuto(FAILURE, "File exists");
        boolean cartella = x.isDirectory();
        try {
            // solo maiuscole diverse: sulla memoria di Android è lo stesso file
            if (stesso(x, y)) {
                if (!x.renameTo(y)) throw new Rifiuto(FAILURE, "rename failed");
            } else if (sostituisci) {
                Files.move(x.toPath(), y.toPath(), StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
            } else {
                Files.move(x.toPath(), y.toPath(), StandardCopyOption.ATOMIC_MOVE);
            }
        } catch (java.nio.file.AtomicMoveNotSupportedException e) {
            // fra memoria interna e scheda: chi chiama copia e cancella
            throw new Rifiuto(FAILURE, "different storage");
        }
        // le maniglie aperte seguono il file (date e scansione alla chiusura)
        for (Maniglia m : maniglie.values()) if (x.equals(m.file)) m.file = y;
        if (!cartella) ascolto.cambiato(x);
        ascolto.cambiato(y);
        return stato(id, OK, "");
    }

    private static boolean stesso(File a, File b) {
        try {
            return a.exists() && b.exists() && Files.isSameFile(a.toPath(), b.toPath());
        } catch (IOException e) {
            return false;
        }
    }

    // dimensione e data; proprietario e permessi sulla memoria condivisa non esistono
    private void cambiaAttributi(File f, Maniglia m, Lettore l) throws IOException {
        int k = l.intero();
        if ((k & A_SIZE) != 0) {
            long n = l.lungo();
            if (n < 0) throw new Rifiuto(BAD_MESSAGE, "bad size");
            if (m != null) {
                if (!m.scrive) throw new Rifiuto(PERMISSION_DENIED, "read only handle");
                m.raf.setLength(n);
                m.modificato = true;
            } else {
                if (f.isDirectory()) throw new Rifiuto(FAILURE, "is a directory");
                try (RandomAccessFile r = new RandomAccessFile(f, "rw")) {
                    r.setLength(n);
                }
                ascolto.cambiato(f);
            }
        }
        if ((k & A_UIDGID) != 0) l.lungo();
        if ((k & A_PERM) != 0) l.intero();
        if ((k & A_TIME) != 0) {
            l.intero(); // accesso
            long t = (l.intero() & 0xFFFFFFFFL) * 1000;
            f.setLastModified(t);
            for (Maniglia x : maniglie.values()) if (f.equals(x.file) && x.scrive) x.data = t;
        }
    }

    private void attributi(Scrittore s, File f) {
        boolean cartella = f == null || f.isDirectory();
        boolean scrivibile = !solaLettura && f != null && f.canWrite();
        s.intero(A_SIZE | A_PERM | A_TIME);
        s.lungo(cartella ? 4096 : f.length());
        s.intero(cartella ? (scrivibile ? 040755 : 040555) : (scrivibile ? 0100644 : 0100444));
        int t = f == null ? 0 : (int) Math.max(0, f.lastModified() / 1000);
        s.intero(t);
        s.intero(t);
    }

    private boolean dentro(File x) {
        try {
            String c = x.getCanonicalPath();
            for (File r : radici.voci().values()) if (c.startsWith(r.getCanonicalPath() + "/")) return true;
        } catch (IOException e) {
            // collegamento rotto o ciclico
        }
        return false;
    }

    private Radici.Voce trova(String p) throws IOException {
        Radici.Voce v = radici.risolvi(p);
        if (v.file != null && !v.file.exists()) throw new Rifiuto(NO_SUCH_FILE, "No such file");
        return v;
    }

    // un file che c'è e si può cambiare: non una memoria intera
    private File modificabile(Radici.Voce v) throws IOException {
        if (solaLettura) throw new Rifiuto(PERMISSION_DENIED, "read only");
        if (v.file == null || v.radice) throw new Rifiuto(PERMISSION_DENIED, "Permission denied");
        return v.file;
    }

    // un percorso dove si può creare qualcosa
    private File nuovo(String p) throws IOException {
        File f = modificabile(radici.risolvi(p));
        File su = f.getParentFile();
        if (su == null || !su.isDirectory()) throw new Rifiuto(NO_SUCH_FILE, "No such file");
        return f;
    }

    private void chiudi(Maniglia m) {
        if (m.raf == null) return;
        try {
            m.raf.close();
        } catch (IOException e) {
            // i dati già scritti restano
        }
        // la chiusura può aver cambiato la data messa prima
        if (m.data >= 0) m.file.setLastModified(m.data);
        if (m.modificato) ascolto.cambiato(m.file);
        m.raf = null;
    }

    private static int numero(Lettore l) throws IOException {
        byte[] b = l.dati();
        if (b.length != 4) throw new Rifiuto(FAILURE, "bad handle");
        return (b[0] & 255) << 24 | (b[1] & 255) << 16 | (b[2] & 255) << 8 | (b[3] & 255);
    }

    private Maniglia maniglia(Lettore l) throws IOException {
        Maniglia m = maniglie.get(numero(l));
        if (m == null) throw new Rifiuto(FAILURE, "bad handle");
        return m;
    }

    private Maniglia file(Lettore l) throws IOException {
        Maniglia m = maniglia(l);
        if (m.raf == null) throw new Rifiuto(FAILURE, "not a file");
        return m;
    }

    // --- pacchetti ---------------------------------------------------------------

    private static final class Lettore {
        private final byte[] b;
        private int i;

        Lettore(byte[] b) {
            this.b = b;
        }

        private void ci(int n) throws IOException {
            if (n < 0 || n > b.length - i) throw new Rifiuto(BAD_MESSAGE, "truncated packet");
        }

        int uno() throws IOException {
            ci(1);
            return b[i++] & 255;
        }

        int intero() throws IOException {
            ci(4);
            int v = (b[i] & 255) << 24 | (b[i + 1] & 255) << 16 | (b[i + 2] & 255) << 8 | (b[i + 3] & 255);
            i += 4;
            return v;
        }

        long lungo() throws IOException {
            return (long) intero() << 32 | (intero() & 0xFFFFFFFFL);
        }

        byte[] dati() throws IOException {
            int n = intero();
            ci(n);
            byte[] r = new byte[n];
            System.arraycopy(b, i, r, 0, n);
            i += n;
            return r;
        }

        String testo() throws IOException {
            return new String(dati(), StandardCharsets.UTF_8);
        }
    }

    private static final class Scrittore {
        private final ByteArrayOutputStream b = new ByteArrayOutputStream(64);

        Scrittore(int tipo) {
            b.write(tipo);
        }

        void intero(int v) {
            b.write(v >> 24);
            b.write(v >> 16);
            b.write(v >> 8);
            b.write(v);
        }

        void lungo(long v) {
            intero((int) (v >> 32));
            intero((int) v);
        }

        void byteArray(byte[] x, int n) {
            intero(n);
            b.write(x, 0, n);
        }

        void testo(String s) {
            byte[] x = s.getBytes(StandardCharsets.UTF_8);
            byteArray(x, x.length);
        }

        byte[] byteArray() {
            return b.toByteArray();
        }
    }
}
