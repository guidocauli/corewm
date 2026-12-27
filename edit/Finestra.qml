// Core:Edit — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La finestra: la barra dei menu, le schede, il testo, la barra di ricerca e
// sostituzione, l'elenco delle occorrenze, la barra di stato (riga e
// colonna, linguaggio, rientro, fine riga, codifica). Un file è locale o su
// un host (host:percorso, letto e salvato via ssh).
// Salvando si controlla che il file non sia cambiato da quando lo si è
// aperto; un file locale cambiato da fuori si ricarica da solo se non ci
// sono modifiche, altrimenti lo si dice. Un file senza permesso si apre e
// si salva come amministratore (pkexec).
// Tutto ciò che si può fare sta in «comandi»: da lì vengono le voci dei
// menu e le scorciatoie.
import QtQuick
import QtQml
import Quickshell
import "Sintassi.js" as Sintassi

Item {
    id: f
    property bool attiva: true
    property int corrente: -1
    readonly property var ed: { editori.count; giro; return corrente >= 0 ? editori.itemAt(corrente) : null }
    // giro: cambia a ogni modifica delle schede (get() non avvisa da sé)
    property int giro: 0
    readonly property var scheda: { giro; return corrente >= 0 && corrente < schede.count ? schede.get(corrente) : null }
    signal finito()
    property int _uid: 0

    ListModel { id: schede }
    Connections {
        target: schede
        function onDataChanged() { f.giro++ }
        function onRowsInserted() { f.giro++ }
        function onRowsRemoved() { f.giro++ }
        function onRowsMoved() { f.giro++ }
    }
    // uid, host, percorso ("" = nuovo), lingua, impronta, ora, eol, codifica,
    // scrivibile, esiste, admin, spazi, tab, caricato, avviso, tipoAvviso

    readonly property string titolo: {
        if (!scheda) return "Core:Edit"
        const m = ed && ed.modificato ? "• " : ""
        return m + (scheda.percorso ? Core.nomeBase(scheda.percorso) + (scheda.host ? " (" + scheda.host + ")" : "") : Core.tr("ui.ed_senza_nome")) + " — Core:Edit"
    }

    function indice(host, percorso) {
        for (let i = 0; i < schede.count; i++) { const s = schede.get(i); if (s.host === host && s.percorso === percorso) return i }
        return -1
    }
    function editore(i) { return editori.itemAt(i) }
    function schedaA(i) { return i >= 0 && i < schede.count ? schede.get(i) : null }
    function modificate() {
        let n = 0; for (let i = 0; i < schede.count; i++) if (editore(i) && editore(i).modificato) n++; return n }

    function nuova() {
        schede.append({ uid: ++_uid, host: "", percorso: "", lingua: "testo", impronta: "", ora: "", eol: "lf", codifica: "utf-8",
                        scrivibile: true, esiste: false, admin: false, spazi: Core.ui.spaces, tab: Core.ui.tab_width || 4,
                        caricato: true, avviso: "", tipoAvviso: "" })
        mostra(schede.count - 1)
    }
    // apre un file (o passa alla sua scheda)
    // dopo: si chiama con l'editor quando il testo c'è
    property var _dopo: ({})
    function apri(host, percorso, admin, dopo) {
        host = host || ""
        if (!percorso) return
        if (!host && percorso.indexOf("~/") === 0) percorso = Core.home + percorso.slice(1)
        let i = indice(host, percorso)
        if (i >= 0 && !admin) {
            mostra(i)
            if (dopo) { if (schede.get(i).caricato) dopo(editore(i)); else _dopo[schede.get(i).uid] = dopo }
            return
        }
        if (i < 0) {
            // la scheda vuota e intatta di partenza si riusa
            if (schede.count === 1 && !schede.get(0).percorso && editore(0) && editore(0).campo.length === 0 && !editore(0).modificato) schede.remove(0)
            schede.append({ uid: ++_uid, host: host, percorso: percorso, lingua: Sintassi.rileva(percorso, ""), impronta: "", ora: "", eol: "lf",
                            codifica: "utf-8", scrivibile: true, esiste: false, admin: !!admin, spazi: Core.ui.spaces,
                            tab: Core.ui.tab_width || 4, caricato: false, avviso: "", tipoAvviso: "" })
            i = schede.count - 1
        }
        if (dopo) _dopo[schede.get(i).uid] = dopo
        mostra(i)
        carica(i, false, admin)
    }
    function carica(i, tieni, admin) {
        const s = schede.get(i), uid = s.uid
        Core.leggi(s.host, s.percorso, admin, (ok, d) => {
            const j = trovaUid(uid)
            if (j < 0) return
            if (!ok) {
                if (d.code === "cancelled") { if (!schede.get(j).caricato) chiudiSubito(j); return }
                if (!schede.get(j).caricato) {
                    chiudiSubito(j)
                    errore(d.error, d.code === "permission" && !s.host ? { testo: Core.tr("ui.ed_apri_admin"), azione: () => f.apri(s.host, s.percorso, true) } : null)
                } else avvisa(j, d.error, "errore")
                return
            }
            const prima = d.text.slice(0, d.text.indexOf("\n") >= 0 ? d.text.indexOf("\n") : 200)
            const r = Core.rientro(d.text)
            const lingua = tieni ? schede.get(j).lingua : Sintassi.rileva(s.percorso, prima)
            schede.set(j, { impronta: d.hash, ora: d.mtime || "", eol: d.eol, codifica: d.encoding, scrivibile: d.writable || !!admin, esiste: d.exists,
                            admin: !!admin, caricato: true, lingua: lingua, avviso: "", tipoAvviso: "",
                            spazi: tieni ? schede.get(j).spazi : r ? r.spaces : (lingua === "go" || lingua === "make" ? false : Core.ui.spaces),
                            tab: tieni ? schede.get(j).tab : r ? r.width : (lingua === "go" ? 8 : Core.ui.tab_width || 4) })
            const e = editore(j)
            if (e) e.carica(d.text, tieni)
            const poi = _dopo[uid]
            if (poi) { delete _dopo[uid]; if (e) poi(e) }
            if (!d.exists) avvisa(j, Core.tr("ui.ed_nuovo_file"), "info")
            else if (!d.writable && !admin) avvisa(j, Core.tr("ui.ed_sola_lettura"), "solalettura")
            Core.recente(s.host, s.percorso)
            if (j === corrente) Qt.callLater(() => { if (f.ed) f.ed.prendiFuoco() })
        })
    }
    function trovaUid(uid) { for (let i = 0; i < schede.count; i++) if (schede.get(i).uid === uid) return i; return -1 }
    function avvisa(i, testo, tipo) { schede.set(i, { avviso: testo, tipoAvviso: tipo }) }
    function mostra(i) {
        corrente = Math.max(-1, Math.min(i, schede.count - 1))
        Qt.callLater(() => { if (f.ed && f.libera) f.ed.prendiFuoco() })
        mostraLinguetta()
        controllaDisco()
        salvaSessione()
    }

    // --- salvare --------------------------------------------------------------------------
    // o: { forza (senza controllo), admin, poi }
    function salva(i, o) {
        o = o || {}
        const s = schede.get(i)
        if (!s) return
        if (!s.percorso) { salvaCome(i, o.poi); return }
        const e = editore(i), uid = s.uid
        const testo = e.campo.text
        Core.scrivi(s.host, s.percorso, testo, { prima: o.forza ? "" : s.impronta, eol: s.eol, encoding: s.codifica, admin: o.admin || s.admin }, (ok, d) => {
            const j = trovaUid(uid)
            if (j < 0) return
            if (!ok) {
                if (o.fallito) o.fallito(d)
                if (d.code === "cancelled") return
                if (d.code === "changed") avvisa(j, Core.tr(s.impronta === "absent" ? "ui.ed_esiste_gia" : "ui.ed_cambiato_salvando"), "conflitto")
                else if (d.code === "permission" && !s.host && !(o.admin || s.admin)) avvisa(j, Core.tr("ui.ed_permesso_salvando"), "permesso")
                else avvisa(j, d.error, "errore")
                return
            }
            schede.set(j, { impronta: d.hash, ora: d.mtime || "", esiste: true, avviso: "", tipoAvviso: "", scrivibile: true })
            editore(j).segnaSalvato(testo)
            Core.recente(s.host, s.percorso)
            Core.avviso = Core.tr("ui.ed_salvato", Core.mostra(s.host, s.percorso))
            if (o.poi) o.poi()
        })
    }
    // dove salvare: il selettore comune, qui o su un host; se c'è già un
    // altro file si chiede prima di sostituirlo
    function _dove(i, titolo, fatto) {
        const s = schede.get(i)
        sceltaFile.hostIniziale = s.host
        Core.aggiornaHost()
        sceltaFile.apriSalva(s.percorso ? s.percorso.slice(0, s.percorso.lastIndexOf("/")) || "/" : ultimaCartella(),
                             s.percorso ? Core.nomeBase(s.percorso) : "", titolo, p => {
            const h = sceltaFile.host
            if (!p) return
            // il selettore abbrevia la home
            if (!h && p.indexOf("~/") === 0) p = Core.home + p.slice(1)
            if (h) { fatto(h, p); return }
            Core.statoFile(p, (ok, st) => {
                if (!ok) { errore(st.error, null); return }
                if (!st.exists || (!s.host && p === s.percorso)) { fatto("", p, st.exists); return }
                conferma.chiedi(Core.tr("ui.ed_esiste_titolo"), Core.tr("ui.ed_esiste_testo", Core.mostra("", p)), [
                    { testo: Core.tr("ui.ed_annulla") },
                    { testo: Core.tr("ui.ed_sovrascrivi"), pericolo: true, azione: () => fatto("", p, true) }
                ])
            })
        })
    }
    function salvaCome(i, poi) {
        if (!schede.get(i)) return
        const uid = schede.get(i).uid
        _dove(i, Core.tr("ui.ed_salva_come"), (h, p, esiste) => {
            const j = trovaUid(uid)
            if (j < 0) return
            const s = schede.get(j), vecchia = indice(h, p)
            if (vecchia >= 0 && vecchia !== j) { mostra(vecchia); Core.errore = Core.tr("ui.ed_gia_aperto"); return }
            if (h === s.host && p === s.percorso) { salva(j, { poi: poi }); return }
            // il nome cambia solo se il salvataggio riesce: altrimenti la
            // scheda resta il file di prima. Su un host non si sa se il file
            // c'è già: l'impronta «absent» lo fa dire a chi scrive.
            const vecchio = { host: s.host, percorso: s.percorso, impronta: s.impronta, ora: s.ora, esiste: s.esiste, admin: s.admin }
            schede.set(j, { host: h, percorso: p, impronta: esiste ? "" : "absent", ora: "", esiste: false, admin: false,
                            lingua: s.lingua === "testo" ? Sintassi.rileva(p, "") : s.lingua })
            salva(j, { poi: () => { if (poi) poi(); salvaSessione() }, fallito: d => {
                // il conflitto e il permesso si risolvono dalla fascia
                const k = trovaUid(uid)
                if (k >= 0 && d.code !== "changed" && d.code !== "permission") schede.set(k, vecchio)
            } })
        })
    }
    function salvaCopia(i) {
        const s = schede.get(i), e = editore(i)
        if (!s || !e) return
        const testo = e.campo.text, o = { eol: s.eol, encoding: s.codifica }
        _dove(i, Core.tr("ui.ed_salva_copia"), (h, p, esiste) => {
            if (h === s.host && p === s.percorso) { salva(trovaUid(s.uid)); return }
            Core.scrivi(h, p, testo, Object.assign({ prima: esiste ? "" : "absent" }, o), (ok, d) => {
                if (ok) Core.avviso = Core.tr("ui.ed_salvato", Core.mostra(h, p))
                else errore(d.code === "changed" ? Core.tr("ui.ed_esiste_gia") : d.error, null)
            })
        })
    }
    function ultimaCartella() {
        if (scheda && scheda.percorso && !scheda.host) return scheda.percorso.slice(0, scheda.percorso.lastIndexOf("/")) || "/"
        const r = (Core.ui.recent || []).find(x => !x.host)
        return r ? r.path.slice(0, r.path.lastIndexOf("/")) || "/" : Core.home
    }
    function salvaTutte() { for (let i = 0; i < schede.count; i++) if (editore(i).modificato && schede.get(i).percorso) salva(i) }

    // --- chiudere -------------------------------------------------------------------------
    property var chiuse: []            // le ultime schede chiuse: { host, percorso, riga }
    function chiudiSubito(i) {
        if (i < 0) return
        const s = schede.get(i), e = editore(i)
        delete _dopo[s.uid]
        if (s.percorso && s.caricato) chiuse = [{ host: s.host, percorso: s.percorso, riga: e ? e.riga : 1 }].concat(chiuse).slice(0, 20)
        schede.remove(i)
        if (corrente >= schede.count) corrente = schede.count - 1
        else if (i < corrente) corrente--
        if (corrente >= 0) mostra(corrente)
        else salvaSessione()
    }
    function riapriChiusa() {
        if (!chiuse.length) return
        const x = chiuse[0]
        chiuse = chiuse.slice(1)
        apri(x.host, x.percorso, false, e => { if (x.riga > 1) e.vaiAllaRiga(x.riga) })
    }
    // più schede insieme (uid): quelle intatte subito, per le altre si chiede
    // una volta sola
    function chiudiPiu(l) {
        const mod = []
        for (const u of l) { const i = trovaUid(u); if (i < 0) continue; if (editore(i).modificato) mod.push(u); else chiudiSubito(i) }
        if (!mod.length) return
        const conNome = mod.every(u => schede.get(trovaUid(u)).percorso)
        conferma.chiedi(Core.tr("ui.ed_chiudi_titolo"), Core.tr("ui.ed_esci_testo", mod.length), [
            { testo: Core.tr("ui.ed_annulla") },
            { testo: Core.tr("ui.ed_non_salvare"), pericolo: true, azione: () => { for (const u of mod) f.chiudiSubito(f.trovaUid(u)) } }
        ].concat(conNome ? [{ testo: Core.tr("ui.ed_salva_tutto"), accento: true, azione: () => { for (const u of mod) f.salva(f.trovaUid(u), { poi: () => f.chiudiSubito(f.trovaUid(u)) }) } }] : []))
    }
    function _uids(fn) { const l = []; for (let i = 0; i < schede.count; i++) if (fn(i)) l.push(schede.get(i).uid); return l }
    function chiudiAltre(i) { chiudiPiu(_uids(k => k !== i)) }
    function chiudiDestra(i) { chiudiPiu(_uids(k => k > i)) }
    function chiudiSinistra(i) { chiudiPiu(_uids(k => k < i)) }
    function chiudiTutte() { chiudiPiu(_uids(() => true)) }
    function sposta(da, a) {
        if (da === a || a < 0 || a >= schede.count || da < 0) return
        const u = corrente >= 0 ? schede.get(corrente).uid : 0
        schede.move(da, a, 1)
        corrente = trovaUid(u)
        mostraLinguetta()
        salvaSessione()
    }

    // --- confronto fra due schede (uid; 0 = nessuno) -------------------------------------------
    property int diffA: 0
    property int diffB: 0
    readonly property int iA: { giro; corrente; return diffA ? trovaUid(diffA) : -1 }
    readonly property int iB: { giro; corrente; return diffB ? trovaUid(diffB) : -1 }
    // si vede quando la scheda corrente è una delle due
    readonly property bool conDiff: iA >= 0 && iB >= 0 && (corrente === iA || corrente === iB)
    function confronta(a, b) { if (a === b || !a || !b) return; diffA = a; diffB = b }
    function chiudiConfronto() { diffA = 0; diffB = 0; if (ed) ed.prendiFuoco() }
    function nomeScheda(i) { const s = schedaA(i); return !s ? "" : s.percorso ? Core.mostra(s.host, s.percorso) : Core.tr("ui.ed_senza_nome") }
    function vociConfronta() {
        const u = scheda ? scheda.uid : 0, l = []
        for (let i = 0; i < schede.count; i++) if (i !== corrente) { const v = schede.get(i).uid; l.push({ testo: nomeScheda(i), azione: () => f.confronta(u, v) }) }
        return l.concat([{ separatore: true }, { testo: Core.tr("ui.ed_d_file"), azione: () => f._scegliFile(ultimaCartella(), (h, p) => f.apri(h, p, false, () => { const i = indice(h, p); if (i >= 0) f.confronta(u, schede.get(i).uid) })) }])
    }

    // --- anteprima del Markdown: solo testo, accanto, solo anteprima ---------------------------
    readonly property bool eMarkdown: !!scheda && scheda.lingua === "markdown"
    readonly property string vistaMd: eMarkdown && !conDiff ? Core.ui.md_view || "edit" : "edit"
    function impostaVista(v) { Core.salvaUi("md_view", v); if (v !== "preview" && ed) ed.prendiFuoco() }

    // --- sessione: le schede dell'ultima volta (solo i file di questo computer) -----------
    property bool sessionePronta: false
    // Core:Edit è aperto anche su un'altra console: le schede ricordate sono sue
    readonly property bool altrove: !!Quickshell.env("COREWM_EDIT_ALTROVE")
    property bool _ripresa: false
    function salvaSessione() {
        if (!sessionePronta || altrove) return
        const l = []
        let c = 0
        for (let i = 0; i < schede.count; i++) {
            const s = schede.get(i), e = editore(i)
            if (s.host || !s.percorso || s.admin) continue
            if (i === corrente) c = l.length
            l.push({ path: s.percorso, line: e ? e.riga : 1 })
        }
        // una finestra vuota aperta apposta non cancella le schede ricordate
        if (!l.length && !_ripresa) return
        if (l.length) _ripresa = true
        if (JSON.stringify(l) !== JSON.stringify(Core.ui.session)) Core.salvaUi("session", l)
        Core.salvaUi("session_current", c)
    }
    // all'avvio: file = quelli chiesti; senza, le schede dell'ultima volta
    function avvio(file, remoto, nuovo) {
        for (const x of file) { const t = x.indexOf("\t"); if (t >= 0) apri(x.slice(0, t), x.slice(t + 1)); else apri("", x) }
        if (file.length === 0) nuova()
        const poi = () => {
            const l = Core.ui.restore_session && !altrove && file.length === 0 && !remoto && !nuovo ? Core.ui.session || [] : []
            const c = Core.ui.session_current || 0
            let mancano = l.length
            sessionePronta = l.length === 0
            _ripresa = l.length > 0
            for (const x of l) Core.statoFile(x.path, (ok, st) => {
                x.c = ok && st.exists
                if (--mancano > 0) return
                // nell'ordine di prima; i file che non ci sono più si saltano
                const v = l.filter(y => y.c)
                for (const y of v) apri("", y.path, false, e => { if (y.line > 1) { const h = f.libera && f.ed === e; e.vaiAllaRiga(y.line, 1, !h) } })
                if (l[c] && l[c].c) { const i = indice("", l[c].path); if (i >= 0) mostra(i) }
                sessionePronta = true
            })
            if (remoto) apriDaHost()
        }
        if (Core.uiPronta) poi(); else _attesaUi = poi
    }
    property var _attesaUi: null
    Connections { target: Core; function onUiProntaChanged() { if (Core.uiPronta && f._attesaUi) { const p = f._attesaUi; f._attesaUi = null; p() } } }
    function chiudi(i) {
        if (i < 0 || i >= schede.count) return
        const e = editore(i)
        if (!e || !e.modificato) { chiudiSubito(i); return }
        const s = schede.get(i), uid = s.uid
        mostra(i)
        conferma.chiedi(Core.tr("ui.ed_chiudi_titolo"), Core.tr("ui.ed_chiudi_testo", s.percorso ? Core.mostra(s.host, s.percorso) : Core.tr("ui.ed_senza_nome")), [
            { testo: Core.tr("ui.ed_annulla") },
            { testo: Core.tr("ui.ed_non_salvare"), pericolo: true, azione: () => f.chiudiSubito(f.trovaUid(uid)) },
            { testo: Core.tr("ui.ed_salva"), accento: true, azione: () => f.salva(f.trovaUid(uid), { poi: () => f.chiudiSubito(f.trovaUid(uid)) }) }
        ])
    }
    // chiudere la finestra: prima le modifiche
    function esci() {
        const n = modificate()
        if (n === 0) { finito(); return }
        // «Salva tutto» se ogni file modificato ha già un nome
        let tutti = true
        for (let i = 0; i < schede.count; i++) if (editore(i).modificato && !schede.get(i).percorso) tutti = false
        conferma.chiedi(Core.tr("ui.ed_esci_titolo"), Core.tr("ui.ed_esci_testo", n), [
            { testo: Core.tr("ui.ed_annulla") },
            { testo: Core.tr("ui.ed_non_salvare"), pericolo: true, azione: () => f.finito() }
        ].concat(tutti ? [{ testo: Core.tr("ui.ed_salva_tutto"), accento: true, azione: () => f.salvaEdEsci() }] : []))
    }
    // si salva tutto; si esce solo se tutto è andato (altrimenti restano
    // le fasce con l'errore)
    function salvaEdEsci() {
        let attesi = 0
        const fatto = () => { if (--attesi === 0 && f.modificate() === 0) f.finito() }
        for (let i = 0; i < schede.count; i++) if (editore(i).modificato) { attesi++; salva(i, { poi: fatto }) }
        if (attesi === 0) finito()
    }

    // --- file cambiati da fuori -------------------------------------------------------------
    // prima la data di modifica (non si rilegge il file); se è cambiata,
    // l'impronta dice se è cambiato davvero il contenuto
    function controllaDisco() {
        const s = scheda
        if (!s || s.host || !s.percorso || !s.esiste || !s.caricato || s.tipoAvviso === "disco" || s.tipoAvviso === "cancellato") return
        const uid = s.uid, h = s.impronta, ora = s.ora
        Core.statoFile(s.percorso, (ok, st) => {
            const j = trovaUid(uid)
            if (j < 0 || !ok || schede.get(j).impronta !== h) return
            if (!st.exists) { avvisa(j, Core.tr("ui.ed_cancellato"), "cancellato"); return }
            if (st.mtime === ora) return
            Core.impronta(s.percorso, (ok2, d) => {
                const k = trovaUid(uid)
                if (k < 0 || !ok2 || schede.get(k).impronta !== h) return
                if (d.hash === h) { schede.setProperty(k, "ora", st.mtime); return }
                if (d.hash === "absent") { avvisa(k, Core.tr("ui.ed_cancellato"), "cancellato"); return }
                if (!editore(k).modificato) carica(k, true, schede.get(k).admin)
                else avvisa(k, Core.tr("ui.ed_cambiato_disco"), "disco")
            })
        })
    }
    Timer { interval: 4000; repeat: true; running: f.attiva && f.scheda !== null; onTriggered: f.controllaDisco() }
    onAttivaChanged: if (attiva) controllaDisco()

    // --- errori della finestra ---------------------------------------------------------------
    property var azioneErrore: null
    function errore(t, azione) { Core.errore = t; azioneErrore = azione }
    Timer { id: tAvviso; interval: 2500; onTriggered: Core.avviso = "" }
    Connections { target: Core; function onAvvisoChanged() { if (Core.avviso) tAvviso.restart() } }

    // --- comandi: menu e scorciatoie ----------------------------------------------------------
    // niente scorciatoie con un menu o un dialogo aperto: i tasti sono suoi
    readonly property bool libera: !menu.aperto && !sceltaFile.visible && !conferma.aperto && !scorciatoie.visible && !colonnaD.visible
    readonly property bool c1: corrente >= 0
    // t: testo; k: tasti (il primo si mostra nel menu); nelTesto: i tasti li
    // prende l'editor (Editor.tasto o il campo di testo); se: quando vale
    readonly property var comandi: ({
        nuovo: { t: "ed_nuovo", k: ["Ctrl+N"], a: () => f.nuova() },
        apri: { t: "ed_m_apri", k: ["Ctrl+O"], a: () => f.apriFile() },
        apriHost: { t: "ed_m_apri_host", k: ["Ctrl+Shift+O"], a: () => f.apriDaHost() },
        ricarica: { t: "ed_m_ricarica", k: ["F5"], se: () => f.c1 && f.scheda.esiste, a: () => f.ricaricaChiedendo() },
        salva: { t: "ed_salva", k: ["Ctrl+S"], se: () => f.c1, a: () => f.salva(f.corrente) },
        salvaCome: { t: "ed_m_salva_come", k: ["Ctrl+Shift+S"], se: () => f.c1, a: () => f.salvaCome(f.corrente) },
        salvaCopia: { t: "ed_m_salva_copia", se: () => f.c1, a: () => f.salvaCopia(f.corrente) },
        salvaTutto: { t: "ed_salva_tutto", k: ["Ctrl+Alt+S"], a: () => f.salvaTutte() },
        chiudi: { t: "ed_m_chiudi", k: ["Ctrl+W", "Ctrl+F4"], se: () => f.c1, a: () => f.chiudi(f.corrente) },
        chiudiAltre: { t: "ed_m_chiudi_altre", se: () => schede.count > 1, a: () => f.chiudiAltre(f.corrente) },
        chiudiTutte: { t: "ed_m_chiudi_tutte", k: ["Ctrl+Shift+W"], se: () => f.c1, a: () => f.chiudiTutte() },
        riapri: { t: "ed_m_riapri", k: ["Ctrl+Shift+T"], se: () => f.chiuse.length > 0, a: () => f.riapriChiusa() },
        copiaPercorso: { t: "ed_m_copia_percorso", se: () => f.c1 && f.scheda.percorso !== "", a: () => f.copiaPercorso(f.corrente) },
        cartella: { t: "ed_m_cartella", se: () => f.c1 && f.scheda.percorso !== "" && !f.scheda.host, a: () => f.apriCartella(f.corrente) },
        esci: { t: "ed_m_esci", k: ["Ctrl+Q"], a: () => f.esci() },

        annulla: { t: "ed_annulla", k: ["Ctrl+Z"], nelTesto: true, se: () => !!f.ed && f.ed.campo.canUndo, a: () => f.ed.campo.undo() },
        ripeti: { t: "ed_m_ripeti", k: ["Ctrl+Y"], nelTesto: true, se: () => !!f.ed && f.ed.campo.canRedo, a: () => f.ed.campo.redo() },
        // senza selezione valgono per la riga
        taglia: { t: "ed_m_taglia", k: ["Ctrl+X"], nelTesto: true, se: () => f.c1, a: () => f.ed.taglia() },
        copia: { t: "ed_m_copia", k: ["Ctrl+C"], nelTesto: true, se: () => f.c1, a: () => f.ed.copia() },
        incolla: { t: "ed_m_incolla", k: ["Ctrl+V"], nelTesto: true, se: () => !!f.ed && f.ed.campo.canPaste, a: () => f.ed.incolla() },
        elimina: { t: "ed_m_elimina", k: ["Canc"], nelTesto: true, se: () => f.conSelezione, a: () => f.ed.scrivi("") },
        tutto: { t: "ed_m_tutto", k: ["Ctrl+A"], nelTesto: true, se: () => f.c1, a: () => f.ed.campo.selectAll() },
        rientra: { t: "ed_m_rientra", k: ["Tab"], nelTesto: true, se: () => f.c1, a: () => f.ed.rientra(true) },
        esciRientro: { t: "ed_m_esci_rientro", k: ["Shift+Tab"], nelTesto: true, se: () => f.c1, a: () => f.ed.rientra(false) },
        commenta: { t: "ed_m_commenta", k: ["Ctrl+/"], nelTesto: true, se: () => f.c1 && !!Sintassi.commento(f.scheda.lingua), a: () => f.ed.commenta() },
        duplica: { t: "ed_m_duplica", k: ["Ctrl+D"], nelTesto: true, se: () => f.c1, a: () => f.ed.duplica() },
        cancellaRiga: { t: "ed_m_cancella_riga", k: ["Ctrl+Shift+K"], nelTesto: true, se: () => f.c1, a: () => f.ed.cancellaRiga() },
        rigaSu: { t: "ed_m_riga_su", k: ["Alt+Up"], nelTesto: true, se: () => f.c1, a: () => f.ed.spostaRighe(true) },
        rigaGiu: { t: "ed_m_riga_giu", k: ["Alt+Down"], nelTesto: true, se: () => f.c1, a: () => f.ed.spostaRighe(false) },
        unisci: { t: "ed_m_unisci", k: ["Ctrl+J"], nelTesto: true, se: () => f.c1, a: () => f.ed.unisciRighe() },
        ordina: { t: "ed_m_ordina", se: () => f.c1, a: () => f.ed.ordina("") },
        ordinaIndietro: { t: "ed_m_ordina_indietro", se: () => f.c1, a: () => f.ed.ordina("indietro") },
        ordinaNumeri: { t: "ed_m_ordina_numeri", se: () => f.c1, a: () => f.ed.ordina("numeri") },
        inverti: { t: "ed_m_inverti", se: () => f.c1, a: () => f.ed.inverti() },
        togliDoppie: { t: "ed_m_togli_doppie", se: () => f.c1, a: () => f.ed.togliDoppie() },
        togliVuote: { t: "ed_m_togli_vuote", se: () => f.c1, a: () => f.ed.togliVuote() },
        togliSpazi: { t: "ed_m_togli_spazi", se: () => f.c1, a: () => f.ed.togliSpaziFine() },
        tabInSpazi: { t: "ed_m_tab_spazi", se: () => f.c1, a: () => f.ed.tabInSpazi() },
        spaziInTab: { t: "ed_m_spazi_tab", se: () => f.c1, a: () => f.ed.spaziInTab() },
        maiuscole: { t: "ed_m_maiuscole", k: ["Ctrl+Shift+U"], nelTesto: true, se: () => f.c1, a: () => f.ed.maiuscole("su") },
        minuscole: { t: "ed_m_minuscole", k: ["Ctrl+U"], nelTesto: true, se: () => f.c1, a: () => f.ed.maiuscole("giu") },
        iniziali: { t: "ed_m_iniziali", se: () => f.c1, a: () => f.ed.maiuscole("iniziali") },
        scambia: { t: "ed_m_scambia", se: () => f.c1, a: () => f.ed.maiuscole("inverti") },
        colonna: { t: "ed_m_colonna", k: ["Alt+Shift+C"], se: () => f.c1, a: () => colonnaD.apri() },

        cerca: { t: "ed_m_cerca", k: ["Ctrl+F"], se: () => f.c1, a: () => ricerca.apri(false) },
        sostituisci: { t: "ed_m_sostituisci", k: ["Ctrl+H"], se: () => f.c1, a: () => ricerca.apri(true) },
        cercaFile: { t: "ed_m_cerca_file", k: ["Ctrl+Shift+F"], a: () => f.cercaNeiFile() },
        successiva: { t: "ed_successiva", k: ["F3"], se: () => f.c1, a: () => ricerca.trova(true) },
        precedente: { t: "ed_precedente", k: ["Shift+F3"], se: () => f.c1, a: () => ricerca.trova(false) },
        cercaSelezione: { t: "ed_m_cerca_selezione", k: ["Ctrl+F3"], se: () => f.c1, a: () => ricerca.cercaSelezione(true) },
        elencoScheda: { t: "ed_m_elenco", se: () => f.c1 && ricerca.testo !== "", a: () => f.elenca(false) },
        elencoTutte: { t: "ed_m_elenco_tutte", se: () => f.c1 && ricerca.testo !== "", a: () => f.elenca(true) },
        vaiRiga: { t: "ed_m_vai_riga", k: ["Ctrl+G", "Ctrl+L"], se: () => f.c1, a: () => vaiRiga.apri() },
        aCapo: { t: "ed_m_acapo", k: ["Alt+Z"], spunta: () => !!Core.ui.wrap, a: () => Core.salvaUi("wrap", !Core.ui.wrap) },
        anteprima: { t: "ed_m_anteprima", k: ["Ctrl+Shift+V"], se: () => f.eMarkdown && !f.conDiff, spunta: () => f.vistaMd === "split", a: () => f.impostaVista(f.vistaMd === "split" ? "edit" : "split") },
        soloAnteprima: { t: "ed_m_solo_anteprima", k: ["Ctrl+Shift+M"], se: () => f.eMarkdown && !f.conDiff, spunta: () => f.vistaMd === "preview", a: () => f.impostaVista(f.vistaMd === "preview" ? "edit" : "preview") },
        confronta: { t: "ed_m_confronta", k: ["Ctrl+Alt+D"], se: () => f.c1, a: () => { if (f.conDiff) f.chiudiConfronto(); else if (schede.count === 2) f.confronta(schede.get(0).uid, schede.get(1).uid); else menu.apri(f.vociConfronta(), 40, 80, true) } },
        diffDopo: { t: "ed_d_dopo", k: ["F8"], se: () => f.conDiff, a: () => confronto.passo(1, f.ed) },
        diffPrima: { t: "ed_d_prima", k: ["Shift+F8"], se: () => f.conDiff, a: () => confronto.passo(-1, f.ed) },
        diffDestra: { t: "ed_d_destra", k: ["Alt+Right"], se: () => f.conDiff && confronto.qui >= 0, a: () => confronto.portaQui(true) },
        diffSinistra: { t: "ed_d_sinistra", k: ["Alt+Left"], se: () => f.conDiff && confronto.qui >= 0, a: () => confronto.portaQui(false) },
        diffScambia: { t: "ed_d_scambia", se: () => f.conDiff, a: () => f.confronta(f.diffB, f.diffA) },
        diffChiudi: { t: "ed_d_chiudi", se: () => f.conDiff, a: () => f.chiudiConfronto() },
        parentesi: { t: "ed_m_parentesi", k: ["Ctrl+B"], nelTesto: true, se: () => f.c1, a: () => f.ed.vaiParentesi() },
        segna: { t: "ed_m_segna", k: ["Ctrl+F2"], se: () => f.c1, a: () => f.ed.segna(f.ed.riga) },
        segnoDopo: { t: "ed_m_segno_dopo", k: ["F2"], se: () => !!f.ed && f.ed.segnalibri.length > 0, a: () => f.ed.vaiSegnalibro(true) },
        segnoPrima: { t: "ed_m_segno_prima", k: ["Shift+F2"], se: () => !!f.ed && f.ed.segnalibri.length > 0, a: () => f.ed.vaiSegnalibro(false) },
        togliSegni: { t: "ed_m_togli_segni", se: () => !!f.ed && f.ed.segnalibri.length > 0, a: () => f.ed.segnalibri = [] },

        piu: { t: "ed_m_ingrandisci", k: ["Ctrl++", "Ctrl+="], a: () => Core.salvaUi("font_size", Math.min(40, (Core.ui.font_size || 15) + 1)) },
        meno: { t: "ed_m_riduci", k: ["Ctrl+-"], a: () => Core.salvaUi("font_size", Math.max(8, (Core.ui.font_size || 15) - 1)) },
        normale: { t: "ed_m_normale", k: ["Ctrl+0"], a: () => Core.salvaUi("font_size", 15) },
        segni: { t: "ed_m_segni", spunta: () => !!Core.ui.whitespace, a: () => Core.salvaUi("whitespace", !Core.ui.whitespace) },
        parole: { t: "ed_m_parole", spunta: () => Core.ui.highlight_word !== false, a: () => Core.salvaUi("highlight_word", Core.ui.highlight_word === false) },
        sessione: { t: "ed_m_sessione", spunta: () => Core.ui.restore_session !== false, a: () => Core.salvaUi("restore_session", Core.ui.restore_session === false) },
        schedaDopo: { t: "ed_m_scheda_dopo", k: ["Ctrl+Tab", "Ctrl+PgDown"], se: () => schede.count > 1, a: () => f.mostra((f.corrente + 1) % schede.count) },
        schedaPrima: { t: "ed_m_scheda_prima", k: ["Ctrl+Shift+Tab", "Ctrl+PgUp"], se: () => schede.count > 1, a: () => f.mostra((f.corrente + schede.count - 1) % schede.count) },
        schedaDestra: { t: "ed_m_scheda_destra", k: ["Ctrl+Shift+PgDown"], se: () => f.corrente < schede.count - 1, a: () => f.sposta(f.corrente, f.corrente + 1) },
        schedaSinistra: { t: "ed_m_scheda_sinistra", k: ["Ctrl+Shift+PgUp"], se: () => f.corrente > 0, a: () => f.sposta(f.corrente, f.corrente - 1) },

        scorciatoie: { t: "ed_m_scorciatoie", k: ["F1"], a: () => scorciatoie.visible = true }
    })
    function voce(id) {
        const c = comandi[id], v = { testo: Core.tr("ui." + c.t), tasti: c.k ? c.k[0] : "", disattivo: !!c.se && !c.se(), azione: () => f.esegui(id) }
        if (c.spunta) v.spunta = c.spunta()
        return v
    }
    function voci(l) { return l.map(x => typeof x === "string" ? (x === "-" ? { separatore: true } : voce(x)) : x) }
    function esegui(id) { const c = comandi[id]; if (c && (!c.se || c.se())) c.a() }
    readonly property bool conSelezione: !!ed && ed.campo.selectionStart !== ed.campo.selectionEnd

    readonly property var barra: [
        { testo: Core.tr("ui.ed_menu_file"), voci: () => voci(["nuovo", "apri", "apriHost",
            { testo: Core.tr("ui.ed_m_recenti"), disattivo: !(Core.ui.recent || []).length, sotto: (Core.ui.recent || []).map(x => ({ testo: Core.mostra(x.host, x.path), azione: () => f.apri(x.host, x.path) }))
                .concat([{ separatore: true }, { testo: Core.tr("ui.ed_m_svuota_recenti"), azione: () => Core.salvaUi("recent", []) }]) },
            "ricarica", "-", "salva", "salvaCome", "salvaCopia", "salvaTutto", "-", "chiudi", "chiudiAltre", "chiudiTutte", "riapri", "-", "copiaPercorso", "cartella", "-", "esci"]) },
        { testo: Core.tr("ui.ed_menu_modifica"), voci: () => voci(["annulla", "ripeti", "-", "taglia", "copia", "incolla", "elimina", "tutto", "-",
            { testo: Core.tr("ui.ed_m_righe"), disattivo: !c1, sotto: voci(["duplica", "cancellaRiga", "rigaSu", "rigaGiu", "unisci", "-", "ordina", "ordinaIndietro", "ordinaNumeri", "inverti", "-", "togliDoppie", "togliVuote"]) },
            { testo: Core.tr("ui.ed_m_lettere"), disattivo: !c1, sotto: voci(["maiuscole", "minuscole", "iniziali", "scambia"]) },
            { testo: Core.tr("ui.ed_m_spaziatura"), disattivo: !c1, sotto: voci(["togliSpazi", "tabInSpazi", "spaziInTab"]) },
            "-", "rientra", "esciRientro", "commenta", "colonna"]) },
        { testo: Core.tr("ui.ed_menu_cerca"), voci: () => voci(["cerca", "sostituisci", "cercaFile", "-", "successiva", "precedente", "cercaSelezione", "elencoScheda", "elencoTutte", "-", "vaiRiga", "parentesi", "-",
            "segna", "segnoDopo", "segnoPrima", "togliSegni"]) },
        { testo: Core.tr("ui.ed_menu_vista"), voci: () => voci(["aCapo", "segni", "parole", "-", "piu", "meno", "normale", "-", "schedaDopo", "schedaPrima", "schedaDestra", "schedaSinistra", "-", "sessione"]) },
        { testo: Core.tr("ui.ed_menu_formato"), voci: () => c1 ? voci([
            { testo: Core.tr("ui.ed_f_rientro"), sotto: rientri.map(r => ({ testo: r.text, spunta: r.id === rientroQui, azione: () => f.impostaRientro(r.id) })) }, "-"].concat(
            [["lf", "Unix (LF)"], ["crlf", "Windows (CRLF)"]].map(x => ({ testo: x[1], spunta: scheda.eol === x[0], azione: () => f.impostaEol(x[0]) })), ["-"],
            [["utf-8", "UTF-8"], ["latin1", "Latin-1"]].map(x => ({ testo: x[1], spunta: scheda.codifica === x[0], azione: () => f.impostaCodifica(x[0]) })))) : [{ testo: Core.tr("ui.ed_m_nessun_file"), disattivo: true }] },
        { testo: Core.tr("ui.ed_menu_linguaggio"), voci: () => c1 ? lingue.map(l => ({ testo: l.text, spunta: scheda.lingua === l.id, azione: () => f.impostaLingua(l.id) })) : [{ testo: Core.tr("ui.ed_m_nessun_file"), disattivo: true }] },
        { testo: Core.tr("ui.ed_menu_strumenti"), voci: () => voci(["anteprima", "soloAnteprima", "-",
            { testo: Core.tr("ui.ed_d_con"), disattivo: !c1, sotto: c1 ? vociConfronta() : [] }, "diffDopo", "diffPrima", "diffDestra", "diffSinistra", "diffScambia", "diffChiudi"]) },
        { testo: "?", voci: () => voci(["scorciatoie"]) }
    ]
    readonly property var lingue: Core.linguaggi().map(l => ({ id: l.id, text: l.id === "testo" ? Core.tr("ui.ed_testo_semplice") : l.id === "conf" ? Core.tr("ui.ed_configurazione") : l.nome }))
    readonly property var rientri: [2, 3, 4, 8].map(n => ({ id: "s" + n, text: Core.tr("ui.ed_spazi", n) })).concat([2, 4, 8].map(n => ({ id: "t" + n, text: Core.tr("ui.ed_tab_largo", n) })))
    readonly property string rientroQui: scheda ? (scheda.spazi ? "s" : "t") + scheda.tab : ""
    function impostaRientro(x) { if (corrente >= 0) schede.set(corrente, { spazi: x[0] === "s", tab: Number(x.slice(1)) }) }
    function impostaLingua(x) { if (corrente >= 0) schede.setProperty(corrente, "lingua", x) }
    // cambiare fine riga o codifica è una modifica: si salva con la nuova
    function impostaEol(x) { if (scheda && x !== scheda.eol) { schede.setProperty(corrente, "eol", x); ed.segnaDaSalvare() } }
    function impostaCodifica(x) { if (scheda && x !== scheda.codifica) { schede.setProperty(corrente, "codifica", x); ed.segnaDaSalvare() } }

    Instantiator {
        model: Object.keys(f.comandi).filter(k => f.comandi[k].k && !f.comandi[k].nelTesto)
        Shortcut {
            required property string modelData
            sequences: f.comandi[modelData].k
            enabled: f.libera
            onActivated: f.esegui(modelData)
        }
    }
    Shortcut { sequence: "F10"; enabled: f.libera; onActivated: barraMenu.attiva() }
    Instantiator {
        model: barraMenu.lettere.map((c, i) => ({ c: c, i: i })).filter(x => x.c)
        Shortcut {
            required property var modelData
            sequence: "Alt+" + modelData.c
            enabled: f.libera
            onActivated: barraMenu.apriLettera(modelData.i)
        }
    }
    Instantiator {
        model: 9
        Shortcut {
            required property int index
            sequence: "Alt+" + (index + 1)
            enabled: f.libera
            onActivated: if (index === 8) f.mostra(schede.count - 1); else if (index < schede.count) f.mostra(index)
        }
    }

    // --- azioni dei comandi --------------------------------------------------------------------
    function ricaricaChiedendo() {
        const s = scheda, uid = s.uid
        const vai = () => { const i = f.trovaUid(uid); if (i >= 0) f.carica(i, true, schede.get(i).admin) }
        if (!ed.modificato) { vai(); return }
        conferma.chiedi(Core.tr("ui.ed_m_ricarica"), Core.tr("ui.ed_ricarica_testo", Core.mostra(s.host, s.percorso)), [
            { testo: Core.tr("ui.ed_annulla") }, { testo: Core.tr("ui.ed_ricarica"), pericolo: true, azione: vai }])
    }
    function copiaPercorso(i) {
        const s = schede.get(i)
        Quickshell.clipboardText = s.host ? s.host + ":" + s.percorso : s.percorso
        Core.avviso = Core.tr("ui.ed_copiato")
    }
    function apriCartella(i) { const p = schede.get(i).percorso; Quickshell.execDetached([Core.ctl, "open", p.slice(0, p.lastIndexOf("/")) || "/"]) }
    function menuScheda(i, x, y) {
        const s = schede.get(i)
        if (!s) return
        const uid = s.uid, v = (t, a, no) => ({ testo: Core.tr("ui." + t), disattivo: !!no, azione: () => { const k = f.trovaUid(uid); if (k >= 0) a(k) } })
        menu.apri([v("ed_salva", k => f.salva(k)), v("ed_m_salva_come", k => f.salvaCome(k)), { separatore: true },
                   v("ed_m_chiudi", k => f.chiudi(k)), v("ed_m_chiudi_altre", k => f.chiudiAltre(k), schede.count < 2),
                   v("ed_m_chiudi_destra", k => f.chiudiDestra(k), i >= schede.count - 1), v("ed_m_chiudi_sinistra", k => f.chiudiSinistra(k), i === 0), { separatore: true },
                   v("ed_d_con_corrente", k => f.confronta(f.scheda.uid, schede.get(k).uid), i === corrente || corrente < 0), { separatore: true },
                   v("ed_m_copia_percorso", k => f.copiaPercorso(k), !s.percorso), v("ed_m_cartella", k => f.apriCartella(k), !s.percorso || !!s.host)], x, y)
    }
    function menuTesto(x, y) { menu.apri(voci(["annulla", "ripeti", "-", "taglia", "copia", "incolla", "elimina", "tutto", "-", "cercaSelezione", "commenta", "segna"]), x, y) }
    // taglia, copia e incolla in un campo di una riga
    property var _campoMenu: null
    function menuCampo(i, x, y) {
        _campoMenu = i
        const sel = i.selectedText !== "", v = (t, k, no, a) => ({ testo: Core.tr("ui." + t), tasti: k, disattivo: no, azione: () => { i.forceActiveFocus(); a() } })
        menu.apri([v("ed_annulla", "Ctrl+Z", !i.canUndo, () => i.undo()), { separatore: true }, v("ed_m_taglia", "Ctrl+X", !sel, () => i.cut()), v("ed_m_copia", "Ctrl+C", !sel, () => i.copy()),
                   v("ed_m_incolla", "Ctrl+V", !i.canPaste, () => i.paste()), { separatore: true }, v("ed_m_tutto", "Ctrl+A", !i.length, () => i.selectAll())], x, y)
    }
    // i pezzi di un'espressione, da inserire nel campo («|_» è il cursore)
    function menuRegex(x, y) {
        const p = (t, s) => ({ testo: t.replace("|_", "…") + "   " + Core.tr("ui.ed_x_" + s), azione: () => ricerca.inserisci(t, false) })
        menu.apri([p(".", "qualsiasi"), p("\\d", "cifra"), p("\\w", "parola"), p("\\s", "spazio"), p("\\p{L}", "lettera"), p("[|_]", "insieme"), p("[^|_]", "fuori"), { separatore: true },
                   p("^", "inizio"), p("$", "fine"), p("\\b", "confine"), { separatore: true },
                   p("*", "zero"), p("+", "uno"), p("?", "forse"), p("{2,5}", "volte"), p("*?", "pigro"), { separatore: true },
                   p("(|_)", "gruppo"), p("(?<|_>)", "nome"), p("(?:|_)", "senza"), p("\\1", "rif"), p("|", "oppure"), { separatore: true },
                   p("(?=|_)", "dopo"), p("(?!|_)", "nondopo"), p("(?<=|_)", "prima"), p("(?<!|_)", "nonprima"), { separatore: true },
                   p("(?i)", "minuscole"), p("(?s)", "punto"), p("(?x)", "commenti")], x, y)
    }
    function menuSostituto(x, y) {
        const p = (t, s) => ({ testo: t.replace("|_", "…") + "   " + Core.tr("ui.ed_x_" + s), azione: () => ricerca.inserisci(t, true) })
        menu.apri([p("$1", "s_gruppo"), p("${|_}", "s_nome"), p("$&", "s_tutto"), p("$$", "s_dollaro"), { separatore: true }, p("\\n", "s_acapo"), p("\\t", "s_tab"), { separatore: true },
                   p("\\U", "s_su"), p("\\L", "s_giu"), p("\\E", "s_basta"), p("\\u", "s_una")], x, y)
    }
    function cerca(sost, testo) { ricerca.apri(!!sost); if (testo) ricerca.scriviCerca(testo) }
    // l'elenco delle occorrenze di questa scheda o di tutte
    function elenca(tutte) {
        if (!ricerca.testo) return
        risultati.svuota()
        risultati.aperto = true
        risultati.conNuovo = ricerca.sostituzione && ricerca.aperta
        const l = tutte ? _uids(() => true) : [scheda.uid]
        let mancano = l.length, trovate = 0
        risultati.inCorso = true
        const g = risultati._giro
        for (const u of l) {
            const i = trovaUid(u), s = schede.get(i)
            const r = ricerca.richiesta(editore(i).campo.text, 5000)
            r.lines = true; r.with_groups = false
            if (!tutte && ricerca.nellaSelezione && ricerca.ambito) { r.from = ricerca.ambito[0]; r.to = Math.max(1, ricerca.ambito[1]) }
            Core.cerca(r, (ok, d) => {
                if (g !== risultati._giro) return
                if (!ok) risultati.nota = d.error
                else if (d.matches.length) { trovate += d.matches.length; risultati.aggiungi({ titolo: s.percorso ? Core.mostra(s.host, s.percorso) : Core.tr("ui.ed_senza_nome"), uid: u }, d.matches, d.truncated) }
                if (--mancano === 0) { risultati.inCorso = false; if (ok && !trovate) risultati.nota = Core.tr("ui.ed_nessuna_occorrenza") }
            })
        }
    }
    function cercaNeiFile() {
        ricerca.apri(ricerca.aperta && ricerca.sostituzione, true)
        if (!ricerca.cartella) ricerca.cartella = Core.mostra("", ultimaCartella())
    }
    function avviaNeiFile() {
        if (!ricerca.testo || !ricerca.cartella) return
        const r = ricerca.richiesta(undefined, 0)
        r.root = ricerca.cartella.trim(); r.files = ricerca.filtri; r.recursive = ricerca.sottocartelle; r.hidden = ricerca.nascosti
        risultati.cercaFile(r)
    }
    function sostituisciNeiFile(file) {
        const r = Object.assign({}, risultati.ultima, { apply: file })
        conferma.chiedi(Core.tr("ui.ed_r_sostituisci"), Core.tr("ui.ed_r_conferma", file.length), [
            { testo: Core.tr("ui.ed_annulla") },
            { testo: Core.tr("ui.ed_r_sostituisci"), pericolo: true, azione: () => {
                risultati.inCorso = true
                Core.applicaNeiFile(r, l => {
                    const fine = l.find(x => x.done), err = l.filter(x => x.error)
                    risultati.svuota()
                    risultati.aperto = false
                    if (fine) Core.avviso = Core.tr("ui.ed_r_fatto", fine.count, fine.files)
                    if (err.length) errore((err[0].path ? Core.mostra("", err[0].path) + ": " : "") + err[0].error + (err.length > 1 ? " (+" + (err.length - 1) + ")" : ""), null)
                    controllaDisco()
                })
            } }])
    }
    function vaiOccorrenza(v) {
        const vai = e => {
            // il testo può essere cambiato: allora almeno la riga
            if (e.campo.getText(v.s, v.e).indexOf(v.testo) === 0) e.scegli(v.s, v.e)
            else e.vaiAllaRiga(v.riga)
        }
        if (v.uid) { const i = trovaUid(v.uid); if (i >= 0) { mostra(i); vai(editore(i)) } }
        else apri("", v.percorso, false, vai)
    }
    function apriDaHost(h, p) {
        const s = scheda, da = h || (s && s.host) || Core.ui.last_host || ""
        const cart = p ? p.slice(0, p.lastIndexOf("/")) || "/" : s && s.host && s.host === da && s.percorso ? s.percorso.slice(0, s.percorso.lastIndexOf("/")) || "/" : da ? "~" : ultimaCartella()
        sceltaFile.hostIniziale = da
        _scegliFile(cart)
        if (!da) sceltaFile.scegliHost()
    }
    function apriFile() { _scegliFile(ultimaCartella()) }
    function _scegliFile(dir, fatto) {
        Core.aggiornaHost()
        sceltaFile.multipli = !fatto
        sceltaFile.apri(dir, Core.tr("ui.ed_apri_file"), l => {
            const h = sceltaFile.host
            if (h) Core.salvaUi("last_host", h)
            for (const p of (Array.isArray(l) ? l : [l])) if (p) (fatto || f.apri)(h, !h && p.indexOf("~/") === 0 ? Core.home + p.slice(1) : p)
        })
    }

    Rectangle { anchors.fill: parent; color: Core.c.background }

    // --- barra dei menu --------------------------------------------------------------------
    BarraMenu {
        id: barraMenu
        anchors { left: parent.left; right: parent.right; top: parent.top }
        menu: f.barra
        tendina: menu
        libero: (salvaB.visible ? salvaB.width + 12 : 0) + (visteMd.visible ? visteMd.width + 12 : 0)
        // Markdown: testo, diviso, anteprima
        Row {
            id: visteMd
            visible: f.eMarkdown && !f.conDiff
            anchors { right: salvaB.visible ? salvaB.left : parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
            spacing: 4
            Repeater {
                model: [["edit", "ui.ed_md_testo", "✎"], ["split", "ui.ed_md_diviso", "◫"], ["preview", "ui.ed_md_anteprima", "◉"]]
                Pulsante {
                    required property var modelData
                    height: Core.alto(24); implicitWidth: 34; dimensione: 12
                    testo: modelData[2]
                    accento: f.vistaMd === modelData[0]
                    Accessible.name: Core.tr(modelData[1])
                    onPuntatoChanged: f.percorsoSotto = puntato ? Core.tr(modelData[1]) : ""
                    onPremuto: f.impostaVista(modelData[0])
                }
            }
        }
        Pulsante {
            id: salvaB
            visible: !!f.ed && f.ed.modificato
            anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
            height: Core.alto(24)
            testo: Core.tr("ui.ed_salva"); dimensione: 11; accento: true
            onPremuto: f.salva(f.corrente)
        }
    }

    // --- schede ---------------------------------------------------------------------------
    function mostraLinguetta() { Qt.callLater(() => {
        const l = linguette.itemAt(corrente)
        if (!l) return
        const max = Math.max(0, flSchede.contentWidth - flSchede.width)
        if (l.x < flSchede.contentX) flSchede.contentX = l.x
        else if (l.x + l.width > flSchede.contentX + flSchede.width) flSchede.contentX = Math.min(max, l.x + l.width - flSchede.width)
        else if (flSchede.contentX > max) flSchede.contentX = max
    }) }
    Rectangle {
        id: testa
        anchors { left: parent.left; right: parent.right; top: barraMenu.bottom }
        height: Core.alto(36)
        color: Core.c.surface
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Core.c.inactive_line }
        Flickable {
            id: flSchede
            anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
            width: parent.width - nuovaB.width - 12
            contentWidth: filaSchede.width
            clip: true
            interactive: false
            WheelHandler { acceptedDevices: PointerDevice.AllDevices; onWheel: ev => flSchede.contentX = Math.max(0, Math.min(Math.max(0, flSchede.contentWidth - flSchede.width), flSchede.contentX - (ev.angleDelta.y || ev.angleDelta.x) / 2)) }
            Row {
                id: filaSchede
                height: parent.height
                Repeater {
                    id: linguette
                    model: schede
                    Item {
                        id: linguetta
                        required property int index
                        required property string percorso
                        required property string host
                        required property bool caricato
                        readonly property bool qui: index === f.corrente
                        readonly property bool cambiata: { editori.count; f.giro; const e = f.editore(index); return !!e && e.modificato }
                        width: Math.min(260, nome.implicitWidth + 58); height: testa.height
                        opacity: trascina.active ? 0.6 : 1
                        Accessible.role: Accessible.PageTab
                        Accessible.name: nome.text
                        Rectangle {
                            anchors.fill: parent
                            color: linguetta.qui ? Core.c.background : sopraL.hovered ? Core.alfa(Core.c.accent, 0.06) : "transparent"
                        }
                        Rectangle { visible: !linguetta.qui && f.conDiff && (linguetta.index === f.iA || linguetta.index === f.iB); anchors { left: parent.left; right: parent.right; top: parent.top } height: 2; color: Core.alfa(Core.c.accent, 0.4) }
                        Rectangle { visible: linguetta.qui; anchors { left: parent.left; right: parent.right; top: parent.top } height: 2; color: Core.c.accent }
                        Rectangle { anchors { right: parent.right; top: parent.top; bottom: parent.bottom; margins: 8 } width: 1; color: Core.c.inactive_line }
                        Testo {
                            id: nome
                            anchors { left: parent.left; leftMargin: 14; right: chiudiL.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                            elide: Text.ElideMiddle
                            corpo: 13
                            text: (linguetta.host ? linguetta.host + ":" : "") + (linguetta.percorso ? Core.nomeBase(linguetta.percorso) : Core.tr("ui.ed_senza_nome"))
                            color: linguetta.qui ? Core.c.text : Core.c.dim_text
                            opacity: linguetta.caricato ? 1 : 0.5
                        }
                        HoverHandler {
                            id: sopraL
                            onHoveredChanged: f.percorsoSotto = hovered && linguetta.percorso ? Core.mostra(linguetta.host, linguetta.percorso) : ""
                        }
                        // (non sul × di chiusura, che ha il suo)
                        TapHandler { acceptedButtons: Qt.LeftButton; onTapped: p => { if (p.position.x < chiudiL.x - 2) f.mostra(linguetta.index) } }
                        TapHandler { acceptedButtons: Qt.MiddleButton; onTapped: f.chiudi(linguetta.index) }
                        TapHandler { acceptedButtons: Qt.RightButton; onTapped: p => { const w = linguetta.mapToItem(f, p.position.x, p.position.y); f.menuScheda(linguetta.index, w.x, w.y) } }
                        // si trascina per cambiarle posto
                        DragHandler {
                            id: trascina
                            target: null
                            yAxis.enabled: false
                            onCentroidChanged: {
                                if (!active) return
                                const x = linguetta.mapToItem(filaSchede, centroid.position.x, 0).x
                                for (let i = 0; i < linguette.count; i++) {
                                    const l = linguette.itemAt(i)
                                    if (i === linguetta.index || x < l.x || x > l.x + l.width) continue
                                    // oltre la metà: con larghezze diverse non rimbalzano
                                    if (i > linguetta.index ? x > l.x + l.width / 2 : x < l.x + l.width / 2) f.sposta(linguetta.index, i)
                                    break
                                }
                            }
                        }
                        // ● modificata, × al passaggio
                        Item {
                            id: chiudiL
                            width: 20; height: 20
                            anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                            Rectangle {
                                anchors.centerIn: parent; width: 8; height: 8; radius: 4
                                color: Core.c.maintenance
                                visible: linguetta.cambiata && !sopraX.hovered && !sopraL.hovered
                            }
                            Text {
                                anchors.centerIn: parent
                                text: "×"; font.pixelSize: Core.px(17, "titles")
                                color: sopraX.hovered ? Core.c.critical : Core.c.dim_text
                                visible: sopraL.hovered || sopraX.hovered || (linguetta.qui && !linguetta.cambiata)
                            }
                            HoverHandler { id: sopraX }
                            TapHandler { onTapped: f.chiudi(linguetta.index) }
                        }
                    }
                }
            }
        }
        // doppio clic sullo spazio vuoto: scheda nuova
        TapHandler { onDoubleTapped: p => { if (p.position.x > filaSchede.width) f.nuova() } }
        Pulsante {
            id: nuovaB
            // accanto all'ultima scheda finché ci sta
            x: Math.min(filaSchede.width + 6, parent.width - width - 6)
            anchors.verticalCenter: parent.verticalCenter
            height: Core.alto(26); implicitWidth: 34
            testo: "+"; dimensione: 14
            Accessible.name: Core.tr("ui.ed_nuovo")
            onPremuto: f.nuova()
        }
    }
    property string percorsoSotto: ""

    // --- avviso della scheda ------------------------------------------------------------------
    Rectangle {
        id: fascia
        anchors { left: parent.left; right: parent.right; top: testa.bottom }
        readonly property string tipo: f.scheda ? f.scheda.tipoAvviso : ""
        height: tipo ? 38 : 0
        visible: tipo !== ""
        color: Core.alfa(tipo === "errore" || tipo === "conflitto" || tipo === "cancellato" ? Core.c.critical : tipo === "info" ? Core.c.accent : Core.c.maintenance, 0.14)
        Text {
            anchors { left: parent.left; leftMargin: 14; right: bottoniFascia.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
            text: f.scheda ? f.scheda.avviso : ""
            elide: Text.ElideRight
            color: Core.c.text; font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
        }
        Row {
            id: bottoniFascia
            anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
            spacing: 6
            Pulsante {
                visible: fascia.tipo === "conflitto" || fascia.tipo === "disco" || fascia.tipo === "errore" && !!f.scheda && f.scheda.esiste
                testo: Core.tr("ui.ed_ricarica"); dimensione: 12
                onPremuto: f.carica(f.corrente, true, f.scheda.admin)
            }
            Pulsante {
                visible: fascia.tipo === "conflitto" || fascia.tipo === "cancellato"
                testo: Core.tr(fascia.tipo === "cancellato" ? "ui.ed_ricrea" : "ui.ed_sovrascrivi"); dimensione: 12; colore: Core.c.critical; accento: true
                onPremuto: f.salva(f.corrente, { forza: true })
            }
            Pulsante {
                visible: fascia.tipo === "disco"
                testo: Core.tr("ui.ed_tieni_mie"); dimensione: 12
                // si tiene il testo dell'editor: il prossimo salvataggio chiederà
                onPremuto: f.avvisa(f.corrente, "", "")
            }
            Pulsante {
                visible: fascia.tipo === "permesso" || fascia.tipo === "solalettura" && !!f.scheda && !f.scheda.host
                testo: Core.tr(fascia.tipo === "permesso" ? "ui.ed_salva_admin" : "ui.ed_riapri_admin"); dimensione: 12; accento: true
                onPremuto: fascia.tipo === "permesso" ? f.salva(f.corrente, { admin: true }) : f.apri(f.scheda.host, f.scheda.percorso, true)
            }
            Pulsante {
                visible: fascia.tipo !== "conflitto" && fascia.tipo !== "disco"
                testo: "×"; dimensione: 13
                onPremuto: f.avvisa(f.corrente, "", "")
            }
        }
    }

    // --- i testi ------------------------------------------------------------------------------
    Item {
        id: area
        anchors { left: parent.left; right: parent.right; top: fascia.bottom; bottom: risultati.top }
        Repeater {
            id: editori
            model: schede
            Editor {
                id: edt
                required property int index
                required property var model
                readonly property bool sinistro: f.conDiff && index === f.iA
                readonly property bool destro: f.conDiff && index === f.iB
                x: destro ? area.xB : 0
                y: f.conDiff ? confronto.altaTesta : 0
                width: sinistro ? area.xM : destro ? area.width - area.xB : f.vistaMd === "split" ? area.xSplit : area.width
                height: area.height - y
                visible: index === f.corrente ? f.vistaMd !== "preview" : sinistro || destro
                lingua: model.lingua
                tab: model.tab
                spazi: model.spazi
                sola: !model.caricato
                onMenuChiesto: (x, y) => { const p = mapToItem(f, x, y); f.menuTesto(p.x, p.y) }
                // nel confronto la scheda corrente è quella in cui si scrive
                onPreso: if (index !== f.corrente && visible) f.corrente = index
            }
        }
        readonly property real xM: Math.round((width - confronto.largoMezzo) / 2)
        readonly property real xB: xM + confronto.largoMezzo
        property real divisione: Core.ui.split || 0.5
        readonly property real xSplit: Math.round(width * divisione)
        Confronto {
            id: confronto
            anchors.fill: parent
            visible: f.conDiff
            finestra: f
            xMezzo: area.xM
            edA: f.conDiff ? f.editore(f.iA) : null
            edB: f.conDiff ? f.editore(f.iB) : null
            nomeA: f.conDiff ? f.nomeScheda(f.iA) : ""
            nomeB: f.conDiff ? f.nomeScheda(f.iB) : ""
            onScambia: f.confronta(f.diffB, f.diffA)
            onChiudi: f.chiudiConfronto()
        }
        Anteprima {
            id: anteprima
            x: f.vistaMd === "split" ? area.xSplit + 1 : 0
            width: area.width - x; height: parent.height
            visible: f.vistaMd !== "edit"
            insieme: f.vistaMd === "split"
            ed: f.vistaMd !== "edit" ? f.ed : null
            percorso: f.vistaMd !== "edit" && !f.scheda.host ? f.scheda.percorso : ""
            onApriFile: p => f.apri("", p)
        }
        Rectangle { visible: f.vistaMd === "split"; x: area.xSplit; width: 1; height: parent.height; color: Core.c.inactive_line }
        MouseArea {
            visible: f.vistaMd === "split"
            x: area.xSplit - 3; width: 7; height: parent.height
            cursorShape: Qt.SizeHorCursor
            preventStealing: true
            onPositionChanged: m => { if (pressed) area.divisione = Math.max(0.2, Math.min(0.8, mapToItem(area, m.x, 0).x / area.width)) }
            onReleased: Core.salvaUi("split", Math.round(area.divisione * 100) / 100)
            onDoubleClicked: { area.divisione = 0.5; Core.salvaUi("split", 0.5) }
        }
        // nessuna scheda: i recenti
        Column {
            visible: schede.count === 0
            anchors.centerIn: parent
            width: Math.min(560, parent.width - 40)
            spacing: 10
            Text { text: "Core:Edit"; color: Core.c.accent; font.family: Core.car(22, "titles"); font.pixelSize: Core.px(22, "titles"); font.hintingPreference: Core.nitido(22, "titles"); font.letterSpacing: Core.passo(22, "titles", "", 2) }
            Row {
                spacing: 8
                Pulsante { testo: Core.tr("ui.ed_nuovo"); dimensione: 13; onPremuto: f.nuova() }
                Pulsante { testo: Core.tr("ui.ed_apri"); dimensione: 13; accento: true; onPremuto: f.apriFile() }
                Pulsante { testo: Core.tr("ui.ed_apri_host"); dimensione: 13; onPremuto: dialogoHost.apri("", "") }
            }
            Item { width: 1; height: 8 }
            Text { visible: (Core.ui.recent || []).length > 0; text: Core.tr("ui.ed_recenti"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 1.5) }
            Repeater {
                model: (Core.ui.recent || []).slice(0, 12)
                Text {
                    required property var modelData
                    width: parent.width
                    elide: Text.ElideMiddle
                    text: Core.mostra(modelData.host, modelData.path)
                    color: sopraR.hovered ? Core.c.accent : Core.c.text
                    font.family: Core.car(14, "text"); font.pixelSize: Core.px(14, "text"); font.hintingPreference: Core.nitido(14, "text"); font.letterSpacing: Core.passo(14, "text")
                    HoverHandler { id: sopraR; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: f.apri(modelData.host, modelData.path) }
                }
            }
        }
    }

    // --- cerca e sostituisci, elenco delle occorrenze -----------------------------------------
    Risultati {
        id: risultati
        anchors { left: parent.left; right: parent.right; bottom: ricerca.top }
        onScelto: v => f.vaiOccorrenza(v)
        onSostituisci: l => f.sostituisciNeiFile(l)
        onChiuso: if (f.ed) f.ed.prendiFuoco()
    }
    Ricerca {
        id: ricerca
        anchors { left: parent.left; right: parent.right; bottom: stato.top }
        finestra: f
        ed: f.ed
        onElenco: tutte => f.elenca(tutte)
        onCercaNeiFile: f.avviaNeiFile()
        onSceltaCartella: {
            sceltaFile.multipli = false
            sceltaFile.conHost = false
            sceltaFile.apriCartella(cartella || Core.home, Core.tr("ui.ed_f_scegli"), p => { if (p) ricerca.cartella = p })
        }
    }

    // --- barra di stato ------------------------------------------------------------------------
    Rectangle {
        id: stato
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Core.alto(32)
        color: Core.c.surface
        Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: Core.c.inactive_line }
        Text {
            anchors { left: parent.left; leftMargin: 12; right: destra.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
            elide: Text.ElideMiddle
            text: Core.errore ? Core.errore : Core.avviso ? Core.avviso : f.percorsoSotto ? f.percorsoSotto : confronto.aiuto ? confronto.aiuto : f.scheda && f.scheda.percorso ? Core.mostra(f.scheda.host, f.scheda.percorso) + (f.scheda.admin ? "  [root]" : "") : ""
            color: Core.errore ? Core.c.critical : Core.avviso ? Core.c.accent : Core.c.dim_text
            font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
            TapHandler { onTapped: { if (f.azioneErrore) { const a = f.azioneErrore; f.azioneErrore = null; Core.errore = ""; a.azione() } else Core.errore = "" } }
        }
        Row {
            id: destra
            anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
            spacing: 14
            visible: f.scheda !== null
            Pulsante {
                visible: !!f.azioneErrore && Core.errore !== ""
                anchors.verticalCenter: parent.verticalCenter
                testo: f.azioneErrore ? f.azioneErrore.testo : ""; dimensione: 11; accento: true
                onPremuto: { const a = f.azioneErrore; f.azioneErrore = null; Core.errore = ""; a.azione() }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: f.ed ? Core.tr("ui.ed_riga_col", f.ed.riga, f.ed.colonna) + (f.ed.campo.selectedText ? "  (" + f.ed.campo.selectedText.length + ")" : "") : ""
                color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
            }
            // finestra stretta: queste stanno nei menu Formato e Linguaggio
            Tendina {
                width: 150
                visible: stato.width > 560
                anchors.verticalCenter: parent.verticalCenter
                voci: f.lingue
                valore: f.scheda ? f.scheda.lingua : ""
                onScelto: x => f.impostaLingua(x)
            }
            Tendina {
                width: 130
                visible: stato.width > 760
                anchors.verticalCenter: parent.verticalCenter
                voci: f.rientri
                valore: f.rientroQui
                onScelto: x => f.impostaRientro(x)
            }
            Tendina {
                width: 80
                visible: stato.width > 860
                anchors.verticalCenter: parent.verticalCenter
                voci: [{ id: "lf", text: "LF" }, { id: "crlf", text: "CRLF" }]
                valore: f.scheda ? f.scheda.eol : ""
                onScelto: x => f.impostaEol(x)
            }
            Tendina {
                width: 100
                visible: stato.width > 860
                anchors.verticalCenter: parent.verticalCenter
                voci: [{ id: "utf-8", text: "UTF-8" }, { id: "latin1", text: "Latin-1" }]
                valore: f.scheda ? f.scheda.codifica : ""
                onScelto: x => f.impostaCodifica(x)
            }
        }
    }

    // --- vai alla riga ---------------------------------------------------------------------------
    Rectangle {
        id: vaiRiga
        visible: false
        z: 60
        anchors { horizontalCenter: parent.horizontalCenter; top: testa.bottom; topMargin: 10 }
        width: 300; height: Core.alto(46)
        color: Core.c.panel; border.color: Core.c.accent; border.width: 1
        function apri() { if (!f.ed) return; visible = true; campoRiga.text = ""; Qt.callLater(() => campoRiga.fuoco()) }
        function chiudi() { visible = false; if (f.ed) f.ed.prendiFuoco() }
        Campo {
            id: campoRiga
            anchors { fill: parent; margins: 8 }
            segnaposto: Core.tr("ui.ed_vai_riga", f.ed ? f.ed.campo.lineCount : 0)
            onInvio: vai()
            onEsci: vaiRiga.chiudi()
            function vai() {
                const m = /^\s*(\d+)(?:[:,.\s]+(\d+))?\s*$/.exec(campoRiga.text)
                if (!m) { vaiRiga.chiudi(); return }
                vaiRiga.visible = false
                f.ed.vaiAllaRiga(Math.max(1, Number(m[1])), m[2] ? Number(m[2]) : 1)
            }
        }
    }

    // --- editor di colonna --------------------------------------------------------------------
    // testo o numeri che crescono, alla colonna del cursore in ogni riga
    // selezionata
    Rectangle {
        id: colonnaD
        visible: false
        z: 60
        anchors { horizontalCenter: parent.horizontalCenter; top: testa.bottom; topMargin: 10 }
        width: Math.min(460, parent.width - 24); height: colonnaC.implicitHeight + 24
        color: Core.c.panel; border.color: Core.c.accent; border.width: 1
        property bool numeri: false
        property bool zeri: false
        function apri() { if (!f.ed) return; visible = true; Qt.callLater(() => { (numeri ? colDa : colTesto).fuoco() }) }
        function chiudi() { visible = false; if (f.ed) f.ed.prendiFuoco() }
        function fai() {
            const da = parseInt(colDa.text || "1", 10), passo = parseInt(colPasso.text || "1", 10)
            if (numeri && (isNaN(da) || isNaN(passo)) || !numeri && !colTesto.text) return
            f.ed.colonnaTesto({ numeri: numeri, testo: colTesto.text, da: da, passo: passo, zeri: zeri })
            chiudi()
        }
        MouseArea { anchors.fill: parent }
        Column {
            id: colonnaC
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
            spacing: 8
            Testo { text: Core.tr("ui.ed_c_titolo"); color: Core.c.accent; corpo: 13 }
            Testo { width: parent.width; wrapMode: Text.Wrap; zona: "text"; color: Core.c.dim_text; text: Core.tr("ui.ed_c_aiuto") }
            Row {
                spacing: 6
                Pulsante { height: Core.alto(28); dimensione: 12; testo: Core.tr("ui.ed_c_testo"); accento: !colonnaD.numeri; onPremuto: colonnaD.numeri = false }
                Pulsante { height: Core.alto(28); dimensione: 12; testo: Core.tr("ui.ed_c_numeri"); accento: colonnaD.numeri; onPremuto: colonnaD.numeri = true }
                Pulsante { height: Core.alto(28); dimensione: 12; visible: colonnaD.numeri; testo: "007"; Accessible.name: Core.tr("ui.ed_c_zeri"); accento: colonnaD.zeri; onPremuto: colonnaD.zeri = !colonnaD.zeri }
            }
            Campo { id: colTesto; visible: !colonnaD.numeri; width: parent.width; segnaposto: Core.tr("ui.ed_c_testo"); onInvio: colonnaD.fai(); onEsci: colonnaD.chiudi() }
            Row {
                visible: colonnaD.numeri
                spacing: 6
                Campo { id: colDa; width: 120; segnaposto: Core.tr("ui.ed_c_da"); onInvio: colonnaD.fai(); onEsci: colonnaD.chiudi() }
                Campo { id: colPasso; width: 120; segnaposto: Core.tr("ui.ed_c_passo"); onInvio: colonnaD.fai(); onEsci: colonnaD.chiudi() }
            }
            Row {
                spacing: 6
                Pulsante { height: Core.alto(28); dimensione: 12; accento: true; testo: Core.tr("ui.ed_c_inserisci"); onPremuto: colonnaD.fai() }
                Pulsante { height: Core.alto(28); dimensione: 12; testo: Core.tr("ui.ed_annulla"); onPremuto: colonnaD.chiudi() }
            }
        }
    }

    // --- scorciatoie ----------------------------------------------------------------------------
    Item {
        id: scorciatoie
        visible: false
        anchors.fill: parent
        z: 80
        function chiudi() { visible = false; if (f.ed) f.ed.prendiFuoco() }
        onVisibleChanged: if (visible) forceActiveFocus()
        Keys.onPressed: e => {
            if (e.key === Qt.Key_Escape || e.key === Qt.Key_F1 || e.key === Qt.Key_Return) chiudi()
            else if (e.key === Qt.Key_Down || e.key === Qt.Key_PageDown) flScor.contentY = Math.min(Math.max(0, flScor.contentHeight - flScor.height), flScor.contentY + (e.key === Qt.Key_Down ? 40 : flScor.height))
            else if (e.key === Qt.Key_Up || e.key === Qt.Key_PageUp) flScor.contentY = Math.max(0, flScor.contentY - (e.key === Qt.Key_Up ? 40 : flScor.height))
            e.accepted = true
        }
        Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.7) }
        MouseArea { anchors.fill: parent; onClicked: scorciatoie.chiudi(); onWheel: w => w.accepted = true }
        Smussato {
            anchors.centerIn: parent
            width: Math.min(560, parent.width - 24); height: Math.min(640, parent.height - 24)
            riempimento: Core.c.surface; linea: Core.c.accent
            MouseArea { anchors.fill: parent }
            Testo { id: titScor; x: 16; y: 12; text: Core.tr("ui.ed_m_scorciatoie"); color: Core.c.accent; corpo: 14 }
            Pulsante { anchors { right: parent.right; top: parent.top; margins: 8 } height: Core.alto(26); implicitWidth: 32; dimensione: 12; testo: "×"; onPremuto: scorciatoie.chiudi() }
            Flickable {
                id: flScor
                BarraScorrimento {}
                anchors { left: parent.left; right: parent.right; top: titScor.bottom; bottom: parent.bottom; margins: 12; topMargin: 14 }
                contentHeight: colScor.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Column {
                    id: colScor
                    width: flScor.width - 12
                    Repeater {
                        model: scorciatoie.visible ? Object.keys(f.comandi).filter(k => f.comandi[k].k).map(k => ({ t: Core.tr("ui." + f.comandi[k].t), k: f.comandi[k].k.map(x => Core.tasti(x)).join("   ") }))
                            .concat([{ t: Core.tr("ui.ed_s_menu"), k: "F10   Alt+…" }, { t: Core.tr("ui.ed_s_schede"), k: "Alt+1 … Alt+9" }, { t: Core.tr("ui.ed_s_segna"), k: Core.tr("ui.ed_s_segna_come") }, { t: Core.tr("ui.ed_s_zoom"), k: Core.tr("ui.ed_s_zoom_come") }]) : []
                        Item {
                            required property var modelData
                            width: colScor.width; height: Core.alto(23)
                            Testo { anchors { left: parent.left; right: kS.left; rightMargin: 8; verticalCenter: parent.verticalCenter } elide: Text.ElideRight; zona: "text"; text: modelData.t }
                            Testo { id: kS; anchors { right: parent.right; verticalCenter: parent.verticalCenter } zona: "text"; text: modelData.k; color: Core.c.accent }
                        }
                    }
                }
            }
        }
    }

    Menu { id: menu; anchors.fill: parent; onChiuso: { const c = f._campoMenu; f._campoMenu = null; Qt.callLater(() => { if (c) c.forceActiveFocus(); else if (f.ed && f.libera) f.ed.prendiFuoco() }) } }
    Conferma { id: conferma; anchors.fill: parent; onChiuso: if (f.ed) Qt.callLater(() => { if (f.libera) f.ed.prendiFuoco() }) }
    SceltaFile {
        id: sceltaFile
        chiediEsistente: false      // vedi _dove
        property bool conHost: true
        consentiHost: conHost
        ospiti: Core.host
        onVisibleChanged: if (!visible) { multipli = false; conHost = true; if (f.ed) f.ed.prendiFuoco() }
    }
}
