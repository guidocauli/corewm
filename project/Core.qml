// Core:Project — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Stato condiviso di Core:Project, progetti e attività di Core:WM: tema
// (da corewmctl, se c'è; altrimenti quello di default), testi, progetti,
// la vista scelta, le attività mostrate, l'attività selezionata. Il motore
// è corewm-proj serve: un solo processo che resta aperto, una richiesta
// JSON per riga; dopo ogni modifica (anche fatta da fuori) manda l'evento
// "changed" e qui si rilegge ciò che si vede.
// Offre ai componenti comuni della shell gli stessi nomi del Core della shell.
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string proj: Quickshell.env("COREWM_PROJ") || "corewm-proj"
    // corewmctl (tema e opzioni di Core:WM): facoltativo; vuoto = non c'è
    readonly property string ctl: { const v = Quickshell.env("COREWM_CTL"); return v === null || v === undefined ? "corewmctl" : String(v) }
    readonly property string home: Quickshell.env("HOME") || "/"

    // --- tema e testi (come la shell) ---------------------------------------
    property var tema: ({
        name: "next",
        colors: {
            background: "#06080e", surface: "#0a1018", panel: "#0f2a36",
            inactive_line: "#1f3242", text: "#d8f6ff", dim_text: "#7f97ab",
            accent: "#19f0ff", critical: "#ff2bd6", maintenance: "#ffb020",
            production: "#ff2bd6", test: "#19f0ff"
        },
        shapes: { gap: 8, line: 1, bevel: 9, animation_ms: 120, transparency: 0, particles: true },
        fonts: { titles: "CoreHack Mono", mono: "CoreHack Mono" }
    })
    readonly property var c: tema.colors
    readonly property var forme: tema.shapes
    // i caratteri scelti per zona (Impostazioni → Aspetto → Caratteri,
    // [fonts] di corewm.toml): {zona: {family, size}}; assente = la zona di base
    readonly property var zone: tema.zones || ({})
    readonly property string fontTitoli: fam("titles", "")
    readonly property string fontMono: fam("text", "")
    function fam(z, base) {
        const f = (zone[z] && zone[z].family) || (base && zone[base] && zone[base].family)
        return f || ((base || z) === "text" ? tema.fonts.mono : tema.fonts.titles)
    }
    // quanto la zona è più grande o più piccola del corpo di partenza (12)
    function fattore(z, base) {
        const n = (zone[z] && zone[z].size) || (base && zone[base] && zone[base].size) || 12
        return Math.max(9, Math.min(18, n)) / 12
    }
    // un corpo pensato per 12, nella zona
    function px(n, z, base) { return Math.max(7, Math.round(n * fattore(z || "titles", base || ""))) }
    // CoreHack Mono sulla griglia dei pixel (Griglia.qml): famiglia, hinting e
    // spaziatura di un testo di corpo n nella zona
    function car(n, z, base) { return griglia.nome(fam(z, base), px(n, z, base)) }
    function nitido(n, z, base) { return griglia.nitido(fam(z, base), px(n, z, base)) }
    function passo(n, z, base, e) { return griglia.passo(fam(z, base), px(n, z, base), e) }
    readonly property Griglia griglia: Griglia { dati: root.tema.grid || null }
    // una colonna fissa di etichette: cresce con il testo, fino a metà in più
    function largo(n) { return Math.round(n * Math.max(1, Math.min(1.5, fattore("titles", "")))) }
    // l'altezza di una riga con testo: cresce con il testo, non si riduce
    function alto(n, z) {
        return Math.round(n * Math.max(1, z ? Math.max(fattore(z, "titles"), fattore(z, "text")) : Math.max(fattore("titles", ""), fattore("text", ""))))
    }
    readonly property int anim: forme.animation_ms
    property var testi: ({})
    property string lingua: "it"
    property var config: ({})
    property string errore: ""
    property string avviso: ""

    // CoreHack Mono, il carattere del tema di default (copia propria: serve
    // anche senza Core:WM installato)
    FontLoader { source: Qt.resolvedUrl("CoreHackMono.ttf") }
    FontLoader { source: Qt.resolvedUrl("CoreHackMono-Bold.ttf") }

    function alfa(colore, a) { const q = Qt.color(colore); return Qt.rgba(q.r, q.g, q.b, a) }
    function iconaPerNome(n) { return n ? Quickshell.iconPath(n, true) : "" }
    readonly property real gradiente: (config.gradient === undefined || config.gradient === null ? 100 : Number(config.gradient)) / 100
    readonly property real gradientePulsanti: (config.button_gradient === undefined || config.button_gradient === null
        || Number(config.button_gradient) < 0) ? gradiente : Math.min(2, gradiente * Number(config.button_gradient) / 100)
    function piuChiaro(c, k) { return Qt.lighter(c, 1 + 0.14 * (k === undefined ? gradiente : k)) }
    function piuScuro(c, k) { return Qt.darker(c, 1 + 0.25 * (k === undefined ? gradiente : k)) }
    property int giroForme: 0
    function forza(colore) {
        const q = Qt.color(colore)
        return Qt.rgba(q.r, q.g, q.b, Math.max(0, q.a - (giroForme % 2) * 0.002))
    }
    function risincronizza() { giri.volte = 0; giri.restart() }
    onConfigChanged: risincronizza()
    Timer {
        id: giri
        interval: 90; repeat: true; running: true
        property int volte: 0
        onTriggered: { root.giroForme++; if (++volte >= 4) stop() }
    }
    // Ctrl+K anche dai campi di testo (che per sé lo userebbero per cancellare
    // fino a fine riga): la finestra dell'app apre Vai a…
    signal vaiAChiesto()
    // Core:Cal (se installato): la scadenza di un'attività nel calendario
    property string calendario: ""
    Process {
        running: true
        command: ["sh", "-c", "command -v corewm-calendar"]
        stdout: StdioCollector { onStreamFinished: root.calendario = text.trim().split("\n")[0] }
    }
    function apriCal(data) { if (calendario) Quickshell.execDetached([calendario, "--date", String(data).slice(0, 10)]) }
    function apriVaiA() { vaiAChiesto() }
    function tr(chiave) {
        let s = testi[chiave]
        if (s === undefined) s = chiave
        let i = 1
        const args = arguments
        return s.replace(/%[sdq%]/g, function (m) { return m === "%%" ? "%" : i < args.length ? String(args[i++]) : "" })
    }
    function trN(chiave, n) {
        const k = n === 1 && testi[chiave + "_1"] !== undefined ? chiave + "_1" : chiave
        return tr(k, n)
    }
    function valoreConfig(chiave) {
        const i = chiave.indexOf(".")
        if (i > 0) {
            const t = config[chiave.slice(0, i)]
            if (t && typeof t === "object" && !Array.isArray(t)) return t[chiave.slice(i + 1)]
        }
        return config[chiave]
    }
    // le opzioni di Core:WM non si cambiano da qui
    function salvaConfig(chiave, valore) {}

    component Chiamata: Process {
        id: p
        property var fatto: function (d) {}
        function avvia() { running = false; running = true }
        stdout: StdioCollector {
            onStreamFinished: { if (!text) return; try { p.fatto(JSON.parse(text)) } catch (e) {} }
        }
    }
    property string _tema: ""
    property string _config: ""
    Chiamata { id: procTema; command: [root.ctl, "--json", "theme"]; fatto: d => { const j = JSON.stringify(d); if (j !== root._tema) { root._tema = j; root.tema = d } } }
    Chiamata { id: procConfig; command: [root.ctl, "--json", "config"]; fatto: d => { const j = JSON.stringify(d); if (j !== root._config) { root._config = j; root.config = d } } }
    Timer { interval: 5000; running: root.ctl !== ""; repeat: true; onTriggered: { procTema.avvia(); procConfig.avvia() } }

    // --- disposizione della finestra -------------------------------------------
    // ~/.config/corewm/project-ui.json: resta tra un avvio e l'altro
    readonly property var uiSerie: ({ sidebar: true, sidebar_width: 250, detail: true, detail_width: 380,
                                      view: "today", project: "", mode: "tree", closed: false })
    property var ui: uiSerie
    readonly property string dirConfig: (Quickshell.env("XDG_CONFIG_HOME") || (home + "/.config")) + "/corewm"
    FileView {
        id: fileUi
        path: root.dirConfig + "/project-ui.json"
        printErrors: false
        onLoaded: {
            try { root.ui = Object.assign({}, root.uiSerie, JSON.parse(text())) } catch (e) {}
            root.ricarica()
        }
        onLoadFailed: root.ricarica()
    }
    function salvaUi(k, v) {
        if (ui[k] === v) return
        const u = Object.assign({}, ui)
        u[k] = v
        ui = u
        tUi.restart()
    }
    function salvaUiTutto(o) {
        ui = Object.assign({}, ui, o)
        tUi.restart()
    }
    Timer { id: tUi; interval: 600; onTriggered: { procDirUi.running = false; procDirUi.running = true } }
    Process {
        id: procDirUi
        command: ["mkdir", "-p", root.dirConfig]
        onExited: fileUi.setText(JSON.stringify(root.ui, null, 2) + "\n")
    }

    // --- il motore (corewm-proj serve) -------------------------------------------
    property int _seq: 0
    property var _attese: ({})
    property var _coda: []
    property bool pronto: false
    function chiedi(op, args, poi) {
        const id = ++_seq
        if (poi) _attese[id] = poi
        const riga = JSON.stringify(Object.assign({ id: id, op: op }, args || {})) + "\n"
        if (motore.running && pronto) motore.write(riga)
        else _coda.push(riga)
    }
    function _ricevi(riga) {
        let m
        try { m = JSON.parse(riga) } catch (e) { return }
        if (m.event === "changed") { tCambio.restart(); return }
        const poi = _attese[m.re]
        delete _attese[m.re]
        if (m.error) errore = m.error
        if (poi) poi(!m.error, m.data, m)
    }
    Process {
        id: motore
        command: [root.proj, "serve"]
        running: true
        stdinEnabled: true
        stdout: SplitParser { onRead: riga => root._ricevi(riga) }
        stderr: SplitParser { onRead: riga => { if (riga.trim()) root.errore = riga.replace(/^corewm-proj:\s*/, "") } }
        onStarted: {
            root.pronto = true
            const c = root._coda
            root._coda = []
            for (const r of c) write(r)
        }
        onExited: (codice) => {
            root.pronto = false
            const a = root._attese
            root._attese = ({})
            for (const k in a) try { a[k](false, null, {}) } catch (e) {}
            if (codice !== 0 && !root.errore) root.errore = root.tr("ui.pj_motore_fermo")
            tRiavvio.restart()
        }
    }
    Timer { id: tRiavvio; interval: 1500; onTriggered: { motore.running = true; root.ricarica() } }
    Timer { id: tCambio; interval: 120; onTriggered: root.ricarica() }

    // --- dati ----------------------------------------------------------------------
    property var progetti: []            // { id, name, status, color, open, closed, overdue, progress, hours, … }
    property var perProgetto: ({})
    property var conteggi: ({ inbox: 0, today: 0, week: 0, overdue: 0, open: 0, projects: 0 })
    property var tags: []                // { name, count }
    property var attivita: []            // quelle della vista
    property var perId: ({})
    property string selezionata: ""
    property var dettaglio: null         // { task, before, after, time }
    signal ricaricato()

    // la vista: una delle viste personali o un progetto (albero o bacheca)
    readonly property string vista: ui.view || "today"
    readonly property string progettoVista: vista === "project" ? (ui.project || "") : ""
    readonly property var progettoCorrente: perProgetto[progettoVista] || null
    readonly property string modo: vista === "project" ? (ui.mode || "tree") : vista === "board" ? "board" : "list"
    property string filtroTag: ""
    property string cerca: ""
    function mostra(v, p) {
        if (v === "project" && !p) return
        if (v !== vista || (p || "") !== progettoVista) seleziona("")
        salvaUiTutto({ view: v, project: p || "" })
        filtroTag = ""
        ricarica()
    }

    property string _p: ""
    property string _a: ""
    function ricarica() {
        chiedi("projects", { all: true }, (ok, d) => {
            if (!ok || !d) return
            const j = JSON.stringify(d)
            if (j === _p) return
            _p = j
            progetti = d
            const m = {}
            for (const p of d) m[p.id] = p
            perProgetto = m
            // il progetto della vista non c'è più
            if (vista === "project" && !m[progettoVista]) mostra("today")
        })
        chiedi("counts", {}, (ok, d) => { if (ok && d) conteggi = d })
        chiedi("tags", {}, (ok, d) => {
            if (!ok || !d) return
            const l = Object.keys(d).sort().map(k => ({ name: k, count: d[k] }))
            if (JSON.stringify(l) !== JSON.stringify(tags)) tags = l
        })
        caricaVista()
        if (selezionata) caricaDettaglio()
    }
    function caricaVista() {
        const fatto = (ok, d) => {
            if (!ok || !d) return
            const j = JSON.stringify(d)
            if (j !== _a) {
                _a = j
                attivita = d
                const m = {}
                for (const t of d) m[t.id] = t
                perId = m
            }
            ricaricato()
        }
        const chiuse = !!ui.closed
        if (vista === "project" && modo === "tree" && !filtroTag && !cerca)
            chiedi("tree", { project: progettoVista, all: chiuse }, fatto)
        else
            chiedi("view", { filter: { view: vista === "project" ? (modo === "board" ? "board" : "all") : vista,
                                       project: progettoVista, tag: filtroTag, query: cerca, closed: chiuse } }, fatto)
    }
    onFiltroTagChanged: caricaVista()
    onCercaChanged: tCerca.restart()
    Timer { id: tCerca; interval: 250; onTriggered: root.caricaVista() }

    function seleziona(id) {
        if (selezionata === id) return
        selezionata = id
        dettaglio = null
        if (id) caricaDettaglio()
    }
    function caricaDettaglio() {
        const id = selezionata
        chiedi("task", { key: id }, (ok, d) => {
            if (id !== selezionata) return
            if (!ok || !d) { selezionata = ""; dettaglio = null; return }
            if (JSON.stringify(d) !== JSON.stringify(dettaglio)) dettaglio = d
        })
    }

    // --- operazioni -----------------------------------------------------------------
    function cattura(testo, poi) {
        testo = String(testo || "").trim()
        if (!testo) return
        // nella vista di un progetto l'attività va nel progetto
        chiedi("capture", { text: testo, project: progettoVista }, (ok, d) => {
            if (ok && d) { avviso = tr("ui.pj_aggiunta", d.title); seleziona(d.id) }
            if (poi) poi(ok, d)
        })
    }
    function nuova(campi, poi) {
        chiedi("save-task", { task: campi }, (ok, d) => { if (ok && d) seleziona(d.id); if (poi) poi(ok, d) })
    }
    function cambia(id, campi, poi) {
        chiedi("patch", { key: id, fields: campi }, (ok, d) => { if (poi) poi(ok, d) })
    }
    function chiudi(t) {
        // chiusa ↔ da fare (con la ricorrenza torna da fare con la data nuova)
        const fatta = t.status === "done"
        cambia(t.id, { status: fatta ? "todo" : "done" }, (ok, d) => {
            if (ok && d && !fatta && t.repeat) avviso = tr("ui.pj_ricorrenza", d.due || d.start || "")
        })
    }
    function elimina(id) {
        chiedi("delete-task", { key: id }, ok => { if (ok) { avviso = tr("ui.pj_eliminata"); if (id === selezionata) seleziona("") } })
    }
    function sposta(id, padre, prima, poi) { chiedi("move", { key: id, parent: padre, before: prima }, (ok, d) => { if (poi) poi(ok, d) }) }
    function salvaProgetto(p, poi) {
        chiedi("save-project", { project: p }, (ok, d) => { if (ok && d && !p.id) mostra("project", d.id); if (poi) poi(ok, d) })
    }
    function eliminaProgetto(id) {
        chiedi("delete-project", { project: id }, ok => { if (ok) { avviso = tr("ui.pj_progetto_eliminato"); if (progettoVista === id) mostra("today") } })
    }
    function dipendenza(id, da, tipo, poi) { chiedi("add-dep", { key: id, depends_on: da, kind: tipo || "FS" }, ok => { if (poi) poi(ok) }) }
    function togliDipendenza(id, da) { chiedi("remove-dep", { key: id, depends_on: da }) }
    function aggiungiOre(id, ore, giorno, nota, poi) {
        chiedi("add-time", { entry: { task: id, hours: ore, day: giorno || "", note: nota || "" } }, (ok, d) => { if (poi) poi(ok, d) })
    }
    function togliOre(id) { chiedi("remove-time", { key: id }) }
    function esporta(file, progetto, poi) { chiedi("export", { file: file, project: progetto || "" }, (ok, d) => { if (ok) avviso = tr("ui.pj_esportato", file); if (poi) poi(ok) }) }
    function importa(file, poi) {
        chiedi("import", { file: file }, (ok, d) => { if (ok && d) avviso = tr("ui.pj_importato", d.created, d.updated); if (poi) poi(ok) })
    }

    // l'avviso sparisce da sé
    Timer { id: tAvviso; interval: 4000; onTriggered: root.avviso = "" }
    onAvvisoChanged: if (avviso) tAvviso.restart()

    // --- aiuti -------------------------------------------------------------------------
    readonly property var tavolozza: [c.accent, c.production, c.maintenance, "#3ddc84", "#8f7bff", "#4aa8ff", "#e0e060", "#ff8a5c"]
    function coloreDi(chiave) {
        let h = 0
        for (let i = 0; i < chiave.length; i++) h = (h * 31 + chiave.charCodeAt(i)) >>> 0
        return tavolozza[h % tavolozza.length]
    }
    function coloreProgetto(p) { return p && p.color ? p.color : p ? coloreDi(p.id) : c.dim_text }
    readonly property var coloriStato: ({ todo: c.dim_text, doing: c.accent, waiting: c.maintenance, done: "#3ddc84", cancelled: c.inactive_line })
    readonly property var stati: ["todo", "doing", "waiting", "done", "cancelled"]
    function oggiIso(scarto) {
        const d = new Date()
        d.setDate(d.getDate() + (scarto || 0))
        const due = n => (n < 10 ? "0" : "") + n
        return d.getFullYear() + "-" + due(d.getMonth() + 1) + "-" + due(d.getDate())
    }
    // una data scritta a mano: AAAA-MM-GG, GG/MM/AAAA, GG/MM, oggi, domani,
    // +N (giorni), +Ns (settimane); "" = nessuna; null = non valida
    function leggiData(s) {
        s = String(s || "").trim().toLowerCase()
        if (!s) return ""
        if (s === "oggi" || s === "today") return oggiIso(0)
        if (s === "domani" || s === "tomorrow") return oggiIso(1)
        let m = s.match(/^\+(\d{1,3})\s*([gdsw]?)$/)
        if (m) return oggiIso(Number(m[1]) * (m[2] === "s" || m[2] === "w" ? 7 : 1))
        m = s.match(/^(\d{4})-(\d{1,2})-(\d{1,2})$/)
        let a, me, g
        if (m) { a = +m[1]; me = +m[2]; g = +m[3] }
        else {
            m = s.match(/^(\d{1,2})[\/.](\d{1,2})(?:[\/.](\d{2,4}))?$/)
            if (!m) return null
            g = +m[1]; me = +m[2]; a = m[3] ? +m[3] : new Date().getFullYear()
            if (a < 100) a += 2000
        }
        const d = new Date(a, me - 1, g)
        if (d.getFullYear() !== a || d.getMonth() !== me - 1 || d.getDate() !== g) return null
        const due = n => (n < 10 ? "0" : "") + n
        return a + "-" + due(me) + "-" + due(g)
    }
    // scadenza da mostrare: oggi, domani, ieri, giorno della settimana, data breve
    function dataBreve(iso) {
        if (!iso) return ""
        const oggi = oggiIso(0)
        if (iso === oggi) return tr("ui.pj_oggi")
        if (iso === oggiIso(1)) return tr("ui.pj_domani")
        if (iso === oggiIso(-1)) return tr("ui.pj_ieri")
        const p = iso.split("-")
        const d = new Date(+p[0], +p[1] - 1, +p[2])
        const giorni = (d - new Date(oggi.split("-")[0], oggi.split("-")[1] - 1, oggi.split("-")[2])) / 86400000
        if (giorni > 0 && giorni < 7) return tr("ui.pj_giorno_" + d.getDay())
        return p[2] + "/" + p[1] + (p[0] !== oggi.slice(0, 4) ? "/" + p[0] : "")
    }
    function ore(h) {
        if (!h) return "0h"
        const hh = Math.floor(h + 1e-9), mm = Math.round((h - hh) * 60)
        return mm ? hh + "h" + (mm < 10 ? "0" : "") + mm : hh + "h"
    }

    Component.onCompleted: {
        chiedi("texts", {}, (ok, d) => { if (ok && d) { testi = d.texts; lingua = d.language } })
        if (ctl) { procTema.avvia(); procConfig.avvia() }
    }
}
