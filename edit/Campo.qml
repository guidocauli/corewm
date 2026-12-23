// Core:Edit — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Un campo di una riga. ↑ e ↓ scorrono i testi già usati (ricordati finché
// l'editor è aperto).
import QtQuick

Rectangle {
    id: cm
    property alias text: inp.text
    property alias input: inp
    property string segnaposto: ""
    property bool errore: false
    property bool ricorda: false
    property var usati: []
    property int _qui: -1
    signal modificato()                // scritto dall'utente
    signal invio(int modificatori)
    signal esci()
    function selectAll() { inp.selectAll() }
    function fuoco() { inp.forceActiveFocus() }
    function usato() {
        _qui = -1
        if (!ricorda || !text || usati[0] === text) return
        usati = [text].concat(usati.filter(x => x !== text)).slice(0, 20)
    }
    function _scorri(d) {
        const n = Math.max(-1, Math.min(usati.length - 1, _qui + d))
        if (n === _qui || !usati.length) return
        _qui = n
        inp.text = n < 0 ? "" : usati[n]
        modificato()
    }
    implicitWidth: 200
    height: Core.alto(30)
    color: Core.c.background
    border.width: 1
    border.color: errore ? Core.c.critical : inp.activeFocus ? Core.c.accent : Core.c.inactive_line
    Accessible.role: Accessible.EditableText
    Accessible.name: segnaposto
    TextInput {
        id: inp
        anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
        verticalAlignment: TextInput.AlignVCenter
        color: Core.c.text; selectionColor: Core.alfa(Core.c.accent, 0.35); selectedTextColor: Core.c.text
        font.family: Core.car(14, "text"); font.pixelSize: Core.px(14, "text"); font.hintingPreference: Core.nitido(14, "text"); font.letterSpacing: Core.passo(14, "text")
        clip: true; selectByMouse: true
        activeFocusOnTab: true
        onTextEdited: { cm._qui = -1; cm.modificato() }
        persistentSelection: true
        // una riga copiata intera porta con sé l'a capo: qui non serve
        onTextChanged: if (text.length > 1 && text.indexOf("\n") === text.length - 1) text = text.slice(0, -1)
        // il menu (Finestra.menuCampo) si trova salendo
        TapHandler {
            acceptedButtons: Qt.RightButton
            onTapped: p => {
                let f = cm.parent
                while (f && !f.menuCampo) f = f.parent
                if (!f) return
                const w = inp.mapToItem(f, p.position.x, p.position.y)
                f.menuCampo(inp, w.x, w.y)
            }
        }
        Keys.onReturnPressed: ev => cm.invio(ev.modifiers)
        Keys.onEnterPressed: ev => cm.invio(ev.modifiers)
        Keys.onEscapePressed: cm.esci()
        Keys.onUpPressed: cm._scorri(1)
        Keys.onDownPressed: cm._scorri(-1)
        Text {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width; elide: Text.ElideRight
            visible: inp.text === ""; text: cm.segnaposto; color: Core.c.dim_text; font: inp.font
        }
    }
}
