// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Profili audio: uscita, ingresso, volumi, porte, profili delle schede ed
// equalizzatore salvati con un nome e richiamati insieme (corewmctl audio
// profile-…). Uno può applicarsi da solo quando si collega la sua uscita.
import QtQuick

Column {
    id: pf
    readonly property var profili: Core.audioImp.profiles
    property string rinomina: ""         // profilo che si sta rinominando
    property string elimina: ""          // in attesa di conferma
    spacing: 10

    // il profilo che corrisponde a com'è adesso l'audio (volumi a parte)
    function attuale(p) {
        const stesso = (e, d) => !e || (d !== null && d.name === e.name)
        const q = Core.audioImp.eq
        return stesso(p.output, Core.uscita) && stesso(p.input, Core.ingresso) && p.eq.enabled === q.enabled
            && (!q.enabled || JSON.stringify(p.eq.gains) === JSON.stringify(q.gains))
    }
    function descrizione(p) {
        const v = []
        if (p.output) v.push(p.output.description + " " + (p.output.mute ? Core.tr("ui.audio_muto_breve") : p.output.volume + "%"))
        if (p.input) v.push(p.input.description + " " + (p.input.mute ? Core.tr("ui.audio_muto_breve") : p.input.volume + "%"))
        if (p.eq.enabled) {
            const c = Core.audioImp.presets.find(x => x.id === p.eq.preset)
            v.push(Core.tr("ui.eq_breve") + " " + (c ? (c.builtin ? Core.tr("ui.eq_" + c.id) : c.id) : Core.tr("ui.eq_personalizzata")))
        }
        return v.join(" · ")
    }
    function salva() {
        const n = nuovo.testo.trim()
        if (!n || profili.some(p => p.name === n)) { nuovo.errore = true; return }
        Core.audioFai(["audio", "profile-save", n], false)
        nuovo.testo = ""
    }

    Titoletto { width: pf.width; testo: "ui.audio_profili" }
    Text {
        width: pf.width
        wrapMode: Text.WordWrap
        text: Core.tr("ui.audio_profili_aiuto")
        color: Core.c.dim_text
        font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
    }
    Row {
        width: pf.width
        spacing: 6
        CampoTesto {
            id: nuovo
            width: pf.width - salvaNuovo.width - 6
            mono: false
            input.maximumLength: 40
            onInvio: pf.salva()
            Text {
                parent: nuovo.input
                visible: !nuovo.testo
                anchors.verticalCenter: parent.verticalCenter
                text: Core.tr("ui.audio_profilo_nome")
                color: Core.c.dim_text
                font: nuovo.input.font
            }
        }
        Pulsante { id: salvaNuovo; height: Core.alto(34); dimensione: 12; accento: nuovo.testo.trim() !== ""; contorno: !accento; testo: Core.tr("ui.audio_salva"); onPremuto: pf.salva() }
    }

    Repeater {
        model: pf.profili
        Rectangle {
            id: sch
            required property var modelData
            readonly property string nome: modelData.name
            readonly property bool attivo: (Core.audio, pf.attuale(modelData))
            width: pf.width
            height: corpo.implicitHeight + 20
            color: attivo ? Core.alfa(Core.c.accent, 0.1) : Core.alfa(Core.c.surface, 0.7)
            border.width: 1
            border.color: attivo ? Core.c.accent : Core.c.inactive_line
            Column {
                id: corpo
                x: 12; y: 10
                width: parent.width - 24
                spacing: 6
                Text {
                    visible: pf.rinomina !== sch.nome
                    width: parent.width
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: sch.nome
                    color: sch.attivo ? Core.c.accent : Core.c.text
                    font.family: Core.car(14, "titles"); font.pixelSize: Core.px(14, "titles"); font.hintingPreference: Core.nitido(14, "titles"); font.letterSpacing: Core.passo(14, "titles"); font.weight: Font.DemiBold
                }
                CampoTesto {
                    id: campoNome
                    visible: pf.rinomina === sch.nome
                    width: parent.width
                    mono: false
                    input.maximumLength: 40
                    input.Keys.onShortcutOverride: e => { e.accepted = e.key === Qt.Key_Escape }
                    input.Keys.onEscapePressed: pf.rinomina = ""
                    onVisibleChanged: if (visible) { testo = sch.nome; input.forceActiveFocus(); input.selectAll() }
                    onInvio: {
                        const n = testo.trim()
                        if (!n || (n !== sch.nome && pf.profili.some(p => p.name === n))) { errore = true; return }
                        pf.rinomina = ""
                        if (n !== sch.nome) Core.audioFai(["audio", "profile-rename", sch.nome, n], false)
                    }
                }
                Text {
                    width: parent.width
                    wrapMode: Text.WordWrap
                    textFormat: Text.PlainText
                    text: pf.descrizione(sch.modelData)
                    color: Core.c.dim_text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
                Flow {
                    width: parent.width
                    spacing: 6
                    Pulsante {
                        implicitHeight: Core.alto(24); dimensione: 11; accento: true
                        testo: Core.tr("ui.audio_applica")
                        onPremuto: Core.audioFai(["audio", "profile-apply", sch.nome], false)
                    }
                    Pulsante {
                        implicitHeight: Core.alto(24); dimensione: 11; contorno: true
                        testo: Core.tr("ui.audio_aggiorna")
                        onPremuto: Core.audioFai(["audio", "profile-save", sch.nome], false)
                    }
                    Pulsante {
                        implicitHeight: Core.alto(24); dimensione: 11; contorno: true
                        testo: Core.tr("ui.audio_rinomina")
                        onPremuto: { pf.elimina = ""; pf.rinomina = pf.rinomina === sch.nome ? "" : sch.nome }
                    }
                    Pulsante {
                        readonly property bool conferma: pf.elimina === sch.nome
                        implicitHeight: Core.alto(24); dimensione: 11; contorno: !conferma; accento: conferma
                        colore: Core.c.critical
                        testo: Core.tr(conferma ? "ui.audio_conferma" : "ui.audio_elimina")
                        onPremuto: {
                            pf.rinomina = ""
                            if (conferma) { pf.elimina = ""; Core.audioFai(["audio", "profile-delete", sch.nome], false) }
                            else pf.elimina = sch.nome
                        }
                    }
                    Pulsante {
                        visible: !!sch.modelData.output
                        implicitHeight: Core.alto(24); dimensione: 11
                        accento: sch.modelData.auto; contorno: !sch.modelData.auto
                        testo: Core.tr("ui.audio_profilo_auto")
                        onPremuto: Core.audioFai(["audio", "profile-auto", sch.nome, sch.modelData.auto ? "off" : "on"], false)
                    }
                }
                Text {
                    visible: sch.modelData.auto && !!sch.modelData.output
                    width: parent.width
                    wrapMode: Text.WordWrap
                    text: sch.modelData.output ? Core.tr("ui.audio_profilo_auto_aiuto", sch.modelData.output.description) : ""
                    color: Core.c.accent
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
            }
        }
    }
}
