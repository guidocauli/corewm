// Core:Zettel — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Stato condiviso di Core:Zettel, le note Zettelkasten di Core:WM: tema (da
// corewmctl, se c'è; altrimenti quello di default), testi, la cartella
// delle note, l'elenco, i tag, la nota aperta. Il motore è corewm-zk serve:
// un solo processo che resta aperto, una richiesta JSON per riga; quando
// le note cambiano (anche da fuori) manda l'evento "changed" e qui si
// rilegge solo ciò che serve.
// Offre ai componenti comuni della shell gli stessi nomi del Core della shell.
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string zk: Quickshell.env("COREWM_ZK") || "corewm-zk"
    // corewmctl (tema e opzioni di Core:WM): facoltativo; vuoto = non c'è
    readonly property string ctl: { const v = Quickshell.env("COREWM_CTL"); return v === null || v === undefined ? "corewmctl" : String(v) }
    readonly property string home: Quickshell.env("HOME") || "/"
    readonly property string dirIniziale: Quickshell.env("COREWM_ZK_START_DIR") || ""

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
    Timer { interval: 5000; running: root.ctl !== ""; repeat: true; onTriggered: { procTema.avvia(); procConfig.avvia() } }

    // --- disposizione della finestra -------------------------------------------
    // ~/.config/corewm/zettel-ui.json: resta tra un avvio e l'altro
    readonly property var uiSerie: ({ sidebar: true, sidebar_width: 270, panel: true, panel_width: 320,
                                      mode: "split", split: 0.5, sort: "title", graph_orphans: false, local_depth: 1,
                                      line_numbers: true, search_preview: true,
                                      search_case: false, search_word: false, search_regex: false, search_extended: false, search_dotall: false })
    readonly property var ui: pref.valori
    readonly property string dirConfig: (Quickshell.env("XDG_CONFIG_HOME") || (home + "/.config")) + "/corewm"
    Preferenze {
        id: pref
        cartella: root.dirConfig; nome: "zettel-ui.json"; serie: root.uiSerie
    }
    function salvaUi(k, v) { pref.salva(k, v) }

    // --- il motore (corewm-zk serve) ---------------------------------------------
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
        if (m.event === "changed") {
            versione = m.version
            const ids = m.ids || []
            // solo il testo di una nota (salvata da qui): si rilegge la sua voce
            if (m.body && ids.length === 1 && !tCambio.running) { aggiornaVoce(ids[0]); return }
            if (ids.indexOf(corrente) >= 0 || ids.length === 0) _correnteCambiata = true
            tCambio.restart()
            return
        }
        const poi = _attese[m.re]
        delete _attese[m.re]
        if (m.error && !m.conflict) errore = m.error
        if (poi) poi(!m.error, m.data, m)
    }
    Process {
        id: motore
        command: [root.zk, "serve"].concat(root.dirIniziale ? ["--dir", root.dirIniziale] : [])
        running: true
        stdinEnabled: true
        stdout: SplitParser { onRead: riga => root._ricevi(riga) }
        stderr: SplitParser { onRead: riga => { if (riga.trim()) root.errore = riga.replace(/^corewm-zk:\s*/, "") } }
        onStarted: {
            root.pronto = true
            const c = root._coda
            root._coda = []
            for (const r of c) write(r)
        }
        onExited: (codice) => {
            root.pronto = false
            // le risposte attese non arriveranno: si avvisa chi aspettava
            const a = root._attese
            root._attese = ({})
            for (const k in a) try { a[k](false, null, {}) } catch (e) {}
            if (codice !== 0 && !root.errore) root.errore = root.tr("ui.zk_motore_fermo")
            tRiavvio.restart()
        }
    }
    Timer { id: tRiavvio; interval: 1500; onTriggered: { motore.running = true; root.ricarica() } }

    // --- dati ----------------------------------------------------------------------
    property var info: ({ dir: "", count: 0, recent: [], filenames: "title" })
    property int versione: 0
    property var note: []               // elenco: { id, title, tags, mtime, words, excerpt, links, backlinks }
    property var tags: []               // { name, count }
    property var perId: ({})
    // nomi (minuscoli) che un [[collegamento]] può usare: per l'evidenziazione
    property var chiavi: ({})
    property bool _correnteCambiata: false
    property var _nomi: ({})
    // come scrivere [[...]] per la nota: il nome del file se è unico, se no il percorso
    function nomeLinkDi(id) {
        const b = id.split("/").pop()
        // file con lo slug (stile zettelnote): [[Titolo]], se il titolo è unico
        const n = perId[id]
        if (info.filenames === "slug" && n && n.title !== b && (_titoli[n.title.toLowerCase()] || 0) === 1) return n.title
        return (_nomi[b.toLowerCase()] || 0) > 1 ? id : b
    }
    property var _titoli: ({})
    signal cambiato()                   // l'indice è cambiato (dopo la rilettura)

    Timer {
        id: tCambio
        interval: 150
        onTriggered: root.ricarica()
    }
    property string _note: ""
    function ricarica() {
        chiedi("info", {}, (ok, d) => { if (ok && d) info = d })
        chiedi("list", {}, (ok, d) => {
            if (!ok || !d) return
            const j = JSON.stringify(d)
            if (j !== _note) {
                _note = j
                note = d
                const p = {}, k = {}, nomi = {}, titoli = {}
                for (const n of d) {
                    const b = n.id.split("/").pop().toLowerCase()
                    nomi[b] = (nomi[b] || 0) + 1
                    const t = n.title.toLowerCase()
                    titoli[t] = (titoli[t] || 0) + 1
                    p[n.id] = n
                    k[n.id.toLowerCase()] = true
                    k[n.id.split("/").pop().toLowerCase()] = true
                    k[n.title.toLowerCase()] = true
                    for (const a of (n.aliases || [])) k[a.toLowerCase()] = true
                }
                perId = p
                chiavi = k
                _nomi = nomi
                _titoli = titoli
            }
            if (corrente && !perId[corrente]) chiusa()
            cambiato()
            if (_correnteCambiata) { _correnteCambiata = false; correnteCambiataFuori() }
        })
        chiedi("tags", {}, (ok, d) => { if (ok && d && JSON.stringify(d) !== JSON.stringify(tags)) tags = d })
        if (corrente) caricaDettagli()
    }
    function aggiornaVoce(id) {
        chiedi("entry", { note: id }, (ok, d) => {
            if (!ok || !d) return
            const i = note.findIndex(x => x.id === id)
            if (i < 0) { tCambio.restart(); return }
            const l = note.slice()
            l[i] = d
            const p = Object.assign({}, perId)
            p[id] = d
            note = l
            perId = p
            _note = ""            // la prossima rilettura completa riallinea tutto
        })
    }
    function apriCartella(dir, poi) {
        salvaOra(() => chiedi("open", { dir: dir }, (ok, d) => {
            if (ok && d) { info = d; corrente = ""; testo = ""; storia = []; posStoria = -1; _note = ""; ricarica() }
            if (poi) poi(ok)
        }))
    }

    // --- la nota aperta -----------------------------------------------------------
    property string corrente: ""
    property string testo: ""            // come nell'editor
    property string mtime: ""           // ns, come testo (un numero perderebbe cifre)
    property string percorso: ""
    property string nomeLink: ""
    property bool sporco: false
    property bool salvando: false
    property bool conflitto: false
    property var dettagli: ({ links: [], backlinks: [] })
    property var storia: []
    property int posStoria: -1
    signal testoCaricato()               // l'editor deve prendere il testo nuovo
    signal notaAperta()                  // dopo testoCaricato, solo aprendo una nota

    readonly property var notaCorrente: perId[corrente] || null

    function apri(id, daStoria) {
        if (!id) return
        salvaOra(() => {
            chiedi("read", { note: id }, (ok, d) => {
                if (!ok || !d) return
                corrente = d.id
                percorso = d.path
                nomeLink = d.link
                mtime = d.mtime
                testo = d.text
                sporco = false
                conflitto = false
                dettagli = ({ links: [], backlinks: [] })
                testoCaricato()
                notaAperta()
                caricaDettagli()
                if (!daStoria) {
                    const s = storia.slice(0, posStoria + 1)
                    if (s[s.length - 1] !== d.id) s.push(d.id)
                    while (s.length > 100) s.shift()
                    storia = s
                    posStoria = s.length - 1
                }
            })
        })
    }
    function indietro() { if (posStoria > 0) { posStoria--; apri(storia[posStoria], true) } }
    function avanti() { if (posStoria < storia.length - 1) { posStoria++; apri(storia[posStoria], true) } }
    function chiusa() {
        corrente = ""; testo = ""; sporco = false; conflitto = false
        dettagli = ({ links: [], backlinks: [] })
        testoCaricato()
    }
    function caricaDettagli() {
        const id = corrente
        chiedi("details", { note: id }, (ok, d) => { if (ok && d && id === corrente) dettagli = d })
    }
    // l'editor ha cambiato il testo
    function modificato(t) {
        if (t === testo) return
        testo = t
        sporco = true
        tSalva.restart()
    }
    Timer { id: tSalva; interval: 900; onTriggered: root.salva(false) }
    // chi aspetta la fine del salvataggio (cambio di nota, rinomina…)
    property var _dopo: []
    function _svuota() { const l = _dopo; _dopo = []; for (const f of l) f() }
    function salva(forza, poi) {
        if (poi) _dopo.push(poi)
        if (salvando) return            // finito questo, si salva di nuovo se serve
        if (!corrente || (!sporco && !forza)) { _svuota(); return }
        const t = testo, id = corrente
        salvando = true
        chiedi("save", { note: id, text: t, mtime: mtime || "0", force: !!forza }, (ok, d, m) => {
            salvando = false
            if (id === corrente) {
                if (ok && d) {
                    mtime = d.mtime
                    conflitto = false
                    if (testo === t) sporco = false
                } else if (m && m.conflict) {
                    conflitto = true
                }
            }
            // scritto altro nel frattempo: un altro giro
            if (id === corrente && ok && sporco && !conflitto) salva(false)
            else _svuota()
        })
    }
    // prima di cambiare nota o cartella: le modifiche si salvano subito
    function salvaOra(poi) {
        tSalva.stop()
        if (corrente && sporco && conflitto) {
            // in conflitto: le modifiche di qui vanno in una nota a parte
            // (il file su disco resta quello dell'altro programma)
            const t = testo, tit = (notaCorrente ? notaCorrente.title : corrente) + " (" + tr("ui.zk_copia_conflitto") + ")"
            sporco = false; conflitto = false
            chiedi("create", { title: tit, folder: cartellaDi(corrente), text: t.replace(/^\s*#[ \t]+.*\n?/, "") }, () => poi())
            return
        }
        if (corrente && sporco) salva(false, poi)
        else poi()
    }
    // il file della nota è cambiato da fuori: si rilegge, se non ci sono
    // modifiche qui (altrimenti il salvataggio segnala il conflitto)
    function correnteCambiataFuori() {
        if (!corrente) return
        const id = corrente
        chiedi("read", { note: id }, (ok, d) => {
            if (!ok || !d || id !== corrente || d.mtime === mtime) return
            if (sporco) { conflitto = true; return }
            mtime = d.mtime
            if (d.text !== testo) { testo = d.text; testoCaricato() }
        })
    }
    function ricaricaDaDisco() {
        const id = corrente
        tSalva.stop()
        sporco = false; conflitto = false
        chiedi("read", { note: id }, (ok, d) => {
            if (!ok || !d || id !== corrente) return
            mtime = d.mtime; testo = d.text
            testoCaricato()
        })
    }

    // --- cerca e sostituisci nella nota (Ricerca.qml, la stessa di Core:Edit) --------
    // la richiesta è quella di «corewmctl edit find», con il testo dentro; la
    // fa corewm-zk, in disparte. Restituisce chi può fermarla.
    function cerca(richiesta, poi) {
        const r = Object.assign({}, richiesta), t = r.text
        delete r.text
        const g = { running: true }
        chiedi("find", { text: t, find: r, live: r.limit > 0 }, (ok, d) => {
            if (!g.running) return
            if (ok && d && d.code === "superseded") return
            poi(ok && !!d && d.error === undefined, ok && d ? d : { error: tr("ui.zk_motore_fermo") })
        })
        return g
    }
    // testo in una riga per le anteprime: a capo e tab si vedono
    function inRiga(s, max) {
        s = String(s)
        if (max && s.length > max) s = s.slice(0, max) + "…"
        return s.replace(/\n/g, "↵").replace(/\t/g, "→")
    }
    function esc(s) { return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/ /g, "&nbsp;") }
    // i tasti come si scrivono nella lingua («Ctrl+Maiusc+S»)
    function tasti(s) { return s ? s.replace(/Shift/g, tr("ui.ed_t_maiusc")) : "" }

    // --- operazioni -----------------------------------------------------------------
    function crea(titolo, cartella, corpo, tag) {
        salvaOra(() => chiedi("create", { title: titolo, folder: cartella || "", text: corpo || "", tags: tag || [] }, (ok, d) => {
            if (ok && d) { apri(d.id); avviso = tr("ui.zk_creata", titolo) }
        }))
    }
    function rinomina(id, titolo, cartella, poi) {
        salvaOra(() => chiedi("rename", { note: id, title: titolo, folder: cartella || "" }, (ok, d) => {
            if (ok && d) {
                avviso = d.links > 0 ? tr("ui.zk_rinominata_link", d.links, d.updated.length) : tr("ui.zk_rinominata")
                if (id === corrente) {
                    // la storia segue il nuovo nome
                    storia = storia.map(x => x === id ? d.id : x)
                    corrente = ""
                    apri(d.id, true)
                }
            }
            if (poi) poi(ok)
        }))
    }
    function elimina(id) {
        tSalva.stop()
        if (id === corrente) sporco = false
        chiedi("delete", { note: id }, ok => {
            if (!ok) return
            avviso = tr("ui.zk_eliminata")
            storia = storia.filter(x => x !== id)
            posStoria = Math.min(posStoria, storia.length - 1)
            if (id === corrente) { chiusa(); if (posStoria >= 0) apri(storia[posStoria], true) }
        })
    }
    function collega(fonte, riga, bersaglio, poi) {
        const fatto = () => chiedi("link", { note: fonte, offset: riga.offset, term: riga.term, target: bersaglio }, ok => {
            if (ok && fonte === corrente) ricaricaDaDisco()
            if (poi) poi(ok)
        })
        // la fonte è la nota aperta: prima si salva
        if (fonte === corrente) salvaOra(fatto)
        else fatto()
    }
    // un [[collegamento]] cliccato: la nota, o una nuova se non c'è
    function seguiLink(bersaglio) {
        chiedi("resolve", { note: corrente, target: bersaglio }, (ok, d) => {
            if (!ok) return
            if (d && d.id) apri(d.id)
            else crea(bersaglio.replace(/[#^].*$/, ""), "")
        })
    }
    function impostaNomi(v) { chiedi("settings", { value: v }, (ok, d) => { if (ok && d) info = d }) }

    // l'avviso sparisce da sé
    Timer { id: tAvviso; interval: 4000; onTriggered: root.avviso = "" }
    onAvvisoChanged: if (avviso) tAvviso.restart()

    // colore di un tag (sempre lo stesso per lo stesso tag)
    readonly property var tavolozza: [c.accent, c.production, c.maintenance, "#3ddc84", "#8f7bff", "#4aa8ff", "#e0e060", "#ff8a5c"]
    function coloreTag(t) {
        if (!t) return c.dim_text
        const radice = t.split("/")[0]
        let h = 0
        for (let i = 0; i < radice.length; i++) h = (h * 31 + radice.charCodeAt(i)) >>> 0
        return tavolozza[h % tavolozza.length]
    }
    function cartellaDi(id) { const i = id.lastIndexOf("/"); return i < 0 ? "" : id.slice(0, i) }
    function dataBreve(ns) {
        const d = new Date(ns / 1e6)
        const due = n => (n < 10 ? "0" : "") + n
        const oggi = new Date()
        if (d.toDateString() === oggi.toDateString()) return due(d.getHours()) + ":" + due(d.getMinutes())
        return due(d.getDate()) + "/" + due(d.getMonth() + 1) + "/" + d.getFullYear()
    }

    Component.onCompleted: {
        chiedi("texts", {}, (ok, d) => { if (ok && d) { testi = d.texts; lingua = d.language } })
        if (ctl) { procTema.avvia(); procConfig.avvia() }
        ricarica()
    }
}
