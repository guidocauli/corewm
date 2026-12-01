// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Barra del titolo in stile Next, disegnata sopra quella di Sway per una
// finestra. Clic: attiva la finestra. Doppio clic: tessera <-> fluttuante.
// Trascinamento: sposta una fluttuante; su una tessera, la scambia con la
// tessera su cui viene lasciata. Clic destro: opzioni dell'host.
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: deco
    required property var modelData            // id della finestra di sway
    readonly property var f: Core.mappaFinestre[modelData] || null

    // durante il trascinamento la barra resta ferma dov'era: le coordinate
    // del mouse restano coerenti anche se la finestra si sposta
    property bool trascinando: false
    property var barraFerma: null
    readonly property var b: trascinando && barraFerma ? barraFerma
                           : (f ? f.barra : ({ x: 0, y: 0, width: 1, height: 1 }))

    visible: f !== null && !f.coperta
    screen: Core.schermo(f ? f.uscita : "")
    anchors { top: true; left: true }
    margins { left: b.x; top: b.y }
    implicitWidth: Math.max(1, b.width)
    implicitHeight: Math.max(1, b.height)
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "corewm-decorazione"

    readonly property bool attiva: f ? f.attiva : false
    readonly property bool bersaglio: Core.trascinaSu === modelData
    readonly property bool sorgente: Core.trascinaDa === modelData
    readonly property color coloreHost: f && f.host && f.stato
        ? Core.coloreHost({ stato: f.stato, colore: f.colore }) : "transparent"

    // ---------------------------------------------------------------- aspetto
    Item {
        id: aspetto
        anchors.fill: parent
        // trascinando una fluttuante si vede la barra di sway che la segue
        opacity: deco.trascinando && deco.f && deco.f.fluttuante ? 0 : (deco.sorgente ? 0.55 : 1)

        Rectangle {
            anchors.fill: parent
            color: Core.c.superficie
        }
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: 1
            color: deco.bersaglio ? Core.c.critico
                 : deco.attiva ? Core.c.accento
                 : (deco.f && deco.f.urgente ? Core.c.critico : Core.c.lineaInattiva)
        }
        Etichetta {
            id: titolo
            x: 0; y: 0
            height: parent.height - 1
            width: Math.min(implicitWidth, deco.width * 0.6, Math.max(40, pulsanti.x - 16))
            fondo: deco.bersaglio ? Core.c.critico : (deco.attiva ? Core.c.accento : Core.c.pannello)
            colore: deco.bersaglio || deco.attiva ? Core.c.fondo : Core.c.testo
            dimensione: 13
            testo: (deco.bersaglio ? "⇄  " : "") + (deco.f ? deco.f.titolo : "")
        }
        // ambiente dell'host collegato
        Row {
            id: ambiente
            visible: deco.f !== null && deco.f.host !== "" && deco.f.stato !== "" && spazio > 30
            // non deve mai finire sotto i pulsanti
            readonly property real spazio: pulsanti.x - titolo.width - 30
            anchors { left: titolo.right; leftMargin: 10; verticalCenter: parent.verticalCenter }
            spacing: 6
            Hex {
                width: 14; height: 12
                anchors.verticalCenter: parent.verticalCenter
                riempimento: deco.coloreHost
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, Math.max(0, ambiente.spazio - 20))
                elide: Text.ElideRight
                text: deco.f ? (Core.tr("ui.legenda_" + deco.f.stato) + (deco.f.tipo ? " · " + deco.f.tipo : "")).toUpperCase() : ""
                color: deco.coloreHost
                font.family: Core.fontTitoli; font.pixelSize: 12; font.weight: Font.Bold; font.letterSpacing: 1
            }
        }
        // linea tratteggiata tra il titolo e i pulsanti, come in Next
        Item {
            anchors { left: ambiente.visible ? ambiente.right : titolo.right; leftMargin: 14; right: parent.right; rightMargin: parent.width - pulsanti.x + 10; verticalCenter: parent.verticalCenter }
            visible: width > 20
            height: 2
            opacity: 0.6
            Row {
                anchors.fill: parent
                spacing: 6
                clip: true
                Repeater {
                    model: Math.max(0, Math.floor(parent.width / 16))
                    Rectangle { width: 10; height: 2; color: deco.attiva ? Core.c.accento : Core.c.lineaInattiva }
                }
            }
        }
    }

    // ------------------------------------------------------ mouse sulla barra
    MouseArea {
        id: area
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        hoverEnabled: true
        property real px: 0
        property real py: 0
        property var corpoIniziale: null
        property bool mosso: false

        function globale(m) {
            return { x: deco.f.origine.x + deco.b.x + m.x, y: deco.f.origine.y + deco.b.y + m.y }
        }

        onPressed: mouse => {
            if (!deco.f) return
            if (mouse.button === Qt.RightButton) {
                if (deco.f.host) Core.apriOpzioniHost(deco.f.host)
                return
            }
            px = mouse.x; py = mouse.y; mosso = false
            corpoIniziale = deco.f.corpo
            Core.comandoFinestra(deco.modelData, "focus")
        }
        onPositionChanged: mouse => {
            if (!pressed || !deco.f || !corpoIniziale || !(pressedButtons & Qt.LeftButton)) return
            const dx = mouse.x - px, dy = mouse.y - py
            if (!mosso && Math.abs(dx) + Math.abs(dy) < 8) return
            if (!mosso) {
                mosso = true
                deco.barraFerma = deco.f.barra
                deco.trascinando = true
                if (!deco.f.fluttuante) Core.trascinaDa = deco.modelData
            }
            if (deco.f.fluttuante) {
                spostamento.x = Math.round(corpoIniziale.x + dx)
                spostamento.y = Math.round(corpoIniziale.y + dy)
                if (!spostamento.running) spostamento.start()
            } else {
                const g = globale(mouse)
                Core.trascinaSu = Core.tesseraSotto(g.x, g.y, deco.modelData)
            }
        }
        onReleased: mouse => {
            if (mosso && deco.f && !deco.f.fluttuante && Core.trascinaSu >= 0)
                Core.comandoFinestra(deco.modelData, "swap container with con_id " + Core.trascinaSu)
            if (mosso && deco.f && deco.f.fluttuante) spostamento.applica()
            Core.trascinaDa = -1; Core.trascinaSu = -1
            deco.trascinando = false; deco.barraFerma = null
            mosso = false; corpoIniziale = null
        }
        onDoubleClicked: mouse => {
            if (mouse.button === Qt.LeftButton) Core.comandoFinestra(deco.modelData, "floating toggle")
        }
    }

    // gli spostamenti di una fluttuante vanno a sway al massimo ~60 volte al secondo
    Timer {
        id: spostamento
        interval: 16
        property int x: 0
        property int y: 0
        function applica() { Core.comandoFinestra(deco.modelData, "move absolute position " + x + " " + y) }
        onTriggered: applica()
    }

    // ------------------------------------------------------------- pulsanti
    Row {
        id: pulsanti
        anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
        spacing: 4
        opacity: aspetto.opacity
        Pulsante {
            implicitWidth: 34; implicitHeight: Math.max(14, deco.height - 8)
            dimensione: 15
            accento: deco.f ? deco.f.fluttuante : false
            testo: deco.f && deco.f.fluttuante ? "◆" : "◇"
            onPremuto: Core.comandoFinestra(deco.modelData, "floating toggle")
        }
        Pulsante {
            implicitWidth: 34; implicitHeight: Math.max(14, deco.height - 8)
            dimensione: 17
            colore: Core.c.critico
            accento: deco.attiva
            testo: "×"
            onPremuto: Core.comandoFinestra(deco.modelData, "kill")
        }
    }
}
