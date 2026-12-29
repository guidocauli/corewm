# Core:File

Il file manager di Core:WM: uno o due pannelli, questa macchina e gli host remoti, archivi, cifratura e dischi. Si apre dall'anello (spicchio *File recenti*, o il pulsante dello spicchio), dalle app o da terminale:

```
corewm-file [CARTELLA | HOST:/CARTELLA]
```

È anche il gestore delle cartelle (`inode/directory`): le altre app aprono le cartelle qui. Funziona anche senza Core:WM (`make install-file`, oppure il pacchetto `corewm-file`): in quel caso usa il tema Next e il carattere CoreHack Mono che porta con sé.

## Pannelli e viste

- **Uno o due pannelli**: ++ctrl+u++ (o *Opzioni*). Ogni pannello ha il suo luogo e la sua cartella, anche due host diversi. ++tab++ passa all'altro pannello, ++f5++ e ++f6++ copiano o spostano verso l'altro, il clic centrale su una cartella la apre nell'altro.
- **Viste**: icone, lista, compatta e **colonne** (++ctrl+4++, come Yazi o il Finder): a sinistra le cartelle antenate, al centro la cartella, a destra il contenuto della cartella scelta o l'anteprima del file. ++arrow-left++ e ++arrow-right++ salgono e scendono, ++shift++ con la rotella scorre le colonne.
- **Barra dei percorsi**: ++ctrl+l++, un clic sul vuoto della barra o `/` e `~` scritti nell'elenco la aprono in modifica. Mentre scrivi compaiono le cartelle: ++tab++ completa, ++arrow-up++ e ++arrow-down++ scelgono, ++enter++ va. Ogni pezzo del percorso è un pulsante, anche per lasciarci sopra dei file trascinati.
- **Ordinamento** (pulsante ⇅): nome, dimensione, data di modifica, data di creazione (dove il file system la registra), tipo; crescente o decrescente, cartelle prima dei file.
- **Anteprima** (++f3++): testo, immagini, esadecimale, PDF pagina per pagina (frecce o rotella, anche sugli host; serve `pdftoppm` di poppler o `mutool`) e contenuto degli archivi. Il pannello si allarga trascinandone il bordo sinistro; un doppio clic sul bordo torna al Default.
- **Aggiornamento**: la cartella si rilegge da sola (ogni 3 s in locale, 10 s sui luoghi remoti, di più per le cartelle grandi) e cambia solo se l'elenco è diverso.
- **Più finestre**: `corewm-file` con Core:File già aperto apre una finestra nuova nello stesso processo. *Opzioni → Finestra in un processo separato* torna a un processo per finestra.

Le *Opzioni* (stile Thunar) scelgono vista, misura delle icone, colonne visibili, formato di date e dimensioni, file nascosti, miniature, clic singolo o doppio, cestino e conferme, carattere e corpo di elenchi e percorsi. Restano nella tabella `[file]` di `corewm.toml`.

## Selezione, trascinamento e copie

- Selezione con clic, ++ctrl++, ++shift++, rettangolo e tastiera; copia, taglia e incolla, anche con gli appunti di sistema.
- **Trascinamento**, anche da e verso le altre app: ++ctrl++ copia, ++shift++ sposta, ++alt++ (o ++ctrl+shift++) collega; senza tasti si sposta nello stesso luogo e si copia tra luoghi diversi. L'icona trascinata mostra l'azione: niente per sposta, `+` per copia, due anelli per collega. Sul bordo del monitor la striscia delle colonne scorre; tenendo i file sopra un task della barra quella finestra viene in primo piano, sopra un esagono degli spazi si va a quello spazio.
- **Coda delle operazioni** con avanzamento, velocità, tempo stimato e annullamento. Nei conflitti di nomi si sceglie *Salta*, *Tieni entrambi* o *Sostituisci*: con *Sostituisci* una cartella con lo stesso nome viene sostituita per intero, dopo un avviso con l'elenco di ciò che si perde. Una copia non sostituisce mai la cartella che contiene ciò che si copia.
- **Cestino** XDG, lo stesso degli altri file manager, con ripristino e svuotamento.
- **Eseguire**: i file eseguibili e gli script `.sh` si eseguono direttamente o nel terminale (che resta aperto con il codice di uscita): il menu ha *Esegui* ed *Esegui nel terminale*. Solo sui file di questa macchina.

## Proprietà e «Apri con»

