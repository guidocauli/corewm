// Monarch — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Inventario degli host: tabella con gruppo, ambiente, indirizzo e stato
// (ssh/ping); l'host scelto si modifica a destra (hosts.local.toml), si
// apre, si scansiona con Morrigan, si toglie; nuovi host.
import QtQuick
import Quickshell

Item {
    id: pag
    property string filtro: ""
    property real ultimaPressione: 0
    property string scelto: ""
    readonly property var host: Core.hosts.find(h => h.name === scelto) || null
    function apriCon(o) { if (o.host) scelto = o.host }
    readonly property var briciole: scelto ? [scelto] : []
    function vaiBriciola(i) { if (i < 0) scelto = "" }
    Component.onCompleted: { Core.caricaHost(); Core.controllaHost() }
    Timer { interval: 30000; running: true; repeat: true; onTriggered: Core.controllaHost() }

    readonly property var elenco: {
        const q = filtro.trim().toLowerCase()
        const c = t => t && String(t).toLowerCase().indexOf(q) >= 0
        return Core.hosts.filter(h => !q || c(h.name) || c(h.address) || c(h.group) || c(h.environment) || c(h.type) || c(h.purpose) || c(h.notes))
    }
    // campi modificabili: chiave di hosts.toml, testo, valore attuale
    readonly property var campi: [
        ["address", "ui.mo_h_indirizzo"], ["user", "ui.mo_h_utente"], ["port", "ui.mo_h_porta"],
        ["protocol", "ui.mo_h_protocollo"], ["group", "ui.mo_h_gruppo"], ["environment", "ui.mo_h_ambiente"],
        ["type", "ui.mo_h_tipo"], ["purpose", "ui.mo_h_scopo"], ["key", "ui.mo_h_chiave"], ["jump", "ui.mo_h_jump"], ["notes", "ui.mo_h_note"]
    ]
    function valore(h, k) {
        if (!h) return ""
        const v = k === "type" ? h.type : h[k]
        return v === undefined || v === null || v === 0 ? "" : String(v)
    }
    function salva() {
        if (!host) return
        const coppie = []
        for (let i = 0; i < campi.length; i++) {
            const k = campi[i][0], nuovo = editor.itemAt(i).testo.trim()
            if (nuovo !== valore(host, k)) coppie.push(k + "=" + nuovo)
        }
        if (coppie.length) Core.esegui(["host-set", host.name].concat(coppie), () => Core.caricaHost())
    }
    function statoColore(n) {
        const st = Core.statoHost[n]
        return !st ? Core.c.dim_text : st.state === "up" || st.state === "ssh" ? "#39ff88" : st.state === "ping" ? Core.c.accent : Core.c.critical
    }

    Flow {
        id: testa
        width: parent.width
        spacing: 10
        Smussato {
            width: Math.min(300, testa.width); height: 30; smusso: 6
            riempimento: Core.c.surface
            linea: campo.activeFocus ? Core.c.accent : Core.c.inactive_line
            TextInput {
                id: campo
                anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                verticalAlignment: TextInput.AlignVCenter
                color: Core.c.text
                font.family: Core.fontMono; font.pixelSize: 12
                clip: true
                onTextChanged: pag.filtro = text
                Text { visible: !parent.text; anchors.verticalCenter: parent.verticalCenter; text: Core.tr("ui.host_cerca"); color: Core.c.dim_text; font: parent.font }
            }
        }
        Pulsante { implicitHeight: 30; dimensione: 12; contorno: true; testo: Core.tr("ui.mo_controlla"); onPremuto: Core.controllaHost() }
        Smussato {
            width: 200; height: 30; smusso: 6
            riempimento: Core.c.surface
            linea: nuovoNome.activeFocus ? Core.c.accent : Core.c.inactive_line
            TextInput {
                id: nuovoNome
                anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                verticalAlignment: TextInput.AlignVCenter
                color: Core.c.text
                font.family: Core.fontMono; font.pixelSize: 12
                clip: true
                Keys.onReturnPressed: aggiungi.premuto()
                Text { visible: !parent.text; anchors.verticalCenter: parent.verticalCenter; text: Core.tr("ui.mo_nuovo_host"); color: Core.c.dim_text; font: parent.font }
            }
        }
        Pulsante {
            id: aggiungi
            implicitHeight: 30; dimensione: 12
            accento: /^[A-Za-z0-9][A-Za-z0-9.-]*$/.test(nuovoNome.text.trim())
            testo: Core.tr("ui.mo_aggiungi")
            onPremuto: {
                const n = nuovoNome.text.trim()
                if (!accento) return
                Core.esegui(["host-set", n, "address=" + n], () => { Core.caricaHost(); pag.scelto = n })
                nuovoNome.text = ""
            }
        }
    }

    // --- tabella ---
    readonly property real largT: width * 0.56
    Row {
        id: intest
        anchors { top: testa.bottom; topMargin: 12 }
        x: 6
        Repeater {
            model: [["ui.mo_h_nome", 0.28], ["ui.mo_h_gruppo", 0.2], ["ui.mo_h_ambiente", 0.17], ["ui.mo_h_indirizzo", 0.35]]
            Testo {
                required property var modelData
                width: (pag.largT - 12) * modelData[1]
                text: Core.tr(modelData[0]).toUpperCase()
                color: Core.c.dim_text
                font.family: Core.fontTitoli; font.pixelSize: 10; font.letterSpacing: 2
            }
        }
    }
    ListView {
        id: lista
        anchors { top: intest.bottom; topMargin: 6; left: parent.left; bottom: parent.bottom }
        width: pag.largT
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: pag.elenco
        delegate: Rectangle {
            id: riga
            required property var modelData
            required property int index
            width: lista.width; height: 28
            color: pag.scelto === modelData.name ? Core.alfa(Core.c.accent, 0.2) : (index % 2 ? Core.alfa(Core.c.surface, 0.5) : "transparent")
            Row {
                x: 6
                anchors.verticalCenter: parent.verticalCenter
                Item {
                    width: (pag.largT - 12) * 0.28; height: 20
                    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 4; color: pag.statoColore(riga.modelData.name) }
                    Testo {
                        x: 14; width: parent.width - 16; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                        text: riga.modelData.name + (riga.modelData.maintenance ? " ⚠" : "")
                        color: riga.modelData.maintenance ? Core.c.maintenance : Core.c.text
                        font.family: Core.fontMono; font.pixelSize: 12
                    }
                }
                Testo { width: (pag.largT - 12) * 0.2; elide: Text.ElideRight; text: riga.modelData.group || "—"; color: Core.c.dim_text; font.family: Core.fontMono; font.pixelSize: 11 }
                Testo { width: (pag.largT - 12) * 0.17; elide: Text.ElideRight; text: riga.modelData.environment || "—"; color: riga.modelData.color || Core.c.dim_text; font.family: Core.fontMono; font.pixelSize: 11 }
                Testo {
                    width: (pag.largT - 12) * 0.35; elide: Text.ElideLeft
                    text: (riga.modelData.user ? riga.modelData.user + "@" : "") + (riga.modelData.address || riga.modelData.url || "") + (riga.modelData.port ? ":" + riga.modelData.port : "")
                    color: Core.c.dim_text; font.family: Core.fontMono; font.pixelSize: 11
                }
            }
            // la pressione sceglie la riga e passa oltre (il testo sotto resta
            // selezionabile); due pressioni ravvicinate sulla stessa riga aprono ssh
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                onPressed: (m) => {
                    const ora = Date.now()
                    if (pag.scelto === riga.modelData.name && ora - pag.ultimaPressione < 400) Core.esegui(["ssh", riga.modelData.name])
                    pag.scelto = riga.modelData.name
                    pag.ultimaPressione = ora
                    m.accepted = false
                }
            }
        }
    }

    // --- host scelto ---
    Flickable {
        anchors { top: testa.bottom; topMargin: 12; left: lista.right; leftMargin: 18; right: parent.right; bottom: parent.bottom }
        contentHeight: dett.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        visible: !!pag.host
        Column {
            id: dett
            width: parent.width
            spacing: 8
            Testo {
                text: pag.host ? pag.host.name : ""
                color: Core.c.accent
                font.family: Core.fontTitoli; font.pixelSize: 16; font.bold: true
            }
            Testo {
                readonly property var st: pag.host ? Core.statoHost[pag.host.name] : null
                text: st ? Core.tr("ui.mo_h_stato", st.state, st.ms) : Core.tr("ui.mo_h_stato_ignoto")
                color: pag.host ? pag.statoColore(pag.host.name) : Core.c.dim_text
                font.family: Core.fontMono; font.pixelSize: 11
            }
            Flow {
                width: parent.width
                spacing: 6
                Pulsante { implicitHeight: 28; dimensione: 11; accento: true; testo: Core.tr("ui.mo_connetti"); onPremuto: Core.esegui(pag.host.protocol && pag.host.protocol !== "ssh" && pag.host.url ? ["open", pag.host.url] : ["ssh", pag.host.name]) }
                Pulsante { implicitHeight: 28; dimensione: 11; testo: Core.tr("ui.host_sftp"); onPremuto: Core.esegui(["sftp", pag.host.name]) }
                Pulsante {
                    visible: Core.morrigan !== ""
                    implicitHeight: 28; dimensione: 11
                    testo: Core.tr("ui.mo_scansiona")
                    onPremuto: Core.apriMorrigan(["--scan", pag.host.name])
                }
                Pulsante {
                    implicitHeight: 28; dimensione: 11
                    colore: Core.c.maintenance
                    accento: !!pag.host && pag.host.maintenance
                    testo: Core.tr("ui.host_manutenzione")
                    onPremuto: Core.esegui(["host-set", pag.host.name, "maintenance", pag.host.maintenance ? "off" : "on"], () => Core.caricaHost())
                }
                Pulsante {
                    implicitHeight: 28; dimensione: 11
                    colore: Core.c.critical; contorno: true
                    testo: Core.tr("ui.mo_togli")
                    onPremuto: Core.esegui(["host-del", pag.host.name, "--local"], () => { pag.scelto = ""; Core.caricaHost() })
                }
            }
            Repeater {
                id: editor
                model: pag.campi
                CampoTesto {
                    required property var modelData
                    width: dett.width
                    etichetta: Core.tr(modelData[1])
                    // il valore dell'host scelto (anche dopo una modifica a mano)
                    readonly property string sorgente: pag.valore(pag.host, modelData[0])
                    onSorgenteChanged: testo = sorgente
                    Component.onCompleted: testo = sorgente
                    onInvio: pag.salva()
                }
            }
            Row {
                spacing: 8
                Pulsante { implicitHeight: 30; dimensione: 12; accento: true; testo: Core.tr("ui.mo_salva"); onPremuto: pag.salva() }
                Testo {
                    anchors.verticalCenter: parent.verticalCenter
                    text: pag.host ? Core.tr("ui.mo_h_origine", pag.host.origin || "—") : ""
                    color: Core.c.dim_text
                    font.family: Core.fontMono; font.pixelSize: 10
                }
            }
        }
    }
}
