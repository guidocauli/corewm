# Core:WM

Core:WM è un desktop tiling per Linux pensato per tecnici e sistemisti: un compositore Wayland (ION), una shell con l'estetica di Next di Core:Hack e un gruppo di app che funzionano anche da sole: Core:File, Core:Cal, Core:Zettel, Core:Project, Core:Edit e Core:view.

## Installazione rapida

Aggiungere il repository e la sua chiave (APT, DNF o pacman, riconosciuto da solo):

```
curl -fsSL https://guidocauli.github.io/corewm/corewm-repo.sh | bash
```

oppure, in un colpo solo, anche installare la suite:

```
curl -fsSL https://guidocauli.github.io/corewm/corewm-repo.sh | bash -s -- --install
```

Con zsh è lo stesso, `| zsh` e `| zsh -s -- --install`. I privilegi li chiede lo script, con `sudo`. Per togliere il repository: `--remove`.

Debian e Ubuntu, Fedora e RHEL, Arch e derivate, amd64 e arm64. Dettagli, installazione a mano e altre vie: [Installazione](guida/installazione.md).

## Come leggere il manuale

| Se vuoi… | Leggi |
| --- | --- |
| cominciare da zero, un passo alla volta | il [Tutorial](tutorial/index.md): otto lezioni brevi, dall'installazione a un desktop tuo |
| capire come funziona una parte | la [Guida](guida/concetti.md): un capitolo per ogni parte del desktop |
| usare un'app | le pagine delle App: [Core:File](app/file.md), [Core:Cal](app/cal.md), [Core:Zettel](app/zettel.md), [Core:Project](app/project.md), [Core:Edit](app/edit.md), [Core:view](app/view.md), [Core:handy](app/handy.md), [Monarch](app/monarch.md), [Inti](app/inti.md), [Seraph](app/seraph.md) |
| trovare un tasto, un'opzione, un comando | il [Riferimento](riferimento/tasti.md) |

## Versioni

Il manuale segue l'ultima versione pubblicata. Ogni pagina indica, quando serve, da quale versione esiste una funzione.