- **Proprietà**: dimensione totale, data di creazione, permessi con griglia e ottale (anche ricorsivi), **ACL** (`getfacl`/`setfacl`, anche sugli host), **checksum** MD5, SHA1, SHA256 e SHA512 con confronto, e la scheda **Tag** dell'indice dei documenti.
- **Apri con** elenca le app compatibili secondo xdg: quelle che dichiarano il tipo, quelle associate, quelle con un jolly (`image/*`) e quelle di un tipo padre (`text/x-python` → `text/plain`).
- **Altra applicazione…** sceglie l'app di Default per un tipo MIME: mostra il tipo, la scelta attuale e perché ogni app è compatibile; *Tutte le applicazioni* elenca anche le altre. Un'**applicazione custom** (nome, comando con `%f`, `%F` o `%u`, terminale) diventa un `.desktop` dell'utente associato al tipo; la ✕ la toglie con le sue associazioni. Da terminale: `corewmctl default-get TIPO --all`, `corewmctl app-custom`, `corewmctl app-custom-remove`.

- **Un file senza un'app**: aprendolo, anche con `xdg-open` o da un altro programma, compare la stessa scelta in una finestra piccola. *Assegna e apri* la ricorda, *Apri una volta* no. Un browser riceve solo i tipi che sa mostrare.

## Host remoti e montaggi

Il primo pulsante in alto (o ++f9++) mostra e nasconde la barra laterale. In una finestra stretta si apre sopra i file e si chiude scegliendo un luogo; i pulsanti che non ci stanno passano nel menu **…**.

Nella barra laterale il gruppo *Host* ha gli host SFTP dell'inventario di Core:WM e i montaggi salvati.

- **Host SFTP**: le stesse chiavi, porta, host di passaggio e opzioni SSH del terminale. Dal menu dell'host: montaggio **sshfs** e terminale sull'host.
- **Volumi di rete** (pulsante `+` del gruppo *Host*, *Connetti a un volume di rete* dal componente Volumi della barra, o `corewm-file --connect`): SMB/CIFS, NFS, SFTP (sshfs), iSCSI, FTP, WebDAV e comandi FUSE (rclone, s3fs…). Il menu li connette, li smonta, li modifica e li toglie dalla lista.
- **Chiave SSH per un montaggio SFTP**: si sceglie tra quelle di `~/.ssh` (con tipo, protezione e presenza nell'agente) o un altro file, e si usa solo quella. Se è protetta, la passphrase si chiede al montaggio e non finisce né in un file né sulla riga di comando. Un host sconosciuto non viene accettato.

I montaggi stanno in `~/.config/corewm/mounts.toml`; le password mai.

### Quando si connette

| Scelta | Cosa fa |
| --- | --- |
| Solo ora | si connette e non lascia traccia tra i segnalibri |
| Segnalibro | resta nella barra laterale e si connette a richiesta |
| Segnalibro, all'accesso | Core:WM lo riconnette a ogni accesso, in secondo piano: la sessione parte comunque, e se il server non risponde ci si riprova finché torna, sempre più di rado (al massimo ogni cinque minuti) |
| Segnalibro, all'avvio del sistema | montaggio di sistema per tutti gli utenti (SMB, NFS e iSCSI) |

I montaggi **all'avvio del sistema** sono unità `.mount` e `.automount` di systemd e chiedono l'autorizzazione di un amministratore. L'avvio non attende la rete: il volume si monta al primo accesso alla cartella (`/mnt/NOME`, se non se ne sceglie un'altra) e si smonta dopo dieci minuti senza uso. Se il server non c'è, chi apre la cartella riceve un errore entro qualche secondo e il resto del sistema non si ferma. Con *Attesa illimitata del server* i programmi restano invece in attesa finché il server torna: serve a non perdere le scritture in corso.

### Password

Tre modi: nessuna, chiesta a ogni connessione, salvata. Quelle salvate stanno nel **portachiavi** (GNOME Keyring o un altro servizio dei segreti); quelle dei montaggi di sistema in `/etc/corewm/mounts`, leggibile solo da root.

### iSCSI

*Cerca* elenca i target del server, *Elenca* i volumi di quello scelto; la connessione avviene solo a quel target. Il CHAP è facoltativo. Un volume iSCSI è un disco: montarlo in scrittura da due computer insieme lo danneggia, salvo file system per cluster. Un volume senza file system non viene formattato: va preparato prima.

### Telefoni Android via Bluetooth

Android non apre i propri file via Bluetooth: serve **Core:Link**, un'app per Android 8 o più recente (`corelink-VERSIONE.apk`, tra i file della [release](https://github.com/guidocauli/corewm/releases)).

1. **Sul telefono**: installare l'APK, dare i permessi che chiede (accesso ai file, dispositivi vicini, notifiche) e premere *Avvia*.
2. **Abbinamento**, una volta sola, in *Impostazioni → Bluetooth* di Core:WM. Dal telefono: premere *Visibile* e, nella schermata Bluetooth del telefono, scegliere il computer. Dal computer: *Cerca dispositivi* e *Abbina*, tenendo aperta la schermata Bluetooth del telefono. In entrambi i casi il codice compare in una finestra: se è uguale a quello del telefono, confermare su tutti e due.
3. **In Core:File** il telefono compare nel gruppo *Host*: un clic lo connette e lo apre. Si può partire anche dal pulsante *File* di *Impostazioni → Bluetooth* o dal componente Volumi della barra.
4. **La prima volta** il telefono chiede se consentire il computer: va confermato entro un minuto. Dall'app si revoca quando si vuole.

