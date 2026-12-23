// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Comando su più host: si scelgono i bersagli (gruppi, ambienti, nomi anche
// con *, tutti), si scrive il comando e lo si esegue in parallelo via ssh
// (corewmctl multi). L'uscita arriva host per host, con l'esito di ognuno.
import QtQuick
import Quickshell
import Quickshell.Io

FloatingWindow {
    id: mw
    readonly property bool aperto: Core.multiAperto
    visible: false
    title: "Core:WM — " + Core.tr("ui.multi_titolo")
    implicitWidth: 960
    implicitHeight: 680
    minimumSize: Qt.size(640, 420)
    color: Core.c.background
    onApertoChanged: {
        visible = aperto
        if (aperto) {
            if (Core.multiBersagli) campoBersagli.testo = Core.multiBersagli
            if (Core.multiComando) { campoComando.testo = Core.multiComando; Core.multiComando = ""; if (!inCorso) Qt.callLater(avvia) }
            Qt.callLater(() => (campoBersagli.testo ? campoComando : campoBersagli).input.forceActiveFocus())
        }
    }
    onVisibleChanged: if (!visible && aperto) Core.multiAperto = false
    Component.onCompleted: visible = aperto

    // [{ host, righe: [{ t, e }], stato: "running"|"ok"|"errore", codice, durata }]
    property var risultati: []
    property bool inCorso: false
    property string ultimoComando: ""
    readonly property int falliti: risultati.filter(r => r.state === "error").length
    readonly property int finiti: risultati.filter(r => r.state !== "running").length

    readonly property var scelte: {
        const g = {}, a = {}
        for (const h of Core.hosts) {
            if (h.group) g[h.group] = true
            if (h.environment) a[h.environment] = true
        }
        return [{ id: "tutti", text: Core.tr("ui.multi_tutti") }]
            .concat(Object.keys(g).sort().map(x => ({ id: "group:" + x, text: x })))
            .concat(Object.keys(a).sort().map(x => ({ id: "environment:" + x, text: x, environment: x })))
    }

    function avvia() {
        const b = campoBersagli.testo.trim(), c = campoComando.testo.trim()
        if (!b) { campoBersagli.errore = true; return }
        if (!c) { campoComando.errore = true; return }
        risultati = []
        ultimoComando = c
        inCorso = true
        proc.command = [Core.ctl, "--json", "multi", b, "--parallel", "8", "--timeout", "120", "--", c]
        proc.running = true
    }
    function ferma() { proc.signal(2) }
    function evento(riga) {
        let o
        try { o = JSON.parse(riga) } catch (e) { return }
        if (Array.isArray(o.host)) {
            risultati = o.host.map(h => ({ host: h, righe: [], state: "running", code: 0, durata: 0 }))
            return
        }
        const l = risultati.slice()
        let i = l.findIndex(r => r.host === o.host)
        if (i < 0) { l.push({ host: o.host, righe: [], state: "running", code: 0, durata: 0 }); i = l.length - 1 }
        const r = Object.assign({}, l[i])
        if (o.end) {
            r.state = o.code === 0 ? "ok" : "error"
            r.code = o.code
            r.durata = o.duration_ms || 0
        } else if (r.righe.length < 2000) {
            r.righe = r.righe.concat([{ t: o.line, e: !!o.error }])
        }
        l[i] = r
        risultati = l
    }
    function testoDi(r) { return r.righe.map(x => x.t).join("\n") }
    function copiaTutto() {
        const t = risultati.map(r => "== " + r.host + " (" + (r.state === "ok" ? "ok" : "codice " + r.code) + ")\n" + testoDi(r)).join("\n\n")
        Quickshell.execDetached(["wl-copy", "--", t])
    }

    Process {
        id: proc
        stdout: SplitParser { onRead: riga => mw.evento(riga) }
        stderr: StdioCollector { onStreamFinished: if (text.trim() && mw.risultati.length === 0) mw.risultati = [{ host: "corewmctl", righe: [{ t: text.trim(), e: true }], state: "error", code: 1, durata: 0 }] }
        onExited: mw.inCorso = false
    }

    Shortcut { sequence: "Escape"; enabled: mw.aperto; onActivated: Core.multiAperto = false }

    Item {
        anchors { fill: parent; margins: 18 }

        Column {
            id: testa
            width: parent.width
            spacing: 10
            CampoTesto {
                id: campoBersagli
                width: parent.width
                etichetta: Core.tr("ui.multi_bersagli").toUpperCase()
                aiuto: Core.tr("ui.multi_bersagli_aiuto")
                onInvio: campoComando.input.forceActiveFocus()
            }
            Flow {
                width: parent.width
                spacing: 6
                Repeater {
                    model: mw.scelte
                    Pulsante {
                        required property var modelData
                        implicitHeight: Core.alto(24); dimensione: 11
                        testo: modelData.text
                        colore: modelData.environment ? Core.coloreHost({ state: modelData.environment }) : Core.c.accent
                        accento: campoBersagli.testo.split(",").map(x => x.trim()).indexOf(modelData.id) >= 0
                        onPremuto: {
                            const l = campoBersagli.testo.split(",").map(x => x.trim()).filter(x => x)
                            const i = l.indexOf(modelData.id)
                            if (i >= 0) l.splice(i, 1); else l.push(modelData.id)
                            campoBersagli.testo = l.join(", ")
                        }
                    }
                }
            }
            Row {
                width: parent.width
                spacing: 8
                CampoTesto {
                    id: campoComando
                    width: parent.width - esegui.width - 8
                    etichetta: Core.tr("ui.multi_comando").toUpperCase()
                    onInvio: if (!mw.inCorso) mw.avvia()
                }
                Pulsante {
                    id: esegui
                    anchors.bottom: parent.bottom
                    implicitHeight: Core.alto(34); implicitWidth: 120
                    accento: !mw.inCorso
                    colore: mw.inCorso ? Core.c.critical : Core.c.accent
                    testo: Core.tr(mw.inCorso ? "ui.multi_ferma" : "ui.multi_esegui")
                    onPremuto: mw.inCorso ? mw.ferma() : mw.avvia()
                }
            }
            Row {
                width: parent.width
                spacing: 12
                visible: mw.risultati.length > 0
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Core.tr("ui.multi_stato", mw.finiti, mw.risultati.length, mw.falliti)
                    color: mw.falliti ? Core.c.critical : Core.c.dim_text
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                }
                Pulsante {
                    implicitHeight: Core.alto(24); dimensione: 11
                    testo: Core.tr("ui.multi_copia")
                    onPremuto: mw.copiaTutto()
                }
                Pulsante {
                    implicitHeight: Core.alto(24); dimensione: 11
                    visible: mw.falliti > 0 && !mw.inCorso
                    testo: Core.tr("ui.multi_riprova")
                    onPremuto: {
                        campoBersagli.testo = mw.risultati.filter(r => r.state === "error").map(r => r.host).join(", ")
                        mw.avvia()
                    }
                }
            }
        }

        ListView {
            BarraScorrimento {}
            id: elenco
            anchors { left: parent.left; right: parent.right; top: testa.bottom; topMargin: 12; bottom: parent.bottom }
            clip: true
            spacing: 8
            model: mw.risultati
            delegate: Smussato {
                id: voce
                required property var modelData
                property bool chiusa: false
                width: elenco.width
                height: colVoce.implicitHeight + 16
                smusso: 8
                riempimento: Core.c.surface
                linea: modelData.state === "error" ? Core.c.critical : modelData.state === "ok" ? Core.alfa(Core.c.accent, 0.5) : Core.c.inactive_line
                Column {
                    id: colVoce
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 8; leftMargin: 12; rightMargin: 12 }
                    spacing: 4
                    Item {
                        width: parent.width; height: Core.alto(22)
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: voce.chiusa = !voce.chiusa }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: (voce.chiusa ? "▸ " : "▾ ") + voce.modelData.host
                            color: Core.c.text
                            font.family: Core.car(14, "titles"); font.pixelSize: Core.px(14, "titles"); font.hintingPreference: Core.nitido(14, "titles"); font.letterSpacing: Core.passo(14, "titles"); font.weight: Font.Bold
                        }
                        Text {
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            text: voce.modelData.state === "running" ? Core.tr("ui.multi_in_corso")
                                : voce.modelData.state === "ok" ? "✓ " + voce.modelData.durata + " ms"
                                : "✗ " + Core.tr("ui.multi_codice", voce.modelData.code)
                            color: voce.modelData.state === "error" ? Core.c.critical : voce.modelData.state === "ok" ? Core.c.accent : Core.c.dim_text
                            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                        }
                    }
                    TextEdit {
                        width: parent.width
                        visible: !voce.chiusa && text !== ""
                        readOnly: true
                        selectByMouse: true
                        wrapMode: TextEdit.WrapAnywhere
                        textFormat: TextEdit.PlainText
                        text: mw.testoDi(voce.modelData)
                        color: voce.modelData.righe.length && voce.modelData.righe.every(x => x.e) ? Core.c.critical : Core.c.text
                        selectionColor: Core.alfa(Core.c.accent, 0.4)
                        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                    }
                }
            }
        }
        Text {
            anchors.centerIn: elenco
            visible: mw.risultati.length === 0
            width: elenco.width * 0.7
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: Core.tr(mw.inCorso ? "ui.multi_in_corso" : "ui.multi_vuoto")
            color: Core.c.dim_text
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        }
    }
}
