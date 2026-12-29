# Monarch

Risorse, processi, servizi, sensori, log, inventario degli host e scenari, in un'app a finestra. Si apre dall'anello (*Sistema* e *Scenari*), con un clic sulle risorse della barra o da terminale, anche direttamente su una sezione:

```
corewm-monarch [--host HOST] [system|processes|services|sensors|logs|inventory|scenarios]
```

## Un altro host

La casella sotto il titolo sceglie la macchina: *Questo computer* o un host dell'inventario raggiungibile via ssh. *Sistema*, *Processi*, *Servizi* e *Sensori* mostrano quella; la barra accanto al nome ha il colore del suo ambiente. Ci si arriva anche da *Inventario* (*Risorse*), dal pannello degli host e con `corewm-monarch --host NOME`.

- Sull'host **non si installa niente**: i dati si leggono con una sola connessione ssh, ogni tre secondi. Serve un host Linux raggiungibile senza password (chiave o agente).
- I segnali ai processi degli altri utenti e le azioni sui servizi di sistema passano da `sudo`. Se `sudo` chiede la password, la chiede Monarch: resta in memoria per cinque minuti, non viene scritta su disco e non compare negli argomenti dei comandi.
- Su un host di produzione, o di un ambiente con la conferma, fermare o riavviare un servizio e terminare, uccidere o sospendere un processo chiedono conferma.
- Se l'host non risponde, Monarch riprova a intervalli crescenti; *Riprova* lo fa subito.
- L'analisi dello spazio occupato riguarda solo questo computer.

## Navigazione

In testa a ogni pagina il percorso a briciole indica dove ci si trova (per esempio *Sistema › File system › /home › guido*): ogni pezzo riporta a quel punto, le frecce accanto ripercorrono la cronologia come ++alt+arrow-left++ e ++alt+arrow-right++. ++ctrl+k++ apre *Vai a…*: si scrive il nome di una sezione, di un file system, di un processo, di un host o di uno scenario e si va lì.

Le sezioni sono collegate tra loro: da *Sistema* si passa ai processi ordinati per CPU o per memoria e all'analisi dello spazio dei file system; un processo porta al suo servizio systemd, un servizio ai suoi processi.

Valori, elenchi e righe si selezionano con il mouse e si copiano con ++ctrl+c++; il tasto destro copia la selezione o, senza selezione, tutto il testo.

## Sistema

- **CPU** in totale e per core, **memoria** e swap, **rete** e **dischi** al secondo, **carico**, con i grafici degli ultimi due minuti.
- **GPU**: amdgpu, e NVIDIA con `nvidia-smi`.
- **File system**: lo spazio di ciascuno; un clic apre lo spazio occupato (sotto).

## Processi

- Elenco o albero, filtro, ordinamento per colonna.
- **Termina**, **uccidi**, **sospendi** e **riprendi**, cambia la **priorità**. Per i processi di altri utenti l'autorizzazione la chiede `pkexec`.
- Da un processo si passa al suo servizio systemd.

Anche il menu di un task della barra ha *Processi in Monarch*, che apre i processi di quella finestra.

## Spazio occupato

Un clic su un file system in *Sistema* (o *Analizza lo spazio occupato*) misura lo spazio occupato da ogni cartella e file, come gdu e ncdu, senza uscire da quel file system. Si può analizzare anche una cartella qualsiasi, scelta con *Sfoglia…*, da [Core:File](file.md) o da terminale con `corewm-monarch space CARTELLA`.

- Le voci sono ordinate per spazio su disco (o per dimensione apparente, numero di voci, nome), con la barra in proporzione alla cartella aperta.
- ++enter++ o doppio clic entra in una cartella, ++backspace++ sale, ++esc++ torna a *Sistema*; ++ctrl+f++ filtra per nome, ++f5++ ripete l'analisi.
- *File più grandi* elenca i file più grandi sotto la cartella aperta.
- *Mostra* apre la voce in Core:File; *Elimina…* (o ++del++) la cancella definitivamente, dopo una conferma, e aggiorna i totali senza una nuova analisi.
- I collegamenti fisici si contano una volta sola; le cartelle non leggibili sono segnate con `!`.

## Servizi

I servizi systemd di sistema e dell'utente: stato e avvio automatico. Si avviano, fermano, riavviano, ricaricano, abilitano e disabilitano (per quelli di sistema l'autorizzazione la chiede polkit). Per ogni servizio c'è il **log** dal journal e il passaggio ai suoi processi.

## Log

I log di più macchine in un elenco solo, in ordine di tempo, che si aggiorna mentre arrivano le righe. Ogni host ha il suo colore.

