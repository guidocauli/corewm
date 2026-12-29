# Impostazioni

Le opzioni del desktop, dalla finestra delle impostazioni.

Il menu a sinistra raccoglie le sezioni in quattro gruppi; le schede in alto dividono ogni sezione.

| Gruppo | Sezione | Schede |
| --- | --- | --- |
| Desktop | Aspetto | Tema, Colori, Caratteri, Sfondi, Effetti e icone |
| | Finestre | Disposizione, Comportamento, Sessione |
| | Barra | Componenti, Task, Posizione e menu |
| | Spazi di lavoro | Spazi, Nido, Regole per app, Scenari |
| | Applicazioni | Preferite, App Default |
| | Notifiche | Non disturbare, Fonti, Colori |
| Dispositivi | Schermi | Monitor, Scala e nuovi monitor |
| | Tastiera e mouse | Tastiera, Mouse, Touchpad, Scorciatoie |
| | Audio, Bluetooth | |
| | Stampanti | Stampanti, Scanner |
| | Alimentazione | Inattività e blocco, Batteria, Coperchio |
| Rete e host | Rete | Stato e Wi‑Fi, Connessioni e VPN, Proxy |
| | Host | Inventario, Ambienti, Controllo |
| | SSH | Chiavi e agente, Connessioni, Tunnel, Snippet |
| Sistema | Lingua e utenti | Data e ora, Lingua, Utenti |
| | Aggiornamenti | Aggiornamenti, Pacchetti |
| | Portachiavi | Password, Chiavi GPG, Servizio dei segreti |
| | Backup | |
| | Accessibilità | Vista, Tastiera, Ascolto e lettura |

**Ricerca.** *Cerca un'impostazione* trova sezioni, schede e singole voci, anche dalle parole della descrizione: Invio apre la scheda ed evidenzia la voce. Le stesse voci compaiono nella ricerca di Super+Spazio.

| Tasti | Effetto |
| --- | --- |
| Ctrl+F, Ctrl+K | ricerca |
| Ctrl+Tab, Ctrl+Maiusc+Tab | scheda successiva, precedente |
| Ctrl+PagGiù, Ctrl+PagSu | sezione successiva, precedente |
| Alt+←, Alt+→ | indietro, avanti |
| Esc | chiude |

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

## Stampanti

*Cerca in rete e USB* elenca le stampanti (chiede l'autorizzazione); in alternativa si scrive l'indirizzo IP o il nome di una stampante e si preme *Rileva*. Ogni stampante compare una volta, con tutte le connessioni che accetta:

| Connessione | Quando usarla |
|---|---|
| IPP, *senza driver* | la scelta consigliata: la stampante accetta IPP Everywhere e non serve nessun driver |
| IPP cifrato (TLS) | come sopra, con la connessione cifrata |
| *nome in rete* | segue la stampante anche se cambia indirizzo IP; è la consigliata se il nome `.local` si risolve su questo computer |
| JetDirect (porta 9100) | stampanti senza IPP Everywhere: serve un driver |
| LPD | stampanti vecchie o server di stampa: serve un driver |
| USB | stampante collegata al computer: serve un driver |

**Driver.** L'elenco dipende dal modello e dalla connessione: prima quelli *per questo modello*, poi quelli di un *modello simile*, infine i *generici*, che funzionano solo se la stampante supporta il linguaggio indicato (PostScript, PCL, PDF). *Cerca driver* cerca per testo fra tutti quelli installati.

- **Installa altri driver** installa dai repository della distribuzione il database OpenPrinting (foomatic), Gutenprint e i pacchetti della marca. Su Arch alcuni driver (per esempio `brlaser` per Brother) sono solo in AUR: la pagina li indica.
- **File PPD…** usa un PPD scaricato dal sito del produttore.

**Connessione**, sulla riga di una stampante già configurata, ne cambia connessione e driver: nome della coda, lavori e impostazioni restano. Per esempio, passa da LPD a IPP una stampante aggiunta con la connessione sbagliata.

Da terminale:

```sh
corewmctl print discover 192.168.1.20                      # le connessioni di una stampante
corewmctl print drivers-for lpd://192.168.1.20/lp --model "HP LaserJet 4250"
corewmctl print add Ufficio ipp://192.168.1.20/ipp/print   # senza driver
corewmctl print set Ufficio socket://192.168.1.20:9100 --ppd modello.ppd
```

## Bluetooth

*Impostazioni → Bluetooth* accende l'adattatore, cerca e abbina i dispositivi e mostra quelli abbinati con stato e batteria. Tutto passa dalla GUI:

- **Dal computer**: *Cerca dispositivi*, poi *Abbina*. Su un telefono va tenuta aperta la schermata Bluetooth delle impostazioni.
- **Dall'altro dispositivo**: *Visibile* rende il computer visibile e abbinabile per tre minuti.
- **Codici e consensi** compaiono in una finestra sopra le altre: il codice da confrontare con quello del telefono, quello da digitare su una tastiera, il PIN dei dispositivi vecchi, la richiesta di un dispositivo che vuole connettersi. Senza risposta la richiesta scade.

Un dispositivo abbinato si ricollega da solo; *Si ricollega* lo disattiva. Se il servizio Bluetooth non è attivo o manca BlueZ, la pagina ha il pulsante per attivarlo o installarlo. Se manca l'adattatore, dice quando la causa è un kernel aggiornato senza riavviare o un firmware mancante.
