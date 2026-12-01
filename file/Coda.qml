// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La coda delle operazioni: copie, spostamenti, eliminazioni, ricerche, con
// avanzamento, velocità e annullamento. Le ricerche si vedono nel pannello.
import QtQuick

Column {
    id: coda
    readonly property var lavori: Core.lavori.filter(l => l.tipo !== "cerca")
    spacing: 4
    property int quanti: 0
    onLavoriChanged: if (lavori.length !== quanti) { quanti = lavori.length; Core.risincronizza() }
    topPadding: lavori.length ? 4 : 0
    bottomPadding: lavori.length ? 4 : 0
    // velocità: byte fatti nell'ultimo intervallo, per lavoro
    property var prima: ({})
    property var velocita: ({})
    Timer {
        interval: 1000; repeat: true; running: coda.lavori.length > 0
        onTriggered: {
            const v = {}, p = {}
            for (const l of coda.lavori) {
                const b = l.avanzamento.byte_fatti
                if (coda.prima[l.id] !== undefined) v[l.id] = Math.max(0, b - coda.prima[l.id])
                p[l.id] = b
            }
            coda.prima = p
            coda.velocita = v
        }
    }
    Repeater {
        model: coda.lavori
        Smussato {
            id: riga
            required property var modelData
            width: coda.width
            height: 44
            smusso: 6
            readonly property var a: modelData.avanzamento
            readonly property real frazione: a.byte_totali > 0 ? a.byte_fatti / a.byte_totali : (a.totale > 0 ? a.fatti / a.totale : 0)
            readonly property bool errore: modelData.stato === "errore"
            readonly property bool corre: modelData.stato === "corso"
            riempimento: Core.c.superficie
            linea: errore ? Core.c.critico : Core.alfa(Core.c.accento, 0.5)
            // barra
            Rectangle {
                x: 1; y: parent.height - 4
                width: (parent.width - 2) * (riga.corre ? riga.frazione : 1)
                height: 3
                color: riga.errore ? Core.c.critico : (riga.modelData.stato === "annullato" ? Core.c.testoTenue : Core.c.accento)
                Behavior on width { NumberAnimation { duration: 300 } }
            }
            Text {
                x: 12; y: 6
                width: parent.width - 130
                elide: Text.ElideMiddle
                text: riga.modelData.descrizione
                color: Core.c.testo
                font.family: Core.fontMono; font.pixelSize: 12
            }
            Text {
                x: 12; y: 22
                width: parent.width - 130
                elide: Text.ElideMiddle
                text: {
                    const l = riga.modelData, a = riga.a
                    if (riga.errore) return l.errore
                    if (l.stato === "fatto") return Core.tr("ui.fm_lavoro_fatto")
                    if (l.stato === "annullato") return Core.tr("ui.fm_lavoro_annullato")
                    let t = a.totale ? a.fatti + "/" + a.totale : ""
                    if (a.byte_totali) t += "  " + Core.misura(a.byte_fatti) + " / " + Core.misura(a.byte_totali)
                    const v = coda.velocita[l.id]
                    if (v) {
                        t += "  " + Core.misura(v) + "/s"
                        if (a.byte_totali > a.byte_fatti) {
                            const s = Math.round((a.byte_totali - a.byte_fatti) / v)
                            t += "  ~" + (s >= 60 ? Math.floor(s / 60) + "m " : "") + (s % 60) + "s"
                        }
                    }
                    if (a.corrente) t += "  " + a.corrente
                    return t
                }
                color: riga.errore ? Core.c.critico : Core.c.testoTenue
                font.family: Core.fontMono; font.pixelSize: 10
            }
            Pulsante {
                anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                implicitHeight: 26; dimensione: 10
                testo: riga.corre ? Core.tr("ui.annulla") : Core.tr("ui.fm_togli")
                colore: riga.corre ? Core.c.critico : Core.c.accento
                onPremuto: riga.corre ? Core.annullaLavoro(riga.modelData.id) : Core.togliLavoro(riga.modelData.id)
            }
        }
    }
}
