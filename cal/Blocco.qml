// Core:Cal — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Un evento nelle ore della settimana o del giorno. Trascinato si sposta
// (15 minuti per passo, di colonna in colonna per i giorni); dal bordo in
// basso cambia la fine. Un clic lo apre. Nei calendari in sola lettura
// non si sposta.
import QtQuick

Item {
    id: b
    required property var vista
    required property var dato            // { e, a, b, col, cols } (ore dall'inizio del giorno)
    required property int indiceGiorno
    readonly property var e: dato.e
    readonly property color colore: Core.coloreDi(e)
    readonly property bool fisso: !!e.read_only
    // trascinamento in corso: passi di 15 minuti e giorni
    property int passi: 0
    property int giorni: 0
    property int passiFine: 0
    readonly property real passo: vista.ora / 4
    readonly property real largCol: (vista.larg - 6) / dato.cols

    x: 2 + dato.col * largCol + giorni * vista.larg
    y: dato.a * vista.ora + passi * passo
    width: largCol - 2
    height: Math.max(passo + 4, (dato.b - dato.a) * vista.ora + passiFine * passo - 1)
    z: area.drag.active || area.premuto ? 10 : 1

    Rectangle {
        anchors.fill: parent
        color: Core.alfa(b.colore, area.containsMouse || area.premuto ? 0.42 : 0.28)
        border.width: 1
        border.color: b.colore
    }
    Rectangle { width: 3; height: parent.height; color: b.colore }
    Column {
        anchors { fill: parent; leftMargin: 7; rightMargin: 4; topMargin: 2 }
        clip: true
        Text {
            width: parent.width
            elide: Text.ElideRight
            text: b.e.summary
            color: Core.c.text
            font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles"); font.weight: Font.Bold
        }
        Text {
            width: parent.width
            visible: b.height > 30
            elide: Text.ElideRight
            text: {
                if (!b.passi && !b.giorni && !b.passiFine) return Core.orario(b.e) + (b.e.location ? " · " + b.e.location : "")
                // durante il trascinamento: il nuovo orario
                const s = new Date(Core.data(b.e.start).getTime() + (b.passi * 15 + b.giorni * 1440) * 60000)
                const f = new Date((Core.data(b.e.end) || s).getTime() + ((b.passi + b.passiFine) * 15 + b.giorni * 1440) * 60000)
                return Core.oraIso(s) + "–" + Core.oraIso(f)
            }
            color: Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        // la griglia che scorre non si prende il trascinamento
        preventStealing: !b.fisso
        cursorShape: b.fisso ? Qt.PointingHandCursor : (bordo ? Qt.SizeVerCursor : Qt.OpenHandCursor)
        property bool premuto: false
        property bool bordo: false
        property bool mosso: false
        property real x0: 0
        property real y0: 0
        // il bordo in basso (6 px) cambia la fine
        onPositionChanged: m => {
            if (!premuto) { bordo = !b.fisso && m.y > height - 6; return }
            if (b.fisso) return
            const pt = mapToItem(b.vista, m.x, m.y)
            const dy = Math.round((pt.y - y0) / b.passo)
            if (bordo) { b.passiFine = dy; mosso = mosso || dy !== 0; return }
            const dx = b.vista.n > 1 ? Math.max(-b.indiceGiorno, Math.min(b.vista.n - 1 - b.indiceGiorno, Math.round((pt.x - x0) / b.vista.larg))) : 0
            b.passi = dy; b.giorni = dx
            mosso = mosso || dy !== 0 || dx !== 0
        }
        onPressed: m => {
            premuto = true; mosso = false
            const pt = mapToItem(b.vista, m.x, m.y)
            x0 = pt.x; y0 = pt.y
        }
        onReleased: {
            premuto = false
            if (!mosso || b.fisso) { b.passi = 0; b.giorni = 0; b.passiFine = 0; return }
            const mi = b.passi * 15
            if (bordo) b.vista.sposta(b.e, 0, 0, b.passiFine * 15)
            else b.vista.sposta(b.e, b.giorni, mi, mi)
            // resta dov'è finché i dati riletti non lo rimettono a posto
            tRitorno.restart()
        }
        onCanceled: { premuto = false; b.passi = 0; b.giorni = 0; b.passiFine = 0 }
        onClicked: if (!mosso) b.vista.finestra.apri(b.e)
    }
    // se il salvataggio non riesce (o si annulla la domanda) torna al suo posto
    Timer { id: tRitorno; interval: 1500; onTriggered: { b.passi = 0; b.giorni = 0; b.passiFine = 0 } }
    onDatoChanged: { tRitorno.stop(); passi = 0; giorni = 0; passiFine = 0 }
}
