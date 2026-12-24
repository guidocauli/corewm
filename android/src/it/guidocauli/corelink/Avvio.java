// Avvio — Core:Link — Guido Cauli <guido.cauli@gmail.com>
//
// All'accensione del telefono fa partire il servizio, se lo si è chiesto.
//
// Licenza GPL-3.0
package it.guidocauli.corelink;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

public final class Avvio extends BroadcastReceiver {
    @Override
    public void onReceive(Context c, Intent i) {
        if (Intent.ACTION_BOOT_COMPLETED.equals(i.getAction()) && new Scelte(c).allAccensione() && Permessi.bluetooth(c)) {
            Servizio.avvia(c);
        }
    }
}
