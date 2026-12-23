// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Inventario degli host, lo stesso nelle Impostazioni di Core:WM e in Monarch.
// A sinistra i gruppi (filtro) e quello che aggiunge chi lo usa (Monarch: le
// connessioni di RexDesk); al centro la tabella (ricerca, filtri per stato,
// ambiente e gruppo, ordinamento per colonna, selezione multipla); a destra
// l'host scelto: azioni, modifica dei campi (hosts.local.toml), oppure un host
// nuovo o quello che mostra chi lo usa (extraDettaglio). Elimina toglie gli
// host anche da hosts.toml (copia in hosts.toml.bak), dopo una conferma; gli
// host di un ambiente con «conferma» chiedono conferma prima di connettersi.
// Con la finestra stretta i gruppi si aprono da un pulsante e il dettaglio
// copre la tabella. Tasti nella tabella: frecce (con Maiuscole: estende la
// selezione), Invio connette, Canc elimina, Ctrl+A seleziona tutti, Esc toglie
// la selezione.
//
// Dal Core di chi lo usa: hosts, statoHost, ambientiDef, invCarica(),
// invControlla(), invEsegui(argv, poi), morrigan, apriMorrigan(argomenti).
import QtQuick

Item {
    id: inv
    // --- quello che aggiunge chi lo usa ------------------------------------------
    property Component extraSinistra: null     // sotto i gruppi
    property Component extraDettaglio: null    // nel pannello di destra, se extraAttivo
    property bool extraAttivo: false
    // Monarch: guardare le risorse di un host e aprirne i log
    property bool conMonitor: false
    signal monitora(string nome)
    signal apriLog(var nomi)
    function viaSsh(h) { return !!h && (!h.protocol || h.protocol === "ssh" || h.protocol === "sftp") }
    signal sceltoHost()                        // un host o un host nuovo nel pannello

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
    property bool nuovo: false             // pannello: nuovo host
    property var conferma: null            // { titolo, testo, nota, pulsante, pericolo, azione }
    readonly property string senzaGruppo: "\u0000"

    // finestra stretta: gruppi in sovrimpressione, dettaglio sopra la tabella
    // stretta: la tabella, fra le due colonne, resterebbe sotto i 560 px
    readonly property bool stretto: width - largS - largDPieno - 28 < 560
    property bool latoAperto: false
    property bool dettaglioChiuso: false
    readonly property bool dettaglioVisibile: (!!host || nuovo || extraAttivo) && !(stretto && dettaglioChiuso)

    readonly property var host: Core.hosts.find(h => h.name === scelto) || null
    readonly property var nomiSelezionati: Object.keys(selezione).filter(n => selezione[n])
    Component.onCompleted: { Core.invCarica(); Core.invControlla() }

    // --- ambienti -------------------------------------------------------------------
    function ambiente(n) { return (Core.ambientiDef || []).find(e => e.name === n) || null }
    function coloreAmbiente(n) {
        const e = ambiente(n)
        if (e && e.color) return e.color
        return n === "production" ? Core.c.production : n === "test" ? Core.c.test : Core.c.dim_text
    }
    function nomeAmbiente(n) {
        if (!n) return ""
        const e = ambiente(n)
        if (e && e.label) return e.label
        const k = "ui.legenda_" + n
        const t = Core.tr(k)
        return t !== k ? t : n
    }
    readonly property var vociAmbienti: [{ id: "", text: Core.tr("ui.ambiente_nessuno") }]
        .concat((Core.ambientiDef || []).map(e => ({ id: e.name, text: nomeAmbiente(e.name) + (nomeAmbiente(e.name) !== e.name ? "  (" + e.name + ")" : "") })))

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
            if (q && !(c(h.name) || c(h.address) || c(h.group) || c(h.environment) || c(h.env_label) || c(h.type) || c(h.purpose) || c(h.notes) || c(h.user)))
                return false
            if (filtroGruppo === senzaGruppo ? !!h.group : filtroGruppo && h.group !== filtroGruppo) return false
            if (filtroAmbiente === senzaGruppo ? !!h.environment : filtroAmbiente && h.environment !== filtroAmbiente) return false
            if (filtroStato === "maintenance") return !!h.maintenance
            if (filtroStato && stato(h.name) !== filtroStato) return false
            return true
        })
        const k = ordine, verso = crescente ? 1 : -1
        const val = h => k === "state" ? ({ online: 0, down: 1, unknown: 2 }[stato(h.name)] * 100000 + ((Core.statoHost[h.name] || {}).ms || 0))
                       : String((k === "address" ? (h.address || h.url) : k === "environment" ? nomeAmbiente(h.environment) : h[k]) || "").toLowerCase()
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
    readonly property var vociGruppi: [{ id: "", text: Core.tr("ui.mo_inv_tutti_gruppi") }]
        .concat(gruppiConti.gruppi.map(g => ({ id: g.nome, text: g.nome + "  · " + g.n })))
        .concat(gruppiConti.senza ? [{ id: senzaGruppo, text: Core.tr("ui.mo_inv_senza_gruppo") }] : [])

    // --- selezione ------------------------------------------------------------------
    function scegli(n) {
        nuovo = false
        scelto = n
        dettaglioChiuso = false
        const s = {}; s[n] = true
        selezione = s
        ancora = n
        sceltoHost()
        const i = elenco.findIndex(h => h.name === n)
        if (i >= 0) lista.positionViewAtIndex(i, ListView.Contain)
    }
    // chi usa l'inventario mostra qualcos'altro nel pannello
    function liberaPannello() { scelto = ""; nuovo = false; nessuno(); dettaglioChiuso = false }
    function alterna(n) {
        const s = Object.assign({}, selezione)
        if (s[n]) delete s[n]; else s[n] = true
        selezione = s
        ancora = n
        if (s[n]) { scelto = n; nuovo = false; sceltoHost() }
    }
    function estendiA(n) {
        const i = elenco.findIndex(h => h.name === ancora), j = elenco.findIndex(h => h.name === n)
        if (i < 0 || j < 0) { scegli(n); return }
        const s = {}
        for (let k = Math.min(i, j); k <= Math.max(i, j); k++) s[elenco[k].name] = true
        selezione = s
        scelto = n; nuovo = false
        sceltoHost()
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
        if (stretto) dettaglioChiuso = true
        lista.positionViewAtIndex(i, ListView.Contain)
    }
    // connessione, con la conferma se l'ambiente la chiede
    function connetti(h) {
        if (!h) return
        const via = () => Core.invEsegui(h.protocol && h.protocol !== "ssh" && h.url ? ["open", h.url] : ["ssh", h.name])
        if (h.env_confirm)
            conferma = { titolo: Core.tr("ui.inv_conferma_titolo", h.name), testo: Core.tr("ui.inv_conferma_testo", nomeAmbiente(h.environment)),
                         pulsante: Core.tr("ui.mo_connetti"), pericolo: true, colore: coloreAmbiente(h.environment), azione: via }
        else via()
    }
    function chiediElimina(nomi) {
        if (!nomi.length) return
        const principali = nomi.filter(n => { const h = Core.hosts.find(x => x.name === n); return h && (h.origin === "primary" || h.origin === "both") }).length
        conferma = { titolo: Core.tr("ui.mo_inv_elimina_titolo", nomi.length),
                     testo: nomi.slice(0, 12).join(", ") + (nomi.length > 12 ? " " + Core.tr("ui.mo_inv_e_altri", nomi.length - 12) : ""),
                     nota: principali ? Core.tr("ui.mo_inv_elimina_principali", principali) : "",
                     pulsante: Core.tr("ui.mo_inv_elimina"), pericolo: true, colore: Core.c.critical,
                     azione: () => elimina(nomi) }
    }
    // da hosts.local.toml e da hosts.toml (copia in hosts.toml.bak), uno alla volta
    function elimina(nomi) {
        if (nomi.indexOf(scelto) >= 0) scelto = ""
        nessuno()
        const l = nomi.slice()
        const passo = () => {
            if (!l.length) { Core.invCarica(); lista.forceActiveFocus(); return }
            Core.invEsegui(["host-del", l.shift(), "--all"], () => passo())
        }
        passo()
    }
    function manutenzione(nomi, si) {
        const l = nomi.slice()
        const passo = () => {
            if (!l.length) { Core.invCarica(); return }
            Core.invEsegui(["host-set", l.shift(), "maintenance", si ? "on" : "off"], () => passo())
        }
        passo()
    }

    // --- campi modificabili: chiave, testo, sezione ------------------------------------
    readonly property var campi: [
        ["address", "ui.mo_h_indirizzo", "conn"], ["user", "ui.mo_h_utente", "conn"], ["port", "ui.mo_h_porta", "conn"],
        ["protocol", "ui.mo_h_protocollo", "conn"], ["key", "ui.mo_h_chiave", "conn"], ["jump", "ui.mo_h_jump", "conn"],
        ["environment", "ui.mo_h_ambiente", "class"], ["group", "ui.mo_h_gruppo", "class"], ["type", "ui.mo_h_tipo", "class"],
        ["purpose", "ui.mo_h_scopo", "class"], ["color", "ui.inv_colore", "class"], ["notes", "ui.mo_h_note", "notes"]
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
        if (coppie.length) Core.invEsegui(["host-set", host.name].concat(coppie), () => Core.invCarica())
    }
    function annulla() {
        for (let i = 0; i < campi.length; i++) editor.itemAt(i).imposta(valore(nuovo ? null : host, campi[i][0]))
        giroModifiche++
    }
    readonly property bool nomeValido: /^[A-Za-z0-9][A-Za-z0-9.-]*$/.test(nomeNuovo.testo.trim())
                                       && !Core.hosts.some(h => h.name.toLowerCase() === nomeNuovo.testo.trim().toLowerCase())
    function apriNuovo() {
        scelto = ""; nessuno()
        nuovo = true
        dettaglioChiuso = false
        sceltoHost()
        nomeNuovo.testo = ""
        for (let i = 0; i < campi.length; i++) editor.itemAt(i).imposta("")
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
        Core.invEsegui(["host-set", n].concat(coppie), c => {
            if (c !== 0) return
            Core.invCarica()
            inv.nuovo = false
            Qt.callLater(() => inv.scegli(n))
        })
    }

    // =============================== barra in alto ===================================
    Flow {
        id: testa
        width: parent.width
        spacing: 8
        Pulsante {
            visible: inv.stretto
            implicitHeight: Core.alto(30); dimensione: 11
            contorno: !inv.latoAperto; accento: inv.latoAperto
            testo: "☰ " + Core.tr("ui.mo_h_gruppo") + (inv.extraSinistra ? " · " + Core.tr("ui.inv_altro") : "")
            onPremuto: inv.latoAperto = !inv.latoAperto
        }
        Smussato {
            width: Math.min(260, testa.width); height: Core.alto(30); smusso: 6
            riempimento: Core.c.surface
            linea: campo.activeFocus ? Core.c.accent : Core.c.inactive_line
            TextInput {
                id: campo
                anchors { fill: parent; leftMargin: 10; rightMargin: 26 }
                verticalAlignment: TextInput.AlignVCenter
                color: Core.c.text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                clip: true
                onTextChanged: inv.filtro = text
                Keys.onDownPressed: { lista.forceActiveFocus(); inv.muovi(1, false) }
                Keys.onEscapePressed: text = ""
                Text { visible: !parent.text; anchors.verticalCenter: parent.verticalCenter; text: Core.tr("ui.host_cerca"); color: Core.c.dim_text; font: parent.font }
            }
            Text {
                visible: campo.text !== ""
                anchors { right: parent.right; rightMargin: 9; verticalCenter: parent.verticalCenter }
                text: "✕"; color: Core.c.dim_text; font.pixelSize: Core.px(12, "titles")
                MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: campo.text = "" }
            }
        }
        // filtro per stato: pastiglie con il conteggio
        Repeater {
            model: [["", "ui.mo_inv_tutti"], ["online", "ui.mo_inv_online"], ["down", "ui.mo_inv_giu"],
                    ["maintenance", "ui.mo_inv_manutenzione"], ["unknown", "ui.mo_inv_ignoti"]]
            Pulsante {
                required property var modelData
                implicitHeight: Core.alto(30); dimensione: 11
                contorno: inv.filtroStato !== modelData[0]
                accento: inv.filtroStato === modelData[0]
                colore: modelData[0] === "down" ? Core.c.critical : modelData[0] === "maintenance" ? Core.c.maintenance : Core.c.accent
                testo: Core.tr(modelData[1]) + " " + (modelData[0] ? inv.contaStato(modelData[0]) : Core.hosts.length)
                onPremuto: inv.filtroStato = modelData[0]
            }
        }
        Tendina {
            width: 170
            valore: inv.filtroAmbiente
            voci: [{ id: "", text: Core.tr("ui.mo_inv_ambienti") }]
                .concat((Core.ambientiDef || []).filter(e => e.hosts > 0).map(e => ({ id: e.name, text: inv.nomeAmbiente(e.name) + "  · " + e.hosts })))
                .concat(Core.hosts.some(h => !h.environment) ? [{ id: inv.senzaGruppo, text: Core.tr("ui.ambiente_nessuno") }] : [])
            onScelto: v => inv.filtroAmbiente = v
        }
        Pulsante { implicitHeight: Core.alto(30); dimensione: 11; contorno: true; testo: Core.tr("ui.mo_controlla"); onPremuto: Core.invControlla() }
        Pulsante { implicitHeight: Core.alto(30); dimensione: 11; accento: inv.nuovo; testo: "+ " + Core.tr("ui.mo_inv_nuovo"); onPremuto: inv.apriNuovo() }
    }

    // ============================ colonna di sinistra ================================
    readonly property real largS: Math.min(250, Math.max(200, width * 0.2))
    readonly property real largDPieno: Math.min(380, Math.max(300, width * 0.3))
    readonly property real largD: stretto ? width : largDPieno
    MouseArea {
        // fuori dalla colonna in sovrimpressione: la chiude
        anchors { top: testa.bottom; left: parent.left; right: parent.right; bottom: parent.bottom }
        visible: inv.stretto && inv.latoAperto
        z: 4
        onClicked: inv.latoAperto = false
    }
    Smussato {
        id: fondoLato
        visible: inv.stretto && inv.latoAperto
        anchors.fill: sinistra
        anchors.margins: -8
        z: 5
        riempimento: Core.c.background
        linea: Core.alfa(Core.c.accent, 0.5)
    }
    Column {
        id: sinistra
        anchors { top: testa.bottom; topMargin: 12; left: parent.left; leftMargin: inv.stretto ? 8 : 0; bottom: parent.bottom; bottomMargin: inv.stretto ? 8 : 0 }
        width: inv.largS
        visible: !inv.stretto || inv.latoAperto
        z: 6
        spacing: 10

        // --- gruppi -----------------------------------------------------------------
        Smussato {
            id: boxGruppi
            width: parent.width
            height: inv.extraSinistra ? Math.min(colGruppi.implicitHeight + 16, sinistra.height * 0.4) : Math.min(colGruppi.implicitHeight + 16, sinistra.height)
            riempimento: Core.alfa(Core.c.surface, 0.6)
            smusso: 8
            Flickable {
                BarraScorrimento {}
                anchors { fill: parent; margins: 8 }
                contentHeight: colGruppi.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Column {
                    id: colGruppi
                    width: parent.width
                    spacing: 1
                    Text {
                        text: Core.tr("ui.mo_h_gruppo").toUpperCase() + "  ·  " + inv.gruppiConti.gruppi.length
                        color: Core.c.dim_text; bottomPadding: 4
                        font.family: Core.car(10, "titles"); font.pixelSize: Core.px(10, "titles"); font.hintingPreference: Core.nitido(10, "titles"); font.letterSpacing: Core.passo(10, "titles", "", 2)
                    }
                    Repeater {
                        model: [{ nome: "", n: Core.hosts.length, testo: Core.tr("ui.mo_inv_tutti") }]
                            .concat(inv.gruppiConti.gruppi.map(g => ({ nome: g.nome, n: g.n, testo: g.nome })))
                            .concat(inv.gruppiConti.senza ? [{ nome: inv.senzaGruppo, n: inv.gruppiConti.senza, testo: Core.tr("ui.mo_inv_senza_gruppo") }] : [])
                        Rectangle {
                            required property var modelData
                            width: colGruppi.width; height: Core.alto(24)
                            readonly property bool attivo: inv.filtroGruppo === modelData.nome
                            color: attivo ? Core.alfa(Core.c.accent, 0.2) : areaG.containsMouse ? Core.alfa(Core.c.accent, 0.07) : "transparent"
                            Text {
                                x: 6; width: parent.width - 44; anchors.verticalCenter: parent.verticalCenter
                                elide: Text.ElideRight
                                text: parent.modelData.testo
                                color: parent.attivo ? Core.c.accent : Core.c.text
                                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                                font.italic: parent.modelData.nome === inv.senzaGruppo
                            }
                            Text {
                                anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                                text: parent.modelData.n
                                color: Core.c.dim_text
                                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                            }
                            MouseArea {
                                id: areaG
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { inv.filtroGruppo = parent.modelData.nome; if (inv.stretto) inv.latoAperto = false }
                            }
                        }
                    }
                }
            }
        }
        // --- quello che aggiunge chi usa l'inventario (Monarch: RexDesk) ---------------
        Loader {
            width: parent.width
            height: sinistra.height - boxGruppi.height - sinistra.spacing
            active: !!inv.extraSinistra
            sourceComponent: inv.extraSinistra
        }
    }

    // ================================ tabella =========================================
    Item {
        id: centro
        anchors { top: testa.bottom; topMargin: 12; left: inv.stretto ? parent.left : sinistra.right; leftMargin: inv.stretto ? 0 : 14
                  right: inv.stretto ? parent.right : destra.left; rightMargin: inv.stretto ? 0 : 14; bottom: parent.bottom }
        visible: !(inv.stretto && inv.dettaglioVisibile)

        // azioni sulla selezione multipla
        Smussato {
            id: barraSel
            visible: inv.nomiSelezionati.length > 1
            width: parent.width; height: visible ? flussoSel.height + 12 : 0
            riempimento: Core.alfa(Core.c.accent, 0.1)
            linea: Core.alfa(Core.c.accent, 0.6)
            smusso: 6
            Flow {
                id: flussoSel
                x: 10; y: 6
                width: parent.width - 20
                spacing: 6
                Text {
                    height: Core.alto(26); verticalAlignment: Text.AlignVCenter
                    text: Core.tr("ui.mo_inv_selezionati", inv.nomiSelezionati.length)
                    color: Core.c.accent; rightPadding: 6
                    font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles"); font.bold: true
                }
                Pulsante { implicitHeight: Core.alto(26); dimensione: 10; contorno: true; colore: Core.c.maintenance; testo: Core.tr("ui.mo_inv_manut_si"); onPremuto: inv.manutenzione(inv.nomiSelezionati, true) }
                Pulsante { implicitHeight: Core.alto(26); dimensione: 10; contorno: true; testo: Core.tr("ui.mo_inv_manut_no"); onPremuto: inv.manutenzione(inv.nomiSelezionati, false) }
                Pulsante { implicitHeight: Core.alto(26); dimensione: 10; contorno: true; colore: Core.c.critical; testo: Core.tr("ui.mo_inv_elimina"); onPremuto: inv.chiediElimina(inv.nomiSelezionati) }
                Pulsante {
                    visible: inv.conMonitor
                    implicitHeight: Core.alto(26); dimensione: 10; contorno: true; testo: Core.tr("ui.mo_inv_log")
                    onPremuto: inv.apriLog(inv.nomiSelezionati.filter(n => inv.viaSsh(Core.hosts.find(h => h.name === n))))
                }
                Pulsante { implicitHeight: Core.alto(26); dimensione: 10; contorno: true; testo: Core.tr("ui.mo_inv_deseleziona"); onPremuto: inv.nessuno() }
            }
        }

        // colonne: chiave, testo, frazione; strette: solo stato, nome, indirizzo
        readonly property bool poche: width < 600
        readonly property var colonne: poche
            ? [["state", "ui.mo_inv_stato", 0.18], ["name", "ui.mo_h_nome", 0.4], ["address", "ui.mo_h_indirizzo", 0.42]]
            : [["state", "ui.mo_inv_stato", 0.1], ["name", "ui.mo_h_nome", 0.24], ["group", "ui.mo_h_gruppo", 0.17],
               ["environment", "ui.mo_h_ambiente", 0.13], ["address", "ui.mo_h_indirizzo", 0.24], ["type", "ui.mo_h_tipo", 0.12]]
        function frazione(k) { const c = colonne.find(x => x[0] === k); return c ? c[2] : 0 }
        readonly property real largC: width - 34
        Rectangle {
            id: intest
            anchors { top: barraSel.bottom; topMargin: barraSel.visible ? 8 : 0 }
            width: parent.width; height: Core.alto(28)
            color: Core.alfa(Core.c.surface, 0.7)
            // seleziona tutti / nessuno
            Rectangle {
                x: 8; anchors.verticalCenter: parent.verticalCenter
                width: 14; height: 14
                readonly property bool tuttiSel: inv.elenco.length > 0 && inv.elenco.every(h => inv.selezione[h.name])
                color: tuttiSel ? Core.c.accent : "transparent"
                border.width: 1; border.color: inv.nomiSelezionati.length ? Core.c.accent : Core.c.inactive_line
                Rectangle { visible: !parent.tuttiSel && inv.nomiSelezionati.length > 0; anchors.centerIn: parent; width: 6; height: 2; color: Core.c.accent }
                MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: parent.tuttiSel ? inv.nessuno() : inv.tutti() }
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
                            text: Core.tr(parent.modelData[1]).toUpperCase() + (inv.ordine === parent.modelData[0] ? (inv.crescente ? "  ▴" : "  ▾") : "")
                            color: inv.ordine === parent.modelData[0] ? Core.c.accent : Core.c.dim_text
                            font.family: Core.car(10, "titles"); font.pixelSize: Core.px(10, "titles"); font.hintingPreference: Core.nitido(10, "titles"); font.letterSpacing: Core.passo(10, "titles", "", 2)
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (inv.ordine === parent.modelData[0]) inv.crescente = !inv.crescente
                                else { inv.ordine = parent.modelData[0]; inv.crescente = true }
                            }
                        }
                    }
                }
            }
        }
        ListView {
            BarraScorrimento {}
            id: lista
            anchors { top: intest.bottom; topMargin: 2; left: parent.left; right: parent.right; bottom: piede.top; bottomMargin: 4 }
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: inv.elenco
            focus: true
            activeFocusOnTab: true
            Keys.onPressed: (e) => {
                const maiusc = e.modifiers & Qt.ShiftModifier, ctrl = e.modifiers & Qt.ControlModifier
                if (e.key === Qt.Key_Down) { inv.muovi(1, maiusc); e.accepted = true }
                else if (e.key === Qt.Key_Up) { inv.muovi(-1, maiusc); e.accepted = true }
                else if (e.key === Qt.Key_PageDown) { inv.muovi(10, maiusc); e.accepted = true }
                else if (e.key === Qt.Key_PageUp) { inv.muovi(-10, maiusc); e.accepted = true }
                else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { inv.connetti(inv.host); e.accepted = true }
                else if (e.key === Qt.Key_Delete) { inv.chiediElimina(inv.nomiSelezionati.length ? inv.nomiSelezionati : (inv.scelto ? [inv.scelto] : [])); e.accepted = true }
                else if (ctrl && e.key === Qt.Key_A) { inv.tutti(); e.accepted = true }
                else if (e.key === Qt.Key_Escape && inv.nomiSelezionati.length) { inv.nessuno(); e.accepted = true }
            }
            delegate: Rectangle {
                id: riga
                required property var modelData
                required property int index
                width: lista.width; height: Core.alto(30)
                readonly property bool sel: !!inv.selezione[modelData.name]
                color: sel ? Core.alfa(Core.c.accent, inv.scelto === modelData.name ? 0.24 : 0.14)
                     : areaRiga.containsMouse ? Core.alfa(Core.c.accent, 0.06)
                     : (index % 2 ? Core.alfa(Core.c.surface, 0.45) : "transparent")
                // la riga del pannello, con la tastiera nella tabella
                Rectangle {
                    visible: inv.scelto === riga.modelData.name && lista.activeFocus
                    anchors.fill: parent
                    color: "transparent"
                    border.width: 1; border.color: Core.alfa(Core.c.accent, 0.7)
                }
                Rectangle {
                    x: 8; anchors.verticalCenter: parent.verticalCenter
                    width: 14; height: 14
                    color: riga.sel ? Core.c.accent : "transparent"
                    border.width: 1; border.color: riga.sel ? Core.c.accent : Core.c.inactive_line
                    Text { anchors.centerIn: parent; visible: riga.sel; text: "✓"; color: Core.c.background; font.pixelSize: Core.px(10, "titles"); font.bold: true }
                    MouseArea { anchors.fill: parent; anchors.margins: -5; cursorShape: Qt.PointingHandCursor; onClicked: { lista.forceActiveFocus(); inv.alterna(riga.modelData.name) } }
                }
                Row {
                    x: 30
                    height: parent.height
                    // stato: pallino e millisecondi
                    Item {
                        width: centro.largC * centro.frazione("state"); height: parent.height
                        readonly property var st: Core.statoHost[riga.modelData.name]
                        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 9; height: 9; radius: 4.5; color: inv.statoColore(riga.modelData.name) }
                        Text {
                            x: 15; anchors.verticalCenter: parent.verticalCenter
                            text: parent.st ? (inv.stato(riga.modelData.name) === "online" ? parent.st.ms + " ms" : "—") : ""
                            color: Core.c.dim_text; font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                        }
                    }
                    Text {
                        width: centro.largC * centro.frazione("name"); anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                        text: riga.modelData.name + (riga.modelData.maintenance ? "  ⚠" : "")
                        color: riga.modelData.maintenance ? Core.c.maintenance : Core.c.text
                        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text"); font.bold: inv.scelto === riga.modelData.name
                    }
                    Text {
                        visible: !centro.poche
                        width: centro.largC * centro.frazione("group"); anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                        text: riga.modelData.group || "—"; color: Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                    }
                    Text {
                        visible: !centro.poche
                        width: centro.largC * centro.frazione("environment"); anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                        text: inv.nomeAmbiente(riga.modelData.environment) || "—"
                        color: riga.modelData.color || (riga.modelData.environment ? inv.coloreAmbiente(riga.modelData.environment) : Core.c.dim_text)
                        font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                    }
                    Text {
                        width: centro.largC * centro.frazione("address"); anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideLeft
                        text: (riga.modelData.user ? riga.modelData.user + "@" : "") + (riga.modelData.address || riga.modelData.url || "") + (riga.modelData.port ? ":" + riga.modelData.port : "")
                        color: Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                    }
                    Text {
                        visible: !centro.poche
                        width: centro.largC * centro.frazione("type"); anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                        text: riga.modelData.type || ""; color: Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                    }
                }
                MouseArea {
                    id: areaRiga
                    anchors { fill: parent; leftMargin: 28 }
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton
                    onClicked: (m) => {
                        lista.forceActiveFocus()
                        if (m.modifiers & Qt.ControlModifier) inv.alterna(riga.modelData.name)
                        else if (m.modifiers & Qt.ShiftModifier) inv.estendiA(riga.modelData.name)
                        else inv.scegli(riga.modelData.name)
                    }
                    onDoubleClicked: inv.connetti(riga.modelData)
                }
            }
            Text {
                visible: inv.elenco.length === 0
                anchors.centerIn: parent
                width: parent.width - 40; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                text: Core.hosts.length ? Core.tr("ui.mo_inv_nessun_risultato") : Core.tr("ui.mo_inv_vuoto")
                color: Core.c.dim_text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
        }
        Text {
            id: piede
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            visible: !(inv.stretto && inv.latoAperto)
            elide: Text.ElideRight
            text: Core.tr("ui.mo_inv_piede", inv.elenco.length, Core.hosts.length, inv.contaStato("online"), inv.contaStato("down"))
            color: Core.c.dim_text
            font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
        }
    }

    // ============================ pannello di destra =================================
    component Sezione: Text {
        color: Core.c.dim_text
        topPadding: 6
        font.family: Core.car(10, "titles"); font.pixelSize: Core.px(10, "titles"); font.hintingPreference: Core.nitido(10, "titles"); font.letterSpacing: Core.passo(10, "titles", "", 2)
    }
    Item {
        id: destra
        anchors { top: testa.bottom; topMargin: 12; right: parent.right; bottom: parent.bottom }
        width: inv.largD
        visible: !inv.stretto || inv.dettaglioVisibile

        // con la finestra stretta: torna alla tabella
        Pulsante {
            id: torna
            visible: inv.stretto
            implicitHeight: Core.alto(26); dimensione: 11; contorno: true
            testo: "‹ " + Core.tr("ui.inv_elenco")
            onPremuto: { inv.dettaglioChiuso = true; if (inv.nuovo) inv.nuovo = false; lista.forceActiveFocus() }
        }
        readonly property real cima: inv.stretto ? torna.height + 10 : 0

        // nessuna scelta: un aiuto
        Text {
            visible: !inv.host && !inv.nuovo && !inv.extraAttivo
            anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 40 }
            horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
            text: Core.tr("ui.mo_inv_aiuto")
            color: Core.c.dim_text; lineHeight: 1.3
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }

        // --- host o nuovo host --------------------------------------------------------
        Flickable {
            BarraScorrimento {}
            anchors { fill: parent; topMargin: destra.cima }
            visible: (!!inv.host || inv.nuovo) && !inv.extraAttivo
            contentHeight: dett.height + 20
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: dett
                // a tutta larghezza (finestra stretta) i campi non si allungano troppo
                width: Math.min(parent.width - 8, 640)
                spacing: 6
                Row {
                    spacing: 10
                    Rectangle {
                        visible: !inv.nuovo
                        anchors.verticalCenter: parent.verticalCenter
                        width: 12; height: 12; radius: 6
                        color: inv.host ? inv.statoColore(inv.host.name) : "transparent"
                    }
                    Text {
                        width: dett.width - 30; elide: Text.ElideRight
                        text: inv.nuovo ? Core.tr("ui.mo_inv_nuovo") : (inv.host ? inv.host.name : "")
                        color: Core.c.accent
                        font.family: Core.car(17, "titles"); font.pixelSize: Core.px(17, "titles"); font.hintingPreference: Core.nitido(17, "titles"); font.letterSpacing: Core.passo(17, "titles"); font.bold: true
                    }
                }
                Text {
                    visible: !inv.nuovo
                    width: dett.width; wrapMode: Text.Wrap
                    readonly property var st: inv.host ? Core.statoHost[inv.host.name] : null
                    text: (st ? Core.tr("ui.mo_h_stato", st.state, st.ms) : Core.tr("ui.mo_h_stato_ignoto"))
                          + (inv.host ? "  ·  " + Core.tr("ui.mo_inv_origine_" + (inv.host.origin || "local")) : "")
                          + (inv.host && inv.host.environment ? "  ·  " + inv.nomeAmbiente(inv.host.environment) : "")
                    color: inv.host ? inv.statoColore(inv.host.name) : Core.c.dim_text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
                // azioni sull'host
                Flow {
                    visible: !inv.nuovo
                    width: parent.width
                    spacing: 6
                    topPadding: 4
                    Pulsante { implicitHeight: Core.alto(28); dimensione: 11; accento: true; testo: Core.tr("ui.mo_connetti"); onPremuto: inv.connetti(inv.host) }
                    Pulsante { implicitHeight: Core.alto(28); dimensione: 11; contorno: true; testo: Core.tr("ui.host_sftp"); onPremuto: Core.invEsegui(["sftp", inv.host.name]) }
                    Pulsante { visible: inv.conMonitor && inv.viaSsh(inv.host); implicitHeight: Core.alto(28); dimensione: 11; contorno: true; testo: Core.tr("ui.mo_inv_risorse"); onPremuto: inv.monitora(inv.host.name) }
                    Pulsante { visible: inv.conMonitor && inv.viaSsh(inv.host); implicitHeight: Core.alto(28); dimensione: 11; contorno: true; testo: Core.tr("ui.mo_inv_log"); onPremuto: inv.apriLog([inv.host.name]) }
                    Pulsante {
                        visible: Core.morrigan !== ""
                        implicitHeight: Core.alto(28); dimensione: 11; contorno: true
                        testo: Core.tr("ui.mo_scansiona")
                        onPremuto: Core.apriMorrigan(["--scan", inv.host.name])
                    }
                    Pulsante {
                        implicitHeight: Core.alto(28); dimensione: 11
                        colore: Core.c.maintenance
                        contorno: !(inv.host && inv.host.maintenance)
                        accento: !!inv.host && inv.host.maintenance
                        testo: Core.tr("ui.mo_inv_manutenzione")
                        onPremuto: inv.manutenzione([inv.host.name], !inv.host.maintenance)
                    }
                    Pulsante {
                        implicitHeight: Core.alto(28); dimensione: 11; contorno: true
                        colore: Core.c.critical
                        testo: Core.tr("ui.mo_inv_elimina")
                        onPremuto: inv.chiediElimina([inv.host.name])
                    }
                }
                CampoTesto {
                    id: nomeNuovo
                    visible: inv.nuovo
                    width: dett.width
                    etichetta: Core.tr("ui.mo_h_nome")
                    aiuto: testo.trim() && !inv.nomeValido ? Core.tr("ui.mo_inv_nome_non_valido") : Core.tr("ui.mo_inv_nome_aiuto")
                    onInvio: inv.crea()
                }
                Repeater {
                    id: editor
                    model: inv.campi
                    Column {
                        id: voce
                        required property var modelData
                        required property int index
                        // il valore del campo: da CampoTesto o, per l'ambiente, dalla tendina
                        property string testo: ""
                        readonly property bool eAmbiente: modelData[0] === "environment"
                        function imposta(v) { testo = v; campoH.testo = v }
                        width: dett.width
                        spacing: 4
                        Sezione {
                            visible: voce.index === 0 || inv.campi[voce.index - 1][2] !== voce.modelData[2]
                            text: Core.tr("ui.mo_inv_sez_" + voce.modelData[2]).toUpperCase()
                        }
                        // il valore dell'host scelto (anche dopo una modifica a mano)
                        readonly property string sorgente: inv.nuovo ? "" : inv.valore(inv.host, modelData[0])
                        onSorgenteChanged: { imposta(sorgente); inv.giroModifiche++ }
                        Component.onCompleted: imposta(sorgente)
                        CampoTesto {
                            id: campoH
                            visible: !voce.eAmbiente
                            width: parent.width
                            etichetta: Core.tr(voce.modelData[1])
                            onModificato: { voce.testo = testo; inv.giroModifiche++ }
                            onInvio: inv.salva()
                        }
                        Text {
                            visible: voce.eAmbiente
                            text: Core.tr(voce.modelData[1])
                            color: Core.c.dim_text
                            font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
                        }
                        Tendina {
                            visible: voce.eAmbiente
                            width: parent.width
                            valore: voce.testo
                            // un ambiente scritto a mano e non ancora noto resta scelto
                            voci: inv.vociAmbienti.concat(voce.testo && !inv.vociAmbienti.some(v => v.id === voce.testo) ? [{ id: voce.testo, text: voce.testo }] : [])
                            onScelto: v => { voce.testo = v; inv.giroModifiche++ }
                        }
                    }
                }
                Row {
                    spacing: 8
                    topPadding: 6
                    Pulsante {
                        implicitHeight: Core.alto(30); dimensione: 12
                        accento: inv.nuovo ? inv.nomeValido : inv.modificato
                        opacity: accento ? 1 : 0.5
                        testo: Core.tr(inv.nuovo ? "ui.mo_inv_crea" : "ui.mo_salva")
                        onPremuto: if (accento) inv.salva()
                    }
                    Pulsante {
                        visible: inv.nuovo || inv.modificato
                        implicitHeight: Core.alto(30); dimensione: 12; contorno: true
                        testo: Core.tr("ui.annulla")
                        onPremuto: inv.nuovo ? (inv.nuovo = false) : inv.annulla()
                    }
                }
                Text {
                    visible: !inv.nuovo
                    width: parent.width; wrapMode: Text.Wrap
                    text: inv.host ? Core.tr("ui.mo_h_origine", inv.host.origin || "—") : ""
                    color: Core.c.dim_text
                    font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                }
            }
        }

        // --- quello che mostra chi usa l'inventario (Monarch: RexDesk) -----------------
        Loader {
            anchors { fill: parent; topMargin: destra.cima }
            active: inv.extraAttivo && !!inv.extraDettaglio
            sourceComponent: inv.extraDettaglio
        }
    }

    // ============================ conferma (elimina, connetti) ========================
    Rectangle {
        anchors.fill: parent
        visible: !!inv.conferma
        color: Core.alfa(Core.c.background, 0.75)
        z: 10
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: w => w.accepted = true }
        onVisibleChanged: if (visible) Qt.callLater(() => tastiConferma.forceActiveFocus())
        Item {
            id: tastiConferma
            Keys.onEscapePressed: { inv.conferma = null; lista.forceActiveFocus() }
            Keys.onReturnPressed: siConferma.premuto()
            Keys.onEnterPressed: siConferma.premuto()
        }
        Smussato {
            anchors.centerIn: parent
            width: Math.min(parent.width - 40, 520)
            height: colConf.implicitHeight + 32
            riempimento: Core.c.surface
            linea: inv.conferma ? inv.conferma.colore : Core.c.critical
            Column {
                id: colConf
                x: 18; y: 16
                width: parent.width - 36
                spacing: 10
                Text {
                    width: parent.width; wrapMode: Text.Wrap
                    text: inv.conferma ? inv.conferma.titolo.toUpperCase() : ""
                    color: inv.conferma ? inv.conferma.colore : Core.c.critical
                    font.family: Core.car(14, "titles"); font.pixelSize: Core.px(14, "titles"); font.hintingPreference: Core.nitido(14, "titles"); font.letterSpacing: Core.passo(14, "titles", "", 2); font.bold: true
                }
                Text {
                    width: parent.width; wrapMode: Text.Wrap
                    text: inv.conferma ? inv.conferma.testo : ""
                    color: Core.c.text
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                }
                Text {
                    visible: !!(inv.conferma && inv.conferma.nota)
                    width: parent.width; wrapMode: Text.Wrap
                    text: inv.conferma && inv.conferma.nota ? inv.conferma.nota : ""
                    color: Core.c.maintenance
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
                Row {
                    anchors.right: parent.right
                    spacing: 8
                    Pulsante { implicitHeight: Core.alto(30); dimensione: 12; contorno: true; testo: Core.tr("ui.annulla"); onPremuto: { inv.conferma = null; lista.forceActiveFocus() } }
                    Pulsante {
                        id: siConferma
                        implicitHeight: Core.alto(30); dimensione: 12
                        accento: true; colore: inv.conferma ? inv.conferma.colore : Core.c.critical
                        testo: inv.conferma ? inv.conferma.pulsante : ""
                        onPremuto: {
                            const a = inv.conferma ? inv.conferma.azione : null
                            inv.conferma = null
                            if (a) a()
                            lista.forceActiveFocus()
                        }
                    }
                }
            }
        }
    }
}
