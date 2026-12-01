# Core:WM

**Core:WM** — Guido Cauli <guido.cauli@gmail.com>

Desktop tiling per Linux pensato per tecnici e sistemisti, con l'estetica di Next di Core:Hack. Licenza GPL-3.0.

Questa è la **fase 1 (prototipo)**: la shell in Quickshell gira sopra Sway. Il compositore proprio in Rust/Smithay arriverà nella fase 3; la shell e il backend resteranno gli stessi.

## Cosa c'è

| Parte | Cosa fa |
| --- | --- |
| Barra | Pulsante dell'anello, nido d'ape dei 7 spazi di lavoro, tray, allarme (sei sfere) per le notifiche critiche, risorse, ora |
| Anello (`Super+Spazio`) | Sei spicchi: App, File, Host, Sistema, Scenari, Impostazioni. Ricerca unica su app, documenti, host e scenari |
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
| `Super+Spazio` | Anello |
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
| `Super+Shift+Esc` | Esce da Sway, con conferma |
| `Super+Shift+R` | Ricarica la shell |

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
- Sway non permette un colore del bordo per singola finestra: l'ambiente si vede nell'etichetta della barra del titolo. Bordi colorati, nodi alle giunzioni e input a gruppi arrivano con il compositore proprio.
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

## Compositore proprio (sperimentale)

In `compositor/` c'è `corewm-comp`, il compositore Wayland di Core:WM scritto da zero in Rust su Smithay, che sostituirà Sway. Per ora gira **annidato**, in una finestra dentro la sessione corrente:

```
make comp
bin/corewm-comp -c foot -c "qs -c corewm"
```

Cosa fa già: tiling principale + pila con fessure costanti; barre del titolo Next disegnate dal compositore (CoreHack Mono, pulsanti smussati ◇ e ×); doppio clic per passare da tessera a fluttuante; trascinamento per scambiare le tessere o spostare le fluttuanti; dialoghi fluttuanti; tema letto da corewmctl e ricaricato al volo. Annidato il modificatore è Alt (Super resta al compositore ospite): `Alt+Invio`, `Alt+Shift+X`, `Alt+Shift+Spazio`, `Alt+frecce`, `Alt+Shift+Esc`.

Protocolli: xdg-shell (popup, dialoghi), xdg-decoration (sempre lato server), xdg-output, xdg-activation, xdg-foreign, layer-shell con popup (la shell Quickshell, barre e applet), selezione primaria e data-control (cliphist, wl-clipboard), elenco delle finestre per le taskbar (ext-foreign-toplevel-list), viewporter, scaling frazionario, cursor-shape, single-pixel-buffer, presentation-time. La tray delle applet passa da D-Bus (StatusNotifierItem) ed è gestita dalla shell.

Mancano ancora: avvio da TTY (DRM/KMS, libinput, libseat), multi-monitor, XWayland, spazi di lavoro e IPC per la shell, blocco schermo, screencopy e condivisione dello schermo.

## Prova senza schermo

La shell è stata provata su Sway in modalità headless (`WLR_BACKENDS=headless`), con screenshot fatti con `grim`, tasti simulati con `wtype` e clic con un puntatore virtuale (protocollo wlr-virtual-pointer). L'installatore è stato provato su Ubuntu 24.04 con un utente normale.

## Sviluppo

```
make test                            # test del backend Go e del compositore Rust
qs -p shell/shell.qml                # avvia la shell dalla cartella dei sorgenti
```

La shell legge i dati da `corewmctl`; con `COREWM_CTL` si può indicare un altro eseguibile, con `COREWM_CONFIG` un'altra cartella di configurazione.
