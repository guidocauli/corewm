# Core:WM

**Core:WM** — Guido Cauli <guido.cauli@gmail.com>

Desktop tiling per Linux pensato per tecnici e sistemisti, con l'estetica di Next di Core:Hack. Licenza GPL-3.0; il tema di icone CoreHack Neon (`icone/CoreHack-Neon`) è sotto CC BY-SA 4.0.

Core:WM è fatto di tre parti: **ION** (`corewm-ion`), il compositore Wayland scritto da zero in Rust su Smithay; la **shell** in Quickshell (barra, anello, linguette, pannelli); **corewmctl**, il backend in Go che legge configurazione, host, temi e scenari. Si avvia da TTY o dai greeter (GDM, SDDM, LightDM, greetd) con la sessione **Core:WM**. Dalla 0.6 Sway non serve più.

## Novità della prossima versione

- **Sottobarra dei task** (Impostazioni → Barra → Task, menu della barra o `[bar] subbar = "on"`): task raggruppati per applicazione e, passando sopra un gruppo, le sue finestre in fila accanto alla barra, dalla più recente. Per i terminali si leggono utente, host e comando in esecuzione. Clic sul gruppo: l'ultima usata; rotella: una dopo l'altra. Bordo rosso se una finestra chiede attenzione, ambra con un host di produzione o una parola di `alert_words`
- Terminali con lo stesso titolo: la barra e le anteprime non li confondono più
- **Monarch, host remoti**: risorse, processi, servizi e sensori di un host dell'inventario via ssh, senza installare niente sull'host; azioni con `sudo`, conferma sugli host di produzione (`corewm-monarch --host NOME`)
- **Monarch, Log**: i log di più macchine insieme e in ordine di tempo, dal journal o da un file, con filtro immediato (anche regex), pausa, dettaglio e salvataggio
- Monarch nelle finestre strette: due caselle in alto al posto del menu
- **Stampanti, connessioni e driver** (Impostazioni → Stampanti): ogni stampante compare una volta sola con tutte le connessioni che accetta (IPP, IPP cifrato, JetDirect, LPD, USB, nome in rete), la consigliata per prima, e con i driver adatti al modello e alla connessione. I driver del database OpenPrinting si installano dalla pagina; si può usare anche un file PPD. *Connessione* cambia connessione e driver di una stampante già configurata, senza perdere coda e impostazioni. IPP Everywhere non viene più proposto con LPD, JetDirect e USB, dove non può funzionare
- Stampanti: con Avahi attivo la pagina poteva restare su «Nessuna stampante configurata», perché la lettura lenta di CUPS veniva interrotta e ricominciata ogni 4 secondi: corretto. La descrizione e il luogo in modifica non si cancellano più da soli
- Scanner: quelli di `sane-airscan` con spazi o parentesi nel nome (quasi tutti) davano «scanner non valido»: corretto
- **`corewm-optional` per Arch**: un metapacchetto che installa in un colpo solo tutte le dipendenze facoltative (`sudo pacman -S corewm-optional`)
- **Sfondi Neon** (Inti → Sfondi → Neon, `corewmctl wallpaper`): quattro trame di esagoni collegati (celle, rete, nodi, orizzonte) disegnate con i colori del tema alla risoluzione di ciascun monitor, 4K compreso; lato degli esagoni, luce e disegno a scelta. Sono immagini ferme: nessun carico a riposo
- **Volumi nella barra** (componente `volumes`): unità rimovibili, volumi di rete e dischi con lo spazio occupato; un clic li connette e li apre, il pulsante a destra smonta o espelle. Se un volume è in uso dice da quale programma (`corewmctl volumes`)
- **Core:File, volumi di rete**: connessione a SMB, NFS, SFTP e iSCSI per una volta sola, come segnalibro, da riconnettere all'accesso o da montare all'avvio del sistema. Un server che non risponde non ferma né l'accesso né l'avvio. Le password si possono salvare nel portachiavi
- **Core:Link, il telefono Android in Core:File via Bluetooth**: un'app per il telefono e Core:File lo monta come un volume, con copie, trascinamento, miniature delle foto e, a scelta, riconnessione automatica. Il canale è cifrato, ogni computer va consentito sul telefono e l'app non ha accesso a Internet
- **Bluetooth tutto dalla GUI**: codici da confrontare o da digitare, PIN e consensi compaiono in una finestra di Core:WM, anche quando l'abbinamento parte dal telefono (pulsante *Visibile* in Impostazioni → Bluetooth, per 3 minuti). La pagina riconosce il servizio non attivo o BlueZ mancante, con il pulsante per attivarlo o installarlo, e i casi del kernel aggiornato senza riavvio e del firmware mancante. `bluetoothctl` (`bluez-utils`) non serve più
- Bluetooth: un abbinamento riuscito con la connessione non riuscita risultava fallito: corretto. Se un abbinamento non viene conservato, ora lo dice
- Core:File: un telefono (o un volume sshfs) letto solo da Core:File si smonta subito, senza risultare «in uso da corewmctl»; le miniature in coda si fermano uscendo dalla cartella. Copie in corso e altri programmi lo tengono ancora montato
- Barra: le finestre delle app di Core:WM e delle Impostazioni hanno la propria icona, non quella di Quickshell
- Volumi nella barra: a volte un montaggio o uno smontaggio non aggiornava l'elenco: corretto. Se un volume cade (telefono lontano, server spento), i pannelli di Core:File che erano dentro tornano alla home
- Core:File: le miniature delle foto scattate in verticale erano coricate: corretto
- Impostazioni → Bluetooth: nelle finestre strette i pulsanti coprivano il nome del dispositivo: corretto
- **Aprire un file senza un'app** (`xdg-open`, `core-open`): con un MIDI o un altro tipo senza applicazione, il file finiva a Firefox, che lo ripassava al sistema aprendo schede all'infinito. Ora si apre con un'app che dichiara il tipo o, se non c'è, con la finestra di scelta (`corewm-file --open-with FILE`)
- Core:File: un volume SMB con l'utente nell'indirizzo risultava sempre scollegato, e la password chiesta da GVfs poteva finire nella risposta sbagliata: corretti
- **Core:view non apriva i file scelti con *Apri*** se stavano nella home (errore di stat o «I/O Error»): corretto, come il salvataggio e l'esportazione nella home. Si aprono anche i file passati come `file://` con accenti e simboli, le foto oltre i 64 megapixel e le cartelle con `#`, `%` o `?` nel nome, che risultavano vuote anche nella finestra di scelta dei file
- Core:view: su uno schermo scalato (1,25×, 1,5×, 2×) l'immagine modificata si salvava ingrandita: corretto. Esportare su un file esistente ora chiede conferma
- Core:view: barra che si adatta alla larghezza con il menu «…», pagine dei PDF centrate, recenti senza i file spariti, miniature in cache, aggiornamento quando il file cambia sul disco, errori in parole, copia locale dei file del telefono
- Core:Edit, Core:Calendar e Core:Zettel: anche loro aprono i `file://` con accenti e simboli
- Linguetta Audio più larga: la barra di scorrimento non copre più valori e pulsanti
- Barra: il pulsante del menu è un esagono vuoto con il bordo spesso e il prompt al centro, con il gradiente dei pulsanti; un'icona `bar-ring` personale resta al suo posto
- Finestre strette (una colonna di ION): in Core:File la barra laterale si apre sopra i file con il pulsante dedicato o F9 e i comandi che non ci stanno passano nel menu «…»; Core:Calendar mostra calendario o attività a tutta larghezza, con viste e ricerca nel menu; Inti impila sezioni, moduli e anteprima
- Core:File: pulsante per la barra laterale; nella barra di stato i testi non si sovrappongono più
- Giochi e macchine virtuali con il puntatore bloccato (SDL3, sdl2-compat, Xwayland): la visuale non seguiva il mouse, ora sì
- Un'app che confinava il puntatore alla propria finestra bloccava l'intera sessione: corretto
- Mouse condiviso da un altro computer: rispetta il puntatore bloccato o confinato e invia il moto relativo, come il mouse fisico
- Due finestre massimizzate sovrapposte, una affiancata e una fluttuante: aprendo un menu, una linguetta o un dialogo dalla finestra davanti compariva quella dietro. Ora l'ordine è quello d'uso
- **Salvare su un file esistente chiede conferma** nel selettore comune, quindi anche in Firefox e nelle altre app che lo usano attraverso il portale, e nelle esportazioni di Inti, Core:Calendar e Core:Project
- Core:File: *Sostituisci* tiene l'originale da parte finché la copia non è riuscita, un file copiato a metà non resta, e un file non può più sostituire sé stesso attraverso una cartella collegata (si perdeva)
- Le esportazioni di Core:Calendar e Core:Project scrivono il file per intero o per niente; Core:view mantiene permessi e collegamenti simbolici
- Aggiornare i pacchetti con le app aperte non mostra più «Config reload failed» e non le fa ripartire (in Core:Edit si poteva perdere il testo non salvato): la versione nuova vale dalla prossima apertura. La shell si ricarica una volta sola, ad aggiornamento finito
- **App di Core:WM su due console**: se un'app (Core:File, Core:Edit, Core:view, Core:Cal, Core:Project, Core:Zettel, Monarch, Inti, Core:handy) era aperta su un'altra console, avviarla apriva la finestra là. Ora ogni sessione ha la sua. Le preferenze delle finestre (`*-ui.json`) si scrivono solo per le chiavi cambiate, così due istanze non si cancellano recenti e firme a vicenda; le schede ricordate da Core:Edit restano quelle della prima istanza
- **Sottobarra dei task**: ogni finestra ha icona, titolo, miniatura, spazio, stato, CPU e memoria, senza passarci sopra; il menu (clic destro) si apre al puntatore, con *Chiudi* in fondo
- **Più monitor**: l'anello (Super), l'elenco delle app, la ricerca (Super+Spazio) e il menu di sessione si aprono sul monitor sotto il mouse. Anche Seraph segue il mouse, tenendo quello che si è già scritto
- Seraph con più monitor apriva una sessione di greetd per ogni monitor: ora una sola
- I menu della barra aperti accanto a un altro riquadro non restano più coperti
- Ricerca su schermi piccoli: i dettagli non finiscono più sotto i pulsanti
- **Pannello Audio**: larghezza regolabile trascinando il bordo sinistro (doppio clic: Default) e schermo intero con il pulsante o F11; largo, mostra due colonne. Quattro sezioni: dispositivi, mixer, equalizzatore, profili
- **Equalizzatore** a dieci bande con preset, curva trascinabile, preamplificazione automatica e curve proprie. Usa PipeWire (`filter-chain`), si applica a tutto l'audio dell'uscita Default e si ripristina all'accesso; `corewmctl audio eq`
- **Mixer** delle fonti: app in riproduzione e in registrazione con volume, muto e dispositivo di ciascuna
- **Profili audio**: dispositivi, volumi, schede ed equalizzatore salvati insieme; un profilo può applicarsi da sé quando la sua uscita viene collegata; `corewmctl audio profiles`
- Lettori multimediali: la barra di avanzamento non copre più i controlli; mostra i tempi e si trascina
- **Finestre di dialogo agganciate**: conferme, salvataggi e scelta dei file non entrano mai nel tiling e stanno in alto al centro della finestra che li ha aperti, che seguono quando si sposta, si ridimensiona, cambia spazio o si riduce. Trascinando un dialogo lo si sgancia; il pulsante ◇ lo riaggancia. In Impostazioni → Finestre → Comportamento (`dialogs = "free"`) si torna ai dialoghi al centro dello schermo. Vale anche per il selettore dei file aperto dalle app attraverso il portale
- **Impostazioni riorganizzate**: venti sezioni in quattro gruppi (Desktop, Dispositivi, Rete e host, Sistema), ognuna divisa in schede; la sezione Generale non c'è più e le sue voci stanno dove servono (Finestre, Barra, Aspetto, Schermi, Alimentazione, Scorciatoie). *Cerca un'impostazione* (Ctrl+F) trova ogni voce, apre la scheda giusta e la evidenzia; le voci compaiono anche nella ricerca di Super+Spazio. Ctrl+Tab cambia scheda, Ctrl+PagSu/PagGiù sezione
- **clipin** (anche `corewmctl clip`): da stdin agli appunti e viceversa, senza `wl-copy` né `xclip`. Parla da sé Wayland e X11; via SSH il testo arriva negli appunti del proprio computer attraverso il terminale (OSC 52); sui TTY senza grafica tiene appunti propri. Riconosce immagini, HTML e PDF, `--secret` tiene le password fuori dalla cronologia. È anche un eseguibile statico a sé (`make clipin`: amd64 e arm64), uguale per tutte le distribuzioni
- **Core:Zettel**: tag nella creazione di una nota, con suggerimenti; numeri di riga; cerca e sostituisci nella nota (Ctrl+F, Ctrl+H) con espressioni regolari complete e anteprima di ogni sostituzione. La ricerca in tutte le note passa a Ctrl+Maiusc+F. Le note lunghe non rallentano più: si colorano solo le righe visibili e l'anteprima si rifà a pezzi.

## Novità della 2026.12.20

- **Core:Edit, rotella e touchpad**: il testo non scorreva. Sotto Wayland Qt presenta anche la rotella del mouse come touchpad e l'editor ascoltava solo il mouse; lo stesso difetto è corretto in Core:view (PDF e immagini), nell'editor di Core:Zettel, nella vista delle attività e nell'anello.
- **Core:Edit, barra dei menu**: File, Modifica, Cerca, Vista, Formato, Linguaggio e ?, con le scorciatoie accanto alle voci (`F1` le elenca tutte); si usa anche da tastiera (`F10`, `Alt`+lettera). Menu contestuali sul testo e sulle schede. Nelle finestre strette i menu che non ci stanno vanno sotto «»».
- **Core:Edit, cerca e sostituisci** riscritto: espressioni regolari complete (lookahead e lookbehind, gruppi con nome, riferimenti, `\p{…}`, `(?i)`, `(?s)`, `(?x)`), e nel testo che sostituisce `$1`, `${nome}`, `$&`, `\n`, `\t`, `\U`, `\L`, `\u`, `\l`. Tutte le occorrenze si evidenziano mentre si scrive; di quella selezionata si vede com'è, come diventa e cosa hanno preso i gruppi. Sequenze `\n \t \xHH` anche senza espressioni, ricerca nella sola selezione, elenco delle occorrenze della scheda o di tutte le schede con il risultato della sostituzione. Un'espressione troppo pesante si ferma da sola senza bloccare la finestra.
- **Core:Edit, cerca nei file** (`Ctrl+Maiusc+F`): in una cartella, con filtri `*.go !*_test.go`; dall'elenco si va all'occorrenza e, con la sostituzione, si vede l'anteprima e si cambiano i file.
- **Apri e Salva con il selettore comune anche sugli host**: in Core:Edit il selettore dei file ha la scelta dell'host e ne sfoglia le cartelle (sftp), al posto del dialogo in cui scrivere il percorso. «Salva come» in una cartella della home falliva; ora chiede conferma prima di sostituire un file esistente. Nuovo «Salva una copia».
- **Core:Edit, schede**: si trascinano, si chiudono le altre o quelle a destra e a sinistra, si riapre l'ultima chiusa (`Ctrl+Maiusc+T`), `Alt+1…9`; all'avvio senza file si riaprono quelle dell'ultima volta (Vista → Riapri le schede all'avvio).
- **Core:Edit, a capo automatico** (Vista, `Alt+Z`): i numeri di riga, le evidenze, i segnalibri e i colori restano quelli delle righe del file. Fino a 2 MB.
- **Core:Edit, confronto fra due schede** (Strumenti → Confronta con, `Ctrl+Alt+D`): affiancate e tutte e due modificabili, con le differenze che si aggiornano mentre scrivi, le parole cambiate evidenziate, lo scorrimento allineato e le frecce per portare un blocco dall'altra parte. `F8` e `Maiusc+F8` vanno da una all'altra; si possono ignorare spazi e maiuscole.
- **Core:Edit, anteprima Markdown** (`Ctrl+Maiusc+V` affiancata, `Ctrl+Maiusc+M` da sola): segue l'editor, colora il codice, mostra tabelle, caselle, avvisi e immagini locali. Le immagini in rete non si scaricano.
- **Core:Edit, copia e incolla**: nel menu Modifica e nei menu contestuali del testo e dei campi di ricerca; senza selezione, copia e taglia valgono per la riga.
- **Core:Edit, righe e testo**: ordina, inverti, unisci, rimuovi duplicate e vuote, spazi a fine riga, tab e spazi, maiuscole e minuscole, editor di colonna (testo o numeri progressivi), segnalibri, parentesi corrispondente, parole uguali evidenziate, spazi e tab visibili.
- **Core:Edit, correzioni**: scrivere sulla riga più lunga di un file grande non rallenta più; l'ultima riga di un file senza colori della sintassi non si vedeva; una sostituzione o un Tab su una selezione si annullano con un solo `Ctrl+Z`; `Ctrl+H`, `Ctrl+F` e `Ctrl+L` nel selettore dei file aprivano la ricerca dell'editor; i messaggi di conferma stanno nelle finestre strette.
- **App grafiche dai terminali sganciabili**: con ptscry la shell riceveva l'ambiente dell'host di ptscry e non quello della sessione, senza `DISPLAY` e `WAYLAND_DISPLAY` (o con quelli di un login precedente): le app grafiche aperte dal terminale non trovavano il display e `corewmctl` non trovava ION. Ora ogni terminale nuovo ha l'ambiente della sessione grafica, compresi `PATH` e agente SSH. Con `allow_command = no` nel server ptscry resta l'ambiente di ptscry. Un terminale sganciato e riagganciato dopo un nuovo login tiene quello di prima; per aggiornarlo: `eval "$(corewmctl pty env)"`.
- **Due sessioni insieme**: ogni ION prenota il numero del suo display X (`$XDG_RUNTIME_DIR/corewm/x*.lock`), così due sessioni aperte nello stesso momento non usano lo stesso `DISPLAY` e le app X11 si aprono dove vengono lanciate. Il registro è uno per console (`session-tty2.log`, quello della sessione prima in `session-tty2.log.1`): prima l'avvio di una sessione cancellava quello dell'altra. `session.log` porta all'ultima avviata.

## Novità della 2026.12.19

- **Caratteri per zona** (Impostazioni → Aspetto → Caratteri, `corewmctl fonts …`, `[fonts]`): famiglia e corpo di titoli delle finestre, titoli e controlli, testo, barra e linguette, menu, notifiche, terminale, app GTK e GNOME (anche a larghezza fissa). Elenco delle famiglie installate scritte con il loro carattere, anteprima, effetto subito in shell, app e ION; le righe crescono con il testo. «Default» torna alla zona di base o al tema; le app GTK riprendono il carattere che avevano prima.
- **Testo nitido alle scale frazionarie** (125%, 150%, 175%): lì le aste di una lettera non sono larghe un numero intero di pixel, e il testo sembra poco definito. CoreHack Mono ha ora una versione disegnata sui pixel per ogni corpo (`share/corewm/griglia`): shell, app e titoli delle finestre la usano da soli, ogni lettera cade su un pixel intero e segue la scala del monitor anche mentre cambia. Con monitor a scale diverse le app seguono il loro monitor, la shell resta con il carattere normale. Gli altri font e il terminale non cambiano.
- **Morrigan 2026.12.3**: anche la sua interfaccia ha il testo nitido alle scale frazionarie.
- I colori della tavolozza cambiati con `corewmctl config-set theme_colors.…` arrivano subito anche a ION; nelle barre delle finestre i caratteri variabili hanno il peso normale.
- **Repository con un comando**: `curl -fsSL https://guidocauli.github.io/corewm/corewm-repo.sh | bash` (o `| zsh`) aggiunge il repository e la chiave ad APT, DNF o pacman; con `| bash -s -- --install` installa anche la suite. Chiede i privilegi da solo, legge le risposte dal terminale, e un download interrotto non esegue niente.

## Novità della 2026.12.18

- **Testo su HiDPI e 4K**: niente più frange colorate ai lati delle lettere e tratti disuguali alle scale frazionarie (1,25, 1,5…): la shell e le app disegnano il testo con FreeType in scala di grigi, alla misura fisica del monitor. CoreHack Mono 1.1 ha il tratto un po' più pieno e un **Bold** vero (prima il grassetto era simulato e quasi uguale al normale).
- **Barre di scorrimento** in tutte le finestre, i pannelli e gli elenchi che non ci stanno, della shell e delle app: si trascinano, e un clic fuori dal cursore porta lì. In Core:Edit e nelle immagini anche in orizzontale.
- **Touchpad**: tornando da «Bordo» a «Due dita» lo scorrimento restava bloccato, perché una voce riportata al default non si applicava. Lo stesso per tipo di clic, trascinamento e accelerazione. Un metodo che il touchpad non ha non lascia più senza scorrimento.
- **Impostazioni**: icone neon per tutte le sezioni (rete, bluetooth, sistema, aggiornamenti, stampanti, portachiavi, backup, accessibilità, ambienti, barra, spazi di lavoro), anche nel menu a sinistra.
- **App di partenza**: in una nuova installazione cartelle e archivi si aprono con Core:File, testo e codice con Core:Edit, immagini e PDF con Core:view, i calendari con Core:Cal; il monitor di sistema è Monarch e i preferiti sono le app di Core:WM. Le scelte dell'utente (`~/.config/mimeapps.list`) e i `corewm.toml` esistenti restano come sono.
- **Seraph dal pacchetto** diventa il greeter da solo se greetd ha ancora la configurazione della distribuzione (con copia in `config.toml.before-seraph`) e, se non c'è un altro display manager, greetd si abilita per l'avvio successivo. Un greeter già scelto non si tocca; togliendo `corewm-seraph` torna quello di prima.
- **Morrigan** nella suite segue la struttura della 2026.12.2: un solo comando `morrigan`, la parte grafica in `/usr/lib/morrigan`, le dipendenze grafiche complete.
- **Repository**: un pacchetto già pubblicato non cambia più a parità di nome (Morrigan e ptscry si rifacevano a ogni pubblicazione, e pacman trovava in cache una copia con un'altra firma: «invalid or corrupted package»). Nel manuale il passaggio dall'installatore ai pacchetti.

## Novità della 2026.12.17

- **Core:Edit**: una connessione ssh che cade durante il salvataggio, o un disco pieno, non lasciano più il file a metà.
- **Aggiornamenti e backup** continuano cambiando sezione o chiudendo le Impostazioni; un aggiornamento dei pacchetti arriva in fondo anche se la shell si ricarica (succede aggiornando `corewm`). Il gestore dei pacchetti è quello della distribuzione anche se ce n'è installato un altro.
- **Backup**: annullando non resta il blocco sul repository; un backup pianificato a batteria si rimanda finché torna la corrente (prima si saltava); i file non leggibili si segnalano; ripristino dei percorsi con `[`, `*` e `?`; il timer segue `corewmctl` quando passa ai pacchetti.
- **Registrazione dello schermo**: se wf-recorder si ferma da solo la registrazione si chiude e si segnala; una GIF non riuscita lascia il video; il video provvisorio non sta più in memoria.
- **Portachiavi**: una voce nuova non sostituisce più quella con lo stesso nome.
- **Accessibilità**: Ctrl+clic non aggancia più il modificatore con i tasti permanenti; nessun tasto bloccato accendendo o spegnendo i tasti lenti; al più due lampi al secondo; cursore e testo scelti fuori da Core:WM non si reimpostano.
- **Proxy**: i file con l'indirizzo (che può avere una password) sono leggibili solo dall'utente.
- Meno lavoro a riposo: la shell non avvia più un processo ogni 4 secondi per la registrazione.

## Novità della 2026.12.16

- **Repository firmato e `corewm-suite`**: https://guidocauli.github.io/corewm/ ha un repository APT, DNF e pacman (amd64 e arm64) firmato con la chiave `8AFCCEA31F7A420AA11AB89FE144AF3920548A09`; il metapacchetto `corewm-suite` installa tutti i componenti alla stessa versione, Morrigan e ptscry, e configura il repository, così la suite si aggiorna con il resto del sistema. Prima installazione: `corewm-repo.sh --install` (vedi «Installazione»). Il repository si rifà da solo dopo ogni release, e ogni giorno per le nuove release di Morrigan e ptscry (`.github/workflows/manuale.yml`, `pacchetti/repo/costruisci.sh`, `pacchetti/esterni.sh`); il manuale resta alla radice del sito.
- **Registrazione dello schermo** (Ctrl+Stamp, anello → *Registra lo schermo…*, `corewmctl record start …`): la stessa scelta delle schermate (area, finestra, schermo) con audio del sistema o del microfono, MP4, MKV o GIF, fotogrammi e conto alla rovescia; ● REC con il tempo nella barra (un clic ferma), anteprima del video finito che apre il file o la cartella.
- **Core:handy, gesti della mano con la webcam**: un'app a sé (`corewm-handy`, voce *Core:handy* nel menu) riconosce la mano in locale (MediaPipe) e trasforma i gesti in azioni. Ci si mette in ascolto con la mano aperta ferma; poi pollice in su o in giù, vittoria, pugno o corna fanno l'azione scelta; l'indice che punta a destra, sinistra, in su o in giù sposta il fuoco sulla finestra in quella direzione (tenuto, si ripete come un tasto); un colpo rapido della mano aperta di lato sfoglia le colonne, come per girare pagina, anche senza attivazione e anche se la webcam sfoca la mano a metà del colpo; un colpo rapido con indice e medio alzati (basta piegare il polso) porta la finestra nella colonna o nella riga accanto. La mano aperta che si avvicina alla webcam o se ne allontana fa la sua azione (Default: massimizza ed Exposé); con l'Exposé aperto l'indice e lo sfogliare si muovono fra le miniature per righe e colonne e la mano che si avvicina attiva la finestra scelta (azioni *Exposé: attiva la finestra scelta* ed *Exposé: chiudi* per gli altri gesti): conta la grandezza di tutta la mano insieme alla misura più lunga del palmo, così girare la mano sfogliando non scatta, e il palmo che intanto sale o scende non diventa uno sfogliare in alto o in basso. Nell'interfaccia: *Stato* (preparazione dell'ambiente con un pulsante, motore acceso o spento, webcam, che cosa vede in quel momento con l'anteprima), *Gesti* (una casella per ogni gesto, l'azione da un elenco o un comando, la ripetizione tenendo il gesto) e *Regolazioni* (tempi, sicurezza minima, fotogrammi al secondo, avvisi). Le modifiche valgono subito, anche a motore acceso. Il motore gira anche a interfaccia chiusa (`corewm-handy start|stop|toggle`, comodo su una scorciatoia); configurazione in `~/.config/corewm/handy.toml`, ambiente Python e modello (verificato con SHA-256) in `~/.local/share/corewm-handy`. La webcam integrata spenta dal firmware del portatile (tasto funzione, MSI Center) si riaccende da *Stato* o da sola all'avvio del motore, e si rispegne alla fine: dipende dal modello, per ora MSI (driver `msi-ec`) e Lenovo IdeaPad (`ideapad_laptop`); il permesso si dà una volta sola con `sudo corewm-handy power rule` (o il pulsante, con pkexec). L'anteprima è fluida e mostra la mano vista, il gesto con la sua sicurezza, l'ascolto e la barra dell'attivazione; sotto, il motivo per cui un gesto visto non fa l'azione (non in ascolto, gesto senza azione, azione non riuscita). Un fotogramma perso non interrompe più il gesto, e c'è l'opzione *Sempre in ascolto*. Gli spostamenti seguono il movimento e non la posizione: ogni colpo fa un'azione, il ritorno della mano non conta (si ripete il colpo senza tornare al centro), e con due mani in vista vale la più vicina alla webcam. La pagina *Taratura* guida in circa 40 secondi una sequenza di gesti (mano ferma, indice nelle quattro direzioni, colpi a destra e a sinistra, pugno, pollice, vittoria), registrata dal motore senza fare azioni, e misura sulla mano e sulla webcam di chi la usa le soglie di quiete, del colpo, dell'indice teso e della sicurezza; mostra quanto si riconosce passo per passo e le applica solo con *Applica* (anche da terminale: `corewm-handy calibrate`). Ha un'icona sua e un'icona nell'area di notifica (`corewm-handy-tray`, StatusNotifierItem: la barra di Core:WM, KDE, waybar e le altre) che cambia con lo stato (spento, acceso, in ascolto, azione non riuscita); il clic apre Core:handy, il clic centrale accende o spegne il motore, e il menu ha l'interruttore del motore, i gesti attivi, le regolazioni rapide (sempre in ascolto, movimenti senza attivazione, mano più vicina, webcam integrata, avvisi), le pagine dell'interfaccia e l'avvio con la sessione. Si attiva da *Regolazioni* o con `corewm-handy tray`; `corewm-handy --section calibration` apre direttamente una pagina.
- **Core:File, unità rimovibili**: i file system delle chiavette, dei dischi USB e dei dischi ottici compaiono tra i *Dispositivi* della barra laterale, montati o no: un clic monta e apre, il menu ha *Monta*, *Smonta*, *Espelli* e *Formatta…*. *Formatta…* (anche dalla vista Dischi, per una partizione o per il disco intero) crea FAT32, exFAT, NTFS, ext4, Btrfs, XFS o F2FS con un'etichetta; per il disco intero si sceglie la tabella delle partizioni (GPT, MBR o nessuna). Passa da udisks2 senza root (l'autorizzazione la chiede polkit), solo su dischi rimovibili e scrivibili, smontando prima i file system; per i file system ext4, Btrfs, XFS e F2FS la radice diventa dell'utente. Il dialogo dice quali file system si possono creare e, per gli altri, il pacchetto `mkfs` da installare; l'installatore e i pacchetti `corewm-file` li propongono.
- **Barra dei task, stati e funzioni nuove** (tasselli e icone grandi):
  - **non risponde**: ION manda un ping alle app ogni 3 s; senza risposta per 5 s il tassello diventa grigio con un avviso, e il menu offre per prima *Non risponde: forza chiusura*;
  - **attenzione**: bordo nel colore critico che si accende tre volte e poi resta;
  - **ambiente dell'host**: striscia in alto (esagono nelle icone grandi), così il bordo resta per finestra attiva e attenzione;
  - **spazio di lavoro**, in un esagonino, per le finestre che stanno in uno spazio non visibile su quel monitor;
  - piccole icone per **terminale sganciabile**, **audio** in riproduzione e **tastiera catturata**;
  - **avanzamento e contatori** che le app pubblicano (`com.canonical.Unity.LauncherEntry`: download, mail non lette);
  - **app in avvio**: un segnaposto finché non compare la finestra (al massimo 20 s); se l'app esce prima scrivendo un errore, le sue ultime righe in una notifica (l'uscita delle app avviate da Core:WM va nel journal, `corewmctl launch-log`);
  - **raggruppamento per host o per ambiente**, oltre che per app e categoria;
  - CPU e memoria del processo (figli compresi) nel suggerimento o nell'anteprima; nel menu *Termina*, *Forza chiusura*, *Processi in Monarch*, le azioni dell'app (`.desktop`) e i suoi file recenti;
  - **Mod+Ctrl+1…9** attiva l'N-esimo task (azioni `task-1`…`task-9` per le scorciatoie personali); la rotella su un gruppo passa da una sua finestra all'altra.
