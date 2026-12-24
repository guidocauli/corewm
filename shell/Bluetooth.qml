// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Le domande degli abbinamenti Bluetooth (corewmctl bt agent): confronto del
// codice, codice da digitare sul dispositivo, PIN, consenso. Compare anche
// quando l'abbinamento parte dall'altro dispositivo.
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: finestra
    screen: Core.schermoUI
    readonly property var d: Core.btDomande.length ? Core.btDomande[0] : null
    readonly property bool campo: !!d && (d.type === "pin" || d.type === "passkey")
    readonly property bool soloCodice: !!d && d.type === "display"
    visible: d !== null
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: Core.alfa(Core.c.background, 0.7)
    WlrLayershell.layer: WlrLayer.Overlay
    // digitando il codice sulla tastiera da abbinare la finestra non deve
    // prendere i tasti di quella in uso
    WlrLayershell.keyboardFocus: visible ? (soloCodice ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.Exclusive) : WlrKeyboardFocus.None
    WlrLayershell.namespace: "corewm-bluetooth"

    function rispondi(si) {
        if (!d) return
        if (si && campo && valore.testo.trim() === "") { valore.errore = true; return }
        Core.btRispondi(d.id, si, campo ? valore.testo.trim() : "")
    }
    onDChanged: {
        valore.testo = ""; valore.errore = false
        if (d) Core.risincronizza()
        Qt.callLater(fuoco)
    }
    // anche quando la finestra è comparsa: prima il fuoco andrebbe perso
    onVisibleChanged: if (visible) Qt.callLater(fuoco)
    function fuoco() { if (campo) valore.input.forceActiveFocus(); else tasti.forceActiveFocus() }

    MouseArea { anchors.fill: parent }

    Smussato {
        width: Math.min(520, finestra.width - 40)
        height: colonna.implicitHeight + 70
        anchors.centerIn: parent
        riempimento: Core.c.background
        linea: Core.c.accent

        // Invio non conferma: il codice va guardato, non accettato di corsa
        Item { id: tasti; focus: true; Keys.onEscapePressed: finestra.rispondi(false) }

        Etichetta { x: 1; y: 1; taglio: Core.forme.bevel; testo: Core.tr("ui.bt_r_titolo") }

        Column {
            id: colonna
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 22; topMargin: 44 }
            spacing: 14
            Row {
                width: parent.width
                spacing: 14
                Icona {
                    id: ico
                    lato: 32
                    anchors.verticalCenter: parent.verticalCenter
                    source: (finestra.d && finestra.d.icon && Core.iconaPerNome(finestra.d.icon)) || Core.iconaPerNome("bluetooth") || Core.icona("bluetooth")
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - ico.width - 14
                    wrapMode: Text.Wrap
                    text: !finestra.d ? "" : Core.tr(({ confirm: "ui.bt_r_conferma", display: "ui.bt_r_mostra", pin: "ui.bt_r_pin", passkey: "ui.bt_r_num",
                                                        authorize: "ui.bt_r_consenti", service: "ui.bt_r_servizio" })[finestra.d.type] || "ui.bt_r_consenti", finestra.d.name)
                    color: Core.c.text
                    font.family: Core.car(16, "titles"); font.pixelSize: Core.px(16, "titles"); font.hintingPreference: Core.nitido(16, "titles"); font.letterSpacing: Core.passo(16, "titles"); font.weight: Font.Bold
                }
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                visible: text !== ""
                // 042 913: a gruppi si confronta meglio
                text: !finestra.d || !finestra.d.code ? "" : finestra.d.code.length === 6 ? finestra.d.code.slice(0, 3) + " " + finestra.d.code.slice(3) : finestra.d.code
                color: Core.c.accent
                font.family: Core.car(36, "text"); font.pixelSize: Core.px(36, "text"); font.hintingPreference: Core.nitido(36, "text"); font.letterSpacing: Core.passo(36, "text", "", 4); font.weight: Font.Bold
            }
            Text {
                width: parent.width
                wrapMode: Text.Wrap
                text: !finestra.d ? "" : finestra.d.type === "service" ? Core.tr("ui.bt_r_servizio_aiuto", Core.tr("ui.bt_s_" + (finestra.d.service || "altro")))
                    : Core.tr(({ confirm: "ui.bt_r_conferma_aiuto", display: "ui.bt_r_mostra_aiuto", pin: "ui.bt_r_pin_aiuto", passkey: "ui.bt_r_num_aiuto" })[finestra.d.type] || "ui.bt_r_consenti_aiuto")
                color: Core.c.text
                font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
            }
            CampoTesto {
                id: valore
                visible: finestra.campo
                width: parent.width
                etichetta: Core.tr("ui.bt_r_campo")
                input.maximumLength: finestra.d && finestra.d.type === "passkey" ? 6 : 16
                onModificato: errore = false
                onInvio: finestra.rispondi(true)
            }
            Text {
                width: parent.width
                text: finestra.d ? finestra.d.address : ""
                color: Core.c.dim_text
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }
            Row {
                anchors.right: parent.right
                spacing: 8
                Pulsante { testo: Core.tr(finestra.campo || finestra.soloCodice ? "ui.annulla" : "ui.bt_r_rifiuta"); onPremuto: finestra.rispondi(false) }
                Pulsante {
                    visible: !finestra.soloCodice
                    accento: true
                    testo: !finestra.d ? "" : Core.tr(finestra.campo ? "ui.bt_r_invia" : finestra.d.type === "confirm" ? "ui.bt_r_si" : "ui.bt_r_ok")
                    onPremuto: finestra.rispondi(true)
                }
            }
        }
    }
    Shortcut { sequence: "Escape"; enabled: finestra.visible; onActivated: finestra.rispondi(false) }
}
