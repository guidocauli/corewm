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
| `spicchio-app`, `spicchio-file`, `spicchio-host`, `spicchio-system`, `spicchio-scenarios`, `spicchio-impostazioni` | spicchi dell'anello |
| `sistema-cpu`, `sistema-memoria`, `sistema-disco`, `sistema-carico`, `sistema-batteria`, `sistema-monitor` | righe dello spicchio Sistema |
| `impostazioni-apri`, `impostazioni-tema`, `impostazioni-lingua`, `impostazioni-ricarica`, `impostazioni-blocca`, `impostazioni-esci` | righe dello spicchio Impostazioni |
| `file-documento`, `file-manager` | righe dello spicchio File |
| `scenario` | righe degli scenari |
| `host-ssh`, `host-sftp`, `host-ftp`, `host-http`, `host-https` | protocollo dell'host: anello, pannello Host, Impostazioni (di serie in questa cartella) |
| `host`, `host-<tipo>` (es. `host-hypervisor`, `host-server`) | host senza icona del protocollo |
| `app-<id>` (es. `app-firefox`, `app-org.codeberg.dnkl.foot`) | quell'app: anello, barra, lanciatori |
| `categoria-<categoria>` (es. `categoria-WebBrowser`, `categoria-TerminalEmulator`, `categoria-FileManager`, `categoria-TextEditor`) | app di quella categoria `.desktop` senza un'icona `app-` |
| `linguetta-terminal`, `linguetta-notifications`, `linguetta-clipboard`, `linguetta-host`, `linguetta-notes` | linguette sul bordo destro |
| `barra-anello`, `barra-spazi` | componenti della barra |
| `sessione-blocca`, `sessione-esci`, `sessione-sospendi`, `sessione-riavvia`, `sessione-spegni` | menu di fine sessione |

L'id di un'app è il nome del suo file `.desktop` senza estensione; `corewmctl windows`
mostra l'app_id delle finestre aperte.
