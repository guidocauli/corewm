# Core:Edit

L'editor di testo di Core:WM, pensato per i file di configurazione e gli script: schede, colori della sintassi, cerca e sostituisci, file sugli host via ssh e salvataggio come amministratore. Si apre dalle app, da [Core:File](file.md) o da terminale:

```
corewm-edit [FILE…]
corewm-edit --host HOST PERCORSO
```

## La finestra

In alto le schede, al centro il testo con i numeri di riga, in basso la barra di stato: riga e colonna, linguaggio, rientro, fine riga e codifica.

| Tasti | Cosa fanno |
| --- | --- |
| ++ctrl+n++, ++ctrl+o++ | file nuovo, apri |
| ++ctrl+shift+o++ | apri da un host |
| ++ctrl+s++, ++ctrl+shift+s++, ++ctrl+alt+s++ | salva, salva come, salva tutto |
| ++ctrl+w++ | chiude la scheda |
| ++ctrl+tab++, ++ctrl+page-down++ / ++ctrl+shift+tab++, ++ctrl+page-up++ | scheda successiva / precedente |
| ++ctrl+f++, ++ctrl+h++ | cerca, sostituisci |
| ++f3++, ++shift+f3++ | occorrenza successiva, precedente |
| ++ctrl+g++ (o ++ctrl+l++) | vai alla riga |
| ++ctrl+plus++, ++ctrl+minus++, ++ctrl+0++ (e ++ctrl++ + rotella) | corpo del testo |
| ++ctrl+q++ | esce |

## Scrivere

- **Rientro**: con tab o con spazi, riconosciuto dal file. ++tab++ e ++shift+tab++ rientrano e fanno uscire le righe scelte; ++enter++ tiene il rientro della riga.
- ++ctrl+slash++ commenta e scommenta le righe con il commento del linguaggio.
- ++ctrl+d++ duplica la riga, ++ctrl+shift+k++ la cancella, ++alt+arrow-up++ e ++alt+arrow-down++ la spostano.
- **Cerca e sostituisci**: maiuscole, parola intera ed espressioni regolari, con `$1` e i gruppi nel testo che sostituisce.

## Colori della sintassi

Shell, Python, Go, C e C++, Rust, JavaScript e QML, JSON, YAML, TOML, INI e unità systemd, file di configurazione (`sshd_config`, `fstab`, `hosts`, `sudoers`…), nginx, XML e HTML, Markdown, SQL, Dockerfile, Makefile, diff, log, Lua, Perl e PHP. Il linguaggio si riconosce dal nome, dal percorso o dalla riga `#!`.

I colori si calcolano solo per le righe visibili; oltre i 2 MB il file si mostra senza colori. Il cursore non lampeggia: a editor fermo non c'è nessun ridisegno.

## File sugli host

*Apri da host* (++ctrl+shift+o++), `corewm-edit --host HOST PERCORSO` o un indirizzo `sftp://` aprono un file su un host dell'inventario. Si legge e si salva via ssh, con gli host e le chiavi di Core:WM: niente da montare.

## Salvare senza sorprese

- Salvando, Core:Edit controlla che il file non sia cambiato da quando l'hai aperto. Se è cambiato puoi ricaricarlo o sovrascriverlo.
- La copia completa va prima in un file temporaneo e poi sul file, che resta lo stesso: proprietario, permessi, ACL e contesto SELinux non cambiano.
- Un file locale cambiato da un altro programma si ricarica da solo se non hai modifiche; altrimenti te lo dice.
- Fine riga CRLF e codifica Latin-1 restano come le hai trovate.
- **Come amministratore**: un file che non puoi leggere o scrivere si apre e si salva con `pkexec`, che chiede l'autorizzazione.

## Da riga di comando

`corewmctl edit read|write|stat` è il motore di Core:Edit: legge, scrive e controlla un file, locale o su un host, con le stesse regole.

## Pacchetti

`corewm-edit`.
