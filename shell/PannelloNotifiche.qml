// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Notifiche: quelle del servizio freedesktop (D-Bus) e quelle delle altre
// fonti di [notifiche] (journal, comandi, file di log, ntfy), dalla più nuova.
import QtQuick
import Quickshell.Services.Notifications

Item {
    id: pannello
    // un elenco solo: { tipo: "dbus"|"fonte", rif, app, titolo, testo, critica, livello, ora, id }
    // (livello come syslog: il titolo prende il suo colore, [notification_colors])
    readonly property var voci: {
        const l = []
        const v = Core.notifiche.values
        for (let i = 0; i < v.length; i++)
            l.push({ type: "dbus", rif: v[i], app: v[i].appName || "", title: v[i].summary || "", text: v[i].body || "",
                     critica: v[i].urgency === NotificationUrgency.Critical,
                     level: v[i].urgency === NotificationUrgency.Critical ? "crit" : "", time: "", order: i })
        const e = Core.esterne
        for (let i = 0; i < e.length; i++)
            l.push({ type: "source", rif: e[i], app: e[i].source + " · " + e[i].type, title: e[i].title || e[i].source,
                     text: e[i].text || "", critica: e[i].urgency === "critical", level: e[i].level || "",
                     time: e[i].time, order: 100000 + e[i].id })
        return l.reverse()
    }
    // gruppi per app o fonte, dal più recente; con più di 2 voci si chiudono
    // (si apre con un clic sull'intestazione)
    property var aperti: ({})
    readonly property var gruppi: {
        const g = [], idx = {}
        for (const v of voci) {
            const k = v.type === "dbus" ? "dbus:" + v.app : "fonte:" + v.app
            if (idx[k] === undefined) { idx[k] = g.length; g.push({ key: k, app: v.app, entries: [] }) }
            g[idx[k]].entries.push(v)
        }
        return g
    }
    function alterna(k) { const a = Object.assign({}, aperti); a[k] = !a[k]; aperti = a }
    function togli(v) { v.type === "dbus" ? v.rif.dismiss() : Core.togliEsterna(v.rif.id) }

    // i tre pulsanti si dividono la larghezza: mai fuori dal pannello
    Row {
        id: testa
        anchors { left: parent.left; right: parent.right }
        spacing: 6
        readonly property real terzo: (width - 2 * spacing) / 3
        Pulsante {
            width: testa.terzo
            implicitHeight: 24; dimensione: 11
            accento: Core.nonDisturbare
            colore: Core.c.maintenance
            testo: Core.tr("ui.non_disturbare")
            onPremuto: Core.alternaNonDisturbare()
        }
        Pulsante {
            width: testa.terzo
            implicitHeight: 24; dimensione: 11
            testo: Core.tr("ui.notifiche_fonti")
            onPremuto: Core.apriImpostazioni("notifications")
        }
        Pulsante {
            width: testa.terzo
            implicitHeight: 24; dimensione: 11
            testo: Core.tr("ui.notifiche_svuota")
            onPremuto: Core.svuotaNotifiche()
        }
    }

    Text {
        id: avvisoDnd
        visible: Core.nonDisturbare
        anchors { top: testa.bottom; topMargin: 6; left: parent.left; right: parent.right }
        wrapMode: Text.Wrap
        text: Core.tr("ui.non_disturbare_attivo")
        color: Core.c.maintenance
        font.family: Core.fontMono; font.pixelSize: 11
    }

    ListView {
        id: elenco
        anchors { top: avvisoDnd.visible ? avvisoDnd.bottom : testa.bottom; topMargin: 8; bottom: parent.bottom; left: parent.left; right: parent.right }
        spacing: 10
        clip: true
        model: pannello.gruppi
        delegate: Column {
            id: gruppo
            required property var modelData
            readonly property bool chiuso: modelData.entries.length > 2 && !pannello.aperti[modelData.key]
            width: elenco.width
            spacing: 6
            // intestazione del gruppo (con più voci): quante, apri/chiudi, togli tutte
            Item {
                visible: gruppo.modelData.entries.length > 1
                width: parent.width; height: 22
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: (gruppo.chiuso ? "▸ " : "▾ ") + (gruppo.modelData.app || "").toUpperCase() + "  ·  " + gruppo.modelData.entries.length
                    color: gruppo.modelData.entries.some(v => v.critica) ? Core.c.critical : Core.c.accent
                    font.family: Core.fontTitoli; font.pixelSize: 12; font.weight: Font.Bold; font.letterSpacing: 2
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: pannello.alterna(gruppo.modelData.key) }
                }
                Pulsante {
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    implicitHeight: 18; dimensione: 10
                    testo: Core.tr("ui.notifiche_togli_gruppo")
                    onPremuto: { for (const v of gruppo.modelData.entries.slice()) pannello.togli(v) }
                }
            }
            Repeater {
                model: gruppo.chiuso ? gruppo.modelData.entries.slice(0, 1) : gruppo.modelData.entries
                delegate: Smussato {
                    id: voce
                    required property var modelData
                    width: gruppo.width
                    height: corpo.implicitHeight + 20
                    smusso: 7
                    riempimento: Core.c.surface
                    linea: modelData.critica ? Core.c.critical : Core.c.inactive_line

                    Column {
                        id: corpo
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10; rightMargin: 44 }
                        spacing: 4
                        Row {
                            width: parent.width
                            Text {
                                width: parent.width - quando.width
                                elide: Text.ElideRight
                                text: (voce.modelData.app || "").toUpperCase()
                                color: voce.modelData.critica ? Core.c.critical : Core.c.accent
                                font.family: Core.fontTitoli; font.pixelSize: 12; font.weight: Font.Bold; font.letterSpacing: 2
                            }
                            Text {
                                id: quando
                                text: voce.modelData.time ? Qt.formatTime(new Date(voce.modelData.time), "hh:mm") : ""
                                color: Core.c.dim_text
                                font.family: Core.fontMono; font.pixelSize: 11
                            }
                        }
                        Text {
                            width: parent.width; wrapMode: Text.WordWrap
                            text: voce.modelData.title
                            color: Core.coloreLivello(voce.modelData.level) || Core.c.text
                            font.family: Core.fontTitoli; font.pixelSize: 16; font.weight: Font.Bold
                        }
                        Text {
                            width: parent.width; wrapMode: Text.WrapAnywhere
                            visible: text !== ""
                            text: voce.modelData.text
                            textFormat: Text.PlainText
                            maximumLineCount: 8
                            elide: Text.ElideRight
                            color: Core.c.dim_text
                            font.family: Core.fontMono; font.pixelSize: 12
                        }
                    }
                    Pulsante {
                        anchors { right: parent.right; top: parent.top; margins: 8 }
                        implicitWidth: 28; implicitHeight: 18
                        testo: "×"
                        onPremuto: pannello.togli(voce.modelData)
                    }
                }
            }
            Text {
                visible: gruppo.chiuso
                text: Core.tr("ui.notifiche_altre", gruppo.modelData.entries.length - 1)
                color: Core.c.dim_text
                font.family: Core.fontMono; font.pixelSize: 11
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: pannello.alterna(gruppo.modelData.key) }
            }
        }
    }
    Text {
        visible: elenco.count === 0
        anchors.centerIn: parent
        width: parent.width; wrapMode: Text.Wrap
        horizontalAlignment: Text.AlignHCenter
        text: Core.tr("ui.notifiche_vuoto")
        color: Core.c.dim_text
        font.family: Core.fontMono; font.pixelSize: 12
    }
}
