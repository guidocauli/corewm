# Core:handy

Gesti della mano davanti alla webcam che diventano azioni: spostare il fuoco, sfogliare le colonne, aprire l'Exposé, massimizzare, o un comando qualsiasi. Il riconoscimento della mano avviene in locale (MediaPipe): le immagini non lasciano il computer. Si apre dalle app (voce *Core:handy*) o da terminale:

```
corewm-handy [--section status|gestures|tuning|calibration]
```

## Primo avvio

1. Apri Core:handy: la pagina *Stato* dice se l'ambiente è pronto.
2. Premi il pulsante di preparazione: scarica l'ambiente Python (MediaPipe, OpenCV) e il modello, verificato con SHA-256, in `~/.local/share/corewm-handy`. Da terminale: `corewm-handy setup`.
3. Accendi il motore. L'anteprima mostra la mano vista, il gesto riconosciuto con la sua sicurezza, l'ascolto e la barra dell'attivazione; sotto, il motivo per cui un gesto visto non fa l'azione (non in ascolto, gesto senza azione, azione non riuscita).
4. Fai la *Taratura* (sotto): circa 40 secondi.

**Webcam integrata spenta dal firmware** (tasto funzione, MSI Center): sui portatili MSI (driver `msi-ec`) e Lenovo IdeaPad (`ideapad_laptop`) Core:handy la riaccende da *Stato*, o da solo all'avvio del motore, e la rispegne alla fine. Il permesso si dà una volta sola con `sudo corewm-handy power rule` (o il pulsante, con pkexec). `corewm-handy cameras` elenca le webcam trovate, con permessi e consigli.

## I gesti

**Mettersi in ascolto**: la mano aperta, ferma, per un attimo. Da lì i gesti fanno la loro azione. Con l'opzione *Sempre in ascolto* non serve.

Ogni gesto si può cambiare nella pagina *Gesti*; questi sono i Default.

| Gesto | Default |
| --- | --- |
| Pollice in su, pollice in giù | volume su, volume giù |
| Vittoria | riproduci o metti in pausa |
| Pugno | audio muto |
| Corna | Exposé |
| Indice che punta a destra, sinistra, in su o in giù | sposta il fuoco sulla finestra in quella direzione; tenuto, si ripete come un tasto |
| Colpo rapido della mano aperta di lato | sfoglia le colonne, come per girare pagina (anche senza ascolto) |
| Colpo rapido della mano aperta in su o in giù | spazio di lavoro precedente o successivo |
| Colpo rapido con indice e medio alzati (basta piegare il polso) | porta la finestra nella colonna o nella riga accanto |
| Mano aperta che si avvicina alla webcam | massimizza |
| Mano aperta che si allontana | Exposé |

Gli spostamenti seguono il **movimento**, non la posizione: ogni colpo fa un'azione e il ritorno della mano non conta, così si ripete il colpo senza tornare al centro. Con due mani in vista vale la più vicina alla webcam.

**Nell'Exposé** l'indice e lo sfogliare si muovono fra le miniature per righe e colonne, la mano che si avvicina attiva la finestra scelta; sfogliare in alto o in basso cambia spazio di lavoro. Per gli altri gesti ci sono le azioni *Exposé: attiva la finestra scelta* ed *Exposé: chiudi*.

## Le pagine

- **Stato**: preparazione dell'ambiente, motore acceso o spento, webcam, anteprima di che cosa vede in quel momento.
- **Gesti**: una casella per ogni gesto, l'azione da un elenco (le azioni di Core:WM) o un comando, la ripetizione tenendo il gesto.
- **Regolazioni**: tempi, sicurezza minima, fotogrammi al secondo, avvisi, *Sempre in ascolto*, movimenti senza attivazione, la mano più vicina, la webcam integrata, l'icona nell'area di notifica e l'avvio con la sessione.
- **Taratura**: guida una sequenza di gesti (mano ferma, indice nelle quattro direzioni, colpi a destra e a sinistra, pugno, pollice, vittoria). Il motore la registra senza fare azioni e misura, sulla tua mano e sulla tua webcam, le soglie di quiete, del colpo, dell'indice teso e della sicurezza. Mostra quanto riconosce passo per passo e applica le soglie solo con *Applica*.

Le modifiche valgono subito, anche a motore acceso. La configurazione sta in `~/.config/corewm/handy.toml`.

## Il motore e l'icona

Il motore gira anche a interfaccia chiusa. `corewm-handy toggle` lo accende e lo spegne: è comodo su una scorciatoia.

L'**icona nell'area di notifica** (`corewm-handy tray`, anche in KDE, waybar e le altre barre con StatusNotifierItem) cambia con lo stato: spento, acceso, in ascolto, azione non riuscita. Il clic apre Core:handy, il clic centrale accende o spegne il motore; il menu ha l'interruttore, i gesti attivi, le regolazioni rapide, le pagine dell'interfaccia e l'avvio con la sessione.

## Da riga di comando

| Comando | Cosa fa |
| --- | --- |
| `corewm-handy start`, `stop`, `toggle`, `status` | il motore |
| `corewm-handy setup` | ambiente Python e modello |
| `corewm-handy tray` | l'icona nell'area di notifica |
| `corewm-handy calibrate` | le soglie dalla taratura |
| `corewm-handy cameras` | le webcam trovate |
| `corewm-handy power [on\|off\|rule]` | la webcam integrata accesa o spenta dal firmware |
| `corewm-handy record [SECONDI]`, `replay FILE` | registra le mani viste (punti, non immagini) e le ripassa, per la diagnosi |

## Pacchetti

Core:handy è nel pacchetto `corewm`; l'ambiente Python e il modello si scaricano al primo avvio.
