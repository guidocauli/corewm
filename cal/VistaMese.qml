// Core:Cal — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Vista del mese: sei settimane; in ogni giorno gli eventi che ci stanno
// (prima quelli di tutto il giorno, poi per ora) e "+N" per gli altri.
// Clic su un giorno: lo sceglie; doppio clic: nuovo evento; clic su un
// evento: lo apre.
import QtQuick

Item {
    id: v
    required property var finestra
    readonly property real alt: (height - intestazione.height) / 6
    readonly property real larg: width / 7
    // bordi su pixel interi: le linee della griglia restano nette a ogni misura
    function xDi(c) { return Math.round(c * larg) }
    function yDi(r) { return intestazione.height + Math.round(r * alt) }
    // contenuto secondo lo spazio: ora e titolo, solo titolo, solo puntini
    readonly property bool stretti: larg < 112
    readonly property bool minuscoli: larg < 62 || alt < 58
    readonly property int corpo: larg >= 160 && alt >= 120 ? 12 : 11
    // gli elementi per giorno, calcolati una volta per ogni lettura dei dati
    readonly property var perGiorno: {
        if (!visible) return []
        const l = []
        for (let i = 0; i < 42; i++) l.push(Core.ordina(Core.delGiorno(Core.elementi, Core.piuGiorni(finestra.inizio, i))))
        return l
    }

    Row {
        id: intestazione
        height: 30
        Repeater {
            model: 7
            Text {
                required property int index
                width: v.xDi(index + 1) - v.xDi(index); height: 30
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                text: v.larg < 52 ? Core.giornoBreve((index + Core.primoGiorno) % 7).charAt(0).toUpperCase()
                                  : Core.giornoBreve((index + Core.primoGiorno) % 7).toUpperCase()
                color: Core.c.dim_text
                font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
            }
        }
    }
    Repeater {
        model: 42
        Item {
            id: cella
            required property int index
            readonly property date g: Core.piuGiorni(v.finestra.inizio, index)
            readonly property bool fuori: g.getMonth() !== v.finestra.giorno.getMonth()
            readonly property bool oggi: g.getTime() === v.finestra.oggi.getTime()
            readonly property bool scelto: g.getTime() === v.finestra.giorno.getTime()
            readonly property var lista: v.perGiorno[index] || []
            readonly property int posto: Math.max(0, Math.floor((height - 26) / (v.corpo + 8)))
            x: v.xDi(index % 7)
            y: v.yDi(Math.floor(index / 7))
            width: v.xDi(index % 7 + 1) - x
            height: v.yDi(Math.floor(index / 7) + 1) - y
            clip: true
            Rectangle {
                anchors.fill: parent
                color: cella.scelto ? Core.alfa(Core.c.accent, 0.08) : (cella.fuori ? Core.alfa(Core.c.surface, 0.6) : "transparent")
                border.width: 1
                border.color: Core.alfa(Core.c.inactive_line, 0.8)
            }
            MouseArea {
                anchors.fill: parent
                onClicked: v.finestra.giorno = cella.g
                onDoubleClicked: v.finestra.nuovo("event", new Date(cella.g.getFullYear(), cella.g.getMonth(), cella.g.getDate(), 9, 0))
            }
            Rectangle {
                x: 4; y: 4
                width: Math.max(22, num.implicitWidth + 10); height: 18
                color: cella.oggi ? Core.c.accent : "transparent"
                Text {
                    id: num
                    anchors.centerIn: parent
                    text: cella.g.getDate() === 1 && !v.stretti ? cella.g.getDate() + " " + Core.nomeMese(cella.g.getMonth()).slice(0, 3) : cella.g.getDate()
                    color: cella.oggi ? Core.c.background : (cella.fuori ? Core.c.dim_text : Core.c.text)
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text"); font.weight: cella.oggi ? Font.Bold : Font.Normal
                }
            }
            // riquadri minuscoli: un puntino per elemento (fino a 6), clic: il giorno
            Flow {
                visible: v.minuscoli
                x: 5; y: 26
                width: cella.width - 10
                spacing: 3
                Repeater {
                    model: v.minuscoli ? cella.lista.slice(0, 6) : []
                    Rectangle { required property var modelData; width: 6; height: 6; radius: 3; color: Core.coloreDi(modelData) }
                }
            }
            Column {
                visible: !v.minuscoli
                x: 3; y: 24
                width: cella.width - 6
                spacing: 1
                Repeater {
                    model: cella.lista.length > cella.posto ? cella.lista.slice(0, Math.max(0, cella.posto - 1)) : cella.lista
                    Voce { required property var modelData; elemento: modelData; width: parent.width; finestra: v.finestra; mostraOra: !v.stretti; corpo: v.corpo }
                }
                Text {
                    visible: cella.lista.length > cella.posto
                    text: "+" + (cella.lista.length - Math.max(0, cella.posto - 1))
                    color: Core.c.dim_text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                    leftPadding: 4
                    MouseArea { anchors.fill: parent; onClicked: { v.finestra.giorno = cella.g; v.finestra.vista = "day" } }
                }
            }
        }
    }
}
