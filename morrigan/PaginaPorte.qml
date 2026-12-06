// Morrigan — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Porte: port scan con nmap di host, indirizzi o reti (anche dall'inventario
// di Core:WM), con profili; porte aperte e chiuse rispetto allo scan
// precedente dello stesso bersaglio; analisi delle porte (note) e CVE dei
// servizi, con il passaggio alla pagina CVE.
import QtQuick

Item {
    id: pag
    readonly property var s: Core.risultati.ports
    readonly property var cambi: s && s.changes ? s.changes : null
    readonly property var aperte: cambi ? (cambi.opened_ports || []).map(p => p.host + "|" + p.proto + "|" + p.port) : []
    property string profilo: "quick"
    // CVE ancora aperti nello scan (e quanti critici o alti)
    readonly property var conteggiCVE: {
        let n = 0, g = 0
        for (const h of (s ? s.hosts || [] : []))
            for (const p of (h.ports || []))
                for (const c of (p.cves || []))
                    if (!c.fixed) { n++; if (c.severity === "critical" || c.severity === "high") g++ }
        return [n, g]
    }
    readonly property int nCVE: conteggiCVE[0]
    readonly property int nCVEGravi: conteggiCVE[1]
    readonly property bool privPossibile: Core.strumenti.pkexec === true

    Component.onCompleted: {
        if (Core.bersaglioIniziale) { bersaglio.testo = Core.bersaglioIniziale; Core.bersaglioIniziale = "" }
        else if (s) { bersaglio.testo = s.target; profilo = s.profile || "quick"; porte.testo = s.ports || "" }
    }
    Connections {
        target: Core
        function onBersaglioInizialeChanged() {
            if (Core.bersaglioIniziale) { bersaglio.testo = Core.bersaglioIniziale; Core.bersaglioIniziale = "" }
        }
    }
    function scansiona() {
        if (!bersaglio.testo.trim()) { bersaglio.errore = true; return }
        Core.avvia("ports", bersaglio.testo.trim(), pag.profilo, porte.testo.trim(), priv.acceso)
    }

    Column {
        id: testa
        width: parent.width
        spacing: 10
        Titoletto { width: parent.width; testo: "ui.mr_sez_porte" }
        Row {
            spacing: 12
            CampoTesto {
                id: bersaglio
                width: 330
                etichetta: Core.tr("ui.mr_bersaglio")
                onInvio: pag.scansiona()
            }
            Column {
                spacing: 5
                Text { text: Core.tr("ui.mr_dall_inventario"); color: Core.c.dim_text; font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2 }
                Tendina {
                    width: 260
                    vuoto: Core.tr("ui.mr_scegli_host")
                    voci: Core.host.map(h => ({ id: h.name, text: h.name, dettaglio: h.address || "" }))
                    onScelto: v => bersaglio.testo = v
                }
            }
            CampoTesto {
                id: porte
                width: 170
                etichetta: Core.tr("ui.mr_porte_opz")
                onInvio: pag.scansiona()
            }
        }
        Row {
            spacing: 8
            Text { anchors.verticalCenter: parent.verticalCenter; text: Core.tr("ui.mr_profilo"); color: Core.c.dim_text; font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2; rightPadding: 4 }
            Repeater {
                model: ["discovery", "quick", "full", "footprint", "vuln"]
                Pulsante {
                    required property var modelData
                    implicitHeight: 28
                    dimensione: 12
                    accento: pag.profilo === modelData
                    contorno: pag.profilo !== modelData
                    testo: Core.tr("ui.mr_profilo_" + modelData)
                    onPremuto: pag.profilo = modelData
                }
            }
            Item { width: 14; height: 1 }
            Interruttore {
                id: priv
                y: 2
                acceso: false
                attivo: pag.privPossibile
                testo: Core.tr("ui.mr_con_privilegi")
            }
            Item { width: 14; height: 1 }
            Pulsante {
                implicitHeight: 30
                accento: true
                testo: Core.tr("ui.mr_scansiona")
                enabled: Core.lavoro === null && Core.strumenti.nmap !== false
                opacity: enabled ? 1 : 0.5
                onPremuto: pag.scansiona()
            }
        }
        Text {
            width: parent.width
            wrapMode: Text.WordWrap
            text: Core.tr("ui.mr_profilo_aiuto_" + pag.profilo) + " " + Core.tr(priv.acceso ? "ui.mr_porte_priv" : "ui.mr_porte_nopriv")
            color: Core.c.dim_text
            font.family: Core.fontMono; font.pixelSize: 11
        }
        Text {
            visible: pag.s !== null
            width: parent.width
            wrapMode: Text.WordWrap
            text: !pag.s ? "" : Core.tr("ui.mr_ultimo", Core.quando(pag.s.started), pag.s.target)
                  + " · " + Core.tr("ui.mr_profilo_" + (pag.s.profile || "quick")) + " · " + Core.durata((new Date(pag.s.finished) - new Date(pag.s.started)) / 1000)
                  + (!pag.cambi ? " · " + Core.tr("ui.mr_primo_scan")
                     : " · " + Core.tr("ui.mr_cambi_porte", (pag.cambi.opened_ports || []).length, (pag.cambi.closed_ports || []).length,
                                       (pag.cambi.new_hosts || []).length, (pag.cambi.gone_hosts || []).length))
            color: Core.c.text
            font.family: Core.fontMono; font.pixelSize: 12
        }
        Text {
            visible: pag.cambi !== null && ((pag.cambi.closed_ports || []).length + (pag.cambi.gone_hosts || []).length) > 0
            width: parent.width
            wrapMode: Text.WordWrap
            text: !pag.cambi ? "" : (pag.cambi.closed_ports || []).map(p => Core.tr("ui.mr_c_porta_chiusa", p.host, p.port + "/" + p.proto, p.service || "")).concat(
                  (pag.cambi.gone_hosts || []).map(h => Core.tr("ui.mr_c_host_sparito", h))).join("\n")
            color: Core.c.dim_text
            font.family: Core.fontMono; font.pixelSize: 11
        }
        // CVE: ricerca per lo scan mostrato (i profili footprint e vuln la fanno da soli)
        Row {
            visible: pag.s !== null && !pag.s.error && pag.s.profile !== "discovery"
            spacing: 10
            Pulsante {
                implicitHeight: 26
                dimensione: 12
                contorno: true
                testo: Core.tr(pag.s && pag.s.cve_checked ? "ui.mr_cve_aggiorna" : "ui.mr_cve_cerca")
                enabled: Core.lavoro === null
                opacity: enabled ? 1 : 0.5
                onPremuto: Core.avviaCVE(pag.s.id, !!pag.s.cve_checked, "ports")
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: !pag.s ? "" : pag.s.cve_error ? pag.s.cve_error
                      : pag.s.cve_checked ? Core.tr("ui.mr_cve_sintesi", pag.nCVE, pag.nCVEGravi, Core.quando(pag.s.cve_checked))
                      : Core.tr("ui.mr_cve_mai")
                color: pag.s && pag.s.cve_error ? Core.c.critical : pag.nCVEGravi > 0 ? Core.c.critical : Core.c.dim_text
                font.family: Core.fontMono; font.pixelSize: 11
            }
        }
        Text {
            visible: pag.s !== null && !!pag.s.error
            width: parent.width
            wrapMode: Text.WordWrap
            text: pag.s && pag.s.error ? pag.s.error : ""
            color: Core.c.critical
            font.family: Core.fontMono; font.pixelSize: 12
        }
    }

    ListView {
        id: lista
        anchors { left: parent.left; right: parent.right; top: testa.bottom; topMargin: 12; bottom: parent.bottom }
        clip: true
        spacing: 14
        boundsBehavior: Flickable.StopAtBounds
        model: pag.s ? (pag.s.hosts || []) : []
        delegate: Column {
            id: h
            required property var modelData
            readonly property var porte: (modelData.ports || [])
            readonly property bool nuovo: pag.cambi !== null && (pag.cambi.new_hosts || []).indexOf(modelData.address) >= 0
            width: lista.width
            spacing: 2
            Row {
                spacing: 10
                Text {
                    text: h.modelData.address
                    color: h.nuovo ? Core.c.critical : Core.c.accent
                    font.family: Core.fontMono; font.pixelSize: 14; font.weight: Font.Bold
                }
                Text {
                    anchors.baseline: parent.children[0].baseline
                    text: [h.modelData.hostname, h.modelData.name ? "« " + h.modelData.name + " »" : "", h.nuovo ? Core.tr("ui.mr_nuovo") : ""].filter(x => x).join("  ")
                    color: h.nuovo ? Core.c.critical : Core.c.text
                    font.family: Core.fontTitoli; font.pixelSize: 12
                }
                Text {
                    anchors.baseline: parent.children[0].baseline
                    text: [h.modelData.mac ? h.modelData.mac + (h.modelData.vendor ? " " + h.modelData.vendor : "") : "", h.modelData.os || "",
                           h.modelData.status !== "up" ? h.modelData.status : ""].filter(x => x).join(" · ")
                    color: Core.c.dim_text
                    font.family: Core.fontMono; font.pixelSize: 11
                }
            }
            // note dell'host (SMB e script dell'host)
            Repeater {
                model: h.modelData.notes || []
                Testo {
                    required property var modelData
                    x: 12
                    width: lista.width - 12
                    wrapMode: TextEdit.Wrap
                    text: "▲ " + Core.testoNota(modelData)
                    color: Core.coloreGravita(modelData.severity)
                    font.family: Core.fontMono; font.pixelSize: 11
                }
            }
            Text {
                visible: h.porte.length === 0 && pag.s && pag.s.profile !== "discovery"
                text: Core.tr("ui.mr_nessuna_porta")
                color: Core.c.dim_text
                font.family: Core.fontMono; font.pixelSize: 11
                leftPadding: 12
            }
            Repeater {
                model: h.porte
                Column {
                    id: p
                    required property var modelData
                    readonly property bool aperta: modelData.state === "open"
                    readonly property bool nuova: pag.aperte.indexOf(h.modelData.address + "|" + modelData.proto + "|" + modelData.port) >= 0
                    readonly property var script: Object.keys(modelData.scripts || {})
                    Row {
                        x: 12
                        height: 22
                        Text { width: 90; anchors.verticalCenter: parent.verticalCenter; text: p.modelData.port + "/" + p.modelData.proto; color: p.nuova ? Core.c.critical : Core.c.text; font.family: Core.fontMono; font.pixelSize: 12; font.weight: p.nuova ? Font.Bold : Font.Normal }
                        Text { width: 110; anchors.verticalCenter: parent.verticalCenter; text: p.modelData.state + (p.nuova ? " · " + Core.tr("ui.mr_nuova") : ""); color: p.nuova ? Core.c.critical : p.aperta ? "#39ff88" : Core.c.dim_text; font.family: Core.fontMono; font.pixelSize: 12 }
                        Text { width: 150; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: p.modelData.service || ""; color: Core.c.text; font.family: Core.fontMono; font.pixelSize: 12 }
                        Text {
                            width: lista.width - 12 - 90 - 110 - 150
                            anchors.verticalCenter: parent.verticalCenter
                            elide: Text.ElideRight
                            text: [p.modelData.product, p.modelData.version].filter(x => x).join(" ")
                            color: Core.c.dim_text
                            font.family: Core.fontMono; font.pixelSize: 12
                        }
                    }
                    // analisi della porta
                    Repeater {
                        model: p.modelData.notes || []
                        Testo {
                            required property var modelData
                            x: 102
                            width: lista.width - 110
                            wrapMode: TextEdit.Wrap
                            text: "▲ " + Core.testoNota(modelData)
                            color: Core.coloreGravita(modelData.severity)
                            font.family: Core.fontMono; font.pixelSize: 11
                        }
                    }
                    // CVE del servizio: il più grave e il conteggio; il clic apre la pagina CVE
                    Item {
                        readonly property var aperti: (p.modelData.cves || []).filter(c => !c.fixed)
                        readonly property int corretti: (p.modelData.cves || []).length - aperti.length
                        visible: (p.modelData.cves || []).length > 0
                        x: 102
                        width: rigaCVE.implicitWidth; height: visible ? 20 : 0
                        Text {
                            id: rigaCVE
                            anchors.verticalCenter: parent.verticalCenter
                            text: (parent.aperti.length ? Core.tr("ui.mr_cve_porta", parent.aperti.length, parent.aperti[0].id, (parent.aperti[0].score || 0).toFixed(1))
                                                        : Core.tr("ui.mr_cve_porta_nessuno"))
                                  + (parent.corretti ? "  ·  " + Core.tr("ui.mr_cve_porta_corretti", parent.corretti, (p.modelData.cves[0].distro || "")) : "")
                                  + "  ›"
                            color: parent.aperti.length ? Core.coloreCVE(parent.aperti[0].severity) : "#39ff88"
                            font.family: Core.fontMono; font.pixelSize: 11; font.underline: areaCVE.containsMouse
                        }
                        MouseArea {
                            id: areaCVE
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: { Core.fonteCVE = "ports"; Core.filtroCVE = h.modelData.address + " " + p.modelData.port + "/" + p.modelData.proto; Core.pagina = "cve" }
                        }
                    }
                    // uscita degli script NSE (profili completo, footprint, vuln), le prime righe
                    Repeater {
                        model: p.script
                        Text {
                            required property var modelData
                            x: 102
                            width: lista.width - 110
                            wrapMode: Text.WrapAnywhere
                            maximumLineCount: 4
                            elide: Text.ElideRight
                            text: modelData + ": " + p.modelData.scripts[modelData]
                            color: Core.c.dim_text
                            font.family: Core.fontMono; font.pixelSize: 10
                        }
                    }
                }
            }
            Rectangle { width: lista.width; height: 1; color: Core.c.inactive_line }
        }
        Text {
            anchors.centerIn: parent
            visible: lista.count === 0 && Core.lavoro === null
            text: pag.s && !pag.s.error ? Core.tr("ui.mr_nessun_host") : Core.tr("ui.mr_porte_vuota")
            color: Core.c.dim_text
            font.family: Core.fontTitoli; font.pixelSize: 13
        }
    }
}
