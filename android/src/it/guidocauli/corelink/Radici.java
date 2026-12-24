// Radici — Core:Link — Guido Cauli <guido.cauli@gmail.com>
//
// Le memorie offerte al computer (interna, schede) e la traduzione dei
// percorsi: con una memoria sola "/" è la memoria; con più di una "/" le
// elenca. Fuori da qui non si esce, né con ".." né con un collegamento.
//
// Licenza GPL-3.0
package it.guidocauli.corelink;

import java.io.File;
import java.io.IOException;
import java.util.ArrayDeque;
import java.util.LinkedHashMap;
import java.util.Map;

public final class Radici {
    /** Un percorso tradotto: file null è l'elenco delle memorie. */
    public static final class Voce {
        final File file;
        final boolean radice;

        Voce(File file, boolean radice) {
            this.file = file;
            this.radice = radice;
        }
    }

    private final Map<String, File> voci = new LinkedHashMap<>();

    public void aggiungi(String nome, File cartella) {
        String base = nome.replace('/', '-').trim(), n = base;
        for (int i = 2; voci.containsKey(n); i++) n = base + " " + i;
        voci.put(n, cartella);
    }

    Map<String, File> voci() {
        return voci;
    }

    File prima() {
        return voci.isEmpty() ? null : voci.values().iterator().next();
    }

    /** Il percorso assoluto senza ".", ".." e barre doppie. */
    static String normale(String p) {
        ArrayDeque<String> r = new ArrayDeque<>();
        for (String s : p.split("/")) {
            if (s.isEmpty() || s.equals(".")) continue;
            if (s.equals("..")) r.pollLast();
            else r.addLast(s);
        }
        return "/" + String.join("/", r);
    }

    Voce risolvi(String p) throws IOException {
        if (p.indexOf('\0') >= 0) throw new java.io.FileNotFoundException(p);
        String n = normale(p).substring(1);
        File base;
        if (voci.size() == 1) {
            base = prima();
        } else {
            if (n.isEmpty()) return new Voce(null, true);
            int i = n.indexOf('/');
            base = voci.get(i < 0 ? n : n.substring(0, i));
            if (base == null) throw new java.io.FileNotFoundException(p);
            n = i < 0 ? "" : n.substring(i + 1);
        }
        if (n.isEmpty()) return new Voce(base, true);
        File f = new File(base, n);
        String b = base.getCanonicalPath(), c = f.getCanonicalPath();
        if (!c.startsWith(b.endsWith("/") ? b : b + "/")) throw new java.io.FileNotFoundException(p);
        return new Voce(f, false);
    }
}
