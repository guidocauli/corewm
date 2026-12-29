// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Notifiche: fonti oltre al servizio D-Bus delle app, in una
// tabella (una riga per fonte, l'ultima per aggiungerne una). Tipo, priorità,
// intervallo e unità di systemd si scelgono da elenchi. Ogni fonte va in
// [notifiche] di corewm.toml come "tipo|parametri".
import QtQuick
import Quickshell
import Quickshell.Io

Flickable {
    BarraScorrimento { fuori: 8 }
    onContentYChanged: Core.segnaScorrimento()
    id: imp
    contentHeight: col.implicitHeight
    clip: true

    readonly property var fonti: {
        const m = Core.config.notifications || {}
        return Object.keys(m).sort().map(k => {
            const p = String(m[k]).split("|")
            return { name: k, type: p[0], p1: p[1] || "", p2: p.slice(2).join("|") }
        })
    }
    readonly property var tipi: [
        { id: "journal", text: Core.tr("ui.fonte_journal"), icon: "utilities-system-monitor" },
        { id: "command", text: Core.tr("ui.fonte_comando"), icon: "utilities-terminal" },
        { id: "file",    text: Core.tr("ui.fonte_file"), icon: "text-x-generic" },
        { id: "ntfy",    text: Core.tr("ui.fonte_ntfy"), icon: "network-wireless" },
        { id: "webhook", text: Core.tr("ui.fonte_webhook"), icon: "network-server" },
        { id: "imap",    text: Core.tr("ui.fonte_imap"), icon: "mail-unread" }
    ]
    readonly property var priorita: ["emerg", "alert", "crit", "err", "warning", "notice", "info"]
        .map(p => ({ id: p, text: Core.tr("ui.prio_" + p), dettaglio: p }))
    readonly property var intervalli: [30, 60, 300, 900, 1800, 3600, 21600, 86400]
        .map(s => ({ id: String(s), text: imp.durata(s) }))
    function durata(s) {
        s = Number(s)
        if (s === 3600) return Core.tr("ui.ogni_ora")
        if (s === 60) return Core.tr("ui.ogni_minuto")
        if (s >= 3600 && s % 3600 === 0) return Core.tr("ui.ogni_ore", s / 3600)
        if (s >= 60 && s % 60 === 0) return Core.tr("ui.ogni_minuti", s / 60)
        return Core.tr("ui.ogni_secondi", s)
    }
    // unità di systemd per il journal (servizi, timer, socket)
    property var unita: []
    Process {
        running: true
        command: ["systemctl", "list-units", "--all", "--no-legend", "--plain", "--type=service,timer,socket"]
        stdout: StdioCollector {
            onStreamFinished: imp.unita = text.split("\n").map(r => r.trim().split(/\s+/)[0]).filter(u => u && u.indexOf(".") > 0).sort()
        }
    }
    readonly property var vociUnita: [{ id: "", text: Core.tr("ui.fonte_tutte_unita") }].concat(imp.unita.map(u => ({ id: u, text: u })))

    // valore salvato di una fonte; "" se mancano dati
    function codifica(tipo, p1, p2) {
        p1 = String(p1).trim(); p2 = String(p2).trim()
        switch (tipo) {
        case "journal": return "journal|" + (p1 || "err") + (p2 ? "|" + p2 : "")
        case "command": return p2 ? "comando|" + (p1 || "300") + "|" + p2 : ""
        case "file": return p1 ? "file|" + p1 + (p2 ? "|" + p2 : "") : ""
        case "ntfy": return /^https?:\/\//.test(p1) ? "ntfy|" + p1 : ""
        case "webhook": return /^([0-9a-z.\[\]:]+:)?\d{4,5}$/i.test(p1) ? "webhook|" + p1 + (p2 ? "|" + p2 : "") : ""
        case "imap": return p1 && p2.split("|").length >= 2 ? "imap|" + p1 + "|" + p2 : ""
        }
        return ""
    }
    // tipo cambiato: parametri di serie del nuovo tipo
    function diSerie(tipo) {
        switch (tipo) {
        case "journal": return { p1: "err", p2: "" }
        case "command": return { p1: "300", p2: "" }
        }
        return { p1: "", p2: "" }
    }

    // larghezze delle colonne
    readonly property real cNome: 118
    readonly property real cTipo: 138
    readonly property real cP1: Math.max(150, (col.width - cNome - cTipo - cAzioni - 4 * 8) * 0.45)
    readonly property real cAzioni: 84
    readonly property real cP2: Math.max(110, col.width - cNome - cTipo - cP1 - cAzioni - 4 * 8)

    // campo di testo in una cella: si conferma con Invio o lasciandolo
    component Cella: Smussato {
        id: cella
        property alias testo: inp.text
        property string suggerimento: ""
        property bool errore: false
        property bool mono: true
        signal finito()
        height: Core.alto(34); smusso: 6
        riempimento: Core.c.surface
        linea: errore ? Core.c.critical : (inp.activeFocus ? Core.c.accent : Core.c.inactive_line)
        TextInput {
            id: inp
            anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
            verticalAlignment: TextInput.AlignVCenter
            color: Core.c.text
            selectionColor: Core.alfa(Core.c.accent, 0.4)
            font.family: Core.car(12, cella.mono ? "text" : "titles"); font.pixelSize: Core.px(12, cella.mono ? "text" : "titles"); font.hintingPreference: Core.nitido(12, cella.mono ? "text" : "titles"); font.letterSpacing: Core.passo(12, cella.mono ? "text" : "titles")
            selectByMouse: true
            clip: true
            onTextChanged: cella.errore = false
            Keys.onReturnPressed: cella.finito()
            Keys.onEnterPressed: cella.finito()
            onActiveFocusChanged: if (!activeFocus) cella.finito()
            Text {
                visible: !parent.text && !parent.activeFocus
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width; elide: Text.ElideRight
                text: cella.suggerimento
                color: Core.c.dim_text
                font: parent.font
            }
        }
    }

    // una riga della tabella: una fonte esistente o quella nuova
    component Riga: Rectangle {
        id: riga
        property bool nuova: false
        property string nome: ""
        property string tipo: "journal"
        property string p1: "err"
        property string p2: ""
        property int indice: 0
        width: col.width
        height: celle.height + 10
        color: nuova ? Core.alfa(Core.c.accent, 0.05) : (indice % 2 ? Core.alfa(Core.c.text, 0.03) : "transparent")
        // salva subito le righe esistenti; la nuova aspetta "Aggiungi"
        function salva() {
            if (nuova) return
            const v = imp.codifica(tipo, p1, p2)
            if (v) Core.salvaConfig("notifications." + nome, v)
        }
        function aggiungi() {
            const n = campoNome.testo.trim()
            if (!/^[A-Za-z0-9][A-Za-z0-9_.-]*$/.test(n) || imp.fonti.some(f => f.name === n)) { campoNome.errore = true; return }
            const v = imp.codifica(tipo, p1, p2)
            if (!v) {
                if (tipo === "command") cP2.errore = true
                else cP1.errore = true
                return
            }
            Core.salvaConfig("notifications." + n, v)
            campoNome.testo = ""; const s = imp.diSerie(tipo); p1 = s.p1; p2 = s.p2
        }
        Row {
            id: celle
            y: 5
            spacing: 8
            // nome
            Item {
                width: imp.cNome; height: Core.alto(34)
                Text {
                    visible: !riga.nuova
                    anchors { left: parent.left; leftMargin: 4; right: parent.right; verticalCenter: parent.verticalCenter }
                    elide: Text.ElideRight
                    text: riga.nome
                    color: Core.c.accent
                    font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles"); font.weight: Font.Bold
                }
                Cella {
                    id: campoNome
                    visible: riga.nuova
                    width: parent.width
                    suggerimento: Core.tr("ui.fonte_nome_esempio")
                    onFinito: {}
                }
            }
            // tipo
            Tendina {
                width: imp.cTipo
                voci: imp.tipi
                valore: riga.tipo
                onScelto: v => {
                    if (v === riga.tipo) return
                    riga.tipo = v
                    const s = imp.diSerie(v); riga.p1 = s.p1; riga.p2 = s.p2
                    riga.salva()
                }
            }
            // priorità, intervallo, file o URL
            Item {
                width: imp.cP1; height: Math.max(34, p1Lista.height)
                Tendina {
                    id: p1Lista
                    visible: riga.tipo === "journal" || riga.tipo === "command"
                    width: parent.width
                    latoIcona: 0
                    voci: {
                        if (riga.tipo === "journal") return imp.priorita
                        const l = imp.intervalli.slice()
                        if (riga.p1 && !l.some(x => x.id === riga.p1)) l.push({ id: riga.p1, text: imp.durata(riga.p1) })
                        return l
                    }
                    valore: riga.p1
                    onScelto: v => { riga.p1 = v; riga.salva() }
                }
                Row {
                    visible: riga.tipo === "file" || riga.tipo === "ntfy" || riga.tipo === "webhook" || riga.tipo === "imap"
                    spacing: 4
                    Cella {
                        id: cP1
                        width: imp.cP1 - (riga.tipo === "file" ? 38 : 0)
                        testo: riga.p1
                        suggerimento: riga.tipo === "file" ? "/var/log/…" : riga.tipo === "webhook" ? "9099" : riga.tipo === "imap" ? "mail.example.org" : "https://ntfy.sh/…"
                        onFinito: if (testo.trim() !== riga.p1) { riga.p1 = testo.trim(); riga.salva() }
                    }
                    Pulsante {
                        visible: riga.tipo === "file"
                        implicitWidth: 34; implicitHeight: 34
                        testo: "…"
                        onPremuto: sceltaFile.apri(riga.p1 ? riga.p1.replace(/\/[^\/]*$/, "") : "/var/log", Core.tr("ui.fonte_scegli_file"),
                                                   p => { riga.p1 = p; cP1.testo = p; riga.salva() }, n => true)
                    }
                }
            }
            // unità, comando o espressione regolare
            Item {
                width: imp.cP2; height: Math.max(34, unitaLista.height)
                Tendina {
                    id: unitaLista
                    visible: riga.tipo === "journal"
                    width: parent.width
                    latoIcona: 0
                    voci: {
                        const l = imp.vociUnita
                        return riga.p2 && !l.some(x => x.id === riga.p2) ? l.concat([{ id: riga.p2, text: riga.p2 }]) : l
                    }
                    valore: riga.p2
                    onScelto: v => { riga.p2 = v; riga.salva() }
                }
                Cella {
                    id: cP2
                    visible: riga.tipo === "command" || riga.tipo === "file" || riga.tipo === "webhook" || riga.tipo === "imap"
                    width: parent.width
                    testo: riga.p2
                    suggerimento: riga.tipo === "command" ? Core.tr("ui.fonte_comando_esempio") : riga.tipo === "webhook" ? Core.tr("ui.fonte_webhook_esempio")
                        : riga.tipo === "imap" ? Core.tr("ui.fonte_imap_esempio") : Core.tr("ui.fonte_regex_esempio")
                    onFinito: if (testo.trim() !== riga.p2) { riga.p2 = testo.trim(); riga.salva() }
                }
                Text {
                    visible: riga.tipo === "ntfy"
                    anchors.verticalCenter: parent.verticalCenter
                    x: 4
                    text: "—"
                    color: Core.c.dim_text
                }
            }
            // azioni
            Pulsante {
                visible: !riga.nuova
                implicitWidth: imp.cAzioni; implicitHeight: Core.alto(32); y: 1
                dimensione: 11
                colore: Core.c.critical
                testo: Core.tr("ui.togli")
                onPremuto: Core.salvaConfig("notifications." + riga.nome, "")
            }
            Pulsante {
                visible: riga.nuova
                implicitWidth: imp.cAzioni; implicitHeight: Core.alto(32); y: 1
                dimensione: 11
                accento: true
                testo: Core.tr("ui.fonte_aggiungi")
                onPremuto: riga.aggiungi()
            }
        }
    }

    Column {
        id: col
        width: parent.width
        spacing: 10

        Scheda {
            nome: "sources"
            Text {
                width: col.width; wrapMode: Text.Wrap
                text: Core.tr("ui.fonti_aiuto")
                color: Core.c.dim_text
                font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
            }
            // intestazione
            Row {
                spacing: 8
                Repeater {
                    model: [[imp.cNome, "ui.fonte_nome"], [imp.cTipo, "ui.fonte_tipo"], [imp.cP1, "ui.fonte_col_p1"],
                            [imp.cP2, "ui.fonte_col_p2"], [imp.cAzioni, ""]]
                    Text {
                        required property var modelData
                        width: modelData[0]
                        elide: Text.ElideRight
                        text: modelData[1] ? Core.tr(modelData[1]).toUpperCase() : ""
                        color: Core.c.dim_text
                        font.family: Core.car(10, "titles"); font.pixelSize: Core.px(10, "titles"); font.hintingPreference: Core.nitido(10, "titles"); font.letterSpacing: Core.passo(10, "titles", "", 2)
                    }
                }
            }
            Rectangle { width: col.width; height: 1; color: Core.alfa(Core.c.accent, 0.4) }
            Text {
                visible: imp.fonti.length === 0
                text: Core.tr("ui.fonti_nessuna")
                color: Core.c.dim_text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
            Repeater {
                model: imp.fonti
                Riga {
                    required property var modelData
                    required property int index
                    indice: index
                    nome: modelData.name
                    tipo: modelData.type
                    p1: modelData.p1
                    p2: modelData.p2
                }
            }
            Rectangle { width: col.width; height: 1; color: Core.c.inactive_line }
            Riga { nuova: true }
            Text {
                width: col.width; wrapMode: Text.Wrap
                text: Core.tr("ui.fonte_aiuto_tabella")
                color: Core.c.dim_text
                font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
            }

        }
        Scheda {
            nome: "general"
            // non disturbare e livello minimo ([servizi])
            CampoConfig {
                width: col.width
                chiave: "services.do_not_disturb"
                etichetta: Core.tr("ui.non_disturbare_orario")
                aiuto: Core.tr("ui.non_disturbare_aiuto")
            }
            Scelta {
                width: col.width
                chiave: "services.min_level"; etichetta: "ui.livello_minimo"; aiuto: "ui.livello_minimo_aiuto"; predefinito: ""
                valori: [{ id: "", text: "ui.livello_tutti" }, { id: "info", text: "ui.prio_info" }, { id: "notice", text: "ui.prio_notice" },
                         { id: "warning", text: "ui.prio_warning" }, { id: "err", text: "ui.prio_err" }]
            }

        }
        Scheda {
            nome: "colors"
            // colore del titolo per livello ([notification_colors])
            Text {
                width: col.width; wrapMode: Text.Wrap
                text: Core.tr("ui.colori_livelli_aiuto")
                color: Core.c.dim_text
                font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
            }
            Repeater {
                model: ["emerg", "alert", "crit", "err", "warning", "notice", "info", "debug"]
                Flow {
                    id: rigaLiv
                    required property string modelData
                    width: col.width
                    readonly property string salvato: { const v = Core.valoreConfig("notification_colors." + modelData); return v ? String(v) : "" }
                    readonly property string effettivo: Core.coloreLivello(modelData)
                    spacing: 8
                    // anteprima: il nome del livello nel suo colore
                    Text {
                        width: 120; height: Core.alto(34); verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
                        text: Core.tr("ui.prio_" + rigaLiv.modelData)
                        color: rigaLiv.effettivo || Core.c.text
                        font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles"); font.weight: Font.Bold
                    }
                    Row {
                    spacing: 5
                    Repeater {
                        model: Core.coloriTitolo
                        Item {
                            id: campione
                            required property string modelData
                            readonly property bool scelto: rigaLiv.effettivo.toLowerCase() === modelData.toLowerCase()
                            width: 22; height: Core.alto(34)
                            Rectangle {
                                anchors.centerIn: parent
                                width: 22; height: 22; radius: 11
                                color: campione.modelData
                                border.width: campione.scelto ? 3 : 1
                                border.color: campione.scelto ? Core.c.text : Core.c.inactive_line
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Core.salvaConfig("notification_colors." + rigaLiv.modelData, campione.modelData)
                            }
                        }
                    }
                    }
                    Cella {
                        id: hexLiv
                        width: 88
                        testo: rigaLiv.salvato.startsWith("#") ? rigaLiv.salvato : ""
                        suggerimento: "#rrggbb"
                        onFinito: {
                            const t = hexLiv.testo.trim()
                            if (t === "" || t === rigaLiv.salvato) return
                            if (/^#[0-9A-Fa-f]{6}$/.test(t)) Core.salvaConfig("notification_colors." + rigaLiv.modelData, t)
                            else hexLiv.errore = true
                        }
                    }
                    Item {
                        width: childrenRect.width; height: Core.alto(34)
                        Pulsante {
                            anchors.verticalCenter: parent.verticalCenter
                            implicitHeight: Core.alto(24); dimensione: 11
                            testo: Core.tr("ui.colore_nessuno")
                            accento: rigaLiv.salvato === "none"
                            onPremuto: Core.salvaConfig("notification_colors." + rigaLiv.modelData, "none")
                        }
                    }
                    Item {
                        width: childrenRect.width; height: Core.alto(34)
                        Pulsante {
                            anchors.verticalCenter: parent.verticalCenter
                            implicitHeight: Core.alto(24); dimensione: 11
                            testo: Core.tr("ui.colore_di_serie")
                            accento: rigaLiv.salvato === ""
                            onPremuto: Core.salvaConfig("notification_colors." + rigaLiv.modelData, "")
                        }
                    }
                }
            }
        }
        Item { width: 1; height: 10 }
    }
}
