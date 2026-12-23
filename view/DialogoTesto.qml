// Core:view — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Una domanda con un campo (testo di una nota, password): chiedi(titolo,
// etichetta, valore, fatto, opzioni { password, conferma, aiuto }).
// Con conferma si chiede due volte (password nuova).
import QtQuick

Item {
    id: d
    property bool aperto: false
    property string titolo: ""
    property var fatto: null
    property bool password: false
    property bool doppio: false
    property string errore: ""
    signal chiuso()
    visible: aperto
    z: 85

    function chiedi(t, etichetta, valore, poi, o) {
        o = o || {}
        titolo = t; fatto = poi; password = !!o.password; doppio = !!o.conferma; errore = o.errore || ""
        uno.etichetta = etichetta; uno.testo = valore || ""; uno.aiuto = o.aiuto || ""
        due.testo = ""
        aperto = true
        Qt.callLater(() => { uno.input.forceActiveFocus(); uno.input.selectAll() })
        Core.risincronizza()
    }
    function chiudi() { aperto = false; chiuso() }
    function conferma() {
        if (doppio && uno.testo !== due.testo) { errore = Core.tr("ui.vw_password_diverse"); due.input.forceActiveFocus(); return }
        if (password && uno.testo === "") { uno.input.forceActiveFocus(); return }
        const f = fatto, t = uno.testo
        aperto = false
        uno.testo = ""; due.testo = ""
        if (f) f(t)
        chiuso()
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.7) }
    MouseArea { anchors.fill: parent; onClicked: d.chiudi() }
    Smussato {
        anchors.centerIn: parent
        width: Math.min(480, d.width - 32); height: col.implicitHeight + 40
        riempimento: Core.c.panel; linea: Core.c.accent
        onHeightChanged: Core.risincronizza()
        MouseArea { anchors.fill: parent }
        Column {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 20 }
            spacing: 12
            Text { text: d.titolo; color: Core.c.accent; font.family: Core.car(16, "titles"); font.pixelSize: Core.px(16, "titles"); font.hintingPreference: Core.nitido(16, "titles"); font.letterSpacing: Core.passo(16, "titles", "", 1); font.weight: Font.Bold }
            CampoTesto {
                id: uno
                width: parent.width
                Component.onCompleted: input.echoMode = Qt.binding(() => d.password ? TextInput.Password : TextInput.Normal)
                onInvio: d.doppio ? due.input.forceActiveFocus() : d.conferma()
                Keys.onEscapePressed: d.chiudi()
            }
            CampoTesto {
                id: due
                visible: d.doppio
                width: parent.width
                etichetta: Core.tr("ui.vw_password_ripeti")
                Component.onCompleted: input.echoMode = TextInput.Password
                onInvio: d.conferma()
                Keys.onEscapePressed: d.chiudi()
            }
            Text { visible: d.errore !== ""; width: parent.width; wrapMode: Text.Wrap; text: d.errore; color: Core.c.critical; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles") }
            Row {
                anchors.right: parent.right
                spacing: 8
                Pulsante { testo: Core.tr("ui.vw_annulla"); dimensione: 13; onPremuto: d.chiudi() }
                Pulsante { testo: Core.tr("ui.vw_ok"); dimensione: 13; accento: true; onPremuto: d.conferma() }
            }
        }
    }
}
