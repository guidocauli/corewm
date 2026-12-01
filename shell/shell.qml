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
    // una barra per schermo
    Variants {
        model: Quickshell.screens
        Barra {}
    }

    Linguette {}
    Cassetto {}
    Anello {}
    Panoramica {}
    Impostazioni {}   // prima di Opzioni: le opzioni si aprono sopra
    Opzioni {}
    Sessione {}

    // agente polkit della shell; senza il modulo di Quickshell se ne avvia uno esterno
    Loader {
        id: polkit
        source: "Polkit.qml"
        onStatusChanged: if (status === Loader.Error) Core.agentePolkitEsterno()
    }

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
