# Icone di Core:WM

Core:WM — Guido Cauli <guido.cauli@gmail.com>

Di serie i nomi qui sotto prendono le icone del tema **CoreHack Neon** (in `icone/CoreHack-Neon`
del repository). Per sostituirne una, le icone si mettono qui (vengono installate con la shell) oppure
in `~/.config/corewm/icone/`, che ha la precedenza. Formato SVG (consigliato) o PNG,
quadrate; il colore conta: le icone si mostrano così come sono. Il nome del file
(senza estensione) dice dove va l'icona; un'icona mancante lascia il solo testo o
l'icona del tema.

| Nome | Dove |
| --- | --- |
| `sector-app`, `sector-file`, `sector-host`, `sector-system`, `sector-scenarios`, `sector-settings` | spicchi dell'anello |
| `system-cpu`, `system-memory`, `system-disk`, `system-load`, `system-battery`, `system-network`, `system-monitor` | righe dello spicchio Sistema e barra |
| `settings-open`, `settings-theme`, `settings-language`, `settings-reload`, `settings-lock`, `settings-exit` | righe dello spicchio Impostazioni |
| `file-document`, `file-manager` | righe dello spicchio File |
| `scenario`, `calculator`, `command`, `record`, `record-window`, `qr` | scenari, calcoli, comandi, registrazione e QR nell'anello |
| `host-ssh`, `host-sftp`, `host-ftp`, `host-http`, `host-https` | protocollo dell'host: anello, pannello Host, Impostazioni (di serie in questa cartella) |
| `host`, `host-<tipo>` (es. `host-hypervisor`, `host-server`, `host-network`) | host senza icona del protocollo |
| `app-<id>` (es. `app-firefox`, `app-org.codeberg.dnkl.foot`) | quell'app: anello, barra, lanciatori |
| `category-<categoria>` (es. `category-WebBrowser`, `category-TerminalEmulator`, `category-FileManager`, `category-TextEditor`) | app di quella categoria `.desktop` senza un'icona `app-` |
| `tab-terminal`, `tab-notifications`, `tab-clipboard`, `tab-host`, `tab-notes` | linguette sul bordo destro |
| `bar-ring` | pulsante del menu nella barra (senza, il prompt disegnato) |
| `session-lock`, `session-switch-user`, `session-exit`, `session-suspend`, `session-reboot`, `session-poweroff` | pulsanti del menu di fine sessione |

I nomi italiani delle versioni precedenti (`spicchio-app`, `sistema-cpu`, `linguetta-note`,
`categoria-…`…) valgono ancora per i file già presenti in `~/.config/corewm/icone/`.

L'id di un'app è il nome del suo file `.desktop` senza estensione; `corewmctl windows`
mostra l'app_id delle finestre aperte.
| `osd-brightness`, `osd-keyboard-brightness`, `osd-airplane`, `osd-bluetooth` | indicatore a schermo dei tasti Fn (di serie in questa cartella) |
| `display-extend`, `display-duplicate`, `display-internal`, `display-external` | scelta dei monitor del tasto Fn (di serie in questa cartella) |
| `screenshot-area`, `screenshot-window`, `screenshot-screen` | cattura dello schermo, anello (di serie in questa cartella) |
