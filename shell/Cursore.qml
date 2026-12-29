// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Una voce numerica delle Impostazioni con un cursore a scorrimento:
// etichetta, eventuali scelte speciali (auto, tema, mai…) come pulsanti,
// il cursore con il valore e l'aiuto. Il valore si salva al rilascio (anche
// con un clic sulla barra, con la rotella o con le frecce quando ha il
// fuoco). La chiave può essere di una tabella ("input.tastiera_ritardo").
import QtQuick

Column {
    id: cursore
    property string chiave: ""
    property string etichetta: ""
    property string aiuto: ""
    property string predefinito: ""
    property real minimo: 0
    property real massimo: 100
    property real passo: 1
    // come si mostra il valore: valore × fattore + unità (scala 1.25 → 125%)
    property real fattore: 1
    property string unita: ""
    property int decimali: 0
    // scelte non numeriche: [{ id: "auto", testo: "ui.scala_auto" }]
    property var speciali: []
    // testo per un valore preciso (0 → "mai"): { "0": "ui.mai" }
    property var nomi: ({})

    readonly property string attuale: {
        const v = Core.valoreConfig(chiave)
        return (v === undefined || v === null || v === "") ? predefinito : String(v)
    }
    // un numero fuori dall'intervallo (es. -1 = "come il generale") è una scelta speciale
    readonly property bool numerico: attuale !== "" && !isNaN(Number(attuale)) && Number(attuale) >= minimo
    // durante il trascinamento il valore mostrato è quello sotto il dito
    property real anteprima: NaN
    readonly property real valore: !isNaN(anteprima) ? anteprima
        : numerico ? Number(attuale) : minimo
    spacing: 6

    function testoDi(v) {
        const k = String(Math.round(v / passo) * passo)
        if (nomi[k]) return Core.tr(nomi[k])
        return (v * fattore).toFixed(decimali) + unita
    }
    function arrotonda(v) {
        const n = Math.round((v - minimo) / passo) * passo + minimo
        return Math.max(minimo, Math.min(massimo, Number(n.toFixed(6))))
    }
    function salva(v) {
        anteprima = NaN
        const s = String(arrotonda(v))
        if (s === attuale) return
        Core.salvaConfig(chiave, s === predefinito && chiave.indexOf(".") > 0 ? "" : s)
    }

    Text {
        visible: text !== ""
        text: Core.tr(cursore.etichetta).toUpperCase()
        color: Core.c.dim_text
        font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
    }
    Row {
        width: cursore.width
        spacing: 10
        Repeater {
            model: cursore.speciali
            Pulsante {
                required property var modelData
                anchors.verticalCenter: parent.verticalCenter
                testo: Core.tr(modelData.text)
                accento: cursore.attuale === modelData.id
                // { vuoto: true }: la scelta toglie la voce (torna al valore di serie)
                onPremuto: Core.salvaConfig(cursore.chiave, modelData.vuoto ? "" : modelData.id)
            }
        }
        // la barra del cursore
        Item {
            id: barra
            width: cursore.width - x - valoreTesto.width - 12
            height: Core.alto(34)
            anchors.verticalCenter: parent.verticalCenter
            activeFocusOnTab: true
            readonly property real frazione: (cursore.valore - cursore.minimo) / Math.max(1e-9, cursore.massimo - cursore.minimo)
            // spento quando vale una scelta speciale (auto, tema…)
            opacity: cursore.numerico || !isNaN(cursore.anteprima) ? 1 : 0.45
            Rectangle {
                id: binario
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 9; rightMargin: 9 }
                height: 4
                radius: 2
                color: Core.c.inactive_line
                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, barra.frazione))
                    height: parent.height
                    radius: 2
                    color: Core.c.accent
                }
            }
            Hex {
                width: 18; height: 16
                x: binario.x + binario.width * Math.max(0, Math.min(1, barra.frazione)) - width / 2
                anchors.verticalCenter: parent.verticalCenter
                riempimento: zona.pressed || barra.activeFocus ? Core.c.accent : Core.c.text
                tratto: Core.c.background
                spessore: 1
            }
            MouseArea {
                id: zona
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                preventStealing: true
                function da(x) {
                    const f = Math.max(0, Math.min(1, (x - binario.x) / Math.max(1, binario.width)))
                    return cursore.arrotonda(cursore.minimo + f * (cursore.massimo - cursore.minimo))
                }
                onPressed: m => { barra.forceActiveFocus(); cursore.anteprima = da(m.x) }
                onPositionChanged: m => { if (pressed) cursore.anteprima = da(m.x) }
                onReleased: m => cursore.salva(da(m.x))
                // durante lo scorrimento della pagina la rotella è della pagina
                onWheel: w => {
                    if (Core.paginaInScorrimento()) { w.accepted = false; Core.segnaScorrimento(); return }
                    cursore.salva(cursore.valore + (w.angleDelta.y > 0 ? cursore.passo : -cursore.passo))
                }
            }
            Keys.onLeftPressed: cursore.salva(cursore.valore - cursore.passo)
            Keys.onRightPressed: cursore.salva(cursore.valore + cursore.passo)
        }
        Text {
            id: valoreTesto
            width: 64
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignRight
            text: cursore.numerico || !isNaN(cursore.anteprima) ? cursore.testoDi(cursore.valore) : "—"
            color: !isNaN(cursore.anteprima) ? Core.c.accent : Core.c.text
            font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
        }
    }
    Text {
        visible: text !== ""
        width: cursore.width
        wrapMode: Text.Wrap
        text: cursore.aiuto ? Core.tr(cursore.aiuto) : ""
        color: Core.c.dim_text
        font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
    }
}
