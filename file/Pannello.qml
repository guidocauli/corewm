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
    property bool nascosti: Core.opzSi("nascosti")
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
    readonly property bool icone: Core.opz("vista") === "icone"
    readonly property bool compatta: Core.opz("vista") === "compatta"
    readonly property int latoIcona: icone ? Number(Core.opz("icone")) : (compatta ? 16 : Math.min(32, Math.max(16, Number(Core.opz("icone")) / 2)))
    property string ordine: Core.opz("ordine")
    property bool decrescente: Core.opzSi("decrescente")

    // --- elenco ordinato -------------------------------------------------------
    readonly property var elenco: {
        const l = (inRicerca ? risultati : voci).slice()
        const prima = Core.opzSi("cartelle_prima")
        const k = ordine, giu = decrescente ? -1 : 1
        const est = n => { const i = n.lastIndexOf("."); return i > 0 ? n.slice(i + 1).toLowerCase() : "" }
        l.sort((a, b) => {
            if (prima && a.dir !== b.dir) return a.dir ? -1 : 1
            let r = 0
            if (k === "dimensione") r = a.dimensione - b.dimensione
            else if (k === "data") r = a.modificato - b.modificato
            else if (k === "tipo") r = (a.dir ? "" : est(a.nome)).localeCompare(b.dir ? "" : est(b.nome))
            if (r === 0) r = Core.naturale(a.nome, b.nome)
            return r * giu
        })
        return l
    }
    readonly property int nSelezionati: Object.keys(selezione).length
    function selezionate() { return elenco.filter(v => selezione[v.percorso]) }
    // solo la selezione esplicita (le frecce selezionano muovendo il cursore)
    function percorsiSelezionati() { return selezionate().map(v => v.percorso) }
    readonly property string nomeCartella: nelCestino ? Core.tr("ui.fm_cestino") : (percorso.replace(/^.*\//, "") || "/")
    readonly property string nomeLuogo: luogo === "" ? Core.tr("ui.fm_questo_pc") : luogo
    readonly property bool nelCestino: luogo === "" && finestra && percorso === finestra.cartellaCestino

    // --- navigazione -----------------------------------------------------------
    function vai(nuovoLuogo, p, senzaStoria) {
        if (!senzaStoria && (percorso !== "" || luogo !== "")) {
            indietro = indietro.concat([{ luogo: luogo, percorso: percorso }]).slice(-100)
            avanti = []
        }
        esciRicerca()
        luogo = nuovoLuogo
        caricamento = true
        erroreCartella = ""
        const vecchio = percorso
        percorso = p
        const n = ++giroVai
        Core.richiesta("list", { luogo: nuovoLuogo, percorso: p, nascosti: nascosti }, d => {
            if (n !== pan.giroVai) return     // nel frattempo si è andati altrove
            pan.percorso = d.percorso
            pan.voci = d.voci
            pan.scrivibile = d.scrivibile
            pan.caricamento = false
            pan.selezione = {}
            // tornando su: il cursore sulla cartella da cui si viene
            const da = pan.elenco.findIndex(v => v.percorso === vecchio)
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
        Core.richiesta("stat", { luogo: l, percorsi: [p] }, d => {
            if (d.length && !d[0].dir) { pan.daSelezionare = d[0].percorso; pan.vai(l, d[0].percorso.replace(/\/[^\/]*$/, "") || "/", true) }
            else pan.vai(l, p, true)
        }, () => pan.vai(l, p, true))
    }
    function ricarica() {
        const sel = selezione, cur = cursore >= 0 && cursore < elenco.length ? elenco[cursore].percorso : ""
        const n = giroVai
        Core.richiesta("list", { luogo: luogo, percorso: percorso, nascosti: nascosti }, d => {
            if (n !== pan.giroVai || d.luogo !== pan.luogo || d.percorso !== pan.percorso) return
            // il nuovo elenco riparte dall'alto: si torna dove si era
            const vista = pan.icone ? griglia : lista, y = vista.contentY
            pan.voci = d.voci
            Qt.callLater(() => vista.contentY = Math.max(0, Math.min(y, vista.contentHeight - vista.height)))
            pan.scrivibile = d.scrivibile
            pan.erroreCartella = ""
            const nuova = {}
            for (const v of d.voci) if (sel[v.percorso]) nuova[v.percorso] = true
            pan.selezione = nuova
            const i = pan.elenco.findIndex(v => v.percorso === cur)
            pan.cursore = i >= 0 ? i : Math.min(pan.cursore, pan.elenco.length - 1)
            pan.scegliCreato()
        }, e => pan.erroreCartella = e)
    }
    onNascostiChanged: if (percorso !== "") ricarica()
    function su() {
        if (inRicerca) { esciRicerca(); return }
        if (percorso === "/" || percorso === "") return
        vai(luogo, percorso.replace(/\/[^\/]+\/?$/, "") || "/")
    }
    function torna() {
        if (indietro.length === 0) return
        const t = indietro[indietro.length - 1]
        avanti = avanti.concat([{ luogo: luogo, percorso: percorso }])
        indietro = indietro.slice(0, -1)
        vai(t.luogo, t.percorso, true)
    }
    function prosegui() {
        if (avanti.length === 0) return
        const t = avanti[avanti.length - 1]
        indietro = indietro.concat([{ luogo: luogo, percorso: percorso }])
        avanti = avanti.slice(0, -1)
        vai(t.luogo, t.percorso, true)
    }
    Connections {
        target: Core
        function onCambiato(l, p) { if (l === pan.luogo && p === pan.percorso && !pan.inRicerca) pan.ricarica() }
        function onTrovato(id, v) { if (id === pan.idRicerca) { pan.arrivati.push(v); versa.start() } }
        // la ricerca è finita (o annullata): non si mostra più "Cerco…"
        function onLavoriChanged() {
            if (pan.lavoroRicerca < 0) return
            const l = Core.lavori.find(x => x.id === pan.lavoroRicerca)
            if (l && l.stato !== "corso") pan.lavoroRicerca = -1
        }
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
        idRicerca = Core.richiesta("cerca", { luogo: luogo, percorso: percorso, testo: t, nascosti: nascosti },
                                   d => {
                                       const l = Core.lavori.find(x => x.id === d.lavoro)
                                       pan.lavoroRicerca = l && l.stato !== "corso" ? -1 : d.lavoro
                                   })
    }
    // i risultati arrivano uno per volta: si aggiungono a gruppi
    property var arrivati: []
    Timer {
        id: versa
        interval: 150
        onTriggered: {
            const vista = pan.icone ? griglia : lista, y = vista.contentY
            pan.risultati = pan.risultati.concat(pan.arrivati)
            pan.arrivati = []
            Qt.callLater(() => vista.contentY = Math.max(0, Math.min(y, vista.contentHeight - vista.height)))
        }
    }
    function esciRicerca() {
        arrivati = []
        versa.stop()
        if (lavoroRicerca >= 0) Core.annullaLavoro(lavoroRicerca)
        lavoroRicerca = -1
        idRicerca = -1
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
            for (let k = Math.min(da, i); k <= Math.max(da, i); k++) s[elenco[k].percorso] = true
            selezione = s
        } else if (mods & Qt.ControlModifier) {
            const s = Object.assign({}, selezione)
            if (s[v.percorso]) delete s[v.percorso]; else s[v.percorso] = true
            selezione = s
            ancora = i
        } else {
            const s = {}
            s[v.percorso] = true
            selezione = s
            ancora = i
        }
        cursore = i
    }
    function tutti() { const s = {}; for (const v of elenco) s[v.percorso] = true; selezione = s }
    function nessuno() { selezione = {} }
    function muovi(passo, mods) {
        if (elenco.length === 0) return
        const i = Math.max(0, Math.min(elenco.length - 1, (cursore < 0 ? -1 : cursore) + passo))
        if (mods & Qt.ShiftModifier) {
            const da = ancora >= 0 ? ancora : cursore
            const s = {}
            for (let k = Math.min(da, i); k <= Math.max(da, i); k++) s[elenco[k].percorso] = true
            selezione = s
        } else if (!(mods & Qt.ControlModifier)) {
            const s = {}
            s[elenco[i].percorso] = true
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
        const i = elenco.findIndex(v => v.nome.toLowerCase().indexOf(filtro) === 0)
        if (i >= 0) { clic(i, 0); mostraCursore() }
    }

    // --- operazioni ----------------------------------------------------------------
    function apri(v) {
        if (!v) return
        if (v.dir) { vai(luogo, v.percorso); return }
        Core.richiesta("apri", { luogo: luogo, percorso: v.percorso }, null, e => finestra.avviso(e))
    }
    function apriSelezionati() {
        const s = selezionate()
        if (s.length === 0 && cursore >= 0) { apri(elenco[cursore]); return }
        if (s.length === 1) { apri(s[0]); return }
        for (const v of s) if (!v.dir) apri(v)
    }
    function nuovaCartella() {
        finestra.chiedi(Core.tr("ui.fm_nuova_cartella"), Core.tr("ui.fm_nome"), Core.tr("ui.fm_nuova_cartella_nome"), nome =>
            Core.richiesta("mkdir", { luogo: luogo, cartella: percorso, nome: nome }, d => pan.selezionaDopo(d.percorso), e => finestra.avviso(e)))
    }
    function nuovoFile() {
        finestra.chiedi(Core.tr("ui.fm_nuovo_file"), Core.tr("ui.fm_nome"), Core.tr("ui.fm_nuovo_file_nome"), nome =>
            Core.richiesta("touch", { luogo: luogo, cartella: percorso, nome: nome }, d => pan.selezionaDopo(d.percorso), e => finestra.avviso(e)))
    }
    // dopo una creazione o un cambio di nome: il nuovo elemento selezionato
    property string daSelezionare: ""
    function selezionaDopo(p) { daSelezionare = p; ricarica() }
    function scegliCreato() {
        if (daSelezionare === "") return
        const i = elenco.findIndex(v => v.percorso === daSelezionare)
        if (i >= 0) { daSelezionare = ""; clic(i, 0); mostraCursore() }
    }
    function rinomina() {
        const p = percorsiSelezionati()
        if (p.length !== 1) return
        const v = elenco.find(x => x.percorso === p[0])
        finestra.chiedi(Core.tr("ui.fm_rinomina"), Core.tr("ui.fm_nome"), v.nome, nome =>
            Core.richiesta("rinomina", { luogo: luogo, percorso: v.percorso, nome: nome }, d => pan.selezionaDopo(d.percorso), e => finestra.avviso(e)), true)
    }
    function elimina(definitivo) {
        const p = percorsiSelezionati()
        if (p.length === 0) return
        // fuori da questa macchina e nel cestino stesso non c'è cestino
        const cestino = !definitivo && luogo === "" && Core.opzSi("cestino") && !nelCestino
        const fai = () => Core.richiesta("elimina", { luogo: luogo, percorsi: p, cestino: cestino }, null, e => finestra.avviso(e))
        const nome = p.length === 1 ? p[0].replace(/^.*\//, "") : Core.trN("ui.fm_n_elementi", p.length)
        if (cestino && !Core.opzSi("conferma")) { fai(); return }
        finestra.conferma(cestino ? Core.tr("ui.fm_nel_cestino") : Core.tr("ui.fm_elimina_definitivo"),
                          cestino ? Core.tr("ui.fm_nel_cestino_testo", nome) : Core.tr("ui.fm_elimina_testo", nome),
                          cestino ? Core.tr("ui.fm_nel_cestino") : Core.tr("ui.fm_elimina"), !cestino, fai)
    }
    function copia(taglia) {
        const p = percorsiSelezionati()
        if (p.length > 0) Core.metti(taglia ? "taglia" : "copia", luogo, p)
    }
    // incolla: dagli appunti di Core:File o, se vuoti, da quelli di sistema (file://)
    function incolla(cartella) {
        const dir = cartella || percorso
        const a = Core.appunti
        if (a) {
            trasferisci(a.luogo, a.percorsi, luogo, dir, a.op === "taglia")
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
        Core.richiesta("conflitti", { luogo: daLuogo, percorsi: percorsi, a_luogo: aLuogo, cartella: dir }, l => {
            const fai = c => Core.richiesta(sposta ? "sposta" : "copia",
                { luogo: daLuogo, percorsi: percorsi, a_luogo: aLuogo, cartella: dir, conflitto: c }, null, e => finestra.avviso(e))
            if (l.length === 0) fai("rinomina")
            else finestra.conflitti(l, fai)
        }, e => finestra.avviso(e))
    }
    function collega(cartella) {
        const a = Core.appunti
        const p = a ? a.percorsi : percorsiSelezionati()
        if (a && a.luogo !== luogo) { finestra.avviso(Core.tr("ui.fm_collega_altro_luogo")); return }
        Core.richiesta("collega", { luogo: luogo, percorsi: p, cartella: cartella || percorso }, null, e => finestra.avviso(e))
    }
    function copiaPercorso() {
        const p = percorsiSelezionati()
        const testo = (p.length ? p : [percorso]).map(x => luogo === "" ? x : luogo + ":" + x).join("\n")
        Core.copiaTesto(testo)
    }
    function terminaleQui(dir) { Core.richiesta("terminale", { luogo: luogo, percorso: dir || percorso }, null, e => finestra.avviso(e)) }
    function ripristina() {
        Core.richiesta("ripristina", { percorsi: percorsiSelezionati() }, null, e => finestra.avviso(e))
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
        case Qt.Key_Right: if (alt) prosegui(); else if (icone) muovi(1, e.modifiers); else fatto = false; break
        case Qt.Key_Left: if (alt) torna(); else if (icone) muovi(-1, e.modifiers); else fatto = false; break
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
                const s = Object.assign({}, selezione), p = elenco[cursore].percorso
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
            case Qt.Key_H: Core.salvaConfig("file.nascosti", nascosti ? "false" : "true"); break
            case Qt.Key_N: if (shift) nuovoFile(); else nuovaCartella(); break
            case Qt.Key_R: ricarica(); break
            default: fatto = false
            }
        }
        if (!fatto && !ctrl && !alt && e.text.length === 1 && e.text >= " ") { digita(e.text); fatto = true }
        e.accepted = fatto
    }

    // --- menu ------------------------------------------------------------------------
    function menuSelezione(x, y) {
        const s = percorsiSelezionati()
        if (s.length === 0) { menuCartella(x, y); return }
        const vs = elenco.filter(v => s.indexOf(v.percorso) >= 0)
        const uno = vs.length === 1 ? vs[0] : null
        const voci = []
        if (uno) voci.push({ testo: uno.dir ? Core.tr("ui.fm_apri") : Core.tr("ui.fm_apri"), azione: () => pan.apri(uno), accento: true })
        if (uno && uno.dir) {
            voci.push({ testo: Core.tr("ui.fm_apri_altro_pannello"), azione: () => finestra.apriNellAltro(pan, pan.luogo, uno.percorso) })
            voci.push({ testo: Core.tr("ui.fm_terminale_qui"), azione: () => pan.terminaleQui(uno.percorso) })
        }
        if (uno && !uno.dir) voci.push({ testo: Core.tr("ui.fm_apri_con"), sotto: true, azione: () => finestra.apriCon(pan, uno, x, y) })
        voci.push({ separatore: true })
        if (nelCestino) voci.push({ testo: Core.tr("ui.fm_ripristina"), azione: () => pan.ripristina() })
        if (!nelCestino) voci.push({ testo: Core.tr("ui.fm_taglia"), tasti: "Ctrl+X", azione: () => pan.copia(true) })
        voci.push({ testo: Core.tr("ui.fm_copia"), tasti: "Ctrl+C", azione: () => pan.copia(false) })
        if (finestra.doppio) {
            voci.push({ testo: Core.tr("ui.fm_copia_altro"), tasti: "F5", azione: () => finestra.versoAltro(pan, false) })
            voci.push({ testo: Core.tr("ui.fm_sposta_altro"), tasti: "F6", azione: () => finestra.versoAltro(pan, true) })
        }
        if (uno && uno.dir && Core.appunti && !nelCestino) voci.push({ testo: Core.tr("ui.fm_incolla_dentro"), azione: () => pan.incolla(uno.percorso) })
        if (!nelCestino) voci.push({ testo: Core.tr("ui.fm_crea_collegamento"), azione: () => pan.collegaSelezionati() })
        voci.push({ testo: Core.tr("ui.fm_copia_percorso"), tasti: "Ctrl+Shift+C", azione: () => pan.copiaPercorso() })
        voci.push({ separatore: true })
        if (uno && !nelCestino) voci.push({ testo: Core.tr("ui.fm_rinomina"), tasti: "F2", azione: () => pan.rinomina() })
        if (luogo === "" && !nelCestino && Core.opzSi("cestino"))
            voci.push({ testo: Core.tr("ui.fm_nel_cestino"), tasti: "Canc", azione: () => pan.elimina(false), pericolo: true })
        voci.push({ testo: Core.tr("ui.fm_elimina"), tasti: luogo === "" ? "Shift+Canc" : "Canc", azione: () => pan.elimina(true), pericolo: true })
        voci.push({ separatore: true })
        voci.push({ testo: Core.tr("ui.fm_proprieta"), tasti: "Alt+Invio", azione: () => finestra.proprieta(pan, vs) })
        finestra.menu(voci, x, y)
    }
    function collegaSelezionati() {
        Core.richiesta("collega", { luogo: luogo, percorsi: percorsiSelezionati(), cartella: percorso }, null, e => finestra.avviso(e))
    }
    function menuCartella(x, y) {
        const voci = [
            { testo: Core.tr("ui.fm_nuova_cartella"), tasti: "Ctrl+N", azione: () => pan.nuovaCartella() },
            { testo: Core.tr("ui.fm_nuovo_file"), tasti: "Ctrl+Shift+N", azione: () => pan.nuovoFile() },
            { separatore: true },
            { testo: Core.tr("ui.fm_incolla"), tasti: "Ctrl+V", azione: () => pan.incolla(), disattivo: false },
            { testo: Core.tr("ui.fm_incolla_collegamento"), azione: () => pan.collega(), disattivo: !Core.appunti },
            { separatore: true },
            { testo: Core.tr("ui.fm_seleziona_tutto"), tasti: "Ctrl+A", azione: () => pan.tutti() },
            { testo: nascosti ? Core.tr("ui.fm_nascondi_nascosti") : Core.tr("ui.fm_mostra_nascosti"), tasti: "Ctrl+H",
              azione: () => Core.salvaConfig("file.nascosti", pan.nascosti ? "false" : "true") },
            { testo: Core.tr("ui.fm_terminale_qui"), tasti: "F4", azione: () => pan.terminaleQui() },
            { testo: Core.tr("ui.fm_copia_percorso"), azione: () => Core.copiaTesto(pan.luogo === "" ? pan.percorso : pan.luogo + ":" + pan.percorso) }
        ]
        if (luogo === "") voci.push({ testo: Core.tr("ui.fm_segnalibro"), azione: () => finestra.segnalibro(pan.percorso) })
        if (nelCestino) voci.push({ separatore: true }, { testo: Core.tr("ui.fm_svuota_cestino"), pericolo: true, azione: () => finestra.svuotaCestino() })
        voci.push({ separatore: true }, { testo: Core.tr("ui.fm_proprieta"), azione: () => finestra.proprieta(pan, [{ nome: pan.percorso.replace(/^.*\//, "") || "/", percorso: pan.percorso, dir: true, tipo: "dir" }]) })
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
        color: Core.c.superficie
        border.width: 1
        border.color: pan.attivo ? Core.alfa(Core.c.accento, 0.8) : Core.c.lineaInattiva
    }

    // --- testata: luogo, navigazione, percorso -----------------------------------------
    Row {
        id: testa
        x: 6; y: 6
        width: parent.width - 12
        height: 30
        spacing: 4
        Pulsante {
            id: bottoneLuogo
            implicitHeight: 30; dimensione: 12
            implicitWidth: pan.stretto ? 40 : Math.min(170, pan.width * 0.3, Math.max(80, misuraLuogo.advanceWidth + 40))
            accento: pan.luogo !== ""
            testo: (pan.luogo === "" ? "⌂" : "⇄") + (pan.stretto ? "" : " " + pan.nomeLuogo)
            onPremuto: finestra.menuLuoghi(pan, bottoneLuogo)
            TextMetrics { id: misuraLuogo; font.pixelSize: 12; font.family: Core.fontTitoli; text: "⇄ " + pan.nomeLuogo }
        }
        Pulsante { visible: !pan.stretto; implicitHeight: 30; implicitWidth: 30; dimensione: 13; testo: "‹"; onPremuto: pan.torna(); opacity: pan.indietro.length ? 1 : 0.4 }
        Pulsante { visible: !pan.stretto; implicitHeight: 30; implicitWidth: 30; dimensione: 13; testo: "›"; onPremuto: pan.prosegui(); opacity: pan.avanti.length ? 1 : 0.4 }
        Pulsante { implicitHeight: 30; implicitWidth: 30; dimensione: 13; testo: "↑"; onPremuto: pan.su() }
        Pulsante { visible: !pan.stretto; implicitHeight: 30; implicitWidth: 30; dimensione: 13; testo: "⟳"; onPremuto: pan.ricarica() }
        // percorso: pezzi cliccabili, o un campo (Ctrl+L o clic sul vuoto)
        Smussato {
            id: barraPercorso
            width: testa.width - x
            height: 30; smusso: 6
            riempimento: Core.c.fondo
            linea: campoPercorso.activeFocus ? Core.c.accento : Core.c.lineaInattiva
            property bool modifica: false
            TextInput {
                id: campoPercorso
                visible: barraPercorso.modifica
                anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                verticalAlignment: TextInput.AlignVCenter
                color: Core.c.testo
                font.family: Core.fontMono; font.pixelSize: 12
                selectByMouse: true
                clip: true
                Keys.onReturnPressed: { barraPercorso.modifica = false; pan.vai(pan.luogo, text.trim()); pan.forceActiveFocus() }
                Keys.onEscapePressed: { barraPercorso.modifica = false; pan.forceActiveFocus() }
                onActiveFocusChanged: if (!activeFocus) barraPercorso.modifica = false
            }
            Flickable {
                visible: !barraPercorso.modifica
                anchors { fill: parent; leftMargin: 4; rightMargin: 4 }
                contentWidth: pezzi.width
                contentX: Math.max(0, pezzi.width - width)
                clip: true
                interactive: pezzi.width > width
                MouseArea {
                    width: Math.max(parent.width, pezzi.width); height: parent.height
                    onClicked: pan.modificaPercorso()
                }
                Row {
                    id: pezzi
                    height: parent.height
                    Repeater {
                        model: {
                            const p = pan.inRicerca ? [] : pan.percorso.split("/").filter(x => x !== "")
                            const l = [{ nome: "/", percorso: "/" }]
                            let acc = ""
                            for (const x of p) { acc += "/" + x; l.push({ nome: x, percorso: acc }) }
                            if (pan.nelCestino) return [{ nome: pan.nomeCartella, percorso: pan.percorso }]
                            return l
                        }
                        Text {
                            required property var modelData
                            required property int index
                            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                            text: (index > 1 ? " › " : (index === 1 ? "" : "")) + modelData.nome + (index === 0 ? " " : "")
                            color: modelData.percorso === pan.percorso ? Core.c.accento : Core.c.testo
                            font.family: Core.fontMono; font.pixelSize: 12
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: pan.vai(pan.luogo, parent.modelData.percorso)
                            }
                            DropArea {
                                anchors.fill: parent
                                onDropped: d => pan.rilascia(d, parent.modelData.percorso)
                            }
                        }
                    }
                    Text {
                        visible: pan.inRicerca
                        anchors.verticalCenter: parent.verticalCenter
                        text: Core.tr("ui.fm_risultati", pan.testoRicerca, pan.percorso)
                        color: Core.c.accento
                        font.family: Core.fontMono; font.pixelSize: 12
                    }
                }
            }
        }
    }
    function modificaPercorso() {
        campoPercorso.text = pan.percorso
        barraPercorso.modifica = true
        campoPercorso.forceActiveFocus()
        campoPercorso.selectAll()
    }

    // --- intestazione delle colonne ------------------------------------------------------
    readonly property var colonne: {
        const l = [{ id: "nome", chiave: "ui.fm_col_nome", larg: 0 }]
        if (Core.opzSi("col_dimensione")) l.push({ id: "dimensione", chiave: "ui.fm_col_dimensione", larg: 90 })
        if (Core.opzSi("col_tipo")) l.push({ id: "tipo", chiave: "ui.fm_col_tipo", larg: 140 })
        if (Core.opzSi("col_data")) l.push({ id: "data", chiave: "ui.fm_col_data", larg: 130 })
        if (Core.opzSi("col_permessi")) l.push({ id: "permessi", chiave: "ui.fm_col_permessi", larg: 96 })
        if (Core.opzSi("col_proprietario")) l.push({ id: "proprietario", chiave: "ui.fm_col_proprietario", larg: 120 })
        if (pan.inRicerca) l.splice(1, 0, { id: "cartella", chiave: "ui.fm_col_cartella", larg: 200 })
        // le colonne che non ci stanno spariscono, da destra (il nome resta)
        while (l.length > 1 && l.reduce((s, c) => s + c.larg, 0) > pan.width - 170) l.pop()
        return l
    }
    readonly property int largFisse: colonne.reduce((s, c) => s + c.larg, 0)
    Row {
        id: intestazione
        visible: !pan.icone
        x: 6; y: testa.y + testa.height + 6
        width: parent.width - 12
        height: visible ? 22 : 0
        Repeater {
            model: pan.colonne
            Item {
                required property var modelData
                width: modelData.larg || Math.max(120, intestazione.width - pan.largFisse)
                height: 22
                Text {
                    x: modelData.id === "nome" ? pan.latoIcona + 14 : 6
                    anchors.verticalCenter: parent.verticalCenter
                    text: Core.tr(parent.modelData.chiave).toUpperCase()
                          + (pan.ordine === parent.modelData.id || (parent.modelData.id === "data" && pan.ordine === "data") ? (pan.decrescente ? " ▾" : " ▴") : "")
                    color: pan.ordine === parent.modelData.id ? Core.c.accento : Core.c.testoTenue
                    font.family: Core.fontTitoli; font.pixelSize: 10; font.letterSpacing: 2
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const id = parent.modelData.id
                        if (["nome", "dimensione", "data", "tipo"].indexOf(id) < 0) return
                        if (pan.ordine === id) Core.salvaConfig("file.decrescente", pan.decrescente ? "false" : "true")
                        else Core.salvaConfig("file.ordine", id)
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
            onWheel: w => pan.scorri(w.angleDelta.y || w.pixelDelta.y)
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
            anchors.fill: parent
            model: pan.icone ? [] : pan.elenco
            boundsBehavior: Flickable.StopAtBounds
            interactive: false
            cacheBuffer: 400
            delegate: Item {
                id: riga
                required property var modelData
                required property int index
                width: lista.width
                height: pan.compatta ? 22 : Math.max(26, pan.latoIcona + 8)
                readonly property bool scelta: !!pan.selezione[modelData.percorso]
                Rectangle {
                    anchors.fill: parent
                    color: riga.scelta ? Core.alfa(Core.c.accento, pan.attivo ? 0.22 : 0.12)
                         : (areaRiga.containsMouse ? Core.alfa(Core.c.accento, 0.07) : (riga.index % 2 ? Core.alfa(Core.c.testo, 0.02) : "transparent"))
                    border.width: pan.cursore === riga.index && pan.attivo ? 1 : 0
                    border.color: Core.alfa(Core.c.accento, 0.6)
                }
                Row {
                    anchors.fill: parent
                    Repeater {
                        model: pan.colonne
                        Item {
                            required property var modelData
                            width: modelData.larg || Math.max(120, riga.width - pan.largFisse)
                            height: riga.height
                            Row {
                                visible: parent.modelData.id === "nome"
                                x: 6; spacing: 8
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 10
                                Icona {
                                    lato: pan.latoIcona
                                    anchors.verticalCenter: parent.verticalCenter
                                    source: Core.iconaDi(riga.modelData, pan.latoIcona)
                                    opacity: riga.modelData.nascosto ? 0.55 : 1
                                }
                                Text {
                                    width: parent.width - pan.latoIcona - 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    elide: Text.ElideMiddle
                                    text: riga.modelData.nome + (riga.modelData.tipo === "link" ? "  →" : "")
                                    color: riga.modelData.rotto ? Core.c.critico : (riga.modelData.dir ? Core.c.accento : (riga.modelData.nascosto ? Core.c.testoTenue : Core.c.testo))
                                    font.family: Core.fontMono; font.pixelSize: 12
                                }
                            }
                            Text {
                                visible: parent.modelData.id !== "nome"
                                x: 6; width: parent.width - 10
                                anchors.verticalCenter: parent.verticalCenter
                                elide: parent.modelData.id === "cartella" ? Text.ElideLeft : Text.ElideRight
                                horizontalAlignment: parent.modelData.id === "dimensione" ? Text.AlignRight : Text.AlignLeft
                                rightPadding: parent.modelData.id === "dimensione" ? 10 : 0
                                text: {
                                    const v = riga.modelData
                                    switch (parent.modelData.id) {
                                    case "dimensione": return v.dir ? "" : Core.misura(v.dimensione)
                                    case "data": return Core.data(v.modificato)
                                    case "permessi": return v.permessi
                                    case "proprietario": return v.proprietario + ":" + v.gruppo
                                    case "tipo": return v.dir ? Core.tr("ui.fm_cartella") : v.mime
                                    case "cartella": return v.percorso.replace(/\/[^\/]*$/, "") || "/"
                                    }
                                    return ""
                                }
                                color: Core.c.testoTenue
                                font.family: Core.fontMono; font.pixelSize: 11
                            }
                        }
                    }
                }
                MouseArea {
                    id: areaRiga
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    drag.target: trascina
                    onPressed: m => pan.premuto(riga.index, m, riga)
                    onClicked: m => pan.cliccato(riga.index, m)
                    onDoubleClicked: m => { if (m.button === Qt.LeftButton && Core.opz("clic") !== "singolo") pan.apri(riga.modelData) }
                    onReleased: pan.lasciato(trascina)
                    onWheel: w => pan.scorri(w.angleDelta.y || w.pixelDelta.y)
                }
                DropArea {
                    anchors.fill: parent
                    enabled: riga.modelData.dir
                    keys: ["application/x-corewm-file", "text/uri-list"]
                    onEntered: riga.opacity = 0.6
                    onExited: riga.opacity = 1
                    onDropped: d => { riga.opacity = 1; pan.rilascia(d, riga.modelData.percorso) }
                }
            }
        }

        // --- icone ---
        GridView {
            id: griglia
            visible: pan.icone
            anchors.fill: parent
            model: pan.icone ? pan.elenco : []
            cellWidth: Math.max(96, pan.latoIcona + 56)
            cellHeight: pan.latoIcona + 50
            boundsBehavior: Flickable.StopAtBounds
            interactive: false
            cacheBuffer: 400
            delegate: Item {
                id: cella
                required property var modelData
                required property int index
                width: griglia.cellWidth
                height: griglia.cellHeight
                readonly property bool scelta: !!pan.selezione[modelData.percorso]
                readonly property bool immagine: Core.opzSi("miniature") && pan.luogo === "" && !modelData.dir
                                                 && /^image\/(png|jpeg|gif|webp|bmp|svg)/.test(modelData.mime) && modelData.dimensione < 30000000
                Rectangle {
                    anchors { fill: parent; margins: 3 }
                    radius: 3
                    color: cella.scelta ? Core.alfa(Core.c.accento, pan.attivo ? 0.22 : 0.12)
                         : (areaCella.containsMouse ? Core.alfa(Core.c.accento, 0.07) : "transparent")
                    border.width: pan.cursore === cella.index && pan.attivo ? 1 : 0
                    border.color: Core.alfa(Core.c.accento, 0.6)
                }
                Image {
                    id: miniatura
                    visible: cella.immagine && status === Image.Ready
                    anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 6 }
                    width: pan.latoIcona; height: pan.latoIcona
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    sourceSize: Qt.size(pan.latoIcona * 2, pan.latoIcona * 2)
                    source: cella.immagine ? "file://" + cella.modelData.percorso : ""
                }
                Icona {
                    visible: !miniatura.visible
                    lato: pan.latoIcona
                    anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 6 }
                    source: Core.iconaDi(cella.modelData, pan.latoIcona)
                    opacity: cella.modelData.nascosto ? 0.55 : 1
                }
                Text {
                    anchors { top: parent.top; topMargin: pan.latoIcona + 10; horizontalCenter: parent.horizontalCenter }
                    width: parent.width - 10
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WrapAnywhere
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    text: cella.modelData.nome
                    color: cella.modelData.rotto ? Core.c.critico : (cella.modelData.dir ? Core.c.accento : Core.c.testo)
                    font.family: Core.fontMono; font.pixelSize: 11
                }
                MouseArea {
                    id: areaCella
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    drag.target: trascina
                    onPressed: m => pan.premuto(cella.index, m, cella)
                    onClicked: m => pan.cliccato(cella.index, m)
                    onDoubleClicked: m => { if (m.button === Qt.LeftButton && Core.opz("clic") !== "singolo") pan.apri(cella.modelData) }
                    onReleased: pan.lasciato(trascina)
                    onWheel: w => pan.scorri(w.angleDelta.y || w.pixelDelta.y)
                }
                DropArea {
                    anchors.fill: parent
                    enabled: cella.modelData.dir
                    keys: ["application/x-corewm-file", "text/uri-list"]
                    onEntered: cella.opacity = 0.6
                    onExited: cella.opacity = 1
                    onDropped: d => { cella.opacity = 1; pan.rilascia(d, cella.modelData.percorso) }
                }
            }
        }

        // barra di scorrimento (si trascina o si clicca)
        Item {
            id: barraScorri
            readonly property var v: pan.icone ? griglia : lista
            visible: v.visibleArea.heightRatio < 1
            anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
            width: 10
            z: 11
            Rectangle {
                anchors.right: parent.right
                width: areaScorri.containsMouse || areaScorri.pressed ? 6 : 3
                y: barraScorri.v.visibleArea.yPosition * barraScorri.height
                height: Math.max(20, barraScorri.v.visibleArea.heightRatio * barraScorri.height)
                color: Core.alfa(Core.c.accento, areaScorri.pressed ? 0.9 : 0.5)
            }
            MouseArea {
                id: areaScorri
                anchors.fill: parent
                hoverEnabled: true
                function porta(y) {
                    const v = barraScorri.v
                    const max = Math.max(0, v.contentHeight - v.height)
                    v.contentY = Math.max(0, Math.min(max, (y / height) * v.contentHeight - v.height / 2))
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
            color: Core.alfa(Core.c.accento, 0.12)
            border.color: Core.c.accento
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
            Drag.onDragFinished: a => { pan.inTrascinamento = false; trascina.Drag.active = false; trascina.x = 0; trascina.y = 0 }
        }
        QtObject { id: areaTrascinamento; property bool premuto: false }

        Text {
            visible: pan.elenco.length === 0 && !pan.caricamento
            anchors.centerIn: parent
            width: parent.width - 40
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: pan.erroreCartella ? pan.erroreCartella
                : pan.inRicerca ? (pan.lavoroRicerca >= 0 ? Core.tr("ui.fm_cerco") : Core.tr("ui.fm_nessun_risultato"))
                : Core.tr("ui.fm_vuota")
            color: pan.erroreCartella ? Core.c.critico : Core.c.testoTenue
            font.family: Core.fontMono; font.pixelSize: 12
        }
        Text {
            visible: pan.caricamento
            anchors.centerIn: parent
            text: Core.tr("ui.fm_carico", pan.nomeLuogo)
            color: Core.c.accento
            font.family: Core.fontMono; font.pixelSize: 12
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
            if (!selezione[v.percorso]) clic(i, 0)
            const p = chi.mapToItem(pan, m.x, m.y)
            menuSelezione(p.x, p.y)
            return
        }
        if (m.button === Qt.MiddleButton) {
            if (v.dir) finestra.apriNellAltro(pan, luogo, v.percorso)
            return
        }
        // premuto su un elemento già scelto: si trascina tutta la selezione
        if (!selezione[v.percorso] || (m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))) clic(i, m.modifiers)
        else cursore = i
        const percorsi = percorsiSelezionati()
        const uri = luogo === "" ? percorsi.map(p => "file://" + encodeURI(p)).join("\r\n") : ""
        const dati = { "application/x-corewm-file": JSON.stringify({ luogo: luogo, percorsi: percorsi }) }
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
            trascina.Drag.active = true
        }
    }
    function cliccato(i, m) {
        if (m.button !== Qt.LeftButton) return
        // clic su un elemento già scelto (senza trascinare): solo lui
        if (!(m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)) && nSelezionati > 1) clic(i, 0)
        if (Core.opz("clic") === "singolo" && !(m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))) apri(elenco[i])
    }
    function lasciato(t) {
        areaTrascinamento.premuto = false
        if (!inTrascinamento) { t.x = 0; t.y = 0 }
    }

    function scorri(d) {
        const v = icone ? griglia : lista
        const max = Math.max(0, v.contentHeight - v.height)
        v.contentY = Math.max(0, Math.min(max, v.contentY - d * 0.6))
    }
    // rettangolo di selezione: gli elementi che tocca
    function selezionaRettangolo(r, mods) {
        const s = (mods & (Qt.ControlModifier | Qt.ShiftModifier)) ? Object.assign({}, selezione) : {}
        if (icone) {
            const col = Math.max(1, Math.floor(griglia.width / griglia.cellWidth))
            for (let i = 0; i < elenco.length; i++) {
                const x = (i % col) * griglia.cellWidth, y = Math.floor(i / col) * griglia.cellHeight - griglia.contentY
                if (x < r.x + r.width && x + griglia.cellWidth > r.x && y < r.y + r.height && y + griglia.cellHeight > r.y)
                    s[elenco[i].percorso] = true
            }
        } else {
            const h = pan.compatta ? 22 : Math.max(26, pan.latoIcona + 8)
            for (let i = 0; i < elenco.length; i++) {
                const y = i * h - lista.contentY
                if (y < r.y + r.height && y + h > r.y) s[elenco[i].percorso] = true
            }
        }
        selezione = s
    }
}
