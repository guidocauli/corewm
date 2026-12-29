// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
//
// Stato condiviso della shell: tema, testi (per chiave), host, documenti,
// risorse, scenari, notifiche, spazi di lavoro. I dati arrivano da corewmctl
// in JSON; l'interfaccia non contiene testi fissi, solo chiavi.
pragma Singleton

import QtQuick
import "Titolo.js" as Titolo
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import Quickshell.Wayland
import "MappaImpostazioni.js" as Mappa

Singleton {
    id: root

    // --- percorsi e comandi -------------------------------------------------
    readonly property string ctl: Quickshell.env("COREWM_CTL") || "corewmctl"
    readonly property string dirConfig: (Quickshell.env("COREWM_CONFIG")
        || ((Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/corewm"))

    // --- tema (valori Next finché corewmctl non risponde) ---------------
    property var tema: ({
        name: "next", title: "Next",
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

    // --- icone Core:WM (stile Core:Hack) -------------------------------------
    // File SVG o PNG con nomi fissi, in ~/.config/corewm/icone (vincono) o
    // nella cartella icone della shell. Nomi (vedi icone/LEGGIMI.md):
    //   sector-app, sector-file, sector-host, sector-system, …
    //   system-cpu, system-memory, system-disk, …
    //   app-<id del .desktop>   (app-firefox, app-org.gnome.Nautilus…)
    //   category-<categoria>    (category-WebBrowser, category-TerminalEmulator…)
    //   host-<tipo>, tab-<id>, bar-ring, session-<azione>
    // icona("app-firefox") -> "file:///…/app-firefox.svg" oppure "".
    property var icone: ({})
    // nomi italiani delle versioni precedenti (file dell'utente in icone/)
    readonly property var nomiIconeVecchi: {"spicchio-app": "sector-app", "spicchio-file": "sector-file", "spicchio-host": "sector-host", "spicchio-system": "sector-system", "spicchio-scenarios": "sector-scenarios", "spicchio-impostazioni": "sector-settings", "sistema-cpu": "system-cpu", "sistema-memoria": "system-memory", "sistema-disco": "system-disk", "sistema-carico": "system-load", "sistema-batteria": "system-battery", "sistema-rete": "system-network", "sistema-monitor": "system-monitor", "impostazioni-apri": "settings-open", "impostazioni-tema": "settings-theme", "impostazioni-lingua": "settings-language", "impostazioni-ricarica": "settings-reload", "impostazioni-blocca": "settings-lock", "impostazioni-esci": "settings-exit", "file-documento": "file-document", "calcolo": "calculator", "registra": "record", "registra-finestra": "record-window", "linguetta-terminal": "tab-terminal", "linguetta-notifications": "tab-notifications", "linguetta-clipboard": "tab-clipboard", "linguetta-host": "tab-host", "linguetta-notes": "tab-notes", "barra-anello": "bar-ring", "sessione-blocca": "session-lock", "sessione-esci": "session-exit", "sessione-sospendi": "session-suspend", "sessione-riavvia": "session-reboot", "sessione-spegni": "session-poweroff", "spicchio-sistema": "sector-system", "spicchio-scenari": "sector-scenarios", "linguetta-terminale": "tab-terminal", "linguetta-notifiche": "tab-notifications", "linguetta-appunti": "tab-clipboard", "linguetta-note": "tab-notes", "comando": "command"}
    function _rileggiIcone() {
        const m = {}
        for (const modello of [iconeShell, iconeUtente])   // l'utente vince
            for (let i = 0; i < modello.count; i++) {
                let nome = modello.get(i, "fileBaseName")
                nome = nomiIconeVecchi[nome] || nome.replace(/^categoria-/, "category-")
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
        "sector-app": ["applications-all", "view-app-grid"],
        "sector-file": ["folder-documents", "system-file-manager"],
        "sector-host": ["network-server", "network-workgroup"],
        "sector-system": ["utilities-system-monitor", "computer"],
        "sector-scenarios": ["folder-projects", "view-app-grid"],
        "sector-settings": ["preferences-system", "system-settings"],
        "bar-volumes": ["drive-multidisk", "drive-harddisk"],
        "system-cpu": ["cpu", "indicator-cpufreq", "computer", "system"],
        "system-memory": ["media-memory"],
        "system-disk": ["drive-harddisk"],
        "system-load": ["utilities-system-monitor"],
        "system-battery": ["battery"],
        "system-network": ["network-transmit-receive", "network-wired", "network-wireless"],
        "system-monitor": ["utilities-system-monitor", "btop", "htop"],
        "settings-open": ["preferences-system"],
        "settings-theme": ["preferences-desktop-theme"],
        "settings-language": ["preferences-desktop-keyboard", "input-keyboard"],
        "settings-reload": ["view-refresh", "reload"],
        "settings-lock": ["system-lock-screen", "lock"],
        "settings-exit": ["system-log-out", "application-exit"],
        "file-document": ["document-open-recent"],
        "file-manager": ["system-file-manager", "file-manager"],
        "scenario": ["folder-projects"],
        "calculator": ["accessories-calculator", "calc"],
        "record": ["media-record", "camera-video"],
        "security": ["security-high", "preferences-system-privacy", "dialog-password"],
        "qr": ["view-barcode-qr", "qrcode", "insert-image"],
        "command": ["utilities-terminal"],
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
        "host-network": ["network-wired"],
        "host-rete": ["network-wired"],
        "host-firewall": ["security-high"],
        "host-workstation": ["computer"],
        "tab-terminal": ["utilities-terminal"],
        "tab-notifications": ["indicator-messages-new", "mail-unread"],
        "tab-clipboard": ["edit-paste"],
        "tab-host": ["network-server"],
        "tab-notes": ["accessories-text-editor"],
        "tab-audio": ["multimedia-volume-control", "audio-volume-high"],
        "audio-muted": ["audio-volume-muted", "audio-volume-muted-symbolic"],
        "audio-low": ["audio-volume-low", "audio-volume-low-symbolic"],
        "audio-medium": ["audio-volume-medium", "audio-volume-medium-symbolic"],
        "audio-high": ["audio-volume-high", "audio-volume-high-symbolic"],
        "audio-mic": ["audio-input-microphone", "audio-input-microphone-symbolic"],
        "audio-mic-muted": ["microphone-sensitivity-muted", "audio-input-microphone-muted", "audio-input-microphone-muted-symbolic"],
        "audio-headphones": ["audio-headphones", "audio-headphones-symbolic"],
        "audio-bluetooth": ["bluetooth-active", "bluetooth", "preferences-system-bluetooth"],
        "audio-hdmi": ["video-display", "video-display-symbolic"],
        "audio-usb": ["audio-card", "drive-removable-media-usb"],
        "audio-speaker": ["audio-speakers", "audio-card"],
        "audio-card": ["audio-card"],
        "media-play": ["media-playback-start", "media-playback-start-symbolic"],
        "media-pause": ["media-playback-pause", "media-playback-pause-symbolic"],
        "media-next": ["media-skip-forward", "media-skip-forward-symbolic"],
        "media-previous": ["media-skip-backward", "media-skip-backward-symbolic"],
        "bar-ring": ["start-here"],
        "session-lock": ["system-lock-screen"],
        "session-exit": ["system-log-out"],
        "session-suspend": ["system-suspend", "system-shutdown-panel"],
        "session-switch-user": ["system-switch-user", "system-users", "preferences-system-users"],
        "session-reboot": ["system-reboot"],
        "session-poweroff": ["system-shutdown"],
        // categorie delle app (menu classico)
        "category-terminal": ["utilities-terminal"],
        "category-browser": ["web-browser", "internet-web-browser"],
        "category-dev": ["applications-development"],
        "category-office": ["applications-office"],
        "category-graphics": ["applications-graphics"],
        "category-media": ["applications-multimedia"],
        "category-network": ["applications-internet"],
        "category-games": ["applications-games"],
        "category-science": ["applications-science"],
        "category-settings": ["preferences-system"],
        "category-system": ["applications-system"],
        "category-utility": ["applications-utilities"],
        "category-other": ["applications-other"],
        // sezioni delle impostazioni
        "settings-windows": ["preferences-system-windows", "preferences-system"],
        "settings-appearance": ["preferences-desktop-theme"],
        "settings-app": ["applications-all", "view-app-grid"],
        "settings-bar": ["preferences-desktop"],
        "settings-schermi": ["preferences-desktop-display", "video-display"],
        "settings-workspaces": ["view-app-grid"],
        "settings-input": ["preferences-desktop-keyboard", "input-keyboard"],
        "settings-power": ["preferences-system-power"],
        "settings-audio": ["preferences-desktop-sound"],
        "settings-shortcuts": ["input-keyboard", "preferences-desktop-keyboard"],
        "settings-defaults": ["preferences-other", "applications-other"],
        "settings-notifications": ["indicator-messages-new", "mail-unread"],
        "settings-host": ["network-server"],
        "settings-ssh": ["utilities-terminal"],
        "settings-scenarios": ["folder-projects"],
        // con un disegno proprio in icone/; questi sono i ripieghi
        "settings-network": ["preferences-system-network", "network-wired"],
        "settings-bluetooth": ["preferences-system-bluetooth", "bluetooth"],
        "settings-system": ["computer"],
        "settings-updates": ["system-software-update"],
        "settings-printers": ["printer"],
        "settings-keyring": ["dialog-password"],
        "settings-backup": ["drive-harddisk"],
        "settings-accessibility": ["preferences-desktop-accessibility"],
        "settings-environments": ["folder-code"]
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
    // icona di un'app: quella Core:WM per id o per categoria (cartella icone),
    // poi quella che il programma installa da sé (app_icons = "original"),
    // infine quella del tema di icone
    function iconaApp(e) {
        if (!e) return ""
        const id = String(e.id || "").replace(/\.desktop$/, "")
        let p = icone["app-" + id] || icone["app-" + id.toLowerCase()]
        if (!p && e.categories)
            for (const c of e.categories) { p = icone["category-" + c]; if (p) break }
        if (p) return p
        return iconaPerNome(e.icon)
    }
    // icona per nome freedesktop (il campo Icon di un .desktop)
    function iconaPerNome(n) {
        if (!n) return ""
        const o = iconeProprie ? iconeOriginali[n] : ""
        if (o) return "file://" + o
        return Quickshell.iconPath(n, true)
    }
    // Le icone dei programmi (hicolor, pixmaps, percorso nel .desktop): le
    // trova corewmctl app-icons, all'avvio e dopo apps-refresh.
    readonly property bool iconeProprie: ((config.app_icons || "original") !== "theme")
    property var iconeOriginali: ({})
    FileView {
        id: fileIconeOriginali
        path: root.dirCache + "/icone-originali.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { try { root.iconeOriginali = JSON.parse(text()) || {} } catch (e) {} }
    }
    // il file può nascere dopo l'avvio: si rilegge quando corewmctl ha finito
    Timer { id: rileggiOriginali; interval: 2500; onTriggered: fileIconeOriginali.reload() }
    function cercaIconeOriginali() {
        esegui(["app-icons"])
        rileggiOriginali.restart()
    }

    // --- testi per chiave ----------------------------------------------------
    property var testi: ({})
    property string lingua: "en"
    property var lingue: []
    property var temi: []

    // tr("ui.spazio", 3) -> "Spazio 3". Chiave mancante = la chiave stessa.
    // «1 finestra» / «N finestre»
    function nFinestre(n) { return n === 1 ? tr("ui.sugg_finestra") : tr("ui.sugg_finestre", n) }
    // Ctrl+K anche dai campi di testo (che per sé lo userebbero per cancellare
    // fino a fine riga): la finestra dell'app apre Vai a…
    signal vaiAChiesto()
    function apriVaiA() { vaiAChiesto() }
    function tr(chiave) {
        let s = testi[chiave]
        if (s === undefined) s = chiave
        let i = 1
        const args = arguments
        return s.replace(/%[sdq%]/g, function (m) {
            return m === "%%" ? "%" : i < args.length ? String(args[i++]) : ""
        })
    }

    function alfa(colore, a) {
        const q = Qt.color(colore)
        return Qt.rgba(q.r, q.g, q.b, a)
    }

    // Colore di stato di un host (override colore > stato).
    function coloreHost(h) {
        if (!h) return c.inactive_line
        if (h.color) return h.color
        // il colore dell'ambiente (Impostazioni → Ambienti), se c'è
        if (h.env_color && h.state !== "maintenance") return h.env_color
        if (h.state === "production") return c.production
        if (h.state === "test") return c.test
        if (h.state === "maintenance") return c.maintenance
        return c.inactive_line
    }

    // --- dati ---------------------------------------------------------------
    property var config: ({ terminal: "foot", monitor: "corewm-monarch", file_manager: "corewm-file", favorites: [] })
    property var hosts: []
    property var recenti: []
    property var scenari: []
    property var risorse: ({ cpu: 0, mem_used: 0, mem_total: 1, disk_used: 0, disk_total: 1,
                             load: 0, rx_bps: 0, tx_bps: 0, battery: -1, charging: false })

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
    property string sezione: "appearance"   // MappaImpostazioni.js
    property string errore: ""            // ultimo errore di corewmctl
    property var temiTutti: []

    // il monitor principale (da ION): lì stanno linguette, anello, cassetto,
    // impostazioni e finestre modali; cambia quando cambia il principale
    readonly property string schermoPrincipale: {
        void giroSpazi
        const s = spazi.find(x => x.primary)
        return s && s.output ? s.output : ""
    }
    // Lo schermo dell'interfaccia cambia solo quando il principale cambia
    // davvero: finché ION non ha detto qual è non si sceglie (le finestre
    // non nascono sul primo schermo per poi traslocare), e un elenco di
    // spazi senza principale (di passaggio) non la sposta sul primo schermo.
    // Spostare da vive le superfici layer-shell le fa lampeggiare e, con
    // alcuni driver, sparire.
    property var schermoUI: null
    // i pannelli a comparsa (anello, elenco delle app, ricerca, sessione…)
    // si aprono sul monitor sotto il puntatore (lo dice ION; senza, sul
    // principale) e finché uno è aperto non si spostano
    property string monitorPuntatore: ""
    property var schermoPannelli: null
    property bool pannelliAperti: false   // da Pannelli.qml
    property var scenaPannelli: null      // il contenuto della finestra che li ospita
    function scegliSchermoPannelli() {
        const s = Quickshell.screens
        let nuovo = null, ancora = false
        for (let i = 0; i < s.length; i++) {
            if (s[i].name === monitorPuntatore) nuovo = s[i]
            if (s[i] === schermoPannelli) ancora = true
        }
        // aperti: restano, se il loro monitor c'è ancora. Un monitor spento
        // dalle Impostazioni resta nell'elenco, ma il puntatore non è più da
        // nessuna parte
        if (pannelliAperti && ancora && monitorPuntatore !== "") return
        // il monitor non c'è più: si chiudono (spostarli da aperti toglie
        // loro la tastiera), poi si sceglie il nuovo
        if (pannelliAperti) {
            anelloAperto = panoramicaAperta = lanciatoreAperto = ricercaAperta = sessioneAperta = false
            erroreSsh = null; conflittoIstanza = null
            if (pannelliAperti) return
        }
        nuovo = nuovo || schermoUI
        if (nuovo !== schermoPannelli) schermoPannelli = nuovo
    }
    onMonitorPuntatoreChanged: scegliSchermoPannelli()
    onSchermoUIChanged: scegliSchermoPannelli()
    onPannelliApertiChanged: if (!pannelliAperti) scegliSchermoPannelli()

    // intensità del gradiente chiaro-scuro (corewm.toml gradiente: 0 = spento, 100 = di serie)
    readonly property real gradiente: (config.gradient === undefined || config.gradient === null ? 100 : Number(config.gradient)) / 100
    // pulsanti: gradiente_pulsanti, -1 = come il gradiente generale
    // gradiente dei pulsanti: in proporzione al generale (-1 o assente = uguale)
    readonly property real gradientePulsanti: (config.button_gradient === undefined || config.button_gradient === null
        || Number(config.button_gradient) < 0) ? gradiente : Math.min(2, gradiente * Number(config.button_gradient) / 100)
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
    function alternaLanciatore() { if (!lanciatoreAperto) { chiudiAnello(); ricercaAperta = false } lanciatoreAperto = !lanciatoreAperto }

    // ricerca al centro dello schermo (Mod+Spazio): app, comandi, file, finestre, host
    property bool ricercaAperta: false
    // testo con cui aprirla (qs ipc call search query …), poi si svuota
    property string testoRicerca: ""
    function alternaRicerca() {
        if (!ricercaAperta) { chiudiAnello(); lanciatoreAperto = false; procRecenti.avvia(); procHosts.avvia() }
        ricercaAperta = !ricercaAperta
    }
    // dimensione leggibile (byte)
    function dimensione(n) {
        n = Number(n) || 0
        const u = ["B", "KiB", "MiB", "GiB", "TiB"]
        let i = 0
        while (n >= 1024 && i < u.length - 1) { n /= 1024; i++ }
        return (i === 0 ? n : n.toFixed(n < 10 ? 1 : 0)) + " " + u[i]
    }
    // sezioni delle Impostazioni (anche per la ricerca)
    // (gruppi, sezioni e schede: MappaImpostazioni.js)
    readonly property var gruppiImpostazioni: Mappa.gruppi
    readonly property var sezioniImpostazioni: Mappa.sezioni
    readonly property var datiSezione: Mappa.sezione(sezione) || Mappa.sezioni[0]
    // la scheda aperta di ogni sezione: tornandoci si ritrova
    property var schedeScelte: ({})
    readonly property string scheda: {
        const s = datiSezione.schede || []
        const x = schedeScelte[sezione]
        return s.some(y => y.id === x) ? x : s.length ? s[0].id : ""
    }
    readonly property string luogoImpostazioni: sezione + (scheda ? "/" + scheda : "")
    // voce da mostrare dopo una ricerca (testo dell'etichetta)
    signal vocePuntata(string testo)
    // l: "sezione", "sezione/scheda" o un nome di prima
    function vaiImpostazioni(l, voce) {
        const x = Mappa.luogo(l)
        if (!x) return
        if (x.scheda) {
            const n = Object.assign({}, schedeScelte)
            n[x.sezione] = x.scheda
            schedeScelte = n
        }
        sezione = x.sezione
        if (voce) vocePuntata(voce)
    }
    // le mete della ricerca: sezioni, schede e singole voci
    //   { testo, dove, luogo, voce, extra }
    readonly property var meteImpostazioni: {
        const r = []
        for (const g of Mappa.gruppi) for (const s of g.sezioni) {
            const ts = tr(s.key)
            r.push({ testo: ts, dove: tr(g.key), luogo: s.id, voce: "", extra: s.id })
            const voci = (l, dove) => {
                for (const k of (Mappa.voci[l] || [])) {
                    const a = tr(k + "_aiuto")
                    r.push({ testo: tr(k), dove: dove, luogo: l, voce: tr(k), extra: a === k + "_aiuto" ? "" : a })
                }
            }
            if (!s.schede) voci(s.id, ts)
            for (const t of (s.schede || [])) {
                const l = s.id + "/" + t.id
                r.push({ testo: tr(t.key), dove: ts, luogo: l, voce: "", extra: t.id })
                voci(l, ts + " › " + tr(t.key))
            }
        }
        return r
    }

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
    // la scala dei monitor è nel tema (tema.grid): si rilegge quando le misure
    // logiche di uno schermo cambiano
    readonly property string misureSchermi: Quickshell.screens.map(x => x.name + " " + x.width + "x" + x.height).join()
    onMisureSchermiChanged: tScala.restart()
    Timer { id: tScala; interval: 400; onTriggered: procTema.avvia() }
    Connections { target: Quickshell; function onScreensChanged() { root.scegliSchermoUI(); root.scegliSchermoPannelli(); root.monitorCollegati() } }
    // scenari da aprire quando si collega un monitor (output = nome): solo
    // per i monitor che arrivano dopo l'avvio della shell
    property var _monitorNoti: null
    function monitorCollegati() {
        const ora = Quickshell.screens.map(x => x.name)
        const prima = _monitorNoti
        _monitorNoti = ora
        if (prima === null) return
        for (const n of ora)
            if (prima.indexOf(n) < 0 && (scenari || []).some(x => x.output === n))
                Quickshell.execDetached([ctl, "scenario-output", n])
    }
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

    readonly property var nomiLinguette: ({ terminal: "terminal", notifications: "notifications",
        clipboard: "clipboard", hosts: "host", notes: "notes", mixer: "audio" })
    function alternaLinguetta(nome) {
        nome = nomiLinguette[nome] || nome
        // la linguetta Terminale apre un terminale normale, quello predefinito
        if (nome === "terminal") { apriTerminale(); return }
        if (linguetta === nome) { linguetta = ""; linguettaFissa = false }
        else { linguetta = nome; if (nome === "host") procHosts.avvia() }
    }

    function apriImpostazioni(sez, voce) {
        // aperte da una linguetta: la linguetta (che tiene la tastiera) si chiude
        if (!linguettaFissa) linguetta = ""
        if (sez) vaiImpostazioni(sez)
        errore = ""
        procTemiTutti.avvia()
        // già aperte (magari ridotte o dietro altre finestre): si riaprono
        // davanti, con il fuoco
        if (impostazioniAperte && !opzioniAperte) impostazioniAperte = false
        Qt.callLater(function () { root.impostazioniAperte = true; if (voce) root.vocePuntata(voce) })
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

    // colore del titolo delle notifiche per livello (syslog): [notification_colors]
    // di corewm.toml, "nessuno" per il colore normale; di serie errori rossi
    // e avvisi gialli
    readonly property var coloriLivelloDiSerie: ({ emerg: "#ff3b3b", alert: "#ff3b3b", crit: "#ff3b3b", err: "#ff3b3b", warning: "#ffd23f" })
    readonly property var coloriTitolo: ["#ff3b3b", "#ff8a1f", "#ffd23f", "#39ff88", "#00e5ff", "#4d8bff", "#b36bff", "#ff2e97"]
    function coloreLivello(liv) {
        if (!liv) return ""
        const v = (config.notification_colors || {})[liv]
        if (v === "none") return ""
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

    // --- icone delle app dall'ultima sessione ---------------------------------
    // Quickshell legge le voci .desktop dopo l'avvio (con molte app anche
    // secondi): nel frattempo lanciatori e attività mostrerebbero l'iniziale.
    // Le icone già trovate stanno in ~/.cache/corewm/icone-app.json, letto
    // subito; si riscrive solo se cambia, qualche secondo dopo il caricamento.
    readonly property string dirCache: (Quickshell.env("XDG_CACHE_HOME") || (Quickshell.env("HOME") + "/.cache")) + "/corewm"
    readonly property bool appPronte: DesktopEntries.applications.values.length > 0
    property var iconeAppCache: ({})
    // id chiesti in questa sessione (solo questi finiscono nella cache)
    property var _iconeChieste: ({})
    function iconaPerId(id) {
        if (!id) return ""
        _iconeChieste[id] = true
        if (appPronte) {
            const e = app(id)
            return e ? iconaApp(e) : ""
        }
        return iconeAppCache[id] || ""
    }
    FileView {
        id: fileIconeApp
        path: root.dirCache + "/icone-app.json"
        blockLoading: true
        printErrors: false
        onLoaded: { try { root.iconeAppCache = JSON.parse(text()) || {} } catch (e) {} }
    }
    onAppPronteChanged: if (appPronte) { salvaIconeApp.restart(); cercaIconeOriginali() }
    Timer {
        id: salvaIconeApp
        interval: 4000
        onTriggered: {
            const m = {}
            for (const id of Object.keys(root._iconeChieste)) {
                const e = root.app(id)
                const p = e ? root.iconaApp(e) : ""
                if (p) m[id] = String(p)
            }
            // si tengono anche quelle chieste nelle sessioni precedenti
            for (const id of Object.keys(root.iconeAppCache)) if (!(id in root._iconeChieste)) m[id] = root.iconeAppCache[id]
            const j = JSON.stringify(m)
            if (j === JSON.stringify(root.iconeAppCache)) return
            root.iconeAppCache = m
            Quickshell.execDetached(["mkdir", "-p", root.dirCache])
            scriviIconeApp.restart()
        }
    }
    // --- task della barra: identificativi, ordine e cassetti ---------------------
    // Condivisi tra le barre di tutti i monitor. Ogni finestra ha un numero
    // della sessione della shell; l'ordine delle voci (f:N finestra, g:chiave
    // gruppo, d:nome cassetto) e i cassetti stanno in ~/.cache/corewm/task.json
    // (le finestre per app e titolo, ritrovate dopo una ricarica della shell).
    property var _idTask: []
    property int _prossimoTask: 1
    function idTask(t) {
        for (const r of _idTask) if (r.t === t) return r.id
        return 0
    }
    property var ordineTask: []
    property var cassettoTask: ({})
    readonly property var cassetti: (config.bar && config.bar.drawers) || []
    // il cassetto della finestra, se esiste ancora
    function cassettoDi(t) {
        const d = cassettoTask[idTask(t)] || ""
        return d && cassetti.indexOf(d) >= 0 ? d : ""
    }
    function mettiInCassetto(ts, nome) {
        const m = Object.assign({}, cassettoTask)
        for (const t of ts) {
            const id = idTask(t)
            if (!id) continue
            if (nome) m[id] = nome
            else delete m[id]
        }
        cassettoTask = m
        salvaTask.restart()
    }
    function riordinaTask(ids) { ordineTask = ids; salvaTask.restart() }
    // nuovo cassetto: «Cassetto N» libero
    function nuovoCassetto() {
        let n = 1
        while (cassetti.indexOf(tr("ui.task_cassetto_n", n)) >= 0) n++
        const nome = tr("ui.task_cassetto_n", n)
        salvaConfig("bar.drawers", cassetti.concat([nome]).join(","))
        return nome
    }
    function rinominaCassetto(vecchio, nuovo) {
        nuovo = String(nuovo).replace(/,/g, " ").trim()
        if (!nuovo || nuovo === vecchio || cassetti.indexOf(nuovo) >= 0) return
        salvaConfig("bar.drawers", cassetti.map(c => c === vecchio ? nuovo : c).join(","))
        const m = {}
        for (const k of Object.keys(cassettoTask)) m[k] = cassettoTask[k] === vecchio ? nuovo : cassettoTask[k]
        cassettoTask = m
        ordineTask = ordineTask.map(x => x === "d:" + vecchio ? "d:" + nuovo : x)
        salvaTask.restart()
    }
    // eliminare un cassetto: le sue finestre tornano nella barra
    function eliminaCassetto(nome) {
        salvaConfig("bar.drawers", cassetti.filter(c => c !== nome).join(","))
        const m = {}
        for (const k of Object.keys(cassettoTask)) if (cassettoTask[k] !== nome) m[k] = cassettoTask[k]
        cassettoTask = m
        salvaTask.restart()
    }
    // registro delle finestre: un numero alla comparsa, via alla chiusura
    property var _taskSalvati: ({ ordine: [], membri: [] })
    Instantiator {
        model: ToplevelManager.toplevels
        delegate: QtObject {
            required property var modelData
            Component.onCompleted: {
                const id = root._prossimoTask++
                root._idTask = root._idTask.concat([{ t: modelData, id: id }])
                // dopo una ricarica della shell: il cassetto della stessa app e titolo
                const s = root._taskSalvati.membri.find(x => x.app === (modelData.appId || "") && x.title === (modelData.title || ""))
                if (s) { const m = Object.assign({}, root.cassettoTask); m[id] = s.d; root.cassettoTask = m }
            }
            Component.onDestruction: {
                const id = root.idTask(modelData)
                root._idTask = root._idTask.filter(r => r.t !== modelData)
                if (root.cassettoTask[id] !== undefined) {
                    const m = Object.assign({}, root.cassettoTask); delete m[id]; root.cassettoTask = m
                }
            }
        }
    }
    FileView {
        id: fileTask
        path: root.dirCache + "/task.json"
        blockLoading: true
        printErrors: false
        onLoaded: {
            try {
                const d = JSON.parse(text())
                root._taskSalvati = { ordine: d.ordine || [], membri: d.membri || [] }
                root.ordineTask = (d.ordine || []).slice()
                // finestre già registrate prima della lettura del file
                const m = Object.assign({}, root.cassettoTask)
                for (const r of root._idTask) {
                    const x = root._taskSalvati.membri.find(y => y.app === (r.t.appId || "") && y.title === (r.t.title || ""))
                    if (x && !m[r.id]) m[r.id] = x.d
                }
                root.cassettoTask = m
            } catch (e) {}
        }
    }
    Timer {
        id: salvaTask
        interval: 1500
        onTriggered: {
            const membri = []
            for (const r of root._idTask) {
                const d = root.cassettoTask[r.id]
                if (d) membri.push({ app: r.t.appId || "", title: r.t.title || "", d: d })
            }
            // le finestre cambiano numero da una sessione all'altra: si tengono
            // solo gruppi e cassetti
            const j = JSON.stringify({ ordine: root.ordineTask.filter(x => !x.startsWith("f:")), membri: membri })
            root._taskSalvati = JSON.parse(j)
            Quickshell.execDetached(["mkdir", "-p", root.dirCache])
            scriviTask.j = j
            scriviTask.restart()
        }
    }
    Timer { id: scriviTask; property string j: ""; interval: 300; onTriggered: fileTask.setText(j) }

    // la cartella può mancare: si scrive appena dopo il mkdir
    Timer { id: scriviIconeApp; interval: 300; onTriggered: fileIconeApp.setText(JSON.stringify(root.iconeAppCache)) }

    // connessione SSH: se non riesce compare ErroreSsh (corewmctl ssh-failed
    // dal terminale, o l'errore di corewmctl stesso)
    property var erroreSsh: null
    function apriSSH(h) {
        procSsh.running = false
        procSsh.nome = h.name
        procSsh.command = [ctl, "ssh", h.name]
        procSsh.running = true
    }
    Process {
        id: procSsh
        property string nome: ""
        stderr: StdioCollector {
            onStreamFinished: if (text.trim()) root.erroreSsh = { host: procSsh.nome, message: text.trim().replace(/^corewmctl:\s*/, "") }
        }
    }
    // apre un host secondo il protocollo: ssh nel terminale, http e https col
    // browser predefinito, sftp e ftp col file manager (o l'app di quello schema)
    function apriHost(h) {
        const p = h.protocol || "ssh"
        if (p === "ssh") { apriSSH(h); return }
        // sftp per nome: Core:File usa le impostazioni SSH di Core:WM
        if (p === "sftp" && String(h.address || "").indexOf("://") < 0) { esegui(["sftp", h.name]); return }
        if (h.url) esegui(["open", h.url])
    }
    // icona del protocollo dell'host (ssh, http, https, ftp, sftp)
    function iconaHost(h) {
        return icona("host-" + ((h && h.protocol) || "ssh")) || icona("host-" + ((h && h.type) || "")) || icona("host")
    }
    function apriDocumento(p) { esegui(["open", p]) }
    function apriScenario(s) { esegui(["scenario", s.name]) }
    function eliminaScenario(nome) { procScenarioDel.command = [ctl, "--json", "scenario-del", nome]; procScenarioDel.avvia() }
    // il monitor delle risorse: Monarch, o un programma da terminale (btop, htop…)
    readonly property bool monitorMonarch: /^(corewm-)?monarch$/.test(config.monitor || "")
    function apriMonitor() { if (monitorMonarch) apriMonarch("system"); else esegui(["term", config.monitor]) }
    // Monarch: risorse, processi, servizi, inventario e scenari (sezione)
    function apriMonarch(sezione) { Quickshell.execDetached([ctl.replace(/corewmctl$/, "corewm-monarch")].concat(sezione ? [sezione] : [])) }
    // --- volumi (componente "volumes" della barra) ------------------------------------
    // corewmctl aspetta gli avvisi del kernel: nessun lavoro finché non cambia
    // qualcosa. Gira solo se il componente è in una barra; una riga su stdin
    // fa rileggere gli spazi liberi (all'apertura dell'elenco)
    property var volumi: []
    property int usaVolumi: 0
    onUsaVolumiChanged: if (usaVolumi > 0 && !procVolumi.running) procVolumi.running = true; else if (usaVolumi === 0) fermaVolumi.restart()
    Timer { id: fermaVolumi; interval: 2000; onTriggered: if (root.usaVolumi === 0) procVolumi.running = false }
    function aggiornaVolumi() { if (procVolumi.running) procVolumi.write("\n") }
    Process {
        id: procVolumi
        command: [root.ctl, "volumes", "--follow"]
        stdinEnabled: true
        stdout: SplitParser { onRead: r => { try { root.volumi = JSON.parse(r) || [] } catch (e) {} } }
        onExited: if (root.usaVolumi > 0) riparteVolumi.start()
    }
    Timer { id: riparteVolumi; interval: 5000; onTriggered: if (root.usaVolumi > 0) procVolumi.running = true }
    Component {
        id: cVolumiFai
        Process {
            property var poi: null
            property string uscita: ""
            property string male: ""
            stdout: StdioCollector { id: so }
            stderr: StdioCollector { id: se }
            onExited: c => {
                const ok = c === 0, t = (ok ? so.text : se.text.replace(/^corewmctl:\s*/, "")).trim()
                if (poi) poi(ok, t)
                Qt.callLater(destroy)
            }
        }
    }
    function volumiFai(argv, poi) { cVolumiFai.createObject(root, { command: [ctl].concat(argv), poi: poi }).running = true }
    function apriCartella(p) { Quickshell.execDetached([ctl.replace(/corewmctl$/, "corewm-file"), p]) }
    // la connessione in Core:File: a un volume nuovo o a uno salvato
    function connettiVolume(nome) { Quickshell.execDetached([ctl.replace(/corewmctl$/, "corewm-file"), "--connect"].concat(nome ? [nome] : [])) }
    function byteLeggibili(n) {
        const u = ["B", "KB", "MB", "GB", "TB", "PB"]
        let i = 0
        while (n >= 1000 && i < 5) { n /= 1000; i++ }
        return (n < 10 && i > 0 ? n.toFixed(1) : Math.round(n)) + " " + u[i]
    }
    // le risorse di un host, via ssh
    function apriMonarchHost(nome) { Quickshell.execDetached([ctl.replace(/corewmctl$/, "corewm-monarch"), "--host", nome, "system"]) }
    // Inti: temi ed editor dei temi (sezione, tema da aprire nell'editor)
    function apriInti(sezione, tema) { Quickshell.execDetached([ctl.replace(/corewmctl$/, "corewm-inti")].concat(sezione ? [sezione] : []).concat(tema ? [tema] : [])) }
    // Morrigan, l'auditor di sicurezza: un programma a sé
    // (github.com/guidocauli/morrigan); le sue voci ci sono se è installato.
    // Si cerca all'avvio e quando si rileggono le app (dopo un'installazione).
    property string morrigan: ""
    Process {
        id: procMorrigan
        running: true
        // «morrigan» con la parte grafica in lib/morrigan (o accanto); le
        // installazioni vecchie avevano morrigan-gui nel PATH
        command: ["sh", "-c", "m=$(command -v morrigan) && d=$(dirname \"$(readlink -f \"$m\")\") && for g in \"$d/morrigan-gui\" \"$d/../lib/morrigan/morrigan-gui\" \"$d/../libexec/morrigan/morrigan-gui\"; do [ -x \"$g\" ] && echo \"$m\" && exit 0; done; command -v morrigan-gui"]
        stdout: StdioCollector { onStreamFinished: root.morrigan = text.trim().split("\n")[0] }
    }
    function cercaMorrigan() { if (!procMorrigan.running) procMorrigan.running = true; if (!procCoreView.running) procCoreView.running = true }
    // Core:view, se c'è: «Annota» sulle schermate
    property string coreView: ""
    Process {
        id: procCoreView
        running: true
        command: ["sh", "-c", "command -v corewm-view"]
        stdout: StdioCollector { onStreamFinished: root.coreView = text.trim().split("\n")[0] }
    }
    function apriMorrigan(argomenti) {
        if (!morrigan) return
        // la riga di comando apre la GUI con "morrigan gui"
        const gui = /morrigan-gui$/.test(morrigan) ? [] : ["gui"]
        Quickshell.execDetached([morrigan].concat(gui).concat(argomenti || []))
    }
    // l'icona di Morrigan: quella che installa (col nome dell'app, o la
    // vecchia «morrigan»), altrimenti lo scudo del tema
    function iconaMorrigan() {
        return iconaPerNome("io.github.guidocauli.morrigan") || iconaPerNome("morrigan") || icona("security")
    }
    // Core:Cal, il calendario: un'app a sé (corewm-cal e corewm-calendar,
    // accanto a corewmctl o nel PATH); il pannello dell'orologio e le voci
    // della ricerca ci sono se è installato.
    readonly property string calCli: ctl.indexOf("/") >= 0 ? ctl.replace(/corewmctl$/, "corewm-cal") : "corewm-cal"
    property bool calendario: false
    Process {
        id: procCalendario
        running: true
        command: ["sh", "-c", "command -v \"$1\" >/dev/null || command -v corewm-cal >/dev/null", "sh", root.calCli]
        onExited: (codice) => {
            root.calendario = codice === 0
            // il servizio dei promemoria e della sincronia: uno solo (se c'è
            // già, anche quello di systemd, il nuovo esce subito)
            if (root.calendario) Quickshell.execDetached(["sh", "-c",
                "if command -v \"$0\" >/dev/null; then exec \"$0\" serve; else exec corewm-cal serve; fi", root.calCli])
        }
    }
    function cercaCalendario() { if (!procCalendario.running) procCalendario.running = true }
    function apriCalendario(giorno, nuovo) {
        const app = ctl.indexOf("/") >= 0 ? ctl.replace(/corewmctl$/, "corewm-calendar") : "corewm-calendar"
        Quickshell.execDetached(["sh", "-c", "if command -v \"$0\" >/dev/null; then exec \"$0\" \"$@\"; else exec corewm-calendar \"$@\"; fi", app]
            .concat(giorno ? ["--date", giorno] : []).concat(nuovo ? ["--new", nuovo] : []))
    }
    // i comandi configurati possono avere argomenti: passano dalla shell
    function apriFileManager() { Quickshell.execDetached(["sh", "-c", config.file_manager]) }
    // emulatori di terminale (linguetta Terminale, «Sgancia dalla sessione»)
    readonly property var terminaliNoti: ["foot", "footclient", "kitty", "alacritty", "org.wezfurlong.wezterm", "xterm", "uxterm",
        "org.gnome.terminal", "gnome-terminal", "org.gnome.console", "konsole", "org.kde.konsole", "xfce4-terminal",
        "terminator", "tilix", "com.gexperts.tilix", "st", "urxvt", "ghostty", "com.mitchellh.ghostty", "corewm-scratch"]
    function eTerminale(appId) {
        const id = (appId || "").toLowerCase()
        if (terminaliNoti.indexOf(id) >= 0) return true
        const e = app(appId)
        return !!(e && e.categories && e.categories.indexOf("TerminalEmulator") >= 0)
    }
    // il terminale predefinito: corewmctl terminal (sganciabile con ptscry)
    function apriTerminale() { esegui(["terminal"]) }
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
            conflittoIstanza = { id: d.id, azione: "", file: d.file || [], name: a && a.name ? a.name : d.id, conflict: d.conflict }
        } catch (e) { console.warn("corewm: richiesta di core-open non valida", e) }
    }
    // Lancia un'app; se è aperta in un'altra sessione (un'altra console)
    // corewmctl lo dice (uscita 3) e si chiede cosa fare (finestra Istanza).
    // modo: "" (chiedi), "--takeover", "--separate", "--anyway"
    property var conflittoIstanza: null   // { id, azione, file, nome, conflitto }
    // --- app in avvio: un segnaposto nella barra finché non compare la
    // finestra (al massimo 20 s); se l'app esce prima senza finestre, le sue
    // ultime righe (dal journal, corewmctl launch-log) in una notifica
    // [{ id, chiave, nome, pids, since, log, dal }]
    property var avvii: []
    function avvioRegistrato(d) {
        if (!d || !d.launched) return
        // l'id senza .desktop, come lo usano DesktopEntries e le icone
        const id = String(d.launched).replace(/\.desktop$/, "")
        const a = app(id) || app(d.launched)
        const nome = a && a.name ? a.name : id
        avvii = avvii.filter(x => x.id !== id).concat([{ id: id, chiave: "a:" + id + ":" + Date.now(), nome: nome,
            pids: d.pids || [], since: d.since || 0, log: d.log || "", dal: Date.now() }])
    }
    // una finestra nuova toglie il segnaposto della sua app (o del suo pid)
    function avvioCompiuto(appId, pid) {
        if (avvii.length === 0) return
        const a = app(appId)
        const id = a && a.id ? a.id : ""
        const norma = x => String(x || "").toLowerCase().replace(/\.desktop$/, "")
        const resto = avvii.filter(x => !(norma(x.id) === norma(appId) || (id && norma(x.id) === norma(id)) || (pid && x.pids.indexOf(pid) >= 0)))
        if (resto.length !== avvii.length) avvii = resto
    }
    onTaskIonChanged: { for (const t of taskIon) avvioCompiuto(t.app, t.pid) }
    Timer {
        // ogni 2 s, solo con app in avvio: quali processi sono ancora vivi
        interval: 2000; repeat: true
        running: root.avvii.length > 0
        onTriggered: {
            const pids = []
            for (const x of root.avvii) for (const p of x.pids) pids.push(String(p))
            procVivi.command = ["sh", "-c", 'for p; do kill -0 "$p" 2>/dev/null && echo "$p"; done; true', "sh"].concat(pids)
            procVivi.running = true
        }
    }
    Process {
        id: procVivi
        stdout: StdioCollector {
            onStreamFinished: {
                const vivi = text.split("\n").filter(x => x).map(Number)
                const ora = Date.now()
                const resto = []
                for (const x of root.avvii) {
                    const vivo = x.pids.some(p => vivi.indexOf(p) >= 0)
                    // uscita senza finestre: forse ha passato il file a un'istanza
                    // già aperta; se ha scritto qualcosa, lo si dice
                    if (!vivo) { if (x.log) root.leggiAvvioFallito(x); continue }
                    if (ora - x.dal > 20000) continue
                    resto.push(x)
                }
                if (resto.length !== root.avvii.length) root.avvii = resto
            }
        }
    }
    function leggiAvvioFallito(x) {
        const p = compLogAvvio.createObject(root, { command: [ctl, "--json", "launch-log", x.log, String(x.since)], avvio: x })
        p.running = true
    }
    Component {
        id: compLogAvvio
        Process {
            id: pla
            property var avvio: null
            stdout: StdioCollector {
                onStreamFinished: {
                    try {
                        const righe = (JSON.parse(text).lines || []).slice(-5)
                        if (righe.length)
                            root.aggiungiEsterna({ source: pla.avvio.nome, type: "app", title: root.tr("ui.avvio_fallito", pla.avvio.nome),
                                                   text: righe.join("\n"), urgency: "normal", level: "warning" })
                    } catch (e) {}
                }
            }
            onExited: destroy()
        }
    }

    // --- avanzamento, contatori e attenzione pubblicati dalle app
    // (com.canonical.Unity.LauncherEntry): { "firefox.desktop": { count, progress, urgent } }
    property var vociLauncher: ({})
    Process {
        id: procLauncher
        command: [root.ctl, "launcher-entries"]
        running: true
        stdout: SplitParser {
            onRead: riga => { try { root.vociLauncher = JSON.parse(riga) || {} } catch (e) {} }
        }
        onExited: riavvioLauncher.start()
    }
    Timer { id: riavvioLauncher; interval: 30000; onTriggered: procLauncher.running = true }
    function launcherDi(t) {
        if (!t) return null
        const a = app(t.appId)
        const k = a && a.id ? a.id : String(t.appId || "")
        return vociLauncher[k] || vociLauncher[k + ".desktop"] || vociLauncher[k.replace(/\.desktop$/, "")] || null
    }
    // l'app della finestra suona (un flusso non in pausa né muto del suo
    // processo, o con lo stesso nome)
    function suonaTask(t, info) {
        const pb = audio.playback || []
        if (pb.length === 0) return false
        const app = String(t.appId || "").toLowerCase()
        return pb.some(s => !s.paused && !s.mute && ((info && info.pid && s.pid === info.pid)
            || (app && (String(s.icon || "").toLowerCase() === app || String(s.app || "").toLowerCase() === app))))
    }
    // --- Bluetooth: le domande degli abbinamenti (corewmctl bt agent), in
    // fila; il processo dorme finché BlueZ non chiede qualcosa
    property var btDomande: []
    function btRispondi(id, si, valore) {
        procBt.write(JSON.stringify({ id: id, ok: si, value: valore || "" }) + "\n")
        btDomande = btDomande.filter(d => d.id !== id)
    }
    Process {
        id: procBt
        command: [root.ctl, "bt", "agent"]
        running: true
        stdinEnabled: true
        stdout: SplitParser {
            onRead: riga => {
                let d = null
                try { d = JSON.parse(riga) } catch (e) { return }
                const altre = root.btDomande.filter(x => x.id !== d.id)
                root.btDomande = d.type === "cancel" ? altre : altre.concat([d])
            }
        }
        onExited: { root.btDomande = []; riavvioBt.start() }
    }
    Timer { id: riavvioBt; interval: 30000; onTriggered: procBt.running = true }

    // terminale sganciabile (sessione ptscry mostrata da quella finestra)
    function ptyDelTask(info) {
        if (!info || !info.pid || !pty.enabled) return null
        return (pty.sessions || []).find(s => s.terminal_pid === info.pid) || null
    }
    // risorse del processo di una finestra (suggerimento): corewmctl proc
    property var procTask: null      // { pid, name, cpu, rss, children… }
    function leggiProc(pid) {
        procTask = null
        if (!pid) return
        procInfo.command = [ctl, "--json", "proc", String(pid)]
        procInfo.running = false
        procInfo.running = true
    }
    Process {
        id: procInfo
        stdout: StdioCollector { onStreamFinished: { try { root.procTask = JSON.parse(text) } catch (e) { root.procTask = null } } }
    }
    // "CPU 4% · 410 MB" (con i processi figli)
    function testoProc(p) {
        if (!p) return ""
        const mb = p.rss / 1048576
        return tr("ui.task_risorse", Math.round(p.cpu), mb >= 1024 ? (mb / 1024).toFixed(1) + " GB" : Math.round(mb) + " MB")
    }
    function terminaProcesso(pid, forza) {
        if (pid > 1) Quickshell.execDetached(["kill", forza ? "-KILL" : "-TERM", String(pid)])
    }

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
                    if (text.indexOf("\"launched\"") >= 0) { try { root.avvioRegistrato(JSON.parse(text)) } catch (e) {} }
                    if (text.indexOf("conflict") >= 0) {
                        try {
                            const d = JSON.parse(text)
                            const a = root.app(pl.idApp)
                            root.conflittoIstanza = { id: pl.idApp, azione: pl.azione, file: pl.file, name: a && a.name ? a.name : pl.idApp, conflict: d.conflict }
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
    // lock = "corewm" (default): la schermata della shell (Blocco.qml, se
    // Quickshell ha PAM); altrimenti il comando scelto (swaylock…)
    property bool bloccoAttivo: false
    property bool bloccoIntegrato: false
    property string filePam: "login"
    property string nomeMacchina: ""
    property string utente: Quickshell.env("USER") || ""
    Process {
        running: true
        command: ["sh", "-c", "if test -e /etc/pam.d/corewm; then echo corewm; elif test -e /etc/pam.d/swaylock; then echo swaylock; else echo login; fi; cat /proc/sys/kernel/hostname; id -un"]
        stdout: StdioCollector {
            onStreamFinished: {
                const l = text.trim().split("\n")
                root.filePam = l[0] || "login"; root.nomeMacchina = l[1] || ""
                if (!root.utente) root.utente = l[2] || ""
            }
        }
    }
    function blocca() {
        if ((config.lock === "corewm" || config.lock === "") && bloccoIntegrato) bloccoAttivo = true
        else if (config.lock && config.lock !== "corewm") Quickshell.execDetached(["sh", "-c", config.lock])
        // blocco integrato non disponibile (Quickshell senza PAM): swaylock se
        // c'è, altrimenti un avviso, mai una sessione lasciata aperta in silenzio
        else Quickshell.execDetached(["sh", "-c", "command -v swaylock >/dev/null && exec swaylock -f || exec notify-send -u critical -a Core:WM \"$1\" \"$2\"", "sh",
                                      tr("ui.blocco_assente"), tr("ui.blocco_assente_testo")])
    }

    // --- cambio utente: si blocca la sessione e si torna al login manager ----
    // (LightDM, SDDM, GDM; con greetd o dalla console non c'è)
    property var cambioUtente: ({ possible: false })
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
        salvaHost(h.name, { maintenance: h.maintenance ? "off" : "on" })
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
        const schema = tema.scheme || "dark"
        const l = (temiTutti || []).filter(t => (t.scheme || "dark") === schema).map(t => t.name)
        return l.length ? l : temi
    }
    function prossimo(lista, attuale) {
        if (!lista || lista.length === 0) return attuale
        const i = lista.indexOf(attuale)
        return lista[(i + 1) % lista.length]
    }

    function opzioniFinestraAttiva() { procFocus.avvia() }

    function aggiorna() {
        procHosts.avvia(); procRecenti.avvia(); procScenari.avvia(); procApps.avvia()
    }

    // rilegge tutto: testi, tema, configurazione, temi e lingue disponibili
    function ricarica() {
        procTesti.avvia(); procTema.avvia(); procConfig.avvia()
        procTemi.avvia(); procTemiTutti.avvia(); procLingue.avvia(); procImpNotifiche.avvia(); aggiorna()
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
    // --- spazi di lavoro e layout di tastiera: da corewmctl, che li chiede a ION
    property var spazi: []
    // le finestre secondo ION, per la barra: { id, pid, app, title, workspace,
    // monitor, urgent, captured, hung, minimized }
    property var taskIon: []
    // il monitor con il fuoco (quello dello spazio attivo)
    readonly property string monitorAttivo: { const a = spazi.find(x => x.active); return a && a.output ? a.output : "" }
    // la finestra di ION di un task della barra (wlr-foreign-toplevel non dà
    // id né pid): stessa app e stesso titolo, o l'unica di quell'app
    // Le coppie si fissano alla comparsa, nell'ordine di creazione (lo stesso
    // dalle due parti): due terminali con lo stesso titolo non si confondono.
    property var ionDi: ({})
    function _appUguale(t, x) { return String(t.appId || "").toLowerCase() === String(x.app || "").toLowerCase() }
    function abbinaTask() {
        const vive = {}, prese = {}, r = {}
        for (const x of taskIon) vive[x.id] = x
        const libere = []
        for (const k of _idTask) {
            const x = vive[ionDi[k.id]]
            if (x && !prese[x.id] && _appUguale(k.t, x)) { r[k.id] = x.id; prese[x.id] = true }
            else libere.push(k)
        }
        const ion = taskIon.slice().sort((a, b) => a.id - b.id)
        for (const conTitolo of [true, false]) for (const k of libere) {
            if (r[k.id] !== undefined) continue
            const x = ion.find(y => !prese[y.id] && _appUguale(k.t, y) && (!conTitolo || y.title === (k.t.title || "")))
            if (x) { r[k.id] = x.id; prese[x.id] = true }
        }
        if (JSON.stringify(r) !== JSON.stringify(ionDi)) ionDi = r
    }
    on_IdTaskChanged: abbinaTask()
    // dalla più recente per uso; quelle che ION non ha ancora detto, in fondo
    function perUso(ts) {
        const u = t => { const x = infoTask(t); return x && x.used ? x.used : 0 }
        return ts.map((t, i) => ({ t: t, u: u(t), i: i })).sort((a, b) => (b.u - a.u) || (a.i - b.i)).map(x => x.t)
    }

    // --- sottobarra dei task ([bar] subbar, subbar_delay, alert_words) ----------------
    readonly property bool sottobarra: ((config.bar || {}).subbar || "") === "on"
    readonly property int ritardoSottobarra: { const v = (config.bar || {}).subbar_delay; return v === undefined || v === null ? 80 : Number(v) }
    readonly property var paroleAvviso: (config.bar || {}).alert_words || []
    // che cosa c'è nei terminali: pid → { command, dir, user, host, root }.
    // Si rilegge all'apertura della sottobarra e, al più ogni 5 s, quando
    // cambiano i terminali o i loro titoli
    property var terminali: ({})
    property string _terminaliDi: ""
    property real _terminaliAlle: 0
    function leggiTerminali() {
        if (procTerminali.running) return
        const p = taskIon.filter(x => x.pid > 1 && eTerminale(x.app)).map(x => String(x.pid)).filter((x, i, l) => l.indexOf(x) === i)
        if (!p.length) { if (Object.keys(terminali).length) terminali = ({}); return }
        _terminaliAlle = Date.now()
        procTerminali.command = [ctl, "--json", "terminal-info"].concat(p)
        procTerminali.running = true
    }
    Process {
        id: procTerminali
        stdout: StdioCollector {
            onStreamFinished: {
                let d = {}
                try { d = JSON.parse(text) || {} } catch (e) { return }
                if (JSON.stringify(d) !== JSON.stringify(root.terminali)) root.terminali = d
            }
        }
    }
    Timer { id: attesaTerminali; onTriggered: root.leggiTerminali() }
    function _terminaliCambiati() {
        if (!sottobarra) return
        const k = JSON.stringify(taskIon.filter(x => eTerminale(x.app)).map(x => [x.id, x.title]))
        if (k === _terminaliDi) return
        _terminaliDi = k
        if (!attesaTerminali.running) { attesaTerminali.interval = Math.max(400, 5000 - (Date.now() - _terminaliAlle)); attesaTerminali.start() }
    }
    onSottobarraChanged: _terminaliCambiati()
    function hostInventario_(nome) {
        const n = String(nome || "").toLowerCase()
        return n ? hosts.find(x => x.name.toLowerCase() === n || String(x.address || "").toLowerCase() === n)
            || hosts.find(x => x.name.split(".")[0].toLowerCase() === n.split(".")[0] && !/^\d+\./.test(n)) || null : null
    }
    // come si presenta una finestra nella sottobarra: { utente, host, testo,
    // sotto, root, h (inventario), avviso }
    function vistaTask(t, info) {
        const a = app(t.appId), nome = a && a.name ? a.name : (t.appId || "")
        const parola = Titolo.segnala(t.title, paroleAvviso)
        if (!eTerminale(t.appId)) return { utente: "", host: "", testo: Titolo.applicazione(t.title, nome) || nome, sotto: nome, root: false, h: null, avviso: parola }
        const v = Titolo.terminale(t.title)
        const p = info ? terminali[info.pid] : null
        // dentro ssh il titolo lo scrive l'host: se lo dice, è più preciso
        const utente = v.utente || (p && p.user) || "", host = v.host || (p && p.host) || ""
        const h = hostInventario_(p && p.host ? p.host : host) || hostInventario_(host)
        // i terminali sganciabili e i multiplatori mostrano il titolo di dentro
        const cmd = p && !p.host && p.command && !/^(ptscry|tmux|screen|zellij)\b/.test(p.command) ? p.command : ""
        const dir = (p && p.dir) || ""
        // con l'host in vista conta che cosa ci gira; senza, il titolo distingue
        // le finestre e il comando va sotto
        const testo = (host ? cmd || v.testo : v.testo || cmd) || dir || (p && p.host ? "ssh" : "")
        return { utente: utente, host: host ? host.replace(/^([A-Za-z][\w-]*)\..*$/, "$1") : "", testo: testo || nome, sotto: cmd && cmd !== testo ? cmd : dir && dir !== testo ? dir : nome,
                 root: utente === "root" || !!(p && p.root), h: h, avviso: parola || !!(h && (h.environment === "production" || h.state === "production")) }
    }
    function infoTask(t) {
        if (!t) return null
        const mio = ionDi[idTask(t)]
        if (mio !== undefined) { const x = taskIon.find(y => y.id === mio); if (x) return x }
        const app = String(t.appId || "").toLowerCase()
        const l = taskIon.filter(x => String(x.app || "").toLowerCase() === app)
        if (l.length === 1) return l[0]
        return l.find(x => x.title === t.title) || null
    }
    // Mod+Ctrl+1…9 (ION): l'N-esimo task della barra del monitor con il fuoco
    signal attivaTaskN(int n)
    // { layouts: [{ code, variant, name }], active }
    property var tastiera: ({ layouts: [], active: 0 })
    readonly property var layoutAttivo: tastiera.layouts[tastiera.active] || null
    function scegliLayout(q) { esegui(["keyboard-layout", String(q)]) }
    Process {
        id: procSpazi
        command: [root.ctl, "state", "--follow"]
        running: true
        stdout: SplitParser {
            onRead: riga => {
                try {
                    const d = JSON.parse(riga) || {}
                    // ogni parte solo se cambia (i titoli dei terminali cambiano spesso)
                    const sp = d.workspaces || []
                    if (JSON.stringify(sp) !== JSON.stringify(root.spazi)) { root.spazi = sp; root.giroSpazi++ }
                    const tk = d.tasks || []
                    if (JSON.stringify(tk) !== JSON.stringify(root.taskIon)) { root.taskIon = tk; root.abbinaTask(); root._terminaliCambiati() }
                    root.monitorPuntatore = d.pointer || ""
                    const t = d.keyboard || { layouts: [], active: 0 }
                    if (JSON.stringify(t) !== JSON.stringify(root.tastiera)) root.tastiera = t
                } catch (e) { console.warn("corewm: stato di ION non valido", e) }
            }
        }
        // se il compositore o corewmctl si interrompono, si riparte
        onExited: riavvioSpazi.start()
    }
    Timer { id: riavvioSpazi; interval: 2000; onTriggered: procSpazi.running = true }

    // --- audio: stato da corewmctl audio status --follow ----------------------
    // { server, driver, outputs, inputs, playback, record, cards }; server ""
    // se non c'è un server audio (pactl, wpctl o amixer)
    property var audio: ({ server: "", outputs: [], inputs: [], playback: [], record: [], cards: [] })
    readonly property int audioPasso: Math.max(1, Math.min(25, Number(valoreConfig("audio.step")) || 5))
    readonly property int audioMax: String(valoreConfig("audio.max")) === "150" ? 150 : 100
    readonly property bool audioOsd: String(valoreConfig("audio.osd")) !== "false"
    readonly property var uscita: audio.outputs.find(d => d.default) || audio.outputs[0] || null
    readonly property var ingresso: audio.inputs.find(d => d.default) || audio.inputs[0] || null
    // app che registrano da un ingresso vero (non dal monitor di un'uscita)
    readonly property var microfonoInUso: audio.record.filter(s => s.device !== "")
    // indicatore a schermo: { tipo: "output"|"input", quando }
    property var osdAudio: null
    Process {
        id: procAudio
        command: [root.ctl, "--json", "audio", "status", "--follow"]
        running: true
        stdout: SplitParser {
            onRead: riga => {
                try {
                    const a = JSON.parse(riga)
                    for (const k of ["outputs", "inputs", "playback", "record", "cards"]) a[k] = a[k] || []
                    root.audio = a
                } catch (e) { console.warn("corewm: stato audio non valido", e) }
            }
        }
        onExited: riavvioAudio.start()
    }
    Timer { id: riavvioAudio; interval: 3000; onTriggered: procAudio.running = true }
    function audioVolume(tipo, id, valore) { esegui(["audio", "volume", tipo, String(id), String(valore), "--max", String(audioMax)]) }
    function audioMuto(tipo, id, op) { esegui(["audio", "mute", tipo, String(id), op || "toggle"]) }
    function audioPredefinito(tipo, id) { esegui(["audio", "default", tipo, String(id)]) }
    function audioSposta(tipo, flusso, dispositivo) { esegui(["audio", "move", tipo, String(flusso), String(dispositivo)]) }
    function audioProfilo(scheda, profilo) { esegui(["audio", "profile", String(scheda), profilo]) }
    function audioPorta(tipo, id, porta) { esegui(["audio", "port", tipo, String(id), porta]) }
    // --- equalizzatore e profili audio (corewmctl audio settings) ---------------
    property var audioImp: ({ eq: { enabled: false, preset: "flat", auto: true, preamp: 0, gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0], output: "" },
                              supported: false, reason: "", bands: [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000], max: 12, presets: [], profiles: [] })
    property string audioScheda: "devices"    // sezione del pannello stretto
    property bool audioIntero: false          // pannello a tutto schermo
    property string audioErrore: ""
    onLinguettaChanged: if (linguetta !== "audio") audioIntero = false
    // i comandi partono uno alla volta, nell'ordine; quelli "dal vivo" (mentre
    // si trascina una banda) si sostituiscono: conta solo l'ultimo
    property var _codaAudio: []
    property real _profiloAlle: 0
    function audioFai(argv, vivo) {
        _codaAudio = _codaAudio.filter(x => !x.vivo).concat([{ argv: argv, vivo: vivo }])
        if (argv[1] === "profile-apply") _profiloAlle = Date.now()
        if (!vivo) audioErrore = ""
        _audioAvanti()
    }
    function _audioAvanti() {
        if (procAudioFai.running || procAudioFai.finiti > 0 || !_codaAudio.length) return
        const x = _codaAudio[0]
        _codaAudio = _codaAudio.slice(1)
        procAudioFai.vivo = x.vivo
        procAudioFai.command = [ctl, "--json"].concat(x.argv)
        procAudioFai.running = true
    }
    Process {
        id: procAudioFai
        property bool vivo: false
        property int finiti: 0
        // uscita e flussi finiscono in qualunque ordine
        stdout: StdioCollector { id: uscitaAudioFai; onStreamFinished: procAudioFai.finito() }
        stderr: StdioCollector { id: erroreAudioFai; onStreamFinished: procAudioFai.finito() }
        onExited: finito()
        function finito() {
            if (++finiti < 3) return
            finiti = 0
            const e = erroreAudioFai.text.trim().replace(/^corewmctl:\s*/, "")
            if (e && !vivo) root.audioErrore = e
            else if (uscitaAudioFai.text.indexOf("\"missing\"") >= 0) {
                try {
                    const m = JSON.parse(uscitaAudioFai.text).missing || []
                    if (m.length) root.audioErrore = root.tr("ui.audio_profilo_mancanti", m.join(", "))
                } catch (x) {}
            }
            if (!vivo) root.leggiAudioImp()
            Qt.callLater(root._audioAvanti)
        }
    }
    property string _audioImp: ""
    function leggiAudioImp() { if (procAudioImp.running) procAudioImp.ancora = true; else procAudioImp.running = true }
    Process {
        id: procAudioImp
        property bool ancora: false
        command: [root.ctl, "--json", "audio", "settings"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text.trim()) return
                // anche se uguale: chiude le modifiche in corso nel pannello
                try { root.audioImp = JSON.parse(text) } catch (e) {}
            }
        }
        stderr: StdioCollector { onStreamFinished: if (text.trim()) root.audioErrore = text.trim().replace(/^corewmctl:\s*/, "") }
        onExited: if (ancora) { ancora = false; riprovaAudioImp.start() }
    }
    Timer { id: riprovaAudioImp; interval: 50; onTriggered: procAudioImp.running = true }
    // cambiato da un'altra console o da terminale
    FileView {
        path: root.dirConfig + "/audio.toml"
        printErrors: false
        watchChanges: true
        onFileChanged: { reload(); attesaAudioImp.restart() }
    }
    Timer { id: attesaAudioImp; interval: 250; onTriggered: if (!procAudioFai.running && !root._codaAudio.length) root.leggiAudioImp() }
    readonly property string _serverAudio: audio.server
    on_ServerAudioChanged: leggiAudioImp()
    // un profilo "automatico" si applica quando compare la sua uscita: non
    // all'avvio, né mentre se ne sta applicando un altro
    property var _usciteNote: null
    onAudioChanged: {
        if (!audio.server) { _usciteNote = null; return }
        const ora = audio.outputs.map(d => d.name), prima = _usciteNote
        _usciteNote = ora
        if (prima === null || Date.now() - _profiloAlle < 5000) return
        const p = audioImp.profiles.find(x => x.auto && x.output && ora.indexOf(x.output.name) >= 0 && prima.indexOf(x.output.name) < 0)
        if (p) audioFai(["audio", "profile-apply", p.name], false)
    }
    // tasti multimediali (da ION): raise, lower, mute, mic-mute
    function tastoAudio(azione) {
        if (!audio.server) return
        const tipo = azione === "mic-mute" ? "input" : "output"
        if (azione === "raise") audioVolume("output", "@default", "+" + audioPasso)
        else if (azione === "lower") audioVolume("output", "@default", "-" + audioPasso)
        else if (azione === "mute" || azione === "mic-mute") audioMuto(tipo, "@default")
        else return
        if (audioOsd) osdAudio = { tipo: tipo, quando: Date.now() }
    }
    // --- tasti Fn: luminosità, radio, monitor; schermate -------------------------
    // indicatore a schermo: { tipo: "brightness"|"keyboard"|"airplane"|"bluetooth"|
    // "display-single"|"error"|"shot", valore (%), acceso, testo, file, quando }
    property var osdSistema: null
    function mostraOsd(o) { o.quando = Date.now(); osdSistema = o }
    // comando con risposta JSON; l'errore va all'indicatore, non alla barra
    component Comando: Process {
        id: com
        property var alRisultato: function (dati) {}
        property var alErrore: function (testo) { root.mostraOsd({ tipo: "error", testo: testo }) }
        function avvia(argv) { if (argv) command = [root.ctl, "--json"].concat(argv); running = false; running = true }
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text) return
                try { com.alRisultato(JSON.parse(text)) }
                catch (e) { console.warn("corewm: risposta non valida da", com.command, e) }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: if (text.trim()) com.alErrore(text.trim().replace(/^corewmctl:\s*/, ""))
        }
    }
    readonly property int lucePasso: 5
    // pressioni arrivate mentre il comando precedente gira: si sommano
    property int _luceResto: 0
    property string _luceDi: ""
    function tastoLuce(azione) {
        const tastiera = azione.indexOf("kbd") === 0
        const di = tastiera ? "keyboard" : "screen"
        if (azione === "kbdToggle") { procLuce.avvia(["brightness", "keyboard", "toggle"]); return }
        const passo = /aise$/.test(azione) ? lucePasso : -lucePasso
        if (procLuce.running && _luceDi === di) { _luceResto += passo; return }
        _luceDi = di
        procLuce.avvia(["brightness", di, (passo > 0 ? "+" : "") + passo])
    }
    Comando {
        id: procLuce
        alRisultato: d => root.mostraOsd({ tipo: d.kind === "keyboard" ? "keyboard" : "brightness", valore: d.percent })
        onExited: if (root._luceResto !== 0) {
            const r = root._luceResto
            root._luceResto = 0
            avvia(["brightness", root._luceDi, (r > 0 ? "+" : "") + r])
        }
    }
    function tastoRadio(tipo) { procRadio.avvia([tipo === "bluetooth" ? "bluetooth" : "airplane", "toggle"]) }
    Comando {
        id: procRadio
        alRisultato: d => {
            if (procRadio.command.indexOf("bluetooth") >= 0) root.mostraOsd({ tipo: "bluetooth", acceso: !!d.bluetooth })
            else root.mostraOsd({ tipo: "airplane", acceso: !!d.airplane })
        }
    }
    // scelta dei monitor (tasto Fn dello schermo): ogni pressione passa alla
    // modalità seguente; si applica 1,5 s dopo l'ultima, o subito con un clic
    // { modi: ["extend", …], attuale, indice }
    property var schermiScelta: null
    function tastoSchermi() {
        if (schermiScelta) {
            schermiScelta = Object.assign({}, schermiScelta, { indice: (schermiScelta.indice + 1) % schermiScelta.modi.length })
            applicaSchermi.restart()
            return
        }
        if (!procSchermi.running) procSchermi.avvia(["output-mode", "status"])
    }
    function scegliSchermi(i) {
        if (!schermiScelta) return
        schermiScelta = Object.assign({}, schermiScelta, { indice: i })
        applicaSchermi.stop()
        applicaSchermi.triggered()
    }
    Comando {
        id: procSchermi
        alRisultato: d => {
            const modi = d.available || []
            if (modi.length < 2) { root.mostraOsd({ tipo: "display-single" }); return }
            const i = modi.indexOf(d.mode)
            root.schermiScelta = { modi: modi, attuale: d.mode, indice: (i + 1) % modi.length }
            applicaSchermi.restart()
        }
    }
    Timer {
        id: applicaSchermi
        interval: 1500
        onTriggered: {
            const s = root.schermiScelta
            root.schermiScelta = null
            if (s && s.modi[s.indice] !== s.attuale) procSchermiSet.avvia(["output-mode", s.modi[s.indice]])
        }
    }
    Comando { id: procSchermiSet }
    // schermate: "menu" apre la selezione (area, finestra, schermo) su ogni
    // monitor; "screen" e "window" catturano subito
    property bool catturaAperta: false
    property string catturaModo: "area"       // area, window, screen
    property int catturaRitardo: 0            // secondi, solo per finestra e schermo dal menu
    // scopo dell'overlay: "shot" (schermata) o "rec" (registrazione)
    property string catturaScopo: "shot"
    function tastoCattura(modo) {
        // Ctrl+Stamp: sceglie cosa registrare, o ferma la registrazione in corso
        if (modo === "record") {
            if (registrazione.active || regConto > 0) { fermaRegistrazione(); return }
            if (!catturaAperta) { catturaScopo = "rec"; catturaModo = "area"; catturaAperta = true }
            return
        }
        if (modo === "menu") { if (!catturaAperta) { catturaScopo = "shot"; catturaModo = "area"; catturaAperta = true } return }
        if (catturaAperta) return
        cattura([modo])
    }
    // dall'anello: si aspetta che l'anello sparisca prima della foto ferma
    function apriCattura() { ritardoCattura.modo = "menu"; ritardoCattura.restart() }
    function apriRegistrazione() { ritardoCattura.modo = "record"; ritardoCattura.restart() }
    Timer { id: ritardoCattura; property string modo: "menu"; interval: 300; onTriggered: root.tastoCattura(modo) }
    // argv come per corewmctl shot. Le catture dal vivo aspettano che gli
    // indicatori a schermo (anche l'anteprima della schermata prima) spariscano
    property bool catturaInCorso: false
    property var _catturaArgv: []
    function cattura(argv) {
        _catturaArgv = ["shot"].concat(argv)
        catturaInCorso = true
        if (argv[0] === "crop") avviaCattura.triggered()
        else avviaCattura.restart()
    }
    Timer { id: avviaCattura; interval: 200; onTriggered: procCattura.avvia(root._catturaArgv) }
    Comando {
        id: procCattura
        alRisultato: d => root.mostraOsd({ tipo: "shot", file: d.file || "", acceso: !!d.clipboard })
        onExited: root.catturaInCorso = false
    }
    function apriFile(f) { if (f) Quickshell.execDetached(["core-open", f]) }

    // Durante un drag and drop Quickshell non manda la richiesta di attivazione
    // (foreign-toplevel): la finestra si cerca per app e titolo tra quelle di
    // ION e si porta in primo piano con corewmctl window focus.
    function attivaDaTrascinamento(t) {
        procAttivaTrascinamento.cercata = { app: t.appId || "", title: t.title || "" }
        procAttivaTrascinamento.avvia(["windows"])
    }
    Comando {
        id: procAttivaTrascinamento
        property var cercata: ({})
        alRisultato: d => {
            const l = (d || []).filter(w => w.app === cercata.app && w.title === cercata.title)
            const w = l.find(x => !x.active) || l[0]
            if (w) root.esegui(["window", "focus", String(w.id)])
        }
    }

    // --- menu delle app in pari con le app installate --------------------------
    // corewmctl apps-refresh: ambiente di login (cartelle nuove di PATH e
    // XDG_DATA_DIRS), id .desktop cambiati di preferiti e lanciatori, cache delle
    // icone. A mano (anello, IPC) o da sé dopo un aggiornamento dei pacchetti:
    // gli hook di pacman, apt e dnf scrivono /var/lib/corewm/apps-changed.
    function aggiornaApp(auto) {
        if (procAggiornaApp.running) return
        procAggiornaApp.automatico = !!auto
        procAggiornaApp.avvia(["apps-refresh"].concat(auto ? ["--auto"] : []))
    }
    // le app consentite (OnlyShowIn, TryExec…) si rileggono, con le icone che
    // le app nuove installano da sé (senza, un'app installata con la shell
    // accesa resterebbe senza icona fino al riavvio)
    function ricaricaApp() { procApps.avvia(); cercaMorrigan(); cercaCalendario(); if (iconeProprie) cercaIconeOriginali() }
    Comando {
        id: procAggiornaApp
        property bool automatico: false
        // con il riavvio della shell l'esito lo mostra la shell nuova
        alRisultato: d => { if (!d.shell_restart) root.esitoApp(d, automatico) }
    }
    function esitoApp(d, auto) {
        cercaMorrigan()
        if (iconeProprie) cercaIconeOriginali()
        let cartelle = 0
        for (const k in (d.added || {})) cartelle += d.added[k].length
        const fissi = (d.fixed || []).length, mancano = (d.missing || []).length
        // da sé: zitti se non è cambiato niente
        if (auto && cartelle === 0 && fissi === 0) return
        const parti = [tr("ui.app_aggiornate", d.apps || 0)]
        if (cartelle) parti.push(tr("ui.app_cartelle_nuove", cartelle))
        if (fissi) parti.push(tr("ui.app_id_corretti", fissi))
        if (mancano) parti.push(tr("ui.app_id_mancanti", mancano) + ": " + d.missing.join(", "))
        mostraOsd({ tipo: "apps", testo: parti.join(" · ") })
    }
    // esito di un aggiornamento che ha riavviato la shell (scritto da corewmctl)
    FileView {
        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/corewm/apps-refresh.json"
        printErrors: false
        onLoaded: {
            try {
                const d = JSON.parse(text())
                if (d.shell_restart && Date.now() / 1000 - d.time < 30) root.esitoApp(d, false)
            } catch (e) {}
        }
    }
    FileView {
        path: "/var/lib/corewm/apps-changed"
        watchChanges: true
        printErrors: false
        onFileChanged: attesaAggiornaApp.restart()
    }
    // un aggiornamento dei pacchetti tocca il file più volte: si aspetta la fine
    Timer { id: attesaAggiornaApp; interval: 4000; onTriggered: root.aggiornaApp(true) }

    // barra in alto ([bar] position = top): menu e riquadri della barra si
    // aprono verso il basso
    readonly property bool barraInAlto: ((config.bar || {}).position || "") === "top"
    // anteprime delle finestre sui task ([bar] previews, preview_delay)
    readonly property bool anteprimeTask: ((config.bar || {}).previews || "") !== "off"
    readonly property int ritardoAnteprime: Number((config.bar || {}).preview_delay) || 500
    // clic sull'esagono della barra: anello o menu classico ([bar] ring_click)
    readonly property bool menuClassico: ((config.bar || {}).ring_click || "") === "classic"

    // icona del volume: muto, basso, medio, alto
    function iconaVolume(d) {
        if (!d || d.mute || d.volume === 0) return "audio-muted"
        return d.volume < 34 ? "audio-low" : d.volume < 67 ? "audio-medium" : "audio-high"
    }
    function iconaDispositivo(d) { return d ? "audio-" + (d.icon || "speaker") : "audio-speaker" }

    function spazioAttivo() {
        void giroSpazi
        for (let i = 0; i < spazi.length; i++)
            if (spazi[i].active) return spazi[i].number
        return 1
    }

    // stessi nomi di campo usati da barra e panoramica
    function infoSpazio(n) {
        void giroSpazi
        for (let i = 0; i < spazi.length; i++)
            if (spazi[i].number === n)
                return { number: n, name: spazi[i].name, focused: spazi[i].active, urgent: spazi[i].urgent }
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
            if (urgenzaDbus(v[i]) === "critical") n++
        for (let i = 0; i < esterne.length; i++)
            if (esterne[i].urgency === "critical") n++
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

    // --- non disturbare ([services] do_not_disturb: "22:00-07:00", "always") --
    // il pulsante del pannello lo forza acceso o spento fino al prossimo clic
    property var dndForzato: null
    property date adesso: new Date()
    Timer { interval: 30000; running: true; repeat: true; onTriggered: root.adesso = new Date() }
    readonly property bool dndOrario: {
        const v = (config.services || {}).do_not_disturb || ""
        if (v === "always") return true
        const m = /^(\d{1,2}):(\d{2})-(\d{1,2}):(\d{2})$/.exec(v.replace(/\s/g, ""))
        if (!m) return false
        const ora = adesso.getHours() * 60 + adesso.getMinutes()
        const da = +m[1] * 60 + +m[2], a = +m[3] * 60 + +m[4]
        return da <= a ? (ora >= da && ora < a) : (ora >= da || ora < a)
    }
    // Non disturbare a tempo (corewmctl dnd, Inti): fino a dnd_until
    readonly property real dndFino: impNotifiche.dnd_until ? Date.parse(impNotifiche.dnd_until) : 0
    readonly property bool dndATempo: dndFino > adesso.getTime()
    readonly property bool nonDisturbare: dndATempo || (dndForzato === null ? dndOrario : dndForzato)
    // la scelta a mano vale fino al prossimo cambio dell'orario
    onDndOrarioChanged: dndForzato = null
    // allo scadere del tempo si aggiorna subito (non al prossimo giro di 30 s)
    Timer {
        interval: Math.max(1000, Math.min(root.dndFino - Date.now() + 500, 2147483000))
        running: root.dndATempo
        onTriggered: root.adesso = new Date()
    }
    function alternaNonDisturbare() {
        if (nonDisturbare) {
            if (dndATempo) {
                impNotifiche = Object.assign({}, impNotifiche, { dnd_until: "" })
                Quickshell.execDetached([ctl, "dnd", "off"])
            }
            dndForzato = dndOrario ? false : null
        } else dndForzato = true
    }

    // --- regole per app e storico (notifications.toml, Inti) ----------------
    property var impNotifiche: ({ history: true, rules: [], dnd_until: "" })
    // anche la configurazione: l'orario di Non disturbare sta in corewm.toml
    function ricaricaNotifiche() { procImpNotifiche.avvia(); procConfig.avvia() }
    readonly property var regoleNotifiche: {
        const m = {}
        for (const r of (impNotifiche.rules || [])) m[String(r.app).trim().toLowerCase()] = r
        return m
    }
    // la regola della prima app che ne ha una, altrimenti quella per tutte ("*")
    function regolaNotifica(nomi) {
        for (const a of nomi) {
            const r = regoleNotifiche[String(a || "").trim().toLowerCase()]
            if (r) return r
        }
        return regoleNotifiche["*"] || null
    }
    // urgenza delle notifiche D-Bus cambiata da una regola: id → low|normal|critical
    property var urgenzeForzate: ({})
    function urgenzaDbus(n) {
        const f = urgenzeForzate[n.id]
        if (f) return f
        return n.urgency === NotificationUrgency.Critical ? "critical" : n.urgency === NotificationUrgency.Low ? "low" : "normal"
    }
    // al più un suono ogni 2 s: una raffica di notifiche (journal, script)
    // non avvia un lettore per ognuna
    property real ultimoSuono: 0
    function suonaNotifica(r) {
        if (!r || !r.sound || r.sound === "none" || nonDisturbare) return
        // avviso visivo (accessibilità): un lampo dello schermo con il suono
        if (avvisoVisivo) Quickshell.execDetached([ctl, "a11y", "flash"])
        const t = Date.now()
        if (t - ultimoSuono < 2000) return
        ultimoSuono = t
        Quickshell.execDetached([ctl, "notif-sound", r.sound])
    }
    // storico: una riga JSON a corewmctl notif-store
    function registraNotifica(e) {
        if (impNotifiche.history === false || !procStorico.running) return
        e.time = new Date().toISOString()
        e.dnd = nonDisturbare
        procStorico.write(JSON.stringify(e) + "\n")
    }
    function arrivoDbus(n) {
        const app = n.appName || n.desktopEntry || ""
        const r = regolaNotifica([n.appName, n.desktopEntry])
        if (r && r.priority) {
            const u = {}
            // si tengono solo le notifiche ancora presenti
            const v = server.trackedNotifications.values
            for (let i = 0; i < v.length; i++) if (urgenzeForzate[v[i].id]) u[v[i].id] = urgenzeForzate[v[i].id]
            u[n.id] = r.priority
            urgenzeForzate = u
        }
        const muta = !!(r && r.mute)
        registraNotifica({ kind: "dbus", app: app, title: n.summary || "", text: n.body || "", urgency: urgenzaDbus(n), muted: muta })
        if (muta) return
        n.tracked = true
        suonaNotifica(r)
    }

    // { fonte, tipo, titolo, testo, urgenza, livello, ora }
    // nome con cui si silenzia una notifica: l'app D-Bus, il programma del
    // journal (es. accounts-daemon), la fonte per le altre
    function chiaveSilenzio(n) {
        if (n.appName !== undefined) return n.appName || n.desktopEntry || ""
        return n.type === "journal" && n.title ? n.title : (n.source || "")
    }
    // «Silenzia» dal pannello: regola mute in notifications.toml (Inti la
    // mostra e la toglie) e via le notifiche di quell'app già presenti
    function silenziaNotifiche(nome) {
        if (!nome) return
        procSilenzia.avvia(["notif-rule", nome, "mute=on"])
        const k = nome.trim().toLowerCase()
        const v = server.trackedNotifications.values.slice()
        for (const x of v) if (String(x.appName || x.desktopEntry || "").trim().toLowerCase() === k) x.dismiss()
        esterne = esterne.filter(x => String(chiaveSilenzio(x)).trim().toLowerCase() !== k)
    }
    Comando { id: procSilenzia; onExited: root.ricaricaNotifiche() }
    function aggiungiEsterna(n) {
        // sotto il livello minimo ([services] min_level) non si mostra
        const min = livelli.indexOf((config.services || {}).min_level || "")
        if (min >= 0 && n.level && livelli.indexOf(n.level) > min) return
        // regola: del programma del journal (o del titolo) se c'è, altrimenti
        // della fonte; priorità, muta, suono
        const r = regolaNotifica([chiaveSilenzio(n), n.source])
        if (r && r.priority) n.urgency = r.priority
        const muta = !!(r && r.mute)
        registraNotifica({ kind: "source", app: n.source || "", title: n.title || n.source || "", text: n.text || "",
                           urgency: n.urgency || "normal", level: n.level || "", muted: muta })
        if (muta) return
        suonaNotifica(r)
        n.id = prossimaEsterna++
        if (!n.time) n.time = new Date().toISOString()
        // la stessa riga della stessa fonte (fonte ripartita) non si ripete
        const prima = esterne.filter(x => !(x.source === n.source && x.text === n.text))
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
                root.aggiungiEsterna({ source: "tunnel", type: "ssh", title: root.tr("ui.tunnel_errore"), text: text.trim().replace(/^corewmctl: /, ""), urgency: "normal", level: "err" })
        }
        onExited: root.rileggiTunnel()
    }
    // un tunnel può cadere da sé (rete, host riavviato): si ricontrolla
    Timer { interval: 15000; running: root.tunnel.length > 0; repeat: true; onTriggered: root.rileggiTunnel() }

    // --- stato degli host ([services] host_check, secondi; 0 spento) ------
    // { nome: { stato: "up"|"ping"|"down"|"manutenzione", ms } }
    property var statoHost: ({})
    readonly property int ogniControllo: {
        const v = (config.services || {}).host_check
        return v === undefined || v === "" ? 60 : Number(v)
    }
    function coloreStato(nome) {
        const s = (statoHost[nome] || {}).state
        return s === "up" ? "#39ff88" : s === "ping" ? "#ffd23f" : s === "down" ? "#ff3b3b" : "transparent"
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
                    if (!prima || prima.state === s.state || s.state === "maintenance" || prima.state === "maintenance") continue
                    if (s.state === "down")
                        root.aggiungiEsterna({ source: "host", type: "state", title: s.host, text: root.tr("ui.stato_giu", s.host), urgency: "critical", level: "err" })
                    else if (prima.state === "down")
                        root.aggiungiEsterna({ source: "host", type: "state", title: s.host, text: root.tr("ui.stato_su", s.host), urgency: "normal", level: "notice" })
                }
                root.statoHost = nuovo
            }
        }
        onExited: if (root.ogniControllo > 0) riavvioStato.start()
    }
    Timer { id: riavvioStato; interval: 10000; onTriggered: procStato.running = root.ogniControllo > 0 }
    // intervallo cambiato nelle Impostazioni: si riparte con quello nuovo
    onOgniControlloChanged: { procStato.running = false; if (ogniControllo > 0) riavvioStato.restart(); else statoHost = ({}) }
    // --- accessibilità ([accessibility]): la lente, i filtri e i tasti li fa ION ---
    readonly property var a11y: config.accessibility || ({})
    readonly property bool avvisoVisivo: a11y.visual_bell === "true"
    // tastiera a schermo (Mod+Alt+K, pulsante delle Impostazioni)
    property bool tastieraSchermo: false
    function alternaTastieraSchermo() { tastieraSchermo = !tastieraSchermo }
    function alternaLettore() { procLettore.running = false; procLettore.running = true }
    // Mod+Alt+S: se Orca non parte lo dice una notifica
    Process {
        id: procLettore
        command: [root.ctl, "--json", "a11y", "reader", "toggle"]
        stderr: StdioCollector {
            onStreamFinished: if (text.trim()) root.aggiungiEsterna({ source: "a11y", type: "reader", title: root.tr("ui.ac_lettore"), text: text.trim().replace(/^corewmctl:\s*/, ""), urgency: "normal", level: "warning" })
        }
    }
    // lettore dello schermo acceso nelle impostazioni: Orca parte con la sessione
    property bool lettoreAvviato: false
    onA11yChanged: if (!lettoreAvviato && a11y.screen_reader === "true") { lettoreAvviato = true; Quickshell.execDetached([ctl, "a11y", "reader", "on"]) }

    // --- aggiornamenti ([services] update_check: daily, il default, o off) ---
    // Un controllo dieci minuti dopo l'avvio e poi ogni giorno (corewmctl pkg
    // updates, da utente); una notifica quando gli aggiornamenti crescono.
    // Impostazioni → Aggiornamenti aggiorna gli stessi dati.
    readonly property bool controlloAggiornamenti: (config.services || {}).update_check !== "off"
    property var aggiornamenti: null          // { updates, warnings, reboot }
    property int aggiornamentiNotificati: 0
    // daImpostazioni: la pagina è aperta, niente notifica
    function leggiAggiornamenti(d, daImpostazioni) {
        aggiornamenti = d
        const n = (d.updates || []).length
        if (n > aggiornamentiNotificati && controlloAggiornamenti && !daImpostazioni)
            aggiungiEsterna({ source: "updates", type: "updates", title: tr("ui.agg_titolo_notifica"), text: tr("ui.agg_notifica", n), urgency: "normal", level: "notice" })
        aggiornamentiNotificati = n
    }
    Process {
        id: procAggiornamenti
        command: [root.ctl, "--json", "pkg", "updates"]
        stdout: StdioCollector { onStreamFinished: { try { root.leggiAggiornamenti(JSON.parse(text)) } catch (e) {} } }
    }
    Timer {
        id: tAggiornamenti
        interval: 600000; repeat: true
        running: root.controlloAggiornamenti
        onTriggered: { interval = 86400000; if (!procAggiornamenti.running) procAggiornamenti.running = true }
    }
    // Clic su una notifica D-Bus (o su una sua azione): l'app riceve
    // ActionInvoked e si apre al punto giusto (il client di posta sull'email).
    // Prima ION concede il fuoco alla prossima attivazione di quell'app, anche
    // da un altro spazio: Quickshell non manda gettoni di attivazione.
    // Senza azione "default": fuoco alla finestra dell'app, o la si avvia.
    function azioneNotifica(n, identificatore) {
        if (!n) return
        const id = n.desktopEntry || n.appName || ""
        let azione = null
        for (let i = 0; i < n.actions.length; i++) if (n.actions[i].identifier === identificatore) azione = n.actions[i]
        if (!linguettaFissa) linguetta = ""
        if (azione) {
            if (!id) { azione.invoke(); return }
            const p = compConcessione.createObject(root, { command: [ctl, "activation-allow", "--app", id], azione: azione })
            p.running = true
            return
        }
        if (identificatore !== "default" || !id) return
        const f = compConcessione.createObject(root, { command: [ctl, "window-focus", "--app", id], idApp: id })
        f.running = true
        if (!n.resident) n.dismiss()
    }
    Component {
        id: compConcessione
        Process {
            id: pc
            property var azione: null
            property string idApp: ""
            onExited: (codice) => {
                // azione: la si invoca comunque; fuoco fallito: l'app non è aperta
                if (pc.azione) { try { pc.azione.invoke() } catch (e) {} }
                else if (codice !== 0 && pc.idApp && root.app(pc.idApp)) root.lanciaId(root.app(pc.idApp).id, "", "")
                pc.destroy()
            }
        }
    }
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
        const f = JSON.stringify(config.notifications || {})
        if (firmaFonti !== "" && f !== firmaFonti) { procFonti.running = false; riavvioFonti.restart() }
        firmaFonti = f
    }

    NotificationServer {
        id: server
        keepOnReload: true
        bodySupported: true
        actionsSupported: true
        imageSupported: false
        onNotification: n => root.arrivoDbus(n)
    }
    Process {
        id: procStorico
        command: [root.ctl, "notif-store"]
        running: true
        stdinEnabled: true
        stderr: StdioCollector { onStreamFinished: if (text.trim()) console.warn("corewm:", text.trim()) }
        onExited: riavvioStorico.start()
    }
    Timer { id: riavvioStorico; interval: 5000; onTriggered: procStorico.running = true }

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

    // il tema si assegna solo se cambia: un oggetto nuovo ridisegna tutto
    property string _temaJson: ""
    property string _configJson: ""
    function ricaricaConfig() { procConfig.avvia() }
    // la configurazione restituita da un comando che l'ha cambiata
    function prendiConfig(d) { if (!d) return; _configJson = JSON.stringify(d); config = d; errore = ""; procTema.avvia() }
    function impostaTema(d) {
        if (!d) return
        const j = JSON.stringify(d)
        if (j === _temaJson) return
        _temaJson = j
        tema = d
    }
    function ricaricaTema() { procTema.avvia(); procTemiTutti.avvia(); procConfig.avvia() }
    Chiamata {
        id: procTema
        command: [root.ctl, "--json", "theme"]
        alRisultato: function (d) { root.impostaTema(d) }
    }
    Chiamata {
        id: procTesti
        command: [root.ctl, "--json", "texts"]
        alRisultato: function (d) { root.testi = d.texts; root.lingua = d.language }
    }
    Chiamata {
        id: procConfig
        command: [root.ctl, "--json", "config"]
        // assegnata solo se cambia: ogni oggetto nuovo ricalcola tutta la shell
        alRisultato: function (d) {
            root.configPronta = true
            if (!d) return
            const j = JSON.stringify(d)
            if (j === root._configJson) return
            root._configJson = j
            root.config = d
        }
    }
    // avvio: quando configurazione, testi e schermo dell'interfaccia ci sono,
    // e le icone hanno avuto il tempo di caricarsi, ION toglie il velo nero
    property bool configPronta: false
    readonly property bool pronta: configPronta && schermoUI !== null
    onProntaChanged: if (pronta && !avvisoPronta.avvisato) avvisoPronta.start()
    Timer {
        id: avvisoPronta
        property bool avvisato: false
        interval: 400
        onTriggered: { avvisato = true; Quickshell.execDetached([root.ctl, "shell-ready"]) }
    }
    Chiamata {
        id: procHosts
        command: [root.ctl, "--json", "hosts"]
        alRisultato: function (d) { root.hosts = d || []; procAmbienti.avvia() }
    }
    // --- inventario condiviso con Monarch (InventarioHost.qml) e ambienti -----
    property var ambientiDef: []
    // dialogo dell'inventario aperto: Esc non chiude le Impostazioni
    property bool modaleInventario: false
    // host da mostrare all'apertura dell'inventario (Vai a…)
    property string hostInventario: ""
    Chiamata {
        id: procAmbienti
        command: [root.ctl, "--json", "envs"]
        alRisultato: function (d) {
            // solo se cambiano: niente ridisegni e niente campi azzerati nelle Impostazioni
            const n = d || []
            if (JSON.stringify(n) !== JSON.stringify(root.ambientiDef)) root.ambientiDef = n
        }
    }
    function caricaAmbienti() { procAmbienti.avvia() }
    // nome di un ambiente senza etichetta: la traduzione di quelli di serie
    function trAmbiente(n) { const k = "ui.legenda_" + n, t = tr(k); return t !== k ? t : n }
    function invCarica() { procHosts.avvia() }
    // subito, senza aspettare il giro di hosts-status --watch (o se è spento)
    function invControlla() {
        if (procStato.running) { procStato.running = false; procStato.running = true }
        else procStatoUnaVolta.avvia()
    }
    Chiamata {
        id: procStatoUnaVolta
        command: [root.ctl, "--json", "hosts-status"]
        alRisultato: function (d) { const m = {}; for (const s of (d || [])) m[s.host] = s; root.statoHost = m }
    }
    // un comando con l'esito: poi(codice); l'errore va nella barra di stato
    function invEsegui(argv, poi) {
        const p = cAzioneInv.createObject(root, { command: [ctl].concat(argv), poi: function (c) { if (poi) poi(c); p.destroy() } })
        p.running = true
    }
    Component {
        id: cAzioneInv
        Process {
            id: az
            property var poi: null
            stderr: StdioCollector { onStreamFinished: if (text.trim()) root.errore = text.trim().replace(/^corewmctl:\s*/, "") }
            onExited: (codice) => { if (codice === 0) root.errore = ""; if (az.poi) az.poi(codice) }
        }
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
        id: procImpNotifiche
        command: [root.ctl, "--json", "notif-settings"]
        alRisultato: function (d) { if (d) root.impNotifiche = d }
    }
    Chiamata {
        id: procTemi
        command: [root.ctl, "--json", "themes"]
        alRisultato: function (d) { root.temi = d || [] }
    }
    Chiamata {
        id: procLingue
        command: [root.ctl, "--json", "langs"]
        alRisultato: function (d) { root.lingue = d.available || []; root.nomiLingue = d.names || {} }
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
            // solo se cambia: un elenco nuovo ricostruirebbe tutte le tessere
            if (JSON.stringify(m) !== JSON.stringify(root.appConsentite)) root.appConsentite = m
        }
    }
    Chiamata {
        id: procTemaSalva
        alRisultato: function (d) { root.impostaTema(d); root.errore = ""; procConfig.avvia(); procTemiTutti.avvia() }
    }
    Chiamata {
        id: procTemaElimina
        alRisultato: function (d) { root.errore = ""; procTema.avvia(); procTemiTutti.avvia() }
    }
    Chiamata {
        id: procConfigSet
        // i colori del tema stanno nella configurazione: si rilegge anche il tema
        alRisultato: function (d) { root._configJson = JSON.stringify(d); root.config = d; root.errore = ""; procTema.avvia() }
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
        alRisultato: function (d) { root.impostaTema(d) }
    }
    Chiamata {
        id: procSchema
        alRisultato: function (d) { if (d && d.theme) root.scegliTema(d.theme) }
    }
    Chiamata {
        id: procLinguaSet
        alRisultato: function (d) { procTesti.avvia() }
    }
    Chiamata {
        id: procHostNome
        alRisultato: function (d) { if (d && d.name) root.apriOpzioni(d) }
    }

    // --- sessione: le finestre si ricordano ogni 5 minuti e prima di uscire;
    // al login ION le riapre se [servizi] sessione = "ripristina" ----------
    Timer { interval: 300000; running: true; repeat: true; onTriggered: Quickshell.execDetached([root.ctl, "session-save"]) }
    // scelta: "--restore" o "--no-restore" (il prossimo login riapre o no
    // le finestre, una volta); "" lascia decidere [servizi] sessione
    function dopoSalvataggio(argv, scelta) {
        procSessione.poi = argv
        procSessione.command = [root.ctl, "session-save"].concat(scelta ? [scelta] : [])
        procSessione.running = true
    }
    Process {
        id: procSessione
        property var poi: []
        command: [root.ctl, "session-save"]
        onExited: if (poi.length) Quickshell.execDetached(poi)
    }

    // --- terminali sganciabili (ptscry): sessioni, linger ------------------
    // { enabled, linger, sessions: [{ name, detached, terminal_pid, cwd… }] };
    // si rilegge quando serve (menu, linguetta), non di continuo
    property var pty: ({ enabled: false, linger: true, sessions: [] })
    readonly property var ptySganciati: (pty.sessions || []).filter(s => s.detached)
    function aggiornaPty() { procPty.avvia() }
    Chiamata {
        id: procPty
        command: [root.ctl, "--json", "pty", "list"]
        alRisultato: function (d) { if (d) root.pty = d }
    }
    Timer { interval: 1500; running: true; onTriggered: procPty.avvia() }
    // dopo sgancia, riaggancia, termina: la sessione cambia stato con calma
    Timer { id: rileggiPty; interval: 900; onTriggered: procPty.avvia() }
    function ptyFai(argv) {
        procPtyFai.command = [root.ctl, "pty"].concat(argv)
        procPtyFai.running = true
    }
    Process {
        id: procPtyFai
        stderr: StdioCollector { id: erroriPty }
        onExited: (codice) => {
            if (codice !== 0 && erroriPty.text.trim() !== "")
                root.aggiungiEsterna({ source: "ptscry", type: "terminal", title: root.tr("ui.pty_errore"), text: erroriPty.text.trim().replace(/^corewmctl:\s*/, ""), urgency: "normal", level: "warning" })
            rileggiPty.restart()
        }
    }

    // --- registrazione dello schermo (corewmctl record, wf-recorder) ---------
    // Le scelte dell'overlay restano per la sessione: audio ("", system, mic),
    // formato (mp4, mkv, gif), fotogrammi al secondo (0: quelli dello schermo).
    property var registrazione: ({ active: false })
    property string regAudio: ""
    property string regFormato: "mp4"
    property int regFps: 0
    property bool regConversione: false       // stop di una GIF: la conversione è lenta
    property int regConto: 0                  // conto alla rovescia prima di partire
    property var _regArgv: []
    // argv dopo «record start»: [cosa] o ["--window", id] o ["--geometry", "x,y WxH"]
    function registra(dove, ritardo) {
        let a = ["record", "start"].concat(dove)
        if (regAudio && regFormato !== "gif") a.push("--audio=" + regAudio)
        a.push("--format", regFormato)
        if (regFps > 0) a.push("--fps", String(regFps))
        _regArgv = a
        regConto = Math.max(0, ritardo || 0)
        // l'overlay si chiude prima di partire (non finisce nel video)
        if (regConto > 0) contoRegistrazione.restart()
        else avviaRegistrazione.restart()
    }
    Timer { id: avviaRegistrazione; interval: 300; onTriggered: procRegistra.avvia(root._regArgv) }
    Timer {
        id: contoRegistrazione
        interval: 1000; repeat: true
        onTriggered: { if (--root.regConto <= 0) { stop(); avviaRegistrazione.restart() } }
    }
    function fermaRegistrazione() {
        // durante il conto alla rovescia si annulla e basta
        if (regConto > 0) { contoRegistrazione.stop(); regConto = 0; return }
        // uno stop già in corso (la GIF si sta convertendo) non si interrompe
        if (procRegistra.running) return
        if (registrazione.format === "gif") regConversione = true
        procRegistra.avvia(["record", "stop"])
    }
    Comando {
        id: procRegistra
        alRisultato: function (s) {
            if (s.active) root.registrazione = s
            else {
                root.registrazione = { active: false }
                if (s.file) {
                    root.mostraOsd({ tipo: "rec", file: s.file, anteprima: s.thumb || "" })
                    root.aggiungiEsterna({ source: "registrazione", type: "video", title: root.tr("ui.registrazione_salvata"), text: s.file, urgency: "low", level: "info" })
                }
            }
        }
        onExited: root.regConversione = false
    }
    Chiamata {
        id: procStatoRegistrazione
        command: [root.ctl, "--json", "record"]
        alRisultato: function (s) {
            root.registrazione = s.active ? s : { active: false }
            // wf-recorder è uscito da solo: si chiude il lavoro (GIF, avviso)
            if (s.ended && !procRegistra.running && !root._regChiusa) {
                root._regChiusa = true
                if (s.format === "gif") root.regConversione = true
                procRegistra.avvia(["record", "stop"])
            }
        }
    }
    property bool _regChiusa: false
    // anche una registrazione avviata da una scorciatoia o da un terminale: si
    // guarda il file di stato, e corewmctl parte solo se c'è una registrazione
    FileView {
        id: fileRegistrazione
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/corewm/recording.json"
        printErrors: false
        onLoaded: if (!procRegistra.running) procStatoRegistrazione.avvia()
        onLoadFailed: { root._regChiusa = false; if (root.registrazione.active && !procRegistra.running) root.registrazione = { active: false } }
    }
    Timer { interval: 4000; running: true; repeat: true; onTriggered: fileRegistrazione.reload() }

    // --- operazioni lunghe delle Impostazioni -----------------------------------
    // Vivono qui e non nelle pagine: una pagina si distrugge cambiando sezione,
    // e con lei il processo (un aggiornamento o un backup interrotti a metà).
    // Pacchetti: l'uscita del gestore, riga per riga.
    property string pkgInCorso: ""
    property string pkgErrore: ""
    property string pkgEsito: ""
    property var pkgRighe: []
    property int pkgContaRighe: 0
    property string _pkgUltimo: ""
    signal pkgFinito()
    function _pkgRiga(r) {
        r = r.replace(/\x1b\[[0-9;?]*[A-Za-z]/g, "")
        r = r.replace(/\r+$/, "")                // righe di dpkg: \r\n
        const i = r.lastIndexOf("\r")
        if (i >= 0) r = r.slice(i + 1)          // barre di avanzamento
        if (r.trim() === "") return
        pkgRighe.push(r)
        if (pkgRighe.length > 400) pkgRighe.splice(0, pkgRighe.length - 400)
        pkgContaRighe++
    }
    function pkgOpera(di, argv) {
        if (procPkg.running) return
        pkgErrore = ""; pkgEsito = ""; _pkgUltimo = ""
        pkgRighe = []; pkgContaRighe++
        pkgInCorso = di
        procPkg.command = [ctl, "pkg"].concat(argv)
        procPkg.running = true
    }
    Process {
        id: procPkg
        stdout: SplitParser { onRead: r => root._pkgRiga(r) }
        stderr: SplitParser { onRead: r => { root._pkgRiga(r); root._pkgUltimo = r } }
        onExited: codice => {
            if (codice === 0) root.pkgEsito = root.pkgInCorso
            else root.pkgErrore = (root._pkgUltimo || root.tr("ui.agg_fallito")).replace(/^corewmctl:\s*/, "")
            root.pkgInCorso = ""
            root.pkgFinito()
        }
    }
    // Backup: uno alla volta, con l'avanzamento.
    property string backupInCorso: ""
    property var backupAvanzamento: null
    signal backupFinito(string nome, var risultato, string errore)
    function backupEsegui(nome) {
        if (procBackup.running) return
        procBackup.risultato = null
        backupInCorso = nome
        backupAvanzamento = { percent: 0 }
        procBackup.command = [ctl, "--json", "backup", "run", nome]
        procBackup.running = true
    }
    function backupAnnulla() { procBackup.signal(15) }
    Process {
        id: procBackup
        property var risultato: null
        stdout: SplitParser {
            onRead: r => {
                let d
                try { d = JSON.parse(r) } catch (e) { return }
                if (d.progress) root.backupAvanzamento = d.progress
                if (d.result) procBackup.risultato = d.result
            }
        }
        stderr: StdioCollector { id: errBackup }
        onExited: codice => {
            const nome = root.backupInCorso, errore = codice === 0 ? "" : errBackup.text.trim().replace(/^corewmctl:\s*/, "")
            root.backupInCorso = ""; root.backupAvanzamento = null
            root.backupFinito(nome, risultato, errore)
        }
    }

    // --- QR: dallo schermo (copiato negli appunti) o dal testo degli appunti --
    // un attimo dopo: l'anello (da cui lo si chiede) deve essersi chiuso
    function leggiQR() { attesaQR.restart() }
    Timer { id: attesaQR; interval: 500; onTriggered: { procQR.command = [root.ctl, "--json", "qr", "read"]; procQR.avvia() } }
    Chiamata {
        id: procQR
        alRisultato: function (l) {
            if (!l || !l.length) {
                root.aggiungiEsterna({ source: "qr", type: "lettura", title: root.tr("ui.qr_nessuno"), text: "", urgency: "low", level: "notice" })
                return
            }
            Quickshell.execDetached(["wl-copy", "--", l.join("\n")])
            root.aggiungiEsterna({ source: "qr", type: "lettura", title: root.tr("ui.qr_letto"), text: l.join("\n"), urgency: "low", level: "info" })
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
            root.aggiungiEsterna({ source: "scenarios", type: "salvato", title: s.name, text: root.tr("ui.scenario_salvato", s.steps ? s.steps.length : 0), urgency: "low", level: "info" })
            procScenari.avvia()
        }
    }

    // host della finestra attiva (per gli snippet dall'anello)
    property string hostFinestra: ""
    function aggiornaHostFinestra() { procHostFinestra.avvia() }
    Chiamata {
        id: procHostFinestra
        command: [root.ctl, "--json", "focus"]
        alRisultato: function (d) { root.hostFinestra = d && d.name ? d.name : "" }
    }

    Chiamata {
        id: procFocus
        command: [root.ctl, "--json", "focus"]
        alRisultato: function (d) { if (d && d.name) root.apriOpzioni(d) }
    }

    Timer {
        interval: 2000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: if (!procRisorse.running) procRisorse.avvia()
    }

    // le app possono essere già lette quando Core nasce (ricarica della shell)
    Component.onCompleted: { ricarica(); monitorCollegati(); leggiAudioImp(); esegui(["audio", "eq", "restore"]); if (appPronte) { salvaIconeApp.restart(); cercaIconeOriginali() } }

    // --- prova della shell (tests/shell.sh, COREWM_TEST_SHELL=1): si aprono
    // una dopo l'altra le parti caricate a richiesta, così i loro errori QML
    // finiscono nel registro ----------------------------------------------
    readonly property var passiProva: [
        () => { linguetta = "notifications" }, () => { linguetta = "clipboard" }, () => { linguetta = "host" }, () => { linguetta = "notes" },
        () => { linguetta = ""; apriAnello() }, () => { cercaNellAnello("2+2") }, () => { cercaNellAnello("!") }, () => { chiudiAnello() },
        () => { apriImpostazioni("general") }
    ].concat(Mappa.sezioni.reduce((r, z) => r.concat((z.schede || [{ id: "" }]).map(t => () => { vaiImpostazioni(z.id + "/" + t.id) })), [])).concat([
        () => { impostazioniAperte = false; apriMulti("all", "") }, () => { multiAperto = false; sessioneAperta = true },
        () => { sessioneAperta = false; console.log("corewm: prova della shell finita") }
    ])
    property int passoProva: 0
    Timer {
        interval: 200; repeat: true
        running: Quickshell.env("COREWM_TEST_SHELL") === "1" && root.passoProva < root.passiProva.length
        onTriggered: { try { root.passiProva[root.passoProva]() } catch (e) { console.warn("corewm: prova:", e) } root.passoProva++ }
    }
}
