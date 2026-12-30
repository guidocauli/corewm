# Core:Zettel

Note Zettelkasten in Markdown: una cartella di file, collegamenti tra le note, grafo, backlink e rinomina che aggiorna tutto. Si apre dalle app (`corewm-zettel`). Funziona anche senza Core:WM (`make install-zettel`, oppure il pacchetto `corewm-zettel`).

## La cartella delle note

Le note sono file Markdown in una cartella, anche con sottocartelle. La scegli con *Cartella delle note…* (o *Sfoglia…*). Un vault di Obsidian o la cartella di [zettelnote](https://github.com/guidocauli/zettelnote) vanno bene così come sono.

- **Titolo**: `title:` nel frontmatter, altrimenti il primo `# Titolo`, altrimenti il nome del file.
- **Collegamenti**: `[[Nota]]`, `[[Nota|testo]]`, `[[Nota#Sezione]]`, `![[Nota]]` (incorporata) e `[testo](nota.md)`. Un collegamento trova la nota per nome del file, percorso, titolo o alias; con due file dallo stesso nome vince quello nella stessa cartella.
- **Tag**: `#tag`, anche annidati (`#progetto/analisi`), e `tags:` nel frontmatter. **Alias**: `aliases:`.
- Le cartelle nascoste (`.obsidian`, `.git`, `.trash`) e il codice (blocchi e `in linea`) non contano.
- I **file nuovi** prendono il nome dal titolo (`Teoria dei grafi.md`, come Obsidian) o lo slug (`teoria-dei-grafi.md`, come zettelnote).
- Le note eliminate vanno in `.trash/`. I file cambiati da altri programmi si rileggono subito.

## Scrivere e collegare

- L'editor colora il Markdown: titoli, collegamenti (quelli rotti in arancio), tag, codice e frontmatter.
- **Anteprima** accanto, sotto o da sola: ++ctrl+e++.
- Scrivendo `[[` o `#` compaiono le note e i tag; ++ctrl+space++ li richiama anche dopo.
- ++ctrl++ + clic o ++ctrl+enter++ segue un collegamento; se la nota non c'è, la crea.
- ++enter++ continua gli elenchi, ++tab++ rientra.
- **Numeri di riga** a sinistra: un clic seleziona la riga, trascinando se ne selezionano più d'una. Si tolgono dal menu ≡. ++ctrl+shift+g++ va a una riga.
- **Salvataggio automatico** poco dopo l'ultima modifica. Se un altro programma cambia la nota mentre la modifichi, scegli fra *Ricarica* e *Sovrascrivi*; se cambi nota nel frattempo, le tue modifiche finiscono in una «copia in conflitto».
- **Salto rapido**: ++ctrl+o++ apre una nota per nome e la crea se non c'è.

## Nuova nota con i tag

++ctrl+n++ chiede titolo, tag e cartella. I tag si scrivono separati da virgola o spazio; sotto al campo compaiono quelli già usati, da scegliere con un clic o con ++arrow-up++ ++arrow-down++ e ++enter++. Un clic su un tag scelto lo toglie. `/` li annida (`progetto/analisi`). Finiscono in `tags:` nel frontmatter. Se l'elenco delle note è filtrato per un tag, la nota nuova parte con quello.

## Cerca e sostituisci

++ctrl+f++ cerca nella nota, ++ctrl+h++ cerca e sostituisce, ++f3++ e ++shift+f3++ vanno all'occorrenza dopo e a quella prima, ++esc++ chiude. ++ctrl+shift+f++ cerca in tutte le note.

- Le occorrenze si evidenziano mentre scrivi. Opzioni: `Aa` maiuscole e minuscole, `\b` parola intera, `.*` espressione regolare, `\n` sequenze come `\n` e `\t`, `[ ]` solo nella selezione.
- **Anteprima** elenca ogni occorrenza con il numero di riga, la riga com'è e come diventerebbe. Un clic ci porta; la casella la esclude da *Sostituisci tutte*.
- *Sostituisci tutte* si annulla con un solo ++ctrl+z++.
- Le **espressioni regolari** sono complete: gruppi anche con nome, riferimenti, `\p{L}`, lookahead e lookbehind, `(?i)`. `.↵` fa prendere al punto anche l'a capo; `?` elenca gli elementi da inserire. Sotto i campi si vedono i gruppi catturati.
- Nel testo che sostituisce: `$1`, `${nome}`, `$&`, `\n`, `\U…\E` per le maiuscole e `\L…\E` per le minuscole.
- Un'espressione sbagliata dice cosa non va; una troppo lenta si ferma dopo 3 secondi, senza bloccare l'editor.

## Anteprima, grafo, backlink, menzioni

Il pannello a destra mostra, per la nota aperta:

- il **grafo locale**, a 1 o 2 passi;
- i **backlink**, cioè le note che portano qui, con la riga che contiene il collegamento;
- i **collegamenti in uscita**: quelli rotti si creano con un clic;
- le **menzioni non collegate**: le note che nominano questa per titolo, nome o alias senza un collegamento. *Collega* le trasforma in `[[…]]`.

Il **grafo** di tutte le note (++ctrl+g++): trascinare sposta il disegno, la rotella ingrandisce, il puntatore su una nota mette in luce le vicine, un clic la apre. Si filtra per tag e, a richiesta, mostra le note orfane. Le posizioni restano stabili da un aggiornamento all'altro.

Per **scoprire**: ricerca nel titolo e nel testo con le righe trovate (`#tag` filtra), tag annidati con il conteggio, note orfane, collegamenti rotti, note senza tag.

## Rinomina sicura

++f2++ (o un clic sul titolo) cambia il titolo e il nome del file, anche la cartella. Tutti i collegamenti `[[…]]` e Markdown che portavano alla nota si riscrivono in tutte le note. Quelli che passano da un alias restano com'erano, perché l'alias vale ancora; il codice non si tocca.

## Da riga di comando

`corewm-zk` lavora sulla stessa cartella (`--json` per un'uscita leggibile da programma):

| Comando | Cosa fa |
| --- | --- |
| `list`, `show`, `path`, `search`, `tags` | elenca, mostra, cerca |
| `new`, `rename`, `delete` | crea (anche con `--tags A,B`), rinomina (con i collegamenti), elimina |
| `links`, `backlinks`, `mentions` | collegamenti in uscita, in entrata, menzioni non collegate |
| `check` | collegamenti rotti e note orfane |
| `graph` | il grafo, anche in formato Graphviz DOT |

## Pacchetti

`corewm-zettel`.
