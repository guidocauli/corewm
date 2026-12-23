// Core:Zettel — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Salto rapido (Ctrl+O, Ctrl+P): si scrive, si sceglie con le frecce,
// Invio apre la nota; se nessuna ha quel titolo, Invio la crea
// (Maiusc+Invio la crea sempre).
import QtQuick

Item {
    id: s
    property bool aperto: false
    property int scelta: 0
    signal chiuso()
    visible: aperto
    z: 76

    function apri() { campo.testo = ""; scelta = 0; aperto = true; campo.input.forceActiveFocus() }
    function chiudi() { aperto = false; chiuso() }
    readonly property string q: campo.testo.trim().toLowerCase()
    readonly property var voci: {
        if (!aperto) return []
        let l = []
        for (const n of Core.note) {
            const t = n.title.toLowerCase(), id = n.id.toLowerCase()
            let punti = -1
            if (!q) punti = 0
            else if (t === q) punti = 5
            else if (t.startsWith(q)) punti = 4
            else if (t.indexOf(q) >= 0 || id.indexOf(q) >= 0) punti = 3
            else if ((n.aliases || []).some(a => a.toLowerCase().indexOf(q) >= 0)) punti = 2
            else {
                // lettere in ordine ("tdg" → "Teoria dei grafi")
                let i = 0
                for (const ch of t) if (ch === q[i]) i++
                if (i === q.length) punti = 1
            }
            if (punti >= 0) l.push({ n: n, punti: punti })
        }
        l.sort((a, b) => (b.punti - a.punti) || (q ? a.n.title.length - b.n.title.length : b.n.mtime - a.n.mtime))
        return l.slice(0, 12).map(x => x.n)
    }
    readonly property bool esatta: voci.length > 0 && voci[0].title.toLowerCase() === q
    function conferma(crea) {
        if (crea || (voci.length === 0 && q)) { const t = campo.testo.trim(); chiudi(); if (t) Core.crea(t, ""); return }
        if (voci.length) { const id = voci[Math.min(scelta, voci.length - 1)].id; chiudi(); Core.apri(id) }
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.6) }
    MouseArea { anchors.fill: parent; onClicked: s.chiudi() }
    Smussato {
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.max(40, parent.height * 0.14)
        width: Math.min(parent.width - 40, 600); height: colonna.implicitHeight + 24
        riempimento: Core.c.panel; linea: Core.c.accent
        onHeightChanged: Core.risincronizza()
        MouseArea { anchors.fill: parent }
        Column {
            id: colonna
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
            spacing: 6
            CampoTesto {
                id: campo
                width: parent.width
                mono: false
                onModificato: s.scelta = 0
                Keys.onEscapePressed: s.chiudi()
                Keys.onDownPressed: s.scelta = Math.min(s.voci.length - 1, s.scelta + 1)
                Keys.onUpPressed: s.scelta = Math.max(0, s.scelta - 1)
                Keys.onReturnPressed: ev => s.conferma(ev.modifiers & Qt.ShiftModifier)
                Keys.onEnterPressed: ev => s.conferma(ev.modifiers & Qt.ShiftModifier)
            }
            Repeater {
                model: s.voci
                Rectangle {
                    required property var modelData
                    required property int index
                    width: colonna.width; height: Core.alto(32)
                    color: index === s.scelta ? Core.alfa(Core.c.accent, 0.2) : "transparent"
                    Text {
                        anchors { left: parent.left; leftMargin: 10; right: pid.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        text: parent.modelData.title; elide: Text.ElideRight
                        color: Core.c.text; font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                    }
                    Text {
                        id: pid
                        anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        width: Math.min(implicitWidth, 200)
                        text: parent.modelData.id !== parent.modelData.title ? parent.modelData.id : ""
                        elide: Text.ElideLeft
                        color: Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                    }
                    MouseArea { anchors.fill: parent; hoverEnabled: true; onEntered: s.scelta = parent.index; onClicked: s.conferma(false) }
                }
            }
            Text {
                visible: s.q !== "" && !s.esatta
                x: 10
                text: Core.tr(s.voci.length ? "ui.zk_salto_crea_maiusc" : "ui.zk_salto_crea", campo.testo.trim())
                color: Core.c.accent; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
                bottomPadding: 4
            }
        }
    }
}
