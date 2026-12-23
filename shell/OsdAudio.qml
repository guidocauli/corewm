// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Indicatore a schermo dei tasti del volume e del microfono: in basso al
// centro, sparisce dopo un secondo e mezzo. Non prende né clic né tastiera.
// Come il cassetto resta sempre sulla scena (1×1 quando è nascosto).
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: osd
    visible: true
    property bool mostra: false
    readonly property var dato: Core.osdAudio
    readonly property bool ingresso: dato !== null && dato.tipo === "input"
    readonly property var d: ingresso ? Core.ingresso : Core.uscita
    anchors { bottom: true }
    margins.bottom: osd.mostra ? 90 : 0
    implicitWidth: osd.mostra ? 320 : 1
    implicitHeight: osd.mostra ? 62 : 1
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "corewm-osd"
    mask: Region {}
    Binding { target: osd.contentItem; property: "visible"; value: osd.mostra }

    onDatoChanged: if (dato) { mostra = d !== null; nascondi.restart() }
    Timer { id: nascondi; interval: 1500; onTriggered: osd.mostra = false }

    Smussato {
        anchors.fill: parent
        riempimento: Core.alfa(Core.c.background, 0.94)
        linea: Core.c.accent
        Altoparlante {
            id: icona
            anchors { left: parent.left; leftMargin: 16; verticalCenter: parent.verticalCenter }
            lato: 26
            microfono: osd.ingresso
            muto: osd.d !== null && osd.d.mute
            livello: !osd.d || osd.d.volume === 0 ? 0 : osd.d.volume < 34 ? 1 : osd.d.volume < 67 ? 2 : 3
        }
        Text {
            anchors { left: icona.right; leftMargin: 12; right: perc.left; rightMargin: 10; top: parent.top; topMargin: 10 }
            elide: Text.ElideRight
            text: osd.d ? osd.d.description : ""
            color: Core.c.dim_text
            font.family: Core.car(12, "notifications", "titles"); font.pixelSize: Core.px(12, "notifications", "titles"); font.hintingPreference: Core.nitido(12, "notifications", "titles"); font.letterSpacing: Core.passo(12, "notifications", "titles")
        }
        Rectangle {
            anchors { left: icona.right; leftMargin: 12; right: perc.left; rightMargin: 10; bottom: parent.bottom; bottomMargin: 16 }
            height: 6
            color: Core.c.inactive_line
            Rectangle {
                readonly property real v: osd.d ? osd.d.volume : 0
                width: parent.width * Math.min(1, v / Core.audioMax)
                height: parent.height
                color: osd.d && osd.d.mute ? Core.c.dim_text : v > 100 ? Core.c.critical : Core.c.accent
                Behavior on width { NumberAnimation { duration: 120 } }
            }
        }
        Text {
            id: perc
            anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
            width: 50
            horizontalAlignment: Text.AlignRight
            text: !osd.d ? "" : osd.d.mute ? Core.tr("ui.audio_muto_breve") : osd.d.volume + "%"
            color: osd.d && (osd.d.mute || osd.d.volume > 100) ? Core.c.critical : Core.c.accent
            font.family: Core.car(16, "notifications", "text"); font.pixelSize: Core.px(16, "notifications", "text"); font.hintingPreference: Core.nitido(16, "notifications", "text"); font.letterSpacing: Core.passo(16, "notifications", "text"); font.weight: Font.Bold
        }
    }
}
