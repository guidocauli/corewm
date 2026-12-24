# Core:Cal

Calendario, attività e promemoria. Lavora sui file del tuo disco e si sincronizza con gli account online quando c'è la rete. Si apre dalle app (`corewm-calendar`) o con un clic sull'orologio della barra, che mostra prima la linguetta **Calendario**. Funziona anche senza Core:WM (`make install-cal`, oppure il pacchetto `corewm-cal`).

## La finestra

- **Viste**: mese, settimana, giorno e agenda (++m++, ++s++, ++g++, ++a++); ++arrow-left++ e ++arrow-right++ vanno avanti e indietro, ++t++ torna a oggi.
- **A sinistra**: il mese piccolo e i calendari, da mostrare o nascondere, con nome e colore. ++ctrl+b++ (o ◧) nasconde la barra laterale. In una finestra stretta calendario e attività si vedono uno alla volta, a tutta larghezza; viste, ricerca e nuova attività sono nel menu ≡.
- **A destra**: le attività, con aggiunta veloce, scadenze, priorità e completamento. ++ctrl+t++ apre e chiude il pannello; chiuso, resta una linguetta sul bordo con il numero delle attività. Il bordo si trascina per allargarlo.
- **Eventi**: ++n++ ne crea uno. Nella settimana e nel giorno si spostano trascinandoli (15 minuti per passo, anche da un giorno all'altro) e si allungano dal bordo in basso.
- **Ricerca** in tutti i calendari: ++ctrl+f++. ++ctrl+k++ apre *Vai a…* su viste, calendari e comandi.
- **Sincronizza ora**: ++ctrl+r++.

La finestra si adatta a ogni misura: con poco spazio viste e pulsanti si accorciano, i riquadri del mese mostrano solo i titoli e, piccolissimi, un puntino per evento. La disposizione si ricorda in `~/.config/corewm/calendar-ui.json`.

## Ripetizioni

Un evento o un'attività si ripete ogni giorno, ogni settimana, nei giorni feriali, ogni mese, ogni anno o con una regola RRULE qualunque. Modificando un'occorrenza scegli se cambiare solo quella o tutta la serie. Un'attività che si ripete, quando la completi, passa alla scadenza successiva e si chiude dopo l'ultima.

## Calendari locali

Ogni calendario è una cartella con un file `.ics` per elemento in `~/.local/share/corewm/calendars`: è il formato *vdir* di khal, todoman e vdirsyncer, quindi quei programmi leggono gli stessi dati. Si lavora senza rete; le modifiche partono alla sincronia successiva.

Se lo stesso elemento cambia sia qui sia sul server, vince il server e la copia locale resta in `.conflitti/` dentro il calendario.

## Account: CalDAV, Google, Microsoft 365, abbonamenti

Per aggiungere un account basta l'indirizzo email: Core:Cal riconosce il servizio.

| Servizio | Come si accede |
| --- | --- |
| Gmail e Google Workspace (Calendar e Tasks) | dal browser (OAuth): la password non passa da Core:Cal |
| Outlook.com, Hotmail, Live, Microsoft 365 (calendari e To Do) | dal browser, o con un codice da un altro dispositivo |
| Domini propri | riconosciuti dai server di posta (MX) o, per Microsoft 365, dal servizio di accesso di Microsoft |
| iCloud, Fastmail, Yahoo, GMX, Posteo, mailbox.org | con la password, meglio una password per le app |
| Server CalDAV (Nextcloud, Radicale…) | basta il dominio, il calendario si trova da sé; con la password |
| Abbonamenti `.ics` e `webcal://` | indirizzo del calendario, in sola lettura |

Password e token vanno nel portachiavi (Secret Service); senza portachiavi, in un file leggibile solo da te. In alternativa un comando che dà la password (`password_command`, per esempio con `pass` o `gopass`).

!!! note "Google senza accesso dal browser"
    Se la tua copia di Core:Cal non ha un client OAuth per Google, usa l'**indirizzo segreto in formato iCal** del calendario (Impostazioni di Google Calendar) come abbonamento: in sola lettura. Chi compila Core:Cal trova nel README come registrare i client Google e Microsoft.

## Importare ed esportare

| Formato | Importa | Esporta | Note |
| --- | --- | --- | --- |
| iCalendar `.ics` | sì | sì | fusi orari, ricorrenze, eccezioni e promemoria; le proprietà sconosciute restano com'erano |
| todo.txt | sì | sì | attività |
| CSV | sì | sì | Outlook, Google, fogli di calcolo; intestazioni in italiano o inglese |
| Markdown | sì | sì | anche le attività di Obsidian con 📅 e ⏫ |
| Org-mode | sì | sì | TODO e DONE, SCHEDULED, DEADLINE |

Un file `.ics` aperto con Core:Cal (doppio clic in Core:File) si importa.

## Promemoria

Il servizio `corewm-cal serve` manda le notifiche dei promemoria, con *Apri*, *Rimanda 10 min* e *Fatto*, e sincronizza gli account ogni 15 minuti (gli abbonamenti ogni 6 ore). In Core:WM lo avvia la shell; altrimenti `corewm-cal service install` lo attiva come servizio utente di systemd, oppure c'è il pulsante nell'app. Resta uno solo anche se avviato più volte, e a riposo non consuma CPU.

## In Core:WM

- Un clic sull'orologio della barra apre la linguetta **Calendario**: il mese con i giorni impegnati, gli eventi di oggi e dei due giorni dopo, le attività da fare.
- La ricerca dell'anello trova anche eventi e attività.
- Le attività di [Core:Project](project.md) con una scadenza compaiono nel calendario di sola lettura «Core:Project».

## Da riga di comando

`corewm-cal` lavora sugli stessi dati, anche per script e altri programmi (`--json` dà un'uscita leggibile da programma).

| Comando | Cosa fa |
| --- | --- |
| `events`, `agenda`, `todos`, `search` | elenca eventi, agenda, attività; cerca |
| `add`, `todo`, `save`, `delete`, `complete` | crea, modifica, elimina, completa |
| `import FILE`, `export` | importa ed esporta nei formati della tabella sopra |
| `calendars`, `accounts`, `account-add`, `login`, `sync` | calendari, account, accesso, sincronia |
| `serve`, `service install` | il servizio dei promemoria e della sincronia |

## Pacchetti

`corewm-cal`. Consigliati: `corewm-common` (tema) e libnotify.
