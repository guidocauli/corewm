// Core:view — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// La firma da mettere nei PDF: si sceglie fra quelle salvate o se ne
// disegna una nuova (con il mouse o la tavoletta) sul riquadro. Le firme
// restano in ~/.config/corewm/view-ui.json come tratti in frazioni del
// riquadro: scegli(fatto(firma)) con firma = { tratti: [[[x, y]…]…], r: l/a }.
import QtQuick

Item {
    id: d
    property bool aperto: false
    property var fatto: null
    property var tratti: []
    signal chiuso()
    visible: aperto
    z: 85
    readonly property var firme: Core.ui.signatures || []

    function scegli(poi) { fatto = poi; tratti = []; aperto = true; Core.risincronizza() }
    function chiudi() { aperto = false; chiuso() }
    function usa(f) { aperto = false; if (fatto) fatto(f); chiuso() }
    function salvaNuova() {
        if (!tratti.length) return
        // normalizzate sul riquadro occupato davvero
        let a = 1e9, b = 1e9, c = -1e9, e = -1e9
        for (const t of tratti) for (const q of t) { a = Math.min(a, q[0]); b = Math.min(b, q[1]); c = Math.max(c, q[0]); e = Math.max(e, q[1]) }
        const w = Math.max(1, c - a), h = Math.max(1, e - b)
        const f = { tratti: tratti.map(t => t.map(q => [+((q[0] - a) / w).toFixed(4), +((q[1] - b) / h).toFixed(4)])), r: w / h }
        Core.salvaUi("signatures", firme.concat([f]).slice(-6))
        usa(f)
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.7) }
    MouseArea { anchors.fill: parent; onClicked: d.chiudi() }
    Smussato {
        anchors.centerIn: parent
        width: Math.min(560, d.width - 32); height: col.implicitHeight + 40
        riempimento: Core.c.panel; linea: Core.c.accent
        onHeightChanged: Core.risincronizza()
        MouseArea { anchors.fill: parent }
        Column {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 20 }
            spacing: 12
            Text { text: Core.tr("ui.vw_firma"); color: Core.c.accent; font.family: Core.car(16, "titles"); font.pixelSize: Core.px(16, "titles"); font.hintingPreference: Core.nitido(16, "titles"); font.letterSpacing: Core.passo(16, "titles", "", 1); font.weight: Font.Bold }
            // le firme salvate
            Flow {
                width: parent.width; spacing: 8
                visible: d.firme.length > 0
                Repeater {
                    model: d.firme
                    Rectangle {
                        id: fs
                        required property var modelData
                        required property int index
                        width: 150; height: 60; color: "white"; border.color: sopraF.hovered ? Core.c.accent : Core.c.inactive_line
                        Repeater {
                            model: fs.modelData.tratti
                            Segno {
                                required property var modelData
                                readonly property real sw: Math.min((fs.width - 16) / Math.max(0.01, fs.modelData.r), fs.height - 16)
                                s: ({ t: "penna", c: "#102040", w: 1.5, p: modelData.map(q => [8 + q[0] * sw * fs.modelData.r, 8 + q[1] * sw]) })
                            }
                        }
                        HoverHandler { id: sopraF }
                        TapHandler { onTapped: d.usa(fs.modelData) }
                        Text {
                            anchors { right: parent.right; top: parent.top; margins: 2 }
                            text: "×"; color: Core.c.critical; font.pixelSize: Core.px(15, "titles")
                            visible: sopraF.hovered
                            TapHandler { onTapped: Core.salvaUi("signatures", d.firme.filter((x, i) => i !== fs.index)) }
                        }
                    }
                }
            }
            Text { text: Core.tr("ui.vw_firma_nuova"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles") }
            Rectangle {
                id: pad
                width: parent.width; height: 160
                color: "white"
                Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 20; bottomMargin: 36 } height: 1; color: "#c8ccd0" }
                Repeater {
                    model: d.tratti
                    Segno { required property var modelData; s: ({ t: "penna", c: "#102040", w: 2.5, p: modelData }) }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.CrossCursor
                    onPressed: m => d.tratti = d.tratti.concat([[[m.x, m.y]]])
                    onPositionChanged: m => {
                        if (!pressed || !d.tratti.length) return
                        const t = d.tratti.slice()
                        t[t.length - 1] = t[t.length - 1].concat([[m.x, m.y]])
                        d.tratti = t
                    }
                }
            }
            Row {
                anchors.right: parent.right
                spacing: 8
                Pulsante { testo: Core.tr("ui.vw_cancella"); dimensione: 13; onPremuto: d.tratti = [] }
                Pulsante { testo: Core.tr("ui.vw_annulla"); dimensione: 13; onPremuto: d.chiudi() }
                Pulsante { testo: Core.tr("ui.vw_usa_firma"); dimensione: 13; accento: d.tratti.length > 0; onPremuto: d.salvaNuova() }
            }
        }
    }
}
