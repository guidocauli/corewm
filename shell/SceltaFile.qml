// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il selettore comune di file e cartelle di Core:WM e delle sue app (e,
// attraverso il portale, delle altre app della sessione).
//   apri(cartella, titolo, fatto, filtroNomi)    un file da aprire
//   apriCartella(cartella, titolo, fatto)        una cartella
//   apriSalva(cartella, nome, titolo, fatto)     dove salvare un file
//             (se il file c'è già chiede conferma: vedi SeLibero)
//   multipli: true sceglie più file (Ctrl+clic, Maiusc+clic); fatto riceve
//             allora un array
//   tipi:     [{ nome, modelli: ["*.png", …] }] i tipi di file da mostrare
// A sinistra i luoghi (home, cartelle dell'utente, segnalibri GTK, dischi
// montati, radice); in alto il percorso a briciole con indietro e avanti.
// I file si vedono come lista, icone (con le miniature delle immagini) o
// colonne (nome, dimensione, modifica, tipo) ordinabili; vista e ordine
// restano quelli scelti l'ultima volta, in tutte le app
// (~/.local/state/corewm/scelta-file.json).
// Ricerca (Ctrl+F o il pulsante ⌕): per nome nella cartella aperta o, con
// Sottocartelle, in tutto il sottoalbero; modelli separati da spazi, con i
// glob (* ? [abc] {png,jpg}), ** e «/» per i percorsi (src/**/*.go) e «!»
// per escludere (corewmctl find-files). I risultati arrivano mentre la
// ricerca va avanti, dai più vicini; Esc torna alla cartella.
// Tasti: Invio apre o sceglie, Backspace o Alt+↑ sale, Alt+← Alt+→
// cronologia, Ctrl+H file nascosti, Ctrl+L scrive il percorso, Ctrl+F
// cerca, Ctrl+1/2/3 lista, icone, colonne, Esc chiude.
// incorporato: true per il selettore in una finestra sua (niente velo).
// consentiHost: true aggiunge la scelta dell'host (ospiti: [{ name }]): le
// cartelle dell'host si sfogliano allo stesso modo (corewmctl edit list, via
// sftp); in fatto la proprietà «host» dice da dove viene il percorso ("" =
// questo computer). hostIniziale: da dove si parte alla prossima apertura.
// Nel percorso si può scrivere anche host:/cartella/.
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io

