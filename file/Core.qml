// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Stato condiviso di Core:File, il file manager di Core:WM: tema e testi di
// Core:WM (da corewmctl), opzioni ([file] di corewm.toml), il motore
// (corewmctl fm-serve, a righe JSON), appunti e lavori in corso. Offre ai
// componenti comuni della shell (Smussato, Pulsante…) gli stessi nomi del
// Core della shell.
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string ctl: Quickshell.env("COREWM_CTL") || "corewmctl"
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
    // indirizzo file:// di un percorso (con #, ? e %); per FolderListModel, che
    // lo legge due volte, i caratteri speciali vanno protetti due volte
    function urlDi(p) { return "file://" + encodeURI(p).replace(/#/g, "%23").replace(/\?/g, "%3F") }
    function urlCartella(p) { return /[#?%]/.test(p) ? urlDi(urlDi(p).slice(7)) : urlDi(p) }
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
    property var config: ({ file: {} })
    property string errore: ""

    // CoreHack Mono, il carattere del tema di default: Core:File ne porta una
    // copia, così ce l'ha anche senza Core:WM installato
    FontLoader { source: Qt.resolvedUrl("CoreHackMono.ttf") }
    FontLoader { source: Qt.resolvedUrl("CoreHackMono-Bold.ttf") }

    function alfa(colore, a) { const q = Qt.color(colore); return Qt.rgba(q.r, q.g, q.b, a) }
    // icona del tema per nome (Tendina della shell; le icone originali dei
    // programmi le conosce solo la shell)
    function iconaPerNome(n) { return n ? Quickshell.iconPath(n, true) : "" }
    // gradiente chiaro-scuro, come nella shell (gradiente, gradiente_pulsanti)
    readonly property real gradiente: (config.gradient === undefined || config.gradient === null ? 100 : Number(config.gradient)) / 100
    // gradiente dei pulsanti: in proporzione al generale (-1 o assente = uguale)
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
    // come tr, ma con la forma singolare (chiave_1) quando n è 1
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
    function salvaConfig(chiave, valore) {
        procConfigSet.command = [ctl, "--json", "config-set", chiave].concat(valore ? [valore] : [])
        procConfigSet.avvia()
    }
    // opzioni di Core:File con i valori di serie
    readonly property var serie: ({ view: "list", icons: "32", hidden: "false", order: "name", descending: "false",
        folders_first: "true", dual: "false", preview: "false", thumbnails: "true", click: "double", confirm: "true",
        trash: "true", date: "relative", sizes: "readable", col_size: "true", col_date: "true",
        col_permissions: "true", col_owner: "false", col_type: "false", sidebar: "true",
        separate_process: "false", font: "", font_size: "", preview_width: "" })
    function opz(k) { const v = (config.file || {})[k]; return (v === undefined || v === "") ? serie[k] : v }
    // carattere e corpo di elenchi, colonne, icone e barra dei percorsi
    // ([file] font e font_size); il resto dell'interfaccia segue il tema
    readonly property string carattere: opz("font") || fontMono
    readonly property int corpo: Math.max(8, Math.min(32, Number(opz("font_size")) || px(12, "text")))
    // testi secondari (dimensioni, date, nomi sotto le icone): un punto in meno
    readonly property int corpoPiccolo: Math.max(8, corpo - 1)
    function opzSi(k) { return opz(k) === "true" }

    component Chiamata: Process {
        id: p
        property var fatto: function (d) {}
        function avvia() { running = false; running = true }
        stdout: StdioCollector {
            onStreamFinished: { if (!text) return; try { p.fatto(JSON.parse(text)) } catch (e) {} }
        }
        stderr: StdioCollector { onStreamFinished: if (text) root.errore = text.trim().replace(/^corewmctl:\s*/, "") }
    }
    // si riassegna solo se cambia: ogni nuova assegnazione ricalcola gli elenchi
    property string _tema: ""
    property string _config: ""
    function nuovaConfig(d) {
        if (!d.file) d.file = {}
        const j = JSON.stringify(d)
        if (j !== _config) { _config = j; config = d }
    }
    Chiamata { id: procTema; command: [root.ctl, "--json", "theme"]; fatto: d => { const j = JSON.stringify(d); if (j !== root._tema) { root._tema = j; root.tema = d } } }
    Chiamata { id: procTesti; command: [root.ctl, "--json", "texts"]; fatto: d => { root.testi = d.texts; root.lingua = d.language } }
    Chiamata { id: procConfig; command: [root.ctl, "--json", "config"]; fatto: d => root.nuovaConfig(d) }
    Chiamata { id: procConfigSet; fatto: d => { root.nuovaConfig(d); root.errore = "" } }
    // il tema e le opzioni possono cambiare dalla shell: si rileggono
    Timer {
        interval: 3000; running: true; repeat: true
        onTriggered: { procTema.avvia(); procConfig.avvia() }
    }
    Component.onCompleted: { procTesti.avvia(); procTema.avvia(); procConfig.avvia(); aggiornaIndice() }

    // Monarch (se installato): l'analisi dello spazio occupato di una cartella
    property string monarch: ""
    Process {
        running: true
        command: ["sh", "-c", "command -v corewm-monarch"]
        stdout: StdioCollector { onStreamFinished: root.monarch = text.trim().split("\n")[0] }
    }
    function analizzaSpazio(p) { if (monarch) Quickshell.execDetached([monarch, "space", p]) }

    // --- indice dei documenti (Core:Index, corewm-index) ---------------------
    // facoltativo: senza il programma le sue funzioni non compaiono
    readonly property string indice: Quickshell.env("COREWM_INDEX") || "corewm-index"
    property var statoIndice: null          // corewm-index status (null = non installato)
    readonly property bool indiceAttivo: statoIndice !== null
    property var tagIndice: []              // i tag più usati (barra laterale)
    signal tagCambiati()
    Component {
        id: compIndice
        Process {
            id: pi
            property var fatto: null
            property var sbagliato: null
            property string uscita: ""
            property string errori: ""
            stdout: StdioCollector { onStreamFinished: pi.uscita = text }
            stderr: StdioCollector { onStreamFinished: pi.errori = text }
            onExited: code => {
                // gli StdioCollector chiudono dopo l'uscita: si aspetta un giro
                Qt.callLater(() => {
                    if (code === 0) {
                        let d = null
                        try { d = pi.uscita.trim() ? JSON.parse(pi.uscita) : null } catch (e) {}
                        if (pi.fatto) pi.fatto(d)
                    } else if (pi.sbagliato) pi.sbagliato(pi.errori.trim().replace(/^corewm-index:\s*/, "") || ("exit " + code))
                    pi.destroy()
                })
            }
        }
    }
    // esegue corewm-index --json ARGOMENTI…
    function indiceEsegui(argomenti, fatto, sbagliato) {
        const p = compIndice.createObject(root, { command: [indice, "--json"].concat(argomenti), fatto: fatto || null, sbagliato: sbagliato || null })
        p.running = true
    }
    function aggiornaIndice() {
        indiceEsegui(["status"], d => root.statoIndice = d, () => root.statoIndice = null)
        indiceEsegui(["tags", "--limit", "40"], d => root.tagIndice = d || [], () => root.tagIndice = [])
    }
    // cambia i tag di uno o più file (azione: tag-add, tag-remove, tag-restore)
    function cambiaTag(azione, tag, percorsi, fatto) {
        indiceEsegui([azione, tag].concat(percorsi), d => { root.tagCambiati(); root.aggiornaIndice(); if (fatto) fatto(d) },
                     e => root.errore = e)
    }
    Timer { interval: 300000; running: true; repeat: true; onTriggered: root.aggiornaIndice() }
    // estratto della ricerca (\x02 … \x03 intorno alle parole trovate) e tag
    function evidenzia(v) {
        const esc = s => String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
        let t = v.snippet ? esc(v.snippet).replace(/\u0002/g, "<font color='" + c.accent + "'>").replace(/\u0003/g, "</font>") : ""
        if (v.tags && v.tags.length)
            t = "<font color='" + c.maintenance + "'>#" + v.tags.slice(0, 3).map(esc).join(" #") + "</font>" + (t ? "  " + t : "")
        return t
    }

    // --- icone ---------------------------------------------------------------
    function iconaDi(v, lato) {
        if (!v) return ""
        if (v.dir) {
            const n = v.name
            if (v.path === home) return Quickshell.iconPath("user-home", true) || Quickshell.iconPath("folder", true)
            if (v.type === "link") return Quickshell.iconPath("folder-remote", true) || Quickshell.iconPath("folder", true)
            return Quickshell.iconPath("folder", true)
        }
        let p = Quickshell.iconPath(v.icon, true)
        if (p) return p
        const m = v.mime || ""
        const gen = m.indexOf("image/") === 0 ? "image-x-generic" : m.indexOf("video/") === 0 ? "video-x-generic"
            : m.indexOf("audio/") === 0 ? "audio-x-generic"
            : /zip|tar|compress|rar|7z|xz|bzip|zstd/.test(m) ? "package-x-generic"
            : (v.executable || /executable|shellscript/.test(m)) ? "application-x-executable"
            : "text-x-generic"
        return Quickshell.iconPath(gen, true) || Quickshell.iconPath("text-x-generic", true)
    }

    // ordine naturale: "file2" prima di "file10", senza badare alle maiuscole
    function naturale(a, b) {
        const x = a.toLowerCase().match(/\d+|\D+/g) || [], y = b.toLowerCase().match(/\d+|\D+/g) || []
        for (let i = 0; i < Math.min(x.length, y.length); i++) {
            const p = x[i], q = y[i]
            const np = p.charCodeAt(0) >= 48 && p.charCodeAt(0) <= 57, nq = q.charCodeAt(0) >= 48 && q.charCodeAt(0) <= 57
            if (np && nq) {
                const d = Number(p) - Number(q)
                if (d !== 0) return d
                if (p.length !== q.length) return p.length - q.length
            } else if (p !== q) return p < q ? -1 : 1
        }
        return x.length - y.length || (a < b ? -1 : a > b ? 1 : 0)
    }

    // --- archivi ----------------------------------------------------------------
    // il formato di un archivio dal nome (come ArchiveKind di corewmctl), "" se non lo è
    function tipoArchivio(nome) {
        const n = String(nome).toLowerCase()
        const l = [[".tar.gz", "tar.gz"], [".tgz", "tar.gz"], [".tar.bz2", "tar.bz2"], [".tbz2", "tar.bz2"], [".tbz", "tar.bz2"],
                   [".tar.xz", "tar.xz"], [".txz", "tar.xz"], [".tar.zst", "tar.zst"], [".tzst", "tar.zst"], [".tar.lz", "tar.lz"],
                   [".tar.lzma", "tar.lzma"], [".tar", "tar"], [".zip", "zip"], [".jar", "zip"], [".7z", "7z"], [".rar", "7z"],
                   [".iso", "7z"], [".cab", "7z"], [".7z.001", "7z"], [".zip.001", "7z"],
                   // un file solo, compresso: si estrae il file
                   [".gz", "gz"], [".bz2", "bz2"], [".xz", "xz"], [".zst", "zst"], [".lz", "lz"], [".lzma", "lzma"]]
        for (const [s, k] of l) if (n.endsWith(s)) return k
        return ""
    }
    // un file compresso da solo (non un archivio con più voci)
    function fileCompresso(nome) { return ["gz", "bz2", "xz", "zst", "lz", "lzma"].indexOf(tipoArchivio(nome)) >= 0 }
    // il nome senza estensione d'archivio ("dati.tar.gz" → "dati")
    function senzaArchivio(nome) {
        const n = String(nome).toLowerCase()
        for (const s of [".tar.gz", ".tar.bz2", ".tar.xz", ".tar.zst", ".tar.lzma", ".tar.lz", ".7z.001", ".zip.001", ".tgz", ".tbz2",
                         ".tbz", ".txz", ".tzst", ".tar", ".zip", ".jar", ".7z", ".rar", ".iso", ".cab",
                         ".gz", ".bz2", ".xz", ".zst", ".lzma", ".lz"])
            if (n.endsWith(s)) return nome.slice(0, nome.length - s.length)
        return nome
    }
    // formati di creazione disponibili (archive_formats), letti all'avvio
    property var formatiArchivio: []
    // GnuPG installato (cifratura a chiave pubblica)
    property bool pgp: false
    function filePgp(nome) { return /\.(gpg|pgp|asc)$/i.test(nome) }
    function fileChiave(nome) { return /\.(asc|key|pub)$/i.test(nome) }
    function formatoArchivio(id) { return formatiArchivio.find(f => f.id === id) || null }

    // --- formati ---------------------------------------------------------------
    function misura(n) {
        if (opz("sizes") === "byte") return Number(n).toLocaleString(Qt.locale(), "f", 0)
        const u = ["B", "KB", "MB", "GB", "TB"]
        let i = 0, x = Number(n)
        while (x >= 1024 && i < u.length - 1) { x /= 1024; i++ }
        return (i === 0 ? x.toFixed(0) : x.toFixed(x < 10 ? 1 : 0)) + " " + u[i]
    }
    function data(sec) {
        const d = new Date(sec * 1000)
        const f = opz("date")
        if (f === "iso") return Qt.formatDateTime(d, "yyyy-MM-dd hh:mm")
        if (f === "full_date") return Qt.formatDateTime(d, "d MMM yyyy hh:mm")
        const ora = new Date()
        const giorni = Math.floor((ora - d) / 86400000)
        if (d.toDateString() === ora.toDateString()) return tr("ui.fm_oggi") + " " + Qt.formatTime(d, "hh:mm")
        if (giorni < 2 && ora.getDate() - d.getDate() === 1) return tr("ui.fm_ieri") + " " + Qt.formatTime(d, "hh:mm")
        if (giorni < 7) return Qt.formatDateTime(d, "ddd hh:mm")
        if (d.getFullYear() === ora.getFullYear()) return Qt.formatDate(d, "d MMM")
        return Qt.formatDate(d, "d MMM yyyy")
    }

    // --- motore --------------------------------------------------------------
    // richiesta(op, campi, fatto(dati), errore(msg))
    property int prossimo: 1
    property var attese: ({})
    signal cambiato(string luogo, string percorso)
    // un lavoro finito con un esito da dire (es. chi ha firmato un file decifrato)
    signal lavoroFinito(var lavoro)
    signal trovato(int id, var voce)
    property var lavori: []          // lavori in corso e finiti da poco
    function richiesta(op, campi, fatto, sbagliato) {
        const id = prossimo++
        const r = Object.assign({ id: id, op: op }, campi || {})
        attese[id] = { fatto: fatto, sbagliato: sbagliato }
        // prima che il motore parta le righe andrebbero perse: si tengono
        if (motoreVivo) motore.write(JSON.stringify(r) + "\n")
        else inCoda.push(JSON.stringify(r))
        return id
    }
    property bool motoreVivo: false
    property var inCoda: []

    // --- miniature delle immagini: le fa corewmctl fm-serve in parallelo su
    // tutti i core e le tiene in cache; il nome lo si calcola qui (md5 di
    // "percorso\nmodifica\nlato"), così quelle già fatte si mostrano subito
    property string cartellaMiniature: ""
    signal miniaturePronte(var percorsi)
    function latoMiniatura(lato) { return lato <= 128 ? 128 : 256 }   // come thumbSide nel motore
    function urlMiniatura(v, lato) {
        if (!cartellaMiniature) return ""
        return "file://" + cartellaMiniature + "/" + Qt.md5(v.path + "\n" + v.changed + "\n" + latoMiniatura(lato * 2)) + ".png"
    }
    property var _inAttesa: ({})
    property var _coda: []
    property int _latoCoda: 0
    property var _pronte: []
    function chiediMiniatura(percorso, lato) {
        if (_inAttesa[percorso]) return
        _inAttesa[percorso] = true
        _coda.push(percorso)
        _latoCoda = Math.max(_latoCoda, lato * 2)
        raccogli.restart()
    }
    // le richieste di una cartella partono insieme, le risposte arrivano a gruppi
    Timer {
        id: raccogli
        interval: 40
        onTriggered: {
            const l = root._coda, lato = root._latoCoda
            root._coda = []; root._latoCoda = 0
            if (l.length) root.richiesta("thumbs", { paths: l, side: lato })
        }
    }
    Timer {
        id: consegna
        interval: 120
        onTriggered: { const l = root._pronte; root._pronte = []; if (l.length) root.miniaturePronte(l) }
    }
    function annullaLavoro(id) { richiesta("cancel", { job: id }) }
    function togliLavoro(id) { lavori = lavori.filter(l => l.id !== id) }
    Process {
        id: motore
        command: [root.ctl, "fm-serve"]
        running: true
        stdinEnabled: true
        stdout: SplitParser {
            onRead: riga => {
                let m
                try { m = JSON.parse(riga) } catch (e) { return }
                if (m.event === "changed") { root.cambiato(m.place, m.path); return }
                if (m.event === "found") { root.trovato(m.id, m.entry); return }
                if (m.event === "thumb") {
                    delete root._inAttesa[m.path]
                    root._pronte.push(m.path)
                    if (!consegna.running) consegna.start()
                    return
                }
                if (m.event === "job") {
                    const l = m.job
                    const altri = root.lavori.filter(x => x.id !== l.id)
                    root.lavori = altri.concat([l])
                    if (l.state === "done" || l.state === "cancelled") pulisci.restart()
                    if (l.state === "done" && l.message) root.lavoroFinito(l)
                    return
                }
                const a = root.attese[m.id]
                if (!a) return
                delete root.attese[m.id]
                if (m.ok) { if (a.fatto) a.fatto(m.payload) }
                else if (a.sbagliato) a.sbagliato(m.error)
                else root.errore = m.error
            }
        }
        stderr: SplitParser { onRead: riga => console.warn("corewm-fm:", riga) }
        onStarted: {
            root.motoreVivo = true
            root.caricaAzioni()
            if (++root.avviiMotore > 1) Qt.callLater(root.motoreRiavviato)
            root.richiesta("ciao", {}, d => root.cartellaMiniature = d.thumbs || "")
            root.richiesta("archive_formats", {}, d => root.formatiArchivio = d)
            root.richiesta("pgp_keys", {}, () => root.pgp = true, () => root.pgp = false)
            const q = root.inCoda
            root.inCoda = []
            for (const r of q) motore.write(r + "\n")
        }
        onExited: {
            root.motoreVivo = false
            // le richieste in attesa non avranno risposta
            const a = root.attese
            root.attese = {}
            for (const k in a) if (a[k].sbagliato) a[k].sbagliato(root.tr("ui.fm_motore_caduto"))
            root.lavori = root.lavori.map(l => l.state === "running" ? Object.assign({}, l, { state: "error", error: root.tr("ui.fm_motore_caduto") }) : l)
            riavvio.start()
        }
    }
    Timer { id: riavvio; interval: 1500; onTriggered: motore.running = true }

    // --- azioni personalizzate (file-actions.toml e quelle di serie) -------------
    property var azioni: []
    function caricaAzioni() { richiesta("actions", {}, d => { if (d) azioni = d }) }
    function _glob(m) {
        return new RegExp("^" + m.toLowerCase().replace(/[.+^${}()|\\[\]\\]/g, "\\$&").replace(/\*/g, ".*").replace(/\?/g, ".") + "$")
    }
    // le azioni che valgono per queste voci (file locali)
    function azioniPer(vs) {
        if (!vs.length) return []
        return azioni.filter(a => {
            if (vs.length > 1 && !a.multiple) return false
            return vs.every(v => {
                if (v.dir && !a.folders) return false
                const n = v.name.toLowerCase()
                return (a.patterns || []).some(m => _glob(m).test(n))
                    || (a.mime || []).some(m => m === v.mime || (m.endsWith("/*") && (v.mime || "").indexOf(m.slice(0, -1)) === 0))
            })
        })
    }
    property int avviiMotore: 0
    signal motoreRiavviato()
    // i lavori finiti spariscono dopo un po' (gli errori restano)
    Timer {
        id: pulisci
        interval: 4000
        onTriggered: root.lavori = root.lavori.filter(l => l.state === "running" || l.state === "error")
    }

    // --- appunti -------------------------------------------------------------
    // { op: "copia"|"taglia", luogo, percorsi }
    property var appunti: null
    function metti(op, luogo, percorsi) {
        appunti = { op: op, place: luogo, paths: percorsi }
        // anche negli appunti di sistema (per le altre app), se sono file locali
        if (luogo === "") {
            const uri = percorsi.map(p => "file://" + encodeURI(p)).join("\n")
            Quickshell.execDetached(["wl-copy", "-t", "text/uri-list", uri])
        }
    }
    function copiaTesto(t) { Quickshell.execDetached(["wl-copy", t]) }
}
