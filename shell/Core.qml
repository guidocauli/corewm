// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
//
// Stato condiviso della shell: tema, testi (per chiave), host, documenti,
// risorse, scenari, notifiche, spazi di lavoro. I dati arrivano da corewmctl
// in JSON; l'interfaccia non contiene testi fissi, solo chiavi.
pragma Singleton

import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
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

    // --- icone Core:WM (stile Core:Hack) -------------------------------------
    // File SVG o PNG con nomi fissi, in ~/.config/corewm/icone (vincono) o
    // nella cartella icone della shell. Nomi (vedi icone/LEGGIMI.md):
    //   spicchio-app, spicchio-file, spicchio-host, spicchio-sistema, …
    //   sistema-cpu, sistema-memoria, sistema-disco, …
    //   app-<id del .desktop>   (app-firefox, app-org.gnome.Nautilus…)
    //   categoria-<categoria>   (categoria-WebBrowser, categoria-TerminalEmulator…)
    //   host-<tipo>, linguetta-<id>, barra-<componente>
    // icona("app-firefox") -> "file:///…/app-firefox.svg" oppure "".
    property var icone: ({})
    function _rileggiIcone() {
        const m = {}
        for (const modello of [iconeShell, iconeUtente])   // l'utente vince
            for (let i = 0; i < modello.count; i++) {
                const nome = modello.get(i, "fileBaseName")
                if (nome) m[nome] = String(modello.get(i, "fileUrl"))
            }
        icone = m
    }
    FolderListModel {
        id: iconeShell
        folder: Qt.resolvedUrl("icone")
        nameFilters: ["*.svg", "*.png"]
        showDirs: false
        onCountChanged: root._rileggiIcone()
        onStatusChanged: if (status === FolderListModel.Ready) root._rileggiIcone()
    }
    FolderListModel {
        id: iconeUtente
        folder: "file://" + root.dirConfig + "/icone"
        nameFilters: ["*.svg", "*.png"]
        showDirs: false
        onCountChanged: root._rileggiIcone()
        onStatusChanged: if (status === FolderListModel.Ready) root._rileggiIcone()
    }
    // Senza un file con quel nome si usa il tema di icone (CoreHack Neon di
    // serie, QS_ICON_THEME): ogni posto di Core:WM ha i suoi nomi freedesktop.
    readonly property var iconeTema: ({
        "spicchio-app": ["applications-all", "view-app-grid"],
        "spicchio-file": ["folder-documents", "system-file-manager"],
        "spicchio-host": ["network-server", "network-workgroup"],
        "spicchio-sistema": ["utilities-system-monitor", "computer"],
        "spicchio-scenari": ["folder-projects", "view-app-grid"],
        "spicchio-impostazioni": ["preferences-system", "system-settings"],
        "sistema-cpu": ["cpu", "indicator-cpufreq", "computer", "system"],
        "sistema-memoria": ["media-memory"],
        "sistema-disco": ["drive-harddisk"],
        "sistema-carico": ["utilities-system-monitor"],
        "sistema-batteria": ["battery"],
        "sistema-rete": ["network-transmit-receive", "network-wired", "network-wireless"],
        "sistema-monitor": ["btop", "htop", "utilities-system-monitor"],
        "impostazioni-apri": ["preferences-system"],
        "impostazioni-tema": ["preferences-desktop-theme"],
        "impostazioni-lingua": ["preferences-desktop-keyboard", "input-keyboard"],
        "impostazioni-ricarica": ["view-refresh", "reload"],
        "impostazioni-blocca": ["system-lock-screen", "lock"],
        "impostazioni-esci": ["system-log-out", "application-exit"],
        "file-documento": ["document-open-recent"],
        "file-manager": ["system-file-manager", "file-manager"],
        "scenario": ["folder-projects"],
        "calcolo": ["accessories-calculator", "calc"],
        "registra": ["media-record", "camera-video"],
        "qr": ["view-barcode-qr", "qrcode", "insert-image"],
        "comando": ["utilities-terminal"],
        "host": ["network-server"],
        "host-ssh": ["utilities-terminal", "network-server"],
        "host-sftp": ["folder-remote", "folder-network"],
        "host-ftp": ["folder-remote", "folder-network"],
        "host-http": ["internet-web-browser", "applications-internet"],
        "host-https": ["internet-web-browser", "applications-internet"],
        "host-hypervisor": ["computer", "network-server"],
        "host-server": ["network-server"],
        "host-vm": ["computer"],
        "host-container": ["folder-code"],
        "host-storage": ["drive-harddisk"],
        "host-database": ["drive-harddisk-system"],
        "host-web": ["applications-internet"],
        "host-rete": ["network-wired"],
        "host-firewall": ["security-high"],
        "host-workstation": ["computer"],
        "linguetta-terminale": ["utilities-terminal"],
        "linguetta-notifiche": ["indicator-messages-new", "mail-unread"],
        "linguetta-appunti": ["edit-paste"],
        "linguetta-host": ["network-server"],
        "linguetta-note": ["accessories-text-editor"],
        "barra-anello": ["start-here"],
        "sessione-blocca": ["system-lock-screen"],
        "sessione-esci": ["system-log-out"],
        "sessione-sospendi": ["system-shutdown-panel"],
        "sessione-riavvia": ["system-reboot"],
        "sessione-spegni": ["system-shutdown"]
    })
    function icona(nome) {
        if (icone[nome]) return icone[nome]
        for (const n of (iconeTema[nome] || [])) {
            const p = Quickshell.iconPath(n, true)
            if (p) return p
        }
        return ""
    }
    // la cartella dell'utente può nascere dopo l'avvio: si rilegge su richiesta
    function rileggiIcone() {
        const f = iconeUtente.folder
        iconeUtente.folder = ""
        iconeUtente.folder = f
    }
    // icona di un'app: quella Core:WM per id o per categoria, poi quella del tema
    function iconaApp(e) {
        if (!e) return ""
        const id = String(e.id || "").replace(/\.desktop$/, "")
        let p = icone["app-" + id] || icone["app-" + id.toLowerCase()]
        if (!p && e.categories)
            for (const c of e.categories) { p = icone["categoria-" + c]; if (p) break }
        if (p) return p
        return e.icon ? Quickshell.iconPath(e.icon, true) : ""
    }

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
    property var config: ({ terminale: "foot", monitor: "btop", file_manager: "corewm-file", preferiti: [] })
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
    // comando su più host (Multi.qml): finestra e bersagli proposti
    property bool multiAperto: false
    property string multiBersagli: ""
    property string multiComando: ""     // se c'è, si esegue subito
    function apriMulti(bersagli, comando) {
        if (!linguettaFissa) linguetta = ""
        multiBersagli = bersagli || ""
        multiComando = comando || ""
        if (multiAperto) multiAperto = false
        Qt.callLater(function () { root.multiAperto = true })
    }
    property bool impostazioniAperte: false
    property string sezione: "generale"   // generale, aspetto, app, host
    property string errore: ""            // ultimo errore di corewmctl
    property var temiTutti: []

    // il monitor principale (da ION): lì stanno linguette, anello, cassetto,
    // impostazioni e finestre modali; cambia quando cambia il principale
    readonly property string schermoPrincipale: {
        void giroSpazi
        const s = spazi.find(x => x.principale)
        return s && s.uscita ? s.uscita : ""
    }
    // Lo schermo dell'interfaccia cambia solo quando il principale cambia
    // davvero: finché ION non ha detto qual è non si sceglie (le finestre
    // non nascono sul primo schermo per poi traslocare), e un elenco di
    // spazi senza principale (di passaggio) non la sposta sul primo schermo.
    // Spostare da vive le superfici layer-shell le fa lampeggiare e, con
    // alcuni driver, sparire.
    property var schermoUI: null

    // intensità del gradiente chiaro-scuro (corewm.toml gradiente: 0 = spento, 100 = di serie)
    readonly property real gradiente: (config.gradiente === undefined || config.gradiente === null ? 100 : Number(config.gradiente)) / 100
    // pulsanti: gradiente_pulsanti, -1 = come il gradiente generale
    readonly property real gradientePulsanti: (config.gradiente_pulsanti === undefined || config.gradiente_pulsanti === null
        || Number(config.gradiente_pulsanti) < 0) ? gradiente : Number(config.gradiente_pulsanti) / 100
    function piuChiaro(c, k) { return Qt.lighter(c, 1 + 0.14 * (k === undefined ? gradiente : k)) }
    function piuScuro(c, k) { return Qt.darker(c, 1 + 0.25 * (k === undefined ? gradiente : k)) }

    // pagine delle Impostazioni in scorrimento: i cursori lasciano passare la
    // rotella finché lo scorrimento non si ferma (non si cambiano valori per sbaglio)
    property real scorrimentoPagina: 0
    function segnaScorrimento() { scorrimentoPagina = Date.now() }
    function paginaInScorrimento() { return Date.now() - scorrimentoPagina < 450 }

    // tutte le app a tutto schermo (Lanciatore)
    property bool lanciatoreAperto: false
    // app da mostrare secondo la specifica Desktop Entry (corewmctl apps):
    // { id senza .desktop: true }; null finché non arriva la risposta
    property var appConsentite: null
    onLanciatoreApertoChanged: if (lanciatoreAperto) procApps.avvia()
    function alternaLanciatore() { if (!lanciatoreAperto) chiudiAnello(); lanciatoreAperto = !lanciatoreAperto }

    // contagocce: apriContagocce(f) e f("#rrggbb") al clic (niente se annullato)
    property bool contagocceAperto: false
    property var alColoreScelto: null
    function apriContagocce(f) { alColoreScelto = f; contagocceAperto = true }
    function chiudiContagocce(c) {
        contagocceAperto = false
        const f = alColoreScelto
        alColoreScelto = null
        if (c && f) f(c)
    }
    // menu di una finestra aperto da ION: { id, uscita, x, y } o null
    property var menuFinestra: null
    // sfondo quando [sfondi] non dice nulla: la griglia di Core:WM, affiancata
    readonly property string sfondoDiSerie: Qt.resolvedUrl("sfondi/corewm-griglia.png") + "|affianca"
    property bool attesaSchermo: true
    function scegliSchermoUI() {
        const s = Quickshell.screens
        let nuovo = null
        for (let i = 0; i < s.length; i++) if (s[i].name === schermoPrincipale) nuovo = s[i]
        if (!nuovo) {
            // il principale non c'è (ancora): si resta dove si è, se lo schermo c'è ancora
            for (let i = 0; i < s.length; i++) if (s[i] === schermoUI) return
            if (attesaSchermo && s.length > 1) return
            nuovo = s.length > 0 ? s[0] : null
        }
        if (nuovo !== schermoUI) schermoUI = nuovo
    }
    onSchermoPrincipaleChanged: scegliSchermoUI()
    Connections { target: Quickshell; function onScreensChanged() { root.scegliSchermoUI() } }
    // senza risposta da ION (corewmctl assente, altro compositore) si usa il primo
    Timer { interval: 3000; running: true; onTriggered: { root.attesaSchermo = false; root.scegliSchermoUI() } }

    function schermo(nome) {
        const s = Quickshell.screens
        for (let i = 0; i < s.length; i++) if (s[i].name === nome) return s[i]
        return s.length > 0 ? s[0] : null
    }

    // opzioni dell'host di una finestra (clic destro sulla barra del titolo)
    function apriOpzioniHost(nome) {
        procHostNome.command = [ctl, "--json", "host", nome]
        procHostNome.running = true
    }
    property var nomiLingue: ({})

    function apriAnello() { aggiorna(); anelloAperto = true }
    // testo già scritto nella ricerca all'apertura (ring search, "> comando")
    property string cercaAnello: ""
    function cercaNellAnello(t) { cercaAnello = t; if (anelloAperto) anelloAperto = false; Qt.callLater(apriAnello) }
    function chiudiAnello() { anelloAperto = false }
    function alternaAnello() { anelloAperto ? chiudiAnello() : apriAnello() }

    readonly property var nomiLinguette: ({ terminal: "terminale", notifications: "notifiche",
        clipboard: "appunti", hosts: "host", notes: "note" })
    readonly property var nomiSezioni: ({ general: "generale", appearance: "aspetto", apps: "app", hosts: "host",
        bar: "barra", workspaces: "spazi", keyboard: "input", mouse: "input", shortcuts: "scorciatoie",
        defaults: "predefinite", notifications: "notifiche", scenarios: "scenari" })
    function alternaLinguetta(nome) {
        nome = nomiLinguette[nome] || nome
        // la linguetta Terminale apre un terminale normale, quello predefinito
        if (nome === "terminale") { apriTerminale(); return }
        if (linguetta === nome) { linguetta = ""; linguettaFissa = false }
        else { linguetta = nome; if (nome === "host") procHosts.avvia() }
    }

    function apriImpostazioni(sez) {
        sez = nomiSezioni[sez] || sez
        // aperte da una linguetta: la linguetta (che tiene la tastiera) si chiude
        if (!linguettaFissa) linguetta = ""
        if (sez) sezione = sez
        errore = ""
        procTemiTutti.avvia()
        // già aperte (magari ridotte o dietro altre finestre): si riaprono
        // davanti, con il fuoco
        if (impostazioniAperte && !opzioniAperte) impostazioniAperte = false
        Qt.callLater(function () { root.impostazioniAperte = true })
    }

    // valore di una chiave della configurazione, anche di una tabella ("input.mouse_mancino")
    function valoreConfig(chiave) {
        const i = chiave.indexOf(".")
        if (i > 0) {
            const t = config[chiave.slice(0, i)]
            if (t && typeof t === "object" && !Array.isArray(t)) return t[chiave.slice(i + 1)]
        }
        return config[chiave]
    }

    // colore del titolo delle notifiche per livello (syslog): [colori_notifiche]
    // di corewm.toml, "nessuno" per il colore normale; di serie errori rossi
    // e avvisi gialli
    readonly property var coloriLivelloDiSerie: ({ emerg: "#ff3b3b", alert: "#ff3b3b", crit: "#ff3b3b", err: "#ff3b3b", warning: "#ffd23f" })
    readonly property var coloriTitolo: ["#ff3b3b", "#ff8a1f", "#ffd23f", "#39ff88", "#00e5ff", "#4d8bff", "#b36bff", "#ff2e97"]
    function coloreLivello(liv) {
        if (!liv) return ""
        const v = (config.colori_notifiche || {})[liv]
        if (v === "nessuno") return ""
        return v || coloriLivelloDiSerie[liv] || ""
    }

    function salvaConfig(chiave, valore) {
        procConfigSet.command = [ctl, "--json", "config-set", chiave].concat(valore ? [valore] : [])
        procConfigSet.running = true
    }

    function eliminaHost(nome, soloLocale) {
        procHostDel.command = [ctl, "--json", "host-del", nome].concat(soloLocale ? ["--local"] : [])
        procHostDel.running = true
    }

    function apriOpzioni(h) {
        hostOpzioni = h
        if (!linguettaFissa) linguetta = ""
        // la finestra compare al giro successivo, a stato già caricato
        Qt.callLater(function () { root.opzioniAperte = true })
    }

    // --- comandi verso corewmctl -------------------------------------------
    // Senza attesa: azioni che aprono finestre o cambiano lo stato di ION.
    function esegui(argv) { Quickshell.execDetached([ctl].concat(argv)) }

    // Trova la voce .desktop di un'app: id esatto, poi ricerca tollerante
    // ("foot" trova org.codeberg.dnkl.foot).
    // La lettura di applications.values lega i binding all'elenco delle app,
    // che Quickshell carica dopo l'avvio.
    function app(id) {
        if (DesktopEntries.applications.values.length === 0) return null
        return DesktopEntries.byId(id) || DesktopEntries.heuristicLookup(id)
    }

    // connessione SSH: se non riesce compare ErroreSsh (corewmctl ssh-failed
    // dal terminale, o l'errore di corewmctl stesso)
    property var erroreSsh: null
    function apriSSH(h) {
        procSsh.running = false
        procSsh.nome = h.nome
        procSsh.command = [ctl, "ssh", h.nome]
        procSsh.running = true
    }
    Process {
        id: procSsh
        property string nome: ""
        stderr: StdioCollector {
            onStreamFinished: if (text.trim()) root.erroreSsh = { host: procSsh.nome, messaggio: text.trim().replace(/^corewmctl:\s*/, "") }
        }
    }
    // apre un host secondo il protocollo: ssh nel terminale, http e https col
    // browser predefinito, sftp e ftp col file manager (o l'app di quello schema)
    function apriHost(h) {
        const p = h.protocollo || "ssh"
        if (p === "ssh") { apriSSH(h); return }
        // sftp per nome: Core:File usa le impostazioni SSH di Core:WM
        if (p === "sftp" && String(h.indirizzo || "").indexOf("://") < 0) { esegui(["sftp", h.nome]); return }
        if (h.url) esegui(["open", h.url])
    }
    // icona del protocollo dell'host (ssh, http, https, ftp, sftp)
    function iconaHost(h) {
        return icona("host-" + ((h && h.protocollo) || "ssh")) || icona("host-" + ((h && h.tipo) || "")) || icona("host")
    }
    function apriDocumento(p) { esegui(["open", p]) }
    function apriScenario(s) { esegui(["scenario", s.nome]) }
    function eliminaScenario(nome) { procScenarioDel.command = [ctl, "--json", "scenario-del", nome]; procScenarioDel.avvia() }
    function apriMonitor() { esegui(["term", config.monitor]) }
    // i comandi configurati possono avere argomenti: passano dalla shell
    function apriFileManager() { Quickshell.execDetached(["sh", "-c", config.file_manager]) }
    function apriTerminale() { Quickshell.execDetached(["sh", "-c", config.terminale || "foot"]) }
    property bool sessioneAperta: false

    // Avvia un'app dal suo .desktop con corewmctl launch, che segue la
    // specifica freedesktop: codici di Exec, Path, TryExec, Terminal=true nel
    // terminale configurato (helix, htop, ranger…), azioni ("Nuova finestra
    // anonima"). Senza id si ripiega su Quickshell.
    function lanciaApp(e, azione) {
        if (!e.id) { e.execute(); return }
        lanciaId(e.id, azione || "", "")
    }
    // core-open (l'xdg-open di Core:WM) ha trovato l'app aperta su un'altra
    // console: { id, file, conflitto } da corewmctl open
    function chiediIstanza(json) {
        try {
            const d = JSON.parse(json)
            const a = app(d.id)
            conflittoIstanza = { id: d.id, azione: "", file: d.file || [], nome: a && a.name ? a.name : d.id, conflitto: d.conflitto }
        } catch (e) { console.warn("corewm: richiesta di core-open non valida", e) }
    }
    // Lancia un'app; se è aperta in un'altra sessione (un'altra console)
    // corewmctl lo dice (uscita 3) e si chiede cosa fare (finestra Istanza).
    // modo: "" (chiedi), "--takeover", "--separate", "--anyway"
    property var conflittoIstanza: null   // { id, azione, file, nome, conflitto }
    function lanciaId(id, azione, modo, file) {
        const argv = [ctl, "--json", "launch", id].concat(azione ? ["--action", azione] : []).concat(modo ? [modo] : []).concat(file || [])
        const p = compLancio.createObject(root, { command: argv, idApp: id, azione: azione, file: file || [] })
        p.running = true
    }
    Component {
        id: compLancio
        Process {
            id: pl
            property string idApp: ""
            property string azione: ""
            property var file: []
            property int fatti: 0
            // uscita e flussi possono finire in qualunque ordine: si libera alla fine
            function finito() { if (++fatti === 3) pl.destroy() }
            stdout: StdioCollector {
                onStreamFinished: {
                    if (text.indexOf("conflitto") >= 0) {
                        try {
                            const d = JSON.parse(text)
                            const a = root.app(pl.idApp)
                            root.conflittoIstanza = { id: pl.idApp, azione: pl.azione, file: pl.file, nome: a && a.name ? a.name : pl.idApp, conflitto: d.conflitto }
                        } catch (e) {}
                    }
                    pl.finito()
                }
            }
            stderr: StdioCollector {
                onStreamFinished: {
                    if (text.trim()) root.errore = text.trim().replace(/^corewmctl:\s*/, "")
                    pl.finito()
                }
            }
            onExited: pl.finito()
        }
    }

    // Agente polkit esterno, se la shell non può fare da agente (Quickshell
    // senza il modulo Polkit): il primo installato tra quelli noti, se nessun
    // agente è già in esecuzione.
    function agentePolkitEsterno() {
        console.warn("corewm: modulo Polkit di Quickshell assente, provo un agente esterno")
        Quickshell.execDetached(["sh", "-c",
            "pgrep -f 'polkit.*(agent|policykit)' >/dev/null && exit 0; " +
            "for a in /usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1 " +
            "/usr/libexec/polkit-gnome-authentication-agent-1 " +
            "/usr/lib/polkit-kde-authentication-agent-1 /usr/libexec/polkit-kde-authentication-agent-1 " +
            "/usr/lib/mate-polkit/polkit-mate-authentication-agent-1 /usr/libexec/polkit-mate-authentication-agent-1 " +
            "/usr/lib/x86_64-linux-gnu/polkit-mate/polkit-mate-authentication-agent-1 " +
            "$(command -v lxqt-policykit-agent) $(command -v lxpolkit); do " +
            "[ -x \"$a\" ] && exec \"$a\"; done"])
    }
    // blocco = "corewm": la schermata della shell (Blocco.qml, se Quickshell ha
    // PAM); altrimenti il comando (swaylock…)
    property bool bloccoAttivo: false
    property bool bloccoIntegrato: false
    property string filePam: "login"
    property string nomeMacchina: ""
    property string utente: Quickshell.env("USER") || ""
    Process {
        running: true
        command: ["sh", "-c", "test -e /etc/pam.d/swaylock && echo swaylock || echo login; cat /proc/sys/kernel/hostname; id -un"]
        stdout: StdioCollector {
            onStreamFinished: {
                const l = text.trim().split("\n")
                root.filePam = l[0] || "login"; root.nomeMacchina = l[1] || ""
                if (!root.utente) root.utente = l[2] || ""
            }
        }
    }
    function blocca() {
        if ((config.blocco === "corewm" || config.blocco === "") && bloccoIntegrato) bloccoAttivo = true
        else Quickshell.execDetached(["sh", "-c", config.blocco === "corewm" ? "swaylock" : config.blocco])
    }

    // --- cambio utente: si blocca la sessione e si torna al login manager ----
    // (LightDM, SDDM, GDM; con greetd o dalla console non c'è)
    property var cambioUtente: ({ possibile: false })
    Process {
        id: procCambioCheck
        command: [root.ctl, "--json", "switch-user", "--check"]
        running: true
        stdout: StdioCollector { onStreamFinished: { try { root.cambioUtente = JSON.parse(text) } catch (e) {} } }
    }
    // corewmctl blocca la sessione, aspetta che ION la dia per bloccata e
    // solo allora passa alla schermata di accesso
    function cambiaUtente() { procCambio.running = false; procCambio.running = true }
    Process {
        id: procCambio
        command: [root.ctl, "switch-user", "--lock"]
        stderr: StdioCollector { onStreamFinished: if (text.trim()) root.errore = text.trim().replace(/^corewmctl:\s*/, "") }
    }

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

    // salva il tema attivo (con i colori scelti) come tema proprio e lo sceglie
    function salvaTema(titolo) {
        procTemaSalva.command = [ctl, "--json", "theme-save", titolo]
        procTemaSalva.running = true
    }
    function eliminaTema(nome) {
        procTemaElimina.command = [ctl, "--json", "theme-del", nome]
        procTemaElimina.running = true
    }
    function scegliTema(nome) {
        procTemaSet.command = [ctl, "--json", "theme-set", nome]
        procTemaSet.running = true
    }

    // chiaro / scuro: corewmctl sceglie il tema dello schema (l'attuale, il
    // suo gemello o uno di serie) e porta la preferenza alle app
    function scegliSchema(schema) {
        procSchema.command = [ctl, "--json", "scheme", schema]
        procSchema.running = true
    }

    function scegliLingua(codice) {
        procLinguaSet.command = [ctl, "--json", "lang-set", codice]
        procLinguaSet.running = true
    }

    // i temi dello schema attivo (scuro o chiaro, quello che il sistema segue):
    // passando al successivo si resta nello stesso schema
    function temiDelloSchema() {
        const schema = tema.schema || "scuro"
        const l = (temiTutti || []).filter(t => (t.schema || "scuro") === schema).map(t => t.nome)
        return l.length ? l : temi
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
        procTemi.avvia(); procTemiTutti.avvia(); procLingue.avvia(); aggiorna()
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

    // Contatore che cambia a ogni evento di ION: i binding che leggono gli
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
    // Ritorno da una sospensione: l'orologio salta in avanti tra due giri.
    // Si ridisegnano le forme e si rileggono dati, spazi e monitor.
    property real ultimoGiro: Date.now()
    Timer {
        interval: 2000; repeat: true; running: true
        onTriggered: {
            const ora = Date.now()
            if (ora - root.ultimoGiro > 10000) {
                console.info("corewm: ritorno dalla sospensione, ridisegno")
                root.risincronizza()
                root.aggiorna()
                procSpazi.running = false
                procSpazi.running = true
                root.scegliSchermoUI()
            }
            root.ultimoGiro = ora
        }
    }
    Timer {
        id: giriForme
        interval: 90; repeat: true; running: true
        property int volte: 0
        onTriggered: { root.giroForme++; if (++volte >= 4) stop() }
    }
    // --- spazi di lavoro: da corewmctl, che li chiede a ION -----------------
    property var spazi: []
    Process {
        id: procSpazi
        command: [root.ctl, "workspaces", "--follow"]
        running: true
        stdout: SplitParser {
            onRead: riga => {
                try { root.spazi = JSON.parse(riga) || []; root.giroSpazi++ }
                catch (e) { console.warn("corewm: elenco spazi non valido", e) }
            }
        }
        // se il compositore o corewmctl si interrompono, si riparte
        onExited: riavvioSpazi.start()
    }
    Timer { id: riavvioSpazi; interval: 2000; onTriggered: procSpazi.running = true }

    function spazioAttivo() {
        void giroSpazi
        for (let i = 0; i < spazi.length; i++)
            if (spazi[i].attivo) return spazi[i].numero
        return 1
    }

    // stessi nomi di campo usati da barra e panoramica
    function infoSpazio(n) {
        void giroSpazi
        for (let i = 0; i < spazi.length; i++)
            if (spazi[i].numero === n)
                return { number: n, name: spazi[i].nome, focused: spazi[i].attivo, urgent: spazi[i].urgente }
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

    function vaiA(n) { esegui(["go", String(n)]) }
    function vai(dir) { vaiA(vicino(spazioAttivo(), dir)) }
    function sposta(dir) { esegui(["move", String(vicino(spazioAttivo(), dir))]) }

    // --- notifiche (servizio freedesktop) ----------------------------------
    property alias notifiche: server.trackedNotifications
    readonly property int critiche: {
        // non disturbare: l'allarme della barra tace (le notifiche restano)
        if (nonDisturbare) return 0
        let n = 0
        const v = server.trackedNotifications.values
        for (let i = 0; i < v.length; i++)
            if (v[i].urgency === NotificationUrgency.Critical) n++
        for (let i = 0; i < esterne.length; i++)
            if (esterne[i].urgenza === "critica") n++
        return n
    }
    // tutte le notifiche: quelle D-Bus e quelle delle altre fonti
    readonly property int quanteNotifiche: server.trackedNotifications.values.length + esterne.length

    // --- notifiche da altre fonti ([notifiche] in corewm.toml) ------------
    // journal, comandi, file di log, ntfy: corewmctl notify-sources le manda
    // come righe JSON
    property var esterne: []
    property int prossimaEsterna: 1
    function togliEsterna(id) { esterne = esterne.filter(n => n.id !== id) }
    readonly property var livelli: ["emerg", "alert", "crit", "err", "warning", "notice", "info", "debug"]

    // --- non disturbare ([servizi] non_disturbare: "22:00-07:00", "sempre") --
    // il pulsante del pannello lo forza acceso o spento fino al prossimo clic
    property var dndForzato: null
    property date adesso: new Date()
    Timer { interval: 30000; running: true; repeat: true; onTriggered: root.adesso = new Date() }
    readonly property bool dndOrario: {
        const v = (config.servizi || {}).non_disturbare || ""
        if (v === "sempre") return true
        const m = /^(\d{1,2}):(\d{2})-(\d{1,2}):(\d{2})$/.exec(v.replace(/\s/g, ""))
        if (!m) return false
        const ora = adesso.getHours() * 60 + adesso.getMinutes()
        const da = +m[1] * 60 + +m[2], a = +m[3] * 60 + +m[4]
        return da <= a ? (ora >= da && ora < a) : (ora >= da || ora < a)
    }
    readonly property bool nonDisturbare: dndForzato === null ? dndOrario : dndForzato
    function alternaNonDisturbare() { dndForzato = !nonDisturbare }

    // { fonte, tipo, titolo, testo, urgenza, livello, ora }
    function aggiungiEsterna(n) {
        // sotto il livello minimo ([servizi] livello_minimo) non si mostra
        const min = livelli.indexOf((config.servizi || {}).livello_minimo || "")
        if (min >= 0 && n.livello && livelli.indexOf(n.livello) > min) return
        n.id = prossimaEsterna++
        if (!n.ora) n.ora = new Date().toISOString()
        // la stessa riga della stessa fonte (fonte ripartita) non si ripete
        const prima = esterne.filter(x => !(x.fonte === n.fonte && x.testo === n.testo))
        const l = prima.concat([n])
        esterne = l.length > 200 ? l.slice(l.length - 200) : l
    }

    // --- tunnel SSH ([tunnel]) ---------------------------------------------
    property var tunnel: []
    function rileggiTunnel() { procTunnel.running = false; procTunnel.running = true }
    function alternaTunnel(nome) {
        procTunnelAzione.command = [ctl, "tunnel", "toggle", nome]
        procTunnelAzione.running = true
    }
    Process {
        id: procTunnel
        command: [root.ctl, "--json", "tunnel"]
        running: true
        stdout: StdioCollector { onStreamFinished: { try { root.tunnel = JSON.parse(text) } catch (e) {} } }
    }
    Process {
        id: procTunnelAzione
        stderr: StdioCollector {
            onStreamFinished: if (text.trim())
                root.aggiungiEsterna({ fonte: "tunnel", tipo: "ssh", titolo: root.tr("ui.tunnel_errore"), testo: text.trim().replace(/^corewmctl: /, ""), urgenza: "normale", livello: "err" })
        }
        onExited: root.rileggiTunnel()
    }
    // un tunnel può cadere da sé (rete, host riavviato): si ricontrolla
    Timer { interval: 15000; running: root.tunnel.length > 0; repeat: true; onTriggered: root.rileggiTunnel() }

    // --- stato degli host ([servizi] host_controllo, secondi; 0 spento) ------
    // { nome: { stato: "su"|"ping"|"giu"|"manutenzione", ms } }
    property var statoHost: ({})
    readonly property int ogniControllo: {
        const v = (config.servizi || {}).host_controllo
        return v === undefined || v === "" ? 60 : Number(v)
    }
    function coloreStato(nome) {
        const s = (statoHost[nome] || {}).stato
        return s === "su" ? "#39ff88" : s === "ping" ? "#ffd23f" : s === "giu" ? "#ff3b3b" : "transparent"
    }
    Process {
        id: procStato
        command: [root.ctl, "--json", "hosts-status", "--watch", String(Math.max(15, root.ogniControllo))]
        running: root.ogniControllo > 0
        stdout: SplitParser {
            onRead: riga => {
                let l
                try { l = JSON.parse(riga) } catch (e) { return }
                const nuovo = {}
                for (const s of l) {
                    nuovo[s.host] = s
                    const prima = root.statoHost[s.host]
                    // un cambio (non al primo giro): una notifica
                    if (!prima || prima.stato === s.stato || s.stato === "manutenzione" || prima.stato === "manutenzione") continue
                    if (s.stato === "giu")
                        root.aggiungiEsterna({ fonte: "host", tipo: "stato", titolo: s.host, testo: root.tr("ui.stato_giu", s.host), urgenza: "critica", livello: "err" })
                    else if (prima.stato === "giu")
                        root.aggiungiEsterna({ fonte: "host", tipo: "stato", titolo: s.host, testo: root.tr("ui.stato_su", s.host), urgenza: "normale", livello: "notice" })
                }
                root.statoHost = nuovo
            }
        }
        onExited: if (root.ogniControllo > 0) riavvioStato.start()
    }
    Timer { id: riavvioStato; interval: 10000; onTriggered: procStato.running = root.ogniControllo > 0 }
    // intervallo cambiato nelle Impostazioni: si riparte con quello nuovo
    onOgniControlloChanged: { procStato.running = false; if (ogniControllo > 0) riavvioStato.restart(); else statoHost = ({}) }
    function svuotaNotifiche() {
        esterne = []
        const v = server.trackedNotifications.values.slice()
        for (let i = 0; i < v.length; i++) v[i].dismiss()
    }
    Process {
        id: procFonti
        command: [root.ctl, "notify-sources"]
        running: true
        stdout: SplitParser {
            onRead: riga => {
                let n
                try { n = JSON.parse(riga) } catch (e) { return }
                root.aggiungiEsterna(n)
            }
        }
        onExited: riavvioFonti.start()
    }
    Timer { id: riavvioFonti; interval: 5000; onTriggered: procFonti.running = true }
    // le fonti cambiano nelle Impostazioni: si riparte con quelle nuove
    property string firmaFonti: ""
    onConfigChanged: {
        rileggiTunnel()
        const f = JSON.stringify(config.notifiche || {})
        if (firmaFonti !== "" && f !== firmaFonti) { procFonti.running = false; riavvioFonti.restart() }
        firmaFonti = f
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
        command: [root.ctl, "--json", "theme"]
        alRisultato: function (d) { root.tema = d }
    }
    Chiamata {
        id: procTesti
        command: [root.ctl, "--json", "texts"]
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
        command: [root.ctl, "--json", "scenarios"]
        alRisultato: function (d) { root.scenari = d || [] }
    }
    Chiamata {
        id: procRisorse
        command: [root.ctl, "--json", "stats"]
        alRisultato: function (d) { root.risorse = d }
    }
    Chiamata {
        id: procTemi
        command: [root.ctl, "--json", "themes"]
        alRisultato: function (d) { root.temi = d || [] }
    }
    Chiamata {
        id: procLingue
        command: [root.ctl, "--json", "langs"]
        alRisultato: function (d) { root.lingue = d.disponibili || []; root.nomiLingue = d.nomi || {} }
    }
    Chiamata {
        id: procTemiTutti
        command: [root.ctl, "--json", "themes-all"]
        alRisultato: function (d) { root.temiTutti = d || [] }
    }
    Chiamata {
        id: procApps
        command: [root.ctl, "--json", "apps"]
        alRisultato: function (d) {
            const m = {}
            for (const a of (d || [])) m[String(a.id).replace(/\.desktop$/, "")] = true
            root.appConsentite = m
        }
    }
    Chiamata {
        id: procTemaSalva
        alRisultato: function (d) { root.tema = d; root.errore = ""; procConfig.avvia(); procTemiTutti.avvia() }
    }
    Chiamata {
        id: procTemaElimina
        alRisultato: function (d) { root.errore = ""; procTema.avvia(); procTemiTutti.avvia() }
    }
    Chiamata {
        id: procConfigSet
        // i colori del tema stanno nella configurazione: si rilegge anche il tema
        alRisultato: function (d) { root.config = d; root.errore = ""; procTema.avvia() }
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

    // --- sessione: le finestre si ricordano ogni 5 minuti e prima di uscire;
    // al login ION le riapre se [servizi] sessione = "ripristina" ----------
    Timer { interval: 300000; running: true; repeat: true; onTriggered: Quickshell.execDetached([root.ctl, "session-save"]) }
    function dopoSalvataggio(argv) {
        procSessione.poi = argv
        procSessione.running = true
    }
    Process {
        id: procSessione
        property var poi: []
        command: [root.ctl, "session-save"]
        onExited: if (poi.length) Quickshell.execDetached(poi)
    }

    // --- registrazione dello schermo (corewmctl record, wf-recorder) ---------
    property var registrazione: ({ attiva: false })
    function registra(cosa) { procRegistra.command = [ctl, "--json", "record", "start", cosa]; procRegistra.avvia() }
    function fermaRegistrazione() { procRegistra.command = [ctl, "--json", "record", "stop"]; procRegistra.avvia() }
    Chiamata {
        id: procRegistra
        alRisultato: function (s) {
            if (s.attiva) root.registrazione = s
            else {
                root.registrazione = { attiva: false }
                if (s.file) root.aggiungiEsterna({ fonte: "registrazione", tipo: "video", titolo: root.tr("ui.registrazione_salvata"), testo: s.file, urgenza: "bassa", livello: "info" })
            }
        }
    }
    Chiamata {
        id: procStatoRegistrazione
        command: [root.ctl, "--json", "record"]
        alRisultato: function (s) { root.registrazione = s.attiva ? s : { attiva: false } }
    }
    // anche una registrazione avviata da una scorciatoia o da un terminale
    Timer { interval: 4000; running: true; repeat: true; triggeredOnStart: true; onTriggered: procStatoRegistrazione.avvia() }

    // --- QR: dallo schermo (copiato negli appunti) o dal testo degli appunti --
    // un attimo dopo: l'anello (da cui lo si chiede) deve essersi chiuso
    function leggiQR() { attesaQR.restart() }
    Timer { id: attesaQR; interval: 500; onTriggered: { procQR.command = [root.ctl, "--json", "qr", "read"]; procQR.avvia() } }
    Chiamata {
        id: procQR
        alRisultato: function (l) {
            if (!l || !l.length) {
                root.aggiungiEsterna({ fonte: "qr", tipo: "lettura", titolo: root.tr("ui.qr_nessuno"), testo: "", urgenza: "bassa", livello: "notice" })
                return
            }
            Quickshell.execDetached(["wl-copy", "--", l.join("\n")])
            root.aggiungiEsterna({ fonte: "qr", tipo: "lettura", titolo: root.tr("ui.qr_letto"), testo: l.join("\n"), urgenza: "bassa", livello: "info" })
        }
    }
    function qrDagliAppunti() {
        Quickshell.execDetached(["sh", "-c", 't=$(wl-paste -n -t text 2>/dev/null) && [ -n "$t" ] && f=$("$0" qr make "$t") && "$0" open "$f"', ctl])
    }

    // scenario dallo stato attuale (corewmctl scenario-save), poi si rilegge
    function salvaScenario(nome) { procSalvaScenario.command = [ctl, "--json", "scenario-save", nome]; procSalvaScenario.avvia() }
    Chiamata {
        id: procScenarioDel
        alRisultato: function (d) { root.scenari = d || []; root.errore = "" }
        stderr: StdioCollector { onStreamFinished: if (text.trim()) root.errore = text.trim().replace(/^corewmctl:\s*/, "") }
    }
    Chiamata {
        id: procSalvaScenario
        alRisultato: function (s) {
            root.aggiungiEsterna({ fonte: "scenari", tipo: "salvato", titolo: s.nome, testo: root.tr("ui.scenario_salvato", s.passi ? s.passi.length : 0), urgenza: "bassa", livello: "info" })
            procScenari.avvia()
        }
    }

    // host della finestra attiva (per gli snippet dall'anello)
    property string hostFinestra: ""
    function aggiornaHostFinestra() { procHostFinestra.avvia() }
    Chiamata {
        id: procHostFinestra
        command: [root.ctl, "--json", "focus"]
        alRisultato: function (d) { root.hostFinestra = d && d.nome ? d.nome : "" }
    }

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

    // --- prova della shell (tests/shell.sh, COREWM_PROVA_SHELL=1): si aprono
    // una dopo l'altra le parti caricate a richiesta, così i loro errori QML
    // finiscono nel registro ----------------------------------------------
    readonly property var passiProva: [
        () => { linguetta = "notifiche" }, () => { linguetta = "appunti" }, () => { linguetta = "host" }, () => { linguetta = "note" },
        () => { linguetta = ""; apriAnello() }, () => { cercaNellAnello("2+2") }, () => { cercaNellAnello("!") }, () => { chiudiAnello() },
        () => { apriImpostazioni("generale") }, () => { sezione = "aspetto" }, () => { sezione = "app" }, () => { sezione = "barra" },
        () => { sezione = "schermi" }, () => { sezione = "spazi" }, () => { sezione = "input" }, () => { sezione = "scorciatoie" },
        () => { sezione = "predefinite" }, () => { sezione = "notifiche" }, () => { sezione = "host" }, () => { sezione = "ssh" },
        () => { impostazioniAperte = false; apriMulti("tutti", "") }, () => { multiAperto = false; sessioneAperta = true },
        () => { sessioneAperta = false; console.log("corewm: prova della shell finita") }
    ]
    property int passoProva: 0
    Timer {
        interval: 400; repeat: true
        running: Quickshell.env("COREWM_PROVA_SHELL") === "1" && root.passoProva < root.passiProva.length
        onTriggered: { try { root.passiProva[root.passoProva]() } catch (e) { console.warn("corewm: prova:", e) } root.passoProva++ }
    }
}
