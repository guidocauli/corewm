// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Task manager discreto per la barra: un tassello smussato per finestra.
// Clic: se è la finestra attiva la riduce nella barra, se è ridotta la
// ripristina com'era, altrimenti la porta in primo piano. Clic centrale:
// chiude. Clic destro: menu (riduci/ripristina, opzioni dell'host, chiudi).
// Usa il protocollo wlr-foreign-toplevel-management di ION.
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

    // clic sul tassello: attiva -> ridotta, ridotta -> ripristinata, altrimenti in primo piano
    function alterna(t) {
        if (t.minimized) t.activate()
        else if (t.activated) t.minimized = true
        else t.activate()
    }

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
                        const t = tassello.modelData
                        if (mouse.button === Qt.MiddleButton) t.close()
                        else if (mouse.button === Qt.RightButton) menu.visible = !menu.visible
                        else attivita.alterna(t)
                    }
                }

                // menu contestuale, sopra il tassello
                PopupWindow {
                    id: menu
                    visible: false
                    anchor.item: tassello
                    anchor.edges: Edges.Top
                    anchor.gravity: Edges.Top
                    anchor.margins.top: -6
                    implicitWidth: 200
                    implicitHeight: voci.implicitHeight + 12
                    color: "transparent"

                    // si chiude quando il mouse ne esce (o se non ci entra entro 4 s)
                    property bool entrato: false
                    Timer { id: chiusura; interval: menu.entrato ? 600 : 4000; onTriggered: menu.visible = false }
                    HoverHandler {
                        onHoveredChanged: {
                            if (hovered) { menu.entrato = true; chiusura.stop() }
                            else chiusura.restart()
                        }
                    }
                    onVisibleChanged: if (visible) { entrato = false; chiusura.restart() }

                    Smussato {
                        anchors.fill: parent
                        riempimento: Core.c.fondo
                        linea: Core.c.accento
                        Column {
                            id: voci
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 }
                            spacing: 4
                            Repeater {
                                model: [
                                    { id: "riduci", testo: tassello.modelData.minimized ? Core.tr("ui.task_ripristina") : Core.tr("ui.task_riduci"), pericolo: false, mostra: true },
                                    { id: "host", testo: Core.tr("ui.task_host"), pericolo: false, mostra: tassello.h !== null },
                                    { id: "chiudi", testo: Core.tr("ui.task_chiudi"), pericolo: true, mostra: true }
                                ].filter(v => v.mostra)
                                Pulsante {
                                    required property var modelData
                                    width: voci.width
                                    implicitHeight: 28
                                    dimensione: 13
                                    testo: modelData.testo
                                    colore: modelData.pericolo ? Core.c.critico : Core.c.accento
                                    onPremuto: {
                                        menu.visible = false
                                        const t = tassello.modelData
                                        if (modelData.id === "riduci") t.minimized = !t.minimized
                                        else if (modelData.id === "host") Core.apriOpzioniHost(tassello.h.nome)
                                        else if (modelData.id === "chiudi") t.close()
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
