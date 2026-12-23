// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Audio: server rilevato, passo del volume, volume massimo,
// indicatore a schermo ([audio] in corewm.toml). Dispositivi e app sono nel
// mixer (linguetta Audio).
import QtQuick

Flickable {
    BarraScorrimento { fuori: 8 }
    onContentYChanged: Core.segnaScorrimento()
    id: imp
    contentHeight: col.implicitHeight
    clip: true

    Column {
        id: col
        width: parent.width
        spacing: 14

        Titoletto { width: col.width; testo: "ui.audio_server" }
        Text {
            width: col.width
            wrapMode: Text.WordWrap
            color: Core.c.text
            font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
            text: Core.audio.server === "" ? Core.tr("ui.audio_nessun_server_aiuto") + (Core.audio.error ? "\n" + Core.audio.error : "")
                : Core.tr("ui.audio_server_attivo", ({ pipewire: "PipeWire", pulseaudio: "PulseAudio", alsa: "ALSA" })[Core.audio.server],
                          Core.audio.driver, Core.audio.outputs.length, Core.audio.inputs.length)
        }
        Pulsante {
            implicitHeight: Core.alto(28)
            testo: Core.tr("ui.audio_apri_mixer")
            onPremuto: { Core.impostazioniAperte = false; Core.linguetta = "audio" }
        }

        Titoletto { width: col.width; testo: "ui.audio_volume" }
        Cursore {
            width: col.width
            chiave: "audio.step"; etichetta: "ui.audio_passo"; aiuto: "ui.audio_passo_aiuto"; predefinito: "5"
            minimo: 1; massimo: 25; passo: 1; unita: "%"
        }
        Scelta {
            width: col.width
            chiave: "audio.max"; etichetta: "ui.audio_massimo"; aiuto: "ui.audio_massimo_aiuto"; predefinito: "100"
            valori: [{ id: "100", text: "100%" }, { id: "150", text: "150%" }]
        }
        Scelta {
            width: col.width
            chiave: "audio.osd"; etichetta: "ui.audio_osd"; aiuto: "ui.audio_osd_aiuto"; predefinito: "true"
            valori: [{ id: "true", text: "ui.attivo" }, { id: "false", text: "ui.disattivo" }]
        }
    }
}