- *Host* sceglie le macchine, anche un gruppo intero. Accanto al nome di ciascuna si vede se è collegata o che cosa non va; un host che cade si ricollega da solo e riprende da dove era arrivato.
- **Gravità**, **periodo** e **unità** systemd si chiedono agli host. In *File* si può scrivere il percorso di un file di log al posto del journal.
- *Come root* usa `sudo`: serve per il journal di sistema se l'utente non è nei gruppi `adm` o `systemd-journal`. Se più host chiedono la password, *Password per tutti* la invia a ognuno di loro.
- Il **filtro** lavora subito sulle righe già arrivate: maiuscole (`Aa`), espressioni regolari (`.*`), esclusione (`≠`). Il testo trovato è evidenziato.
- L'elenco segue le righe nuove finché si sta in fondo; salendo si ferma e *Segui* torna in fondo. *Pausa* (o ++space++) trattiene le righe nuove e le conta.
- Un clic su una riga ne mostra il testo intero, l'unità e il processo; da lì si copia, si restringe a quell'unità o si passa al servizio.
- *Salva…* scrive su un file le righe visibili con il filtro.

Restano in memoria le ultime 30.000 righe. Passando a un'altra sezione i log restano collegati.

## Sensori

Temperature, ventole e le altre letture hwmon, batterie e GPU. I core del processore hanno nomi per tipo con le CPU logiche che ci girano («P-core 0 · CPU 0-1», «E-core 3 · CPU 19»), il package in testa; i sensori di ogni chip sono in ordine numerico.

## Inventario

Gli host dell'inventario di Core:WM (`hosts.toml`), lo stesso componente di *Impostazioni → Host*.

- **A sinistra** i gruppi con il conteggio (un clic filtra) e, se RexDesk è installato, la casella **RexDesk** con le sue connessioni ad albero: gruppi e sottogruppi, preferiti, utente, porta e host di passaggio ereditati. Una connessione si apre (ssh nel terminale, SFTP nel file manager, RDP, VNC e FTP in RexDesk) o si importa nell'inventario; le password restano nel portachiavi di RexDesk.
- **Al centro** la tabella: filtri per stato (in linea, giù, manutenzione, non controllati) e ambiente, ordinamento per colonna, tempi di risposta. Selezione multipla (++ctrl++ + clic, ++shift++ + clic, casella, ++ctrl+a++) con le azioni sulla selezione: manutenzione sì o no, elimina. Tasti: frecce, ++enter++ connette, ++del++ elimina, ++esc++ deseleziona.
- **A destra** l'host scelto con le azioni (connetti, SFTP, risorse, log, Morrigan, manutenzione, elimina) e i campi a sezioni, con *Salva* e *Annulla* solo se qualcosa è cambiato. *Nuovo host* apre lo stesso modulo vuoto.

**Elimina** toglie gli host anche da `hosts.toml`, dopo una conferma: solo il loro testo, commenti attaccati compresi, con una copia in `hosts.toml.bak`.

Gli host di un ambiente con la conferma (*Impostazioni → Host → Ambienti*) chiedono di confermare prima di connettersi. Con *Morrigan* l'host si apre nell'auditor di sicurezza [Morrigan](https://github.com/guidocauli/morrigan), se è installato.

Con la finestra stretta il menu di Monarch diventa due caselle in alto, i gruppi si aprono da un pulsante e il dettaglio prende il posto della tabella (*‹ Elenco* per tornare).

## Scenari

L'editor degli scenari: a sinistra la mappa dei monitor e degli spazi, a destra la lista dei passi. Le finestre si trascinano sulla mappa: in tessera cambiano ordine, fluttuanti si spostano e si ridimensionano, su un altro monitor ci vanno. Cosa sono gli scenari e come si usano è nella [guida](../guida/scenari.md).

## Da riga di comando

| Comando | Cosa fa |
| --- | --- |
| `corewm-monarch [SEZIONE]` | apre Monarch su una sezione |
| `corewm-monarch --host HOST [SEZIONE]` | la stessa sezione per un host, via ssh |
| `corewm-monarch space CARTELLA` | lo spazio occupato di una cartella |
| `corewmctl monarch sys` | le risorse, una volta |
| `corewmctl monarch signal`, `renice` | segnali e priorità dei processi |
| `corewmctl monarch services`, `service`, `journal` | servizi e log |
| `corewmctl monarch … --host HOST` | gli stessi comandi su un host, via ssh |

## Pacchetti

Monarch è nel pacchetto `corewm`.
