// Core:Project — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il dettaglio dell'attività scelta: titolo, stato, priorità, progetto,
// date (anche "oggi", "+3", "25/12"), ricorrenza, stima, tag, avanzamento,
// note; le sotto-attività, le dipendenze (prima di questa / dopo questa) e
// le ore lavorate, inserite a mano. Ogni campo si salva quando lo si lascia
// (Invio o fuoco altrove); le note poco dopo l'ultima modifica.
import QtQuick

Item {
    id: d
    property var finestra: null
    readonly property var t: Core.dettaglio ? Core.dettaglio.task : null
    readonly property var prima: Core.dettaglio ? Core.dettaglio.before : []
    readonly property var dopo: Core.dettaglio ? Core.dettaglio.after : []
    readonly property var oreLavorate: Core.dettaglio ? Core.dettaglio.time : []
    property string _id: ""

    // i campi seguono l'attività, tranne quello che si sta scrivendo
    function carica() {
        if (!t) return
        const nuova = t.id !== _id
        _id = t.id
        const metti = (campo, v) => { if (nuova || !campo.input.activeFocus) campo.testo = v }
        metti(cTitolo, t.title)
        metti(cInizio, t.start)
        metti(cScadenza, t.due)
        metti(cStima, t.estimate > 0 ? String(t.estimate) : "")
        metti(cTag, (t.tags || []).join(" "))
        if (nuova || !note.activeFocus) { note.text = t.notes; tNote.stop() }
        if (nuova) { cOre.testo = ""; cGiorno.testo = ""; cNota.testo = ""; cSotto.testo = ""; fl.contentY = 0 }
    }
    onTChanged: carica()

    function nomeFiglio(id) {
        for (const x of (Core.dettaglio && Core.dettaglio.children) || []) if (x.id === id) return x.title + ": "
        return Core.perId[id] ? Core.perId[id].title + ": " : "↳ "
    }
    function salva(campo, v) { if (t && JSON.stringify(t[campo]) !== JSON.stringify(v)) Core.cambia(t.id, ({ [campo]: v })) }
    function salvaData(c, campo) {
        const v = Core.leggiData(c.testo)
        if (v === null) { c.errore = true; return }
        c.testo = v
        salva(campo, v)
    }

    Flickable {
        BarraScorrimento {}
        id: fl
        anchors.fill: parent
        visible: !!d.t
        contentHeight: col.implicitHeight + 30
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: col
            x: 16; y: 14
            width: fl.width - 32
            spacing: 12

            // titolo
            CampoTesto {
                id: cTitolo
                width: parent.width
                mono: false
                input.font.pixelSize: Core.px(16, "titles")
                onInvio: { d.salva("title", testo.trim()); input.focus = false }
                input.onActiveFocusChanged: if (!input.activeFocus && d.t && testo.trim() && testo.trim() !== d.t.title) d.salva("title", testo.trim())
            }
            // dove sta: progetto › attività superiori › questa (un clic ci va)
            Item {
                width: parent.width; height: Core.alto(22)
                Briciole {
                    id: dove
                    anchors { left: parent.left; right: vaiCal.visible ? vaiCal.left : parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    height: Core.alto(22)
                    dimensione: 11
                    readonly property var catena: {
                        if (!d.t) return []
                        const r = []
                        let x = d.t.parent ? Core.perId[d.t.parent] : null
                        while (x && r.length < 20) { r.unshift(x); x = x.parent ? Core.perId[x.parent] : null }
                        return r
                    }
                    voci: d.t ? [d.t.project_name ? d.t.project_name + (d.t.wbs ? " · " + d.t.wbs : "") : Core.tr("ui.pj_vista_inbox")]
                                .concat(catena.map(x => x.title)).concat([d.t.title]) : []
                    onScelto: i => {
                        if (i === 0) { if (d.t.project) Core.mostra("project", d.t.project); else Core.mostra("inbox") }
                        else if (i <= catena.length) Core.seleziona(catena[i - 1].id)
                    }
                }
                // la scadenza in Core:Cal
                Pulsante {
                    id: vaiCal
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    visible: !!d.t && !!d.t.due && Core.calendario !== ""
                    height: Core.alto(22); dimensione: 10
                    testo: Core.tr("ui.pj_apri_cal")
                    onPremuto: Core.apriCal(d.t.due)
                }
            }

            Etich { testo: Core.tr("ui.pj_stato") }
            Flow {
                width: parent.width; spacing: 6
                Repeater {
                    model: Core.stati
                    Pulsante {
                        required property string modelData
                        testo: Core.tr("ui.pj_stato_" + modelData); dimensione: 11; height: Core.alto(28)
                        accento: !!d.t && d.t.status === modelData
                        colore: modelData === "todo" ? Core.c.accent : modelData === "cancelled" ? Core.c.dim_text : Core.coloriStato[modelData]
                        onPremuto: d.salva("status", modelData)
                    }
                }
            }

            Row {
                width: parent.width; spacing: 12
                Column {
                    width: (parent.width - 12) / 2; spacing: 5
                    Etich { testo: Core.tr("ui.pj_priorita") }
                    Row {
                        spacing: 4
                        Repeater {
                            model: 4
                            Pulsante {
                                required property int index
                                testo: index === 0 ? "–" : "!".repeat(index); dimensione: 11; height: Core.alto(28); width: 36
                                accento: !!d.t && d.t.priority === index
                                colore: index === 3 ? Core.c.critical : index > 0 ? Core.c.maintenance : Core.c.accent
                                onPremuto: d.salva("priority", index)
                            }
                        }
                    }
                }
                Column {
                    width: (parent.width - 12) / 2; spacing: 5
                    Etich { testo: Core.tr("ui.pj_progetto") }
                    Tendina {
                        width: parent.width
                        voci: [{ id: "", text: Core.tr("ui.pj_vista_inbox") }].concat(Core.progetti.filter(p => p.status !== "archived" || (d.t && p.id === d.t.project)).map(p => ({ id: p.id, text: p.name })))
                        valore: d.t ? d.t.project : ""
                        onScelto: x => d.salva("project", x)
                    }
                }
            }

            Row {
                width: parent.width; spacing: 12
                CampoData { id: cInizio; width: (parent.width - 12) / 2; etichetta: Core.tr("ui.pj_inizio"); campo: "start" }
                CampoData { id: cScadenza; width: (parent.width - 12) / 2; etichetta: Core.tr("ui.pj_scadenza"); campo: "due" }
            }

            Row {
                width: parent.width; spacing: 12
                Column {
                    width: (parent.width - 12) / 2; spacing: 5
                    Etich { testo: Core.tr("ui.pj_ripeti") }
                    Tendina {
                        width: parent.width
                        voci: ["", "daily", "weekly", "weekly:2", "monthly", "yearly"].map(v => ({ id: v, text: Core.tr("ui.pj_ripeti_" + (v || "mai").replace(":", "_")) }))
                        valore: d.t ? d.t.repeat : ""
                        onScelto: x => d.salva("repeat", x)
                    }
                }
                CampoTesto {
                    id: cStima
                    width: (parent.width - 12) / 2
                    etichetta: Core.tr("ui.pj_stima")
                    function applica() {
                        const v = testo.trim().replace(",", ".")
                        const n = v === "" ? 0 : Number(v.replace(/h$/, ""))
                        if (isNaN(n) || n < 0) { errore = true; return }
                        d.salva("estimate", n)
                    }
                    onInvio: applica()
                    input.onActiveFocusChanged: if (!input.activeFocus) applica()
                }
            }

            CampoTesto {
                id: cTag
                width: parent.width
                etichetta: Core.tr("ui.pj_tag").toUpperCase()
                function applica() {
                    const l = testo.split(/[\s,;]+/).map(x => x.replace(/^#/, "").toLowerCase()).filter(x => x)
                    const u = [...new Set(l)].sort()
                    if (JSON.stringify(u) !== JSON.stringify(d.t ? d.t.tags : [])) d.salva("tags", u)
                }
                onInvio: applica()
                input.onActiveFocusChanged: if (!input.activeFocus) applica()
            }

            // avanzamento: a mano senza sotto-attività, calcolato con
            Column {
                width: parent.width; spacing: 6
                Etich { testo: Core.tr("ui.pj_avanzamento") + "  " + (d.t ? d.t.progress_total : 0) + "%" + (d.t && d.t.children > 0 ? "  (" + Core.tr("ui.pj_dalle_sotto") + ")" : "") }
                Rectangle {
                    width: parent.width; height: 6; color: Core.alfa(Core.c.inactive_line, 0.9)
                    Rectangle { width: parent.width * (d.t ? d.t.progress_total : 0) / 100; height: parent.height; color: Core.c.accent }
                    MouseArea {
                        anchors.fill: parent; anchors.margins: -6
                        enabled: !!d.t && d.t.children === 0
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: m => d.salva("progress", Math.round(Math.max(0, Math.min(1, m.x / width)) * 10) * 10)
                    }
                }
            }

            // note
            Column {
                width: parent.width; spacing: 5
                Etich { testo: Core.tr("ui.pj_note") }
                Smussato {
                    width: parent.width; height: Math.max(90, Math.min(300, note.contentHeight + 20)); smusso: 7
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
                            color: Core.c.text; selectionColor: Core.alfa(Core.c.accent, 0.4)
                            selectByMouse: true
                            font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                            onTextChanged: if (activeFocus) tNote.restart()
                            onActiveFocusChanged: if (!activeFocus && tNote.running) { tNote.stop(); d.salva("notes", text) }
                            onCursorRectangleChanged: {
                                if (cursorRectangle.y < fn.contentY) fn.contentY = cursorRectangle.y
                                else if (cursorRectangle.y + cursorRectangle.height > fn.contentY + fn.height) fn.contentY = cursorRectangle.y + cursorRectangle.height - fn.height
                            }
                            Keys.onEscapePressed: focus = false
                        }
                    }
                    Timer { id: tNote; interval: 900; onTriggered: d.salva("notes", note.text) }
                }
            }

            // sotto-attività (solo nei progetti e nella raccolta: l'albero)
            Column {
                width: parent.width; spacing: 5
                Etich { testo: Core.tr("ui.pj_sotto_attivita") + (d.t && d.t.children ? "  " + d.t.children : "") }
                Repeater {
                    model: Core.dettaglio ? Core.dettaglio.children || [] : []
                    Collegata {
                        required property var modelData
                        titolo: (modelData.wbs ? modelData.wbs + "  " : "") + modelData.title
                        stato: modelData.status
                        onApri: Core.seleziona(modelData.id)
                    }
                }
                CampoTesto {
                    id: cSotto
                    width: parent.width
                    mono: false
                    Text {
                        parent: cSotto.input
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !cSotto.input.text && !cSotto.input.activeFocus
                        text: Core.tr("ui.pj_nuova_sotto"); color: Core.c.dim_text
                        font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
                    }
                    onInvio: {
                        const tit = testo.trim()
                        if (!tit || !d.t) return
                        const padre = d.t.id
                        Core.chiedi("save-task", { task: { title: tit, project: d.t.project, parent: padre } }, ok => { if (ok) cSotto.testo = "" })
                    }
                }
            }

            // dipendenze
            Column {
                width: parent.width; spacing: 5
                Item {
                    width: parent.width; height: Core.alto(20)
                    Etich { testo: Core.tr("ui.pj_dipende_da") }
                    Text {
                        anchors.right: parent.right
                        text: "+ " + Core.tr("ui.pj_aggiungi"); color: am.containsMouse ? Core.c.accent : Core.c.dim_text
                        font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
                        MouseArea {
                            id: am; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                const id = d.t.id
                                d.finestra.sceltaAttivita.apri(Core.tr("ui.pj_scegli_dipendenza"), d.t.project, [id].concat(d.prima.map(x => x.depends_on)),
                                    (altra, tipo) => Core.dipendenza(id, altra, tipo, () => Core.caricaDettaglio()))
                            }
                        }
                    }
                }
                Repeater {
                    model: d.prima
                    Collegata {
                        required property var modelData
                        titolo: modelData.title
                        tipo: modelData.kind
                        stato: modelData.status
                        togli: true
                        onApri: Core.seleziona(modelData.depends_on)
                        onTogliClic: Core.togliDipendenza(modelData.task, modelData.depends_on)
                    }
                }
                Text {
                    visible: d.prima.length === 0
                    text: Core.tr("ui.pj_nessuna"); color: Core.alfa(Core.c.dim_text, 0.7)
                    font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
                }
                Etich { visible: d.dopo.length > 0; testo: Core.tr("ui.pj_bloccano"); topPadding: 4 }
                Repeater {
                    model: d.dopo
                    Collegata {
                        required property var modelData
                        titolo: modelData.title
                        tipo: modelData.kind
                        stato: modelData.status
                        onApri: Core.seleziona(modelData.task)
                    }
                }
            }

            // ore
            Column {
                width: parent.width; spacing: 5
                Etich {
                    testo: Core.tr("ui.pj_ore") + "  " + Core.ore(d.t ? d.t.hours : 0) + (d.t && d.t.estimate > 0 ? " / " + Core.ore(d.t.estimate) : "")
                    color: d.t && d.t.estimate > 0 && d.t.hours > d.t.estimate ? Core.c.maintenance : Core.c.dim_text
                }
                Row {
                    width: parent.width; spacing: 6
                    CampoTesto { id: cOre; width: 70; onInvio: aggiungiOre.premuto() }
                    CampoTesto { id: cGiorno; width: 110; onInvio: aggiungiOre.premuto()
                        Text { parent: cGiorno.input; anchors.verticalCenter: parent.verticalCenter; visible: !cGiorno.input.text; text: Core.tr("ui.pj_oggi"); color: Core.c.dim_text; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text") }
                    }
                    CampoTesto { id: cNota; width: parent.width - 70 - 110 - aggiungiOre.width - 18; mono: false; onInvio: aggiungiOre.premuto()
                        Text { parent: cNota.input; anchors.verticalCenter: parent.verticalCenter; visible: !cNota.input.text; text: Core.tr("ui.pj_nota"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles") }
                    }
                    Pulsante {
                        id: aggiungiOre
                        testo: "+"; dimensione: 14; width: 34; height: 34; accento: true
                        onPremuto: {
                            // 1.5, 1,5, 1:30, 90m
                            let v = cOre.testo.trim().replace(",", "."), h
                            let m = v.match(/^(\d+):(\d{1,2})$/)
                            if (m) h = Number(m[1]) + Number(m[2]) / 60
                            else if ((m = v.match(/^(\d+(?:\.\d+)?)m$/))) h = Number(m[1]) / 60
                            else h = Number(v.replace(/h$/, ""))
                            if (!v || isNaN(h) || h <= 0 || h > 24) { cOre.errore = true; return }
                            const g = Core.leggiData(cGiorno.testo)
                            if (g === null) { cGiorno.errore = true; return }
                            Core.aggiungiOre(d.t.id, h, g, cNota.testo, ok => { if (ok) { cOre.testo = ""; cNota.testo = "" } })
                        }
                    }
                }
                Repeater {
                    model: d.oreLavorate.slice(0, 50)
                    Item {
                        required property var modelData
                        width: col.width; height: Core.alto(26)
                        Text {
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            text: Core.dataBreve(parent.modelData.day) + "   " + Core.ore(parent.modelData.hours)
                            color: Core.c.text; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                        }
                        Text {
                            anchors { left: parent.left; leftMargin: 130; right: x.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                            text: (d.t && parent.modelData.task !== d.t.id ? d.nomeFiglio(parent.modelData.task) : "") + parent.modelData.note
                            elide: Text.ElideRight
                            color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
                        }
                        Text {
                            id: x
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            text: "✕"; color: xm.containsMouse ? Core.c.critical : Core.c.dim_text; font.pixelSize: Core.px(12, "titles")
                            MouseArea { id: xm; anchors.fill: parent; anchors.margins: -5; hoverEnabled: true; onClicked: Core.togliOre(parent.parent.modelData.id) }
                        }
                    }
                }
            }

            Item {
                width: parent.width; height: Core.alto(40)
                Text {
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                    text: d.t ? Core.tr("ui.pj_creata", d.t.created.slice(0, 10)) + (d.t.done_at ? "  ·  " + Core.tr("ui.pj_chiusa_il", d.t.done_at.slice(0, 10)) : "") : ""
                    color: Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
                Pulsante {
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    testo: Core.tr("ui.pj_elimina"); dimensione: 11; height: Core.alto(28)
                    colore: Core.c.critical; contorno: true
                    onPremuto: d.finestra.eliminaSelezionata()
                }
            }
        }
    }

    component Etich: Text {
        property alias testo: et.text
        id: et
        color: Core.c.dim_text
        font.capitalization: Font.AllUppercase
        font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles", "", 2)
    }
    component CampoData: Column {
        id: cd
        property string campo: ""
        property alias etichetta: cc.etichetta
        property alias testo: cc.testo
        property alias input: cc.input
        property alias errore: cc.errore
        spacing: 4
        CampoTesto {
            id: cc
            width: cd.width
            onInvio: d.salvaData(cc, cd.campo)
            input.onActiveFocusChanged: if (!input.activeFocus && d.t && cc.testo !== d.t[cd.campo]) d.salvaData(cc, cd.campo)
        }
        Row {
            spacing: 4
            Repeater {
                model: [["ui.pj_oggi", 0], ["+1", 1], ["+7", 7], ["✕", -1]]
                Text {
                    required property var modelData
                    text: modelData[0].indexOf("ui.") === 0 ? Core.tr(modelData[0]) : modelData[0]
                    color: qm.containsMouse ? Core.c.accent : Core.c.dim_text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                    rightPadding: 6
                    MouseArea {
                        id: qm; anchors.fill: parent; anchors.margins: -3; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: { cc.testo = parent.modelData[1] < 0 ? "" : Core.oggiIso(parent.modelData[1]); d.salvaData(cc, cd.campo) }
                    }
                }
            }
        }
    }
    component Collegata: Rectangle {
        id: cl
        property string titolo: ""
        property string tipo: ""
        property string stato: ""
        property bool togli: false
        signal apri()
        signal togliClic()
        width: col.width; height: Core.alto(28)
        color: clm.containsMouse ? Core.alfa(Core.c.accent, 0.08) : Core.alfa(Core.c.surface, 0.6)
        MouseArea { id: clm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: cl.apri() }
        Rectangle {
            id: pt
            anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
            width: 8; height: 8; radius: 4
            color: Core.coloriStato[cl.stato] || Core.c.dim_text
        }
        Text {
            id: tp
            anchors { left: pt.right; leftMargin: 8; verticalCenter: parent.verticalCenter }
            visible: cl.tipo !== ""
            text: cl.tipo; color: Core.c.dim_text; font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
        }
        Text {
            anchors { left: tp.visible ? tp.right : pt.right; leftMargin: 8; right: tx.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
            text: cl.titolo; elide: Text.ElideRight
            color: cl.stato === "done" || cl.stato === "cancelled" ? Core.c.dim_text : Core.c.text
            font.strikeout: cl.stato === "cancelled"
            font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
        }
        Text {
            id: tx
            anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
            visible: cl.togli
            text: "✕"; color: txm.containsMouse ? Core.c.critical : Core.c.dim_text; font.pixelSize: Core.px(12, "titles")
            MouseArea { id: txm; anchors.fill: parent; anchors.margins: -5; hoverEnabled: true; onClicked: cl.togliClic() }
        }
    }
}
