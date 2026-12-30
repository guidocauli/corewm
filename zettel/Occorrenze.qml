// Core:Zettel — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// L'anteprima di cerca e sostituisci: ogni occorrenza con il numero di riga,
// la riga com'è e, sostituendo, come diventerebbe. Un clic ci va; la casella
// la esclude da «Sostituisci tutte». I testi nuovi sono quelli della ricerca
// (Ricerca.qml): si scrive ciò che si vede qui.
import QtQuick

Rectangle {
    id: oc
    property var ricerca: null
    readonly property var voci: ricerca && ricerca.valida ? ricerca.trovate : []
    readonly property bool conNuovo: !!ricerca && ricerca.sostituzione
    color: Core.c.background
    clip: true
    Rectangle { z: 2; anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: Core.c.inactive_line }

    function colore(c, t) { return '<font color="' + c + '">' + Core.esc(t) + "</font>" }
    // la riga con l'occorrenza in evidenza: { prima, dopo }. Se comincia
    // lontano si accorcia ciò che la precede.
    function righe(v) {
        const t = v.text || "", da = v.at || 0, a = Math.min(t.length, da + (v.len || 0))
        const testa = (da > 40 ? "…" + t.slice(da - 36, da) : t.slice(0, da)).replace(/^\s+/, "")
        const coda = t.slice(a, a + 160), intera = ricerca.ed.campo.getText(v.s, Math.min(v.e, v.s + 300))
        return {
            prima: Core.esc(Core.inRiga(testa)) + colore(Core.c.maintenance, intera === "" ? "∅" : Core.inRiga(intera, 120)) + Core.esc(Core.inRiga(coda)),
            dopo: v.r === undefined ? "" : Core.esc(Core.inRiga(testa)) + (v.r === "" ? colore(Core.c.dim_text, "∅") : colore(Core.c.accent, Core.inRiga(v.r, 120))) + Core.esc(Core.inRiga(coda))
        }
    }

    ListView {
        id: lista
        BarraScorrimento {}
        anchors { fill: parent; topMargin: 1 }
        model: oc.voci.length
        boundsBehavior: Flickable.StopAtBounds
        reuseItems: true
        readonly property int qui: oc.ricerca ? oc.ricerca.qui : -1
        onQuiChanged: if (qui >= 0 && qui < count) positionViewAtIndex(qui, ListView.Contain)
        delegate: Rectangle {
            id: voce
            required property int index
            readonly property var v: oc.voci[index] || null
            readonly property var r: v ? oc.righe(v) : ({ prima: "", dopo: "" })
            readonly property bool esclusa: !!oc.ricerca.escluse[index]
            width: lista.width
            height: Core.alto(oc.conNuovo ? 42 : 24)
            color: index === lista.qui ? Core.alfa(Core.c.accent, 0.14) : zona.containsMouse ? Core.alfa(Core.c.accent, 0.07) : "transparent"
            Accessible.role: Accessible.ListItem
            Accessible.name: v ? (v.line || "") + " " + (v.text || "") : ""
            MouseArea { id: zona; anchors.fill: parent; hoverEnabled: true; onClicked: oc.ricerca.vai(voce.index) }
            Testo {
                id: casella
                visible: oc.conNuovo
                x: 10; height: parent.height; verticalAlignment: Text.AlignVCenter
                width: visible ? Core.alto(24) : 0
                corpo: 15; zona: "text"
                text: voce.esclusa ? "☐" : "☑"
                color: voce.esclusa ? Core.c.dim_text : Core.c.accent
                Accessible.role: Accessible.CheckBox
                Accessible.name: Core.tr("ui.zk_occ_includi")
                Accessible.checked: !voce.esclusa
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: oc.ricerca.escludi(voce.index, !voce.esclusa) }
            }
            Testo {
                id: num
                anchors { left: casella.right; leftMargin: 4; verticalCenter: parent.verticalCenter }
                width: Math.max(Core.alto(34), implicitWidth); horizontalAlignment: Text.AlignRight
                corpo: 12; zona: "text"
                text: voce.v ? voce.v.line || "" : ""
                color: Core.c.dim_text
            }
            Column {
                anchors { left: num.right; leftMargin: 12; right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                spacing: 2
                opacity: voce.esclusa ? 0.45 : 1
                Testo { width: parent.width; corpo: 12; zona: "text"; textFormat: Text.StyledText; elide: Text.ElideRight; text: voce.r.prima }
                Testo { width: parent.width; corpo: 12; zona: "text"; textFormat: Text.StyledText; elide: Text.ElideRight; visible: oc.conNuovo; text: voce.r.dopo }
            }
        }
    }
    Testo {
        anchors.centerIn: parent
        width: parent.width - 30; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
        visible: oc.voci.length === 0
        color: oc.ricerca && oc.ricerca.errore ? Core.c.critical : Core.c.dim_text
        text: !oc.ricerca || oc.ricerca.testo === "" ? Core.tr("ui.zk_occ_vuoto") : oc.ricerca.errore ? oc.ricerca.errore : oc.ricerca.valida ? Core.tr("ui.ed_nessuna_occorrenza") : ""
    }
}
