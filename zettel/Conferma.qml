// Core:Zettel — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Domanda modale: titolo, testo e bottoni [{ testo, accento, pericolo, azione }].
// Esc o un clic fuori annulla; Invio sceglie il bottone in accento.
import QtQuick

Item {
    id: d
    property bool aperto: false
    property string titolo: ""
    property string testo: ""
    property var bottoni: []
    signal chiuso()
    visible: aperto
    z: 80

    function chiedi(t, tx, b) {
        titolo = t; testo = tx; bottoni = b
        aperto = true
        pannello.forceActiveFocus()
        Core.risincronizza()
    }
    function chiudi() { aperto = false; chiuso() }
    function scegli(b) { chiudi(); if (b && b.azione) b.azione() }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.7) }
    MouseArea { anchors.fill: parent; onClicked: d.chiudi() }
    Smussato {
        id: pannello
        anchors.centerIn: parent
        width: Math.min(d.width - 16, Math.max(420, fila.implicitWidth + 40)); height: colonna.implicitHeight + 40
        riempimento: Core.c.panel; linea: Core.c.accent
        onHeightChanged: Core.risincronizza()
        focus: true
        Keys.onEscapePressed: d.chiudi()
        Keys.onReturnPressed: d.scegli(d.bottoni.find(b => b.accento))
        Keys.onEnterPressed: d.scegli(d.bottoni.find(b => b.accento))
        MouseArea { anchors.fill: parent }
        Column {
            id: colonna
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 20 }
            spacing: 14
            Text {
                text: d.titolo; color: Core.c.accent
                font.family: Core.car(16, "titles"); font.pixelSize: Core.px(16, "titles"); font.hintingPreference: Core.nitido(16, "titles"); font.letterSpacing: Core.passo(16, "titles", "", 1); font.weight: Font.Bold
            }
            Text {
                width: parent.width
                visible: text !== ""
                text: d.testo; color: Core.c.text; wrapMode: Text.Wrap
                font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
            }
            // finestra stretta: i bottoni uno sotto l'altro
            Grid {
                id: fila
                columns: d.width < 500 ? 1 : 9
                horizontalItemAlignment: Grid.AlignRight
                anchors.right: parent.right
                spacing: 8
                Repeater {
                    model: d.bottoni
                    Pulsante {
                        required property var modelData
                        testo: modelData.testo; dimensione: 13
                        accento: !!modelData.accento || !!modelData.pericolo
                        colore: modelData.pericolo ? Core.c.critical : Core.c.accent
                        onPremuto: d.scegli(modelData)
                    }
                }
            }
        }
    }
}
