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
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets

Item {
    id: attivita
    required property var schermo
    clip: true

    readonly property int spazio: 6
    readonly property int minimo: 34      // solo icona
    readonly property int massimo: 190

    // solo le finestre di questo schermo (se il compositore lo dice)
    readonly property var finestre: {
        const v = ToplevelManager.toplevels.values
        return v.filter(t => !t.screens || t.screens.length === 0 || t.screens.indexOf(attivita.schermo) >= 0)
    }

    readonly property string modo: {
        const m = Core.config.raggruppa_task
        return m === "sempre" || m === "mai" ? m : "auto"
    }
    // in "auto" si raggruppa quando i tasselli non starebbero nemmeno come icone
    readonly property bool raggruppa: modo === "sempre"
        || (modo === "auto" && finestre.length * (minimo + spazio) - spazio > width)

    // le voci della barra: una per finestra o una per app (nell'ordine di apertura)
    readonly property var voci: {
        if (!raggruppa)
            return finestre.map(t => ({ chiave: "f", finestre: [t] }))
        const gruppi = []
        const indice = {}
        for (const t of finestre) {
            const k = (t.appId || t.title || "?").toLowerCase()
            if (indice[k] === undefined) { indice[k] = gruppi.length; gruppi.push({ chiave: k, finestre: [] }) }
            gruppi[indice[k]].finestre.push(t)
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
        const h = Core.hosts.find(x => x.nome === nome || x.nome.split(".")[0] === nome)
        return h || { nome: nome }
    }

    function etichetta(t, h) {
        if (h) return h.nome.split(".")[0]
        const a = Core.app(t.appId)
        if (t.title && t.title.length <= 24) return t.title
        return a && a.name ? a.name : (t.appId || t.title || "?")
    }

    function nomeApp(t) {
        const a = Core.app(t.appId)
        return a && a.name ? a.name : (t.appId || t.title || "?")
    }

    // voci del menu di una finestra
    function vociFinestra(t, h) {
        return [
            { testo: t.minimized ? Core.tr("ui.task_ripristina") : Core.tr("ui.task_riduci"), azione: () => { t.minimized = !t.minimized } },
            ...(h ? [{ testo: Core.tr("ui.task_host"), azione: () => Core.apriOpzioniHost(h.nome) }] : []),
            { testo: Core.tr("ui.task_chiudi"), pericolo: true, azione: () => t.close() }
        ]
    }

    // elenco delle finestre di un gruppo, con "chiudi tutte"
    function vociGruppo(g) {
        const v = g.finestre.map(t => ({
            testo: (t.activated ? "▸ " : "") + (t.title || nomeApp(t)) + (t.minimized ? " ·" : ""),
            azione: () => attivita.alterna(t)
        }))
        v.push({ separatore: true })
        v.push({ testo: Core.tr("ui.task_chiudi_tutte"), pericolo: true, azione: () => g.finestre.forEach(t => t.close()) })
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
                Smussato {
                    id: tassello
                    required property var modelData
                    readonly property var gruppo: modelData.finestre
                    readonly property bool multiplo: gruppo.length > 1
                    readonly property var primo: gruppo[0]
                    readonly property var h: multiplo ? null : attivita.host(primo)
                    readonly property bool attiva: gruppo.some(t => t.activated)
                    readonly property bool tutteRidotte: gruppo.every(t => t.minimized)
                    readonly property var app: Core.app(primo.appId)
                    width: attivita.larghezza
                    height: 26
                    smusso: 6
                    riempimento: attiva ? Core.alfa(Core.c.accento, 0.12)
                               : area.containsMouse ? Core.alfa(Core.c.pannello, 0.9) : "transparent"
                    linea: attiva ? Core.c.accento : Core.alfa(Core.c.lineaInattiva, area.containsMouse ? 1 : 0.7)
                    opacity: tutteRidotte ? 0.5 : 1

                    Row {
                        anchors { left: parent.left; leftMargin: 9; right: parent.right; rightMargin: 9; verticalCenter: parent.verticalCenter }
                        spacing: 7
                        IconImage {
                            id: icona
                            visible: source !== ""
                            implicitSize: 15
                            anchors.verticalCenter: parent.verticalCenter
                            source: tassello.app && tassello.app.icon ? Quickshell.iconPath(tassello.app.icon, true) : ""
                        }
                        Hex {
                            visible: tassello.h !== null && !!tassello.h.stato && tassello.width > 60
                            width: 11; height: 10
                            anchors.verticalCenter: parent.verticalCenter
                            riempimento: Core.coloreHost(tassello.h)
                        }
                        Text {
                            visible: tassello.width > 70 || !icona.visible
                            width: tassello.width - 18 - (icona.visible ? 22 : 0) - (tassello.h && tassello.h.stato ? 18 : 0) - (tassello.multiplo ? 20 : 0)
                            anchors.verticalCenter: parent.verticalCenter
                            text: tassello.multiplo ? attivita.nomeApp(tassello.primo) : attivita.etichetta(tassello.primo, tassello.h)
                            elide: Text.ElideRight
                            color: tassello.attiva ? Core.c.accento : Core.c.testoTenue
                            font.family: Core.fontMono
                            font.pixelSize: 12
                        }
                    }
                    // numero di finestre del gruppo
                    Rectangle {
                        visible: tassello.multiplo
                        anchors { right: parent.right; rightMargin: 4; top: parent.top; topMargin: 3 }
                        width: Math.max(14, numero.implicitWidth + 6); height: 13
                        radius: 2
                        color: tassello.attiva ? Core.c.accento : Core.c.pannello
                        Text {
                            id: numero
                            anchors.centerIn: parent
                            text: tassello.gruppo.length
                            color: tassello.attiva ? Core.c.fondo : Core.c.testo
                            font.family: Core.fontMono; font.pixelSize: 10; font.bold: true
                        }
                    }
                    // linea inferiore piena sulla finestra attiva, come le etichette di Next
                    Rectangle {
                        visible: tassello.attiva
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 6 }
                        height: 2
                        color: Core.c.accento
                    }

                    MouseArea {
                        id: area
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: mouse => {
                            const g = tassello.gruppo
                            if (mouse.button === Qt.MiddleButton) {
                                if (!tassello.multiplo) g[0].close()
                            } else if (mouse.button === Qt.RightButton) {
                                menu.voci = tassello.multiplo ? attivita.vociGruppo(tassello.modelData)
                                                              : attivita.vociFinestra(g[0], tassello.h)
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