- **Core:view**, il visualizzatore sul modello di Anteprima di macOS (`corewm-view`, app a sé), primo passo: **immagini** — tutte quelle che legge Qt, GIF e WebP animate, e HEIC, AVIF, JPEG XL e RAW convertiti con libheif, libavif, libjxl, darktable, ImageMagick o dcraw se ci sono — adattate alla finestra o ingrandite sul puntatore con la rotella, ruotate e specchiate nella vista, scacchiera sotto la trasparenza, ← → per le altre immagini della cartella, Canc per il cestino; **PDF** con poppler: pagine una sotto l'altra disegnate alla larghezza che serve (solo quelle vicine, in cache), larghezza o pagina intera, **ricerca** in tutto il documento senza badare a maiuscole e accenti, **selezione del testo** trascinando e copia (Ctrl+C), **indice** dei segnalibri e **collegamenti** interni ed esterni (qpdf). Barra laterale con le miniature (pagine o immagini della cartella), **ispettore** con file, dimensioni, EXIF (con exiftool se c'è, altrimenti letti da sé) e posizione GPS sulla mappa, metadati dei PDF; **presentazione** a schermo intero (F5) con i comandi che compaiono muovendo il puntatore. Motore: `corewmctl view`.
- **Proxy di sistema** (Impostazioni → Rete, `corewmctl net proxy-set none|manual|auto`): manuale (HTTP, HTTPS, FTP, SOCKS, eccezioni) o automatico con un file PAC; vale per le app avviate da Core:WM anche nella sessione aperta, per le sessioni nuove (`~/.config/environment.d`), per i servizi utente e le attivazioni D-Bus, e per le app GNOME, Firefox e Chromium (gsettings `org.gnome.system.proxy`).
- **Sistema** (Impostazioni → Lingua e utenti, `corewmctl system …`): data e ora (fuso orario, sincronizzazione NTP, ora a mano), lingua e formati del sistema e tastiera del login (timedatectl e localectl), utenti (nuovi utenti, password, amministratore, nome completo, eliminazione con o senza la home); le operazioni sugli utenti chiedono l'autorizzazione con polkit (pkexec) e le password passano da stdin, mai sulla riga di comando.
- **Aggiornamenti e pacchetti** (Impostazioni → Aggiornamenti, `corewmctl pkg …`): aggiornamenti disponibili del sistema (pacman, apt, dnf, zypper), dell'AUR (paru o yay, aggiornato nel terminale) e di Flatpak, con le versioni; aggiornamento del sistema e degli indici con l'uscita del gestore dei pacchetti in diretta; ricerca nei repository e in Flatpak, installazione e rimozione; avviso di riavvio necessario. Controllo automatico ogni giorno con una notifica (`services.update_check = daily|off`). Su Arch l'aggiornamento è sempre completo (`pacman -Syu`); le operazioni di sistema chiedono l'autorizzazione con polkit.
- **Stampanti e scanner** (Impostazioni → Stampanti, `corewmctl print …`, `corewmctl scan …`): stampanti di CUPS con stato, motivo della sospensione e lavori; coda di stampa con titoli e Annulla; stampante e opzioni di default dell'utente (lpoptions: formato, fronte/retro, colore…); pagina di prova; sospendi e riprendi; descrizione e luogo; aggiungere una stampante dai dispositivi trovati (rete, USB) o da un indirizzo, con IPP Everywhere senza driver o con il driver cercato per marca e modello; scanner SANE (anche di rete con sane-airscan) con modo, risoluzione, sorgente (piano o alimentatore) e formato PDF, PNG, JPEG o TIFF, avanzamento e file in Immagini/Scansioni. Aggiungere, togliere e sospendere chiedono l'autorizzazione con polkit; l'installatore propone di abilitare `cups.socket` e `bluetooth.service` dove sono spenti.
- **Portachiavi** (Impostazioni → Portachiavi, `corewmctl pass …`, `corewmctl keys …`): password di `pass` con filtro, copia negli appunti (tolta dalla cronologia di cliphist e cancellata dopo 45 secondi), mostra (nascosta di nuovo dopo 30 secondi), rigenera, aggiungi (password scritta o generata, con utente e URL), rimuovi, sincronizzazione git e inizializzazione con una chiave GPG; chiavi GnuPG con impronta, scadenza e certificato di revoca: nuova coppia Ed25519/Cv25519, cerca e importa (WKD, keyserver), importa da file, esporta, copia la pubblica, cambia scadenza e passphrase, copia di sicurezza della segreta (0600), pubblica, certifica (firma locale), elimina; stato del servizio dei segreti (gnome-keyring, KeePassXC, KWallet). Le passphrase le chiede sempre pinentry.
- **Backup** (Impostazioni → Backup, `corewmctl backup …`): profili restic con repository (cartella o disco esterno, `sftp:`, `rest:`, `rclone:`, `s3:`…), password del repository in un file 0600 o in una voce di pass, cartelle ed esclusioni, conservazione (giornaliere, settimanali, mensili, annuali) e pianificazione giornaliera o settimanale con un timer utente di systemd (`corewm-backup@NOME.timer`, recupero dopo lo spegnimento, rimandato finché il portatile è a batteria, notifica se non riesce o se qualche file non si poteva leggere); esecuzione con avanzamento e Annulla; istantanee da sfogliare e ripristinare (tutto, una cartella o un file) sempre in una cartella nuova, mai sopra i file attuali; verifica e sblocco del repository.
- **Accessibilità** (Impostazioni → Accessibilità, `corewmctl a11y …`, `[accessibility]`): lente nel compositore attorno al puntatore (Mod+Alt++ / Mod+Alt+− / Mod+Alt+0, Mod+Alt+rotella; il puntatore indica sempre quello che c'è sotto); filtri colore su tutto lo schermo (scala di grigi, colori invertiti, correzione per protanopia, deuteranopia, tritanopia; con OpenGL uno shader, con pixman nella copia dell'ombra; Mod+Alt+C); dimensione del cursore (ION, GTK, Qt/X11); testo delle app (GTK `text-scaling-factor`, Qt con i DPI dei caratteri); scala dell'interfaccia; alto contrasto (tema Contrasto e GTK); animazioni ridotte; tasti permanenti, lenti e antirimbalzo in ION; tastiera a schermo della shell che non prende il fuoco (Mod+Alt+K; tasti come tasti fisici, con la mappa attiva); avviso visivo (lampo per il campanello delle app, xdg-system-bell, e per i suoni delle notifiche); lettore dello schermo Orca con AT-SPI (Mod+Alt+S), e i controlli della shell (pulsanti, campi, tendine) esposti con il loro nome.
- **Core:view, modifica** (pulsante *Modifica* o Ctrl+E; Ctrl+Z e Ctrl+Maiusc+Z annullano e ripetono, Ctrl+S salva). **Immagini**: ritaglio con le maniglie e i terzi, rotazione e specchio, regolazioni (luminosità, contrasto, saturazione), frecce, linee, rettangoli, ellissi (Maiusc: quadrato, cerchio, 45°), penna, evidenziatore, testo, **oscura** e **pixella** per le schermate da condividere; i segni si scelgono, si spostano e si cancellano; niente si scrive finché non si salva (sovrascrivere chiede conferma) o si esporta in PNG, JPEG o WebP con qualità e misura, o si copia negli appunti. **PDF** (su una copia di lavoro, con qpdf): pagine da ruotare, spostare, eliminare, estrarre in un altro file, inserire o unire da altri PDF (miniature con Ctrl+clic e Maiusc+clic); evidenzia, sottolinea e barra il testo selezionato, note, testo, forme, penna, **firma** disegnata e riusata, gomma per le annotazioni; **moduli** da compilare sulla pagina (testo, caselle, pulsanti radio, scelte, con gli aspetti rigenerati); **password** AES-256 da mettere o togliere, e i PDF protetti si aprono chiedendola (mai sulla riga di comando). Uscendo con modifiche si chiede se salvarle, anche quando la finestra si chiude. **Schermate**: l'avviso dopo la cattura ha *Annota*, che apre la schermata in Core:view già in modifica (`corewm-view --edit FILE`).
- **Core:Edit**, l'editor di testo (`corewm-edit`, app a sé): schede; colori della sintassi scritti da sé per shell, Python, Go, C/C++, Rust, JavaScript/QML, JSON, YAML, TOML, INI e unità systemd, file di configurazione (sshd_config, fstab, hosts, sudoers…), nginx, XML/HTML, Markdown, SQL, Dockerfile, Makefile, diff, log, Lua, Perl, PHP, riconosciuti da nome, percorso o `#!`; numeri di riga, barra dei menu, cerca e sostituisci con espressioni regolari complete e anteprima, cerca nei file, a capo automatico, confronto fra due schede, anteprima Markdown, segnalibri, operazioni sulle righe, vai alla riga, rientro con tab o spazi riconosciuto dal file, commenta (`Ctrl+/`), duplica, sposta e cancella righe. **File sugli host** (*Apri da host*, `corewm-edit --host HOST PERCORSO`, `sftp://`): si leggono e si salvano via ssh con gli host e le chiavi di Core:WM, niente da montare. Salvando si controlla che il file non sia cambiato nel frattempo (si può ricaricare o sovrascrivere); la copia completa va prima in un file temporaneo e poi sul file, che resta lo stesso (proprietario, permessi, ACL, SELinux). Un file locale cambiato da fuori si ricarica da solo se non ci sono modifiche; i file senza permesso si aprono e si salvano come amministratore (pkexec). Fine riga CRLF e Latin-1 restano com'erano. I colori si calcolano solo per le righe visibili (oltre i 2 MB niente colori) e il cursore non lampeggia: a editor fermo niente ridisegni. Da riga di comando: `corewmctl edit read|write|stat|list|find|search|diff`.
- **Impostazioni → Bluetooth** (BlueZ): adattatore acceso o spento; **dispositivi abbinati** con icona del tipo, batteria, *Connetti*/*Disconnetti*, *Si ricollega* (fiducia), *Uscita audio* per cuffie e altoparlanti connessi (l'uscita predefinita di PipeWire o PulseAudio), *Dimentica* con conferma; **ricerca** dei vicini (12 s, quelli senza nome a richiesta) e *Abbina*, che abbina, si fida e connette. L'agente conferma da solo le richieste dei telefoni e, per le tastiere, mostra il codice da digitare mentre aspetta. Da riga di comando: `corewmctl bt` (`corewmctl bluetooth` resta l'interruttore radio dei tasti Fn).
- **Impostazioni → Rete** (NetworkManager): stato di ogni dispositivo con indirizzi IPv4 e IPv6, gateway, DNS e MAC, con *Collega*/*Scollega*; **Wi‑Fi** acceso o spento, reti in vista con segnale, banda e sicurezza (prima quella in uso, poi le salvate), *Connetti* con la password chiesta sul posto (una rete salvata si riattiva da sola), rete nascosta, reti aziendali 802.1X segnalate; **connessioni salvate** con *Attiva*/*Disattiva*, *Automatica*, **IPv4 e DNS** (DHCP o manuale, con gli indirizzi di adesso proposti), *Dimentica* con conferma; **VPN** da file WireGuard (`.conf`) o OpenVPN (`.ovpn`). Un clic sull'icona della rete nella barra apre la pagina. La password va a nmcli in un file temporaneo leggibile solo dall'utente, mai sulla riga di comando (visibile in `/proc`). Da riga di comando: `corewmctl net`.
- **Chiusura con conferma**: chiudendo una finestra la richiesta arriva subito all'app e la finestra resta com'è: la domanda di conferma (lavori non salvati) compare sopra la finestra intera, non dopo che è sparita. La dissolvenza parte quando l'app si chiude davvero: ION prende un'istantanea del contenuto al momento della richiesta e la fa svanire al posto della finestra, con la sua barra. Se l'app non si chiude (conferma annullata) l'istantanea scade dopo due minuti.
- **Finestre più grandi della tessera**: una finestra che appena aperta dichiara una misura minima più grande della sua tessera (dialoghi GTK, zenity) nasce fluttuante al centro, larga e alta almeno quanto la sua misura minima, invece di restare tagliata con i pulsanti fuori. Vale solo all'apertura: le finestre già sistemate non saltano via quando le tessere si stringono.
- **Selettore di file: ricerca con glob e sottoalbero**: `Ctrl+F` o il pulsante ⌕ cercano per nome nella cartella aperta o, con *Sottocartelle*, in tutto il sottoalbero; i risultati arrivano mentre la ricerca va avanti, dai più vicini, con il percorso relativo, in tutte le viste. Più modelli separati da spazi (ne basta uno): testo semplice (il nome lo contiene), glob `*` `?` `[abc]` `[!abc]` `*.{png,jpg}`, percorsi con `/` e `**` (`src/**/*.go`, `**/test/*`), esclusioni con `!` (`*.go !*_test.go`), virgolette per i nomi con spazi. Maiuscole come fd: contano solo se la ricerca ne ha. I nascosti seguono `.*` (o si nominano: `.config/**/*.toml`); il tipo di file scelto filtra anche i risultati; al più 2000 risultati. Salvando, un risultato in una sottocartella porta in quella cartella. Esc torna alla cartella. Da riga di comando: `corewmctl find-files`. Corretto anche il percorso a briciole del selettore nella finestra a sé (`corewm-scegli`), che restava fermo a «/».
- **Selettore di file: lista, icone, colonne**: il selettore comune (Impostazioni, app della suite, portale dei file, `corewm-scegli`) mostra i file come lista, icone (con le miniature delle immagini) o colonne con dimensione, data di modifica e tipo; le colonne si ordinano con un clic sull'intestazione (un secondo clic inverte), nelle altre viste dall'elenco accanto al percorso (con ↓↑ per invertire). Vista e ordine restano quelli scelti l'ultima volta, in tutte le app (`~/.local/state/corewm/scelta-file.json`); `Ctrl+1/2/3` cambia vista.
- **Un solo inventario degli host, e gli ambienti**: le Impostazioni → Host e l'inventario di Monarch sono lo stesso componente (`InventarioHost.qml`): ricerca, filtri per stato, gruppo e ambiente, ordinamento, selezione multipla, modifica dei campi, nuovi host, elimina anche da `hosts.toml`; Monarch aggiunge la casella RexDesk. Con la finestra stretta i gruppi si aprono da un pulsante e il dettaglio prende il posto della tabella (*‹ Elenco* per tornare). Nuova sezione **Impostazioni → Host → Ambienti**: oltre a production e test si creano ambienti propri (staging, dr-site…) con etichetta, colore, **conferma prima di connettersi** dall'inventario ed evidenziazione delle barre del titolo; si rinominano (gli host li seguono) e si eliminano spostando gli host in un altro ambiente o lasciandoli senza. L'ambiente di un host si sceglie da un elenco, nell'inventario e nelle opzioni dell'host (`corewmctl envs`, `env-set`, `env-rename`, `env-del`).
- **Monarch, inventario rifatto**: a sinistra i gruppi con il conteggio (un clic filtra) e, se RexDesk è installato, la casella **RexDesk** con le sue connessioni ad albero (gruppi e sottogruppi come nella sua barra, preferiti, utente, porta e jump host ereditati dai gruppi; espandi/comprimi, ricerca). Al centro la tabella: filtri per stato (in linea, giù, manutenzione, non controllati) e ambiente, ordinamento per colonna, tempi di risposta, selezione multipla (Ctrl+clic, Maiuscole+clic, casella, Ctrl+A) con azioni sulla selezione (manutenzione sì/no, elimina); tasti: frecce, Invio connette, Canc elimina, Esc deseleziona. A destra l'host scelto con le azioni (connetti, SFTP, Morrigan, manutenzione, elimina) e i campi a sezioni, con Salva e Annulla solo se qualcosa è cambiato; *Nuovo host* apre lo stesso modulo vuoto. **Elimina** toglie gli host anche da `hosts.toml`, dopo una conferma: solo il loro testo (commenti attaccati compresi), con una copia in `hosts.toml.bak` (`corewmctl host-del NOME --all`). Una connessione di RexDesk si apre (ssh nel terminale, SFTP nel file manager, RDP/VNC/FTP in RexDesk) o si importa nell'inventario; le password restano nel portachiavi di RexDesk (`corewmctl rexdesk`).
- **Terminali sganciabili (ptscry)**: il terminale che apre Core:WM (Super+Invio, linguetta Terminale, anello) fa girare la shell in una sessione di [ptscry](https://github.com/guidocauli/ptscry); la finestra la mostra soltanto. *Sgancia dalla sessione* (menu della barra del titolo e del task) o il prefisso di ptscry seguito da `d` (Ctrl-B d) chiudono la finestra e lasciano il task in esecuzione; la linguetta Terminale elenca i task sganciati e li riaggancia in un terminale nuovo. Chiudere la finestra o scrivere `exit` chiude la sessione, come un terminale normale. L'host delle sessioni gira come servizio systemd dell'utente (`corewm-ptscry-host`), fuori dalla sessione grafica: logind non lo chiude all'uscita, e con il *linger* (`loginctl enable-linger`, proposto dalla linguetta) i task sganciati continuano anche dopo il logout e si riagganciano al login successivo (o da ssh con `ptscry attach`). Impostazioni → *Terminali sganciabili*: Personali (sessioni dell'utente, di partenza), Server (il server ptscry di sistema, con il suo audit) o Disattivo; senza ptscry il terminale è quello di sempre. Le app grafiche non si possono sganciare (su Wayland finiscono con il compositore): per quelle c'è «Salva la sessione». Con foot in modalità server (`footclient`) più finestre condividono un processo: lì si sgancia da tastiera. Da terminale: `corewmctl terminal`, `corewmctl pty list|attach|detach|kill|linger`. Le sessioni personali usano la configurazione di ptscry dell'utente (`~/.config/ptscry/local.conf`, la stessa dell'interfaccia di ptscry, creata se manca), non quella del server in `/etc/ptscry`; l'host gira come `corewm-ptscry-user`. Se la sessione non parte, il terminale apre comunque la shell normale con l'errore sopra e per 10 minuti i terminali nuovi non riprovano (`corewmctl pty list` dice perché).
- **Fine sessione con icone e salvataggio**: i pulsanti del menu di fine sessione hanno un'icona con il nome sotto (`session-lock`, `session-switch-user`, `session-exit`, `session-suspend`, `session-reboot`, `session-poweroff`, sostituibili in `~/.config/corewm/icone/`). «Salva la sessione» decide se al prossimo login si riaprono le finestre (app, sessioni ssh, spazi e monitor): vale per quella volta e di partenza segue *Finestre della sessione* nelle Impostazioni.
- **Core:File, dialoghi modali**: con un dialogo aperto la tastiera resta lì anche quando un pannello che si aggiorna chiede il fuoco: Esc chiude sempre il dialogo e i tasti non arrivano più ai file sotto. Con un dialogo sopra un altro (una conferma) la tastiera va a quello in cima e, alla chiusura, torna a quello sotto.
- **Touchpad spento con un mouse esterno**: nuova opzione in *Impostazioni → Tastiera e mouse*.
- **ION, scatti periodici**: gli eventi udev della GPU senza un cambio vero dei monitor (alcuni driver li mandano di continuo) non fanno più sondare tutte le porte video, che poteva fermare schermo e puntatore per decine di millisecondi. ION scrive nel registro (`~/.local/state/corewm/session.log`) ogni parte del ciclo che dura più di 40 ms («lento: …»); con `COREWM_DEBUG_PAUSE=1` segnala anche le pause del ciclo («pausa del ciclo: N ms»), comprese quelle che vengono da fuori (kernel, GPU).
- **Navigazione comune nella suite**: `Ctrl+K` apre *Vai a…* in Monarch, Core:File, Core:Cal, Core:Zettel, Core:Project, Inti e nelle Impostazioni (sezioni, viste, elementi e comandi di ogni app, cercati per parole; funziona anche da dentro i campi di testo); `Alt+←`/`Alt+→` e i tasti indietro/avanti del mouse ripercorrono la cronologia; le briciole mostrano dove ci si trova (pagine di Monarch, Inti e Impostazioni, nota di Core:Zettel, attività di Core:Project) e ogni pezzo riporta lì. Collegamenti tra le app: da Core:File lo spazio occupato di una cartella o di un disco in Monarch, da Core:Project la scadenza in Core:Cal, dalle Impostazioni le pagine corrispondenti di Inti e Monarch.
- **Monarch, spazio occupato (come gdu)**: da *Sistema → File system* un clic analizza lo spazio di un file system o di una cartella qualsiasi (`corewm-monarch space CARTELLA`): scansione parallela che non esce dal file system, cartelle ordinate per spazio su disco con le barre, file più grandi, filtro, apertura in Core:File e cancellazione con conferma (i totali si aggiornano da soli). Motore: `corewmctl monarch du-serve`.
- **Monarch, navigazione**: briciole in testa a ogni pagina con indietro e avanti (`Alt+←`, `Alt+→`), *Vai a…* (`Ctrl+K`) su sezioni, file system, processi, host e scenari; collegamenti tra le sezioni (dalla CPU e dalla memoria ai processi, da un processo al suo servizio systemd e da un servizio ai suoi processi).
- **Selettore di file comune, per tutte le app**: luoghi a sinistra (home, cartelle dell'utente, segnalibri GTK, dischi montati e di rete, radice), percorso a briciole con indietro e avanti, file nascosti (`Ctrl+H`), percorso da scrivere (`Ctrl+L`), tipi di file, scelta di più file (`Ctrl`/`Maiusc`+clic, `Ctrl+A`) e un vero «Salva come» con il nome del file. Le altre app della sessione (Firefox, GTK, Qt, Electron) lo usano attraverso xdg-desktop-portal: `corewmctl portal` è il backend `org.freedesktop.impl.portal.FileChooser` (installato da `make install-session`, con quello GTK di riserva). Per gli script: `corewmctl choose [--folder|--save NOME] [--multiple] [--filter "Immagini:*.png,*.jpg"]` scrive i percorsi scelti, uno per riga.
- **Sostituire in Core:File (estrazione e copia)**: con «Sostituisci» le cartelle che hanno lo stesso nome vengono sostituite per intero da quelle che arrivano, come i file, anche quando l'archivio ha una cartella sua (prima finiva in «nome (2)») e anche tra un file e una cartella con lo stesso nome. Se nella cartella di arrivo ci sono già file o cartelle che verrebbero sostituiti, un avviso li elenca e chiede conferma. Una copia non sostituisce mai la cartella che contiene ciò che si copia.
- **Grafo di Core:Zettel**: zoom fluido, con una breve animazione dell'immagine già disegnata e un solo ridisegno a rotella ferma; niente più accumulo di trasformazioni sull'immagine, e lo zoom indietro si ferma a un quarto della vista d'insieme.

## Novità della 2026.12.15

- **Core:Project, progetti e attività** (`corewm-project`, motore `corewm-proj`): un'app a sé, come Core:Cal e Core:Zettel, per organizzare in locale il lavoro di una o poche persone; funziona anche senza Core:WM (`make install-project`). Prima fase:
  - **viste personali**: Raccolta (ciò che si cattura senza progetto), Oggi, Settimana, In ritardo, Tutte le aperte, con i conteggi; ricerca e filtro per tag;
  - **cattura veloce** dal campo in alto (`Ctrl+N`), anche con tag, priorità e scadenza nel testo: `Chiamare il fornitore #lavoro !2 @ven` (`@oggi`, `@domani`, `@lun…@dom`, `@2026-12-31`); da fuori con `corewm-project --capture TESTO` o `corewm-proj add`;
  - **progetti** con colore, stato (attivo, in pausa, chiuso, archiviato), date e avanzamento; **albero delle attività (WBS)** con numerazione 1, 1.1, 1.2…, rami da piegare, rientri da tastiera (`Tab`/`Maiusc+Tab`, `Alt+↑↓`), avanzamento e ore sommati dalle sotto-attività (pesati con la stima);
  - **bacheca** per stato (da fare, in corso, in attesa, chiuse) con le schede da trascinare;
  - **dettaglio** dell'attività: stato, priorità, progetto, inizio e scadenza (anche `oggi`, `+3`, `25/12`), ricorrenza (ogni giorno, settimana, due settimane, mese, anno: chiudendola torna da fare con la data successiva), stima, tag, avanzamento, note, sotto-attività, **dipendenze** FS/SS/FF/SF (senza cicli; le attività bloccate sono segnate) e **ore lavorate** inserite a mano;
  - **scadenze in Core:Cal**: le attività con una scadenza compaiono come attività nel calendario di sola lettura «Core:Project», aggiornato da sé;
  - **importazione ed esportazione**: JSON di tutto l'archivio (reimportato si unisce senza doppioni: vince la modifica più recente) e CSV delle attività (anche da un foglio di calcolo, colonne in inglese o in italiano, separate da virgole o punti e virgola);
  - i dati stanno in un database SQLite locale (`~/.local/share/corewm/project/progetti.db`), con un registro delle modifiche e ID univoci, pronti per la sincronia tra poche persone delle fasi successive (dossier di documenti, report, grafici, schemi, cartelle e servizi remoti).
