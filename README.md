# Core:WM

**Core:WM** — Guido Cauli <guido.cauli@gmail.com>

Desktop tiling per Linux pensato per tecnici e sistemisti, con l'estetica di Next di Core:Hack. Licenza GPL-3.0.

La shell in Quickshell gira sopra Sway oppure sopra **ION**, il compositore proprio di Core:WM in Rust/Smithay (sperimentale), che si avvia da TTY e dai greeter. Shell e backend sono gli stessi nei due casi.

## Novità della 0.5.0

- **ION**, il compositore Wayland di Core:WM (`corewm-ion` 0.3.0), con la sessione `Core:WM` per GDM, SDDM, LightDM e greetd.
- Funziona con e senza GPU: OpenGL ES su una scheda vera, disegno software con pixman su VM e schede senza 3D (display standard di Proxmox/QEMU, qxl, simpledrm, ast, mgag200).
- Schermo intero e massimizzazione, blocco dello schermo e inattività (swaylock, swayidle, idle-inhibit), app X11 con xwayland-satellite.
- Console remote e VM: cattura della tastiera, puntatore bloccato e movimento relativo; `Mod+Esc` rilascia sempre.
- Screenshot e condivisione dello schermo (grim, wf-recorder, xdg-desktop-portal-wlr).
- Contorno della finestra nel colore dell'ambiente dell'host, nodi esagonali alle giunzioni, input di gruppo (`Mod+G`).
- Font CoreHack Mono predefinito, temi chiari e scuri riconosciuti in automatico, task manager nella barra, tasto dell'anello configurabile.

## Cosa c'è

| Parte | Cosa fa |
| --- | --- |
| Barra | Pulsante dell'anello, nido d'ape dei 7 spazi di lavoro, tray, task manager, allarme (sei sfere) per le notifiche critiche, risorse, ora |
| Task manager | Un tassello smussato per finestra con icona, esagono dell'ambiente e nome dell'host o dell'app; ciano la finestra attiva. Clic: in primo piano. Clic centrale: chiude. Clic destro: opzioni dell'host |
| Anello (`Super` da solo, modificabile) | Sei spicchi: App, File, Host, Sistema, Scenari, Impostazioni. Ricerca unica su app, documenti, host e scenari |
| Spazi a nido d'ape | `Super+Q W E / A S D` per spostarsi, con `Shift` si porta la finestra; `Super+Tab` panoramica |
| Linguette | Terminale rapido, Notifiche, Appunti (password mascherate), Host, Note; `Super+F1…F5` |
| Host | Inventario in `hosts.toml` con regole per nome; opzioni contestuali (`Super+O` sulla finestra attiva, clic destro nel pannello) salvate in `hosts.local.toml` |
| Finestre | Barra del titolo in stile Next disegnata dalla shell: titolo a trapezio, ambiente dell'host, pulsanti ◇/◆ (fluttuante) e × (chiudi). Doppio clic sulla barra: passa da tessera a fluttuante (sopra le altre) e ritorno. Trascinando la barra di una tessera la si scambia con quella su cui la si lascia; trascinando una fluttuante la si sposta. Clic destro: opzioni dell'host. I dialoghi (apri/salva, finestre di servizio) nascono già fluttuanti |
| Etichette d'ambiente | `corewmctl segui` mette un'etichetta colorata (produzione, test, manutenzione) nella barra del titolo dei terminali collegati a un host |
| Temi | Next, Next chiaro, Ambra, Alto contrasto; temi propri in `~/.config/corewm/temi/`. Ogni tema è chiaro o scuro (dichiarato con `schema`, altrimenti riconosciuto dalla luminosità del fondo); cambiando tema la preferenza passa alle app GTK, Qt e al portale |
| Lingue | Tutti i testi sono a chiavi: italiano e inglese inclusi, altre lingue in `~/.config/corewm/lang/<codice>.toml` |

## Dipendenze

**Arch Linux**

```
sudo pacman -S --needed sway go foot wl-clipboard cliphist swaylock btop xdg-utils fontconfig
paru -S quickshell        # dall'AUR (o quickshell-git)
```

**Debian / Ubuntu**

```
sudo apt install sway golang foot wl-clipboard cliphist swaylock btop xdg-utils fontconfig
```

