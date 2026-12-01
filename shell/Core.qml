// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
//
// Stato condiviso della shell: tema, testi (per chiave), host, documenti,
// risorse, scenari, notifiche, spazi di lavoro. I dati arrivano da corewmctl
// in JSON; l'interfaccia non contiene testi fissi, solo chiavi.
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.I3
import Quickshell.Services.Notifications

Singleton {
    id: root

    // --- percorsi e comandi -------------------------------------------------
    readonly property string ctl: Quickshell.env("COREWM_CTL") || "corewmctl"
    readonly property string dirConfig: (Quickshell.env("COREWM_CONFIG")
        || ((Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/corewm"))

    // --- tema (valori Next finché corewmctl non risponde) ---------------
    property var tema: ({
        nome: "next", titolo: "Next",
        colori: {
            fondo: "#06080e", superficie: "#0a1018", pannello: "#0f2a36",
            lineaInattiva: "#1f3242", testo: "#d8f6ff", testoTenue: "#7f97ab",
            accento: "#19f0ff", critico: "#ff2bd6", manutenzione: "#ffb020",
            produzione: "#ff2bd6", test: "#19f0ff"
        },
        forme: { fessura: 8, linea: 1, smusso: 9, animazioneMs: 120, trasparenza: 0, particelle: true },
        caratteri: { titoli: "CoreHack Mono", mono: "CoreHack Mono" }
    })
    readonly property var c: tema.colori
    readonly property var forme: tema.forme
    readonly property string fontTitoli: tema.caratteri.titoli
    readonly property string fontMono: tema.caratteri.mono
    readonly property int anim: forme.animazioneMs

    // --- testi per chiave ----------------------------------------------------
    property var testi: ({})
    property string lingua: "en"
    property var lingue: []
    property var temi: []

    // tr("ui.spazio", 3) -> "Spazio 3". Chiave mancante = la chiave stessa.
    function tr(chiave) {
        let s = testi[chiave]
        if (s === undefined) s = chiave
        let i = 1
        const args = arguments
        return s.replace(/%[sdq]/g, function () {
            return i < args.length ? String(args[i++]) : ""
        })
    }

    function alfa(colore, a) {
        const q = Qt.color(colore)
        return Qt.rgba(q.r, q.g, q.b, a)
    }

    // Colore di stato di un host (override colore > stato).
    function coloreHost(h) {
        if (!h) return c.lineaInattiva
        if (h.colore) return h.colore
        if (h.stato === "produzione") return c.produzione
        if (h.stato === "test") return c.test
        if (h.stato === "manutenzione") return c.manutenzione
        return c.lineaInattiva
    }

    // --- dati ---------------------------------------------------------------
    property var config: ({ terminale: "foot", monitor: "btop", file_manager: "thunar", preferiti: [] })
    property var hosts: []
    property var recenti: []
    property var scenari: []
    property var risorse: ({ cpu: 0, mem_usata: 0, mem_totale: 1, disco_usato: 0, disco_totale: 1,
                             carico: 0, rx_bps: 0, tx_bps: 0, batteria: -1, in_carica: false })

    // --- interfaccia ---------------------------------------------------------
    property bool anelloAperto: false
    property bool panoramicaAperta: false
    property string linguetta: ""        // host, notifiche, appunti, note, ""
    property bool linguettaFissa: false
    property var hostOpzioni: null        // host in modifica nelle opzioni
    property bool opzioniAperte: false
    property bool impostazioniAperte: false
    property string sezione: "generale"   // generale, aspetto, app, host
    property string errore: ""            // ultimo errore di corewmctl
    property var temiTutti: []

    // --- finestre di sway e loro decorazioni ---------------------------------
    property var finestre: []          // elenco completo da corewmctl
    property var mappaFinestre: ({})   // id -> finestra
    property var idFinestre: []        // solo gli id: cambia quando cambia l'insieme
    // trascinamento di una tessera: sorgente e tessera sotto il cursore
    property int trascinaDa: -1
    property int trascinaSu: -1

    function aggiornaFinestre(l) {
        const m = {}
        for (const f of l) m[f.id] = f
        finestre = l
        mappaFinestre = m
        const ids = l.map(f => f.id)
        if (ids.join(",") !== idFinestre.join(",")) idFinestre = ids
    }

    function schermo(nome) {
        const s = Quickshell.screens
        for (let i = 0; i < s.length; i++) if (s[i].name === nome) return s[i]
        return s.length > 0 ? s[0] : null
    }

    // tessera (non fluttuante) sotto un punto in coordinate globali
    function tesseraSotto(x, y, esclusa) {
        for (const f of finestre) {
            if (f.fluttuante || f.id === esclusa) continue
            const c = f.corpo
            if (x >= c.x && x < c.x + c.width && y >= c.y && y < c.y + c.height) return f.id
        }
        return -1
    }

    function comandoFinestra(id, cmd) { I3.dispatch("[con_id=" + id + "] " + cmd) }

    // opzioni dell'host di una finestra (clic destro sulla barra del titolo)
    function apriOpzioniHost(nome) {
        procHostNome.command = [ctl, "--json", "host", nome]
        procHostNome.running = true
    }
    property var nomiLingue: ({})

    function apriAnello() { aggiorna(); anelloAperto = true }
    function chiudiAnello() { anelloAperto = false }
    function alternaAnello() { anelloAperto ? chiudiAnello() : apriAnello() }

    function alternaLinguetta(nome) {
        if (nome === "terminale") { esegui(["scratch"]); return }
        if (linguetta === nome) { linguetta = ""; linguettaFissa = false }
        else { linguetta = nome; if (nome === "host") procHosts.avvia() }
    }

    function apriImpostazioni(sez) {
        if (sez) sezione = sez
        errore = ""
        procTemiTutti.avvia()
        Qt.callLater(function () { root.impostazioniAperte = true })
    }

    function salvaConfig(chiave, valore) {
        procConfigSet.command = [ctl, "--json", "config-set", chiave].concat(valore ? [valore] : [])
        procConfigSet.running = true
    }

    function eliminaHost(nome, soloLocale) {
        procHostDel.command = [ctl, "--json", "host-del", nome].concat(soloLocale ? ["--locale"] : [])
        procHostDel.running = true
    }

    function apriOpzioni(h) {
        hostOpzioni = h
        // la finestra compare al giro successivo, a stato già caricato
        Qt.callLater(function () { root.opzioniAperte = true })
    }

    // --- comandi verso corewmctl -------------------------------------------
    // Senza attesa: azioni che aprono finestre o cambiano lo stato di sway.
    function esegui(argv) { Quickshell.execDetached([ctl].concat(argv)) }

    // Trova la voce .desktop di un'app: id esatto, poi ricerca tollerante
    // ("foot" trova org.codeberg.dnkl.foot).
    // La lettura di applications.values lega i binding all'elenco delle app,
    // che Quickshell carica dopo l'avvio.
    function app(id) {
        if (DesktopEntries.applications.values.length === 0) return null
        return DesktopEntries.byId(id) || DesktopEntries.heuristicLookup(id)
    }

    function apriSSH(h) { esegui(["ssh", h.nome]) }
    function apriDocumento(p) { esegui(["apri", p]) }
    function apriScenario(s) { esegui(["scenario", s.nome]) }
    function apriMonitor() { esegui(["term", config.monitor]) }
    // i comandi configurati possono avere argomenti: passano dalla shell
    function apriFileManager() { Quickshell.execDetached(["sh", "-c", config.file_manager]) }
    function blocca() { Quickshell.execDetached(["sh", "-c", config.blocco]) }

    // Salva campi di un host: { scopo: "…", manutenzione: "on" }
    function salvaHost(nome, campi) {
        const argv = [ctl, "--json", "host-set", nome]
        for (const k in campi) argv.push(k + "=" + campi[k])
        procHostSet.command = argv
        procHostSet.running = true
    }

    function alternaManutenzione(h) {
        salvaHost(h.nome, { manutenzione: h.manutenzione ? "off" : "on" })
    }

    function scegliTema(nome) {
        procTemaSet.command = [ctl, "--json", "tema-set", nome]
        procTemaSet.running = true
    }

    // chiaro / scuro: corewmctl sceglie il tema dello schema (l'attuale, il
    // suo gemello o uno di serie) e porta la preferenza alle app
    function scegliSchema(schema) {
        procSchema.command = [ctl, "--json", "schema", schema]
        procSchema.running = true
    }

    function scegliLingua(codice) {
        procLinguaSet.command = [ctl, "--json", "lingua-set", codice]
        procLinguaSet.running = true
    }

    function prossimo(lista, attuale) {
        if (!lista || lista.length === 0) return attuale
        const i = lista.indexOf(attuale)
        return lista[(i + 1) % lista.length]
    }

    function opzioniFinestraAttiva() { procFocus.avvia() }

    function aggiorna() {
        procHosts.avvia(); procRecenti.avvia(); procScenari.avvia()
    }

    // rilegge tutto: testi, tema, configurazione, temi e lingue disponibili
    function ricarica() {
        procTesti.avvia(); procTema.avvia(); procConfig.avvia()
        procTemi.avvia(); procLingue.avvia(); aggiorna()
    }

    // --- spazi di lavoro a nido d'ape --------------------------------------
    // Coordinate assiali (esagoni con lato piatto in alto): 1 al centro,
    // 2 sopra, poi in senso orario.
    readonly property var posizioni: ({
        1: [0, 0], 2: [0, -1], 3: [1, -1], 4: [1, 0], 5: [0, 1], 6: [-1, 1], 7: [-1, 0]
    })
    readonly property var direzioni: ({
        w: [0, -1], e: [1, -1], d: [1, 0], s: [0, 1], a: [-1, 1], q: [-1, 0]
    })

    // Contatore che cambia a ogni evento di Sway: i binding che leggono gli
    // spazi lo leggono anche, così si aggiornano quando l'elenco arriva dopo
    // l'avvio della shell (Quickshell non lo notifica sempre).
    property int giroSpazi: 0

    // --- forme sempre ridisegnate --------------------------------------------
    // Qt non ridisegna una Shape il cui colore cambia prima del primo
    // fotogramma della finestra. forza(colore) restituisce il colore con
    // un'alfa diversa di un millesimo a ogni giro: quando una finestra
    // compare (e all'avvio) si fanno alcuni giri e ogni forma si ridisegna.
    property int giroForme: 0
    function forza(colore) {
        const q = Qt.color(colore)
        return Qt.rgba(q.r, q.g, q.b, Math.max(0, q.a - (giroForme % 2) * 0.002))
    }
    function risincronizza() { giriForme.volte = 0; giriForme.restart() }
    Timer {
        id: giriForme
        interval: 90; repeat: true; running: true
        property int volte: 0
        onTriggered: { root.giroForme++; if (++volte >= 4) stop() }
    }
    Connections {
        target: I3
        function onRawEvent(evento) { root.giroSpazi++ }
        function onFocusedWorkspaceChanged() { root.giroSpazi++ }
        function onConnected() { I3.refreshWorkspaces(); root.giroSpazi++ }
    }
    Connections {
        target: I3.workspaces
        function onValuesChanged() { root.giroSpazi++ }
    }
    // l'elenco iniziale arriva senza eventi: si ricontrolla finché c'è
    // uno spazio attivo (al massimo una decina di secondi)
    Timer {
        interval: 600; repeat: true; running: true
        property int volte: 0
        onTriggered: {
            root.giroSpazi++
            const ws = I3.workspaces.values
            if (++volte >= 16 || ws.some(w => w.focused)) stop()
        }
    }

    function spazioAttivo() {
        void giroSpazi
        const ws = I3.workspaces.values
        for (let i = 0; i < ws.length; i++)
            if (ws[i].focused) return ws[i].number
        return 1
    }

    function infoSpazio(n) {
        void giroSpazi
        const ws = I3.workspaces.values
        for (let i = 0; i < ws.length; i++)
            if (ws[i].number === n) return ws[i]
        return null
    }

    function vicino(n, dir) {
        const p = posizioni[n] || [0, 0]
        const d = direzioni[dir]
        if (!d) return n
        const q = p[0] + d[0], r = p[1] + d[1]
        for (let k = 1; k <= 7; k++)
            if (posizioni[k][0] === q && posizioni[k][1] === r) return k
        return n
    }

    function vaiA(n) { I3.dispatch("workspace number " + n) }
    function vai(dir) { vaiA(vicino(spazioAttivo(), dir)) }
    function sposta(dir) {
        const n = vicino(spazioAttivo(), dir)
        I3.dispatch("move container to workspace number " + n + "; workspace number " + n)
    }

    // --- notifiche (servizio freedesktop) ----------------------------------
    property alias notifiche: server.trackedNotifications
    readonly property int critiche: {
        let n = 0
        const v = server.trackedNotifications.values
        for (let i = 0; i < v.length; i++)
            if (v[i].urgency === NotificationUrgency.Critical) n++
        return n
    }

    NotificationServer {
        id: server
        keepOnReload: true
        bodySupported: true
        actionsSupported: true
        imageSupported: false
        onNotification: n => { n.tracked = true }
    }

    // --- processi --------------------------------------------------------------
    component Chiamata: Process {
        id: chiamata
        property var alRisultato: function (dati) {}
        function avvia() { running = false; running = true }
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text) return
                let dati
                try { dati = JSON.parse(text) }
                catch (e) { console.warn("corewm: risposta non valida da", chiamata.command, e); return }
                chiamata.alRisultato(dati)
            }
        }
        stderr: StdioCollector {
            onStreamFinished: if (text) {
                console.warn("corewm:", text.trim())
                root.errore = text.trim().replace(/^corewmctl:\s*/, "")
            }
        }
    }

    Chiamata {
        id: procTema
        command: [root.ctl, "--json", "tema"]
        alRisultato: function (d) { root.tema = d }
    }
    Chiamata {
        id: procTesti
        command: [root.ctl, "--json", "testi"]
        alRisultato: function (d) { root.testi = d.testi; root.lingua = d.lingua }
    }
    Chiamata {
        id: procConfig
        command: [root.ctl, "--json", "config"]
        alRisultato: function (d) { root.config = d }
    }
    Chiamata {
        id: procHosts
        command: [root.ctl, "--json", "hosts"]
        alRisultato: function (d) { root.hosts = d || [] }
    }
    Chiamata {
        id: procRecenti
        command: [root.ctl, "--json", "recent", "8"]
        alRisultato: function (d) { root.recenti = d || [] }
    }
    Chiamata {
        id: procScenari
        command: [root.ctl, "--json", "scenari"]
        alRisultato: function (d) { root.scenari = d || [] }
    }
    Chiamata {
        id: procRisorse
        command: [root.ctl, "--json", "stats"]
        alRisultato: function (d) { root.risorse = d }
    }
    Chiamata {
        id: procTemi
        command: [root.ctl, "--json", "temi"]
        alRisultato: function (d) { root.temi = d || [] }
    }
    Chiamata {
        id: procLingue
        command: [root.ctl, "--json", "lingue"]
        alRisultato: function (d) { root.lingue = d.disponibili || []; root.nomiLingue = d.nomi || {} }
    }
    Chiamata {
        id: procTemiTutti
        command: [root.ctl, "--json", "temi-tutti"]
        alRisultato: function (d) { root.temiTutti = d || [] }
    }
    Chiamata {
        id: procConfigSet
        alRisultato: function (d) { root.config = d; root.errore = "" }
    }
    Chiamata {
        id: procHostDel
        alRisultato: function (d) { procHosts.avvia(); root.errore = "" }
    }
    Chiamata {
        id: procHostSet
        alRisultato: function (d) { procHosts.avvia(); root.errore = "" }
    }
    Chiamata {
        id: procTemaSet
        alRisultato: function (d) { root.tema = d }
    }
    Chiamata {
        id: procSchema
        alRisultato: function (d) { if (d && d.tema) root.scegliTema(d.tema) }
    }
    Chiamata {
        id: procLinguaSet
        alRisultato: function (d) { procTesti.avvia() }
    }
    Chiamata {
        id: procHostNome
        alRisultato: function (d) { if (d && d.nome) root.apriOpzioni(d) }
    }

    // flusso continuo delle finestre: una riga JSON a ogni cambiamento
    Process {
        id: procFinestre
        command: [root.ctl, "finestre", "--segui"]
        running: true
        stdout: SplitParser {
            onRead: riga => {
                try { root.aggiornaFinestre(JSON.parse(riga)) }
                catch (e) { console.warn("corewm: elenco finestre non valido", e) }
            }
        }
        // se sway o corewmctl si interrompono, si riparte
        onExited: riavvioFinestre.start()
    }
    Timer { id: riavvioFinestre; interval: 2000; onTriggered: procFinestre.running = true }

    Chiamata {
        id: procFocus
        command: [root.ctl, "--json", "focus"]
        alRisultato: function (d) { if (d && d.nome) root.apriOpzioni(d) }
    }

    Timer {
        interval: 2000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: if (!procRisorse.running) procRisorse.avvia()
    }

    Component.onCompleted: ricarica()
}
