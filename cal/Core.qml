// Core:Cal — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Stato condiviso di Core:Cal, il calendario di Core:WM: tema (da corewmctl,
// se c'è; altrimenti quello di default), testi (da corewm-cal), calendari,
// eventi del periodo visto, attività, account. Ogni modifica passa da
// corewm-cal --json; i dati si rileggono dopo ogni operazione e, piano, ogni
// tanto (la sincronia o un altro programma possono cambiarli).
// Offre ai componenti comuni della shell gli stessi nomi del Core della shell.
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string cal: Quickshell.env("COREWM_CAL") || "corewm-cal"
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
    Chiamata { id: procTesti; command: [root.cal, "--json", "texts"]; fatto: d => { root.testi = d.texts; root.lingua = d.language } }

    // --- disposizione della finestra (pannelli, larghezze) ---------------------
    // ~/.config/corewm/calendar-ui.json: resta tra un avvio e l'altro
    readonly property var uiSerie: ({ tasks: true, tasks_width: 300, sidebar: true })
    property var ui: uiSerie
    readonly property string dirConfig: (Quickshell.env("XDG_CONFIG_HOME") || (home + "/.config")) + "/corewm"
    FileView {
        id: fileUi
        path: root.dirConfig + "/calendar-ui.json"
        printErrors: false
        onLoaded: { try { root.ui = Object.assign({}, root.uiSerie, JSON.parse(text())) } catch (e) {} }
    }
    function salvaUi(k, v) {
        if (ui[k] === v) return
        const u = Object.assign({}, ui)
        u[k] = v
        ui = u
        tUi.restart()
    }
    Timer {
        id: tUi
        interval: 500
        onTriggered: { procDirUi.running = false; procDirUi.running = true }
    }
    // la cartella può mancare (Core:Cal senza Core:WM): prima la si crea
    Process {
        id: procDirUi
        command: ["mkdir", "-p", root.dirConfig]
        onExited: fileUi.setText(JSON.stringify(root.ui, null, 2) + "\n")
    }

    // --- comandi di corewm-cal ----------------------------------------------
    component Azione: Process {
        id: az
        property var poi: null
        property string ingresso: ""
        stdinEnabled: ingresso !== ""
        stdout: StdioCollector { id: uscita }
        stderr: StdioCollector { id: errori }
        onStarted: if (ingresso !== "") { write(ingresso); stdinEnabled = false }
        onExited: (codice) => {
            const e = errori.text.trim().replace(/^corewm-cal:\s*/, "")
            if (codice !== 0 && e) root.errore = e
            let d = null
            try { d = JSON.parse(uscita.text) } catch (x) {}
            if (az.poi) az.poi(codice, d, e)
        }
    }
    Component { id: cAzione; Azione {} }
    // esegui(["events", …], (codice, json, errore) => …); ingresso: testo su stdin
    function esegui(argv, poi, ingresso) {
        const p = cAzione.createObject(root, {
            command: [cal, "--json"].concat(argv), ingresso: ingresso || "",
            poi: function (c, d, e) { if (poi) poi(c, d, e); Qt.callLater(() => p.destroy()) }
        })
        p.running = true
    }

    // --- date -----------------------------------------------------------------
    function due(n) { return (n < 10 ? "0" : "") + n }
    function giornoIso(d) { return d.getFullYear() + "-" + due(d.getMonth() + 1) + "-" + due(d.getDate()) }
    function oraIso(d) { return due(d.getHours()) + ":" + due(d.getMinutes()) }
    // RFC 3339 con lo scarto locale (Date.toISOString è in UTC)
    function rfc(d) {
        const o = -d.getTimezoneOffset()
        const s = (o >= 0 ? "+" : "-") + due(Math.floor(Math.abs(o) / 60)) + ":" + due(Math.abs(o) % 60)
        return giornoIso(d) + "T" + oraIso(d) + ":" + due(d.getSeconds()) + s
    }
    function data(s) { return s ? new Date(s) : null }
    function mezzanotte(d) { return new Date(d.getFullYear(), d.getMonth(), d.getDate()) }
    function piuGiorni(d, n) { return new Date(d.getFullYear(), d.getMonth(), d.getDate() + n, d.getHours(), d.getMinutes()) }
    function stessoGiorno(a, b) { return a && b && a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate() }
    // primo giorno della settimana: lunedì (domenica con la lingua inglese)
    readonly property int primoGiorno: lingua === "en" ? 0 : 1
    function inizioSettimana(d) {
        const m = mezzanotte(d)
        return piuGiorni(m, -((m.getDay() - primoGiorno + 7) % 7))
    }
    function nomeMese(m) { return tr("ui.cal_mese_" + (m + 1)) }
    function nomeGiorno(g) { return tr("ui.cal_giorno_" + g) }       // 0 = domenica
    function cap(t) { return t ? t.charAt(0).toUpperCase() + t.slice(1) : t }
    function giornoBreve(g) { return nomeGiorno(g).slice(0, 3) }
    // "AAAA-MM-GG" e "HH:MM" (anche "H", "HHMM", "H.MM") in una Date; null se non vale
    function leggiData(g, o) {
        const m = /^\s*(\d{4})-(\d{1,2})-(\d{1,2})\s*$/.exec(g || "") || /^\s*(\d{1,2})\/(\d{1,2})\/(\d{4})\s*$/.exec(g || "")
        if (!m) return null
        let a, me, gi
        if (m[1].length === 4) { a = +m[1]; me = +m[2]; gi = +m[3] } else { a = +m[3]; me = +m[2]; gi = +m[1] }
        let h = 0, mi = 0
        if (o !== undefined && o !== null) {
            const t = /^\s*(\d{1,2})(?:[:.]?(\d{2}))?\s*$/.exec(o)
            if (!t) return null
            h = +t[1]; mi = t[2] ? +t[2] : 0
            if (h > 23 || mi > 59) return null
        }
        const d = new Date(a, me - 1, gi, h, mi)
        return d.getMonth() === me - 1 ? d : null
    }

    // inizio e fine (esclusa) di un elemento; un'attività è un istante (la scadenza)
    function inizioDi(e) { return data(e.type === "todo" ? (e.due || e.start) : e.start) }
    function fineDi(e) {
        if (e.type === "todo") return inizioDi(e)
        const s = data(e.start), f = data(e.end)
        if (f && f > s) return f
        return e.all_day ? piuGiorni(s, 1) : s
    }
    // un elemento è su più giorni o per tutto il giorno (la striscia in alto)
    function intero(e) {
        if (e.type === "todo") return e.due_all_day || !e.due
        if (e.all_day) return true
        return fineDi(e) - inizioDi(e) >= 24 * 3600000
    }
    // gli elementi che toccano il giorno g (mezzanotte)
    function delGiorno(lista, g) {
        const fine = piuGiorni(g, 1)
        return lista.filter(e => {
            const s = inizioDi(e), f = fineDi(e)
            if (!s) return false
            return s < fine && (f > g || (f.getTime() === s.getTime() && s >= g))
        })
    }
    // ordine nella giornata: prima gli interi, poi per ora
    function ordina(l) {
        return l.slice().sort((x, y) => (intero(y) - intero(x)) || (inizioDi(x) - inizioDi(y)) || String(x.summary).localeCompare(String(y.summary)))
    }
    // colore del testo leggibile su un riempimento
    function testoSu(col) {
        const q = Qt.color(col)
        return (0.299 * q.r + 0.587 * q.g + 0.114 * q.b) > 0.55 ? "#06080e" : "#f2fbff"
    }
    function coloreDi(e) { return e.color || (calendario(e.calendar) || {}).color || c.accent }
    function fatta(e) { return !!e.completed || e.status === "COMPLETED" }
    // "10:00–11:30", "tutto il giorno", "scade 12:00"
    function orario(e) {
        if (e.type === "todo") return e.due ? (e.due_all_day ? "" : oraIso(data(e.due))) : ""
        if (e.all_day) return tr("ui.cal_tutto_il_giorno")
        const s = data(e.start), f = data(e.end)
        return oraIso(s) + (f && f > s ? "–" + oraIso(f) : "")
    }
    function dataLunga(d) { return nomeGiorno(d.getDay()) + " " + d.getDate() + " " + nomeMese(d.getMonth()) + " " + d.getFullYear() }

    // --- dati -------------------------------------------------------------------
    property var calendari: []
    property var account: []
    property var elementi: []           // eventi (e attività con scadenza) del periodo visto
    property var attivita: []
    property bool mostraFatte: false
    property date da: new Date()
    property date a: new Date()
    property bool servizioAttivo: false
    property bool sincronizzando: false
    readonly property var visibili: calendari.filter(x => !x.hidden).map(x => x.id)
    function calendario(id) { return calendari.find(x => x.id === id) || null }
    readonly property var scrivibili: calendari.filter(x => !x.read_only)

    property string _cal: ""
    property string _el: ""
    property string _at: ""
    property string _acc: ""
    function caricaCalendari() {
        esegui(["calendars", "--ensure"], (c, d) => {
            if (c !== 0 || !d) return
            const j = JSON.stringify(d)
            if (j !== _cal) { _cal = j; calendari = d; caricaElementi(); caricaAttivita() }
        })
    }
    function caricaAccount() {
        esegui(["accounts"], (c, d) => {
            if (c !== 0 || !d) return
            const j = JSON.stringify(d)
            if (j !== _acc) { _acc = j; account = d }
        })
    }
    function caricaElementi() {
        if (visibili.length === 0) { if (_el !== "[]") { _el = "[]"; elementi = [] } return }
        esegui(["events", rfc(da), rfc(a), "--calendar", visibili.join(",")], (c, d) => {
            if (c !== 0 || !d) return
            const j = JSON.stringify(d)
            if (j !== _el) { _el = j; elementi = d }
        })
    }
    function caricaAttivita() {
        if (visibili.length === 0) { if (_at !== "[]") { _at = "[]"; attivita = [] } return }
        esegui(["todos", "--calendar", visibili.join(",")].concat(mostraFatte ? ["--all"] : []), (c, d) => {
            if (c !== 0 || !d) return
            const j = JSON.stringify(d)
            if (j !== _at) { _at = j; attivita = d }
        })
    }
    onMostraFatteChanged: caricaAttivita()
    function periodo(d1, d2) {
        if (d1.getTime() === da.getTime() && d2.getTime() === a.getTime()) return
        da = d1; a = d2
        caricaElementi()
    }
    function ricarica() { caricaCalendari(); caricaElementi(); caricaAttivita(); caricaAccount() }

    // operazioni (poi: dopo, con l'esito)
    function salva(e, ambito, daCal, poi) {
        esegui(["save", "-", "--scope", ambito || "all"].concat(daCal ? ["--from", daCal] : []), (c, d) => {
            if (c === 0) { errore = ""; caricaElementi(); caricaAttivita() }
            if (poi) poi(c === 0, d)
        }, JSON.stringify(e))
    }
    function elimina(e, ambito, poi) {
        const argv = ["delete", e.calendar, e.uid]
        if (ambito === "this" && e.recurrence_id) argv.push("--occurrence", e.recurrence_id, "--scope", "this")
        esegui(argv, c => { if (c === 0) { errore = ""; caricaElementi(); caricaAttivita() } if (poi) poi(c === 0) })
    }
    function completa(e, fatto) {
        esegui(["complete", e.calendar, e.uid].concat(fatto ? [] : ["--undo"]), c => { if (c === 0) { caricaAttivita(); caricaElementi() } })
    }
    function sincronizza(acc) {
        sincronizzando = true
        esegui(["sync"].concat(acc ? [acc] : []), (c, d) => {
            sincronizzando = false
            if (c === 0 && d) {
                const err = [].concat(...d.map(x => x.errors || []))
                if (err.length) errore = err[0]
                else { errore = ""; avviso = tr("ui.cal_sincronizzato") }
            }
            ricarica()
        })
    }

    // il servizio dei promemoria: con systemd (si riavvia con la sessione);
    // senza, avviato da qui (resta anche chiudendo l'app)
    function avviaServizio() {
        esegui(["service", "install"], c => {
            if (c !== 0) { errore = ""; Quickshell.execDetached([cal, "serve"]) }
            tServizio.restart()
        })
    }
    Timer {
        id: tServizio
        interval: 1200
        onTriggered: root.esegui(["service", "status"], (c, d) => {
            if (d) root.servizioAttivo = d.running
            if (root.servizioAttivo) root.avviso = root.tr("ui.cal_servizio_attivo")
        })
    }
    // ricarica piano: i calendari (piccoli) ogni 20 s, il resto solo se cambia
    Timer { interval: 20000; running: true; repeat: true; onTriggered: { root.caricaCalendari(); root.caricaElementi(); root.caricaAttivita(); root.caricaAccount() } }
    Timer { interval: 5000; running: root.ctl !== ""; repeat: true; onTriggered: { procTema.avvia(); procConfig.avvia() } }
    Timer { interval: 60000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.esegui(["service", "status"], (c, d) => { if (d) root.servizioAttivo = d.running }) }
    // l'avviso sparisce da sé
    Timer { id: tAvviso; interval: 4000; onTriggered: root.avviso = "" }
    onAvvisoChanged: if (avviso) tAvviso.restart()

    Component.onCompleted: { procTesti.avvia(); if (ctl) { procTema.avvia(); procConfig.avvia() } caricaCalendari(); caricaAttivita(); caricaAccount() }
}
