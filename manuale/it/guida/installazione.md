# Installazione

Tutte le vie, i requisiti e l'aggiornamento.

!!! note "In preparazione"
    Questa pagina è lo schema del capitolo: i punti elencati sono quelli che conterrà.

## Requisiti

- distribuzioni, glibc, Quickshell, schede video

## Dal repository: corewm-suite

Il modo più semplice: il repository firmato di Core:WM per Debian e Ubuntu (APT), Fedora e RHEL (DNF) e Arch (pacman), amd64 e arm64. Il pacchetto `corewm-suite` installa tutto alla stessa versione (ION, shell, Core:File, Core:Cal, Core:Zettel, Core:Project, Core:Edit, Core:view, Seraph, Morrigan e ptscry) e da lì in poi la suite si aggiorna con il resto del sistema, anche da *Impostazioni → Aggiornamenti*.

```
curl -fsSLO https://guidocauli.github.io/corewm/corewm-repo.sh
sudo sh corewm-repo.sh --install
```

Lo script riconosce la distribuzione, mette la chiave del repository (quella scaricata vale solo con l'impronta `8AFCCEA31F7A420AA11AB89FE144AF3920548A09`), aggiunge il repository e installa `corewm-suite`. I comandi per farlo a mano sono nella [pagina del repository](https://guidocauli.github.io/corewm/repo/).

Seraph diventa la schermata di accesso se greetd ha ancora la configurazione della distribuzione; un altro greeter o display manager già in uso resta com'è (vedi [Seraph](../app/seraph.md)). Quickshell va installato a parte dove la distribuzione non lo ha (Debian, Ubuntu, RHEL). Togliendo `corewm-suite` si toglie anche il repository; i componenti restano.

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
