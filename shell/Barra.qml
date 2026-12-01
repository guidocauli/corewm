// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Barra in basso, personalizzabile: componenti in tre zone (sinistra, centro,
// destra) nell'ordine di corewm.toml [barra] o delle Impostazioni → Barra.
// Componenti: anello, spazi (nido d'ape), lanciatori, tray, task, allarme,
// risorse, rete, ora. La zona con il task manager si allarga; senza task le
// zone stanno ai lati e al centro. Clic destro su un'area vuota della barra o
// su un lanciatore: menu per personalizzarla.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Services.SystemTray

PanelWindow {
    id: barra
    required property var modelData
    screen: modelData

    anchors { left: true; right: true; bottom: true }
    implicitHeight: 52
    color: Core.c.superficie
    WlrLayershell.namespace: "corewm-barra"

    // disposizione (con i valori di serie finché corewmctl non risponde)
    readonly property var disp: {
        const b = Core.config.barra || {}
        return {
            sinistra: b.sinistra || ["anello", "spazi", "lanciatori", "tray"],
            centro: b.centro || ["task"],
            destra: b.destra || ["allarme", "risorse", "rete", "ora"],
            lanciatori: b.lanciatori || []
        }
    }
    readonly property bool conTask: disp.sinistra.indexOf("task") >= 0 || disp.centro.indexOf("task") >= 0 || disp.destra.indexOf("task") >= 0

    function giga(b) { return (b / 1073741824).toFixed(1) }
    function velocita(bps) {
        if (bps > 1048576) return (bps / 1048576).toFixed(1) + " MB/s"
        if (bps > 1024) return Math.round(bps / 1024) + " kB/s"
        return bps + " B/s"
    }
    // salva una zona o i lanciatori ("sinistra", "centro", "destra", "lanciatori")
    function salva(zona, elenco) { Core.salvaConfig("barra." + zona, elenco.join(",")) }
    function zonaDi(c) {
        for (const z of ["sinistra", "centro", "destra"]) if (disp[z].indexOf(c) >= 0) return z
        return ""
    }
    // sposta un lanciatore di un passo (-1 a sinistra, 1 a destra)
    function spostaLanciatore(id, passo) {
        const l = disp.lanciatori.slice()
        const i = l.indexOf(id), j = i + passo
        if (i < 0 || j < 0 || j >= l.length) return
        l[i] = l[j]; l[j] = id
        salva("lanciatori", l)
    }
    function togliLanciatore(id) { salva("lanciatori", disp.lanciatori.filter(x => x !== id)) }

    Rectangle {
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 1
        color: Core.alfa(Core.c.accento, 0.35)
    }

    // clic destro su un punto vuoto: personalizza
    MouseArea {
        id: fondoBarra
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        onClicked: menuBarra.alterna()
    }
    Item { id: puntoMenu; x: fondoBarra.mouseX; y: 0; width: 1; height: 1 }
    MenuNext {
        id: menuBarra
        sopra: puntoMenu
        titolo: Core.tr("ui.barra_titolo")
        voci: [
            { testo: Core.tr("ui.barra_personalizza"), azione: () => Core.apriImpostazioni("barra") },
            { testo: Core.tr("ui.barra_ripristina"), azione: () => Core.salvaConfig("barra", "") }
        ]
    }

    RowLayout {
        anchors { fill: parent; leftMargin: 20; rightMargin: 20 }
        spacing: 22
        Zona { elenco: barra.disp.sinistra }
        Item { Layout.fillWidth: !barra.conTask; implicitWidth: 0 }
        Zona { elenco: barra.disp.centro }
        Item { Layout.fillWidth: !barra.conTask; implicitWidth: 0 }
        Zona { elenco: barra.disp.destra }
    }

    // una zona: i componenti in fila; si allarga se contiene il task manager
    component Zona: RowLayout {
        id: zona
        property var elenco: []
        spacing: 18
        Layout.fillWidth: elenco.indexOf("task") >= 0
        Layout.fillHeight: true
        Repeater {
            model: zona.elenco
            Loader {
                required property var modelData
                // i componenti tengono la loro misura; solo il task manager si allarga
                Layout.fillWidth: modelData === "task"
                Layout.fillHeight: modelData === "task"
                Layout.minimumWidth: modelData === "task" || !item ? 0 : item.implicitWidth
                Layout.preferredWidth: modelData === "task" ? 100 : (item ? item.implicitWidth : 0)
                Layout.preferredHeight: modelData === "task" ? -1 : (item ? item.implicitHeight : 0)
                Layout.alignment: Qt.AlignVCenter
                sourceComponent: ({
                    anello: cAnello, spazi: cSpazi, lanciatori: cLanciatori, tray: cTray, task: cTask,
                    allarme: cAllarme, risorse: cRisorse, rete: cRete, ora: cOra
                })[modelData] || null
            }
        }
    }

    // --- componenti ----------------------------------------------------------
    Component {
        id: cAnello
        Hex {
            implicitWidth: 44; implicitHeight: 38
            riempimento: areaAnello.containsMouse ? Core.c.accento : Core.c.critico
            Image {
                visible: source != ""
                anchors.centerIn: parent
                width: 22; height: 22
                source: Core.icona("barra-anello")
                sourceSize: Qt.size(44, 44)
            }
            MouseArea {
                id: areaAnello
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Core.alternaAnello()
            }
        }
    }

    // nido d'ape: 7 spazi di lavoro
    Component {
        id: cSpazi
        Item {
            id: nido
            implicitWidth: 44; implicitHeight: 40
            Repeater {
                model: 7
                Hex {
                    required property int index
                    readonly property int numero: index + 1
                    readonly property var pos: Core.posizioni[numero]
                    readonly property var info: Core.infoSpazio(numero)
                    width: 14; height: 12
                    x: 15 + pos[0] * 11.3
                    y: 14 + (pos[1] + pos[0] / 2) * 13
                    riempimento: info && info.focused ? Core.c.accento
                               : info && info.urgent ? Core.c.critico
                               : info ? Core.c.testoTenue
                               : Core.c.lineaInattiva
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Core.vaiA(parent.numero)
                    }
                }
            }
            MouseArea {
                anchors.fill: parent
                z: -1
                onClicked: Core.panoramicaAperta = true
            }
        }
    }

    // lanciatori: un clic apre l'app, il destro la sposta o la toglie
    Component {
        id: cLanciatori
        Row {
            spacing: 6
            Repeater {
                model: barra.disp.lanciatori
                Item {
                    id: lanciatore
                    required property var modelData
                    required property int index
                    readonly property var app: Core.app(modelData)
                    implicitWidth: 34; implicitHeight: 34
                    width: 34; height: 34
                    Smussato {
                        anchors.fill: parent
                        smusso: 6
                        riempimento: areaL.containsMouse ? Core.alfa(Core.c.accento, 0.18) : "transparent"
                        linea: areaL.containsMouse ? Core.c.accento : "transparent"
                    }
                    IconImage {
                        anchors.centerIn: parent
                        implicitSize: 22
                        source: Core.iconaApp(lanciatore.app)
                        visible: source != ""
                    }
                    Text {
                        visible: !lanciatore.app
                        anchors.centerIn: parent
                        text: String(lanciatore.modelData).charAt(0).toUpperCase()
                        color: Core.c.testoTenue
                        font.family: Core.fontTitoli; font.pixelSize: 14; font.bold: true
                    }
                    MouseArea {
                        id: areaL
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: mouse => {
                            if (mouse.button === Qt.RightButton) menuL.alterna()
                            else if (lanciatore.app) Core.lanciaApp(lanciatore.app)
                        }
                    }
                    MenuNext {
                        id: menuL
                        sopra: lanciatore
                        titolo: (lanciatore.app ? lanciatore.app.name : lanciatore.modelData).toUpperCase()
                        voci: [
                            { testo: Core.tr("ui.lanciatore_apri"), attivo: !!lanciatore.app, azione: () => Core.lanciaApp(lanciatore.app) },
                            { separatore: true },
                            { testo: "◂ " + Core.tr("ui.sposta_sinistra"), attivo: lanciatore.index > 0,
                              azione: () => barra.spostaLanciatore(lanciatore.modelData, -1) },
                            { testo: Core.tr("ui.sposta_destra") + " ▸", attivo: lanciatore.index < barra.disp.lanciatori.length - 1,
                              azione: () => barra.spostaLanciatore(lanciatore.modelData, 1) },
                            { testo: Core.tr("ui.lanciatore_togli"), pericolo: true, azione: () => barra.togliLanciatore(lanciatore.modelData) },
                            { separatore: true },
                            { testo: Core.tr("ui.barra_personalizza"), azione: () => Core.apriImpostazioni("barra") }
                        ]
                    }
                }
            }
        }
    }

    // tray: menu contestuale DBusMenu nello stile della barra, con i sottomenu
    Component {
        id: cTray
        Row {
            spacing: 8
            Repeater {
                model: SystemTray.items
                Item {
                    id: voceTray
                    required property var modelData
                    width: 20; height: 20
                    anchors.verticalCenter: parent.verticalCenter
                    // sottomenu aperti (dal più esterno): si torna indietro con "◂"
                    property var pila: []
                    IconImage {
                        anchors.fill: parent
                        source: voceTray.modelData.icon
                    }
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: mouse => {
                            const it = voceTray.modelData
                            if (mouse.button === Qt.MiddleButton) it.secondaryActivate()
                            else if (mouse.button === Qt.LeftButton && !it.onlyMenu) it.activate()
                            else if (it.hasMenu) voceTray.apriMenu()
                        }
                        onWheel: ev => voceTray.modelData.scroll(ev.angleDelta.y / 120, false)
                    }
                    function apriMenu() {
                        pila = []
                        menuTray.alterna()
                    }
                    // il menu e i sottomenu aperti restano tutti aperti (un
                    // sottomenu DBus vive solo finché è aperto il suo genitore)
                    QsMenuOpener { id: apri; menu: voceTray.modelData.menu }
                    property var aperti: []
                    Instantiator {
                        model: voceTray.pila
                        delegate: QsMenuOpener {
                            required property var modelData
                            menu: modelData
                        }
                        onObjectAdded: (i, o) => { const a = voceTray.aperti.slice(); a[i] = o; voceTray.aperti = a }
                        onObjectRemoved: (i, o) => { voceTray.aperti = voceTray.aperti.slice(0, i) }
                    }
                    readonly property var corrente: pila.length > 0 && aperti.length === pila.length ? aperti[pila.length - 1] : apri
                    MenuNext {
                        id: menuTray
                        sopra: voceTray
                        larghezza: 260
                        titolo: (voceTray.modelData.tooltipTitle || voceTray.modelData.title || voceTray.modelData.id || "").toUpperCase()
                        voci: {
                            const v = []
                            if (voceTray.pila.length > 0)
                                v.push({ testo: "◂ " + Core.tr("ui.indietro"), resta: true, azione: () => {
                                    voceTray.pila = voceTray.pila.slice(0, -1)
                                } })
                            for (const e of voceTray.corrente.children.values) {
                                if (e.isSeparator) { v.push({ separatore: true }); continue }
                                const conSpunta = e.buttonType !== QsMenuButtonType.None
                                v.push({
                                    testo: (e.text || "").replace(/_(?=[^_])/, "") + (e.hasChildren ? "  ▸" : ""),
                                    attivo: e.enabled,
                                    spunta: conSpunta ? e.checkState === Qt.Checked : undefined,
                                    resta: e.hasChildren,
                                    azione: e.hasChildren
                                        ? () => { voceTray.pila = voceTray.pila.concat([e]) }
                                        : () => e.triggered()
                                })
                            }
                            return v
                        }
                    }
                }
            }
        }
    }

    Component {
        id: cTask
        Attivita { schermo: barra.screen }
    }

    // allarme: sei sfere che ruotano quando c'è una notifica critica
    Component {
        id: cAllarme
        Item {
            id: allarme
            visible: Core.critiche > 0
            implicitWidth: visible ? 30 : 0; implicitHeight: 30
            Repeater {
                model: 6
                Rectangle {
                    required property int index
                    width: 6; height: 6; radius: 3
                    color: Core.c.critico
                    x: 12 + 11 * Math.cos(index * Math.PI / 3 + rotazione.angolo)
                    y: 12 + 11 * Math.sin(index * Math.PI / 3 + rotazione.angolo)
                    opacity: 0.4 + 0.6 * ((index + 1) / 6)
                }
            }
            QtObject { id: rotazione; property real angolo: 0 }
            NumberAnimation {
                target: rotazione; property: "angolo"
                from: 0; to: 2 * Math.PI; duration: 1600
                loops: Animation.Infinite
                running: allarme.visible && Core.anim > 0
            }
            MouseArea {
                anchors.fill: parent
                onClicked: Core.alternaLinguetta("notifiche")
            }
        }
    }

    Component {
        id: cRisorse
        Text {
            color: Core.c.testoTenue
            font.family: Core.fontMono
            font.pixelSize: 13
            text: Core.tr("ui.sistema_cpu") + " " + Math.round(Core.risorse.cpu) + "%   "
                + Core.tr("ui.sistema_memoria") + " " + barra.giga(Core.risorse.mem_usata) + "/" + barra.giga(Core.risorse.mem_totale) + " GB"
                + (Core.risorse.batteria >= 0 ? "   " + Core.tr("ui.sistema_batteria") + " " + Core.risorse.batteria + "%" : "")
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: Core.apriMonitor()
            }
        }
    }

    Component {
        id: cRete
        Text {
            color: Core.c.testoTenue
            font.family: Core.fontMono
            font.pixelSize: 13
            text: "▼ " + barra.velocita(Core.risorse.rx_bps)
        }
    }

    Component {
        id: cOra
        Text {
            color: Core.c.accento
            font.family: Core.fontMono
            font.pixelSize: 14
            font.weight: Font.DemiBold
            text: Qt.formatDateTime(orologio.date, "hh:mm")
        }
    }

    SystemClock { id: orologio; precision: SystemClock.Minutes }
}
