// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Una colonna della vista a colonne: il contenuto di una cartella antenata
// (con evidenziata la voce sul percorso) o della cartella scelta (anteprima
// a destra). Un clic sceglie la voce; la rotella scorre la colonna, quella
// orizzontale (o con Shift) scorre le colonne.
import QtQuick

Item {
    id: col
    property var voci: []
    property string evidenziato: ""
    property bool caricamento: false
    property string errore: ""
    property int lato: 16
    property bool attiva: false
    // il pannello: rilascio dei file sulle cartelle
    property var pannello
    signal scelto(var v, int pulsante)
    signal rotella(var w)
    readonly property int altezzaRiga: Math.max(26, lato + 8, Core.corpo + 14)

    function scorri(d) {
        // dalla cima del contenuto (originY), non da 0: vedi Pannello.portaA
        const max = Math.max(0, l.contentHeight - l.height)
        l.contentY = l.originY + Math.max(0, Math.min(max, l.contentY - l.originY - d * 0.6))
    }
    function posiziona() {
        const i = voci.findIndex(v => v.path === evidenziato)
        if (i >= 0) l.positionViewAtIndex(i, ListView.Contain)
    }
    onVociChanged: Qt.callLater(posiziona)
    onEvidenziatoChanged: Qt.callLater(posiziona)

    // separatore a destra
    Rectangle { x: parent.width - 1; width: 1; height: parent.height; color: Core.c.inactive_line }
    // il fondo prende i clic (non arrivano al rettangolo di selezione sotto)
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onWheel: w => col.rotella(w)
    }
    ListView {
        BarraScorrimento {}
        id: l
        anchors { fill: parent; rightMargin: 1 }
        model: col.voci
        clip: true
        interactive: false
        boundsBehavior: Flickable.StopAtBounds
        cacheBuffer: 200
        delegate: Item {
            id: riga
            required property var modelData
            required property int index
            width: l.width
            height: col.altezzaRiga
            readonly property bool qui: modelData.path === col.evidenziato
            Rectangle {
                anchors.fill: parent
                color: riga.qui ? Core.alfa(Core.c.accent, col.attiva ? 0.2 : 0.12)
                     : (zona.containsMouse || caduta.containsDrag ? Core.alfa(Core.c.accent, 0.07) : "transparent")
                Rectangle { visible: riga.qui; width: 2; height: parent.height; color: Core.c.accent }
            }
            Icona {
                id: icona
                x: 8
                anchors.verticalCenter: parent.verticalCenter
                lato: col.lato
                source: Core.iconaDi(riga.modelData, col.lato)
                opacity: riga.modelData.hidden ? 0.55 : 1
            }
            Text {
                anchors { left: icona.right; leftMargin: 8; right: freccia.left; rightMargin: 4; verticalCenter: parent.verticalCenter }
                elide: Text.ElideMiddle
                text: riga.modelData.name
                color: riga.modelData.broken ? Core.c.critical
                     : riga.qui ? Core.c.accent
                     : (riga.modelData.dir ? Core.c.accent : (riga.modelData.hidden ? Core.c.dim_text : Core.c.text))
                font.family: Core.griglia.nome(Core.carattere, Core.corpo); font.pixelSize: Core.corpo; font.hintingPreference: Core.griglia.nitido(Core.carattere, Core.corpo); font.letterSpacing: Core.griglia.passo(Core.carattere, Core.corpo)
            }
            Text {
                id: freccia
                anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                text: riga.modelData.dir ? "›" : ""
                color: riga.qui ? Core.c.accent : Core.c.dim_text
                font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
            }
            MouseArea {
                id: zona
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: m => col.scelto(riga.modelData, m.button)
                onWheel: w => col.rotella(w)
            }
            DropArea {
                id: caduta
                anchors.fill: parent
                enabled: riga.modelData.dir && !!col.pannello
                keys: ["application/x-corewm-file", "text/uri-list"]
                onDropped: d => col.pannello.rilascia(d, riga.modelData.path)
            }
        }
    }
    Text {
        visible: col.voci.length === 0
        anchors.centerIn: parent
        width: parent.width - 20
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        text: col.errore ? col.errore : col.caricamento ? "…" : Core.tr("ui.fm_vuota")
        color: col.errore ? Core.c.critical : Core.c.dim_text
        font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
    }
}
