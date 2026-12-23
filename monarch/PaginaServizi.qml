// Monarch — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Servizi systemd di sistema o dell'utente: stato, avvio automatico,
// avvia/ferma/riavvia/abilita/disabilita (polkit per quelli di sistema) e
// il log dal journal.
import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: pag
    property bool utente: false
    property string filtro: ""
    property string stato: ""          // "", "running", "failed", "inactive"
    property var servizi: []
    property string errore: ""
    property string scelto: ""
    property string log: ""
    property bool caricamento: false

    function carica() {
        caricamento = true
        proc.command = [Core.ctl, "--json", "monarch", "services"].concat(utente ? ["--user"] : [])
        proc.running = false; proc.running = true
    }
    function caricaLog() {
        if (!scelto) { log = ""; return }
        procLog.command = [Core.ctl, "--json", "monarch", "journal", scelto, "--lines", "400"].concat(utente ? ["--user"] : [])
        procLog.running = false; procLog.running = true
    }
    function azione(a) {
        if (!scelto) return
        Core.esegui(["monarch", "service", a, scelto].concat(utente ? ["--user"] : []), () => { carica(); caricaLog() })
    }
    onUtenteChanged: { if (!_daNavigazione) scelto = ""; log = ""; carica() }
    // navigazione: un servizio da un'altra sezione (dai processi)
    property bool _daNavigazione: false
    function apriCon(o) {
        if (!o.servizio) return
        _daNavigazione = true
        utente = !!o.utente
        _daNavigazione = false
        campo.text = ""
        stato = ""
        scelto = o.servizio
    }
    readonly property var briciole: scelto ? [scelto] : []
    function vaiBriciola(i) { if (i < 0) scelto = "" }
    onSceltoChanged: caricaLog()
    Component.onCompleted: carica()
    Process {
        id: proc
        stdout: StdioCollector { onStreamFinished: { pag.caricamento = false; try { pag.servizi = JSON.parse(text) || []; pag.errore = "" } catch (e) {} } }
        stderr: StdioCollector { onStreamFinished: if (text.trim()) { pag.caricamento = false; pag.servizi = []; pag.errore = text.trim().replace(/^corewmctl:\s*/, "") } }
    }
    Process {
        id: procLog
        stdout: StdioCollector { onStreamFinished: { try { pag.log = JSON.parse(text).text } catch (e) { pag.log = "" } } }
    }
    Timer { interval: 5000; running: true; repeat: true; onTriggered: pag.carica() }

    readonly property var elenco: {
        const q = filtro.trim().toLowerCase()
        return servizi.filter(s => (!q || s.name.toLowerCase().indexOf(q) >= 0 || s.description.toLowerCase().indexOf(q) >= 0)
            && (!stato || (stato === "running" ? s.sub === "running" : stato === "failed" ? s.active === "failed" : s.active === "inactive")))
    }
    readonly property var servizio: servizi.find(s => s.name === scelto) || null
    function colore(s) { return s.active === "failed" ? Core.c.critical : s.sub === "running" ? "#39ff88" : s.active === "active" ? Core.c.accent : Core.c.dim_text }

    Flow {
        id: testa
        width: parent.width
        spacing: 10
        Pulsante { implicitHeight: Core.alto(30); dimensione: 12; accento: !pag.utente; testo: Core.tr("ui.mo_servizi_sistema"); onPremuto: pag.utente = false }
        Pulsante { implicitHeight: Core.alto(30); dimensione: 12; accento: pag.utente; testo: Core.tr("ui.mo_servizi_utente"); onPremuto: pag.utente = true }
        Smussato {
            width: Math.min(260, testa.width); height: Core.alto(30); smusso: 6
            riempimento: Core.c.surface
            linea: campo.activeFocus ? Core.c.accent : Core.c.inactive_line
            TextInput {
                id: campo
                Keys.onPressed: e => { if (e.key === Qt.Key_K && (e.modifiers & Qt.ControlModifier)) { Core.apriVaiA(); e.accepted = true } }
                anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                verticalAlignment: TextInput.AlignVCenter
                color: Core.c.text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                clip: true
                onTextChanged: pag.filtro = text
                Text { visible: !parent.text; anchors.verticalCenter: parent.verticalCenter; text: Core.tr("ui.mo_filtra_servizi"); color: Core.c.dim_text; font: parent.font }
            }
        }
        Repeater {
            model: [["", "ui.mo_tutti"], ["running", "ui.mo_in_esecuzione"], ["failed", "ui.mo_falliti"], ["inactive", "ui.mo_inattivi"]]
            Pulsante {
                required property var modelData
                implicitHeight: Core.alto(30); dimensione: 11
                accento: pag.stato === modelData[0]
                testo: Core.tr(modelData[1]) + (modelData[0] === "failed" ? " " + pag.servizi.filter(s => s.active === "failed").length : "")
                onPremuto: pag.stato = modelData[0]
            }
        }
    }
    Testo {
        anchors { top: testa.bottom; topMargin: 16 }
        visible: pag.errore !== ""
        width: parent.width; wrapMode: Text.Wrap
        text: pag.errore
        color: Core.c.critical
        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
    }
    ListView {
        BarraScorrimento {}
        id: lista
        anchors { top: testa.bottom; topMargin: 12; left: parent.left; bottom: parent.bottom }
        width: parent.width * 0.52
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: pag.elenco
        delegate: Rectangle {
            id: riga
            required property var modelData
            required property int index
            width: lista.width; height: Core.alto(38)
            color: pag.scelto === modelData.name ? Core.alfa(Core.c.accent, 0.2) : (index % 2 ? Core.alfa(Core.c.surface, 0.5) : "transparent")
            Rectangle { x: 6; anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 4; color: pag.colore(riga.modelData) }
            Testo {
                x: 22; y: 4
                width: parent.width - 150; elide: Text.ElideRight
                text: riga.modelData.name
                color: Core.c.text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
            Testo {
                x: 22; y: 20
                width: parent.width - 150; elide: Text.ElideRight
                text: riga.modelData.description
                color: Core.c.dim_text
                font.family: Core.car(10, "titles"); font.pixelSize: Core.px(10, "titles"); font.hintingPreference: Core.nitido(10, "titles"); font.letterSpacing: Core.passo(10, "titles")
            }
            Testo {
                anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                horizontalAlignment: Text.AlignRight
                text: riga.modelData.sub + "\n" + (riga.modelData.enabled || "")
                color: pag.colore(riga.modelData)
                font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
            }
            // la pressione sceglie la riga e passa oltre: il testo sotto resta selezionabile
            MouseArea { anchors.fill: parent; onPressed: (m) => { pag.scelto = riga.modelData.name; m.accepted = false } }
        }
    }
    // --- servizio scelto: azioni e log ---
    Column {
        id: dett
        anchors { top: testa.bottom; topMargin: 12; left: lista.right; leftMargin: 16; right: parent.right }
        spacing: 8
        visible: !!pag.servizio
        Testo {
            width: parent.width; elide: Text.ElideRight
            text: pag.servizio ? pag.servizio.name : ""
            color: Core.c.accent
            font.family: Core.car(15, "titles"); font.pixelSize: Core.px(15, "titles"); font.hintingPreference: Core.nitido(15, "titles"); font.letterSpacing: Core.passo(15, "titles"); font.bold: true
        }
        Testo {
            text: pag.servizio ? Core.tr("ui.mo_servizio_stato", pag.servizio.active, pag.servizio.sub, pag.servizio.enabled || "—") : ""
            color: Core.c.text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
        Flow {
            width: parent.width
            spacing: 6
            Pulsante { implicitHeight: Core.alto(28); dimensione: 11; testo: Core.tr("ui.mo_avvia"); onPremuto: pag.azione("start") }
            Pulsante { implicitHeight: Core.alto(28); dimensione: 11; testo: Core.tr("ui.mo_ferma"); onPremuto: pag.azione("stop") }
            Pulsante { implicitHeight: Core.alto(28); dimensione: 11; testo: Core.tr("ui.mo_riavvia"); onPremuto: pag.azione("restart") }
            Pulsante { implicitHeight: Core.alto(28); dimensione: 11; testo: Core.tr("ui.mo_ricarica"); onPremuto: pag.azione("reload") }
            Pulsante {
                implicitHeight: Core.alto(28); dimensione: 11
                readonly property bool abilitato: !!pag.servizio && pag.servizio.enabled === "enabled"
                testo: Core.tr(abilitato ? "ui.mo_disabilita" : "ui.mo_abilita")
                onPremuto: pag.azione(abilitato ? "disable" : "enable")
            }
            Pulsante { implicitHeight: Core.alto(28); dimensione: 11; contorno: true; testo: Core.tr("ui.mo_aggiorna_log"); onPremuto: pag.caricaLog() }
            // i processi del servizio
            Collegamento {
                height: Core.alto(28); verticalAlignment: Text.AlignVCenter
                testo: Core.tr("ui.mo_link_processi_servizio")
                onPremuto: Core.naviga("processes", null, { filtro: pag.scelto })
            }
        }
    }
    Smussato {
        anchors { top: dett.bottom; topMargin: 10; left: dett.left; right: parent.right; bottom: parent.bottom }
        visible: !!pag.servizio
        smusso: 6
        riempimento: Core.c.surface
        linea: Core.c.inactive_line
        Flickable {
            BarraScorrimento {}
            id: scorriLog
            anchors { fill: parent; margins: 8 }
            clip: true
            contentHeight: testoLog.height
            boundsBehavior: Flickable.StopAtBounds
            onContentHeightChanged: contentY = Math.max(0, contentHeight - height)
            TextEdit {
                id: testoLog
                width: scorriLog.width
                readOnly: true
                selectByMouse: true
                wrapMode: TextEdit.WrapAnywhere
                text: pag.log || Core.tr("ui.mo_log_vuoto")
                color: Core.c.text
                font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
            }
        }
    }
}
