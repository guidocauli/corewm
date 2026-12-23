// Core:Project — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Nuovo progetto o le proprietà di uno esistente: nome, descrizione,
// stato, colore, date di inizio e di fine. Esc o un clic fuori annulla.
import QtQuick

Item {
    id: d
    property bool aperto: false
    property var progetto: null          // null: nuovo
    property string stato: "active"
    property string colore: ""
    signal chiuso()
    visible: aperto
    z: 75

    function apri(p) {
        progetto = p
        nome.testo = p ? p.name : ""
        descr.text = p ? p.description : ""
        inizio.testo = p ? p.start : ""
        fine.testo = p ? p.due : ""
        stato = p ? p.status : "active"
        colore = p ? p.color : ""
        aperto = true
        nome.input.forceActiveFocus()
        nome.input.selectAll()
        Core.risincronizza()
    }
    function chiudi() { aperto = false; chiuso() }
    function salva() {
        const n = nome.testo.trim()
        if (!n) { nome.errore = true; return }
        const a = Core.leggiData(inizio.testo), b = Core.leggiData(fine.testo)
        if (a === null) { inizio.errore = true; return }
        if (b === null) { fine.errore = true; return }
        const p = Object.assign({}, progetto || {}, { name: n, description: descr.text, status: stato, color: colore, start: a, due: b })
        Core.salvaProgetto(p, ok => { if (ok) d.chiudi() })
    }
    readonly property var colori: ["", "#19f0ff", "#ff2bd6", "#ffb020", "#3ddc84", "#8f7bff", "#4aa8ff", "#e0e060", "#ff8a5c"]

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.7) }
    MouseArea { anchors.fill: parent; onClicked: d.chiudi() }
    Smussato {
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 560); height: colonna.implicitHeight + 40
        riempimento: Core.c.panel; linea: Core.c.accent
        onHeightChanged: Core.risincronizza()
        MouseArea { anchors.fill: parent }
        Keys.onEscapePressed: d.chiudi()
        Column {
            id: colonna
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 20 }
            spacing: 12
            Keys.onEscapePressed: d.chiudi()
            Text {
                text: d.progetto ? Core.tr("ui.pj_modifica_progetto") : Core.tr("ui.pj_nuovo_progetto"); color: Core.c.accent
                font.family: Core.car(16, "titles"); font.pixelSize: Core.px(16, "titles"); font.hintingPreference: Core.nitido(16, "titles"); font.letterSpacing: Core.passo(16, "titles", "", 1); font.weight: Font.Bold
            }
            CampoTesto { id: nome; width: parent.width; mono: false; etichetta: Core.tr("ui.pj_nome"); onInvio: d.salva(); input.Keys.onEscapePressed: d.chiudi() }
            Column {
                width: parent.width; spacing: 5
                Text { text: Core.tr("ui.pj_descrizione"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2) }
                Smussato {
                    width: parent.width; height: 80; smusso: 7
                    riempimento: Core.c.surface; linea: descr.activeFocus ? Core.c.accent : Core.c.inactive_line
                    TextEdit {
                        id: descr
                        anchors { fill: parent; margins: 10 }
                        wrapMode: TextEdit.Wrap; clip: true
                        color: Core.c.text; selectionColor: Core.alfa(Core.c.accent, 0.4); selectByMouse: true
                        font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                        Keys.onEscapePressed: d.chiudi()
                    }
                }
            }
            Row {
                width: parent.width; spacing: 12
                CampoTesto { id: inizio; width: (parent.width - 12) / 2; etichetta: Core.tr("ui.pj_inizio"); aiuto: Core.tr("ui.pj_data_aiuto"); onInvio: d.salva() }
                CampoTesto { id: fine; width: (parent.width - 12) / 2; etichetta: Core.tr("ui.pj_scadenza"); onInvio: d.salva() }
            }
            Text { text: Core.tr("ui.pj_stato"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2) }
            Flow {
                width: parent.width; spacing: 6
                Repeater {
                    model: ["active", "onhold", "done", "archived"]
                    Pulsante {
                        required property string modelData
                        testo: Core.tr("ui.pj_stato_" + modelData); dimensione: 11; height: Core.alto(28)
                        accento: d.stato === modelData
                        onPremuto: d.stato = modelData
                    }
                }
            }
            Text { text: Core.tr("ui.pj_colore"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2) }
            Row {
                spacing: 8
                Repeater {
                    model: d.colori
                    Rectangle {
                        required property string modelData
                        width: 26; height: 26; rotation: 45
                        color: modelData || "transparent"
                        border.width: d.colore === modelData ? 3 : 1
                        border.color: d.colore === modelData ? Core.c.text : Core.c.inactive_line
                        Text { anchors.centerIn: parent; rotation: -45; visible: !parent.modelData; text: "A"; color: Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text") }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: d.colore = parent.modelData }
                    }
                }
            }
            Row {
                anchors.right: parent.right
                spacing: 8
                Pulsante { testo: Core.tr("ui.annulla"); dimensione: 13; onPremuto: d.chiudi() }
                Pulsante { testo: d.progetto ? Core.tr("ui.pj_salva") : Core.tr("ui.pj_crea"); dimensione: 13; accento: true; onPremuto: d.salva() }
            }
        }
    }
}
