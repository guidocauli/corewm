// Core:Edit — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La finestra: le schede in alto, il testo, la barra di ricerca e
// sostituzione, la barra di stato (riga e colonna, linguaggio, rientro,
// fine riga, codifica). Un file è locale o su un host (host:percorso, letto
// e salvato via ssh).
// Salvando si controlla che il file non sia cambiato da quando lo si è
// aperto; un file locale cambiato da fuori si ricarica da solo se non ci
// sono modifiche, altrimenti lo si dice. Un file senza permesso si apre e
// si salva come amministratore (pkexec).
// Tasti: Ctrl+N nuovo, Ctrl+O apri, Ctrl+Maiusc+O apri da host, Ctrl+S
// salva, Ctrl+Maiusc+S salva come, Ctrl+Alt+S salva tutto, Ctrl+W chiude
// la scheda, Ctrl+Tab e Ctrl+PgGiù/PgSu cambiano scheda, Ctrl+F cerca,
// Ctrl+H sostituisce, F3 e Maiusc+F3 la prossima e la precedente, Ctrl+G
// (o Ctrl+L) va alla riga, Ctrl++ Ctrl+- Ctrl+0 (e Ctrl+rotella) il corpo
// del testo, Ctrl+Q esce.
import QtQuick
import Quickshell
import "Sintassi.js" as Sintassi

