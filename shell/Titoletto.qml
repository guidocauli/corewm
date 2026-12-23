// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Titolo di un gruppo di voci nelle Impostazioni, con una riga sotto.
import QtQuick

Column {
    id: t
    property string testo: ""
    spacing: 4
    topPadding: 6
    Text {
        text: Core.tr(t.testo)
        color: Core.c.accent
        font.family: Core.fontTitoli; font.pixelSize: Core.px(14, "titles"); font.weight: Font.Bold; font.letterSpacing: 3
    }
    Rectangle { width: t.width; height: 1; color: Core.alfa(Core.c.accent, 0.4) }
}
