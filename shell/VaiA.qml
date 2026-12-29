// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// «Vai a…», comune alle app di Core:WM (Ctrl+K): una casella che cerca fra
// le destinazioni dell'app (viste, elementi, azioni) per parole, in
// qualunque ordine. ↑ ↓ scelgono, Invio va, Esc chiude.
//   apri(voci)  voci: [{ tipo, testo, azione: function () {}, extra }]
//   (extra: altro testo in cui cercare, non mostrato)
// Si mette sopra tutta la finestra, come SceltaFile.
import QtQuick

Item {
    id: va
    anchors.fill: parent
    visible: false
    z: 200
    property var tutte: []
    property var vista: []
    property int scelta: 0
    property int largoTipo: 140
    signal chiuso()

    function apri(voci) {
        tutte = (voci || []).map(v => Object.assign({ cerca: (String(v.tipo || "") + " " + String(v.testo || "") + " " + String(v.extra || "")).toLowerCase() }, v))
        casella.text = ""
        filtra()
        visible = true
        Qt.callLater(() => casella.forceActiveFocus())
    }
    function chiudi() { if (!visible) return; visible = false; chiuso() }
    function filtra() {
        const parole = casella.text.toLowerCase().split(/\s+/).filter(p => p)
        vista = parole.length === 0 ? tutte : tutte.filter(v => parole.every(p => v.cerca.indexOf(p) >= 0))
        // prima quelle che hanno le parole nel nome
        if (parole.length > 0) {
            const nel = v => { const t = String(v.testo || "").toLowerCase(); return parole.every(p => t.indexOf(p) >= 0) }
            vista = vista.filter(nel).concat(vista.filter(v => !nel(v)))
        }
        scelta = 0
        elenco.positionViewAtBeginning()
    }
    function vai(i) {
        if (i < 0 || i >= vista.length) return
        const a = vista[i].azione
        chiudi()
        if (a) a()
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.75) }
    MouseArea { anchors.fill: parent; onClicked: va.chiudi() }

    Smussato {
        width: Math.min(720, va.width - 40)
        height: Math.min(460, va.height - 60)
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.max(20, va.height * 0.12)
        riempimento: Core.c.background
        linea: Core.c.accent
        MouseArea { anchors.fill: parent }
        Column {
            x: 14; y: 14
            width: parent.width - 28
            height: parent.height - 28
            spacing: 8
            Smussato {
                width: parent.width; height: Core.alto(36); smusso: 7
                riempimento: Core.c.surface
                linea: Core.c.accent
                TextInput {
                    id: casella
                    anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                    verticalAlignment: TextInput.AlignVCenter
                    color: Core.c.text
                    font.family: Core.car(14, "text"); font.pixelSize: Core.px(14, "text"); font.hintingPreference: Core.nitido(14, "text"); font.letterSpacing: Core.passo(14, "text")
                    clip: true
                    onTextChanged: va.filtra()
                    Keys.onUpPressed: { if (va.vista.length) { va.scelta = (va.scelta - 1 + va.vista.length) % va.vista.length; elenco.positionViewAtIndex(va.scelta, ListView.Contain) } }
                    Keys.onDownPressed: { if (va.vista.length) { va.scelta = (va.scelta + 1) % va.vista.length; elenco.positionViewAtIndex(va.scelta, ListView.Contain) } }
                    Keys.onReturnPressed: va.vai(va.scelta)
                    Keys.onEnterPressed: va.vai(va.scelta)
                    Keys.onEscapePressed: va.chiudi()
                    Keys.onPressed: e => { if (e.key === Qt.Key_K && (e.modifiers & Qt.ControlModifier)) e.accepted = true }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !casella.text
                        text: Core.tr("ui.vai_a_ph")
                        color: Core.c.dim_text
                        font: casella.font
                    }
                }
            }
            ListView {
                BarraScorrimento {}
                id: elenco
                width: parent.width
                height: parent.height - 36 - 8 - 22 - 8
                clip: true
                model: va.vista
                boundsBehavior: Flickable.StopAtBounds
                delegate: Rectangle {
                    id: voce
                    required property var modelData
                    required property int index
                    width: elenco.width
                    height: Core.alto(28)
                    color: index === va.scelta ? Core.alfa(Core.c.accent, 0.18) : (ma.containsMouse ? Core.alfa(Core.c.accent, 0.08) : "transparent")
                    Text {
                        id: tipo
                        x: 8; width: va.largoTipo
                        anchors.verticalCenter: parent.verticalCenter
                        text: voce.modelData.tipo || ""
                        elide: Text.ElideRight
                        color: Core.c.dim_text
                        font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                    }
                    Text {
                        anchors { left: tipo.right; leftMargin: 8; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                        text: voce.modelData.testo || ""
                        elide: Text.ElideRight
                        color: voce.index === va.scelta ? Core.c.accent : Core.c.text
                        font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
                    }
                    MouseArea {
                        id: ma
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: va.vai(voce.index)
                    }
                }
                Text {
                    anchors.centerIn: parent
                    visible: va.vista.length === 0
                    text: Core.tr("ui.vai_a_niente")
                    color: Core.c.dim_text
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                }
            }
            Text {
                text: Core.tr("ui.vai_a_aiuto")
                color: Core.c.dim_text
                font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
            }
        }
    }
}
