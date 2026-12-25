//@ pragma NativeTextRendering
// Core:Cal — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il calendario di Core:WM: eventi, attività e promemoria, archivio locale
// (un .ics per elemento) sincronizzato con CalDAV, Google, Microsoft 365 e
// abbonamenti .ics. Un'app a sé, con il motore in corewm-cal.
//   corewm-calendar [--date AAAA-MM-GG]
// Una sola finestra: se Core:Cal è già avviato, corewm-calendar gli chiede
// di mostrare la data (qs ipc call cal open DATA).
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    // un aggiornamento dei pacchetti sostituisce questi file uno alla volta:
    // niente ricarica a metà (errori, e il lavoro aperto andrebbe perso); la
    // versione nuova vale dalla prossima apertura
    settings.watchFiles: false
    id: radice
    IpcHandler {
        target: "cal"
        // mostra la data (AAAA-MM-GG; vuoto: oggi)
        // (i dati si rileggono: chi la chiama può aver appena importato un file)
        function open(giorno: string): void { finestra.visible = true; vista.vai(giorno); Core.ricarica() }
        // nuovo evento o attività
        function add(tipo: string): void { finestra.visible = true; vista.nuovo(tipo === "todo" ? "todo" : "event") }
    }
    FloatingWindow {
        id: finestra
        onDevicePixelRatioChanged: Core.griglia.finestra = devicePixelRatio
        title: "Core:Cal"
        color: Core.c.background
        implicitWidth: 1240
        implicitHeight: 780
        visible: true
        onVisibleChanged: if (!visible) Qt.quit()
        Finestra {
            id: vista
            anchors.fill: parent
            iniziale: Quickshell.env("COREWM_CAL_DATE") || ""
            nuovoIniziale: Quickshell.env("COREWM_CAL_NEW") || ""
        }
    }
}
