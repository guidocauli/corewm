// Permessi — Core:Link — Guido Cauli <guido.cauli@gmail.com>
//
// Che cosa serve a seconda della versione di Android, e se c'è.
//
// Licenza GPL-3.0
package it.guidocauli.corelink;

import android.Manifest;
import android.content.Context;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Environment;

final class Permessi {
    private Permessi() {}

    private static boolean ha(Context c, String p) {
        return c.checkSelfPermission(p) == PackageManager.PERMISSION_GRANTED;
    }

    static boolean bluetooth(Context c) {
        return Build.VERSION.SDK_INT < 31 || ha(c, Manifest.permission.BLUETOOTH_CONNECT);
    }

    static boolean file(Context c) {
        if (Build.VERSION.SDK_INT >= 30) return Environment.isExternalStorageManager();
        return ha(c, Manifest.permission.WRITE_EXTERNAL_STORAGE);
    }

    static boolean notifiche(Context c) {
        return Build.VERSION.SDK_INT < 33 || ha(c, Manifest.permission.POST_NOTIFICATIONS);
    }
}
