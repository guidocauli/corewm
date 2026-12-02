// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Notifiche: quelle del servizio freedesktop (D-Bus) e quelle delle altre
// fonti di [notifiche] (journal, comandi, file di log, ntfy), dalla più nuova.
import QtQuick
import Quickshell.Services.Notifications

Item {
    id: pannello
    // un elenco solo: { tipo: "dbus"|"fonte", rif, app, titolo, testo, critica, livello, ora, id }
    // (livello come syslog: il titolo prende il suo colore, [colori_notifiche])
    readonly property var voci: {
        const l = []
        const v = Core.notifiche.values
        for (let i = 0; i < v.length; i++)
            l.push({ tipo: "dbus", rif: v[i], app: v[i].appName || "", titolo: v[i].summary || "", testo: v[i].body || "",
                     critica: v[i].urgency === NotificationUrgency.Critical,
                     livello: v[i].urgency === NotificationUrgency.Critical ? "crit" : "", ora: "", ordine: i })
        const e = Core.esterne
        for (let i = 0; i < e.length; i++)
            l.push({ tipo: "fonte", rif: e[i], app: e[i].fonte + " · " + e[i].tipo, titolo: e[i].titolo || e[i].fonte,
                     testo: e[i].testo || "", critica: e[i].urgenza === "critica", livello: e[i].livello || "",
                     ora: e[i].ora, ordine: 100000 + e[i].id })
        return l.reverse()
    }
    // gruppi per app o fonte, dal più recente; con più di 2 voci si chiudono
    // (si apre con un clic sull'intestazione)
    property var aperti: ({})
    readonly property var gruppi: {
        const g = [], idx = {}
        for (const v of voci) {
            const k = v.tipo === "dbus" ? "dbus:" + v.app : "fonte:" + v.app
            if (idx[k] === undefined) { idx[k] = g.length; g.push({ chiave: k, app: v.app, voci: [] }) }
            g[idx[k]].voci.push(v)
        }
        return g
    }
    function alterna(k) { const a = Object.assign({}, aperti); a[k] = !a[k]; aperti = a }
    function togli(v) { v.tipo === "dbus" ? v.rif.dismiss() : Core.togliEsterna(v.rif.id) }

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
            colore: Core.c.manutenzione
            testo: Core.tr("ui.non_disturbare")
            onPremuto: Core.alternaNonDisturbare()
        }
        Pulsante {
            width: testa.terzo
            implicitHeight: 24; dimensione: 11
            testo: Core.tr("ui.notifiche_fonti")
            onPremuto: Core.apriImpostazioni("notifiche")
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
        color: Core.c.manutenzione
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
            readonly property bool chiuso: modelData.voci.length > 2 && !pannello.aperti[modelData.chiave]
            width: elenco.width
            spacing: 6
            // intestazione del gruppo (con più voci): quante, apri/chiudi, togli tutte
            Item {
                visible: gruppo.modelData.voci.length > 1
                width: parent.width; height: 22
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: (gruppo.chiuso ? "▸ " : "▾ ") + (gruppo.modelData.app || "").toUpperCase() + "  ·  " + gruppo.modelData.voci.length
                    color: gruppo.modelData.voci.some(v => v.critica) ? Core.c.critico : Core.c.accento
                    font.family: Core.fontTitoli; font.pixelSize: 12; font.weight: Font.Bold; font.letterSpacing: 2
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: pannello.alterna(gruppo.modelData.chiave) }
                }
                Pulsante {
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    implicitHeight: 18; dimensione: 10
                    testo: Core.tr("ui.notifiche_togli_gruppo")
                    onPremuto: { for (const v of gruppo.modelData.voci.slice()) pannello.togli(v) }
                }
            }
            Repeater {
                model: gruppo.chiuso ? gruppo.modelData.voci.slice(0, 1) : gruppo.modelData.voci
                delegate: Smussato {
                    id: voce
                    required property var modelData
                    width: gruppo.width
                    height: corpo.implicitHeight + 20
                    smusso: 7
                    riempimento: Core.c.superficie
                    linea: modelData.critica ? Core.c.critico : Core.c.lineaInattiva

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
                                color: voce.modelData.critica ? Core.c.critico : Core.c.accento
                                font.family: Core.fontTitoli; font.pixelSize: 12; font.weight: Font.Bold; font.letterSpacing: 2
                            }
                            Text {
                                id: quando
                                text: voce.modelData.ora ? Qt.formatTime(new Date(voce.modelData.ora), "hh:mm") : ""
                                color: Core.c.testoTenue
                                font.family: Core.fontMono; font.pixelSize: 11
                            }
                        }
                        Text {
                            width: parent.width; wrapMode: Text.WordWrap
                            text: voce.modelData.titolo
                            color: Core.coloreLivello(voce.modelData.livello) || Core.c.testo
                            font.family: Core.fontTitoli; font.pixelSize: 16; font.weight: Font.Bold
                        }
                        Text {
                            width: parent.width; wrapMode: Text.WrapAnywhere
                            visible: text !== ""
                            text: voce.modelData.testo
                            textFormat: Text.PlainText
                            maximumLineCount: 8
                            elide: Text.ElideRight
                            color: Core.c.testoTenue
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
                text: Core.tr("ui.notifiche_altre", gruppo.modelData.voci.length - 1)
                color: Core.c.testoTenue
                font.family: Core.fontMono; font.pixelSize: 11
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: pannello.alterna(gruppo.modelData.chiave) }
            }
        }
    }
    Text {
        visible: elenco.count === 0
        anchors.centerIn: parent
        width: parent.width; wrapMode: Text.Wrap
        horizontalAlignment: Text.AlignHCenter
        text: Core.tr("ui.notifiche_vuoto")
        color: Core.c.testoTenue
        font.family: Core.fontMono; font.pixelSize: 12
    }
}
