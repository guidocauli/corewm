# Inti

Il centro di controllo dell'aspetto: temi, editor dei temi, sfondi e notifiche. Si apre dall'anello (*Sistema*), da *Impostazioni → Aspetto* o da terminale, anche direttamente su una pagina o su un tema:

```
corewm-inti [themes|editor|wallpapers|notifications] [TEMA]
```

++ctrl+k++ apre *Vai a…* su pagine, temi e comandi; le briciole in testa mostrano dove ci si trova.

## Temi

La galleria mostra ogni tema con un'anteprima: barra, finestre attiva e inattiva con la fessura e lo smusso del tema, una notifica critica. Per ciascuno: schema (chiaro o scuro) e origine (di serie o proprio).

- **Applica**: il pulsante o un doppio clic.
- **Modifica** apre l'editor.
- **Esporta** in TOML, **Importa** da un file, **Elimina** i temi propri (con conferma).

Di serie ci sono Next, Next chiaro, Ambra e Alto contrasto, e tre temi ispirati a Core:Hack: **Introvert** (blu neon su nero, senza smussi), **Ami** (la tavolozza del Workbench 1.3, senza animazioni) e **Tensor** (verdi a fosfori). I temi propri stanno in `~/.config/corewm/themes/`.

Cambiando tema la preferenza chiaro/scuro passa anche alle app GTK e Qt e al portale.

## Editor dei temi

- **Dati**: titolo, autore, descrizione.
- **Schema** chiaro o scuro.
- **Colori**: la tavolozza si può derivare dal colore primario e dal secondario, poi si ritocca ciascuno degli 11 colori con il selettore RGB/HSL.
- **Forme**: fessura fra le finestre, spessore delle linee, smusso, trasparenza.
- **Movimento**: durata delle animazioni (0 le spegne) e particelle.
- **Caratteri** dei titoli e monospazio.

L'anteprima è dal vivo e controlla i **contrasti** secondo WCAG: avvisa sotto 4,5:1 per il testo e sotto 3:1 per accento, testo secondario e colore critico.

Le modifiche restano in Inti finché non le salvi: shell e ION si ridisegnano solo con *Salva* (se il tema è quello attivo) o *Salva e applica*. Un tema di serie si salva come tema proprio; un titolo già usato si numera.

## Sfondi

Uno sfondo per tutti i monitor e, se serve, uno per ciascuno, con l'anteprima:

| Tipo | Cosa fa |
| --- | --- |
| Default | la griglia di Core:WM; per un monitor, la rimette anche se *Tutti i monitor* dice altro |
| Neon | trame di esagoni collegati, disegnate con i colori del tema (vedi sotto) |
| Colore del tema | solo il colore di fondo del tema attivo: cambia con il tema |
| Tinta unita | un colore a scelta |
| Sfumatura | lineare fra due colori: 0° dall'alto in basso, 90° da sinistra a destra |
| Immagine | scelta dalle anteprime di una cartella, con l'adattamento (`fill`, `fit`, `stretch`, `center`, `tile`) |
| Cartella a rotazione | le immagini PNG, JPEG, WebP e BMP di una cartella a intervalli, in ordine di nome o a caso, con una breve dissolvenza |

Fra un cambio e l'altro della rotazione non c'è nessun ridisegno.

### Neon

Quattro trame: **Celle**, **Rete**, **Nodi** e **Orizzonte**. Si regolano il lato degli esagoni e l'intensità della luce; *Altro disegno* cambia la disposizione. Ogni monitor ha la sua immagine, disegnata alla sua risoluzione (anche 4K e con la scala frazionaria), e quando cambia il tema cambia anche lo sfondo. L'immagine si calcola una volta e resta in `~/.cache/corewm/sfondi`.

In `corewm.toml`, e da terminale per ottenere un PNG:

```toml
[wallpapers]
all = "neon:cells|cell=46|seed=1|glow=100"   # network, cells, nodes, horizon
```

```sh
corewmctl wallpaper "neon:horizon" --size 3840x2160 --out sfondo.png
```

## Notifiche

- **Storico**: tutte le notifiche, con ricerca su titolo, testo e app, filtri per app e per notifiche critiche, svuotamento. Si conservano 30 giorni e 5000 voci (modificabili), e la registrazione si può spegnere. Lo storico sta in `~/.local/share/corewm/notifications.jsonl`, leggibile solo da te. Il pulsante *Storico* del pannello delle notifiche apre questa pagina.
- **Regole per app** (o per fonte, e `*` per tutte le altre):
    - *silenziata*: niente pannello, allarme né suono, ma resta nello storico;
    - *priorità*, che sostituisce l'urgenza scelta dall'app;
    - *suono*: nessuno, quello del tema dei suoni freedesktop o un file (al più uno ogni 2 s).

  Il pulsante *Silenzia APP* su una notifica scrive la regola e toglie le notifiche già presenti di quell'app; qui la vedi e la togli.
- **Non disturbare**: a orario, o a tempo (30 minuti, 1, 2, 4, 8 ore, o fino a un'ora). Con Non disturbare non suona nulla.

Le impostazioni stanno in `~/.config/corewm/notifications.toml`.

## Da riga di comando

| Comando | Cosa fa |
| --- | --- |
| `corewmctl theme-set NOME` | applica un tema |
| `corewmctl theme-raw NOME` | il tema com'è scritto |
| `corewmctl theme-put [NOME] [--apply] [--data JSON]` | scrive un tema proprio, con i valori controllati |
| `corewmctl theme-export NOME [FILE]`, `theme-import FILE [--replace]` | esporta e importa |
| `corewmctl notif-history`, `notif-rule`, `notif-rule-del`, `dnd` | storico, regole, Non disturbare |

## Pacchetti

Inti è nel pacchetto `corewm`.
