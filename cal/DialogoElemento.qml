// Core:Cal — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Nuovo evento o attività, o modifica di uno esistente: titolo, calendario,
// date (cambiando l'inizio la fine si sposta con lui, finché non la si
// tocca), tutto il giorno, ripetizione, promemoria, luogo, categorie, note;
// per le attività scadenza, priorità e completamento. Le occorrenze di una
// ripetizione chiedono se la modifica vale solo per loro o per la serie.
// Le proprietà che il dialogo non mostra restano com'erano.
import QtQuick

Item {
    id: d
    required property var finestra
    property bool aperto: false
    property var orig: null                 // elemento aperto (null: nuovo)
    property string tipo: "event"
    property bool sola: false               // calendario in sola lettura
    property bool intero: false
    property string calendario: ""
    property string ricorrenza: ""
    property string promemoria: ""
    property int priorita: 0
    property bool fatta: false
    property real durata: 3600000
    property bool fineToccata: false
    property bool _carico: false
    signal chiuso()
    visible: aperto
    z: 60

    readonly property var preRicorrenze: ["", "FREQ=DAILY", "FREQ=WEEKLY", "FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR", "FREQ=MONTHLY", "FREQ=YEARLY"]
    readonly property var vociRicorrenza: {
        const t = ["ui.cal_rip_mai", "ui.cal_rip_giorno", "ui.cal_rip_settimana", "ui.cal_rip_feriali", "ui.cal_rip_mese", "ui.cal_rip_anno"]
        return preRicorrenze.map((r, i) => ({ id: r, text: Core.tr(t[i]) })).concat([{ id: "custom", text: Core.tr("ui.cal_rip_personale") }])
    }
    readonly property var vociPromemoria: {
        const l = [{ id: "", text: Core.tr("ui.cal_prom_nessuno") }]
        const min = (intero && tipo === "event") ? [-540, 900, 2340, 9540] : [0, 5, 10, 15, 30, 60, 120, 1440, 2880]
        for (const m of min) l.push({ id: String(m), text: testoPromemoria(m) })
        if (promemoria !== "" && !min.some(m => String(m) === promemoria)) l.push({ id: promemoria, text: testoPromemoria(Number(promemoria)) })
        return l
    }
    function testoPromemoria(m) {
        if (intero && tipo === "event") {
            // rispetto alla mezzanotte d'inizio: -540 = alle 9 del giorno stesso
            const giorni = Math.ceil(m / 1440), ora = (giorni * 1440 - m) / 60
            const h = Core.due(Math.floor(ora)) + ":" + Core.due(Math.round((ora % 1) * 60))
            return giorni <= 0 ? Core.tr("ui.cal_prom_giorno_stesso", h) : Core.tr(giorni === 1 ? "ui.cal_prom_giorni_prima_1" : "ui.cal_prom_giorni_prima", giorni, h)
        }
        if (m === 0) return Core.tr("ui.cal_prom_all_inizio")
        if (m % 1440 === 0) return Core.trN("ui.cal_prom_giorni", m / 1440)
        if (m % 60 === 0) return Core.trN("ui.cal_prom_ore", m / 60)
        return Core.trN("ui.cal_prom_minuti", m)
    }
    readonly property var vociCalendario: Core.calendari
        .filter(c => !c.read_only || c.id === calendario)
        .filter(c => !c.components || c.components.indexOf(tipo === "todo" ? "VTODO" : "VEVENT") >= 0 || c.id === calendario)
        .map(c => ({ id: c.id, text: c.name, dettaglio: c.account ? ((Core.account.find(a => a.id === c.account) || {}).name || c.account) : "" }))
    readonly property var vociPriorita: [
        { id: "0", text: Core.tr("ui.cal_prio_nessuna") }, { id: "1", text: Core.tr("ui.cal_prio_alta") },
        { id: "5", text: Core.tr("ui.cal_prio_media") }, { id: "9", text: Core.tr("ui.cal_prio_bassa") }]

    // --- apertura --------------------------------------------------------------------
    function calPredefinito(t) {
        const ok = c => !c.read_only && !c.hidden && (!c.components || c.components.indexOf(t === "todo" ? "VTODO" : "VEVENT") >= 0)
        const c = Core.calendari.find(ok) || Core.calendari.find(c => !c.read_only)
        return c ? c.id : ""
    }
    function nuovo(t, s, giornoIntero, tieni) {
        orig = null; tipo = t; sola = false
        _carico = true
        calendario = calPredefinito(t)
        // tieni: cambiando tra evento e attività resta quello già scritto
        if (!tieni) { titolo.testo = ""; luogo.testo = ""; categorie.testo = ""; note.text = "" }
        ricorrenza = ""; regola.testo = ""; priorita = 0; fatta = false
        intero = !!giornoIntero
        durata = intero ? 86400000 : 3600000
        if (t === "todo") {
            mettiData(dataI, oraI, null)
            intero = true
            promemoria = ""
        } else {
            mettiData(dataI, oraI, s)
            // tutto il giorno: la fine mostrata è l'ultimo giorno (incluso)
            mettiData(dataF, oraF, intero ? s : new Date(s.getTime() + durata))
            promemoria = intero ? "-540" : "15"
        }
        fineToccata = false
        _carico = false
        aperto = true
        Core.risincronizza()
        titolo.input.forceActiveFocus()
        if (!calendario) Core.errore = Core.tr("ui.cal_nessun_calendario")
    }
    function modifica(e) {
        orig = e; tipo = e.type; sola = !!e.read_only
        _carico = true
        calendario = e.calendar
        titolo.testo = e.summary || ""; luogo.testo = e.location || ""
        categorie.testo = (e.categories || []).join(", "); note.text = e.description || ""
        priorita = e.priority || 0
        fatta = Core.fatta(e)
        const r = e.rrule || ""
        ricorrenza = preRicorrenze.indexOf(r) >= 0 ? r : "custom"
        regola.testo = r
        promemoria = e.alarms && e.alarms.length ? String(e.alarms[0].minutes) : ""
        if (e.type === "todo") {
            intero = !e.due || !!e.due_all_day
            mettiData(dataI, oraI, e.due ? new Date(e.due) : null)
        } else {
            intero = !!e.all_day
            const s = new Date(e.start)
            let f = e.end ? new Date(e.end) : new Date(s.getTime() + (intero ? 86400000 : 0))
            durata = f - s
            mettiData(dataI, oraI, s)
            // tutto il giorno: la fine mostrata è l'ultimo giorno (inclusa)
            mettiData(dataF, oraF, intero ? Core.piuGiorni(f, -1) : f)
        }
        fineToccata = false
        _carico = false
        aperto = true
        Core.risincronizza()
        if (!sola) titolo.input.forceActiveFocus(); else pannello.forceActiveFocus()
    }
    // inizio di un evento nuovo dal giorno nei campi (o la prossima ora di oggi)
    function inizioPredefinito() {
        const g = Core.leggiData(dataI.testo) || finestra.giorno
        const o = new Date()
        return new Date(g.getFullYear(), g.getMonth(), g.getDate(), Math.min(23, o.getHours() + 1), 0)
    }
    function mettiData(cd, co, t) {
        cd.testo = t ? Core.giornoIso(t) : ""
        co.testo = t ? Core.oraIso(t) : ""
    }
    function chiudi() { aperto = false; Core.errore = ""; chiuso() }

    // l'inizio cambia: la fine lo segue (se non è stata cambiata a mano)
    function inizioCambiato() {
        if (_carico || tipo !== "event" || fineToccata) return
        const s = Core.leggiData(dataI.testo, intero ? null : oraI.testo)
        if (!s) return
        _carico = true
        const f = new Date(s.getTime() + (intero ? Math.max(0, durata - 86400000) : durata))
        mettiData(dataF, oraF, f)
        _carico = false
    }
    function fineCambiata() {
        if (_carico) return
        fineToccata = true
        const s = Core.leggiData(dataI.testo, intero ? null : oraI.testo)
        const f = Core.leggiData(dataF.testo, intero ? null : oraF.testo)
        if (s && f) durata = intero ? f - s + 86400000 : f - s
    }

    // --- salvataggio ----------------------------------------------------------------
    function salva() {
        if (sola) { chiudi(); return }
        const x = Object.assign({}, orig || {})
        x.type = tipo
        x.calendar = calendario
        x.summary = titolo.testo.trim()
        if (!x.summary) { titolo.errore = true; titolo.input.forceActiveFocus(); return }
        x.location = luogo.testo.trim()
        x.description = note.text
        x.categories = categorie.testo.split(",").map(s => s.trim()).filter(s => s)
        x.rrule = ricorrenza === "custom" ? regola.testo.trim().replace(/^RRULE:/i, "") : ricorrenza
        if (tipo === "event") {
            const s = Core.leggiData(dataI.testo, intero ? null : oraI.testo)
            if (!s) { dataI.errore = true; oraI.errore = !intero; return }
            let f = Core.leggiData(dataF.testo, intero ? null : oraF.testo)
            if (!f) { dataF.errore = true; oraF.errore = !intero; return }
            if (intero) f = Core.piuGiorni(f, 1)
            if (f < s) { dataF.errore = true; return }
            x.start = Core.rfc(s); x.end = Core.rfc(f); x.all_day = intero
        } else {
            if (dataI.testo.trim()) {
                const s = Core.leggiData(dataI.testo, intero ? null : (oraI.testo.trim() || "12:00"))
                if (!s) { dataI.errore = true; return }
                x.due = Core.rfc(s); x.due_all_day = intero || !oraI.testo.trim()
            } else { delete x.due; x.due_all_day = false }
            x.priority = priorita
            if (fatta !== Core.fatta(orig || {})) {
                if (fatta) { x.status = "COMPLETED"; x.completed = Core.rfc(new Date()); x.percent = 100 }
                else { x.status = "NEEDS-ACTION"; delete x.completed; x.percent = 0 }
            }
        }
        const altri = (x.alarms || []).slice(1)
        x.alarms = (promemoria !== "" ? [{ minutes: Number(promemoria) }] : []).concat(altri)
        const daCal = orig && orig.calendar !== x.calendar ? orig.calendar : ""
        const fai = ambito => Core.salva(x, ambito, daCal, ok => { if (ok) d.chiudi() })
        // un'occorrenza: solo lei o tutta la serie (cambiando calendario: la serie)
        if (orig && orig.recurring && orig.recurrence_id && !daCal) {
            finestra.chiedi(Core.tr("ui.cal_ricorrente"), Core.tr("ui.cal_ricorrente_testo"), [
                { testo: Core.tr("ui.annulla") },
                { testo: Core.tr("ui.cal_tutta_la_serie"), azione: () => fai("all") },
                { testo: Core.tr("ui.cal_solo_questa"), accento: true, azione: () => fai("this") }])
        } else fai("all")
    }
    function elimina() {
        const e = orig
        if (e.recurring && e.recurrence_id) {
            finestra.chiedi(Core.tr("ui.cal_elimina_ricorrente"), Core.tr("ui.cal_elimina_ricorrente_testo", e.summary), [
                { testo: Core.tr("ui.annulla") },
                { testo: Core.tr("ui.cal_tutta_la_serie"), pericolo: true, azione: () => Core.elimina(e, "all", ok => { if (ok) d.chiudi() }) },
                { testo: Core.tr("ui.cal_solo_questa"), accento: true, azione: () => Core.elimina(e, "this", ok => { if (ok) d.chiudi() }) }])
        } else {
            finestra.chiedi(Core.tr(e.type === "todo" ? "ui.cal_elimina_attivita" : "ui.cal_elimina_evento"), Core.tr("ui.cal_elimina_testo", e.summary), [
                { testo: Core.tr("ui.annulla") },
                { testo: Core.tr("ui.cal_elimina"), pericolo: true, azione: () => Core.elimina(e, "all", ok => { if (ok) d.chiudi() }) }])
        }
    }

    // --- aspetto -------------------------------------------------------------------------
    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.7) }
    MouseArea { anchors.fill: parent; onClicked: d.chiudi() }
    Smussato {
        id: pannello
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 640)
        height: Math.min(parent.height - 40, colonna.implicitHeight + 40 + 50)
        riempimento: Core.c.panel; linea: Core.c.accent
        onHeightChanged: Core.risincronizza()
        Keys.onEscapePressed: d.chiudi()
        MouseArea { anchors.fill: parent }
        Flickable {
            BarraScorrimento {}
            id: scorri
            anchors { fill: parent; margins: 20; bottomMargin: 66 }
            contentHeight: colonna.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: colonna
                width: scorri.width
                spacing: 12
                enabled: !d.sola
                Row {
                    spacing: 12
                    Text {
                        text: d.orig ? (d.tipo === "todo" ? Core.tr("ui.cal_modifica_attivita") : Core.tr("ui.cal_modifica_evento"))
                                     : (d.tipo === "todo" ? Core.tr("ui.cal_nuova_attivita") : Core.tr("ui.cal_nuovo_evento"))
                        color: Core.c.accent
                        font.family: Core.car(16, "titles"); font.pixelSize: Core.px(16, "titles"); font.hintingPreference: Core.nitido(16, "titles"); font.letterSpacing: Core.passo(16, "titles", "", 1); font.weight: Font.Bold
                    }
                    Text {
                        visible: d.sola
                        text: "🔒 " + Core.tr("ui.cal_sola_lettura"); color: Core.c.maintenance
                        font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
                    }
                }
                // nuovo: evento o attività
                Row {
                    visible: !d.orig
                    spacing: 8
                    Pulsante { testo: Core.tr("ui.cal_evento"); dimensione: 12; height: Core.alto(28); accento: d.tipo === "event"; onPremuto: if (d.tipo !== "event") d.nuovo("event", d.inizioPredefinito(), false, true) }
                    Pulsante { testo: Core.tr("ui.cal_attivita_1"); dimensione: 12; height: Core.alto(28); accento: d.tipo === "todo"; onPremuto: if (d.tipo !== "todo") d.nuovo("todo", null, false, true) }
                }
                CampoTesto {
                    id: titolo
                    width: parent.width
                    etichetta: Core.tr("ui.cal_titolo")
                    mono: false
                    onInvio: d.salva()
                    Keys.onEscapePressed: d.chiudi()
                }
                Row {
                    width: parent.width
                    spacing: 12
                    Column {
                        width: (parent.width - 12) / 2
                        spacing: 5
                        Text { text: Core.tr("ui.cal_calendario"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2) }
                        Tendina {
                            width: parent.width
                            voci: d.vociCalendario
                            valore: d.calendario
                            onScelto: x => d.calendario = x
                        }
                    }
                    Item {
                        width: (parent.width - 12) / 2; height: Core.alto(54)
                        Interruttore {
                            anchors { left: parent.left; bottom: parent.bottom; bottomMargin: 6 }
                            testo: d.tipo === "todo" ? Core.tr("ui.cal_senza_ora") : Core.tr("ui.cal_tutto_il_giorno_t")
                            acceso: d.intero
                            onCambiato: x => { d.intero = x; if (d.tipo === "event") { d.durata = x ? 86400000 : 3600000; d.fineToccata = false; d.inizioCambiato() } }
                        }
                    }
                }
                // date
                Row {
                    width: parent.width
                    spacing: 12
                    CampoTesto {
                        id: dataI
                        width: (parent.width - 36) / 4 + 40
                        etichetta: d.tipo === "todo" ? Core.tr("ui.cal_scadenza") : Core.tr("ui.cal_inizio")
                        aiuto: d.tipo === "todo" && !dataI.testo ? Core.tr("ui.cal_formato_data") : ""
                        onModificato: d.inizioCambiato()
                        onInvio: d.salva()
                    }
                    CampoTesto {
                        id: oraI
                        width: (parent.width - 36) / 4 - 40
                        visible: !d.intero
                        etichetta: Core.tr("ui.cal_ora")
                        onModificato: d.inizioCambiato()
                        onInvio: d.salva()
                    }
                    CampoTesto {
                        id: dataF
                        visible: d.tipo === "event"
                        width: (parent.width - 36) / 4 + 40
                        etichetta: Core.tr("ui.cal_fine")
                        onModificato: d.fineCambiata()
                        onInvio: d.salva()
                    }
                    CampoTesto {
                        id: oraF
                        visible: d.tipo === "event" && !d.intero
                        width: (parent.width - 36) / 4 - 40
                        etichetta: Core.tr("ui.cal_ora")
                        onModificato: d.fineCambiata()
                        onInvio: d.salva()
                    }
                }
                Row {
                    width: parent.width
                    spacing: 12
                    Column {
                        width: (parent.width - 12) / 2
                        spacing: 5
                        Text { text: Core.tr("ui.cal_ripeti"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2) }
                        Tendina {
                            width: parent.width
                            voci: d.vociRicorrenza
                            valore: d.ricorrenza
                            onScelto: x => { d.ricorrenza = x; if (x === "custom" && !regola.testo) regola.testo = "FREQ=WEEKLY;INTERVAL=2"; if (x === "custom") regola.input.forceActiveFocus() }
                        }
                    }
                    Column {
                        width: (parent.width - 12) / 2
                        spacing: 5
                        visible: d.tipo === "event" || !!dataI.testo
                        Text { text: Core.tr("ui.cal_promemoria"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2) }
                        Tendina {
                            width: parent.width
                            voci: d.vociPromemoria
                            valore: d.promemoria
                            onScelto: x => d.promemoria = x
                        }
                    }
                }
                CampoTesto {
                    id: regola
                    width: parent.width
                    visible: d.ricorrenza === "custom"
                    etichetta: "RRULE"
                    aiuto: Core.tr("ui.cal_rrule_aiuto")
                    onInvio: d.salva()
                }
                // attività: priorità e completamento
                Row {
                    visible: d.tipo === "todo"
                    width: parent.width
                    spacing: 12
                    Column {
                        width: (parent.width - 12) / 2
                        spacing: 5
                        Text { text: Core.tr("ui.cal_priorita"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2) }
                        Tendina {
                            width: parent.width
                            voci: d.vociPriorita
                            valore: String(d.priorita === 0 ? 0 : d.priorita <= 4 ? 1 : d.priorita === 5 ? 5 : 9)
                            onScelto: x => d.priorita = Number(x)
                        }
                    }
                    Item {
                        width: (parent.width - 12) / 2; height: Core.alto(54)
                        Interruttore {
                            anchors { left: parent.left; bottom: parent.bottom; bottomMargin: 6 }
                            testo: Core.tr("ui.cal_completata")
                            acceso: d.fatta
                            onCambiato: x => d.fatta = x
                        }
                    }
                }
                CampoTesto {
                    id: luogo
                    width: parent.width
                    visible: d.tipo === "event" || !!luogo.testo
                    etichetta: Core.tr("ui.cal_luogo")
                    mono: false
                    onInvio: d.salva()
                }
                CampoTesto {
                    id: categorie
                    width: parent.width
                    etichetta: Core.tr("ui.cal_categorie")
                    aiuto: Core.tr("ui.cal_categorie_aiuto")
                    mono: false
                    onInvio: d.salva()
                }
                Column {
                    width: parent.width
                    spacing: 5
                    Text { text: Core.tr("ui.cal_note"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2) }
                    Smussato {
                        width: parent.width; height: 110; smusso: 7
                        riempimento: Core.c.surface
                        linea: note.activeFocus ? Core.c.accent : Core.c.inactive_line
                        Flickable {
                            BarraScorrimento {}
                            id: fn
                            anchors { fill: parent; margins: 10 }
                            contentHeight: note.contentHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            TextEdit {
                                id: note
                                width: fn.width
                                wrapMode: TextEdit.Wrap
                                color: Core.c.text
                                selectionColor: Core.alfa(Core.c.accent, 0.4)
                                selectByMouse: true
                                readOnly: d.sola
                                font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                                onCursorRectangleChanged: {
                                    if (cursorRectangle.y < fn.contentY) fn.contentY = cursorRectangle.y
                                    else if (cursorRectangle.y + cursorRectangle.height > fn.contentY + fn.height) fn.contentY = cursorRectangle.y + cursorRectangle.height - fn.height
                                }
                                Keys.onEscapePressed: d.chiudi()
                            }
                        }
                    }
                }
                Text {
                    visible: !!d.orig && !!d.orig.url
                    text: d.orig && d.orig.url ? "<a href=\"" + d.orig.url + "\">" + d.orig.url + "</a>" : ""
                    textFormat: Text.StyledText
                    linkColor: Core.c.accent
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                    onLinkActivated: l => Qt.openUrlExternally(l)
                }
            }
        }
        // bottoni
        Item {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 20 }
            height: Core.alto(34)
            Pulsante {
                visible: !!d.orig && !d.sola
                testo: Core.tr("ui.cal_elimina"); dimensione: 13; colore: Core.c.critical
                onPremuto: d.elimina()
            }
            Row {
                anchors.right: parent.right
                spacing: 8
                Pulsante { visible: !d.sola; testo: Core.tr("ui.annulla"); dimensione: 13; onPremuto: d.chiudi() }
                Pulsante { testo: d.sola ? Core.tr("ui.cal_chiudi") : Core.tr("ui.cal_salva"); dimensione: 13; accento: true; onPremuto: d.salva() }
            }
        }
    }
}
