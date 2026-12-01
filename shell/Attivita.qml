// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Task manager discreto per la barra: un tassello smussato per finestra.
// Clic: porta in primo piano. Clic centrale: chiude. Clic destro: opzioni
// dell'host, se la finestra è collegata a un host. Usa il protocollo
// wlr-foreign-toplevel-management (Sway e corewm-comp).
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets

Item {
    id: attivita
    required property var schermo
    clip: true

    // solo le finestre di questo schermo (se il compositore lo dice)
    readonly property var finestre: {
        const v = ToplevelManager.toplevels.values
        return v.filter(t => !t.screens || t.screens.length === 0 || t.screens.indexOf(attivita.schermo) >= 0)
    }
    readonly property int n: finestre.length
    // larghezza dei tasselli: si stringono fino a mostrare solo l'icona
    readonly property real larghezza: n === 0 ? 0
        : Math.max(36, Math.min(190, (width - (n - 1) * 6) / n))

    function host(t) {
        const m = (t.title || "").match(/(?:^|\s)[\w.-]+@([\w.-]+)/)
        if (!m) return null
        const nome = m[1]
        const h = Core.hosts.find(x => x.nome === nome || x.nome.split(".")[0] === nome)
        return h || { nome: nome }
    }

    function etichetta(t, h) {
        if (h) return h.nome.split(".")[0]
        const a = Core.app(t.appId)
        if (t.title && t.title.length <= 24) return t.title
        return a && a.name ? a.name : (t.appId || t.title || "?")
    }

    Row {
        anchors.verticalCenter: parent.verticalCenter
        spacing: 6
        Repeater {
            model: attivita.finestre
            Smussato {
                id: tassello
                required property var modelData
                readonly property var h: attivita.host(modelData)
                readonly property bool attiva: modelData.activated
                readonly property var app: Core.app(modelData.appId)
                width: attivita.larghezza
                height: 26
                smusso: 6
                riempimento: attiva ? Core.alfa(Core.c.accento, 0.12)
                           : area.containsMouse ? Core.alfa(Core.c.pannello, 0.9) : "transparent"
                linea: attiva ? Core.c.accento : Core.alfa(Core.c.lineaInattiva, area.containsMouse ? 1 : 0.7)
                opacity: modelData.minimized ? 0.5 : 1

                Row {
                    anchors { left: parent.left; leftMargin: 9; right: parent.right; rightMargin: 9; verticalCenter: parent.verticalCenter }
                    spacing: 7
                    IconImage {
                        id: icona
                        visible: source !== ""
                        implicitSize: 15
                        anchors.verticalCenter: parent.verticalCenter
                        source: tassello.app && tassello.app.icon ? Quickshell.iconPath(tassello.app.icon, true) : ""
                    }
                    Hex {
                        visible: tassello.h !== null && !!tassello.h.stato
                        width: 11; height: 10
                        anchors.verticalCenter: parent.verticalCenter
                        riempimento: Core.coloreHost(tassello.h)
                    }
                    Text {
                        visible: tassello.width > 70
                        width: tassello.width - 18 - (icona.visible ? 22 : 0) - (tassello.h && tassello.h.stato ? 18 : 0)
                        anchors.verticalCenter: parent.verticalCenter
                        text: attivita.etichetta(tassello.modelData, tassello.h)
                        elide: Text.ElideRight
                        color: tassello.attiva ? Core.c.accento : Core.c.testoTenue
                        font.family: Core.fontMono
                        font.pixelSize: 12
                    }
                }
                // linea inferiore piena sulla finestra attiva, come le etichette di Next
                Rectangle {
                    visible: tassello.attiva
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 6 }
                    height: 2
                    color: Core.c.accento
                }

                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: mouse => {
                        if (mouse.button === Qt.MiddleButton) tassello.modelData.close()
                        else if (mouse.button === Qt.RightButton) {
                            if (tassello.h) Core.apriOpzioniHost(tassello.h.nome)
                        } else tassello.modelData.activate()
                    }
                }
            }
        }
    }
}
