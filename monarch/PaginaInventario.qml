// Monarch — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Inventario degli host. A sinistra i gruppi (filtro) e, se c'è RexDesk, le
// sue connessioni ad albero; al centro la tabella (ricerca, filtri per stato
// e ambiente, ordinamento per colonna, selezione multipla); a destra l'host
// scelto: azioni, modifica dei campi (hosts.local.toml), oppure un host
// nuovo o una connessione di RexDesk (connetti, importa nell'inventario).
// Elimina toglie gli host anche da hosts.toml (copia in hosts.toml.bak),
// dopo una conferma. Tasti nella tabella: frecce (con Maiuscole: estende la
// selezione), Invio connette, Canc elimina, Ctrl+A seleziona tutti, Esc
// toglie la selezione.
import QtQuick
import Quickshell

Item {
    id: pag
    // --- filtri, ordine, selezione -------------------------------------------
    property string filtro: ""
    property string filtroStato: ""        // "", online, down, maintenance, unknown
    property string filtroGruppo: ""       // "", "\u0000" (senza gruppo) o il gruppo
    property string filtroAmbiente: ""
    property string ordine: "name"
    property bool crescente: true
    property var selezione: ({})           // nome → true
    property string ancora: ""             // inizio della selezione con Maiuscole
    property string scelto: ""             // host nel pannello di destra
    property var rexScelto: null           // connessione di RexDesk nel pannello
    property bool nuovo: false             // pannello: nuovo host
    property var daEliminare: []           // conferma aperta se non vuoto
    property var rexAperti: ({})           // gruppi di RexDesk aperti (percorso → true)
    property bool rexChiuso: false         // casella RexDesk ridotta
    readonly property string senzaGruppo: "\u0000"

    readonly property var host: Core.hosts.find(h => h.name === scelto) || null
    readonly property var nomiSelezionati: Object.keys(selezione).filter(n => selezione[n])
    function apriCon(o) { if (o.host) scegli(o.host) }
    readonly property var briciole: nuovo ? [Core.tr("ui.mo_inv_nuovo")] : scelto ? [scelto] : rexScelto ? ["RexDesk", rexScelto.name] : []
    function vaiBriciola(i) { if (i < 0) { scelto = ""; rexScelto = null; nuovo = false } }
    Component.onCompleted: { Core.caricaHost(); Core.controllaHost(); Core.caricaRexDesk() }
    Timer { interval: 30000; running: true; repeat: true; onTriggered: Core.controllaHost() }
    // RexDesk può cambiare mentre si guarda: si rilegge ogni tanto (file piccolo)
    Timer { interval: 20000; running: Core.rexdesk.installed && pag.visible; repeat: true; onTriggered: Core.caricaRexDesk() }

    // --- stato degli host -------------------------------------------------------
    function stato(n) {
        const st = Core.statoHost[n]
        if (!st) return "unknown"
        return st.state === "up" || st.state === "ssh" || st.state === "ping" ? "online" : "down"
    }
    function statoColore(n) {
        const st = Core.statoHost[n]
        return !st ? Core.c.dim_text : st.state === "up" || st.state === "ssh" ? "#39ff88" : st.state === "ping" ? Core.c.accent : Core.c.critical
    }

    // --- elenco filtrato e ordinato ----------------------------------------------
    readonly property var elenco: {
        const q = filtro.trim().toLowerCase()
        const c = t => t && String(t).toLowerCase().indexOf(q) >= 0
        const l = Core.hosts.filter(h => {
            if (q && !(c(h.name) || c(h.address) || c(h.group) || c(h.environment) || c(h.type) || c(h.purpose) || c(h.notes) || c(h.user)))
                return false
            if (filtroGruppo === senzaGruppo ? !!h.group : filtroGruppo && h.group !== filtroGruppo) return false
            if (filtroAmbiente && h.environment !== filtroAmbiente) return false
            if (filtroStato === "maintenance") return !!h.maintenance
            if (filtroStato && stato(h.name) !== filtroStato) return false
            return true
        })
        const k = ordine, verso = crescente ? 1 : -1
        const val = h => k === "state" ? ({ online: 0, down: 1, unknown: 2 }[stato(h.name)] * 100000 + ((Core.statoHost[h.name] || {}).ms || 0))
                       : String((k === "address" ? (h.address || h.url) : h[k]) || "").toLowerCase()
        return l.slice().sort((a, b) => {
            const x = val(a), y = val(b)
            if (x < y) return -verso
            if (x > y) return verso
            return a.name.localeCompare(b.name)
        })
    }
    function contaStato(s) { return Core.hosts.filter(h => s === "maintenance" ? h.maintenance : stato(h.name) === s).length }
    readonly property var gruppiConti: {
        const m = {}
        let senza = 0
        for (const h of Core.hosts) { if (h.group) m[h.group] = (m[h.group] || 0) + 1; else senza++ }
        return { gruppi: Object.keys(m).sort().map(g => ({ nome: g, n: m[g] })), senza: senza }
    }

    // --- selezione ------------------------------------------------------------------
    function scegli(n) {
        nuovo = false; rexScelto = null
        scelto = n
        const s = {}; s[n] = true
        selezione = s
        ancora = n
        const i = elenco.findIndex(h => h.name === n)
        if (i >= 0) lista.positionViewAtIndex(i, ListView.Contain)
    }
    function alterna(n) {
        const s = Object.assign({}, selezione)
        if (s[n]) delete s[n]; else s[n] = true
        selezione = s
        ancora = n
        if (s[n]) { scelto = n; nuovo = false; rexScelto = null }
    }
    function estendiA(n) {
        const i = elenco.findIndex(h => h.name === ancora), j = elenco.findIndex(h => h.name === n)
        if (i < 0 || j < 0) { scegli(n); return }
        const s = {}
        for (let k = Math.min(i, j); k <= Math.max(i, j); k++) s[elenco[k].name] = true
        selezione = s
        scelto = n; nuovo = false; rexScelto = null
    }
    function tutti() {
        const s = {}
        for (const h of elenco) s[h.name] = true
        selezione = s
    }
    function nessuno() { selezione = ({}); ancora = "" }
    function muovi(passo, estendi) {
        if (elenco.length === 0) return
        let i = elenco.findIndex(h => h.name === scelto)
        i = i < 0 ? 0 : Math.max(0, Math.min(elenco.length - 1, i + passo))
        if (estendi) estendiA(elenco[i].name); else scegli(elenco[i].name)
        lista.positionViewAtIndex(i, ListView.Contain)
    }
    function connetti(h) {
        if (!h) return
        Core.esegui(h.protocol && h.protocol !== "ssh" && h.url ? ["open", h.url] : ["ssh", h.name])
    }
    function chiediElimina(nomi) { if (nomi.length) daEliminare = nomi.slice() }
    function manutenzione(nomi, si) {
        const l = nomi.slice()
        const passo = () => {
            if (!l.length) { Core.caricaHost(); return }
            Core.esegui(["host-set", l.shift(), "maintenance", si ? "on" : "off"], () => passo())
        }
        passo()
    }

    // --- campi modificabili: chiave, testo, sezione ------------------------------------
    readonly property var campi: [
        ["address", "ui.mo_h_indirizzo", "conn"], ["user", "ui.mo_h_utente", "conn"], ["port", "ui.mo_h_porta", "conn"],
        ["protocol", "ui.mo_h_protocollo", "conn"], ["key", "ui.mo_h_chiave", "conn"], ["jump", "ui.mo_h_jump", "conn"],
        ["group", "ui.mo_h_gruppo", "class"], ["environment", "ui.mo_h_ambiente", "class"], ["type", "ui.mo_h_tipo", "class"],
        ["purpose", "ui.mo_h_scopo", "class"], ["notes", "ui.mo_h_note", "notes"]
    ]
    function valore(h, k) {
        if (!h) return ""
        const v = h[k]
        return v === undefined || v === null || v === 0 ? "" : String(v)
    }
    property int giroModifiche: 0
    readonly property bool modificato: {
        giroModifiche
        if (!host || nuovo) return false
        for (let i = 0; i < campi.length; i++) {
            const it = editor.itemAt(i)
            if (it && it.testo.trim() !== valore(host, campi[i][0])) return true
        }
        return false
    }
    function salva() {
        if (nuovo) { crea(); return }
        if (!host) return
        const coppie = []
        for (let i = 0; i < campi.length; i++) {
            const k = campi[i][0], v = editor.itemAt(i).testo.trim()
            if (v !== valore(host, k)) coppie.push(k + "=" + v)
        }
        if (coppie.length) Core.esegui(["host-set", host.name].concat(coppie), () => Core.caricaHost())
    }
    function annulla() {
        for (let i = 0; i < campi.length; i++) editor.itemAt(i).testo = valore(nuovo ? null : host, campi[i][0])
        giroModifiche++
    }
    readonly property bool nomeValido: /^[A-Za-z0-9][A-Za-z0-9.-]*$/.test(nomeNuovo.testo.trim())
                                       && !Core.hosts.some(h => h.name.toLowerCase() === nomeNuovo.testo.trim().toLowerCase())
    function apriNuovo() {
        scelto = ""; rexScelto = null; nessuno()
        nuovo = true
        nomeNuovo.testo = ""
        for (let i = 0; i < campi.length; i++) editor.itemAt(i).testo = ""
        Qt.callLater(() => nomeNuovo.input.forceActiveFocus())
    }
    function crea() {
        const n = nomeNuovo.testo.trim()
        if (!nomeValido) return
        const coppie = []
        for (let i = 0; i < campi.length; i++) {
            const v = editor.itemAt(i).testo.trim()
            if (v) coppie.push(campi[i][0] + "=" + v)
        }
        if (!coppie.some(c => c.indexOf("address=") === 0)) coppie.unshift("address=" + n)
        Core.esegui(["host-set", n].concat(coppie), c => {
            if (c !== 0) return
            Core.caricaHost()
            pag.nuovo = false
            Qt.callLater(() => pag.scegli(n))
        })
    }

    // --- RexDesk ---------------------------------------------------------------------
    // righe dell'albero: gruppi aperti con i loro figli; con la ricerca, le
    // connessioni che corrispondono, con il percorso
    readonly property var rexRighe: {
        const r = []
        const rd = Core.rexdesk
        if (!rd || !rd.installed) return r
        const q = filtro.trim().toLowerCase()
        const c = t => t && String(t).toLowerCase().indexOf(q) >= 0
        const corrisponde = s => c(s.name) || c(s.host) || c(s.user) || c(s.description) || (s.tags || []).some(c)
        if (q) {
            const giro = (n) => {
                for (const s of n.servers) if (corrisponde(s)) r.push({ tipo: "s", s: s, livello: 0, percorso: n.path })
                for (const f of n.children) giro(f)
            }
            for (const n of rd.groups) giro(n)
            for (const s of rd.ungrouped) if (corrisponde(s)) r.push({ tipo: "s", s: s, livello: 0, percorso: "" })
            return r
        }
        const giro = (n, liv) => {
            const aperto = !!rexAperti[n.path]
            r.push({ tipo: "g", n: n, livello: liv, aperto: aperto })
            if (!aperto) return
            for (const f of n.children) giro(f, liv + 1)
            for (const s of n.servers) r.push({ tipo: "s", s: s, livello: liv + 1 })
        }
        for (const n of rd.groups) giro(n, 0)
        if (rd.ungrouped.length) {
            const aperto = !!rexAperti["\u0000"]
            r.push({ tipo: "g", n: { name: Core.tr("ui.mo_rex_senza_gruppo"), path: "\u0000", count: rd.ungrouped.length }, livello: 0, aperto: aperto })
            if (aperto) for (const s of rd.ungrouped) r.push({ tipo: "s", s: s, livello: 1 })
        }
        return r
    }
    function apriRex(p) { const a = Object.assign({}, rexAperti); if (a[p]) delete a[p]; else a[p] = true; rexAperti = a }
    function scegliRex(s) { scelto = ""; nuovo = false; nessuno(); rexScelto = s }
    // la connessione è già nell'inventario? (per nome o per indirizzo)
    readonly property var rexNoto: rexScelto ? (Core.hosts.find(h => h.name === rexScelto.name || (h.address && h.address === rexScelto.host)) || null) : null
    function rexNome(s) {
        const n = String(s.name || "").trim().replace(/\s+/g, "-")
        return /^[A-Za-z0-9][A-Za-z0-9.-]*$/.test(n) ? n : s.host
    }
    function rexConnetti(s) {
        if (s.protocol === "ssh") {
            const a = ["term", "ssh"]
            if (s.port && s.port !== 22) a.push("-p", String(s.port))
            if (s.jump) a.push("-J", s.jump)
            if (s.key) a.push("-i", s.key)
            a.push((s.user ? s.user + "@" : "") + s.host)
            Core.esegui(a)
        } else if (s.protocol === "sftp") {
            Core.esegui(["open", "sftp://" + (s.user ? s.user + "@" : "") + s.host + (s.port && s.port !== 22 ? ":" + s.port : "")])
        } else Core.apriRexDesk()
    }
    function rexImporta(s) {
        const n = rexNome(s)
        const a = ["host-set", n, "address=" + s.host]
        if (s.user) a.push("user=" + s.user)
        if (s.port && s.port !== ({ ssh: 22, sftp: 22, ftp: 21 }[s.protocol] || 0)) a.push("port=" + s.port)
        if (["ssh", "sftp", "ftp"].indexOf(s.protocol) >= 0 && s.protocol !== "ssh") a.push("protocol=" + s.protocol)
        if (s.group) a.push("group=" + s.group)
        if (s.jump && !/\s/.test(s.jump)) a.push("jump=" + s.jump)
        if (s.key && !/\s/.test(s.key)) a.push("key=" + s.key)
        if (s.description) a.push("notes=" + s.description)
        Core.esegui(a, c => { if (c === 0) { Core.caricaHost(); Qt.callLater(() => pag.scegli(n)) } })
    }

    // =============================== barra in alto ===================================
    Flow {
        id: testa
        width: parent.width
        spacing: 8
        Smussato {
            width: Math.min(260, testa.width); height: 30; smusso: 6
            riempimento: Core.c.surface
            linea: campo.activeFocus ? Core.c.accent : Core.c.inactive_line
            TextInput {
                id: campo
                anchors { fill: parent; leftMargin: 10; rightMargin: 26 }
                verticalAlignment: TextInput.AlignVCenter
                color: Core.c.text
                font.family: Core.fontMono; font.pixelSize: 12
                clip: true
                onTextChanged: pag.filtro = text
                Keys.onDownPressed: { lista.forceActiveFocus(); pag.muovi(1, false) }
                Keys.onEscapePressed: text = ""
                Text { visible: !parent.text; anchors.verticalCenter: parent.verticalCenter; text: Core.tr("ui.host_cerca"); color: Core.c.dim_text; font: parent.font }
            }
            Text {
                visible: campo.text !== ""
                anchors { right: parent.right; rightMargin: 9; verticalCenter: parent.verticalCenter }
                text: "✕"; color: Core.c.dim_text; font.pixelSize: 12
                MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: campo.text = "" }
            }
        }
        // filtro per stato: pastiglie con il conteggio
        Repeater {
            model: [["", "ui.mo_inv_tutti"], ["online", "ui.mo_inv_online"], ["down", "ui.mo_inv_giu"],
                    ["maintenance", "ui.mo_inv_manutenzione"], ["unknown", "ui.mo_inv_ignoti"]]
            Pulsante {
                required property var modelData
                implicitHeight: 30; dimensione: 11
                contorno: pag.filtroStato !== modelData[0]
                accento: pag.filtroStato === modelData[0]
                colore: modelData[0] === "down" ? Core.c.critical : modelData[0] === "maintenance" ? Core.c.maintenance : Core.c.accent
                testo: Core.tr(modelData[1]) + " " + (modelData[0] ? pag.contaStato(modelData[0]) : Core.hosts.length)
                onPremuto: pag.filtroStato = modelData[0]
            }
        }
        Tendina {
            width: 170
            latoIcona: 0
            valore: pag.filtroAmbiente
            voci: [{ id: "", text: Core.tr("ui.mo_inv_ambienti") }].concat(Core.ambienti.map(a => ({ id: a, text: a })))
            onScelto: v => pag.filtroAmbiente = v
        }
        Pulsante { implicitHeight: 30; dimensione: 11; contorno: true; testo: Core.tr("ui.mo_controlla"); onPremuto: Core.controllaHost() }
        Pulsante { implicitHeight: 30; dimensione: 11; accento: pag.nuovo; testo: "+ " + Core.tr("ui.mo_inv_nuovo"); onPremuto: pag.apriNuovo() }
    }

    // ============================ colonna di sinistra ================================
    readonly property real largS: Math.min(250, width * 0.2)
    readonly property real largD: Math.min(380, Math.max(300, width * 0.3))
    Column {
        id: sinistra
        anchors { top: testa.bottom; topMargin: 12; left: parent.left; bottom: parent.bottom }
        width: pag.largS
        spacing: 10

        // --- gruppi -----------------------------------------------------------------
        Smussato {
            id: boxGruppi
            width: parent.width
            height: Core.rexdesk.installed ? Math.min(colGruppi.implicitHeight + 16, sinistra.height * 0.4) : sinistra.height
            riempimento: Core.alfa(Core.c.surface, 0.6)
            smusso: 8
            Flickable {
                anchors { fill: parent; margins: 8 }
                contentHeight: colGruppi.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Column {
                    id: colGruppi
                    width: parent.width
                    spacing: 1
                    Text {
                        text: Core.tr("ui.mo_h_gruppo").toUpperCase() + "  ·  " + Core.gruppi.length
                        color: Core.c.dim_text; bottomPadding: 4
                        font.family: Core.fontTitoli; font.pixelSize: 10; font.letterSpacing: 2
                    }
                    Repeater {
                        model: [{ nome: "", n: Core.hosts.length, testo: Core.tr("ui.mo_inv_tutti") }]
                            .concat(pag.gruppiConti.gruppi.map(g => ({ nome: g.nome, n: g.n, testo: g.nome })))
                            .concat(pag.gruppiConti.senza ? [{ nome: pag.senzaGruppo, n: pag.gruppiConti.senza, testo: Core.tr("ui.mo_inv_senza_gruppo") }] : [])
                        Rectangle {
                            required property var modelData
                            width: colGruppi.width; height: 24
                            readonly property bool attivo: pag.filtroGruppo === modelData.nome
                            color: attivo ? Core.alfa(Core.c.accent, 0.2) : areaG.containsMouse ? Core.alfa(Core.c.accent, 0.07) : "transparent"
                            Text {
                                x: 6; width: parent.width - 44; anchors.verticalCenter: parent.verticalCenter
                                elide: Text.ElideRight
                                text: parent.modelData.testo
                                color: parent.attivo ? Core.c.accent : Core.c.text
                                font.family: Core.fontMono; font.pixelSize: 12
                                font.italic: parent.modelData.nome === pag.senzaGruppo
                            }
                            Text {
                                anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                                text: parent.modelData.n
                                color: Core.c.dim_text
                                font.family: Core.fontMono; font.pixelSize: 11
                            }
                            MouseArea { id: areaG; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pag.filtroGruppo = parent.modelData.nome }
                        }
                    }
                }
            }
        }

        // --- RexDesk: connessioni ad albero --------------------------------------------
        Smussato {
            id: boxRex
            visible: Core.rexdesk.installed
            width: parent.width
            height: sinistra.height - boxGruppi.height - sinistra.spacing
            riempimento: Core.alfa(Core.c.surface, 0.6)
            linea: Core.alfa(Core.c.accent, 0.5)
            smusso: 8
            Item {
                id: testaRex
                x: 8; y: 6
                width: parent.width - 16; height: 24
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "REXDESK  ·  " + (Core.rexdesk.total || 0)
                    color: Core.c.accent
                    font.family: Core.fontTitoli; font.pixelSize: 11; font.bold: true; font.letterSpacing: 2
                }
                Row {
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: 4
                    Pulsante {
                        implicitHeight: 22; dimensione: 10; contorno: true
                        testo: Core.tr(Object.keys(pag.rexAperti).length ? "ui.mo_rex_chiudi_tutti" : "ui.mo_rex_apri_tutti")
                        onPremuto: {
                            if (Object.keys(pag.rexAperti).length) { pag.rexAperti = ({}); return }
                            const a = {}
                            const giro = n => { a[n.path] = true; n.children.forEach(giro) }
                            Core.rexdesk.groups.forEach(giro)
                            a["\u0000"] = true
                            pag.rexAperti = a
                        }
                    }
                    Pulsante {
                        visible: !!Core.rexdesk.binary
                        implicitHeight: 22; dimensione: 10; contorno: true
                        testo: Core.tr("ui.mo_rex_apri")
                        onPremuto: Core.apriRexDesk()
                    }
                }
            }
            Text {
                visible: (Core.rexdesk.total || 0) === 0
                x: 10; y: testaRex.y + testaRex.height + 8
                width: parent.width - 20; wrapMode: Text.Wrap
                text: Core.rexdesk.error ? Core.rexdesk.error : Core.tr("ui.mo_rex_vuoto")
                color: Core.c.dim_text
                font.family: Core.fontMono; font.pixelSize: 11
            }
            ListView {
                id: alberoRex
                anchors { left: parent.left; right: parent.right; top: testaRex.bottom; bottom: parent.bottom; margins: 8; topMargin: 4 }
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: pag.rexRighe
                delegate: Rectangle {
                    id: rr
                    required property var modelData
                    width: alberoRex.width; height: 23
                    readonly property bool gruppo: modelData.tipo === "g"
                    readonly property bool attivo: !gruppo && pag.rexScelto && pag.rexScelto.id === modelData.s.id
                    color: attivo ? Core.alfa(Core.c.accent, 0.2) : areaR.containsMouse ? Core.alfa(Core.c.accent, 0.07) : "transparent"
                    Text {
                        id: freccia
                        x: 4 + rr.modelData.livello * 12
                        width: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: rr.gruppo ? (rr.modelData.aperto ? "▾" : "▸") : ""
                        color: Core.c.accent
                        font.pixelSize: 11
                    }
                    Rectangle {
                        visible: !rr.gruppo
                        x: freccia.x + 2; anchors.verticalCenter: parent.verticalCenter
                        width: 6; height: 6; radius: 3
                        color: rr.gruppo ? "transparent" : (rr.modelData.s.color || Core.c.dim_text)
                        opacity: !rr.gruppo && rr.modelData.s.disabled ? 0.3 : 1
                    }
                    Text {
                        x: freccia.x + 14
                        width: parent.width - x - (conto.visible ? conto.width + 8 : 4)
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideRight
                        text: rr.gruppo ? rr.modelData.n.name
                              : (rr.modelData.s.favorite ? "★ " : "") + rr.modelData.s.name + (rr.modelData.percorso ? "  · " + rr.modelData.percorso : "")
                        color: rr.gruppo ? Core.c.text : rr.modelData.s.disabled ? Core.c.dim_text : (rr.attivo ? Core.c.accent : Core.c.text)
                        font.family: rr.gruppo ? Core.fontTitoli : Core.fontMono
                        font.pixelSize: rr.gruppo ? 11 : 12
                        font.bold: rr.gruppo
                        font.italic: rr.gruppo && rr.modelData.n.path === "\u0000"
                    }
                    Text {
                        id: conto
                        anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                        text: rr.gruppo ? rr.modelData.n.count : (rr.modelData.s.protocol !== "ssh" ? rr.modelData.s.protocol.toUpperCase() : "")
                        visible: text !== ""
                        color: Core.c.dim_text
                        font.family: Core.fontMono; font.pixelSize: 10
                    }
                    MouseArea {
                        id: areaR
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: rr.gruppo ? pag.apriRex(rr.modelData.n.path) : pag.scegliRex(rr.modelData.s)
                        onDoubleClicked: if (!rr.gruppo) pag.rexConnetti(rr.modelData.s)
                    }
                }
            }
        }
    }

    // ================================ tabella =========================================
    Item {
        id: centro
        anchors { top: testa.bottom; topMargin: 12; left: sinistra.right; leftMargin: 14; right: destra.left; rightMargin: 14; bottom: parent.bottom }

        // azioni sulla selezione multipla
        Smussato {
            id: barraSel
            visible: pag.nomiSelezionati.length > 1
            width: parent.width; height: visible ? 36 : 0
            riempimento: Core.alfa(Core.c.accent, 0.1)
            linea: Core.alfa(Core.c.accent, 0.6)
            smusso: 6
            Row {
                anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                spacing: 6
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Core.tr("ui.mo_inv_selezionati", pag.nomiSelezionati.length)
                    color: Core.c.accent; rightPadding: 6
                    font.family: Core.fontTitoli; font.pixelSize: 12; font.bold: true
                }
                Pulsante { implicitHeight: 26; dimensione: 10; contorno: true; colore: Core.c.maintenance; testo: Core.tr("ui.mo_inv_manut_si"); onPremuto: pag.manutenzione(pag.nomiSelezionati, true) }
                Pulsante { implicitHeight: 26; dimensione: 10; contorno: true; testo: Core.tr("ui.mo_inv_manut_no"); onPremuto: pag.manutenzione(pag.nomiSelezionati, false) }
                Pulsante { implicitHeight: 26; dimensione: 10; contorno: true; colore: Core.c.critical; testo: Core.tr("ui.mo_inv_elimina"); onPremuto: pag.chiediElimina(pag.nomiSelezionati) }
                Pulsante { implicitHeight: 26; dimensione: 10; contorno: true; testo: Core.tr("ui.mo_inv_deseleziona"); onPremuto: pag.nessuno() }
            }
        }

        // colonne: chiave, testo, frazione della larghezza
        readonly property var colonne: [["state", "ui.mo_inv_stato", 0.1], ["name", "ui.mo_h_nome", 0.24], ["group", "ui.mo_h_gruppo", 0.17],
                                         ["environment", "ui.mo_h_ambiente", 0.13], ["address", "ui.mo_h_indirizzo", 0.24], ["type", "ui.mo_h_tipo", 0.12]]
        readonly property real largC: width - 34
        Rectangle {
            id: intest
            anchors { top: barraSel.bottom; topMargin: barraSel.visible ? 8 : 0 }
            width: parent.width; height: 28
            color: Core.alfa(Core.c.surface, 0.7)
            // seleziona tutti / nessuno
            Rectangle {
                x: 8; anchors.verticalCenter: parent.verticalCenter
                width: 14; height: 14
                readonly property bool tuttiSel: pag.elenco.length > 0 && pag.elenco.every(h => pag.selezione[h.name])
                color: tuttiSel ? Core.c.accent : "transparent"
                border.width: 1; border.color: pag.nomiSelezionati.length ? Core.c.accent : Core.c.inactive_line
                Rectangle { visible: !parent.tuttiSel && pag.nomiSelezionati.length > 0; anchors.centerIn: parent; width: 6; height: 2; color: Core.c.accent }
                MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: parent.tuttiSel ? pag.nessuno() : pag.tutti() }
            }
            Row {
                x: 30
                height: parent.height
                Repeater {
                    model: centro.colonne
                    Item {
                        required property var modelData
                        width: centro.largC * modelData[2]; height: intest.height
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 4; elide: Text.ElideRight
                            text: Core.tr(parent.modelData[1]).toUpperCase() + (pag.ordine === parent.modelData[0] ? (pag.crescente ? "  ▴" : "  ▾") : "")
                            color: pag.ordine === parent.modelData[0] ? Core.c.accent : Core.c.dim_text
                            font.family: Core.fontTitoli; font.pixelSize: 10; font.letterSpacing: 2
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (pag.ordine === parent.modelData[0]) pag.crescente = !pag.crescente
                                else { pag.ordine = parent.modelData[0]; pag.crescente = true }
                            }
                        }
                    }
                }
            }
        }
        ListView {
            id: lista
            anchors { top: intest.bottom; topMargin: 2; left: parent.left; right: parent.right; bottom: piede.top; bottomMargin: 4 }
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: pag.elenco
            focus: true
            activeFocusOnTab: true
            Keys.onPressed: (e) => {
                const maiusc = e.modifiers & Qt.ShiftModifier, ctrl = e.modifiers & Qt.ControlModifier
                if (e.key === Qt.Key_Down) { pag.muovi(1, maiusc); e.accepted = true }
                else if (e.key === Qt.Key_Up) { pag.muovi(-1, maiusc); e.accepted = true }
                else if (e.key === Qt.Key_PageDown) { pag.muovi(10, maiusc); e.accepted = true }
                else if (e.key === Qt.Key_PageUp) { pag.muovi(-10, maiusc); e.accepted = true }
                else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { pag.connetti(pag.host); e.accepted = true }
                else if (e.key === Qt.Key_Delete) { pag.chiediElimina(pag.nomiSelezionati.length ? pag.nomiSelezionati : (pag.scelto ? [pag.scelto] : [])); e.accepted = true }
                else if (ctrl && e.key === Qt.Key_A) { pag.tutti(); e.accepted = true }
                else if (e.key === Qt.Key_Escape) { pag.nessuno(); e.accepted = true }
            }
            delegate: Rectangle {
                id: riga
                required property var modelData
                required property int index
                width: lista.width; height: 30
                readonly property bool sel: !!pag.selezione[modelData.name]
                color: sel ? Core.alfa(Core.c.accent, pag.scelto === modelData.name ? 0.24 : 0.14)
                     : areaRiga.containsMouse ? Core.alfa(Core.c.accent, 0.06)
                     : (index % 2 ? Core.alfa(Core.c.surface, 0.45) : "transparent")
                // la riga del pannello, con la tastiera nella tabella
                Rectangle {
                    visible: pag.scelto === riga.modelData.name && lista.activeFocus
                    anchors.fill: parent
                    color: "transparent"
                    border.width: 1; border.color: Core.alfa(Core.c.accent, 0.7)
                }
                Rectangle {
                    x: 8; anchors.verticalCenter: parent.verticalCenter
                    width: 14; height: 14
                    color: riga.sel ? Core.c.accent : "transparent"
                    border.width: 1; border.color: riga.sel ? Core.c.accent : Core.c.inactive_line
                    Text { anchors.centerIn: parent; visible: riga.sel; text: "✓"; color: Core.c.background; font.pixelSize: 10; font.bold: true }
                    MouseArea { anchors.fill: parent; anchors.margins: -5; cursorShape: Qt.PointingHandCursor; onClicked: { lista.forceActiveFocus(); pag.alterna(riga.modelData.name) } }
                }
                Row {
                    x: 30
                    height: parent.height
                    // stato: pallino e millisecondi
                    Item {
                        width: centro.largC * 0.1; height: parent.height
                        readonly property var st: Core.statoHost[riga.modelData.name]
                        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 9; height: 9; radius: 4.5; color: pag.statoColore(riga.modelData.name) }
                        Text {
                            x: 15; anchors.verticalCenter: parent.verticalCenter
                            text: parent.st ? (pag.stato(riga.modelData.name) === "online" ? parent.st.ms + " ms" : "—") : ""
                            color: Core.c.dim_text; font.family: Core.fontMono; font.pixelSize: 10
                        }
                    }
                    Text {
                        width: centro.largC * 0.24; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                        text: riga.modelData.name + (riga.modelData.maintenance ? "  ⚠" : "")
                        color: riga.modelData.maintenance ? Core.c.maintenance : Core.c.text
                        font.family: Core.fontMono; font.pixelSize: 12; font.bold: pag.scelto === riga.modelData.name
                    }
                    Text { width: centro.largC * 0.17; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: riga.modelData.group || "—"; color: Core.c.dim_text; font.family: Core.fontMono; font.pixelSize: 11 }
                    Text { width: centro.largC * 0.13; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: riga.modelData.environment || "—"; color: riga.modelData.color || Core.c.dim_text; font.family: Core.fontMono; font.pixelSize: 11 }
                    Text {
                        width: centro.largC * 0.24; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideLeft
                        text: (riga.modelData.user ? riga.modelData.user + "@" : "") + (riga.modelData.address || riga.modelData.url || "") + (riga.modelData.port ? ":" + riga.modelData.port : "")
                        color: Core.c.dim_text; font.family: Core.fontMono; font.pixelSize: 11
                    }
                    Text { width: centro.largC * 0.12; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: riga.modelData.type || ""; color: Core.c.dim_text; font.family: Core.fontMono; font.pixelSize: 11 }
                }
                MouseArea {
                    id: areaRiga
                    anchors { fill: parent; leftMargin: 28 }
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton
                    onClicked: (m) => {
                        lista.forceActiveFocus()
                        if (m.modifiers & Qt.ControlModifier) pag.alterna(riga.modelData.name)
                        else if (m.modifiers & Qt.ShiftModifier) pag.estendiA(riga.modelData.name)
                        else pag.scegli(riga.modelData.name)
                    }
                    onDoubleClicked: pag.connetti(riga.modelData)
                }
            }
            Text {
                visible: pag.elenco.length === 0
                anchors.centerIn: parent
                width: parent.width - 40; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                text: Core.hosts.length ? Core.tr("ui.mo_inv_nessun_risultato") : Core.tr("ui.mo_inv_vuoto")
                color: Core.c.dim_text
                font.family: Core.fontMono; font.pixelSize: 12
            }
        }
        Text {
            id: piede
            anchors { left: parent.left; bottom: parent.bottom }
            text: Core.tr("ui.mo_inv_piede", pag.elenco.length, Core.hosts.length, pag.contaStato("online"), pag.contaStato("down"))
            color: Core.c.dim_text
            font.family: Core.fontMono; font.pixelSize: 10
        }
    }

    // ============================ pannello di destra =================================
    component Sezione: Text {
        color: Core.c.dim_text
        topPadding: 6
        font.family: Core.fontTitoli; font.pixelSize: 10; font.letterSpacing: 2
    }
    component Riga: Row {
        property string chiave: ""
        property string valore: ""
        visible: valore !== ""
        spacing: 8
        Text { width: 90; text: parent.chiave; color: Core.c.dim_text; font.family: Core.fontMono; font.pixelSize: 11 }
        Testo { width: destra.width - 110; text: parent.valore; color: Core.c.text; wrapMode: Text.Wrap; font.family: Core.fontMono; font.pixelSize: 11 }
    }
    Item {
        id: destra
        anchors { top: testa.bottom; topMargin: 12; right: parent.right; bottom: parent.bottom }
        width: pag.largD

        // nessuna scelta: un aiuto
        Text {
            visible: !pag.host && !pag.nuovo && !pag.rexScelto
            anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 40 }
            horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
            text: Core.tr("ui.mo_inv_aiuto")
            color: Core.c.dim_text; lineHeight: 1.3
            font.family: Core.fontMono; font.pixelSize: 11
        }

        // --- host o nuovo host --------------------------------------------------------
        Flickable {
            anchors.fill: parent
            visible: !!pag.host || pag.nuovo
            contentHeight: dett.height + 20
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: dett
                width: parent.width - 8
                spacing: 6
                Row {
                    spacing: 10
                    Rectangle {
                        visible: !pag.nuovo
                        anchors.verticalCenter: parent.verticalCenter
                        width: 12; height: 12; radius: 6
                        color: pag.host ? pag.statoColore(pag.host.name) : "transparent"
                    }
                    Testo {
                        text: pag.nuovo ? Core.tr("ui.mo_inv_nuovo") : (pag.host ? pag.host.name : "")
                        color: Core.c.accent
                        font.family: Core.fontTitoli; font.pixelSize: 17; font.bold: true
                    }
                }
                Text {
                    visible: !pag.nuovo
                    readonly property var st: pag.host ? Core.statoHost[pag.host.name] : null
                    text: (st ? Core.tr("ui.mo_h_stato", st.state, st.ms) : Core.tr("ui.mo_h_stato_ignoto"))
                          + (pag.host ? "  ·  " + Core.tr("ui.mo_inv_origine_" + (pag.host.origin || "local")) : "")
                    color: pag.host ? pag.statoColore(pag.host.name) : Core.c.dim_text
                    font.family: Core.fontMono; font.pixelSize: 11
                }
                // azioni sull'host
                Flow {
                    visible: !pag.nuovo
                    width: parent.width
                    spacing: 6
                    topPadding: 4
                    Pulsante { implicitHeight: 28; dimensione: 11; accento: true; testo: Core.tr("ui.mo_connetti"); onPremuto: pag.connetti(pag.host) }
                    Pulsante { implicitHeight: 28; dimensione: 11; contorno: true; testo: Core.tr("ui.host_sftp"); onPremuto: Core.esegui(["sftp", pag.host.name]) }
                    Pulsante {
                        visible: Core.morrigan !== ""
                        implicitHeight: 28; dimensione: 11; contorno: true
                        testo: Core.tr("ui.mo_scansiona")
                        onPremuto: Core.apriMorrigan(["--scan", pag.host.name])
                    }
                    Pulsante {
                        implicitHeight: 28; dimensione: 11
                        colore: Core.c.maintenance
                        contorno: !(pag.host && pag.host.maintenance)
                        accento: !!pag.host && pag.host.maintenance
                        testo: Core.tr("ui.mo_inv_manutenzione")
                        onPremuto: pag.manutenzione([pag.host.name], !pag.host.maintenance)
                    }
                    Pulsante {
                        implicitHeight: 28; dimensione: 11; contorno: true
                        colore: Core.c.critical
                        testo: Core.tr("ui.mo_inv_elimina")
                        onPremuto: pag.chiediElimina([pag.host.name])
                    }
                }
                CampoTesto {
                    id: nomeNuovo
                    visible: pag.nuovo
                    width: dett.width
                    etichetta: Core.tr("ui.mo_h_nome")
                    aiuto: testo.trim() && !pag.nomeValido ? Core.tr("ui.mo_inv_nome_non_valido") : Core.tr("ui.mo_inv_nome_aiuto")
                    onInvio: pag.crea()
                }
                Repeater {
                    id: editor
                    model: pag.campi
                    Column {
                        required property var modelData
                        required property int index
                        property alias testo: campoH.testo
                        width: dett.width
                        spacing: 4
                        Sezione {
                            visible: index === 0 || pag.campi[index - 1][2] !== modelData[2]
                            text: Core.tr("ui.mo_inv_sez_" + modelData[2]).toUpperCase()
                        }
                        CampoTesto {
                            id: campoH
                            width: parent.width
                            etichetta: Core.tr(modelData[1])
                            // il valore dell'host scelto (anche dopo una modifica a mano)
                            readonly property string sorgente: pag.nuovo ? "" : pag.valore(pag.host, modelData[0])
                            onSorgenteChanged: { testo = sorgente; pag.giroModifiche++ }
                            Component.onCompleted: testo = sorgente
                            onModificato: pag.giroModifiche++
                            onInvio: pag.salva()
                        }
                    }
                }
                Row {
                    spacing: 8
                    topPadding: 6
                    Pulsante {
                        implicitHeight: 30; dimensione: 12
                        accento: pag.nuovo ? pag.nomeValido : pag.modificato
                        opacity: accento ? 1 : 0.5
                        testo: Core.tr(pag.nuovo ? "ui.mo_inv_crea" : "ui.mo_salva")
                        onPremuto: if (accento) pag.salva()
                    }
                    Pulsante {
                        visible: pag.nuovo || pag.modificato
                        implicitHeight: 30; dimensione: 12; contorno: true
                        testo: Core.tr("ui.annulla")
                        onPremuto: pag.nuovo ? (pag.nuovo = false) : pag.annulla()
                    }
                }
                Text {
                    visible: !pag.nuovo
                    width: parent.width; wrapMode: Text.Wrap
                    text: pag.host ? Core.tr("ui.mo_h_origine", pag.host.origin || "—") : ""
                    color: Core.c.dim_text
                    font.family: Core.fontMono; font.pixelSize: 10
                }
            }
        }

        // --- connessione di RexDesk -----------------------------------------------------
        Flickable {
            anchors.fill: parent
            visible: !!pag.rexScelto && !pag.nuovo
            contentHeight: rexDett.height + 20
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: rexDett
                readonly property var s: pag.rexScelto || ({})
                width: parent.width - 8
                spacing: 6
                Text {
                    text: "REXDESK"
                    color: Core.c.dim_text
                    font.family: Core.fontTitoli; font.pixelSize: 10; font.letterSpacing: 3
                }
                Testo {
                    width: parent.width; wrapMode: Text.Wrap
                    text: (rexDett.s.favorite ? "★ " : "") + (rexDett.s.name || "")
                    color: rexDett.s.color || Core.c.accent
                    font.family: Core.fontTitoli; font.pixelSize: 17; font.bold: true
                }
                Testo {
                    text: (rexDett.s.protocol || "").toUpperCase() + "  ·  " + (rexDett.s.user ? rexDett.s.user + "@" : "") + (rexDett.s.host || "") + (rexDett.s.port ? ":" + rexDett.s.port : "")
                    color: Core.c.text
                    font.family: Core.fontMono; font.pixelSize: 12
                }
                Flow {
                    width: parent.width
                    spacing: 6
                    topPadding: 4
                    Pulsante { implicitHeight: 28; dimensione: 11; accento: true; testo: Core.tr("ui.mo_connetti"); onPremuto: pag.rexConnetti(rexDett.s) }
                    Pulsante {
                        visible: !pag.rexNoto
                        implicitHeight: 28; dimensione: 11; contorno: true
                        testo: Core.tr("ui.mo_rex_importa")
                        onPremuto: pag.rexImporta(rexDett.s)
                    }
                    Pulsante {
                        visible: !!pag.rexNoto
                        implicitHeight: 28; dimensione: 11; contorno: true
                        testo: Core.tr("ui.mo_rex_nell_inventario", pag.rexNoto ? pag.rexNoto.name : "")
                        onPremuto: pag.scegli(pag.rexNoto.name)
                    }
                    Pulsante {
                        visible: !!Core.rexdesk.binary
                        implicitHeight: 28; dimensione: 11; contorno: true
                        testo: Core.tr("ui.mo_rex_apri")
                        onPremuto: Core.apriRexDesk()
                    }
                }
                Sezione { text: Core.tr("ui.mo_inv_sez_conn").toUpperCase() }
                Riga { chiave: Core.tr("ui.mo_h_gruppo"); valore: rexDett.s.group || "" }
                Riga { chiave: Core.tr("ui.mo_h_jump"); valore: rexDett.s.jump || "" }
                Riga { chiave: Core.tr("ui.mo_h_chiave"); valore: rexDett.s.key || "" }
                Riga { chiave: Core.tr("ui.mo_rex_etichette"); valore: (rexDett.s.tags || []).join(", ") }
                Riga { chiave: Core.tr("ui.mo_h_note"); valore: rexDett.s.description || "" }
                Text {
                    visible: !!rexDett.s.disabled
                    text: Core.tr("ui.mo_rex_disattivata")
                    color: Core.c.maintenance
                    font.family: Core.fontMono; font.pixelSize: 11
                }
                Text {
                    width: parent.width; wrapMode: Text.Wrap
                    topPadding: 8
                    text: Core.tr("ui.mo_rex_nota")
                    color: Core.c.dim_text
                    font.family: Core.fontMono; font.pixelSize: 10
                }
            }
        }
    }

    // ============================ conferma di eliminazione ============================
    Rectangle {
        anchors.fill: parent
        visible: pag.daEliminare.length > 0
        color: Core.alfa(Core.c.background, 0.75)
        z: 10
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: w => w.accepted = true }
        onVisibleChanged: if (visible) Qt.callLater(() => tastiConferma.forceActiveFocus())
        Item {
            id: tastiConferma
            Keys.onEscapePressed: pag.daEliminare = []
            Keys.onReturnPressed: confermaElimina.premuto()
        }
        Smussato {
            anchors.centerIn: parent
            width: Math.min(parent.width - 40, 520)
            height: colConf.implicitHeight + 32
            riempimento: Core.c.surface
            linea: Core.c.critical
            Column {
                id: colConf
                x: 18; y: 16
                width: parent.width - 36
                spacing: 10
                Text {
                    text: Core.tr("ui.mo_inv_elimina_titolo", pag.daEliminare.length).toUpperCase()
                    color: Core.c.critical
                    font.family: Core.fontTitoli; font.pixelSize: 14; font.bold: true; font.letterSpacing: 2
                }
                Text {
                    width: parent.width; wrapMode: Text.Wrap
                    text: pag.daEliminare.slice(0, 12).join(", ") + (pag.daEliminare.length > 12 ? " " + Core.tr("ui.mo_inv_e_altri", pag.daEliminare.length - 12) : "")
                    color: Core.c.text
                    font.family: Core.fontMono; font.pixelSize: 12
                }
                Text {
                    readonly property int principali: pag.daEliminare.filter(n => { const h = Core.hosts.find(x => x.name === n); return h && (h.origin === "primary" || h.origin === "both") }).length
                    visible: principali > 0
                    width: parent.width; wrapMode: Text.Wrap
                    text: Core.tr("ui.mo_inv_elimina_principali", principali)
                    color: Core.c.maintenance
                    font.family: Core.fontMono; font.pixelSize: 11
                }
                Row {
                    anchors.right: parent.right
                    spacing: 8
                    Pulsante { implicitHeight: 30; dimensione: 12; contorno: true; testo: Core.tr("ui.annulla"); onPremuto: pag.daEliminare = [] }
                    Pulsante {
                        id: confermaElimina
                        implicitHeight: 30; dimensione: 12
                        accento: true; colore: Core.c.critical
                        testo: Core.tr("ui.mo_inv_elimina")
                        onPremuto: {
                            const l = pag.daEliminare
                            pag.daEliminare = []
                            if (l.indexOf(pag.scelto) >= 0) pag.scelto = ""
                            pag.nessuno()
                            Core.eliminaHost(l, () => lista.forceActiveFocus())
                        }
                    }
                }
            }
        }
    }
}
