// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Sottobarra dei task ([bar] subbar = "on"): passando sopra un gruppo della
// barra, le sue finestre in fila accanto alla barra, dalla più recente per
// uso. L'ordine è quello del momento dell'apertura: finché è aperta i
// tasselli non si spostano sotto il puntatore. Resta aperta con il puntatore
// sul gruppo, sulla sottobarra, sulla sua anteprima o sul suo menu, e per
// 150 ms dopo: la finestra arriva fino al tassello padre (la striscia in
// mezzo è trasparente ma tiene il puntatore), così non ci sono buchi.
// Clic: la finestra in primo piano; centrale: la chiude; destro: il menu.
import QtQuick
import Quickshell

PopupWindow {
    id: sb
    required property Item attivita       // Attivita: menu, suggerimenti, attivazione
    property var suggeritore: null
    property Item padre: null             // il tassello del gruppo
    property string chiave: ""            // la voce della barra
    property var ordine: []               // le finestre, nell'ordine dell'apertura
    property bool sulPadre: false
    property bool occupata: false         // anteprima o menu di un suo tassello
    // chiusa con un clic: non si riapre finché il puntatore non lascia il gruppo
    property string sospesa: ""
    readonly property bool dentro: sulPadre || zona.hovered || occupata

    signal sosta(Item ancora, var finestra)
    signal lasciata()
    signal finestraChiusa()
    signal menuChiesto(Item ancora, var finestra)
    signal scelta(var finestra)

    readonly property int passo: 6
    readonly property int altezza: 46
    readonly property int margine: 8
    // dal tassello padre al bordo della barra, più lo stacco
    property real striscia: 17
    property real larghezzaBarra: 1280
    property real xPadre: 0               // nella barra
    property real xBarra: 0               // Attivita nella barra
    readonly property int bordoDestro: 48    // le linguette stanno sopra
    readonly property real spazioMax: Math.max(200, larghezzaBarra - 8 - bordoDestro)
    readonly property int nn: ordine.length
    readonly property real largo: nn === 0 ? 0 : Math.max(150, Math.min(240, Math.floor((spazioMax - 2 * margine - (nn - 1) * passo) / nn)))
    readonly property real contenuto: nn * (largo + passo) - passo
    readonly property real larghezzaTutta: Math.min(spazioMax, contenuto + 2 * margine)
    // comincia dal tassello padre; se non ci sta scorre a sinistra
    readonly property real xs: Math.max(8, Math.min(larghezzaBarra - bordoDestro - larghezzaTutta, xPadre))

    visible: false
    color: "transparent"
    implicitWidth: Math.max(1, larghezzaTutta)
    implicitHeight: altezza + 2 * margine + striscia
    anchor.item: base
    anchor.edges: Core.barraInAlto ? Edges.Bottom : Edges.Top
    anchor.gravity: Core.barraInAlto ? Edges.Bottom : Edges.Top
    // cambiano gruppo o numero di finestre: si riposiziona
    onXsChanged: if (visible) Qt.callLater(riposiziona)
    onLarghezzaTuttaChanged: if (visible) Qt.callLater(riposiziona)
    function riposiziona() { if (visible) anchor.updateAnchor() }

    // riferimenti nella barra: la base della sottobarra e, per anteprime e
    // menu, il posto di ogni tassello (così sono popup della barra, non di un
    // altro popup)
    Item {
        id: base
        parent: sb.attivita
        x: sb.xs - sb.xBarra
        width: sb.larghezzaTutta
        height: 30
    }
    Repeater {
        id: ancore
        parent: sb.attivita
        model: sb.ordine
        Item {
            required property int index
            parent: sb.attivita
            x: base.x + sb.margine + index * (sb.largo + sb.passo) - fila.contentX
            y: Core.barraInAlto ? base.y + base.height : base.y - sb.implicitHeight
            width: sb.largo; height: sb.implicitHeight
        }
    }

    function _prepara(tassello, finestre, chi) {
        const w = attivita.QsWindow.window
        larghezzaBarra = w ? w.width : 1280
        const p = tassello.mapToItem(null, 0, 0), a = attivita.mapToItem(null, 0, 0)
        xBarra = a.x
        xPadre = p.x
        base.y = p.y - a.y
        base.height = tassello.height
        striscia = Math.max(0, Core.barraInAlto ? (w ? w.height : 52) - p.y - tassello.height : p.y) + 4
        padre = tassello
        chiave = chi
        ordine = Core.perUso(finestre)
        fila.contentX = 0
    }
    // il puntatore entra in un gruppo; ferma: 0 se una è già aperta
    function entra(tassello, finestre, chi) {
        sulPadre = true
        chiusura.stop()
        if (sospesa === chi || visible && chiave === chi) return
        sospesa = ""
        apertura.t = { tassello: tassello, finestre: finestre, chi: chi }
        if (visible || Core.ritardoSottobarra === 0) apertura.triggered()
        else apertura.restart()
    }
    function esce() {
        sulPadre = false
        sospesa = ""
        apertura.stop()
        if (visible) chiusura.restart()
    }
    // rotella sul gruppo a sottobarra chiusa: resta chiusa finché non si esce
    function sospendi(chi) { if (!visible) { apertura.stop(); sospesa = chi } }
    function chiudi() { apertura.stop(); chiusura.stop(); visible = false }
    function apri(tassello, finestre, chi) {
        apertura.stop()
        sospesa = ""
        lasciata()
        _prepara(tassello, finestre, chi)
        if (ordine.length === 0) return
        Core.leggiTerminali()
        visible = true
        riposiziona()
    }
    // ION chiude i popup alla pressione fuori: il clic che segue sul gruppo
    // non deve riaprire
    property real chiusaAlle: 0
    property string chiusaDi: ""
    function alterna(tassello, finestre, chi) {
        const eraAperta = visible && chiave === chi || Date.now() - chiusaAlle < 400 && chiusaDi === chi
        if (eraAperta) { chiudi(); sospesa = chi }
        else apri(tassello, finestre, chi)
    }
    onVisibleChanged: if (!visible) { chiusaAlle = Date.now(); chiusaDi = chiave; lasciata() }
    onDentroChanged: if (dentro) chiusura.stop(); else if (visible) chiusura.restart()
    Timer {
        id: apertura
        property var t: null
        interval: Math.max(1, Core.ritardoSottobarra)
        onTriggered: { stop(); if (t && sb.sulPadre) sb.apri(t.tassello, t.finestre, t.chi) }
    }
    Timer { id: chiusura; interval: 150; onTriggered: if (!sb.dentro) sb.chiudi() }

    // le finestre del gruppo cambiano: via le chiuse, in fondo le nuove
    function aggiorna(finestre) {
        const r = ordine.filter(t => finestre.indexOf(t) >= 0)
        const n = r.concat(finestre.filter(t => r.indexOf(t) < 0))
        if (n.length === ordine.length && n.every((t, i) => t === ordine[i])) return
        lasciata()
        ordine = n
        if (n.length === 0) chiudi()
    }

    HoverHandler { id: zona }
    Smussato {
        x: 0
        y: Core.barraInAlto ? sb.striscia : 0
        width: sb.width; height: sb.altezza + 2 * sb.margine
        smusso: 9
        riempimento: Core.alfa(Core.c.background, 0.97)
        linea: Core.c.accent
        Flickable {
            id: fila
            anchors { fill: parent; margins: sb.margine }
            contentWidth: sb.contenuto
            clip: true
            interactive: false
            WheelHandler {
                acceptedDevices: PointerDevice.AllDevices
                onWheel: ev => {
                    const max = Math.max(0, fila.contentWidth - fila.width)
                    const d = ev.angleDelta.y || -ev.angleDelta.x
                    fila.contentX = Math.max(0, Math.min(max, fila.contentX - d / 2))
                }
            }
            Repeater {
                id: tasselli
                model: sb.ordine
                Item {
                    id: tt
                    required property var modelData
                    required property int index
                    readonly property var info: (Core.taskIon, Core.infoTask(modelData))
                    readonly property var vista: (Core.terminali, Core.vistaTask(modelData, info))
                    readonly property bool attiva: modelData.activated
                    readonly property bool urgente: !!(info && info.urgent)
                    readonly property bool sopra: area.containsMouse
                    readonly property int altroSpazio: info && info.workspace > 0 && sb.attivita.spaziQui.indexOf(info.workspace) < 0 ? info.workspace % 100 : 0
                    x: index * (sb.largo + sb.passo)
                    width: sb.largo; height: sb.altezza
                    opacity: modelData.minimized ? 0.7 : 1
                    Rectangle {
                        anchors.fill: parent
                        color: tt.attiva ? Core.alfa(Core.c.accent, 0.18) : tt.sopra ? Core.alfa(Core.c.panel, 0.95) : Core.alfa(Core.c.surface, 0.8)
                        border.width: tt.urgente ? 2 : 1
                        border.color: tt.urgente ? Core.c.critical : tt.vista.avviso ? Core.c.maintenance
                            : tt.attiva ? Core.c.accent : tt.sopra ? Core.alfa(Core.c.accent, 0.7) : Core.c.inactive_line
                    }
                    // ambiente dell'host
                    Rectangle { visible: !!tt.vista.h; width: 3; height: parent.height; color: Core.coloreHost(tt.vista.h) }
                    // pallino come negli elenchi: pieno aperta, vuoto ridotta
                    Rectangle {
                        x: 11; y: 11; width: 8; height: 8; radius: 4
                        color: tt.modelData.minimized ? "transparent" : tt.attiva ? Core.c.accent : Core.c.dim_text
                        border.width: 1.5; border.color: tt.modelData.minimized || !tt.attiva ? Core.c.dim_text : Core.c.accent
                    }
                    component Riga: Text {
                        property int n: 12
                        textFormat: Text.PlainText
                        maximumLineCount: 1
                        elide: Text.ElideRight
                        font.family: Core.car(n, "bar", "text"); font.pixelSize: Core.px(n, "bar", "text"); font.hintingPreference: Core.nitido(n, "bar", "text"); font.letterSpacing: Core.passo(n, "bar", "text")
                    }
                    Item {
                        id: prima
                        x: 26; y: 4
                        width: parent.width - 32 - (spazioW.visible ? 18 : 0); height: 20
                        Riga {
                            id: ut
                            visible: text !== ""
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, parent.width * 0.45)
                            text: tt.vista.host && tt.vista.utente ? tt.vista.utente + "@" : ""
                            color: tt.vista.root ? Core.c.critical : Core.c.dim_text
                        }
                        Riga {
                            anchors.verticalCenter: parent.verticalCenter
                            x: ut.visible ? ut.width : 0
                            width: parent.width - x
                            text: tt.vista.host || tt.vista.testo
                            color: tt.attiva ? Core.c.accent : Core.c.text
                            font.bold: true
                        }
                    }
                    Riga {
                        n: 11
                        x: 26; y: 24
                        width: parent.width - 32
                        text: tt.vista.host ? tt.vista.testo : tt.vista.sotto
                        color: Core.c.dim_text
                    }
                    Hex {
                        id: spazioW
                        visible: tt.altroSpazio > 0
                        anchors { right: parent.right; rightMargin: 5; top: parent.top; topMargin: 6 }
                        width: 15; height: 13
                        riempimento: Core.c.panel
                        Riga { n: 9; anchors.centerIn: parent; text: tt.altroSpazio; color: Core.c.accent; font.bold: true }
                    }
                    MouseArea {
                        id: area
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onContainsMouseChanged: if (containsMouse) sb.sosta(ancore.itemAt(tt.index), tt.modelData); else sb.lasciata()
                        onClicked: m => {
                            if (m.button === Qt.MiddleButton) { sb.finestraChiusa(); tt.modelData.close(); return }
                            if (m.button === Qt.RightButton) { sb.lasciata(); sb.menuChiesto(ancore.itemAt(tt.index), tt.modelData); return }
                            const t = tt.modelData
                            sb.chiudi()
                            sb.scelta(t)
                        }
                    }
                }
            }
        }
        // altre finestre oltre il bordo
        Rectangle { visible: fila.contentX > 1; x: 2; y: 10; width: 3; height: parent.height - 20; color: Core.c.accent }
        Rectangle { visible: fila.contentX < fila.contentWidth - fila.width - 1; x: parent.width - 5; y: 10; width: 3; height: parent.height - 20; color: Core.c.accent }
    }
}
