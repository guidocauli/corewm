// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Mixer delle sorgenti: una striscia con cursore verticale per l'uscita
// predefinita e ogni app che riproduce, poi per l'ingresso e ogni app che
// registra. Le strisce vanno a capo quando il pannello è stretto.
import QtQuick

Flow {
    id: mx
    readonly property var a: Core.audio
    // larghi abbastanza: i due gruppi affiancati
    readonly property bool affiancati: width >= 620
    spacing: 24

    Column {
        width: mx.affiancati ? Math.round((mx.width - 24) * 0.6) : mx.width
        spacing: 10
        Titoletto { width: parent.width; testo: "ui.audio_mixer_uscita"; visible: Core.uscita !== null || mx.a.playback.length > 0 }
        Flow {
            width: parent.width
            spacing: 8
            Striscia { visible: Core.uscita !== null; d: Core.uscita || ({}); tipo: "output"; principale: true }
            Repeater {
                // il numero come modello: a ogni aggiornamento le strisce restano
                // (un cursore trascinato non sparisce sotto il puntatore)
                model: mx.a.playback.length
                Striscia { required property int index; d: mx.a.playback[index] || ({}); tipo: "playback" }
            }
        }
        Text {
            visible: mx.a.playback.length === 0
            text: Core.tr("ui.audio_nessuna_app")
            color: Core.c.dim_text
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        }
    }
    Column {
        width: mx.affiancati ? mx.width - 24 - Math.round((mx.width - 24) * 0.6) : mx.width
        spacing: 10
        Titoletto { width: parent.width; testo: "ui.audio_mixer_ingresso"; visible: Core.ingresso !== null || mx.a.record.length > 0 }
        Flow {
            width: parent.width
            spacing: 8
            Striscia { visible: Core.ingresso !== null; d: Core.ingresso || ({}); tipo: "input"; principale: true }
            Repeater {
                model: mx.a.record.length
                Striscia { required property int index; d: mx.a.record[index] || ({}); tipo: "record" }
            }
        }
    }

    component Striscia: Rectangle {
        id: st
        property var d: ({})
        property string tipo: "playback"
        property bool principale: false
        readonly property bool conDispositivo: !principale && dispositivi.length > 1 && Core.audio.driver !== "alsa"
        readonly property var dispositivi: tipo === "playback" ? Core.audio.outputs : tipo === "record" ? Core.audio.inputs : []
        readonly property string id: principale ? "@default" : String(d.id || "")
        width: 88
        height: contenuto.implicitHeight + 14
        color: Core.alfa(Core.c.surface, 0.7)
        border.width: 1
        border.color: principale ? Core.alfa(Core.c.accent, 0.6) : Core.c.inactive_line
        Column {
            id: contenuto
            x: 6; y: 8
            width: parent.width - 12
            spacing: 4
            Item {
                width: parent.width; height: 24
                Icona {
                    id: iconaApp
                    visible: !st.principale && source != ""
                    anchors.centerIn: parent
                    lato: 24
                    source: {
                        if (st.principale) return ""
                        const e = (st.d.icon ? Core.app(st.d.icon) : null) || (st.d.app ? Core.app(st.d.app) : null)
                        return e ? Core.iconaApp(e) : (st.d.icon ? Core.iconaPerNome(st.d.icon) : "")
                    }
                }
                Altoparlante {
                    visible: !iconaApp.visible
                    anchors.centerIn: parent
                    lato: 22
                    microfono: st.tipo === "input" || st.tipo === "record"
                    muto: !!st.d.mute
                    colore: st.principale ? Core.c.accent : Core.c.dim_text
                }
            }
            // due righe fisse: le strisce restano allineate
            Item {
                width: parent.width; height: Core.alto(30)
                clip: true
                Column {
                    width: parent.width
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: st.principale ? Core.tr(st.tipo === "output" ? "ui.audio_uscita_breve" : "ui.audio_ingresso_breve") : st.d.app || ""
                        color: Core.c.text
                        font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
                    }
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: st.principale ? st.d.description || "" : st.d.title && st.d.title !== st.d.app ? st.d.title : ""
                        color: Core.c.dim_text
                        font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                    }
                }
            }
            Fader {
                id: fader
                width: parent.width; height: 150
                massimo: Core.audioMax
                soglia: Core.audioMax > 100 ? 100 : NaN
                passo: Core.audioPasso
                muto: !!st.d.mute
                valore: st.d.volume || 0
                onCambiato: v => Core.audioVolume(st.tipo, st.id, v)
                onFinito: v => Core.audioVolume(st.tipo, st.id, v)
                Accessible.name: st.principale ? st.d.description || "" : st.d.app || ""
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: Math.round(fader.mostrato) + "%"
                color: st.d.mute ? Core.c.dim_text : fader.mostrato > 100 ? Core.c.critical : Core.c.accent
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
            Pulsante {
                width: parent.width; height: Core.alto(22)
                dimensione: 11
                contorno: !st.d.mute
                accento: !!st.d.mute
                colore: Core.c.critical
                testo: Core.tr("ui.audio_muto_breve")
                onPremuto: Core.audioMuto(st.tipo, st.id)
            }
            // su quale dispositivo va (se ce n'è più d'uno)
            Tendina {
                width: parent.width
                larghezzaElenco: 260
                visible: st.conDispositivo
                valore: st.d.device || ""
                vuoto: Core.tr(st.tipo === "record" ? "ui.audio_monitor" : "ui.audio_nessuno")
                voci: st.dispositivi.map(x => ({ id: x.id, text: x.description }))
                onScelto: v => { if (v !== st.d.device) Core.audioSposta(st.tipo, st.d.id, v) }
            }
        }
    }
}
