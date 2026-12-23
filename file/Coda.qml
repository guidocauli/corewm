// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La coda delle operazioni: copie, spostamenti, eliminazioni, ricerche, con
// avanzamento, velocità e annullamento. Le ricerche si vedono nel pannello.
import QtQuick

Column {
    id: coda
    readonly property var lavori: Core.lavori.filter(l => l.type !== "search")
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
                const b = l.progress.bytes_done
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
            height: Core.alto(44)
            smusso: 6
            readonly property var a: modelData.progress
            readonly property real frazione: a.bytes_total > 0 ? a.bytes_done / a.bytes_total : (a.total > 0 ? a.done / a.total : 0)
            readonly property bool errore: modelData.state === "error"
            readonly property bool corre: modelData.state === "running"
            riempimento: Core.c.surface
            linea: errore ? Core.c.critical : Core.alfa(Core.c.accent, 0.5)
            // barra
            Rectangle {
                x: 1; y: parent.height - 4
                width: (parent.width - 2) * (riga.corre ? riga.frazione : 1)
                height: 3
                color: riga.errore ? Core.c.critical : (riga.modelData.state === "cancelled" ? Core.c.dim_text : Core.c.accent)
                Behavior on width { NumberAnimation { duration: 300 } }
            }
            Text {
                x: 12; y: 6
                width: parent.width - 130
                elide: Text.ElideMiddle
                text: riga.modelData.description
                color: Core.c.text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
            Text {
                x: 12; y: 22
                width: parent.width - 130
                elide: Text.ElideMiddle
                text: {
                    const l = riga.modelData, a = riga.a
                    if (riga.errore) return l.error
                    if (l.state === "done") return l.message || Core.tr("ui.fm_lavoro_fatto")
                    if (l.state === "cancelled") return Core.tr("ui.fm_lavoro_annullato")
                    let t = a.total ? a.done + "/" + a.total : ""
                    if (a.bytes_total) t += "  " + Core.misura(a.bytes_done) + " / " + Core.misura(a.bytes_total)
                    const v = coda.velocita[l.id]
                    if (v) {
                        t += "  " + Core.misura(v) + "/s"
                        if (a.bytes_total > a.bytes_done) {
                            const s = Math.round((a.bytes_total - a.bytes_done) / v)
                            t += "  ~" + (s >= 60 ? Math.floor(s / 60) + "m " : "") + (s % 60) + "s"
                        }
                    }
                    if (a.current) t += "  " + a.current
                    return t
                }
                color: riga.errore ? Core.c.critical : Core.c.dim_text
                font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
            }
            Pulsante {
                anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                implicitHeight: Core.alto(26); dimensione: 10
                testo: riga.corre ? Core.tr("ui.annulla") : Core.tr("ui.fm_togli")
                colore: riga.corre ? Core.c.critical : Core.c.accent
                onPremuto: riga.corre ? Core.annullaLavoro(riga.modelData.id) : Core.togliLavoro(riga.modelData.id)
            }
        }
    }
}
