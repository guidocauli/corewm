# Seraph

Il greeter grafico di Core:WM per [greetd](https://sr.ht/~kennylevinsen/greetd/): la schermata di accesso, con lo stile di Next. Mostra l'ora, l'elenco degli utenti (o il campo per scrivere il nome), le richieste di PAM una dopo l'altra (password, codici OTP, avvisi) e le sessioni installate, Wayland e X11. Ha i pulsanti di sospensione, riavvio e spegnimento e ricorda l'ultima scelta di utente e sessione.

## Installazione

Seraph sta nel pacchetto `corewm-seraph`, compreso in `corewm-suite`; oppure:

```
make build comp && sudo make install-seraph
./install.sh --seraph
```

`./install.sh --seraph` installa anche greetd e scrive `/etc/greetd/config.toml`, con una copia di quello di prima. Il pacchetto `corewm-seraph` lo fa da solo se greetd ha ancora la configurazione della distribuzione (`agreety`), con una copia in `config.toml.before-seraph`, e abilita greetd se non c'è un altro display manager. Se usi già un altro greeter, scrivi tu in `/etc/greetd/config.toml`:

```toml
[terminal]
vt = 1

[default_session]
command = "/usr/bin/corewm-seraph"
user = "greeter"
```

Poi metti greetd al posto del login manager che usi:

```
sudo systemctl disable gdm        # o sddm, lightdm…
sudo systemctl enable greetd
```

!!! warning "Prima di riavviare"
    Prova Seraph da un'altra console (++ctrl+alt+f2++) con `sudo systemctl start greetd` prima di disabilitare il login manager di prima: se qualcosa non va, dalla console riattivi quello vecchio.

## Le sessioni

Seraph elenca le sessioni Wayland di `/usr/share/wayland-sessions` e quelle X11 di `/usr/share/xsessions` (avviate con `startx`). Vengono solo dalle cartelle di sistema. La prima volta propone `default_session`, poi l'ultima scelta.

## Configurazione (/etc/corewm/seraph.toml)

| Chiave | Default | Cosa fa |
| --- | --- | --- |
| `hide_users` | `false` | niente elenco degli utenti: il nome si scrive, e non si ricorda l'ultimo |
| `default_session` | `"corewm"` | la sessione proposta la prima volta: il nome del file in `wayland-sessions` senza `.desktop` |
| `power_buttons` | `true` | i pulsanti di sospensione, riavvio e spegnimento |
| `fail_delay` | `2` | secondi di attesa dopo un accesso non riuscito (da 1 a 30) |

## Sicurezza

- Seraph gira come utente del greeter, senza privilegi, e non tocca PAM: password e codici vanno a greetd, che autentica e avvia la sessione.
- ION parte in modo greeter: un solo client, nessuna scorciatoia (resta il cambio di console), niente IPC, XWayland né configurazione dell'utente; finisce con il greeter.
- Il campo della password non si copia. Dopo un accesso non riuscito si attende `fail_delay` prima di riprovare.
- Si ricordano soltanto utente e sessione, in `/var/cache/corewm-seraph`; con `hide_users` nemmeno l'utente.
