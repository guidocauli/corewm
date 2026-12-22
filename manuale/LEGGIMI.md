# Il manuale di Core:WM — progetto

Guido Cauli <guido.cauli@gmail.com> — testi CC BY-SA 4.0

Un solo insieme di file Markdown (`manuale/it/`) da cui escono:

| Uscita | Come | Dove |
| --- | --- | --- |
| **Sito** | MkDocs Material, tema con i colori di Next e CoreHack Mono, ricerca, chiaro/scuro | GitHub Pages: https://guidocauli.github.io/corewm/ (`.github/workflows/manuale.yml`, a ogni modifica di `manuale/` su main) |
| **PDF** (fase 2) | Pandoc → Typst, un modello con la grafica di Next; un PDF per lingua | allegato a ogni release e nel pacchetto `corewm` (`/usr/share/doc/corewm/`) |
| **Nelle app** (fase 3) | voce «Manuale» nei menu di shell e app: apre la pagina giusta del sito, o la copia locale in `/usr/share/doc/corewm/manuale/` se non c'è rete | `corewmctl manual [PAGINA]` |

Anteprima in locale: `pip install "mkdocs<2" "mkdocs-material<10"`, poi `mkdocs serve -f manuale/mkdocs.yml`.

## Struttura

1. **Tutorial**: otto lezioni da fare in ordine, dall'installazione a un desktop personalizzato. Ogni lezione ha **obiettivo**, **prima di cominciare**, **passi** numerati (uno per azione, con una schermata dove serve), **verifica** (caselle da spuntare) e **dopo**. Durata: 10-15 minuti l'una.
2. **Guida**: un capitolo per ogni parte del desktop (concetti, installazione, sessione, finestre, anello, linguette, host, scenari, impostazioni). Spiega come funziona e perché.
3. **App**: una pagina per Core:File, Core:Cal, Core:Zettel, Core:Project, Core:Edit, Core:view, Core:handy, Monarch, Inti, Seraph.
4. **Riferimento**: tasti, configurazione chiave per chiave, riga di comando, file e cartelle, problemi frequenti. Dove possibile generato dal codice (vedi sotto), così non resta indietro.

## Regole di scrittura

- Italiano prima; inglese dopo, in `manuale/en/` con le stesse pagine (MkDocs con un secondo `docs_dir`, o il plugin i18n).
- Seconda persona, frasi brevi, un'azione per passo; i nomi delle voci dell'interfaccia scritti come compaiono (`«Usa questa cartella»`), i tasti con `++super+r++`.
- Termini tecnici, non colloquiali (come nell'interfaccia).
- Ogni funzione nuova entra nel manuale nello stesso commit che la introduce (le «Novità» del README rimandano alla pagina).

## Schermate

Fatte da uno script (`manuale/schermate.sh`, fase 2) che avvia ION annidato con una configurazione e dati di prova fissi, apre ogni app nello stato voluto (via `qs ipc`) e salva le PNG in `manuale/it/img/`: si rifanno tutte con un comando quando cambia la grafica, sempre con il tema Next.

## Generato dal codice (fase 2)

- tasti: da `corewmctl keys --json`;
- opzioni di configurazione: dallo schema di `corewm.toml` (`config.Schema`);
- comandi: dall'aiuto di `corewmctl`, `corewm-cal`, `corewm-zk`, `corewm-proj` (le stringhe `cli.*_usage` in `lang/*.toml`).

Un controllo in `make test` segnala tasti o opzioni senza voce nel manuale.

## Fasi

1. **Ora**: struttura, sito su GitHub Pages, schemi di tutte le pagine (con i punti da trattare), tutorial definito lezione per lezione.
2. Stesura di tutorial e app (la parte più letta), script delle schermate, riferimento generato, PDF.
3. Guida completa, manuale nelle app, traduzione inglese.
