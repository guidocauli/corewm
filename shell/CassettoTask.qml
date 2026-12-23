// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Contenuto di un cassetto dei task, sopra il suo tassello nella barra: le
// finestre come icone grandi con il titolo. Clic: come nella barra
// (attiva, riduce, ripristina); clic centrale: chiude. Trascinata fuori dal
// riquadro, la finestra torna nella barra. Si chiude come i menu: uscendo
// con il mouse, con un clic fuori o con una scelta.
import QtQuick
import Quickshell

PopupWindow {
    id: cass
    property Item sopra
    property string nome: ""
    property var finestre: []
    property var alAttiva: function (t) {}
    property var alFuori: function (t) {}

    visible: false
    anchor.item: sopra
    anchor.edges: Core.barraInAlto ? Edges.Bottom : Edges.Top
    anchor.gravity: Core.barraInAlto ? Edges.Bottom : Edges.Top
    anchor.margins.top: Core.barraInAlto ? 6 : -6
    color: "transparent"
    readonly property int cella: 96
    readonly property int colonne: Math.max(1, Math.min(6, finestre.length))
    implicitWidth: Math.max(260, colonne * cella + 16)
    implicitHeight: corpo.implicitHeight + 16

    property real chiusoAlle: 0
    function alterna() {
        if (!visible && Date.now() - chiusoAlle < 400) return
        visible = !visible
    }
    // trascinamento in corso: non si chiude uscendo con il mouse
    property var trascinata: null
    property bool fuori: false
    property bool entrato: false
    Timer { id: chiusura; interval: cass.entrato ? 600 : 4000; onTriggered: if (!cass.trascinata) cass.visible = false }
    HoverHandler {
        onHoveredChanged: {
            if (hovered) { cass.entrato = true; chiusura.stop() }
            else chiusura.restart()
        }
    }
    onVisibleChanged: {
        if (visible) { entrato = false; chiusura.restart() }
        else { chiusoAlle = Date.now(); trascinata = null }
    }
    // un cassetto svuotato resta aperto (si vede il suggerimento)

    Smussato {
        id: fondo
        anchors.fill: parent
        sfumato: true
        riempimento: Core.c.background
        linea: cass.fuori ? Core.c.maintenance : Core.c.accent
        Column {
            id: corpo
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 8 }
            spacing: 6
            Text {
                width: corpo.width
                leftPadding: 4
                text: cass.nome.toUpperCase() + "  ·  " + Core.nFinestre(cass.finestre.length)
                elide: Text.ElideRight
                color: Core.c.dim_text
                font.family: Core.car(11, "bar", "titles"); font.pixelSize: Core.px(11, "bar", "titles"); font.hintingPreference: Core.nitido(11, "bar", "titles"); font.letterSpacing: Core.passo(11, "bar", "titles", 2)
            }
            Text {
                // la riga c'è sempre: se comparisse solo durante il trascinamento il
                // riquadro crescerebbe verso l'alto, e il puntatore (fissato alla
                // posizione del momento della pressione) arriverebbe spostato
                width: corpo.width
                leftPadding: 4
                wrapMode: Text.WordWrap
                text: Core.tr(cass.finestre.length ? "ui.task_rilascia_fuori" : "ui.task_cassetto_vuoto")
                color: cass.fuori ? Core.c.maintenance : cass.trascinata !== null ? Core.c.text : Core.alfa(Core.c.dim_text, 0.7)
                font.family: Core.car(11, "bar", "text"); font.pixelSize: Core.px(11, "bar", "text"); font.hintingPreference: Core.nitido(11, "bar", "text"); font.letterSpacing: Core.passo(11, "bar", "text")
            }
            Flow {
                width: corpo.width
                spacing: 0
                Repeater {
                    model: cass.finestre
                    Item {
                        id: voce
                        required property var modelData
                        width: cass.cella; height: 82
                        opacity: cass.trascinata === modelData ? 0.35 : 1
                        readonly property bool sopra: zona.containsMouse
                        Rectangle {
                            anchors { fill: parent; margins: 2 }
                            color: voce.modelData.activated ? Core.alfa(Core.c.accent, 0.18)
                                 : voce.sopra ? Core.alfa(Core.c.panel, 0.95) : "transparent"
                            border.color: voce.modelData.activated ? Core.c.accent : voce.sopra ? Core.alfa(Core.c.accent, 0.6) : "transparent"
                        }
                        // pallino a sinistra: pieno se la finestra è aperta, vuoto se ridotta
                        Rectangle {
                            x: 8; y: 8
                            width: 8; height: 8; radius: 4
                            color: voce.modelData.minimized ? "transparent" : Core.c.accent
                            border.color: voce.modelData.minimized ? Core.c.dim_text : Core.c.accent
                            border.width: 1.5
                        }
                        Icona {
                            id: ic
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 8
                            lato: 32
                            source: Core.iconaPerId(voce.modelData.appId)
                            visible: source != ""
                            opacity: voce.modelData.minimized ? 0.6 : 1
                        }
                        Text {
                            visible: !ic.visible
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 10
                            text: String(voce.modelData.appId || voce.modelData.title || "?").charAt(0).toUpperCase()
                            color: Core.c.dim_text
                            font.family: Core.car(22, "bar", "titles"); font.pixelSize: Core.px(22, "bar", "titles"); font.hintingPreference: Core.nitido(22, "bar", "titles"); font.letterSpacing: Core.passo(22, "bar", "titles"); font.bold: true
                        }
                        Text {
                            x: 4; y: 46
                            width: parent.width - 8
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WrapAnywhere
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            text: voce.modelData.title || voce.modelData.appId || "?"
                            color: voce.modelData.activated ? Core.c.text : Core.c.dim_text
                            font.family: Core.car(10, "bar", "text"); font.pixelSize: Core.px(10, "bar", "text"); font.hintingPreference: Core.nitido(10, "bar", "text"); font.letterSpacing: Core.passo(10, "bar", "text")
                            font.italic: voce.modelData.minimized
                        }
                        MouseArea {
                            id: zona
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                            cursorShape: cass.trascinata ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                            preventStealing: true
                            property point inizio
                            property bool mosso: false
                            onPressed: m => { inizio = Qt.point(m.x, m.y); mosso = false }
                            onPositionChanged: m => {
                                if (!(pressed && (m.buttons & Qt.LeftButton))) return
                                if (!mosso && Math.hypot(m.x - inizio.x, m.y - inizio.y) > 8) { mosso = true; cass.trascinata = voce.modelData }
                                if (mosso) {
                                    // fuori dal riquadro: al rilascio torna nella barra
                                    const p = voce.mapToItem(fondo, m.x, m.y)
                                    cass.fuori = p.x < 0 || p.y < 0 || p.x > fondo.width || p.y > fondo.height
                                }
                            }
                            onReleased: m => {
                                if (!mosso) return
                                const t = cass.trascinata
                                const uscita = cass.fuori
                                cass.trascinata = null
                                cass.fuori = false
                                if (uscita && t) cass.alFuori(t)
                            }
                            onCanceled: { cass.trascinata = null; cass.fuori = false; mosso = false }
                            onClicked: m => {
                                if (mosso) { mosso = false; return }
                                if (m.button === Qt.MiddleButton) { voce.modelData.close(); return }
                                cass.alAttiva(voce.modelData)
                                cass.visible = false
                            }
                        }
                    }
                }
            }
        }
    }
}
