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

    Row {
        id: testa
        anchors { right: parent.right }
        spacing: 6
        visible: pannello.voci.length > 0
        Pulsante {
            implicitHeight: 24; dimensione: 11
            testo: Core.tr("ui.notifiche_fonti")
            onPremuto: Core.apriImpostazioni("notifiche")
        }
        Pulsante {
            implicitHeight: 24; dimensione: 11
            testo: Core.tr("ui.notifiche_svuota")
            onPremuto: Core.svuotaNotifiche()
        }
    }

    ListView {
        id: elenco
        anchors { top: testa.visible ? testa.bottom : parent.top; topMargin: testa.visible ? 8 : 0; bottom: parent.bottom; left: parent.left; right: parent.right }
        spacing: 8
        clip: true
        model: pannello.voci
        delegate: Smussato {
            id: voce
            required property var modelData
            width: elenco.width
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
                onPremuto: voce.modelData.tipo === "dbus" ? voce.modelData.rif.dismiss() : Core.togliEsterna(voce.modelData.rif.id)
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
