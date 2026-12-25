// Core:view — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La finestra di Core:view: barra in alto (file, pagina, ingrandimento,
// rotazione, ricerca nei PDF, ispettore, presentazione), a sinistra le
// miniature (le immagini della cartella o le pagine del PDF) e l'indice dei
// PDF, a destra l'ispettore (file, EXIF e posizione delle foto, metadati dei
// PDF). Si trascina un file sulla finestra per aprirlo.
// Tasti: ← → immagine o pagina precedente e successiva, PgSu PgGiù, Home
// Fine; + - 0 (adatta) 1 (1:1); R e Maiusc+R ruotano, H specchia; Ctrl+F
// cerca nel PDF, F3 la prossima; Ctrl+C copia il testo selezionato, Ctrl+A
// seleziona la pagina; Ctrl+O apre, Canc sposta nel cestino; F5
// presentazione, Esc la chiude; Ctrl+I ispettore, Ctrl+B barra laterale.
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io

FocusScope {
    id: f
    property string file: ""
    readonly property string tipo: file ? Core.tipoDi(file) : ""
    readonly property bool pdf: tipo === "pdf"
    property bool presentazione: false
    property var dati: ({})                       // misura, data, EXIF
    signal finito()

    // --- modifica ----------------------------------------------------------------------
    property bool modifica: false
    readonly property bool stretta: width < 640
    property string strumento: "sposta"
    property color colore: "#ff2b4d"
    property int livello: 2
    readonly property alias editor: editor
    readonly property bool modificato: modifica && (pdf ? (lavoro !== salvatoLavoro || password !== passwordSalvata) : editor.modificato)
    // PDF: la copia di lavoro e le versioni (annulla e ripeti)
    property string password: ""
    property string passwordSalvata: ""
    property string lavoroBase: ""               // ciò che si vede senza modifiche
    property string lavoro: ""
    property string salvatoLavoro: ""
    property var pila: []
    property var futuro: []
    property int versione: 0
    property var campi: []
    property var annotazioni: []
    property var pagineScelte: []                // numeri di pagina (da 1)
    property var firma: null

    function entraModifica() {
        if (!file || modifica) return
        if (!pdf) {
            if (!immagine.pronta) return
            editor.azzera()
            strumento = "sposta"
            modifica = true
            return
        }
        if (!pdfVista.info) return
        // la copia di lavoro (già pronta per i PDF con password)
        const p = file
        const fatto = () => { modifica = true; strumento = "testo"; caricaCampi() }
        if (lavoro) { fatto(); return }
        Core.chiedi(["workdir", p], (ok, d) => {
            if (!ok) { Core.errore = d.error; return }
            Core.chiedi(["copy", p, d.path], (ok2, e) => {
                if (!ok2 || p !== f.file) { if (!ok2) Core.errore = e.error; return }
                lavoro = d.path; salvatoLavoro = d.path
                pdfVista.sostituisci(d.path)
                fatto()
            })
        })
    }
    // uscire dalla modifica: con modifiche si chiede; poi() dopo
    function esciModifica(poi) {
        if (!modifica) { if (poi) poi(); return }
        const chiudi = () => {
            modifica = false
            if (pdf && lavoro !== salvatoLavoro) {
                // scartate: si torna all'ultima versione salvata
                lavoro = salvatoLavoro; pila = []; futuro = []
                password = passwordSalvata
                pdfVista.sostituisci(salvatoLavoro === lavoroBase || !salvatoLavoro ? lavoroBase : salvatoLavoro)
            } else if (pdf) password = passwordSalvata
            pagineScelte = []
            if (!pdf) editor.azzera()
            f.forceActiveFocus()
            if (poi) poi()
        }
        if (!modificato) { chiudi(); return }
        conferma.chiedi(Core.tr("ui.vw_modifiche_titolo"), Core.tr("ui.vw_modifiche_testo", Core.nomeBase(file)), [
            { testo: Core.tr("ui.vw_annulla") },
            { testo: Core.tr("ui.vw_scarta"), pericolo: true, azione: chiudi },
            { testo: Core.tr("ui.vw_salva"), accento: true, azione: () => f.salva(chiudi) }
        ])
    }
    function annulla() {
        if (!pdf) { editor.annulla(); return }
        if (!pila.length || occupato) return
        futuro = futuro.concat([lavoro]); lavoro = pila[pila.length - 1]; pila = pila.slice(0, -1)
        pdfVista.sostituisci(lavoro); caricaCampi()
    }
    function ripeti() {
        if (!pdf) { editor.ripeti(); return }
        if (!futuro.length || occupato) return
        pila = pila.concat([lavoro]); lavoro = futuro[futuro.length - 1]; futuro = futuro.slice(0, -1)
        pdfVista.sostituisci(lavoro); caricaCampi()
    }

    // --- salvare ----------------------------------------------------------------------
    readonly property var scrivibili: ["png", "jpg", "jpeg", "jpe", "jfif", "webp", "tif", "tiff", "bmp"]
    function salva(poi) {
        if (!modifica) return
        if (pdf) { salvaPdf(file, poi); return }
        const e = Core.estensione(file)
        if (scrivibili.indexOf(e) < 0) { salvaCome(); return }
        conferma.chiedi(Core.tr("ui.vw_sovrascrivi_titolo"), Core.tr("ui.vw_sovrascrivi_testo", Core.nomeBase(file)), [
            { testo: Core.tr("ui.vw_annulla") },
            { testo: Core.tr("ui.vw_esporta"), azione: () => f.salvaCome() },
            { testo: Core.tr("ui.vw_sovrascrivi"), accento: true, azione: () => f.salvaImmagine(file, e, 92, null, poi) }
        ])
    }
    function salvaCome() {
        if (pdf) {
            sceltaFile.apriSalva(Core.cartellaDi(file), Core.nomeBase(file), Core.tr("ui.vw_salva_come"), p => {
                if (!p) return
                p = Core.espandi(p)
                if (!/\.pdf$/i.test(p)) p += ".pdf"
                seLibero(p, () => salvaPdf(p, () => { f.file = p; Core.recente(p); f.leggiDati() }))
            })
            return
        }
        dialogoEsporta.apri(Core.nomeBase(file), Core.cartellaDi(file), editor.misuraFinale, (p, fm, q, m) => {
            if (!/\.[a-z0-9]+$/i.test(p) || Core.estensione(p) !== fm && !(fm === "jpg" && Core.estensione(p) === "jpeg")) p += "." + fm
            seLibero(p, () => salvaImmagine(p, fm, q, m))
        })
    }
    // prima di scrivere su un file che c'è già si chiede
    function seLibero(p, poi) {
        Core.chiedi(["stat", p], (ok, d) => {
            if (!ok || !d.exists) { poi(); return }
            conferma.chiedi(Core.tr("ui.vw_esiste_titolo"), Core.tr("ui.vw_esiste_testo", Core.mostra(p)), [
                { testo: Core.tr("ui.vw_annulla") },
                { testo: Core.tr("ui.vw_sovrascrivi"), accento: true, azione: poi }
            ])
        })
    }
    function tmpPng() { return (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/corewm-view-" + Date.now() + ".png" }
    // l'immagine ritoccata in dest (formato dall'estensione)
    function salvaImmagine(dest, fm, qualita, misura, poi) {
        fm = (fm === "jpeg" || fm === "jpe" || fm === "jfif") ? "jpg" : fm
        // lo stato salvato è quello di adesso (si può continuare a modificare
        // mentre il file si scrive)
        const stato = JSON.stringify(editor.st), file0 = file
        Core.avviso = Core.tr("ui.vw_salvo")
        const finito = ok => {
            if (!ok) { Core.errore = Core.tr("ui.vw_salvataggio_fallito"); return }
            Core.avviso = Core.tr("ui.vw_salvato", Core.nomeBase(dest))
            const stesso = dest === file0
            if (file !== file0 || JSON.stringify(editor.st) !== stato) {
                if (file === file0 && !stesso) editor.salvato = stato
                return
            }
            modifica = false
            editor.azzera()
            // l'originale è cambiato: si rilegge
            if (stesso) f.rileggi()
            if (poi) poi()
        }
        if (fm === "png" || fm === "jpg") {
            const t = tmpPng()
            editor.disegna(t, misura, p => {
                if (!p) { finito(false); return }
                Core.chiedi(["export", t, dest, String(qualita || 92)], ok => { Quickshell.execDetached(["rm", "-f", t]); finito(ok) })
            })
        } else editor.disegna(dest, misura, p => finito(p !== ""))
    }
    function copiaModificata() {
        const t = tmpPng()
        editor.disegna(t, null, p => {
            if (!p) return
            Quickshell.execDetached(["sh", "-c", "wl-copy --type image/png < \"$1\"; rm -f \"$1\"", "sh", t])
            Core.avviso = Core.tr("ui.vw_immagine_copiata")
        })
    }
    function salvaPdf(dest, poi) {
        const fatto = (ok, d) => {
            if (!ok) { Core.errore = d.error; return }
            salvatoLavoro = lavoro; passwordSalvata = password
            Core.avviso = Core.tr("ui.vw_salvato", Core.nomeBase(dest))
            if (dest === file) leggiDati()
            if (poi) poi()
        }
        if (password) Core.chiediCon(["pdf-encrypt", lavoro, dest], password, fatto)
        else Core.chiedi(["copy", lavoro, dest], fatto)
    }

    // --- PDF: operazioni (ognuna fa una nuova versione della copia) -----------------
    function nuovaVersione() { return Core.cartellaDi(lavoro) + "/v" + (++versione) + ".pdf" }
    // una operazione alla volta: la prossima parte dal documento già riletto
    property bool occupato: false
    Connections { target: pdfVista; function onInfoChanged() { f.occupato = false } }
    function applica(args, dati, poi) {
        if (occupato) return
        occupato = true
        const out = nuovaVersione()
        Core.chiediCon(args(out), dati || "", (ok, d) => {
            if (!ok) { occupato = false; Core.errore = d.error; return }
            pila = pila.concat([lavoro]).slice(-50); futuro = []
            lavoro = out
            pdfVista.sostituisci(out)
            caricaCampi()
            if (strumento === "gomma") caricaAnnotazioni()
            if (poi) poi()
        })
    }
    function caricaCampi() {
        const p = lavoro
        Core.chiedi(["pdf-fields", p], (ok, d) => { if (p === lavoro) campi = ok ? d : [] })
    }
    function caricaAnnotazioni() {
        const p = lavoro
        Core.chiedi(["pdf-annots", p], (ok, d) => { if (p === lavoro) annotazioni = ok ? d : [] })
    }
    onStrumentoChanged: { if (strumento === "gomma" && pdf) caricaAnnotazioni(); if (strumento === "firma" && pdf && !firma) dialogoFirma.scegli(fm => { f.firma = fm }) }
    readonly property var sceltePagine: pagineScelte.length ? pagineScelte.slice().sort((a, b) => a - b) : [pdfVista.corrente]
    function composizione(pagine) { return JSON.stringify({ base: lavoro, pages: pagine }) }
    function tutte() { const o = []; for (let i = 1; i <= pdfVista.pagine; i++) o.push({ file: lavoro, page: i, rot: 0 }); return o }
    function ruotaPagine(d) {
        const sc = sceltePagine
        applica(o => ["pdf-compose", o], composizione(tutte().map(p => sc.indexOf(p.page) >= 0 ? Object.assign(p, { rot: d }) : p)))
    }
    function eliminaPagine() {
        const sc = sceltePagine
        if (sc.length >= pdfVista.pagine) { Core.errore = Core.tr("ui.vw_almeno_una"); return }
        applica(o => ["pdf-compose", o], composizione(tutte().filter(p => sc.indexOf(p.page) < 0)), () => { pagineScelte = [] })
    }
    function spostaPagine(d) {
        const sc = sceltePagine, n = pdfVista.pagine
        if ((d < 0 && sc[0] <= 1) || (d > 0 && sc[sc.length - 1] >= n)) return
        const ordine = tutte()
        // il blocco scelto scambia posto con la pagina accanto
        const idx = sc.map(p => p - 1)
        if (d < 0) for (const i of idx) { const t = ordine[i - 1]; ordine[i - 1] = ordine[i]; ordine[i] = t }
        else for (const i of idx.slice().reverse()) { const t = ordine[i + 1]; ordine[i + 1] = ordine[i]; ordine[i] = t }
        const nuove = sc.map(p => p + d)
        applica(o => ["pdf-compose", o], composizione(ordine), () => { pagineScelte = nuove; pdfVista.vai(nuove[0]) })
    }
    function estraiPagine() {
        const sc = sceltePagine
        const nome = Core.nomeBase(file).replace(/\.pdf$/i, "") + "-" + (sc.length === 1 ? sc[0] : sc[0] + "-" + sc[sc.length - 1]) + ".pdf"
        sceltaFile.apriSalva(Core.cartellaDi(file), nome, Core.tr("ui.vw_estrai"), p => {
            if (!p) return
            p = Core.espandi(p)
            if (!/\.pdf$/i.test(p)) p += ".pdf"
            Core.chiediCon(["pdf-compose", p], composizione(sc.map(n => ({ file: lavoro, page: n, rot: 0 }))), (ok, d) => {
                if (ok) Core.avviso = Core.tr("ui.vw_salvato", Core.nomeBase(p)); else Core.errore = d.error
            })
        })
    }
    // inserire (dopo la pagina corrente) o unire (in fondo) le pagine di un altro PDF
    function inserisciPdf(inFondo) {
        sceltaFile.tipi = [{ nome: "PDF", modelli: ["*.pdf"] }]
        sceltaFile.apri(Core.cartellaDi(file), Core.tr(inFondo ? "ui.vw_unisci" : "ui.vw_inserisci"), p => {
            if (!p) return
            p = Core.espandi(p)
            Core.chiedi(["info", p], (ok, d) => {
                if (!ok) { Core.errore = d.error; return }
                const altre = d.pages.map((x, i) => ({ file: p, page: i + 1, rot: 0 }))
                const o = tutte(), dove = inFondo ? o.length : pdfVista.corrente
                const nuove = o.slice(0, dove).concat(altre, o.slice(dove))
                applica(out => ["pdf-compose", out], composizione(nuove), () => pdfVista.vai(dove + 1))
            })
        })
    }
    function rgb(c) { const q = Qt.color(c); return [q.r, q.g, q.b] }
    function annotaPdf(lista) { applica(o => ["pdf-annotate", lavoro, o], JSON.stringify(lista)) }
    function marcaSelezione(tipo) {
        const s = pdfVista.selezione
        if (!s || !pdfVista.parole[s.p]) { Core.errore = Core.tr("ui.vw_seleziona_prima"); return }
        const r = pdfVista.rettangoli(pdfVista.parole[s.p], s.da, s.a)
        annotaPdf([{ page: s.p, type: tipo, quads: r.map(q => [q.x0, q.y0, q.x1, q.y1]), color: rgb(tipo === "highlight" && Qt.colorEqual(colore, "#ff2b4d") ? "#ffe14d" : colore) }])
        pdfVista.selezione = null
    }
    // un segno tracciato su una pagina (pixel della pagina W×H) → annotazione
    function segnoPdf(tipo, n, s, W, H) {
        const c = rgb(colore), w = pdfVista.spessore()
        if (tipo === "penna") { annotaPdf([{ page: n, type: "ink", points: s.p.map(q => [q[0] / W, q[1] / H]), color: c, width: w }]); return }
        const r = [Math.min(s.x1, s.x2) / W, Math.min(s.y1, s.y2) / H, Math.max(s.x1, s.x2) / W, Math.max(s.y1, s.y2) / H]
        if (tipo === "scrivi") {
            chiediTesto(Core.tr("ui.vw_t_testo"), Core.tr("ui.vw_testo_annotazione"), t => {
                if (!t.trim()) return
                const corpo = [9, 12, 18][livello - 1]
                // almeno alto una riga
                const minA = corpo * 1.6 / (H / pdfVista.scalaVista)
                annotaPdf([{ page: n, type: "text", rect: [r[0], r[1], Math.max(r[2], r[0] + 0.05), Math.max(r[3], r[1] + minA)], text: t, color: c, size: corpo }])
            })
            return
        }
        if (tipo === "linea" || tipo === "freccia") {
            annotaPdf([{ page: n, type: tipo === "linea" ? "line" : "arrow", rect: [s.x1 / W, s.y1 / H, s.x2 / W, s.y2 / H], color: c, width: w }])
            return
        }
        annotaPdf([{ page: n, type: tipo === "rett" ? "square" : "circle", rect: r, color: c, width: w }])
    }
    function notaPdf(n, x, y) {
        chiediTesto(Core.tr("ui.vw_t_nota"), Core.tr("ui.vw_testo_annotazione"), t => {
            if (t.trim()) annotaPdf([{ page: n, type: "note", rect: [x, y, x, y], text: t, color: rgb(colore === "#ffffff" ? "#ffb020" : colore) }])
        })
    }
    // la firma scelta, larga un quarto della pagina, centrata sul clic
    function firmaPdf(n, x, y, aspetto) {
        if (!firma) { scegliFirma(fm => { f.firma = fm; f.firmaPdf(n, x, y, aspetto) }); return }
        const lw = 0.25, la = lw * aspetto / Math.max(0.1, firma.r)
        const x0 = Math.max(0, Math.min(1 - lw, x - lw / 2)), y0 = Math.max(0, Math.min(1 - la, y - la / 2))
        const punti = [], stacchi = []
        for (const t of firma.tratti) {
            stacchi.push(punti.length)
            for (const q of t) punti.push([x0 + q[0] * lw, y0 + q[1] * la])
        }
        annotaPdf([{ page: n, type: "ink", points: punti, breaks: stacchi, color: rgb(Qt.colorEqual(colore, "#ff2b4d") ? "#102040" : colore), width: 1.2 }])
    }
    function togliAnnotazione(obj) { applica(o => ["pdf-unannotate", lavoro, o, obj]) }
    function compilaCampo(nome, valore) { const m = {}; m[nome] = valore; applica(o => ["pdf-fill", lavoro, o], JSON.stringify(m)) }
    function cambiaPassword() {
        if (password) {
            conferma.chiedi(Core.tr("ui.vw_password_togli"), Core.tr("ui.vw_password_togli_testo"), [
                { testo: Core.tr("ui.vw_annulla") },
                { testo: Core.tr("ui.vw_password_togli"), accento: true, azione: () => { f.password = "" } }
            ])
            return
        }
        dialogoTesto.chiedi(Core.tr("ui.vw_password_metti"), Core.tr("ui.vw_password_nuova"), "", pw => { f.password = pw }, { password: true, conferma: true, aiuto: Core.tr("ui.vw_password_aiuto") })
    }

    // aprire un altro file: prima le modifiche in sospeso
    function apri(p) {
        if (!p) return
        p = p.indexOf("file://") === 0 ? Core.daUrl(p) : Core.espandi(p)
        if (!Core.tipoDi(p)) { Core.errore = Core.tr("ui.vw_formato", Core.nomeBase(p)); return }
        if (modifica && p !== file) { esciModifica(() => f.apri(p)); return }
        modifica = false
        Core.errore = ""
        file = p
        Core.recente(p)
        password = ""; passwordSalvata = ""
        lavoro = ""; lavoroBase = ""; salvatoLavoro = ""; pila = []; futuro = []; campi = []; annotazioni = []; pagineScelte = []
        dati = ({})
        locale = ""
        attesa = ""
        immagine.file = ""; pdfVista.file = ""
        f.forceActiveFocus()
        // montati: un telefono via Bluetooth si copia prima sul computer, ogni
        // pagina o ingrandimento lo rileggerebbe
        if (p.indexOf("/corewm/mounts/") < 0) { mostraFile(p, p); return }
        tAttesa.restart()
        Core.chiedi(["local", p], (ok, d) => {
            if (p !== f.file) return
            tAttesa.stop(); attesa = ""
            if (!ok) { Core.errore = d.error; attesa = d.error; return }
            mostraFile(p, d.path)
        })
    }
    property string locale: ""                   // da dove si legge: il file, o la sua copia
    property string attesa: ""
    Timer { id: tAttesa; interval: 400; onTriggered: f.attesa = Core.tr("ui.vw_copia_locale") }
    function mostraFile(p, da) {
        locale = da
        if (pdf) apriPdf(p, da)
        else immagine.file = da
        leggiDati()
    }
    // il file cambia sul disco (un altro programma): si rilegge, alla stessa pagina
    FileView {
        path: f.file && f.file.indexOf("/corewm/mounts/") < 0 ? f.file : ""
        preload: false; watchChanges: true; printErrors: false
        onFileChanged: tCambiato.restart()
    }
    Timer {
        id: tCambiato
        interval: 400
        onTriggered: {
            if (!f.file || f.modifica || f.presentazione) return
            const p = f.file
            // (cancellato: resta ciò che si vede)
            Core.chiedi(["exist", p], (ok, d) => {
                if (!ok || !d.length || p !== f.file || f.modifica) return
                if (f.pdf && pdfVista.file === p) { pdfVista.sostituisci(p); f.leggiDati() }
                else if (!f.pdf) f.rileggi()
            })
        }
    }
    function rileggi() { const p = file; modifica = false; apri(p) }
    // un PDF con la password si apre decifrato in una copia di lavoro
    function apriPdf(p, da) {
        Core.chiedi(["needs-password", da], (ok, d) => {
            if (p !== f.file) return
            if (!ok || !d.password) { lavoroBase = da; pdfVista.file = da; return }
            chiediPassword(p, "")
        })
    }
    function chiediPassword(p, errore) {
        dialogoTesto.chiedi(Core.tr("ui.vw_pdf_protetto"), Core.tr("ui.vw_password"), "", pw => {
            Core.chiedi(["workdir", p], (ok, d) => {
                if (!ok) { Core.errore = d.error; return }
                const out = d.path
                Core.chiediCon(["pdf-decrypt", locale || p, out], pw, (ok2, e) => {
                    if (p !== f.file) return
                    if (!ok2) { e.code === "password" ? chiediPassword(p, Core.tr("ui.vw_password_errata")) : (Core.errore = e.error); return }
                    password = pw; passwordSalvata = pw
                    lavoroBase = out; lavoro = out; salvatoLavoro = out
                    pdfVista.file = out
                })
            })
        }, { password: true, errore: errore })
    }
    function leggiDati() {
        const p = file
        Core.chiedi(["file", p], (ok, d) => { if (ok && p === f.file) dati = Object.assign({}, dati, { file: d }) })
        if (!pdf) Core.chiedi(["exif", locale || p], (ok, d) => { if (ok && p === f.file) dati = Object.assign({}, dati, { exif: d }) })
    }

    // le immagini della stessa cartella, per ← →
    FolderListModel {
        id: cartella
        folder: f.file && !f.pdf ? Core.urlCartella(Core.cartellaDi(f.file)) : ""
        nameFilters: Core.estImmagini.map(e => "*." + e)
        caseSensitive: false
        showDirs: false
        sortField: FolderListModel.Name
    }
    readonly property int posizione: { cartella.count; return cartella.indexOf(Core.urlDi(file)) }
    function vicina(n) {
        if (pdf) { pdfVista.avanti(n); return }
        if (modifica) return
        if (cartella.count === 0) return
        let i = posizione < 0 ? 0 : (posizione + n + cartella.count) % cartella.count
        apri(cartella.get(i, "filePath"))
    }
    function prima() { pdf ? pdfVista.vai(1) : (cartella.count && apri(cartella.get(0, "filePath"))) }
    function ultima() { pdf ? pdfVista.vai(pdfVista.pagine) : (cartella.count && apri(cartella.get(cartella.count - 1, "filePath"))) }

    function zoom(k) { pdf ? pdfVista.zoom(k) : modifica ? editor.zoom(k) : immagine.zoom(k) }
    function adattaVista() { pdf ? pdfVista.imposta(pdfVista.adatta === "larghezza" ? "pagina" : "larghezza") : modifica ? editor.adattaVista() : immagine.adattaVista() }
    function unoAUno() {
        if (!pdf) { immagine.unoAUno(); return }
        pdfVista.scala = 96 / 72    // 100%: un punto è 1/72 di pollice, a 96 dpi
        pdfVista.imposta("")
    }
    readonly property real percento: pdf ? pdfVista.scalaVista * 72 / 96 * 100 : modifica ? editor.sc * 100 : immagine.scalaVista * 100

    function copia() {
        const t = pdf ? pdfVista.testoSelezionato() : ""
        if (t) { Quickshell.execDetached(["wl-copy", "--", t]); Core.avviso = Core.tr("ui.vw_copiato") }
        else if (!pdf && file) { Quickshell.execDetached(["sh", "-c", "wl-copy < \"$1\"", "sh", locale || file]); Core.avviso = Core.tr("ui.vw_immagine_copiata") }
    }
    function cestino() {
        if (pdf || !file) return
        const p = file, i = posizione
        Core.esegui(["gio", "trash", "--", p], () => {
            // si controlla che sia sparito (gio non scrive JSON)
            Core.chiedi(["file", p], ok => {
                if (ok) { Core.errore = Core.tr("ui.vw_cestino_no"); return }
                Core.avviso = Core.tr("ui.vw_nel_cestino", Core.nomeBase(p))
                tCestino.i = i
                tCestino.restart()
            })
        })
    }
    Timer {
        id: tCestino
        property int i: 0
        interval: 250
        onTriggered: {
            if (cartella.count === 0) { f.file = ""; immagine.file = ""; return }
            f.apri(cartella.get(Math.min(i, cartella.count - 1), "filePath"))
        }
    }

    // aprire e passare alla modifica appena l'immagine (o il PDF) è pronta
    function apriEModifica(p) { apri(p); tModifica.tentativi = 0; tModifica.restart() }
    Timer {
        id: tModifica
        property int tentativi: 0
        interval: 150; repeat: true
        onTriggered: {
            if (f.modifica || ++tentativi > 60) { stop(); return }
            if ((f.pdf && pdfVista.info) || (!f.pdf && immagine.pronta && immagine.naturale.width > 0)) { f.entraModifica(); stop() }
        }
    }
    function esci() { esciModifica(() => f.finito()) }
    function apriFile() {
        sceltaFile.tipi = [{ nome: Core.tr("ui.vw_tipi_tutti"), modelli: ["*.pdf"].concat(Core.estImmagini.map(e => "*." + e)) },
                           { nome: "PDF", modelli: ["*.pdf"] }, { nome: Core.tr("ui.vw_tipi_immagini"), modelli: Core.estImmagini.map(e => "*." + e) }]
        sceltaFile.apri(file ? Core.cartellaDi(file) : Core.home, Core.tr("ui.vw_apri"), p => { if (p) f.apri(p) })
    }

    // presentazione: schermo intero, barre nascoste, avanti da sola
    function avviaPresentazione(si) {
        if (si === presentazione || !file) return
        presentazione = si
        pausa.attiva = false
        Quickshell.execDetached([Core.ctl, "action", "fullscreen"])
        if (pdf) Qt.callLater(() => pdfVista.imposta("pagina"))
        else immagine.adattaVista()
    }
    Timer {
        interval: Math.max(2, Core.ui.slideshow_s || 5) * 1000
        repeat: true
        running: f.presentazione && !pausa.attiva
        onTriggered: f.vicina(1)
    }
    QtObject { id: pausa; property bool attiva: false }

    focus: true
    Keys.onPressed: ev => {
        const ctrl = ev.modifiers & Qt.ControlModifier, shift = ev.modifiers & Qt.ShiftModifier
        let ok = true
        // in modifica: annulla, ripeti, salva, Canc, Invio e Esc del ritaglio
        if (f.modifica) {
            ok = true
            if (ctrl && ev.key === Qt.Key_Z) shift ? f.ripeti() : f.annulla()
            else if (ctrl && ev.key === Qt.Key_Y) f.ripeti()
            else if (ctrl && ev.key === Qt.Key_S) shift ? f.salvaCome() : f.salva()
            else if (ev.key === Qt.Key_Delete || ev.key === Qt.Key_Backspace) { if (!f.pdf) editor.eliminaScelto(); else if (f.pagineScelte.length) f.eliminaPagine() }
            else if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && !f.pdf && f.strumento === "ritaglia") editor.applicaRitaglio()
            else if (ev.key === Qt.Key_Escape) {
                if (!f.pdf && f.strumento === "ritaglia") editor.annullaRitaglio()
                else if (!f.pdf && editor.scelto >= 0) editor.scelto = -1
                else if (f.pdf && pdfVista.selezione) pdfVista.selezione = null
                else f.esciModifica()
            }
            else if (f.pdf && (ev.key === Qt.Key_PageDown || ev.key === Qt.Key_PageUp)) pdfVista.avanti(ev.key === Qt.Key_PageDown ? 1 : -1)
            else if (f.pdf && ctrl && ev.key === Qt.Key_C) f.copia()
            else if (ctrl && (ev.key === Qt.Key_Plus || ev.key === Qt.Key_Equal)) f.zoom(1.2)
            else if (ctrl && ev.key === Qt.Key_Minus) f.zoom(1 / 1.2)
            else if (ctrl && ev.key === Qt.Key_0) f.adattaVista()
            else ok = false
            ev.accepted = ok
            return
        }
        ok = true
        switch (ev.key) {
        case Qt.Key_Right: case Qt.Key_Space: f.vicina(1); break
        case Qt.Key_Left: case Qt.Key_Backspace: f.vicina(-1); break
        case Qt.Key_PageDown: f.pdf ? pdfVista.avanti(1) : f.vicina(1); break
        case Qt.Key_PageUp: f.pdf ? pdfVista.avanti(-1) : f.vicina(-1); break
        case Qt.Key_Home: f.prima(); break
        case Qt.Key_End: f.ultima(); break
        case Qt.Key_Plus: case Qt.Key_Equal: f.zoom(1.2); break
        case Qt.Key_Minus: f.zoom(1 / 1.2); break
        case Qt.Key_0: f.adattaVista(); break
        case Qt.Key_1: f.unoAUno(); break
        case Qt.Key_R: if (!f.pdf) immagine.ruota(shift ? -90 : 90); else ok = false; break
        case Qt.Key_H: if (!f.pdf) { immagine.specchio = !immagine.specchio } else ok = false; break
        case Qt.Key_F5: f.avviaPresentazione(!f.presentazione); break
        case Qt.Key_Escape:
            if (f.presentazione) f.avviaPresentazione(false)
            else if (pdfVista.selezione) pdfVista.selezione = null
            else if (ricerca.visible) ricerca.chiudi()
            else ok = false
            break
        case Qt.Key_Delete: f.cestino(); break
        case Qt.Key_E: if (ctrl) f.entraModifica(); else ok = false; break
        case Qt.Key_F3: pdfVista.prossimo(shift ? -1 : 1); break
        default:
            ok = false
            if (ctrl) {
                ok = true
                switch (ev.key) {
                case Qt.Key_O: f.apriFile(); break
                case Qt.Key_F: ricerca.apri(); break
                case Qt.Key_C: f.copia(); break
                case Qt.Key_A: if (f.pdf) pdfVista.selezionaPagina(); break
                case Qt.Key_I: Core.salvaUi("inspector", !Core.ui.inspector); break
                case Qt.Key_B: Core.salvaUi("sidebar", !Core.ui.sidebar); break
                case Qt.Key_Q: case Qt.Key_W: f.esci(); break
                default: ok = false
                }
            }
        }
        ev.accepted = ok
    }

    Rectangle { anchors.fill: parent; color: f.presentazione ? "black" : Core.c.background }

    // --- barra in alto ----------------------------------------------------------------
    Rectangle {
        id: testa
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: f.presentazione ? 0 : 42
        visible: !f.presentazione
        color: Core.c.surface
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Core.c.inactive_line }
        Row {
            id: sinistra
            anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
            spacing: 6
            Pulsante { testo: "☰"; visible: f.file !== "" && f.width >= 640; dimensione: 13; accento: laterale.visible
                onPremuto: {
                    // l'ispettore ne occupa il posto: si scambiano
                    if (Core.ui.sidebar && !laterale.visible) Core.salvaUi("inspector", false)
                    else Core.salvaUi("sidebar", !Core.ui.sidebar)
                }
            }
            Pulsante { visible: f.file !== ""; testo: "‹"; dimensione: 14; onPremuto: f.vicina(-1) }
            Pulsante { visible: f.file !== ""; testo: "›"; dimensione: 14; onPremuto: f.vicina(1) }
        }
        Text {
            anchors { left: sinistra.right; leftMargin: 14; right: destra.left; rightMargin: 14; verticalCenter: parent.verticalCenter }
            elide: Text.ElideMiddle
            // (stretta: il nome è già nella barra del titolo)
            visible: width > 90
            text: !f.file ? "Core:view" : (f.modificato ? "• " : "") + Core.nomeBase(f.file) + (f.pdf && pdfVista.pagine ? "  ·  " + Core.tr("ui.vw_pagina_di", pdfVista.corrente, pdfVista.pagine)
                  : !f.pdf && cartella.count > 1 && f.posizione >= 0 ? "  ·  " + (f.posizione + 1) + "/" + cartella.count : "")
            color: Core.c.text; font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
        }
        Row {
            id: destra
            anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
            spacing: 6
            // in ordine d'importanza: quelli che non ci stanno passano nel menu «…»
            readonly property var bottoni: [bModifica, bApri, bCerca, bIsp, bPerc, bMeno, bPiu, bAdatta, bPres, bSx, bDx]
            readonly property var fuori: {
                let posto = f.width - sinistra.width - (f.stretta ? 30 : 190), tot = 0
                const out = [], ci = bottoni.filter(b => b.serve)
                for (const b of ci) tot += b.implicitWidth + spacing
                if (tot <= posto) return out
                posto -= bApri.implicitWidth + spacing     // «…» (più stretto)
                for (const b of ci) {
                    if (out.length || b.implicitWidth + spacing > posto) out.push(b)
                    else posto -= b.implicitWidth + spacing
                }
                return out
            }
            component Voce: Pulsante {
                property bool serve: true
                property string nome: testo
                visible: serve && destra.fuori.indexOf(this) < 0
            }
            Voce { id: bMeno; serve: f.file !== ""; nome: Core.tr("ui.vw_riduci"); testo: "−"; dimensione: 14; onPremuto: f.zoom(1 / 1.2) }
            Voce {
                id: bPerc
                serve: f.file !== ""; nome: Core.tr("ui.vw_adatta"); testo: Math.round(f.percento) + "%"; dimensione: 12
                onPremuto: f.adattaVista()
            }
            Voce { id: bPiu; serve: f.file !== ""; nome: Core.tr("ui.vw_ingrandisci"); testo: "+"; dimensione: 14; onPremuto: f.zoom(1.2) }
            Voce {
                id: bAdatta
                serve: f.pdf
                testo: Core.tr(pdfVista.adatta === "pagina" ? "ui.vw_adatta_pagina" : "ui.vw_adatta_larghezza"); dimensione: 12
                accento: pdfVista.adatta !== ""
                onPremuto: pdfVista.imposta(pdfVista.adatta === "larghezza" ? "pagina" : "larghezza")
            }
            Voce { id: bSx; serve: f.file !== "" && !f.pdf && !f.modifica; nome: Core.tr("ui.vw_ruota_sx"); testo: "⟲"; dimensione: 14; onPremuto: immagine.ruota(-90) }
            Voce { id: bDx; serve: bSx.serve; nome: Core.tr("ui.vw_ruota_dx"); testo: "⟳"; dimensione: 14; onPremuto: immagine.ruota(90) }
            Voce { id: bModifica; serve: f.file !== ""; testo: Core.tr("ui.vw_modifica_btn"); dimensione: 12; accento: f.modifica; onPremuto: f.modifica ? f.esciModifica() : f.entraModifica() }
            Voce { id: bCerca; serve: f.pdf; testo: Core.tr("ui.vw_cerca"); dimensione: 12; accento: ricerca.visible; onPremuto: ricerca.visible ? ricerca.chiudi() : ricerca.apri() }
            Voce { id: bIsp; serve: f.file !== "" && f.width >= 600; nome: Core.tr("ui.vw_informazioni"); testo: "ⓘ"; dimensione: 13; accento: Core.ui.inspector; onPremuto: Core.salvaUi("inspector", !Core.ui.inspector) }
            Voce { id: bPres; serve: f.file !== ""; nome: Core.tr("ui.vw_presentazione"); testo: "▶"; dimensione: 12; onPremuto: f.avviaPresentazione(true) }
            Voce { id: bApri; testo: Core.tr("ui.vw_apri"); dimensione: 12; onPremuto: f.apriFile() }
            Pulsante { id: bAltro; visible: destra.fuori.length > 0; testo: "…"; dimensione: 13; accento: altro.aperto; onPremuto: altro.aperto = !altro.aperto }
        }
    }
    // i comandi che non stanno nella barra
    MouseArea { anchors.fill: parent; z: 58; visible: altro.visible; onPressed: altro.aperto = false }
    Rectangle {
        id: altro
        property bool aperto: false
        visible: aperto && destra.fuori.length > 0 && !f.presentazione
        z: 59
        anchors { right: parent.right; rightMargin: 8; top: testa.bottom; topMargin: 4 }
        width: colAltro.width + 12; height: colAltro.height + 12
        color: Core.c.background; border.color: Core.c.accent
        Column {
            id: colAltro
            anchors.centerIn: parent
            spacing: 4
            width: Math.max(...destra.fuori.map(b => b.implicitWidth), 190 * Core.alto(100) / 100)
            Repeater {
                model: destra.fuori
                Pulsante {
                    required property var modelData
                    width: colAltro.width
                    dimensione: 12
                    testo: modelData.nome; accento: modelData.accento
                    onPremuto: { altro.aperto = false; modelData.premuto() }
                }
            }
        }
    }

    Strumenti {
        id: strumenti
        w: f
        visible: f.modifica && !f.presentazione
        anchors { left: parent.left; right: parent.right; top: testa.bottom }
        height: visible ? implicitHeight : 0
    }

    // --- ricerca nel PDF ------------------------------------------------------------
    Rectangle {
        id: ricerca
        visible: false
        z: 5
        anchors { right: parent.right; rightMargin: (Core.ui.inspector ? ispettore.width : 0) + 18; top: strumenti.bottom; topMargin: 8 }
        width: 420; height: Core.alto(42)
        color: Core.c.panel; border.color: Core.c.accent; border.width: 1
        function apri() { if (!f.pdf) return; visible = true; campo.selectAll(); campo.forceActiveFocus() }
        function chiudi() { visible = false; pdfVista.azzeraRicerca(); f.forceActiveFocus() }
        TextInput {
            id: campo
            anchors { left: parent.left; leftMargin: 10; right: esito.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
            color: Core.c.text; selectionColor: Core.alfa(Core.c.accent, 0.35)
            font.family: Core.car(14, "text"); font.pixelSize: Core.px(14, "text"); font.hintingPreference: Core.nitido(14, "text"); font.letterSpacing: Core.passo(14, "text"); clip: true; selectByMouse: true
            Keys.onReturnPressed: ev => { if (ev.modifiers & Qt.ShiftModifier) pdfVista.prossimo(-1); else pdfVista.cerca(text) }
            Keys.onEnterPressed: pdfVista.cerca(text)
            Keys.onEscapePressed: ricerca.chiudi()
            Text { anchors.verticalCenter: parent.verticalCenter; visible: !campo.text; text: Core.tr("ui.vw_cerca_testo"); color: Core.c.dim_text; font: campo.font }
        }
        Text {
            id: esito
            anchors { right: frecce.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
            text: pdfVista.cercando ? "…" : !pdfVista.cercato ? "" : pdfVista.risultati.length === 0 ? Core.tr("ui.vw_nessuna")
                  : (pdfVista.indiceRis + 1) + "/" + pdfVista.risultati.length
            color: pdfVista.cercato && !pdfVista.cercando && pdfVista.risultati.length === 0 ? Core.c.critical : Core.c.dim_text
            font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
        }
        Row {
            id: frecce
            anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
            spacing: 4
            Pulsante { testo: "↑"; dimensione: 12; onPremuto: pdfVista.prossimo(-1) }
            Pulsante { testo: "↓"; dimensione: 12; onPremuto: pdfVista.prossimo(1) }
        }
    }

    // --- barra laterale: miniature e indice ----------------------------------------
    Laterale {
        id: laterale
        // in una finestra stretta l'ispettore prende il posto della barra laterale
        visible: Core.ui.sidebar && !f.presentazione && f.file !== "" && f.width >= (ispettore.visible ? 960 : 640)
        anchors { left: parent.left; top: strumenti.bottom; bottom: piede.top }
        width: visible ? (Core.ui.sidebar_width || 190) : 0
        finestra: f
        pdfVista: pdfVista
        cartella: cartella
    }

    // --- la vista ----------------------------------------------------------------------
    Item {
        id: area
        anchors { left: laterale.right; right: ispettore.left; top: strumenti.bottom; bottom: piede.top }
        clip: true
        VistaImmagine { id: immagine; anchors.fill: parent; visible: !f.pdf && f.file !== "" && !f.modifica }
        EditorImmagine {
            id: editor
            anchors.fill: parent
            visible: !f.pdf && f.modifica
            sorgente: f.modifica && !f.pdf ? immagine.sorgente : ""
            naturale: immagine.naturale
            strumento: f.strumento
            onStrumentoFinito: f.strumento = "sposta"
            colore: f.colore
            livello: f.livello
        }
        VistaPdf { id: pdfVista; anchors.fill: parent; visible: f.pdf; finestra: f }
        // in presentazione il clic va avanti, il tasto destro indietro;
        // muovendo il puntatore compaiono i comandi per due secondi
        MouseArea {
            anchors.fill: parent
            enabled: f.presentazione
            hoverEnabled: f.presentazione
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: m => f.vicina(m.button === Qt.RightButton ? -1 : 1)
            onPositionChanged: { comandi.opacity = 1; tComandi.restart() }
        }
        Timer { id: tComandi; interval: 2000; onTriggered: comandi.opacity = 0 }
        Rectangle {
            id: comandi
            visible: f.presentazione && opacity > 0
            opacity: 0
            Behavior on opacity { NumberAnimation { duration: 180 } }
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 30 }
            width: filaComandi.width + 24; height: Core.alto(52); radius: 6
            color: Core.alfa(Core.c.panel, 0.92); border.color: Core.c.inactive_line
            HoverHandler { onHoveredChanged: if (hovered) tComandi.stop(); else tComandi.restart() }
            Row {
                id: filaComandi
                anchors.centerIn: parent
                spacing: 8
                Pulsante { testo: "‹"; dimensione: 15; onPremuto: f.vicina(-1) }
                Pulsante { testo: pausa.attiva ? "▶" : "❚❚"; dimensione: 13; onPremuto: pausa.attiva = !pausa.attiva }
                Pulsante { testo: "›"; dimensione: 15; onPremuto: f.vicina(1) }
                Pulsante { testo: Core.tr("ui.vw_esci_presentazione"); dimensione: 12; accento: true; onPremuto: f.avviaPresentazione(false) }
            }
        }
        Column {
            anchors.centerIn: parent
            visible: f.file === ""
            spacing: 12
            width: Math.min(520, parent.width - 40)
            Text { text: "Core:view"; color: Core.c.accent; font.family: Core.car(22, "titles"); font.pixelSize: Core.px(22, "titles"); font.hintingPreference: Core.nitido(22, "titles"); font.letterSpacing: Core.passo(22, "titles", "", 2) }
            Text { width: parent.width; wrapMode: Text.Wrap; text: Core.tr("ui.vw_vuoto"); color: Core.c.dim_text; font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles") }
            Pulsante { testo: Core.tr("ui.vw_apri"); accento: true; dimensione: 13; onPremuto: f.apriFile() }
            Item { width: 1; height: 6 }
            Repeater {
                model: f.recenti
                Text {
                    required property var modelData
                    width: parent.width; elide: Text.ElideMiddle
                    text: Core.mostra(modelData)
                    color: sopraR.hovered ? Core.c.accent : Core.c.text
                    font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
                    HoverHandler { id: sopraR; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: f.apri(modelData) }
                }
            }
        }
        Text {
            anchors.centerIn: parent
            visible: f.attesa !== "" && f.file !== ""
            width: Math.min(implicitWidth, parent.width - 40); wrapMode: Text.Wrap; horizontalAlignment: Text.AlignHCenter
            text: f.attesa
            color: Core.errore ? Core.c.critical : Core.c.dim_text
            font.family: Core.car(14, "titles"); font.pixelSize: Core.px(14, "titles"); font.hintingPreference: Core.nitido(14, "titles"); font.letterSpacing: Core.passo(14, "titles")
        }
        DropArea {
            anchors.fill: parent
            onDropped: d => { if (!d.hasUrls || !d.urls.length) return
                // il primo che si sa aprire
                const l = d.urls.map(u => Core.daUrl(u))
                f.apri(l.find(p => Core.tipoDi(p)) || l[0])
            }
        }
    }

    // --- ispettore ----------------------------------------------------------------------
    Ispettore {
        id: ispettore
        visible: Core.ui.inspector && !f.presentazione && f.file !== "" && f.width >= 600
        anchors { right: parent.right; top: strumenti.bottom; bottom: piede.top }
        width: visible ? 290 : 0
        finestra: f
        immagine: immagine
        pdfVista: pdfVista
    }

    // i recenti che ci sono ancora (chi è stato spostato non si propone)
    property var recenti: []
    function guardaRecenti() {
        const l = (Core.ui.recent || []).map(Core.espandi)
        if (!l.length) { recenti = []; return }
        Core.chiedi(["exist"].concat(l), (ok, d) => { if (ok) recenti = d.filter(p => l.indexOf(p) >= 0).slice(0, 10) })
    }
    Connections { target: Core; function onUiProntaChanged() { if (!f.file) f.guardaRecenti() } }
    onFileChanged: if (!file) guardaRecenti()

    // --- piede: messaggi ----------------------------------------------------------------
    Rectangle {
        id: piede
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: f.presentazione || (!Core.errore && !Core.avviso) ? 0 : 28
        visible: height > 0
        color: Core.c.surface
        Text {
            anchors { left: parent.left; leftMargin: 12; right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            elide: Text.ElideRight
            text: Core.errore || Core.avviso
            color: Core.errore ? Core.c.critical : Core.c.accent
            font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
        }
        TapHandler { onTapped: { Core.errore = ""; Core.avviso = "" } }
    }
    Timer { id: tAvviso; interval: 2500; onTriggered: Core.avviso = "" }
    Connections { target: Core; function onAvvisoChanged() { if (Core.avviso) tAvviso.restart() } }

    Conferma { id: conferma; anchors.fill: parent; onChiuso: f.forceActiveFocus() }
    DialogoTesto { id: dialogoTesto; anchors.fill: parent; onChiuso: f.forceActiveFocus() }
    DialogoEsporta { id: dialogoEsporta; anchors.fill: parent; scelta: sceltaFile }
    DialogoFirma { id: dialogoFirma; anchors.fill: parent; onChiuso: f.forceActiveFocus() }
    function chiediTesto(titolo, etichetta, poi) { dialogoTesto.chiedi(titolo, etichetta, "", poi) }
    function scegliFirma(poi) { dialogoFirma.scegli(poi) }
    SceltaFile { id: sceltaFile; chiediEsistente: false; onVisibleChanged: if (!visible) f.forceActiveFocus() }
}
