// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Barra di scorrimento: si scrive dentro un Flickable, ListView o GridView e
// c'è solo quando il contenuto non ci sta. Si trascina; un clic fuori dal
// cursore porta lì. Niente animazioni: si ridisegna solo scorrendo.
import QtQuick

Item {
    id: barra
    // la vista: chi contiene la barra (che nasce dentro il suo contentItem)
    property Flickable vista: null
    property bool orizzontale: false
    // > 0: fuori dalla vista, a questa distanza dal bordo destro
    property real fuori: 0
    Component.onCompleted: {
        let p = parent
        while (p && !(p instanceof Flickable)) p = p.parent
        vista = p
        if (p) parent = Qt.binding(() => fuori > 0 && p.parent ? p.parent : p)
    }

    readonly property real totale: vista ? (orizzontale ? vista.contentWidth : vista.contentHeight) : 0
    readonly property real finestra: vista ? (orizzontale ? vista.width : vista.height) : 0
    readonly property real corsa: Math.max(0, totale - finestra)
    readonly property real lungo: orizzontale ? width : height
    readonly property real cursore: Math.min(lungo, Math.max(28, lungo * finestra / Math.max(1, totale)))
    readonly property real quota: {
        if (!vista || corsa <= 0) return 0
        const v = orizzontale ? vista.contentX - vista.originX : vista.contentY - vista.originY
        return Math.max(0, Math.min(1, v / corsa))
    }
    function porta(q) {
        const v = Math.max(0, Math.min(1, q)) * corsa
        if (orizzontale) vista.contentX = vista.originX + v
        else vista.contentY = vista.originY + v
    }

    visible: !!vista && vista.visible && corsa > 1 && finestra > 40
    z: 50
    x: !vista || orizzontale ? 0 : fuori > 0 ? vista.x + vista.width + fuori : vista.width - width
    y: !vista ? 0 : orizzontale ? vista.height - height : fuori > 0 ? vista.y : 0
    width: orizzontale ? (vista ? vista.width - 10 : 0) : 10
    height: orizzontale ? 10 : (vista ? vista.height : 0)

    readonly property bool viva: area.containsMouse || area.pressed
    Rectangle {
        visible: barra.viva
        anchors.fill: parent
        color: Core.alfa(Core.c.accent, 0.1)
    }
    Rectangle {
        readonly property real spessore: barra.viva ? 8 : 4
        readonly property real inizio: barra.quota * (barra.lungo - barra.cursore)
        x: barra.orizzontale ? inizio : barra.width - spessore - 1
        y: barra.orizzontale ? barra.height - spessore - 1 : inizio
        width: barra.orizzontale ? barra.cursore : spessore
        height: barra.orizzontale ? spessore : barra.cursore
        color: Core.alfa(Core.c.accent, area.pressed ? 1 : barra.viva ? 0.8 : 0.45)
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        // il Flickable non si prende il trascinamento della barra
        preventStealing: true
        property real presa: 0
        function dove(m) { return barra.orizzontale ? m.x : m.y }
        function segui(m) {
            const c = barra.lungo - barra.cursore
            if (c > 0) barra.porta((dove(m) - presa) / c)
        }
        onPressed: m => {
            barra.vista.cancelFlick()
            const inizio = barra.quota * (barra.lungo - barra.cursore), p = dove(m)
            if (p >= inizio && p <= inizio + barra.cursore) presa = p - inizio
            else { presa = barra.cursore / 2; segui(m) }
        }
        onPositionChanged: m => { if (pressed) segui(m) }
        // fuori dalla vista la rotella non le arriverebbe
        onWheel: w => {
            const d = w.pixelDelta.y || w.angleDelta.y / 2
            if (barra.fuori > 0 && d) barra.porta(barra.quota - d / Math.max(1, barra.corsa))
            else w.accepted = false
        }
    }
}
