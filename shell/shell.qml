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
    // uno sfondo per schermo ([sfondi] in corewm.toml)
    Variants {
        model: Quickshell.screens
        Sfondo {}
    }

    // menu contestuale delle finestre (clic destro sulla barra del titolo)
    Variants {
        model: Quickshell.screens
        MenuFinestra {}
    }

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
            Anello { screen: ui.modelData }
            Panoramica { screen: ui.modelData }
            Impostazioni { screen: ui.modelData }   // prima di Opzioni: le opzioni si aprono sopra
            Opzioni { screen: ui.modelData }
            Multi { screen: ui.modelData }
            Sessione { screen: ui.modelData }
            ErroreSsh { screen: ui.modelData }
            Istanza { screen: ui.modelData }
        }
    }

    // agente polkit della shell; senza il modulo di Quickshell se ne avvia uno esterno
    // blocco integrato (serve il modulo PAM di Quickshell)
    Loader {
        source: "Blocco.qml"
        onStatusChanged: Core.bloccoIntegrato = status === Loader.Ready
    }
    Contagocce {}
    Lanciatore {}
    Loader {
        id: polkit
        source: "Polkit.qml"
        onStatusChanged: if (status === Loader.Error) Core.agentePolkitEsterno()
    }

    // Comandi per ION, scorciatoie e script:  qs -c corewm ipc call <bersaglio> <funzione> [argomento]
    IpcHandler {
        target: "ssh"
        // dal terminale di corewmctl ssh: la connessione non è riuscita
        function failed(host: string, message: string): void { Core.erroreSsh = { host: host, messaggio: message } }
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
        // name: terminal notifications clipboard hosts notes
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
            Core.aggiungiEsterna({ fonte: source || "ipc", tipo: "script", titolo: title, testo: text,
                                   urgenza: ["emerg", "alert", "crit"].indexOf(level) >= 0 ? "critica" : "normale", livello: level })
        }
        function dnd(on: bool): void { Core.dndForzato = on }
    }
    IpcHandler {
        target: "multi"
        // targets: "gruppo:cluster-pve", "pve-*, web-test", "tutti" (vuoto: da scegliere)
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
            Core.menuFinestra = { id: id, uscita: output, x: x, y: y }
        }
    }
    IpcHandler {
        target: "options"
        function window(): void { Core.opzioniFinestraAttiva() }
    }
    IpcHandler {
        target: "data"
        function refresh(): void { Core.aggiorna() }
        // dopo aver modificato a mano tema, lingua o corewm.toml
        function reload(): void { Core.ricarica() }
    }

    // nomi italiani delle versioni precedenti, ancora accettati
    IpcHandler {
        target: "anello"
        function alterna(): void { Core.alternaAnello() }
        function apri(): void { Core.apriAnello() }
        function chiudi(): void { Core.chiudiAnello() }
    }

    IpcHandler {
        target: "spazi"
        // dir: q w e a s d
        function vai(dir: string): void { Core.vai(dir) }
        function sposta(dir: string): void { Core.sposta(dir) }
    }

    IpcHandler {
        target: "sessione"
        // menu di fine sessione (Super+Shift+Esc)
        function apri(): void { Core.sessioneAperta = true }
        function chiudi(): void { Core.sessioneAperta = false }
    }

    IpcHandler {
        target: "panoramica"
        function alterna(): void { Core.panoramicaAperta = !Core.panoramicaAperta }
    }

    IpcHandler {
        target: "linguetta"
        // nome: terminale notifiche appunti host note
        function alterna(nome: string): void { Core.alternaLinguetta(nome) }
    }

    IpcHandler {
        target: "impostazioni"
        // sezione: generale aspetto app host (vuoto = l'ultima aperta)
        function apri(sezione: string): void { Core.apriImpostazioni(sezione) }
        function chiudi(): void { Core.impostazioniAperte = false }
    }

    IpcHandler {
        target: "opzioni"
        function finestra(): void { Core.opzioniFinestraAttiva() }
    }

    IpcHandler {
        target: "dati"
        function aggiorna(): void { Core.aggiorna() }
        // dopo aver modificato a mano tema, lingua o corewm.toml
        function ricarica(): void { Core.ricarica() }
    }
}
