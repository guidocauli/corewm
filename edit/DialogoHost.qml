// Core:Edit — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Apri da un host: l'host (quelli di Core:WM, o un nome qualsiasi che ssh
// conosce) e il percorso del file. Il file si legge e si salva via ssh.
import QtQuick

Item {
    id: d
    property bool aperto: false
    signal scelto(string host, string percorso)
    signal chiuso()
    visible: aperto
    z: 80

    function apri(host, percorso) {
        Core.aggiornaHost()
        campoHost.testo = host || Core.ui.last_host || ""
        campoPercorso.testo = percorso || "/etc/"
        aperto = true
        Qt.callLater(() => { (campoHost.testo ? campoPercorso : campoHost).input.forceActiveFocus(); campoPercorso.input.cursorPosition = campoPercorso.testo.length })
        Core.risincronizza()
    }
    function chiudi() { aperto = false; chiuso() }
    function conferma() {
        const h = campoHost.testo.trim(), p = campoPercorso.testo.trim()
        if (!h) { campoHost.input.forceActiveFocus(); return }
        if (!p || /\/$/.test(p)) { campoPercorso.input.forceActiveFocus(); return }
        Core.salvaUi("last_host", h)
        aperto = false
        scelto(h, p)
    }
    readonly property var filtrati: {
        const q = campoHost.testo.trim().toLowerCase()
        return Core.host.filter(h => !q || h.name.toLowerCase().indexOf(q) >= 0 || (h.address || "").toLowerCase().indexOf(q) >= 0).slice(0, 8)
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.7) }
    MouseArea { anchors.fill: parent; onClicked: d.chiudi() }
    Smussato {
        anchors.centerIn: parent
        width: Math.min(520, d.width - 32); height: colonna.implicitHeight + 40
        riempimento: Core.c.panel; linea: Core.c.accent
        onHeightChanged: Core.risincronizza()
        MouseArea { anchors.fill: parent }
        Keys.onEscapePressed: d.chiudi()
        Column {
            id: colonna
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 20 }
            spacing: 12
            Text {
                text: Core.tr("ui.ed_apri_host"); color: Core.c.accent
                font.family: Core.car(16, "titles"); font.pixelSize: Core.px(16, "titles"); font.hintingPreference: Core.nitido(16, "titles"); font.letterSpacing: Core.passo(16, "titles", "", 1); font.weight: Font.Bold
            }
            CampoTesto {
                id: campoHost
                width: parent.width
                etichetta: Core.tr("ui.ed_host")
                onInvio: d.filtrati.length > 0 && !Core.host.some(h => h.name === campoHost.testo.trim()) ? (campoHost.testo = d.filtrati[0].name, campoPercorso.input.forceActiveFocus()) : campoPercorso.input.forceActiveFocus()
                Keys.onEscapePressed: d.chiudi()
            }
            // gli host che corrispondono
            Flow {
                width: parent.width
                spacing: 6
                visible: d.filtrati.length > 0
                Repeater {
                    model: d.filtrati
                    Pulsante {
                        required property var modelData
                        testo: modelData.name; dimensione: 12
                        accento: modelData.name === campoHost.testo.trim()
                        onPremuto: { campoHost.testo = modelData.name; campoPercorso.input.forceActiveFocus() }
                    }
                }
            }
            CampoTesto {
                id: campoPercorso
                width: parent.width
                etichetta: Core.tr("ui.ed_percorso_remoto")
                aiuto: Core.tr("ui.ed_percorso_aiuto")
                onInvio: d.conferma()
                Keys.onEscapePressed: d.chiudi()
            }
            Row {
                anchors.right: parent.right
                spacing: 8
                Pulsante { testo: Core.tr("ui.ed_annulla"); dimensione: 13; onPremuto: d.chiudi() }
                Pulsante { testo: Core.tr("ui.ed_apri"); dimensione: 13; accento: true; onPremuto: d.conferma() }
            }
        }
    }
}
