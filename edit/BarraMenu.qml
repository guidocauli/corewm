// Core:Edit — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La barra dei menu: menu = [{ testo, voci: () => [voci di Menu] }]. I
// titoli che non ci stanno (finestra stretta) finiscono sotto «»».
// F10 o Alt+lettera sottolineata aprono con la tastiera.
import QtQuick

Rectangle {
    id: b
    property var menu: []
    property Menu tendina: null
    property int aperta: -1
    property real libero: 0            // larghezza occupata a destra
    height: Core.alto(30)
    color: Core.c.surface
    // sopra al velo del menu: con un menu aperto si passa agli altri
    z: tendina && tendina.aperto && aperta >= 0 ? tendina.z + 1 : 1

    FontMetrics { id: metro; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles") }
    function _largo(t) { return Math.ceil(metro.advanceWidth(t)) + 18 }
    // quanti titoli ci stanno
    readonly property int quanti: {
        metro.height                   // cambia con il carattere: si rimisura
        const disp = width - libero - 8
        let w = 0
        const l = menu.map(x => _largo(x.testo))
        const tutti = l.reduce((a, x) => a + x, 0)
        if (tutti <= disp) return menu.length
        let n = 0
        for (const x of l) { if (w + x > disp - 30) break; w += x; n++ }
        return n
    }
    // le voci della barra: i titoli e, se serve, «»»
    readonly property var titoli: menu.slice(0, quanti).concat(quanti < menu.length
        ? [{ testo: "»", voci: () => menu.slice(quanti).map(x => ({ testo: x.testo, sotto: x.voci() })) }] : [])
    // la lettera di ogni menu: la prima che non è di un altro
    readonly property var lettere: {
        const usate = {}
        return menu.map(x => {
            for (const c of x.testo.toLowerCase()) if (/[a-z]/.test(c) && !usate[c]) { usate[c] = true; return c }
            return ""
        })
    }
    function apri(i, tastiera) {
        if (i < 0 || i >= titoli.length) return
        const e = titoliV.itemAt(i)
        aperta = i
        const p = e.mapToItem(tendina, 0, e.height)
        tendina.apri(titoli[i].voci(), p.x, p.y, tastiera, true)
    }
    function apriLettera(i) {  if (i < quanti) apri(i, true); else { apri(quanti, false); tendina.apriSotto(0, i - quanti, true) } }
    function attiva() { apri(0, true) }
    Connections {
        target: b.tendina
        function onChiuso() { b.aperta = -1 }
        function onVicino(d) { if (b.aperta >= 0) b.apri((b.aperta + d + b.titoli.length) % b.titoli.length, true) }
    }
    Row {
        x: 4
        height: parent.height
        Repeater {
            id: titoliV
            model: b.titoli
            Rectangle {
                id: tt
                required property var modelData
                required property int index
                readonly property bool qui: b.aperta === index
                width: b._largo(modelData.testo); height: b.height
                color: qui ? Core.alfa(Core.c.accent, 0.2) : areaT.containsMouse ? Core.alfa(Core.c.accent, 0.08) : "transparent"
                Accessible.role: Accessible.MenuItem
                Accessible.name: modelData.testo
                Testo {
                    anchors.centerIn: parent
                    corpo: 12
                    textFormat: Text.StyledText
                    text: {
                        const t = tt.modelData.testo, c = tt.index < b.quanti ? b.lettere[tt.index] : ""
                        const i = c ? t.toLowerCase().indexOf(c) : -1
                        return i < 0 ? t : t.slice(0, i) + "<u>" + t[i] + "</u>" + t.slice(i + 1)
                    }
                    color: tt.qui || areaT.containsMouse ? Core.c.accent : Core.c.text
                }
                MouseArea {
                    id: areaT
                    anchors.fill: parent
                    hoverEnabled: true
                    onPressed: if (tt.qui) b.tendina.chiudi(); else b.apri(tt.index, false)
                    onEntered: if (b.aperta >= 0 && !tt.qui) b.apri(tt.index, false)
                }
            }
        }
    }
}
