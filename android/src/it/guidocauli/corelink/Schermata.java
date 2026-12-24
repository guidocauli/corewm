// Schermata — Core:Link — Guido Cauli <guido.cauli@gmail.com>
//
// L'unica schermata: stato e avvio, permessi mancanti, opzioni, computer
// autorizzati, e la domanda quando un computer nuovo chiede di entrare.
//
// Licenza GPL-3.0
package it.guidocauli.corelink;

import android.Manifest;
import android.app.Activity;
import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.graphics.Canvas;
import android.graphics.ColorFilter;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PixelFormat;
import android.graphics.Typeface;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.RippleDrawable;
import android.content.res.ColorStateList;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import android.text.format.Formatter;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Switch;
import android.widget.TextView;
import java.util.Map;

public final class Schermata extends Activity {
    static final int SFONDO = 0xFF05070D, PANNELLO = 0xFF0C1220, CIANO = 0xFF1FE5F2, MAGENTA = 0xFFF02FD0, TESTO = 0xFFE6F1FF,
            SPENTO = 0xFF8FA3B8, LINEA = 0xFF24506A;

    private final Handler h = new Handler(Looper.getMainLooper());
    private Typeface car, carForte;
    private Scelte scelte;
    private LinearLayout permessi, computer;
    private TextView stato, nota, avvia, titoloPermessi;
    private String vista = ""; // quello che è già disegnato: si rifà solo se cambia
    private AlertDialog domanda;
    private Servizio.Richiesta chiesta;

    private final Runnable giro = new Runnable() {
        @Override
        public void run() {
            aggiorna();
            h.postDelayed(this, 700);
        }
    };

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        scelte = new Scelte(this);
        car = Typeface.createFromAsset(getAssets(), "CoreHackMono.ttf");
        carForte = Typeface.createFromAsset(getAssets(), "CoreHackMono-Bold.ttf");
        ScrollView s = new ScrollView(this);
        s.setBackgroundColor(SFONDO);
        s.setFillViewport(true);
        LinearLayout c = colonna();
        c.setPadding(dp(18), dp(24), dp(18), dp(28));
        s.addView(c, new ViewGroup.LayoutParams(-1, -2));

        TextView t = testo(getString(R.string.app).toUpperCase(java.util.Locale.ROOT), 26, CIANO, true);
        t.setLetterSpacing(0.12f);
        c.addView(t);
        c.addView(testo(getString(R.string.sottotitolo), 13, SPENTO, false), margini(4, 0));

        LinearLayout r = riquadro(c, R.string.stato);
        stato = testo("", 18, TESTO, true);
        r.addView(stato);
        nota = testo("", 13, SPENTO, false);
        r.addView(nota, margini(6, 0));
        avvia = pulsante("", CIANO, v -> avviaOFerma());
        r.addView(avvia, margini(14, 0));

        permessi = riquadro(c, R.string.permessi);
        titoloPermessi = (TextView) c.getChildAt(c.indexOfChild(permessi) - 1);

        LinearLayout o = riquadro(c, R.string.opzioni);
        interruttore(o, R.string.sola_lettura, R.string.sola_lettura_nota, scelte.solaLettura(), (v, si) -> scelte.solaLettura(si), 0);
        interruttore(o, R.string.all_accensione, R.string.all_accensione_nota, scelte.allAccensione(), (v, si) -> scelte.allAccensione(si), 16);

        computer = riquadro(c, R.string.computer);
        c.addView(pulsante(getString(R.string.abbina), CIANO, v -> apri(new Intent(Settings.ACTION_BLUETOOTH_SETTINGS))), margini(14, 0));

