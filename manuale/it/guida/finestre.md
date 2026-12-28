# Finestre e spazi

Gestione delle finestre in ION.

!!! note "In preparazione"
    Questa pagina è lo schema del capitolo: i punti elencati sono quelli che conterrà.

## Tiling


## Ridimensionare e spostare

- Super+R e le altre scorciatoie

## Fluttuanti, massimizzate, a schermo intero


## Finestre di dialogo

Conferme, richieste di salvataggio e scelta dei file non occupano una tessera. Si aprono agganciate alla finestra che le ha richieste, in alto al centro sotto la barra del titolo, e la seguono quando si sposta, si ridimensiona, passa a un altro spazio o si riduce nella barra. Nella barra dei task non compaiono come finestre a sé.

- Con un dialogo modale aperto, un clic sulla finestra sotto riporta al dialogo.
- Trascinando il dialogo dalla barra del titolo lo si sgancia; il pulsante ◇ lo riaggancia.
- In *Impostazioni → Generale → Finestre di dialogo* si sceglie tra *Agganciate alla finestra* e *Libere* (al centro dello schermo).

L'aggancio richiede che l'app dichiari a quale finestra appartiene il dialogo: GTK, Qt, Firefox e LibreOffice lo fanno. In caso contrario il dialogo si apre al centro.

## Più monitor

L'anello, l'elenco delle app, la ricerca e il menu di sessione si aprono sul monitor in cui si trova il mouse; linguette e Impostazioni restano sul principale.

## La sottobarra dei task

Con molte finestre aperte la barra può raggruppare i task per applicazione e mostrare quelle di un gruppo in una **sottobarra**. Si attiva in *Impostazioni → Generale → Sottobarra dei task*, dal menu della barra (clic destro sul vuoto) o con:

```bash
corewmctl config-set bar.subbar on
```

- **Passando sopra** un gruppo, le sue finestre compaiono in fila accanto alla barra, dalla più recente per uso. L'ordine non cambia finché la sottobarra è aperta.
- **Clic sul gruppo**: l'ultima finestra usata; se il gruppo ha già il fuoco, apre o chiude la sottobarra. **Rotella sul gruppo**: una finestra dopo l'altra. **Clic destro**: il menu del gruppo.
- **Ogni finestra** ha una scheda con icona, titolo, miniatura, spazio di lavoro, stato, CPU e memoria. Le risorse mancano quando più finestre appartengono allo stesso processo; con `previews = "off"` la miniatura non c'è e la scheda è più bassa.
- **Su una scheda**: clic per portare la finestra in primo piano, tasto centrale per chiuderla, clic destro per il suo menu (riduci, massimizza, sposta, termina, chiudi).
- Dei **terminali** si vedono utente e host in alto e il comando in esecuzione, o la cartella, sotto. Dei comandi non si mostrano le opzioni, che possono contenere password.

| Bordo del gruppo | Significato |
|---|---|
| rosso | una finestra chiede attenzione |
| ambra | una finestra è su un host di produzione dell'inventario, o il titolo contiene una parola di avviso |

| `[bar]` | Valori |
|---|---|
| `subbar` | `on` o `off` (Default) |
| `subbar_delay` | attesa prima dell'apertura in ms, da 0 a 2000 (Default 80) |
| `alert_words` | parole di avviso nei titoli, per esempio `["prod", "error"]` (Default nessuna) |

## I volumi nella barra

Il componente **Volumi** mostra quante unità rimovibili e di rete sono connesse. Il clic apre l'elenco: rimovibili, rete, dischi, con lo spazio occupato.

- **Clic su un volume**: lo connette, se serve, e lo apre in Core:File. Se la password non è salvata, la chiede Core:File.
- **Pulsante a destra**: *Connetti*, *Smonta* o *Espelli*. Se il volume è in uso, compare il programma che lo occupa.
- **Connetti a un volume di rete**: la finestra di Core:File per aggiungerne uno.

I dischi di sistema si vedono ma non si smontano da qui. Il componente si toglie o si sposta nelle impostazioni della barra, come gli altri della barra.
