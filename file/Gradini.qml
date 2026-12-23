// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Cursore a gradini per un'opzione di Core:File con valori fissi (es. la
// dimensione delle icone): si trascina o si clicca, il valore si salva al
// rilascio; con il fuoco anche le frecce.
import QtQuick

Item {
    id: g
    property string opzione: ""
    property var valori: []
    property string unita: ""
    // il valore salvato, o quello della scala più vicino (un valore scritto a mano)
    readonly property int indice: {
        // il corpo non scelto è quello della zona «Testo»
        const v = String(Core.opz(opzione) || (opzione === "font_size" ? Core.corpo : ""))
        const i = valori.map(String).indexOf(v)
        if (i >= 0) return i
        const n = Number(v)
        let m = 0
        for (let j = 1; j < valori.length; j++) if (Math.abs(valori[j] - n) < Math.abs(valori[m] - n)) m = j
        return m
    }
    property int anteprima: -1
    readonly property int mostrato: anteprima >= 0 ? anteprima : indice
    implicitWidth: 250
    implicitHeight: Core.alto(30)
    activeFocusOnTab: true

    function salva(n) {
        anteprima = -1
        n = Math.max(0, Math.min(valori.length - 1, n))
        if (n === indice) return
        const s = String(valori[n])
        Core.salvaConfig("file." + opzione, s === Core.serie[opzione] ? "" : s)
    }
    Keys.onLeftPressed: salva(indice - 1)
    Keys.onRightPressed: salva(indice + 1)

    Item {
        id: binario
        anchors { left: parent.left; right: valore.left; rightMargin: 10; top: parent.top; bottom: parent.bottom }
        readonly property real passo: (width - 18) / Math.max(1, g.valori.length - 1)
        Rectangle {
            x: 9; width: parent.width - 18; height: 4; radius: 2
            anchors.verticalCenter: parent.verticalCenter
            color: Core.c.inactive_line
            Rectangle {
                width: binario.passo * g.mostrato
                height: parent.height; radius: 2
                color: Core.c.accent
            }
        }
        Repeater {
            model: g.valori.length
            Rectangle {
                required property int index
                x: 9 + index * binario.passo - 1
                width: 2; height: 10
                anchors.verticalCenter: parent.verticalCenter
                color: index <= g.mostrato ? Core.c.accent : Core.c.inactive_line
            }
        }
        Hex {
            width: 18; height: 16
            x: 9 + binario.passo * g.mostrato - width / 2
            anchors.verticalCenter: parent.verticalCenter
            riempimento: zona.pressed || g.activeFocus ? Core.c.accent : Core.c.text
            tratto: Core.c.background
            spessore: 1
        }
        MouseArea {
            id: zona
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            preventStealing: true
            function da(x) { return Math.round((x - 9) / Math.max(1, binario.passo)) }
            onPressed: m => { g.forceActiveFocus(); g.anteprima = Math.max(0, Math.min(g.valori.length - 1, da(m.x))) }
            onPositionChanged: m => { if (pressed) g.anteprima = Math.max(0, Math.min(g.valori.length - 1, da(m.x))) }
            onReleased: m => g.salva(da(m.x))
        }
    }
    Text {
        id: valore
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        width: 64
        horizontalAlignment: Text.AlignRight
        text: g.valori.length ? g.valori[g.mostrato] + g.unita : ""
        color: g.anteprima >= 0 ? Core.c.accent : Core.c.text
        font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
    }
}
