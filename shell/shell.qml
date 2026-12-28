//@ pragma NativeTextRendering
// Core:WM — shell (sopra ION, il compositore di Core:WM)
// Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
//
// Avvio: qs -c corewm   (la cartella va in ~/.config/quickshell/corewm)
// Comandi da ION:   qs -c corewm ipc call <bersaglio> <funzione> [argomento]
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    // un aggiornamento dei pacchetti sostituisce questi file uno alla volta:
    // non si ricarica a ogni file (a metà darebbe errore) ma una volta sola,
    // quando shell.qml è cambiato e da qualche secondo non si muove più niente
    settings.watchFiles: false
    FileView {
        path: Quickshell.shellPath("shell.qml")
        preload: false; watchChanges: true; printErrors: false
        onFileChanged: { ricarica.prove = 0; ricarica.restart() }
    }
    Timer { id: ricarica; property int prove: 0; interval: 4000; onTriggered: Quickshell.reload(false) }
    Connections {
        target: Quickshell
        // ancora a metà: resta la shell di prima e si riprova, qualche volta
        function onReloadFailed() { Quickshell.inhibitReloadPopup(); if (++ricarica.prove < 5) ricarica.restart() }
        function onReloadCompleted() { Quickshell.inhibitReloadPopup() }
    }
    // uno sfondo per schermo ([sfondi] in corewm.toml)
    Variants {
        model: Quickshell.screens
        Sfondo {}
    }

    // pannelli a comparsa (menu delle finestre, anello, elenco delle app,
    // ricerca, sessione…): una sola finestra per schermo
    Variants {
        model: Quickshell.screens
        Sovrapposizione {}
    }
    // anello, elenco delle app, ricerca…: uno solo, sul monitor del puntatore
    Pannelli {}

    // una barra per schermo
    Variants {
        model: Quickshell.screens
        Barra {}
    }

    // l'interfaccia sul monitor principale: quando cambia, le finestre si
    // ricreano sul nuovo schermo invece di spostare le superfici da vive
    Variants {
        model: Core.schermoUI ? [Core.schermoUI] : []
        Scope {
            id: ui
            required property var modelData
            Linguette { screen: ui.modelData }
            Cassetto { screen: ui.modelData }
            Impostazioni { screen: ui.modelData }   // prima di Opzioni: le opzioni si aprono sopra
            Opzioni { screen: ui.modelData }
            Multi { screen: ui.modelData }
            OsdAudio { screen: ui.modelData }
            OsdSistema { screen: ui.modelData }
            OsdSchermi { screen: ui.modelData }
        }
    }
    // cattura dello schermo: una foto ferma per monitor
    Variants {
        model: Core.catturaAperta ? Quickshell.screens : []
        Cattura {
            required property var modelData
            schermo: modelData
        }
    }

    // agente polkit della shell; senza il modulo di Quickshell se ne avvia uno esterno
    // blocco integrato (serve il modulo PAM di Quickshell)
    Loader {
        source: "Blocco.qml"
        onStatusChanged: Core.bloccoIntegrato = status === Loader.Ready
    }
    Contagocce {}
    // tastiera a schermo (accessibilità)
    Loader { active: Core.tastieraSchermo; source: "TastieraSchermo.qml" }
    // tasti multimediali per i lettori (serve il modulo Mpris di Quickshell)
    Loader { source: "Media.qml" }
    Loader {
        id: polkit
        source: "Polkit.qml"
        onStatusChanged: if (status === Loader.Error) Core.agentePolkitEsterno()
    }

    // codici e consensi degli abbinamenti Bluetooth
    Bluetooth {}

    // Comandi per ION, scorciatoie e script:  qs -c corewm ipc call <bersaglio> <funzione> [argomento]
    // accessibilità: Mod+Alt+S (lettore), Mod+Alt+K (tastiera a schermo)
    IpcHandler {
        target: "a11y"
        function reader(): void { Core.alternaLettore() }
        function keyboard(): void { Core.alternaTastieraSchermo() }
    }
    IpcHandler {
        target: "ssh"
        // dal terminale di corewmctl ssh: la connessione non è riuscita
        function failed(host: string, message: string): void { Core.erroreSsh = { host: host, message: message } }
    }
    IpcHandler {
        target: "config"
        // corewmctl config-set da fuori (Inti): la shell rilegge corewm.toml
        function reload(): void { Core.ricaricaConfig() }
    }
    IpcHandler {
        target: "theme"
        // corewmctl (Inti, theme-set…) ha cambiato il tema o l'elenco dei temi
        function reload(): void { Core.ricaricaTema() }
    }
    IpcHandler {
        target: "ring"
        function toggle(): void { Core.alternaAnello() }
        function open(): void { Core.apriAnello() }
        function close(): void { Core.chiudiAnello() }
        // apre l'anello con il testo già nella ricerca ("> comando" per la shell)
        function search(text: string): void { Core.cercaNellAnello(text) }
    }
    IpcHandler {
        target: "search"
        function toggle(): void { Core.alternaRicerca() }
        function open(): void { if (!Core.ricercaAperta) Core.alternaRicerca() }
        function close(): void { Core.ricercaAperta = false }
        // apre la ricerca con il testo già scritto ("> comando" per i comandi)
        function query(text: string): void { Core.testoRicerca = text; if (!Core.ricercaAperta) Core.alternaRicerca() }
    }
    IpcHandler {
        target: "apps"
        // corewmctl apps-refresh avvisa la shell; refresh lo lancia da qui
        function reload(): void { Core.ricaricaApp() }
        function refresh(): void { Core.aggiornaApp(false) }
    }
    IpcHandler {
        target: "launcher"
        function toggle(): void { Core.alternaLanciatore() }
        function open(): void { Core.chiudiAnello(); Core.lanciatoreAperto = true }
        function close(): void { Core.lanciatoreAperto = false }
    }
    IpcHandler {
        target: "workspaces"
        // dir: q w e a s d (vicini nel nido d'ape)
        function go(dir: string): void { Core.vai(dir) }
        function move(dir: string): void { Core.sposta(dir) }
    }
    IpcHandler {
        target: "tasks"
        // Mod+Ctrl+1…9: l'N-esimo task della barra (del monitor con il fuoco)
        function activate(n: int): void { Core.attivaTaskN(n) }
    }
    IpcHandler {
        target: "session"
        // menu di fine sessione (Super+Shift+Esc)
        function open(): void { Core.sessioneAperta = true }
        function close(): void { Core.sessioneAperta = false }
    }
    IpcHandler {
        target: "overview"
        // il nido degli spazi è di ION
        function toggle(): void { Core.esegui(["nest"]) }
    }
    IpcHandler {
        target: "tab"
        // name: terminal notifications clipboard hosts notes audio
        function toggle(name: string): void { Core.alternaLinguetta(name) }
        // clic su una finestra (da ION): si chiude la linguetta non fissata
        function close(): void { if (!Core.linguettaFissa) Core.linguetta = "" }
    }
    IpcHandler {
        target: "lock"
        function lock(): void { Core.blocca() }
    }
    IpcHandler {
        target: "notifications"
        // una notifica nel pannello da uno script: level come syslog (err, warning…)
        function add(source: string, title: string, text: string, level: string): void {
            Core.aggiungiEsterna({ source: source || "ipc", type: "script", title: title, text: text,
                                   urgency: ["emerg", "alert", "crit"].indexOf(level) >= 0 ? "critical" : "normal", level: level })
        }
        function dnd(on: bool): void { Core.dndForzato = on }
        // corewmctl ha cambiato regole, storico o Non disturbare a tempo (Inti)
        function reload(): void { Core.ricaricaNotifiche() }
    }
    IpcHandler {
        target: "multi"
        // targets: "group:cluster-pve", "pve-*, web-test", "all" (vuoto: da scegliere)
        function open(targets: string): void { Core.apriMulti(targets, "") }
        function run(targets: string, command: string): void { Core.apriMulti(targets, command) }
    }
    IpcHandler {
        target: "settings"
        // section: general appearance apps hosts (vuoto = l'ultima aperta)
        function open(section: string): void { Core.apriImpostazioni(section) }
        function close(): void { Core.impostazioniAperte = false }
    }
    IpcHandler {
        target: "instance"
        // da core-open: l'app predefinita è già aperta su un'altra console
        function ask(json: string): void { Core.chiediIstanza(json) }
    }
    IpcHandler {
        target: "window"
        // da ION: clic destro sulla barra del titolo (x, y nel monitor)
        function menu(id: int, output: string, x: int, y: int): void {
            Core.menuFinestra = { id: id, output: output, x: x, y: y }
        }
    }
    IpcHandler {
        target: "options"
        function window(): void { Core.opzioniFinestraAttiva() }
    }
    IpcHandler {
        target: "audio"
        // tasti del volume (da ION): con l'indicatore a schermo
        function raise(): void { Core.tastoAudio("raise") }
        function lower(): void { Core.tastoAudio("lower") }
        function mute(): void { Core.tastoAudio("mute") }
        function micMute(): void { Core.tastoAudio("mic-mute") }
        function mixer(): void { Core.alternaLinguetta("audio") }
    }
    IpcHandler {
        target: "brightness"
        // tasti Fn della luminosità (da ION)
        function raise(): void { Core.tastoLuce("raise") }
        function lower(): void { Core.tastoLuce("lower") }
        function kbdRaise(): void { Core.tastoLuce("kbdRaise") }
        function kbdLower(): void { Core.tastoLuce("kbdLower") }
        function kbdToggle(): void { Core.tastoLuce("kbdToggle") }
    }
    IpcHandler {
        target: "radio"
        function airplane(): void { Core.tastoRadio("airplane") }
        function bluetooth(): void { Core.tastoRadio("bluetooth") }
    }
    IpcHandler {
        target: "display"
        // tasto Fn dello schermo: estesa, duplicata, solo esterno, solo interno
        function cycle(): void { Core.tastoSchermi() }
    }
    IpcHandler {
        target: "shot"
        // Stamp: menu (area, finestra, schermo); Maiusc+Stamp, Alt+Stamp
        function menu(): void { Core.tastoCattura("menu") }
        function screen(): void { Core.tastoCattura("screen") }
        function window(): void { Core.tastoCattura("window") }
        // Ctrl+Stamp: registrazione (scelta, o stop di quella in corso)
        function record(): void { Core.tastoCattura("record") }
    }
    IpcHandler {
        target: "data"
        function refresh(): void { Core.aggiorna() }
        // dopo aver modificato a mano tema, lingua o corewm.toml
        function reload(): void { Core.ricarica() }
    }
}
