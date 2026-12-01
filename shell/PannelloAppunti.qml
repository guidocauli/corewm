// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Cronologia degli appunti (cliphist). Le voci che sembrano password sono
// mascherate e, una volta copiate, vengono cancellate dopo 20 secondi.
import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: pannello
    property var voci: []

    // Euristica: una sola parola, 8-64 caratteri, almeno tre classi tra
    // minuscole, maiuscole, cifre e simboli.
    function sembraSegreto(t) {
        if (!t || t.length < 8 || t.length > 64 || /\s/.test(t)) return false
        let classi = 0
        if (/[a-z]/.test(t)) classi++
        if (/[A-Z]/.test(t)) classi++
        if (/[0-9]/.test(t)) classi++
        if (/[^A-Za-z0-9]/.test(t)) classi++
        return classi >= 3
    }

    Process {
        id: lista
        command: ["cliphist", "list"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const out = []
                for (const riga of text.split("\n")) {
                    const tab = riga.indexOf("\t")
                    if (tab <= 0) continue
                    const id = riga.slice(0, tab), anteprima = riga.slice(tab + 1)
                    if (!/^\d+$/.test(id)) continue
                    out.push({ id: id, testo: anteprima, segreto: pannello.sembraSegreto(anteprima) })
                    if (out.length >= 50) break
                }
                pannello.voci = out
            }
        }
    }

    Timer {
        id: cancella
        interval: 20000
        onTriggered: Quickshell.execDetached(["wl-copy", "--clear"])
    }

    function copia(v) {
        Quickshell.execDetached(["sh", "-c", 'cliphist decode "$1" | wl-copy', "sh", v.id])
        if (v.segreto) cancella.restart()
    }

    ListView {
        id: elenco
        anchors.fill: parent
        spacing: 4
        clip: true
        model: pannello.voci
        delegate: Rectangle {
            id: voce
            required property var modelData
            width: elenco.width; height: 34
            color: area.containsMouse ? Core.alfa(Core.c.accento, 0.12) : "transparent"
            Text {
                anchors { left: parent.left; right: parent.right; leftMargin: 10; rightMargin: 10; verticalCenter: parent.verticalCenter }
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: voce.modelData.segreto ? "••••••••••••" : voce.modelData.testo
                color: voce.modelData.segreto ? Core.c.manutenzione : Core.c.testo
                font.family: Core.fontMono; font.pixelSize: 13
            }
            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: pannello.copia(voce.modelData)
            }
        }
    }
    Text {
        visible: elenco.count === 0
        anchors.centerIn: parent
        text: Core.tr("ui.appunti_vuoto")
        color: Core.c.testoTenue
        font.family: Core.fontMono; font.pixelSize: 12
    }
}
