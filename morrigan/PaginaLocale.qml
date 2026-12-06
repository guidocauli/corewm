// Morrigan — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Locale: audit di questa macchina (socket in ascolto ed esposizione,
// firewall, sshd, account, kernel, file SUID), con i problemi nuovi e
// quelli risolti rispetto all'audit precedente.
import QtQuick

Flickable {
    id: pag
    // CVE aperti nei pacchetti (e quanti critici o alti)
    readonly property var nCVE: {
        let n = 0, g = 0
        for (const p of (s ? s.packages || [] : []))
            for (const c of (p.cves || []))
                if (!c.fixed) { n++; if (c.severity === "critical" || c.severity === "high") g++ }
        return [n, g]
    }
    readonly property var s: Core.risultati.local
    readonly property var cambi: s && s.changes ? s.changes : null
    readonly property var nuovi: cambi ? (cambi.new_findings || []).map(f => f.check + "|" + (f.subject || "")) : []
    readonly property bool privPossibile: Core.strumenti.pkexec === true
    contentHeight: col.implicitHeight + 20
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    function testo(f) { return Core.tr.apply(Core, ["ui.mr_f_" + f.check].concat((f.args || []).map(a => a || "—"))) }
    function conta(g) { return pag.s ? (pag.s.findings || []).filter(f => f.severity === g).length : 0 }

    Column {
        id: col
        width: pag.width
        spacing: 10
        Titoletto { width: parent.width; testo: "ui.mr_sez_locale" }
        Text {
            width: parent.width
            wrapMode: Text.WordWrap
            text: Core.tr("ui.mr_locale_aiuto")
            color: Core.c.dim_text
            font.family: Core.fontMono; font.pixelSize: 11
        }
        Row {
            spacing: 14
            Interruttore {
                id: priv
                y: 4
                acceso: false
                attivo: pag.privPossibile
                testo: Core.tr("ui.mr_con_privilegi")
            }
            Pulsante {
                implicitHeight: 32
                accento: true
                testo: Core.tr("ui.mr_esegui_audit")
                enabled: Core.lavoro === null
                opacity: enabled ? 1 : 0.5
                onPremuto: Core.avvia("local", "", "", "", priv.acceso)
            }
        }
        Text {
            visible: pag.s !== null
            width: parent.width
            wrapMode: Text.WordWrap
            text: !pag.s ? "" : Core.tr("ui.mr_ultimo", Core.quando(pag.s.started), pag.s.machine)
                  + (pag.s.privileged ? " · " + Core.tr("ui.mr_privilegiato") : " · " + Core.tr("ui.mr_non_privilegiato"))
                  + (!pag.cambi ? " · " + Core.tr("ui.mr_primo_scan")
                     : " · " + Core.tr("ui.mr_cambi_locale", (pag.cambi.new_findings || []).length, (pag.cambi.resolved || []).length))
            color: Core.c.text
            font.family: Core.fontMono; font.pixelSize: 12
        }
        Text {
            visible: pag.s !== null && !!pag.s.error
            width: parent.width
            wrapMode: Text.WordWrap
            text: pag.s && pag.s.error ? pag.s.error : ""
            color: Core.c.critical
            font.family: Core.fontMono; font.pixelSize: 12
        }
        // riepilogo per gravità
        Row {
            visible: pag.s !== null && !pag.s.error
            spacing: 8
            Repeater {
                model: ["critical", "warning", "info", "ok"]
                Smussato {
                    id: chip
                    required property var modelData
                    width: 150; height: 44
                    smusso: 8
                    riempimento: Core.alfa(Core.coloreGravita(modelData), 0.10)
                    linea: Core.coloreGravita(modelData)
                    Column {
                        anchors.centerIn: parent
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: pag.conta(chip.modelData); color: Core.coloreGravita(chip.modelData); font.family: Core.fontMono; font.pixelSize: 16; font.weight: Font.Bold }
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: Core.tr("ui.mr_grav_" + chip.modelData); color: Core.c.dim_text; font.family: Core.fontTitoli; font.pixelSize: 10; font.letterSpacing: 1 }
                    }
                }
            }
        }

        Titoletto { width: parent.width; testo: "ui.mr_risultati"; visible: pag.s !== null && (pag.s.findings || []).length > 0 }
        Repeater {
            model: pag.s ? (pag.s.findings || []) : []
            Item {
                id: r
                required property var modelData
                readonly property bool nuovo: pag.nuovi.indexOf(modelData.check + "|" + (modelData.subject || "")) >= 0
                width: col.width
                height: Math.max(26, t.implicitHeight + 8)
                Rectangle { width: 4; height: parent.height - 6; anchors.verticalCenter: parent.verticalCenter; color: Core.coloreGravita(r.modelData.severity) }
                Text {
                    id: g
                    x: 12
                    width: 90
                    anchors.verticalCenter: parent.verticalCenter
                    text: Core.tr("ui.mr_grav_" + r.modelData.severity)
                    color: Core.coloreGravita(r.modelData.severity)
                    font.family: Core.fontTitoli; font.pixelSize: 11; font.letterSpacing: 1
                }
                Text {
                    id: t
                    anchors { left: g.right; right: parent.right; verticalCenter: parent.verticalCenter }
                    wrapMode: Text.WordWrap
                    text: pag.testo(r.modelData) + (r.nuovo ? "  · " + Core.tr("ui.mr_nuovo") : "")
                    color: r.nuovo ? Core.c.critical : Core.c.text
                    font.family: Core.fontTitoli; font.pixelSize: 12
                    font.weight: r.nuovo ? Font.DemiBold : Font.Normal
                }
            }
        }
        // risolti da allora
        Titoletto { width: parent.width; testo: "ui.mr_risolti"; visible: pag.cambi !== null && (pag.cambi.resolved || []).length > 0 }
        Repeater {
            model: pag.cambi ? (pag.cambi.resolved || []) : []
            Text {
                required property var modelData
                x: 12
                width: col.width - 12
                wrapMode: Text.WordWrap
                text: "✓ " + pag.testo(modelData)
                color: "#39ff88"
                font.family: Core.fontTitoli; font.pixelSize: 12
            }
        }

        // socket in ascolto
        Titoletto { width: parent.width; testo: "ui.mr_socket"; visible: pag.s !== null && (pag.s.sockets || []).length > 0 }
        Repeater {
            model: pag.s ? (pag.s.sockets || []) : []
            Row {
                required property var modelData
                x: 12
                height: 22
                Text { width: 100; text: modelData.port + "/" + modelData.proto; color: Core.c.text; font.family: Core.fontMono; font.pixelSize: 12 }
                Text { width: 240; elide: Text.ElideRight; text: modelData.address; color: Core.c.dim_text; font.family: Core.fontMono; font.pixelSize: 12 }
                Text { width: 200; elide: Text.ElideRight; text: modelData.process || "—"; color: Core.c.text; font.family: Core.fontMono; font.pixelSize: 12 }
                Text {
                    text: Core.tr("ui.mr_esp_" + modelData.exposure)
                    color: modelData.exposure === "all" ? (Core.c.maintenance || "#ffb020") : Core.c.dim_text
                    font.family: Core.fontTitoli; font.pixelSize: 12
                }
            }
        }
        // pacchetti dei programmi in ascolto e i loro CVE
        Titoletto { width: parent.width; testo: "ui.mr_pacchetti"; visible: pag.s !== null && !pag.s.error }
        Row {
            visible: pag.s !== null && !pag.s.error
            x: 12
            spacing: 10
            Pulsante {
                implicitHeight: 24
                dimensione: 11
                contorno: true
                testo: Core.tr(pag.s && pag.s.cve_checked ? "ui.mr_cve_aggiorna" : "ui.mr_cve_cerca")
                enabled: Core.lavoro === null
                opacity: enabled ? 1 : 0.5
                onPremuto: Core.avviaCVE(pag.s.id, !!pag.s.cve_checked, "local")
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: !pag.s ? "" : pag.s.cve_error ? pag.s.cve_error
                      : (pag.s.packages || []).length === 0 ? Core.tr("ui.mr_pacchetti_nessuno")
                      : pag.s.cve_checked ? Core.tr("ui.mr_cve_sintesi", pag.nCVE[0], pag.nCVE[1], Core.quando(pag.s.cve_checked))
                      : Core.tr("ui.mr_cve_mai")
                color: pag.s && pag.s.cve_error ? Core.c.critical : pag.nCVE[1] > 0 ? Core.c.critical : Core.c.dim_text
                font.family: Core.fontMono; font.pixelSize: 11
            }
        }
        Repeater {
            model: pag.s ? (pag.s.packages || []) : []
            Column {
                id: pk
                required property var modelData
                readonly property var aperti: (modelData.cves || []).filter(c => !c.fixed)
                readonly property int corretti: (modelData.cves || []).length - aperti.length
                x: 12
                width: parent.width - 12
                Row {
                    height: 22
                    Testo { width: 260; elide: Text.ElideRight; text: pk.modelData.name; color: Core.c.text; font.family: Core.fontMono; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
                    Testo { width: 230; elide: Text.ElideRight; text: pk.modelData.version; color: Core.c.dim_text; font.family: Core.fontMono; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
                    Testo {
                        width: pk.width - 490
                        elide: Text.ElideRight
                        anchors.verticalCenter: parent.verticalCenter
                        text: pk.modelData.programs.join(", ") + "  ·  " + pk.modelData.sockets.join(", ")
                        color: pk.modelData.exposure === "all" ? (Core.c.maintenance || "#ffb020") : Core.c.dim_text
                        font.family: Core.fontMono; font.pixelSize: 11
                    }
                }
                Item {
                    visible: (pk.modelData.cves || []).length > 0
                    width: rigaCVE.implicitWidth; height: visible ? 20 : 0
                    Text {
                        id: rigaCVE
                        x: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: (pk.aperti.length ? Core.tr("ui.mr_cve_pacchetto", pk.aperti.length, pk.aperti[0].id, pk.aperti[0].score ? pk.aperti[0].score.toFixed(1) : Core.tr("ui.mr_gravita_" + (pk.aperti[0].severity || "nd")))
                                              : Core.tr("ui.mr_cve_porta_nessuno"))
                              + (pk.corretti ? "  ·  " + Core.tr("ui.mr_cve_porta_corretti", pk.corretti, pk.modelData.cves[0].distro || "") : "") + "  ›"
                        color: pk.aperti.length ? Core.coloreCVE(pk.aperti[0].severity) : "#39ff88"
                        font.family: Core.fontMono; font.pixelSize: 11; font.underline: areaCVE.containsMouse
                    }
                    MouseArea {
                        id: areaCVE
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { Core.fonteCVE = "local"; Core.filtroCVE = pk.modelData.name; Core.pagina = "cve" }
                    }
                }
            }
        }
        Text {
            visible: pag.s !== null && (pag.s.suid || []).length > 0
            width: parent.width
            wrapMode: Text.WordWrap
            text: pag.s ? Core.tr("ui.mr_suid_conta", (pag.s.suid || []).length) : ""
            color: Core.c.dim_text
            font.family: Core.fontMono; font.pixelSize: 11
            topPadding: 8
        }
        Text {
            visible: pag.s === null
            width: parent.width
            topPadding: 40
            horizontalAlignment: Text.AlignHCenter
            text: Core.tr("ui.mr_locale_vuota")
            color: Core.c.dim_text
            font.family: Core.fontTitoli; font.pixelSize: 13
        }
    }
}
