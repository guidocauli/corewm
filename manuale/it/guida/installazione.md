# Installazione

Tutte le vie, i requisiti e l'aggiornamento.

!!! note "In preparazione"
    Questa pagina è lo schema del capitolo: i punti elencati sono quelli che conterrà.

## Requisiti

- distribuzioni, glibc, Quickshell, schede video

## Dal repository: corewm-suite

Il modo più semplice: il repository firmato di Core:WM per Debian e Ubuntu (APT), Fedora e RHEL (DNF) e Arch (pacman), amd64 e arm64. Il pacchetto `corewm-suite` installa tutto alla stessa versione (ION, shell, Core:File, Core:Cal, Core:Zettel, Core:Project, Core:Edit, Core:view, Seraph, Morrigan e ptscry) e da lì in poi la suite si aggiorna con il resto del sistema, anche da *Impostazioni → Aggiornamenti*.

Aggiungere il repository e la sua chiave (APT, DNF o pacman, riconosciuto da solo):

```
curl -fsSL https://guidocauli.github.io/corewm/corewm-repo.sh | bash
```

oppure, in un colpo solo, anche installare la suite:

```
curl -fsSL https://guidocauli.github.io/corewm/corewm-repo.sh | bash -s -- --install
```

Con zsh è lo stesso, `| zsh` e `| zsh -s -- --install`. I privilegi li chiede lo script, con `sudo`. Per togliere il repository: `--remove`.

Per leggerlo prima di avviarlo:

```
curl -fsSLO https://guidocauli.github.io/corewm/corewm-repo.sh
less corewm-repo.sh
sh corewm-repo.sh
```

Lo script riconosce la distribuzione, mette la chiave del repository (quella scaricata vale solo con l'impronta `8AFCCEA31F7A420AA11AB89FE144AF3920548A09`), aggiunge il repository e, con `--install`, installa `corewm-suite`. Si può riavviare quando si vuole: aggiunge solo ciò che manca e corregge un indirizzo diverso. Senza `--install`, la suite si installa poi con `sudo apt install corewm-suite`, `sudo dnf install corewm-suite` o `sudo pacman -Syu corewm-suite`. I comandi per farlo a mano sono nella [pagina del repository](https://guidocauli.github.io/corewm/repo/).

Seraph diventa la schermata di accesso se greetd ha ancora la configurazione della distribuzione; un altro greeter o display manager già in uso resta com'è (vedi [Seraph](../app/seraph.md)). Quickshell va installato a parte dove la distribuzione non lo ha (Debian, Ubuntu, RHEL). Togliendo `corewm-suite` si toglie anche il repository; i componenti restano.

### Arch: le dipendenze facoltative

Pacman elenca i pacchetti facoltativi ma non li installa. `corewm-optional` (dalla 2026.12.21) li chiede tutti insieme:

```
sudo pacman -S corewm-optional
```

Sono quelli di tutte le funzioni di Core:WM e delle sue app (volumi di rete, stampanti, scanner, Bluetooth, backup, registrazione dello schermo e così via), dai repository ufficiali. Se manca un server audio, pacman chiede quale installare: *pipewire-pulse* è quello consigliato. I servizi installati non si attivano da soli: per esempio, per le stampanti serve `sudo systemctl enable --now cups.socket`, per il Bluetooth `sudo systemctl enable --now bluetooth`.

Su Debian, Ubuntu e Fedora non serve: `apt` e `dnf` installano da soli i pacchetti raccomandati.

### Dall'installatore ai pacchetti

Se Core:WM era installato con l'installatore dei sorgenti, i suoi file in `~/.local`, `/usr/local` e `/usr/share` vanno tolti prima: pacman si ferma con «esiste nel filesystem», e ciò che resta in `~/.local` coprirebbe i pacchetti. Da una console (++ctrl+alt+f3++), fuori dalla sessione Core:WM e senza riavviare a metà:

1. Nella cartella dei sorgenti: `./install.sh --uninstall`. Sì ai programmi e alla sessione, **no alla configurazione**. Se Seraph è in uso non viene tolto: va bene così.
2. L'installazione, con `corewm-repo.sh --install`.
3. Con Seraph: in `/etc/greetd/config.toml` il comando diventa `/usr/bin/corewm-seraph`.

## Pacchetti delle distribuzioni

- i pacchetti per componente e le loro dipendenze

## Pacchetto con i binari e installatore

- opzioni dell'installatore

## Dai sorgenti

- make install, install-comp, install-session

## Aggiornare e disinstallare
