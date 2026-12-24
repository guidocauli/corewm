# Core:view

Il visualizzatore di immagini e PDF, sul modello di Anteprima di macOS: guarda, cerca, annota, ritocca, firma e riordina le pagine. Si apre dalle app, con un doppio clic in [Core:File](file.md) (se è l'app di Default per il tipo) o da terminale:

```
corewm-view [FILE]
corewm-view --edit FILE
```

Si può anche trascinare un file sulla finestra. Senza file, Core:view propone gli ultimi aperti che ci sono ancora.

Se il file cambia sul disco (un altro programma lo riscrive), la vista si aggiorna da sola; in un PDF resta alla stessa pagina. I file di un telefono collegato con Core:Link si copiano prima sul computer, una volta sola.

## La finestra

In alto la barra: file, pagina, ingrandimento, rotazione, ricerca nei PDF, ispettore, presentazione. A sinistra le **miniature** (le immagini della cartella o le pagine del PDF) e l'indice dei PDF; a destra l'**ispettore**.

In una finestra stretta i comandi che non stanno nella barra passano nel menu **…**, e l'ispettore prende il posto delle miniature.

| Tasti | Cosa fanno |
| --- | --- |
| ++arrow-left++, ++arrow-right++ | immagine o pagina precedente, successiva |
| ++page-up++, ++page-down++, ++home++, ++end++ | scorrono il PDF |
| ++plus++, ++minus++, ++0++ (adatta), ++1++ (1:1) | ingrandimento; anche la rotella, sul puntatore |
| ++r++, ++shift+r++, ++h++ | ruota, ruota indietro, specchia (solo nella vista) |
| ++ctrl+f++, ++f3++ | cerca nel PDF, occorrenza successiva |
| ++ctrl+c++, ++ctrl+a++ | copia il testo scelto, scegli la pagina |
| ++ctrl+o++ | apri |
| ++del++ | sposta il file nel cestino |
| ++f5++, ++esc++ | presentazione a schermo intero, esci |
| ++ctrl+i++, ++ctrl+b++ | ispettore, barra laterale |
| ++ctrl+e++ | modifica |

## Immagini

Tutte quelle che legge Qt, GIF e WebP animate; HEIC, AVIF, JPEG XL e RAW si convertono se ci sono libheif, libavif, libjxl, darktable, ImageMagick o dcraw. L'immagine si adatta alla finestra o si ingrandisce sul puntatore; la scacchiera mostra la trasparenza.

L'**ispettore** mostra file, dimensioni ed EXIF (con exiftool se c'è, altrimenti letti da Core:view) e, per le foto con la posizione GPS, la mappa.

## PDF

- Le pagine stanno una sotto l'altra, a tutta larghezza o a pagina intera, disegnate alla misura che serve.
- **Ricerca** in tutto il documento, senza badare a maiuscole e accenti.
- **Selezione del testo** trascinando, e copia con ++ctrl+c++.
- **Indice** dei segnalibri e **collegamenti** interni ed esterni.
- L'ispettore mostra i metadati del documento.
- I PDF protetti si aprono chiedendo la password (mai sulla riga di comando).

## Presentazione

++f5++ mostra immagini o pagine a schermo intero; i comandi compaiono muovendo il puntatore. ++esc++ esce.

## Modificare le immagini

*Modifica* (++ctrl+e++) apre gli strumenti. ++ctrl+z++ e ++ctrl+shift+z++ annullano e ripetono, ++ctrl+s++ salva.

- **Ritaglio** con le maniglie e la griglia dei terzi (++enter++ applica), **rotazione** e **specchio**.
- **Regolazioni**: luminosità, contrasto, saturazione.
- **Segni**: frecce, linee, rettangoli, ellissi (con ++shift++ quadrato, cerchio, 45°), penna, evidenziatore, testo.
- **Oscura** e **pixella**, per le schermate da condividere.
- Lo strumento *Sposta* sceglie un segno, lo sposta o lo cancella (++del++).

Niente si scrive finché non salvi (sovrascrivere chiede conferma, anche esportando), esporti (PNG, JPEG, WebP, TIFF o BMP, con qualità e misura) o copi negli appunti.

**Schermate**: l'avviso che compare dopo una cattura ha *Annota*, che apre la schermata in Core:view già in modifica (`corewm-view --edit FILE`).

## Modificare i PDF

Le modifiche si fanno su una copia di lavoro e vanno nel file solo quando salvi. Uscendo con modifiche Core:view chiede se salvarle, anche quando la finestra si chiude.

- **Pagine**: ruotare, spostare, eliminare, estrarre in un altro file, inserire o unire da altri PDF. Nelle miniature ++ctrl++ + clic e ++shift++ + clic scelgono più pagine.
- **Annotazioni**: evidenzia, sottolinea e barra il testo scelto; note, testo, forme, penna; gomma per le annotazioni.
- **Firma**: disegnata una volta con il mouse o la tavoletta, poi riusata.
- **Moduli**: i campi si compilano sulla pagina (testo, caselle, pulsanti radio, scelte).
- **Password** AES-256, da mettere o togliere.

## Da riga di comando

`corewmctl view` è il motore di Core:view: legge immagini e PDF, li converte e li modifica per l'app.

## Pacchetti

`corewm-view`. Consigliati: poppler (PDF), qpdf (collegamenti e modifiche dei PDF), exiftool (EXIF) e gli strumenti di libheif (HEIC) e i moduli immagine di Qt (WebP, TIFF, SVG); per AVIF, JPEG XL e RAW servono libavif, libjxl, darktable, ImageMagick o dcraw.
