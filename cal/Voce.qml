// Core:Cal — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Un elemento in una riga: pieno del colore del calendario se dura tutto il
// giorno (o più giorni), altrimenti punto colorato, ora e titolo. Le
// attività hanno la casella; un clic apre l'elemento.
import QtQuick

Item {
    id: voce
    required property var elemento
    required property var finestra
    readonly property bool pieno: Core.intero(elemento) && elemento.type !== "todo"
    readonly property color colore: Core.coloreDi(elemento)
    readonly property bool fatta: Core.fatta(elemento)
    // riquadri stretti: solo il titolo, senza l'ora
    property bool mostraOra: true
    property int corpo: 11
    height: corpo + 7

    Rectangle {
        anchors.fill: parent
        color: voce.pieno ? voce.colore : (area.containsMouse ? Core.alfa(voce.colore, 0.18) : "transparent")
        opacity: voce.fatta ? 0.5 : 1
    }
    Row {
        anchors { fill: parent; leftMargin: 4; rightMargin: 4 }
        spacing: 5
        Rectangle {
            visible: !voce.pieno && voce.elemento.type !== "todo"
            anchors.verticalCenter: parent.verticalCenter
            width: 7; height: 7; radius: 4
            color: voce.colore
        }
        Text {
            visible: voce.elemento.type === "todo"
            anchors.verticalCenter: parent.verticalCenter
            text: voce.fatta ? "☑" : "☐"
            color: voce.colore
            font.pixelSize: Core.px(12, "titles")
        }
        Text {
            readonly property string ora: voce.pieno || !voce.mostraOra ? "" : Core.orario(voce.elemento)
            width: parent.width - x
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            text: (ora ? ora.split("–")[0] + " " : "") + voce.elemento.summary
            color: voce.pieno ? Core.testoSu(voce.colore) : Core.c.text
            font.family: Core.car(voce.corpo, "titles"); font.pixelSize: Core.px(voce.corpo, "titles"); font.hintingPreference: Core.nitido(voce.corpo, "titles"); font.letterSpacing: Core.passo(voce.corpo, "titles")
            font.strikeout: voce.fatta
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: voce.finestra.apri(voce.elemento)
    }
}
