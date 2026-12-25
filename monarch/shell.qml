//@ pragma NativeTextRendering
// Monarch — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Risorse, processi, servizi, sensori, inventario degli host e scenari di
// Core:WM in un'app a sé (una finestra normale), con il motore in
// corewmctl monarch.
//   corewm-monarch [--host HOST] [system|processes|services|sensors|logs|inventory|scenarios]
//   corewm-monarch space [CARTELLA]     analisi dello spazio occupato
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    // un aggiornamento dei pacchetti sostituisce questi file uno alla volta:
    // niente ricarica a metà (errori, e il lavoro aperto andrebbe perso); la
    // versione nuova vale dalla prossima apertura
    settings.watchFiles: false
    FloatingWindow {
        id: finestra
        onDevicePixelRatioChanged: Core.griglia.finestra = devicePixelRatio
        title: "Monarch"
        color: Core.c.background
        implicitWidth: 1240
        implicitHeight: 800
        visible: true
        onVisibleChanged: if (!visible) Qt.quit()
        Finestra {
            id: contenuto
            anchors.fill: parent
            sezione: Quickshell.env("MONARCH_SEZIONE") || "system"
            Component.onCompleted: {
                const h = Quickshell.env("MONARCH_HOST")
                if (h) { if (sezione === "logs") vai("logs", null, { host: [h] }); else Core.scegliHost(h) }
                const p = Quickshell.env("MONARCH_SPAZIO"); if (p !== null && p !== undefined && sezione === "space") vai("system", { spazio: p }) }
        }
    }
    IpcHandler {
        target: "monarch"
        // corewm-monarch con Monarch già aperto: la sezione chiesta
        function open(section: string): void { if (section) contenuto.vai(section, null) }
        // la stessa sezione, ma di un host (via ssh); i log: solo i suoi
        function host(name: string, section: string): void {
            if (section === "logs") { contenuto.vai("logs", null, { host: [name] }); return }
            Core.scegliHost(name)
            contenuto.vai(section || "system", null)
        }
        // l'analisi dello spazio di una cartella (vuoto: da scegliere)
        function space(path: string): void { contenuto.vai("system", { spazio: path }) }
    }
}
