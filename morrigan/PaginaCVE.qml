// Morrigan — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// CVE: i bollettini dei servizi dell'ultimo port scan mostrato o dei
// pacchetti dei servizi in ascolto dell'ultimo audit locale (NVD e OSV),
// uno per riga con gli host e le porte colpiti, ordinati per gravità; a
// destra il bollettino scelto (descrizione, CVSS, fonti, stato nella
// distribuzione, riferimenti). Ricerca, filtro sui corretti dalla
// distribuzione e chiave dell'API NVD.
import QtQuick

Item {
    id: pag
    readonly property var s: Core.risultati[Core.fonteCVE]
    property string scelto: ""
    property bool mostraCorretti: false

    // un CVE per riga, con le porte colpite
    readonly property var tutti: {
        const m = {}
        // audit locale: i pacchetti, con programmi e socket
        for (const p of (s && Core.fonteCVE === "local" ? s.packages || [] : []))
            for (const c of (p.cves || [])) {
                const x = m[c.id] || (m[c.id] = Object.assign({}, c, { porte: [], prodotti: [] }))
                for (const k of (p.sockets || [])) if (x.porte.indexOf(k) < 0) x.porte.push(k)
                const prod = p.name + " " + p.version
                if (x.prodotti.indexOf(prod) < 0) x.prodotti.push(prod)
                if (!c.fixed) x.fixed = false
            }
        for (const h of (s && Core.fonteCVE === "ports" ? s.hosts || [] : []))
            for (const p of (h.ports || []))
                for (const c of (p.cves || [])) {
                    const x = m[c.id] || (m[c.id] = Object.assign({}, c, { porte: [], prodotti: [] }))
                    const dove = h.address + " " + p.port + "/" + p.proto
                    if (x.porte.indexOf(dove) < 0) x.porte.push(dove)
                    const prod = [p.product, (p.version || "").split(" ")[0]].filter(v => v).join(" ")
                    if (prod && x.prodotti.indexOf(prod) < 0) x.prodotti.push(prod)
                    // aperto su almeno una porta: aperto
                    if (!c.fixed) x.fixed = false
                }
        return Object.values(m).sort((a, b) => (a.fixed - b.fixed) || ((b.score || 0) - (a.score || 0)) || (a.id < b.id ? 1 : -1))
    }
    readonly property var elenco: {
        const f = Core.filtroCVE.trim().toLowerCase()
        return tutti.filter(c => (pag.mostraCorretti || !c.fixed)
            && (!f || c.id.toLowerCase().indexOf(f) >= 0 || (c.summary || "").toLowerCase().indexOf(f) >= 0
                || c.porte.some(p => p.toLowerCase().indexOf(f) >= 0) || c.prodotti.some(p => p.toLowerCase().indexOf(f) >= 0)))
    }
    readonly property var cve: {
        for (const c of elenco) if (c.id === scelto) return c
        return elenco.length ? elenco[0] : null
    }
    readonly property int nCorretti: tutti.filter(c => c.fixed).length

    Column {
        id: testa
        width: parent.width
        spacing: 10
        Titoletto { width: parent.width; testo: "ui.mr_sez_cve" }
        // port scan o questa macchina
        Row {
            spacing: 8
            Repeater {
                model: ["ports", "local"]
                Pulsante {
                    required property var modelData
                    implicitHeight: 26
                    dimensione: 12
                    accento: Core.fonteCVE === modelData
                    contorno: Core.fonteCVE !== modelData
                    testo: Core.tr("ui.mr_cve_fonte_" + modelData)
                    onPremuto: { if (Core.fonteCVE !== modelData) { Core.fonteCVE = modelData; Core.filtroCVE = "" } }
                }
            }
        }
        Row {
            spacing: 12
            CampoTesto {
                id: filtro
                width: 330
                etichetta: Core.tr("ui.mr_cve_filtro")
                testo: Core.filtroCVE
                onTestoChanged: Core.filtroCVE = testo
            }
            Interruttore {
                y: 22
                acceso: pag.mostraCorretti
                testo: Core.tr("ui.mr_cve_mostra_corretti", pag.nCorretti)
                onAccesoChanged: pag.mostraCorretti = acceso
            }
            Item { width: 10; height: 1 }
            Pulsante {
                y: 18
                implicitHeight: 28
                dimensione: 12
                accento: !(pag.s && pag.s.cve_checked)
                contorno: !!(pag.s && pag.s.cve_checked)
                testo: Core.tr(pag.s && pag.s.cve_checked ? "ui.mr_cve_aggiorna" : "ui.mr_cve_cerca")
                enabled: Core.lavoro === null && pag.s !== null && !pag.s.error
                opacity: enabled ? 1 : 0.5
                onPremuto: Core.avviaCVE(pag.s.id, !!pag.s.cve_checked, Core.fonteCVE)
            }
        }
        Text {
            width: parent.width
            wrapMode: Text.WordWrap
            text: !pag.s ? Core.tr(Core.fonteCVE === "local" ? "ui.mr_cve_senza_locale" : "ui.mr_cve_senza_scan")
                  : Core.tr("ui.mr_ultimo", Core.quando(pag.s.started), pag.s.target) + " · "
                    + (pag.s.cve_checked ? Core.tr("ui.mr_cve_elenco", pag.tutti.length - pag.nCorretti, pag.nCorretti, Core.quando(pag.s.cve_checked))
                                         : Core.tr("ui.mr_cve_mai"))
            color: Core.c.text
            font.family: Core.fontMono; font.pixelSize: 12
        }
        Text {
            visible: !!(pag.s && pag.s.cve_error)
            width: parent.width
            wrapMode: Text.WordWrap
            text: pag.s && pag.s.cve_error ? pag.s.cve_error : ""
            color: Core.c.critical
            font.family: Core.fontMono; font.pixelSize: 12
        }
        // chiave dell'API NVD: più richieste al minuto
        Row {
            spacing: 10
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Core.tr(Core.strumenti.nvd_key ? "ui.mr_cve_chiave_si" : "ui.mr_cve_chiave_no")
                color: Core.strumenti.nvd_key ? "#39ff88" : Core.c.dim_text
                font.family: Core.fontMono; font.pixelSize: 11
            }
            CampoTesto {
                id: chiave
                visible: !Core.strumenti.nvd_key
                width: 300
                // la chiave non si mostra sullo schermo
                Component.onCompleted: input.echoMode = TextInput.Password
                onInvio: if (testo.trim()) { Core.salvaChiaveNVD(testo.trim()); testo = "" }
            }
            Pulsante {
                anchors.verticalCenter: parent.verticalCenter
                implicitHeight: 24
                dimensione: 11
                contorno: true
                testo: Core.tr(Core.strumenti.nvd_key ? "ui.mr_cve_chiave_togli" : "ui.mr_cve_chiave_salva")
                onPremuto: {
                    if (Core.strumenti.nvd_key) Core.salvaChiaveNVD("")
                    else if (chiave.testo.trim()) { Core.salvaChiaveNVD(chiave.testo.trim()); chiave.testo = "" }
                }
            }
        }
    }

    // --- elenco ---
    ListView {
        id: lista
        anchors { left: parent.left; top: testa.bottom; topMargin: 12; bottom: parent.bottom }
        width: Math.floor(parent.width * 0.46)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: pag.elenco
        delegate: Rectangle {
            id: riga
            required property var modelData
            required property int index
            readonly property bool attivo: pag.cve !== null && pag.cve.id === modelData.id
            width: lista.width
            height: 40
            color: attivo ? Core.alfa(Core.c.accent, 0.18) : (index % 2 ? Core.alfa(Core.c.surface, 0.5) : "transparent")
            Rectangle { width: 3; height: parent.height; color: riga.modelData.fixed ? "#39ff88" : Core.coloreCVE(riga.modelData.severity) }
            Column {
                x: 10; y: 4
                width: parent.width - 14
                Row {
                    spacing: 10
                    Text { width: 140; text: riga.modelData.id; color: Core.c.text; font.family: Core.fontMono; font.pixelSize: 12; font.weight: Font.Bold }
                    Text {
                        width: 90
                        text: riga.modelData.score ? riga.modelData.score.toFixed(1) + " " + Core.tr("ui.mr_gravita_" + riga.modelData.severity)
                              : Core.tr("ui.mr_gravita_" + (riga.modelData.severity || "nd"))
                        color: Core.coloreCVE(riga.modelData.severity)
                        font.family: Core.fontMono; font.pixelSize: 11
                    }
                    Text {
                        width: lista.width - 270
                        elide: Text.ElideRight
                        text: riga.modelData.fixed ? Core.tr("ui.mr_cve_corretto", riga.modelData.distro) : riga.modelData.porte.join(", ")
                        color: riga.modelData.fixed ? "#39ff88" : Core.c.dim_text
                        font.family: Core.fontMono; font.pixelSize: 11
                    }
                }
                Text {
                    width: parent.width
                    elide: Text.ElideRight
                    text: riga.modelData.summary || ""
                    color: Core.c.dim_text
                    font.family: Core.fontMono; font.pixelSize: 10
                }
            }
            MouseArea { anchors.fill: parent; onClicked: pag.scelto = riga.modelData.id }
        }
        Text {
            anchors.centerIn: parent
            visible: lista.count === 0
            width: parent.width - 20
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: Core.tr(pag.tutti.length ? "ui.mr_cve_nessuno_filtro" : pag.s && pag.s.cve_checked ? "ui.mr_cve_nessuno" : "ui.mr_cve_vuoto")
            color: Core.c.dim_text
            font.family: Core.fontTitoli; font.pixelSize: 13
        }
    }

    // --- bollettino scelto ---
    Flickable {
        id: dettaglio
        anchors { left: lista.right; leftMargin: 18; right: parent.right; top: testa.bottom; topMargin: 12; bottom: parent.bottom }
        clip: true
        contentHeight: col.height + 12
        boundsBehavior: Flickable.StopAtBounds
        visible: pag.cve !== null
        Column {
            id: col
            width: dettaglio.width - 8
            spacing: 8
            readonly property var c: pag.cve || ({})
            Testo {
                text: col.c.id || ""
                color: Core.c.accent
                font.family: Core.fontTitoli; font.pixelSize: 18; font.weight: Font.Bold
            }
            Testo {
                width: parent.width
                wrapMode: TextEdit.Wrap
                text: [col.c.score ? "CVSS " + col.c.score.toFixed(1) + " · " + Core.tr("ui.mr_gravita_" + col.c.severity)
                       : Core.tr("ui.mr_gravita_" + (col.c.severity || "nd")),
                       col.c.published ? Core.tr("ui.mr_cve_pubblicato", col.c.published) : "",
                       Core.tr("ui.mr_cve_fonti", (col.c.sources || []).map(x => x.toUpperCase()).join(" + "))].filter(x => x).join("  ·  ")
                color: Core.coloreCVE(col.c.severity)
                font.family: Core.fontMono; font.pixelSize: 12
            }
            Testo {
                visible: !!col.c.vector
                width: parent.width
                wrapMode: TextEdit.WrapAnywhere
                text: col.c.vector || ""
                color: Core.c.dim_text
                font.family: Core.fontMono; font.pixelSize: 11
            }
            Testo {
                visible: !!col.c.distro
                width: parent.width
                wrapMode: TextEdit.Wrap
                text: col.c.fixed ? Core.tr("ui.mr_cve_corretto_lungo", col.c.distro) : Core.tr("ui.mr_cve_aperto_lungo", col.c.distro || "")
                color: col.c.fixed ? "#39ff88" : Core.c.critical
                font.family: Core.fontMono; font.pixelSize: 12
            }
            Testo {
                width: parent.width
                wrapMode: TextEdit.Wrap
                text: col.c.summary || ""
                color: Core.c.text
                font.family: Core.fontMono; font.pixelSize: 12
            }
            Titoletto { width: parent.width; testo: "ui.mr_cve_colpiti" }
            Testo {
                width: parent.width
                wrapMode: TextEdit.Wrap
                text: (col.c.porte || []).join("\n") + ((col.c.prodotti || []).length ? "\n" + col.c.prodotti.join(", ") : "")
                color: Core.c.text
                font.family: Core.fontMono; font.pixelSize: 12
            }
            Titoletto { width: parent.width; testo: "ui.mr_cve_riferimenti" }
            Repeater {
                model: ["https://nvd.nist.gov/vuln/detail/" + (col.c.id || "")].concat(col.c.refs || [])
                Text {
                    required property var modelData
                    width: col.width
                    elide: Text.ElideMiddle
                    text: modelData
                    color: areaRif.containsMouse ? Core.c.accent : Core.c.dim_text
                    font.family: Core.fontMono; font.pixelSize: 11; font.underline: areaRif.containsMouse
                    MouseArea { id: areaRif; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Core.apriURL(parent.modelData) }
                }
            }
        }
    }
}
