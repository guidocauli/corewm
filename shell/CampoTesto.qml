// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Campo di testo con etichetta, aiuto e stato di errore.
import QtQuick

Column {
    id: campo
    property alias etichetta: titolo.text
    property alias aiuto: nota.text
    property alias testo: input.text
    property alias input: input
    property bool errore: false
    property bool mono: true
    signal invio()
    signal modificato()
    spacing: 5

    Text {
        id: titolo
        visible: text !== ""
        color: campo.errore ? Core.c.critical : Core.c.dim_text
        font.family: Core.fontTitoli; font.pixelSize: Core.px(12, "titles"); font.letterSpacing: 2
    }
    Smussato {
        width: campo.width; height: Core.alto(34); smusso: 7
        riempimento: Core.c.surface
        linea: campo.errore ? Core.c.critical : (input.activeFocus ? Core.c.accent : Core.c.inactive_line)
        TextInput {
            id: input
            Accessible.role: Accessible.EditableText
            Accessible.name: campo.etichetta || campo.aiuto
            Accessible.passwordEdit: echoMode === TextInput.Password
            anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
            verticalAlignment: TextInput.AlignVCenter
            color: Core.c.text
            selectionColor: Core.alfa(Core.c.accent, 0.4)
            selectByMouse: true
            font.family: campo.mono ? Core.fontMono : Core.fontTitoli
            font.pixelSize: Core.px(13, campo.mono ? "text" : "titles")
            clip: true
            activeFocusOnTab: true
            onTextChanged: { campo.errore = false; campo.modificato() }
            Keys.onReturnPressed: campo.invio()
            Keys.onEnterPressed: campo.invio()
            Keys.onPressed: e => { if (e.key === Qt.Key_K && (e.modifiers & Qt.ControlModifier)) { Core.apriVaiA(); e.accepted = true } }
        }
    }
    Text {
        id: nota
        visible: text !== ""
        width: campo.width
        wrapMode: Text.WordWrap
        color: Core.c.dim_text
        font.family: Core.fontMono; font.pixelSize: Core.px(11, "text")
    }
}