Quickshell è nei repository di Debian testing; altrove va compilato dal sorgente.

**Fedora / RHEL**

```
sudo dnf install sway golang foot wl-clipboard cliphist swaylock btop xdg-utils fontconfig
```

Quickshell si installa da COPR o dal sorgente.

Il carattere predefinito è **CoreHack Mono**, incluso nel pacchetto: `make install` lo copia in `~/.local/share/fonts/corewm/`. Facoltativo: un file manager (predefinito `thunar`).

Core:WM fa da servizio notifiche: disattiva mako o dunst se li avvii in Sway.

## Installazione

```
./install.sh
```

L'installatore riconosce la distribuzione (Arch, Debian/Ubuntu, Fedora/RHEL) e poi:

1. controlla le dipendenze e installa quelle mancanti, chiedendo prima di usare `sudo`;
2. cerca Quickshell e, se manca, propone la via adatta (AUR, Debian testing, COPR) o spiega come compilarlo;
3. compila `corewmctl` e installa shell e configurazione in `~/.local` e `~/.config`, senza toccare i file che hai già;
4. aggiunge `include ~/.config/sway/config.d/corewm.conf` in fondo alla configurazione di Sway, dopo averne fatto una copia di sicurezza.

| Opzione | Effetto |
| --- | --- |
| `--prova` | Mostra cosa farebbe, senza cambiare nulla |
| `--si` | Risponde sì a tutte le domande |
| `--senza-pacchetti` | Non installa pacchetti di sistema |
| `--disinstalla` | Toglie Core:WM; la configurazione resta, se vuoi |
| `--lingua it` / `en` | Lingua dei messaggi (predefinita: quella del sistema) |

Senza installatore: `make install` e poi la riga `include` a mano.

## Tasti

| Tasto | Azione |
| --- | --- |
| `Super` (premuto e rilasciato da solo) | Anello. Si cambia in Impostazioni → Generale (`tasto_anello`: `Super+Space`, `Menu`, `F12`, `Ctrl+Alt+H`…) |
| `Super+Q W E / A S D` | Spazio di lavoro vicino nel nido d'ape; con `Shift` porta la finestra |
| `Super+1…7` | Spazio di lavoro per numero |
| `Super+Tab` | Panoramica |
| `Super+,` | Impostazioni |
| `Super+O` | Opzioni dell'host della finestra attiva |
| `Super+F1…F5` | Linguette: terminale, notifiche, appunti, host, note |
| `Super+Shift+X` | Chiude la finestra |
| `Super+frecce` / `Super+Shift+frecce` | Sposta il fuoco / sposta la finestra nel tiling |
| `Super+Shift+Spazio` | Tessera ↔ fluttuante |
| `Super` + trascinamento | Sposta la finestra (fluttuante o tessera); con il tasto destro la ridimensiona |
| `Super+Shift+Esc` | Esce dalla sessione (con Sway chiede conferma) |
| `Super+Shift+R` | Ricarica la shell |
| `Super+F` / `Super+M` | Schermo intero / massimizza (solo ION) |
| `Super+G` / `Super+Shift+G` | Finestra dentro o fuori dal gruppo di input / svuota il gruppo (solo ION) |
| `Super+Esc` | Rilascia (e riprende) tastiera e mouse catturati da console remote e VM (solo ION) |

Core:WM sostituisce alcune scorciatoie predefinite di Sway, senza avvisi: `Super+Shift+Q` non chiude più la finestra (usa `Super+Shift+X`) e `Super+Shift+E` non esce più da Sway (usa `Super+Shift+Esc`). La barra di Sway (swaybar) viene nascosta.

## Impostazioni

