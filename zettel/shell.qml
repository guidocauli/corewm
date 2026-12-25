//@ pragma NativeTextRendering
// Core:Zettel — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Le note Zettelkasten di Core:WM: una cartella di note Markdown
// compatibile con zettelnote e Obsidian, con editor, anteprima, grafo dei
// collegamenti, backlink, menzioni non collegate e rinomina sicura.
// Un'app a sé, con il motore in corewm-zk.
//   corewm-zettel [--dir CARTELLA] [--new TITOLO] [NOTA | FILE.md]
// Una sola finestra: se Core:Zettel è già avviato, corewm-zettel gli chiede
// di aprire la nota (qs ipc call zettel open NOTA).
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
        target: "zettel"
        // apre una nota (ID, nome, titolo o alias; vuoto: solo la finestra)
        function open(nota: string): void { finestra.visible = true; if (nota) Core.seguiLink(nota) }
        // nuova nota con il titolo
        function create(titolo: string): void { finestra.visible = true; vista.nuova(titolo) }
    }
    FloatingWindow {
        id: finestra
        onDevicePixelRatioChanged: Core.griglia.finestra = devicePixelRatio
        title: "Core:Zettel"
        color: Core.c.background
        implicitWidth: 1320
        implicitHeight: 820
        visible: true
        // chiudendo: prima si salva
        onVisibleChanged: if (!visible) Core.salvaOra(() => Qt.quit())
        Finestra {
            id: vista
            anchors.fill: parent
            iniziale: Quickshell.env("COREWM_ZK_OPEN") || ""
            // corewm-zettel --new TITOLO
            // ("+" davanti: il titolo può essere vuoto)
            Component.onCompleted: { const t = Quickshell.env("COREWM_ZK_NEW"); if (t) Qt.callLater(() => nuova(t.slice(1))) }
        }
    }
}
