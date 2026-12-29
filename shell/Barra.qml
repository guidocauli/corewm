// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Barra in basso, personalizzabile: componenti in tre zone (sinistra, centro,
// destra) nell'ordine di corewm.toml [barra] o delle Impostazioni → Barra.
// Componenti: anello, spazi (nido d'ape), lanciatori, tray, task, allarme,
// risorse, rete, ora. La zona con il task manager si allarga; senza task le
// zone stanno ai lati e al centro. Clic destro su un'area vuota della barra o
// su un lanciatore: menu per personalizzarla.
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Services.SystemTray

PanelWindow {
    id: barra
    required property var modelData
    screen: modelData

    // in basso (Default) o in alto: [bar] position
    anchors { left: true; right: true; bottom: !Core.barraInAlto; top: Core.barraInAlto }
    implicitHeight: 52
    color: Core.c.surface
    WlrLayershell.namespace: "corewm-barra"

    // disposizione (con i valori di serie finché corewmctl non risponde)
    readonly property var disp: {
        const b = Core.config.bar || {}
        return {
            left: b.left || ["ring", "workspaces", "launchers"],
            center: b.center || ["task"],
            right: b.right || ["tray", "alarm", "resources", "keyboard", "audio", "volumes", "network", "clock"],
            launchers: b.launchers || []
        }
    }
    readonly property bool conTask: disp.left.indexOf("task") >= 0 || disp.center.indexOf("task") >= 0 || disp.right.indexOf("task") >= 0

    function giga(b) { return (b / 1073741824).toFixed(1) }
    function velocita(bps) {
        if (bps > 1048576) return (bps / 1048576).toFixed(1) + " MB/s"
        if (bps > 1024) return Math.round(bps / 1024) + " kB/s"
        return bps + " B/s"
    }
    // salva una zona o i lanciatori ("sinistra", "centro", "destra", "lanciatori")
    function salva(zona, elenco) { Core.salvaConfig("bar." + zona, elenco.join(",")) }
    function zonaDi(c) {
        for (const z of ["left", "center", "right"]) if (disp[z].indexOf(c) >= 0) return z
        return ""
    }
    // sposta un lanciatore di un passo (-1 a sinistra, 1 a destra)
    function spostaLanciatore(id, passo) {
        const l = disp.launchers.slice()
        const i = l.indexOf(id), j = i + passo
        if (i < 0 || j < 0 || j >= l.length) return
        l[i] = l[j]; l[j] = id
        salva("launchers", l)
    }
    function togliLanciatore(id) { salva("launchers", disp.launchers.filter(x => x !== id)) }

    Rectangle {
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 1
        color: Core.alfa(Core.c.accent, 0.35)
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
        versoIlBasso: Core.barraInAlto
        id: menuBarra
        sopra: puntoMenu
        titolo: Core.tr("ui.barra_titolo")
        voci: [
            { text: Core.tr("ui.barra_personalizza"), azione: () => Core.apriImpostazioni("bar") }
        ]
    }

    // --- suggerimenti (tooltip): uno solo per la barra, sopra l'elemento ----
    property var candidato: null
    function suggerisci(elemento, testo) {
        if (!testo) return
        candidato = { elemento: elemento, text: testo }
        if (suggerimento.visible) mostraSuggerimento()
        else attesaSuggerimento.restart()
    }
    function nascondi(elemento) {
        if (candidato && elemento && candidato.elemento !== elemento) return
        candidato = null
        attesaSuggerimento.stop()
        suggerimento.visible = false
    }
    function mostraSuggerimento() {
        if (!candidato) return
        suggerimento.visible = false
        suggerimento.sopra = candidato.elemento
        suggerimento.testo = candidato.text
        suggerimento.visible = true
    }
    Timer { id: attesaSuggerimento; interval: 550; onTriggered: barra.mostraSuggerimento() }
    PopupWindow {
        id: suggerimento
        property Item sopra: null
        property string testo: ""
        visible: false
        anchor.item: sopra
        anchor.edges: Core.barraInAlto ? Edges.Bottom : Edges.Top
        anchor.gravity: Core.barraInAlto ? Edges.Bottom : Edges.Top
        anchor.margins.top: Core.barraInAlto ? 6 : -6
        implicitWidth: Math.min(420, testoSugg.implicitWidth + 22)
        implicitHeight: testoSugg.implicitHeight + 14
        color: "transparent"
        Smussato {
            anchors.fill: parent
            smusso: 6
            riempimento: Core.c.background
            linea: Core.c.accent
            Text {
                id: testoSugg
                x: 11; y: 7
                width: Math.min(implicitWidth, 398)
                wrapMode: Text.Wrap
                text: suggerimento.testo
                color: Core.c.text
                font.family: Core.car(12, "bar", "text"); font.pixelSize: Core.px(12, "bar", "text"); font.hintingPreference: Core.nitido(12, "bar", "text"); font.letterSpacing: Core.passo(12, "bar", "text")
            }
        }
    }

    RowLayout {
        anchors { fill: parent; leftMargin: 20; rightMargin: 20 }
        spacing: 22
        Zona { elenco: barra.disp.left }
        Item { Layout.fillWidth: !barra.conTask; implicitWidth: 0 }
        Zona { elenco: barra.disp.center }
        Item { Layout.fillWidth: !barra.conTask; implicitWidth: 0 }
        Zona { elenco: barra.disp.right }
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
                    ring: cAnello, workspaces: cSpazi, launchers: cLanciatori, tray: cTray, task: cTask,
                    alarm: cAllarme, resources: cRisorse, keyboard: cTastiera, audio: cAudio, volumes: cVolumi, network: cRete, clock: cOra
                })[modelData] || null
            }
        }
    }

    // --- componenti ----------------------------------------------------------
    Component {
        id: cAnello
        // l'esagono dentro un Item di misura fissa: una Shape messa
        // direttamente nel Loader del layout poteva restare grande quasi
        // zero, e il pulsante non si vedeva né si poteva premere
        Item {
            id: pulsanteAnello
            implicitWidth: 44; implicitHeight: 38
            // una «bar-ring» nella cartella delle icone dell'utente resta la sua
            readonly property string propria: Core.icone["bar-ring"] || ""
            EsagonoMenu {
                anchors.fill: parent
                conSegno: pulsanteAnello.propria === ""
                bordo: areaAnello.containsMouse ? Core.c.accent : Core.c.critical
                segno: areaAnello.containsMouse ? Core.c.critical : Core.c.accent
            }
            Icona {
                anchors.centerIn: parent
                lato: 19
                source: pulsanteAnello.propria
            }
            MouseArea {
                id: areaAnello
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                // [bar] ring_click = classic: il menu a elenco al posto dell'anello
                // (Mod+R e le altre scorciatoie aprono sempre l'anello)
                onClicked: Core.menuClassico ? menuClassico.alterna() : Core.alternaAnello()
                onContainsMouseChanged: containsMouse
                    ? barra.suggerisci(pulsanteAnello, Core.tr(Core.menuClassico ? "ui.sugg_menu_classico" : "ui.sugg_anello"))
                    : barra.nascondi(pulsanteAnello)
            }
            MenuClassico { id: menuClassico; sopra: pulsanteAnello }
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
                    riempimento: info && info.focused ? Core.c.accent
                               : info && info.urgent ? Core.c.critical
                               : info ? Core.c.dim_text
                               : Core.c.inactive_line
                    // un file trascinato e tenuto sopra: si va a quello spazio
                    SoffermaTrascina {
                        anchors.fill: parent
                        onSoffermato: Core.vaiA(parent.numero)
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        hoverEnabled: true
                        onClicked: Core.vaiA(parent.numero)
                        onContainsMouseChanged: containsMouse
                            ? barra.suggerisci(parent, Core.tr("ui.spazio", parent.numero) + " · Super+" + parent.numero
                                + (parent.info && parent.info.focused ? " · " + Core.tr("ui.sugg_attivo") : ""))
                            : barra.nascondi(parent)
                    }
                }
            }
            MouseArea {
                anchors.fill: parent
                z: -1
                onClicked: Core.esegui(["nest"])
            }
        }
    }

    // lanciatori: un clic apre l'app, il destro la sposta o la toglie
    Component {
        id: cLanciatori
        Row {
            spacing: 6
            Repeater {
                model: barra.disp.launchers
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
                        riempimento: areaL.containsMouse ? Core.alfa(Core.c.accent, 0.18) : "transparent"
                        linea: areaL.containsMouse ? Core.c.accent : "transparent"
                    }
                    Icona {
                        id: iconaL
                        anchors.centerIn: parent
                        lato: 22
                        // anche prima che Quickshell abbia letto le app (cache)
                        source: Core.iconaPerId(lanciatore.modelData)
                        visible: source != ""
                    }
                    Text {
                        visible: !iconaL.visible
                        anchors.centerIn: parent
                        text: String(lanciatore.modelData).charAt(0).toUpperCase()
                        color: Core.c.dim_text
                        font.family: Core.car(14, "bar", "titles"); font.pixelSize: Core.px(14, "bar", "titles"); font.hintingPreference: Core.nitido(14, "bar", "titles"); font.letterSpacing: Core.passo(14, "bar", "titles"); font.bold: true
                    }
                    MouseArea {
                        id: areaL
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: mouse => {
                            barra.nascondi(lanciatore)
                            if (mouse.button === Qt.RightButton) menuL.alterna()
                            else if (lanciatore.app) Core.lanciaApp(lanciatore.app)
                        }
                        onContainsMouseChanged: containsMouse
                            ? barra.suggerisci(lanciatore, lanciatore.app
                                ? lanciatore.app.name + (lanciatore.app.genericName ? "\n" + lanciatore.app.genericName : "")
                                : lanciatore.modelData)
                            : barra.nascondi(lanciatore)
                    }
                    MenuNext {
                        versoIlBasso: Core.barraInAlto
                        id: menuL
                        sopra: lanciatore
                        titolo: (lanciatore.app ? lanciatore.app.name : lanciatore.modelData).toUpperCase()
                        voci: [
                            { text: Core.tr("ui.lanciatore_apri"), active: !!lanciatore.app, azione: () => Core.lanciaApp(lanciatore.app) },
                            { separatore: true },
                            { text: "◂ " + Core.tr("ui.sposta_sinistra"), active: lanciatore.index > 0,
                              azione: () => barra.spostaLanciatore(lanciatore.modelData, -1) },
                            { text: Core.tr("ui.sposta_destra") + " ▸", active: lanciatore.index < barra.disp.launchers.length - 1,
                              azione: () => barra.spostaLanciatore(lanciatore.modelData, 1) },
                            { text: Core.tr("ui.lanciatore_togli"), pericolo: true, azione: () => barra.togliLanciatore(lanciatore.modelData) },
                            { separatore: true },
                            { text: Core.tr("ui.barra_personalizza"), azione: () => Core.apriImpostazioni("bar") }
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
                    Icona {
                        anchors.fill: parent
                        lato: 20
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
                        hoverEnabled: true
                        onContainsMouseChanged: {
                            const it = voceTray.modelData
                            const t = [it.tooltipTitle || it.title || it.id, (it.tooltipDescription || "").replace(/<[^>]*>/g, "")]
                                .filter(x => !!x).join("\n")
                            containsMouse ? barra.suggerisci(voceTray, t) : barra.nascondi(voceTray)
                        }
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
                        versoIlBasso: Core.barraInAlto
                        id: menuTray
                        sopra: voceTray
                        larghezza: 260
                        titolo: (voceTray.modelData.tooltipTitle || voceTray.modelData.title || voceTray.modelData.id || "").toUpperCase()
                        voci: {
                            const v = []
                            if (voceTray.pila.length > 0)
                                v.push({ text: "◂ " + Core.tr("ui.indietro"), resta: true, azione: () => {
                                    voceTray.pila = voceTray.pila.slice(0, -1)
                                } })
                            for (const e of voceTray.corrente.children.values) {
                                if (e.isSeparator) { v.push({ separatore: true }); continue }
                                const conSpunta = e.buttonType !== QsMenuButtonType.None
                                v.push({
                                    text: (e.text || "").replace(/_(?=[^_])/, "") + (e.hasChildren ? "  ▸" : ""),
                                    active: e.enabled,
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
        Attivita { schermo: barra.screen; suggeritore: barra }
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
                    color: Core.c.critical
                    x: 12 + 11 * Math.cos(index * Math.PI / 3 + rotazione.angolo)
                    y: 12 + 11 * Math.sin(index * Math.PI / 3 + rotazione.angolo)
                    opacity: 0.4 + 0.6 * ((index + 1) / 6)
                }
            }
            QtObject { id: rotazione; property real angolo: 0 }
            // tre giri a ogni nuova notifica critica, poi fermo: un'animazione
            // senza fine fa ridisegnare barra e compositore a ogni refresh
            NumberAnimation {
                id: giroAllarme
                target: rotazione; property: "angolo"
                from: 0; to: 2 * Math.PI; duration: 1600
                loops: 3
                running: allarme.visible && Core.anim > 0
            }
            property int criticheViste: 0
            Connections {
                target: Core
                function onCriticheChanged() {
                    if (Core.critiche > allarme.criticheViste && Core.anim > 0) giroAllarme.restart()
                    allarme.criticheViste = Core.critiche
                }
            }
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                onClicked: Core.alternaLinguetta("notifications")
                onContainsMouseChanged: containsMouse
                    ? barra.suggerisci(allarme, Core.tr("ui.sugg_allarme", Core.critiche)) : barra.nascondi(allarme)
            }
        }
    }

    // un indicatore della barra: icona e valore
    component Indicatore: Row {
        property string icona: ""
        property string valore: ""
        property color colore: Core.c.dim_text
        spacing: 5
        Icona {
            anchors.verticalCenter: parent.verticalCenter
            lato: 16
            source: Core.icona(parent.icona)
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: parent.valore
            color: parent.colore
            font.family: Core.car(13, "bar", "text")
            font.pixelSize: Core.px(13, "bar", "text")
            font.hintingPreference: Core.nitido(13, "bar", "text")
            font.letterSpacing: Core.passo(13, "bar", "text")
        }
    }

    // grafico a torta di una percentuale: fondo spento, spicchio acceso
    // (oltre il 90% nel colore critico)
    component Torta: Item {
        id: torta
        property real valore: 0          // 0..100
        property int lato: 20
        readonly property color colore: valore >= 90 ? Core.c.critical : Core.c.accent
        readonly property real r: lato / 2
        implicitWidth: lato; implicitHeight: lato
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: Core.alfa(Core.c.inactive_line, 0.7)
            border.width: 1
            border.color: Core.alfa(torta.colore, 0.6)
        }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeWidth: 0
                strokeColor: "transparent"
                fillColor: torta.colore
                startX: torta.r; startY: torta.r
                PathLine { x: torta.r; y: 1 }
                PathAngleArc {
                    centerX: torta.r; centerY: torta.r
                    radiusX: torta.r - 1; radiusY: torta.r - 1
                    startAngle: -90
                    sweepAngle: 3.6 * Math.max(0, Math.min(99.9, torta.valore))
                }
                PathLine { x: torta.r; y: torta.r }
            }
        }
        // niente animazione del valore: una Shape animata fa ridisegnare a
        // Quickshell tutte le sue finestre (sfondi e pannelli a schermo intero
        // compresi) a ogni fotogramma, e il valore cambia ogni 2 s
    }
    // icona e torta di una risorsa
    component VoceRisorsa: Row {
        property string icona: ""
        property real valore: 0
        property int lato: 20
        spacing: 4
        Icona {
            anchors.verticalCenter: parent.verticalCenter
            lato: parent.lato <= 16 ? 12 : 16
            source: Core.icona(parent.icona)
        }
        Torta { anchors.verticalCenter: parent.verticalCenter; lato: parent.lato; valore: parent.valore }
    }

    // cpu, memoria, disco a torta (i valori nel suggerimento) su una riga o
    // su due righe (menu col tasto destro); la batteria resta col valore;
    // clic: monitor di sistema
    Component {
        id: cRisorse
        Item {
            id: risorse
            implicitWidth: fila.implicitWidth; implicitHeight: fila.implicitHeight
            readonly property real cpu: Math.round(Core.risorse.cpu)
            readonly property real mem: Math.round(100 * Core.risorse.mem_used / Math.max(1, Core.risorse.mem_total))
            readonly property real disco: Math.round(100 * Core.risorse.disk_used / Math.max(1, Core.risorse.disk_total))
            readonly property bool righe: (Core.config.bar || {}).resources === "rows"
            readonly property int lato: righe ? 15 : 20
            Row {
                id: fila
                spacing: 12
                Grid {
                    anchors.verticalCenter: parent.verticalCenter
                    rows: risorse.righe ? 2 : 1
                    flow: Grid.TopToBottom
                    columnSpacing: risorse.righe ? 8 : 12
                    rowSpacing: 3
                    VoceRisorsa { icona: "system-cpu"; valore: risorse.cpu; lato: risorse.lato }
                    VoceRisorsa { icona: "system-memory"; valore: risorse.mem; lato: risorse.lato }
                    VoceRisorsa { icona: "system-disk"; valore: risorse.disco; lato: risorse.lato }
                }
                Indicatore {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: Core.risorse.battery >= 0
                    icona: "system-battery"; valore: Core.risorse.battery + "%"
                    colore: Core.risorse.battery <= 10 ? Core.c.critical : Core.c.dim_text
                }
            }
            MenuNext {
                versoIlBasso: Core.barraInAlto
                id: menuRisorse
                sopra: risorse
                titolo: Core.tr("ui.comp_resources").toUpperCase()
                voci: [
                    { text: "Monarch", azione: () => Core.apriMonarch("system") },
                    { text: Core.tr("ui.risorse_monitor"), azione: () => Core.apriMonitor() },
                    { separatore: true },
                    { text: Core.tr("ui.risorse_una_riga"), spunta: !risorse.righe, azione: () => Core.salvaConfig("bar.resources", "") },
                    { text: Core.tr("ui.risorse_piu_righe"), spunta: risorse.righe, azione: () => Core.salvaConfig("bar.resources", "rows") }
                ]
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: m => {
                    barra.nascondi(risorse)
                    if (m.button === Qt.RightButton) menuRisorse.alterna()
                    else Core.apriMonarch("system")
                }
                onContainsMouseChanged: containsMouse
                    ? barra.suggerisci(risorse, Core.tr("ui.sugg_risorse",
                        Math.round(Core.risorse.cpu), Core.risorse.load.toFixed(2),
                        barra.giga(Core.risorse.mem_used), barra.giga(Core.risorse.mem_total),
                        barra.giga(Core.risorse.disk_used), barra.giga(Core.risorse.disk_total), "Monarch"))
                    : barra.nascondi(risorse)
            }
        }
    }

    // layout di tastiera: il codice di quello attivo (IT, US…); clic il
    // successivo, rotella avanti e indietro, clic destro l'elenco
    Component {
        id: cTastiera
        Item {
            id: tas
            readonly property var l: Core.layoutAttivo
            readonly property int n: Core.tastiera.layouts.length
            visible: n > 0
            implicitWidth: visible ? scatola.width : 0
            implicitHeight: 24
            function testo() {
                if (!l) return ""
                return Core.tr("ui.sugg_tastiera", l.name || l.code) + (n > 1 ? "\n" + Core.tr("ui.sugg_tastiera_cambio") : "")
            }
            Smussato {
                id: scatola
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(34, codice.implicitWidth + 16); height: 22
                smusso: 5
                riempimento: areaTas.containsMouse ? Core.alfa(Core.c.accent, 0.18) : "transparent"
                linea: Core.alfa(Core.c.accent, 0.7)
                Text {
                    id: codice
                    anchors.centerIn: parent
                    text: tas.l ? (tas.l.code || tas.l.name.slice(0, 2)).toUpperCase() + (tas.l.variant ? "·" + tas.l.variant.slice(0, 4) : "") : ""
                    color: Core.c.accent
                    font.family: Core.car(11, "bar", "titles"); font.pixelSize: Core.px(11, "bar", "titles"); font.hintingPreference: Core.nitido(11, "bar", "titles"); font.letterSpacing: Core.passo(11, "bar", "titles", 1); font.bold: true
                }
            }
            MenuNext {
                versoIlBasso: Core.barraInAlto
                id: menuTas
                sopra: tas
                titolo: Core.tr("ui.tastiera_layout").toUpperCase()
                larghezza: 260
                voci: Core.tastiera.layouts.map((x, i) => ({
                        text: (x.code || "?").toUpperCase() + (x.variant ? " (" + x.variant + ")" : "") + "  ·  " + x.name,
                        spunta: i === Core.tastiera.active, azione: () => Core.scegliLayout(i) }))
                    .concat([{ separatore: true },
                             { text: Core.tr("ui.tastiera_impostazioni"), spunta: false, azione: () => Core.apriImpostazioni("input/keyboard") }])
            }
            MouseArea {
                id: areaTas
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: m => {
                    barra.nascondi(tas)
                    if (m.button === Qt.RightButton || tas.n < 2) menuTas.alterna()
                    else Core.scegliLayout("next")
                }
                onWheel: ev => { if (tas.n > 1) Core.scegliLayout(ev.angleDelta.y > 0 ? "prev" : "next") }
                onContainsMouseChanged: containsMouse ? barra.suggerisci(tas, tas.testo()) : barra.nascondi(tas)
            }
        }
    }

    // audio: altoparlante col livello dell'uscita predefinita, microfono se
    // un'app registra; rotella volume, clic centrale muto, clic il mixer,
    // clic destro l'uscita
    Component {
        id: cAudio
        Item {
            id: aud
            implicitWidth: rigaAudio.implicitWidth
            implicitHeight: rigaAudio.implicitHeight
            readonly property var u: Core.uscita
            readonly property bool presente: Core.audio.server !== "" && u !== null
            opacity: presente ? 1 : 0.45
            function testo() {
                if (!presente) return Core.tr("ui.audio_nessun_server") + (Core.audio.error ? "\n" + Core.audio.error : "")
                return Core.tr(u.mute ? "ui.sugg_audio_muto" : "ui.sugg_audio", u.volume, u.description)
                    + (Core.microfonoInUso.length ? "\n" + Core.tr("ui.sugg_audio_mic", Core.microfonoInUso.map(x => x.app).join(", ")) : "")
            }
            Row {
            id: rigaAudio
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            Altoparlante {
                id: altop
                anchors.verticalCenter: parent.verticalCenter
                lato: 18
                muto: aud.presente && aud.u.mute
                livello: !aud.presente ? 0 : aud.u.volume === 0 ? 0 : aud.u.volume < 34 ? 1 : aud.u.volume < 67 ? 2 : 3
                colore: aud.presente && aud.u.volume > 100 ? Core.c.critical : Core.c.accent
            }
            // livello in verticale, come le barre della rete
            Item {
                anchors.verticalCenter: parent.verticalCenter
                width: 5; height: 18
                visible: aud.presente
                Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.accent, 0.18) }
                Rectangle {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: aud.presente ? parent.height * Math.min(1, aud.u.volume / 100) : 0
                    color: aud.presente && aud.u.mute ? Core.c.dim_text : Core.c.accent
                    Behavior on height { NumberAnimation { duration: 150 } }
                }
            }
            // un'app sta registrando dal microfono
            Altoparlante {
                anchors.verticalCenter: parent.verticalCenter
                visible: Core.microfonoInUso.length > 0
                microfono: true
                lato: 16
                muto: Core.ingresso !== null && Core.ingresso.mute
                colore: Core.c.critical
            }
            }
            MenuNext {
                versoIlBasso: Core.barraInAlto
                id: menuAudio
                sopra: aud
                titolo: Core.tr("ui.audio_uscita").toUpperCase()
                larghezza: 280
                voci: Core.audio.outputs.map(d => ({ text: d.description, spunta: d.default, azione: () => Core.audioPredefinito("output", d.id) }))
                    .concat([{ separatore: true },
                             { text: Core.tr("ui.audio_muto"), spunta: aud.presente && aud.u.mute, azione: () => Core.audioMuto("output", "@default") },
                             { text: Core.tr("ui.audio_mixer"), spunta: false, azione: () => { Core.linguetta = "audio" } }])
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                onClicked: m => {
                    barra.nascondi(aud)
                    if (m.button === Qt.RightButton) { if (aud.presente) menuAudio.alterna() }
                    else if (m.button === Qt.MiddleButton) { if (aud.presente) Core.audioMuto("output", "@default") }
                    else Core.alternaLinguetta("audio")
                }
                // a scatti di rotella (120): il touchpad manda tanti passi piccoli
                property real accumulo: 0
                onWheel: w => {
                    if (!aud.presente) return
                    accumulo += w.angleDelta.y
                    const scatti = accumulo > 0 ? Math.floor(accumulo / 120) : Math.ceil(accumulo / 120)
                    if (scatti === 0) return
                    accumulo -= scatti * 120
                    Core.audioVolume("output", "@default", (scatti > 0 ? "+" : "") + scatti * Core.audioPasso)
                }
                onContainsMouseChanged: containsMouse ? barra.suggerisci(aud, aud.testo()) : barra.nascondi(aud)
            }
        }
    }

    // rete: icona, ricezione e invio
    Component {
        id: cRete
        Row {
            spacing: 12
            // icona e due barre (ricezione, invio) in scala logaritmica:
            // 1 kB/s ≈ un terzo, 1 MB/s ≈ tre quarti, 100 MB/s piena
            Row {
                id: rete
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                function livello(bps) { return Math.max(0, Math.min(1, Math.log10(Math.max(0, bps) + 1) / 8)) }
                Icona {
                    id: iconaRete
                    anchors.verticalCenter: parent.verticalCenter
                    lato: 16
                    source: Core.icona("system-network")
                    // un clic: le impostazioni della rete (Wi‑Fi, connessioni, VPN)
                    TapHandler { onTapped: Core.apriImpostazioni("network") }
                    HoverHandler {
                        onHoveredChanged: hovered
                            ? barra.suggerisci(iconaRete, Core.tr("ui.sugg_rete", barra.velocita(Core.risorse.rx_bps), barra.velocita(Core.risorse.tx_bps)))
                            : barra.nascondi(iconaRete)
                    }
                }
                Repeater {
                    // ricezione nel colore primario, invio nel secondario; il
                    // modello resta fisso (i valori cambiano ogni secondo: le
                    // barre non si ricreano e il suggerimento non sparisce)
                    model: 2
                    Item {
                        id: colonnaRete
                        required property int index
                        readonly property var modelData: index === 0
                            ? { bps: Core.risorse.rx_bps, color: Core.c.accent, key: "ui.sugg_rete_in" }
                            : { bps: Core.risorse.tx_bps, color: Core.c.critical, key: "ui.sugg_rete_out" }
                        anchors.verticalCenter: parent.verticalCenter
                        width: 5; height: 18
                        Rectangle {
                            anchors.fill: parent
                            color: Core.alfa(colonnaRete.modelData.color, 0.18)
                        }
                        Rectangle {
                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                            height: Math.max(colonnaRete.modelData.bps > 0 ? 2 : 0, parent.height * rete.livello(colonnaRete.modelData.bps))
                            color: colonnaRete.modelData.color
                            // niente animazione: con i valori che cambiano ogni 2 s
                            // la barra si ridisegnava a ogni refresh per 400 ms
                        }
                        // area del suggerimento un po' più larga della barra
                        Item {
                            anchors { fill: parent; leftMargin: -2; rightMargin: -2; topMargin: -4; bottomMargin: -4 }
                            HoverHandler {
                                onHoveredChanged: hovered
                                    ? barra.suggerisci(colonnaRete, Core.tr(colonnaRete.modelData.key, barra.velocita(colonnaRete.modelData.bps)))
                                    : barra.nascondi(colonnaRete)
                            }
                        }
                    }
                }
            }
            // registrazione in corso (o in partenza, o la GIF in conversione):
            // clic la ferma (o annulla il conto alla rovescia)
            Text {
                id: rec
                visible: Core.registrazione.active || Core.regConto > 0 || Core.regConversione
                anchors.verticalCenter: parent.verticalCenter
                readonly property int secondi: Core.registrazione.active ? Math.max(0, Math.round((orologioRec.adesso - new Date(Core.registrazione.start)) / 1000)) : 0
                text: Core.regConversione ? "● GIF…"
                    : Core.regConto > 0 ? "● REC " + Core.regConto + "…"
                    : "● REC " + Math.floor(secondi / 60) + ":" + String(secondi % 60).padStart(2, "0") + (Core.registrazione.audio ? " ♪" : "")
                color: Core.c.critical
                font.family: Core.car(13, "bar", "text"); font.pixelSize: Core.px(13, "bar", "text"); font.hintingPreference: Core.nitido(13, "bar", "text"); font.letterSpacing: Core.passo(13, "bar", "text"); font.weight: Font.Bold
                QtObject { id: orologioRec; property date adesso: new Date() }
                // solo durante la registrazione: un ridisegno al secondo
                Timer { interval: 1000; running: Core.registrazione.active; repeat: true; triggeredOnStart: true; onTriggered: orologioRec.adesso = new Date() }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    hoverEnabled: true
                    onClicked: Core.fermaRegistrazione()
                    onContainsMouseChanged: containsMouse ? barra.suggerisci(rec, Core.tr(Core.regConto > 0 ? "ui.registrazione_annulla" : "ui.registrazione_ferma")) : barra.nascondi(rec)
                }
            }
            // tunnel SSH aperti: quanti; clic: la linguetta Host
            Text {
                id: tunnelAttivi
                readonly property var attivi: Core.tunnel.filter(t => t.active)
                visible: attivi.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: "⇄ " + attivi.length
                color: Core.c.accent
                font.family: Core.car(13, "bar", "text"); font.pixelSize: Core.px(13, "bar", "text"); font.hintingPreference: Core.nitido(13, "bar", "text"); font.letterSpacing: Core.passo(13, "bar", "text"); font.weight: Font.Bold
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    hoverEnabled: true
                    onClicked: Core.alternaLinguetta("host")
                    onContainsMouseChanged: containsMouse
                        ? barra.suggerisci(tunnelAttivi, Core.tr("ui.sugg_tunnel", tunnelAttivi.attivi.map(t => t.name + " (" + t.type + " " + t.spec + ")").join(", ")))
                        : barra.nascondi(tunnelAttivi)
                }
            }
        }
    }

    // volumi: quanti rimovibili e di rete sono montati; clic: l'elenco
    Component {
        id: cVolumi
        Item {
            id: vol
            readonly property var fuori: Core.volumi.filter(v => v.kind !== "disk" && v.mounted)
            readonly property bool male: Core.volumi.some(v => v.stuck || v.failed)
            implicitWidth: rigaVol.implicitWidth; implicitHeight: 24
            Component.onCompleted: Core.usaVolumi++
            Component.onDestruction: Core.usaVolumi--
            Row {
                id: rigaVol
                anchors.verticalCenter: parent.verticalCenter
                spacing: 5
                Icona { anchors.verticalCenter: parent.verticalCenter; lato: 16; source: Core.icona("bar-volumes") }
                Text {
                    visible: vol.fuori.length > 0 || vol.male
                    anchors.verticalCenter: parent.verticalCenter
                    text: vol.male ? "!" : vol.fuori.length
                    color: vol.male ? Core.c.maintenance : Core.c.accent
                    font.family: Core.car(12, "bar", "text"); font.pixelSize: Core.px(12, "bar", "text"); font.hintingPreference: Core.nitido(12, "bar", "text"); font.letterSpacing: Core.passo(12, "bar", "text"); font.bold: true
                }
            }
            Volumi { id: elencoVolumi; sopra: vol }
            MouseArea {
                anchors { fill: parent; margins: -4 }
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: { barra.nascondi(vol); elencoVolumi.alterna() }
                onContainsMouseChanged: containsMouse && !elencoVolumi.visible
                    ? barra.suggerisci(vol, vol.fuori.length ? vol.fuori.map(v => "● " + v.name).join("\n") : Core.tr("ui.comp_volumes")) : barra.nascondi(vol)
            }
        }
    }

    Component {
        id: cOra
        Text {
            color: Core.c.accent
            font.family: Core.car(14, "bar", "text")
            font.pixelSize: Core.px(14, "bar", "text")
            font.hintingPreference: Core.nitido(14, "bar", "text")
            font.letterSpacing: Core.passo(14, "bar", "text")
            font.weight: Font.DemiBold
            text: Qt.formatDateTime(orologio.date, "hh:mm")
            HoverHandler {
                onHoveredChanged: hovered
                    ? barra.suggerisci(parent, orologio.date.toLocaleDateString(Qt.locale(Core.lingua), Locale.LongFormat))
                    : barra.nascondi(parent)
            }
            // con Core:Cal: clic = mese e agenda (linguetta Calendario)
            MouseArea {
                anchors { fill: parent; margins: -4 }
                enabled: Core.calendario
                cursorShape: Core.calendario ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: Core.alternaLinguetta("calendar")
            }
        }
    }

    SystemClock { id: orologio; precision: SystemClock.Minutes }
}
