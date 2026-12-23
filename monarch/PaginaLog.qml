// Monarch — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Log: quelli di questa macchina e degli host scelti, insieme e in ordine
// di tempo (corewmctl monarch logs-serve: il journal, o un file, via ssh).
// Gravità, unità e periodo si chiedono agli host; il filtro lavora sulle
// righe già arrivate ed è immediato. L'elenco segue le righe nuove finché
// si sta in fondo. Tornando alle altre sezioni resta aperto, in pausa.
import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: pag
    // --- cosa si guarda ---------------------------------------------------------------
    property var host: [""]            // "" = questa macchina
    property int gravita: 6
    property string unita: ""
    property string da: ""             // "" = le ultime righe
    property string file: ""
    property bool comeRoot: false
    property bool fermo: false         // in pausa a mano
    property bool segue: true          // l'elenco sta in fondo
    property int accesi: 0             // host collegati, per il menu
    property var stati: ({})           // host → { state, error }
    readonly property var chiedono: host.filter(h => stati[h] && (stati[h].state === "password" || stati[h].state === "badpassword"))
    property int totale: 0
    property int trovate: 0
    property int trattenute: 0         // arrivate in pausa
    property string erroreFiltro: ""
    property string nota: ""
    property var scelta: null          // la riga nel dettaglio: { n, h, t, p, u, i, pid, m }
    readonly property var gravitaVoci: ["emerg", "alert", "crit", "err", "warning", "notice", "info", "debug"].map((x, i) => ({ id: String(i), text: Core.tr("ui.mo_log_g_" + x) }))
    readonly property var tinte: [Core.c.accent, "#ffb020", "#3ddc84", "#b48cff", "#ff8c5a", "#5aa9ff", "#ff6fae", "#d7e05a"]
    function tinta(h) { const i = host.indexOf(h); return tinte[(i < 0 ? 0 : i) % tinte.length] }
    function nomeHost(h) { return h || Core.tr("ui.mo_questa_macchina") }
    function coloreGravita(p) { return p <= 3 ? Core.c.critical : p === 4 ? Core.c.maintenance : p >= 7 ? Core.c.dim_text : Core.c.text }

    // da altre sezioni: { host: [...], unita }
    function apriCon(o) {
        if (o.host) host = o.host.slice()
        unita = o.unita || ""
        campoUnita.text = unita
        file = ""; campoFile.text = ""
        apri()
    }
    property bool _pronto: false
    function apri() {
        if (!_pronto) return
        const s = {}
        for (const h of host) s[h] = { state: "connecting", error: "" }
        stati = s
        scelta = null; nota = ""; fermo = false; segue = true; trattenute = 0
        manda({ op: "open", hosts: host, priority: gravita, unit: unita.trim(), since: da, lines: da ? 5000 : 300, file: file.trim(), root: comeRoot })
        ricorda()
    }
    function manda(o) { if (proc.running) proc.write(JSON.stringify(o) + "\n") }
    function mandaFiltro() { manda({ op: "filter", pattern: campoFiltro.text, regex: bRegex.accento, "case": bMaiuscole.accento, exclude: bEscludi.accento }) }

    // --- le scelte dell'ultima volta ---------------------------------------------------
    readonly property string dirStato: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/corewm"
    FileView {
        id: filePref
        path: pag.dirStato + "/monarch-log.json"
        blockLoading: true
        printErrors: false
    }
    function ricorda() {
        Quickshell.execDetached(["mkdir", "-p", dirStato])
        scrivi.restart()
    }
    Timer { id: scrivi; interval: 400; onTriggered: filePref.setText(JSON.stringify({ hosts: pag.host, priority: pag.gravita })) }
    Component.onCompleted: {
        // dalle risorse di un host si passa ai suoi log
        if (Core.host) host = [Core.host]
        else try { const d = JSON.parse(filePref.text()); if (Array.isArray(d.hosts) && d.hosts.length) host = d.hosts.filter(x => typeof x === "string"); if (d.priority >= 0 && d.priority <= 7) gravita = d.priority } catch (e) {}
        // dopo un eventuale apriCon di chi ha aperto la pagina: una volta sola
        Qt.callLater(() => { _pronto = true; proc.running = true })
    }

    // --- il motore -----------------------------------------------------------------------
    Process {
        id: proc
        command: [Core.ctl, "monarch", "logs-serve"]
        stdinEnabled: true
        onStarted: { pag.apri(); if (campoFiltro.text) pag.mandaFiltro() }
        stdout: SplitParser { onRead: r => { let d; try { d = JSON.parse(r) } catch (e) { return } pag.evento(d) } }
        stderr: StdioCollector { onStreamFinished: if (text.trim()) Core.errore = text.trim().replace(/^corewmctl:\s*/, "") }
        onExited: riparti.start()
    }
    Timer { id: riparti; interval: 3000; onTriggered: proc.running = true }
    onVisibleChanged: if (!fermo) manda({ op: visible ? "resume" : "pause" })
    ListModel { id: righe }
    readonly property int massime: 4000
    function evento(d) {
        switch (d.ev) {
        case "lines": {
            if (d.reset) righe.clear()
            const l = d.l.map(v => ({ n: v.n, h: v.h, t: v.t, p: v.p, u: v.u || "", i: v.i || "", pid: v.pid || "", m: v.m, trov: v.x ? JSON.stringify(v.x) : "", cut: !!v.cut }))
            if (l.length) righe.append(l)
            totale = d.total; trovate = d.hits; trattenute = 0
            // si tolgono le più vecchie solo stando in fondo: chi legge più su
            // non deve vedersi scorrere via le righe
            if (segue && righe.count > massime) righe.remove(0, righe.count - massime + 500)
            if (segue) Qt.callLater(lista.positionViewAtEnd)
            break
        }
        case "host": {
            const s = Object.assign({}, stati)
            // «limited» è collegato, con un avviso
            s[d.host] = { state: d.state, error: d.error || "" }
            stati = s
            accesi = Object.keys(s).filter(k => s[k].state === "live" || s[k].state === "limited").length
            break
        }
        case "held": trattenute = d.count - totale; break
        case "filter": erroreFiltro = d.error || ""; break
        case "details": if (scelta && scelta.n === d.n) { const x = Object.assign({}, scelta); x.m = d.m; scelta = x } break
        case "export": nota = d.error ? d.error : Core.tr("ui.mo_log_salvato", d.count, d.path); break
        }
    }
    function pausa(si) { fermo = si; manda({ op: si ? "pause" : "resume" }) }
    function scegli(i) {
        const r = righe.get(i)
        if (!r) return
        lista.currentIndex = i
        scelta = { n: r.n, h: r.h, t: r.t, p: r.p, u: r.u, i: r.i, pid: r.pid, m: r.m }
        if (r.cut) manda({ op: "details", n: r.n })
    }
    function ora(t, giorno) { return Qt.formatDateTime(new Date(t / 1000), giorno ? "yyyy-MM-dd hh:mm:ss.zzz" : "hh:mm:ss") }

    // --- testata -------------------------------------------------------------------------
    component Campo: Rectangle {
        id: cm
        property alias text: inp.text
        property alias input: inp
        property string segnaposto: ""
        property bool sbagliato: false
        signal invio()
        width: 134; height: Core.alto(30)
        color: Core.c.surface
        border.width: 1; border.color: sbagliato ? Core.c.critical : inp.activeFocus ? Core.c.accent : Core.c.inactive_line
        TextInput {
            id: inp
            anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
            verticalAlignment: TextInput.AlignVCenter
            clip: true; selectByMouse: true
            color: Core.c.text; selectionColor: Core.alfa(Core.c.accent, 0.35)
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            Keys.onReturnPressed: cm.invio()
            Keys.onEnterPressed: cm.invio()
            Keys.onPressed: e => { if (e.key === Qt.Key_K && (e.modifiers & Qt.ControlModifier)) { Core.apriVaiA(); e.accepted = true } }
            Text { visible: !inp.text; anchors.verticalCenter: parent.verticalCenter; width: parent.width; elide: Text.ElideRight; text: cm.segnaposto; color: Core.c.dim_text; font: inp.font }
        }
    }
    component Commuta: Pulsante { implicitHeight: Core.alto(30); implicitWidth: 38; dimensione: 12; onPremuto: { accento = !accento; pag.mandaFiltro() } }
    Column {
        id: testa
        width: parent.width
        spacing: 8
        z: 5
        Flow {
            width: parent.width
            spacing: 8
            Pulsante { id: bHost; implicitHeight: Core.alto(30); dimensione: 12; accento: elencoHost.visible; testo: Core.tr("ui.mo_log_host_n", pag.host.length); onPremuto: elencoHost.visible = !elencoHost.visible }
            // finestra stretta: le altre scelte si aprono al bisogno
            Pulsante { visible: pag.stretto; implicitHeight: Core.alto(30); dimensione: 12; accento: pag.aperte; testo: Core.tr("ui.mo_log_opzioni"); onPremuto: pag.aperte = !pag.aperte }
            Tendina {
                visible: pag.opzioni
                width: 136; height: Core.alto(30)
                voci: pag.gravitaVoci
                valore: String(pag.gravita)
                onScelto: v => { pag.gravita = Number(v); pag.apri() }
            }
            Tendina {
                visible: pag.opzioni
                width: 140; height: Core.alto(30)
                voci: [["", "ultime"], ["15 min ago", "15m"], ["1 hour ago", "1h"], ["6 hours ago", "6h"], ["today", "oggi"], ["yesterday", "ieri"], ["7 days ago", "7g"]].map(x => ({ id: x[0], text: Core.tr("ui.mo_log_da_" + x[1]) }))
                valore: pag.da
                enabled: !pag.file
                opacity: enabled ? 1 : 0.5
                onScelto: v => { pag.da = v; pag.apri() }
            }
            Campo { id: campoUnita; visible: pag.opzioni; enabled: !pag.file; opacity: enabled ? 1 : 0.5; segnaposto: Core.tr("ui.mo_log_unita"); onInvio: { pag.unita = text; pag.apri() } }
            Campo { id: campoFile; visible: pag.opzioni; width: Math.min(230, testa.width); segnaposto: Core.tr("ui.mo_log_file"); onInvio: { pag.file = text.trim(); pag.apri() } }
            Interruttore { visible: pag.opzioni; height: Core.alto(30); testo: Core.tr("ui.mo_come_root_sudo"); acceso: pag.comeRoot; onCambiato: v => { pag.comeRoot = v; pag.apri() } }
        }
        Flow {
            width: parent.width
            spacing: 6
            Campo {
                id: campoFiltro
                width: Math.min(testa.width < 760 ? 220 : 360, testa.width)
                segnaposto: Core.tr("ui.mo_log_filtro")
                sbagliato: pag.erroreFiltro !== ""
                input.onTextEdited: tFiltro.restart()
                onInvio: { tFiltro.stop(); pag.mandaFiltro() }
                input.Keys.onEscapePressed: { text = ""; pag.mandaFiltro() }
            }
            Timer { id: tFiltro; interval: 200; onTriggered: pag.mandaFiltro() }
            Commuta { id: bMaiuscole; visible: pag.opzioni; testo: "Aa"; Accessible.name: Core.tr("ui.ed_o_maiuscole") }
            Commuta { id: bRegex; visible: pag.opzioni; testo: ".*"; Accessible.name: Core.tr("ui.ed_o_regex") }
            Commuta { id: bEscludi; visible: pag.opzioni; testo: "≠"; Accessible.name: Core.tr("ui.mo_log_escludi") }
            Pulsante { implicitHeight: Core.alto(30); dimensione: 12; accento: pag.fermo; testo: pag.fermo ? Core.tr("ui.mo_log_riprendi") + (pag.trattenute > 0 ? " (+" + pag.trattenute + ")" : "") : Core.tr("ui.mo_log_pausa"); onPremuto: pag.pausa(!pag.fermo) }
            Pulsante { implicitHeight: Core.alto(30); visible: pag.opzioni; dimensione: 12; contorno: true; testo: Core.tr("ui.mo_log_svuota"); onPremuto: { pag.scelta = null; pag.manda({ op: "clear" }) } }
            Pulsante {
                visible: pag.opzioni
                implicitHeight: Core.alto(30); dimensione: 12; contorno: true; testo: Core.tr("ui.mo_log_salva")
                onPremuto: sceltaFile.apriSalva("", "log-" + Qt.formatDateTime(new Date(), "yyyyMMdd-hhmm") + ".log", Core.tr("ui.mo_log_salva"), p => {
                    if (p) pag.manda({ op: "export", path: p.indexOf("~/") === 0 ? Quickshell.env("HOME") + p.slice(1) : p })
                })
            }
            Testo {
                height: Core.alto(30); verticalAlignment: Text.AlignVCenter
                text: pag.erroreFiltro ? pag.erroreFiltro : pag.nota ? pag.nota : campoFiltro.text ? Core.tr("ui.mo_log_trovate", pag.trovate, pag.totale) : Core.tr("ui.mo_log_righe", pag.totale)
                color: pag.erroreFiltro ? Core.c.critical : Core.c.dim_text
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }
        }
        // gli host: colore, stato, e cosa non va
        Flow {
            width: parent.width
            spacing: 6
            Repeater {
                model: pag.host
                Rectangle {
                    id: gett
                    required property string modelData
                    readonly property var st: pag.stati[modelData] || ({ state: "connecting", error: "" })
                    readonly property bool chiede: st.state === "password" || st.state === "badpassword"
                    readonly property bool male: st.state === "error" || chiede
                    width: Math.min(testa.width, tg.implicitWidth + 40 + (chiede ? bPw.width + 6 : 0)); height: Core.alto(24)
                    color: Core.alfa(male ? Core.c.critical : pag.tinta(modelData), 0.12)
                    border.width: 1; border.color: Core.alfa(male ? Core.c.critical : pag.tinta(modelData), 0.6)
                    Rectangle { x: 7; anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 4; color: gett.male ? Core.c.critical : gett.st.state === "connecting" ? Core.c.dim_text : pag.tinta(gett.modelData) }
                    Testo {
                        id: tg
                        x: 21; anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, gett.width - 40 - (gett.chiede ? bPw.width + 6 : 0)); elide: Text.ElideRight
                        text: pag.nomeHost(gett.modelData) + (gett.st.state === "connecting" ? "…" : gett.st.state === "limited" ? "  ·  " + Core.tr("ui.mo_log_limitato") : gett.male ? "  ·  " + gett.st.error : "")
                        color: gett.st.state === "limited" ? Core.c.maintenance : Core.c.text
                        font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                    }
                    Pulsante {
                        id: bPw
                        visible: gett.chiede
                        anchors { right: xg.left; rightMargin: 4; verticalCenter: parent.verticalCenter }
                        height: Core.alto(18); dimensione: 10; accento: true; testo: Core.tr("ui.mo_log_password")
                        onPremuto: Core.passwordServe(gett.modelData, gett.st.state === "badpassword", x => pag.manda({ op: "password", host: gett.modelData, password: x }), Core.tr("ui.mo_pw_testo_log"))
                    }
                    Text {
                        id: xg
                        anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                        text: "×"; color: ax.containsMouse ? Core.c.critical : Core.c.dim_text; font.pixelSize: Core.px(14, "titles")
                        MouseArea { id: ax; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { pag.host = pag.host.filter(x => x !== gett.modelData); pag.apri() } }
                    }
                }
            }
            // la stessa password (FreeIPA, per dire) per tutti quelli che la chiedono
            Pulsante {
                visible: pag.chiedono.length > 1
                implicitHeight: Core.alto(24); dimensione: 11; accento: true; testo: Core.tr("ui.mo_log_password_tutti", pag.chiedono.length)
                onPremuto: { const l = pag.chiedono.slice(); Core.passwordServe(l.map(pag.nomeHost).join(", "), false, x => { for (const h of l) pag.manda({ op: "password", host: h, password: x }) }, Core.tr("ui.mo_pw_testo_log")) }
            }
        }
    }

    // --- la scelta degli host -----------------------------------------------------------------
    MouseArea { anchors.fill: parent; visible: elencoHost.visible; z: 8; onClicked: elencoHost.visible = false }
    Smussato {
        id: elencoHost
        visible: false
        z: 9
        x: 0; y: bHost.height + 4
        width: Math.min(420, pag.width); height: Math.min(pag.height - y - 10, 460)
        smusso: 8
        riempimento: Core.c.surface; linea: Core.c.accent
        property var scelti: ({})
        onVisibleChanged: {
            if (visible) { const s = {}; for (const h of pag.host) s[h] = true; scelti = s; cercaHost.text = ""; Qt.callLater(() => cercaHost.input.forceActiveFocus()); Core.risincronizza() }
            // all'uscita, se è cambiato qualcosa si riparte
            else { const n = ordinati(); if (n.length && n.join("\n") !== pag.host.join("\n")) { pag.host = n; pag.apri() } }
        }
        function ordinati() { return [""].concat(Core.hostSsh.map(h => h.name)).filter(n => scelti[n]) }
        function metti(l, si) { const s = Object.assign({}, scelti); for (const n of l) { if (si) s[n] = true; else delete s[n] } scelti = s }
        readonly property var voci: {
            const q = cercaHost.text.trim().toLowerCase(), g = {}, r = []
            for (const h of Core.hostSsh) if (!q || h.name.toLowerCase().indexOf(q) >= 0 || (h.group || "").toLowerCase().indexOf(q) >= 0) (g[h.group || ""] = g[h.group || ""] || []).push(h)
            if (!q || pag.nomeHost("").toLowerCase().indexOf(q) >= 0) r.push({ nome: "", testo: pag.nomeHost("") })
            for (const k of Object.keys(g).sort((a, b) => a === "" ? 1 : b === "" ? -1 : a.localeCompare(b))) {
                r.push({ gruppo: g[k].map(h => h.name), testo: k || Core.tr("ui.mo_rex_senza_gruppo") })
                for (const h of g[k]) r.push({ nome: h.name, testo: h.name, colore: h.env_color || (h.environment === "production" ? Core.c.production : ""), ambiente: h.env_label || h.environment || "" })
            }
            return r
        }
        MouseArea { anchors.fill: parent }
        Campo { id: cercaHost; x: 10; y: 10; width: parent.width - 20; segnaposto: Core.tr("ui.mo_log_cerca_host"); onInvio: elencoHost.visible = false; input.Keys.onEscapePressed: elencoHost.visible = false }
        ListView {
            id: lh
            BarraScorrimento {}
            anchors { left: parent.left; right: parent.right; top: cercaHost.bottom; bottom: fatto.top; margins: 10 }
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: elencoHost.voci
            delegate: Rectangle {
                id: vh
                required property var modelData
                readonly property bool eGruppo: !!modelData.gruppo
                readonly property bool si: eGruppo ? modelData.gruppo.every(n => elencoHost.scelti[n]) : !!elencoHost.scelti[modelData.nome]
                width: lh.width; height: Core.alto(26)
                color: avh.containsMouse ? Core.alfa(Core.c.accent, 0.1) : "transparent"
                Rectangle { x: vh.eGruppo ? 4 : 20; anchors.verticalCenter: parent.verticalCenter; width: 12; height: 12; color: vh.si ? Core.c.accent : "transparent"; border.width: 1; border.color: vh.si ? Core.c.accent : Core.c.dim_text }
                Testo {
                    x: vh.eGruppo ? 24 : 40; anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - x - 120; elide: Text.ElideRight
                    text: vh.modelData.testo
                    color: vh.eGruppo ? Core.c.accent : Core.c.text
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                }
                Testo {
                    anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    text: vh.modelData.ambiente || ""; color: vh.modelData.colore || Core.c.dim_text
                    font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                }
                MouseArea { id: avh; anchors.fill: parent; hoverEnabled: true; onClicked: elencoHost.metti(vh.eGruppo ? vh.modelData.gruppo : [vh.modelData.nome], !vh.si) }
            }
        }
        Pulsante { id: fatto; anchors { right: parent.right; bottom: parent.bottom; margins: 10 } implicitHeight: Core.alto(28); dimensione: 12; accento: true; testo: Core.tr("ui.mo_log_mostra"); onPremuto: elencoHost.visible = false }
    }

    // --- le righe --------------------------------------------------------------------------------
    readonly property bool stretto: width < 560
    readonly property bool unSolo: host.length < 2
    ListView {
        id: lista
        BarraScorrimento {}
        anchors { top: testa.bottom; topMargin: 10; left: parent.left; right: parent.right; bottom: dettaglio.visible ? dettaglio.top : parent.bottom; bottomMargin: dettaglio.visible ? 8 : 0 }
        clip: true
        model: righe
        reuseItems: true
        currentIndex: -1
        boundsBehavior: Flickable.StopAtBounds
        // in fondo si segue; appena si sale, no
        onContentYChanged: if (moving || pag._rotella) pag.segue = atYEnd
        onAtYEndChanged: if (atYEnd) pag.segue = true
        onHeightChanged: if (pag.segue) Qt.callLater(positionViewAtEnd)
        WheelHandler {
            acceptedDevices: PointerDevice.AllDevices
            onWheel: ev => {
                pag._rotella = true
                const max = Math.max(lista.originY, lista.originY + lista.contentHeight - lista.height)
                lista.contentY = Math.max(lista.originY, Math.min(max, lista.contentY - (ev.pixelDelta.y || ev.angleDelta.y / 120 * 72)))
                pag.segue = lista.contentY >= max - 2
                pag._rotella = false
            }
        }
        focus: true
        activeFocusOnTab: true
        Keys.onPressed: e => {
            if (e.key === Qt.Key_Escape) { pag.scelta = null; e.accepted = true }
            else if (e.key === Qt.Key_End) { pag.segue = true; positionViewAtEnd(); e.accepted = true }
            else if (e.key === Qt.Key_Home) { pag.segue = false; positionViewAtBeginning(); e.accepted = true }
            else if (e.key === Qt.Key_Down || e.key === Qt.Key_Up) {
                const i = Math.max(0, Math.min(righe.count - 1, (currentIndex < 0 ? righe.count : currentIndex) + (e.key === Qt.Key_Down ? 1 : -1)))
                if (righe.count) { pag.segue = false; pag.scegli(i); positionViewAtIndex(i, ListView.Contain) }
                e.accepted = true
            } else if (e.key === Qt.Key_C && (e.modifiers & Qt.ControlModifier) && pag.scelta) { pag.copia(); e.accepted = true }
            else if (e.key === Qt.Key_Space) { pag.pausa(!pag.fermo); e.accepted = true }
        }
        delegate: Rectangle {
            id: riga
            required property int index
            required property double n
            required property string h
            required property double t
            required property int p
            required property string u
            required property string i
            required property string m
            required property string trov
            width: lista.width; height: Core.alto(20)
            color: pag.scelta && pag.scelta.n === n ? Core.alfa(Core.c.accent, 0.2) : p <= 3 ? Core.alfa(Core.c.critical, 0.08) : ar.containsMouse ? Core.alfa(Core.c.accent, 0.06) : "transparent"
            Rectangle { visible: !pag.unSolo; width: 3; height: parent.height; color: pag.tinta(riga.h) }
            Row {
                x: 8; spacing: 10
                anchors.verticalCenter: parent.verticalCenter
                component Col: Text { elide: Text.ElideRight; textFormat: Text.PlainText; maximumLineCount: 1; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text") }
                Col { id: cOra; width: Core.largo(66); text: pag.ora(riga.t, false); color: Core.c.dim_text }
                Col { id: cHost; visible: !pag.unSolo; width: visible ? Core.largo(pag.stretto ? 70 : 110) : 0; text: pag.nomeHost(riga.h); color: pag.tinta(riga.h) }
                Col { id: cProg; visible: !pag.stretto; width: visible ? Core.largo(120) : 0; text: riga.i; color: Core.c.accent }
                Col {
                    width: lista.width - 30 - cOra.width - (cHost.visible ? cHost.width + 10 : 0) - (cProg.visible ? cProg.width + 10 : 0)
                    textFormat: riga.trov ? Text.StyledText : Text.PlainText
                    text: (pag.stretto && riga.i ? (riga.trov ? pag._esc(riga.i) : riga.i) + ": " : "") + pag.messaggio(riga.m, riga.trov)
                    color: pag.coloreGravita(riga.p)
                }
            }
            MouseArea { id: ar; anchors.fill: parent; hoverEnabled: true; onClicked: { lista.forceActiveFocus(); pag.segue = false; pag.scegli(riga.index) } }
        }
        Testo {
            anchors.centerIn: parent
            visible: righe.count === 0
            width: Math.min(parent.width - 40, 460); wrapMode: Text.Wrap; horizontalAlignment: Text.AlignHCenter
            text: pag.host.length === 0 ? Core.tr("ui.mo_log_nessun_host") : campoFiltro.text && pag.totale > 0 ? Core.tr("ui.mo_log_nessuna") : pag.accesi > 0 ? Core.tr("ui.mo_log_attesa") : pag.host.some(h => pag.stati[h] && pag.stati[h].state === "connecting") ? Core.tr("ui.mo_log_collego") : ""
            color: Core.c.dim_text
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        }
    }
    property bool _rotella: false
    property bool aperte: false        // finestra stretta: le scelte sono mostrate
    readonly property bool opzioni: !stretto || aperte
    function _esc(s) { return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/ /g, "&nbsp;") }
    // una riga sola, con ciò che ha trovato il filtro
    function messaggio(m, x) {
        const una = s => s.replace(/\n/g, "↵").replace(/\t/g, " ")
        if (!x) return una(m)
        let o = "", q = 0
        for (const [a, b] of JSON.parse(x)) {
            if (a < q || b > m.length) continue
            o += _esc(una(m.slice(q, a))) + '<font color="' + Core.c.maintenance + '"><u>' + _esc(una(m.slice(a, b))) + "</u></font>"
            q = b
        }
        return o + _esc(una(m.slice(q)))
    }
    // tornare in fondo
    Pulsante {
        visible: !pag.segue && righe.count > 0
        anchors { right: lista.right; rightMargin: 18; bottom: lista.bottom; bottomMargin: 10 }
        z: 4
        implicitHeight: Core.alto(28); dimensione: 11; accento: true
        testo: "↓ " + Core.tr("ui.mo_log_segui")
        onPremuto: { pag.segue = true; lista.positionViewAtEnd() }
    }

    // --- la riga scelta, tutta --------------------------------------------------------------------
    function copia() {
        const s = scelta
        Quickshell.clipboardText = ora(s.t, true) + " " + nomeHost(s.h) + " " + s.i + (s.pid ? "[" + s.pid + "]" : "") + ": " + s.m
        nota = Core.tr("ui.mo_log_copiata")
        tNota.restart()
    }
    onNotaChanged: if (nota) tNota.restart()
    Timer { id: tNota; interval: 4000; onTriggered: pag.nota = "" }
    Rectangle {
        id: dettaglio
        onHeightChanged: if (visible) Core.risincronizza()
        visible: !!pag.scelta
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Math.min(pag.height * 0.4, barraDett.height + testoDett.contentHeight + 34)
        color: Core.c.surface
        border.width: 1; border.color: Core.c.inactive_line
        Flow {
            id: barraDett
            x: 10; y: 8
            width: parent.width - 20
            spacing: 6
            Testo {
                height: Core.alto(26); verticalAlignment: Text.AlignVCenter; rightPadding: 8
                text: pag.scelta ? pag.ora(pag.scelta.t, true) + "  ·  " + pag.nomeHost(pag.scelta.h) + "  ·  " + pag.gravitaVoci[pag.scelta.p].text + (pag.scelta.i ? "  ·  " + pag.scelta.i + (pag.scelta.pid ? "[" + pag.scelta.pid + "]" : "") : "") + (pag.scelta.u ? "  ·  " + pag.scelta.u : "") : ""
                color: Core.c.accent
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }
            Pulsante { implicitHeight: Core.alto(26); dimensione: 11; testo: Core.tr("ui.mo_log_copia"); onPremuto: pag.copia() }
            Pulsante {
                visible: !!pag.scelta && !!pag.scelta.u && !pag.file
                implicitHeight: Core.alto(26); dimensione: 11; testo: Core.tr("ui.mo_log_solo_unita")
                onPremuto: { pag.unita = pag.scelta.u; campoUnita.text = pag.unita; pag.apri() }
            }
            Pulsante {
                visible: !!pag.scelta && /\.service$/.test(pag.scelta.u)
                implicitHeight: Core.alto(26); dimensione: 11; testo: Core.tr("ui.mo_log_servizio")
                onPremuto: { const s = pag.scelta; Core.scegliHost(s.h); Core.naviga("services", null, { servizio: s.u, utente: false }) }
            }
            Pulsante { implicitHeight: Core.alto(26); implicitWidth: 32; dimensione: 12; testo: "×"; onPremuto: pag.scelta = null }
        }
        Flickable {
            BarraScorrimento {}
            anchors { left: parent.left; right: parent.right; top: barraDett.bottom; bottom: parent.bottom; margins: 10; topMargin: 6 }
            contentHeight: testoDett.contentHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            TextEdit {
                id: testoDett
                width: parent.width
                readOnly: true; selectByMouse: true
                textFormat: TextEdit.PlainText
                wrapMode: TextEdit.Wrap
                text: pag.scelta ? pag.scelta.m : ""
                color: Core.c.text; selectionColor: Core.alfa(Core.c.accent, 0.35)
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
        }
    }
    SceltaFile { id: sceltaFile }
}
