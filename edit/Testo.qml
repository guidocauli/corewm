// Core:Edit — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Un testo dell'interfaccia: corpo e zona dei caratteri, come nella shell.
import QtQuick

Text {
    property int corpo: 12
    property string zona: "titles"
    property real larga: 0             // spaziatura in più fra le lettere
    color: Core.c.text
    font.family: Core.car(corpo, zona); font.pixelSize: Core.px(corpo, zona); font.hintingPreference: Core.nitido(corpo, zona); font.letterSpacing: Core.passo(corpo, zona, "", larga)
}