Item {
    id: f
    property bool attiva: true
    property int corrente: -1
    readonly property var ed: { editori.count; return corrente >= 0 ? editori.itemAt(corrente) : null }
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
    function modificate() {
        let n = 0; for (let i = 0; i < schede.count; i++) if (editore(i) && editore(i).modificato) n++; return n }

    function nuova() {
        schede.append({ uid: ++_uid, host: "", percorso: "", lingua: "testo", impronta: "", ora: "", eol: "lf", codifica: "utf-8",
                        scrivibile: true, esiste: false, admin: false, spazi: Core.ui.spaces, tab: Core.ui.tab_width || 4,
                        caricato: true, avviso: "", tipoAvviso: "" })
        mostra(schede.count - 1)
    }
    // apre un file (o passa alla sua scheda)
    function apri(host, percorso, admin) {
        host = host || ""
        if (!percorso) return
        if (!host && percorso.indexOf("~/") === 0) percorso = Core.home + percorso.slice(1)
        let i = indice(host, percorso)
        if (i >= 0 && !admin) { mostra(i); return }
        if (i < 0) {
            // la scheda vuota e intatta di partenza si riusa
            if (schede.count === 1 && !schede.get(0).percorso && editore(0) && editore(0).campo.length === 0 && !editore(0).modificato) schede.remove(0)
            schede.append({ uid: ++_uid, host: host, percorso: percorso, lingua: Sintassi.rileva(percorso, ""), impronta: "", ora: "", eol: "lf",
                            codifica: "utf-8", scrivibile: true, esiste: false, admin: !!admin, spazi: Core.ui.spaces,
                            tab: Core.ui.tab_width || 4, caricato: false, avviso: "", tipoAvviso: "" })
            i = schede.count - 1
        }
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
        Qt.callLater(() => { if (f.ed) f.ed.prendiFuoco() })
        controllaDisco()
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
    function salvaCome(i, poi) {
        const s = schede.get(i)
        if (!s) return
        const dir = s.percorso && !s.host ? s.percorso.slice(0, s.percorso.lastIndexOf("/")) : Core.home
        sceltaFile.apriSalva(dir, s.percorso ? Core.nomeBase(s.percorso) : "", Core.tr("ui.ed_salva_come"), p => {
            if (!p) return
            const vecchia = indice("", p)
            if (vecchia >= 0 && vecchia !== i) { mostra(vecchia); Core.errore = Core.tr("ui.ed_gia_aperto"); return }
            const j = trovaUid(s.uid)
            if (s.host || p !== s.percorso) {
                // un altro file: non deve esserci già (se c'è, si chiede se
                // sovrascriverlo, con la fascia della scheda)
                schede.set(j, { host: "", percorso: p, impronta: "absent", ora: "", esiste: false, admin: false,
                                lingua: s.lingua === "testo" ? Sintassi.rileva(p, "") : s.lingua })
            }
            salva(j, { poi: poi })
        })
    }
    function salvaTutte() { for (let i = 0; i < schede.count; i++) if (editore(i).modificato && schede.get(i).percorso) salva(i) }

    // --- chiudere -------------------------------------------------------------------------
    function chiudiSubito(i) {
        schede.remove(i)
        if (corrente >= schede.count) corrente = schede.count - 1
        else if (i < corrente) corrente--
        if (corrente >= 0) mostra(corrente)
    }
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

    // --- tasti -----------------------------------------------------------------------------
    Shortcut { sequence: "Ctrl+N"; onActivated: f.nuova() }
    Shortcut { sequence: "Ctrl+O"; onActivated: f.apriFile() }
    Shortcut { sequence: "Ctrl+Shift+O"; onActivated: dialogoHost.apri(f.scheda ? f.scheda.host : "", f.scheda && f.scheda.host ? f.scheda.percorso.slice(0, f.scheda.percorso.lastIndexOf("/") + 1) : "") }
    Shortcut { sequence: "Ctrl+S"; onActivated: if (f.corrente >= 0) f.salva(f.corrente) }
    Shortcut { sequence: "Ctrl+Shift+S"; onActivated: if (f.corrente >= 0) f.salvaCome(f.corrente) }
    Shortcut { sequence: "Ctrl+Alt+S"; onActivated: f.salvaTutte() }
    Shortcut { sequence: "Ctrl+W"; onActivated: f.chiudi(f.corrente) }
    Shortcut { sequences: ["Ctrl+Tab", "Ctrl+PgDown"]; onActivated: if (schede.count > 1) f.mostra((f.corrente + 1) % schede.count) }
    Shortcut { sequences: ["Ctrl+Shift+Tab", "Ctrl+PgUp"]; onActivated: if (schede.count > 1) f.mostra((f.corrente + schede.count - 1) % schede.count) }
    Shortcut { sequence: "Ctrl+F"; onActivated: ricerca.apri(false) }
    Shortcut { sequence: "Ctrl+H"; onActivated: ricerca.apri(true) }
    Shortcut { sequence: "F3"; enabled: ricerca.testo !== ""; onActivated: ricerca.trova(true) }
    Shortcut { sequence: "Shift+F3"; enabled: ricerca.testo !== ""; onActivated: ricerca.trova(false) }
    Shortcut { sequences: ["Ctrl+G", "Ctrl+L"]; onActivated: vaiRiga.apri() }
    Shortcut { sequences: ["Ctrl++", "Ctrl+="]; onActivated: Core.salvaUi("font_size", Math.min(40, (Core.ui.font_size || 15) + 1)) }
    Shortcut { sequence: "Ctrl+-"; onActivated: Core.salvaUi("font_size", Math.max(8, (Core.ui.font_size || 15) - 1)) }
    Shortcut { sequence: "Ctrl+0"; onActivated: Core.salvaUi("font_size", 15) }
    Shortcut { sequence: "Ctrl+Q"; onActivated: f.esci() }
    function impostaLingua(x) { if (corrente >= 0) schede.setProperty(corrente, "lingua", x) }
    function cerca(sost, testo) { ricerca.apri(!!sost); if (testo) campoCerca.text = testo }
    function apriDaHost(h, p) { dialogoHost.apri(h || "", p || "") }
    function apriFile() {
        const s = scheda
        const dir = s && s.percorso && !s.host ? s.percorso.slice(0, s.percorso.lastIndexOf("/")) : Core.home
        sceltaFile.multipli = true
        sceltaFile.apri(dir, Core.tr("ui.ed_apri_file"), l => {
            sceltaFile.multipli = false
            for (const p of (Array.isArray(l) ? l : [l])) if (p) f.apri("", p)
        })
    }

    Rectangle { anchors.fill: parent; color: Core.c.background }

    // --- schede ---------------------------------------------------------------------------
    Rectangle {
        id: testa
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: Core.alto(40)
        color: Core.c.surface
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Core.c.inactive_line }
        Flickable {
            id: flSchede
            anchors { left: parent.left; right: azioni.left; top: parent.top; bottom: parent.bottom; rightMargin: 8 }
            contentWidth: filaSchede.width
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            WheelHandler { onWheel: ev => flSchede.contentX = Math.max(0, Math.min(flSchede.contentWidth - flSchede.width, flSchede.contentX - ev.angleDelta.y / 2)) }
            Row {
                id: filaSchede
                height: parent.height
                Repeater {
                    model: schede
                    Item {
                        id: linguetta
                        required property int index
                        required property string percorso
                        required property string host
                        required property bool caricato
                        readonly property bool qui: index === f.corrente
                        readonly property bool cambiata: { editori.count; const e = f.editore(index); return !!e && e.modificato }
                        width: Math.min(260, nome.implicitWidth + 58); height: testa.height
                        Rectangle {
                            anchors.fill: parent
                            color: linguetta.qui ? Core.c.background : sopraL.hovered ? Core.alfa(Core.c.accent, 0.06) : "transparent"
                        }
                        Rectangle { visible: linguetta.qui; anchors { left: parent.left; right: parent.right; top: parent.top } height: 2; color: Core.c.accent }
                        Rectangle { anchors { right: parent.right; top: parent.top; bottom: parent.bottom; margins: 8 } width: 1; color: Core.c.inactive_line }
                        Text {
                            id: nome
                            anchors { left: parent.left; leftMargin: 14; right: chiudiL.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                            elide: Text.ElideMiddle
                            text: (linguetta.host ? linguetta.host + ":" : "") + (linguetta.percorso ? Core.nomeBase(linguetta.percorso) : Core.tr("ui.ed_senza_nome"))
                            color: linguetta.qui ? Core.c.text : Core.c.dim_text
                            font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                            opacity: linguetta.caricato ? 1 : 0.5
                        }
                        HoverHandler { id: sopraL }
                        // (non sul × di chiusura, che ha il suo)
                        TapHandler { acceptedButtons: Qt.LeftButton; onTapped: p => { if (p.position.x < chiudiL.x - 2) f.mostra(linguetta.index) } }
                        TapHandler { acceptedButtons: Qt.MiddleButton; onTapped: f.chiudi(linguetta.index) }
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
        Row {
            id: azioni
            anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
            spacing: 6
            Pulsante { testo: "+"; dimensione: 14; onPremuto: f.nuova() }
            Pulsante { testo: Core.tr("ui.ed_apri"); dimensione: 12; onPremuto: f.apriFile() }
            Pulsante { testo: Core.tr("ui.ed_host_breve"); dimensione: 12; onPremuto: dialogoHost.apri("", "") }
            Pulsante { testo: Core.tr("ui.ed_salva"); dimensione: 12; accento: !!f.ed && f.ed.modificato; onPremuto: if (f.corrente >= 0) f.salva(f.corrente) }
        }
    }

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
        anchors { left: parent.left; right: parent.right; top: fascia.bottom; bottom: ricerca.top }
        Repeater {
            id: editori
            model: schede
            Editor {
                required property int index
                required property var model
                anchors.fill: parent
                visible: index === f.corrente
                lingua: model.lingua
                tab: model.tab
                spazi: model.spazi
                sola: !model.caricato
            }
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

    // --- cerca e sostituisci -------------------------------------------------------------------
    Rectangle {
        id: ricerca
        anchors { left: parent.left; right: parent.right; bottom: stato.top }
        property bool aperta: false
        property bool sostituzione: false
        readonly property string testo: campoCerca.text
        height: aperta ? (sostituzione ? 84 : 44) : 0
        visible: aperta
        color: Core.c.surface
        property var esito: [0, 0]
        readonly property var opzioni: ({ testo: campoCerca.text, regex: bRegex.accento, maiuscole: bMaiuscole.accento, parola: bParola.accento })
        function apri(sost) {
            aperta = true
            sostituzione = sost
            const s = f.ed ? f.ed.campo.selectedText : ""
            if (s && s.indexOf("\n") < 0) campoCerca.text = s
            Qt.callLater(() => { campoCerca.fuoco(); campoCerca.selectAll() })
            conta()
        }
        function chiudi() { aperta = false; if (f.ed) f.ed.prendiFuoco() }
        function trova(avanti) { if (f.ed) { f.ed.trova(opzioni, avanti); conta() } }
        function conta() { esito = f.ed && campoCerca.text ? f.ed.conta(opzioni) : [0, 0] }
        onOpzioniChanged: tConta.restart()
        Timer { id: tConta; interval: 120; onTriggered: ricerca.conta() }
        Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: Core.c.inactive_line }
        Column {
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 8 }
            spacing: 8
            Row {
                spacing: 8
                Campo {
                    id: campoCerca
                    width: Math.min(420, ricerca.width * 0.4)
                    segnaposto: Core.tr("ui.ed_cerca")
                    errore: ricerca.opzioni.regex && campoCerca.text !== "" && !!f.ed && f.ed.espressione(ricerca.opzioni, false) === null
                    Keys.onReturnPressed: ev => ricerca.trova(!(ev.modifiers & Qt.ShiftModifier))
                    Keys.onEnterPressed: ev => ricerca.trova(!(ev.modifiers & Qt.ShiftModifier))
                    Keys.onEscapePressed: ricerca.chiudi()
                    onTextChanged: if (text) Qt.callLater(() => { if (f.ed && !f.ed.campo.selectedText) ricerca.trova(true) })
                }
                Pulsante { id: bMaiuscole; testo: "Aa"; dimensione: 12; onPremuto: accento = !accento }
                Pulsante { id: bParola; testo: "\\b"; dimensione: 12; onPremuto: accento = !accento }
                Pulsante { id: bRegex; testo: ".*"; dimensione: 12; onPremuto: accento = !accento }
                Pulsante { testo: "↑"; dimensione: 12; onPremuto: ricerca.trova(false) }
                Pulsante { testo: "↓"; dimensione: 12; onPremuto: ricerca.trova(true) }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: campoCerca.text === "" ? "" : ricerca.esito[0] === 0 ? Core.tr("ui.ed_nessuna") : ricerca.esito[1] > 0 ? ricerca.esito[1] + "/" + ricerca.esito[0] : String(ricerca.esito[0])
                    color: ricerca.esito[0] === 0 ? Core.c.critical : Core.c.dim_text
                    font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
                }
            }
            Row {
                spacing: 8
                visible: ricerca.sostituzione
                Campo {
                    id: campoSost
                    width: campoCerca.width
                    segnaposto: Core.tr(ricerca.opzioni.regex ? "ui.ed_sostituisci_con_regex" : "ui.ed_sostituisci_con")
                    Keys.onReturnPressed: { if (f.ed) { f.ed.sostituisciUna(ricerca.opzioni, campoSost.text); ricerca.conta() } }
                    Keys.onEnterPressed: { if (f.ed) { f.ed.sostituisciUna(ricerca.opzioni, campoSost.text); ricerca.conta() } }
                    Keys.onEscapePressed: ricerca.chiudi()
                }
                Pulsante { testo: Core.tr("ui.ed_sostituisci"); dimensione: 12; onPremuto: { if (f.ed) { f.ed.sostituisciUna(ricerca.opzioni, campoSost.text); ricerca.conta() } } }
                Pulsante {
                    testo: Core.tr("ui.ed_sostituisci_tutte"); dimensione: 12
                    onPremuto: {
                        if (!f.ed) return
                        const n = f.ed.sostituisciTutte(ricerca.opzioni, campoSost.text, f.ed.campo.selectedText.indexOf("\n") >= 0)
                        Core.avviso = Core.tr("ui.ed_sostituite", n)
                        ricerca.conta()
                    }
                }
            }
        }
        Pulsante { anchors { right: parent.right; top: parent.top; margins: 8 } testo: "×"; dimensione: 13; onPremuto: ricerca.chiudi() }
    }

    // un campo di una riga, semplice
    component Campo: Rectangle {
        id: cm
        property alias text: inp.text
        property string segnaposto: ""
        property bool errore: false
        function selectAll() { inp.selectAll() }
        function fuoco() { inp.forceActiveFocus() }
        height: Core.alto(30)
        color: Core.c.background
        border.width: 1
        border.color: errore ? Core.c.critical : inp.activeFocus ? Core.c.accent : Core.c.inactive_line
        TextInput {
            id: inp
            anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
            verticalAlignment: TextInput.AlignVCenter
            color: Core.c.text; selectionColor: Core.alfa(Core.c.accent, 0.35)
            font.family: Core.car(14, "text"); font.pixelSize: Core.px(14, "text"); font.hintingPreference: Core.nitido(14, "text"); font.letterSpacing: Core.passo(14, "text")
            clip: true; selectByMouse: true
            Text { anchors.verticalCenter: parent.verticalCenter; visible: inp.text === ""; text: cm.segnaposto; color: Core.c.dim_text; font: inp.font }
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
            text: Core.errore ? Core.errore : Core.avviso ? Core.avviso : f.scheda && f.scheda.percorso ? Core.mostra(f.scheda.host, f.scheda.percorso) + (f.scheda.admin ? "  [root]" : "") : ""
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
            Tendina {
                width: 150
                anchors.verticalCenter: parent.verticalCenter
                voci: Core.linguaggi().map(l => ({ id: l.id, text: l.id === "testo" ? Core.tr("ui.ed_testo_semplice") : l.id === "conf" ? Core.tr("ui.ed_configurazione") : l.nome }))
                valore: f.scheda ? f.scheda.lingua : ""
                onScelto: x => f.impostaLingua(x)
            }
            Tendina {
                width: 130
                anchors.verticalCenter: parent.verticalCenter
                voci: [{ id: "t", text: Core.tr("ui.ed_tab") }].concat([2, 3, 4, 8].map(n => ({ id: "s" + n, text: Core.tr("ui.ed_spazi", n) })))
                       .concat([2, 4, 8].map(n => ({ id: "t" + n, text: Core.tr("ui.ed_tab_largo", n) })))
                valore: f.scheda ? (f.scheda.spazi ? "s" + f.scheda.tab : (f.scheda.tab === 4 ? "t" : "t" + f.scheda.tab)) : ""
                onScelto: x => {
                    if (x === "t") schede.set(f.corrente, { spazi: false, tab: 4 })
                    else schede.set(f.corrente, { spazi: x[0] === "s", tab: Number(x.slice(1)) })
                }
            }
            Tendina {
                width: 80
                anchors.verticalCenter: parent.verticalCenter
                voci: [{ id: "lf", text: "LF" }, { id: "crlf", text: "CRLF" }]
                valore: f.scheda ? f.scheda.eol : ""
                // cambiare la fine riga è una modifica: si salva con il nuovo
                onScelto: x => { if (f.scheda && x !== f.scheda.eol) { schede.setProperty(f.corrente, "eol", x); f.ed.salvato = "\u0000"; f.ed._modificato = true } }
            }
            Tendina {
                width: 100
                anchors.verticalCenter: parent.verticalCenter
                voci: [{ id: "utf-8", text: "UTF-8" }, { id: "latin1", text: "Latin-1" }]
                valore: f.scheda ? f.scheda.codifica : ""
                onScelto: x => { if (f.scheda && x !== f.scheda.codifica) { schede.setProperty(f.corrente, "codifica", x); f.ed.salvato = "\u0000"; f.ed._modificato = true } }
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
            Keys.onReturnPressed: vai()
            Keys.onEnterPressed: vai()
            Keys.onEscapePressed: vaiRiga.chiudi()
            function vai() {
                const m = /^\s*(\d+)(?:[:,.\s]+(\d+))?\s*$/.exec(campoRiga.text)
                if (!m) { vaiRiga.chiudi(); return }
                vaiRiga.visible = false
                f.ed.vaiAllaRiga(Math.max(1, Number(m[1])), m[2] ? Number(m[2]) : 1)
            }
        }
    }

    DialogoHost {
        id: dialogoHost
        anchors.fill: parent
        onScelto: (h, p) => f.apri(h, p)
        onChiuso: if (f.ed) f.ed.prendiFuoco()
    }
    Conferma { id: conferma; anchors.fill: parent; onChiuso: if (f.ed) Qt.callLater(() => f.ed.prendiFuoco()) }
    SceltaFile { id: sceltaFile; onVisibleChanged: if (!visible && f.ed) f.ed.prendiFuoco() }
}
