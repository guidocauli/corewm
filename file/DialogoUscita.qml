// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// L'uscita di un'azione personalizzata mentre il comando lavora (per esempio
// pacman che installa un pacchetto): il testo arriva man mano dal lavoro,
// l'elenco segue la fine finché non lo si scorre a mano. Annulla ferma il
// comando; a lavoro finito, l'esito e Chiudi.
import QtQuick

Item {
    id: d
    property bool aperto: false
    property int lavoro: 0
    property string titolo: ""
    readonly property var stato: Core.lavori.find(l => l.id === lavoro) || null
    readonly property bool inCorso: !!stato && stato.state === "running"
    // il lavoro finito sparisce da Core.lavori dopo un po': si tiene l'ultimo
    property var ultimo: null
    onStatoChanged: if (stato) ultimo = stato
    readonly property var mostrato: stato || ultimo
    signal chiuso()
    visible: aperto
    // la tastiera resta nel dialogo aperto
    Modale { attivo: d.aperto }
    z: 62

    function apri(id, t) {
        lavoro = id; titolo = t; ultimo = null
        aperto = true
        segui = true
        tasti.forceActiveFocus()
        Core.risincronizza()
    }
    function chiudi() { aperto = false; chiuso() }
    property bool segui: true

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.6) }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: w => w.accepted = true }
    Item {
        id: tasti
        Keys.onEscapePressed: if (!d.inCorso) d.chiudi()
        Keys.onReturnPressed: if (!d.inCorso) d.chiudi()
    }
    Smussato {
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 820)
        height: Math.min(parent.height - 40, 560)
        riempimento: Core.c.surface
        linea: !d.mostrato ? Core.c.accent : d.mostrato.state === "error" ? Core.c.critical
               : d.mostrato.state === "done" ? Core.alfa(Core.c.accent, 0.8) : Core.c.accent
        Text {
            id: tt
            x: 18; y: 18
            width: parent.width - 36
            text: d.titolo.toUpperCase()
            elide: Text.ElideRight
            color: Core.c.accent
            font.family: Core.car(14, "titles"); font.pixelSize: Core.px(14, "titles"); font.hintingPreference: Core.nitido(14, "titles"); font.letterSpacing: Core.passo(14, "titles", "", 3); font.bold: true
        }
        Text {
            id: sotto
            anchors { left: tt.left; right: tt.right; top: tt.bottom; topMargin: 6 }
            text: d.mostrato ? d.mostrato.description : ""
            elide: Text.ElideMiddle
            color: Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
        Rectangle {
            anchors { left: parent.left; right: parent.right; top: sotto.bottom; bottom: piede.top; margins: 18; topMargin: 12; bottomMargin: 12 }
            color: Core.c.background
            border.width: 1; border.color: Core.c.inactive_line
            Flickable {
                BarraScorrimento {}
                id: fl
                anchors { fill: parent; margins: 10 }
                contentHeight: testo.contentHeight
                contentWidth: width
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                // scorrendo a mano si smette di seguire la fine; tornati in fondo si riprende
                onMovementEnded: d.segui = contentY >= contentHeight - height - 4
                onContentHeightChanged: if (d.segui) contentY = Math.max(0, contentHeight - height)
                TextEdit {
                    id: testo
                    width: fl.width
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.WrapAnywhere
                    text: d.mostrato ? (d.mostrato.output || "") : ""
                    color: Core.c.text
                    selectionColor: Core.alfa(Core.c.accent, 0.4)
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                    textFormat: TextEdit.PlainText
                }
            }
        }
        Item {
            id: piede
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 18 }
            height: Core.alto(34)
            Text {
                anchors { left: parent.left; right: bottoni.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                elide: Text.ElideRight
                text: !d.mostrato ? "" : d.mostrato.state === "running" ? Core.tr("ui.fm_azione_in_corso")
                      : d.mostrato.state === "done" ? Core.tr("ui.fm_azione_finita")
                      : d.mostrato.state === "cancelled" ? Core.tr("ui.fm_azione_annullata")
                      : (d.mostrato.error || Core.tr("ui.fm_azione_errore"))
                color: d.mostrato && d.mostrato.state === "error" ? Core.c.critical : d.mostrato && d.mostrato.state === "done" ? Core.c.accent : Core.c.dim_text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
            Row {
                id: bottoni
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 8
                Pulsante {
                    visible: d.inCorso
                    testo: Core.tr("ui.annulla"); dimensione: 12; implicitHeight: Core.alto(32)
                    colore: Core.c.critical; contorno: true
                    onPremuto: Core.annullaLavoro(d.lavoro)
                }
                Pulsante {
                    visible: !d.inCorso
                    testo: Core.tr("ui.chiudi"); dimensione: 12; implicitHeight: Core.alto(32); accento: true
                    onPremuto: d.chiudi()
                }
            }
        }
    }
}
