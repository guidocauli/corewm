# Impostazioni

Le opzioni del desktop, dalla finestra delle impostazioni.

!!! note "In preparazione"
    Questa pagina è lo schema del capitolo: i punti elencati sono quelli che conterrà.

## Generali


## Tasti


## App predefinite


## Energia

## Caratteri

*Impostazioni → Aspetto → Caratteri* dà a ogni zona la sua famiglia e il suo corpo:

| Zona | Dove si vede |
| --- | --- |
| Titoli delle finestre | le barre disegnate da ION |
| Titoli e controlli | etichette, pulsanti e titoli della shell e delle app di Core:WM |
| Testo | elenchi, campi, note e contenuti |
| Barra e linguette, Menu, Notifiche | le parti della shell; senza una scelta seguono Titoli e controlli o Testo |
| Terminale | foot, kitty, alacritty e ghostty aperti da Core:WM (finestre nuove) |
| App GTK e GNOME | il carattere dell'interfaccia e quello a larghezza fissa |

Il corpo è quello del testo normale: gli altri testi della zona mantengono le proporzioni e le righe crescono con loro. *Default* toglie la scelta. Le app Qt seguono il carattere delle app GTK solo con il tema di piattaforma GTK; Core:File e Core:Edit hanno anche un corpo proprio nelle loro opzioni.

Alle scale maggiori del 100% CoreHack Mono, il carattere di partenza, è disegnato sui pixel del monitor: il testo resta nitido anche al 125% o al 150%. Gli altri caratteri a quelle scale possono sembrare un po' più morbidi.

Dalla riga di comando: `corewmctl fonts`, `corewmctl fonts list --mono`, `corewmctl fonts set text "JetBrains Mono" 13`, `corewmctl fonts reset`.