Item {
    id: sf
    anchors.fill: parent
    visible: false
    z: 100
    property string titolo: ""
    // file da evidenziare (es. le chiavi private: senza .pub)
    property var filtro: function (nome) { return true }
    property string selezionato: ""
    property var selezionati: []
    property bool soloCartelle: false
    property bool salva: false
    // salvando, chiede conferma prima di scegliere un file che esiste
    property bool chiediEsistente: true
    SeLibero { id: libero; onChiuso: nomeFile.forceActiveFocus() }
    property bool multipli: false
    property bool incorporato: false
    property var tipi: []
    property int tipo: 0
    property bool nascosti: false
    signal scelto(string percorso)
    signal annullato()
    property var alScelto: null

    readonly property string home: Quickshell.env("HOME") || "/"

    // --- un host al posto di questo computer --------------------------------------
    property bool consentiHost: false
    property var ospiti: []
    property string host: ""
    property string hostIniziale: ""
    property string homeHost: ""
    property bool hostInCorso: false
    property string hostErrore: ""
    property var _vociHost: []
    property int _giroHost: 0
    property var _procHost: null
    ListModel { id: remoti }
    function cambiaHost(h, dove) {
        if (h === host && !dove) return
        chiudiRicerca()
        host = h
        homeHost = ""
        cron.svuota()
        vai(dove || (h ? "~" : home))
    }
    // (dopo il disegno: l'elenco si apre dov'è la casella)
    function scegliHost() { Qt.callLater(() => { if (!sceltaHost.aperta) sceltaHost.alterna() }) }
    function _fermaHost() {
        _giroHost++
        if (_procHost) { _procHost.running = false; _procHost.destroy(); _procHost = null }
        hostInCorso = false
    }
    function _elencaHost(c) {
        _fermaHost()
        _vociHost = []
        remoti.clear()
        hostErrore = ""
        hostInCorso = true
        _procHost = cProcHost.createObject(sf, { giro: _giroHost, command: [Core.ctl, "edit", "list", "--hidden", "--host", host, c] })
        _procHost.running = true
    }
    function _ordinaHost() {
        const k = ordine, v = _vociHost.filter(x => (nascosti || x.fileName[0] !== ".") && (x.fileIsDir || !soloCartelle))
        const tipo_ = x => { const i = x.fileName.lastIndexOf("."); return i > 0 ? x.fileName.slice(i + 1).toLowerCase() : "" }
        const nomi = (a, b) => { const x = a.fileName.toLowerCase(), y = b.fileName.toLowerCase(); return x < y ? -1 : x > y ? 1 : 0 }
        v.sort((a, b) => {
            if (a.fileIsDir !== b.fileIsDir) return a.fileIsDir ? -1 : 1
            // dimensione e data dal più grande e dal più recente, come in locale
            const d = k === "size" ? b.fileSize - a.fileSize : k === "time" ? b.fileModified - a.fileModified
                    : k === "type" ? (tipo_(a) < tipo_(b) ? -1 : tipo_(a) > tipo_(b) ? 1 : 0) : 0
            return (d || nomi(a, b)) * (inverso ? -1 : 1)
        })
        remoti.clear()
        remoti.append(v)
    }
    Component {
        id: cProcHost
        Process {
            id: ph
            property int giro: 0
            stdout: StdioCollector { id: uscitaH }
            stderr: StdioCollector {}
            onExited: {
                if (ph.giro !== sf._giroHost) return
                sf.hostInCorso = false
                let d = null
                try { d = JSON.parse(uscitaH.text) } catch (e) {}
                if (!d || d.error) { sf.hostErrore = d ? d.error : Core.tr("ui.file_host_errore"); return }
                sf.homeHost = d.home
                if (sf.aperta !== d.dir) { sf.aperta = d.dir; percorso.text = d.dir }
                cron.segna(d.dir)
                sf._vociHost = d.entries.map(x => ({ fileName: x.name, filePath: x.path, fileIsDir: x.dir, fileSize: x.size, fileModified: x.mtime }))
                sf._ordinaHost()
            }
        }
    }
    onOrdineChanged: if (host) _ordinaHost()
    onInversoChanged: if (host) _ordinaHost()

    // --- vista e ordine, ricordati fra le aperture e fra le app ----------------
    property string vista: "lista"         // lista, icone, colonne
    property string ordine: "name"         // name, size, time, type
    property bool inverso: false
    property bool sottoalbero: true        // la ricerca scende nelle sottocartelle
    readonly property var vistaV: vista === "icone" ? griglia : elenco
    readonly property string dirStato: (Quickshell.env("XDG_STATE_HOME") || (home + "/.local/state")) + "/corewm"
    FileView {
        id: filePref
        path: sf.dirStato + "/scelta-file.json"
        blockLoading: true
        printErrors: false
        onLoaded: {
            try {
                const d = JSON.parse(text())
                if (["lista", "icone", "colonne"].indexOf(d.view) >= 0) sf.vista = d.view
                if (["name", "size", "time", "type"].indexOf(d.sort) >= 0) sf.ordine = d.sort
                sf.inverso = !!d.reversed
                if (d.subtree !== undefined) sf.sottoalbero = !!d.subtree
            } catch (e) {}
        }
    }
    function cambiaVista(v) {
        if (vista === v) return
        const p = selezionato
        vista = v
        salvaPref()
        // la stessa voce resta corrente nella nuova vista
        Qt.callLater(() => { const i = indiceDi(p); if (i >= 0) vistaV.currentIndex = i; vistaV.forceActiveFocus() })
    }
    function ordina(campo) {
        if (ordine === campo) inverso = !inverso
        else { ordine = campo; inverso = false }
        salvaPref()
    }
    // la cartella di stato può mancare: si scrive dopo il mkdir
    function salvaPref() {
        Quickshell.execDetached(["mkdir", "-p", dirStato])
        scriviPref.restart()
    }
    Timer { id: scriviPref; interval: 300; onTriggered: filePref.setText(JSON.stringify({ view: sf.vista, sort: sf.ordine, reversed: sf.inverso, subtree: sf.sottoalbero })) }

    // --- icone e dettagli dei file ---------------------------------------------
    property var _icone: ({})
    function icona(nome) {
        if (_icone[nome] !== undefined) return _icone[nome]
        const p = Quickshell.iconPath(nome, true) || Quickshell.iconPath("text-x-generic", true) || ""
        _icone[nome] = p
        return p
    }
    function iconaFile(nome, dir) {
        if (dir) return icona("folder")
        const e = String(nome).toLowerCase().replace(/^.*\./, "")
        return icona(/^(png|jpe?g|gif|webp|bmp|svg|tiff?|ico|avif|heic|xcf|kra)$/.test(e) ? "image-x-generic"
            : /^(mp4|mkv|webm|avi|mov|m4v|mpe?g|ogv)$/.test(e) ? "video-x-generic"
            : /^(mp3|flac|ogg|oga|opus|wav|m4a|aac|wma)$/.test(e) ? "audio-x-generic"
            : /^(zip|tar|gz|tgz|bz2|xz|zst|7z|rar|lz4|lzma|deb|rpm|apk|jar)$/.test(e) ? "package-x-generic"
            : e === "pdf" ? "application-pdf"
            : /^(sh|bash|zsh|py|pl|rb|run|appimage|bin|exe)$/.test(e) ? "application-x-executable"
            : /^(html?|xhtml)$/.test(e) ? "text-html"
            : "text-x-generic")
    }
    // miniatura: solo immagini non enormi (decodifica asincrona, in scala)
    function miniatura(nome, peso) {
        return host === "" && /\.(png|jpe?g|gif|webp|bmp|svg)$/i.test(nome) && peso < 15 * 1024 * 1024
    }
    function dimensione(b) {
        b = Number(b) || 0
        if (b < 1024) return b + " B"
        const u = ["KB", "MB", "GB", "TB"]
        let i = -1
        do { b /= 1024; i++ } while (b >= 1024 && i < u.length - 1)
        return (b < 10 ? b.toFixed(1) : Math.round(b)) + " " + u[i]
    }
    function tipoFile(nome, dir) {
        if (dir) return Core.tr("ui.file_tipo_cartella")
        const i = String(nome).lastIndexOf(".")
        return i > 0 ? String(nome).slice(i + 1).toLowerCase() : "—"
    }
    // le voci mostrate: la cartella aperta o i risultati della ricerca
    readonly property var modello: cercando ? trovati : host ? remoti : cartelle
    readonly property bool _lista: cercando || host !== ""     // un ListModel, non FolderListModel
    function quante() { return modello.count }
    function percorsoA(i) { return _lista ? modello.get(i).filePath : cartelle.get(i, "filePath") }
    function nomeA(i) { return _lista ? modello.get(i).fileName : cartelle.get(i, "fileName") }
    function cartellaA(i) { return _lista ? modello.get(i).fileIsDir : cartelle.isFolder(i) }
    function indiceDi(p) {
        for (let i = 0; i < quante(); i++) if (percorsoA(i) === p) return i
        return -1
    }
    // nella ricerca il nome con la sottocartella (relativo alla cartella aperta)
    function nomeVoce(nome, percorso) {
        if (!cercando) return nome
        const base = aperta === "/" ? "/" : aperta + "/"
        return percorso.indexOf(base) === 0 ? percorso.slice(base.length) : percorso
    }

    // --- ricerca: corewmctl find-files, i risultati a gruppi ---------------------
    property bool cercando: false
    property bool ricercaInCorso: false
    property bool ricercaTroncata: false
    property int ricercaTotale: 0
    property var _arrivati: []
    ListModel { id: trovati }
    function apriRicerca() {
        if (host) return
        cercando = true
        Qt.callLater(() => { campoRicerca.forceActiveFocus(); campoRicerca.selectAll() })
        if (campoRicerca.text.trim()) avviaRicerca()
    }
    function chiudiRicerca() {
        if (!cercando) return
        cercando = false
        fermaRicerca()
        trovati.clear()
        selezionato = ""
        selezionati = []
        percorso.text = aperta
        Qt.callLater(() => sf.vistaV.forceActiveFocus())
    }
    function fermaRicerca() {
        attesaRicerca.stop()
        versaRicerca.stop()
        _arrivati = []
        _giro++
        if (_proc) { _proc.running = false; _proc.destroy(); _proc = null }
        ricercaInCorso = false
    }
    // un processo per ricerca: le righe di una ricerca vecchia (già lette
    // mentre la si ferma) non finiscono fra i risultati di quella nuova
    property int _giro: 0
    property var _proc: null
    function avviaRicerca() {
        fermaRicerca()
        trovati.clear()
        selezionato = ""
        selezionati = []
        ricercaTotale = 0
        ricercaTroncata = false
        const q = campoRicerca.text.trim()
        if (!q || !visible) return
        let c = [Core.ctl, "find-files", "--root", aperta, "--limit", "2000"]
        if (sottoalbero) c.push("--recursive")
        if (nascosti) c.push("--hidden")
        if (soloCartelle) c.push("--dirs")
        if (tipi.length > 0 && tipo < tipi.length) for (const m of (tipi[tipo].modelli || [])) c.push("--type", m)
        ricercaInCorso = true
        _proc = cProcRicerca.createObject(sf, { giro: _giro, command: c.concat(["--", q]) })
        _proc.running = true
    }
    function rigaRicerca(giro, riga) {
        if (giro !== _giro) return
        let d
        try { d = JSON.parse(riga) } catch (e) { return }
        if (d.done) {
            if (_arrivati.length) { trovati.append(_arrivati); _arrivati = [] }
            versaRicerca.stop()
            ricercaTotale = d.count
            ricercaTroncata = !!d.truncated
            return
        }
        _arrivati.push({ fileName: d.name, filePath: d.path, fileIsDir: d.dir, fileSize: d.size, fileModified: d.mtime })
        if (!versaRicerca.running) versaRicerca.start()
    }
    Component {
        id: cProcRicerca
        Process {
            id: pr
            property int giro: 0
            stdout: SplitParser { onRead: riga => sf.rigaRicerca(pr.giro, riga) }
            onExited: if (pr.giro === sf._giro) sf.ricercaInCorso = false
        }
    }
    // si cerca poco dopo l'ultimo tasto (niente processo per ogni lettera)
    Timer { id: attesaRicerca; interval: 250; onTriggered: sf.avviaRicerca() }
    // i risultati si aggiungono a gruppi: meno ridisegni dell'elenco
    Timer {
        id: versaRicerca
        interval: 120
        onTriggered: { if (sf._arrivati.length) { trovati.append(sf._arrivati); sf._arrivati = [] } }
    }
    // con la ricerca aperta, nascosti, tipo e sottocartelle la rifanno
    onNascostiChanged: { if (cercando) attesaRicerca.restart(); else if (host) _ordinaHost() }
    onTipoChanged: if (cercando) attesaRicerca.restart()
    onSottoalberoChanged: if (cercando) attesaRicerca.restart()

    function apriCartella(cartella, titolo, fatto) {
        apri(cartella, titolo || Core.tr("ui.file_scegli_cartella"), fatto, null, true)
    }
    function apriSalva(cartella, nome, titolo, fatto) {
        _apri(cartella, titolo || Core.tr("ui.file_salva"), fatto, null, false, true)
        nomeFile.text = nome || ""
        Qt.callLater(() => { nomeFile.forceActiveFocus(); nomeFile.select(0, nomeFile.text.replace(/\.[^.]*$/, "").length || nomeFile.text.length) })
    }
    function apri(cartella, titolo, fatto, filtroNomi, cartelle_) {
        _apri(cartella, titolo, fatto, filtroNomi, cartelle_, false)
    }
    function _apri(cartella, titolo, fatto, filtroNomi, cartelle_, salva_) {
        soloCartelle = !!cartelle_
        salva = !!salva_
        chiudiRicerca()
        campoRicerca.text = ""
        alScelto = fatto || null
        if (filtroNomi) filtro = filtroNomi
        sf.titolo = titolo || ""
        cron.svuota()
        filePref.reload()
        tipo = 0
        nomeFile.text = ""
        host = consentiHost ? hostIniziale : ""
        hostIniziale = ""
        homeHost = ""
        vai(cartella || (host ? "~" : home))
        visible = true
        Qt.callLater(() => sf.vistaV.forceActiveFocus())
    }
    function chiudi() {
        fermaRicerca()
        _fermaHost()
        visible = false
        annullato()
    }
    function espandi(c) {
        c = String(c || "")
        // su un host ~ la risolve l'host
        if (host) return c
        return c === "~" ? home : c.indexOf("~/") === 0 ? home + c.slice(1) : c
    }
    // indirizzo file:// di un percorso (con #, ? e %); per FolderListModel, che
    // lo legge due volte, i caratteri speciali vanno protetti due volte
    function urlDi(p) { return "file://" + encodeURI(p).replace(/#/g, "%23").replace(/\?/g, "%3F") }
    function urlCartella(p) { return /[#?%]/.test(p) ? urlDi(urlDi(p).slice(7)) : urlDi(p) }
    function vai(c) {
        if (!c) return
        c = espandi(c).replace(/(.)\/+$/, "$1")
        chiudiRicerca()
        _mostra(c)
        if (!host) cron.segna(c)
    }
    function _mostra(c) {
        aperta = c
        if (host) _elencaHost(c)
        else { _fermaHost(); cartelle.folder = urlCartella(c) }
        percorso.text = c
        selezionato = ""
        selezionati = []
    }
    function su() {
        const p = aperta.replace(/\/[^\/]+\/?$/, "")
        vai(p === "" ? "/" : p)
    }
    // la cartella aperta (senza file://): impostata da vai() e dalla
    // cronologia. Era un binding su cartelle.folder, che nella finestra a sé
    // del selettore restava vuoto (valutato prima che il modello esistesse,
    // senza più ricalcolarsi): briciole ferme a «/» e ricerca senza cartella
    property string aperta: ""
    function abbrevia(p) { return p.indexOf(home + "/") === 0 ? "~" + p.slice(home.length) : p }

    // il percorso a pezzi: ~ per la home
    readonly property var pezzi: {
        const a = aperta, home = host ? homeHost || "~" : sf.home
        if (a === home) return [{ t: "~", p: home }]
        if (a.indexOf(home + "/") === 0) {
            const r = [{ t: "~", p: home }]
            let q = home
            for (const x of a.slice(home.length + 1).split("/")) { q += "/" + x; r.push({ t: x, p: q }) }
            return r
        }
        const r = [{ t: "/", p: "/" }]
        let q = ""
        for (const x of a.split("/").filter(x => x)) { q += "/" + x; r.push({ t: x, p: q }) }
        return r
    }

    function conferma() {
        if (soloCartelle) {
            const t = percorso.text.trim().replace(/(.)\/+$/, "$1")
            _fine([t ? espandi(t) : aperta])
            return
        }
        if (salva) {
            const n = nomeFile.text.trim()
            if (!n) { nomeFile.forceActiveFocus(); return }
            const p = n.indexOf("/") === 0 || n.indexOf("~") === 0 ? espandi(n) : aperta.replace(/\/$/, "") + "/" + n
            // un file che c'è già: si chiede (le app che lo fanno da sé, con
            // controlli loro, e gli host: chiediEsistente false)
            if (host || !chiediEsistente) _fine([p])
            else libero.chiedi(p, () => _fine([p]), d => { vai(d); nomeFile.text = "" })
            return
        }
        const l = multipli && selezionati.length > 0 ? selezionati : (selezionato ? [selezionato] : [])
        if (l.length === 0) return
        _fine(l)
    }
    function _fine(l) {
        fermaRicerca()
        visible = false
        _fermaHost()
        const r = host ? l : l.map(abbrevia)
        scelto(r[0])
        if (alScelto) alScelto(multipli && !salva && !soloCartelle ? r : r[0])
    }
    // salvando, un risultato della ricerca in una sottocartella: si va nella
    // sua cartella (il file si salva lì, non nella cartella della ricerca)
    function nomeDaSalvare(p, nome) {
        if (cercando) { const d = p.replace(/\/[^\/]*$/, ""); vai(d || "/") }
        nomeFile.text = nome
    }
    function clic(voce, mod) {
        if (voce.fileIsDir) { vai(voce.filePath); return }
        if (salva) { nomeDaSalvare(voce.filePath, voce.fileName); return }
        if (multipli && (mod & Qt.ControlModifier)) {
            const i = selezionati.indexOf(voce.filePath)
            selezionati = i >= 0 ? selezionati.filter(x => x !== voce.filePath) : selezionati.concat([voce.filePath])
        } else if (multipli && (mod & Qt.ShiftModifier) && selezionato) {
            const a = indiceDi(selezionato), b = voce.index
            const s = []
            for (let i = Math.min(a, b); i <= Math.max(a, b); i++) if (!cartellaA(i)) s.push(percorsoA(i))
            selezionati = s
        } else {
            selezionati = [voce.filePath]
        }
        selezionato = voce.filePath
        percorso.text = voce.filePath
    }

    // doppio clic su una voce: una cartella si apre, un file si sceglie
    function doppioClic(voce) {
        if (voce.fileIsDir) return
        selezionato = voce.filePath
        if (!multipli || selezionati.length <= 1) selezionati = [voce.filePath]
        if (salva) nomeDaSalvare(voce.filePath, voce.fileName)
        conferma()
    }
    function invio(i) {
        if (i < 0) { conferma(); return }
        const p = percorsoA(i)
        if (cartellaA(i)) vai(p)
        else if (salva) { nomeDaSalvare(p, nomeA(i)); conferma() }
        else { selezionato = p; if (selezionati.indexOf(p) < 0) selezionati = [p]; conferma() }
    }
    // i tasti della lista, delle colonne e delle icone
    function tasto(e, v) {
        const ctrl = e.modifiers & Qt.ControlModifier, alt = e.modifiers & Qt.AltModifier
        if (e.key === Qt.Key_Backspace || (e.key === Qt.Key_Up && alt)) { su(); e.accepted = true }
        else if (e.key === Qt.Key_Left && alt) { cron.indietro(); e.accepted = true }
        else if (e.key === Qt.Key_Right && alt) { cron.avanti(); e.accepted = true }
        else if (e.key === Qt.Key_H && ctrl) { nascosti = !nascosti; e.accepted = true }
        else if (e.key === Qt.Key_L && ctrl) { chiudiRicerca(); percorso.forceActiveFocus(); percorso.selectAll(); e.accepted = true }
        else if (e.key === Qt.Key_F && ctrl) { apriRicerca(); e.accepted = true }
        else if (ctrl && e.key >= Qt.Key_1 && e.key <= Qt.Key_3) { cambiaVista(["lista", "icone", "colonne"][e.key - Qt.Key_1]); e.accepted = true }
        else if (e.key === Qt.Key_A && ctrl && multipli) {
            const l = []
            for (let i = 0; i < quante(); i++) if (!cartellaA(i)) l.push(percorsoA(i))
            selezionati = l
            e.accepted = true
        } else if (e.text && e.text.length === 1 && e.text > " " && !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier))) {
            // la prima voce che comincia con la lettera
            const t = e.text.toLowerCase()
            const n = quante()
            for (let k = 1; k <= n; k++) {
                const i = (v.currentIndex + k) % n
                if (String(nomeA(i)).toLowerCase().indexOf(t) === 0) { v.currentIndex = i; break }
            }
            e.accepted = true
        }
    }

    Cronologia {
        id: cron
        onVai: l => {
            sf.chiudiRicerca()
            sf._mostra(l)
        }
    }

    // --- luoghi: home, cartelle dell'utente, segnalibri, dischi -------------
    // (corewmctl places, a ogni apertura: i dischi vanno e vengono)
    property var luoghiDati: [{ name: "", path: home, group: "" }, { name: "/", path: "/", group: "system" }]
    Process {
        id: procLuoghi
        command: [Core.ctl, "--json", "places"]
        stdout: StdioCollector {
            onStreamFinished: { try { const l = JSON.parse(text); if (Array.isArray(l) && l.length) sf.luoghiDati = l } catch (e) {} }
        }
    }
    onVisibleChanged: {
        if (visible) { procLuoghi.running = false; procLuoghi.running = true }
        else fermaRicerca()
    }
    readonly property var gruppi: ({ bookmarks: "ui.file_luogo_segnalibri", drives: "ui.file_luogo_dischi", system: "ui.file_luogo_sistema" })
    readonly property var luoghi: host ? [{ t: Core.tr("ui.file_luogo_home"), p: homeHost || "~", g: "" }].concat(
        ["/", "/etc", "/var/log", "/srv", "/opt", "/usr/local"].map(p => ({ t: p === "/" ? Core.tr("ui.file_luogo_radice") : p, p: p, g: Core.tr(gruppi.system) })))
      : luoghiDati.map(x => ({
        t: x.path === home ? Core.tr("ui.file_luogo_home") : x.path === "/" ? Core.tr("ui.file_luogo_radice") : x.name,
        p: x.path,
        g: x.group ? Core.tr(gruppi[x.group] || x.group) : ""
    }))
    // stretto: i luoghi si nascondono (si passa per il percorso)
    readonly property bool largo: riquadro.width >= 620

    // velo: un clic fuori chiude
    Rectangle { visible: !sf.incorporato; anchors.fill: parent; color: Core.alfa(Core.c.background, 0.8) }
    MouseArea { visible: !sf.incorporato; anchors.fill: parent; onClicked: sf.chiudi() }

    FolderListModel {
        id: cartelle
        showHidden: sf.nascosti
        showDirsFirst: true
        showDotAndDotDot: false
        sortField: sf.ordine === "size" ? FolderListModel.Size : sf.ordine === "time" ? FolderListModel.Time
                 : sf.ordine === "type" ? FolderListModel.Type : FolderListModel.Name
        // dimensione e data partono dal più grande e dal più recente
        sortReversed: sf.inverso
        showFiles: !sf.soloCartelle
        sortCaseSensitive: false
        nameFilters: sf.tipi.length > 0 && sf.tipo < sf.tipi.length ? sf.tipi[sf.tipo].modelli : []
    }

    Smussato {
        id: riquadro
        width: sf.incorporato ? sf.width : Math.min(860, sf.width - 40)
        height: sf.incorporato ? sf.height : Math.min(560, sf.height - 40)
        anchors.centerIn: parent
        riempimento: Core.c.background
        linea: sf.incorporato ? "transparent" : Core.c.accent
        MouseArea { anchors.fill: parent }

        Etichetta {
            visible: !sf.incorporato
            x: 1; y: 1; taglio: Core.forme.bevel
            testo: sf.titolo || Core.tr(sf.soloCartelle ? "ui.file_scegli_cartella" : sf.salva ? "ui.file_salva" : "ui.file_scegli")
        }

        // i luoghi
        ListView {
            BarraScorrimento {}
            id: luoghiV
            visible: sf.largo
            x: 12; y: sf.incorporato ? 12 : 40
            width: sf.largo ? 170 : 0
            height: parent.height - y - 12
            clip: true
            model: sf.luoghi
            boundsBehavior: Flickable.StopAtBounds
            delegate: Column {
              id: luogoC
              required property var modelData
              required property int index
              width: luoghiV.width
              // il titolo del gruppo prima della sua prima voce
              Text {
                visible: luogoC.modelData.g !== "" && (luogoC.index === 0 || sf.luoghi[luogoC.index - 1].g !== luogoC.modelData.g)
                height: visible ? 24 : 0
                verticalAlignment: Text.AlignBottom
                text: luogoC.modelData.g
                color: Core.c.dim_text
                font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
              }
              Rectangle {
                id: luogo
                readonly property var modelData: luogoC.modelData
                width: luoghiV.width
                height: Core.alto(26)
                readonly property bool qui: sf.aperta === modelData.p
                color: qui ? Core.alfa(Core.c.accent, 0.2) : (lma.containsMouse ? Core.alfa(Core.c.accent, 0.08) : "transparent")
                Text {
                    x: 8; width: parent.width - 12
                    anchors.verticalCenter: parent.verticalCenter
                    text: luogo.modelData.t
                    elide: Text.ElideMiddle
                    color: luogo.qui ? Core.c.accent : Core.c.text
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                }
                MouseArea { id: lma; anchors.fill: parent; hoverEnabled: true; onClicked: sf.vai(luogo.modelData.p) }
              }
            }
        }

        Column {
            x: sf.largo ? luoghiV.x + luoghiV.width + 12 : 12
            y: luoghiV.y
            width: parent.width - x - 12
            height: parent.height - y - 12
            spacing: 8

            // questo computer o un host
            Tendina {
                id: sceltaHost
                visible: sf.consentiHost
                width: parent.width; height: Core.alto(30)
                voci: [{ id: "", text: Core.tr("ui.file_questo_computer"), icon: "computer" }].concat(sf.ospiti.map(h => ({ id: h.name, text: h.name, icon: "network-server" })),
                    sf.host && !sf.ospiti.some(h => h.name === sf.host) ? [{ id: sf.host, text: sf.host, icon: "network-server" }] : [])
                valore: sf.host
                onScelto: h => sf.cambiaHost(h, "")
            }
            // briciole, su, nascosti
            Item {
                width: parent.width; height: Core.alto(30)
                Briciole {
                    anchors { left: parent.left; right: azioniSu.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    height: Core.alto(30)
                    cronologia: cron
                    voci: sf.pezzi.map(x => x.t)
                    onScelto: i => sf.vai(sf.pezzi[i].p)
                }
                Row {
                    id: azioniSu
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: 6
                    Pulsante { implicitWidth: 36; height: Core.alto(30); dimensione: 13; testo: "↑"; onPremuto: sf.su() }
                    Pulsante {
                        visible: sf.host === ""
                        implicitWidth: 36; height: Core.alto(30); dimensione: 14; testo: "⌕"
                        accento: sf.cercando
                        Accessible.name: Core.tr("ui.file_cerca")
                        onPremuto: sf.cercando ? sf.chiudiRicerca() : sf.apriRicerca()
                    }
                    Pulsante {
                        implicitWidth: 44; height: Core.alto(30); dimensione: 12; testo: ".*"
                        accento: sf.nascosti
                        onPremuto: sf.nascosti = !sf.nascosti
                    }
                }
            }
            // percorso scritto, vista e ordine
            Item {
              width: parent.width; height: Core.alto(32)
              // la ricerca al posto del percorso
              Smussato {
                visible: sf.cercando
                anchors { left: parent.left; right: pulsanteSotto.left; rightMargin: 6 }
                height: Core.alto(32); smusso: 7
                riempimento: Core.c.surface
                linea: campoRicerca.activeFocus ? Core.c.accent : Core.c.inactive_line
                Text {
                    id: lente
                    x: 9; anchors.verticalCenter: parent.verticalCenter
                    text: "⌕"
                    color: Core.c.accent
                    font.family: Core.car(14, "text"); font.pixelSize: Core.px(14, "text"); font.hintingPreference: Core.nitido(14, "text"); font.letterSpacing: Core.passo(14, "text")
                }
                TextInput {
                    id: campoRicerca
                    selectionColor: Core.alfa(Core.c.accent, 0.4)
                    selectedTextColor: Core.c.text
                    anchors { left: lente.right; leftMargin: 8; right: parent.right; rightMargin: 10; top: parent.top; bottom: parent.bottom }
                    verticalAlignment: TextInput.AlignVCenter
                    color: Core.c.text
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                    clip: true
                    selectByMouse: true
                    onTextEdited: attesaRicerca.restart()
                    Text {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        visible: !campoRicerca.text
                        text: Core.tr("ui.file_cerca_segnaposto")
                        elide: Text.ElideRight
                        color: Core.c.dim_text
                        font: campoRicerca.font
                    }
                    // Invio: subito (senza attesa) e poi all'elenco; ↓ all'elenco
                    Keys.onReturnPressed: {
                        if (attesaRicerca.running) { attesaRicerca.stop(); sf.avviaRicerca() }
                        sf.vistaV.currentIndex = 0
                        sf.vistaV.forceActiveFocus()
                    }
                    Keys.onDownPressed: { sf.vistaV.currentIndex = 0; sf.vistaV.forceActiveFocus() }
                    Keys.onEscapePressed: sf.chiudiRicerca()
                    Keys.onPressed: e => {
                        if (e.key === Qt.Key_F && (e.modifiers & Qt.ControlModifier)) { selectAll(); e.accepted = true }
                    }
                }
              }
              Pulsante {
                id: pulsanteSotto
                visible: sf.cercando
                anchors { right: controlliVista.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                height: Core.alto(30); dimensione: 11
                testo: Core.tr("ui.file_sottocartelle")
                accento: sf.sottoalbero
                contorno: !sf.sottoalbero
                onPremuto: { sf.sottoalbero = !sf.sottoalbero; sf.salvaPref() }
              }
              Smussato {
                visible: !sf.cercando
                anchors { left: parent.left; right: controlliVista.left; rightMargin: 8 }
                height: Core.alto(32); smusso: 7
                riempimento: Core.c.surface
                linea: percorso.activeFocus ? Core.c.accent : Core.c.inactive_line
                TextInput {
                    id: percorso
                    selectionColor: Core.alfa(Core.c.accent, 0.4)
                    selectedTextColor: Core.c.text
                    anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                    verticalAlignment: TextInput.AlignVCenter
                    color: Core.c.text
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                    clip: true
                    selectByMouse: true
                    // una cartella: ci si va; un file: lo si sceglie (scegliendo
                    // una cartella, Invio la sceglie)
                    Keys.onReturnPressed: {
                        // host:/percorso: un altro host
                        const h = sf.consentiHost ? /^([^\s:\/~-][^\s:\/]*):([\/~].*)$/.exec(text.trim()) : null
                        if (h) {
                            const file = !/\/$/.test(h[2]) && !sf.soloCartelle
                            const i = h[2].lastIndexOf("/")
                            sf.cambiaHost(h[1], file ? h[2].slice(0, i) || "/" : h[2])
                            if (file && sf.salva) nomeFile.text = h[2].slice(i + 1)
                            else if (file) { sf.selezionato = h[2]; sf.selezionati = [h[2]]; sf.conferma() }
                            return
                        }
                        const t = sf.espandi(text.trim())
                        if (sf.soloCartelle) sf.conferma()
                        else if (/\/$/.test(t)) sf.vai(t)
                        else if (sf.salva) { const i = t.lastIndexOf("/"); if (i > 0) { sf.vai(t.slice(0, i)); nomeFile.text = t.slice(i + 1) } else nomeFile.text = t; sf.conferma() }
                        else { sf.selezionato = t; sf.selezionati = [t]; sf.conferma() }
                    }
                    Keys.onEscapePressed: sf.vistaV.forceActiveFocus()
                }
            }
              Row {
                id: controlliVista
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 4
                Repeater {
                    model: [["lista", "ui.file_vista_lista"], ["icone", "ui.file_vista_icone"], ["colonne", "ui.file_vista_colonne"]]
                    Pulsante {
                        id: pv
                        required property var modelData
                        implicitWidth: 34; height: Core.alto(30); dimensione: 13
                        testo: ""
                        accento: sf.vista === modelData[0]
                        contorno: sf.vista !== modelData[0]
                        onPremuto: sf.cambiaVista(modelData[0])
                        Accessible.name: Core.tr(modelData[1])
                        // il disegno della vista: righe, quadretti, righe a colonne
                        Item {
                            anchors.centerIn: parent
                            width: 14; height: 12
                            readonly property color tinta: pv.accento ? Core.c.background : Core.c.accent
                            Repeater {
                                model: pv.modelData[0] === "icone" ? 4 : pv.modelData[0] === "colonne" ? 6 : 3
                                Rectangle {
                                    required property int index
                                    readonly property string v: pv.modelData[0]
                                    color: parent.tinta
                                    x: v === "icone" ? (index % 2) * 8 : v === "colonne" ? (index % 2) * 9 : 0
                                    y: v === "icone" ? Math.floor(index / 2) * 7 : v === "colonne" ? Math.floor(index / 2) * 5 : index * 5
                                    width: v === "icone" ? 6 : v === "colonne" ? (index % 2 ? 5 : 7) : 14
                                    height: v === "icone" ? 5 : 2
                                }
                            }
                        }
                    }
                }
                // ordine (nelle colonne anche dalle intestazioni)
                // nella ricerca i risultati vanno dai più vicini: niente ordine
                Tendina {
                    visible: sf.largo && !sf.cercando
                    width: 140; height: Core.alto(30)
                    voci: [["name", "ui.file_col_nome"], ["size", "ui.file_col_dimensione"], ["time", "ui.file_col_modifica"], ["type", "ui.file_col_tipo"]]
                        .map(x => ({ id: x[0], text: Core.tr(x[1]) }))
                    valore: sf.ordine
                    onScelto: v => { if (v !== sf.ordine) sf.ordina(v) }
                }
                Pulsante {
                    visible: !sf.cercando
                    implicitWidth: 30; height: 30; dimensione: 12; contorno: true
                    testo: sf.inverso ? "↑" : "↓"
                    onPremuto: { sf.inverso = !sf.inverso; sf.salvaPref() }
                }
              }
            }
            Smussato {
                id: riquadroFile
                width: parent.width
                height: parent.height - Core.alto(30) - Core.alto(32) - 34 - (sf.consentiHost ? sceltaHost.height + 8 : 0) - (sf.salva || sf.tipi.length > 1 ? Core.alto(34) + 8 : 0) - 24
                smusso: 6
                riempimento: Core.c.surface
                linea: Core.c.inactive_line

                // intestazioni delle colonne: un clic ordina, un secondo inverte
                readonly property real largNome: Math.max(140, width - 12 - largDim - largData - largTipo)
                readonly property real largDim: 110
                readonly property real largData: sf.largo ? 140 : 0
                readonly property real largTipo: width > 520 ? 80 : 0
                Row {
                    id: intest
                    visible: sf.vista === "colonne"
                    enabled: !sf.cercando
                    x: 6; y: 6
                    height: visible ? 24 : 0
                    Repeater {
                        model: [["name", "ui.file_col_nome", riquadroFile.largNome], ["size", "ui.file_col_dimensione", riquadroFile.largDim],
                                ["time", "ui.file_col_modifica", riquadroFile.largData], ["type", "ui.file_col_tipo", riquadroFile.largTipo]]
                        Item {
                            required property var modelData
                            visible: modelData[2] > 0
                            width: modelData[2]; height: Core.alto(24)
                            readonly property bool attiva: sf.ordine === modelData[0]
                            Text {
                                x: 8; anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 12; elide: Text.ElideRight
                                horizontalAlignment: parent.modelData[0] === "size" ? Text.AlignRight : Text.AlignLeft
                                text: Core.tr(parent.modelData[1]).toUpperCase() + (parent.attiva ? (sf.inverso ? "  ↑" : "  ↓") : "")
                                color: parent.attiva ? Core.c.accent : Core.c.dim_text
                                font.family: Core.car(10, "titles"); font.pixelSize: Core.px(10, "titles"); font.hintingPreference: Core.nitido(10, "titles"); font.letterSpacing: Core.passo(10, "titles", "", 1)
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: sf.ordina(parent.modelData[0]) }
                        }
                    }
                }

                // --- lista e colonne ----------------------------------------------
                ListView {
                    BarraScorrimento {}
                    id: elenco
                    visible: sf.vista !== "icone"
                    anchors { fill: parent; margins: 6; topMargin: 6 + intest.height }
                    clip: true
                    model: visible ? sf.modello : null
                    keyNavigationEnabled: true
                    boundsBehavior: Flickable.StopAtBounds
                    delegate: Rectangle {
                        id: voce
                        required property string fileName
                        required property string filePath
                        required property bool fileIsDir
                        required property var fileSize
                        required property var fileModified
                        required property int index
                        readonly property bool buono: !fileIsDir && sf.filtro(fileName)
                        readonly property bool scelta: sf.selezionati.indexOf(filePath) >= 0 || sf.selezionato === filePath
                        readonly property bool colonne: sf.vista === "colonne"
                        width: elenco.width
                        height: Core.alto(26)
                        color: scelta ? Core.alfa(Core.c.accent, 0.25)
                             : (elenco.currentIndex === index && elenco.activeFocus ? Core.alfa(Core.c.accent, 0.12)
                             : (area.containsMouse ? Core.alfa(Core.c.accent, 0.08) : "transparent"))
                        Icona {
                            id: iconaV
                            x: 6; anchors.verticalCenter: parent.verticalCenter
                            lato: 16
                            source: sf.iconaFile(voce.fileName, voce.fileIsDir)
                        }
                        Text {
                            x: 28; anchors.verticalCenter: parent.verticalCenter
                            width: (voce.colonne ? riquadroFile.largNome : parent.width) - 34; elide: Text.ElideMiddle
                            text: sf.nomeVoce(voce.fileName, voce.filePath) + (voce.fileIsDir ? "/" : "")
                            color: voce.fileIsDir ? Core.c.accent : (voce.buono ? Core.c.text : Core.c.dim_text)
                            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                        }
                        // colonne: dimensione, modifica, tipo
                        Row {
                            visible: voce.colonne
                            x: riquadroFile.largNome
                            height: parent.height
                            Text {
                                width: riquadroFile.largDim - 8; anchors.verticalCenter: parent.verticalCenter
                                horizontalAlignment: Text.AlignRight
                                text: voce.fileIsDir ? "—" : sf.dimensione(voce.fileSize)
                                color: Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                            }
                            Item { width: 8; height: 1 }
                            Text {
                                visible: riquadroFile.largData > 0
                                width: riquadroFile.largData; anchors.verticalCenter: parent.verticalCenter
                                leftPadding: 8; elide: Text.ElideRight
                                text: Qt.formatDateTime(new Date(voce.fileModified), "yyyy-MM-dd hh:mm")
                                color: Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                            }
                            Text {
                                visible: riquadroFile.largTipo > 0
                                width: riquadroFile.largTipo; anchors.verticalCenter: parent.verticalCenter
                                leftPadding: 8; elide: Text.ElideRight
                                text: sf.tipoFile(voce.fileName, voce.fileIsDir)
                                color: Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                            }
                        }
                        MouseArea {
                            id: area
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: m => { elenco.currentIndex = voce.index; sf.clic(voce, m.modifiers) }
                            onDoubleClicked: sf.doppioClic(voce)
                        }
                    }
                    Keys.onReturnPressed: sf.invio(currentIndex)
                    Keys.onEnterPressed: sf.invio(currentIndex)
                    Keys.onEscapePressed: sf.cercando ? sf.chiudiRicerca() : sf.chiudi()
                    Keys.onPressed: e => sf.tasto(e, elenco)
                }

                // --- icone (miniature per le immagini) ------------------------------
                GridView {
                    BarraScorrimento {}
                    id: griglia
                    visible: sf.vista === "icone"
                    anchors { fill: parent; margins: 6 }
                    clip: true
                    model: visible ? sf.modello : null
                    keyNavigationEnabled: true
                    boundsBehavior: Flickable.StopAtBounds
                    // celle larghe almeno 100 px che riempiono la riga
                    cellWidth: Math.floor(width / Math.max(1, Math.floor(width / 100)))
                    cellHeight: 96
                    delegate: Item {
                        id: cella
                        required property string fileName
                        required property string filePath
                        required property bool fileIsDir
                        required property var fileSize
                        required property int index
                        readonly property bool buono: !fileIsDir && sf.filtro(fileName)
                        readonly property bool scelta: sf.selezionati.indexOf(filePath) >= 0 || sf.selezionato === filePath
                        readonly property bool mini: !fileIsDir && sf.miniatura(fileName, fileSize)
                        width: griglia.cellWidth; height: griglia.cellHeight
                        Rectangle {
                            anchors { fill: parent; margins: 2 }
                            color: cella.scelta ? Core.alfa(Core.c.accent, 0.25)
                                 : (griglia.currentIndex === cella.index && griglia.activeFocus ? Core.alfa(Core.c.accent, 0.12)
                                 : (areaC.containsMouse ? Core.alfa(Core.c.accent, 0.08) : "transparent"))
                        }
                        Image {
                            id: mini
                            visible: cella.mini && status === Image.Ready
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 6; width: 52; height: 48
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            cache: true
                            sourceSize: Qt.size(104, 96)
                            source: cella.mini ? sf.urlDi(cella.filePath) : ""
                        }
                        Icona {
                            visible: !mini.visible
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 8; lato: 44
                            source: sf.iconaFile(cella.fileName, cella.fileIsDir)
                        }
                        Text {
                            x: 4; y: 58
                            width: parent.width - 8; height: Core.alto(32)
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WrapAnywhere; maximumLineCount: 2; elide: Text.ElideRight
                            text: sf.nomeVoce(cella.fileName, cella.filePath)
                            color: cella.fileIsDir ? Core.c.accent : (cella.buono ? Core.c.text : Core.c.dim_text)
                            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                        }
                        MouseArea {
                            id: areaC
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: m => { griglia.currentIndex = cella.index; sf.clic(cella, m.modifiers) }
                            onDoubleClicked: sf.doppioClic(cella)
                        }
                    }
                    Keys.onReturnPressed: sf.invio(currentIndex)
                    Keys.onEnterPressed: sf.invio(currentIndex)
                    Keys.onEscapePressed: sf.cercando ? sf.chiudiRicerca() : sf.chiudi()
                    Keys.onPressed: e => sf.tasto(e, griglia)
                }
                Text {
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, parent.width - 24)
                    wrapMode: Text.Wrap
                    horizontalAlignment: Text.AlignHCenter
                    visible: sf.host ? remoti.count === 0
                           : sf.cercando ? (trovati.count === 0 && !!campoRicerca.text.trim())
                                         : (cartelle.count === 0 && cartelle.status === FolderListModel.Ready)
                    text: sf.host && sf.hostErrore ? sf.hostErrore : sf.host && sf.hostInCorso ? Core.tr("ui.file_host_attesa", sf.host)
                        : Core.tr(!sf.cercando ? "ui.file_cartella_vuota" : sf.ricercaInCorso ? "ui.file_cerco" : "ui.file_nessun_risultato")
                    color: sf.host && sf.hostErrore ? Core.c.critical : Core.c.dim_text
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                }
            }
            // nome del file (salva) e tipo di file
            Row {
                visible: sf.salva || sf.tipi.length > 1
                width: parent.width; height: Core.alto(34)
                spacing: 8
                Smussato {
                    visible: sf.salva
                    width: parent.width - (tipoSel.visible ? tipoSel.width + 8 : 0); height: Core.alto(34); smusso: 7
                    riempimento: Core.c.surface
                    linea: nomeFile.activeFocus ? Core.c.accent : Core.c.inactive_line
                    Text {
                        id: etNome
                        x: 10; anchors.verticalCenter: parent.verticalCenter
                        text: Core.tr("ui.file_nome") + ":"
                        color: Core.c.dim_text
                        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                    }
                    TextInput {
                        id: nomeFile
                        selectionColor: Core.alfa(Core.c.accent, 0.4)
                        selectedTextColor: Core.c.text
                        anchors { left: etNome.right; leftMargin: 8; right: parent.right; rightMargin: 10; top: parent.top; bottom: parent.bottom }
                        verticalAlignment: TextInput.AlignVCenter
                        color: Core.c.text
                        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                        clip: true
                        selectByMouse: true
                        Keys.onReturnPressed: sf.conferma()
                        Keys.onEscapePressed: sf.chiudi()
                    }
                }
                Tendina {
                    id: tipoSel
                    visible: sf.tipi.length > 1
                    width: sf.salva ? 220 : parent.width
                    height: Core.alto(34)
                    voci: sf.tipi.map((t, i) => ({ id: String(i), text: t.nome }))
                    valore: String(sf.tipo)
                    onScelto: s => sf.tipo = Number(s)
                }
            }
            Row {
                spacing: 8
                Pulsante {
                    dimensione: riquadro.width < 420 ? 11 : 15
                    accento: sf.soloCartelle || sf.salva || sf.selezionato !== "" || sf.selezionati.length > 0
                    testo: Core.tr(sf.soloCartelle ? "ui.file_usa_cartella" : sf.salva ? "ui.salva" : "ui.file_scegli_questo")
                    onPremuto: sf.conferma()
                }
                Pulsante { dimensione: riquadro.width < 420 ? 11 : 15; testo: Core.tr("ui.annulla"); onPremuto: sf.chiudi() }
                // la ricerca: in corso, quanti risultati, troppi
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: sf.cercando && trovati.count > 0
                    // nelle finestre strette si accorcia, non esce
                    width: Math.max(0, Math.min(implicitWidth, parent.parent.width - x))
                    elide: Text.ElideRight
                    text: sf.ricercaInCorso ? Core.tr("ui.file_cerco") + "  " + Core.tr("ui.file_trovati_n", trovati.count)
                        : Core.tr(sf.ricercaTroncata ? "ui.file_trovati_troppi" : "ui.file_trovati_n", trovati.count)
                    color: sf.ricercaTroncata ? Core.c.maintenance : Core.c.dim_text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: sf.multipli && sf.selezionati.length > 1
                    text: Core.tr("ui.file_scelti_n", sf.selezionati.length)
                    color: Core.c.dim_text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
            }
        }
    }
}
