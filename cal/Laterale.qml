// Core:Cal — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// A sinistra: il mese piccolo (un clic porta al giorno) e i calendari,
// divisi per account: il quadratino colorato li mostra o li nasconde, "⋯"
// cambia nome e colore (o elimina quelli locali). Se il servizio dei
// promemoria non gira, un pulsante lo attiva.
import QtQuick

Item {
    id: l
    required property var finestra
    property date mostrato: new Date(finestra.giorno.getFullYear(), finestra.giorno.getMonth(), 1)
    Connections {
        target: l.finestra
        function onGiornoChanged() { l.mostrato = new Date(l.finestra.giorno.getFullYear(), l.finestra.giorno.getMonth(), 1) }
    }
    function nuovoCalendario() { dCal.apri(null) }

    // --- mese piccolo ------------------------------------------------------------
    Item {
        id: mini
        x: 12; y: 12
        width: l.width - 24; height: 30 + 22 + 6 * 26
        readonly property real cella: width / 7
        readonly property date inizio: Core.inizioSettimana(l.mostrato)
        Text {
            anchors { left: parent.left; leftMargin: 4; verticalCenter: frecce.verticalCenter }
            text: Core.cap(Core.nomeMese(l.mostrato.getMonth())) + " " + l.mostrato.getFullYear()
            color: Core.c.text
            font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles"); font.weight: Font.Bold
        }
        Row {
            id: frecce
            anchors.right: parent.right
            spacing: 4
            Pulsante { testo: "◀"; dimensione: 11; width: 26; height: 24; onPremuto: l.mostrato = new Date(l.mostrato.getFullYear(), l.mostrato.getMonth() - 1, 1) }
            Pulsante { testo: "▶"; dimensione: 11; width: 26; height: 24; onPremuto: l.mostrato = new Date(l.mostrato.getFullYear(), l.mostrato.getMonth() + 1, 1) }
        }
        Repeater {
            model: 7
            Text {
                required property int index
                x: index * mini.cella; y: 30; width: mini.cella; height: 20
                horizontalAlignment: Text.AlignHCenter
                text: Core.giornoBreve((index + Core.primoGiorno) % 7).slice(0, 2)
                color: Core.c.dim_text
                font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
            }
        }
        Repeater {
            model: 42
            Rectangle {
                id: gm
                required property int index
                readonly property date g: Core.piuGiorni(mini.inizio, index)
                readonly property bool oggi: g.getTime() === l.finestra.oggi.getTime()
                readonly property bool scelto: g.getTime() === l.finestra.giorno.getTime()
                // la settimana o il periodo visto
                readonly property bool nelPeriodo: l.finestra.vista !== "month" && g >= l.finestra.inizio && g < Core.piuGiorni(l.finestra.inizio, l.finestra.giorni)
                x: (index % 7) * mini.cella; y: 52 + Math.floor(index / 7) * 26
                width: mini.cella; height: 26
                color: oggi ? Core.c.accent : scelto ? Core.alfa(Core.c.accent, 0.3) : nelPeriodo ? Core.alfa(Core.c.accent, 0.1) : (am.containsMouse ? Core.alfa(Core.c.accent, 0.12) : "transparent")
                Text {
                    anchors.centerIn: parent
                    text: gm.g.getDate()
                    color: gm.oggi ? Core.c.background : gm.g.getMonth() === l.mostrato.getMonth() ? Core.c.text : Core.alfa(Core.c.dim_text, 0.6)
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                }
                MouseArea { id: am; anchors.fill: parent; hoverEnabled: true; onClicked: l.finestra.giorno = gm.g }
            }
        }
    }

    // --- calendari ----------------------------------------------------------------
    readonly property var gruppi: {
        const out = [], per = {}
        for (const c of Core.calendari) {
            const k = c.account || ""
            if (!per[k]) { per[k] = []; out.push(k) }
            per[k].push(c)
        }
        out.sort((a, b) => (a === "" ? -1 : b === "" ? 1 : 0))
        return out.map(k => ({ account: k, calendari: per[k] }))
    }
    Flickable {
        BarraScorrimento {}
        id: scorri
        anchors { left: parent.left; right: parent.right; top: mini.bottom; topMargin: 16; bottom: servizio.top; bottomMargin: 8 }
        contentHeight: colonna.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: colonna
            width: scorri.width
            spacing: 2
            Repeater {
                model: l.gruppi
                Column {
                    id: gruppo
                    required property var modelData
                    readonly property var acc: Core.account.find(a => a.id === modelData.account) || null
                    width: colonna.width
                    spacing: 2
                    Item {
                        width: parent.width; height: 30
                        Text {
                            anchors { left: parent.left; leftMargin: 14; right: parent.right; rightMargin: 14; bottom: parent.bottom; bottomMargin: 6 }
                            elide: Text.ElideRight
                            text: (gruppo.modelData.account ? (gruppo.acc ? gruppo.acc.name : gruppo.modelData.account) : Core.tr("ui.cal_locali")).toUpperCase()
                            color: gruppo.acc && gruppo.acc.error ? Core.c.critical : Core.c.dim_text
                            font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles", "", 2)
                        }
                    }
                    Repeater {
                        model: gruppo.modelData.calendari
                        Item {
                            id: rc
                            required property var modelData
                            width: colonna.width; height: 28
                            Rectangle {
                                anchors { fill: parent; leftMargin: 6; rightMargin: 6 }
                                color: hc.containsMouse ? Core.alfa(Core.c.accent, 0.08) : "transparent"
                            }
                            MouseArea { id: hc; anchors.fill: parent; hoverEnabled: true; onClicked: l.alterna(rc.modelData) }
                            Rectangle {
                                x: 14; anchors.verticalCenter: parent.verticalCenter
                                width: 14; height: 14
                                color: rc.modelData.hidden ? "transparent" : rc.modelData.color
                                border.width: 2; border.color: rc.modelData.color
                            }
                            Text {
                                anchors { left: parent.left; leftMargin: 38; right: tre.left; rightMargin: 4; verticalCenter: parent.verticalCenter }
                                elide: Text.ElideRight
                                text: rc.modelData.name + (rc.modelData.read_only ? "  🔒" : "")
                                color: rc.modelData.hidden ? Core.c.dim_text : Core.c.text
                                font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                            }
                            Text {
                                id: tre
                                anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                                visible: hc.containsMouse || ht.containsMouse
                                text: "⋯"; color: Core.c.dim_text
                                font.pixelSize: Core.px(16, "titles")
                                MouseArea { id: ht; anchors { fill: parent; margins: -6 } hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: dCal.apri(rc.modelData) }
                            }
                        }
                    }
                }
            }
            Item { width: 1; height: 6 }
            Pulsante {
                x: 12
                testo: "+ " + Core.tr("ui.cal_nuovo_calendario"); dimensione: 11; height: 28
                onPremuto: l.nuovoCalendario()
            }
            Pulsante {
                x: 12
                testo: "+ " + Core.tr("ui.cal_aggiungi_account"); dimensione: 11; height: 28
                onPremuto: l.finestra.apriAccount()
            }
        }
    }
    function alterna(c) {
        Core.esegui(["calendar-set", c.id, "--hidden", c.hidden ? "false" : "true"], ok => Core.caricaCalendari())
    }

    // --- servizio dei promemoria ----------------------------------------------------
    Column {
        id: servizio
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 12 }
        spacing: 6
        visible: !Core.servizioAttivo
        height: visible ? implicitHeight : 0
        Text {
            width: parent.width; wrapMode: Text.Wrap
            text: Core.tr("ui.cal_servizio_testo")
            color: Core.c.maintenance
            font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
        }
        Pulsante {
            testo: Core.tr("ui.cal_attiva_servizio"); dimensione: 11; height: 28
            onPremuto: Core.avviaServizio()
        }
    }

    DialogoCalendario { id: dCal; parent: l.finestra; anchors.fill: parent }
}
