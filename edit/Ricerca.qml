// Core:Edit — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La barra di cerca e sostituisci, sotto al testo. Cerca «corewmctl edit
// find» (espressioni regolari complete: lookaround, gruppi con nome,
// \p{…}, (?i)…), fuori dal processo dell'interfaccia: un'espressione che
// esplode non blocca la finestra e si ferma da sola.
//  - tutte le occorrenze si evidenziano mentre si scrive; quella corrente è
//    selezionata e sotto i campi si vede com'è e come diventerebbe, con i
//    gruppi catturati;
//  - le occorrenze valgono finché il testo non cambia: dopo una modifica si
//    ricercano, poco dopo l'ultimo tasto;
//  - si sostituisce ciò che l'anteprima mostra: il testo nuovo di ogni
//    occorrenza lo calcola la stessa ricerca.
// Con «Nei file» si cerca in una cartella (risultati in Risultati.qml).
// La usa anche Core:Zettel (COMUNI_ZETTEL del Makefile), con il suo motore:
// Core.cerca è la funzione di ogni app.
import QtQuick

Rectangle {
    id: ric
    property var finestra
    property var ed: null
    property bool aperta: false
    property bool sostituzione: false
    property bool neiFile: false
    readonly property alias testo: campoCerca.text
    readonly property alias nuovo: campoSost.text
    property alias cartella: campoCartella.text
    signal elenco(bool tutte)              // l'elenco delle occorrenze
    signal cercaNeiFile()
    signal sceltaCartella()

    // con Core:Zettel: ogni occorrenza ha anche la sua riga, il pulsante
    // dell'elenco ha un altro nome e resta acceso
    property bool conRighe: false
    property string nomeElenco: "ui.ed_elenco"
    property bool elencoAperto: false

    readonly property bool regex: !!Core.ui.search_regex
    readonly property bool esteso: !!Core.ui.search_extended && !regex
    readonly property bool distingue: !!Core.ui.search_case
    readonly property bool parola: !!Core.ui.search_word
    readonly property bool puntoRighe: !!Core.ui.search_dotall && regex
    readonly property string firma: [testo, regex, esteso, distingue, parola, puntoRighe, sostituzione ? nuovo : null, nellaSelezione].join("\u0001")
    property int massimo: 20000   // occorrenze che si evidenziano

    // --- le occorrenze ---------------------------------------------------------------------
    property var trovate: ed ? ed.trovate : []
    property bool valida: false            // trovate è di questo testo e di questa richiesta
    property bool troncata: false
    property bool inCorso: false
    property string errore: ""
    property int qui: -1
    property bool nellaSelezione: false
    property var ambito: null              // [da, a] con «Nella selezione»
    property int ancora: 0                 // da dove si cerca mentre si scrive
    property int _giro: 0
    property var _proc: null
    property var _poi: null
    property bool _daScrittura: false
    // le occorrenze che «Sostituisci tutte» lascia stare: { indice: true }.
    // Valgono per queste occorrenze: a ogni ricerca si ricomincia
    property var escluse: ({})
    readonly property int quanteEscluse: Object.keys(escluse).length
    function escludi(i, si) {
        const e = Object.assign({}, escluse)
        if (si) e[i] = true; else delete e[i]
        escluse = e
    }

    // la richiesta per corewmctl
    function richiesta(testo_, limite) {
        const r = { text: testo_, pattern: testo, regex: regex, extended: esteso, "case": distingue, word: parola, dotall: puntoRighe, limit: limite, with_groups: limite > 0 && limite <= massimo }
        if (sostituzione) r.replace = nuovo
        return r
    }
    function _ferma() { _giro++; if (_proc) { _proc.running = false; _proc = null } inCorso = false }
    function svuota() {
        _ferma()
        tCerca.stop()
        _poi = null
        valida = false; errore = ""; troncata = false; qui = -1
        if (ed) { ed.trovate = []; ed.trovata = -1 }
    }
    // cerca ora; poi si chiama quando le occorrenze ci sono
    function avvia(poi) {
        tCerca.stop()
        if (poi) _poi = poi
        _ferma()
        if (!ed || !testo) { svuota(); return }
        const g = _giro, e = ed
        inCorso = true
        const r = richiesta(e.campo.text, massimo)
        if (conRighe) r.lines = true
        if (nellaSelezione && ambito) { r.from = ambito[0]; r.to = Math.max(1, ambito[1]) }
        _proc = Core.cerca(r, (ok, d) => {
            if (g !== _giro || e !== ed) return
            _proc = null
            inCorso = false
            valida = ok
            errore = ok ? "" : d.error
            troncata = ok && !!d.truncated
            escluse = ({})
            e.trovate = ok ? d.matches : []
            aggiornaQui()
            const p = _poi
            _poi = null
            if (ok && p) p()
            else if (ok && _daScrittura && aperta) _primaDaAncora()
            _daScrittura = false
        })
    }
    function assicura(poi) { if (valida && ed) poi(); else avvia(poi) }
    // mentre si scrive: la prima occorrenza dal punto di partenza
    function _primaDaAncora() {
        const l = ed.trovate
        if (!l.length) return
        let i = l.findIndex(x => x.s >= ancora)
        _vai(i < 0 ? 0 : i)
    }
    function _vai(i) {
        const x = ed.trovate[i]
        if (!x) return
        ed.scegli(x.s, x.e)
        qui = i
        ed.trovata = i
    }
    // l'occorrenza selezionata nel testo
    function aggiornaQui() {
        if (!ed || !ed.trovate.length) { qui = -1; if (ed) ed.trovata = -1; return }
        const l = ed.trovate, a = ed.campo.selectionStart, b = ed.campo.selectionEnd
        let lo = 0, hi = l.length
        while (lo < hi) { const h = (lo + hi) >> 1; if (l[h].s < a) lo = h + 1; else hi = h }
        qui = lo < l.length && l[lo].s === a && l[lo].e === b ? lo : -1
        ed.trovata = qui
    }
    function trova(avanti) {
        if (!testo) { apri(false); return }
        campoCerca.usato()
        assicura(() => {
            const l = ed.trovate, a = ed.campo.selectionStart, b = ed.campo.selectionEnd
            if (!l.length) { Core.avviso = Core.tr("ui.ed_nessuna_occorrenza"); return }
            let i = -1
            const stessa = x => x.s === a && x.e === b
            if (avanti) i = l.findIndex(x => x.s >= b && !stessa(x))
            else for (let k = l.length - 1; k >= 0; k--) if (l[k].e <= a && !stessa(l[k])) { i = k; break }
            if (i < 0) {
                i = avanti ? 0 : l.length - 1
                if (l.length > 1 || !stessa(l[i])) Core.avviso = Core.tr(avanti ? "ui.ed_ricomincia" : "ui.ed_ricomincia_fine")
            }
            _vai(i)
        })
    }
    // la selezione (o la parola) diventa ciò che si cerca
    function cercaSelezione(avanti) {
        if (!ed) return
        if (ed.campo.selectedText === "") ed.campo.selectWord()
        const s = ed.campo.selectedText
        if (!s || s.indexOf("\n") >= 0) return
        if (regex) Core.salvaUi("search_regex", false)
        campoCerca.text = s
        svuota()
        trova(avanti)
    }

    // --- sostituire --------------------------------------------------------------------------
    function sostituisci() {
        if (!ed || !testo) return
        campoCerca.usato(); campoSost.usato()
        assicura(() => {
            aggiornaQui()
            const x = ed.trovate[qui]
            if (!x) { trova(true); return }
            ed.sostituisci(x.s, x.e, x.r)
            _allarga(x.r.length - (x.e - x.s))
            avvia(() => trova(true))
        })
    }
    // le escluse sono di queste occorrenze: se il testo o la richiesta sono
    // cambiati si cerca di nuovo e le si mostra, prima di sostituire
    function sostituisciTutte() {
        if (!ed || !testo) return
        if (quanteEscluse && !valida) { avvia(); return }
        const fuori = escluse
        campoCerca.usato(); campoSost.usato()
        const e = ed, prima = e.campo.text, r = richiesta(prima, 0)
        if (nellaSelezione && ambito) { r.from = ambito[0]; r.to = Math.max(1, ambito[1]) }
        Core.cerca(r, (ok, d) => {
            if (!ok) { errore = d.error; return }
            if (e.campo.text !== prima) return
            const n = e.applica(d.matches.filter((x, i) => !fuori[i]))
            if (n) _allarga(e.campo.length - prima.length)
            Core.avviso = Core.tr("ui.ed_sostituite", n)
        })
    }
    function _allarga(d) { if (ambito) ambito = [ambito[0], ambito[1] + d] }

    // --- aprire e chiudere ----------------------------------------------------------------------
    function apri(sost, file) {
        const s = ed ? ed.campo.selectedText : ""
        const piu = s.indexOf("\n") >= 0
        aperta = true
        sostituzione = !!sost
        neiFile = !!file
        // più righe selezionate: si sostituisce lì dentro
        if (!file && piu && sost) selezione(true)
        else if (!piu) nellaSelezione = false
        if (s && !piu && s.length < 500) campoCerca.text = regex ? s.replace(/[\\^$.*+?()[\]{}|#]/g, "\\$&") : s
        ancora = ed ? ed.campo.selectionStart : 0
        Qt.callLater(() => { campoCerca.fuoco(); campoCerca.selectAll() })
        if (!valida) avvia()
    }
    function chiudi() { aperta = false; nellaSelezione = false; ambito = null; svuota(); if (ed) ed.prendiFuoco() }
    function selezione(si) {
        const c = ed ? ed.campo : null
        if (si && c && c.selectionEnd > c.selectionStart) { ambito = [c.selectionStart, c.selectionEnd]; nellaSelezione = true }
        else { ambito = null; nellaSelezione = false }
    }
    function scriviCerca(t) { campoCerca.text = t }
    function scriviSostituto(t) { campoSost.text = t }
    // va all'occorrenza i dell'elenco
    function vai(i) { if (valida && ed) _vai(i) }
    // i pezzi di un'espressione, per il menu («|_» è il cursore)
    function vociRegex() {
        const p = (t, s) => ({ testo: t.replace("|_", "…") + "   " + Core.tr("ui.ed_x_" + s), azione: () => inserisci(t, false) })
        return [p(".", "qualsiasi"), p("\\d", "cifra"), p("\\w", "parola"), p("\\s", "spazio"), p("\\p{L}", "lettera"), p("[|_]", "insieme"), p("[^|_]", "fuori"), { separatore: true },
                p("^", "inizio"), p("$", "fine"), p("\\b", "confine"), { separatore: true },
                p("*", "zero"), p("+", "uno"), p("?", "forse"), p("{2,5}", "volte"), p("*?", "pigro"), { separatore: true },
                p("(|_)", "gruppo"), p("(?<|_>)", "nome"), p("(?:|_)", "senza"), p("\\1", "rif"), p("|", "oppure"), { separatore: true },
                p("(?=|_)", "dopo"), p("(?!|_)", "nondopo"), p("(?<=|_)", "prima"), p("(?<!|_)", "nonprima"), { separatore: true },
                p("(?i)", "minuscole"), p("(?s)", "punto"), p("(?x)", "commenti")]
    }
    function vociSostituto() {
        const p = (t, s) => ({ testo: t.replace("|_", "…") + "   " + Core.tr("ui.ed_x_" + s), azione: () => inserisci(t, true) })
        return [p("$1", "s_gruppo"), p("${|_}", "s_nome"), p("$&", "s_tutto"), p("$$", "s_dollaro"), { separatore: true }, p("\\n", "s_acapo"), p("\\t", "s_tab"), { separatore: true },
                p("\\U", "s_su"), p("\\L", "s_giu"), p("\\E", "s_basta"), p("\\u", "s_una")]
    }
    // un pezzo di espressione al posto del cursore
    function inserisci(t, sost) {
        const c = sost ? campoSost : campoCerca, i = c.input
        if (!sost && !regex) Core.salvaUi("search_regex", true)
        const p = i.selectionStart, k = t.indexOf("|_")
        i.remove(i.selectionStart, i.selectionEnd)
        i.insert(p, t.replace("|_", ""))
        c.fuoco()
        i.cursorPosition = p + (k < 0 ? t.length : k)
    }

    // (una ricerca già partita è per la richiesta di prima)
    onFirmaChanged: { valida = false; _ferma(); if (aperta) { _daScrittura = true; tCerca.restart() } }
    property var _vecchio: null
    onEdChanged: {
        if (_vecchio && _vecchio !== ed) { try { _vecchio.trovate = []; _vecchio.trovata = -1 } catch (e) {} }
        _vecchio = ed
        ambito = null; nellaSelezione = false
        valida = false; qui = -1
        ancora = ed ? ed.campo.selectionStart : 0
        if (aperta) tCerca.restart(); else _ferma()
    }
    Connections {
        target: ric.ed
        function onTestoCambiato() { ric.valida = false; ric._ferma(); if (ric.aperta) tCerca.restart(); else ric._poi = null }
        function onCursoreSpostato() { if (ric.valida) ric.aggiornaQui() }
    }
    Timer { id: tCerca; interval: ric.ed && ric.ed.campo.length > 2 << 20 ? 700 : 150; onTriggered: ric.avvia() }

    // --- la barra -----------------------------------------------------------------------------
    readonly property bool stretta: width < 620
    height: aperta ? colonna.implicitHeight + 16 : 0
    visible: aperta
    clip: true
    color: Core.c.surface
    Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: Core.c.inactive_line }

    component Opzione: Pulsante {
        property string spiega: ""
        property bool acceso: false
        dimensione: 12
        height: Core.alto(30)
        implicitWidth: Math.max(38, implicitHeight)
        accento: acceso
        Accessible.name: spiega
        onPuntatoChanged: ric.aiuto = puntato ? spiega : ""
    }
    property string aiuto: ""

    Column {
        id: colonna
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 8 }
        spacing: 6
        Item {
            width: parent.width; height: fila1.height
            Flow {
                id: fila1
                anchors { left: parent.left; right: chiudiB.left; rightMargin: 6 }
                spacing: 6
                Campo {
                    id: campoCerca
                    width: ric.stretta ? fila1.width : Math.min(420, ric.width * 0.42)
                    ricorda: true
                    segnaposto: Core.tr(ric.regex ? "ui.ed_cerca_regex" : "ui.ed_cerca")
                    errore: ric.errore !== "" || (ric.valida && text !== "" && ric.trovate.length === 0 && !ric.neiFile)
                    onInvio: m => {
                        if (ric.neiFile) { usato(); ric.cercaNeiFile(); return }
                        ric.trova(!(m & Qt.ShiftModifier))
                    }
                    onEsci: ric.chiudi()
                }
                Opzione { testo: "Aa"; spiega: Core.tr("ui.ed_o_maiuscole"); acceso: ric.distingue; onPremuto: Core.salvaUi("search_case", !acceso) }
                Opzione { testo: "\\b"; spiega: Core.tr("ui.ed_o_parola"); acceso: ric.parola; onPremuto: Core.salvaUi("search_word", !acceso) }
                Opzione { testo: ".*"; spiega: Core.tr("ui.ed_o_regex"); acceso: ric.regex; onPremuto: Core.salvaUi("search_regex", !acceso) }
                Opzione { testo: "\\n"; spiega: Core.tr("ui.ed_o_esteso"); visible: !ric.regex; acceso: ric.esteso; onPremuto: Core.salvaUi("search_extended", !acceso) }
                Opzione { testo: ".↵"; spiega: Core.tr("ui.ed_x_punto"); visible: ric.regex; acceso: ric.puntoRighe; onPremuto: Core.salvaUi("search_dotall", !acceso) }
                Opzione {
                    id: bPezzi
                    testo: "?"; spiega: Core.tr("ui.ed_o_pezzi"); visible: ric.regex
                    onPremuto: { const p = mapToItem(ric.finestra, 0, 0); ric.finestra.menuRegex(p.x, p.y) }
                }
                Opzione { testo: "[ ]"; spiega: Core.tr("ui.ed_o_selezione"); visible: !ric.neiFile; acceso: ric.nellaSelezione; onPremuto: ric.selezione(!acceso) }
                Opzione { testo: "↑"; spiega: Core.tr("ui.ed_precedente"); visible: !ric.neiFile; onPremuto: ric.trova(false) }
                Opzione { testo: "↓"; spiega: Core.tr("ui.ed_successiva"); visible: !ric.neiFile; onPremuto: ric.trova(true) }
                Pulsante { testo: Core.tr(ric.nomeElenco); accento: ric.elencoAperto; dimensione: 12; height: Core.alto(30); visible: !ric.neiFile; onPremuto: { campoCerca.usato(); ric.elenco(false) } }
                Testo {
                    height: Core.alto(30); verticalAlignment: Text.AlignVCenter
                    visible: !ric.neiFile && text !== ""
                    text: ric.testo === "" || ric.errore || !ric.valida ? "" : ric.trovate.length === 0 ? Core.tr("ui.ed_nessuna")
                        : (ric.qui >= 0 ? (ric.qui + 1) + "/" : "") + ric.trovate.length + (ric.troncata ? "+" : "")
                    color: ric.trovate.length === 0 ? Core.c.critical : Core.c.dim_text
                }
            }
            Pulsante { id: chiudiB; anchors { right: parent.right; top: parent.top } testo: "×"; dimensione: 13; height: Core.alto(30); implicitWidth: 36; onPremuto: ric.chiudi() }
        }
        Flow {
            id: fila2
            width: parent.width
            spacing: 6
            visible: ric.sostituzione
            Campo {
                id: campoSost
                width: campoCerca.width
                ricorda: true
                segnaposto: Core.tr(ric.regex ? "ui.ed_sostituisci_con_regex" : "ui.ed_sostituisci_con")
                onInvio: { if (ric.neiFile) ric.cercaNeiFile(); else ric.sostituisci() }
                onEsci: ric.chiudi()
            }
            Opzione { testo: "?"; spiega: Core.tr("ui.ed_o_pezzi_sost"); visible: ric.regex; onPremuto: { const p = mapToItem(ric.finestra, 0, 0); ric.finestra.menuSostituto(p.x, p.y) } }
            Pulsante { testo: Core.tr("ui.ed_sostituisci"); dimensione: 12; height: Core.alto(30); visible: !ric.neiFile; onPremuto: ric.sostituisci() }
            Pulsante { testo: Core.tr("ui.ed_sostituisci_tutte") + (ric.quanteEscluse && ric.valida ? " (" + (ric.trovate.length - ric.quanteEscluse) + "/" + ric.trovate.length + ")" : ""); dimensione: 12; height: Core.alto(30); visible: !ric.neiFile; onPremuto: ric.sostituisciTutte() }
        }
        Flow {
            width: parent.width
            spacing: 6
            visible: ric.neiFile
            Campo {
                id: campoCartella
                width: campoCerca.width
                segnaposto: Core.tr("ui.ed_f_cartella")
                onInvio: ric.cercaNeiFile()
                onEsci: ric.chiudi()
            }
            Pulsante { testo: "…"; dimensione: 13; height: Core.alto(30); implicitWidth: 38; Accessible.name: Core.tr("ui.ed_f_scegli"); onPremuto: ric.sceltaCartella() }
            Campo {
                id: campoFiltri
                width: ric.stretta ? campoCerca.width : 190
                segnaposto: Core.tr("ui.ed_f_filtri")
                onInvio: ric.cercaNeiFile()
                onEsci: ric.chiudi()
            }
            Opzione { testo: "**"; spiega: Core.tr("ui.ed_f_sotto"); acceso: ric.sottocartelle; onPremuto: ric.sottocartelle = !ric.sottocartelle }
            Opzione { testo: "."; spiega: Core.tr("ui.ed_f_nascosti"); acceso: ric.nascosti; onPremuto: ric.nascosti = !ric.nascosti }
            Opzione { testo: "→"; spiega: Core.tr("ui.ed_f_sostituisci"); acceso: ric.sostituzione; onPremuto: ric.sostituzione = !ric.sostituzione }
            Pulsante { testo: Core.tr("ui.ed_f_cerca"); dimensione: 12; height: Core.alto(30); accento: true; onPremuto: { campoCerca.usato(); ric.cercaNeiFile() } }
        }
        // cosa fa un'opzione, l'errore dell'espressione, o l'anteprima
        // dell'occorrenza selezionata
        Testo {
            width: parent.width
            visible: text !== ""
            elide: Text.ElideRight
            corpo: 12; zona: "text"
            textFormat: Text.StyledText
            color: ric.errore && !ric.aiuto ? Core.c.critical : Core.c.dim_text
            text: ric.aiuto ? Core.esc(ric.aiuto) : ric.errore ? Core.esc(ric.errore) : ric.anteprima || " "
        }
    }
    property bool sottocartelle: true
    property bool nascosti: false
    readonly property alias filtri: campoFiltri.text
    readonly property string anteprima: {
        const x = valida && qui >= 0 && trovate[qui]
        if (!x || neiFile) return ""
        const colore = (c, t) => '<font color="' + c + '">' + Core.esc(t) + "</font>"
        const v = ed.campo.getText(x.s, Math.min(x.e, x.s + 200))
        let s = colore(Core.c.maintenance, v === "" ? "∅" : Core.inRiga(v, 60))
        if (x.r !== undefined) s += "&nbsp;&nbsp;⇒&nbsp;&nbsp;" + colore(Core.c.accent, x.r === "" ? "∅" : Core.inRiga(x.r, 80))
        for (const g of (x.g || []).slice(0, 9)) {
            const n = /^\d+$/.test(g.n) ? "$" + g.n : "${" + g.n + "}"
            s += "&nbsp;&nbsp;&nbsp;" + n + "=" + (g.ok ? colore(Core.c.text, Core.inRiga(g.t, 30)) : "—")
        }
        return s
    }
}