La finestra Impostazioni (`Super+,` o lo spicchio Impostazioni dell'anello) ha quattro sezioni:

- **Generale:** terminale, monitor di sistema, file manager, blocco schermo; ogni voce si salva o si ripristina.
- **Aspetto:** tema, con anteprima dei colori, e lingua; il cambio è immediato.
- **App preferite:** le app dello spicchio App, in ordine; si aggiungono dalle app installate.
- **Host:** nuovo host, modifica (apre le opzioni) ed eliminazione degli host aggiunti da Core:WM.

Le modifiche finiscono in `corewm.local.toml` e `hosts.local.toml`: i file scritti a mano restano intatti.

## Configurazione

Tutto sta in `~/.config/corewm/`:

| File | Contenuto |
| --- | --- |
| `corewm.toml` | Terminale, monitor, file manager, blocco schermo, tema, lingua, app preferite |
| `corewm.local.toml` | Scritto dalla finestra Impostazioni; vince su `corewm.toml` |
| `hosts.toml` | Regole e host, scritto a mano |
| `hosts.local.toml` | Scritto da Core:WM con le opzioni delle tessere; vince su `hosts.toml` |
| `scenari.toml` | Scenari: spazi di lavoro già disposti |
| `temi/<nome>.toml` | Temi propri (stessi campi di quelli di serie) |
| `lang/<codice>.toml` | Lingue aggiuntive o correzioni (stesse chiavi di `it` ed `en`) |
| `note.md` | Note della linguetta Note |

Per i terminali l'host si riconosce dal titolo `utente@host`. `corewmctl ssh NOME` apre già il terminale con il titolo giusto.

Dopo aver modificato a mano tema, lingua o `corewm.toml`:

```
qs -c corewm ipc call dati ricarica
```

## corewmctl

Strumento a riga di comando che fornisce i dati alla shell ed è usabile dagli script:

```
corewmctl hosts                       # elenco host
corewmctl host-set pve-01 manutenzione on
corewmctl ssh ldap01
corewmctl scenario "Controllo cluster"
corewmctl tema-set ambra
corewmctl schema chiaro               # passa al tema chiaro gemello
corewmctl lingua-set en
corewmctl --help
```

## Limiti della fase 1

- L'anello, la panoramica e le opzioni si aprono sul primo schermo.
- Sway non permette un colore del bordo per singola finestra: l'ambiente si vede nell'etichetta della barra del titolo. Con ION il contorno della finestra prende il colore dell'ambiente; con ION ci sono anche i nodi alle giunzioni e l'input di gruppo.
- Le barre del titolo Next sono disegnate dalla shell sopra quelle di Sway: durante lo spostamento di una fluttuante si vede per un attimo quella di Sway, e le disposizioni a schede o a pila mantengono le barre di Sway. Angoli smussati e bordi delle finestre restano quelli di Sway.
- Il tema cambia la shell e le etichette; Sway e le app GTK/Qt mantengono per ora i colori Next del file `corewm.conf`.

## Temi chiari e scuri

Ogni tema dichiara il suo schema e, se vuole, il tema gemello per lo schema opposto:

```toml
nome = "next"
schema = "scuro"      # "chiaro" o "scuro"; se manca si guarda il colore di fondo
gemello = "chiaro"    # tema usato da "corewmctl schema chiaro"
```

`corewmctl schema` mostra tema, schema e preferenza del sistema; `corewmctl schema chiaro|scuro` sceglie il tema giusto (l'attuale, il gemello o uno di serie). Nelle Impostazioni, sezione Aspetto, ci sono i pulsanti Scuro e Chiaro. A ogni cambio Core:WM imposta `color-scheme` con gsettings: lo seguono il portale xdg-desktop-portal, le app GTK4/libadwaita, Firefox, Chromium e le app Qt recenti. Il tema GTK3 viene allineato solo se è Adwaita.

## ION, il compositore di Core:WM (sperimentale)

In `compositor/` c'è **ION** (`corewm-ion`), il compositore Wayland di Core:WM scritto da zero in Rust su Smithay, che sostituirà Sway. Parte da TTY o da un greeter (vedi sotto) oppure **annidato**, in una finestra dentro la sessione corrente, per lo sviluppo:

```
make comp
bin/corewm-ion --sessione -c foot     # annidato, con la shell
```

Cosa fa già: tiling principale + pila con fessure costanti; barre del titolo Next disegnate dal compositore (26 px, CoreHack Mono, pulsanti smussati ◇ e ×); doppio clic per passare da tessera a fluttuante; trascinamento per scambiare le tessere o spostare le fluttuanti; dialoghi fluttuanti; tema letto da corewmctl e ricaricato al volo. Da TTY il modificatore è Super, annidato è Alt (Super resta al compositore ospite): `Mod+Invio`, `Mod+Shift+X`, `Mod+Shift+Spazio`, `Mod+frecce`, `Mod+Shift+Esc` (esce). Il tasto dell'anello viene dalla configurazione; annidato, "Super da solo" diventa "Alt da solo".

Protocolli: xdg-shell (popup, dialoghi), xdg-decoration (sempre lato server), xdg-output, xdg-activation, xdg-foreign, layer-shell con popup (la shell Quickshell, barre e applet), selezione primaria e data-control (cliphist, wl-clipboard), elenco e controllo delle finestre per taskbar e task manager (wlr-foreign-toplevel-management, ext-foreign-toplevel-list), dmabuf, viewporter, scaling frazionario, cursor-shape, single-pixel-buffer, presentation-time. La tray delle applet passa da D-Bus (StatusNotifierItem) ed è gestita dalla shell.

**Spazi e IPC.** Ogni monitor mostra uno dei 7 spazi del nido d'ape, con il suo tiling; le scorciatoie sono quelle di Sway (`Mod+1…7`, `Mod+Q W E A S D`, con `Shift` si porta la finestra, `Mod+Tab` panoramica, `Mod+F1` terminale rapido). L'IPC è JSON su un socket unix indicato da `COREWM_SOCK`; la shell e `corewmctl` (`spazi`, `vai`, `sposta`…) funzionano allo stesso modo con Sway e con ION.

**App X11.** Se c'è `xwayland-satellite`, ION lo avvia su un display libero, imposta `DISPLAY` per tutte le app e lo riavvia se cade: le finestre X11 (console Java dei vendor, vecchi strumenti) diventano tessere normali con la barra Next. Si disattiva con `COREWM_XWAYLAND=0`.

**Schermo intero e massimizzazione.** Su richiesta dell'app o con `Mod+F` / `Mod+M`. Lo schermo intero copre anche la barra della shell; una nuova finestra o il fuoco a un'altra lo tolgono.

**Blocco e inattività.** ION supporta `ext-session-lock` (swaylock): da bloccato si vede e riceve input solo lo sblocco, e se il programma di blocco cade la sessione resta bloccata. In sessione avvia `swayidle`, che blocca dopo i minuti di `blocco_dopo` (Impostazioni → Generale, 0 = solo prima della sospensione) con il comando di `blocco`. Video e presentazioni possono impedire l'inattività (idle-inhibit).

**Console remote e VM.** RDP, VNC e virt-viewer possono catturare la tastiera: tutti i tasti vanno alla macchina remota e la barra della finestra diventa magenta con la scritta TASTIERA. Restano sempre a ION `Ctrl+Alt+F1…F12` e **`Mod+Esc`**, che rilascia la tastiera e il mouse bloccato (premuto di nuovo riprende la cattura). Le VM e i giochi possono bloccare o confinare il puntatore e ricevere il movimento relativo.

**App GTK3.** ION offre anche il protocollo di decorazione di KDE, che GTK3 rispetta: Thunar, Mousepad, Pluma e simili tolgono la barra e le ombre proprie e prendono quella Next. Le app GTK4/libadwaita disegnano sempre la loro barra; da tessere non hanno ombre.

**Ambienti.** Se il titolo contiene un host (`root@pve-01: ~`), ION colora il contorno della finestra (2 px) con il colore del suo ambiente in `hosts.toml` e scrive l'ambiente e il tipo dopo il titolo (`PRODUZIONE · HYPERVISOR`). Le modifiche a host e tema valgono entro un secondo.

**Nodi e input di gruppo.** Alle giunzioni tra le tessere ION disegna i nodi esagonali di Next (acceso quello vicino alla finestra attiva). `Mod+G` mette o toglie la finestra attiva dal gruppo di input (barra con `· GRUPPO`): quello che si scrive in una finestra del gruppo arriva a tutte, come con cssh. `Mod+Shift+G` svuota il gruppo.

**Con e senza GPU.** Con una GPU vera ION disegna con OpenGL ES. Su macchine senza accelerazione 3D (VM con display standard di Proxmox/QEMU o VirtualBox, `qxl`, `simpledrm`, schede server con `ast` o `mgag200`) oppure con OpenGL solo in software (llvmpipe) disegna con pixman, interamente sulla CPU. Con pixman ION disegna in memoria normale e copia sullo schermo solo le zone cambiate, perché la memoria video delle schede emulate è lentissima da rileggere. La scelta è automatica e finisce nel registro `~/.local/state/corewm/sessione.log`; si forza con `COREWM_RENDERER=gles` o `COREWM_RENDERER=pixman` in `~/.config/corewm/ambiente`. Per prudenza tutto è composto su un solo piano: `COREWM_PIANI=1` riaccende i piani hardware per cursore e overlay; `COREWM_RIDISEGNO=pieno` ridisegna tutto lo schermo a ogni fotogramma, se restassero residui.

**Screenshot e condivisione dello schermo.** ION implementa `wlr-screencopy`: funzionano `grim` (anche `grim -g "$(slurp)"` per una zona), `wf-recorder` e, tramite `xdg-desktop-portal-wlr`, la condivisione dello schermo in browser e videochiamate (Firefox, Chromium, Teams, Zoom, OBS).

Mancano ancora: gli scenari (usano ancora comandi di Sway).

### Avvio da TTY e dai greeter

Da TTY o da un greeter `corewm-ion` usa DRM/KMS sulla GPU primaria (o quella in `COREWM_DRM`), una sessione libseat (logind o seatd), libinput (tap sul touchpad attivo) e dmabuf per i client accelerati. I monitor collegati si affiancano da sinistra a destra, anche a caldo; `Ctrl+Alt+F1…F12` cambia console. Il cursore è una freccia Next disegnata dal compositore, oppure quello scelto dall'app.

Installazione della sessione (il compilatore Rust serve solo per costruirla):

```
make comp                      # come utente
sudo make install-sessione     # corewm-ion e corewm-session in /usr/local/bin,
                               # voce "Core:WM" in /usr/share/wayland-sessions
```

oppure `./install.sh --sessione`, che controlla e installa anche Rust e le librerie per compilare il compositore (pacchetti elencati qui sotto). Poi:

- **GDM, SDDM, LightDM**: nella schermata di accesso si sceglie la sessione **Core:WM** (KDM non esiste più: al suo posto c'è SDDM, che legge la stessa cartella).
- **greetd** (tuigreet, gtkgreet): `command = "corewm-session"`.
- **Console**: si accede su una TTY e si scrive `corewm-session`; per partire in automatico sulla tty1 si aggiunge al profilo della shell `[ "$(tty)" = /dev/tty1 ] && exec corewm-session`.

`corewm-session` imposta l'ambiente Wayland (`XDG_CURRENT_DESKTOP=CoreWM`, Firefox, Qt, SDL, Electron, Java), prende la tastiera da `localectl`, legge le variabili da `~/.config/corewm/ambiente`, apre un bus D-Bus se manca e avvia `corewm-ion --sessione`. In modalità sessione il compositore avvia la shell e la riavvia se cade, esegue i comandi di `~/.config/corewm/avvio` (uno per riga) e passa l'ambiente a D-Bus e a systemd, così i portali (`CoreWM-portals.conf`, backend GTK) trovano il display. Il registro è in `~/.local/state/corewm/sessione.log`.

Pacchetti per compilare il compositore:

```
Arch:    sudo pacman -S --needed rust seatd libinput mesa pixman libxkbcommon systemd-libs pkgconf
Debian:  sudo apt install cargo libseat-dev libinput-dev libgbm-dev libegl-dev libdrm-dev libpixman-1-dev libxkbcommon-dev libudev-dev libwayland-dev pkg-config
Fedora:  sudo dnf install cargo libseat-devel libinput-devel mesa-libgbm-devel mesa-libEGL-devel libdrm-devel pixman-devel libxkbcommon-devel systemd-devel wayland-devel
```

## Prova senza schermo

La shell è stata provata su Sway in modalità headless (`WLR_BACKENDS=headless`), con screenshot fatti con `grim`, tasti simulati con `wtype` e clic con un puntatore virtuale (protocollo wlr-virtual-pointer). L'installatore è stato provato su Ubuntu 24.04 con un utente normale.

## Sviluppo

```
make test                            # test del backend Go e del compositore Rust
qs -p shell/shell.qml                # avvia la shell dalla cartella dei sorgenti
```

La shell legge i dati da `corewmctl`; con `COREWM_CTL` si può indicare un altro eseguibile, con `COREWM_CONFIG` un'altra cartella di configurazione.