- **Finestre massimizzate ridimensionabili da tastiera**: in tiling, `Super+R`, `Super+−/+`, `Super+Shift+−/+` e `Super+Shift+M` su una finestra massimizzata la riportano nella sua colonna (o nella pila) e applicano subito la misura nuova; prima la finestra restava a tutto schermo e la scorciatoia non si vedeva. Le fluttuanti e lo schermo intero restano come sono.
- **Notifiche copiabili**: nella linguetta Notifiche ogni notifica ha il pulsante ⧉ (o il clic destro) che la copia negli appunti: app, titolo e testo.
- **Correzioni**: Core:Project non lega con una dipendenza un'attività alla sua madre o alle sue sotto-attività (la madre finisce con loro); il calendario «Core:Project» in Core:Cal nasce con la prima scadenza; le azioni con sudo di Core:File, eseguite da root, partono senza sudo.
- **Azioni personalizzate (Core:File)**: voci del menu dei file per certi tipi (nomi con `*` e `?`, o tipi MIME), con un comando e i segnaposto `{file}`, `{files}`, `{dir}`, `{name}`. Con «Con sudo» la password si chiede in una finestra di Core:File e va solo a sudo; l'uscita del comando si segue in una finestra, con Annulla. Di serie, secondo la distribuzione: **installare o aggiornare un pacchetto** `.pkg.tar.zst` (Arch, `pacman -U`), `.deb` (Debian e Ubuntu, `apt-get install`), `.rpm` (Fedora e RHEL, `dnf install`; openSUSE, `zypper`), un `.flatpakref` (Flatpak, per l'utente) e **rendere eseguibile** un AppImage. Si aggiungono, cambiano, disattivano e ripristinano da Opzioni → Azioni personalizzate, oppure in `~/.config/corewm/file-actions.toml`.
- **Manuale online e tutorial**: struttura del manuale (tutorial in otto lezioni, guida, app, riferimento) in `manuale/`, pubblicato su GitHub Pages (https://guidocauli.github.io/corewm/) a ogni modifica; il progetto (sito, PDF, manuale nelle app, schermate automatiche) è in `manuale/LEGGIMI.md`.
- **Pacchetti delle distribuzioni, uno per componente**: `.deb`, `.rpm` e Arch `.pkg.tar.zst` per amd64 e arm64 (`corewm-common`, `corewm`, `corewm-file`, `corewm-cal`, `corewm-zettel`, `corewm-project`, `corewm-edit`, `corewm-view`, `corewm-seraph`), con le dipendenze di esecuzione di ogni famiglia di distribuzioni; li compila la release su GitHub, a mano `make pacchetti`. Vedi «Installazione».
- **Archivi da altre app e da xdg (Core:File)**: comprimere ed estrarre si richiama dal terminale o da un altro programma, con la procedura di Core:File in una finestra piccola (non il file manager), l'avanzamento e, alla fine, «Apri la cartella» (la cartella estratta, o quella dell'archivio con l'archivio scelto):
  - `corewm-file --extract FILE…`: la procedura di estrazione (contenuto, cartella di arrivo, cartella col nome dell'archivio, file già presenti, password);
  - `corewm-file --extract-here FILE…`: subito, accanto all'archivio (in una cartella col suo nome, se non ne ha già una sola); se l'archivio è cifrato si apre la procedura per la password;
  - `corewm-file --extract-to CARTELLA FILE…`: la procedura con la cartella di arrivo già scritta;
  - `corewm-file --compress FILE…`: la procedura di creazione (nome, formato, livello, volumi, password).
  Accettano anche gli URI `file://`. Con Core:File già aperto la finestra nasce nello stesso processo (`qs ipc call file archive MODO PERCORSI CARTELLA`, i percorsi uno per riga).
  **Core:File Archivi** (`corewm-file-archive.desktop`) è il programma xdg per gli archivi: zip, 7z, rar, tar con ogni compressione, gz, bz2, xz, zst, lz, lzma, cab, iso. Compare fra le app dei tipi di archivio (Apri con, Impostazioni → Applicazioni → App Default → Archivi, `xdg-mime`): aprire un archivio mostra la procedura di estrazione; l'azione «Estrai qui» estrae subito.

## Novità della 2026.12.14

- **Numerazione per data**: dopo la 0.13.0 le versioni sono `ANNO.MESE.NUMERO` (tag `v2026.12.14`), come Morrigan.
- **Correzioni (Core:File)**:
  - **Estrazione** rifatta: ogni archivio si estrae prima in una cartella provvisoria nella destinazione, poi si sposta, così i file già presenti si trattano allo stesso modo con ogni formato. «Rinomina i nuovi» dà `nome (2)` (prima 7-Zip scriveva `nome_1` e con i tar i file nuovi non arrivavano affatto); «Salta» e «Sostituisci» uniscono le cartelle. Un'estrazione annullata o fallita non lascia mezzi file. Si estraggono anche i file compressi da soli (`.gz`, `.bz2`, `.xz`, `.zst`, `.lz`, `.lzma`).
  - **Elenchi che sparivano**: dopo che una cartella cambiava, l'elenco poteva restare vuoto pur avendo i file, perché la vista si spostava fuori dal contenuto (non teneva conto dell'origine della lista). Le letture della cartella in parallelo non si sovrascrivono più con una risposta vecchia; un errore passato se ne va da solo; se il motore dei file cade e riparte, le cartelle aperte si rileggono; un errore in un lavoro non fa più cadere il motore.

- **Pacchetti con i binari per linux-amd64 e linux-arm64**: le release su GitHub si compilano da sole (GitHub Actions, a ogni tag) e hanno i pacchetti con corewmctl, corewm-index, corewm-cal, corewm-zk e ION già compilati; l'installatore li riconosce e non chiede né Go né Rust. `make dist-bin` fa lo stesso pacchetto per la macchina su cui si è. Vedi «Installazione».
- **«Sfoglia…» per tutti i percorsi**: in Core:WM e nelle sue app ogni percorso si sceglie con il selettore comune, oltre che scrivendolo. Il selettore ora sceglie anche le cartelle e dove salvare un file (resta il nome scritto); il nuovo campo comune `CampoPercorso` lo porta con sé. Dove: cartella delle note della linguetta Note, cartelle dell'indice dei documenti, destinazione di archivi e cifratura PGP e file della chiave SSH dei montaggi (Core:File), file da importare ed esportare (Core:Cal), cartella delle note e sottocartelle (Core:Zettel), cartella degli sfondi a rotazione e destinazione dei temi esportati (Inti); chiavi SSH, sfondi, suoni e temi da importare l'avevano già.
- **Correzione**: il suggerimento degli spazi nella barra e il riepilogo dei tasti dell'installatore indicavano ancora `Super+Q W E A S D`; ora `Super+1…7`, `Super+Esc` e `Super+Q`.

- **Scorciatoie degli spazi riviste**:
  - **`Super+Q` chiude la finestra attiva** (resta anche `Super+Shift+X`).
  - **`Super+Esc` apre il nido degli spazi** (stabile: clic, 1…7 o frecce e Invio). Con la tastiera catturata da una VM, un RDP o un VNC, o con il puntatore bloccato o preso dalla condivisione, `Super+Esc` li rilascia come prima; la tastiera si ricattura con un clic nella finestra.
  - Tolte le scorciatoie `Super+Q W E / A S D` (spazio accanto nel nido d'ape, con Shift la finestra): restano `Super+1…7` e `Super+Shift+1…7`.
  - Super premuto e rilasciato apre l'anello come sempre.
- **Tasto centrale**: il nido si apre solo con la pressione prolungata (450 ms), anche sullo sfondo e con Super (prima lì si apriva subito alla pressione). Un clic breve resta dell'app (incolla); anche un trascinamento partito prima del tempo torna all'app (scorrimento automatico, pan nei programmi di grafica), invece di aprire il nido. Tenuto e rilasciato senza spostarsi si resta dove si è: prima si andava nello spazio il cui esagono capitava sotto il puntatore.
- **CoreHack Mono aggiornato** da Core:Hack: S, s, 5, 8 e le lettere con la S (Ş ş Ś ś Š š) rifiniti; la S non si confonde più con il 5.
- **Core:File, montaggi SFTP con chiave SSH specifica**: vedi sotto (Host e montaggi).
- **Core:Index, l'indice dei documenti** (`corewm-index`): legge il testo dei documenti nelle cartelle scelte (di default Documenti e Scrivania) e li rende cercabili per contenuto, come Spotlight. Per ogni file tiene tipo MIME, lingua, parole più usate, tag e argomenti estratti in automatico, e i tag dell'utente.
  - **Formati**: testo e sorgenti, Markdown, HTML, PDF (con `pdftotext` di poppler), OpenDocument (odt, ods, odp), Office (docx, xlsx, pptx), EPUB, RTF. Gli altri file (immagini, audio, archivi…) si trovano per nome, cartella e tipo.
  - **Tag automatici**, in locale e senza modelli: le parole con il TF-IDF più alto. Titolo, intestazioni e nome del file pesano di più, singolare e plurale si uniscono, e le parole comuni a più di metà dei documenti non diventano tag. Per i sorgenti i tag vengono dai commenti.
  - **Argomenti**: frasi chiave di 2-3 parole che tornano nel testo, le parole chiave dei metadati (PDF, Office) e il linguaggio dei sorgenti. Le frasi presenti in oltre il 15% dei documenti sono formulario e non si tengono.
  - **Tag dell'utente**: si aggiungono, si tolgono e si nascondono quelli automatici. Restano quando il file cambia o viene spostato o rinominato.
  - **Ricerca**: con prefisso e senza accenti ("citta" trova "città"), ordinata per rilevanza (il nome e i tag pesano più del testo), con estratto. Filtri: `#tag` o `tag:nome`, `type:pdf|text|code|office|image…`, `in:CARTELLA`.
  - **Aggiornamento**: incrementale (solo i file nuovi o cambiati), oppure il servizio `corewm-index serve` con inotify, che indicizza i cambi dopo 2 s e segue spostamenti e cartelle nuove. Lavora a priorità bassa (nice 15, disco idle) e fa una scansione completa ogni 6 ore. `corewm-index service install` lo attiva come servizio utente systemd.
  - L'indice è in SQLite con FTS5 (`~/.local/share/corewm/index.db`), le cartelle in `~/.config/corewm/index.toml`. Riga di comando: `status`, `update [--full]`, `search`, `info`, `tags`, `tag-add`, `tag-remove`, `tag-restore`, `folder-add`, `folder-remove`, `service`.
  - **In Core:File**:
    - la ricerca trova anche per contenuto e tag, con una colonna "Contenuto" (tag ed estratto con le parole trovate);
    - la scheda **Tag** delle Proprietà (anche dal menu contestuale «Tag…», anche per più file) mostra tag dell'utente, automatici, argomenti, nascosti e parole più usate, e aggiunge tag con suggerimenti;
    - la barra laterale elenca i tag più usati (un clic li cerca in tutto l'indice);
    - nelle Opzioni c'è la sezione **Indice dei documenti**: stato, cartelle, «Aggiorna ora», aggiornamento automatico.
  - **Nella ricerca di Core:WM** (Super+Spazio, anello) compaiono i documenti trovati per contenuto o #tag, con tag ed estratto.
  - Prima indicizzazione: circa 1500 file e 4 milioni di parole in 10 s. Un aggiornamento senza cambi richiede 0,2 s, e a riposo il servizio non consuma CPU.
- **Core:Cal, calendario, attività e promemoria** (`corewm-calendar`, motore `corewm-cal`): un'app a sé, come Core:File, che funziona anche senza Core:WM (`make install-cal`).
  - **Offline-first**: ogni calendario è una cartella con un `.ics` per elemento (`~/.local/share/corewm/calendars`, lo stesso formato *vdir* di khal, todoman e vdirsyncer). Si lavora senza rete; le modifiche si inviano alla sincronia successiva. Se lo stesso elemento cambia sia qui sia sul server vince il server, e la copia locale resta in `.conflitti/`.
  - **Calendari online**: basta l'indirizzo email. Gmail e Google Workspace (Calendar e Tasks) e Outlook.com, Hotmail, Live e Microsoft 365 (calendari e To Do, via Microsoft Graph) si collegano con l'accesso dal browser (OAuth con PKCE: la password non passa da Core:Cal); i domini propri si riconoscono dai server di posta (MX) o, per Microsoft 365, dal servizio pubblico di accesso di Microsoft (così anche gli enti con la posta filtrata, come il CNR). iCloud, Fastmail, Yahoo, GMX, Posteo, mailbox.org e i server CalDAV (Nextcloud, Radicale…; basta il dominio, il calendario si trova da sé) con la password, meglio una password per le app. Per Microsoft c'è anche l'accesso con codice, da un altro dispositivo. Abbonamenti `.ics`/`webcal://` in sola lettura. Le password e i token vanno nel portachiavi (Secret Service, `secret-tool`); senza portachiavi in un file leggibile solo dall'utente. In alternativa `password_command` (`pass`, `gopass`…).
  - **Formati**: iCalendar `.ics` (importa ed esporta, con fusi orari, ricorrenze, eccezioni e promemoria; le proprietà che non conosce restano com'erano), todo.txt, CSV (Outlook, Google, fogli di calcolo; intestazioni in italiano o inglese), Markdown (anche le attività di Obsidian con 📅 ⏫) e Org-mode (TODO/DONE, SCHEDULED, DEADLINE). Un file `.ics` aperto con Core:Cal si importa.
  - **L'app**: viste mese, settimana, giorno e agenda; attività a destra con aggiunta veloce, scadenze, priorità e completamento; mese piccolo e calendari (mostra/nascondi, nome, colore) a sinistra. Nella settimana e nel giorno gli eventi si spostano trascinandoli (15 minuti per passo, da un giorno all'altro) e si allungano dal bordo in basso. Ripetizioni (ogni giorno, settimana, giorni feriali, mese, anno o una RRULE qualunque); per un'occorrenza si sceglie se cambiarla da sola o con tutta la serie. Un'attività che si ripete, completata, passa alla scadenza successiva e si chiude dopo l'ultima. Ricerca in tutti i calendari. Il pannello delle attività si chiude (resta una linguetta sul bordo con quante sono) e si allarga trascinandone il bordo; la barra laterale si nasconde con ◧. La finestra si adatta a ogni misura: con poco spazio le viste e i pulsanti si accorciano, i riquadri del mese mostrano solo i titoli e, piccolissimi, un puntino per evento. Disposizione salvata in `~/.config/corewm/calendar-ui.json`. Tasti: ←/→, T oggi, M/S/G/A viste, N nuovo evento, Ctrl+F cerca, Ctrl+R sincronizza, Ctrl+T attività, Ctrl+B barra laterale.
  - **Promemoria**: il servizio `corewm-cal serve` manda le notifiche (con «Apri», «Rimanda 10 min», «Fatto») e sincronizza gli account a intervalli (15 minuti; 6 ore per gli abbonamenti). In Core:WM lo avvia la shell; altrimenti `corewm-cal service install` (servizio utente systemd) o il pulsante dell'app. È uno solo anche se avviato più volte e a riposo non consuma CPU.
  - **In Core:WM**: un clic sull'orologio della barra apre la linguetta **Calendario** (mese con i giorni impegnati, eventi di oggi e dei due giorni dopo, attività da fare); la ricerca (Super+Spazio) trova anche eventi e attività.
  - Riga di comando per script e altri programmi, con `--json`: `events`, `todos`, `agenda`, `add`, `todo`, `save`, `delete`, `complete`, `search`, `import`, `export`, `calendars`, `accounts`, `account-add`, `login`, `sync`, `serve`, `service`.
- **Core:Zettel, note Zettelkasten** (`corewm-zettel`, motore `corewm-zk`): un'app a sé, come Core:Cal, che funziona anche senza Core:WM (`make install-zettel`).
  - **Formato**: una cartella di note Markdown, anche con sottocartelle, compatibile con [zettelnote](https://github.com/guidocauli/zettelnote) e con Obsidian. Il titolo è `title:` nel frontmatter, o il primo `# Titolo`, o il nome del file. I collegamenti sono `[[Nota]]`, `[[Nota|testo]]`, `[[Nota#Sezione]]`, `![[Nota]]` (incorporata) e `[testo](nota.md)`. I tag sono `#tag`, anche annidati (`#progetto/analisi`), e `tags:` nel frontmatter; gli alias sono `aliases:`. Un collegamento trova la nota per nome del file, percorso, titolo o alias; con due file dallo stesso nome vince quello nella stessa cartella. Le cartelle nascoste (`.obsidian`, `.git`, `.trash`) e il codice (blocchi e `in linea`) non contano.
  - **Editor**: Markdown con i colori (titoli, collegamenti, quelli rotti in arancio, tag, codice, frontmatter) e l'anteprima accanto, sotto o da sola (Ctrl+E). Scrivendo `[[` o `#` compaiono le note e i tag (Ctrl+Spazio li chiama anche dopo). Ctrl+clic o Ctrl+Invio segue un collegamento, e se la nota non c'è la crea. Invio continua gli elenchi e Tab rientra. Salvataggio automatico poco dopo l'ultima modifica, in modo atomico. Se un altro programma cambia la nota mentre la si modifica, si sceglie fra Ricarica e Sovrascrivi; cambiando nota, le modifiche finiscono in una «copia in conflitto».
  - **Collegamenti**: a destra il grafo locale (1 o 2 passi), i backlink con la riga che li contiene, i collegamenti in uscita (quelli rotti si creano con un clic) e le **menzioni non collegate**, cioè le note che nominano questa per titolo, nome o alias senza un collegamento: «Collega» le trasforma in `[[…]]`.
  - **Rinomina sicura** (F2 o clic sul titolo): cambiano titolo e nome del file (anche la cartella), e tutti i collegamenti `[[…]]` e Markdown che portavano alla nota si riscrivono in tutte le note. Quelli che usano un alias restano com'erano, perché l'alias vale ancora. Il codice non si tocca.
  - **Grafo** (Ctrl+G): tutto il vault, disposto da `corewm-zk` (Fruchterman-Reingold, posizioni stabili fra un aggiornamento e l'altro); l'app lo disegna soltanto. Trascinare sposta l'immagine già disegnata, la rotella ingrandisce, il puntatore su una nota mette in luce i vicini, un clic la apre. Si filtra per tag e mostra le orfane a richiesta. A riposo nessun ridisegno: anche il cursore dell'editor non lampeggia.
  - **Scoprire**: ricerca nel titolo e nel testo con le righe trovate (`#tag` filtra), tag annidati con il conteggio, note orfane, collegamenti rotti, note senza tag; salto rapido (Ctrl+O) che crea la nota se non c'è.
  - La cartella si sceglie dall'app («Cartella delle note…», anche con «Sfoglia…», il selettore comune di Core:WM, che ora sceglie anche le cartelle; lo stesso per la sottocartella di una nota nuova o rinominata): un vault di Obsidian o la cartella di zettelnote vanno bene così come sono. I nuovi file prendono il nome dal titolo (`Teoria dei grafi.md`, come Obsidian) o lo slug (`teoria-dei-grafi.md`, come zettelnote). Le note eliminate vanno in `.trash/`. I file cambiati da fuori si rileggono subito (inotify).
  - Riga di comando, con `--json`: `list`, `show`, `path`, `new`, `rename`, `delete`, `search`, `tags`, `links`, `backlinks`, `mentions`, `check`, `graph` (anche in formato Graphviz DOT).
- **Correzione (Core:File)**: passando ai risultati di una ricerca, le righe che sparivano scrivevano avvisi nel registro («Unable to assign undefined»).
- **Applicazione per tipo (Core:File)**: dal menu contestuale di uno o più file dello stesso tipo, o da «Apri con» → «Altra applicazione…», si sceglie l'applicazione che apre quel tipo MIME. La finestra mostra la descrizione del tipo, la scelta attuale e i tipi padre.
  - **Compatibili secondo xdg**: le app che dichiarano il tipo, quelle associate (`[Added Associations]`), quelle con un jolly (`image/*`) e quelle di un tipo padre di shared-mime-info (`text/x-python` → `text/plain`), meno le `[Removed Associations]`. Ogni app dice perché è compatibile.
  - **Tutte le applicazioni**: a richiesta anche le altre app installate. Un'app che non dichiara il tipo viene anche associata, così la vedono xdg-mime e GIO.
  - **Applicazioni custom**: nome, comando (`%f`, `%F`, `%u`; senza codici il file va in fondo) e terminale. Il comando deve esistere. Diventa un `.desktop` utente (`~/.local/share/applications/corewm-custom-*.desktop`) associato al tipo; lo stesso comando per un altro tipo riusa la stessa app. Si toglie con la ✕, che cancella anche le sue associazioni.
  - Ricerca, frecce, Invio (assegna), «Apri una volta», «Rimuovi default».
  - Anche «Apri con» elenca ora le app compatibili per tipo padre e jolly.
  - Una scelta vecchia in `~/.config/corewm-mimeapps.list`, che ha la precedenza su `mimeapps.list`, non nasconde più quella nuova.
  - Nuovi comandi: `corewmctl default-get TIPO --all`, `app-custom TIPO COMANDO [--name NOME] [--terminal] [--default]`, `app-custom-remove ID`.
- **Core:File da solo** (`make install-file`): si installa senza la shell, ION e la sessione di Core:WM, con il solo `corewmctl` come motore. Senza configurazione di Core:WM ha comunque il tema di default (Next) e il carattere CoreHack Mono, di cui porta una copia caricata da sé. Il tema di icone di Core:WM si usa solo se è installato, altrimenti quello di GTK; prima Core:File chiedeva CoreHack-Neon anche quando mancava e restava senza icone.
- **Correzione**: nei menu contestuali di Core:File i titoli di sezione lunghi («Archivi e cifratura») erano tagliati.

- **Morrigan dall'installatore**: `./install.sh` propone di scaricare da GitHub, compilare e installare l'ultima versione di Morrigan (`--morrigan` senza chiedere, `--no-morrigan` mai); `--update` lo aggiorna se c'è già. Prove in `tests/morrigan.sh` (`make test`; con `MORRIGAN_RETE=1` anche l'installazione vera).
- **Morrigan è un programma a sé**: l'auditor di sicurezza esce da Core:WM e diventa [Morrigan](https://github.com/guidocauli/morrigan), per Linux, BSD, macOS e Windows, con un solo comando, `morrigan` (senza argomenti apre l'interfaccia grafica in Go e Fyne, con un comando lavora dalla riga di comando). Core:WM lo apre se è installato (anello → Sistema, menu classico, pannello Host «Scansiona (Morrigan)», inventario di Monarch, sempre con gli host dell'inventario); `corewmctl audit` e `corewm-morrigan` non ci sono più e l'installazione toglie la vecchia copia. Storico, dispositivi noti, scan programmati e chiave NVD passano a Morrigan al suo primo avvio; gli scan programmati li avvia il timer del sistema (`morrigan timer install`), non più la shell.
- **Trascinamento con i tasti**: Ctrl copia, Shift sposta, Alt (o Ctrl+Shift) collega; senza tasti Core:File sposta nello stesso luogo e copia tra luoghi diversi. Su Wayland Qt non passa i tasti all'app che riceve il rilascio. Per questo ION annota i tasti premuti al rilascio (comando IPC `dnd-mods`) e Core:File li chiede a lui. Vale anche per i file trascinati da altre app. ION sceglie inoltre l'azione del drag and drop in base ai tasti, come GNOME e KDE, e la aggiorna se li cambi durante il trascinamento: così anche le altre app ricevono copia, sposta o «chiedi». Sull'icona trascinata ION mostra l'azione: niente per sposta, un «+» per copia, due anelli per collega.
- **Core:File si aggiorna da solo**: la cartella mostrata si rilegge periodicamente e cambia solo se l'elenco è diverso. L'intervallo è di 3 s in locale e 10 s nei luoghi remoti, e si allunga per le cartelle grandi o lente (5 ms per voce). Mostra quindi file creati, cancellati o cambiati da altri programmi.
- **Correzione**: dopo un trascinamento Core:File ne faceva partire da solo un secondo a vuoto. Per questo un trascinamento ogni due falliva.
- **Icone originali delle app**: la shell (barra, anello, menu classico, ricerca, task) mostra per ogni app l'icona che il programma installa da sé, e CoreHack Neon solo per le app che non ne hanno una. Si torna alle icone del tema con `app_icons = "theme"` (Impostazioni → Aspetto → Effetti e icone). Nuovo comando `corewmctl app-icons`.
- **Icone CoreHack Neon per ogni programma**: 285 programmi (Firefox, Chrome, Chromium, Edge, Thunderbird, Betterbird, terminali, editor, lettori, chat…) hanno ora un'icona propria invece di quella della famiglia. Ognuna ha la sagoma della famiglia con dentro un emblema o le iniziali al neon, e una tinta propria. I nomi generici restano sul disegno di famiglia. Le icone si rigenerano con `icone/app-icons.py`. Anche il menu classico usa le icone del tema: per le app, per le categorie, per i documenti recenti, per gli scenari e per le sezioni delle impostazioni.
- **Cursori Next per tutte le forme**: ION disegna in stile Next ogni cursore che le app chiedono per nome (cursor-shape): mano, testo, mirino, cella, sposta, afferra, ridimensiona in ogni verso, colonne e righe, zoom, vietato, aiuto, menu contestuale, copia, collegamento. L'attesa è un esagono che gira, e l'avvio in corso è una freccia con lo stesso esagono piccolo. Sono vettoriali alla scala di ogni monitor e seguono i colori del tema. Spostando una finestra il cursore diventa una mano chiusa.
- **Anteprime dei task** (come Aero): passando sopra un task compare la miniatura della finestra con titolo e spazio di lavoro; su un gruppo o un cassetto una riga di miniature. Clic: la finestra in primo piano; tasto centrale: la chiude. Le disegna ION (nuovo comando IPC `thumbnail`, `corewmctl thumbnail`), anche per finestre ridotte o di altri spazi. `[bar] previews = "off"` le spegne, `preview_delay` ne regola il ritardo (Impostazioni → Barra → Task).
- **Pallini negli elenchi dei task** (menu dei gruppi, riquadro dei cassetti, anteprime): pieno per le finestre aperte, vuoto per le ridotte.
- **Nido**: il tasto centrale apre solo il selettore degli spazi e non prende più la finestra sotto il puntatore; le finestre si spostano nel nido con il tasto destro.
- **Barra**: arriva sempre da un bordo all'altro dello schermo (ION riserva prima lo spazio delle barre orizzontali, poi quello dei pannelli verticali come le linguette); `[bar] position = "top"` la mette in alto, con menu, cassetti e anteprime che si aprono verso il basso.
- **Menu classico**: con `[bar] ring_click = "classic"` il clic sull'esagono della barra apre un menu a elenco con sottomenu (preferiti, applicazioni per categoria, documenti recenti, host, scenari, sistema, impostazioni, sessione); Super e Mod+R aprono sempre l'anello. Ogni sottomenu parte all'altezza della voce che lo apre, se c'è spazio fino al bordo.
- **Trascinamento dei file (Core:File)**: l'icona del file (con il numero degli elementi, se sono più d'uno) segue il puntatore, anche verso browser e altre app. Durante qualunque drag and drop:
  - sul bordo del monitor la striscia delle colonne scorre fino alle finestre fuori vista;
  - tenendo il contenuto per un attimo sopra un task della barra quella finestra viene in primo piano, e sopra un esagono degli spazi si va a quello spazio (anche di un'altra riga o di un altro monitor);
  - al rilascio prende il fuoco la finestra che lo riceve;
  - la tastiera (Super+numero e simili) funziona come sempre.
- **Ricerca**: l'anello e Super+Spazio cercano anche tra i titoli delle finestre aperte, e le mostrano per prime; scegliendone una la si porta in primo piano.
- **Notifiche**:
  - ogni notifica ha un pulsante «Silenzia APP» che scrive la regola `mute` in `notifications.toml` (Inti la mostra e la toglie) e toglie quelle già presenti di quell'app;
  - per le notifiche del journal la regola vale anche per il singolo programma (es. `accounts-daemon`), non solo per la fonte intera;
  - le righe del journal note per essere innocue non si notificano più: accounts-daemon senza systemd-homed («couldn't list homed users») o senza `/etc/tcb`.
- ION: contorno ed etichetta magenta della «tastiera catturata» (keyboard-shortcuts-inhibit) solo se il blocco dura almeno 300 ms; kitty recente lo apre e lo chiude a ogni Invio o Ctrl+C e faceva lampeggiare la finestra. Il blocco delle scorciatoie resta immediato.
- **Menu delle app in pari**:
  - `corewmctl apps-refresh` (anche dall'anello: Sistema → Aggiorna i menu delle app) rilegge l'ambiente di login e aggiunge a PATH, XDG_DATA_DIRS e XDG_CONFIG_DIRS le cartelle comparse dopo l'accesso (Flatpak, Snap, `/etc/profile.d`). Le passa a ION (nuovo comando IPC `setenv`), a D-Bus e a systemd, e riavvia la shell solo se l'ambiente è cambiato;
  - preferiti e lanciatori con un id `.desktop` cambiato (es. `firefox` → `org.mozilla.firefox`) passano al nuovo id quando lo si trova senza ambiguità; gli altri si segnalano;
  - toglie dalla cache delle icone i file spariti e aggiorna il database MIME di `~/.local/share/applications`;
  - **da sé dopo gli aggiornamenti dei pacchetti**: `make install-session` mette un hook per pacman (`/etc/pacman.d/hooks/corewm-apps.hook`), apt (`/etc/apt/apt.conf.d/90corewm-apps`) o dnf (post-transaction-actions), che scrive `/var/lib/corewm/apps-changed`; la shell lo osserva e lancia l'aggiornamento (in silenzio se non cambia niente).
  Le voci `.desktop` aggiunte o modificate nelle cartelle già note le vede Quickshell subito.
- **Anello, stile a icone**: le icone vanno a capo prima di arrivare al 15% della larghezza dello schermo dal bordo, con le righe in più lontane dall'esagono (oltre lo spazio disponibile si scorre; frecce su e giù cambiano riga); lo spicchio App mostra tutti i preferiti. L'etichetta della voce compare e cambia in dissolvenza.
- **Icone della barra dei task**: più grandi; l'attiva più brillante, le altre un po' spente, le minimizzate desaturate.
- ION: lo stato delle finestre (minimizzata, massimizzata, schermo intero) arriva a barre e task manager anche quando non cambia la finestra attiva.
- **Tasti Fn**:
  - **luminosità** dello schermo (`XF86MonBrightnessUp/Down`, anche a schermo bloccato) e della tastiera (`XF86KbdBrightness*`, `XF86KbdLightOnOff`), con indicatore a schermo; tenendo premuto si ripete. `corewmctl brightness [screen|keyboard] [get|+N|-N|N|toggle]`: retroilluminazione con logind (nessun permesso speciale), poi scrittura diretta, poi brightnessctl; senza retroilluminazione i monitor esterni con ddcutil;
  - **schermi multipli** (`XF86Display`): scelta tra Estesa, Duplicata, Solo esterno e Solo interno; ogni pressione passa alla seguente e la scelta si applica dopo un secondo e mezzo (o subito con un clic). Senza pannello interno solo Estesa e Duplicata. `corewmctl output-mode [status|extend|duplicate|internal|external|next]`;
  - **modalità aereo** (`XF86RFKill`, `XF86WLAN`) e **Bluetooth** (`XF86Bluetooth`), con rfkill: `corewmctl airplane|bluetooth [status|on|off|toggle]`.
- **Cattura dello schermo**: Stamp apre su ogni monitor una foto ferma con i modi **Area** (si traccia e si sposta il rettangolo, Invio o doppio clic), **Finestra** (clic sulla finestra, con barra e contorno) e **Schermo**, e un ritardo di 0, 3, 5 o 10 s; Tab cambia modo, Esc annulla. Maiusc+Stamp cattura subito lo schermo, Alt+Stamp la finestra attiva. Il file va in `[services] screenshots` (o Immagini/Schermate) e negli appunti; un'anteprima in basso lo apre con un clic. Anche dall'anello (Sistema → Cattura schermo) e con `corewmctl shot`. Servono grim e wl-copy.
- **Registrazione dello schermo**: Ctrl+Stamp (o l'anello: Sistema → Registra lo schermo…) apre la stessa scelta con i modi Area, Finestra e Schermo, e in più audio (nessuno, del sistema dal monitor dell'uscita predefinita, o del microfono), formato MP4, MKV o GIF (convertita con ffmpeg alla fine, senza audio), fotogrammi (Auto, 30, 60) e il conto alla rovescia. Durante la registrazione la barra mostra ● REC con il tempo (♪ con l'audio); un clic, o di nuovo Ctrl+Stamp, la ferma. A fine registrazione un'anteprima apre il video o la cartella. Da terminale: `corewmctl record start [--window ID] [--geometry "X,Y LxA"] [--audio[=system|mic|DISP]] [--format mp4|mkv|gif] [--fps N]`; azione `screen-record` per `[shortcuts]`.
- Nuove azioni per `[shortcuts]`: `brightness-up`, `brightness-down`, `kbd-brightness-up`, `kbd-brightness-down`, `display-mode`, `airplane`, `bluetooth`, `screenshot`, `screenshot-screen`, `screenshot-window`, `screen-record`.
- **Icone grandi della barra dei task** senza tassello: un alone al passaggio del mouse (più forte sul cassetto in cui si sta rilasciando) e un trattino sotto la finestra attiva.
- **Barra dei task**:
  - stile **a icone grandi** (`[bar] tasks = "icons"`) accanto ai tasselli con il titolo;
  - voci **riordinabili trascinandole** (l'ordine di gruppi e cassetti resta tra una sessione e l'altra, `~/.cache/corewm/task.json`);
  - **raggruppamento per categoria** (`group_tasks = "category"`): terminali, browser, sviluppo, ufficio, grafica, multimedia, rete, giochi, scienza, impostazioni, sistema, accessori, dalla voce .desktop;
  - **cassetti dei task** (`[bar] drawers = ["Server", "Rete"]`): voci della barra che raccolgono finestre. Ci si trascinano sopra dalla barra (o «Nel cassetto» dal menu della finestra); il clic apre il riquadro con le finestre come icone, e trascinandone una fuori dal riquadro torna nella barra. Si creano, rinominano ed eliminano dal menu della barra (tasto destro sulla parte vuota) e da Impostazioni → Barra → Task; l'appartenenza resta tra una sessione e l'altra.
- **Il fuoco torna alla finestra giusta**: chiudendo una finestra o un dialogo (modale o no) il fuoco va al genitore del dialogo o alla finestra usata per ultima nello spazio, non più a quella dell'ultima colonna o dell'ultima riga della pila.
- **Popup riposizionati**: ION manda il configure dopo `repositioned`, come vuole il protocollo xdg.
- `corewmctl config-set` dalla riga di comando avvisa la shell, che rilegge la configurazione.
- **Core:File**: barra dei percorsi con autocompletamento (si scrive dopo Ctrl+L, un clic sul vuoto della barra o digitando `/` o `~` nell'elenco; le cartelle compaiono sotto mentre si scrive, Tab completa, ↑/↓ scelgono, Invio va); pannello di anteprima ridimensionabile trascinando il bordo sinistro (`[file] preview_width`, doppio clic per il Default); nella vista a colonne il pannello separato non si accende (l'anteprima è già l'ultima colonna); carattere e corpo di elenchi, colonne, icone, barra laterale e percorsi nelle Opzioni (`[file] font`, `font_size` da 8 a 32).
- **La shell non cade più allo sblocco** (Quickshell ≥ 0.3): allo sblocco Quickshell distrugge la superficie di blocco e poi fa un commit con buffer nullo; Smithay lo validava ancora e chiudeva la connessione («Null buffer attached» su un oggetto distrutto), la shell cadeva (exit 255) e ripartiva da zero, con secondi di schermo fermo e iniziali al posto delle icone. ION usa ora una copia di Smithay 0.7.0 con la correzione (`compositor/vendor/smithay`, vedi `LEGGIMI-COREWM.md`), che vale anche per i pannelli layer-shell chiusi con buffer nullo.
- **Icone delle app subito all'avvio**: lanciatori della barra e attività usano le icone trovate nella sessione precedente (`~/.cache/corewm/icone-app.json`) finché Quickshell non ha letto le voci .desktop; prima per qualche secondo comparivano le iniziali.
- **Gradiente di pulsanti e finestre in proporzione al Gradiente generale**: i cursori «Gradiente di pulsanti ed esagoni» e «di barre e contorni delle finestre» ora sono una percentuale del Gradiente (100% uguale, 0 spento, al massimo 200%); prima un valore proprio ignorava il cursore generale.
- **Inti, il centro di controllo dell'aspetto** (`corewm-inti [themes|editor|wallpapers|notifications] [TEMA]`, dall'anello → Sistema e da Impostazioni → Aspetto): app a finestra, come Monarch e Morrigan.
  - **Temi**: galleria con anteprima di ogni tema (barra, finestre attiva e inattiva con fessura e smusso del tema, notifica critica), schema, origine (di serie o proprio); applica (anche con doppio clic), modifica, esporta in TOML, elimina i temi propri (con conferma), importa da un file.
  - **Editor**: dati del tema (titolo, autore, descrizione), schema chiaro o scuro, derivazione della tavolozza da primario e secondario, tutti gli 11 colori con il selettore RGB/HSL, fessura, spessore delle linee, smusso, trasparenza, durata delle animazioni (0 le spegne), particelle, caratteri dei titoli e monospazio. Anteprima dal vivo e contrasti WCAG (avviso sotto 4,5:1 per il testo e 3:1 per accento, testo secondario e critico). Le modifiche restano in Inti finché non si salvano: shell e ION si ridisegnano solo con Salva (tema attivo) o Salva e applica. Un tema di serie si salva come tema proprio; un titolo già usato si numera.
  - **Tre temi nuovi** ispirati a Core:Hack: **Introvert** (blu neon su nero, senza smussi), **Ami** (tavolozza del Workbench 1.3, senza animazioni), **Tensor** (verdi a fosfori).
  - `corewmctl theme-raw NOME` (il tema com'è scritto), `theme-put [NOME] [--apply] [--data JSON]` (scrive un tema proprio, con valori controllati e forme nei limiti), `theme-export NOME [FILE]`, `theme-import FILE [--replace]`. I temi hanno i campi facoltativi `author` e `description`.
  - **Sfondi** (terza fase): uno per tutti i monitor e, se serve, uno per ciascuno, con anteprima: di serie, colore del tema, tinta unita, **sfumatura** (`gradient:#rrggbb,#rrggbb[,ANGOLO]`), immagine scelta dalle anteprime di una cartella, **cartella a rotazione** (`CARTELLA/|modo|every=MINUTI|shuffle`, con dissolvenza di una durata d'animazione del tema e niente ridisegni tra un cambio e l'altro). `default` per un monitor rimette lo sfondo di serie anche se "all" dice altro. Corretto: i modi `fit`, `stretch` e `center` scritti dalle Impostazioni venivano ignorati (lo sfondo li conosceva solo con i nomi italiani delle versioni precedenti). La shell rilegge `corewm.toml` cambiato da fuori (`corewmctl shell-call config reload`) e assegna la configurazione solo se è cambiata.
  - **Notifiche** (seconda fase):
    - **storico** in `~/.local/share/corewm/notifications.jsonl` (permessi 0600), scritto dalla shell attraverso `corewmctl notif-store`: ricerca su titolo, testo e app, filtro per app e per notifiche critiche, svuotamento; giorni e numero di voci conservati (predefiniti 30 e 5000), registrazione disattivabile;
    - **regole per app** (o per fonte di `[notifications]`, e "tutte le altre" con `*`): silenziata (niente pannello, allarme né suono, ma nello storico), priorità che sostituisce l'urgenza dell'app, suono (nessuno, quello predefinito del tema dei suoni freedesktop o un file, con pw-play, paplay o canberra-gtk-play; al più uno ogni 2 s);
    - **Non disturbare a tempo** (30 min, 1, 2, 4, 8 ore o fino a un'ora) accanto a quello a orario, ora modificabile da Inti; il pulsante del pannello spegne anche quello a tempo e la scelta a mano vale fino al prossimo cambio di orario (prima restava fino al clic successivo). Con Non disturbare non suona nulla;
    - nel pannello delle notifiche il pulsante **Storico** apre Inti; il raggruppamento per app c'era già;
    - `corewmctl notif-history`, `notif-apps`, `notif-settings`, `notif-rule`, `notif-rule-del`, `notif-set`, `dnd`, `notif-sound`; impostazioni in `notifications.toml`.
  - **La shell segue i cambi di tema fatti fuori** (Inti, `corewmctl theme-set`, `scheme`…): corewmctl la avvisa (`qs ipc … theme reload`) e lei rilegge il tema, che si assegna solo se è cambiato (prima un tema identico ridisegnava tutto).
- **Dissolvenze**: la sessione (e Seraph) compare dal nero quando la shell è disegnata per intero (`corewmctl shell-ready`; senza avviso poco dopo il primo pannello, al più dopo 6 s); all'uscita (`corewmctl exit`) si dissolve verso il nero.
- **ION non si ferma più ad aspettare corewmctl**: ambienti degli host nelle barre del titolo, tema e configurazione si chiedono in un thread a parte. Un corewmctl lento (disco freddo all'avvio o dopo un lungo blocco dello schermo, fino a qualche secondo) fermava disegno e input: decorazioni, icone e linguette restavano indietro all'avvio e il ridisegno dopo lo sblocco ritardava. Durante l'attesa le barre tengono i colori di prima.
- **Meno carico a schermo fermo**: ION controllava i danni a ogni refresh di ogni monitor anche senza niente da disegnare; dopo 30 fotogrammi vuoti il controllo passa a ogni 100 ms e torna al ritmo del monitor al primo commit, input o comando. Nella barra le torte di CPU, memoria e disco e le colonne della rete non si animano più: una Shape animata faceva ridisegnare a Quickshell tutte le sue finestre (sfondi e pannelli a schermo intero compresi) per 400 ms ogni 2 s. L'allarme delle notifiche critiche fa tre giri e si ferma (prima girava senza fine). Un client che chiede solo il prossimo frame callback, senza cambiare niente, non lo riporta al ritmo pieno. `COREWM_DEBUG_COMMITS=1` scrive nel registro, ogni 5 s, quali superfici hanno fatto commit e quante volte, per ogni monitor controlli, fotogrammi e tempo passato nel disegno, i giri del ciclo di ION con il tempo del lavoro di fine giro e i comandi IPC con numero e tempo. Elenchi delle finestre e stato per gli iscritti IPC si rifanno al più ogni 40 ms invece che a ogni giro del ciclo (centinaia al secondo, ognuno con tutto lo stato in JSON).
- **Decorazioni alla KDE senza ping-pong**: con `decorations = "next"` ION rispondeva "server" a ogni richiesta "client" di GTK3 (Firefox), che la ripeteva subito: decine di migliaia di messaggi al secondo e un core occupato. Ora il modo si manda solo quando cambia, come chiede il protocollo.
- **Cursore sul piano hardware**: con OpenGL muovere il mouse sposta il piano del cursore invece di ricomporre lo schermo a ogni movimento (`COREWM_PLANES=0` torna al cursore composto).
- **Contorni sfumati più leggeri**: con il gradiente i lati delle finestre erano 12 strisce per lato (una trentina di pezzi per finestra da comporre a ogni fotogramma); ora ogni lato è un'unica immagine messa in memoria, con la sfumatura continua riga per riga.
- **Monarch**: i core di coretemp hanno nomi di seguito per tipo con le CPU logiche che ci girano ("P-core 0 · CPU 0-1", "E-core 3 · CPU 19") invece dei core_id della topologia ("Core 0, 4, 8…, 32…"), con il package in testa; i sensori di ogni chip sono in ordine numerico (temp2 prima di temp10). Valori, elenchi e righe si selezionano con il mouse e si copiano con Ctrl+C; il tasto destro copia la selezione o, senza selezione, tutto il testo.
- **Morrigan**: CVE anche per l'audit locale (pacchetti dei servizi in ascolto), profili Footprint e Vulnerabilità, analisi delle porte e degli host, CVE dei servizi da NVD e OSV con la pagina CVE, CVE e note nei report e nelle notifiche degli scan programmati. La finestra non si ridisegna più di continuo a riposo (l'animazione del puntino dello scan in corso girava anche nascosta).
- **Menu contestuali della shell**: un clic con qualsiasi tasto fuori dal menu lo chiude (prima solo un secondo clic destro o l'uscita del mouse); il clic sull'elemento che l'ha aperto non lo riapre.

## Novità della 0.13.0

- **Monarch** (`corewm-monarch [--host HOST] [system|processes|services|sensors|logs|inventory|scenarios]`, dall'anello → Sistema e Scenari, clic sulle risorse della barra): app a finestra con
  - **Sistema**: CPU in totale e per core, memoria e swap, rete e dischi al secondo, file system, carico, GPU (amdgpu, NVIDIA con `nvidia-smi`), grafici degli ultimi due minuti;
  - **Processi**: elenco o albero, filtro, ordinamento per colonna; termina, uccidi, sospendi e riprendi, priorità (con `pkexec` per i processi di altri utenti);
  - **Servizi** systemd di sistema e dell'utente: stato, avvio automatico, avvia, ferma, riavvia, ricarica, abilita e disabilita (polkit), log dal journal;
  - **Sensori**: temperature, ventole e altre letture hwmon, batterie, GPU;
  - **Inventario** degli host: tabella con lo stato (ssh/ping), modifica dei campi (in `hosts.local.toml`), connessione, SFTP, scan con Morrigan, manutenzione, nuovi host;
  - **Scenari**: editor con la mappa dei monitor e degli spazi (le finestre si trascinano: in tessera cambiano ordine, fluttuanti si spostano e si ridimensionano, su un altro monitor ci vanno) e la lista dei passi.
  - `corewmctl monarch sys|signal|renice|services|service|journal [--host HOST]`.
- **Scenari**: passi con un **host dell'inventario**, un gruppo (`group:NOME`) o un ambiente (`env:NOME`), una finestra per host; **attese** (la finestra del passo, gli host raggiungibili, una pausa); posizione e misura delle **fluttuanti** (`x`, `y`, `width`, `height` in frazioni del monitor, anche nelle `[rules]`); scenari **all'avvio della sessione**, a una **scorciatoia** e al **collegamento di un monitor**; **Termina** chiude le finestre aperte dallo scenario e **Passa a** chiude gli altri scenari prima di aprirlo (`corewmctl scenario-stop`, `scenario-switch`, `scenario-put`).
- **Tendine**: l'elenco si apre sopra il contenuto (sotto la casella o sopra se sotto non c'è posto) e non sposta più le righe sotto.
- **Linguetta Host**: pulsanti a icona con i suggerimenti.
- **Seraph, il greeter grafico** (`corewm-seraph`, per greetd): ora, elenco a tendina degli utenti (o il nome da scrivere), richieste di PAM una dopo l'altra (password, codici OTP, avvisi), sessioni Wayland da `wayland-sessions` e X11 da `xsessions` (con `startx`), ultima scelta ricordata, sospensione, riavvio e spegnimento. Installazione: `make build comp && sudo make install-seraph`, oppure `./install.sh --seraph` (installa greetd e scrive `/etc/greetd/config.toml`, con copia del precedente); il servizio greetd si abilita a mano al posto del login manager attuale. Configurazione in `/etc/corewm/seraph.toml` (`hide_users`, `default_session`, `power_buttons`, `fail_delay`). Il protocollo di greetd passa da `corewmctl seraph-greetd` (non serve il modulo Greetd di Quickshell); provato con greetd e PAM veri: password errata, attesa, accesso, ultima scelta.
  - **Sicurezza**: Seraph gira come utente del greeter, senza privilegi, e non tocca PAM: password e codici vanno a greetd, che autentica e avvia la sessione. ION parte in modo greeter (`corewm-ion --greeter CMD`): un solo client, nessuna scorciatoia (resta il cambio di console), niente IPC, XWayland né configurazione dell'utente; finisce con il greeter. Il campo della password non si copia; dopo un accesso non riuscito si attende (`fail_delay`) prima di riprovare; le sessioni vengono solo dalle cartelle di sistema; si ricordano soltanto utente e sessione (in `/var/cache/corewm-seraph`; con `hide_users` nemmeno l'utente).
- **Core:File**: i file eseguibili e gli script `.sh` (anche non eseguibili: con l'interprete del loro `#!`, o `sh`) si eseguono, direttamente o nel terminale (che resta aperto con il codice di uscita); all'apertura si chiede se eseguire o aprire, e il menu ha **Esegui** ed **Esegui nel terminale**. Solo per i file di questa macchina. Tolta l'etichetta "CORE:FILE" dalla barra degli strumenti.
- **Opzioni in inglese**: l'installatore usa `--yes`, `--dry-run`, `--no-packages`, `--no-refresh`, `--update`, `--uninstall`, `--lang`, `--help` (i nomi italiani delle versioni precedenti restano validi, non più documentati; `--lang` ora vale anche per i primi messaggi); i comandi `corewm-*` e `core-open` mostrano l'uso e gli errori in inglese, come ION.
- **ION**: le app partono dalla home dell'utente, non dalla cartella da cui è stato avviato ION.
- **Sblocco dello schermo**: al rientro ION ridisegna subito ogni monitor per intero e registra nel log il tempo del primo fotogramma.
- **Condivisione di mouse e tastiera (per CrossPointer)**: comandi IPC di ION `share-cursor`, `share-warp`, `share-motion`, `share-button`, `share-axis`, `share-key`, `share-stream`, `share-grab` e `share-keys` (descritti in `compositor/src/condivisione.rs`): posizione e movimento del puntatore, pulsanti, rotella e tasti finti (codici evdev, come se fossero fisici: scorciatoie e sblocco compresi, e contano come attività), e le prese di mouse e tastiera fisici, i cui eventi vanno al canale invece che alle app. Le prese cadono quando il canale si chiude o si rompe, quando la sessione si blocca e con Mod+Esc (riconosciuto anche con la tastiera presa); prima del rilascio il canale riceve il rilascio di tasti e pulsanti ancora giù, e un tasto premuto prima della presa si rilascia sul desktop, così nessun tasto resta bloccato. Da bloccati gli eventi finti passano (risvegliano i monitor e raggiungono lo sblocco), una presa nuova no. Il canale riceve solo righe JSON intere, con un arretrato limitato, senza mai far aspettare il compositore.
- **Notifiche D-Bus cliccabili**: il clic sulla notifica invoca l'azione predefinita, così l'app si apre al punto giusto (il client di posta sull'email); le altre azioni (Rispondi, Archivia…) sono pulsanti. ION dà il fuoco all'app anche se è in un altro spazio (`corewmctl activation-allow --app APP`); senza azione predefinita si porta davanti la finestra dell'app, o la si avvia.
- **Installatore**: prima di installare aggiorna gli indici dei repository (`apt-get update`, `dnf makecache --refresh`; su Arch, con conferma, `pacman -Syu`, perché aggiornare solo i repository porterebbe a un aggiornamento parziale); `--no-refresh` lo salta. Dove Quickshell non è nei repository lo compila da sorgente (v0.2.1, con il modulo PAM, in `/usr/local`); con un Qt di sistema più vecchio del 6.6 (Ubuntu 24.04, Mint 22, Debian 12) usa un Qt 6.8 privato, quello ufficiale di qt.io in `/opt/corewm/qt`, che vede solo Quickshell; wayland-protocols troppo vecchi (Debian 12, RHEL 9) si compilano a parte. Con un Go più vecchio di quello di `go.mod` usa il pacchetto `golang-1.NN` della distribuzione (Ubuntu 24.04 e Mint 22: Go 1.22 di serie). I programmi in `/usr/sbin` (arp-scan, greetd) e la Rust di rustup in `~/.cargo` si riconoscono anche fuori dal PATH; `--update` finisce con esito 0.
- **Compilazione senza moduli nuovi**: miniature e data di creazione di Core:File senza `golang.org/x/image` né `golang.org/x/sys` (ridimensionamento e `statx` fatti in casa): i moduli Go sono gli stessi della 0.11.
- **LED della tastiera**: Bloc Maiusc, Bloc Num e Bloc Scorr si accendono di nuovo (ION li imposta su ogni tastiera libinput, anche quelle collegate dopo e al ritorno sulla console).

## Novità della 0.12.0

- **Core:File**
  - **Vista a colonne** (come Yazi o il Finder di macOS, `Ctrl+4`): le cartelle antenate a sinistra, la cartella al centro, a destra il contenuto della cartella scelta o l'anteprima del file; `←`/`→` salgono e scendono, `Shift`+rotella scorre le colonne.
  - **Host e montaggi**: nella barra laterale solo gli host con un file system da sfogliare, cioè gli host SFTP di Core:WM (non più ssh, http e https) e i **montaggi salvati**: SMB/CIFS, NFS, SFTP (sshfs), FTP, WebDAV e comandi FUSE (rclone, s3fs…). Il pulsante `+` del gruppo Host aggiunge un montaggio; menu contestuale per montare, smontare, modificare, togliere dalla lista. I montaggi stanno in `mounts.toml`; SMB, NFS, FTP e WebDAV passano da GVfs (`gio mount`), senza privilegi; le password non si salvano e si possono chiedere a ogni montaggio. Per SFTP si può scegliere la **chiave SSH** tra quelle di `~/.ssh` (con tipo, protezione e presenza nell'agente) o un altro file: si usa solo quella (`IdentitiesOnly`); se è protetta, la passphrase si chiede al montaggio e arriva a ssh tramite `corewmctl` come askpass, senza file né riga di comando. Un host sconosciuto non viene accettato alla cieca: Core:File chiede di collegarsi una volta con ssh per verificarne la chiave; gli errori di ssh (chiave dell'host cambiata, passphrase errata, chiave non autorizzata, server irraggiungibile) arrivano con un messaggio chiaro. I file system di rete e FUSE montati altrove compaiono tra i volumi.
  - **Opzioni** riorganizzate: una riga per voce con interruttori, elenchi a tendina, cursore a gradini per le icone, elenco delle colonne visibili, tabella delle scorciatoie.
  - **Ordinamento** dalla barra (pulsante ⇅), in tutte le viste: nome, dimensione, data di modifica, data di creazione (dove il file system la registra, altrimenti vale la modifica), tipo; crescente o decrescente, cartelle prima dei file. La data di creazione compare anche nelle proprietà.
  - **Finestre nello stesso processo**: `corewm-file` con Core:File già avviato apre una finestra nuova in quell'istanza (circa 20 MB in più invece di un processo intero); il processo termina con l'ultima finestra. Opzione «Finestra in un processo separato» (`file.separate_process`) per il comportamento di prima.
  - La finestra di Core:File (e quella di Morrigan) ha sempre il suo nome e la sua icona nella barra, non più quelli di Quickshell.
  - Barra del percorso: ogni pezzo si evidenzia al passaggio del mouse (anche trascinandoci sopra dei file).
  - Correzioni di Core:File: il pannello doppio non si attivava, il menu «Apri con» mostrava nomi vuoti, «Espelli» non funzionava, le proprietà della cartella attuale non si aprivano, il tema di icone di Core:WM non veniva passato a Core:File.
  - **Archivi**, come 7-Zip: dal menu contestuale «Aggiungi a nome.zip / .tar.gz / .7z», «Comprimi…» (procedura guidata: nome, cartella, formato zip, 7z, tar, tar.gz, tar.bz2, tar.xz, tar.zst, livello di compressione, volumi, password e nomi cifrati, un archivio per ogni elemento), «Estrai qui», «Estrai in nome/», «Estrai…» (contenuto, cartella, file già presenti, password). Lavori in coda con avanzamento e annullamento; un archivio con una sola cartella in cima non crea cartelle doppie; nell'anteprima il contenuto degli archivi. zip, tar e tar.gz in Go; 7-Zip, xz, zstd e bzip2 per gli altri. Solo su questa macchina.
  - **Cifratura**: «Cifra…» crea un 7z AES-256 con i nomi cifrati (si apre con 7-Zip, Keka, The Unarchiver, ZArchiver), con l'indicazione della robustezza della password. **OpenPGP** (GnuPG): procedura in tre sezioni, Cifra (destinatari dal portachiavi, firma, un file così com'è o più elementi in zip o tar, .gpg o .asc), Decifra (zip e tar si estraggono; dice chi ha firmato e se la chiave è verificata; una firma non valida scarta il file) e Chiavi (esportazione della chiave pubblica, importazione, nuova coppia Ed25519/Cv25519). Dal menu contestuale «Cifra per…», «Decifra», «Importa la chiave OpenPGP», e «Chiavi OpenPGP…» dal fondo della cartella. Le passphrase le chiede GnuPG. Si apre con Gpg4win, GPG Suite, gpg, OpenKeychain.
  - **LVM** nei Dischi: gruppi di volumi con PV (anche su più dischi), spazio assegnato e libero, LV una volta sola con LUKS e file system; strati interni nascosti; attiva e disattiva (pkexec); «Espelli» chiude LV, gruppi e LUKS prima di spegnere il disco.
- **ION**
  - Pulsanti della barra delle finestre: stato al passaggio e premuto ben visibili, il comando parte al rilascio; suggerimento sotto il pulsante dopo mezzo secondo.
  - Finestre in tessera ridimensionabili col mouse: si trascina il confine tra due tessere (o il lato destro di una colonna).
  - Tasti multimediali: volume (tenuto premuto si ripete), muto, microfono, riproduci/pausa, successivo, precedente, stop; ridefinibili nelle scorciatoie personali (azioni `volume-up`, `volume-down`, `mute`, `mic-mute`, `mixer`, `play-pause`, `media-next`, `media-previous`, `media-stop`).
- **Layout di tastiera nella barra** (componente `keyboard`): il codice del layout attivo (IT, US…); clic il successivo, rotella avanti e indietro, clic destro l'elenco e le impostazioni della tastiera. I layout sono quelli di `keyboard_layout` (`it,us`); segue anche i cambi fatti da tastiera (`grp:alt_shift_toggle`). Azione `keyboard-layout` per le scorciatoie, `corewmctl keyboard-layout [next|prev|N]`, `corewmctl state --follow` (spazi e layout). Chi ha già una barra personalizzata lo aggiunge da Impostazioni › Barra.
- **Più core**: le miniature delle immagini di Core:File le fa il motore (`fm-serve`) in parallelo, una per core fino a otto, e restano in cache (`~/.cache/corewm/file/file-thumbs`, si rifanno dopo un mese): Qt le decodificava su un solo thread a ogni apertura. In parallelo anche la dimensione delle cartelle (Proprietà, avanzamento delle copie; via SFTP più richieste in volo) e la visita della home della Ricerca; le icone dell'elenco delle app e della Ricerca si decodificano fuori dal thread dell'interfaccia.
- **Memoria della shell**: i pannelli a comparsa (menu delle finestre, anello, panoramica, elenco delle app, ricerca, sessione, errore SSH, istanza) stanno in una sola finestra per schermo invece che in otto: ogni finestra aveva il suo contesto grafico. Circa 120 MB in meno nelle prove.
- **Ricerca** (`Super+Spazio`, `qs ipc call search toggle`, azione `search`): un campo al centro dello schermo con l'anteprima del risultato scelto e i filtri per tipologia (App, Comandi, File, Finestre, Host, Impostazioni; Tab per passare dall'una all'altra). Trova app, file e documenti (`corewmctl search`: documenti recenti, indice di plocate/locate se c'è, una visita a tempo della home), finestre aperte, host dell'inventario e sezioni delle Impostazioni; calcola espressioni (Invio le copia); esegue comandi (Invio, Maiusc+Invio nel terminale, `>` davanti per i soli comandi). Anteprima dei file: testo, immagini, voci delle cartelle.
- **Elenco delle app** (`Super+P`): si apre subito (le tessere restano pronte) e chiudendolo la shell non sparisce più per un attimo.
- **Morrigan**, l'auditor di sicurezza (`corewm-morrigan`, dall'anello → Sistema, dal pannello Host «Scansiona (Morrigan)», `corewmctl audit`)
  - **Rete**: dispositivi della LAN con IP, MAC e produttore; con i privilegi `arp-scan` (password via pkexec), senza `nmap -sn` più la tabella ARP del kernel (fino a una /22). Dispositivi nuovi, spariti o con IP cambiato rispetto allo scan precedente; dispositivi noti con un nome; dall'inventario host di Core:WM i nomi degli indirizzi.
  - **Porte**: `nmap` su host di Core:WM, indirizzi, intervalli e reti (IPv4 o IPv6), profili Scoperta, Rapido (100 porte, servizi), Completo (1000 porte, versioni, script NSE di base, sistema operativo con i privilegi), Footprint (versioni con tutte le sonde, script NSE sicuri: banner, certificati e cifrari TLS, HTTP, SSH, SMB, RDP, DNS, SNMP) e Vulnerabilità (Footprint più gli script NSE `vuln`, rumorosi: solo su macchine proprie o autorizzate); SYN scan con i privilegi, TCP connect senza. Avanzamento, annullamento (anche dello scan avviato con pkexec), porte aperte e chiuse rispetto allo scan precedente.
  - **Analisi delle porte**: per ogni porta e host, note di sicurezza dai servizi e dagli script: servizi in chiaro, database e cache raggiungibili (e senza autenticazione), certificati scaduti, autofirmati o deboli, protocolli e cifrari TLS superati, algoritmi e chiavi SSH deboli, metodi HTTP rischiosi, elenchi delle cartelle e `.git` esposti, proxy aperti, FTP anonimo, DNS ricorsivo, SNMP con la community predefinita, firma SMB non obbligatoria, SMBv1, vulnerabilità confermate dagli script `vuln`.
  - **CVE di questa macchina**: l'audit locale trova il pacchetto di ogni programma in ascolto (dpkg, rpm, pacman; senza `ss` i processi si ricavano da /proc) e ne cerca i CVE: OSV per la revisione installata su Debian, Ubuntu, AlmaLinux, Rocky Linux e Alpine (con le correzioni della distribuzione), NVD per i servizi noti (OpenSSH, nginx, Apache, Postfix, Samba…, anche su Arch). Nella pagina Questa macchina, nella pagina CVE (scelta tra Port scan e Questa macchina), nei report e nelle notifiche.
  - **CVE**: per i servizi riconosciuti (CPE di nmap) i bollettini di NVD (API 2.0, per CPE con gli intervalli di versioni) uniti a quelli di OSV; per i pacchetti Debian e Ubuntu riconoscibili dal banner (OpenSSH) OSV dice quali CVE la distribuzione ha già corretto nella revisione installata. Pagina CVE con filtro, gravità CVSS, descrizione, fonti, porte e prodotti colpiti, riferimenti; cache di un giorno; chiave dell'API NVD facoltativa (`corewmctl audit cve-key`); ricerca anche per scan già fatti (`corewmctl audit cve ID`). CVE e note finiscono nei report e, per gli scan programmati, nelle notifiche (nuovi CVE critici o alti, note nuove).
  - **Questa macchina**: socket in ascolto ed esposizione (tutte le interfacce, locale, un indirizzo), servizi in chiaro (telnet, ftp, rsh, vnc…), firewall (firewalld, ufw, nftables, iptables), sshd (login di root, password, password vuote, X11), account con UID 0, parametri di sicurezza del kernel, file SUID non installati da pacchetti e SUID nuovi. Con i privilegi: regole del firewall, `sshd -T`, password vuote, processi di tutti i socket.
  - **Storico** in `~/.local/state/corewm/morrigan` con i cambiamenti di ogni scan; **report** HTML (stampabile) e JSON in Documenti/Morrigan.
  - **Scan programmati** (15 min … 1 settimana) avviati dalla shell mentre la sessione è aperta, senza privilegi, con notifica di dispositivi sconosciuti, porte aperte e problemi nuovi.
- **Audio**
  - `corewmctl audio`: stato (anche in continuo con `--follow`) e comandi per volume, muto, dispositivo predefinito, spostamento dei flussi delle app, profili delle schede e porte. Driver scelti da soli: `pactl` (PulseAudio e PipeWire con pipewire-pulse), `pw-dump` + `wpctl` (PipeWire senza lo strato Pulse), `amixer` (solo ALSA); `COREWM_AUDIO=pactl|pipewire|alsa` ne impone uno.
  - Barra: componente `audio` con il livello dell'uscita predefinita e il microfono acceso in rosso quando un'app registra; rotella per il volume, clic centrale muto, clic il mixer, clic destro la scelta dell'uscita. Nelle configurazioni con `bar.right` personalizzata va aggiunto dalle Impostazioni → Barra.
  - Linguetta **Audio** (mixer): uscite e ingressi con volume, muto, predefinito e porte; app in riproduzione e in registrazione con volume, muto e dispositivo; profili delle schede (analogico, HDMI, A2DP…); lettori multimediali MPRIS con copertina e comandi.
  - Se lo stato non si legge, il mixer e il suggerimento della barra dicono perché (comando mancante, server non raggiungibile). Corretto: con una scheda audio vera `pactl` non veniva letto (le porte delle schede sono un oggetto nel JSON) e risultava «nessun server audio».
  - Installatore: PipeWire con pipewire-pulse e WirePlumber fra le dipendenze; con PulseAudio presente chiede se sostituirlo.
  - Indicatore a schermo per i tasti del volume; Impostazioni → Audio per passo, volume massimo (100% o 150%) e indicatore (`[audio]` in `corewm.toml`).
- **Shell**
  - Menu contestuali a lista: righe sul fondo del menu, accese al passaggio del mouse.
  - Barra: CPU, memoria e disco come grafici a torta (i valori nel suggerimento), su una riga o su più righe (tasto destro sul blocco).
  - Menu dei task: aggiungi o rimuovi l'app dai lanciatori della barra. Il menu dei task non si apriva più: corretto.
- **Installatore**
  - Opzione `--update`: `git pull`, compilazione e installazione di tutto (anche ION) senza domande sui pacchetti; alla fine riavvia la shell.
  - Un pacchetto assente dai repository non blocca più tutta l'installazione (su Debian, Ubuntu e Fedora la bloccava): i facoltativi assenti si saltano con un avviso.
  - RHEL, AlmaLinux, Rocky: abilita EPEL e CRB. Arch: Quickshell dai repository ufficiali. Debian: indici aggiornati prima dell'installazione.
  - Rust: serve la 1.85 (Cargo.lock reso compatibile con quella di Debian 13); se quella della distribuzione è più vecchia propone rustup. Go più vecchio di quello richiesto scarica da sé la versione giusta.

## Novità della 0.11.0

- **corewmctl in inglese**: comandi, campi JSON, chiavi e valori di configurazione, IPC di ION; messaggi tradotti con la lingua scelta. I file di configurazione delle versioni precedenti si leggono ancora; gli script che usano i comandi italiani vanno aggiornati.
- **Alimentazione**: attenuazione, blocco, standby dei monitor (DPMS) e sospensione per inattività, con tempi a batteria; soglie della batteria; azione del coperchio (`corewmctl dpms`, `corewmctl power`).
- **Aspetto**: colori primario e secondario con selettore e contagocce, tavolozza modificabile, temi propri, gradiente regolabile.
- **Core:File**: vista Dischi (udisks2) e icone per tipo di file.
- Tutti i componenti hanno ora la stessa versione (`corewm-ion` compreso).

## Novità della 0.10.0

- **Per i sistemisti**: comando su più host in parallelo, stato degli host (ssh/ping) con notifiche, tunnel SSH salvati, snippet di comandi eseguiti sull'host della finestra attiva.
- **Anello**: calcoli e conversioni (subnet, byte, timestamp), comandi con `>`, snippet con `!`, `+ nome` salva lo stato come scenario.
- **Finestre**: regole per app, ripristino della sessione al login.
- **Notifiche**: raggruppate, non disturbare, livello minimo; nuove fonti webhook e posta (IMAP).
- **Registrazione dello schermo e QR**, **blocco dello schermo integrato** (PAM).
- `make test-shell`: la shell provata in un ION annidato.

## Novità della 0.9.10

- **Comandi dalla ricerca dell'anello**, con la shell dell'utente: in sottofondo o nel terminale (`>` davanti per avere solo quelli).
- **Appunti**: la sessione registra la clipboard in cliphist; la linguetta si aggiorna da sé.
- Correzioni: le linguette non tolgono più il fuoco alle finestre; barra Next sempre presente su Impostazioni e opzioni; aggancio nella fessura tra due tessere; le tessere non sbordano nel monitor accanto scorrendo; barra del titolo allineata al pixel con le scale frazionarie.

## Novità della 0.9.9

- **Una riga di finestre per monitor**: lo spazio di lavoro è lo stesso su tutti i monitor e ognuno ha la sua riga di finestre; cambiando spazio cambiano tutti insieme (`[workspaces] monitor = "rows"`, di serie; `"separate"` per uno spazio indipendente per monitor).
- **Massimizzate trascinabili**: in tiling si agganciano alle altre finestre anche da massimizzate, verso un altro monitor e, nel nido, sulle miniature di un altro spazio.
- **Colore del titolo delle notifiche per livello** (`[notification_colors]`): di serie errori rossi e avvisi gialli.
- Il contorno delle finestre racchiude anche la barra del titolo; miniature del nido giuste anche per gli spazi nascosti; tema di icone CoreHack Neon v2.

## Novità della 0.9.8

- **Finestre massimizzate a colonne**: una massimizzata è una colonna larga quanto lo schermo e scorre con le altre (Super+frecce, Super+rotella, tre dita), come in Niri; nella disposizione principale + pila copre lo spazio come prima.
- **Aggancio trascinando** anche nella disposizione principale + pila (prima o dopo la finestra su cui la si lascia) e verso un monitor dove sotto il puntatore non c'è una finestra (va nel suo spazio); a colonne l'aggancio a lato, sopra e sotto funziona anche tra monitor.

## Novità della 0.9.7

- **Ricarica dopo un aggiornamento** (`Super+Shift+R`, `corewmctl reload`, Anello → Impostazioni → Ricarica): ION rilegge tema, configurazione e monitor e riavvia solo la shell di questa sessione con i file nuovi; se è cambiato anche `corewm-ion`, lo dice (la versione nuova parte al prossimo accesso).
- **Impostazioni e opzioni degli host** sono finestre normali: si spostano, ridimensionano, riducono e chiudono come le altre.
- **Cursori a scorrimento** nelle Impostazioni per scala, larghezza delle colonne, fessura, margine, blocco, tastiera, mouse e touchpad.
- **Pulsante riduci** nella barra del titolo delle finestre.
- **Appunti**: cronologia con filtro; una voce scelta si vede intera e si modifica prima di copiarla; si elimina o si svuota tutto.
- **Note**: si aprono in anteprima, con il pulsante Modifica.
- `corewmctl action NOME` esegue le azioni delle scorciatoie.
- Correzioni: con più finestre massimizzate Super+frecce mostra sempre la finestra attiva (le massimizzate non occupano più una tessera); la scala generale torna a valere su tutti i monitor (in Schermi «Generale» riporta un monitor alla scala comune); riavviare la shell non chiude più Core:File né le shell di altre console.

## Novità della 0.9.6

- Correzione: al ritorno dalla sospensione l'interfaccia poteva restare ferma e non ridisegnarsi. ION ora riconosce il risveglio (riprende i monitor, li ricontrolla e ridisegna tutto) e sblocca il disegno di un monitor quando la conferma di un fotogramma non arriva; anche la shell, al risveglio, ridisegna le forme e rilegge i dati.

## Novità della 0.9.5

- **Programmi aperti su un'altra console**: se apri da Core:WM un programma a istanza unica (Firefox, Thunderbird, Chromium, Chrome, Brave, VS Code, app Electron, LibreOffice, Telegram…) già aperto in un'altra tua sessione, Core:WM chiede se chiuderlo su quella tty e aprirlo su questa, o aprirlo su questa con un profilo separato; la scelta si può ricordare (`[instances]`).
- **core-open**, l'xdg-open di Core:WM: apre file e URL con l'app predefinita passando dallo stesso controllo; nelle sessioni Core:WM `xdg-open` porta a `core-open` (`COREWM_XDG_OPEN=0` lo disattiva).
- Correzione: con Core:WM su più console, anello, linguette, menu delle finestre e di sessione e gli errori SSH comparivano sulla console sbagliata. Ogni sessione ora parla solo con la sua shell (`corewmctl shell-call` per gli script).

## Novità della 0.9.4

- **Cambia utente** nel menu di fine sessione con LightDM, SDDM e GDM: la sessione si blocca e si torna alla schermata di accesso; la si ritrova sbloccandola. Il cambio avviene solo dopo che ION ha confermato il blocco. Con greetd, ly o dalla console la voce non compare. Da terminale: `corewmctl switch-user --lock` (`--check` dice se si può).
- Core:File: le pagine dei PDF in cache non viste da una settimana si cancellano da sole.

## Novità della 0.9.3

- **Sfondi** (Impostazioni → Aspetto → Sfondi, `[wallpapers]` in corewm.toml): immagine (riempi, adatta, estendi, centra, affianca) o tinta unita, uguale per tutti i monitor o diversa per ciascuno. Di serie c'è la griglia di Core:WM affiancata; «Nessuno» lascia il colore di fondo del tema. Da terminale: `corewmctl config-set wallpapers.all "~/Immagini/a.jpg|fill"`, `wallpapers.DP-1 "#102030"`, `wallpapers.HDMI-A-1 theme`.
- **Menu delle finestre**: clic destro sulla barra del titolo per riduci, massimizza, fluttuante, schermo intero, **Invia allo spazio di lavoro**, gruppo di input, opzioni dell'host e chiudi, su qualunque monitor. Da terminale: `corewmctl window close|float|minimize|restore|maximize|fullscreen|group|focus ID` e `corewmctl move N --stay --id ID`.
- **Nido degli spazi**: tasto destro tenuto su una miniatura per prendere quella finestra, rilasciato su un altro esagono per spostarla lì; il nido resta aperto (anche mentre si tiene il tasto centrale).
- **Barra**: icone per CPU, memoria, disco, batteria e rete (ricezione e invio); i valori oltre il 90% si accendono.
- **Core:File**: anteprima dei PDF pagina per pagina (frecce o rotella), anche sugli host remoti; serve `pdftoppm` (poppler) o `mutool`.
- Correzione: il primo pulsante della barra (l'anello) non si vedeva e non si poteva premere.

## Novità della 0.9.2

- Correzione: con due monitor l'interfaccia della shell lampeggiava e poi spariva (o restava bianca). Le finestre della shell nascevano sul primo schermo e venivano spostate da vive sul principale; ora nascono direttamente sul monitor principale e, quando il principale cambia, vengono ricreate sul nuovo invece di essere spostate.

## Novità della 0.9.1

- L'interfaccia della shell (linguette, anello, cassetto, Impostazioni, finestre modali) sta sul **monitor principale** e ci si sposta quando il principale cambia.
- Finestre su qualunque monitor: pulsante **massimizza** nella barra del titolo (anche «Massimizza» nel menu della barra delle attività); fluttuante, ridimensionamento e dialoghi usano il monitor della finestra, non quello con il fuoco; una fluttuante portata su un altro monitor passa al suo spazio; una fluttuante rimasta fuori dal suo monitor torna al centro.
- Monitor: pannelli e barre compaiono anche sui monitor senza il fuoco (prima restavano senza configurazione); menu delle app nel monitor della finestra; niente buchi tra monitor vicini; l'insieme dei monitor comincia da 0,0.

## Novità della 0.9.0

- **Schermi** (Impostazioni → Schermi, `corewmctl outputs`): mappa dei monitor da trascinare con aggancio ai bordi degli altri; tabella con uso di ogni monitor (estende lo schermo, **duplica** un altro, spento), risoluzione, scala e rotazione; **monitor principale** (spazio 1 e fuoco all'avvio, automatico: il più a sinistra); affiancamento orizzontale o verticale senza spazi; dove vanno i monitor nuovi (a destra, sinistra, sopra, sotto degli altri o in duplicato del principale). Le modifiche rischiose (risoluzione, scala, rotazione, uso) tornano indietro da sole dopo 15 secondi se non le confermi.
  - **Ripiego automatico**: uno specchio la cui sorgente sparisce torna a estendere lo schermo; i monitor che si sovrappongono (posizione ricordata vecchia, cambio di risoluzione) vanno accanto agli altri; il fuoco passa al principale quando si scollega il suo monitor; c'è sempre almeno un monitor acceso.
  - Tutto resta in `monitor.toml` (`primary`, `new_outputs`, `mirror` per monitor). Da terminale: `corewmctl output-set NOME mode=2560x1440@60 pos=X,Y scale=1.25 rotation=90 mirror=NOME|none active=on|off`, `output-primary`, `output-new`, `output-arrange`.
- Impostazioni da **elenchi a tendina con le icone** delle app: app predefinite (anche terminale, monitor di sistema e file manager, tolti dalla sezione Generale), spazi di lavoro e fonti di notifiche **in tabella**; la barra si compone **trascinando** componenti e lanciatori, con aggancio alla posizione.
- L'anello si apre senza spicchi aperti.

## Novità della 0.8.0

- **Core:File**, il file manager di Core:WM (`corewm-file [CARTELLA | HOST:/CARTELLA]`, voce «Core:File» tra le app, gestore di `inode/directory`): un'app a sé, una finestra normale in tiling, con lo stile e i colori del tema di Core:WM e il tema di icone di sistema.
  - Pannello singolo o doppio (`Ctrl+U` o nelle opzioni): ogni pannello ha il suo luogo e la sua cartella, anche due host diversi; `Tab` passa all'altro, `F5`/`F6` copiano o spostano verso l'altro, il tasto centrale apre una cartella nell'altro pannello.
  - Host di Core:WM via **SFTP** (chiavi, porta, host di passaggio e opzioni SSH come per il terminale), montaggio **sshfs** e terminale sull'host dalla barra laterale.
  - Selezione multipla (clic, `Ctrl`, `Shift`, rettangolo, tastiera), trascinamento (anche da e verso le altre app: `Ctrl` copia, `Shift` sposta, `Ctrl+Shift` collega), copia, taglia, incolla (anche dagli appunti di sistema), collegamenti, rinomina, nuova cartella o file, menu contestuali.
  - Coda delle operazioni con avanzamento, velocità, tempo stimato e annullamento; conflitti di nomi (salta, tieni entrambi, sostituisci).
  - Cestino XDG (lo stesso degli altri file manager) con ripristino e svuotamento; anteprima rapida di testo, immagini ed esadecimale (`F3`); ricerca per nome sotto la cartella; segnalibri GTK; volumi montati; spazio libero.
  - Proprietà: dimensione totale, permessi con griglia e ottale (anche ricorsivi), **ACL** (`getfacl`/`setfacl`, anche sugli host), **checksum** MD5/SHA1/SHA256/SHA512 con confronto; «Apri con» con le app che dichiarano il tipo (e «usala sempre»).
  - Opzioni di visualizzazione come in Thunar (vista a icone, lista o compatta, misura delle icone, ordine, colonne, formato di date e dimensioni, nascosti, miniature, clic singolo o doppio, cestino e conferme), salvate in `[file]` di `corewm.toml`.
  - Motore in `corewmctl fm-serve`. Dipendenze facoltative: `sshfs`, `acl`, `glib2` (gio), `poppler` (pdftoppm, anteprima dei PDF).
- `corewmctl config-get CHIAVE`: il valore di un'impostazione, senza JSON.
- Il **nido degli spazi** sta sopra a tutto (pannelli e menu compresi). Una finestra si porta in un altro spazio premendoci il tasto centrale e trascinandola: la segue un'anteprima, e la si lascia sull'esagono dello spazio; oppure dal menu della barra, «Sposta nello spazio». Lo spostamento con Shift tenuto non c'è più.
- **SSH**: se una connessione non riesce compare un errore modale con il messaggio di ssh e i suggerimenti; la chiave si sceglie con un selettore di file.
- Tema scuro: Core:WM sceglie la variante scura dei temi GTK (Arc→Arc-Dark e simili), così anche Thunar, Nemo e le altre app GTK seguono il tema.
- Il file manager di serie è Core:File (`file_manager = "corewm-file"`); chi ha già un `corewm.toml` tiene il suo.

## Novità della 0.7.0

- **Nido degli spazi**: tenendo premuto il tasto centrale del mouse i sette spazi compaiono come esagoni grandi con le miniature delle loro finestre; si va verso uno spazio (o sopra il suo esagono) e si rilascia. Premuto su una finestra e trascinato, la finestra segue il puntatore come anteprima e va nello spazio su cui la si lascia; anche dal menu della barra («Sposta nello spazio»). Un clic breve arriva comunque alle app (incolla). Anche da tastiera con `Super+Shift+Tab` o `Ctrl+Super` premuti e rilasciati da soli (`corewmctl nest`); così aperto resta stabile: un clic su un esagono ci va, un clic fuori chiude, una miniatura trascinata col tasto sinistro (o col destro) va nello spazio su cui la si lascia. Il nido d'ape piccolo non è più nella barra di serie.
- **Gesture del touchpad** come in Niri: tre dita in orizzontale scorrono le colonne, in verticale cambiano spazio (le righe scorrono animate); quattro o più dita che si chiudono aprono il nido in modo stabile, riaprendole si chiude. Il pizzico a due dita e le gesture a quattro dita arrivano alle app (zoom nei browser).
- **Impostazioni** nuove: Spazi di lavoro (nome, disposizione e monitor di ognuno, tasto centrale), Tastiera e mouse (layout, varianti e opzioni xkb, ripetizione, velocità e accelerazione, mancini, scorrimento naturale, tocco, clic, gesture: applicati subito), Scorciatoie (personali: comandi, azioni di ION o «-» per liberarne una di serie; elenco di quelle di serie), App predefinite (per categoria o tipo MIME, in `mimeapps.list`), Notifiche (fonti), SSH.
- **SSH**: impostazioni di serie (utente, porta, chiave, ProxyJump, keepalive, inoltro dell'agente, connessioni condivise, opzioni), chiavi in `~/.ssh` (nuova ED25519, carica nell'agente, copia la pubblica), agente unico per utente avviato dalla sessione, importazione degli host da `~/.ssh/config`; per ogni host chiave e host di passaggio. La linguetta Host fa SSH, SFTP (nel file manager), copia della chiave (`ssh-copy-id`) e ping.
- **Note**: un file Markdown o di testo per nota in Documenti/Note (`note_dir`), con elenco per titolo e data, ricerca, modifica con salvataggio automatico, anteprima e cestino.
- **Notifiche da altre fonti**: righe del journal, uscita di comandi periodici, righe nuove dei file di log, argomenti ntfy (`[notifications]`).
- Dipendenze: `openssh` (ssh, ssh-agent, ssh-copy-id).

## Novità della 0.6.0

- Core:WM non dipende più da Sway: ION è l'unico compositore; installatore e corewmctl non lo usano più (le installazioni precedenti vengono ripulite).
- Menu di fine sessione (`Super+Shift+Esc`): blocca, esci, sospendi, riavvia, spegni, con un'icona sopra ogni pulsante; «Salva la sessione» riapre le finestre al prossimo login (vale per quella volta; di partenza come *Finestre della sessione* nelle Impostazioni, Spazio la cambia). Da terminale: `corewmctl session-save --restore` (o `--no-restore`).
- Comandi in inglese per `corewmctl` (`workspaces`, `go`, `move`, `theme-set`, `scheme light`…), per l'IPC di ION e per `qs ipc call`.
- Ridimensionamento: `Super`+tasto destro, trascinando la fessura tra principale e pila, `Super+-` e `Super++`; le app con barra propria (GTK4) si spostano e ridimensionano da sé.
- Scenari eseguiti da ION; le finestre a misura fissa (splash) restano fluttuanti; app GTK3 con la barra Next.
- Disegno software più rapido sulle VM senza GPU.
- Disposizione a colonne come Niri (predefinita, `layout = "columns"`): ogni colonna ha la sua larghezza (Super+R, Super+−/+, Super+Shift+M), più finestre per colonna con altezze regolabili, la vista scorre sulla colonna attiva; Super+T passa a principale + pila, anche questa con misure da tastiera.
- Configurazione dei monitor (wlr-randr, wdisplays, kanshi) ricordata in `monitor.toml`; agente polkit nella shell.
- Task manager: un clic riduce e ripristina la finestra, menu contestuale con chiudi; `Super+N` riduce.
- Supporto XDG: le app partono secondo la specifica Desktop Entry (codici di `Exec`, `Path`, `TryExec`, `Terminal=true` nel terminale configurato, azioni come "Nuova finestra anonima" nella ricerca dell'anello); avvio automatico da `~/.config/autostart` e `/etc/xdg/autostart` con `OnlyShowIn`/`NotShowIn`/`Hidden`; `corewmctl launch` e `corewmctl autostart`; voce `.desktop` per le Impostazioni; `terminal = "xdg-terminal-exec"` per il terminale predefinito XDG.
- Suggerimenti (tooltip) su tutti gli elementi della barra; tray di serie a destra.
- Un bus D-Bus per utente e console: ogni sessione Core:WM ha il suo (`$XDG_RUNTIME_DIR/corewm/bus-tty2`…), così Firefox, le app GNOME e i portali aprono le finestre sulla console giusta; i servizi partono su richiesta come sul bus dell'utente. I portachiavi (`org.freedesktop.secrets`, KWallet) restano uno solo: `corewmctl dbus-bridge` li inoltra dal bus dell'utente (`COREWM_BRIDGE` per scegliere i nomi, `COREWM_BUS=user` per usare il bus condiviso). Da un terminale della stessa console fuori dalla sessione: `export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/corewm/bus-tty2`.
- A colonne una finestra massimizzata è una colonna larga quanto lo schermo, da sola: scorre con le altre (Super+frecce, Super+rotella, tre dita sul touchpad), come in Niri; nella disposizione principale + pila copre lo spazio e Super+frecce porta in cima la finestra attiva.
- Aggancio trascinando (come Niri e Hyprland), anche tra monitor diversi: una finestra in tessera trascinata sul bordo sinistro o destro di un'altra apre una colonna accanto, sopra o sotto entra nella sua colonna (l'altezza si divide in parti uguali), al centro le due si scambiano; nella disposizione principale + pila va prima (a sinistra o sopra) o dopo (a destra o sotto) dell'altra. Lasciata su un monitor dove sotto il puntatore non c'è una tessera (anche uno spazio vuoto), va nello spazio di quel monitor. Un riquadro mostra dove andrà, e vicino ai bordi dello schermo la striscia scorre.
- Il contorno delle finestre sta fuori dal contenuto (non copre più l'app). Nelle Impostazioni: distanza tra le finestre (`gap`, "theme" o pixel) e margine dai bordi dello schermo (`margin`).
- Le finestre nuove compaiono dal loro tasto nella barra; il terminale della linguetta va in tessera come le altre finestre.
- Icone nitide: si chiedono al tema nella misura esatta in pixel dello schermo; CoreHack Neon v2 ha un alone stretto, pensato per restare netto anche nelle misure piccole.
- `Super+Tab`: le finestre dello spazio attivo in piccolo, come Exposé, con le miniature vive, in righe e colonne; Tab scorre in ordine, le frecce si muovono per righe e colonne (su e giù cambiano riga, alla miniatura più vicina), Home e Fine vanno alla prima e all'ultima, il mouse sceglie; Invio o clic attivano, Esc chiude; `S` le ordina per applicazione (`corewmctl expose`). Con la vista aperta le azioni di fuoco e di spostamento si muovono nella griglia e *massimizza* attiva la scelta: con Core:handy l'indice che punta e la mano che sfoglia navigano fra le miniature, la mano che si avvicina sceglie; sfogliare in alto o in basso cambia spazio e la vista si riapre sulle sue finestre. Azioni per scorciatoie e gesti: `expose`, `expose-select`, `expose-close`.
- Animazioni delle finestre (comparsa, chiusura, spostamento delle tessere) con velocità regolabile: `animations = "off" | "fast" | "normal" | "slow"` o millisecondi, anche in Impostazioni.
- Linguetta Terminale: fermandosi sopra compare l'elenco dei terminali aperti, per attivarne uno o aprirne un altro.
- I pannelli della shell (anello, linguette, impostazioni, opzioni, sessione, panoramica) restano sempre sulla scena e si aprono ingrandendosi, invece di creare e distruggere una superficie a ogni apertura.
- Console: Core:WM usa rigorosamente la console da cui parte. `corewm-session` fissa la sessione logind di quella console (con più window manager su più console libseat poteva prendere quella di un altro) e rifiuta di partire dal terminale di un'altra sessione grafica; tornando sulla sua console ION ridisegna tutto e riporta a sé le app attivate da D-Bus e systemd.
- Tema di icone CoreHack Neon incluso, per la shell e per le app.
- Finestre con l'angolo tagliato in alto a sinistra (la barra e il titolo seguono il taglio) e in basso a destra, arrotondato di 4 px negli altri due; anche le app con la barra propria.
- Barra personalizzabile: componenti (anello, spazi, lanciatori, tray, attività, allarme, risorse, rete, ora) in tre zone, con ordine e zona a scelta da Impostazioni → Barra o da `[bar]` in `corewm.toml`; lanciatori di app (clic destro: sposta, togli); tasselli delle attività ridisegnati.
- Anello al centro dello schermo, con le righe che escono dal lato dello spicchio scelto; icone in stile Core:Hack per spicchi, righe e app (vedi `shell/icone/LEGGIMI.md`).
- Opzioni dell'host rifatte: anteprima della barra, gettoni per ambiente, tipo e gruppo, tavolozza di colori, note su più righe, aiuto per ogni campo.
- Schema chiaro/scuro alle app: il file dei portali si chiama ora `corewm-portals.conf` (xdg-desktop-portal cerca il nome del desktop in minuscolo: prima non veniva letto), `gtk-3.0/settings.ini` segue lo schema; `dconf` fra le dipendenze.
- Shell più leggera senza GPU (antialiasing senza framebuffer MSAA) e riavviata in mezzo secondo se cade; uscita dalla sessione immediata.
- Scala dei monitor (DPI): automatica dai millimetri dichiarati dal monitor, o dalla risoluzione quando mancano (VM: 2560×1440 → 125%); `scale = 1.5` in `corewm.toml` o in Impostazioni; la scala arriva alle app (frazionaria a Qt, GTK4, foot…) e le barre Next restano nitide.
- Le finestre nuove occupano tutto lo schermo (`larghezza_colonne`); le app lanciate si aprono sul monitor dove sta il puntatore.
- Task manager: le finestre della stessa app si raggruppano quando non stanno più nella barra (o sempre, per categoria, o mai: `group_tasks`); i tasselli si stringono fino all'icona. Menu contestuale per le icone del tray (anche i sottomenu), clic centrale e rotella.
- Le finestre X11 senza classe (splash di LibreOffice) restano fluttuanti al centro con la loro misura.
- Supporto Adwaita/libadwaita: le app GNOME tengono la loro barra (niente doppia barra) con il contorno Core:WM tutto intorno, si spostano e ridimensionano dalla loro barra; i colori del tema passano alle app GTK3 e GTK4 e l'accento GNOME segue quello del tema (`adwaita`, `decorations` in `corewm.toml` e in Impostazioni).
- Le finestre restano dentro la loro cornice anche quando l'app cambia misura da sé (foot con Ctrl +/−); regole `floating` in `corewm.toml` e `corewmctl windows` per scriverle.

## Novità della 0.5.0

- **ION**, il compositore Wayland di Core:WM (`corewm-ion` 0.3.0), con la sessione `Core:WM` per GDM, SDDM, LightDM e greetd.
- Funziona con e senza GPU: OpenGL ES su una scheda vera, disegno software con pixman su VM e schede senza 3D (display standard di Proxmox/QEMU, qxl, simpledrm, ast, mgag200).
- Schermo intero e massimizzazione, blocco dello schermo integrato e inattività (swayidle, idle-inhibit), app X11 con xwayland-satellite.
- Console remote e VM: cattura della tastiera, puntatore bloccato e movimento relativo; `Mod+Esc` rilascia sempre (un clic nella finestra ricattura la tastiera).
- Screenshot e condivisione dello schermo (grim, wf-recorder, xdg-desktop-portal-wlr).
- Contorno della finestra nel colore dell'ambiente dell'host, nodi esagonali alle giunzioni, input di gruppo (`Mod+G`).
- Font CoreHack Mono predefinito, temi chiari e scuri riconosciuti in automatico, task manager nella barra, tasto dell'anello configurabile.

## Cosa c'è

| Parte | Cosa fa |
| --- | --- |
| Barra | Pulsante dell'anello, nido d'ape dei 7 spazi di lavoro, tray, task manager, allarme (sei sfere) per le notifiche critiche, risorse, ora |
| Task manager | Un tassello smussato per finestra con icona, esagono dell'ambiente e nome dell'host o dell'app; ciano la finestra attiva. Clic: porta in primo piano; sulla finestra attiva la riduce nella barra, e un altro clic la ripristina com'era. Clic centrale: chiude. Clic destro: menu con riduci/ripristina, opzioni dell'host, chiudi. Stati sul tassello: non risponde, attenzione, ambiente, spazio, terminale sganciabile, audio, tastiera catturata, avanzamento e contatori dell'app, app in avvio. Mod+Ctrl+1…9: l'N-esimo task; rotella su un gruppo: la finestra successiva |
| Anello (`Super` da solo, modificabile) | Sei spicchi. Sopra, a icone: App (W), Sistema (E), Impostazioni (Q); sotto, a elenco: Host (D), Scenari (S), File recenti (A). Ogni spicchio è anche un pulsante (clic o Maiusc+Invio): tutte le app, monitor delle risorse, impostazioni, gestore degli host, gestore degli scenari, file manager. Ricerca unica su app, documenti, host e scenari; anche comandi, con la shell dell'utente (`$SHELL`), in sottofondo o nel terminale (`>` davanti per avere solo quelli) |
| Tutte le app | `Super+P` o un clic sullo spicchio App: griglia a tutto schermo con ricerca, filtri per tipologia (categorie freedesktop) e ordine per tipologia o per nome; mostra le app secondo la specifica Desktop Entry (`corewmctl apps`: Hidden, NoDisplay, OnlyShowIn/NotShowIn, TryExec) e le avvia con `corewmctl launch`; clic destro = azioni del `.desktop` |
| Spazi a nido d'ape | Tasto centrale tenuto o `Super+Esc`: il nido dei 7 spazi con le miniature; `Super+1…7` per spostarsi, con `Shift` si porta la finestra; `Super+Tab` le finestre in piccolo, `Super+Shift+Tab` il nido |
| Core:File | File manager a uno o due pannelli: questa macchina e host via SFTP/sshfs, coda delle copie, cestino, anteprima, ricerca, permessi, ACL e checksum (`corewm-file`) |
| Core:Link | App per Android: i file del telefono in Core:File via Bluetooth ([android/](android/LEGGIMI.md)) |
| Core:Cal | Calendario, attività e promemoria: archivio locale `.ics`, CalDAV, Google, Microsoft 365, abbonamenti; todo.txt, CSV, Markdown, Org-mode (`corewm-calendar`) |
| Core:Project | Progetti e attività in locale: raccolta, oggi, settimana, albero WBS, bacheca, dipendenze, ore, ricorrenze, scadenze in Core:Cal, JSON e CSV (`corewm-project`) |
| Core:Edit | Editor di testo: menu, schede, colori della sintassi, cerca e sostituisci con espressioni regolari complete e anteprima, cerca nei file, file locali e sugli host via ssh con il controllo delle modifiche esterne, salvataggio come amministratore (`corewm-edit`) |
| Core:view | Visualizzatore sul modello di Anteprima: immagini (anche HEIC, AVIF, JPEG XL e RAW) e PDF con ricerca, selezione del testo, indice e collegamenti; miniature, ispettore con EXIF e posizione, presentazione (`corewm-view`) |
| Core:Zettel | Note Zettelkasten in Markdown, compatibili con zettelnote e Obsidian: editor con anteprima, grafo dei collegamenti, backlink, menzioni non collegate, rinomina che aggiorna i collegamenti (`corewm-zettel`) |
| Morrigan | Auditor di sicurezza, programma a sé ([github.com/guidocauli/morrigan](https://github.com/guidocauli/morrigan)): Core:WM lo apre se è installato, con gli host dell'inventario |
| Linguette | Terminale rapido, Notifiche, Appunti (password mascherate), Host, Note; `Super+F1…F5` |
| Dischi (Core:File) | Dischi e file system: panoramica dello spazio usato sui file system dei dischi, dischi con partizioni e volumi (LUKS, LVM), rimovibili con monta, smonta, espelli e formatta (udisks2: FAT32, exFAT, NTFS, ext4, Btrfs, XFS, F2FS; una partizione, o il disco intero con tabella GPT, MBR o senza tabella), tutti i montaggi (dischi, rete, memoria, altri) con lo spazio occupato |
| Host | Inventario in `hosts.toml` con regole per nome; host ssh, sftp, ftp, http e https (`protocollo`), ciascuno con la sua icona: i web si aprono col browser predefinito; opzioni contestuali (`Super+O` sulla finestra attiva, clic destro nel pannello) salvate in `hosts.local.toml` |
| Su più host | Lo stesso comando su un gruppo, un ambiente o una scelta di host, in parallelo via ssh, con l'uscita e l'esito di ognuno (linguetta Host → Su più host, `corewmctl multi`) |
| Stato degli host | Controllo periodico (porta ssh, poi ping): pallino verde, giallo o rosso nella linguetta Host e notifica quando un host cade o torna |
| Tunnel | Port forward salvati (`[tunnel]`), aperti e chiusi con un clic dalla linguetta Host; la barra conta quelli aperti |
| Snippet | Comandi ricorrenti (`[snippet]`) dalla ricerca dell'anello: eseguiti sull'host della finestra attiva, o copiati |
| Ricerca dell'anello | Oltre ad app, host, documenti e scenari: calcoli, subnet, byte, timestamp (Invio copia), comandi con `>`, snippet con `!`, `+ nome` salva lo stato come scenario |
| Regole per app | Spazio, monitor, fluttuante o tessera, larghezza, massimizzata per ogni app (`[rules]`, Impostazioni → Spazi di lavoro) |
| Sessione | Le finestre (app, sessioni ssh, spazi, monitor) si ricordano e si riaprono al login (`[services] session = "restore"`) |
| Registrazione e QR | Registrazione dello schermo, di una finestra o di un'area (Ctrl+Stamp o anello: scelta come per le schermate, audio del sistema o del microfono, MP4/MKV/GIF, fotogrammi, conto alla rovescia; wf-recorder, ● REC nella barra), lettura di un QR dallo schermo, QR dal testo degli appunti |
| Blocco dello schermo | Integrato e predefinito (`lock = "corewm"`, `Super+L`): schermata di blocco della shell con PAM (serve il modulo PAM di Quickshell). Con `lock = "swaylock -f"` o un altro comando si usa un programma esterno |
| Finestre | Due disposizioni per spazio: colonne su una striscia che scorre, come Niri (predefinita), oppure principale + pila; fessure costanti e nodi esagonali alle giunzioni. Barra del titolo Next disegnata da ION: titolo a trapezio, ambiente dell'host, pulsanti ◇/◆ (fluttuante) e × (chiudi). Doppio clic sulla barra: tessera ↔ fluttuante. Trascinando la barra di una tessera la si scambia con quella su cui la si lascia; trascinando una fluttuante la si sposta. I dialoghi, le finestre a misura fissa e quelle con la misura minima più grande della tessera nascono fluttuanti |
| Ambienti | Il contorno della finestra prende il colore dell'ambiente dell'host (produzione, test, manutenzione) e la barra ne mostra il nome |
| Sessione | Menu per bloccare, uscire, sospendere, riavviare e spegnere (`Super+Shift+Esc`), con icone e «Salva la sessione» per riaprire le finestre al prossimo login |
| Alimentazione | Attenuazione, blocco, standby dei monitor (DPMS) e azione di sistema per inattività, con tempi propri a batteria; soglie di batteria bassa e critica; azione alla chiusura del coperchio (Impostazioni → Alimentazione, `[power]`, `corewmctl dpms`) |
| Temi | Next, Next chiaro, Ambra, Alto contrasto; temi propri in `~/.config/corewm/themes/`; colori primario e secondario scelti dall'utente con qualunque tema. Ogni tema è chiaro o scuro (dichiarato con `scheme`, altrimenti riconosciuto dalla luminosità del fondo); cambiando tema la preferenza passa alle app GTK, Qt e al portale |
| Lingue | Tutti i testi sono a chiavi: italiano e inglese inclusi, altre lingue in `~/.config/corewm/lang/<codice>.toml` |

## Account Google e Microsoft (Core:Cal)

Per gli account normali Core:Cal usa un client OAuth suo, uno per Google e uno per Microsoft. Così l'utente scrive solo l'indirizzo email e accede dal browser. I client si registrano una volta sola per chi compila e distribuisce Core:Cal; non vanno nel repository.

- **Dove vanno**: in `oauth.env` nella cartella dei sorgenti (vedi `oauth.env.example`, ignorato da git), che `make` inserisce in `corewm-cal`; oppure, senza ricompilare, in `~/.config/corewm/calendar-oauth.toml` o `/etc/corewm/calendar-oauth.toml`:
  ```toml
  [google]
  client_id = "….apps.googleusercontent.com"
  client_secret = "…"
  [microsoft]
  client_id = "…"
  ```
  Un account può sempre usare un client proprio («Client OAuth proprio» nell'app, `--client-id` dalla riga di comando).
- **Google** (console.cloud.google.com):
  1. un progetto;
  2. "API e servizi" → abilitare **Google Calendar API** e **Google Tasks API**;
  3. "Schermata consenso OAuth": tipo **Esterno**, scope `…/auth/calendar` e `…/auth/tasks`. Lo stato va portato a **In produzione**: in "Test" i token durano 7 giorni e possono accedere solo gli utenti di prova. Finché l'app non è verificata da Google, all'accesso compare l'avviso "app non verificata" (si prosegue con "Avanzate"), e il limite è di 100 utenti;
  4. "Credenziali" → "ID client OAuth" di tipo **App desktop**: client ID e client secret (per le app desktop il secret non è riservato).
- **Microsoft** (portale Entra, "Registrazioni app"):
  1. nuova registrazione con tipi di account **"qualsiasi directory organizzativa e account Microsoft personali"** (così valgono Outlook.com e Hotmail oltre a Microsoft 365);
  2. "Autenticazione" → piattaforma **App per dispositivi mobili e desktop** con URI di reindirizzamento `http://localhost`; **"Consenti flussi client pubblici" = Sì** (per l'accesso con codice);
  3. "Autorizzazioni API" → Microsoft Graph, delegate: `Calendars.ReadWrite`, `Tasks.ReadWrite`, `offline_access`;
  4. l'ID dell'applicazione (client) è il client ID; non serve un secret. Alcune organizzazioni richiedono il consenso di un amministratore per le app esterne.
- Senza client, per Google resta l'**indirizzo segreto in formato iCal** del calendario (Impostazioni di Google Calendar) come abbonamento, in sola lettura.

## Dipendenze

L'installatore controlla e installa tutto. A mano:

```
Arch:    sudo pacman -S --needed go rust make pkgconf seatd libinput mesa pixman libxkbcommon systemd-libs wayland fontconfig
         sudo pacman -S --needed foot wl-clipboard cliphist swayidle grim xdg-utils btop xwayland-satellite xdg-desktop-portal-wlr xdg-desktop-portal-gtk wlr-randr dbus glib2 dconf openssh sshfs acl poppler wf-recorder ffmpeg zbar qrencode udisks2 util-linux dosfstools exfatprogs ntfs-3g e2fsprogs btrfs-progs xfsprogs f2fs-tools iputils xdg-user-dirs libnotify gvfs gvfs-smb gvfs-nfs cifs-utils nfs-utils open-iscsi 7zip xz zstd bzip2 gnupg pinentry libpulse alsa-utils pipewire pipewire-pulse wireplumber nmap arp-scan polkit quickshell
Debian:  sudo apt install golang cargo make pkg-config libseat-dev libinput-dev libgbm-dev libegl-dev libdrm-dev libpixman-1-dev libxkbcommon-dev libudev-dev libwayland-dev fontconfig
         sudo apt install foot wl-clipboard cliphist swayidle grim xdg-utils btop xdg-desktop-portal-wlr xdg-desktop-portal-gtk dbus-daemon libglib2.0-bin dconf-cli openssh-client sshfs acl poppler-utils wf-recorder ffmpeg zbar-tools qrencode udisks2 util-linux dosfstools exfatprogs ntfs-3g e2fsprogs btrfs-progs xfsprogs f2fs-tools iputils-ping xdg-user-dirs libnotify-bin gvfs-backends gvfs-fuse cifs-utils open-iscsi 7zip xz-utils zstd bzip2 gnupg pinentry-qt pulseaudio-utils alsa-utils pipewire pipewire-pulse pipewire-bin wireplumber nmap arp-scan pkexec
Fedora:  sudo dnf install golang cargo make pkgconf-pkg-config libseat-devel libinput-devel mesa-libgbm-devel mesa-libEGL-devel libdrm-devel pixman-devel libxkbcommon-devel systemd-devel wayland-devel fontconfig
         sudo dnf install foot wl-clipboard cliphist swayidle grim xdg-utils btop xdg-desktop-portal-wlr xdg-desktop-portal-gtk dbus-daemon glib2 dconf openssh-clients fuse-sshfs acl poppler-utils wf-recorder ffmpeg-free zbar qrencode udisks2 util-linux dosfstools exfatprogs ntfsprogs e2fsprogs btrfs-progs xfsprogs f2fs-tools iputils xdg-user-dirs libnotify gvfs-smb gvfs-nfs gvfs-fuse cifs-utils nfs-utils iscsi-initiator-utils p7zip-plugins xz zstd bzip2 gnupg2 pinentry-qt pulseaudio-utils alsa-utils pipewire pipewire-pulseaudio pipewire-utils wireplumber nmap arp-scan polkit
```

Quickshell è nei repository ufficiali di Arch (extra), in COPR su Fedora; su Debian, Ubuntu e RHEL/AlmaLinux/Rocky va compilato dal sorgente. Su RHEL e derivate l'installatore abilita EPEL e CRB; foot, grim, swayidle, wf-recorder e gli altri strumenti Wayland lì non ci sono e vengono saltati. `swayidle` è un programma a sé (blocco prima della sospensione), non richiede Sway. Il blocco dello schermo è quello integrato di Core:WM e usa il modulo PAM di Quickshell: l'installatore avvisa se manca. Per le app X11 serve `xwayland-satellite`. Serve Rust 1.85 o più recente (Debian 13 va bene, Ubuntu 24.04 no): se quello della distribuzione è vecchio l'installatore propone rustup, che si installa nella home senza toccare il sistema.

Uso delle dipendenze facoltative:

| Pacchetto | Uso |
| --- | --- |
| `foot` | Terminale predefinito e linguetta Terminale |
| `wl-clipboard`, `cliphist` | Appunti e cronologia degli appunti |
| `swayidle` | Blocco prima della sospensione |
| `grim` | Screenshot, miniature, contagocce del selettore di colore |
| `wf-recorder` | Registrazione dello schermo |
| `ffmpeg` (Fedora: `ffmpeg-free`) | Registrazioni in GIF e anteprima del video finito |
| `zbar`, `qrencode` | Lettura e generazione dei codici QR |
| `xdg-utils`, `xdg-user-dirs` | Apertura di file e host http/https/ftp con l'app predefinita; cartelle Documenti, Video |
| `btop` | Monitor delle risorse (spicchio Sistema) |
| `openssh` | Host ssh/sftp, agente, chiavi, `ssh-copy-id` |
| `sshfs`, `acl`, `glib2`, `poppler` | Core:File: host via sshfs, ACL, cestino (gio), anteprima dei PDF |
| `gnupg`, `pinentry` | Core:File: cifratura a chiave pubblica OpenPGP (Cifra per…, Decifra, chiavi) |
| `7zip`, `xz`, `zstd`, `bzip2` | Core:File: archivi 7z, zip con password o a volumi (7-Zip), tar.xz, tar.zst, tar.bz2 (zip, tar e tar.gz non ne hanno bisogno) |
| `gvfs` (+ `gvfs-smb`, `gvfs-nfs`, `gvfs-fuse`) | Core:File: montaggi SMB, NFS, FTP e WebDAV senza privilegi (`gio mount`) |
| `cifs-utils`, `nfs-utils` (Debian: `nfs-common`) | Core:File: montaggi SMB e NFS all'avvio del sistema (systemd automount). Su Debian e Ubuntu `nfs-common` è solo suggerito e non si installa da solo: porta con sé `rpcbind`, un servizio in ascolto sulla rete |
| `open-iscsi` (Fedora: `iscsi-initiator-utils`) | Core:File: volumi iSCSI |
| `ptscry` | Terminali sganciabili: sessioni persistenti dei terminali di Core:WM, da sganciare e riagganciare anche dopo il logout ([guidocauli/ptscry](https://github.com/guidocauli/ptscry), installazione per l'utente o server di sistema) |
| `udisks2`, `util-linux` | Core:File, Dischi: monta, smonta, espelli e formatta senza root (udisks2, polkit); dischi e partizioni (lsblk) |
| `dosfstools`, `exfatprogs`, `ntfs-3g` (Fedora: `ntfsprogs`), `e2fsprogs`, `btrfs-progs`, `xfsprogs`, `f2fs-tools` | Core:File, Formatta: crea i file system FAT32, exFAT, NTFS, ext4, Btrfs, XFS e F2FS (`mkfs.*`, usati da udisks2); ne basta uno, quelli che mancano restano non disponibili nel dialogo con il pacchetto da installare. Per montarli: exFAT e NTFS (ntfs3) sono nel kernel, ntfs-3g è l'alternativa FUSE |
| `iputils` | Ping e stato degli host |
| `libnotify` | Notifiche della batteria e di errore di `corewmctl` |
| `pipewire`, `pipewire-pulse`, `wireplumber` | Server audio: l'installatore li propone e, se c'è PulseAudio, chiede se sostituirlo (pipewire-pulse lo rimpiazza; le app continuano a funzionare) |
| `libpulse` / `pulseaudio-utils` (`pactl`) | Audio con PulseAudio o PipeWire (pipewire-pulse): volume, dispositivi, mixer. Con PipeWire senza pipewire-pulse si usano `wpctl` e `pw-dump`, già installati con PipeWire |
| `alsa-utils` (`amixer`) | Audio senza server (solo ALSA): volume e muto di Master e Capture |
| `xwayland-satellite` | App X11 |
| `xdg-desktop-portal-wlr`, `xdg-desktop-portal-gtk` | Condivisione dello schermo, selettori di file, schema chiaro/scuro alle app |
| `wlr-randr` | Configurazione dei monitor |
| `networkmanager` (Debian: `network-manager`, Fedora: `NetworkManager`; + `networkmanager-openvpn` per OpenVPN) | Impostazioni → Rete: Wi‑Fi, cablata, VPN (`nmcli`) |
| `bluez` | Impostazioni → Bluetooth, telefoni in Core:File |
| `systemd` | Impostazioni → Lingua e utenti: data e ora, lingua e formati (`timedatectl`, `localectl`) |
| `shadow` (Debian: `passwd`, Fedora: `shadow-utils`), `polkit` | Impostazioni → Lingua e utenti: utenti (`useradd`, `chpasswd`, `gpasswd`), con autorizzazione `pkexec` |
| `pacman-contrib` (Arch) | Impostazioni → Aggiornamenti: controllo senza toccare i database di pacman (`checkupdates`) |
| `dnf5-plugins` o `dnf-plugins-core` (Fedora, RHEL) | Impostazioni → Aggiornamenti: avviso di riavvio necessario (`needs-restarting`) |
| `flatpak` | Impostazioni → Aggiornamenti: app Flatpak (aggiornamenti, ricerca, installazione) |
| `cups` (Debian: `cups`, `cups-client`, `cups-bsd`; Fedora: `cups`, `cups-client`) | Impostazioni → Stampanti: stampanti, coda, opzioni, pagina di prova; aggiungere e togliere con polkit. Su Arch l'installatore propone di abilitare `cups.socket` |
| `foomatic-db-engine`, `foomatic-db-ppds`, `foomatic-db-nonfree-ppds`, `gutenprint`, `foomatic-db-gutenprint-ppds` (Debian: `foomatic-db-compressed-ppds`, `openprinting-ppds`, `printer-driver-gutenprint`; Fedora: `foomatic`, `foomatic-db-ppds`, `gutenprint-cups`); `hplip` per HP | Impostazioni → Stampanti: i driver del database OpenPrinting per le stampanti senza IPP Everywhere. Si installano anche dalla pagina stessa |
| `nss-mdns` (Debian: `libnss-mdns`), `cups-ipp-utils` su Debian e `cups-ipptool` su Fedora | Impostazioni → Stampanti: stampanti raggiunte con il nome in rete (`.local`), che resta valido se cambia l'indirizzo IP. Su Arch va aggiunto `mdns_minimal [NOTFOUND=return]` prima di `resolve` nella riga `hosts:` di `/etc/nsswitch.conf` |
| `sane` (Debian: `sane-utils`, Fedora: `sane-backends`; + `sane-airscan` per gli scanner di rete eSCL e WSD) | Impostazioni → Stampanti, Scanner (`scanimage`) |
| `pass` | Impostazioni → Portachiavi: password cifrate con GPG (password store), anche sincronizzate con git |
| `gnome-keyring` (o `keepassxc`) | Servizio dei segreti per le password delle app (browser, posta, Remmina); si sblocca al login con `pam_gnome_keyring` |
| `restic` (+ `rclone` per i servizi remoti e cloud) | Impostazioni → Backup: backup cifrati e incrementali, pianificati con i timer utente di systemd. Su RHEL da EPEL |
| `at-spi2-core` (+ `orca`) | Impostazioni → Accessibilità: bus dell'accessibilità e lettore dello schermo Orca per le app GTK e Qt e i controlli della shell |
| `dbus`, `dconf` | Bus D-Bus per sessione, impostazioni GTK/GNOME |

Il carattere predefinito è **CoreHack Mono**, incluso nel pacchetto: `make install` lo copia in `~/.local/share/fonts/corewm/`. Core:WM fa da servizio notifiche: non servono mako o dunst.

## Installazione

**Dal repository** (dalla 2026.12.16, il modo più semplice): repository firmato per Debian e Ubuntu (APT), Fedora e RHEL (DNF) e Arch (pacman), amd64 e arm64. `corewm-suite` installa tutto alla stessa versione, con Morrigan e ptscry, e poi si aggiorna con il sistema (anche da Impostazioni → Aggiornamenti):

Aggiungere il repository e la sua chiave (APT, DNF o pacman, riconosciuto da solo):

```
curl -fsSL https://guidocauli.github.io/corewm/corewm-repo.sh | bash
```

oppure, in un colpo solo, anche installare la suite:

```
curl -fsSL https://guidocauli.github.io/corewm/corewm-repo.sh | bash -s -- --install
```

Con zsh è lo stesso, `| zsh` e `| zsh -s -- --install`. I privilegi li chiede lo script, con `sudo`. Per togliere il repository: `--remove`.

Lo script riconosce la famiglia, mette la chiave (quella scaricata vale solo con l'impronta `8AFCCEA31F7A420AA11AB89FE144AF3920548A09`), aggiunge il repository (`/etc/apt/sources.list.d/corewm.sources`, `/etc/yum.repos.d/corewm.repo` o la sezione `[corewm]` di `/etc/pacman.conf`) e, con `--install`, installa la suite; i comandi a mano sono su https://guidocauli.github.io/corewm/repo/. Seraph diventa il greeter solo se greetd ha ancora la configurazione della distribuzione. Togliendo `corewm-suite` si toglie anche il repository (i componenti restano). Quickshell va installato a parte dove la distribuzione non lo ha.

**Con l'installatore** (dai sorgenti o dal pacchetto con i binari):

```
./install.sh
```

Distribuzioni minime: Ubuntu 24.04, Linux Mint 22, Debian 12, Fedora 40, RHEL/AlmaLinux/Rocky 9, Arch. Provate da zero in container: Ubuntu 24.04 (Quickshell con il Qt privato, Go 1.26 dai repository, Rust con rustup, greetd e Seraph) e AlmaLinux 9 (EPEL e CRB, Quickshell con il Qt di EPEL e gcc-toolset, wayland-protocols compilati a parte, greetd compilato da sorgente con servizio, utente `greeter` e file PAM). Su RHEL 9 mancano dai repository foot, cliphist, swayidle, grim, wlr-randr, wf-recorder, xwayland-satellite e xdg-desktop-portal-wlr: Core:WM funziona, ma senza le funzioni che li usano (il terminale va scelto nelle impostazioni).

**Pacchetti con i binari già compilati**: ogni release su GitHub ha, oltre ai sorgenti, `corewm-X.Y.Z-linux-amd64.tar.gz` e `corewm-X.Y.Z-linux-arm64.tar.gz` (con i `.sha256`). Sono i sorgenti con `bin/` già pronto: corewmctl, corewm-index, corewm-cal, corewm-zk e ION. Si scompatta il pacchetto e si avvia l'installatore che contiene, come sopra. L'installatore li riconosce (`bin/.precompilato`) e non compila: non servono Go, Rust e le librerie di sviluppo, solo quelle di esecuzione di ION (libseat, libinput, gbm, EGL, pixman, xkbcommon, udev, wayland). Servono glibc 2.39 o più recente: Ubuntu 24.04, Debian 13, Fedora 40, Arch; sulle distribuzioni più vecchie (Debian 12, RHEL 9) si usano i sorgenti. L'installatore controlla architettura e glibc prima di cominciare. Un pacchetto così si fa anche a mano, per la macchina su cui si è: `make dist-bin` (in `dist/`).

**Pacchetti delle distribuzioni** (dalla 2026.12.15): ogni release ha anche i `.deb` (Debian 13, Ubuntu 24.04 e successive), gli `.rpm` (Fedora 40 e successive) e i `.pkg.tar.zst` (Arch), per amd64 e arm64, uno per componente; si installano con il gestore dei pacchetti, che porta le dipendenze:

| Pacchetto | Contenuto | Dipende da |
| --- | --- | --- |
| `corewm-common` | corewmctl, corewm-index, il carattere CoreHack Mono | — |
| `corewm` | ION, la sessione (greeter e TTY), la shell in `/etc/xdg/quickshell/corewm`, Monarch, Inti, core-open, PAM del blocco schermo, menu delle app in pari dopo gli aggiornamenti | `corewm-common`, le librerie di ION (libseat, libinput, gbm, EGL e i driver Mesa, drm, pixman, xkbcommon, udev, wayland-server), fontconfig, D-Bus; Quickshell (su Arch obbligatorio; su Debian, Ubuntu e Fedora consigliato, perché lì va installato a parte) |
| `corewm-file` | Core:File | `corewm-common`; consigliati sshfs, acl, gio, poppler, gnupg, 7-Zip, xz, zstd, bzip2, gvfs, cifs-utils, nfs-utils, open-iscsi, polkit, gnome-keyring, udisks2, gli strumenti mkfs (dosfstools, exfatprogs, ntfs-3g, e2fsprogs, btrfs-progs, xfsprogs, f2fs-tools) |
| `corewm-cal` | Core:Cal e `corewm-cal` | consigliati `corewm-common` (tema) e libnotify |
| `corewm-zettel` | Core:Zettel e `corewm-zk` | consigliato `corewm-common` |
| `corewm-project` | Core:Project e `corewm-proj` | consigliati `corewm-common` e `corewm-cal` |
| `corewm-edit` | Core:Edit, l'editor di testo | `corewm-common`; consigliati openssh e polkit |
| `corewm-view` | Core:view, immagini e PDF | `corewm-common`; consigliati poppler, qpdf, exiftool, libheif |
| `corewm-seraph` | Seraph, il greeter | `corewm`, greetd |
| `corewm-suite` | metapacchetto (architettura `all`): la chiave e la configurazione del repository | tutti i pacchetti qui sopra alla stessa versione, `morrigan`, `ptscry` |
| `corewm-optional` | solo Arch: metapacchetto con tutte le dipendenze facoltative. Pacman le elenca ma non le installa; su Debian e Fedora ci pensano da soli `apt` e `dnf` | tutti gli `optdepends` dei pacchetti qui sopra, presi dai repository ufficiali; come server audio va bene quello già in uso (PipeWire o PulseAudio) |

```
sudo apt install ./corewm-common_*_amd64.deb ./corewm_*_amd64.deb ./corewm-file_*_amd64.deb   # Debian, Ubuntu
sudo dnf install ./corewm-common-*.x86_64.rpm ./corewm-*.x86_64.rpm                            # Fedora
sudo pacman -U corewm-common-*.pkg.tar.zst corewm-*.pkg.tar.zst                                  # Arch
```

Le app (Core:File, Core:Cal, Core:Zettel, Core:Project) si installano anche da sole, in qualsiasi desktop. Le dipendenze facoltative dei pacchetti sono le stesse della tabella in «Dipendenze» (`Recommends` su Debian e Fedora, `optdepends` su Arch). Al primo avvio della sessione la configurazione di partenza viene copiata da `/usr/share/corewm/config` in `~/.config/corewm`, senza toccare i file già presenti. Un'installazione utente (`make install`, in `~/.config/quickshell/corewm`) ha la precedenza sulla shell del pacchetto. I pacchetti si fanno anche a mano con `make pacchetti` (serve [nfpm](https://nfpm.goreleaser.com); in `dist/pacchetti/`); le dipendenze di ogni pacchetto, per famiglia, stanno nei file `pacchetti/*.yaml`.

**Pacchetti di prova per Arch**: `make pacchetti-test TEST=1` fa `dist/corewm-X.Y.Z-test1-arch-x86_64.tar.gz`, con X.Y.Z la versione successiva a quella del Makefile (`BASE=` per un'altra). I pacchetti hanno gli stessi nomi di quelli pubblicati e per pacman stanno tra la versione pubblicata e la prossima (`X.Y.Ztest1`): si installano sopra senza conflitti e la release li sostituisce con un normale `pacman -Syu`. Dentro l'archivio, `./prova.sh` aggiorna i componenti già installati, `--facoltativi` installa anche `corewm-optional`, `--controlla` cerca prima i conflitti, `--torna` rimette le versioni pubblicate.

Le release le compila GitHub Actions (`.github/workflows/release.yml`): un tag `vX.Y.Z` uguale alla `VERSIONE` del Makefile fa partire i test e la compilazione su runner amd64 e arm64 nativi, poi pubblica la release con i tre pacchetti e, come note, la sezione «Novità della X.Y.Z» di questo README. Da Actions → Release → «Run workflow» si rifà la release di un tag già esistente. I client OAuth di Core:Cal vengono, se ci sono, dai secret del repository `COREWM_GOOGLE_CLIENT_ID`, `COREWM_GOOGLE_CLIENT_SECRET` e `COREWM_MICROSOFT_CLIENT_ID`.

L'installatore riconosce la distribuzione (Arch, Debian/Ubuntu/Mint, Fedora/RHEL) e poi:

1. controlla le dipendenze e installa quelle mancanti, chiedendo prima di usare `sudo`;
2. cerca Quickshell e, se manca, propone la via adatta: repository (Arch, Fedora), AUR, COPR, oppure lo compila da sorgente (Debian, Ubuntu, Mint, RHEL e derivate), anche con un Qt privato se quello della distribuzione è più vecchio del 6.6;
3. compila `corewmctl` e installa shell e configurazione in `~/.local` e `~/.config`, senza toccare i file che hai già;
4. compila ION (alcuni minuti la prima volta) e, con `sudo`, installa la sessione **Core:WM** per i greeter;
5. se trova la riga di Core:WM lasciata da una versione precedente nella configurazione di Sway, la toglie (con copia di sicurezza);
6. propone [Morrigan](https://github.com/guidocauli/morrigan), l'auditor di sicurezza: scarica da GitHub l'ultima versione (il tag più recente, altrimenti `main`) e la installa con il suo installatore, dipendenze comprese, nello stesso prefisso; le voci di Morrigan nella shell compaiono da sole.

| Opzione | Effetto |
| --- | --- |
| `--dry-run` | Mostra cosa farebbe, senza cambiare nulla |
| `--yes` | Risponde sì a tutte le domande |
| `--no-packages` | Non installa pacchetti di sistema |
| `--seraph` | Installa anche Seraph, il greeter per greetd |
| `--morrigan` / `--no-morrigan` | Installa Morrigan senza chiedere / non lo installa né lo aggiorna (con `--update` si aggiorna se è già installato) |
| `--no-refresh` | Non aggiorna gli indici dei repository |
| `--update` | Aggiornamento: `git pull`, compilazione e installazione senza pacchetti né domande; la sessione si reinstalla (sudo) solo se ION o i suoi file sono cambiati; dentro Core:WM riavvia la shell |
| `--uninstall` | Toglie Core:WM e, se vuoi, la sessione e la configurazione |
| `--lang it` / `en` | Lingua dei messaggi (predefinita: quella del sistema) |

Senza installatore:

```
make install                   # corewmctl, shell, font e configurazione (come utente)
make install-comp              # compila ION in ~/.local/bin (come utente)
sudo make install-session      # corewm-ion e corewm-session in /usr/local/bin,
                               # voce "Core:WM" in /usr/share/wayland-sessions
```

Solo **Core:File**, in qualsiasi desktop (GNOME, KDE, Sway, X11…), senza shell, ION e sessione:

```
make install-file              # corewm-file, corewmctl (il motore dei file), corewm-index e la voce nel menu
make uninstall-file
```

Servono Quickshell e Go per compilare `corewmctl`. Senza configurazione di Core:WM, Core:File usa il tema di default Next con il suo carattere CoreHack Mono (ne porta una copia). Se manca il tema di icone di Core:WM, usa quello di GTK.

## Avvio

- **GDM, SDDM, LightDM**: nella schermata di accesso si sceglie la sessione **Core:WM** (KDM non esiste più: al suo posto c'è SDDM, che legge la stessa cartella).
- **greetd** (tuigreet, gtkgreet): `command = "corewm-session"`.
- **Cambio utente**: nel menu di fine sessione (Super+Shift+Esc) c'è «Cambia utente» con LightDM, SDDM e GDM: la sessione si blocca e si torna alla schermata di accesso, dove può entrare un altro utente; la sessione resta aperta e si ritrova sbloccandola. Con greetd, ly o dalla console la voce non compare (non c'è un greeter a cui tornare: si accede da un'altra console). Da terminale: `corewmctl switch-user --lock` (`--check` dice se si può).
- **Programmi aperti in un'altra console**: molti programmi tengono una sola istanza per profilo (Firefox e Thunderbird dicono di essere già in esecuzione; Chromium, Chrome, Brave, VS Code e le app Electron aprono la finestra sull'altra console; LibreOffice e Telegram fanno lo stesso). Quando ne apri uno da Core:WM e è già aperto in un'altra tua sessione, per esempio su tty2 mentre lavori su tty3, Core:WM chiede se chiuderlo su tty2 (con garbo: di solito ripristina finestre e schede) e aprirlo su tty3, oppure aprirlo su tty3 con un **profilo separato** (in `~/.local/share/corewm/profiles/APP-tty3`). La scelta si può ricordare per ogni app (`[instances]` in corewm.toml: `firefox = "close"`, `"separate"` o `"ask"`). Da terminale: `corewmctl launch ID --takeover` o `--separate`. I programmi che si aprono più volte (terminali, editor…) non si toccano.
- **core-open**, l'xdg-open di Core:WM: apre file e URL con l'app predefinita passando dallo stesso controllo, così anche i link aperti da un terminale o da un'altra app fanno la domanda invece di finire sull'altra console. Nelle sessioni Core:WM `xdg-open` porta a `core-open` (`corewm-session` mette `~/.local/share/corewm/bin` in testa al PATH; `COREWM_XDG_OPEN=0` lo disattiva); senza un'app predefinita si passa all'xdg-open del sistema. Le app che aprono i link con i portali o con GIO non passano da xdg-open e non sono coperte.
- **Console**: si accede su una TTY e si scrive `corewm-session`; per partire in automatico sulla tty1 si aggiunge al profilo della shell `[ "$(tty)" = /dev/tty1 ] && exec corewm-session`.

`corewm-session` imposta l'ambiente Wayland (`XDG_CURRENT_DESKTOP=CoreWM`, Firefox, Qt, SDL, Electron, Java), prende la tastiera da `localectl`, legge le variabili da `~/.config/corewm/environment`, apre un bus D-Bus se manca e avvia `corewm-ion --session`. In modalità sessione il compositore avvia la shell e la riavvia se cade, esegue i comandi di `~/.config/corewm/startup` (uno per riga) e passa l'ambiente a D-Bus e a systemd, così i portali (`corewm-portals.conf`, backend GTK) trovano il display. Il registro è in `~/.local/state/corewm/session.log`.

Da TTY o da un greeter `corewm-ion` usa DRM/KMS sulla GPU primaria (o quella in `COREWM_DRM`), una sessione libseat (logind o seatd), libinput (tap sul touchpad attivo) e dmabuf per i client accelerati. I monitor collegati si affiancano da sinistra a destra, anche a caldo; `Ctrl+Alt+F1…F12` cambia console. I cursori con nome (freccia, mano, testo, mirino, attesa…) li disegna il compositore in stile Next; le app che mandano una propria immagine di cursore la vedono così com'è.

## Tasti

| Tasto | Azione |
| --- | --- |
| `Super` (premuto e rilasciato da solo) | Anello. Si cambia in Impostazioni → Tastiera e mouse → Scorciatoie (`ring_key`: `Super+Space`, `Menu`, `F12`, `Ctrl+Alt+H`…) |
| `Super+Invio` | Terminale (sganciabile con ptscry) |
| `Super+1…7` | Spazio di lavoro per numero; con `Shift` porta la finestra |
| `Super+Tab` | Finestre dello spazio in piccolo (Tab/frecce scelgono, Invio o clic aprono, S ordina per app, Esc chiude) |
| `Super+Shift+Tab` | Nido degli spazi di lavoro (clic, 1–7 o frecce e Invio) |
| `Ctrl+Super` (da soli) | Nido degli spazi di lavoro, apre e chiude |
| `Super+Spazio` | Ricerca: app, comandi, file e documenti, finestre, host, impostazioni, calcoli |
| Tasti multimediali | Volume, muto, microfono, riproduci/pausa, successivo, precedente, stop |
| Tasto centrale tenuto | Nido degli spazi: verso uno spazio e rilascia |
| Tasto centrale trascinato su una finestra | La porta nello spazio su cui la si lascia |
| Tasto centrale su una finestra e trascina | Porta la finestra nello spazio dove la si lascia |
| `Super+,` | Impostazioni |
| `Super+O` | Opzioni dell'host della finestra attiva |
| `Super+L` | Blocca lo schermo |
| `Super+Alt++` / `Super+Alt+−` / `Super+Alt+0`, `Super+Alt+rotella` | Lente: ingrandisce, riduce, torna a 100% (Accessibilità) |
| `Super+Alt+C` | Spegne e riaccende il filtro colore scelto |
| `Super+Alt+K` | Tastiera a schermo |
| `Super+Alt+S` | Lettore dello schermo (Orca) |
| `Super+P` | Tutte le app a tutto schermo (azione `launcher`) |
| `Super+F1…F5` | Linguette: terminale, notifiche, appunti, host, note |
| `Super+Q`, `Super+Shift+X` | Chiude la finestra |
| `Super+frecce` / `Super+Shift+frecce` | Fuoco / spostamento: a colonne ←/→ tra le colonne e ↑/↓ nella colonna; nella pila nell'ordine del tiling |
| `Super+Shift+Spazio` | Tessera ↔ fluttuante |
| `Super+F` / `Super+M` | Schermo intero / massimizza |
| `Super+-` / `Super++` | Stringe / allarga la colonna attiva (nella pila: la principale) |
| `Super+Shift+-` / `Super+Shift++` | Abbassa / alza la finestra nella colonna o nella pila |
| `Super+R` | Larghezza della colonna: 1/3, 1/2, 2/3, tutto lo schermo (nella pila: 1/3, 1/2, 2/3 della principale) |
| `Super+Shift+M` | Colonna a tutta larghezza (e ritorno) |
| `Super+C` | Centra la colonna attiva |
| `Super+I` / `Super+U` (o `Super+[` / `Super+]`) | Porta la finestra nella colonna a sinistra / in una colonna propria |
| `Super+T` | Disposizione dello spazio: colonne ↔ principale e pila |
| `Super` + rotella / `Super+Shift` + rotella | Colonna precedente o successiva / sposta la colonna (anche con il touchpad) |
| `Super+N` | Riduce nella barra la finestra attiva (si ripristina dal task manager) |
| `Super` + trascinamento | Sposta la finestra (fluttuante o tessera) |
| `Super` + tasto destro e trascinamento | Ridimensiona la fluttuante; a colonne allarga o stringe la colonna; nella pila sposta la divisione |
| Trascinamento sulla fessura tra principale e pila | Sposta la divisione |
| Trascinamento dei bordi e degli angoli di una fluttuante | La ridimensiona da quel lato (il cursore diventa una doppia freccia) |
| `Super+G` / `Super+Shift+G` | Finestra dentro o fuori dal gruppo di input / svuota il gruppo |
| `Super+Esc` | Nido degli spazi; con tastiera o mouse catturati da console remote e VM li rilascia (un clic nella finestra ricattura la tastiera) |
| `Super+Shift+Esc` | Menu di fine sessione: blocca, esci, sospendi, riavvia, spegni (se la shell non risponde, esce subito) |
| `Super+Shift+R` | Ricarica Core:WM dopo un aggiornamento: configurazione, tema, monitor e shell (anche `corewmctl reload` o Anello → Impostazioni → Ricarica) |
| `Ctrl+Alt+F1…F12` | Cambia console |

Avviato annidato (dentro un'altra sessione, per lo sviluppo) il modificatore è Alt al posto di Super.

## Impostazioni

La finestra Impostazioni (`Super+,` o lo spicchio Impostazioni dell'anello) ha queste sezioni:

- **Generale:** disposizione delle finestre (colonne o principale + pila), barre delle app (automatico o sempre Next), colori nelle app GTK, terminale, monitor di sistema, file manager, blocco schermo, tasto dell'anello; ogni voce si salva o si ripristina.
- **Aspetto:** tema, con anteprima dei colori, e lingua; il cambio è immediato.
- **App preferite:** le app dello spicchio App, in ordine; si aggiungono dalle app installate.
- **Barra:** componenti nelle tre zone e lanciatori.
- **Spazi di lavoro:** spazi e monitor (una riga per monitor o uno spazio per monitor), tasto centrale e gesture, e per ogni spazio nome, disposizione e monitor (`[workspaces]`).
- **Tastiera e mouse:** layout, varianti e opzioni xkb, ripetizione, mouse e touchpad (`[input]`).
- **Scorciatoie:** quelle personali (`[shortcuts]`) e l'elenco di quelle di serie.
- **App predefinite:** chi apre ogni tipo di file (`~/.config/mimeapps.list`).
- **Notifiche:** fonti oltre a D-Bus (`[notifiche]`) e colore del titolo per livello (`[notification_colors]`).
- **Host:** nuovo host, modifica (apre le opzioni) ed eliminazione degli host aggiunti da Core:WM.
- **SSH:** agente, chiavi, impostazioni delle connessioni, importazione da `~/.ssh/config` (`[ssh]`).

Le modifiche finiscono in `corewm.local.toml` e `hosts.local.toml`: i file scritti a mano restano intatti.

## Configurazione

Tutto sta in `~/.config/corewm/`:

| File | Contenuto |
| --- | --- |
| `corewm.toml` | Terminale, monitor, file manager, blocco schermo, tasto dell'anello, tema, lingua, app preferite |
| `corewm.local.toml` | Scritto dalla finestra Impostazioni; vince su `corewm.toml` |
| `hosts.toml` | Regole e host, scritto a mano |
| `hosts.local.toml` | Scritto da Core:WM con le opzioni delle tessere; vince su `hosts.toml` |
| `scenarios.toml` | Scenari: spazi di lavoro già disposti (quelli salvati da Core:WM in `scenarios.local.toml`) |
| `themes/<nome>.toml` | Temi propri (stessi campi di quelli di serie) |
| `lang/<codice>.toml` | Lingue aggiuntive o correzioni (stesse chiavi di `it` ed `en`) |
| `monitor.toml` | Risoluzione, posizione, scala e rotazione dei monitor, scritto da ION |
| `environment` | Variabili per la sessione (`NOME=valore`, una per riga) |
| `startup` | Comandi da lanciare all'avvio della sessione, uno per riga |

I file e le chiavi con i nomi italiani delle versioni precedenti (`scenari.toml`, `temi/`, `ambiente`, `avvio`, `[spazi]`, `disposizione = "pila"`…) vengono ancora letti; Core:WM scrive sempre i nomi inglesi. Le note della linguetta Note stanno in una cartella propria (`notes_dir`, di serie `Note` nella cartella dei documenti).

Per i terminali l'host si riconosce dal titolo `utente@host`. `corewmctl ssh NOME` apre già il terminale con il titolo giusto.

Gli scenari lanciano comandi su spazi di lavoro scelti:

```toml
[[scenario]]
name = "Controllo cluster"

[[scenario.step]]
workspace = "2"                 # da 1 a 99
exec = "corewmctl ssh pve-01"

[[scenario.step]]
exec = "corewmctl ssh ldap01"   # stesso spazio
```

Il campo `layout` dei vecchi scenari per Sway è accettato e ignorato.

Dialoghi, finestre con un genitore e finestre a misura fissa (anche in una sola dimensione, come gli splash) nascono fluttuanti. Per altre finestre c'è `floating` in `corewm.toml`, con app_id o titolo e i caratteri jolly `*` e `?`; `corewmctl windows` mostra app_id, titolo e misure dichiarate di ogni finestra:

```toml
floating = ["pavucontrol", "*Picture-in-Picture*"]
```

**Scala.** Ogni monitor prende la scala da `monitor.toml` (se l'hai regolata con wlr-randr o wdisplays), poi da `scale` in `corewm.toml` o nelle Impostazioni (`"auto"`, `1.25`, `"150%"`), altrimenti dai DPI: i millimetri dichiarati dall'EDID danno la densità (96 DPI = 100%, a passi del 25%); senza misure credibili (VM, proiettori) si stima dalla risoluzione: 2560 px → 125%, 3840 px → 200%. `corewmctl config-set scale 1.5` la cambia al volo.

```toml
scale = "auto"                 # o 1, 1.25, 1.5, 2…
column_width = "full"          # "auto", 0.5…
group_tasks = "auto"           # "always", "category", "never"
```

Le app che disegnano la propria barra (GNOME/libadwaita, Chromium, GTK3 con GtkHeaderBar) la tengono: ION non aggiunge la barra Next e chiude il contorno anche in alto. Lo capisce dal protocollo delle decorazioni (modo "client", o nessuna richiesta); le finestre X11 di xwayland-satellite hanno sempre la barra Next. `corewmctl windows` lo mostra in `own_bar`. Per avere la barra Next su tutte:

```toml
decorations = "next"   # predefinito "auto"
```

I dialoghi (finestre con un genitore, `xdg_toplevel.set_parent`, xdg-foreign o xdg-dialog) stanno agganciati alla finestra che li ha aperti; con un dialogo modale aperto il fuoco va a lui. Un'app che non dichiara il genitore ha il dialogo al centro dello schermo. Per averli tutti al centro:

```toml
dialogs = "free"       # predefinito "attached"
```

**Barra.** Le tre zone e i lanciatori:

```toml
[bar]
left = ["ring", "launchers"]                 # "workspaces": il nido d'ape piccolo
center = ["task"]
right = ["tray", "alarm", "resources", "network", "clock"]
launchers = ["foot", "firefox", "thunar"]    # id dei .desktop
tasks = "icons"                              # task a icone grandi ("" = tasselli con il titolo)
drawers = ["Server", "Rete"]                 # cassetti dei task
```

La zona con le attività (`task`) si allarga; un componente sta in una zona sola. Clic destro su un punto vuoto della barra: personalizza.

**Tabelle.** Le sezioni a chiavi libere si scrivono a mano o con `corewmctl config-set SEZIONE.CHIAVE VALORE` (senza valore la voce torna com'era):

```toml
[workspaces]
"1.name" = "Lavoro"
"2.layout" = "stack"
"3.monitor" = "HDMI-A-1"       # solo con monitor = "separate"
monitor = "rows"              # rows: lo stesso spazio su tutti i monitor, una riga di
                              # finestre per monitor; separate: uno spazio per monitor
middle_click = "always"       # always | background | super | off

[input]
keyboard_layout = "it,us"
keyboard_options = "grp:alt_shift_toggle,caps:escape"
touchpad_natural = "true"
mouse_speed = "0.3"

[shortcuts]
"Super+B" = "firefox"
"Ctrl+Alt+T" = "action:terminal"
"Super+Q" = "-"               # libera la scorciatoia di serie

[ssh]
user = "root"
jump = "bastion.example.org"
keepalive = "30"
multiplex = "true"

[notifications]
errori = "journal|err"
disco = "command|300|df -h / | awk 'NR>1 && $5+0 > 90 {print \"!\" $6 \" al \" $5}'"
nginx = "file|/var/log/nginx/error.log|crit|emerg"
avvisi = "ntfy|https://ntfy.sh/il-mio-argomento"

grafana = "webhook|9099|un-token"                       # POST testo o JSON (title, message, level), Alertmanager
posta = "imap|mail.example.org|guido|pass show posta|INBOX|CRITICAL|Proxmox"

[services]
host_check = "60"             # secondi tra due controlli degli host (0 = spento)
update_check = "daily"        # controllo degli aggiornamenti ogni giorno, con notifica ("off" = spento)
do_not_disturb = "22:00-07:00"  # o "always": l'allarme della barra tace
min_level = "notice"          # le notifiche delle fonti sotto questo livello non si mostrano
session = "restore"           # riapre al login le finestre dell'ultima sessione
recordings = "~/Video/Registrazioni"

[accessibility]
magnifier = "true"            # lente: Super+Alt++ / − / 0, Super+Alt+rotella
color_filter = "deuteranopia" # none, grayscale, invert, protanopia, deuteranopia, tritanopia
cursor_size = "48"            # da 16 a 128
text_scale = "1.25"           # testo delle app GTK e Qt
sticky_keys = "true"          # tasti permanenti
slow_keys = "300"             # ms (0 = spento)
bounce_keys = "200"           # ms (0 = spento)
visual_bell = "true"          # lampo per il campanello e i suoni delle notifiche
screen_reader = "true"        # Orca con la sessione

[fonts]                       # famiglia e corpo per zona; assente = default
windows = "Inter"             # titoli delle finestre
windows_size = "14"           # corpo in pixel logici, da 9 a 18
titles_size = "13"            # etichette, pulsanti e titoli di shell e app di Core:WM
text = "JetBrains Mono"       # elenchi, campi, contenuti
bar_size = "13"               # barra e linguette (9-16); anche menu e notifications
terminal = "JetBrains Mono"   # foot, kitty, alacritty, ghostty aperti da Core:WM
terminal_size = "11"          # punti, da 6 a 32; anche apps e apps_mono (GTK, GNOME)

[rules]
firefox = "workspace=2, monitor=DP-1, maximized"
"pavucontrol" = "floating"
"*Proxmox*" = "workspace=3, width=0.5"

[tunnel]
pve-web = "pve-01|L|8006:localhost:8006"   # L locale, R remoto
socks = "bastion|D|1080"                   # proxy SOCKS

[snippet]
log-nginx = "journalctl -u nginx -f"
pve-stato = "pvecm status; pvesm status"

[notification_colors]          # colore del titolo per livello (come syslog)
err = "#ff3b3b"               # di serie: emerg, alert, crit, err rossi; warning giallo
warning = "#ffd23f"
notice = "#00e5ff"
info = "none"                 # none: il colore normale del testo
```

Il livello viene dalla priorità del journal, dalle parole della riga (ERROR, WARN, CRIT, FATAL…) per comandi e file di log, dalla priorità di ntfy; le notifiche critiche delle app (D-Bus) sono di livello `crit`.

**Icone.** Core:WM include il tema di icone **CoreHack Neon** (`icone/CoreHack-Neon`, installato in `~/.local/share/icons`): lo usano la shell (anello, linguette, barra, attività) e, con `icons = "CoreHack-Neon"` in `corewm.toml` (predefinito), anche le app GTK tramite gsettings e `gtk-3.0/settings.ini`; `icons = "system"` lascia il tema del sistema. Per le app la shell usa l'icona che il programma installa da sé (hicolor, pixmaps o il percorso nel suo `.desktop`) e quella del tema di icone solo se il programma non ne ha una (`app_icons = "original"`, Default; Impostazioni → Aspetto → Effetti e icone). Con `app_icons = "theme"` usa sempre il tema. L'elenco delle icone dei programmi lo scrive `corewmctl app-icons` in `~/.cache/corewm/icone-originali.json`, all'avvio della shell e dopo `apps-refresh`. Ogni posto della shell ha un nome (`sector-app`, `system-cpu`, `tab-notes`, `host-hypervisor`…) che si può sostituire con un file SVG o PNG dello stesso nome in `~/.config/corewm/icone/`: l'elenco è in `shell/icone/LEGGIMI.md`.

ION ricarica da sé tema, configurazione e host entro un secondo. La shell dopo modifiche a mano:

```
qs -c corewm ipc call data reload
```

## corewmctl

Strumento a riga di comando che fornisce i dati alla shell ed è usabile dagli script:

```
corewmctl hosts                       # elenco host
corewmctl host-set pve-01 maintenance on
corewmctl ssh ldap01
corewmctl sftp ldap01                 # nel file manager
corewmctl ssh-copy-id ldap01          # copia la chiave pubblica sull'host
corewmctl ssh-keys                    # chiavi in ~/.ssh e agente
corewmctl ssh-import                  # host da ~/.ssh/config
corewmctl notes                       # note (note-new, note-del)
corewmctl defaults                    # app predefinite (default-set CATEGORIA APP)
corewmctl nest                        # nido degli spazi
corewmctl outputs                     # monitor: modo, posizione, scala, specchio, principale
corewmctl output-set HDMI-A-1 mirror=DP-1     # duplica DP-1 (mirror=none per smettere)
corewmctl output-primary DP-1         # monitor principale
corewmctl output-arrange              # affianca i monitor senza spazi
corewmctl scenario "Controllo cluster"
corewmctl theme-set amber
corewmctl scheme light                # passa al tema chiaro gemello
corewmctl lang-set en
corewmctl workspaces --follow         # spazi di lavoro, una riga JSON a ogni cambio
corewmctl windows                     # finestre di ION (app_id, titolo, misure)
corewmctl multi group:cluster-pve -- uptime    # lo stesso comando su più host
corewmctl hosts-status                # gli host rispondono?
corewmctl tunnel up pve-web           # tunnel di [tunnel] (down, toggle, list)
corewmctl snippet run log-nginx web-01
corewmctl scenario-save "Turno notte" # le finestre aperte come scenario
corewmctl record start window         # registrazione (stop, toggle, status)
corewmctl terminal                    # terminale predefinito (sganciabile con ptscry)
corewmctl pty list                    # sessioni dei terminali (attach, detach, kill, linger on)
eval "$(corewmctl pty env)"           # dentro un terminale riagganciato: display e ambiente della sessione attuale
corewmctl host-del pve-01 --all       # toglie l'host anche da hosts.toml (copia in hosts.toml.bak)
corewmctl rexdesk                     # connessioni di RexDesk ad albero (JSON)
corewmctl envs                        # ambienti con etichetta, colore, conferma e host
corewmctl env-set staging color=#ff8a1f confirm=on   # crea o cambia un ambiente
corewmctl env-del staging --move test # elimina un ambiente, i suoi host vanno in test
corewmctl qr read                     # QR sullo schermo (qr make TESTO per farne uno)
corewmctl clip --help                 # appunti: vedi clipin
corewmctl --help
```

### clipin

Un eseguibile solo, statico e senza dipendenze: si copia su qualunque Linux (amd64, arm64), anche dove Core:WM non c'è.

```sh
journalctl -b -p err | clipin         # via SSH arriva negli appunti del proprio computer
clipin foto.png                       # il tipo si riconosce dal contenuto
clipin --paste > uscita.txt           # -t image/png per un tipo preciso, --list li elenca
pwgen 20 1 | clipin -s --secret=30    # fuori dalla cronologia, cancellato dopo 30 secondi
scp dist/clipin-linux-amd64 server:bin/clipin   # make clipin
```

| Strada | Quando | Note |
| --- | --- | --- |
| `wayland` | sessione Wayland | ext/wlr-data-control; dove manca (GNOME) `wl-copy`, o Xwayland |
| `x11` | `DISPLAY` impostato, anche da `ssh -X` | |
| `terminal` | via SSH, prima delle altre | OSC 52, solo testo; il terminale deve permetterlo (foot, kitty, Alacritty, WezTerm; con tmux dalla 3.2) |
| `console` | TTY senza grafica, o quando le altre non riescono | appunti propri in memoria, privati dell'utente e comuni alle sue console |

La strada si sceglie da sé, o con `--via`; `-v` indica quella usata.

## Standard XDG

Core:WM segue le specifiche freedesktop:

- **Cartelle** (Base Directory): configurazione in `$XDG_CONFIG_HOME/corewm`, registro in `$XDG_STATE_HOME/corewm`, documenti recenti da `$XDG_DATA_HOME/recently-used.xbel`.
- **App** (Desktop Entry): l'anello elenca le voci di `$XDG_DATA_HOME/applications` e `$XDG_DATA_DIRS/*/applications` (la copia personale vince) e le lancia con `corewmctl launch ID [--action AZIONE] [FILE|URL…]`, che applica i codici di `Exec` (`%f %F %u %U %i %c %k`), `Path`, `TryExec` e `Terminal=true`. Cercando, compaiono anche le azioni delle app.
- **Avvio automatico** (Autostart): all'inizio della sessione ION esegue `corewmctl autostart`, che avvia le voci di `~/.config/autostart` e `$XDG_CONFIG_DIRS/autostart` (la personale vince a parità di nome) rispettando `Hidden`, `OnlyShowIn`/`NotShowIn` (il desktop è `CoreWM`), `TryExec` e `X-GNOME-Autostart-enabled`. `corewmctl autostart --list` mostra cosa partirebbe; `COREWM_AUTOSTART=0` lo spegne.
- **Cronologia degli appunti**: nella sessione ION avvia `wl-paste --watch cliphist store` (testo e immagini) se `cliphist` e `wl-clipboard` ci sono; la linguetta Appunti la legge. `COREWM_CLIPHIST=0` lo salta (se lo avvii già altrove).
- **Desktop corrente**: `XDG_CURRENT_DESKTOP=CoreWM`, `XDG_SESSION_TYPE=wayland`; portali con `corewm-portals.conf`; file e URL con `xdg-open`; terminale predefinito con `terminal = "xdg-terminal-exec"`.

## ION, il compositore

**Colonne.** Nella disposizione a colonne (come Niri) ogni nuova finestra apre una colonna a destra di quella attiva, larga tutto lo schermo (`column_width = "full"`; con `"auto"` è piena da sola e metà con altre, oppure una frazione come `0.5`); le colonne stanno su una striscia che scorre e la vista segue sempre la colonna attiva, mentre quelle a metà sul bordo vengono ritagliate. Più finestre possono stare nella stessa colonna, una sopra l'altra (Super+I, Super+U), con altezze regolabili. La disposizione predefinita si sceglie in Impostazioni → Finestre → Disposizione (o con `layout = "stack"` in `corewm.toml`); Super+T la cambia solo per lo spazio attivo. Super + rotella scorre tra le colonne, con Shift le sposta.

**Spazi e IPC.** Di serie (`[workspaces] monitor = "rows"`) lo spazio di lavoro è lo stesso su tutti i monitor e ogni monitor ha la sua riga di finestre, con il suo tiling: cambiando spazio cambiano tutti insieme, e una finestra mandata in un altro spazio resta sul suo monitor. Con `monitor = "separate"` ogni monitor mostra uno dei 7 spazi del nido d'ape, indipendente dagli altri. Le tessere, anche massimizzate, si trascinano dalla barra del titolo e si agganciano a un'altra (a lato, sopra, sotto, al centro si scambiano) anche su un altro monitor; nel nido, tasto destro su una miniatura e rilascio sulla miniatura di un'altra finestra la aggancia lì, anche in un altro spazio. L'IPC è JSON su un socket unix indicato da `COREWM_SOCK` (`{"cmd":"workspaces"}`, `windows`, `go`, `move`, `focus`, `close`, `float`, `minimize`, `restore`, `group`, `exec`, `place`, `scratch`, `lock`, `exit`, `subscribe`…); la shell e `corewmctl` lo usano. La shell riceve comandi con `qs -c corewm ipc call` (`ring toggle`, `ring search "> uptime"`, `workspaces go q`, `tab toggle hosts`, `multi run "group:cluster-pve" "uptime"`, `notifications add FONTE TITOLO TESTO LIVELLO`, `lock lock`, `settings open appearance`, `session open`, `data reload`…). Nei file di configurazione le chiavi e i valori italiani delle versioni precedenti restano validi.

Protocolli: xdg-shell (popup, dialoghi), xdg-decoration e decorazioni KDE (sempre lato server), xdg-output, xdg-activation, xdg-foreign, layer-shell con popup (la shell Quickshell, barre e applet), selezione primaria e data-control (cliphist, wl-clipboard), elenco e controllo delle finestre per taskbar e task manager (wlr-foreign-toplevel-management, ext-foreign-toplevel-list), dmabuf, viewporter, scaling frazionario, cursor-shape, single-pixel-buffer, presentation-time, session-lock, idle-notify, idle-inhibit, keyboard-shortcuts-inhibit, pointer-constraints, relative-pointer, wlr-screencopy. La tray delle applet passa da D-Bus (StatusNotifierItem) ed è gestita dalla shell.

**App X11.** Se c'è `xwayland-satellite`, ION lo avvia su un display libero, imposta `DISPLAY` per tutte le app e lo riavvia se cade: le finestre X11 (console Java dei vendor, vecchi strumenti) diventano tessere normali con la barra Next. Si disattiva con `COREWM_XWAYLAND=0`.

**Schermo intero e massimizzazione.** Su richiesta dell'app o con `Mod+F` / `Mod+M`. Lo schermo intero copre anche la barra della shell; una nuova finestra o il fuoco a un'altra lo tolgono.

**Blocco, inattività e alimentazione.** ION supporta `ext-session-lock`, usato dal blocco integrato (e da swaylock, se scelto): da bloccato si vede e riceve input solo lo sblocco, e se il programma di blocco cade la sessione resta bloccata. ION conta l'inattività e, con i tempi di `[power]` e `lock_after` (Impostazioni → Alimentazione), attenua lo schermo, blocca la sessione con il comando di `lock`, mette i monitor in standby (DPMS: segnale spento, finestre invariate) ed esegue un'azione di sistema (sospensione, ibernazione, sospensione ibrida, spegnimento) con tempi propri a batteria. Il primo input risveglia i monitor. Video e presentazioni sospendono il conteggio (idle-inhibit). Batteria: notifica sotto `battery_low`, azione sotto `battery_critical`. Coperchio: di default lo gestisce logind; con un'azione propria (blocco, standby, sospensione…) ION prende l'inibitore `handle-lid-switch` e, con monitor esterni attivi, mette in standby solo il pannello interno. `swayidle` blocca prima della sospensione. Da riga di comando: `corewmctl dpms off|on|toggle|status [MONITOR]`, `corewmctl power`; i client possono usare `wlr-output-power-management` (wlopm, swayidle).

**Console remote e VM.** RDP, VNC e virt-viewer possono catturare la tastiera: tutti i tasti vanno alla macchina remota e la barra della finestra diventa magenta con la scritta TASTIERA. Restano sempre a ION `Ctrl+Alt+F1…F12` e **`Mod+Esc`**, che rilascia la tastiera e il mouse bloccato; un clic nella finestra ricattura la tastiera. Senza niente di catturato `Mod+Esc` apre il nido degli spazi. Le VM e i giochi possono bloccare o confinare il puntatore e ricevere il movimento relativo.

**App GTK3.** ION offre anche il protocollo di decorazione di KDE, che GTK3 rispetta: Thunar, Mousepad, Pluma e simili tolgono la barra e le ombre proprie e prendono quella Next. Le app GTK4/libadwaita disegnano sempre la loro barra; da tessere non hanno ombre.

**Ambienti.** Se il titolo contiene un host (`root@pve-01: ~`), ION colora il contorno della finestra (2 px) con il colore del suo ambiente in `hosts.toml` e scrive l'ambiente e il tipo dopo il titolo (`PRODUZIONE · HYPERVISOR`). Le modifiche a host e tema valgono entro un secondo.

Oltre a `production` e `test` (sempre presenti) si possono dichiarare altri ambienti, dalle Impostazioni → Host → Ambienti (in `hosts.local.toml`) o a mano in `hosts.toml`; i campi sono tutti facoltativi:

```toml
[environment.staging]
label = "STAGING"        # vuota: il nome
color = "#ff8a1f"        # vuoto: il colore del tema (production, test) o nessuno
confirm = true           # conferma prima di connettersi dall'inventario
highlight = true         # barre del titolo colorate con l'etichetta (false: niente)
```

**Nodi e input di gruppo.** Alle giunzioni tra le tessere ION disegna i nodi esagonali di Next (acceso quello vicino alla finestra attiva). `Mod+G` mette o toglie la finestra attiva dal gruppo di input (barra con `· GRUPPO`): quello che si scrive in una finestra del gruppo arriva a tutte, come con cssh. `Mod+Shift+G` svuota il gruppo.

**Con e senza GPU.** Con una GPU vera ION disegna con OpenGL ES. Su macchine senza accelerazione 3D (VM con display standard di Proxmox/QEMU o VirtualBox, `qxl`, `simpledrm`, schede server con `ast` o `mgag200`) oppure con OpenGL solo in software (llvmpipe) disegna con pixman, interamente sulla CPU. Con pixman ION disegna in memoria normale e copia sullo schermo solo le zone cambiate, perché la memoria video delle schede emulate è lentissima da rileggere. La scelta è automatica e finisce nel registro `~/.local/state/corewm/session.log`; si forza con `COREWM_RENDERER=gles` o `COREWM_RENDERER=pixman` in `~/.config/corewm/environment`. Con OpenGL il cursore va sul suo piano hardware (muovere il mouse non ricompone lo schermo); per prudenza il resto è composto su un solo piano, e con pixman anche il cursore: `COREWM_PLANES=1` accende anche gli overlay, `COREWM_PLANES=0` spegne anche il piano del cursore; `COREWM_REDRAW=full` ridisegna tutto lo schermo a ogni fotogramma, se restassero residui.

**Screenshot e condivisione dello schermo.** ION implementa `wlr-screencopy`: funzionano `grim` (anche `grim -g "$(slurp)"` per una zona), `wf-recorder` e, tramite `xdg-desktop-portal-wlr`, la condivisione dello schermo in browser e videochiamate (Firefox, Chromium, Teams, Zoom, OBS).

**Monitor.** ION implementa `wlr-output-management`: risoluzione, frequenza, posizione, scala, rotazione e accensione si cambiano con `wlr-randr`, `wdisplays`, `nwg-displays` o profili `kanshi`. Le scelte restano in `~/.config/corewm/monitor.toml` e tornano quando il monitor si ricollega o la sessione riparte; il file si può anche scrivere a mano:

```toml
[DP-1]
active = true
mode = "2560x1440@59951"      # frequenza in mHz; "2560x1440" = la più alta
position = "0,0"
scale = 1.25
rotation = "normal"           # 90, 180, 270, flipped, flipped-90…
```

Se tutti i monitor risultano spenti, ION riaccende il primo.

**Autorizzazioni (polkit).** La shell fa da agente polkit con una finestra Next ("serve la password per…") quando Quickshell ha il modulo Polkit (Quickshell 0.3 o successivo). Con un Quickshell più vecchio avvia il primo agente esterno che trova: polkit-gnome, polkit-kde, mate-polkit, lxqt-policykit o lxpolkit.

## Temi chiari e scuri

Ogni tema dichiara il suo schema e, se vuole, il tema gemello per lo schema opposto:

```toml
name = "next"
scheme = "dark"       # "light" o "dark"; se manca si guarda il colore di fondo
twin = "light"        # tema usato da "corewmctl scheme light"
```

`corewmctl scheme` mostra tema, schema e preferenza del sistema; `corewmctl scheme light|dark` sceglie il tema giusto (l'attuale, il gemello o uno di serie). Nelle Impostazioni, sezione Aspetto, ci sono i pulsanti Scuro e Chiaro. A ogni cambio Core:WM imposta `color-scheme` con gsettings: lo seguono il portale xdg-desktop-portal, le app GTK4/libadwaita, Firefox, Chromium e le app Qt recenti. Il tema GTK3 viene allineato solo se è Adwaita.

**Colori primario e secondario.** Un tema può dare solo i due colori principali: Core:WM ricava dal primario accento, linee, pannelli e testo, e dal secondario i colori critico e di produzione, sul fondo del tema. I colori scritti nel tema vincono.

```toml
name = "verde"
[colors]
primary = "#39ff88"
secondary = "#ffb000"
```

Per cambiarli con qualunque tema, senza scrivere un file: Impostazioni → Aspetto → Colori del tema (colori pronti, o Personalizza… con cursori RGB/HSL e contagocce con lente), oppure `primary_color` e `secondary_color` in `corewm.toml` (`corewmctl config-set primary_color "#39ff88"`; senza valore si torna a quelli del tema). Anche gli altri colori della tavolozza si cambiano uno per uno (Impostazioni → Aspetto → Tutti i colori del tema, o `corewmctl config-set theme_colors.panel "#3a1040"`; chiavi: background, surface, panel, inactive_line, text, dim_text, accent, critical, maintenance, production, test): vincono sul tema e su primario e secondario. Shell, decorazioni di ION e app GTK li prendono subito. "Salva tema" (o `corewmctl theme-save "Verde notte"`) scrive il tema attivo, con i colori scelti, in `~/.config/corewm/themes/` e lo sceglie; i temi propri si eliminano dalla loro scheda o con `corewmctl theme-del NOME`.

**Gradiente.** Barre e contorni delle finestre, etichette, pulsanti, esagoni, spicchi e voci dell'anello, linguette e menu hanno una leggera sfumatura chiaro-scuro dello stesso colore (chiaro in alto, scuro in basso): `gradient` in `corewm.toml` (o Impostazioni → Aspetto → Gradiente) ne regola l'intensità da 0 (spento) a 200%, 100 di serie; `button_gradient` e `window_gradient` danno un'intensità propria ai pulsanti ed esagoni (shell e finestre) e a barre e contorni delle finestre (senza valore = come il generale).

**Adwaita.** Con `adwaita = true` (predefinito) Core:WM scrive `~/.config/gtk-4.0/corewm.css` e `~/.config/gtk-3.0/corewm.css` con i colori del tema (variabili CSS di libadwaita 1.6+, colori con nome per le versioni precedenti e per GTK3) e aggiunge in cima a `gtk.css` una sola riga `@import url("corewm.css"); /* Core:WM */`: il resto di `gtk.css` resta dell'utente e le sue regole vincono. Imposta anche `accent-color` (GNOME 47+) sull'accento GNOME più vicino a quello del tema. I file si riscrivono a ogni cambio di tema e all'avvio della sessione (`corewmctl appearance` per farlo a mano); le app già aperte prendono i colori alla riapertura. Con `adwaita = false` (o il pulsante in Impostazioni) la riga e i file vengono tolti.

## Sviluppo

```
make test                            # test del backend Go e del compositore Rust
make test-shell                      # la shell in un ION annidato: apre linguette, sezioni e
                                     # finestre e cerca gli errori QML (serve una sessione Wayland)
make comp                            # compila ION in bin/corewm-ion
bin/corewm-ion --session -c foot     # ION annidato in una finestra, con la shell
qs -p shell/shell.qml                # avvia la shell dalla cartella dei sorgenti
```

La shell legge i dati da `corewmctl`; con `COREWM_CTL` si può indicare un altro eseguibile, con `COREWM_CONFIG` un'altra cartella di configurazione. `COREWM_TEST_PIXMAN=1` fa provare il disegno software anche da annidato.

Le prove automatiche girano senza schermo: ION annidato in un compositore headless, screenshot con `grim`, tasti e clic con dispositivi virtuali.
