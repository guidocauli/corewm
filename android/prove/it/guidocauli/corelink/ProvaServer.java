// ProvaServer — Core:Link — Guido Cauli <guido.cauli@gmail.com>
// Il server SFTP su stdin e stdout, per montarlo con sshfs senza telefono:
//   ProvaServer [--sola-lettura] CARTELLA…
package it.guidocauli.corelink;

import java.io.File;
import java.io.FileDescriptor;
import java.io.FileInputStream;
import java.io.FileOutputStream;

public final class ProvaServer {
    public static void main(String[] a) throws Exception {
        Radici r = new Radici();
        boolean sola = false;
        for (String s : a) {
            if (s.equals("--sola-lettura")) sola = true;
            else r.aggiungi(new File(s).getName(), new File(s));
        }
        new ServerSftp(new FileInputStream(FileDescriptor.in), new FileOutputStream(FileDescriptor.out), r, sola,
                new ServerSftp.Ascolto() {
                    public void cambiato(File f) {
                        System.err.println("cambiato " + f);
                    }

                    public void traffico(long l, long s) {}
                }).servi();
        System.err.println("fine");
    }
}
