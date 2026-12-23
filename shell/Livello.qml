// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Cursore del volume (mixer e menu della barra): 0…massimo, con la parte
// oltre 100 nel colore critico. Mentre si trascina il valore parte a scatti
// (al più ogni 60 ms) e l'ultimo al rilascio; anche rotella e frecce.
import QtQuick

Item {
    id: l
    property int valore: 0              // dal server audio
    property int massimo: Core.audioMax
    property bool muto: false
    property int passo: Core.audioPasso
    signal cambiato(int v)
    implicitHeight: Core.alto(22)
    activeFocusOnTab: true

    property real anteprima: NaN
    readonly property real mostrato: !isNaN(anteprima) ? anteprima : valore
    readonly property real frazione: Math.max(0, Math.min(1, mostrato / Math.max(1, massimo)))
    property int daMandare: -1

    function manda(v) {
        v = Math.max(0, Math.min(massimo, Math.round(v)))
        daMandare = v
        scade.restart()
        if (!scatto.running) { cambiato(v); daMandare = -1; scatto.start() }
    }
    Timer {
        id: scatto
        interval: 60
        onTriggered: if (l.daMandare >= 0) { l.cambiato(l.daMandare); l.daMandare = -1; start() }
    }
    // senza risposta diversa dal server l'anteprima scade da sola
    Timer { id: scade; interval: 800; onTriggered: if (!zona.pressed) l.anteprima = NaN }
    // il valore che arriva dal server sostituisce l'anteprima, a trascinamento finito
    onValoreChanged: if (!zona.pressed) anteprima = NaN

    Rectangle {
        id: binario
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 8; rightMargin: 8 }
        height: 4
        radius: 2
        color: Core.c.inactive_line
        Rectangle {
            width: parent.width * l.frazione
            height: parent.height
            radius: 2
            color: l.muto ? Core.c.dim_text : Core.c.accent
        }
        // oltre 100: amplificato
        Rectangle {
            visible: l.massimo > 100 && l.mostrato > 100
            x: parent.width * 100 / l.massimo
            width: parent.width * Math.max(0, l.mostrato - 100) / l.massimo
            height: parent.height
            color: l.muto ? Core.c.dim_text : Core.c.critical
        }
        // tacca del 100%
        Rectangle {
            visible: l.massimo > 100
            x: parent.width * 100 / l.massimo - 1
            y: -3; width: 2; height: parent.height + 6
            color: Core.c.dim_text
        }
    }
    Hex {
        width: 16; height: 14
        x: binario.x + binario.width * l.frazione - width / 2
        anchors.verticalCenter: parent.verticalCenter
        riempimento: zona.pressed || l.activeFocus ? Core.c.accent : Core.c.text
        tratto: Core.c.background
        spessore: 1
    }
    MouseArea {
        id: zona
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        preventStealing: true
        function da(x) {
            return Math.max(0, Math.min(1, (x - binario.x) / Math.max(1, binario.width))) * l.massimo
        }
        onPressed: m => { l.forceActiveFocus(); l.anteprima = da(m.x); l.manda(l.anteprima) }
        onPositionChanged: m => { if (pressed) { l.anteprima = da(m.x); l.manda(l.anteprima) } }
        onReleased: m => { l.anteprima = da(m.x); scatto.stop(); l.daMandare = -1; scade.restart(); l.cambiato(Math.round(l.anteprima)) }
        onWheel: w => {
            const d = w.angleDelta.y > 0 ? l.passo : w.angleDelta.y < 0 ? -l.passo : 0
            if (d) { l.anteprima = Math.max(0, Math.min(l.massimo, l.mostrato + d)); l.manda(l.anteprima) }
        }
    }
    Keys.onLeftPressed: { anteprima = Math.max(0, mostrato - passo); manda(anteprima) }
    Keys.onRightPressed: { anteprima = Math.min(massimo, mostrato + passo); manda(anteprima) }
}
