// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Percorso a briciole, comune alle app di Core:WM: «‹ › Gruppo › Vista ›
// Dettaglio», ogni pezzo cliccabile tranne l'ultimo (il luogo attuale).
//   voci:      i testi dei pezzi, dal più generale
//   cronologia: facoltativa (Cronologia.qml): mostra indietro e avanti
//   scelto(i): il pezzo cliccato
// Pezzi lunghi accorciati; con poco spazio restano visibili gli ultimi.
import QtQuick

Item {
    id: br
    property var voci: []
    property var cronologia: null
    property int dimensione: 12
    property int massimo: 40           // caratteri di un pezzo
    signal scelto(int indice)
    implicitHeight: Core.alto(30)
    implicitWidth: riga.implicitWidth

    function accorcia(t) {
        t = String(t || "")
        return t.length > massimo ? t.slice(0, massimo - 1) + "…" : t
    }

    Row {
        id: frecce
        visible: br.cronologia !== null
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2
        Repeater {
            model: [{ t: "‹", avanti: false }, { t: "›", avanti: true }]
            delegate: Text {
                required property var modelData
                readonly property bool attivo: br.cronologia && (modelData.avanti ? br.cronologia.puoAvanti : br.cronologia.puoIndietro)
                width: 22; height: br.height
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                text: modelData.t
                font.family: Core.car(br.dimensione + 4, "text"); font.pixelSize: Core.px(br.dimensione + 4, "text"); font.hintingPreference: Core.nitido(br.dimensione + 4, "text"); font.letterSpacing: Core.passo(br.dimensione + 4, "text")
                color: !attivo ? Core.alfa(Core.c.dim_text, 0.4) : (ma.containsMouse ? Core.c.accent : Core.c.text)
                MouseArea {
                    id: ma
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: parent.attivo
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: parent.modelData.avanti ? br.cronologia.avanti() : br.cronologia.indietro()
                }
            }
        }
    }

    Flickable {
        id: scorri
        anchors { left: frecce.visible ? frecce.right : parent.left; leftMargin: frecce.visible ? 8 : 0; right: parent.right; top: parent.top; bottom: parent.bottom }
        contentWidth: riga.implicitWidth
        clip: true
        interactive: contentWidth > width
        boundsBehavior: Flickable.StopAtBounds
        // gli ultimi pezzi sempre visibili
        onContentWidthChanged: contentX = Math.max(0, contentWidth - width)
        onWidthChanged: contentX = Math.max(0, contentWidth - width)
        Row {
            id: riga
            height: scorri.height
            spacing: 6
            Repeater {
                model: br.voci
                delegate: Row {
                    id: pezzo
                    required property var modelData
                    required property int index
                    readonly property bool ultimo: index === br.voci.length - 1
                    height: riga.height
                    spacing: 6
                    Text {
                        visible: pezzo.index > 0
                        anchors.verticalCenter: parent.verticalCenter
                        text: "›"
                        color: Core.c.dim_text
                        font.family: Core.car(br.dimensione, "text"); font.pixelSize: Core.px(br.dimensione, "text"); font.hintingPreference: Core.nitido(br.dimensione, "text"); font.letterSpacing: Core.passo(br.dimensione, "text")
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: br.accorcia(pezzo.modelData)
                        color: pezzo.ultimo ? Core.c.accent : (area.containsMouse ? Core.c.accent : Core.c.text)
                        font.family: Core.car(br.dimensione, "text"); font.pixelSize: Core.px(br.dimensione, "text"); font.hintingPreference: Core.nitido(br.dimensione, "text"); font.letterSpacing: Core.passo(br.dimensione, "text")
                        font.bold: pezzo.ultimo
                        font.underline: !pezzo.ultimo && area.containsMouse
                        MouseArea {
                            id: area
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: !pezzo.ultimo
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: br.scelto(pezzo.index)
                        }
                    }
                }
            }
        }
    }
}
