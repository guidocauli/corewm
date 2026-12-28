// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Dispositivi: uscite e ingressi (volume, muto, predefinito, porta) e
// profili delle schede.
import QtQuick

Column {
    id: dvs
    readonly property var a: Core.audio
    spacing: 10

    Titoletto { width: parent.width; testo: "ui.audio_uscite"; visible: dvs.a.outputs.length > 0 }
    Repeater {
        // il numero come modello: a ogni aggiornamento le righe restano
        // (un cursore trascinato non sparisce sotto il puntatore)
        model: dvs.a.outputs.length
        Dispositivo { required property int index; width: dvs.width; d: dvs.a.outputs[index] || ({}); tipo: "output" }
    }
    Titoletto { width: parent.width; testo: "ui.audio_ingressi"; visible: dvs.a.inputs.length > 0 }
    Repeater {
        // il numero come modello: a ogni aggiornamento le righe restano
        // (un cursore trascinato non sparisce sotto il puntatore)
        model: dvs.a.inputs.length
        Dispositivo { required property int index; width: dvs.width; d: dvs.a.inputs[index] || ({}); tipo: "input" }
    }
    Titoletto { width: parent.width; testo: "ui.audio_schede"; visible: dvs.a.cards.length > 0 }
    Repeater {
        model: dvs.a.cards.length
        Column {
            id: scheda
            required property int index
            readonly property var modelData: dvs.a.cards[index] || ({ profiles: [] })
            width: dvs.width
            spacing: 4
            Text {
                width: parent.width
                elide: Text.ElideRight
                text: scheda.modelData.description
                color: Core.c.text
                font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
            }
            Tendina {
                width: parent.width
                valore: scheda.modelData.profile
                voci: scheda.modelData.profiles.map(p => ({ id: p.name, text: p.description,
                    dettaglio: p.available ? "" : Core.tr("ui.audio_non_disponibile") }))
                onScelto: v => { if (v !== scheda.modelData.profile) Core.audioProfilo(scheda.modelData.id, v) }
            }
        }
    }

    // --- un'uscita o un ingresso ---------------------------------------------
    component Dispositivo: Column {
        id: dv
        property var d: ({})
        property string tipo: "output"
        spacing: 2
        Item {
            width: dv.width
            height: Core.alto(26)
            Altoparlante {
                id: icona
                anchors.verticalCenter: parent.verticalCenter
                lato: 18
                microfono: dv.tipo === "input"
                muto: dv.d.mute
                livello: dv.d.volume === 0 ? 0 : dv.d.volume < 34 ? 1 : dv.d.volume < 67 ? 2 : 3
                colore: dv.d.default ? Core.c.accent : Core.c.dim_text
                MouseArea {
                    anchors { fill: parent; margins: -4 }
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Core.audioMuto(dv.tipo, dv.d.id)
                }
            }
            Text {
                anchors { left: icona.right; leftMargin: 8; right: predef.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                elide: Text.ElideRight
                text: dv.d.description
                color: dv.d.default ? Core.c.text : Core.c.dim_text
                font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                font.weight: dv.d.default ? Font.DemiBold : Font.Normal
            }
            Pulsante {
                id: predef
                anchors { right: perc.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                implicitHeight: Core.alto(20)
                dimensione: 11
                contorno: !dv.d.default
                accento: dv.d.default
                testo: Core.tr("ui.audio_predefinito")
                visible: Core.audio.driver !== "alsa"
                onPremuto: if (!dv.d.default) Core.audioPredefinito(dv.tipo, dv.d.id)
            }
            Text {
                id: perc
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                width: 40
                horizontalAlignment: Text.AlignRight
                text: dv.d.mute ? Core.tr("ui.audio_muto_breve") : dv.d.volume + "%"
                color: dv.d.mute ? Core.c.critical : dv.d.volume > 100 ? Core.c.critical : Core.c.accent
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
        }
        Livello {
            width: dv.width
            valore: dv.d.volume
            muto: dv.d.mute
            onCambiato: v => Core.audioVolume(dv.tipo, dv.d.id, v)
        }
        // porte (cuffie, altoparlanti, linea…) se ce n'è più d'una
        Flow {
            width: dv.width
            spacing: 6
            visible: (dv.d.ports || []).length > 1
            Repeater {
                model: (dv.d.ports || []).length
                Pulsante {
                    required property int index
                    readonly property var modelData: dv.d.ports[index] || ({})
                    implicitHeight: Core.alto(20)
                    dimensione: 11
                    contorno: modelData.name !== dv.d.port
                    accento: modelData.name === dv.d.port
                    opacity: modelData.available ? 1 : 0.5
                    testo: modelData.description
                    onPremuto: if (modelData.name !== dv.d.port) Core.audioPorta(dv.tipo, dv.d.id, modelData.name)
                }
            }
        }
    }
}
