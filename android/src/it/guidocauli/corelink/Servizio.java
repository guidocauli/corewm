// Servizio — Core:Link — Guido Cauli <guido.cauli@gmail.com>
//
// Offre il canale Bluetooth (RFCOMM, autenticato e cifrato con la chiave
// dell'abbinamento) e per ogni computer che si collega fa girare un
// ServerSftp. Un computer nuovo va autorizzato sul telefono: l'abbinamento da
// solo non basta.
//
// Licenza GPL-3.0
package it.guidocauli.corelink;

import android.annotation.SuppressLint;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothDevice;
import android.bluetooth.BluetoothManager;
import android.bluetooth.BluetoothServerSocket;
import android.bluetooth.BluetoothSocket;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.pm.ServiceInfo;
import android.graphics.drawable.Icon;
import android.media.MediaScannerConnection;
import android.os.Build;
import android.os.Environment;
import android.os.IBinder;
import android.os.PowerManager;
import android.os.SystemClock;
import android.os.storage.StorageManager;
import android.os.storage.StorageVolume;
import android.util.Log;
import java.io.File;
import java.io.IOException;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

@SuppressLint("MissingPermission") // i permessi si controllano prima di avviare
public final class Servizio extends Service {
    /** Lo stesso di UUIDLink in backend/internal/bt/telefoni.go. */
    static final UUID SERVIZIO = UUID.fromString("c0de11a4-7e1e-4c0f-9b1e-5f7f1c0a57e1");

    static final String FERMA = "it.guidocauli.corelink.FERMA", CONSENTI = "it.guidocauli.corelink.CONSENTI",
            RIFIUTA = "it.guidocauli.corelink.RIFIUTA";
    private static final String REGISTRO = "CoreLink", STATO = "stato", RICHIESTE = "richieste";
    private static final int N_STATO = 1, N_RICHIESTA = 2;
    /** Quanto si aspetta la conferma: meno di quanto aspetta il computer. */
    private static final long ATTESA = 60;

    /** Una richiesta di accesso in attesa di risposta. */
    static final class Richiesta {
        final String mac, nome;
        final CountDownLatch risposta = new CountDownLatch(1);
        volatile boolean consentita;

        Richiesta(String mac, String nome) {
            this.mac = mac;
            this.nome = nome;
        }
    }

    // lo stato, per la schermata (stesso processo)
    static volatile boolean attivo, acceso;
    static volatile String errore;
    static volatile Richiesta richiesta;
    static volatile long inviati, ricevuti;
    private static final Map<String, String> connessi = new LinkedHashMap<>();

    private final Map<String, BluetoothSocket> canali = new LinkedHashMap<>();
    private final Object unaRichiesta = new Object();
    private volatile boolean finito;
    private BluetoothAdapter adattatore;
    private volatile BluetoothServerSocket ascolto;
    private Thread accetta;
    private PowerManager.WakeLock sveglia;
    private long svegliata;

    static void avvia(Context c) {
        errore = null;
        try {
            c.startForegroundService(new Intent(c, Servizio.class));
        } catch (RuntimeException e) {
            errore = String.valueOf(e.getMessage()); // Android non lo permette adesso
        }
    }

    static void ferma(Context c) {
        c.stopService(new Intent(c, Servizio.class));
    }

    /** I nomi dei computer connessi. */
    static String nomiConnessi() {
        synchronized (connessi) {
            return String.join(", ", connessi.values());
        }
    }

    static void rispondi(String mac, boolean si) {
        Richiesta r = richiesta;
        if (r != null && r.mac.equals(mac)) {
            r.consentita = si;
            r.risposta.countDown();
        }
    }

    private final BroadcastReceiver cambioBluetooth = new BroadcastReceiver() {
        @Override
        public void onReceive(Context c, Intent i) {
            int s = i.getIntExtra(BluetoothAdapter.EXTRA_STATE, BluetoothAdapter.ERROR);
            if (s == BluetoothAdapter.STATE_ON || s == BluetoothAdapter.STATE_OFF) {
                acceso = s == BluetoothAdapter.STATE_ON;
                synchronized (Servizio.this) {
                    Servizio.this.notifyAll(); // sveglia chi aspetta l'accensione
                }
                aggiorna();
            }
        }
    };

    @Override
    public IBinder onBind(Intent i) {
        return null;
    }