        TextView piede = testo("Core:Link " + versione() + "\nGuido Cauli <guido.cauli@gmail.com>\nGPL-3.0", 11, SPENTO, false);
        piede.setGravity(Gravity.CENTER);
        c.addView(piede, margini(28, 0));
        setContentView(s);
    }

    @Override
    protected void onResume() {
        super.onResume();
        vista = "";
        giro.run();
    }

    @Override
    protected void onPause() {
        h.removeCallbacks(giro);
        super.onPause();
    }

    @Override
    protected void onDestroy() {
        if (domanda != null) domanda.dismiss();
        super.onDestroy();
    }

    private void avviaOFerma() {
        if (Servizio.attivo) {
            Servizio.ferma(this);
        } else if (!Permessi.bluetooth(this)) {
            chiediBluetooth();
        } else {
            Servizio.avvia(this);
        }
        h.postDelayed(this::aggiorna, 150);
    }

    // --- stato --------------------------------------------------------------------------

    private void aggiorna() {
        String c = Servizio.nomiConnessi();
        boolean attivo = Servizio.attivo;
        if (!attivo) {
            stato.setText(R.string.fermo);
            nota.setText(Servizio.errore == null ? getString(R.string.fermo_nota) : getString(R.string.errore, Servizio.errore));
        } else if (!Servizio.acceso) {
            stato.setText(R.string.spento);
            nota.setText(R.string.spento_nota);
        } else if (c.isEmpty()) {
            stato.setText(R.string.attesa);
            nota.setText(R.string.attesa_nota);
        } else {
            stato.setText(getString(R.string.connesso, c));
            nota.setText(getString(R.string.connesso_nota, Formatter.formatShortFileSize(this, Servizio.inviati), Formatter.formatShortFileSize(this, Servizio.ricevuti)));
        }
        stato.setTextColor(attivo && Servizio.acceso ? CIANO : TESTO);
        avvia.setText(attivo ? R.string.ferma : R.string.avvia);

        boolean bt = Permessi.bluetooth(this), file = Permessi.file(this), n = Permessi.notifiche(this);
        String ora = bt + " " + file + " " + n + " " + scelte.computer();
        if (!ora.equals(vista)) {
            vista = ora;
            int v = bt && file && n ? View.GONE : View.VISIBLE;
            permessi.setVisibility(v);
            titoloPermessi.setVisibility(v);
            permessi.removeAllViews();
            if (!bt) riga(permessi, getString(R.string.perm_bt), null, R.string.concedi, CIANO, x -> chiediBluetooth());
            if (!file) riga(permessi, getString(R.string.perm_file), null, R.string.concedi, CIANO, x -> chiediFile());
            if (!n) riga(permessi, getString(R.string.perm_notifiche), null, R.string.concedi, CIANO, x -> chiediNotifiche());
            computer.removeAllViews();
            for (Map.Entry<String, String> e : scelte.computer().entrySet()) {
                riga(computer, e.getValue(), e.getKey(), R.string.revoca, MAGENTA, x -> {
                    scelte.revoca(e.getKey());
                    aggiorna();
                });
            }
            if (computer.getChildCount() == 0) computer.addView(testo(getString(R.string.nessun_computer), 13, SPENTO, false));
        }
        chiedi(Servizio.richiesta);
    }

    // la domanda per un computer nuovo, anche qui oltre che nella notifica
    private void chiedi(Servizio.Richiesta r) {
        if (r == chiesta) return;
        chiesta = r;
        if (domanda != null) {
            domanda.dismiss(); // risposto dalla notifica, o tempo scaduto
            domanda = null;
        }
        if (r == null || isFinishing()) return;
        domanda = new AlertDialog.Builder(this)
                .setTitle(R.string.richiesta)
                .setMessage(getString(R.string.richiesta_testo, r.nome))
                .setPositiveButton(R.string.consenti, (d, w) -> Servizio.rispondi(r.mac, true))
                .setNegativeButton(R.string.rifiuta, (d, w) -> Servizio.rispondi(r.mac, false))
                .setCancelable(false)
                .show();
    }

    // --- permessi -------------------------------------------------------------------------

    private void chiediBluetooth() {
        if (Build.VERSION.SDK_INT >= 31) chiediPermesso(Manifest.permission.BLUETOOTH_CONNECT);
    }

    private void chiediNotifiche() {
        if (Build.VERSION.SDK_INT >= 33) chiediPermesso(Manifest.permission.POST_NOTIFICATIONS);
    }

    private void chiediFile() {
        if (Build.VERSION.SDK_INT >= 30) {
            Uri u = Uri.fromParts("package", getPackageName(), null);
            if (!apri(new Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, u))) {
                apri(new Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION));
            }
        } else {
            chiediPermesso(Manifest.permission.WRITE_EXTERNAL_STORAGE);
        }
    }

    private void chiediPermesso(String p) {
        requestPermissions(new String[] {p}, 1);
    }

    @Override
    public void onRequestPermissionsResult(int n, String[] p, int[] esiti) {
        super.onRequestPermissionsResult(n, p, esiti);
        // negato "per sempre": Android non chiede più, si passa dalle impostazioni
        if (p.length == 1 && esiti.length == 1 && esiti[0] != 0 && !shouldShowRequestPermissionRationale(p[0])) {
            apri(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", getPackageName(), null)));
        }
    }

    private boolean apri(Intent i) {
        try {
            startActivity(i);
            return true;
        } catch (ActivityNotFoundException | SecurityException e) {
            return false;
        }
    }

    // --- pezzi dell'interfaccia ---------------------------------------------------------------

    private int dp(float v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }

    private String versione() {
        try {
            return getPackageManager().getPackageInfo(getPackageName(), 0).versionName;
        } catch (android.content.pm.PackageManager.NameNotFoundException e) {
            return "";
        }
    }

    private LinearLayout colonna() {
        LinearLayout l = new LinearLayout(this);
        l.setOrientation(LinearLayout.VERTICAL);
        return l;
    }

    private LinearLayout.LayoutParams margini(int sopra, int sotto) {
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-1, -2);
        p.setMargins(0, dp(sopra), 0, dp(sotto));
        return p;
    }

    private TextView testo(String s, int corpo, int colore, boolean forte) {
        TextView t = new TextView(this);
        t.setText(s);
        t.setTextSize(corpo);
        t.setTextColor(colore);
        t.setTypeface(forte ? carForte : car);
        t.setLineSpacing(0, 1.15f);
        return t;
    }

    private LinearLayout riquadro(LinearLayout dove, int titolo) {
        TextView t = testo(getString(titolo), 13, CIANO, true);
        t.setLetterSpacing(0.15f);
        dove.addView(t, margini(24, 8));
        LinearLayout r = colonna();
        r.setBackground(new Smusso(PANNELLO, LINEA, dp(1), dp(12)));
        r.setPadding(dp(16), dp(16), dp(16), dp(16));
        dove.addView(r, margini(0, 0));
        return r;
    }

    private TextView pulsante(String s, int colore, View.OnClickListener f) {
        TextView t = testo(s, 15, colore, true);
        t.setGravity(Gravity.CENTER);
        t.setMinHeight(dp(52));
        t.setPadding(dp(18), dp(8), dp(18), dp(8));
        t.setBackground(new RippleDrawable(ColorStateList.valueOf((colore & 0xFFFFFF) | 0x40000000),
                new Smusso((colore & 0xFFFFFF) | 0x1A000000, colore, dp(1.5f), dp(10)), null));
        t.setClickable(true);
        t.setFocusable(true);
        t.setOnClickListener(f);
        t.setAccessibilityDelegate(new View.AccessibilityDelegate() {
            @Override
            public void onInitializeAccessibilityNodeInfo(View v, android.view.accessibility.AccessibilityNodeInfo i) {
                super.onInitializeAccessibilityNodeInfo(v, i);
                i.setClassName("android.widget.Button");
            }
        });
        return t;
    }

    private void riga(LinearLayout dove, String s, String sotto, int azione, int colore, View.OnClickListener f) {
        LinearLayout r = new LinearLayout(this);
        r.setGravity(Gravity.CENTER_VERTICAL);
        LinearLayout c = colonna();
        c.addView(testo(s, 14, TESTO, false));
        if (sotto != null) c.addView(testo(sotto, 12, SPENTO, false));
        r.addView(c, new LinearLayout.LayoutParams(0, -2, 1));
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-2, -2);
        p.setMarginStart(dp(12));
        r.addView(pulsante(getString(azione), colore, f), p);
        dove.addView(r, margini(dove.getChildCount() == 0 ? 0 : 12, 0));
    }

    private void interruttore(LinearLayout dove, int titolo, int nota, boolean si, android.widget.CompoundButton.OnCheckedChangeListener f, int sopra) {
        Switch s = new Switch(this);
        s.setText(titolo);
        s.setTypeface(car);
        s.setTextSize(15);
        s.setTextColor(TESTO);
        s.setMinHeight(dp(48));
        s.setChecked(si);
        s.setOnCheckedChangeListener(f);
        dove.addView(s, margini(sopra, 0));
        dove.addView(testo(getString(nota), 12, SPENTO, false), margini(2, 0));
    }

    /** Il riquadro di Core:WM: angoli smussati in alto a sinistra e in basso a destra. */
    static final class Smusso extends Drawable {
        private final Paint dentro = new Paint(Paint.ANTI_ALIAS_FLAG), bordo = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Path p = new Path();
        private final float taglio;

        Smusso(int riempimento, int linea, float spessore, float taglio) {
            dentro.setColor(riempimento);
            bordo.setColor(linea);
            bordo.setStyle(Paint.Style.STROKE);
            bordo.setStrokeWidth(spessore);
            this.taglio = taglio;
        }

        @Override
        public void draw(Canvas c) {
            float m = bordo.getStrokeWidth() / 2, x0 = getBounds().left + m, y0 = getBounds().top + m, x1 = getBounds().right - m, y1 = getBounds().bottom - m;
            p.reset();
            p.moveTo(x0 + taglio, y0);
            p.lineTo(x1, y0);
            p.lineTo(x1, y1 - taglio);
            p.lineTo(x1 - taglio, y1);
            p.lineTo(x0, y1);
            p.lineTo(x0, y0 + taglio);
            p.close();
            c.drawPath(p, dentro);
            c.drawPath(p, bordo);
        }

        @Override
        public void setAlpha(int a) {}

        @Override
        public void setColorFilter(ColorFilter f) {}

        @Override
        public int getOpacity() {
            return PixelFormat.TRANSLUCENT;
        }
    }
}
