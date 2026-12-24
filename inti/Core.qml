// Inti — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Stato condiviso di Inti: tema attivo e testi di Core:WM, l'elenco dei
// temi, la bozza dell'editor e le chiamate a corewmctl. Offre ai componenti
// comuni della shell (Smussato, Pulsante…) gli stessi nomi del Core della
// shell.
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string ctl: Quickshell.env("COREWM_CTL") || "corewmctl"
    property string sezione: "themes"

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
    property var config: ({})
    property string errore: ""
    property string avviso: ""

    function alfa(colore, a) { const q = Qt.color(colore); return Qt.rgba(q.r, q.g, q.b, a) }
    // icona del tema per nome (Tendina della shell; le icone originali dei
    // programmi le conosce solo la shell)
    function iconaPerNome(n) { return n ? Quickshell.iconPath(n, true) : "" }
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
    function valoreConfig(chiave) {
        const i = chiave.indexOf(".")
        if (i > 0) {
            const t = config[chiave.slice(0, i)]
            if (t && typeof t === "object" && !Array.isArray(t)) return t[chiave.slice(i + 1)]
        }
        return config[chiave]
    }
    function salvaConfig(chiave, valore) {}
    function paginaInScorrimento() { return false }
    function segnaScorrimento() {}
    // il contagocce è della shell: in Inti il selettore lo nasconde
    function apriContagocce(f) {}

    // --- chiamate a corewmctl ------------------------------------------------
    component Chiamata: Process {
        id: p
        property var fatto: function (d) {}
        function avvia() { running = false; running = true }
        stdout: StdioCollector {
            onStreamFinished: { if (!text) return; try { p.fatto(JSON.parse(text)) } catch (e) { p.fatto(null) } }
        }
        stderr: StdioCollector { onStreamFinished: if (text) root.errore = text.trim().replace(/^corewmctl:\s*/, "") }
    }
    // tema e temi si assegnano solo se cambiano: un oggetto nuovo ridisegna tutto
    property string _tema: ""
    property string _temi: ""
    Chiamata {
        id: procTema
        command: [root.ctl, "--json", "theme"]
        fatto: d => { if (!d) return; const j = JSON.stringify(d); if (j !== root._tema) { root._tema = j; root.tema = d } }
    }
    Chiamata { id: procTesti; command: [root.ctl, "--json", "texts"]; fatto: d => { if (d) { root.testi = d.texts; root.lingua = d.language } } }
    Chiamata { id: procConfig; command: [root.ctl, "--json", "config"]; fatto: d => { if (d) root.config = d } }
    property var temi: []
    Chiamata {
        id: procTemi
        command: [root.ctl, "--json", "themes-all"]
        fatto: d => { if (!d) return; const j = JSON.stringify(d); if (j !== root._temi) { root._temi = j; root.temi = d } }
    }
    function aggiorna() { procTema.avvia(); procTemi.avvia(); procConfig.avvia() }
    // il tema si può cambiare anche dalla shell o da corewmctl
    Timer { interval: 5000; running: true; repeat: true; onTriggered: { procTema.avvia(); procTemi.avvia() } }

    Component.onCompleted: { procTesti.avvia(); aggiorna(); caricaNotifiche() }

    // --- comandi con l'esito ----------------------------------------------------
    component Azione: Process {
        id: az
        property var poi: null
        stdout: StdioCollector { id: uscita }
        stderr: StdioCollector {
            onStreamFinished: if (text.trim()) root.errore = text.trim().replace(/^corewmctl:\s*/, "")
        }
        onExited: (codice) => {
            if (codice === 0) root.errore = ""
            let d = null
            try { d = JSON.parse(uscita.text) } catch (e) {}
            if (az.poi) az.poi(codice, d)
        }
    }
    function esegui(argv, poi) {
        const p = cAzione.createObject(root, { command: [ctl].concat(argv), poi: function (c, d) { if (poi) poi(c, d); p.destroy() } })
        p.running = true
    }
    Component { id: cAzione; Azione {} }

    readonly property string attivo: tema.name || ""
    function nomeTema(n) { const t = temi.find(x => x.name === n); return t ? (t.title || t.name) : n }

    function applicaTema(nome) {
        esegui(["--json", "theme-set", nome], function (c) { if (c === 0) { root.avviso = root.tr("ui.in_applicato", nomeTema(nome)); aggiorna() } })
    }
    function eliminaTema(nome) {
        esegui(["--json", "theme-del", nome], function (c) {
            if (c !== 0) return
            if (bozzaDi === nome) bozzaDi = ""
            aggiorna()
        })
    }
    function espandi(p) { p = String(p || "").trim(); return p.indexOf("~") === 0 ? (Quickshell.env("HOME") || "") + p.slice(1) : p }
    function esportaTema(nome, percorso) {
        percorso = espandi(percorso)
        if (!percorso) return
        esegui(["theme-export", nome, percorso], function (c) { if (c === 0) root.avviso = root.tr("ui.in_esportato", percorso) })
    }
    function importaTema(percorso) {
        percorso = espandi(percorso)
        if (!percorso) return
        esegui(["--json", "theme-import", percorso], function (c, d) {
            if (c !== 0 || !d) return
            root.avviso = root.tr("ui.in_importato", d.title || d.name)
            aggiorna()
        })
    }

    // --- editor -------------------------------------------------------------
    // bozza: copia del tema in modifica; bozzaDi: il tema da cui viene
    // (un tema proprio si riscrive, uno di serie si salva come nuovo)
    property var bozza: null
    property string bozzaDi: ""
    property bool bozzaDiSerie: false
    property bool modificata: false
    // il tema aperto (per Ripristina) e un contatore che i campi di testo
    // seguono: si riscrivono solo quando arriva un tema, non a ogni tasto
    property string bozzaOrigine: ""
    property int caricata: 0
    function copia(o) { return JSON.parse(JSON.stringify(o)) }

    // apre un tema nell'editor: quello attivo con i colori scelti nelle
    // impostazioni (com'è sullo schermo), gli altri come sono scritti
    function apriNellEditor(nome) {
        const argv = nome === attivo ? ["--json", "theme"] : ["--json", "theme-raw", nome]
        esegui(argv, function (c, d) {
            if (c !== 0 || !d) return
            root.bozza = d
            root.bozzaDi = d.user ? d.name : ""
            root.bozzaDiSerie = !d.user
            root.bozzaOrigine = d.name
            root.modificata = false
            root.caricata++
            root.sezione = "editor"
        })
    }
    function metti(gruppo, chiave, valore) {
        if (!bozza) return
        // stesso valore (anche i campi riscritti dopo un caricamento): niente
        const prima = gruppo ? (bozza[gruppo] || {})[chiave] : bozza[chiave]
        if (prima === valore || ((prima === undefined || prima === null) && valore === "")) return
        const b = copia(bozza)
        if (gruppo) b[gruppo][chiave] = valore
        else b[chiave] = valore
        // un fondo nuovo può cambiare lo schema
        if (gruppo === "colors" && chiave === "background") b.scheme = schemaDi(valore)
        bozza = b
        modificata = true
    }
    // salva la bozza: come nuovo tema (dal titolo) o sopra quello di origine
    function salvaBozza(nuovo, applica) {
        if (!bozza) return
        const b = copia(bozza)
        if (!String(b.title || "").trim()) b.title = tr("ui.in_senza_titolo")
        b.title = String(b.title).trim()
        // un tema nuovo con il titolo di un altro: si numera ("Amber 2")
        if (nuovo || !bozzaDi) {
            const usati = temi.map(t => t.title || t.name)
            if (usati.indexOf(b.title) >= 0) {
                let n = 2
                while (usati.indexOf(b.title + " " + n) >= 0) n++
                b.title = b.title + " " + n
            }
        }
        const argv = ["--json", "theme-put"]
        if (!nuovo && bozzaDi) argv.push(bozzaDi)
        if (applica) argv.push("--apply")
        argv.push("--data", JSON.stringify(b))
        esegui(argv, function (c, d) {
            if (c !== 0 || !d) return
            root.bozza = d
            root.bozzaDi = d.name
            root.bozzaDiSerie = false
            root.bozzaOrigine = d.name
            root.modificata = false
            root.caricata++
            root.avviso = root.tr(applica ? "ui.in_salvato_applicato" : "ui.in_salvato", d.title || d.name)
            aggiorna()
        })
    }

    // --- notifiche: storico, regole per app, Non disturbare ------------------------
    property var impNotifiche: ({ history: true, keep_days: 30, keep_entries: 5000, dnd_until: "", rules: [] })
    property var appNotifiche: []
    property var storico: []
    property bool storicoCaricato: false
    Chiamata { id: procNotifImp; command: [root.ctl, "--json", "notif-settings"]; fatto: d => { if (d) root.impNotifiche = d } }
    Chiamata { id: procNotifApps; command: [root.ctl, "--json", "notif-apps"]; fatto: d => { if (d) root.appNotifiche = d } }
    function caricaNotifiche() { procNotifImp.avvia(); procNotifApps.avvia() }
    // l'ultima ricerca vince: una risposta più vecchia non sovrascrive
    property int _ricerca: 0
    function cercaStorico(testo, app, critiche) {
        const argv = ["--json", "notif-history", "--limit", "500"]
        if (testo) argv.push("--search", testo)
        if (app) argv.push("--app", app)
        if (critiche) argv.push("--critical")
        const n = ++_ricerca
        esegui(argv, function (c, d) { if (n === root._ricerca && c === 0 && d) { root.storico = d; root.storicoCaricato = true } })
    }
    function svuotaStorico(poi) {
        esegui(["--json", "notif-history", "--clear"], function (c) { if (c === 0) { root.storico = []; root.appNotifiche = []; procNotifApps.avvia(); if (poi) poi() } })
    }
    // comandi che restituiscono le impostazioni aggiornate
    function notif(argv, avviso) {
        esegui(["--json"].concat(argv), function (c, d) {
            if (c !== 0 || !d) return
            root.impNotifiche = d
            if (avviso) root.avviso = avviso
        })
    }
    function regolaDi(app) {
        const k = String(app).trim().toLowerCase()
        return (impNotifiche.rules || []).find(r => String(r.app).trim().toLowerCase() === k) || null
    }
    function impostaRegola(app, chiave, valore) { notif(["notif-rule", app, chiave + "=" + valore]) }
    function togliRegola(app) { notif(["notif-rule-del", app]) }
    function provaSuono(s) { if (s && s !== "none") esegui(["notif-sound", s]) }
    // orario di Non disturbare: [services] do_not_disturb in corewm.toml
    function salvaOrarioDnd(v) {
        esegui(["--json", "config-set", "services.do_not_disturb", v], function (c, d) {
            if (c !== 0) return
            if (d) root.config = d
            // la shell rilegge configurazione e impostazioni delle notifiche
            root.esegui(["shell-call", "notifications", "reload"])
            root.avviso = root.tr("ui.in_dnd_orario_salvato")
        })
    }

    // --- sfondi: [wallpapers] in corewm.toml --------------------------------------
    property var uscite: []
    Chiamata { id: procUscite; command: [root.ctl, "--json", "outputs"]; fatto: d => root.uscite = (d && d.list ? d.list.filter(o => o.active) : []) }
    function caricaUscite() { procUscite.avvia(); procConfig.avvia() }
    // cartella delle immagini dell'utente (xdg-user-dir), altrimenti ~/Pictures
    property string cartellaImmagini: (Quickshell.env("HOME") || "") + "/Pictures"
    Process {
        command: ["xdg-user-dir", "PICTURES"]
        running: true
        stdout: StdioCollector { onStreamFinished: { const t = text.trim(); if (t && t !== Quickshell.env("HOME")) root.cartellaImmagini = t } }
    }
    function salvaSfondo(monitor, valore) {
        esegui(["--json", "config-set", "wallpapers." + monitor, valore], function (c, d) {
            if (c !== 0) return
            if (d) root.config = d
            // la shell rilegge corewm.toml e cambia lo sfondo
            root.esegui(["shell-call", "config", "reload"])
            root.avviso = root.tr(valore ? "ui.in_sf_salvato" : "ui.in_sf_tolto")
        })
    }
    // voce di [wallpapers] → { tipo, colore, da, a, angolo, percorso, modo, ogni, aCaso }
    function leggiSfondo(v) {
        const o = { tipo: "serie", colore: "#000000", da: "#000000", a: "#19f0ff", angolo: 0, percorso: "", modo: "fill", ogni: 30, aCaso: false, trama: "network", cella: 46, seme: 1, luce: 100 }
        v = String(v || "")
        const nomi = { riempi: "fill", adatta: "fit", estendi: "stretch", centra: "center", affianca: "tile" }
        if (!v) return o
        if (v === "theme") { o.tipo = "tema"; return o }
        if (v === "default") return o
        if (v.indexOf("#") === 0) { o.tipo = "tinta"; o.colore = v; return o }
        if (v.indexOf("gradient:") === 0) {
            const p = v.slice(9).split(",")
            o.tipo = "sfumatura"; o.da = p[0] || o.da; o.a = p[1] || o.a; o.angolo = Number(p[2] || 0)
            return o
        }
        if (v.indexOf("neon:") === 0) {
            const p = v.slice(5).split("|")
            o.tipo = "neon"; o.trama = p[0]
            for (const x of p.slice(1)) {
                const n = Number(x.split("=")[1])
                if (isNaN(n)) continue
                if (x.indexOf("cell=") === 0) o.cella = n
                else if (x.indexOf("seed=") === 0) o.seme = n
                else if (x.indexOf("glow=") === 0) o.luce = n
            }
            return o
        }
        const parti = v.split("|")
        o.percorso = parti[0]
        o.tipo = o.percorso.slice(-1) === "/" ? "cartella" : "immagine"
        for (const x of parti.slice(1)) {
            const m = nomi[x] || x
            if (["fill", "fit", "stretch", "center", "tile"].indexOf(m) >= 0) o.modo = m
            else if (x.indexOf("every=") === 0) o.ogni = Math.max(1, Number(x.slice(6)) || 30)
            else if (x === "shuffle") o.aCaso = true
        }
        return o
    }
    function voceNeon(t, cella, seme, luce) {
        return "neon:" + t + (Math.round(cella) !== 46 ? "|cell=" + Math.round(cella) : "") + (Math.round(seme) !== 1 ? "|seed=" + Math.round(seme) : "")
            + (Math.round(luce) !== 100 ? "|glow=" + Math.round(luce) : "")
    }
    // le trame al neon: identificativo e nome
    readonly property var trameNeon: ["cells", "network", "nodes", "horizon"]
    // per un monitor lo sfondo di serie va scritto ("default"): la voce vuota
    // vorrebbe dire "come tutti i monitor"
    function scriviSfondo(o, monitor) {
        switch (o.tipo) {
        case "serie": return monitor && monitor !== "all" ? "default" : ""
        case "tema": return "theme"
        case "neon": return voceNeon(o.trama, o.cella, o.seme, o.luce)
        case "tinta": return o.colore
        case "sfumatura": return "gradient:" + o.da + "," + o.a + (o.angolo ? "," + Math.round(o.angolo) : "")
        case "immagine": return o.percorso + (o.modo !== "fill" ? "|" + o.modo : "")
        case "cartella": {
            let p = o.percorso
            if (p.slice(-1) !== "/") p += "/"
            return p + (o.modo !== "fill" ? "|" + o.modo : "") + (o.ogni !== 30 ? "|every=" + Math.round(o.ogni) : "") + (o.aCaso ? "|shuffle" : "")
        }
        }
        return ""
    }

    // --- colori (come themes.go) ---------------------------------------------
    function valido(h) { return /^#[0-9a-fA-F]{6}$/.test(String(h || "").trim()) }
    function rgb(h) { const v = parseInt(h.slice(1), 16); return [v >> 16 & 255, v >> 8 & 255, v & 255] }
    function mescola(a, b, f) {
        if (!valido(a) || !valido(b)) return a
        const x = rgb(a), y = rgb(b)
        let s = "#"
        for (let i = 0; i < 3; i++) s += ("0" + Math.round(x[i] + (y[i] - x[i]) * f).toString(16)).slice(-2)
        return s
    }
    function luminanza(h) {
        if (!valido(h)) return -1
        const l = v => { const x = v / 255; return x <= 0.04045 ? x / 12.92 : Math.pow((x + 0.055) / 1.055, 2.4) }
        const c = rgb(h)
        return 0.2126 * l(c[0]) + 0.7152 * l(c[1]) + 0.0722 * l(c[2])
    }
    function schemaDi(fondo) { return luminanza(fondo) > 0.179 ? "light" : "dark" }
    // contrasto WCAG tra due colori (1-21)
    function contrasto(a, b) {
        const x = luminanza(a), y = luminanza(b)
        if (x < 0 || y < 0) return 0
        return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05)
    }
    // ricalcola la tavolozza dai colori primario e secondario sul fondo
    function deriva(primario, secondario) {
        if (!bozza) return
        const b = copia(bozza)
        const c = b.colors
        const chiaro = (b.scheme || schemaDi(c.background)) === "light"
        if (valido(primario)) {
            primario = primario.toLowerCase()
            c.primary = primario
            c.accent = primario; c.test = primario
            if (chiaro) {
                c.surface = mescola(c.background, "#ffffff", 0.5)
                c.panel = mescola(c.background, primario, 0.10)
                c.inactive_line = mescola(c.background, primario, 0.38)
                c.text = mescola("#050a10", primario, 0.12)
            } else {
                c.surface = mescola(c.background, primario, 0.03)
                c.panel = mescola(c.background, primario, 0.15)
                c.inactive_line = mescola(mescola(c.background, primario, 0.12), "#8090a0", 0.12)
                c.text = mescola("#ffffff", primario, 0.15)
            }
            c.dim_text = mescola(c.text, c.background, 0.42)
        }
        if (valido(secondario)) {
            secondario = secondario.toLowerCase()
            c.secondary = secondario
            c.critical = secondario; c.production = secondario
        }
        bozza = b
        modificata = true
    }
}
