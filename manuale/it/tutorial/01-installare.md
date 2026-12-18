# 1. Installare

**Obiettivo:** avere Core:WM installato e la sessione «Core:WM» nel greeter.

**Prima di cominciare:** una distribuzione supportata (Ubuntu 24.04, Debian 13, Fedora 40, Arch o successive) e un utente con sudo.

!!! note "In preparazione"
    I passi sono definiti; testi e schermate arrivano con la stesura.

## Passi

1. Scegliere la via: pacchetti della distribuzione, pacchetto con i binari o installatore dai sorgenti (tabella con pro e contro).
2. Installare Quickshell dove la distribuzione non lo ha.
3. Installare i pacchetti `corewm-common`, `corewm` e `corewm-file` (schede per apt, dnf, pacman).
4. In alternativa: scaricare il pacchetto con i binari e avviare l'installatore.
5. Facoltativo: Seraph come greeter.

## Verifica

- [ ] Nel greeter compare la sessione «Core:WM».
- [ ] `corewmctl --version` risponde.

## Dopo

[2. Il primo avvio](02-primo-avvio.md)
