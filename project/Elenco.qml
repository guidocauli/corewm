// Core:Project — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// L'elenco delle attività: piatto nelle viste personali (con il progetto
// di ognuna), ad albero WBS nella vista di un progetto (numerazione,
// rientri, rami da piegare, avanzamento dei rami). Il modello tiene solo
// gli ID, nello stesso ordine: se cambiano solo i dati l'elenco non si
// ricostruisce e non salta.
// Tasti: ↑↓ scelta, Spazio chiusa/riaperta, Invio o F2 titolo, Canc
// elimina, nell'albero Tab sotto la precedente, Maiusc+Tab fuori, Alt+↑↓
// sposta tra le sorelle, ←→ piega e apre.
import QtQuick

FocusScope {
    id: el
    property var finestra: null
    readonly property bool albero: Core.modo === "tree" && !Core.filtroTag && !Core.cerca
    property var piegati: ({})          // id → true (solo per questa sessione)
    property string inModifica: ""

    // le righe da mostrare (nell'albero: senza i rami piegati)
    readonly property var righe: {
        const out = []
        let sotto = -1
        for (const t of Core.attivita) {
            if (el.albero) {
                if (sotto >= 0 && t.level > sotto) continue
                sotto = piegati[t.id] && t.children > 0 ? t.level : -1
            }
            out.push(t.id)
        }
        return out
    }
    ListModel { id: modello }
    onRigheChanged: sincronizza()
    function sincronizza() {
        const r = righe
        let uguali = r.length === modello.count
        for (let i = 0; uguali && i < r.length; i++) uguali = modello.get(i).tid === r[i]
        if (uguali) return
        const y = lista.contentY - lista.originY
        modello.clear()
        for (const id of r) modello.append({ tid: id })
        lista.contentY = lista.originY + Math.max(0, Math.min(y, lista.contentHeight - lista.height))
        // la scelta resta visibile
        const i = r.indexOf(Core.selezionata)
        if (i >= 0) lista.currentIndex = i
    }
    Connections {
        target: Core
        function onSelezionataChanged() {
            const i = el.righe.indexOf(Core.selezionata)
            if (i >= 0 && lista.currentIndex !== i) { lista.currentIndex = i; lista.positionViewAtIndex(i, ListView.Contain) }
        }
    }

    function scegli(i) {
        if (i < 0 || i >= righe.length) return
        lista.currentIndex = i
        lista.positionViewAtIndex(i, ListView.Contain)
        Core.seleziona(righe[i])
    }
    readonly property var corrente: Core.perId[Core.selezionata] || null

    // sorelle (stesso padre, nell'ordine dell'albero)
    function sorelle(t) { return Core.attivita.filter(x => x.parent === t.parent && x.project === t.project) }
    function rientra() {
        const t = corrente
        if (!albero || !t) return
        const s = sorelle(t), i = s.findIndex(x => x.id === t.id)
        if (i > 0) { piegati[s[i - 1].id] = false; piegatiChanged(); Core.sposta(t.id, s[i - 1].id, "") }
    }
    function esci() {
        const t = corrente
        if (!albero || !t || !t.parent) return
        const p = Core.perId[t.parent]
        if (!p) return
        const s = sorelle(p), i = s.findIndex(x => x.id === p.id)
        Core.sposta(t.id, p.parent, i + 1 < s.length ? s[i + 1].id : "")
    }
    function muovi(d) {
        const t = corrente
        if (!albero || !t) return
        const s = sorelle(t), i = s.findIndex(x => x.id === t.id)
        if (d < 0 && i > 0) Core.sposta(t.id, t.parent, s[i - 1].id)
        if (d > 0 && i + 1 < s.length) Core.sposta(t.id, t.parent, i + 2 < s.length ? s[i + 2].id : "")
    }
    function piega(t, si) {
        if (!t || t.children === 0) return false
        const p = Object.assign({}, piegati)
        p[t.id] = si
        piegati = p
        return true
    }

    Keys.onPressed: e => {
        const i = lista.currentIndex
        if (e.key === Qt.Key_Down && !(e.modifiers & Qt.AltModifier)) { scegli(Math.min(righe.length - 1, i + 1)); e.accepted = true }
        else if (e.key === Qt.Key_Up && !(e.modifiers & Qt.AltModifier)) { scegli(Math.max(0, i - 1)); e.accepted = true }
        else if (e.key === Qt.Key_Home) { scegli(0); e.accepted = true }
        else if (e.key === Qt.Key_End) { scegli(righe.length - 1); e.accepted = true }
        else if (!corrente) return
        else if (e.key === Qt.Key_Space) { Core.chiudi(corrente); e.accepted = true }
        else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_F2) { inModifica = corrente.id; e.accepted = true }
        else if (e.key === Qt.Key_Delete) { finestra.eliminaSelezionata(); e.accepted = true }
        else if (e.key === Qt.Key_Tab) { rientra(); e.accepted = true }
        else if (e.key === Qt.Key_Backtab) { esci(); e.accepted = true }
        else if (e.key === Qt.Key_Up && (e.modifiers & Qt.AltModifier)) { muovi(-1); e.accepted = true }
        else if (e.key === Qt.Key_Down && (e.modifiers & Qt.AltModifier)) { muovi(1); e.accepted = true }
        else if (e.key === Qt.Key_Left && albero) {
            if (!piega(corrente, true) && corrente.parent) Core.seleziona(corrente.parent)
            e.accepted = true
        }
        else if (e.key === Qt.Key_Right && albero) { piega(corrente, false); e.accepted = true }
    }

    ListView {
        BarraScorrimento {}
        id: lista
        anchors { fill: parent; topMargin: 6 }
        model: modello
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        currentIndex: -1
        highlightFollowsCurrentItem: false
        reuseItems: true
        delegate: Riga {}
    }

    component Riga: Rectangle {
        id: r
        required property string tid
        required property int index
        readonly property var t: Core.perId[tid] || ({ title: "", tags: [], level: 0, children: 0 })
        readonly property bool scelta: Core.selezionata === tid
        readonly property bool chiusa: t.status === "done" || t.status === "cancelled"
        readonly property int rientro: el.albero ? t.level * 22 : 0
        width: lista.width; height: Core.alto(40)
        color: scelta ? Core.alfa(Core.c.accent, el.activeFocus ? 0.18 : 0.1) : rm.containsMouse ? Core.alfa(Core.c.accent, 0.06) : "transparent"
        Rectangle { visible: r.scelta; width: 3; height: parent.height; color: Core.c.accent }
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 14 } height: 1; color: Core.alfa(Core.c.inactive_line, 0.5) }
        MouseArea {
            id: rm
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton
            onClicked: { el.forceActiveFocus(); Core.seleziona(r.tid) }
            onDoubleClicked: { Core.seleziona(r.tid); el.inModifica = r.tid }
        }
        // piega / apri
        Text {
            id: freccia
            x: 10 + r.rientro; width: 16
            anchors.verticalCenter: parent.verticalCenter
            visible: el.albero && r.t.children > 0
            text: el.piegati[r.tid] ? "▸" : "▾"
            color: Core.c.dim_text; font.pixelSize: Core.px(12, "titles"); horizontalAlignment: Text.AlignHCenter
            MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: el.piega(r.t, !el.piegati[r.tid]) }
        }
        // casella: chiusa / riaperta
        Rectangle {
            id: casella
            x: 30 + r.rientro
            anchors.verticalCenter: parent.verticalCenter
            width: 16; height: 16
            color: r.t.status === "done" ? Core.alfa(Core.coloriStato.done, 0.85) : "transparent"
            border.width: 1
            border.color: r.t.status === "doing" ? Core.c.accent : r.t.status === "waiting" ? Core.c.maintenance
                          : r.t.priority === 3 ? Core.c.critical : r.chiusa ? Core.coloriStato.done : Core.c.dim_text
            Text { anchors.centerIn: parent; text: r.t.status === "done" ? "✓" : r.t.status === "cancelled" ? "–" : r.t.status === "doing" ? "•" : r.t.status === "waiting" ? "…" : ""
                   color: r.t.status === "done" ? Core.c.background : Core.c.accent; font.pixelSize: Core.px(11, "titles"); font.bold: true }
            MouseArea { anchors.fill: parent; anchors.margins: -5; cursorShape: Qt.PointingHandCursor; onClicked: Core.chiudi(r.t) }
        }
        Text {
            id: wbs
            anchors { left: casella.right; leftMargin: 10; verticalCenter: parent.verticalCenter }
            visible: el.albero
            text: r.t.wbs || ""
            color: Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
        // titolo (o il campo per cambiarlo)
        Item {
            id: corpo
            anchors { left: wbs.visible ? wbs.right : casella.right; leftMargin: 10; right: destra.left; rightMargin: 10; top: parent.top; bottom: parent.bottom }
            Text {
                id: titolo
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                width: Math.min(implicitWidth, parent.width - etichette.width - (etichette.width > 0 ? 8 : 0))
                visible: el.inModifica !== r.tid
                text: r.t.title
                elide: Text.ElideRight
                color: r.chiusa ? Core.c.dim_text : Core.c.text
                font.strikeout: r.t.status === "cancelled"
                font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                font.weight: r.t.children > 0 && el.albero ? Font.Bold : Font.Normal
            }
            Row {
                id: etichette
                anchors { left: titolo.right; leftMargin: 8; verticalCenter: parent.verticalCenter }
                spacing: 5
                visible: el.inModifica !== r.tid
                Text { visible: !!r.t.blocked; text: "⛓"; color: Core.c.maintenance; font.pixelSize: Core.px(12, "text") }
                Text { visible: !!r.t.repeat; text: "↻"; color: Core.c.dim_text; font.pixelSize: Core.px(12, "text") }
                Text { visible: r.t.priority > 0 && r.t.priority < 3 && !r.chiusa; text: "!".repeat(r.t.priority); color: Core.c.maintenance; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text"); font.bold: true }
                Repeater {
                    model: (r.t.tags || []).slice(0, 3)
                    Text { required property string modelData; text: "#" + modelData; color: Core.alfa(Core.coloreDi(modelData), 0.9); font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text") }
                }
            }
            Loader {
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                active: el.inModifica === r.tid
                sourceComponent: Smussato {
                    height: Core.alto(30); smusso: 6
                    riempimento: Core.c.surface; linea: Core.c.accent
                    TextInput {
                        id: ti
                        anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                        verticalAlignment: TextInput.AlignVCenter
                        text: r.t.title
                        color: Core.c.text; selectionColor: Core.alfa(Core.c.accent, 0.4)
                        font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                        clip: true; selectByMouse: true
                        Component.onCompleted: { forceActiveFocus(); selectAll() }
                        function fine(salva) {
                            if (el.inModifica !== r.tid) return
                            const v = text.trim()
                            el.inModifica = ""
                            if (salva && v && v !== r.t.title) Core.cambia(r.tid, { title: v })
                            el.forceActiveFocus()
                        }
                        Keys.onReturnPressed: fine(true)
                        Keys.onEnterPressed: fine(true)
                        Keys.onEscapePressed: fine(false)
                        onActiveFocusChanged: if (!activeFocus) fine(true)
                    }
                }
            }
        }
        // a destra: progetto (nelle viste), ore, avanzamento, scadenza
        Row {
            id: destra
            anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
            spacing: 10
            Text {
                visible: !el.albero && !!r.t.project_name && Core.vista !== "project" && lista.width > 620
                text: r.t.project_name || ""
                width: Math.min(implicitWidth, 150); elide: Text.ElideRight
                color: Core.alfa(r.t.project_color || Core.coloreDi(r.t.project || ""), 0.9)
                font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                visible: r.t.hours > 0 && lista.width > 520
                text: Core.ore(r.t.hours) + (r.t.estimate > 0 ? "/" + Core.ore(r.t.estimate) : "")
                color: r.t.estimate > 0 && r.t.hours > r.t.estimate ? Core.c.maintenance : Core.c.dim_text
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                anchors.verticalCenter: parent.verticalCenter
            }
            Item {
                visible: (r.t.children > 0 || r.t.progress > 0) && !r.chiusa
                width: 54; height: 14
                anchors.verticalCenter: parent.verticalCenter
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width; height: 4; color: Core.alfa(Core.c.inactive_line, 0.9)
                    Rectangle { width: parent.width * (r.t.progress_total || 0) / 100; height: parent.height; color: Core.c.accent }
                }
            }
            Text {
                text: Core.dataBreve(r.t.due)
                width: 70; horizontalAlignment: Text.AlignRight
                color: r.t.overdue ? Core.c.critical : r.t.due === Core.oggiIso(0) ? Core.c.maintenance : Core.c.dim_text
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }
}
