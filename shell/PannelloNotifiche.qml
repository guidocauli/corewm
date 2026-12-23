// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Notifiche: quelle del servizio freedesktop (D-Bus) e quelle delle altre
// fonti di [notifiche] (journal, comandi, file di log, ntfy), dalla più nuova.
import QtQuick
import Quickshell
import Quickshell.Services.Notifications

Item {
    id: pannello
    // un elenco solo: { tipo: "dbus"|"fonte", rif, app, titolo, testo, critica, livello, ora, id }
    // (livello come syslog: il titolo prende il suo colore, [notification_colors])
    readonly property var voci: {
        const l = []
        const v = Core.notifiche.values
        for (let i = 0; i < v.length; i++) {
            // urgenza D-Bus, o quella di una regola per l'app (Inti)
            const u = Core.urgenzaDbus(v[i])
            l.push({ type: "dbus", rif: v[i], app: v[i].appName || "", title: v[i].summary || "", text: v[i].body || "",
                     critica: u === "critical",
                     level: u === "critical" ? "crit" : "", time: "", order: i,
                     // priorità per il filtro: urgenza come livello syslog
                     prio: u === "critical" ? "crit" : u === "low" ? "info" : "notice" })
        }
        const e = Core.esterne
        for (let i = 0; i < e.length; i++)
            l.push({ type: "source", rif: e[i], app: e[i].source + " · " + e[i].type, title: e[i].title || e[i].source,
                     text: e[i].text || "", critica: e[i].urgency === "critical", level: e[i].level || "",
                     time: e[i].time, order: 100000 + e[i].id,
                     prio: e[i].level || (e[i].urgency === "critical" ? "crit" : "notice") })
        return l.reverse()
    }
    // gruppi per app o fonte, dal più recente; con più di 2 voci si chiudono
    // (si apre con un clic sull'intestazione)
    property var aperti: ({})
    // filtro per priorità: "" = tutte, altrimenti quel livello syslog e i più gravi
    property string soglia: ""
    readonly property var soglie: ["", "warning", "err", "crit"]
    function passa(v) {
        if (!soglia) return true
        const p = Core.livelli.indexOf(v.prio)
        return p >= 0 && p <= Core.livelli.indexOf(soglia)
    }
    readonly property var gruppi: {
        const g = [], idx = {}
        for (const v of voci) {
            if (!passa(v)) continue
            const k = v.type === "dbus" ? "dbus:" + v.app : "fonte:" + v.app
            if (idx[k] === undefined) { idx[k] = g.length; g.push({ key: k, app: v.app, entries: [] }) }
            g[idx[k]].entries.push(v)
        }
        return g
    }
    function alterna(k) { const a = Object.assign({}, aperti); a[k] = !a[k]; aperti = a }
    function togli(v) { v.type === "dbus" ? v.rif.dismiss() : Core.togliEsterna(v.rif.id) }
    // una notifica negli appunti (wl-copy, come la linguetta Appunti):
    // «APP  hh:mm», il titolo e il testo; il segno ✓ resta un attimo
    property var copiata: null
    function copia(v) {
        const righe = []
        const testa = (v.app || "") + (v.time ? "  " + Qt.formatDateTime(new Date(v.time), "yyyy-MM-dd hh:mm") : "")
        if (testa.trim()) righe.push(testa.trim())
        if (v.title) righe.push(v.title)
        if (v.text) righe.push(v.text)
        Quickshell.execDetached(["wl-copy", "--", righe.join("\n")])
        copiata = v
        tCopiata.restart()
    }
    Timer { id: tCopiata; interval: 1500; onTriggered: pannello.copiata = null }

    // i quattro pulsanti si dividono la larghezza: mai fuori dal pannello
    Row {
        id: testa
        anchors { left: parent.left; right: parent.right }
        spacing: 6
        readonly property real terzo: (width - 3 * spacing) / 4
        Pulsante {
            width: testa.terzo
            implicitHeight: Core.alto(24, "notifications"); dimensione: 11
            accento: Core.nonDisturbare
            colore: Core.c.maintenance
            testo: Core.tr("ui.non_disturbare")
            onPremuto: Core.alternaNonDisturbare()
        }
        Pulsante {
            width: testa.terzo
            implicitHeight: Core.alto(24, "notifications"); dimensione: 11
            testo: Core.tr("ui.notifiche_fonti")
            onPremuto: Core.apriImpostazioni("notifications")
        }
        // storico, regole per app e Non disturbare a tempo: Inti
        Pulsante {
            width: testa.terzo
            implicitHeight: Core.alto(24, "notifications"); dimensione: 11
            testo: Core.tr("ui.notifiche_storico")
            onPremuto: { if (!Core.linguettaFissa) Core.linguetta = ""; Core.apriInti("notifications") }
        }
        Pulsante {
            width: testa.terzo
            implicitHeight: Core.alto(24, "notifications"); dimensione: 11
            testo: Core.tr("ui.notifiche_svuota")
            onPremuto: Core.svuotaNotifiche()
        }
    }

    // priorità: tutte, o da warning, err, crit in su
    Row {
        id: filtri
        anchors { top: testa.bottom; topMargin: 6; left: parent.left; right: parent.right }
        spacing: 6
        readonly property real cella: (width - etichettaFiltri.width - spacing * pannello.soglie.length) / pannello.soglie.length
        Text {
            id: etichettaFiltri
            anchors.verticalCenter: parent.verticalCenter
            text: Core.tr("ui.notifiche_priorita")
            color: Core.c.dim_text
            font.family: Core.car(11, "notifications", "text"); font.pixelSize: Core.px(11, "notifications", "text"); font.hintingPreference: Core.nitido(11, "notifications", "text"); font.letterSpacing: Core.passo(11, "notifications", "text")
        }
        Repeater {
            model: pannello.soglie
            Pulsante {
                required property string modelData
                width: filtri.cella
                implicitHeight: Core.alto(22, "notifications"); dimensione: 10
                accento: pannello.soglia === modelData
                colore: modelData ? (Core.coloreLivello(modelData) || Core.c.accent) : Core.c.accent
                testo: modelData ? "≥ " + modelData.toUpperCase() : Core.tr("ui.notifiche_tutte")
                onPremuto: pannello.soglia = modelData
            }
        }
    }

    Text {
        id: avvisoDnd
        visible: Core.nonDisturbare
        anchors { top: filtri.bottom; topMargin: 6; left: parent.left; right: parent.right }
        wrapMode: Text.Wrap
        text: Core.dndATempo ? Core.tr("ui.non_disturbare_fino", Qt.formatDateTime(new Date(Core.dndFino), "ddd hh:mm"))
                             : Core.tr("ui.non_disturbare_attivo")
        color: Core.c.maintenance
        font.family: Core.car(11, "notifications", "text"); font.pixelSize: Core.px(11, "notifications", "text"); font.hintingPreference: Core.nitido(11, "notifications", "text"); font.letterSpacing: Core.passo(11, "notifications", "text")
    }

    ListView {
        BarraScorrimento {}
        id: elenco
        anchors { top: avvisoDnd.visible ? avvisoDnd.bottom : filtri.bottom; topMargin: 8; bottom: parent.bottom; left: parent.left; right: parent.right }
        spacing: 10
        clip: true
        model: pannello.gruppi
        delegate: Column {
            id: gruppo
            required property var modelData
            readonly property bool chiuso: modelData.entries.length > 2 && !pannello.aperti[modelData.key]
            width: elenco.width
            spacing: 6
            // intestazione del gruppo (con più voci): quante, apri/chiudi, togli tutte
            Item {
                visible: gruppo.modelData.entries.length > 1
                width: parent.width; height: Core.alto(22, "notifications")
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: (gruppo.chiuso ? "▸ " : "▾ ") + (gruppo.modelData.app || "").toUpperCase() + "  ·  " + gruppo.modelData.entries.length
                    color: gruppo.modelData.entries.some(v => v.critica) ? Core.c.critical : Core.c.accent
                    font.family: Core.car(12, "notifications", "titles"); font.pixelSize: Core.px(12, "notifications", "titles"); font.hintingPreference: Core.nitido(12, "notifications", "titles"); font.letterSpacing: Core.passo(12, "notifications", "titles", 2); font.weight: Font.Bold
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: pannello.alterna(gruppo.modelData.key) }
                }
                Pulsante {
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    implicitHeight: Core.alto(18, "notifications"); dimensione: 10
                    testo: Core.tr("ui.notifiche_togli_gruppo")
                    onPremuto: { for (const v of gruppo.modelData.entries.slice()) pannello.togli(v) }
                }
            }
            Repeater {
                model: gruppo.chiuso ? gruppo.modelData.entries.slice(0, 1) : gruppo.modelData.entries
                delegate: Smussato {
                    id: voce
                    required property var modelData
                    width: gruppo.width
                    height: corpo.implicitHeight + 20
                    smusso: 7
                    riempimento: Core.c.surface
                    linea: modelData.critica ? Core.c.critical : Core.c.inactive_line
                    // azioni D-Bus: "default" è il clic sulla notifica, le altre sono pulsanti
                    readonly property bool dbus: modelData.type === "dbus"
                    readonly property var azioni: dbus && modelData.rif ? Array.prototype.filter.call(modelData.rif.actions, a => a.identifier !== "default" && a.text) : []

                    // clic sul corpo: l'app si apre al punto della notifica;
                    // clic destro: la notifica negli appunti
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: voce.dbus ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: m => {
                            if (m.button === Qt.RightButton) pannello.copia(voce.modelData)
                            else if (voce.dbus) Core.azioneNotifica(voce.modelData.rif, "default")
                        }
                    }

                    Column {
                        id: corpo
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10; rightMargin: 44 }
                        spacing: 4
                        Row {
                            width: parent.width
                            Text {
                                width: parent.width - quando.width
                                elide: Text.ElideRight
                                text: (voce.modelData.app || "").toUpperCase()
                                color: voce.modelData.critica ? Core.c.critical : Core.c.accent
                                font.family: Core.car(12, "notifications", "titles"); font.pixelSize: Core.px(12, "notifications", "titles"); font.hintingPreference: Core.nitido(12, "notifications", "titles"); font.letterSpacing: Core.passo(12, "notifications", "titles", 2); font.weight: Font.Bold
                            }
                            Text {
                                id: quando
                                text: voce.modelData.time ? Qt.formatTime(new Date(voce.modelData.time), "hh:mm") : ""
                                color: Core.c.dim_text
                                font.family: Core.car(11, "notifications", "text"); font.pixelSize: Core.px(11, "notifications", "text"); font.hintingPreference: Core.nitido(11, "notifications", "text"); font.letterSpacing: Core.passo(11, "notifications", "text")
                            }
                        }
                        Text {
                            width: parent.width; wrapMode: Text.WordWrap
                            text: voce.modelData.title
                            color: Core.coloreLivello(voce.modelData.level) || Core.c.text
                            font.family: Core.car(16, "notifications", "titles"); font.pixelSize: Core.px(16, "notifications", "titles"); font.hintingPreference: Core.nitido(16, "notifications", "titles"); font.letterSpacing: Core.passo(16, "notifications", "titles"); font.weight: Font.Bold
                        }
                        Text {
                            width: parent.width; wrapMode: Text.WrapAnywhere
                            visible: text !== ""
                            text: voce.modelData.text
                            textFormat: Text.PlainText
                            maximumLineCount: 8
                            elide: Text.ElideRight
                            color: Core.c.dim_text
                            font.family: Core.car(12, "notifications", "text"); font.pixelSize: Core.px(12, "notifications", "text"); font.hintingPreference: Core.nitido(12, "notifications", "text"); font.letterSpacing: Core.passo(12, "notifications", "text")
                        }
                        Flow {
                            width: parent.width
                            spacing: 6
                            topPadding: 2
                            Repeater {
                                model: voce.azioni
                                Pulsante {
                                    required property var modelData
                                    implicitHeight: Core.alto(22, "notifications"); dimensione: 10
                                    testo: modelData.text
                                    onPremuto: Core.azioneNotifica(voce.modelData.rif, modelData.identifier)
                                }
                            }
                            // silenzia l'app (o il programma del journal): regola in Inti
                            Pulsante {
                                readonly property string chiave: Core.chiaveSilenzio(voce.modelData.rif)
                                visible: chiave !== ""
                                implicitHeight: Core.alto(22, "notifications"); dimensione: 10
                                colore: Core.c.dim_text
                                testo: Core.tr("ui.notifiche_silenzia", chiave)
                                onPremuto: Core.silenziaNotifiche(chiave)
                            }
                        }
                    }
                    Pulsante {
                        id: togliVoce
                        anchors { right: parent.right; top: parent.top; margins: 8 }
                        implicitWidth: 28; implicitHeight: Core.alto(18, "notifications")
                        testo: "×"
                        onPremuto: pannello.togli(voce.modelData)
                    }
                    // copia negli appunti: app, ora, titolo e testo
                    Pulsante {
                        anchors { right: parent.right; top: togliVoce.bottom; rightMargin: 8; topMargin: 4 }
                        implicitWidth: 28; implicitHeight: Core.alto(18, "notifications")
                        dimensione: 11
                        testo: pannello.copiata === voce.modelData ? "✓" : "⧉"
                        accento: pannello.copiata === voce.modelData
                        onPremuto: pannello.copia(voce.modelData)
                    }
                }
            }
            Text {
                visible: gruppo.chiuso
                text: Core.tr("ui.notifiche_altre", gruppo.modelData.entries.length - 1)
                color: Core.c.dim_text
                font.family: Core.car(11, "notifications", "text"); font.pixelSize: Core.px(11, "notifications", "text"); font.hintingPreference: Core.nitido(11, "notifications", "text"); font.letterSpacing: Core.passo(11, "notifications", "text")
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: pannello.alterna(gruppo.modelData.key) }
            }
        }
    }
    Text {
        visible: elenco.count === 0
        anchors.centerIn: parent
        width: parent.width; wrapMode: Text.Wrap
        horizontalAlignment: Text.AlignHCenter
        text: Core.tr("ui.notifiche_vuoto")
        color: Core.c.dim_text
        font.family: Core.car(12, "notifications", "text"); font.pixelSize: Core.px(12, "notifications", "text"); font.hintingPreference: Core.nitido(12, "notifications", "text"); font.letterSpacing: Core.passo(12, "notifications", "text")
    }
}