Da lì è un volume come gli altri: si copia, si trascina, si rinomina e si aprono i file dalle app. Il menu ha *Smonta* (non durante una copia) e *Riconnetti automaticamente*, che lo rimonta ogni volta che si connette. Nell'app: *Sola lettura* e avvio con il telefono.

- **Velocità**: il Bluetooth trasporta di solito tra 100 e 250 KB al secondo, cioè da 15 a 40 secondi per una foto di 4 MB. Per molti gigabyte conviene il cavo USB.
- **Miniature** solo per le foto che ne contengono una, come quelle della fotocamera; le anteprime degli altri file non si caricano.
- **Cartelle**: memoria interna e schede SD, tranne `Android/data` e `Android/obb`, che Android chiude a tutte le app.
- Se il telefono si allontana o si spegne, il volume si smonta da solo.
- Se Android ferma l'app in secondo piano, va tolta dall'ottimizzazione della batteria.

### Da terminale

```sh
corewmctl mounts list
corewmctl mounts connect NOME
corewmctl mounts disconnect NOME
corewm-file --connect NOME     # apre Core:File e si connette; per un telefono anche l'indirizzo Bluetooth
corewmctl volumes              # tutti i volumi, come nella barra
```

## Archivi

Dal menu contestuale, come in 7-Zip:

