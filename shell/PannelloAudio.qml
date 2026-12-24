// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Mixer: uscite e ingressi (volume, muto, predefinito, porta), app in
// riproduzione e in registrazione (volume, muto, dispositivo), profili delle
// schede e lettori multimediali (MPRIS). I dati arrivano da Core.audio
// (corewmctl audio status --follow), i comandi partono con corewmctl audio.
import QtQuick
import Quickshell

Item {
    id: pannello
    readonly property var a: Core.audio
    readonly property bool senzaServer: a.server === ""

    Text {
        visible: pannello.senzaServer
        anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 8 }
        wrapMode: Text.Wrap
        // con il motivo dato da corewmctl (comando mancante, errore del server)
        text: Core.tr("ui.audio_nessun_server_aiuto") + (pannello.a.error ? "\n\n" + pannello.a.error : "")
        color: Core.c.dim_text
        font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
    }

    Flickable {
        BarraScorrimento {}
        id: scorri
        visible: !pannello.senzaServer
        anchors.fill: parent
        contentHeight: colonna.implicitHeight + 10
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: colonna
            // lo spazio della barra di scorrimento: non copre valori e pulsanti
            width: scorri.width - 14
            spacing: 10

            Text {
                width: parent.width
                horizontalAlignment: Text.AlignRight
                text: ({ pipewire: "PipeWire", pulseaudio: "PulseAudio", alsa: "ALSA" })[pannello.a.server] + " · " + pannello.a.driver
                color: Core.c.dim_text
                font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
            }

            Titoletto { width: parent.width; testo: "ui.audio_uscite"; visible: pannello.a.outputs.length > 0 }
            Repeater {
                // il numero come modello: a ogni aggiornamento le righe restano
                // (un cursore trascinato non sparisce sotto il puntatore)
                model: pannello.a.outputs.length
                Dispositivo { required property int index; width: colonna.width; d: pannello.a.outputs[index] || ({}); tipo: "output" }
            }
            Titoletto { width: parent.width; testo: "ui.audio_ingressi"; visible: pannello.a.inputs.length > 0 }
            Repeater {
                // il numero come modello: a ogni aggiornamento le righe restano
                // (un cursore trascinato non sparisce sotto il puntatore)
                model: pannello.a.inputs.length
                Dispositivo { required property int index; width: colonna.width; d: pannello.a.inputs[index] || ({}); tipo: "input" }
            }
            Titoletto { width: parent.width; testo: "ui.audio_riproduzione"; visible: pannello.a.playback.length > 0 }
            Repeater {
                // il numero come modello: a ogni aggiornamento le righe restano
                // (un cursore trascinato non sparisce sotto il puntatore)
                model: pannello.a.playback.length
                Flusso { required property int index; width: colonna.width; s: pannello.a.playback[index] || ({}); tipo: "playback" }
            }
            Titoletto { width: parent.width; testo: "ui.audio_registrazione"; visible: pannello.a.record.length > 0 }
            Repeater {
                // il numero come modello: a ogni aggiornamento le righe restano
                // (un cursore trascinato non sparisce sotto il puntatore)
                model: pannello.a.record.length
                Flusso { required property int index; width: colonna.width; s: pannello.a.record[index] || ({}); tipo: "record" }
            }
            Titoletto { width: parent.width; testo: "ui.audio_schede"; visible: pannello.a.cards.length > 0 }
            Repeater {
                model: pannello.a.cards.length
                Column {
                    id: scheda
                    required property int index
                    readonly property var modelData: pannello.a.cards[index] || ({ profiles: [] })
                    width: colonna.width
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
            // lettori multimediali: il modulo MPRIS può mancare in Quickshell
            Loader {
                width: colonna.width
                source: "Lettori.qml"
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

    // --- il flusso di un'app -----------------------------------------------
    component Flusso: Column {
        id: fl
        property var s: ({})
        property string tipo: "playback"
        readonly property var dispositivi: tipo === "playback" ? Core.audio.outputs : Core.audio.inputs
        spacing: 2
        Item {
            width: fl.width
            height: 28
            Icona {
                id: iconaApp
                anchors.verticalCenter: parent.verticalCenter
                lato: 20
                source: {
                    const e = (fl.s.icon ? Core.app(fl.s.icon) : null) || (fl.s.app ? Core.app(fl.s.app) : null)
                    return e ? Core.iconaApp(e) : (fl.s.icon ? Core.iconaPerNome(fl.s.icon) : "")
                }
            }
            Altoparlante {
                anchors.verticalCenter: parent.verticalCenter
                visible: !iconaApp.visible
                lato: 18
                microfono: fl.tipo === "record"
                colore: Core.c.dim_text
            }
            Column {
                anchors { left: parent.left; leftMargin: 28; right: muto.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                Text {
                    width: parent.width
                    elide: Text.ElideRight
                    text: fl.s.app
                    color: Core.c.text
                    font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                }
                Text {
                    width: parent.width
                    visible: !!fl.s.title && fl.s.title !== fl.s.app
                    elide: Text.ElideRight
                    text: fl.s.title || ""
                    color: Core.c.dim_text
                    font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
                }
            }
            Pulsante {
                id: muto
                anchors { right: perc2.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                implicitHeight: Core.alto(20)
                dimensione: 11
                contorno: !fl.s.mute
                accento: fl.s.mute
                colore: Core.c.critical
                testo: Core.tr("ui.audio_muto_breve")
                onPremuto: Core.audioMuto(fl.tipo, fl.s.id)
            }
            Text {
                id: perc2
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                width: 40
                horizontalAlignment: Text.AlignRight
                text: fl.s.volume + "%"
                color: fl.s.mute ? Core.c.dim_text : Core.c.accent
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
        }
        Livello {
            width: fl.width
            valore: fl.s.volume
            muto: fl.s.mute
            onCambiato: v => Core.audioVolume(fl.tipo, fl.s.id, v)
        }
        // su quale dispositivo va (se ce n'è più d'uno)
        Tendina {
            width: fl.width
            visible: fl.dispositivi.length > 1 && Core.audio.driver !== "alsa"
            valore: fl.s.device
            vuoto: Core.tr(fl.tipo === "record" ? "ui.audio_monitor" : "ui.audio_nessuno")
            voci: fl.dispositivi.map(d => ({ id: d.id, text: d.description }))
            onScelto: v => { if (v !== fl.s.device) Core.audioSposta(fl.tipo, fl.s.id, v) }
        }
    }
}
