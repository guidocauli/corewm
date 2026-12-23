// Monarch — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Spazio occupato, come gdu e ncdu: si analizza un file system o una
// cartella (corewmctl monarch du-serve, senza uscire dal file system), poi
// si scende tra le cartelle ordinate per spazio, con le barre in proporzione
// alla cartella aperta, i file più grandi, il filtro, l'apertura in Core:File
// e la cancellazione con conferma.
// Tasti: ↑ ↓ Invio (entra), Backspace (sale), Canc (cancella), Ctrl+F filtro,
// F5 di nuovo l'analisi, Esc torna a Sistema.
import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: pag
    focus: true
    // la radice da analizzare (dal file system scelto in Sistema)
    property string radice: ""
    // la cartella aperta e l'ultima analisi
    property string cartella: ""
    property string analizzata: ""
    property var elenco: null          // DUList
    property var grandi: []            // i file più grandi
    property var avanzamento: null     // DUProgress
    property bool inCorso: false
    property string vista: "cartelle"  // cartelle, grandi
    property string ordine: "usage"    // usage, size, items, name
    property string filtro: ""
    property string errore: ""
    property var daCancellare: null    // voce in attesa di conferma

    // per la finestra: briciole dopo «File system» e lo stato per la cronologia
    readonly property var briciole: {
        if (!analizzata) return radice ? [radice] : []
        const r = [analizzata]
        if (cartella && cartella !== analizzata) {
            const rel = cartella.slice(analizzata.length).replace(/^\//, "")
            for (const x of rel.split("/")) if (x) r.push(x)
        }
        if (vista === "grandi") r.push(Core.tr("ui.mo_du_grandi"))
        return r
    }
    function vaiBriciola(i) {
        if (!analizzata) return
        vista = "cartelle"
        const pezzi = briciole.slice(1, i + 1).filter(x => x !== Core.tr("ui.mo_du_grandi"))
        apri(pezzi.length ? (analizzata === "/" ? "" : analizzata) + "/" + pezzi.join("/") : analizzata)
    }
    readonly property var stato: ({ cartella: cartella, vista: vista })
    signal spostato()
    function ripristina(s) {
        if (!s) return
        _ripristino = true
        vista = s.vista || "cartelle"
        _ripristino = false
        if (s.cartella && s.cartella !== cartella) apri(s.cartella, true)
    }

    // --- motore ---------------------------------------------------------------------------
    property int _id: 0
    property var _attese: ({})
    property bool _vivo: false
    property var _coda: []   // le richieste prima che il motore sia partito
    function richiesta(op, path, n, fatto) {
        const id = ++_id
        _attese[id] = fatto
        const r = JSON.stringify({ id: id, op: op, path: path || "", n: n || 0 }) + "\n"
        if (_vivo) motore.write(r)
        else _coda.push(r)
    }
    Process {
        id: motore
        command: [Core.ctl, "monarch", "du-serve"]
        running: true
        stdinEnabled: true
        stdout: SplitParser {
            onRead: riga => {
                let m
                try { m = JSON.parse(riga) } catch (e) { return }
                if (m.event === "progress") { pag.avanzamento = m.progress; return }
                if (m.event === "scanned" || m.event === "cancelled") return
                const f = pag._attese[m.id]
                delete pag._attese[m.id]
                if (!m.ok) { if (!/cancel/i.test(m.error)) pag.errore = m.error; if (f) f(null); return }
                if (f) f(m.payload)
            }
        }
        onStarted: {
            pag._vivo = true
            const q = pag._coda
            pag._coda = []
            for (const r of q) motore.write(r)
        }
        onExited: { pag._vivo = false; pag.inCorso = false; pag._attese = {} }
    }
    Component.onCompleted: if (radice) analizza(radice)
    onRadiceChanged: if (radice && radice !== analizzata) analizza(radice)

    function analizza(p) {
        if (!p) return
        errore = ""
        inCorso = true
        avanzamento = null
        elenco = null
        grandi = []
        richiesta("scan", p, 0, d => {
            pag.inCorso = false
            if (!d) return
            pag.avanzamento = d
            pag.analizzata = d.root
            pag.apri(d.root, true)
        })
    }
    // un'altra radice passa dalla finestra (briciole e cronologia la seguono)
    function scegliRadice(p) {
        if (p === radice) analizza(p)
        else Core.naviga("system", { spazio: p }, null)
    }
    function ferma() { richiesta("cancel", "", 0, null) }
    function apri(p, senzaCronologia) {
        richiesta("list", p, 2000, d => {
            if (!d) return
            pag.elenco = d
            pag.cartella = d.path
            lista.currentIndex = 0
            if (!campoFiltro.activeFocus) pag.forceActiveFocus()
            if (!senzaCronologia) pag.spostato()
        })
        if (vista === "grandi") caricaGrandi(p)
    }
    function caricaGrandi(p) { richiesta("top", p || cartella, 200, d => pag.grandi = d || []) }
    property bool _ripristino: false
    onVistaChanged: { if (vista === "grandi" && cartella) caricaGrandi(cartella); if (!_ripristino) spostato() }
    function su() {
        if (!cartella || cartella === analizzata) return
        const p = cartella.replace(/\/[^\/]+$/, "")
        apri(p === "" ? "/" : p)
    }
    function percorsoDi(v) { return v.path || ((cartella === "/" ? "" : cartella) + "/" + v.name) }
    function chiediCancella(v) { if (v) daCancellare = v }
    function cancella() {
        const v = daCancellare
        daCancellare = null
        if (!v) return
        richiesta("delete", percorsoDi(v), 0, () => { pag.apri(pag.cartella, true); if (pag.vista === "grandi") pag.caricaGrandi() })
    }
    function apriInFile(v) {
        const p = v ? (v.dir ? percorsoDi(v) : percorsoDi(v).replace(/\/[^\/]+$/, "") || "/") : cartella
        Quickshell.execDetached(["corewm-file", p])
    }

    readonly property var voci: {
        const sorgente = vista === "grandi" ? grandi : (elenco ? elenco.entries : [])
        const q = filtro.trim().toLowerCase()
        let l = q ? sorgente.filter(v => (v.path || v.name).toLowerCase().indexOf(q) >= 0) : sorgente.slice()
        if (vista !== "grandi" && ordine !== "usage") {
            const k = ordine
            l.sort((a, b) => k === "name" ? a.name.localeCompare(b.name) : (b[k] - a[k]) || a.name.localeCompare(b.name))
        }
        return l
    }
    // la misura di riferimento per le barre: la cartella aperta (o il più grande)
    readonly property real riferimento: vista === "grandi" ? (grandi.length ? grandi[0].usage : 1)
        : (elenco ? Math.max(1, ordine === "size" ? elenco.size : elenco.usage) : 1)

    Keys.onPressed: e => {
        if (daCancellare) {
            if (e.key === Qt.Key_Escape) daCancellare = null
            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) cancella()
            e.accepted = true
            return
        }
        const v = pag.voci[lista.currentIndex]
        if (e.key === Qt.Key_Down) { lista.incrementCurrentIndex(); e.accepted = true }
        else if (e.key === Qt.Key_Up) { lista.decrementCurrentIndex(); e.accepted = true }
        else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Right) && v && v.dir) { pag.apri(pag.percorsoDi(v)); e.accepted = true }
        else if (e.key === Qt.Key_Backspace || e.key === Qt.Key_Left) { pag.su(); e.accepted = true }
        else if (e.key === Qt.Key_Delete && v) { pag.chiediCancella(v); e.accepted = true }
        else if (e.key === Qt.Key_Escape) { Core.naviga("system", null, null); e.accepted = true }
        else if (e.key === Qt.Key_F5) { pag.analizza(pag.analizzata || pag.radice); e.accepted = true }
        else if (e.key === Qt.Key_F && (e.modifiers & Qt.ControlModifier)) { campoFiltro.forceActiveFocus(); e.accepted = true }
    }

    // --- testa: cosa analizzare ------------------------------------------------------------
    Flow {
        id: testa
        width: parent.width
        spacing: 10
        Tendina {
            width: 220; height: Core.alto(30)
            voci: (Core.sys ? Core.sys.filesystems : []).map(f => ({ id: f.mount, text: f.mount }))
            valore: pag.radice
            onScelto: id => pag.scegliRadice(id)
        }
        CampoPercorso {
            id: altra
            width: Math.min(360, testa.width)
            height: Core.alto(30)
            modo: "cartella"
            tilde: false
            testo: pag.analizzata || pag.radice
            function usa() { const p = espandi(testo); if (p) pag.scegliRadice(p) }
            onScelto: usa()
            onInvio: usa()
        }
        Pulsante {
            implicitHeight: Core.alto(30); dimensione: 12
            accento: !pag.inCorso
            testo: Core.tr(pag.inCorso ? "ui.mo_du_ferma" : "ui.mo_du_analizza")
            onPremuto: pag.inCorso ? pag.ferma() : altra.usa()
        }
    }

    // --- avanzamento --------------------------------------------------------------------------
    Column {
        id: corsa
        anchors { top: testa.bottom; topMargin: 14 }
        width: parent.width
        visible: pag.inCorso
        spacing: 6
        Testo {
            width: parent.width; elide: Text.ElideRight
            text: pag.avanzamento ? Core.tr("ui.mo_du_in_corso", pag.avanzamento.files, pag.avanzamento.dirs, Core.misura(pag.avanzamento.usage), pag.avanzamento.elapsed.toFixed(1)) : Core.tr("ui.mo_du_inizio")
            color: Core.c.text
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        }
        Testo {
            width: parent.width; elide: Text.ElideMiddle
            text: pag.avanzamento ? pag.avanzamento.current : ""
            color: Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
        Rectangle {
            width: parent.width; height: 3
            color: Core.alfa(Core.c.inactive_line, 0.6)
            Rectangle {
                id: scia
                width: parent.width / 5; height: parent.height
                color: Core.c.accent
                // un'animazione sola, ferma a pagina nascosta o a scansione finita
                SequentialAnimation on x {
                    running: pag.inCorso && pag.visible
                    loops: Animation.Infinite
                    NumberAnimation { from: 0; to: corsa.width - scia.width; duration: 900; easing.type: Easing.InOutQuad }
                    NumberAnimation { from: corsa.width - scia.width; to: 0; duration: 900; easing.type: Easing.InOutQuad }
                }
            }
        }
    }

    Testo {
        anchors { top: testa.bottom; topMargin: 14 }
        visible: pag.errore !== "" && !pag.inCorso
        width: parent.width; wrapMode: Text.Wrap
        text: pag.errore
        color: Core.c.critical
        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        MouseArea { anchors.fill: parent; onClicked: pag.errore = "" }
    }
    Testo {
        anchors { top: testa.bottom; topMargin: 14 }
        visible: !pag.inCorso && !pag.elenco && pag.errore === ""
        width: parent.width; wrapMode: Text.Wrap
        text: Core.tr("ui.mo_du_aiuto")
        color: Core.c.dim_text
        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
    }

    // --- riassunto e comandi della cartella -----------------------------------------------
    Item {
        id: sommario
        anchors { top: testa.bottom; topMargin: 14 }
        width: parent.width; height: 64
        visible: !pag.inCorso && !!pag.elenco
        Testo {
            id: totale
            width: parent.width; elide: Text.ElideRight
            text: pag.elenco ? Core.tr("ui.mo_du_totale", Core.misura(pag.elenco.usage), Core.misura(pag.elenco.size), pag.elenco.items)
                + (pag.avanzamento && pag.avanzamento.errors ? "  ·  " + Core.tr("ui.mo_du_errori", pag.avanzamento.errors) : "")
                + (pag.elenco.mounts ? "  ·  " + Core.tr("ui.mo_du_montati", pag.elenco.mounts) : "") : ""
            color: Core.c.text
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        }
        Flow {
            anchors { top: totale.bottom; topMargin: 8 }
            width: parent.width
            spacing: 8
            Pulsante { implicitHeight: Core.alto(28); dimensione: 11; accento: pag.vista === "cartelle"; testo: Core.tr("ui.mo_du_contenuto"); onPremuto: pag.vista = "cartelle" }
            Pulsante { implicitHeight: Core.alto(28); dimensione: 11; accento: pag.vista === "grandi"; testo: Core.tr("ui.mo_du_grandi"); onPremuto: pag.vista = "grandi" }
            Tendina {
                visible: pag.vista === "cartelle"
                width: 170; height: Core.alto(28)
                voci: [{ id: "usage", text: Core.tr("ui.mo_du_ord_spazio") }, { id: "size", text: Core.tr("ui.mo_du_ord_misura") },
                       { id: "items", text: Core.tr("ui.mo_du_ord_voci") }, { id: "name", text: Core.tr("ui.mo_du_ord_nome") }]
                valore: pag.ordine
                onScelto: id => pag.ordine = id
            }
            Smussato {
                width: 200; height: Core.alto(28); smusso: 6
                riempimento: Core.c.surface
                linea: campoFiltro.activeFocus ? Core.c.accent : Core.c.inactive_line
                TextInput {
                    id: campoFiltro
                    Keys.onPressed: e => { if (e.key === Qt.Key_K && (e.modifiers & Qt.ControlModifier)) { Core.apriVaiA(); e.accepted = true } }
                    anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                    verticalAlignment: TextInput.AlignVCenter
                    color: Core.c.text
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                    clip: true
                    onTextChanged: pag.filtro = text
                    Keys.onEscapePressed: { text = ""; pag.forceActiveFocus() }
                    Keys.onDownPressed: pag.forceActiveFocus()
                    Text { visible: !parent.text; anchors.verticalCenter: parent.verticalCenter; text: Core.tr("ui.mo_du_filtra"); color: Core.c.dim_text; font: parent.font }
                }
            }
            Pulsante { implicitHeight: Core.alto(28); dimensione: 11; testo: "↑"; visible: pag.cartella !== pag.analizzata; onPremuto: pag.su() }
            Pulsante { implicitHeight: Core.alto(28); dimensione: 11; testo: Core.tr("ui.mo_du_apri_file"); onPremuto: pag.apriInFile(null) }
            Pulsante { implicitHeight: Core.alto(28); dimensione: 11; testo: Core.tr("ui.mo_du_rianalizza"); onPremuto: pag.analizza(pag.analizzata) }
        }
    }

    // --- l'elenco ------------------------------------------------------------------------------
    ListView {
        BarraScorrimento {}
        id: lista
        anchors { top: sommario.bottom; topMargin: 10; left: parent.left; right: parent.right; bottom: parent.bottom }
        visible: !pag.inCorso && !!pag.elenco
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: pag.voci
        currentIndex: 0
        highlightMoveDuration: 0
        delegate: Rectangle {
            id: riga
            required property var modelData
            required property int index
            readonly property real quota: Math.max(0, Math.min(1, (pag.ordine === "size" && pag.vista !== "grandi" ? modelData.size : modelData.usage) / pag.riferimento))
            width: lista.width; height: Core.alto(30)
            color: lista.currentIndex === index ? Core.alfa(Core.c.accent, 0.18) : (area.containsMouse ? Core.alfa(Core.c.accent, 0.07) : "transparent")
            // percentuale e barra
            Testo {
                x: 6; width: 50; anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignRight
                text: (riga.quota * 100).toFixed(riga.quota < 0.1 ? 1 : 0) + "%"
                color: Core.c.dim_text
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }
            Rectangle {
                x: 64; width: 110; height: 8; anchors.verticalCenter: parent.verticalCenter
                color: Core.alfa(Core.c.inactive_line, 0.6)
                Rectangle { width: parent.width * riga.quota; height: parent.height; color: Core.coloreUso(riga.quota * 100) }
            }
            Testo {
                x: 184; width: 86; anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignRight
                text: Core.misura(pag.ordine === "size" && pag.vista !== "grandi" ? riga.modelData.size : riga.modelData.usage)
                color: Core.c.text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
            Testo {
                x: 280; width: 70; anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignRight
                visible: riga.modelData.dir
                text: riga.modelData.items
                color: Core.c.dim_text
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }
            Testo {
                x: 364; anchors.verticalCenter: parent.verticalCenter
                width: parent.width - x - (azioni.visible ? azioni.width + 12 : 8)
                elide: pag.vista === "grandi" ? Text.ElideLeft : Text.ElideRight
                text: pag.vista === "grandi" ? riga.modelData.path
                    : (riga.modelData.dir ? "▸ " + riga.modelData.name + "/" : (riga.modelData.link ? "↪ " : "  ") + riga.modelData.name)
                    + (riga.modelData.error ? "  !" : "")
                color: riga.modelData.dir ? Core.c.accent : Core.c.text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: m => {
                    lista.currentIndex = riga.index
                    pag.forceActiveFocus()
                    if (m.button === Qt.RightButton) pag.chiediCancella(riga.modelData)
                }
                onDoubleClicked: if (riga.modelData.dir) pag.apri(pag.percorsoDi(riga.modelData))
                                 else pag.apriInFile(riga.modelData)
            }
            Row {
                id: azioni
                anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                spacing: 6
                visible: area.containsMouse || lista.currentIndex === riga.index
                Pulsante { implicitHeight: Core.alto(24); dimensione: 10; visible: riga.modelData.dir; testo: Core.tr("ui.mo_du_entra"); onPremuto: pag.apri(pag.percorsoDi(riga.modelData)) }
                Pulsante { implicitHeight: Core.alto(24); dimensione: 10; testo: Core.tr("ui.mo_du_mostra"); onPremuto: pag.apriInFile(riga.modelData) }
                Pulsante { implicitHeight: Core.alto(24); dimensione: 10; testo: Core.tr("ui.mo_du_cancella"); onPremuto: pag.chiediCancella(riga.modelData) }
            }
        }
        footer: Testo {
            width: lista.width
            visible: pag.vista === "cartelle" && !!pag.elenco && pag.elenco.more > 0
            height: visible ? 28 : 0
            verticalAlignment: Text.AlignVCenter
            text: pag.elenco ? Core.tr("ui.mo_du_altre", pag.elenco.more) : ""
            color: Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
    }

    // --- conferma della cancellazione ----------------------------------------------------
    Rectangle {
        anchors.fill: parent
        visible: !!pag.daCancellare
        color: Core.alfa(Core.c.background, 0.75)
        MouseArea { anchors.fill: parent; onClicked: pag.daCancellare = null }
        Smussato {
            anchors.centerIn: parent
            width: Math.min(560, parent.width - 40); height: conf.height + 32
            riempimento: Core.c.surface
            linea: Core.c.critical
            MouseArea { anchors.fill: parent }
            Column {
                id: conf
                x: 16; y: 16
                width: parent.width - 32
                spacing: 12
                Testo {
                    width: parent.width; wrapMode: Text.Wrap
                    text: pag.daCancellare ? Core.tr(pag.daCancellare.dir ? "ui.mo_du_conferma_cartella" : "ui.mo_du_conferma_file",
                        pag.percorsoDi(pag.daCancellare), Core.misura(pag.daCancellare.usage), pag.daCancellare.items || 0) : ""
                    color: Core.c.text
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                }
                Row {
                    spacing: 8
                    Pulsante { implicitHeight: Core.alto(30); dimensione: 12; accento: true; testo: Core.tr("ui.mo_du_cancella_def"); onPremuto: pag.cancella() }
                    Pulsante { implicitHeight: Core.alto(30); dimensione: 12; testo: Core.tr("ui.annulla"); onPremuto: pag.daCancellare = null }
                }
            }
        }
    }
}
