// Core:Project — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La bacheca di un progetto: una colonna per stato (da fare, in corso, in
// attesa, chiuse), una scheda per attività senza sotto-attività. Una scheda
// si trascina in un'altra colonna per cambiarne lo stato; un clic la sceglie.
// Tasti: ←→ colonna, ↑↓ scheda, Maiusc+←→ sposta la scheda, Spazio chiusa.
import QtQuick

FocusScope {
    id: b
    readonly property var colonne: ["todo", "doing", "waiting", "done"]
    readonly property var perStato: {
        const m = { todo: [], doing: [], waiting: [], done: [] }
        for (const t of Core.attivita) if (m[t.status]) m[t.status].push(t)
        return m
    }
    // trascinamento in corso
    property var trascinata: null
    property point punto: Qt.point(0, 0)
    readonly property int sopra: trascinata ? Math.max(0, Math.min(3, Math.floor((punto.x - fila.x) / (larghezza + fila.spacing)))) : -1
    readonly property real larghezza: Math.max(170, (width - 24 - 3 * fila.spacing) / 4)

    function scegliIn(c, i) {
        const l = perStato[colonne[c]]
        if (!l.length) return
        Core.seleziona(l[Math.max(0, Math.min(l.length - 1, i))].id)
    }
    function posizione() {
        const t = Core.perId[Core.selezionata]
        if (!t) return [-1, -1]
        const c = colonne.indexOf(t.status)
        return [c, c < 0 ? -1 : perStato[t.status].findIndex(x => x.id === t.id)]
    }
    Keys.onPressed: e => {
        const [c, i] = posizione()
        if (c < 0) { if ([Qt.Key_Left, Qt.Key_Right, Qt.Key_Up, Qt.Key_Down].indexOf(e.key) >= 0) { scegliIn(0, 0); e.accepted = true } return }
        const t = Core.perId[Core.selezionata]
        if (e.key === Qt.Key_Up) scegliIn(c, i - 1)
        else if (e.key === Qt.Key_Down) scegliIn(c, i + 1)
        else if ((e.key === Qt.Key_Left || e.key === Qt.Key_Right) && (e.modifiers & Qt.ShiftModifier)) {
            const n = c + (e.key === Qt.Key_Left ? -1 : 1)
            if (n >= 0 && n < 4) Core.cambia(t.id, { status: colonne[n] })
        }
        else if (e.key === Qt.Key_Left) { for (let n = c - 1; n >= 0; n--) if (perStato[colonne[n]].length) { scegliIn(n, i); break } }
        else if (e.key === Qt.Key_Right) { for (let n = c + 1; n < 4; n++) if (perStato[colonne[n]].length) { scegliIn(n, i); break } }
        else if (e.key === Qt.Key_Space) Core.chiudi(t)
        else return
        e.accepted = true
    }

    Flickable {
        BarraScorrimento {}
        anchors.fill: parent
        contentWidth: fila.width + 24
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: !b.trascinata
        Row {
            id: fila
            x: 12; y: 12
            spacing: 10
            Repeater {
                model: b.colonne
                Smussato {
                    id: col
                    required property string modelData
                    required property int index
                    readonly property var voci: b.perStato[modelData]
                    width: b.larghezza; height: b.height - 24
                    riempimento: b.sopra === index ? Core.alfa(Core.coloriStato[modelData], 0.12) : Core.alfa(Core.c.surface, 0.7)
                    linea: b.sopra === index ? Core.coloriStato[modelData] : Core.c.inactive_line
                    Text {
                        id: tc
                        anchors { left: parent.left; leftMargin: 14; top: parent.top; topMargin: 12 }
                        text: Core.tr("ui.pj_stato_" + col.modelData).toUpperCase() + "  " + col.voci.length
                        color: Core.coloriStato[col.modelData] === Core.c.dim_text ? Core.c.text : Core.coloriStato[col.modelData]
                        font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2); font.weight: Font.Bold
                    }
                    ListView {
                        BarraScorrimento {}
                        id: lv
                        anchors { left: parent.left; right: parent.right; top: tc.bottom; bottom: parent.bottom; margins: 8; topMargin: 10 }
                        model: col.voci
                        spacing: 6
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        interactive: !b.trascinata
                        delegate: Scheda {}
                    }
                }
            }
        }
    }

    // la scheda che segue il puntatore
    Smussato {
        visible: !!b.trascinata
        x: b.punto.x - width / 2; y: b.punto.y - 18
        width: b.larghezza - 20; height: Core.alto(36)
        opacity: 0.9; z: 10
        riempimento: Core.c.panel; linea: Core.c.accent
        Text {
            anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
            verticalAlignment: Text.AlignVCenter
            text: b.trascinata ? b.trascinata.title : ""
            elide: Text.ElideRight; color: Core.c.text
            font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
        }
    }

    component Scheda: Smussato {
        id: s
        required property var modelData
        readonly property var t: modelData
        readonly property bool scelta: Core.selezionata === t.id
        width: ListView.view.width
        height: cs.implicitHeight + 18
        smusso: 6
        opacity: b.trascinata && b.trascinata.id === t.id ? 0.35 : 1
        riempimento: scelta ? Core.alfa(Core.c.accent, 0.16) : sm.containsMouse ? Core.alfa(Core.c.panel, 0.9) : Core.c.panel
        linea: scelta ? Core.c.accent : t.overdue ? Core.alfa(Core.c.critical, 0.7) : Core.c.inactive_line
        Column {
            id: cs
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
            spacing: 5
            Text {
                width: parent.width
                text: s.t.title; wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
                color: s.t.status === "done" ? Core.c.dim_text : Core.c.text
                font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
            }
            Flow {
                width: parent.width
                spacing: 8
                visible: children.length > 0
                Text { visible: !!s.t.wbs; text: s.t.wbs || ""; color: Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text") }
                Text { visible: !!s.t.blocked; text: "⛓"; color: Core.c.maintenance; font.pixelSize: Core.px(11, "text") }
                Text { visible: s.t.priority > 0; text: "!".repeat(s.t.priority); color: s.t.priority === 3 ? Core.c.critical : Core.c.maintenance; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text"); font.bold: true }
                Text { visible: !!s.t.due; text: Core.dataBreve(s.t.due); color: s.t.overdue ? Core.c.critical : Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text") }
                Text { visible: s.t.hours > 0; text: Core.ore(s.t.hours); color: Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text") }
                Repeater {
                    model: (s.t.tags || []).slice(0, 3)
                    Text { required property string modelData; text: "#" + modelData; color: Core.coloreDi(modelData); font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text") }
                }
            }
        }
        MouseArea {
            id: sm
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            property point inizio
            property bool mosso: false
            onPressed: m => { inizio = Qt.point(m.x, m.y); mosso = false; b.forceActiveFocus() }
            onPositionChanged: m => {
                if (!pressed) return
                if (!mosso && Math.abs(m.x - inizio.x) + Math.abs(m.y - inizio.y) > 8) { mosso = true; b.trascinata = s.t }
                if (mosso) b.punto = mapToItem(b, m.x, m.y)
            }
            onReleased: {
                if (mosso) {
                    const n = b.colonne[b.sopra]
                    if (n && n !== s.t.status) Core.cambia(s.t.id, { status: n })
                    b.trascinata = null
                } else Core.seleziona(s.t.id)
            }
            onCanceled: b.trascinata = null
        }
    }
}
