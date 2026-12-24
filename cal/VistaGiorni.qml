// Core:Cal — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Vista della settimana o del giorno: in alto gli elementi di tutto il
// giorno e le attività, sotto le ore con gli eventi affiancati quando si
// sovrappongono. Un evento si sposta trascinandolo (a passi di 15 minuti, e
// di giorno in giorno nella settimana) e si allunga dal bordo in basso;
// doppio clic su un'ora vuota: nuovo evento.
import QtQuick

Item {
    id: v
    required property var finestra
    readonly property int n: finestra.vista === "day" ? 1 : 7
    readonly property real margine: 58
    readonly property real larg: (width - margine - 8) / n
    readonly property real ora: 46
    property date adesso: new Date()
    Timer { interval: 60000; running: v.visible; repeat: true; onTriggered: v.adesso = new Date() }

    // per ogni giorno: gli interi e gli eventi a orario, già disposti in colonne
    readonly property var dati: {
        if (!visible) return []
        const out = []
        for (let i = 0; i < n; i++) {
            const g = Core.piuGiorni(finestra.inizio, i), fine = Core.piuGiorni(g, 1)
            const l = Core.ordina(Core.delGiorno(Core.elementi, g))
            const interi = l.filter(e => Core.intero(e) || e.type === "todo")
            const ore = l.filter(e => !(Core.intero(e) || e.type === "todo")).map(e => {
                const s = Core.inizioDi(e), f = Core.fineDi(e)
                const ore = d => d <= g ? 0 : d >= fine ? 24 : d.getHours() + d.getMinutes() / 60
                const a = ore(s)
                return { e: e, a: a, b: Math.max(ore(f), Math.min(24, a + 0.5)) }
            })
            // colonne: ogni evento nella prima libera; un gruppo finisce quando
            // il successivo comincia dopo la fine di tutti
            let colonne = [], gruppo = [], fineGruppo = -1
            const chiudi = () => { for (const x of gruppo) x.cols = colonne.length; gruppo = []; colonne = [] }
            for (const x of ore) {
                if (x.a >= fineGruppo) chiudi()
                let c = colonne.findIndex(f => f <= x.a)
                if (c < 0) { c = colonne.length; colonne.push(0) }
                colonne[c] = x.b
                x.col = c
                gruppo.push(x)
                fineGruppo = Math.max(fineGruppo, x.b)
            }
            chiudi()
            out.push({ g: g, interi: interi, ore: ore })
        }
        return out
    }
    readonly property int righeIntere: Math.min(4, dati.reduce((m, d) => Math.max(m, d.interi.length), 0))

    // posizione iniziale: un'ora prima di adesso (o le 7)
    property bool _posizionata: false
    onVisibleChanged: if (visible && !_posizionata) { _posizionata = true; Qt.callLater(() => griglia.contentY = Math.max(0, Math.min(griglia.contentHeight - griglia.height, (Math.max(7, new Date().getHours() - 1)) * v.ora))) }

    // --- intestazione dei giorni ----------------------------------------------------
    Row {
        id: testa
        x: v.margine
        height: 34
        Repeater {
            model: v.n
            Item {
                required property int index
                readonly property date g: Core.piuGiorni(v.finestra.inizio, index)
                readonly property bool oggi: g.getTime() === v.finestra.oggi.getTime()
                width: v.larg; height: 34
                Text {
                    anchors.centerIn: parent
                    width: parent.width - 4
                    horizontalAlignment: Text.AlignHCenter
                    // colonne strette: solo l'iniziale del giorno; strettissime, su due righe
                    readonly property bool dueRighe: v.larg < 45
                    readonly property int mis: dueRighe ? 11 : 13
                    elide: dueRighe ? Text.ElideNone : Text.ElideRight
                    text: (v.larg < 70 ? Core.giornoBreve(parent.g.getDay()).charAt(0) : Core.giornoBreve(parent.g.getDay())).toUpperCase() + (dueRighe ? "\n" : " ") + parent.g.getDate()
                    color: parent.oggi ? Core.c.accent : Core.c.text
                    font.family: Core.car(mis, "titles"); font.pixelSize: Core.px(mis, "titles"); font.hintingPreference: Core.nitido(mis, "titles"); font.letterSpacing: Core.passo(mis, "titles", "", dueRighe ? 0 : 1)
                    font.weight: parent.oggi ? Font.Bold : Font.Normal
                }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { v.finestra.giorno = parent.g; v.finestra.vista = "day" } }
            }
        }
    }
    // --- tutto il giorno -------------------------------------------------------------
    Item {
        id: interi
        anchors { top: testa.bottom; left: parent.left; right: parent.right }
        height: Math.max(24, v.righeIntere * 19 + 6)
        Text {
            width: v.margine - 6; anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignRight
            text: Core.tr("ui.cal_intero_breve"); color: Core.c.dim_text
            font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
        }
        Repeater {
            model: v.dati
            Item {
                id: gi
                required property var modelData
                required property int index
                x: v.margine + index * v.larg; y: 3
                width: v.larg; height: interi.height - 6
                Column {
                    width: parent.width - 4; x: 2
                    spacing: 1
                    Repeater {
                        model: gi.modelData.interi.length > 4 ? gi.modelData.interi.slice(0, 3) : gi.modelData.interi
                        Voce { required property var modelData; elemento: modelData; width: parent.width; finestra: v.finestra }
                    }
                    Text {
                        visible: gi.modelData.interi.length > 4
                        text: "+" + (gi.modelData.interi.length - 3)
                        color: Core.c.dim_text; leftPadding: 4
                        font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                        MouseArea { anchors.fill: parent; onClicked: { v.finestra.giorno = gi.modelData.g; v.finestra.vista = "day" } }
                    }
                }
            }
        }
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Core.c.inactive_line }
    }

    // --- le ore ------------------------------------------------------------------------
    Flickable {
        BarraScorrimento {}
        id: griglia
        anchors { top: interi.bottom; left: parent.left; right: parent.right; bottom: parent.bottom }
        contentHeight: 24 * v.ora + 10
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        // righe delle ore e delle mezz'ore (disegnate una volta)
        Repeater {
            model: 24
            Item {
                required property int index
                y: index * v.ora; width: griglia.width; height: v.ora
                Text {
                    width: v.margine - 8; y: -7
                    horizontalAlignment: Text.AlignRight
                    visible: parent.index > 0
                    text: Core.due(parent.index) + ":00"; color: Core.c.dim_text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
                Rectangle { x: v.margine; width: parent.width - v.margine; height: 1; color: Core.alfa(Core.c.inactive_line, 0.9) }
                Rectangle { x: v.margine; y: v.ora / 2; width: parent.width - v.margine; height: 1; color: Core.alfa(Core.c.inactive_line, 0.35) }
            }
        }
        Repeater {
            model: v.n
            Rectangle {
                required property int index
                x: v.margine + index * v.larg; width: 1; height: 24 * v.ora
                color: Core.alfa(Core.c.inactive_line, 0.9)
            }
        }
        // doppio clic su un'ora vuota: nuovo evento (alla mezz'ora)
        MouseArea {
            x: v.margine; width: v.n * v.larg; height: 24 * v.ora
            onDoubleClicked: m => {
                const i = Math.min(v.n - 1, Math.floor(m.x / v.larg))
                const g = Core.piuGiorni(v.finestra.inizio, i)
                const mezze = Math.floor(m.y / (v.ora / 2))
                v.finestra.nuovo("event", new Date(g.getFullYear(), g.getMonth(), g.getDate(), Math.floor(mezze / 2), (mezze % 2) * 30))
            }
            onClicked: m => v.finestra.giorno = Core.piuGiorni(v.finestra.inizio, Math.min(v.n - 1, Math.floor(m.x / v.larg)))
        }
        // gli eventi
        Repeater {
            model: v.dati
            Item {
                id: colonna
                required property var modelData
                required property int index
                x: v.margine + index * v.larg; width: v.larg; height: 24 * v.ora
                Repeater {
                    model: colonna.modelData.ore
                    Blocco {
                        required property var modelData
                        vista: v
                        dato: modelData
                        indiceGiorno: colonna.index
                    }
                }
                // adesso
                Rectangle {
                    visible: Core.stessoGiorno(colonna.modelData.g, v.adesso)
                    y: (v.adesso.getHours() + v.adesso.getMinutes() / 60) * v.ora
                    width: parent.width; height: 2
                    color: Core.c.critical
                    Rectangle { x: -4; y: -3; width: 8; height: 8; radius: 4; color: Core.c.critical }
                }
            }
        }
    }

    // applica uno spostamento: minuti all'inizio e alla fine, chiedendo per
    // le ricorrenze se vale per l'occorrenza o per tutta la serie
    function sposta(e, giorni, minutiInizio, minutiFine) {
        const s = Core.data(e.start), f = Core.data(e.end) || s
        const x = Object.assign({}, e)
        const ns = new Date(s.getFullYear(), s.getMonth(), s.getDate() + giorni, s.getHours(), s.getMinutes() + minutiInizio)
        const nf = new Date(f.getFullYear(), f.getMonth(), f.getDate() + giorni, f.getHours(), f.getMinutes() + minutiFine)
        x.start = Core.rfc(ns)
        x.end = Core.rfc(new Date(Math.max(nf.getTime(), ns.getTime() + 900000)))
        if (e.recurring) {
            finestra.chiedi(Core.tr("ui.cal_ricorrente"), Core.tr("ui.cal_ricorrente_testo"), [
                { testo: Core.tr("ui.annulla") },
                { testo: Core.tr("ui.cal_tutta_la_serie"), azione: () => Core.salva(x, "all", "") },
                { testo: Core.tr("ui.cal_solo_questa"), accento: true, azione: () => Core.salva(x, "this", "") }
            ])
        } else Core.salva(x, "all", "")
    }
}
