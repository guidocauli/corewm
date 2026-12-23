// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Blocco dello schermo integrato (blocco = "corewm" in corewm.toml): il
// protocollo ext-session-lock di ION e PAM di Quickshell. Ogni monitor ha la
// sua schermata, nello stile Next: ora, utente, password. Senza il modulo PAM
// di Quickshell questo file non si carica e resta il comando esterno
// (swaylock, se installato).
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Pam

Scope {
    id: blocco
    property string password: ""
    property string errore: ""
    property bool verifica: false

    // file PAM: COREWM_PAM, o /etc/pam.d/corewm (make install-session), o quello
    // di swaylock se c'è, altrimenti login
    readonly property string filePam: Quickshell.env("COREWM_PAM") || Core.filePam

    function prova() {
        if (verifica || password === "") return
        errore = ""
        verifica = true
        pam.start()
    }

    PamContext {
        id: pam
        config: blocco.filePam
        user: Core.utente
        onPamMessage: {
            if (this.responseRequired) this.respond(blocco.password)
            else if (this.messageIsError) blocco.errore = this.message
        }
        onCompleted: risultato => {
            blocco.verifica = false
            if (risultato === PamResult.Success) {
                blocco.password = ""
                blocco.errore = ""
                Core.bloccoAttivo = false
            } else {
                blocco.password = ""
                blocco.errore = Core.tr("ui.blocco_errato")
            }
        }
        onError: e => {
            blocco.verifica = false
            blocco.errore = Core.tr("ui.blocco_pam", PamError.toString(e))
        }
    }

    WlSessionLock {
        id: lock
        locked: Core.bloccoAttivo

        WlSessionLockSurface {
            id: superficie
            color: Core.c.background

            // la griglia del tema in trasparenza
            Image {
                anchors.fill: parent
                fillMode: Image.Tile
                opacity: 0.35
                source: Qt.resolvedUrl("sfondi/corewm-griglia.png")
            }

            Column {
                anchors.centerIn: parent
                spacing: 18
                width: 420

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Qt.formatTime(orologio.date, "hh:mm")
                    color: Core.c.accent
                    font.family: Core.car(96, "titles"); font.pixelSize: Core.px(96, "titles"); font.hintingPreference: Core.nitido(96, "titles"); font.letterSpacing: Core.passo(96, "titles"); font.weight: Font.Light
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: orologio.date.toLocaleDateString(Qt.locale(Core.lingua), Locale.LongFormat)
                    color: Core.c.dim_text
                    font.family: Core.car(16, "titles"); font.pixelSize: Core.px(16, "titles"); font.hintingPreference: Core.nitido(16, "titles"); font.letterSpacing: Core.passo(16, "titles", "", 2)
                }
                Item { width: 1; height: 24 }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 10
                    Hex { width: 26; height: 22; anchors.verticalCenter: parent.verticalCenter; riempimento: Core.c.accent }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Core.utente + "@" + Core.nomeMacchina
                        color: Core.c.text
                        font.family: Core.car(16, "text"); font.pixelSize: Core.px(16, "text"); font.hintingPreference: Core.nitido(16, "text"); font.letterSpacing: Core.passo(16, "text")
                    }
                }
                Smussato {
                    width: parent.width; height: 48; smusso: 10
                    riempimento: Core.c.surface
                    linea: blocco.errore ? Core.c.critical : (campo.activeFocus ? Core.c.accent : Core.c.inactive_line)
                    TextInput {
                        id: campo
                        anchors { fill: parent; leftMargin: 16; rightMargin: 16 }
                        verticalAlignment: TextInput.AlignVCenter
                        echoMode: TextInput.Password
                        passwordCharacter: "●"
                        color: Core.c.text
                        font.family: Core.car(18, "text"); font.pixelSize: Core.px(18, "text"); font.hintingPreference: Core.nitido(18, "text"); font.letterSpacing: Core.passo(18, "text")
                        focus: true
                        enabled: !blocco.verifica
                        text: blocco.password
                        onTextChanged: { blocco.password = text; if (text) blocco.errore = "" }
                        Keys.onReturnPressed: blocco.prova()
                        Keys.onEnterPressed: blocco.prova()
                        Keys.onEscapePressed: blocco.password = ""
                        Component.onCompleted: forceActiveFocus()
                        Text {
                            visible: !parent.text
                            anchors.verticalCenter: parent.verticalCenter
                            text: Core.tr(blocco.verifica ? "ui.blocco_verifica" : "ui.blocco_password")
                            color: Core.c.dim_text
                            font: parent.font
                        }
                    }
                }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    visible: text !== ""
                    text: blocco.errore
                    color: Core.c.critical
                    font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
                }
            }
            SystemClock { id: orologio; precision: SystemClock.Minutes }
        }
    }
}
