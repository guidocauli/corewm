// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Equalizzatore (corewmctl audio eq): dieci bande con la curva risultante
// dietro ai cursori, curve di serie e salvate, preamplificatore automatico.
// Mentre si trascina cambia solo il suono; al rilascio si salva.
import QtQuick
import QtQuick.Shapes
import "Curva.js" as Curva

Column {
    id: eq
    readonly property var imp: Core.audioImp
    readonly property var dati: imp.eq
    readonly property var bande: imp.bands
    property var modifica: null          // guadagni durante una modifica
    readonly property var guadagni: modifica || dati.gains
    property real preModifica: NaN
    readonly property real pre: dati.auto ? Curva.preamplificatore(guadagni, bande) : isNaN(preModifica) ? dati.preamp : preModifica
    readonly property bool disponibile: imp.supported
    readonly property bool acceso: dati.enabled && disponibile
    readonly property var scelta: imp.presets.find(p => p.id === dati.preset) || null
    property string campo: ""            // "save" o "rename": il nome da scrivere
    property bool conferma: false        // eliminazione
    onImpChanged: { modifica = null; preModifica = NaN }
    spacing: 10

    function nomePreset(p) { return p.builtin ? Core.tr("ui.eq_" + p.id) : p.id }
    function argomenti(azione, g, auto, p) {
        return ["audio", "eq", azione, g.map(x => x.toFixed(1)).join(","), "--preamp", auto ? "auto" : p.toFixed(1)]
    }
    function muovi(i, v, fine) {
        const g = guadagni.slice()
        g[i] = v
        modifica = g
        if (fine) Core.audioFai(argomenti("set", g, dati.auto, pre), false)
        else if (acceso) Core.audioFai(argomenti("live", g, dati.auto, pre), true)
    }
    function muoviPre(v, fine) {
        preModifica = v
        if (fine) Core.audioFai(argomenti("set", guadagni, false, v), false)
        else if (acceso) Core.audioFai(argomenti("live", guadagni, false, v), true)
    }
    function invia() {
        const n = nome.testo.trim()
        if (!n) { nome.errore = true; return }
        Core.audioFai(campo === "save" ? ["audio", "eq", "save", n] : ["audio", "eq", "rename", dati.preset, n], false)
        campo = ""
    }

    component Scritta: Text {
        property int corpo: 11
        textFormat: Text.PlainText
        color: Core.c.dim_text
        font.family: Core.car(corpo, "text"); font.pixelSize: Core.px(corpo, "text"); font.hintingPreference: Core.nitido(corpo, "text"); font.letterSpacing: Core.passo(corpo, "text")
    }

    Titoletto { width: eq.width; testo: "ui.eq_titolo" }
    Scritta {
        visible: !eq.disponibile
        width: eq.width
        corpo: 13
        wrapMode: Text.WordWrap
        text: Core.tr("ui.eq_non_disponibile") + (eq.imp.reason ? "\n" + eq.imp.reason : "")
    }
    Item {
        width: eq.width
        height: Core.alto(34)
        enabled: eq.disponibile
        opacity: enabled ? 1 : 0.45
        Pulsante {
            id: interruttore
            width: 104; height: parent.height
            dimensione: 12
            accento: eq.acceso
            contorno: !eq.acceso
            testo: Core.tr(eq.acceso ? "ui.attivo" : "ui.disattivo")
            onPremuto: Core.audioFai(["audio", "eq", eq.acceso ? "off" : "on"], false)
        }
        Tendina {
            anchors { left: interruttore.right; leftMargin: 8; right: parent.right }
            valore: eq.modifica ? "" : eq.dati.preset
            vuoto: Core.tr("ui.eq_personalizzata")
            voci: eq.imp.presets.map(p => ({ id: p.id, text: eq.nomePreset(p), dettaglio: p.builtin ? "" : Core.tr("ui.eq_salvata") }))
            onScelto: v => { eq.campo = ""; eq.conferma = false; Core.audioFai(["audio", "eq", "preset", v], false) }
        }
    }

    // --- curva e cursori: la colonna di ogni banda è larga un'ottava, quindi i
    // cursori cadono sulla loro frequenza della curva
    Item {
        id: quadro
        width: eq.width
        height: eq.width > 560 ? 290 : 230
        enabled: eq.disponibile
        readonly property real larghezzaPre: 40
        readonly property real colonna: (width - larghezzaPre - 10) / Math.max(1, eq.bande.length)
        readonly property real alto: height - 40         // cursori, tra le due scritte
        Rectangle {
            id: grafico
            x: quadro.larghezzaPre + 10; y: 20
            width: parent.width - x; height: quadro.alto
            color: Core.alfa(Core.c.surface, 0.6)
            border.width: 1; border.color: Core.c.inactive_line
            clip: true
            // 0, ±6 dB; i cursori hanno 8 px sopra e sotto
            function yDi(db) { return 8 + (height - 16) * (1 - (db + eq.imp.max) / (2 * eq.imp.max)) }
            Repeater {
                model: [6, 0, -6]
                Rectangle {
                    required property int modelData
                    y: Math.round(grafico.yDi(modelData)); width: grafico.width; height: 1
                    color: Core.alfa(Core.c.dim_text, modelData === 0 ? 0.45 : 0.16)
                }
            }
            Shape {
                id: curva
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                opacity: eq.acceso ? 1 : 0.45
                // punti della curva, da mezza ottava prima della prima banda
                readonly property var punti: {
                    const l = [], n = 96, b = eq.bande.length
                    for (let i = 0; i <= n; i++) {
                        const hz = Math.min(23000, eq.bande[0] * Math.pow(2, i / n * b - 0.5))
                        l.push(Qt.point(grafico.width * i / n, grafico.yDi(Curva.risposta(eq.guadagni, eq.bande, hz))))
                    }
                    return l
                }
                ShapePath {
                    strokeColor: "transparent"; strokeWidth: 0
                    fillColor: Core.alfa(Core.c.accent, 0.12)
                    PathPolyline {
                        path: [Qt.point(0, grafico.yDi(0))].concat(curva.punti).concat([Qt.point(grafico.width, grafico.yDi(0)), Qt.point(0, grafico.yDi(0))])
                    }
                }
                ShapePath {
                    strokeColor: Core.c.accent; strokeWidth: 1.6
                    fillColor: "transparent"; joinStyle: ShapePath.RoundJoin
                    PathPolyline { path: curva.punti }
                }
            }
        }
        // preamplificatore
        Scritta {
            corpo: 10
            width: quadro.larghezzaPre; height: 18
            horizontalAlignment: Text.AlignHCenter
            text: (eq.pre > 0 ? "+" : "") + eq.pre.toFixed(1)
            color: !eq.dati.auto && eq.pre > 0 ? Core.c.critical : Core.c.accent
        }
        Fader {
            y: 20; width: quadro.larghezzaPre; height: quadro.alto
            enabled: !eq.dati.auto
            minimo: -eq.imp.max; massimo: eq.imp.max; zero: 0; iniziale: 0; soglia: 0
            precisione: 0.1; passo: 0.5
            muto: !eq.acceso
            valore: eq.pre
            onCambiato: v => eq.muoviPre(v, false)
            onFinito: v => eq.muoviPre(v, true)
        }
        Scritta {
            corpo: 10
            y: parent.height - 16; width: quadro.larghezzaPre
            horizontalAlignment: Text.AlignHCenter
            text: "PRE"
        }
        Repeater {
            model: eq.bande.length
            Item {
                id: banda
                required property int index
                readonly property real g: eq.guadagni[index] || 0
                x: grafico.x + index * quadro.colonna
                width: quadro.colonna; height: quadro.height
                Scritta {
                    corpo: 10
                    width: parent.width; height: 18
                    horizontalAlignment: Text.AlignHCenter
                    text: (banda.g > 0 ? "+" : "") + (banda.g === 0 ? "0" : banda.g.toFixed(quadro.colonna > 40 || Math.abs(banda.g) < 10 ? 1 : 0))
                    color: banda.g === 0 ? Core.c.dim_text : Core.c.accent
                }
                Fader {
                    y: 20; width: parent.width; height: quadro.alto
                    sottile: true
                    minimo: -eq.imp.max; massimo: eq.imp.max; zero: 0; iniziale: 0
                    precisione: 0.1; passo: 0.5
                    muto: !eq.acceso
                    valore: eq.dati.gains[banda.index] || 0
                    onCambiato: v => eq.muovi(banda.index, v, false)
                    onFinito: v => eq.muovi(banda.index, v, true)
                    Accessible.name: frequenza.text + " Hz"
                }
                Scritta {
                    id: frequenza
                    corpo: 10
                    y: parent.height - 16; width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: eq.bande[banda.index] >= 1000 ? eq.bande[banda.index] / 1000 + "k" : eq.bande[banda.index]
                }
            }
        }
    }

    Flow {
        width: eq.width
        spacing: 6
        enabled: eq.disponibile
        opacity: enabled ? 1 : 0.45
        Pulsante {
            implicitHeight: Core.alto(24); dimensione: 11
            accento: eq.dati.auto; contorno: !eq.dati.auto
            testo: Core.tr("ui.eq_pre_auto")
            onPremuto: Core.audioFai(eq.argomenti("set", eq.guadagni, !eq.dati.auto, eq.pre), false)
        }
        Pulsante {
            implicitHeight: Core.alto(24); dimensione: 11; contorno: true
            testo: Core.tr("ui.eq_salva")
            onPremuto: { eq.conferma = false; nome.testo = ""; eq.campo = eq.campo === "save" ? "" : "save" }
        }
        Pulsante {
            visible: eq.scelta !== null && !eq.scelta.builtin
            implicitHeight: Core.alto(24); dimensione: 11; contorno: true
            testo: Core.tr("ui.audio_rinomina")
            onPremuto: { eq.conferma = false; nome.testo = eq.dati.preset; eq.campo = eq.campo === "rename" ? "" : "rename" }
        }
        Pulsante {
            visible: eq.scelta !== null && !eq.scelta.builtin
            implicitHeight: Core.alto(24); dimensione: 11; contorno: !eq.conferma; accento: eq.conferma
            colore: Core.c.critical
            testo: Core.tr(eq.conferma ? "ui.audio_conferma" : "ui.audio_elimina")
            onPremuto: {
                eq.campo = ""
                if (eq.conferma) Core.audioFai(["audio", "eq", "delete", eq.dati.preset], false)
                eq.conferma = !eq.conferma
            }
        }
    }
    Row {
        visible: eq.campo !== ""
        width: eq.width
        spacing: 6
        onVisibleChanged: if (visible) nome.input.forceActiveFocus()
        CampoTesto {
            id: nome
            width: eq.width - ok.width - 6
            mono: false
            onInvio: eq.invia()
            input.maximumLength: 40
            input.Keys.onShortcutOverride: e => { e.accepted = e.key === Qt.Key_Escape }
            input.Keys.onEscapePressed: eq.campo = ""
        }
        Pulsante { id: ok; height: Core.alto(34); dimensione: 12; accento: true; testo: Core.tr("ui.audio_salva"); onPremuto: eq.invia() }
    }
    Scritta {
        width: eq.width
        visible: eq.disponibile
        wrapMode: Text.WordWrap
        text: Core.tr(eq.acceso ? "ui.eq_aiuto" : "ui.eq_spento", Core.uscita ? Core.uscita.description : "—")
    }
}
