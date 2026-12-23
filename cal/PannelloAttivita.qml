// Core:Cal — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Le attività: aggiunta veloce (Invio), casella per completarle, scadenza
// (in rosso se passata), priorità; un clic sul titolo le apre.
import QtQuick

Item {
    id: p
    required property var finestra
    // calendario per le nuove attività: il primo scrivibile che le accetta
    readonly property var calAttivita: Core.scrivibili.find(c => !c.hidden && (!c.components || c.components.indexOf("VTODO") >= 0)) || null

    Text {
        id: titolo
        x: 14; y: 14
        text: Core.tr("ui.cal_attivita").toUpperCase()
        color: Core.c.accent
        font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles", "", 2); font.weight: Font.Bold
    }
    // chiude il pannello (si riapre dalla linguetta sul bordo o con Ctrl+T)
    Pulsante {
        id: chiudi
        anchors { right: parent.right; rightMargin: 10; verticalCenter: titolo.verticalCenter }
        testo: "»"; dimensione: 13; width: 30; height: Core.alto(24)
        onPremuto: p.finestra.alternaAttivita()
    }
    Interruttore {
        anchors { right: chiudi.left; rightMargin: 10; verticalCenter: titolo.verticalCenter }
        // stretto: solo l'interruttore (il titolo resta leggibile)
        testo: p.width >= 290 ? Core.tr("ui.cal_completate") : ""
        acceso: Core.mostraFatte
        onCambiato: x => Core.mostraFatte = x
    }
    CampoTesto {
        id: veloce
        anchors { left: parent.left; right: parent.right; margins: 12; top: titolo.bottom; topMargin: 12 }
        aiuto: p.calAttivita ? "" : Core.tr("ui.cal_nessun_calendario_attivita")
        onInvio: {
            const t = testo.trim()
            if (!t || !p.calAttivita) return
            Core.salva({ type: "todo", summary: t, calendar: p.calAttivita.id }, "all", "", ok => { if (ok) veloce.testo = "" })
        }
        Keys.onEscapePressed: { testo = ""; p.finestra.forceActiveFocus() }
    }
    Text {
        x: veloce.x + 12; y: veloce.y + 9
        visible: !veloce.testo && !veloce.input.activeFocus
        text: "+ " + Core.tr("ui.cal_nuova_attivita"); color: Core.c.dim_text
        font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
    }
    Text {
        anchors { top: veloce.bottom; topMargin: 30; horizontalCenter: parent.horizontalCenter }
        visible: Core.attivita.length === 0
        text: Core.tr("ui.cal_nessuna_attivita")
        color: Core.c.dim_text
        font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
    }
    ListView {
        BarraScorrimento {}
        id: elenco
        anchors { left: parent.left; right: parent.right; top: veloce.bottom; topMargin: 10; bottom: parent.bottom; bottomMargin: 6 }
        clip: true
        model: Core.attivita
        boundsBehavior: Flickable.StopAtBounds
        reuseItems: true
        delegate: Item {
            id: riga
            required property var modelData
            readonly property var e: modelData
            readonly property bool fatta: Core.fatta(e)
            readonly property date scad: e.due ? new Date(e.due) : new Date(0)
            readonly property bool scaduta: !fatta && !!e.due && (e.due_all_day ? scad < p.finestra.oggi : scad < new Date())
            width: elenco.width; height: Core.alto(44)
            Rectangle {
                anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                color: am.containsMouse ? Core.alfa(Core.c.accent, 0.08) : "transparent"
            }
            Rectangle { x: 8; y: 6; width: 3; height: parent.height - 12; color: Core.coloreDi(riga.e) }
            // casella
            Text {
                id: casella
                x: 18; anchors.verticalCenter: parent.verticalCenter
                text: riga.fatta ? "☑" : "☐"
                color: riga.fatta ? Core.c.dim_text : Core.coloreDi(riga.e)
                font.pixelSize: Core.px(18, "titles")
                MouseArea {
                    anchors { fill: parent; margins: -6 }
                    cursorShape: Qt.PointingHandCursor
                    enabled: !riga.e.read_only
                    onClicked: Core.completa(riga.e, !riga.fatta)
                }
            }
            Column {
                anchors { left: casella.right; leftMargin: 10; right: prio.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                Text {
                    width: parent.width; elide: Text.ElideRight
                    text: riga.e.summary
                    color: riga.fatta ? Core.c.dim_text : Core.c.text
                    font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                    font.strikeout: riga.fatta
                }
                Text {
                    width: parent.width; elide: Text.ElideRight
                    visible: text !== ""
                    text: {
                        const l = []
                        if (riga.e.due) {
                            const d = new Date(riga.e.due)
                            let t = Core.stessoGiorno(d, p.finestra.oggi) ? Core.tr("ui.cal_oggi") :
                                    Core.stessoGiorno(d, Core.piuGiorni(p.finestra.oggi, 1)) ? Core.tr("ui.cal_domani") :
                                    d.getDate() + " " + Core.nomeMese(d.getMonth()).slice(0, 3) + (d.getFullYear() !== p.finestra.oggi.getFullYear() ? " " + d.getFullYear() : "")
                            if (!riga.e.due_all_day) t += " " + Core.oraIso(d)
                            l.push(t)
                        }
                        if (riga.e.categories && riga.e.categories.length) l.push(riga.e.categories.join(", "))
                        return l.join(" · ")
                    }
                    color: riga.scaduta ? Core.c.critical : Core.c.dim_text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
            }
            // priorità: ! alta, · media (le basse non si segnano)
            Text {
                id: prio
                anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                text: riga.e.priority >= 1 && riga.e.priority <= 4 ? "!" : riga.e.priority === 5 ? "·" : ""
                color: riga.e.priority <= 4 ? Core.c.critical : Core.c.maintenance
                font.family: Core.car(16, "text"); font.pixelSize: Core.px(16, "text"); font.hintingPreference: Core.nitido(16, "text"); font.letterSpacing: Core.passo(16, "text"); font.weight: Font.Bold
            }
            MouseArea {
                id: am
                anchors { fill: parent; leftMargin: 44 }
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: p.finestra.apri(riga.e)
            }
        }
    }
}
