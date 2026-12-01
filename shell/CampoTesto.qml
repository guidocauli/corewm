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
        color: campo.errore ? Core.c.critico : Core.c.testoTenue
        font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
    }
    Smussato {
        width: campo.width; height: 34; smusso: 7
        riempimento: Core.c.superficie
        linea: campo.errore ? Core.c.critico : (input.activeFocus ? Core.c.accento : Core.c.lineaInattiva)
        TextInput {
            id: input
            anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
            verticalAlignment: TextInput.AlignVCenter
            color: Core.c.testo
            selectionColor: Core.alfa(Core.c.accento, 0.4)
            selectByMouse: true
            font.family: campo.mono ? Core.fontMono : Core.fontTitoli
            font.pixelSize: 13
            clip: true
            activeFocusOnTab: true
            onTextChanged: { campo.errore = false; campo.modificato() }
            Keys.onReturnPressed: campo.invio()
            Keys.onEnterPressed: campo.invio()
        }
    }
    Text {
        id: nota
        visible: text !== ""
        width: campo.width
        wrapMode: Text.WordWrap
        color: Core.c.testoTenue
        font.family: Core.fontMono; font.pixelSize: 11
    }
}
