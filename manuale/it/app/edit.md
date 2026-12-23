# Core:Edit

L'editor di testo di Core:WM, pensato per i file di configurazione e gli script: schede, colori della sintassi, cerca e sostituisci, file sugli host via ssh e salvataggio come amministratore. Si apre dalle app, da [Core:File](file.md) o da terminale:

```
corewm-edit [FILE…]
corewm-edit --host HOST PERCORSO
```

## La finestra

In alto la barra dei menu e le schede, al centro il testo con i numeri di riga, in basso la barra di stato: riga e colonna, linguaggio, rientro, fine riga e codifica. Nelle finestre strette le scelte della barra di stato stanno nei menu *Formato* e *Linguaggio*, e i menu che non ci stanno sotto «»».

I menu si aprono anche con ++f10++ o ++alt++ e la lettera sottolineata, poi frecce, ++enter++ ed ++esc++. ++f1++ mostra tutte le scorciatoie.

| Tasti | Cosa fanno |
| --- | --- |
| ++ctrl+n++, ++ctrl+o++ | file nuovo, apri |
| ++ctrl+shift+o++ | apri da un host |
| ++ctrl+s++, ++ctrl+shift+s++, ++ctrl+alt+s++ | salva, salva come, salva tutto |
| ++f5++ | ricarica dal disco |
| ++ctrl+w++, ++ctrl+shift+w++ | chiude la scheda, tutte le schede |
| ++ctrl+shift+t++ | riapre l'ultima scheda chiusa |
| ++ctrl+tab++, ++ctrl+shift+tab++ | scheda successiva, precedente |
| ++alt+1++ … ++alt+9++ | scheda per posizione (9: l'ultima) |
| ++ctrl+shift+page-down++, ++ctrl+shift+page-up++ | sposta la scheda |
| ++ctrl+f++, ++ctrl+h++, ++ctrl+shift+f++ | cerca, sostituisci, cerca nei file |
| ++f3++, ++shift+f3++ | occorrenza successiva, precedente |
| ++ctrl+f3++ | cerca la selezione o la parola sotto il cursore |
| ++ctrl+g++ (o ++ctrl+l++) | vai alla riga, anche `riga:colonna` |
| ++ctrl+f2++, ++f2++, ++shift+f2++ | segnalibro, successivo, precedente |
| ++ctrl+b++ | parentesi corrispondente |
| ++ctrl+plus++, ++ctrl+minus++, ++ctrl+0++ (e ++ctrl++ + rotella) | dimensione del testo |
| ++ctrl+q++ | esce |

## Schede

Si trascinano per cambiare ordine; il pulsante destro apre il menu della scheda (chiudi le altre, a destra, a sinistra, copia il percorso, apri la cartella), quello centrale la chiude. Avviando Core:Edit senza un file si riaprono le schede dell'ultima volta, alla stessa riga: si disattiva in *Vista → Riapri le schede all'avvio*. I file sugli host non si riaprono da soli e restano in *File → Apri recenti*.

## Scrivere

- **Rientro**: con tab o con spazi, riconosciuto dal file. ++tab++ e ++shift+tab++ rientrano e fanno uscire le righe scelte; ++enter++ tiene il rientro della riga.
- ++ctrl+slash++ commenta e scommenta le righe con il commento del linguaggio.
- ++ctrl+d++ duplica la riga o la selezione, ++ctrl+shift+k++ cancella la riga, ++alt+arrow-up++ e ++alt+arrow-down++ la spostano, ++ctrl+j++ unisce le righe.
- ++ctrl+u++ e ++ctrl+shift+u++ passano a minuscole e maiuscole.
- **Modifica → Righe**: ordina (alfabetico, inverso, per numero), inverte, rimuove le righe duplicate o vuote. Sulla selezione, o su tutto il testo se non c'è.
- **Modifica → Spazi e tabulazioni**: spazi a fine riga, tab in spazi e spazi in tab.
- **Editor di colonna** (++alt+shift+c++): inserisce lo stesso testo, o numeri progressivi, alla colonna del cursore in tutte le righe selezionate.
- **Segnalibri**: anche con ++ctrl++ + clic sul numero di riga; seguono la riga quando il testo cambia.
- **Vista**: spazi e tabulazioni visibili; evidenzia le parole uguali a quella selezionata.

## Cerca e sostituisci

Le occorrenze si evidenziano mentre scrivi. Sotto i campi, per quella selezionata, si vede com'è, come diventa e cosa contiene ogni gruppo: *Sostituisci* scrive esattamente quello.

| Opzione | Cosa fa |
| --- | --- |
| `Aa` | distingue maiuscole e minuscole |
| `\b` | parola intera |
| `.*` | espressione regolare; `?` inserisce gli elementi più usati |
| `\n` | senza espressioni: `\n`, `\t` e `\xHH` valgono nel testo cercato e in quello che sostituisce |
| `[ ]` | solo nella selezione (da sé, se sostituisci con più righe selezionate) |

*Elenco* mostra tutte le occorrenze con la loro riga; *Cerca → Elenca in tutte le schede* fa lo stesso per tutti i file aperti. ++arrow-up++ e ++arrow-down++ nei campi richiamano i testi già usati.

### Espressioni regolari

`^` e `$` sono inizio e fine di ogni riga, il punto non prende l'a capo (con `(?s)` sì).

| Espressione | Significato |
| --- | --- |
| `\d` `\w` `\s` `\p{L}` | cifra, lettera o cifra o `_`, spazio, lettera Unicode |
| `(…)` `(?:…)` `(?<nome>…)` | gruppo, gruppo non catturato, gruppo con nome |
| `\1` `\k<nome>` | il testo di un gruppo |
| `(?=…)` `(?!…)` `(?<=…)` `(?<!…)` | seguito da, non seguito da, preceduto da, non preceduto da |
| `(?i)` `(?s)` `(?x)` | ignora le maiuscole, il punto prende l'a capo, spazi e commenti ammessi |

Nel testo che sostituisce:

| Sequenza | Significato |
| --- | --- |
| `$1` (o `\1`), `${nome}`, `$&` | un gruppo, un gruppo con nome, tutta l'occorrenza |
| `\n` `\t` `\x{20AC}` `$$` | a capo, tabulazione, un carattere, un dollaro |
| `\U…\E` `\L…\E` `\u` `\l` | maiuscole, minuscole, solo la lettera dopo |

Per esempio `(\w+)=(.*)` con `\U$1\E: $2` trasforma `porta=22` in `PORTA: 22`. Una ricerca che dura più di qualche secondo si ferma e lo dice.

### Cerca nei file

++ctrl+shift+f++ cerca in una cartella di questo computer. I filtri sono quelli del selettore dei file: `*.go !*_test.go`, `src/**/*.qml`. `**` scende nelle sottocartelle, `.` guarda i file nascosti, `→` aggiunge la sostituzione: l'elenco mostra ogni riga com'è e come diventa, e *Sostituisci nei file* scrive su disco dopo una conferma. Questa modifica non si annulla con ++ctrl+z++.

## Colori della sintassi

Shell, Python, Go, C e C++, Rust, JavaScript e QML, JSON, YAML, TOML, INI e unità systemd, file di configurazione (`sshd_config`, `fstab`, `hosts`, `sudoers`…), nginx, XML e HTML, Markdown, SQL, Dockerfile, Makefile, diff, log, Lua, Perl e PHP. Il linguaggio si riconosce dal nome, dal percorso o dalla riga `#!`.

I colori si calcolano solo per le righe visibili; oltre i 2 MB il file si mostra senza colori. Il cursore non lampeggia: a editor fermo non c'è nessun ridisegno.

## File sugli host

*Apri* e *Salva come* usano il selettore dei file di Core:WM: in alto si sceglie questo computer o un host dell'inventario, e le cartelle si sfogliano allo stesso modo. Nel percorso si può scrivere anche `host:/etc/hosts`. ++ctrl+shift+o++ parte dall'ultimo host usato; da terminale `corewm-edit --host HOST PERCORSO` o un indirizzo `sftp://`.

Si legge e si salva via ssh, con gli host e le chiavi di Core:WM: niente da montare. Per sfogliare le cartelle serve il server sftp sull'host.

## Salvare senza sorprese

- Salvando, Core:Edit controlla che il file non sia cambiato da quando l'hai aperto. Se è cambiato puoi ricaricarlo o sovrascriverlo.
- La copia completa va prima in un file temporaneo e poi sul file, che resta lo stesso: proprietario, permessi, ACL e contesto SELinux non cambiano.
- Un file locale cambiato da un altro programma si ricarica da solo se non hai modifiche; altrimenti te lo dice.
- Fine riga CRLF e codifica Latin-1 restano come le hai trovate.
- **Come amministratore**: un file che non puoi leggere o scrivere si apre e si salva con `pkexec`, che chiede l'autorizzazione.

## Da riga di comando

`corewmctl edit read|write|stat` è il motore di Core:Edit: legge, scrive e controlla un file, locale o su un host, con le stesse regole. `corewmctl edit list [--host HOST] [CARTELLA]` elenca una cartella; `edit find` e `edit search` cercano in un testo e nei file, con la richiesta in JSON sullo standard input.

## Pacchetti

`corewm-edit`.
