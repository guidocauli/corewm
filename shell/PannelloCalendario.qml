// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Calendario (linguetta dell'orologio): il mese con i giorni impegnati
// segnati, sotto gli eventi del giorno scelto (di serie oggi e i prossimi)
// e le attività in scadenza, con la casella per completarle. I dati sono di
// Core:Cal (corewm-cal); un clic su un evento o "Apri" apre l'app.
import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: p
    readonly property var loc: Qt.locale(Core.lingua)
    property date oggi: mezzanotte(new Date())
    property date mostrato: new Date(oggi.getFullYear(), oggi.getMonth(), 1)
    property date scelto: oggi
    property var eventiMese: []
    property var agenda: ({ events: [], todos: [] })
    property bool sceltoOggi: scelto.getTime() === oggi.getTime()

    function mezzanotte(d) { return new Date(d.getFullYear(), d.getMonth(), d.getDate()) }
    function piu(d, n) { return new Date(d.getFullYear(), d.getMonth(), d.getDate() + n) }
    function due(n) { return (n < 10 ? "0" : "") + n }
    function iso(d) { return d.getFullYear() + "-" + due(d.getMonth() + 1) + "-" + due(d.getDate()) }
    function rfc(d) {
        const o = -d.getTimezoneOffset()
        return iso(d) + "T" + due(d.getHours()) + ":" + due(d.getMinutes()) + ":00" + (o >= 0 ? "+" : "-") + due(Math.floor(Math.abs(o) / 60)) + ":" + due(Math.abs(o) % 60)
    }
    readonly property int primo: Core.lingua === "en" ? 0 : 1
    readonly property date inizioGriglia: piu(mostrato, -((mostrato.getDay() - primo + 7) % 7))

    // eventi che toccano il giorno g
    function delGiorno(l, g) {
        const f = piu(g, 1)
        return l.filter(e => {
            const s = new Date(e.type === "todo" ? (e.due || e.start) : e.start)
            let fine = e.end ? new Date(e.end) : s
            if (e.all_day && fine <= s) fine = piu(s, 1)
            return s < f && (fine > g || (fine.getTime() === s.getTime() && s >= g))
        })
    }
    // giorni del mese con qualcosa (per i puntini)
    readonly property var impegnati: {
        const m = {}
        for (let i = 0; i < 42; i++) {
            const g = piu(inizioGriglia, i)
            if (delGiorno(eventiMese, g).length) m[iso(g)] = true
        }
        return m
    }
    // l'elenco sotto: il giorno scelto; oggi anche i due giorni dopo
    readonly property var elenco: {
        const out = []
        const giorni = sceltoOggi ? 3 : 1
        for (let i = 0; i < giorni; i++) {
            const g = piu(scelto, i)
            const l = delGiorno(eventiMese.concat(sceltoOggi ? agenda.events : []), g)
                .filter((e, k, a) => a.findIndex(x => x.uid === e.uid && x.start === e.start) === k)
                .filter(e => !p.sceltoOggi || e.type !== "todo")
                .sort((a, b) => (!!b.all_day - !!a.all_day) || (new Date(a.start) - new Date(b.start)))
            if (!l.length && i > 0) continue
            out.push({ giorno: g })
            if (!l.length) out.push({ vuoto: true })
            for (const e of l) out.push({ e: e })
        }
        const t = (agenda.todos || [])
        if (sceltoOggi && t.length) {
            out.push({ titolo: Core.tr("ui.cal_attivita") })
            for (const e of t) out.push({ e: e })
        }
        return out
    }

    // --- dati ----------------------------------------------------------------------
    Process {
        id: procMese
        stdout: StdioCollector {
            onStreamFinished: { try { const d = JSON.parse(text); if (JSON.stringify(d) !== JSON.stringify(p.eventiMese)) p.eventiMese = d } catch (e) {} }
        }
    }
    Process {
        id: procAgenda
        command: [Core.calCli, "--json", "agenda", "3"]
        stdout: StdioCollector {
            onStreamFinished: { try { p.agenda = JSON.parse(text) } catch (e) {} }
        }
    }
    function carica() {
        procMese.running = false
        procMese.command = [Core.calCli, "--json", "events", rfc(inizioGriglia), rfc(piu(inizioGriglia, 42))]
        procMese.running = true
        procAgenda.running = false
        procAgenda.running = true
    }
    onInizioGrigliaChanged: carica()
    Component.onCompleted: carica()
    // aperto a lungo (linguetta fissata): si rilegge ogni minuto
    Timer {
        interval: 60000; running: Core.linguetta === "calendar"; repeat: true
        onTriggered: { const o = p.mezzanotte(new Date()); if (o.getTime() !== p.oggi.getTime()) p.oggi = o; p.carica() }
    }
    function completa(e) {
        Quickshell.execDetached([Core.calCli, "complete", e.calendar, e.uid])
        ricarica.restart()
    }
    Timer { id: ricarica; interval: 400; onTriggered: p.carica() }

    // --- mese ----------------------------------------------------------------------------
    Column {
        id: testa
        width: parent.width
        spacing: 8
        Item {
            width: parent.width; height: 30
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: p.loc.standaloneMonthName(p.mostrato.getMonth(), Locale.LongFormat) + " " + p.mostrato.getFullYear()
                color: Core.c.text
                font.family: Core.car(16, "titles"); font.pixelSize: Core.px(16, "titles"); font.hintingPreference: Core.nitido(16, "titles"); font.letterSpacing: Core.passo(16, "titles"); font.weight: Font.Bold; font.capitalization: Font.Capitalize
            }
            Row {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 4
                Pulsante { testo: "◀"; dimensione: 11; width: 30; height: 26; onPremuto: p.mostrato = new Date(p.mostrato.getFullYear(), p.mostrato.getMonth() - 1, 1) }
                Pulsante {
                    testo: Core.tr("ui.cal_oggi"); dimensione: 11; height: 26
                    onPremuto: { p.mostrato = new Date(p.oggi.getFullYear(), p.oggi.getMonth(), 1); p.scelto = p.oggi }
                }
                Pulsante { testo: "▶"; dimensione: 11; width: 30; height: 26; onPremuto: p.mostrato = new Date(p.mostrato.getFullYear(), p.mostrato.getMonth() + 1, 1) }
            }
        }
        Grid {
            id: griglia
            columns: 7
            readonly property real cella: Math.floor(testa.width / 7)
            Repeater {
                model: 7
                Text {
                    required property int index
                    width: griglia.cella; height: 22
                    horizontalAlignment: Text.AlignHCenter
                    text: p.loc.dayName((index + p.primo) % 7, Locale.ShortFormat).slice(0, 2)
                    color: Core.c.dim_text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text"); font.capitalization: Font.Capitalize
                }
            }
            Repeater {
                model: 42
                Item {
                    id: gg
                    required property int index
                    readonly property date g: p.piu(p.inizioGriglia, index)
                    readonly property bool oggi: g.getTime() === p.oggi.getTime()
                    readonly property bool scelto: g.getTime() === p.scelto.getTime()
                    width: griglia.cella; height: 30
                    Rectangle {
                        anchors { fill: parent; margins: 1 }
                        color: gg.oggi ? Core.c.accent : gg.scelto ? Core.alfa(Core.c.accent, 0.25) : am.containsMouse ? Core.alfa(Core.c.accent, 0.1) : "transparent"
                    }
                    Text {
                        anchors.centerIn: parent
                        text: gg.g.getDate()
                        color: gg.oggi ? Core.c.background : gg.g.getMonth() === p.mostrato.getMonth() ? Core.c.text : Core.alfa(Core.c.dim_text, 0.6)
                        font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
                    }
                    Rectangle {
                        visible: !!p.impegnati[p.iso(gg.g)]
                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 3 }
                        width: 4; height: 4; radius: 2
                        color: gg.oggi ? Core.c.background : Core.c.critical
                    }
                    MouseArea {
                        id: am
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: p.scelto = gg.g
                        onDoubleClicked: Core.apriCalendario(p.iso(gg.g))
                    }
                }
            }
        }
    }

    // --- agenda --------------------------------------------------------------------------
    ListView {
        BarraScorrimento {}
        id: lista
        anchors { left: parent.left; right: parent.right; top: testa.bottom; topMargin: 12; bottom: piede.top; bottomMargin: 8 }
        clip: true
        model: p.elenco
        boundsBehavior: Flickable.StopAtBounds
        delegate: Item {
            id: riga
            required property var modelData
            readonly property var e: modelData.e || null
            width: lista.width
            height: e ? 40 : modelData.vuoto ? 26 : 32
            Text {
                visible: !riga.e && !riga.modelData.vuoto
                anchors { left: parent.left; bottom: parent.bottom; bottomMargin: 6 }
                text: riga.modelData.titolo ? riga.modelData.titolo.toUpperCase()
                    : riga.modelData.giorno ? (riga.modelData.giorno.getTime() === p.oggi.getTime() ? Core.tr("ui.cal_oggi")
                        : riga.modelData.giorno.getTime() === p.piu(p.oggi, 1).getTime() ? Core.tr("ui.cal_domani")
                        : riga.modelData.giorno.toLocaleDateString(p.loc, "dddd d MMMM")).toUpperCase() : ""
                color: Core.c.dim_text
                font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles", "", 2); font.weight: Font.Bold
            }
            Text {
                visible: !!riga.modelData.vuoto
                anchors.verticalCenter: parent.verticalCenter
                text: Core.tr("ui.cal_niente_in_programma")
                color: Core.alfa(Core.c.dim_text, 0.8)
                font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles"); font.italic: true
            }
            Rectangle {
                visible: !!riga.e
                anchors { fill: parent; topMargin: 2; bottomMargin: 2 }
                color: ar.containsMouse ? Core.alfa(Core.c.accent, 0.08) : "transparent"
                Rectangle { width: 3; height: parent.height; color: riga.e ? (riga.e.color || Core.c.accent) : "transparent" }
                Text {
                    id: casella
                    visible: !!riga.e && riga.e.type === "todo"
                    x: 12; anchors.verticalCenter: parent.verticalCenter
                    text: "☐"; color: riga.e ? (riga.e.color || Core.c.accent) : Core.c.accent
                    font.pixelSize: Core.px(16, "titles")
                    MouseArea { anchors { fill: parent; margins: -5 } cursorShape: Qt.PointingHandCursor; enabled: !!riga.e && !riga.e.read_only; onClicked: p.completa(riga.e) }
                }
                Text {
                    id: ora
                    x: casella.visible ? 34 : 12
                    width: casella.visible ? 0 : 92
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !casella.visible
                    text: !riga.e ? "" : riga.e.all_day ? Core.tr("ui.cal_tutto_il_giorno")
                        : Qt.formatTime(new Date(riga.e.start), "hh:mm") + (riga.e.end ? "–" + Qt.formatTime(new Date(riga.e.end), "hh:mm") : "")
                    color: Core.c.dim_text; elide: Text.ElideRight
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
                Column {
                    anchors { left: parent.left; leftMargin: casella.visible ? 36 : 110; right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    Text {
                        width: parent.width; elide: Text.ElideRight
                        text: riga.e ? riga.e.summary : ""
                        color: Core.c.text
                        font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                    }
                    Text {
                        width: parent.width; elide: Text.ElideRight
                        visible: text !== ""
                        text: !riga.e ? "" : riga.e.type === "todo"
                            ? (riga.e.due ? new Date(riga.e.due).toLocaleDateString(p.loc, "d MMM") : "")
                            : (riga.e.location || "")
                        color: riga.e && riga.e.type === "todo" && riga.e.due && new Date(riga.e.due) < p.oggi ? Core.c.critical : Core.c.dim_text
                        font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
                    }
                }
                MouseArea {
                    id: ar
                    anchors { fill: parent; leftMargin: casella.visible ? 32 : 0 }
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const t = riga.e.type === "todo" ? (riga.e.due || riga.e.start) : riga.e.start
                        Core.apriCalendario(t ? p.iso(new Date(t)) : "")
                    }
                }
            }
        }
    }
    Row {
        id: piede
        anchors { left: parent.left; bottom: parent.bottom }
        spacing: 8
        Pulsante { testo: Core.tr("ui.cal_apri_app"); dimensione: 12; height: 30; accento: true; onPremuto: Core.apriCalendario(p.sceltoOggi ? "" : p.iso(p.scelto)) }
        Pulsante { testo: "+ " + Core.tr("ui.cal_evento"); dimensione: 12; height: 30; onPremuto: Core.apriCalendario(p.iso(p.scelto), "event") }
        Pulsante { testo: "+ " + Core.tr("ui.cal_attivita_1"); dimensione: 12; height: 30; onPremuto: Core.apriCalendario("", "todo") }
    }
}
