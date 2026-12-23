// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Agente polkit: la finestra "serve la password per…" dei programmi che
// chiedono privilegi (montare dischi, gestori di pacchetti, impostazioni di
// sistema). Richiede Quickshell 0.3 o successivo con il modulo Polkit; se
// manca, la shell avvia un agente esterno (vedi Core.agentePolkitEsterno).
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Polkit

Scope {
    id: radice
    readonly property alias registrato: agente.isRegistered

    PolkitAgent { id: agente }

    PanelWindow {

        // sul monitor principale (segue i cambi)

        screen: Core.schermoUI
        id: finestra
        readonly property var flusso: agente.flow
        visible: agente.isActive && flusso !== null && !flusso.isCompleted
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        color: Core.alfa(Core.c.background, 0.7)
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
        WlrLayershell.namespace: "corewm-polkit"

        function conferma() {
            if (!flusso || !flusso.isResponseRequired) return
            flusso.submit(password.testo)
            password.testo = ""
        }
        function annulla() { if (flusso) flusso.cancelAuthenticationRequest() }

        onVisibleChanged: if (visible) { password.testo = ""; password.input.forceActiveFocus(); Core.risincronizza() }

        // un clic fuori non chiude: la richiesta va accettata o annullata
        MouseArea { anchors.fill: parent }

        Smussato {
            width: 520
            height: colonna.implicitHeight + 70
            anchors.centerIn: parent
            riempimento: Core.c.background
            linea: Core.c.critical

            Etichetta {
                x: 1; y: 1
                taglio: Core.forme.bevel
                testo: Core.tr("ui.polkit_titolo")
            }

            Column {
                id: colonna
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 22; topMargin: 44 }
                spacing: 12

                Text {
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: finestra.flusso ? finestra.flusso.message : ""
                    color: Core.c.text
                    font.family: Core.car(14, "titles"); font.pixelSize: Core.px(14, "titles"); font.hintingPreference: Core.nitido(14, "titles"); font.letterSpacing: Core.passo(14, "titles"); font.weight: Font.Bold
                }
                Text {
                    width: parent.width
                    wrapMode: Text.Wrap
                    visible: text !== ""
                    text: finestra.flusso ? finestra.flusso.actionId : ""
                    color: Core.c.dim_text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
                // messaggi di PAM ("Password errata", secondo fattore…)
                Text {
                    width: parent.width
                    wrapMode: Text.Wrap
                    visible: text !== ""
                    text: !finestra.flusso ? ""
                        : (finestra.flusso.supplementaryMessage !== "" ? finestra.flusso.supplementaryMessage
                        : (finestra.flusso.failed ? Core.tr("ui.polkit_errata") : ""))
                    color: finestra.flusso && (finestra.flusso.supplementaryIsError || finestra.flusso.failed) ? Core.c.critical : Core.c.text
                    font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                }
                CampoTesto {
                    id: password
                    width: parent.width
                    etichetta: finestra.flusso && finestra.flusso.inputPrompt !== ""
                        ? finestra.flusso.inputPrompt.replace(/:\s*$/, "").toUpperCase() : Core.tr("ui.polkit_password")
                    enabled: finestra.flusso ? finestra.flusso.isResponseRequired : false
                    input.echoMode: finestra.flusso && finestra.flusso.responseVisible ? TextInput.Normal : TextInput.Password
                    onInvio: finestra.conferma()
                }
                Row {
                    anchors.right: parent.right
                    spacing: 8
                    Pulsante { testo: Core.tr("ui.annulla"); onPremuto: finestra.annulla() }
                    Pulsante { testo: Core.tr("ui.polkit_autorizza"); accento: true; colore: Core.c.critical; onPremuto: finestra.conferma() }
                }
            }
        }

        Shortcut {
            sequence: "Escape"
            enabled: finestra.visible
            onActivated: finestra.annulla()
        }
    }
}
