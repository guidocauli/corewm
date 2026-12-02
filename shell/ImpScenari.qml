// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Gestore degli scenari (Impostazioni → Scenari): salva la disposizione
// attuale delle finestre, avvia, elimina quelli salvati da Core:WM. Quelli
// scritti a mano in scenari.toml si modificano lì.
import QtQuick

Item {
    id: imp
    Component.onCompleted: Core.aggiorna()
    onVisibleChanged: if (visible) Core.aggiorna()

    Column {
        id: nuovo
        width: parent.width
        spacing: 8
        Text {
            text: Core.tr("ui.scenari_salva_attuale")
            color: Core.c.accento
            font.family: Core.fontTitoli; font.pixelSize: 13; font.weight: Font.Bold; font.letterSpacing: 2
        }
        Text {
            width: parent.width; wrapMode: Text.WordWrap
            text: Core.tr("ui.scenari_aiuto")
            color: Core.c.testoTenue
            font.family: Core.fontMono; font.pixelSize: 11
        }
        Row {
            spacing: 8
            CampoTesto {
                id: nome
                width: 280
                etichetta: Core.tr("ui.campo_nome")
                onInvio: salva.premuto()
            }
            Pulsante {
                id: salva
                y: 21
                implicitHeight: 30; dimensione: 12
                accento: nome.testo.trim() !== ""
                testo: Core.tr("ui.scenario_salva")
                onPremuto: if (nome.testo.trim()) { Core.salvaScenario(nome.testo.trim()); nome.testo = "" }
            }
        }
    }

    Rectangle {
        id: sep
        anchors { top: nuovo.bottom; topMargin: 16 }
        width: parent.width; height: 1
        color: Core.c.lineaInattiva
    }

    ListView {
        anchors { top: sep.bottom; topMargin: 10; bottom: parent.bottom; left: parent.left; right: parent.right }
        clip: true
        spacing: 4
        model: Core.scenari
        delegate: Rectangle {
            id: rs
            required property var modelData
            width: ListView.view.width; height: 46
            color: Core.c.superficie
            Icona {
                x: 10; anchors.verticalCenter: parent.verticalCenter
                lato: 22
                source: Core.icona("scenario")
            }
            Column {
                x: 42; anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 42 - azioni.width - 16
                Text {
                    width: parent.width; elide: Text.ElideRight
                    text: rs.modelData.nome + (rs.modelData.descrizione ? "  ·  " + rs.modelData.descrizione : "")
                    color: Core.c.testo
                    font.family: Core.fontMono; font.pixelSize: 13
                }
                Text {
                    width: parent.width; elide: Text.ElideRight
                    text: Core.tr("ui.scenario_passi", (rs.modelData.passi || []).length) + "  ·  "
                          + Core.tr(rs.modelData.locale ? "ui.scenario_locale" : "ui.scenario_da_file")
                    color: Core.c.testoTenue
                    font.family: Core.fontMono; font.pixelSize: 10
                }
            }
            Row {
                id: azioni
                anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                spacing: 4
                Pulsante {
                    implicitHeight: 28; dimensione: 11
                    accento: true
                    testo: Core.tr("ui.avvia")
                    onPremuto: Core.apriScenario(rs.modelData)
                }
                // solo quelli salvati da Core:WM; secondo clic per confermare
                Pulsante {
                    property bool conferma: false
                    visible: !!rs.modelData.locale
                    implicitHeight: 28; dimensione: 11
                    colore: Core.c.critico
                    accento: conferma
                    testo: conferma ? Core.tr("ui.elimina") + "?" : Core.tr("ui.elimina")
                    onPremuto: conferma ? Core.eliminaScenario(rs.modelData.nome) : (conferma = true)
                    Timer { running: parent.conferma; interval: 3000; onTriggered: parent.conferma = false }
                }
            }
        }
    }
    Text {
        visible: Core.scenari.length === 0
        anchors { top: sep.bottom; topMargin: 24 }
        width: parent.width; wrapMode: Text.WordWrap
        text: Core.tr("ui.scenari_vuoto")
        color: Core.c.testoTenue
        font.family: Core.fontMono; font.pixelSize: 12
    }
}
