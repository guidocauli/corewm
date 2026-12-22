// Core:view — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Un campo di un modulo PDF sopra la pagina: testo (Invio o uscendo dal
// campo si scrive), casella, pulsante radio, scelta (elenco sotto).
import QtQuick

Item {
    id: k
    property var c
    property var pagina
    property var vista
    x: c.rect[0] * pagina.width; y: c.rect[1] * pagina.height
    width: Math.max(14, (c.rect[2] - c.rect[0]) * pagina.width); height: Math.max(14, (c.rect[3] - c.rect[1]) * pagina.height)
    readonly property bool acceso: c.value !== "" && c.value !== "Off"
    function scrivi(v) { if (!c.readonly && v !== c.value) vista.finestra.compilaCampo(c.name, v) }

    Rectangle {
        anchors.fill: parent
        color: k.c.readonly ? Qt.rgba(0.5, 0.5, 0.5, 0.15) : Qt.rgba(0.1, 0.94, 1, 0.12)
        border.color: campo.activeFocus || sopra.hovered ? Core.c.accent : Qt.rgba(0.1, 0.6, 0.8, 0.6)
        border.width: 1
    }
    HoverHandler { id: sopra; cursorShape: k.c.type === "text" ? Qt.IBeamCursor : Qt.PointingHandCursor }
    TextInput {
        id: campo
        visible: k.c.type === "text"
        anchors { fill: parent; leftMargin: 3; rightMargin: 3 }
        verticalAlignment: TextInput.AlignVCenter
        text: k.c.value
        readOnly: k.c.readonly
        // fuori dal campo il testo lo disegna già la pagina
        color: activeFocus ? "#102040" : "transparent"
        font.pixelSize: Math.max(9, Math.min(k.height * 0.7, 18))
        clip: true; selectByMouse: true
        // il testo in modifica resta sopra la pagina finché non si scrive
        Rectangle { anchors.fill: parent; anchors.margins: -3; z: -1; color: "white"; visible: campo.activeFocus }
        Keys.onReturnPressed: { k.scrivi(text); k.vista.forceActiveFocus() }
        Keys.onEscapePressed: { text = k.c.value; k.vista.forceActiveFocus() }
        onActiveFocusChanged: if (!activeFocus) k.scrivi(text)
    }
    // casella e radio
    Text {
        visible: k.c.type === "check" || k.c.type === "radio"
        anchors.centerIn: parent
        text: k.acceso ? (k.c.type === "radio" ? "●" : "✓") : ""
        color: "#102040"; font.pixelSize: Math.max(9, k.height * 0.8)
    }
    TapHandler {
        enabled: !k.c.readonly && (k.c.type === "check" || k.c.type === "radio" || k.c.type === "choice")
        onTapped: {
            if (k.c.type === "check") k.scrivi(k.acceso ? "Off" : k.c.on)
            else if (k.c.type === "radio") { if (!k.acceso) k.scrivi(k.c.on) }
            else elenco.visible = !elenco.visible
        }
    }
    // scelta
    Text {
        visible: k.c.type === "choice"
        anchors { fill: parent; leftMargin: 3 }
        verticalAlignment: Text.AlignVCenter
        text: "  ▾"
        horizontalAlignment: Text.AlignRight
        color: "#102040"; font.pixelSize: Math.max(9, Math.min(k.height * 0.7, 16))
        elide: Text.ElideRight
    }
    Rectangle {
        id: elenco
        visible: false
        z: 10
        y: k.height
        width: Math.max(k.width, 140); height: colE.height + 8
        color: Core.c.panel; border.color: Core.c.accent
        Column {
            id: colE
            x: 4; y: 4
            Repeater {
                model: k.c.choices || []
                Text {
                    required property var modelData
                    width: elenco.width - 8; height: 24; verticalAlignment: Text.AlignVCenter
                    text: modelData; color: modelData === k.c.value ? Core.c.accent : Core.c.text
                    font.family: Core.fontTitoli; font.pixelSize: 13
                    TapHandler { onTapped: { elenco.visible = false; k.scrivi(modelData) } }
                }
            }
        }
    }
}
