# Core:Project

Progetti e attività in locale, per il lavoro di una o poche persone: viste personali, albero delle attività (WBS), bacheca, dipendenze, ore lavorate e scadenze nel calendario. Si apre dalle app (`corewm-project`). Funziona anche senza Core:WM (`make install-project`, oppure il pacchetto `corewm-project`).

## Viste personali

A sinistra, con il numero delle attività di ciascuna:

| Vista | Cosa mostra |
| --- | --- |
| Raccolta | ciò che hai catturato senza un progetto |
| Oggi | le scadute, quelle che scadono oggi, quelle in corso e quelle già cominciate |
| Settimana | ciò che scade o comincia entro la fine della settimana |
| In ritardo | le attività scadute e non chiuse |
| Tutte | tutte le attività aperte |

Sopra c'è la ricerca, con il filtro per tag. ++ctrl+k++ apre *Vai a…* su viste, progetti e attività; le briciole in testa al dettaglio mostrano dove si trova un'attività.

## Cattura veloce

Il campo in alto (++ctrl+n++) crea un'attività con una riga. Nel testo puoi mettere tag, priorità e scadenza:

```
Chiamare il fornitore #lavoro !2 @ven
```

- `#tag` aggiunge un tag;
- `!0`…`!3` dà la priorità;
- `@oggi`, `@domani`, `@lun`…`@dom` o `@2026-12-31` mettono la scadenza.

Da fuori: `corewm-project --capture "TESTO"`, oppure `corewm-proj add "TESTO"` da terminale (comodo su una scorciatoia).

## Progetti e albero WBS

Un progetto ha colore, stato (attivo, in pausa, chiuso, archiviato), date e avanzamento.

Le sue attività formano un **albero WBS** numerato 1, 1.1, 1.2…, con i rami da piegare:

- ++tab++ e ++shift+tab++ rientrano e fanno uscire un'attività di un livello;
- ++alt+arrow-up++ e ++alt+arrow-down++ la spostano fra le sorelle;
- avanzamento e ore di un'attività madre si sommano dalle sotto-attività, pesati con la stima.

## Bacheca

Le attività del progetto in colonne per stato (da fare, in corso, in attesa, chiuse). Si cambia lo stato trascinando la scheda nella colonna. La bacheca mostra le attività senza sotto-attività; delle chiuse, quelle degli ultimi 14 giorni.

## Dettaglio: date, ricorrenze, dipendenze, ore

Il dettaglio di un'attività ha:

- **stato**, **priorità** e **progetto**;
- **inizio** e **scadenza**, anche scritte come `oggi`, `+3` (fra tre giorni) o `25/12`;
- **ricorrenza** (ogni giorno, settimana, due settimane, mese, anno): quando la chiudi torna da fare con la data successiva;
- **stima** in ore, **tag**, **avanzamento**, **note** e **sotto-attività**;
- **dipendenze** FS, SS, FF e SF verso altre attività. I cicli non sono ammessi, e un'attività non dipende dalla sua madre o dalle sue sotto-attività. Le attività bloccate da una dipendenza sono segnate;
- **ore lavorate**, inserite a mano (1.5, 1:30 o 90m), con il giorno e una nota.

## Scadenze in Core:Cal

Le attività con una scadenza compaiono in [Core:Cal](cal.md) nel calendario «Core:Project», in sola lettura, che si aggiorna da sé. Dal dettaglio di un'attività si passa alla sua scadenza nel calendario. Il calendario nasce con la prima scadenza.

## Importare ed esportare

- **JSON** di tutto l'archivio. Reimportato si unisce senza doppioni: per ogni elemento vince la modifica più recente.
- **CSV** delle attività, anche da un foglio di calcolo. Serve almeno la colonna del titolo; le altre (progetto, wbs, stato, inizio, scadenza, stima, tag, note) possono avere i nomi in italiano o in inglese. Separatore virgola o punto e virgola.

I dati stanno in un database SQLite locale, `~/.local/share/corewm/project/progetti.db`, con il registro delle modifiche.

## Da riga di comando

`corewm-proj` lavora sullo stesso database (`--json` per un'uscita leggibile da programma). Le attività si indicano per ID: bastano i primi 8 caratteri.

| Comando | Cosa fa |
| --- | --- |
| `projects`, `project-add`, `project-set`, `project-delete` | i progetti |
| `list [inbox\|today\|week\|overdue\|all\|board]`, `tree`, `search` | le viste, l'albero, la ricerca |
| `add TESTO`, `show`, `set`, `delete` | cattura veloce, dettaglio, modifica, eliminazione |
| `done`, `start`, `reopen`, `cancel` | cambia lo stato |
| `dep ATTIVITÀ ALTRA --kind FS`, `undep` | dipendenze |
| `time ATTIVITÀ ORE` | ore lavorate |
| `tags`, `log` | tag in uso, registro delle modifiche |
| `export [json\|csv]`, `import FILE` | esportazione e importazione |
| `publish` | scrive subito le scadenze nel calendario «Core:Project» |

## Pacchetti

`corewm-project`.