    @Override
    public void onCreate() {
        super.onCreate();
        NotificationManager n = getSystemService(NotificationManager.class);
        n.createNotificationChannel(new NotificationChannel(STATO, getString(R.string.canale_stato), NotificationManager.IMPORTANCE_LOW));
        n.createNotificationChannel(new NotificationChannel(RICHIESTE, getString(R.string.canale_richieste), NotificationManager.IMPORTANCE_HIGH));
        BluetoothManager m = getSystemService(BluetoothManager.class);
        adattatore = m == null ? null : m.getAdapter();
        acceso = adattatore != null && adattatore.isEnabled();
        inviati = ricevuti = 0;
        sveglia = getSystemService(PowerManager.class).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "CoreLink:trasferimento");
        sveglia.setReferenceCounted(false);
        registerReceiver(cambioBluetooth, new IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED));
    }

    @Override
    public int onStartCommand(Intent i, int f, int id) {
        String a = i == null ? null : i.getAction();
        if (CONSENTI.equals(a) || RIFIUTA.equals(a)) {
            rispondi(String.valueOf(i.getStringExtra("mac")), CONSENTI.equals(a));
        }
        if (FERMA.equals(a)) {
            stopSelf();
            return START_NOT_STICKY;
        }
        try {
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(N_STATO, notifica(), ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE);
            } else {
                startForeground(N_STATO, notifica());
            }
        } catch (RuntimeException e) {
            // manca il permesso del Bluetooth, o Android non lo consente adesso
            errore = String.valueOf(e.getMessage());
            Log.w(REGISTRO, "servizio non avviato", e);
            stopSelf();
            return START_NOT_STICKY;
        }
        if (adattatore == null) {
            errore = getString(R.string.niente_bt);
            stopSelf();
            return START_NOT_STICKY;
        }
        if (accetta == null) {
            attivo = true;
            accetta = new Thread(this::accettaTutti, "corelink-accetta");
            accetta.start();
        }
        return START_STICKY;
    }

    @Override
    public void onDestroy() {
        finito = true;
        attivo = false;
        unregisterReceiver(cambioBluetooth);
        Richiesta r = richiesta;
        if (r != null) r.risposta.countDown();
        chiudi(ascolto);
        synchronized (canali) {
            for (BluetoothSocket s : canali.values()) chiudi(s);
        }
        synchronized (this) {
            notifyAll();
        }
        getSystemService(NotificationManager.class).cancel(N_RICHIESTA);
        if (sveglia.isHeld()) sveglia.release();
        super.onDestroy();
    }

    private static void chiudi(java.io.Closeable c) {
        if (c == null) return;
        try {
            c.close();
        } catch (IOException e) {
            // già chiuso
        }
    }

    // --- connessioni ---------------------------------------------------------------

    private void accettaTutti() {
        long pausa = 1000;
        while (!finito) {
            if (!adattatore.isEnabled()) {
                aspetta(60_000); // fino all'accensione
                continue;
            }
            BluetoothServerSocket s = null;
            try {
                s = adattatore.listenUsingRfcommWithServiceRecord("Core:Link", SERVIZIO);
                ascolto = s;
                pausa = 1000;
                while (!finito) {
                    BluetoothSocket c = s.accept();
                    new Thread(() -> servi(c), "corelink-client").start();
                }
            } catch (IOException | RuntimeException e) {
                if (!finito) Log.i(REGISTRO, "canale chiuso: " + e.getMessage());
            } finally {
                ascolto = null;
                chiudi(s);
            }
            // Bluetooth appena spento, o un errore che si ripete: senza fretta
            if (!finito) aspetta(pausa);
            pausa = Math.min(pausa * 2, 60_000);
        }
    }

    private synchronized void aspetta(long ms) {
        if (finito) return;
        try {
            wait(ms);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }

    private void servi(BluetoothSocket c) {
        BluetoothDevice d = c.getRemoteDevice();
        String mac = d.getAddress();
        boolean contato = false;
        try {
            String nome = d.getName();
            if (nome == null || nome.isEmpty()) nome = mac;
            if (d.getBondState() != BluetoothDevice.BOND_BONDED || !permesso(mac, nome) || finito) return;
            BluetoothSocket prima;
            synchronized (canali) {
                prima = canali.put(mac, c);
                contato = true;
            }
            chiudi(prima); // lo stesso computer che si ricollega
            synchronized (connessi) {
                connessi.put(mac, nome);
            }
            aggiorna();
            new ServerSftp(c.getInputStream(), c.getOutputStream(), memorie(), new Scelte(this).solaLettura(), new ServerSftp.Ascolto() {
                @Override
                public void cambiato(File f) {
                    // le foto e la musica copiate compaiono nelle app, quelle
                    // cancellate spariscono
                    MediaScannerConnection.scanFile(Servizio.this, new String[] {f.getPath()}, null, null);
                }

                @Override
                public void traffico(long letti, long scritti) {
                    conta(letti, scritti);
                }
            }).servi();
        } catch (IOException | RuntimeException e) {
            Log.i(REGISTRO, "connessione chiusa: " + e.getMessage());
        } finally {
            chiudi(c);
            if (contato) {
                boolean ultimo;
                synchronized (canali) {
                    ultimo = canali.get(mac) == c;
                    if (ultimo) canali.remove(mac);
                }
                if (ultimo) {
                    synchronized (connessi) {
                        connessi.remove(mac);
                    }
                }
                aggiorna();
            }
        }
    }

    // sveglio finché passano dati, e altri dieci secondi
    private synchronized void conta(long letti, long scritti) {
        ricevuti += letti;
        inviati += scritti;
        long t = SystemClock.elapsedRealtime();
        if (t - svegliata > 5000 && !finito) {
            svegliata = t;
            sveglia.acquire(10_000);
        }
    }

    private boolean permesso(String mac, String nome) {
        Scelte s = new Scelte(this);
        if (s.autorizzato(mac)) return true;
        // una domanda alla volta
        synchronized (unaRichiesta) {
            if (s.autorizzato(mac)) return true;
            if (finito) return false;
            Richiesta r = new Richiesta(mac, nome);
            richiesta = r;
            NotificationManager n = getSystemService(NotificationManager.class);
            n.notify(N_RICHIESTA, domanda(r));
            try {
                r.risposta.await(ATTESA, TimeUnit.SECONDS);
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
            }
            richiesta = null;
            n.cancel(N_RICHIESTA);
            if (r.consentita) s.autorizza(mac, nome);
            return r.consentita;
        }
    }

    private Radici memorie() {
        Radici r = new Radici();
        if (Build.VERSION.SDK_INT >= 30) {
            for (StorageVolume v : getSystemService(StorageManager.class).getStorageVolumes()) {
                File d = v.getDirectory();
                String s = v.getState();
                if (d == null || !(Environment.MEDIA_MOUNTED.equals(s) || Environment.MEDIA_MOUNTED_READ_ONLY.equals(s))) continue;
                String n = v.isPrimary() ? getString(R.string.interna) : v.getDescription(this);
                r.aggiungi(n == null || n.trim().isEmpty() ? d.getName() : n, d);
            }
        }
        if (r.voci().isEmpty()) r.aggiungi(getString(R.string.interna), Environment.getExternalStorageDirectory());
        return r;
    }

    // --- notifiche --------------------------------------------------------------------

    private void aggiorna() {
        if (attivo && !finito) getSystemService(NotificationManager.class).notify(N_STATO, notifica());
    }

    private Notification notifica() {
        String c = nomiConnessi();
        String t = !acceso ? getString(R.string.spento) : c.isEmpty() ? getString(R.string.attesa) : getString(R.string.connesso, c);
        return new Notification.Builder(this, STATO)
                .setSmallIcon(R.drawable.notifica)
                .setColor(0xFF1FE5F2)
                .setContentTitle(getString(R.string.app))
                .setContentText(t)
                .setOngoing(true)
                .setContentIntent(apri())
                .addAction(azione(R.string.ferma, FERMA, null, 1))
                .build();
    }

    private Notification domanda(Richiesta r) {
        String t = getString(R.string.richiesta_testo, r.nome);
        return new Notification.Builder(this, RICHIESTE)
                .setSmallIcon(R.drawable.notifica)
                .setColor(0xFFF02FD0)
                .setContentTitle(getString(R.string.richiesta))
                .setContentText(t)
                .setStyle(new Notification.BigTextStyle().bigText(t))
                .setCategory(Notification.CATEGORY_CALL)
                .setTimeoutAfter(ATTESA * 1000)
                .setContentIntent(apri())
                .addAction(azione(R.string.rifiuta, RIFIUTA, r.mac, 2))
                .addAction(azione(R.string.consenti, CONSENTI, r.mac, 3))
                .build();
    }

    private PendingIntent apri() {
        return PendingIntent.getActivity(this, 0, new Intent(this, Schermata.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_IMMUTABLE);
    }

    private Notification.Action azione(int testo, String azione, String mac, int n) {
        Intent i = new Intent(this, Servizio.class).setAction(azione).putExtra("mac", mac);
        PendingIntent p = PendingIntent.getService(this, n, i, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
        return new Notification.Action.Builder((Icon) null, getString(testo), p).build();
    }
}
