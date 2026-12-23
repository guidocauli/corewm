// Core:Edit — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Menu a più livelli dentro la finestra, per la barra dei menu e i menu
// contestuali. Una voce:
//   { testo, tasti, azione, disattivo, pericolo }
//   { testo, spunta: true|false, azione }        voce che si accende
//   { testo, sotto: [voci] }                     sottomenu
//   { separatore: true }
// Mouse, frecce, Invio, Esc e l'iniziale della voce. ← e → fuori dai
// sottomenu emettono vicino(±1) (il menu accanto nella barra).
import QtQuick

Item {
    id: m
    readonly property bool aperto: livelli.length > 0
    property var livelli: []           // [{ voci, x, y, w, h }]
    property var scelte: []            // la voce accesa di ogni livello
    property bool ancorato: false      // aperto dalla barra dei menu
    signal chiuso()
    signal vicino(int d)
    visible: aperto
    z: 70

    readonly property int alta: Core.alto(27)
    TextMetrics { id: metro; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text") }
    function _livello(voci, x, y, sinistra) {
        voci = voci.filter((v, i) => !v.separatore || (i > 0 && i < voci.length - 1 && !voci[i - 1].separatore))
        let w = 170, h = 12
        for (const v of voci) {
            if (v.separatore) { h += 9; continue }
            h += alta
            metro.text = v.testo
            let q = metro.advanceWidth + 62
            if (v.tasti) { metro.text = Core.tasti(v.tasti); q += metro.advanceWidth + 18 }
            w = Math.max(w, q)
        }
        w = Math.ceil(Math.min(w, m.width - 8))
        // la tendina della barra non copre la barra: se è lunga si scorre
        if (sinistra === undefined && ancorato && m.height - y - 4 >= Math.min(h, 200)) h = Math.min(h, m.height - y - 4)
        else h = Math.min(h, m.height - 8)
        // a destra, o a sinistra del livello prima se non ci sta
        if (x + w > m.width - 4) x = sinistra !== undefined && sinistra - w >= 4 ? sinistra - w : Math.max(4, m.width - w - 4)
        if (y + h > m.height - 4) y = Math.max(4, m.height - h - 4)
        return { voci: voci, x: Math.round(x), y: Math.round(y), w: w, h: h }
    }
    function apri(voci, x, y, tastiera, dallaBarra) {
        ancorato = !!dallaBarra
        tSotto.stop()
        livelli = [_livello(voci, x, y)]
        scelte = [-1]
        if (tastiera) passo(1)
        tasti.forceActiveFocus()
        Core.risincronizza()
    }
    function chiudi() {
        if (!aperto) return
        tSotto.stop()
        livelli = []; scelte = []
        chiuso()
    }
    function _taglia(n) { if (livelli.length > n) { livelli = livelli.slice(0, n); scelte = scelte.slice(0, n) } }
    function scegli(l, i) { const s = scelte.slice(0, l + 1); s[l] = i; _taglia(l + 1); scelte = s }
    function apriSotto(l, i, tastiera) {
        const L = livelli[l], v = L && L.voci[i]
        if (!v || !v.sotto || v.disattivo) return
        let y = L.y
        for (let k = 0; k < i; k++) y += L.voci[k].separatore ? 9 : alta
        const e = elenchi.itemAt(l)
        if (e) y -= e.scorso
        _taglia(l + 1)
        const s = scelte.slice(); s[l] = i
        livelli = livelli.concat([_livello(v.sotto, L.x + L.w - 3, y, L.x + 3)])
        scelte = s.concat([-1])
        if (tastiera) passo(1)
        Core.risincronizza()
    }
    function esegui(l, i) {
        const v = livelli[l] && livelli[l].voci[i]
        if (!v || v.separatore || v.disattivo) return
        if (v.sotto) { apriSotto(l, i, true); return }
        chiudi()
        if (v.azione) v.azione()
    }
    function passo(d) {
        const l = livelli.length - 1, v = livelli[l].voci
        let i = scelte[l] < 0 && d < 0 ? 0 : scelte[l]
        for (let n = 0; n < v.length; n++) {
            i = (i + d + v.length) % v.length
            if (!v[i].separatore && !v[i].disattivo) { scegli(l, i); const e = elenchi.itemAt(l); if (e) e.mostra(i); return }
        }
    }
    function iniziale(t) {
        const l = livelli.length - 1, v = livelli[l].voci, da = scelte[l]
        for (let n = 1; n <= v.length; n++) {
            const i = (da + n + v.length) % v.length
            if (!v[i].separatore && !v[i].disattivo && v[i].testo.toLowerCase().indexOf(t) === 0) { scegli(l, i); const e = elenchi.itemAt(l); if (e) e.mostra(i); return }
        }
    }
    // un sottomenu si apre poco dopo che il puntatore si è fermato: andarci
    // in diagonale non lo cambia
    Timer { id: tSotto; interval: 130; property int l: 0; property int i: 0; onTriggered: { const v = m.livelli[l] && m.livelli[l].voci[i]; if (!v) return; if (v.sotto) { if (m.scelte[l] !== i || m.livelli.length === l + 1) m.apriSotto(l, i, false) } else m.scegli(l, i) } }
    function sopra(l, i) {
        const v = livelli[l].voci[i]
        if (livelli.length === l + 1 && !v.sotto) { tSotto.stop(); if (scelte[l] !== i) scegli(l, i); return }
        tSotto.l = l; tSotto.i = i; tSotto.restart()
    }

    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: m.chiudi(); onWheel: w => w.accepted = true }
    Item {
        id: tasti
        focus: true
        Keys.onPressed: e => {
            e.accepted = true
            const l = m.livelli.length - 1
            if (l < 0) return
            const v = m.livelli[l].voci[m.scelte[l]]
            if (e.key === Qt.Key_Escape) { if (l > 0) m._taglia(l); else m.chiudi() }
            else if (e.key === Qt.Key_F10) m.chiudi()
            else if (e.key === Qt.Key_Down) m.passo(1)
            else if (e.key === Qt.Key_Up) m.passo(-1)
            else if (e.key === Qt.Key_Right) { if (v && v.sotto) m.apriSotto(l, m.scelte[l], true); else m.vicino(1) }
            else if (e.key === Qt.Key_Left) { if (l > 0) m._taglia(l); else m.vicino(-1) }
            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) m.esegui(l, m.scelte[l])
            else if (e.text && e.text > " ") m.iniziale(e.text.toLowerCase())
        }
        Accessible.role: Accessible.PopupMenu
    }
    Repeater {
        id: elenchi
        model: m.livelli
        Smussato {
            id: riquadro
            required property var modelData
            required property int index
            readonly property real scorso: scorre.contentY
            function mostra(i) {
                let y = 0
                for (let k = 0; k < i; k++) y += modelData.voci[k].separatore ? 9 : m.alta
                if (y < scorre.contentY) scorre.contentY = y
                else if (y + m.alta > scorre.contentY + scorre.height) scorre.contentY = y + m.alta - scorre.height
            }
            x: modelData.x; y: modelData.y; width: modelData.w; height: modelData.h
            smusso: 8
            riempimento: Core.alfa(Core.c.surface, 0.99)
            linea: Core.alfa(Core.c.accent, 0.7)
            MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
            Flickable {
                id: scorre
                BarraScorrimento {}
                anchors { fill: parent; margins: 6 }
                contentHeight: colonna.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Column {
                    id: colonna
                    width: scorre.width
                    Repeater {
                        model: riquadro.modelData.voci
                        Item {
                            id: riga
                            required property var modelData
                            required property int index
                            readonly property bool accesa: m.scelte[riquadro.index] === index && !modelData.disattivo
                            width: colonna.width
                            height: modelData.separatore ? 9 : m.alta
                            Accessible.role: Accessible.MenuItem
                            Accessible.name: modelData.testo || ""
                            Rectangle { visible: !!riga.modelData.separatore; x: 6; y: 4; width: parent.width - 12; height: 1; color: Core.c.inactive_line }
                            Rectangle { visible: riga.accesa; anchors.fill: parent; color: Core.alfa(riga.modelData.pericolo ? Core.c.critical : Core.c.accent, 0.2) }
                            Text {
                                visible: riga.modelData.spunta === true
                                x: 6; anchors.verticalCenter: parent.verticalCenter
                                text: "■"; color: Core.c.accent; font.pixelSize: Core.px(10, "titles")
                            }
                            Testo {
                                x: 22; anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - x - (riga.modelData.sotto ? 18 : tastiT.width + 14); elide: Text.ElideMiddle
                                corpo: 12; zona: "text"; textFormat: Text.PlainText
                                text: riga.modelData.testo || ""
                                color: riga.modelData.disattivo ? Core.alfa(Core.c.dim_text, 0.5) : riga.modelData.pericolo ? Core.c.critical : Core.c.text
                            }
                            Testo {
                                id: tastiT
                                anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                corpo: 12; zona: "text"
                                text: riga.modelData.sotto ? "▸" : Core.tasti(riga.modelData.tasti || "")
                                color: riga.modelData.disattivo ? Core.alfa(Core.c.dim_text, 0.5) : Core.c.dim_text
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: !riga.modelData.separatore
                                hoverEnabled: true
                                onEntered: m.sopra(riquadro.index, riga.index)
                                onClicked: riga.modelData.sotto ? m.apriSotto(riquadro.index, riga.index, false) : m.esegui(riquadro.index, riga.index)
                            }
                        }
                    }
                }
            }
        }
    }
}
