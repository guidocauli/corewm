# Riga di comando

corewmctl e i comandi delle app.

!!! note "In preparazione"
    Questa pagina è lo schema del capitolo: i punti elencati sono quelli che conterrà.

## corewmctl


## clipin

`clipin` (o `corewmctl clip`) copia lo standard input negli appunti e, con `--paste`, li riscrive sullo standard output. Funziona su Wayland, su X11, via SSH e sulla console pura, senza altri programmi.

```sh
ip a | clipin                     # copia
clipin --paste | grep inet        # incolla
clipin --list                     # tipi disponibili
clipin -s --secret=30 < token     # fuori dalla cronologia, cancellato dopo 30 secondi
```

- **Via SSH** il testo arriva negli appunti del computer da cui è aperta la connessione, se il terminale lo permette (OSC 52). Sul server basta copiare l'eseguibile `clipin`.
- **Su un TTY senza grafica** gli appunti di sistema non esistono: clipin ne tiene di propri, in memoria e leggibili solo dall'utente. Copiando su tty1 si incolla su tty2 con `clipin --paste`.
- Se il contenuto resta solo sulla macchina remota, un avviso lo segnala.

## corewm-index


## corewm-cal


## corewm-zk


## corewm-proj


## corewm-file, corewm-calendar, corewm-zettel, corewm-project
