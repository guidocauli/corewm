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
            color: Core.c.accent
            font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles", "", 2); font.weight: Font.Bold
        }
        Text {
            width: parent.width; wrapMode: Text.WordWrap
            text: Core.tr("ui.scenari_aiuto")
            color: Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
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
                implicitHeight: Core.alto(30); dimensione: 12
                accento: nome.testo.trim() !== ""
                testo: Core.tr("ui.scenario_salva")
                onPremuto: if (nome.testo.trim()) { Core.salvaScenario(nome.testo.trim()); nome.testo = "" }
            }
            Pulsante {
                y: 21
                implicitHeight: Core.alto(30); dimensione: 12
                contorno: true
                testo: Core.tr("ui.scenari_editor")
                onPremuto: Core.apriMonarch("scenarios")
            }
        }
    }

    Rectangle {
        id: sep
        anchors { top: nuovo.bottom; topMargin: 16 }
        width: parent.width; height: 1
        color: Core.c.inactive_line
    }

    ListView {
        BarraScorrimento {}
        anchors { top: sep.bottom; topMargin: 10; bottom: parent.bottom; left: parent.left; right: parent.right }
        clip: true
        spacing: 4
        model: Core.scenari
        delegate: Rectangle {
            id: rs
            required property var modelData
            width: ListView.view.width; height: Core.alto(46)
            color: Core.c.surface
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
                    text: rs.modelData.name + (rs.modelData.description ? "  ·  " + rs.modelData.description : "")
                    color: Core.c.text
                    font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
                }
                Text {
                    width: parent.width; elide: Text.ElideRight
                    text: Core.tr("ui.scenario_passi", (rs.modelData.steps || []).length) + "  ·  "
                          + Core.tr(rs.modelData.local ? "ui.scenario_locale" : "ui.scenario_da_file")
                    color: Core.c.dim_text
                    font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                }
            }
            Row {
                id: azioni
                anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                spacing: 4
                Pulsante {
                    implicitHeight: Core.alto(28); dimensione: 11
                    accento: true
                    testo: Core.tr("ui.avvia")
                    onPremuto: Core.apriScenario(rs.modelData)
                }
                // solo quelli salvati da Core:WM; secondo clic per confermare
                Pulsante {
                    property bool conferma: false
                    visible: !!rs.modelData.local
                    implicitHeight: Core.alto(28); dimensione: 11
                    colore: Core.c.critical
                    accento: conferma
                    testo: conferma ? Core.tr("ui.elimina") + "?" : Core.tr("ui.elimina")
                    onPremuto: conferma ? Core.eliminaScenario(rs.modelData.name) : (conferma = true)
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
        color: Core.c.dim_text
        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
    }
}
