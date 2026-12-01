// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Opzioni contestuali di un host: ambiente, tipo, scopo, colore, gruppo,
// note, manutenzione. Si apre dal pannello Host (clic destro, OPZIONI) o
// sulla finestra attiva (Super+O). Salva in hosts.local.toml.
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: opzioni
    visible: Core.opzioniAperte && Core.hostOpzioni !== null
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: Core.alfa(Core.c.fondo, 0.6)
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "corewm-opzioni"

    property var h: Core.hostOpzioni || ({})
    property string ambiente: ""
    property bool manutenzione: false

    readonly property var campiTesto: [
        { id: "tipo",   chiave: "ui.campo_tipo" },
        { id: "scopo",  chiave: "ui.campo_scopo" },
        { id: "colore", chiave: "ui.campo_colore" },
        { id: "gruppo", chiave: "ui.campo_gruppo" },
        { id: "note",   chiave: "ui.campo_note" }
    ]

    // Lo stato si carica quando cambia l'host, prima che la finestra compaia:
    // le forme impostate nello stesso istante in cui la finestra diventa
    // visibile non venivano ridisegnate.
    function carica() {
        ambiente = h.ambiente || ""
        manutenzione = !!h.manutenzione
        for (let i = 0; i < campi.count; i++) campi.itemAt(i).carica()
    }
    onHChanged: carica()
    onVisibleChanged: if (visible) { campi.itemAt(0).dentro.forceActiveFocus(); Core.risincronizza() }

    function chiudi() { Core.opzioniAperte = false }

    function salva() {
        const valori = { ambiente: ambiente, manutenzione: manutenzione ? "on" : "off" }
        for (let i = 0; i < campi.count; i++) {
            const c = campi.itemAt(i)
            valori[c.modelData.id] = c.dentro.text.trim()
        }
        if (valori.colore && !/^#[0-9a-fA-F]{6}$/.test(valori.colore)) {
            campi.itemAt(2).errore = true
            return
        }
        Core.salvaHost(h.nome, valori)
        chiudi()
    }

    MouseArea { anchors.fill: parent; onClicked: opzioni.chiudi() }

    Smussato {
        width: 480
        height: modulo.implicitHeight + 70
        anchors.centerIn: parent
        riempimento: Core.c.fondo
        linea: Core.coloreHost(Object.assign({}, opzioni.h, { stato: opzioni.manutenzione ? "manutenzione" : opzioni.ambiente }))
        MouseArea { anchors.fill: parent }  // i clic qui non chiudono

        Etichetta {
            x: 1; y: 1
            testo: (opzioni.h.nome || "") + " · " + Core.tr("ui.host_opzioni")
        }

        Column {
            id: modulo
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 20; topMargin: 44 }
            spacing: 12

            // ambiente
            Column {
                spacing: 6
                Text {
                    text: Core.tr("ui.campo_ambiente")
                    color: Core.c.testoTenue
                    font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
                }
                Row {
                    spacing: 6
                    Repeater {
                        model: [["produzione", "ui.legenda_produzione"], ["test", "ui.legenda_test"], ["", "ui.ambiente_nessuno"]]
                        Pulsante {
                            required property var modelData
                            testo: Core.tr(modelData[1])
                            colore: modelData[0] === "" ? Core.c.testoTenue : Core.coloreHost({ stato: modelData[0] })
                            accento: opzioni.ambiente === modelData[0]
                            onPremuto: opzioni.ambiente = modelData[0]
                        }
                    }
                }
                Pulsante {
                    testo: Core.tr("ui.host_manutenzione")
                    colore: Core.c.manutenzione
                    accento: opzioni.manutenzione
                    onPremuto: opzioni.manutenzione = !opzioni.manutenzione
                }
            }

            Repeater {
                id: campi
                model: opzioni.campiTesto
                Column {
                    id: campo
                    required property var modelData
                    property alias dentro: input
                    property bool errore: false
                    function carica() { input.text = opzioni.h[modelData.id] || ""; errore = false }
                    width: modulo.width
                    spacing: 6
                    Text {
                        text: Core.tr(campo.modelData.chiave)
                        color: campo.errore ? Core.c.critico : Core.c.testoTenue
                        font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
                    }
                    Smussato {
                        width: parent.width; height: 34; smusso: 7
                        riempimento: Core.c.superficie
                        linea: campo.errore ? Core.c.critico : (input.activeFocus ? Core.c.accento : Core.c.lineaInattiva)
                        TextInput {
                            id: input
                            anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                            verticalAlignment: TextInput.AlignVCenter
                            color: Core.c.testo
                            font.family: Core.fontMono; font.pixelSize: 13
                            clip: true
                            activeFocusOnTab: true
                            onTextChanged: campo.errore = false
                            Keys.onReturnPressed: opzioni.salva()
                            Keys.onEscapePressed: opzioni.chiudi()
                        }
                    }
                }
            }

            Row {
                spacing: 8
                Pulsante { testo: Core.tr("ui.salva"); accento: true; onPremuto: opzioni.salva() }
                Pulsante { testo: Core.tr("ui.annulla"); onPremuto: opzioni.chiudi() }
            }
        }
    }
}
