# Core:Link

App per Android che offre i file del telefono a Core:File via Bluetooth. Guido Cauli <guido.cauli@gmail.com>, licenza GPL-3.0.

Android non dà accesso ai file via Bluetooth: Core:Link è il lato telefono. Offre un server SFTP v3 (Java, nessuna libreria esterna) su un canale RFCOMM autenticato e cifrato; Core:WM apre il canale e lo passa a `sshfs -o passive`, che monta il telefono come un volume qualsiasi.

- Solo i dispositivi già abbinati si possono collegare, e ogni computer nuovo va consentito sul telefono.
- Nessun permesso di rete: l'app non può usare Internet.
- Offre la memoria interna e le schede SD. `Android/data` e `Android/obb` restano chiusi, come per tutte le app.
- Android 8 o più recente.

## Compilazione

Bastano un JDK 17 o più recente e l'SDK di Android (`platforms;android-34`, `build-tools;35.0.0`), senza Gradle:

```sh
ANDROID_HOME=~/Android/Sdk android/compila.sh 2026.12.24 dist
```

Senza altro, la firma è una chiave di prova usa e getta. Per distribuirla: `CHIAVE=file.p12 PAROLA=file-con-la-password`. Android aggiorna un'app solo se la firma è la stessa.

Nelle release su GitHub l'APK si compila se il repository ha i secret `CORELINK_CHIAVE` (il file .p12 in base64) e `CORELINK_PAROLA`.

## Prove

`prove/` contiene il server su stdin e stdout, da montare con sshfs senza telefono. Con le classi compilate in una cartella, `COREWM_CORELINK=CARTELLA go test ./internal/fm` (in `backend/`) esegue anche la prova di montaggio.
