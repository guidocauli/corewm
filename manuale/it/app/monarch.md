# Monarch

Risorse, processi, servizi, inventario e scenari.

!!! note "In preparazione"
    Questa pagina è lo schema del capitolo: i punti elencati sono quelli che conterrà.

## Navigazione

In testa a ogni pagina il percorso a briciole indica dove ci si trova (per esempio *Sistema › File system › /home › guido*): ogni pezzo riporta a quel punto, le frecce accanto ripercorrono la cronologia come `Alt+←` e `Alt+→`. `Ctrl+K` apre *Vai a…*: si scrive il nome di una sezione, di un file system, di un processo, di un host o di uno scenario e si va lì.

Le sezioni sono collegate tra loro: da *Sistema* si passa ai processi ordinati per CPU o per memoria e all'analisi dello spazio dei file system; un processo porta al suo servizio systemd, un servizio ai suoi processi.

## Risorse e processi

## Spazio occupato

Un clic su un file system in *Sistema* (o *Analizza lo spazio occupato*) misura lo spazio occupato da ogni cartella e file, come gdu e ncdu, senza uscire da quel file system. Si può analizzare anche una cartella qualsiasi, scelta con *Sfoglia…*, o da terminale con `corewm-monarch space CARTELLA`.

- Le voci sono ordinate per spazio su disco (o per dimensione apparente, numero di voci, nome), con la barra in proporzione alla cartella aperta.
- `Invio` o doppio clic entra in una cartella, `Backspace` sale, `Esc` torna a *Sistema*; `Ctrl+F` filtra per nome, `F5` ripete l'analisi.
- *File più grandi* elenca i file più grandi sotto la cartella aperta.
- *Mostra* apre la voce in Core:File; *Elimina…* (o `Canc`) la cancella definitivamente, dopo una conferma, e aggiorna i totali senza una nuova analisi.
- I collegamenti fisici si contano una volta sola; le cartelle non leggibili sono segnate con `!`.


## Servizi


## Inventario
