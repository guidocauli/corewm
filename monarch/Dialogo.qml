// Monarch — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Le due domande di Monarch: la password di sudo su un host e la conferma
// di un'azione su un host di produzione. Invio accetta, Esc annulla.
import QtQuick

Item {
    id: d
    property bool aperto: false
    property bool conPassword: false
    property string titolo: ""
    property string testo: ""
    property bool allarme: false
    property var _fatto: null
    visible: aperto
    function _apri(t, x, pw, al, fatto) {
        titolo = t; testo = x; conPassword = pw; allarme = al; _fatto = fatto
        campo.text = ""
        aperto = true
        Qt.callLater(() => (pw ? campo : pannello).forceActiveFocus())
        Core.risincronizza()
    }
    function password(h, sbagliata, fatto, testo) { _apri(Core.tr("ui.mo_pw_titolo", h || Core.tr("ui.mo_questa_macchina")), sbagliata ? Core.tr("ui.mo_pw_sbagliata") : testo || Core.tr("ui.mo_pw_testo"), true, sbagliata, fatto) }
    function conferma(t, fatto) { _apri(Core.tr("ui.mo_conferma_titolo"), t, false, true, fatto) }
    function chiudi() { campo.text = ""; _fatto = null; aperto = false }
    function accetta() {
        if (conPassword && !campo.text) return
        const f = _fatto, x = campo.text
        chiudi()
        if (f) f(x)
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.7) }
    MouseArea { anchors.fill: parent; hoverEnabled: true; onClicked: d.chiudi(); onWheel: w => w.accepted = true }
    Smussato {
        id: pannello
        anchors.centerIn: parent
        width: Math.min(460, d.width - 24); height: col.implicitHeight + 40
        riempimento: Core.c.panel; linea: d.allarme ? Core.c.critical : Core.c.accent
        focus: true
        Keys.onEscapePressed: d.chiudi()
        Keys.onReturnPressed: d.accetta()
        Keys.onEnterPressed: d.accetta()
        MouseArea { anchors.fill: parent }
        Column {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 20 }
            spacing: 14
            Text {
                width: parent.width; wrapMode: Text.Wrap
                text: d.titolo; color: Core.c.accent
                font.family: Core.car(16, "titles"); font.pixelSize: Core.px(16, "titles"); font.hintingPreference: Core.nitido(16, "titles"); font.letterSpacing: Core.passo(16, "titles", "", 1); font.weight: Font.Bold
            }
            Text {
                width: parent.width; wrapMode: Text.Wrap
                text: d.testo; color: d.allarme && d.conPassword ? Core.c.critical : Core.c.text
                font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
            }
            Rectangle {
                visible: d.conPassword
                width: parent.width; height: Core.alto(34)
                color: Core.c.background
                border.width: 1; border.color: campo.activeFocus ? Core.c.accent : Core.c.inactive_line
                TextInput {
                    id: campo
                    anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                    verticalAlignment: TextInput.AlignVCenter
                    echoMode: TextInput.Password
                    inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                    clip: true
                    color: Core.c.text
                    font.family: Core.car(14, "text"); font.pixelSize: Core.px(14, "text"); font.hintingPreference: Core.nitido(14, "text"); font.letterSpacing: Core.passo(14, "text")
                    Keys.onEscapePressed: d.chiudi()
                    Keys.onReturnPressed: d.accetta()
                    Keys.onEnterPressed: d.accetta()
                }
            }
            Row {
                anchors.right: parent.right
                spacing: 8
                Pulsante { dimensione: 13; testo: Core.tr("ui.annulla"); onPremuto: d.chiudi() }
                Pulsante { dimensione: 13; accento: true; colore: d.conPassword ? Core.c.accent : Core.c.critical; testo: Core.tr("ui.mo_procedi"); onPremuto: d.accetta() }
            }
        }
    }
}
