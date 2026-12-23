// Monarch — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Inventario degli host: quello condiviso con le Impostazioni di Core:WM
// (InventarioHost.qml), più le connessioni di RexDesk ad albero sotto i gruppi
// e, scelta una, il suo dettaglio a destra (connetti, importa
// nell'inventario).
import QtQuick
import Quickshell

Item {
    id: pag
    property var rexScelto: null           // connessione di RexDesk nel pannello
    property var rexAperti: ({})           // gruppi di RexDesk aperti (percorso → true)
    readonly property string filtro: inv.filtro
    readonly property var briciole: inv.nuovo ? [Core.tr("ui.mo_inv_nuovo")] : inv.scelto ? [inv.scelto] : rexScelto ? ["RexDesk", rexScelto.name] : []
    function apriCon(o) { if (o.host) inv.scegli(o.host) }
    function vaiBriciola(i) { if (i < 0) { inv.liberaPannello(); rexScelto = null } }
    function scegli(n) { rexScelto = null; inv.scegli(n) }
    Component.onCompleted: Core.caricaRexDesk()
    // RexDesk può cambiare mentre si guarda: si rilegge ogni tanto (file piccolo)
    Timer { interval: 20000; running: Core.rexdesk.installed && pag.visible; repeat: true; onTriggered: Core.caricaRexDesk() }

    // lo stato degli host: Monarch non ha il controllo continuo della shell
    Timer { interval: 30000; running: pag.visible; repeat: true; onTriggered: Core.invControlla() }

    InventarioHost {
        id: inv
        anchors.fill: parent
        extraSinistra: Core.rexdesk.installed ? cRexAlbero : null
        extraDettaglio: cRexDettaglio
        extraAttivo: !!pag.rexScelto
        onSceltoHost: pag.rexScelto = null
        conMonitor: true
        onMonitora: n => { Core.scegliHost(n); Core.naviga("system", null, null) }
        onApriLog: l => { if (l.length) Core.naviga("logs", null, { host: l }) }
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
    function scegliRex(s) { inv.liberaPannello(); inv.latoAperto = false; rexScelto = s }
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
        Core.esegui(a, c => { if (c === 0) { Core.invCarica(); Qt.callLater(() => pag.scegli(n)) } })
    }

    component Riga: Row {
        property string chiave: ""
        property string valore: ""
        visible: valore !== ""
        spacing: 8
        Text { width: 90; text: parent.chiave; color: Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text") }
        Testo { width: Math.max(80, (parent.parent ? parent.parent.width : 300) - 110); text: parent.valore; color: Core.c.text; wrapMode: Text.Wrap; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text") }
    }
    component Sezione: Text {
        color: Core.c.dim_text
        topPadding: 6
        font.family: Core.car(10, "titles"); font.pixelSize: Core.px(10, "titles"); font.hintingPreference: Core.nitido(10, "titles"); font.letterSpacing: Core.passo(10, "titles", "", 2)
    }
    Component {
        id: cRexAlbero
        // --- RexDesk: connessioni ad albero --------------------------------------------
        Smussato {
            id: boxRex
            anchors.fill: parent
            riempimento: Core.alfa(Core.c.surface, 0.6)
            linea: Core.alfa(Core.c.accent, 0.5)
            smusso: 8
            Item {
                id: testaRex
                x: 8; y: 6
                width: parent.width - 16; height: Core.alto(24)
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "REXDESK  ·  " + (Core.rexdesk.total || 0)
                    color: Core.c.accent
                    font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles", "", 2); font.bold: true
                }
                Row {
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: 4
                    Pulsante {
                        implicitHeight: Core.alto(22); dimensione: 10; contorno: true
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
                        implicitHeight: Core.alto(22); dimensione: 10; contorno: true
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
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }
            ListView {
                BarraScorrimento {}
                id: alberoRex
                anchors { left: parent.left; right: parent.right; top: testaRex.bottom; bottom: parent.bottom; margins: 8; topMargin: 4 }
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: pag.rexRighe
                delegate: Rectangle {
                    id: rr
                    required property var modelData
                    width: alberoRex.width; height: Core.alto(23)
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
                        font.pixelSize: Core.px(11, "titles")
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
                        font.family: Core.car(rr.gruppo ? 11 : 12, rr.gruppo ? "titles" : "text")
                        font.pixelSize: Core.px(rr.gruppo ? 11 : 12, rr.gruppo ? "titles" : "text")
                        font.hintingPreference: Core.nitido(rr.gruppo ? 11 : 12, rr.gruppo ? "titles" : "text")
                        font.letterSpacing: Core.passo(rr.gruppo ? 11 : 12, rr.gruppo ? "titles" : "text")
                        font.bold: rr.gruppo
                        font.italic: rr.gruppo && rr.modelData.n.path === "\u0000"
                    }
                    Text {
                        id: conto
                        anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                        text: rr.gruppo ? rr.modelData.n.count : (rr.modelData.s.protocol !== "ssh" ? rr.modelData.s.protocol.toUpperCase() : "")
                        visible: text !== ""
                        color: Core.c.dim_text
                        font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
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
    Component {
        id: cRexDettaglio
        // --- connessione di RexDesk -----------------------------------------------------
        Flickable {
            BarraScorrimento {}
            anchors.fill: parent
            contentHeight: rexDett.height + 20
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: rexDett
                readonly property var s: pag.rexScelto || ({})
                width: Math.min(parent.width - 8, 640)
                spacing: 6
                Text {
                    text: "REXDESK"
                    color: Core.c.dim_text
                    font.family: Core.car(10, "titles"); font.pixelSize: Core.px(10, "titles"); font.hintingPreference: Core.nitido(10, "titles"); font.letterSpacing: Core.passo(10, "titles", "", 3)
                }
                Testo {
                    width: parent.width; wrapMode: Text.Wrap
                    text: (rexDett.s.favorite ? "★ " : "") + (rexDett.s.name || "")
                    color: rexDett.s.color || Core.c.accent
                    font.family: Core.car(17, "titles"); font.pixelSize: Core.px(17, "titles"); font.hintingPreference: Core.nitido(17, "titles"); font.letterSpacing: Core.passo(17, "titles"); font.bold: true
                }
                Testo {
                    text: (rexDett.s.protocol || "").toUpperCase() + "  ·  " + (rexDett.s.user ? rexDett.s.user + "@" : "") + (rexDett.s.host || "") + (rexDett.s.port ? ":" + rexDett.s.port : "")
                    color: Core.c.text
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                }
                Flow {
                    width: parent.width
                    spacing: 6
                    topPadding: 4
                    Pulsante { implicitHeight: Core.alto(28); dimensione: 11; accento: true; testo: Core.tr("ui.mo_connetti"); onPremuto: pag.rexConnetti(rexDett.s) }
                    Pulsante {
                        visible: !pag.rexNoto
                        implicitHeight: Core.alto(28); dimensione: 11; contorno: true
                        testo: Core.tr("ui.mo_rex_importa")
                        onPremuto: pag.rexImporta(rexDett.s)
                    }
                    Pulsante {
                        visible: !!pag.rexNoto
                        implicitHeight: Core.alto(28); dimensione: 11; contorno: true
                        testo: Core.tr("ui.mo_rex_nell_inventario", pag.rexNoto ? pag.rexNoto.name : "")
                        onPremuto: pag.scegli(pag.rexNoto.name)
                    }
                    Pulsante {
                        visible: !!Core.rexdesk.binary
                        implicitHeight: Core.alto(28); dimensione: 11; contorno: true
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
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
                Text {
                    width: parent.width; wrapMode: Text.Wrap
                    topPadding: 8
                    text: Core.tr("ui.mo_rex_nota")
                    color: Core.c.dim_text
                    font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                }
            }
        }
    }
}
