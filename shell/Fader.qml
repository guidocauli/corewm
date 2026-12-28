// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Cursore verticale (mixer ed equalizzatore). Il riempimento parte da
// "zero" (il minimo per un volume, 0 dB per una banda). Mentre si trascina
// parte cambiato() al più ogni 60 ms; finito() dà il valore definitivo al
// rilascio, o poco dopo l'ultimo scatto di rotella o di tasto. Doppio clic:
// torna a "iniziale", se c'è.
import QtQuick

Item {
    id: f
    property real valore: 0              // da fuori
    property real minimo: 0
    property real massimo: 100
    property real zero: minimo
    property real iniziale: NaN
    property real soglia: NaN            // oltre: nel colore critico
    property real passo: 1
    property real precisione: 1          // arrotondamento del valore
    property bool muto: false            // colori spenti
    property bool sottile: false         // equalizzatore: binario più fine
    signal cambiato(real v)
    signal finito(real v)
    implicitWidth: 28
    implicitHeight: 150
    activeFocusOnTab: true
    opacity: enabled ? 1 : 0.45
    Accessible.role: Accessible.Slider

    property real anteprima: NaN
    readonly property real mostrato: isNaN(anteprima) ? valore : anteprima
    readonly property bool preso: zona.pressed
    function _y(v) { return binario.height * (1 - (Math.max(minimo, Math.min(massimo, v)) - minimo) / (massimo - minimo)) }
    function _tondo(v) { return Math.max(minimo, Math.min(massimo, Math.round(v / precisione) * precisione)) }
    property real _daMandare: NaN
    function _manda(v) {
        anteprima = _tondo(v)
        _daMandare = anteprima
        if (!scatto.running) { cambiato(_daMandare); _daMandare = NaN; scatto.start() }
    }
    function _passo(d) { _manda(mostrato + d); fine.restart() }
    function _finisci() {
        fine.stop(); scatto.stop(); _daMandare = NaN
        if (!isNaN(anteprima)) finito(anteprima)
        scade.restart()
    }
    Timer { id: scatto; interval: 60; onTriggered: if (!isNaN(f._daMandare)) { f.cambiato(f._daMandare); f._daMandare = NaN; start() } }
    Timer { id: fine; interval: 350; onTriggered: f._finisci() }
    // senza un valore diverso da fuori l'anteprima scade da sola
    Timer { id: scade; interval: 1500; onTriggered: if (!zona.pressed && !fine.running) f.anteprima = NaN }
    // (NaN è sempre diverso da sé: assegnarlo di nuovo farebbe un cambio in più)
    onValoreChanged: if (!isNaN(anteprima) && !zona.pressed && !fine.running) anteprima = NaN

    Rectangle {
        id: binario
        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; bottom: parent.bottom; topMargin: 8; bottomMargin: 8 }
        width: f.sottile ? 2 : 4
        radius: width / 2
        color: Core.c.inactive_line
        Rectangle {
            readonly property real a: f._y(f.mostrato)
            readonly property real b: f._y(f.zero)
            y: Math.min(a, b); height: Math.abs(a - b)
            width: parent.width; radius: width / 2
            color: f.muto ? Core.c.dim_text : Core.c.accent
        }
        Rectangle {
            visible: !isNaN(f.soglia) && f.mostrato > f.soglia
            y: f._y(f.mostrato); height: Math.max(0, f._y(isNaN(f.soglia) ? f.minimo : f.soglia) - y)
            width: parent.width
            color: f.muto ? Core.c.dim_text : Core.c.critical
        }
        // tacca della soglia (100%)
        Rectangle {
            visible: !isNaN(f.soglia) && f.soglia < f.massimo
            x: -4; y: f._y(isNaN(f.soglia) ? f.minimo : f.soglia) - 1; width: parent.width + 8; height: 2
            color: Core.c.dim_text
        }
    }
    Hex {
        width: f.sottile ? 16 : 22; height: f.sottile ? 13 : 16
        anchors.horizontalCenter: parent.horizontalCenter
        y: binario.y + f._y(f.mostrato) - height / 2
        riempimento: zona.pressed || f.activeFocus ? Core.c.accent : f.muto ? Core.c.dim_text : Core.c.text
        tratto: Core.c.background
        spessore: 1
    }
    MouseArea {
        id: zona
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        preventStealing: true
        function da(y) { return f.minimo + (1 - (y - binario.y) / Math.max(1, binario.height)) * (f.massimo - f.minimo) }
        onPressed: m => { f.forceActiveFocus(); f._manda(da(m.y)) }
        onPositionChanged: m => { if (pressed) f._manda(da(m.y)) }
        onReleased: f._finisci()
        onCanceled: f._finisci()
        onDoubleClicked: if (!isNaN(f.iniziale)) { f._manda(f.iniziale); fine.restart() }
        onWheel: w => { if (w.angleDelta.y) f._passo(w.angleDelta.y > 0 ? f.passo : -f.passo) }
    }
    Keys.onUpPressed: _passo(passo)
    Keys.onDownPressed: _passo(-passo)
    Keys.onDeletePressed: if (!isNaN(iniziale)) { _manda(iniziale); fine.restart() }
}
