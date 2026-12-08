// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Task manager per la barra: un tassello smussato per finestra, o per app
// quando le finestre si raggruppano (raggruppa_task: "auto" quando non
// stanno nella barra, "sempre", "mai"). I tasselli si stringono fino alla
// sola icona; se ancora non bastano scorrono con la rotella.
// Clic: se è la finestra attiva la riduce nella barra, se è ridotta la
// ripristina com'era, altrimenti la porta in primo piano; su un gruppo apre
// l'elenco delle sue finestre. Clic centrale: chiude. Clic destro: menu.
// Usa il protocollo wlr-foreign-toplevel-management di ION.
import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets

Item {
    id: attivita
    required property var schermo
    // la barra che mostra i suggerimenti (tooltip)
    property var suggeritore: null
    clip: true

    readonly property int spazio: 6
    readonly property int minimo: 34      // solo icona
    readonly property int massimo: 190

    // solo le finestre di questo schermo (se il compositore lo dice)
    readonly property var finestre: {
        const v = ToplevelManager.toplevels.values
        return v.filter(t => !t.screens || t.screens.length === 0 || t.screens.indexOf(attivita.schermo) >= 0)
    }

    // finestre nuove: si dice a ION dov'è il loro tasto, così compaiono da lì
    // (anche alla riduzione nella barra e al ripristino, più sotto)
    property var viste: []
    property var daSegnalare: []
    Component.onCompleted: viste = finestre.slice()
    onFinestreChanged: {
        const nuove = finestre.filter(t => viste.indexOf(t) < 0)
        viste = finestre.slice()
        if (nuove.length === 0) return
        daSegnalare = daSegnalare.concat(nuove)
        segnala.restart()
    }
    // riduzione e ripristino: ION anima la finestra verso il suo tasto (o da
    // lì), quindi anche allora gli si dice dove sta
    Repeater {
        model: attivita.finestre
        delegate: Item {
            required property var modelData
            Connections {
                target: modelData
                function onMinimizedChanged() {
                    attivita.daSegnalare = attivita.daSegnalare.concat([modelData])
                    segnala.restart()
                }
            }
        }
    }
    Timer {
        id: segnala
        interval: 15   // dopo la disposizione dei tasselli
        onTriggered: {
            for (const t of attivita.daSegnalare) {
                for (let k = 0; k < riga.children.length; k++) {
                    const c = riga.children[k]
                    if (!c.gruppo || c.gruppo.indexOf(t) < 0) continue
                    const p = c.mapToItem(null, 0, 0)
                    Core.esegui(["task-rect", t.appId || "", attivita.schermo ? attivita.schermo.name : "",
                                 String(Math.round(p.x)), String(Math.round(p.y)),
                                 String(Math.round(c.width)), String(Math.round(c.height))])
                    break
                }
            }
            attivita.daSegnalare = []
        }
    }

    readonly property string modo: {
        const m = Core.config.group_tasks
        return m === "always" || m === "never" ? m : "auto"
    }
    // in "auto" si raggruppa quando i tasselli non starebbero nemmeno come icone
    readonly property bool raggruppa: modo === "always"
        || (modo === "auto" && finestre.length * (minimo + spazio) - spazio > width)

    // le voci della barra: una per finestra o una per app (nell'ordine di apertura)
    readonly property var voci: {
        if (!raggruppa)
            return finestre.map(t => ({ key: "f", windows: [t] }))
        const gruppi = []
        const indice = {}
        for (const t of finestre) {
            const k = (t.appId || t.title || "?").toLowerCase()
            if (indice[k] === undefined) { indice[k] = gruppi.length; gruppi.push({ key: k, windows: [] }) }
            gruppi[indice[k]].windows.push(t)
        }
        return gruppi
    }
    readonly property int n: voci.length
    // larghezza dei tasselli: si stringono fino a mostrare solo l'icona
    readonly property real larghezza: n === 0 ? 0
        : Math.max(minimo, Math.min(massimo, Math.floor((width - (n - 1) * spazio) / n)))

    // clic sul tassello: attiva -> ridotta, ridotta -> ripristinata, altrimenti in primo piano
    function alterna(t) {
        if (t.minimized) t.activate()
        else if (t.activated) t.minimized = true
        else t.activate()
    }

    function host(t) {
        const m = (t.title || "").match(/(?:^|\s)[\w.-]+@([\w.-]+)/)
        if (!m) return null
        const nome = m[1]
        const h = Core.hosts.find(x => x.name === nome || x.name.split(".")[0] === nome)
        return h || { name: nome }
    }

    function etichetta(t, h) {
        if (h) return h.name.split(".")[0]
        const a = Core.app(t.appId)
        if (t.title && t.title.length <= 24) return t.title
        return a && a.name ? a.name : (t.appId || t.title || "?")
    }

    function nomeApp(t) {
        const a = Core.app(t.appId)
        return a && a.name ? a.name : (t.appId || t.title || "?")
    }

    // voci del menu di una finestra
    // sposta: le voci "nello spazio N" sono aperte; rifai(aperto) ridisegna il menu
    function vociFinestra(t, h, sposta, rifai) {
        const spazi = []
        if (sposta) {
            for (let k = 1; k <= 7; k++) {
                const nome = Core.config.workspaces ? Core.config.workspaces[k + ".name"] : ""
                spazi.push({ text: "   " + Core.tr("ui.spazio", k) + (nome ? " · " + nome : ""),
                             azione: () => Core.esegui(["move", String(k), "--stay", "--app", t.appId || "", "--title", t.title || ""]) })
            }
        }
        return [
            { text: t.minimized ? Core.tr("ui.task_ripristina") : Core.tr("ui.task_riduci"), azione: () => { t.minimized = !t.minimized } },
            { text: t.maximized ? Core.tr("ui.task_demassimizza") : Core.tr("ui.task_massimizza"), azione: () => { t.maximized = !t.maximized } },
            { text: Core.tr("ui.task_sposta") + (sposta ? " ▾" : " ▸"), resta: true, azione: () => { if (rifai) rifai(!sposta) } },
            ...spazi,
            ...(h ? [{ text: Core.tr("ui.task_host"), azione: () => Core.apriOpzioniHost(h.name) }] : []),
            ...vociLanciatore(t),
            { text: Core.tr("ui.task_chiudi"), pericolo: true, azione: () => t.close() }
        ]
    }

    // l'app della finestra tra i lanciatori della barra: aggiungi o togli
    function idApp(t) { const a = Core.app(t.appId); return a && a.id ? a.id : (t.appId || "") }
    function lanciatori() { const b = Core.config.bar || {}; return (b.launchers || []).slice() }
    function vociLanciatore(t) {
        const id = idApp(t)
        if (!id) return []
        const l = lanciatori()
        const c = l.indexOf(id) >= 0 || l.indexOf(id.replace(/\.desktop$/, "")) >= 0
        return [{ separatore: true }, c
            ? { text: Core.tr("ui.task_togli_lanciatore"), azione: () => Core.salvaConfig("bar.launchers", l.filter(x => x !== id && x !== id.replace(/\.desktop$/, "")).join(",")) }
            : { text: Core.tr("ui.task_aggiungi_lanciatore"), azione: () => Core.salvaConfig("bar.launchers", l.concat([id]).join(",")) },
            { separatore: true }]
    }

    // elenco delle finestre di un gruppo, con "chiudi tutte"
    function vociGruppo(g) {
        const v = g.windows.map(t => ({
            text: (t.activated ? "▸ " : "") + (t.title || nomeApp(t)) + (t.minimized ? " ·" : ""),
            azione: () => attivita.alterna(t)
        }))
        v.push(...vociLanciatore(g.windows[0]))
        if (v[v.length - 1].separatore !== true) v.push({ separatore: true })
        v.push({ text: Core.tr("ui.task_chiudi_tutte"), pericolo: true, azione: () => g.windows.forEach(t => t.close()) })
        return v
    }

    Flickable {
        id: scorrimento
        anchors.fill: parent
        contentWidth: riga.width
        contentHeight: height
        interactive: false
        // con troppi gruppi la riga scorre con la rotella
        WheelHandler {
            onWheel: ev => {
                const max = Math.max(0, scorrimento.contentWidth - scorrimento.width)
                scorrimento.contentX = Math.max(0, Math.min(max, scorrimento.contentX - ev.angleDelta.y / 2))
            }
        }

        Row {
            id: riga
            anchors.verticalCenter: parent.verticalCenter
            spacing: attivita.spazio
            Repeater {
                model: attivita.voci
                Item {
                    id: tassello
                    required property var modelData
                    readonly property var gruppo: modelData.windows
                    readonly property bool multiplo: gruppo.length > 1
                    readonly property var primo: gruppo[0]
                    readonly property var h: multiplo ? null : attivita.host(primo)
                    readonly property bool attiva: gruppo.some(t => t.activated)
                    readonly property bool tutteRidotte: gruppo.every(t => t.minimized)
                    readonly property var app: Core.app(primo.appId)
                    readonly property bool sopra: area.containsMouse
                    // colore del bordo: host (ambiente), attiva, sotto il mouse, normale
                    readonly property color tinta: h && h.state ? Core.coloreHost(h)
                        : attiva ? Core.c.accent : sopra ? Core.alfa(Core.c.accent, 0.7) : Core.c.inactive_line
                    width: attivita.larghezza
                    height: 30
                    readonly property real taglio: 7

                    // tassello in stile Next: angoli tagliati in alto a sinistra e in
                    // basso a destra, come le finestre; a sinistra la cella dell'icona
                    Shape {
                        anchors.fill: parent
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            fillColor: tassello.attiva ? Core.alfa(Core.c.accent, 0.16)
                                     : tassello.sopra ? Core.alfa(Core.c.panel, 0.95)
                                     : tassello.tutteRidotte ? "transparent" : Core.alfa(Core.c.panel, 0.45)
                            strokeColor: tassello.tutteRidotte && !tassello.sopra ? Core.alfa(tassello.tinta, 0.55) : tassello.tinta
                            strokeWidth: 1
                            strokeStyle: tassello.tutteRidotte ? ShapePath.DashLine : ShapePath.SolidLine
                            dashPattern: [3, 3]
                            PathPolyline {
                                path: [Qt.point(tassello.taglio + 0.5, 0.5), Qt.point(tassello.width - 0.5, 0.5),
                                       Qt.point(tassello.width - 0.5, tassello.height - tassello.taglio - 0.5),
                                       Qt.point(tassello.width - tassello.taglio - 0.5, tassello.height - 0.5),
                                       Qt.point(0.5, tassello.height - 0.5), Qt.point(0.5, tassello.taglio + 0.5),
                                       Qt.point(tassello.taglio + 0.5, 0.5)]
                            }
                        }
                        // cella dell'icona, più scura, con il lato destro inclinato
                        ShapePath {
                            fillColor: tassello.attiva ? Core.alfa(Core.c.accent, 0.28) : Core.alfa(Core.c.background, 0.55)
                            strokeColor: "transparent"
                            PathPolyline {
                                path: [Qt.point(tassello.taglio + 1, 1), Qt.point(31, 1), Qt.point(26, tassello.height - 1),
                                       Qt.point(1, tassello.height - 1), Qt.point(1, tassello.taglio + 1), Qt.point(tassello.taglio + 1, 1)]
                            }
                        }
                    }

                    Icona {
                        id: icona
                        x: 7; anchors.verticalCenter: parent.verticalCenter
                        lato: 16
                        source: Core.iconaPerId(tassello.primo.appId)
                        visible: source != ""
                        opacity: tassello.tutteRidotte ? 0.6 : 1
                    }
                    Text {
                        visible: !icona.visible
                        x: 9; anchors.verticalCenter: parent.verticalCenter
                        text: String(tassello.primo.appId || tassello.primo.title || "?").charAt(0).toUpperCase()
                        color: tassello.attiva ? Core.c.accent : Core.c.dim_text
                        font.family: Core.fontTitoli; font.pixelSize: 13; font.bold: true
                    }
                    Row {
                        anchors { left: parent.left; leftMargin: 36; right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        spacing: 7
                        Hex {
                            visible: tassello.h !== null && !!tassello.h.state && tassello.width > 60
                            width: 11; height: 10
                            anchors.verticalCenter: parent.verticalCenter
                            riempimento: Core.coloreHost(tassello.h)
                        }
                        Text {
                            visible: tassello.width > 70
                            width: tassello.width - 46 - (tassello.h && tassello.h.state ? 18 : 0) - (tassello.multiplo ? 22 : 0)
                            anchors.verticalCenter: parent.verticalCenter
                            text: tassello.multiplo ? attivita.nomeApp(tassello.primo) : attivita.etichetta(tassello.primo, tassello.h)
                            elide: Text.ElideRight
                            color: tassello.attiva ? Core.c.text : tassello.tutteRidotte ? Core.alfa(Core.c.dim_text, 0.7) : Core.c.dim_text
                            font.family: Core.fontMono
                            font.pixelSize: 12
                            font.italic: tassello.tutteRidotte
                        }
                    }
                    // numero di finestre del gruppo
                    Hex {
                        visible: tassello.multiplo
                        anchors { right: parent.right; rightMargin: 9; verticalCenter: parent.verticalCenter }
                        width: Math.max(18, numero.implicitWidth + 8); height: 16
                        riempimento: tassello.attiva ? Core.c.accent : Core.c.inactive_line
                        Text {
                            id: numero
                            anchors.centerIn: parent
                            text: tassello.gruppo.length
                            color: tassello.attiva ? Core.c.background : Core.c.text
                            font.family: Core.fontMono; font.pixelSize: 10; font.bold: true
                        }
                    }
                    // linea inferiore piena sulla finestra attiva, dal taglio in giù
                    Rectangle {
                        visible: tassello.attiva
                        anchors { left: parent.left; bottom: parent.bottom; leftMargin: 1 }
                        width: parent.width - tassello.taglio - 1
                        height: 2
                        color: Core.c.accent
                    }

                    MouseArea {
                        id: area
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onContainsMouseChanged: {
                            if (!attivita.suggeritore) return
                            if (!containsMouse) { attivita.suggeritore.nascondi(tassello); return }
                            const g = tassello.gruppo
                            const t = tassello.multiplo
                                ? attivita.nomeApp(tassello.primo) + " · " + Core.tr("ui.sugg_finestre", g.length)
                                : (g[0].title || attivita.nomeApp(g[0])) + (g[0].minimized ? "\n" + Core.tr("ui.sugg_ridotta") : "")
                            attivita.suggeritore.suggerisci(tassello, t)
                        }
                        onClicked: mouse => {
                            if (attivita.suggeritore) attivita.suggeritore.nascondi(tassello)
                            const g = tassello.gruppo
                            if (mouse.button === Qt.MiddleButton) {
                                if (!tassello.multiplo) g[0].close()
                            } else if (mouse.button === Qt.RightButton) {
                                const rifai = aperto => { menu.voci = attivita.vociFinestra(g[0], tassello.h, aperto, rifai) }
                                menu.voci = tassello.multiplo ? attivita.vociGruppo(tassello.modelData)
                                                              : attivita.vociFinestra(g[0], tassello.h, false, rifai)
                                menu.alterna()
                            } else if (tassello.multiplo) {
                                menu.voci = attivita.vociGruppo(tassello.modelData)
                                menu.alterna()
                            } else {
                                attivita.alterna(g[0])
                            }
                        }
                    }

                    MenuNext {
                        id: menu
                        sopra: tassello
                        titolo: tassello.multiplo ? attivita.nomeApp(tassello.primo).toUpperCase() : ""
                        larghezza: tassello.multiplo ? 300 : 200
                    }
                }
            }
        }
    }
}
