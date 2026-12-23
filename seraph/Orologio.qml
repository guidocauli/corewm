// Seraph — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Ora e data, come nella schermata di blocco.
import QtQuick
import Quickshell

Column {
    spacing: 6
    SystemClock { id: orologio; precision: SystemClock.Minutes }
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        text: Qt.formatTime(orologio.date, "hh:mm")
        color: Core.c.accent
        font.family: Core.fontTitoli; font.pixelSize: Core.px(96, "titles"); font.weight: Font.Light
    }
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        text: orologio.date.toLocaleDateString(Qt.locale(Core.lingua), Locale.LongFormat)
        color: Core.c.dim_text
        font.family: Core.fontTitoli; font.pixelSize: Core.px(16, "titles"); font.letterSpacing: 2
    }
}
