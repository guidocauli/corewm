// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Interruttore acceso/spento per un'opzione di Core:File ([file] di
// corewm.toml): un clic (o Spazio quando ha il fuoco) la cambia.
import QtQuick

Item {
    id: i
    property string opzione: ""
    readonly property bool acceso: Core.opz(opzione) === "true"
    implicitWidth: 52
    implicitHeight: Core.alto(26)
    activeFocusOnTab: true
    function alterna() {
        const n = acceso ? "false" : "true"
        Core.salvaConfig("file." + opzione, n === Core.serie[opzione] ? "" : n)
    }
    Keys.onSpacePressed: alterna()

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: i.acceso ? Core.alfa(Core.c.accent, 0.25) : Core.c.background
        border.width: 1
        border.color: i.acceso || i.activeFocus ? Core.c.accent : Core.c.inactive_line
        Behavior on color { ColorAnimation { duration: Core.anim } }
    }
    Rectangle {
        width: parent.height - 8; height: width
        radius: width / 2
        y: 4
        x: i.acceso ? parent.width - width - 4 : 4
        color: i.acceso ? Core.c.accent : Core.c.dim_text
        Behavior on x { NumberAnimation { duration: Core.anim; easing.type: Easing.OutCubic } }
    }
    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: { i.forceActiveFocus(); i.alterna() }
    }
}
