# Finestre e spazi

Gestione delle finestre in ION.

!!! note "In preparazione"
    Questa pagina è lo schema del capitolo: i punti elencati sono quelli che conterrà.

## Tiling


## Ridimensionare e spostare

- Super+R e le altre scorciatoie

## Fluttuanti, massimizzate, a schermo intero


## Più monitor

## La sottobarra dei task

Con molte finestre aperte la barra può raggruppare i task per applicazione e mostrare quelle di un gruppo in una **sottobarra**. Si attiva in *Impostazioni → Generale → Sottobarra dei task*, dal menu della barra (clic destro sul vuoto) o con:

```bash
corewmctl config-set bar.subbar on
```

- **Passando sopra** un gruppo, le sue finestre compaiono in fila accanto alla barra, dalla più recente per uso. L'ordine non cambia finché la sottobarra è aperta.
- **Clic sul gruppo**: l'ultima finestra usata; se il gruppo ha già il fuoco, apre o chiude la sottobarra. **Rotella sul gruppo**: una finestra dopo l'altra. **Clic destro**: il menu del gruppo.
- **Su una finestra della sottobarra**: clic per portarla in primo piano, tasto centrale per chiuderla, clic destro per il suo menu; soffermandosi compare l'anteprima.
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
