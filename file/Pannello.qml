// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Un pannello: un luogo (questa macchina o un host via SFTP) e una cartella,
// con cronologia, elenco a colonne o a icone, selezione multipla (clic,
// Ctrl, Shift, rettangolo, tastiera), trascinamento, menu contestuale e
// operazioni sui file. I pannelli sono indipendenti: ognuno ha il suo luogo.
import QtQuick
import Quickshell
import Quickshell.Io

FocusScope {
    id: pan
    // la finestra: menu, dialoghi, proprietà, altro pannello
    property var finestra: null
    property bool attivo: false
    signal attivato()

    property string luogo: ""          // "" = questa macchina, o il nome dell'host
    property string percorso: ""
    property var voci: []
    property bool scrivibile: true
    property bool caricamento: false
    property string erroreCartella: ""
    property var indietro: []
    property var avanti: []
    property bool nascosti: Core.opzSi("hidden")
    // ricerca: i risultati al posto della cartella
    property bool inRicerca: false
    property string testoRicerca: ""
    property int idRicerca: -1
    property int lavoroRicerca: -1
    property var risultati: []
    // selezione: percorso → true; cursore: indice nell'elenco ordinato
    property var selezione: ({})
    property int cursore: -1
    property int ancora: -1
    property string filtro: ""          // scrivendo si salta al nome
    // pannello stretto: testata ridotta e meno colonne
    readonly property bool stretto: width < 460
    readonly property bool icone: Core.opz("view") === "icons"
    readonly property bool compatta: Core.opz("view") === "compact"
    // vista a colonne (come Yazi o il Finder): le cartelle antenate a sinistra,
    // la cartella al centro, il contenuto della voce scelta a destra
    readonly property bool aColonne: Core.opz("view") === "columns" && !inRicerca
    readonly property int latoIcona: icone ? Number(Core.opz("icons")) : (compatta || aColonne ? 16 : Math.min(32, Math.max(16, Number(Core.opz("icons")) / 2)))
    property string ordine: Core.opz("order")
    property bool decrescente: Core.opzSi("descending")

    // --- elenco ordinato -------------------------------------------------------
    readonly property var elenco: ordina(inRicerca ? risultati : voci)
    // Il modello delle viste: una riga per percorso, aggiornata per differenza
    // (prefisso e suffisso comuni restano). Le righe che restano non si
    // ricreano: niente lampeggio né miniature ricaricate quando l'elenco
    // cambia di poco (aggiornamento periodico, file nuovi, rinomine). I dati
    // della riga vengono dal suo percorso (perPercorso).
    ListModel { id: modelloElenco }
    readonly property var perPercorso: { const m = {}; for (const v of elenco) m[v.path] = v; return m }
    onElencoChanged: sincronizzaModello()
    function sincronizzaModello() {
        const nuovi = elenco.map(v => v.path)
        const m = modelloElenco
        let i = 0
        while (i < m.count && i < nuovi.length && m.get(i).chiave === nuovi[i]) i++
        let a = m.count - 1, b = nuovi.length - 1
        while (a >= i && b >= i && m.get(a).chiave === nuovi[b]) { a--; b-- }
        if (a >= i) m.remove(i, a - i + 1)
        for (let k = i; k <= b; k++) m.insert(k, { chiave: nuovi[k] })
    }
    function ordina(l0) {
        const l = (l0 || []).slice()
        const prima = Core.opzSi("folders_first")
        const k = ordine, giu = decrescente ? -1 : 1
        const est = n => { const i = n.lastIndexOf("."); return i > 0 ? n.slice(i + 1).toLowerCase() : "" }
        l.sort((a, b) => {
            if (prima && a.dir !== b.dir) return a.dir ? -1 : 1
            let r = 0
            if (k === "size") r = a.size - b.size
            else if (k === "date") r = a.changed - b.changed
            // creazione: se il file system non la registra vale la modifica
            else if (k === "created") r = (a.created || a.changed) - (b.created || b.changed)
            else if (k === "type") r = (a.dir ? "" : est(a.name)).localeCompare(b.dir ? "" : est(b.name))
            if (r === 0) r = Core.naturale(a.name, b.name)
            return r * giu
        })
        return l
    }
    readonly property int nSelezionati: Object.keys(selezione).length
    function selezionate() { return elenco.filter(v => selezione[v.path]) }
    // solo la selezione esplicita (le frecce selezionano muovendo il cursore)
    function percorsiSelezionati() { return selezionate().map(v => v.path) }
    // il volume di rete (GVfs) in cui si trova la cartella: si mostra il suo
    // nome al posto del percorso interno di GVfs
    readonly property var volumeRete: {
        if (luogo !== "" || (percorso.indexOf("/gvfs/") < 0 && percorso.indexOf("/corewm/mounts/") < 0)) return null
        for (const m of finestra ? finestra.luoghi.mounts || [] : [])
            if (m.at && (percorso === m.at || percorso.indexOf(m.at + "/") === 0)) return m
        return null
    }
    // via Bluetooth i file interi non si leggono per mostrarli
    readonly property bool lento: volumeRete !== null && volumeRete.type === "phone"
    readonly property string nomeCartella: nelCestino ? Core.tr("ui.fm_cestino") : volumeRete && percorso === volumeRete.at ? volumeRete.name : (percorso.replace(/^.*\//, "") || "/")
    readonly property string nomeLuogo: luogo === "" ? Core.tr("ui.fm_questo_pc") : luogo
    readonly property bool nelCestino: luogo === "" && finestra && percorso === finestra.cartellaCestino

    // --- navigazione -----------------------------------------------------------
    function vai(nuovoLuogo, p, senzaStoria) {
        if (!senzaStoria && (percorso !== "" || luogo !== "")) {
            indietro = indietro.concat([{ place: luogo, path: percorso }]).slice(-100)
            avanti = []
        }
        esciRicerca()
        // le miniature di un telefono ancora in coda non servono più
        if (lento && p !== percorso) Core.richiesta("thumbs_stop", { path: percorso }, null, () => {})
        luogo = nuovoLuogo
        caricamento = true
        erroreCartella = ""
        const vecchio = percorso
        percorso = p
        const n = ++giroVai
        const k = ++giroElenco
        Core.richiesta("list", { place: nuovoLuogo, path: p, hidden: nascosti }, d => {
            if (n !== pan.giroVai) return     // nel frattempo si è andati altrove
            pan.elencoApplicato = k
            pan.percorso = d.path
            pan.voci = d.entries
            pan.scrivibile = d.writable
            pan.caricamento = false
            pan.selezione = {}
            // tornando su: il cursore sulla cartella da cui si viene
            const da = pan.elenco.findIndex(v => v.path === vecchio)
            pan.cursore = da >= 0 ? da : (pan.elenco.length > 0 ? 0 : -1)
            pan.ancora = pan.cursore
            // tornando su, la cartella da cui si viene è già scelta
            if (da >= 0) { const sel = {}; sel[vecchio] = true; pan.selezione = sel }
            pan.mostraCursore()
            pan.scegliCreato()
        }, e => { if (n !== pan.giroVai) return; pan.caricamento = false; pan.erroreCartella = e; pan.voci = [] })
    }
    property int giroVai: 0
    // all'avvio: una cartella, o un file (si apre la sua cartella e lo si sceglie)
    function vaiA(l, p) {
        Core.richiesta("stat", { place: l, paths: [p] }, d => {
            if (d.length && !d[0].dir) { pan.daSelezionare = d[0].path; pan.vai(l, d[0].path.replace(/\/[^\/]*$/, "") || "/", true) }
            else pan.vai(l, p, true)
        }, () => pan.vai(l, p, true))
    }
    function ricarica() {
        const n = giroVai, k = ++giroElenco
        Core.richiesta("list", { place: luogo, path: percorso, hidden: nascosti }, d => {
            if (n !== pan.giroVai || d.place !== pan.luogo || d.path !== pan.percorso || k < pan.elencoApplicato) return
            pan.elencoApplicato = k
            pan.applicaElenco(d)
        }, e => { if (n === pan.giroVai && k >= pan.elencoApplicato) pan.erroreCartella = e })
    }
    // le letture della stessa cartella possono rispondere in un ordine
    // diverso da quello delle richieste (il motore le serve in parallelo):
    // vale la più recente, una risposta più vecchia non la sovrascrive
    property int giroElenco: 0
    property int elencoApplicato: 0
    // un elenco nuovo della cartella attuale: restano scorrimento, scelta e cursore
    function applicaElenco(d) {
        const sel = selezione, cur = cursore >= 0 && cursore < elenco.length ? elenco[cursore].path : ""
        // il nuovo elenco riparte dall'alto: si torna dove si era
        const vista = icone ? griglia : lista, y = posizione(vista)
        voci = d.entries
        Qt.callLater(() => portaA(vista, y))
        scrivibile = d.writable
        erroreCartella = ""
        const nuova = {}
        for (const v of d.entries) if (sel[v.path]) nuova[v.path] = true
        selezione = nuova
        const i = elenco.findIndex(v => v.path === cur)
        cursore = i >= 0 ? i : Math.min(cursore, elenco.length - 1)
        scegliCreato()
    }
    onNascostiChanged: if (percorso !== "") { ricarica(); Qt.callLater(aggiornaColonne, true) }

    // Aggiornamento periodico: la cartella si rilegge da sola (anche le
    // modifiche fatte da altri programmi) e la vista cambia solo se l'elenco
    // è diverso. Ogni 3 s in locale, 10 s nei luoghi remoti; con cartelle
    // grandi o lente da leggere l'intervallo si allunga (5 ms per voce, 20
    // volte la durata della lettura).
    property string firmaVoci: ""
    onVociChanged: firmaVoci = JSON.stringify(voci)
    property int durataLettura: 0
    readonly property int intervalloAgg: Math.max(luogo === "" ? 3000 : 10000, durataLettura * 20, voci.length * 5)
    Timer {
        interval: pan.intervalloAgg
        repeat: true
        running: pan.percorso !== "" && !pan.inRicerca
        onTriggered: pan.ricontrolla()
    }
    property bool ricontrollando: false
    function ricontrolla() {
        // non durante un caricamento, un trascinamento o un rettangolo di selezione
        if (ricontrollando || caricamento || inTrascinamento || inRicerca || percorso === "") return
        ricontrollando = true
        const n = giroVai, t0 = Date.now(), k = ++giroElenco
        Core.richiesta("list", { place: luogo, path: percorso, hidden: nascosti }, d => {
            pan.ricontrollando = false
            pan.durataLettura = Date.now() - t0
            if (n !== pan.giroVai || d.place !== pan.luogo || d.path !== pan.percorso || pan.inRicerca || k < pan.elencoApplicato) return
            pan.elencoApplicato = k
            // un errore di prima (motore riavviato, cartella sparita e tornata) se ne va
            if (JSON.stringify(d.entries) === pan.firmaVoci && d.writable === pan.scrivibile) { pan.erroreCartella = ""; return }
            pan.applicaElenco(d)
        }, () => pan.ricontrollando = false)
        // le colonne degli antenati: ciascuna si riscrive solo se è cambiata
        if (aColonne) for (const a of antenati) caricaColonna(a, true)
    }
    function su() {
        if (inRicerca) { esciRicerca(); return }
        if (percorso === "/" || percorso === "") return
        vai(luogo, percorso.replace(/\/[^\/]+\/?$/, "") || "/")
    }
    function torna() {
        if (indietro.length === 0) return
        const t = indietro[indietro.length - 1]
        avanti = avanti.concat([{ place: luogo, path: percorso }])
        indietro = indietro.slice(0, -1)
        vai(t.place, t.path, true)
    }
    function prosegui() {
        if (avanti.length === 0) return
        const t = avanti[avanti.length - 1]
        indietro = indietro.concat([{ place: luogo, path: percorso }])
        avanti = avanti.slice(0, -1)
        vai(t.place, t.path, true)
    }
    Connections {
        target: Core
        // il motore è ripartito (era caduto): la cartella si rilegge
        function onMotoreRiavviato() { if (pan.percorso !== "" && !pan.inRicerca) pan.vai(pan.luogo, pan.percorso, true) }
        function onCambiato(l, p) {
            if (l === pan.luogo && p === pan.percorso && !pan.inRicerca) pan.ricarica()
            if (l === pan.luogo && pan.aColonne && pan.cacheColonne[l + "\n" + p]) pan.caricaColonna(p, true)
        }
        function onTrovato(id, v) { if (id === pan.idRicerca) { pan.arrivati.push(v); versa.start() } }
        // la ricerca è finita (o annullata): non si mostra più "Cerco…"
        function onLavoriChanged() {
            if (pan.lavoroRicerca < 0) return
            const l = Core.lavori.find(x => x.id === pan.lavoroRicerca)
            if (l && l.state !== "running") pan.lavoroRicerca = -1
        }
    }

    // --- vista a colonne ----------------------------------------------------------
    // contenuto delle cartelle mostrate nelle colonne: "luogo\npercorso" → { voci, errore, caricamento }
    property var cacheColonne: ({})
    property string luogoColonne: ""
    // le cartelle antenate (dalla radice alla madre della cartella attuale)
    readonly property var antenati: {
        if (!aColonne || percorso === "" || percorso === "/" || nelCestino) return []
        const p = percorso.split("/").filter(x => x !== "")
        const l = ["/"]
        let acc = ""
        for (let i = 0; i < p.length - 1; i++) { acc += "/" + p[i]; l.push(acc) }
        return l
    }
    // la voce sotto il cursore: a destra il suo contenuto o la sua anteprima
    readonly property var voceScelta: aColonne && cursore >= 0 && cursore < elenco.length ? elenco[cursore] : null
    readonly property string cartellaScelta: voceScelta && voceScelta.dir ? voceScelta.path : ""
    // colonne di almeno 240 px che riempiono il pannello senza tagli
    readonly property int largColonna: Math.floor(area.width / Math.max(2, Math.floor(area.width / 240)))
    // in fondo: la colonna attuale intera e a destra almeno una colonna (se c'è posto)
    readonly property real maxScorriX: Math.max(0, Math.min(antenati.length * largColonna, (antenati.length + 2) * largColonna - area.width))
    property real scorriX: 0
    Behavior on scorriX { NumberAnimation { duration: Core.anim; easing.type: Easing.OutCubic } }
    onMaxScorriXChanged: scorriX = maxScorriX
    function scorriColonne(d) { scorriX = Math.max(0, Math.min(maxScorriX, scorriX - d)) }
    function colonna(p) { return cacheColonne[luogo + "\n" + p] || { voci: [], errore: "", caricamento: true } }
    function caricaColonna(p, forza) {
        if (p === "") return
        const l = luogo, k = l + "\n" + p
        if (!forza && cacheColonne[k]) return
        if (!cacheColonne[k]) {
            const c = Object.assign({}, cacheColonne)
            c[k] = { voci: [], errore: "", caricamento: true }
            cacheColonne = c
        }
        Core.richiesta("list", { place: l, path: p, hidden: nascosti }, d => {
            if (l !== pan.luogoColonne) return
            // uguale a prima: la colonna resta com'è (niente lampeggio)
            const prima = pan.cacheColonne[k]
            if (prima && !prima.caricamento && !prima.errore && JSON.stringify(prima.voci) === JSON.stringify(d.entries)) return
            const c = Object.assign({}, pan.cacheColonne)
            c[k] = { voci: d.entries, errore: "", caricamento: false }
            pan.cacheColonne = c
        }, e => {
            if (l !== pan.luogoColonne) return
            const c = Object.assign({}, pan.cacheColonne)
            c[k] = { voci: [], errore: e, caricamento: false }
            pan.cacheColonne = c
        })
    }
    function aggiornaColonne(forza) {
        if (!aColonne) return
        // un altro luogo o troppe cartelle in memoria: si riparte
        if (luogoColonne !== luogo || forza || Object.keys(cacheColonne).length > 80) {
            luogoColonne = luogo
            cacheColonne = ({})
        }
        for (const a of antenati) caricaColonna(a, false)
        attesaScelta.restart()
    }
    // dopo il gestore: gli antenati sono già ricalcolati
    onAColonneChanged: Qt.callLater(aggiornaColonne, true)
    onPercorsoChanged: Qt.callLater(dopoPercorso)
    function dopoPercorso() { aggiornaColonne(false); scorriX = maxScorriX }
    onCartellaSceltaChanged: attesaScelta.restart()
    Timer {
        id: attesaScelta
        interval: 120
        onTriggered: if (pan.aColonne && pan.cartellaScelta) pan.caricaColonna(pan.cartellaScelta, true)
    }
    // una voce di un'altra colonna: si va nella sua cartella e la si sceglie
    function sceltoInColonna(cartella, v, pulsante) {
        attivato()
        forceActiveFocus()
        if (pulsante === Qt.MiddleButton) { if (v.dir) finestra.apriNellAltro(pan, luogo, v.path); return }
        daSelezionare = v.path
        if (cartella === percorso) scegliCreato()
        else vai(luogo, cartella)
    }
    function rotella(w) {
        const dx = w.angleDelta.x || w.pixelDelta.x, dy = w.angleDelta.y || w.pixelDelta.y
        if (aColonne && (Math.abs(dx) > Math.abs(dy) || (w.modifiers & Qt.ShiftModifier))) {
            scorriColonne((Math.abs(dx) > Math.abs(dy) ? dx : dy) * 0.6)
            return
        }
        scorri(dy)
    }

    // --- ricerca ---------------------------------------------------------------
    function cerca(t) {
        t = t.trim()
        if (!t) { esciRicerca(); return }
        if (lavoroRicerca >= 0) Core.annullaLavoro(lavoroRicerca)
        inRicerca = true
        testoRicerca = t
        risultati = []
        arrivati = []
        selezione = {}
        cursore = 0
        // nell'indice dei documenti (in locale): contenuto e tag; con #tag,
        // tag:, type: o in: solo l'indice (la ricerca per nome non li capisce)
        const giro = ++giroRicerca
        const soloIndice = /(^|\s)(#\S|tag:|type:|tipo:|in:)/.test(t)
        if (luogo === "" && Core.indiceAttivo) {
            cercaIndice = true
            Core.richiesta("index_search", { place: "", path: percorso, text: t }, l => {
                if (giro !== pan.giroRicerca) return
                pan.cercaIndice = false
                // i file già trovati per nome prendono estratto e tag
                const per = {}
                for (const v of l) per[v.path] = v
                const unisci = a => a.map(v => per[v.path] ? Object.assign({}, v, { snippet: per[v.path].snippet, tags: per[v.path].tags }) : v)
                const gia = {}
                for (const v of pan.risultati.concat(pan.arrivati)) gia[v.path] = true
                pan.risultati = unisci(pan.risultati)
                pan.arrivati = unisci(pan.arrivati).concat(l.filter(v => !gia[v.path]))
                versa.start()
            }, e => { if (giro === pan.giroRicerca) { pan.cercaIndice = false; if (soloIndice) finestra.avviso(e) } })
        }
        if (soloIndice && luogo === "" && Core.indiceAttivo) { idRicerca = -1; return }
        idRicerca = Core.richiesta("search", { place: luogo, path: percorso, text: t, hidden: nascosti },
                                   d => {
                                       const l = Core.lavori.find(x => x.id === d.job)
                                       pan.lavoroRicerca = l && l.state !== "running" ? -1 : d.job
                                   })
    }
    property int giroRicerca: 0
    property bool cercaIndice: false    // ricerca nell'indice in corso
    // i risultati arrivano uno per volta: si aggiungono a gruppi
    property var arrivati: []
    Timer {
        id: versa
        interval: 150
        onTriggered: {
            const vista = pan.icone ? griglia : lista, y = pan.posizione(vista)
            pan.risultati = pan.risultati.concat(pan.arrivati)
            pan.arrivati = []
            Qt.callLater(() => pan.portaA(vista, y))
        }
    }
    function esciRicerca() {
        arrivati = []
        versa.stop()
        if (lavoroRicerca >= 0) Core.annullaLavoro(lavoroRicerca)
        lavoroRicerca = -1
        idRicerca = -1
        giroRicerca++
        cercaIndice = false
        if (inRicerca) { inRicerca = false; risultati = []; selezione = {} }
    }

    // --- selezione ---------------------------------------------------------------
    function clic(i, mods) {
        pan.attivato()
        pan.forceActiveFocus()
        const v = elenco[i]
        if (!v) return
        if (mods & Qt.ShiftModifier) {
            const da = ancora >= 0 ? ancora : i
            const s = (mods & Qt.ControlModifier) ? Object.assign({}, selezione) : {}
            for (let k = Math.min(da, i); k <= Math.max(da, i); k++) s[elenco[k].path] = true
            selezione = s
        } else if (mods & Qt.ControlModifier) {
            const s = Object.assign({}, selezione)
            if (s[v.path]) delete s[v.path]; else s[v.path] = true
            selezione = s
            ancora = i
        } else {
            const s = {}
            s[v.path] = true
            selezione = s
            ancora = i
        }
        cursore = i
    }
    function tutti() { const s = {}; for (const v of elenco) s[v.path] = true; selezione = s }
    function nessuno() { selezione = {} }
    function muovi(passo, mods) {
        if (elenco.length === 0) return
        const i = Math.max(0, Math.min(elenco.length - 1, (cursore < 0 ? -1 : cursore) + passo))
        if (mods & Qt.ShiftModifier) {
            const da = ancora >= 0 ? ancora : cursore
            const s = {}
            for (let k = Math.min(da, i); k <= Math.max(da, i); k++) s[elenco[k].path] = true
            selezione = s
        } else if (!(mods & Qt.ControlModifier)) {
            const s = {}
            s[elenco[i].path] = true
            selezione = s
            ancora = i
        }
        cursore = i
        mostraCursore()
    }
    function mostraCursore() {
        if (cursore < 0) return
        if (icone) griglia.positionViewAtIndex(cursore, GridView.Contain)
        else lista.positionViewAtIndex(cursore, ListView.Contain)
    }
    // scrivendo un nome il cursore ci salta
    Timer { id: azzeraFiltro; interval: 900; onTriggered: pan.filtro = "" }
    function digita(t) {
        filtro += t.toLowerCase()
        azzeraFiltro.restart()
        const i = elenco.findIndex(v => v.name.toLowerCase().indexOf(filtro) === 0)
        if (i >= 0) { clic(i, 0); mostraCursore() }
    }

    // --- operazioni ----------------------------------------------------------------
    function apri(v, senzaDomanda) {
        if (!v) return
        if (v.dir) { vai(luogo, v.path); return }
        // eseguibili e script .sh: si chiede se eseguire o aprire
        if (!senzaDomanda && eseguibile(v)) {
            finestra.eseguiOApri(v.name, scelta => {
                if (scelta === "open") pan.apri(v, true)
                else pan.esegui(v, scelta === "terminal")
            })
            return
        }
        Core.richiesta("open", { place: luogo, path: v.path }, null, e => finestra.avviso(e))
    }
    // si eseguono solo i file di questa macchina (non quelli degli host, né del cestino)
    function eseguibile(v) {
        return !!v && luogo === "" && !nelCestino && !v.dir && v.type !== "other" && (v.executable || /\.sh$/i.test(v.name))
    }
    function esegui(v, nelTerminale) {
        Core.richiesta("run", { place: "", path: v.path, in_terminal: !!nelTerminale }, null, e => finestra.avviso(e))
    }
    function apriSelezionati() {
        const s = selezionate()
        if (s.length === 0 && cursore >= 0) { apri(elenco[cursore]); return }
        if (s.length === 1) { apri(s[0]); return }
        for (const v of s) if (!v.dir) apri(v, true)
    }
    function nuovaCartella() {
        finestra.chiedi(Core.tr("ui.fm_nuova_cartella"), Core.tr("ui.fm_nome"), Core.tr("ui.fm_nuova_cartella_nome"), nome =>
            Core.richiesta("mkdir", { place: luogo, folder: percorso, name: nome }, d => pan.selezionaDopo(d.path), e => finestra.avviso(e)))
    }
    function nuovoFile() {
        finestra.chiedi(Core.tr("ui.fm_nuovo_file"), Core.tr("ui.fm_nome"), Core.tr("ui.fm_nuovo_file_nome"), nome =>
            Core.richiesta("touch", { place: luogo, folder: percorso, name: nome }, d => pan.selezionaDopo(d.path), e => finestra.avviso(e)))
    }
    // dopo una creazione o un cambio di nome: il nuovo elemento selezionato
    property string daSelezionare: ""
    function selezionaDopo(p) { daSelezionare = p; ricarica() }
    function scegliCreato() {
        if (daSelezionare === "") return
        const i = elenco.findIndex(v => v.path === daSelezionare)
        if (i >= 0) { daSelezionare = ""; clic(i, 0); mostraCursore() }
    }
    function rinomina() {
        const p = percorsiSelezionati()
        if (p.length !== 1) return
        const v = elenco.find(x => x.path === p[0])
        finestra.chiedi(Core.tr("ui.fm_rinomina"), Core.tr("ui.fm_nome"), v.name, nome =>
            Core.richiesta("rename", { place: luogo, path: v.path, name: nome }, d => pan.selezionaDopo(d.path), e => finestra.avviso(e)), true)
    }
    function elimina(definitivo) {
        const p = percorsiSelezionati()
        if (p.length === 0) return
        // fuori da questa macchina e nel cestino stesso non c'è cestino
        const cestino = !definitivo && luogo === "" && Core.opzSi("trash") && !nelCestino
        const fai = () => Core.richiesta("delete", { place: luogo, paths: p, trash: cestino }, null, e => finestra.avviso(e))
        const nome = p.length === 1 ? p[0].replace(/^.*\//, "") : Core.trN("ui.fm_n_elementi", p.length)
        if (cestino && !Core.opzSi("confirm")) { fai(); return }
        finestra.conferma(cestino ? Core.tr("ui.fm_nel_cestino") : Core.tr("ui.fm_elimina_definitivo"),
                          cestino ? Core.tr("ui.fm_nel_cestino_testo", nome) : Core.tr("ui.fm_elimina_testo", nome),
                          cestino ? Core.tr("ui.fm_nel_cestino") : Core.tr("ui.fm_elimina"), !cestino, fai)
    }
    function copia(taglia) {
        const p = percorsiSelezionati()
        if (p.length > 0) Core.metti(taglia ? "taglia" : "copy", luogo, p)
    }
    // incolla: dagli appunti di Core:File o, se vuoti, da quelli di sistema (file://)
    function incolla(cartella) {
        const dir = cartella || percorso
        const a = Core.appunti
        if (a) {
            trasferisci(a.place, a.paths, luogo, dir, a.op === "taglia")
            if (a.op === "taglia") Core.appunti = null
            return
        }
        incollaSistema.dir = dir
        incollaSistema.running = true
    }
    Process {
        id: incollaSistema
        property string dir: ""
        command: ["wl-paste", "-n", "-t", "text/uri-list"]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = text.split(/\r?\n/).filter(r => r.indexOf("file://") === 0).map(r => decodeURIComponent(r.slice(7)))
                if (p.length > 0) pan.trasferisci("", p, pan.luogo, incollaSistema.dir, false)
            }
        }
    }
    // copia o sposta, chiedendo cosa fare dei nomi già presenti
    function trasferisci(daLuogo, percorsi, aLuogo, dir, sposta) {
        if (sposta && daLuogo === aLuogo) percorsi = percorsi.filter(p => (p.replace(/\/[^\/]*$/, "") || "/") !== dir)
        if (percorsi.length === 0) return
        Core.richiesta("conflicts", { place: daLuogo, paths: percorsi, to_place: aLuogo, folder: dir }, l => {
            const fai = c => Core.richiesta(sposta ? "move" : "copy",
                { place: daLuogo, paths: percorsi, to_place: aLuogo, folder: dir, conflict: c }, null, e => finestra.avviso(e))
            if (l.length === 0) fai("rename")
            else finestra.conflitti(l, fai)
        }, e => finestra.avviso(e))
    }
    function collega(cartella) {
        const a = Core.appunti
        const p = a ? a.paths : percorsiSelezionati()
        if (a && a.place !== luogo) { finestra.avviso(Core.tr("ui.fm_collega_altro_luogo")); return }
        Core.richiesta("connect", { place: luogo, paths: p, folder: cartella || percorso }, null, e => finestra.avviso(e))
    }
    function copiaPercorso() {
        const p = percorsiSelezionati()
        const testo = (p.length ? p : [percorso]).map(x => luogo === "" ? x : luogo + ":" + x).join("\n")
        Core.copiaTesto(testo)
    }
    function terminaleQui(dir) { Core.richiesta("terminal", { place: luogo, path: dir || percorso }, null, e => finestra.avviso(e)) }
    function ripristina() {
        Core.richiesta("restore", { paths: percorsiSelezionati() }, null, e => finestra.avviso(e))
    }

    // --- tastiera ------------------------------------------------------------------
    Keys.onPressed: e => {
        if (finestra && finestra.tasto(e)) { e.accepted = true; return }
        const ctrl = e.modifiers & Qt.ControlModifier, shift = e.modifiers & Qt.ShiftModifier, alt = e.modifiers & Qt.AltModifier
        const colonne = icone ? Math.max(1, Math.floor(griglia.width / griglia.cellWidth)) : 1
        let fatto = true
        switch (e.key) {
        case Qt.Key_Down: muovi(colonne, e.modifiers); break
        case Qt.Key_Up: if (alt) su(); else muovi(-colonne, e.modifiers); break
        case Qt.Key_Right:
            if (alt) prosegui()
            else if (icone) muovi(1, e.modifiers)
            else if (aColonne) { if (voceScelta && voceScelta.dir) vai(luogo, voceScelta.path) }
            else fatto = false
            break
        case Qt.Key_Left:
            if (alt) torna()
            else if (icone) muovi(-1, e.modifiers)
            else if (aColonne) su()
            else fatto = false
            break
        case Qt.Key_PageDown: muovi(10 * colonne, e.modifiers); break
        case Qt.Key_PageUp: muovi(-10 * colonne, e.modifiers); break
        case Qt.Key_Home: muovi(-elenco.length, e.modifiers); break
        case Qt.Key_End: muovi(elenco.length, e.modifiers); break
        case Qt.Key_Return: case Qt.Key_Enter: apriSelezionati(); break
        case Qt.Key_Backspace: su(); break
        case Qt.Key_F2: rinomina(); break
        case Qt.Key_Delete: elimina(shift); break
        case Qt.Key_F5: ricarica(); break
        case Qt.Key_F4: terminaleQui(); break
        case Qt.Key_Escape: if (inRicerca) esciRicerca(); else nessuno(); break
        case Qt.Key_Menu: menuSelezione(); break
        case Qt.Key_Space:
            if (cursore >= 0) {
                const s = Object.assign({}, selezione), p = elenco[cursore].path
                if (s[p]) delete s[p]; else s[p] = true
                selezione = s
            }
            break
        default:
            fatto = false
        }
        if (!fatto && ctrl) {
            fatto = true
            switch (e.key) {
            case Qt.Key_A: tutti(); break
            case Qt.Key_C: if (shift) copiaPercorso(); else copia(false); break
            case Qt.Key_X: copia(true); break
            case Qt.Key_V: incolla(); break
            case Qt.Key_H: Core.salvaConfig("file.hidden", nascosti ? "false" : "true"); break
            case Qt.Key_N: if (shift) nuovoFile(); else nuovaCartella(); break
            case Qt.Key_R: ricarica(); break
            default: fatto = false
            }
        }
        // «/» o «~» aprono la barra dei percorsi con quel carattere
        if (!fatto && !ctrl && !alt && (e.text === "/" || e.text === "~")) { modificaPercorso(e.text); fatto = true }
        if (!fatto && !ctrl && !alt && e.text.length === 1 && e.text >= " ") { digita(e.text); fatto = true }
        e.accepted = fatto
    }

    // --- menu ------------------------------------------------------------------------
    function menuSelezione(x, y) {
        const s = percorsiSelezionati()
        if (s.length === 0) { menuCartella(x, y); return }
        const vs = elenco.filter(v => s.indexOf(v.path) >= 0)
        const uno = vs.length === 1 ? vs[0] : null
        const voci = []
        if (uno) voci.push({ text: Core.tr("ui.fm_apri"), azione: () => pan.apri(uno, true), accent: true })
        if (uno && uno.dir) {
            voci.push({ text: Core.tr("ui.fm_apri_altro_pannello"), azione: () => finestra.apriNellAltro(pan, pan.luogo, uno.path) })
            voci.push({ text: Core.tr("ui.fm_terminale_qui"), azione: () => pan.terminaleQui(uno.path) })
            if (pan.luogo === "" && Core.monarch) voci.push({ text: Core.tr("ui.fm_analizza_spazio"), azione: () => Core.analizzaSpazio(uno.path) })
        }
        if (uno && eseguibile(uno)) {
            voci.push({ text: Core.tr("ui.fm_esegui"), azione: () => pan.esegui(uno, false) })
            voci.push({ text: Core.tr("ui.fm_esegui_terminale"), azione: () => pan.esegui(uno, true) })
        }
        if (uno && !uno.dir) voci.push({ text: Core.tr("ui.fm_apri_con"), sotto: true, azione: () => finestra.apriCon(pan, uno, x, y) })
        // applicazione per tipo: uno o più file dello stesso tipo
        if (vs.length > 0 && vs.every(v => !v.dir && v.mime && v.mime === vs[0].mime))
            voci.push({ text: Core.tr("ui.fm_app_per_tipo"), azione: () => finestra.appPerTipo(pan, vs) })
        // azioni personalizzate per questi tipi di file (su questa macchina)
        if (luogo === "" && !nelCestino) {
            const az = Core.azioniPer(vs)
            if (az.length) voci.push({ separatore: true, title: Core.tr("ui.fm_azioni") })
            for (const a of az)
                voci.push({ text: a.name + (a.confirm || a.root ? "…" : ""), azione: () => finestra.azione(pan, a, vs.map(v => v.path)) })
            if (az.length) voci.push({ separatore: true })
        }
        // tag (indice dei documenti, file locali)
        if (Core.indiceAttivo && luogo === "" && vs.every(v => !v.dir))
            voci.push({ text: Core.tr("ui.fm_tag") + "…", azione: () => finestra.proprieta(pan, vs, "tag") })
        // archivi (su questa macchina): estrai gli archivi scelti, comprimi la scelta
        if (luogo === "" && !nelCestino) {
            voci.push({ separatore: true, title: Core.tr("ui.fm_archivi") })
            const archivi = vs.filter(v => !v.dir && Core.tipoArchivio(v.name) !== "")
            if (archivi.length === vs.length) {
                const ap = archivi.map(v => v.path)
                voci.push({ text: Core.tr("ui.fm_estrai_qui"), azione: () => finestra.estrai(pan, ap, { folder: pan.percorso, own_folder: false, overwrite: "rename" }) })
                // i file compressi da soli (.gz, .xz…) non hanno una cartella loro
                if (!archivi.every(v => Core.fileCompresso(v.name)))
                    voci.push({ text: uno ? Core.tr("ui.fm_estrai_in", Core.senzaArchivio(uno.name) + "/") : Core.tr("ui.fm_estrai_cartelle"),
                                azione: () => finestra.estrai(pan, ap, { folder: pan.percorso, own_folder: true, overwrite: "rename" }) })
                voci.push({ text: Core.tr("ui.fm_estrai") + "…", azione: () => finestra.procedura(pan, "estrai", archivi) })
            }
            voci.push({ text: Core.tr("ui.fm_comprimi") + "…", azione: () => finestra.procedura(pan, "comprimi", vs) })
            // cifratura forte e leggibile ovunque: 7z AES-256 con i nomi cifrati
            if (Core.formatoArchivio("7z") && Core.formatoArchivio("7z").available)
                voci.push({ text: Core.tr("ui.fm_cifra") + "…", azione: () => finestra.procedura(pan, "cifra", vs) })
            // OpenPGP: cifra per i destinatari, decifra, importa una chiave
            if (Core.pgp) {
                voci.push({ text: Core.tr("ui.fm_pgp_cifra_per") + "…", azione: () => finestra.pgp(pan, "cifra", vs) })
                const cifrati = vs.filter(v => !v.dir && Core.filePgp(v.name))
                if (cifrati.length === vs.length) {
                    voci.push({ text: Core.tr("ui.fm_pgp_decifra"), azione: () => finestra.decifra(pan, cifrati.map(v => v.path)) })
                    voci.push({ text: Core.tr("ui.fm_pgp_decifra") + "…", azione: () => finestra.pgp(pan, "decifra", cifrati) })
                }
                if (uno && !uno.dir && Core.fileChiave(uno.name))
                    voci.push({ text: Core.tr("ui.fm_pgp_importa_chiave"), azione: () => finestra.importaChiave(uno.path) })
            }
            const base = uno ? (uno.dir ? uno.name : Core.tipoArchivio(uno.name) ? Core.senzaArchivio(uno.name) : (uno.name.replace(/\.[^.]+$/, "") || uno.name)) : (pan.percorso.replace(/^.*\//, "") || "archivio")
            for (const id of ["zip", "tar.gz", "7z"]) {
                const f = Core.formatoArchivio(id)
                if (f && f.available)
                    voci.push({ text: Core.tr("ui.fm_aggiungi_a", base + f.ext), azione: () => finestra.comprimi(pan, s, { format: id, name: base, level: 5 }) })
            }
        }
        voci.push({ separatore: true })
        if (nelCestino) voci.push({ text: Core.tr("ui.fm_ripristina"), azione: () => pan.ripristina() })
        if (!nelCestino) voci.push({ text: Core.tr("ui.fm_taglia"), tasti: "Ctrl+X", azione: () => pan.copia(true) })
        voci.push({ text: Core.tr("ui.fm_copia"), tasti: "Ctrl+C", azione: () => pan.copia(false) })
        if (finestra.doppio) {
            voci.push({ text: Core.tr("ui.fm_copia_altro"), tasti: "F5", azione: () => finestra.versoAltro(pan, false) })
            voci.push({ text: Core.tr("ui.fm_sposta_altro"), tasti: "F6", azione: () => finestra.versoAltro(pan, true) })
        }
        if (uno && uno.dir && Core.appunti && !nelCestino) voci.push({ text: Core.tr("ui.fm_incolla_dentro"), azione: () => pan.incolla(uno.path) })
        if (!nelCestino) voci.push({ text: Core.tr("ui.fm_crea_collegamento"), azione: () => pan.collegaSelezionati() })
        voci.push({ text: Core.tr("ui.fm_copia_percorso"), tasti: "Ctrl+Shift+C", azione: () => pan.copiaPercorso() })
        voci.push({ separatore: true })
        if (uno && !nelCestino) voci.push({ text: Core.tr("ui.fm_rinomina"), tasti: "F2", azione: () => pan.rinomina() })
        if (luogo === "" && !nelCestino && Core.opzSi("trash"))
            voci.push({ text: Core.tr("ui.fm_nel_cestino"), tasti: "Canc", azione: () => pan.elimina(false), pericolo: true })
        voci.push({ text: Core.tr("ui.fm_elimina"), tasti: luogo === "" ? "Shift+Canc" : "Canc", azione: () => pan.elimina(true), pericolo: true })
        voci.push({ separatore: true })
        voci.push({ text: Core.tr("ui.fm_proprieta"), tasti: "Alt+Invio", azione: () => finestra.proprieta(pan, vs) })
        finestra.menu(voci, x, y)
    }
    function collegaSelezionati() {
        Core.richiesta("connect", { place: luogo, paths: percorsiSelezionati(), folder: percorso }, null, e => finestra.avviso(e))
    }
    function menuCartella(x, y) {
        const voci = [
            { text: Core.tr("ui.fm_nuova_cartella"), tasti: "Ctrl+N", azione: () => pan.nuovaCartella() },
            { text: Core.tr("ui.fm_nuovo_file"), tasti: "Ctrl+Shift+N", azione: () => pan.nuovoFile() },
            { separatore: true },
            { text: Core.tr("ui.fm_incolla"), tasti: "Ctrl+V", azione: () => pan.incolla(), disattivo: false },
            { text: Core.tr("ui.fm_incolla_collegamento"), azione: () => pan.collega(), disattivo: !Core.appunti },
            { separatore: true },
            { text: Core.tr("ui.fm_seleziona_tutto"), tasti: "Ctrl+A", azione: () => pan.tutti() },
            { text: nascosti ? Core.tr("ui.fm_nascondi_nascosti") : Core.tr("ui.fm_mostra_nascosti"), tasti: "Ctrl+H",
              azione: () => Core.salvaConfig("file.hidden", pan.nascosti ? "false" : "true") },
            { text: Core.tr("ui.fm_terminale_qui"), tasti: "F4", azione: () => pan.terminaleQui() },
            { text: Core.tr("ui.fm_copia_percorso"), azione: () => Core.copiaTesto(pan.luogo === "" ? pan.percorso : pan.luogo + ":" + pan.percorso) }
        ]
        if (luogo === "") voci.push({ text: Core.tr("ui.fm_segnalibro"), azione: () => finestra.segnalibro(pan.percorso) })
        if (luogo === "" && Core.monarch && !nelCestino) voci.push({ text: Core.tr("ui.fm_analizza_spazio"), azione: () => Core.analizzaSpazio(pan.percorso) })
        if (Core.pgp) voci.push({ text: Core.tr("ui.fm_pgp_chiavi") + "…", azione: () => finestra.pgp(pan, "chiavi", []) })
        if (nelCestino) voci.push({ separatore: true }, { text: Core.tr("ui.fm_svuota_cestino"), pericolo: true, azione: () => finestra.svuotaCestino() })
        voci.push({ separatore: true }, { text: Core.tr("ui.fm_proprieta"), azione: () => finestra.proprieta(pan, [{ name: pan.percorso.replace(/^.*\//, "") || "/", path: pan.percorso, dir: true, type: "dir" }]) })
        finestra.menu(voci, x, y)
    }

    // --- trascinamento -----------------------------------------------------------------
    // dati del trascinamento interno: luogo e percorsi
    function rilascia(drop, dir) { finestra.rilascio(drop, luogo, dir) }

    // ====================================================================== vista
    // qualunque clic nel pannello (anche sui pulsanti) lo rende attivo
    PointHandler {
        acceptedButtons: Qt.AllButtons
        onActiveChanged: if (active && !pan.attivo) pan.attivato()
    }
    Rectangle {
        anchors.fill: parent
        color: Core.c.surface
        border.width: 1
        border.color: pan.attivo ? Core.alfa(Core.c.accent, 0.8) : Core.c.inactive_line
    }

    // --- testata: luogo, navigazione, percorso -----------------------------------------
    Row {
        id: testa
        x: 6; y: 6
        width: parent.width - 12
        height: Core.alto(30)
        spacing: 4
        Pulsante {
            id: bottoneLuogo
            implicitHeight: Core.alto(30); dimensione: 12
            implicitWidth: pan.stretto ? 40 : Math.min(170, pan.width * 0.3, Math.max(80, misuraLuogo.advanceWidth + 40))
            accento: pan.luogo !== ""
            testo: (pan.luogo === "" ? "⌂" : "⇄") + (pan.stretto ? "" : " " + pan.nomeLuogo)
            onPremuto: finestra.menuLuoghi(pan, bottoneLuogo)
            TextMetrics { id: misuraLuogo; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles"); text: "⇄ " + pan.nomeLuogo }
        }
        Pulsante { visible: !pan.stretto; implicitHeight: 30; implicitWidth: 30; dimensione: 13; testo: "‹"; onPremuto: pan.torna(); opacity: pan.indietro.length ? 1 : 0.4 }
        Pulsante { visible: !pan.stretto; implicitHeight: 30; implicitWidth: 30; dimensione: 13; testo: "›"; onPremuto: pan.prosegui(); opacity: pan.avanti.length ? 1 : 0.4 }
        Pulsante { implicitHeight: 30; implicitWidth: 30; dimensione: 13; testo: "↑"; onPremuto: pan.su() }
        Pulsante { visible: !pan.stretto; implicitHeight: 30; implicitWidth: 30; dimensione: 13; testo: "⟳"; onPremuto: pan.ricarica() }
        // percorso: pezzi cliccabili, o un campo (Ctrl+L o clic sul vuoto)
        Smussato {
            id: barraPercorso
            width: testa.width - x
            height: Core.alto(30); smusso: 6
            riempimento: Core.c.background
            linea: campoPercorso.activeFocus ? Core.c.accent : Core.c.inactive_line
            property bool modifica: false
            TextInput {
                id: campoPercorso
                visible: barraPercorso.modifica
                anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                verticalAlignment: TextInput.AlignVCenter
                color: Core.c.text
                font.family: Core.griglia.nome(Core.carattere, Core.corpo); font.pixelSize: Core.corpo; font.hintingPreference: Core.griglia.nitido(Core.carattere, Core.corpo); font.letterSpacing: Core.griglia.passo(Core.carattere, Core.corpo)
                selectByMouse: true
                clip: true
                onTextEdited: attesaCompleta.restart()
                function vaiA(t) {
                    barraPercorso.modifica = false
                    completa.chiudi()
                    pan.vai(pan.luogo, completa.espandi(t.trim()).replace(/(.)\/+$/, "$1"))
                    pan.forceActiveFocus()
                }
                Keys.onReturnPressed: vaiA(completa.scelta >= 0 ? completa.voci[completa.scelta].path : text)
                Keys.onEnterPressed: vaiA(completa.scelta >= 0 ? completa.voci[completa.scelta].path : text)
                Keys.onEscapePressed: {
                    if (completa.voci.length) { completa.chiudi(); return }
                    barraPercorso.modifica = false; pan.forceActiveFocus()
                }
                Keys.onTabPressed: completa.completaTesto()
                Keys.onDownPressed: if (completa.voci.length) completa.scelta = Math.min(completa.voci.length - 1, completa.scelta + 1)
                Keys.onUpPressed: if (completa.voci.length) completa.scelta = Math.max(-1, completa.scelta - 1)
                onActiveFocusChanged: if (!activeFocus) { barraPercorso.modifica = false; completa.chiudi() }
            }
            Flickable {
                BarraScorrimento {}
                id: scorriPezzi
                visible: !barraPercorso.modifica
                anchors { fill: parent; leftMargin: 4; rightMargin: 4 }
                contentWidth: pezzi.width
                contentX: Math.max(0, pezzi.width - width)
                clip: true
                interactive: pezzi.width > width
                // tutta la barra, anche il vuoto a destra dei pezzi (il genitore qui
                // è il contenuto del Flickable, largo solo quanto i pezzi)
                MouseArea {
                    width: Math.max(scorriPezzi.width, pezzi.width); height: scorriPezzi.height
                    cursorShape: Qt.IBeamCursor
                    onClicked: pan.modificaPercorso()
                }
                Row {
                    id: pezzi
                    height: parent.height
                    Repeater {
                        model: {
                            const v = pan.inRicerca ? null : pan.volumeRete
                            const p = pan.inRicerca ? [] : pan.percorso.slice(v ? v.at.length : 0).split("/").filter(x => x !== "")
                            const l = [v ? { name: v.name, path: v.at } : { name: "/", path: "/" }]
                            let acc = v ? v.at : ""
                            for (const x of p) { acc += "/" + x; l.push({ name: x, path: acc }) }
                            if (pan.nelCestino) return [{ name: pan.nomeCartella, path: pan.percorso }]
                            return l
                        }
                        // un pezzo del percorso: separatore e nome, evidenziato al passaggio
                        Item {
                            id: pezzo
                            required property var modelData
                            required property int index
                            readonly property bool sopra: zonaPezzo.containsMouse || cadutaPezzo.containsDrag
                            readonly property bool qui: modelData.path === pan.percorso
                            height: pezzi.height
                            width: separatore.width + nomePezzo.width + 8
                            Text {
                                id: separatore
                                anchors.verticalCenter: parent.verticalCenter
                                text: pezzo.index > (pan.volumeRete ? 0 : 1) ? " ›" : ""
                                color: Core.c.dim_text
                                font.family: Core.griglia.nome(Core.carattere, Core.corpo); font.pixelSize: Core.corpo; font.hintingPreference: Core.griglia.nitido(Core.carattere, Core.corpo); font.letterSpacing: Core.griglia.passo(Core.carattere, Core.corpo)
                            }
                            Rectangle {
                                x: separatore.width + 1
                                anchors.verticalCenter: parent.verticalCenter
                                width: nomePezzo.width + 6
                                height: Core.alto(22)
                                radius: 3
                                color: pezzo.sopra ? Core.alfa(Core.c.accent, 0.16) : "transparent"
                                border.width: pezzo.sopra ? 1 : 0
                                border.color: Core.alfa(Core.c.accent, 0.6)
                            }
                            Text {
                                id: nomePezzo
                                x: separatore.width + 4
                                anchors.verticalCenter: parent.verticalCenter
                                text: pezzo.modelData.name
                                color: pezzo.sopra || pezzo.qui ? Core.c.accent : Core.c.text
                                font.family: Core.griglia.nome(Core.carattere, Core.corpo); font.pixelSize: Core.corpo; font.hintingPreference: Core.griglia.nitido(Core.carattere, Core.corpo); font.letterSpacing: Core.griglia.passo(Core.carattere, Core.corpo)
                            }
                            MouseArea {
                                id: zonaPezzo
                                x: separatore.width
                                width: nomePezzo.width + 8; height: parent.height
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: pan.vai(pan.luogo, pezzo.modelData.path)
                            }
                            DropArea {
                                id: cadutaPezzo
                                anchors.fill: zonaPezzo
                                keys: ["application/x-corewm-file", "text/uri-list"]
                                onDropped: d => pan.rilascia(d, pezzo.modelData.path)
                            }
                        }
                    }
                    Text {
                        visible: pan.inRicerca
                        anchors.verticalCenter: parent.verticalCenter
                        // in:/ (un tag della barra laterale): in tutto l'indice
                        text: /\sin:\/$/.test(pan.testoRicerca) ? Core.tr("ui.fm_risultati_indice", pan.testoRicerca.replace(/\s+in:\/$/, ""))
                                                                 : Core.tr("ui.fm_risultati", pan.testoRicerca, pan.percorso)
                        color: Core.c.accent
                        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                    }
                }
            }
        }
    }
    // suggerimenti sotto la barra dei percorsi
    Rectangle {
        id: elencoCompleta
        visible: barraPercorso.modifica && completa.voci.length > 0
        z: 50
        x: testa.x + barraPercorso.x
        y: testa.y + testa.height + 2
        width: barraPercorso.width
        readonly property int altezzaVoce: Math.max(26, Core.corpo + 12)
        height: Math.min(completa.voci.length, 10) * altezzaVoce + 8
        color: Core.c.panel
        border.color: Core.c.accent
        border.width: 1
        ListView {
            BarraScorrimento {}
            id: listaCompleta
            anchors { fill: parent; margins: 4 }
            clip: true
            model: completa.voci
            currentIndex: completa.scelta
            onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
            boundsBehavior: Flickable.StopAtBounds
            delegate: Rectangle {
                id: sugg
                required property var modelData
                required property int index
                width: listaCompleta.width
                height: elencoCompleta.altezzaVoce
                color: index === completa.scelta ? Core.alfa(Core.c.accent, 0.25)
                     : zonaSugg.containsMouse ? Core.alfa(Core.c.accent, 0.12) : "transparent"
                Text {
                    x: 8
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 16
                    elide: Text.ElideMiddle
                    text: sugg.modelData.name + "/"
                    color: sugg.index === completa.scelta ? Core.c.accent : Core.c.text
                    font.family: Core.griglia.nome(Core.carattere, Core.corpo); font.pixelSize: Core.corpo; font.hintingPreference: Core.griglia.nitido(Core.carattere, Core.corpo); font.letterSpacing: Core.griglia.passo(Core.carattere, Core.corpo)
                }
                MouseArea {
                    id: zonaSugg
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: campoPercorso.vaiA(sugg.modelData.path)
                }
            }
        }
    }
    function modificaPercorso(iniziale) {
        campoPercorso.text = iniziale !== undefined ? iniziale : pan.percorso
        barraPercorso.modifica = true
        campoPercorso.forceActiveFocus()
        if (iniziale !== undefined) campoPercorso.cursorPosition = campoPercorso.text.length
        else campoPercorso.selectAll()
        // il luogo o il contenuto delle cartelle può essere cambiato: si rilegge
        completa.base = ""
        completa.chiudi()
    }

    // --- autocompletamento della barra dei percorsi ---------------------------------
    // le cartelle della cartella scritta fino all'ultima «/», filtrate da quello
    // che segue; Tab completa, ↑/↓ scelgono, Invio va
    QtObject {
        id: completa
        property string base: ""          // cartella letta (percorso assoluto)
        property var cartelle: []         // { name, path } delle sue sottocartelle
        property var voci: []             // quelle che iniziano con il prefisso
        property int scelta: -1
        property int giro: 0
        function espandi(t) { return pan.luogo === "" && t.indexOf("~") === 0 ? Core.home + t.slice(1) : t }
        function chiudi() { voci = []; scelta = -1 }
        function aggiorna() {
            const t = espandi(campoPercorso.text)
            const i = t.lastIndexOf("/")
            if (i < 0) { chiudi(); return }
            const b = t.slice(0, i) || "/"
            const prefisso = t.slice(i + 1)
            if (b !== base) {
                base = b
                cartelle = []
                const n = ++giro
                Core.richiesta("list", { place: pan.luogo, path: b, hidden: true }, d => {
                    if (n !== completa.giro) return
                    completa.cartelle = (d.entries || []).filter(v => v.dir).map(v => ({ name: v.name, path: v.path }))
                    completa.filtra(prefisso)
                }, () => { if (n === completa.giro) completa.chiudi() })
                return
            }
            filtra(prefisso)
        }
        function filtra(prefisso) {
            if (!barraPercorso.modifica) return
            // nascoste solo se il prefisso inizia con «.» o sono visibili nel pannello
            const p = prefisso.toLowerCase()
            const l = cartelle.filter(c => (c.name[0] !== "." || p[0] === "." || pan.nascosti)
                                            && c.name.toLowerCase().indexOf(p) === 0)
            l.sort((a, b) => a.name.localeCompare(b.name))
            // la sola cartella già scritta per intero non serve
            voci = (l.length === 1 && l[0].name === prefisso) ? [] : l.slice(0, 200)
            scelta = -1
        }
        // Tab: la voce scelta, l'unica, o la parte comune di tutte
        function completaTesto() {
            if (voci.length === 0) return
            const t = campoPercorso.text
            const testa = t.slice(0, t.lastIndexOf("/") + 1)
            let nome
            if (scelta >= 0) nome = voci[scelta].name + "/"
            else if (voci.length === 1) nome = voci[0].name + "/"
            else {
                nome = voci[0].name
                for (const v of voci) {
                    let k = 0
                    while (k < nome.length && k < v.name.length && nome[k].toLowerCase() === v.name[k].toLowerCase()) k++
                    nome = nome.slice(0, k)
                }
                if (nome.length <= t.length - testa.length) return
            }
            campoPercorso.text = testa + nome
            campoPercorso.cursorPosition = campoPercorso.text.length
            aggiorna()
        }
    }
    Timer { id: attesaCompleta; interval: 120; onTriggered: completa.aggiorna() }

    // --- intestazione delle colonne ------------------------------------------------------
    readonly property var colonne: {
        const l = [{ id: "name", key: "ui.fm_col_name", larg: 0 }]
        if (pan.aColonne) return l
        // larghezze per il corpo di serie (11 px nelle colonne): crescono con il corpo
        const k = Math.max(1, Core.corpoPiccolo / 11)
        const c = (id, key, larg) => l.push({ id: id, key: key, larg: Math.round(larg * k) })
        if (Core.opzSi("col_size")) c("size", "ui.fm_col_size", 90)
        if (Core.opzSi("col_type")) c("type", "ui.fm_col_type", 140)
        if (Core.opzSi("col_date")) c("date", "ui.fm_col_date", 130)
        if (Core.opzSi("col_permissions")) c("permissions", "ui.fm_col_permissions", 96)
        if (Core.opzSi("col_owner")) c("owner", "ui.fm_col_owner", 120)
        if (pan.inRicerca) l.splice(1, 0, { id: "folder", key: "ui.fm_col_folder", larg: Math.round(200 * k) })
        // contenuto: estratto e tag dall'indice dei documenti
        if (pan.inRicerca && pan.risultati.some(v => v.snippet || (v.tags && v.tags.length)))
            l.splice(2, 0, { id: "match", key: "ui.fm_col_contenuto", larg: Math.round(320 * k) })
        // le colonne che non ci stanno spariscono, da destra (il nome resta)
        while (l.length > 1 && l.reduce((s, c) => s + c.larg, 0) > pan.width - 170) l.pop()
        return l
    }
    readonly property int largFisse: colonne.reduce((s, c) => s + c.larg, 0)
    Row {
        id: intestazione
        visible: !pan.icone && !pan.aColonne
        x: 6; y: testa.y + testa.height + 6
        width: parent.width - 12
        height: visible ? 22 : 0
        Repeater {
            model: pan.colonne
            Item {
                required property var modelData
                width: modelData.larg || Math.max(120, intestazione.width - pan.largFisse)
                height: Core.alto(22)
                Text {
                    x: modelData.id === "name" ? pan.latoIcona + 14 : 6
                    anchors.verticalCenter: parent.verticalCenter
                    text: Core.tr(parent.modelData.key).toUpperCase()
                          + (pan.ordine === parent.modelData.id || (parent.modelData.id === "date" && pan.ordine === "date") ? (pan.decrescente ? " ▾" : " ▴") : "")
                    color: pan.ordine === parent.modelData.id ? Core.c.accent : Core.c.dim_text
                    font.family: Core.car(10, "titles"); font.pixelSize: Core.px(10, "titles"); font.hintingPreference: Core.nitido(10, "titles"); font.letterSpacing: Core.passo(10, "titles", "", 2)
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const id = parent.modelData.id
                        if (["name", "size", "date", "type"].indexOf(id) < 0) return
                        if (pan.ordine === id) Core.salvaConfig("file.descending", pan.decrescente ? "false" : "true")
                        else Core.salvaConfig("file.order", id)
                    }
                }
            }
        }
    }

    // --- area degli elementi ----------------------------------------------------------
    Item {
        id: area
        anchors { left: parent.left; right: parent.right; top: intestazione.bottom; bottom: parent.bottom; margins: 6; topMargin: 2 }
        clip: true

        // sfondo: clic sul vuoto, menu della cartella, rettangolo di selezione, rilascio
        MouseArea {
            id: vuoto
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            property point da
            property bool rettangolo: false
            onPressed: m => {
                pan.attivato(); pan.forceActiveFocus()
                if (m.button === Qt.RightButton) { pan.nessuno(); pan.menuCartella(m.x + area.x, m.y + area.y); return }
                da = Qt.point(m.x, m.y); rettangolo = true
                if (!(m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))) pan.nessuno()
                selRett.x = m.x; selRett.y = m.y; selRett.width = 0; selRett.height = 0
            }
            onPositionChanged: m => {
                if (!rettangolo) return
                selRett.x = Math.min(da.x, m.x); selRett.y = Math.min(da.y, m.y)
                selRett.width = Math.abs(m.x - da.x); selRett.height = Math.abs(m.y - da.y)
                pan.selezionaRettangolo(selRett, m.modifiers)
            }
            onReleased: { rettangolo = false; selRett.width = 0 }
            onWheel: w => pan.rotella(w)
        }
        DropArea {
            anchors.fill: parent
            keys: ["application/x-corewm-file", "text/uri-list"]
            onDropped: d => pan.rilascia(d, pan.percorso)
        }

        // --- elenco a colonne ---
        ListView {
            id: lista
            visible: !pan.icone
            x: pan.aColonne ? pan.antenati.length * pan.largColonna - pan.scorriX : 0
            width: pan.aColonne ? pan.largColonna : parent.width
            height: parent.height
            model: pan.icone ? [] : modelloElenco
            boundsBehavior: Flickable.StopAtBounds
            interactive: false
            cacheBuffer: 400
            delegate: Item {
                id: riga
                required property int index
                required property string chiave
                readonly property var modelData: pan.perPercorso[chiave] || ({})
                width: lista.width
                height: pan.compatta ? Math.max(22, Core.corpo + 10) : Math.max(26, pan.latoIcona + 8, Core.corpo + 14)
                readonly property bool scelta: !!pan.selezione[modelData.path]
                Rectangle {
                    anchors.fill: parent
                    color: riga.scelta ? Core.alfa(Core.c.accent, pan.attivo ? 0.22 : 0.12)
                         : (areaRiga.containsMouse ? Core.alfa(Core.c.accent, 0.07) : (riga.index % 2 ? Core.alfa(Core.c.text, 0.02) : "transparent"))
                    border.width: pan.cursore === riga.index && pan.attivo ? 1 : 0
                    border.color: Core.alfa(Core.c.accent, 0.6)
                }
                Row {
                    anchors.fill: parent
                    Repeater {
                        model: pan.colonne
                        Item {
                            required property var modelData
                            width: pan.aColonne ? riga.width : (modelData.larg || Math.max(120, riga.width - pan.largFisse))
                            height: riga.height
                            Row {
                                visible: parent.modelData.id === "name"
                                x: 6; spacing: 8
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 10
                                Icona {
                                    lato: pan.latoIcona
                                    anchors.verticalCenter: parent.verticalCenter
                                    source: Core.iconaDi(riga.modelData, pan.latoIcona)
                                    opacity: riga.modelData.hidden ? 0.55 : 1
                                }
                                Text {
                                    width: parent.width - pan.latoIcona - 8 - (pan.aColonne ? 14 : 0)
                                    anchors.verticalCenter: parent.verticalCenter
                                    elide: Text.ElideMiddle
                                    text: riga.modelData.name + (riga.modelData.type === "link" ? "  →" : "")
                                    color: riga.modelData.broken ? Core.c.critical : (riga.modelData.dir ? Core.c.accent : (riga.modelData.hidden ? Core.c.dim_text : Core.c.text))
                                    font.family: Core.griglia.nome(Core.carattere, Core.corpo); font.pixelSize: Core.corpo; font.hintingPreference: Core.griglia.nitido(Core.carattere, Core.corpo); font.letterSpacing: Core.griglia.passo(Core.carattere, Core.corpo)
                                }
                            }
                            Text {
                                visible: parent.modelData.id !== "name"
                                x: 6; width: parent.width - 10
                                anchors.verticalCenter: parent.verticalCenter
                                elide: parent.modelData.id === "folder" ? Text.ElideLeft : Text.ElideRight
                                textFormat: parent.modelData.id === "match" ? Text.StyledText : Text.PlainText
                                horizontalAlignment: parent.modelData.id === "size" ? Text.AlignRight : Text.AlignLeft
                                rightPadding: parent.modelData.id === "size" ? 10 : 0
                                text: {
                                    const v = riga.modelData
                                    if (!v || v.path === undefined) return ""   // riga che sta sparendo (elenco cambiato)
                                    switch (parent.modelData.id) {
                                    case "size": return v.dir ? "" : Core.misura(v.size)
                                    case "date": return Core.data(v.changed)
                                    case "permissions": return v.permissions
                                    case "owner": return v.owner + ":" + v.group
                                    case "type": return v.dir ? Core.tr("ui.fm_cartella") : v.mime
                                    case "folder": return v.path.replace(/\/[^\/]*$/, "") || "/"
                                    case "match": return Core.evidenzia(v)
                                    }
                                    return ""
                                }
                                color: Core.c.dim_text
                                font.family: Core.griglia.nome(Core.carattere, Core.corpoPiccolo); font.pixelSize: Core.corpoPiccolo; font.hintingPreference: Core.griglia.nitido(Core.carattere, Core.corpoPiccolo); font.letterSpacing: Core.griglia.passo(Core.carattere, Core.corpoPiccolo)
                            }
                        }
                    }
                }
                Text {
                    visible: pan.aColonne && riga.modelData.dir
                    anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    text: "›"
                    color: riga.scelta ? Core.c.accent : Core.c.dim_text
                    font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
                }
                MouseArea {
                    id: areaRiga
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    drag.target: trascina
                    onPressed: m => pan.premuto(riga.index, m, riga)
                    onClicked: m => pan.cliccato(riga.index, m)
                    onDoubleClicked: m => { if (m.button === Qt.LeftButton && Core.opz("click") !== "single") pan.apri(riga.modelData) }
                    onReleased: pan.lasciato(trascina)
                    onWheel: w => pan.rotella(w)
                }
                DropArea {
                    anchors.fill: parent
                    enabled: !!riga.modelData && riga.modelData.dir === true
                    keys: ["application/x-corewm-file", "text/uri-list"]
                    onEntered: riga.opacity = 0.6
                    onExited: riga.opacity = 1
                    onDropped: d => { riga.opacity = 1; pan.rilascia(d, riga.modelData.path) }
                }
            }
        }

        // separatore a destra della colonna attuale
        Rectangle {
            visible: pan.aColonne
            x: lista.x + lista.width - 1
            width: 1; height: parent.height
            color: Core.c.inactive_line
        }
        // --- colonne delle cartelle antenate ---
        Repeater {
            model: pan.aColonne ? pan.antenati : []
            ColonnaElenco {
                id: antenata
                required property string modelData
                required property int index
                x: index * pan.largColonna - pan.scorriX
                width: pan.largColonna
                height: parent.height
                visible: x + width > 0
                pannello: pan
                lato: pan.latoIcona
                readonly property var dati: pan.colonna(modelData)
                voci: pan.ordina(dati.voci)
                errore: dati.errore
                caricamento: dati.caricamento
                evidenziato: index + 1 < pan.antenati.length ? pan.antenati[index + 1] : pan.percorso
                onScelto: (v, b) => pan.sceltoInColonna(modelData, v, b)
                onRotella: w => {
                    const dx = w.angleDelta.x || w.pixelDelta.x, dy = w.angleDelta.y || w.pixelDelta.y
                    if (Math.abs(dx) > Math.abs(dy) || (w.modifiers & Qt.ShiftModifier)) pan.rotella(w)
                    else antenata.scorri(dy)
                }
            }
        }
        // --- a destra: contenuto della cartella scelta o anteprima del file ---
        Item {
            id: colonnaScelta
            visible: pan.aColonne
            x: (pan.antenati.length + 1) * pan.largColonna - pan.scorriX
            width: Math.max(pan.largColonna, parent.width - x)
            height: parent.height
            ColonnaElenco {
                id: contenuto
                anchors.fill: parent
                visible: pan.cartellaScelta !== ""
                pannello: pan
                lato: pan.latoIcona
                readonly property var dati: pan.colonna(pan.cartellaScelta)
                voci: visible ? pan.ordina(dati.voci) : []
                errore: dati.errore
                caricamento: dati.caricamento
                onScelto: (v, b) => pan.sceltoInColonna(pan.cartellaScelta, v, b)
                onRotella: w => {
                    const dx = w.angleDelta.x || w.pixelDelta.x, dy = w.angleDelta.y || w.pixelDelta.y
                    if (Math.abs(dx) > Math.abs(dy) || (w.modifiers & Qt.ShiftModifier)) pan.rotella(w)
                    else contenuto.scorri(dy)
                }
            }
            MouseArea {
                anchors.fill: parent
                visible: pan.voceScelta !== null && !pan.voceScelta.dir
                acceptedButtons: Qt.AllButtons
                onWheel: w => pan.rotella(w)
            }
            Anteprima {
                anchors { fill: parent; margins: 4 }
                visible: pan.aColonne && pan.voceScelta !== null && !pan.voceScelta.dir
                pannello: pan
            }
        }
        // scorrimento orizzontale delle colonne
        Rectangle {
            visible: pan.aColonne && pan.maxScorriX > 0
            z: 11
            y: parent.height - height
            height: 3
            readonly property real totale: pan.maxScorriX + parent.width
            width: Math.max(30, parent.width * parent.width / totale)
            x: (parent.width - width) * (pan.maxScorriX > 0 ? pan.scorriX / pan.maxScorriX : 0)
            color: Core.alfa(Core.c.accent, 0.5)
        }

        // --- icone ---
        GridView {
            id: griglia
            visible: pan.icone
            anchors.fill: parent
            model: pan.icone ? modelloElenco : []
            cellWidth: Math.max(96, pan.latoIcona + 56, Core.corpoPiccolo * 9)
            cellHeight: pan.latoIcona + 24 + 2 * Math.ceil(Core.corpoPiccolo * 1.3)
            boundsBehavior: Flickable.StopAtBounds
            interactive: false
            cacheBuffer: 400
            delegate: Item {
                id: cella
                required property int index
                required property string chiave
                readonly property var modelData: pan.perPercorso[chiave] || ({})
                width: griglia.cellWidth
                height: griglia.cellHeight
                readonly property bool scelta: !!pan.selezione[modelData.path]
                readonly property bool immagine: Core.opzSi("thumbnails") && pan.luogo === "" && !modelData.dir
                                                 && /^image\/(png|jpeg|gif|webp|bmp|svg)/.test(modelData.mime) && modelData.size < 30000000
                                                 && (!pan.lento || modelData.mime === "image/jpeg")
                Rectangle {
                    anchors { fill: parent; margins: 3 }
                    radius: 3
                    color: cella.scelta ? Core.alfa(Core.c.accent, pan.attivo ? 0.22 : 0.12)
                         : (areaCella.containsMouse ? Core.alfa(Core.c.accent, 0.07) : "transparent")
                    border.width: pan.cursore === cella.index && pan.attivo ? 1 : 0
                    border.color: Core.alfa(Core.c.accent, 0.6)
                }
                Image {
                    id: miniatura
                    visible: cella.immagine && status === Image.Ready
                    anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 6 }
                    width: pan.latoIcona; height: pan.latoIcona
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    sourceSize: Qt.size(pan.latoIcona * 2, pan.latoIcona * 2)
                    // la miniatura in cache; se manca la si chiede al motore e
                    // si riprova quando è pronta; l'SVG e ciò che il motore non
                    // sa leggere si caricano direttamente
                    readonly property string url: Core.urlMiniatura(cella.modelData, pan.latoIcona)
                    property int tentativo: 0
                    property bool diretta: cella.modelData.mime === "image/svg+xml" || (url === "" && !pan.lento)
                    source: !cella.immagine ? ""
                          : diretta ? Core.urlDi(cella.modelData.path)
                          : url + (tentativo ? "?" + tentativo : "")
                    onStatusChanged: if (status === Image.Error && cella.immagine && !diretta) {
                        if (tentativo === 0) Core.chiediMiniatura(cella.modelData.path, pan.latoIcona)
                        else diretta = !pan.lento
                    }
                    onUrlChanged: { tentativo = 0; diretta = cella.modelData.mime === "image/svg+xml" || (url === "" && !pan.lento) }
                    Connections {
                        target: Core
                        enabled: miniatura.status === Image.Error && !miniatura.diretta
                        function onMiniaturePronte(l) { if (l.indexOf(cella.modelData.path) >= 0) miniatura.tentativo++ }
                    }
                }
                Icona {
                    visible: !miniatura.visible
                    lato: pan.latoIcona
                    anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 6 }
                    source: Core.iconaDi(cella.modelData, pan.latoIcona)
                    opacity: cella.modelData.hidden ? 0.55 : 1
                }
                Text {
                    anchors { top: parent.top; topMargin: pan.latoIcona + 10; horizontalCenter: parent.horizontalCenter }
                    width: parent.width - 10
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WrapAnywhere
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    text: cella.modelData.name
                    color: cella.modelData.broken ? Core.c.critical : (cella.modelData.dir ? Core.c.accent : Core.c.text)
                    font.family: Core.griglia.nome(Core.carattere, Core.corpoPiccolo); font.pixelSize: Core.corpoPiccolo; font.hintingPreference: Core.griglia.nitido(Core.carattere, Core.corpoPiccolo); font.letterSpacing: Core.griglia.passo(Core.carattere, Core.corpoPiccolo)
                }
                MouseArea {
                    id: areaCella
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    drag.target: trascina
                    onPressed: m => pan.premuto(cella.index, m, cella)
                    onClicked: m => pan.cliccato(cella.index, m)
                    onDoubleClicked: m => { if (m.button === Qt.LeftButton && Core.opz("click") !== "single") pan.apri(cella.modelData) }
                    onReleased: pan.lasciato(trascina)
                    onWheel: w => pan.rotella(w)
                }
                DropArea {
                    anchors.fill: parent
                    enabled: cella.modelData.dir
                    keys: ["application/x-corewm-file", "text/uri-list"]
                    onEntered: cella.opacity = 0.6
                    onExited: cella.opacity = 1
                    onDropped: d => { cella.opacity = 1; pan.rilascia(d, cella.modelData.path) }
                }
            }
        }

        // barra di scorrimento (si trascina o si clicca)
        Item {
            id: barraScorri
            readonly property var v: pan.icone ? griglia : lista
            visible: v.visibleArea.heightRatio < 1
            x: (pan.aColonne ? lista.x + lista.width : parent.width) - width
            anchors { top: parent.top; bottom: parent.bottom }
            width: 10
            z: 11
            Rectangle {
                anchors.right: parent.right
                width: areaScorri.containsMouse || areaScorri.pressed ? 6 : 3
                y: barraScorri.v.visibleArea.yPosition * barraScorri.height
                height: Math.max(20, barraScorri.v.visibleArea.heightRatio * barraScorri.height)
                color: Core.alfa(Core.c.accent, areaScorri.pressed ? 0.9 : 0.5)
            }
            MouseArea {
                id: areaScorri
                anchors.fill: parent
                hoverEnabled: true
                function porta(y) {
                    const v = barraScorri.v
                    pan.portaA(v, (y / height) * v.contentHeight - v.height / 2)
                }
                onPressed: m => porta(m.y)
                onPositionChanged: m => { if (pressed) porta(m.y) }
            }
        }
        // tasti indietro/avanti del mouse
        MouseArea {
            anchors.fill: parent
            z: 10
            acceptedButtons: Qt.BackButton | Qt.ForwardButton
            onPressed: m => { pan.attivato(); if (m.button === Qt.BackButton) pan.torna(); else pan.prosegui() }
        }
        // rettangolo di selezione
        Rectangle {
            id: selRett
            visible: vuoto.rettangolo && width > 2
            color: Core.alfa(Core.c.accent, 0.12)
            border.color: Core.c.accent
            border.width: 1
        }

        // oggetto trascinato: porta i dati (interni e file:// per le altre app)
        Item {
            id: trascina
            width: 1; height: 1
            property var dati: ({})
            Drag.dragType: Drag.Automatic
            Drag.supportedActions: Qt.CopyAction | Qt.MoveAction | Qt.LinkAction
            Drag.mimeData: dati
            // l'anteprima appesa in basso a destra della punta del puntatore
            Drag.hotSpot: Qt.point(-14, -12)
            // a fine trascinamento il pulsante non torna alla MouseArea: si
            // considera lasciato prima di riportare l'oggetto all'origine,
            // altrimenti quel movimento farebbe partire un altro trascinamento
            Drag.onDragFinished: a => {
                areaTrascinamento.premuto = false
                trascina.Drag.active = false
                trascina.x = 0; trascina.y = 0
                pan.inTrascinamento = false
            }
        }
        QtObject { id: areaTrascinamento; property bool premuto: false }
        // anteprima del trascinamento: icona del primo file, quanti sono e il
        // nome; fotografata con grabToImage diventa l'icona del drag and drop
        // (la vedono anche browser e altre app, che la ricevono da ION).
        // Sta fuori dall'area visibile: si disegna solo per la foto.
        Item {
            id: anteprimaTrascina
            x: -width - 50; y: 0
            width: Math.min(260, 56 + nomeTrascina.implicitWidth + 14); height: Core.alto(52)
            property var voce: null
            property int quanti: 0
            visible: voce !== null
            Smussato {
                anchors.fill: parent
                smusso: 6
                riempimento: Core.alfa(Core.c.background, 0.92)
                linea: Core.c.accent
            }
            Icona {
                id: iconaTrascina
                x: 8; anchors.verticalCenter: parent.verticalCenter
                lato: 36
                source: anteprimaTrascina.voce ? Core.iconaDi(anteprimaTrascina.voce, 36) : ""
            }
            Text {
                id: nomeTrascina
                anchors { left: iconaTrascina.right; leftMargin: 10; right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                elide: Text.ElideMiddle
                text: anteprimaTrascina.voce ? (anteprimaTrascina.quanti > 1 ? Core.tr("ui.fm_n_elementi", anteprimaTrascina.quanti) : anteprimaTrascina.voce.name) : ""
                color: Core.c.text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
            // più file: il numero in un esagono sull'icona
            Hex {
                visible: anteprimaTrascina.quanti > 1
                x: 30; y: 2
                width: 22; height: 20
                riempimento: Core.c.accent
                Text {
                    anchors.centerIn: parent
                    text: anteprimaTrascina.quanti > 99 ? "99+" : anteprimaTrascina.quanti
                    color: Core.c.background
                    font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text"); font.weight: Font.Bold
                }
            }
        }

        Text {
            visible: pan.elenco.length === 0 && !pan.caricamento
            anchors.centerIn: parent
            width: parent.width - 40
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: pan.erroreCartella ? pan.erroreCartella
                : pan.inRicerca ? (pan.lavoroRicerca >= 0 || pan.cercaIndice ? Core.tr("ui.fm_cerco") : Core.tr("ui.fm_nessun_risultato"))
                : Core.tr("ui.fm_vuota")
            color: pan.erroreCartella ? Core.c.critical : Core.c.dim_text
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        }
        Text {
            visible: pan.caricamento
            anchors.centerIn: parent
            text: Core.tr("ui.fm_carico", pan.nomeLuogo)
            color: Core.c.accent
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        }
    }

    // --- pressioni sugli elementi: selezione, trascinamento, menu --------------------
    property bool inTrascinamento: false
    property int premutoSu: -1
    function premuto(i, m, chi) {
        pan.attivato()
        pan.forceActiveFocus()
        premutoSu = i
        const v = elenco[i]
        if (m.button === Qt.RightButton) {
            if (!selezione[v.path]) clic(i, 0)
            const p = chi.mapToItem(pan, m.x, m.y)
            menuSelezione(p.x, p.y)
            return
        }
        if (m.button === Qt.MiddleButton) {
            if (v.dir) finestra.apriNellAltro(pan, luogo, v.path)
            return
        }
        // premuto su un elemento già scelto: si trascina tutta la selezione;
        // con Ctrl (copia al rilascio) la scelta cambia solo con un clic senza
        // trascinare, in cliccato()
        ctrlSuScelto = !!selezione[v.path] && (m.modifiers & Qt.ControlModifier) && !(m.modifiers & Qt.ShiftModifier)
        if (!selezione[v.path] || (!ctrlSuScelto && (m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)))) clic(i, m.modifiers)
        else cursore = i
        const percorsi = percorsiSelezionati()
        const uri = luogo === "" ? percorsi.map(p => "file://" + encodeURI(p)).join("\r\n") : ""
        const dati = { "application/x-corewm-file": JSON.stringify({ place: luogo, paths: percorsi }) }
        if (uri) dati["text/uri-list"] = uri
        trascina.dati = dati
        const p = chi.mapToItem(area, m.x, m.y)
        trascina.x = p.x; trascina.y = p.y
        areaTrascinamento.premuto = true
        inTrascinamento = false
        pan.puntoPremuto = p
    }
    property point puntoPremuto
    Connections {
        target: trascina
        function onXChanged() { pan.forseTrascina() }
        function onYChanged() { pan.forseTrascina() }
    }
    function forseTrascina() {
        if (!areaTrascinamento.premuto || inTrascinamento) return
        if (Math.abs(trascina.x - puntoPremuto.x) + Math.abs(trascina.y - puntoPremuto.y) > 10) {
            inTrascinamento = true
            const sel = selezionate()
            anteprimaTrascina.voce = sel.length ? sel[0] : elenco[premutoSu] || null
            anteprimaTrascina.quanti = sel.length
            // si parte quando la foto dell'anteprima è pronta (un fotogramma);
            // se nel frattempo il tasto è stato lasciato, niente trascinamento
            const ok = anteprimaTrascina.grabToImage(r => {
                if (!areaTrascinamento.premuto) { inTrascinamento = false; return }
                trascina.Drag.imageSource = r.url
                trascina.Drag.active = true
            })
            if (!ok) trascina.Drag.active = true
        }
    }
    property bool ctrlSuScelto: false
    function cliccato(i, m) {
        if (m.button !== Qt.LeftButton) return
        if (ctrlSuScelto) { ctrlSuScelto = false; clic(i, m.modifiers); return }
        // clic su un elemento già scelto (senza trascinare): solo lui
        if (!(m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)) && nSelezionati > 1) clic(i, 0)
        if (Core.opz("click") === "single" && !(m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))) apri(elenco[i])
    }
    function lasciato(t) {
        areaTrascinamento.premuto = false
        if (!inTrascinamento) { t.x = 0; t.y = 0 }
    }

    function scorri(d) {
        const v = icone ? griglia : lista
        portaA(v, posizione(v) - d * 0.6)
    }
    // Scorrimento di ListView e GridView: la cima del contenuto è originY,
    // non 0 (cambia quando si tolgono o si aggiungono righe sopra quelle
    // viste). Dimenticarlo lasciava la vista vuota: righe sopra o sotto la
    // finestra con l'elenco pieno. Le posizioni qui sono dalla cima.
    function posizione(v) { return v.contentY - v.originY }
    function portaA(v, y) {
        const max = Math.max(0, v.contentHeight - v.height)
        v.contentY = v.originY + Math.max(0, Math.min(max, y))
    }
    // rettangolo di selezione: gli elementi che tocca
    function selezionaRettangolo(r, mods) {
        const s = (mods & (Qt.ControlModifier | Qt.ShiftModifier)) ? Object.assign({}, selezione) : {}
        if (icone) {
            const col = Math.max(1, Math.floor(griglia.width / griglia.cellWidth))
            for (let i = 0; i < elenco.length; i++) {
                const x = (i % col) * griglia.cellWidth, y = Math.floor(i / col) * griglia.cellHeight - pan.posizione(griglia)
                if (x < r.x + r.width && x + griglia.cellWidth > r.x && y < r.y + r.height && y + griglia.cellHeight > r.y)
                    s[elenco[i].path] = true
            }
        } else {
            if (aColonne && (r.x > lista.x + lista.width || r.x + r.width < lista.x)) { selezione = s; return }
            const h = pan.compatta ? Math.max(22, Core.corpo + 10) : Math.max(26, pan.latoIcona + 8, Core.corpo + 14)
            for (let i = 0; i < elenco.length; i++) {
                const y = i * h - pan.posizione(lista)
                if (y < r.y + r.height && y + h > r.y) s[elenco[i].path] = true
            }
        }
        selezione = s
    }
}
