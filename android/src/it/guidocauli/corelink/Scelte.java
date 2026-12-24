// Scelte — Core:Link — Guido Cauli <guido.cauli@gmail.com>
//
// Le preferenze: sola lettura, avvio con il telefono, computer autorizzati.
//
// Licenza GPL-3.0
package it.guidocauli.corelink;

import android.content.Context;
import android.content.SharedPreferences;
import java.util.Map;
import java.util.TreeMap;

final class Scelte {
    private static final String COMPUTER = "computer:";
    private final SharedPreferences p;

    Scelte(Context c) {
        p = c.getSharedPreferences("scelte", Context.MODE_PRIVATE);
    }

    boolean solaLettura() {
        return p.getBoolean("sola_lettura", false);
    }

    void solaLettura(boolean si) {
        p.edit().putBoolean("sola_lettura", si).apply();
    }

    boolean allAccensione() {
        return p.getBoolean("all_accensione", false);
    }

    void allAccensione(boolean si) {
        p.edit().putBoolean("all_accensione", si).apply();
    }

    boolean autorizzato(String mac) {
        return p.contains(COMPUTER + mac);
    }

    void autorizza(String mac, String nome) {
        p.edit().putString(COMPUTER + mac, nome).apply();
    }

    void revoca(String mac) {
        p.edit().remove(COMPUTER + mac).apply();
    }

    /** MAC → nome. */
    Map<String, String> computer() {
        Map<String, String> r = new TreeMap<>();
        for (Map.Entry<String, ?> e : p.getAll().entrySet()) {
            if (e.getKey().startsWith(COMPUTER)) r.put(e.getKey().substring(COMPUTER.length()), String.valueOf(e.getValue()));
        }
        return r;
    }
}