- *Aggiungi a nome.zip*, *.tar.gz*, *.7z*: subito, accanto ai file.
- *Comprimi…*: nome, cartella, formato (zip, 7z, tar, tar.gz, tar.bz2, tar.xz, tar.zst), livello, volumi, password con i nomi cifrati, un archivio per ogni elemento.
- *Estrai qui*, *Estrai in nome/*, *Estrai…* (contenuto, cartella di arrivo, file già presenti, password).

Ogni archivio si estrae prima in una cartella provvisoria nella destinazione e poi si sposta: un'estrazione annullata o fallita non lascia mezzi file, e un archivio con una sola cartella in cima non crea cartelle doppie. *Rinomina i nuovi* dà `nome (2)`; *Salta* e *Sostituisci* uniscono le cartelle. Si estraggono anche i file compressi da soli (`.gz`, `.bz2`, `.xz`, `.zst`, `.lz`, `.lzma`). zip, tar e tar.gz non chiedono altri programmi; gli altri formati usano 7-Zip, xz, zstd e bzip2. Gli archivi si trattano solo su questa macchina.

**Da altre app e da xdg**: le stesse procedure si aprono in una finestra piccola, senza il file manager, con *Apri la cartella* alla fine.

```
corewm-file --extract FILE…              # la procedura di estrazione
corewm-file --extract-here FILE…         # subito, accanto all'archivio
corewm-file --extract-to CARTELLA FILE…  # con la cartella di arrivo già scritta
corewm-file --compress FILE…             # la procedura di creazione
```

**Core:File Archivi** è il programma xdg per zip, 7z, rar, tar con ogni compressione, gz, bz2, xz, zst, lz, lzma, cab e iso: si sceglie in *Apri con* o in *Impostazioni → Applicazioni → App Default → Archivi*. Aprire un archivio mostra la procedura di estrazione; l'azione *Estrai qui* estrae subito.

## Cifratura

- **Cifra…**: un 7z AES-256 con i nomi cifrati e l'indicazione della robustezza della password. Si apre con 7-Zip, Keka, The Unarchiver e ZArchiver.
- **OpenPGP** (GnuPG), in tre sezioni:
    - *Cifra*: destinatari dal portachiavi, firma, un file così com'è o più elementi in zip o tar, uscita `.gpg` o `.asc`;
    - *Decifra*: zip e tar si estraggono; dice chi ha firmato e se la chiave è verificata; una firma non valida scarta il file;
    - *Chiavi*: esportazione della chiave pubblica, importazione, nuova coppia Ed25519/Cv25519.

  Dal menu contestuale: *Cifra per…*, *Decifra*, *Importa la chiave OpenPGP*; *Chiavi OpenPGP…* dal fondo della cartella. Le passphrase le chiede GnuPG. I file si aprono con Gpg4win, GPG Suite, gpg e OpenKeychain.

## Azioni personalizzate

Voci del menu dei file per certi tipi: nomi con `*` e `?`, o tipi MIME. Ogni azione ha un comando con i segnaposto `{file}`, `{files}`, `{dir}` e `{name}`.

- **Con sudo**: la password si chiede in una finestra di Core:File e va solo a sudo.
- L'**uscita** del comando si segue in una finestra, con *Annulla*; a richiesta si chiede conferma prima di partire.
- **Di serie**, secondo la distribuzione: installare o aggiornare un pacchetto `.pkg.tar.zst` (Arch), `.deb` (Debian e Ubuntu), `.rpm` (Fedora e RHEL; openSUSE), un `.flatpakref` (per l'utente), e rendere eseguibile un AppImage.

Si aggiungono, cambiano, disattivano e ripristinano da *Opzioni → Azioni personalizzate*, oppure in `~/.config/corewm/file-actions.toml`.

## Dischi

La vista *Dischi* (udisks2) mostra:

- lo spazio usato sui file system dei dischi;
- i dischi con partizioni e volumi, compresi **LUKS** e **LVM**: gruppi di volumi con i loro PV (anche su più dischi), spazio assegnato e libero, volumi logici da attivare e disattivare;
- tutti i montaggi (dischi, rete, memoria, altri) con lo spazio occupato.

Le **unità rimovibili** (chiavette, dischi USB, dischi ottici) compaiono anche tra i *Dispositivi* della barra laterale, montate o no: un clic monta e apre, il menu ha *Monta*, *Smonta*, *Espelli* e *Formatta…*. *Espelli* chiude volumi logici, gruppi e LUKS prima di spegnere il disco.

**Formatta…** crea FAT32, exFAT, NTFS, ext4, Btrfs, XFS o F2FS con un'etichetta, su una partizione o sul disco intero (tabella GPT, MBR o nessuna). Passa da udisks2 senza root, con l'autorizzazione chiesta da polkit, solo su dischi rimovibili e scrivibili. Il dialogo dice quali file system si possono creare e, per gli altri, il pacchetto `mkfs` da installare. Con ext4, Btrfs, XFS e F2FS la radice del nuovo file system diventa dell'utente.

Da una cartella o da un disco si apre anche lo **spazio occupato** in [Monarch](monarch.md#spazio-occupato).

## Indice dei documenti

L'indice (`corewm-index`) legge il testo dei documenti nelle cartelle scelte (di Default *Documenti* e *Scrivania*) e li rende cercabili per contenuto: testo e sorgenti, Markdown, HTML, PDF, OpenDocument, Office, EPUB e RTF. Per ogni file tiene tipo, lingua, parole più usate, **tag** e **argomenti** estratti in automatico, in locale, e i tag che aggiungi tu.

In Core:File:

- la **ricerca** trova anche per contenuto e tag, con la colonna *Contenuto* (tag ed estratto con le parole trovate);
- la scheda **Tag** delle Proprietà (anche *Tag…* dal menu, per più file) mostra tag tuoi, automatici, argomenti e nascosti, e aggiunge tag con i suggerimenti;
- la barra laterale elenca i tag più usati: un clic li cerca in tutto l'indice;
- *Opzioni → Indice dei documenti*: stato, cartelle, *Aggiorna ora* e aggiornamento automatico.

Nella ricerca: `#tag` o `tag:nome`, `type:pdf`, `type:code`, `in:CARTELLA`. L'aggiornamento automatico è il servizio `corewm-index serve` (inotify, a priorità bassa), che si attiva con `corewm-index service install`. I documenti trovati compaiono anche nella ricerca dell'anello.

## Da riga di comando

| Comando | Cosa fa |
| --- | --- |
| `corewm-file [CARTELLA \| HOST:/CARTELLA]` | apre Core:File lì |
| `corewm-file --open-with FILE [TIPO]` | sceglie l'applicazione con cui aprire un file |
| `corewm-file --extract …`, `--extract-here …`, `--extract-to …`, `--compress …` | le procedure degli archivi in una finestra piccola |
| `corewm-index status`, `update [--full]`, `search`, `tags`, `folder-add`, `service` | l'indice dei documenti |

## Pacchetti

`corewm-file`. Consigliati: `sshfs` e `bluez` (telefoni via Bluetooth), `acl`, `glib2` (gio, cestino), `poppler` (anteprima dei PDF), `gnupg` e `pinentry` (OpenPGP), `7zip`, `xz`, `zstd`, `bzip2` (archivi), `gvfs` con `gvfs-smb`, `gvfs-nfs` e `gvfs-fuse` (volumi di rete), `cifs-utils`, `nfs-utils` (Debian: `nfs-common`) e `polkit` (montaggi all'avvio del sistema), `open-iscsi` (Fedora: `iscsi-initiator-utils`), `gnome-keyring` (password salvate), `udisks2` (Dischi) e gli strumenti `mkfs` (`dosfstools`, `exfatprogs`, `ntfs-3g`, `e2fsprogs`, `btrfs-progs`, `xfsprogs`, `f2fs-tools`).
