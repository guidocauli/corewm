// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Aspetto → Caratteri: famiglia e corpo per ogni zona
// (corewmctl fonts, [fonts] di corewm.toml). Zone, limiti e unità vengono da
// corewmctl; una scelta tolta torna alla zona di base e poi al tema.
import QtQuick
import Quickshell.Io

Column {
    id: car
    readonly property bool visibile: Core.impostazioniAperte && Core.sezione === "appearance"
    property var zone: []
    property var famiglie: []
    property string errore: ""
    // le scelte non ancora scritte: {zona: {family, size}}, solo l'ultima
    property var attesa: ({})
    readonly property bool personalizzati: zone.some(z => { const s = scelto(z.id); return s.family !== "" || s.size > 0 })
    spacing: 10

    onVisibileChanged: if (visibile) leggi()
    Component.onCompleted: if (visibile) leggi()
    function leggi() { procZone.avvia(); procFamiglie.avvia() }

    component Chiamata: Process {
        id: ch
        property var alRisultato: function (d) {}
        function avvia() { running = false; running = true }
        stdout: StdioCollector { onStreamFinished: { let d; try { d = JSON.parse(text) } catch (e) { return } ch.alRisultato(d) } }
        stderr: StdioCollector { onStreamFinished: if (text.trim()) car.errore = text.trim().replace(/^corewmctl:\s*/, "") }
    }
    Chiamata {
        id: procZone
        command: [Core.ctl, "--json", "fonts"]
        alRisultato: d => { if (d && d.zones && JSON.stringify(d.zones) !== JSON.stringify(car.zone)) car.zone = d.zones }
    }
    Chiamata {
        id: procFamiglie
        command: [Core.ctl, "--json", "fonts", "list"]
        alRisultato: d => { if (Array.isArray(d) && JSON.stringify(d) !== JSON.stringify(car.famiglie)) car.famiglie = d }
    }
    Chiamata {
        id: procScrivi
        alRisultato: d => { car.errore = ""; Core.prendiConfig(d) }
        // la configurazione è tornata (o la scrittura è fallita): vale quella
        onExited: { if (Object.keys(car.attesa).length) tScrivi.restart(); else car.scritta = ({}) }
    }
    // più clic di fila sul corpo: una scrittura sola
    Timer { id: tScrivi; interval: 200; onTriggered: car.scrivi() }
    function scrivi() {
        if (procScrivi.running) return   // riparte alla fine
        const id = Object.keys(attesa)[0]
        if (!id) return
        const s = attesa[id], a = Object.assign({}, attesa)
        delete a[id]
        procScrivi.command = [Core.ctl, "--json", "fonts"].concat(id === "*" ? ["reset"]
            : ["set", id, s.family || "-", s.size > 0 ? String(s.size) : "-"])
        procScrivi.running = true
        attesa = a
        scritta = id === "*" ? {} : Object.assign({}, scritta, { [id]: s })
    }
    // ciò che è stato mandato, finché la configurazione non torna
    property var scritta: ({})

    function scelto(id) {
        const f = attesa[id] || scritta[id]
        if (f) return f
        const c = Core.config.fonts || {}
        return { family: c[id] || "", size: Number(c[id + "_size"]) || 0 }
    }
    function scegli(id, family, size) {
        attesa = Object.assign({}, attesa, { [id]: { family: family, size: size } })
        tScrivi.restart()
    }
    // la famiglia e il corpo che la zona ha davvero, per l'anteprima
    function vera(z) {
        const s = scelto(z.id), b = z.base ? scelto(z.base) : { family: "", size: 0 }
        const tema = z.id === "text" || z.base === "text" ? Core.tema.fonts.mono : Core.tema.fonts.titles
        const corewm = z.unit === "px"
        return { family: s.family || b.family || (corewm ? tema : z.mono ? "monospace" : "sans-serif"),
                 size: s.size || b.size || z.default }
    }

    Titoletto { width: car.width; testo: "ui.car_titolo" }
    Text {
        width: car.width; wrapMode: Text.WordWrap
        text: Core.tr("ui.car_aiuto")
        color: Core.c.dim_text
        font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
    }
    Text {
        visible: text !== ""
        width: car.width; wrapMode: Text.WordWrap
        text: car.errore
        color: Core.c.critical
        font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
    }

    Repeater {
        model: car.zone
        Column {
            id: riga
            required property var modelData
            readonly property var s: car.scelto(modelData.id)
            readonly property var v: car.vera(modelData)
            readonly property bool propria: s.family !== "" || s.size > 0
            width: car.width
            spacing: 5
            topPadding: 6

            Text {
                width: parent.width
                text: Core.tr("ui.car_z_" + riga.modelData.id)
                color: riga.propria ? Core.c.accent : Core.c.text
                elide: Text.ElideRight
                font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
            }
            Row {
                spacing: 8
                Tendina {
                    width: Math.max(160, Math.min(320, riga.width - passi.width - 24 - ripristina.width))
                    larghezzaElenco: 340
                    valore: riga.s.family
                    vuoto: riga.s.family
                    voci: [{ id: "", text: Core.tr("ui.car_default") + (riga.modelData.base ? " · " + Core.tr("ui.car_z_" + riga.modelData.base) : "") }]
                        .concat(car.famiglie.filter(f => !riga.modelData.mono || f.mono).map(f => ({ id: f.name, text: f.name, carattere: f.name })))
                    onScelto: f => car.scegli(riga.modelData.id, f, riga.s.size)
                }
                // il corpo: − valore +
                Row {
                    id: passi
                    spacing: 4
                    function passa(d) {
                        const z = riga.modelData, n = Math.max(z.min, Math.min(z.max, Math.round(riga.v.size) + d))
                        if (n !== riga.s.size) car.scegli(z.id, riga.s.family, n)
                    }
                    Pulsante {
                        implicitWidth: 34
                        testo: "−"; dimensione: 14
                        opacity: riga.v.size > riga.modelData.min ? 1 : 0.4
                        onPremuto: passi.passa(-1)
                    }
                    Text {
                        width: Core.alto(64); height: Core.alto(34)
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        // fuori da Core:WM il corpo non scelto lo decide l'app
                        text: riga.modelData.unit === "pt" && !(riga.s.size > 0) ? Core.tr("ui.car_default") : riga.v.size + " " + riga.modelData.unit
                        color: riga.s.size > 0 ? Core.c.text : Core.c.dim_text
                        font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
                    }
                    Pulsante {
                        implicitWidth: 34
                        testo: "+"; dimensione: 14
                        opacity: riga.v.size < riga.modelData.max ? 1 : 0.4
                        onPremuto: passi.passa(1)
                    }
                }
                Pulsante {
                    id: ripristina
                    contorno: true
                    dimensione: 12
                    testo: Core.tr("ui.car_default")
                    opacity: riga.propria ? 1 : 0
                    enabled: riga.propria
                    onPremuto: car.scegli(riga.modelData.id, "", 0)
                }
            }
            // l'anteprima con il carattere vero; i punti delle app a 96 DPI
            Text {
                width: parent.width
                text: Core.tr("ui.car_prova")
                color: Core.c.dim_text
                elide: Text.ElideRight
                font.family: riga.v.family
                font.pixelSize: Math.round(riga.modelData.unit === "pt" ? riga.v.size * 4 / 3 : riga.v.size)
            }
            Text {
                visible: text !== ""
                width: parent.width; wrapMode: Text.WordWrap
                text: { const k = "ui.car_n_" + riga.modelData.id, t = Core.tr(k); return t === k ? "" : t }
                color: Core.c.dim_text
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }
        }
    }
    Pulsante {
        visible: car.personalizzati
        contorno: true
        dimensione: 12
        testo: Core.tr("ui.car_tutti_default")
        onPremuto: { car.attesa = { "*": {} }; tScrivi.restart() }
    }
}
