// Morrigan — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Rete: scoperta dei dispositivi della LAN (arp-scan con pkexec, oppure
// senza privilegi con nmap -sn e la tabella ARP), confronto con lo scan
// precedente, dispositivi noti, port scan di un dispositivo.
import QtQuick

Item {
    id: pag
    readonly property var s: Core.risultati.arp
    readonly property var cambi: s && s.changes ? s.changes : null
    readonly property var nuovi: cambi ? (cambi.new_devices || []).map(d => d.mac) : []
    readonly property bool privPossibile: Core.strumenti["arp-scan"] === true && Core.strumenti.pkexec === true
    property string rete: Core.reti.length ? Core.reti[0].cidr : ""
    property string inModifica: ""

    Column {
        id: testa
        width: parent.width
        spacing: 10
        Titoletto { width: parent.width; testo: "ui.mr_sez_rete" }
        Text {
            width: parent.width
            wrapMode: Text.WordWrap
            text: Core.tr("ui.mr_rete_aiuto")
            color: Core.c.dim_text
            font.family: Core.fontMono; font.pixelSize: 11
        }
        Row {
            spacing: 14
            Tendina {
                id: scelta
                width: 340
                valore: pag.rete
                vuoto: Core.tr("ui.mr_nessuna_rete")
                voci: Core.reti.map(r => ({ id: r.cidr, text: r.interface + " · " + r.cidr, dettaglio: r.hosts + " " + Core.tr("ui.mr_indirizzi") }))
                onScelto: v => pag.rete = v
            }
            Interruttore {
                id: priv
                y: 5
                acceso: pag.privPossibile
                attivo: pag.privPossibile
                testo: Core.tr("ui.mr_con_privilegi")
            }
            Pulsante {
                y: 1
                implicitHeight: 32
                accento: true
                testo: Core.tr("ui.mr_scansiona")
                enabled: Core.lavoro === null && pag.rete !== ""
                opacity: enabled ? 1 : 0.5
                onPremuto: Core.avvia("arp", pag.rete, "", "", priv.acceso)
            }
        }
        // ultimo scan e cambiamenti
        Text {
            visible: pag.s !== null
            width: parent.width
            wrapMode: Text.WordWrap
            text: !pag.s ? "" : Core.tr("ui.mr_ultimo", Core.quando(pag.s.started), pag.s.target)
                  + " · " + Core.tr("ui.mr_n_dispositivi", (pag.s.devices || []).length)
                  + (pag.s.privileged ? "" : " · " + Core.tr("ui.mr_non_privilegiato"))
                  + (!pag.cambi ? " · " + Core.tr("ui.mr_primo_scan")
                     : " · " + Core.tr("ui.mr_cambi_rete", (pag.cambi.new_devices || []).length, (pag.cambi.gone_devices || []).length, (pag.cambi.moved_ip || []).length))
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
        // dispositivi spariti
        Text {
            visible: pag.cambi !== null && (pag.cambi.gone_devices || []).length > 0
            width: parent.width
            wrapMode: Text.WordWrap
            text: pag.cambi ? Core.tr("ui.mr_spariti", (pag.cambi.gone_devices || []).map(d => d.ip + " (" + d.mac + ")").join(", ")) : ""
            color: Core.c.dim_text
            font.family: Core.fontMono; font.pixelSize: 11
        }
    }

    // --- tabella ---
    readonly property var colonne: [130, 160, 0, 200, 210]
    Row {
        id: intestazione
        anchors { left: parent.left; right: parent.right; top: testa.bottom; topMargin: 14 }
        height: 22
        visible: pag.s !== null && (pag.s.devices || []).length > 0
        Repeater {
            model: ["IP", "MAC", Core.tr("ui.mr_produttore"), Core.tr("ui.mr_nome"), ""]
            Text {
                required property var modelData
                required property int index
                width: pag.colonne[index] || (intestazione.width - 130 - 160 - 200 - 210)
                text: modelData
                color: Core.c.dim_text
                font.family: Core.fontTitoli; font.pixelSize: 11; font.letterSpacing: 2
            }
        }
    }
    ListView {
        id: lista
        anchors { left: parent.left; right: parent.right; top: intestazione.bottom; bottom: parent.bottom }
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: pag.s ? (pag.s.devices || []) : []
        delegate: Item {
            id: riga
            required property var modelData
            readonly property bool nuovo: pag.nuovi.indexOf(modelData.mac) >= 0
            readonly property bool modifica: pag.inModifica === modelData.mac
            width: lista.width
            height: modifica ? 70 : 32
            Rectangle {
                anchors.fill: parent
                color: zona.containsMouse ? Core.alfa(Core.c.accent, 0.06) : "transparent"
            }
            Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Core.c.inactive_line }
            Rectangle { visible: riga.nuovo; width: 3; height: 32; color: Core.c.critical }
            MouseArea { id: zona; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
            Row {
                x: 8
                height: 32
                Text { width: pag.colonne[0] - 8; anchors.verticalCenter: parent.verticalCenter; text: riga.modelData.ip; color: Core.c.text; font.family: Core.fontMono; font.pixelSize: 12 }
                Text { width: pag.colonne[1]; anchors.verticalCenter: parent.verticalCenter; text: riga.modelData.mac; color: Core.c.dim_text; font.family: Core.fontMono; font.pixelSize: 12 }
                Text {
                    width: lista.width - 130 - 160 - 200 - 210
                    anchors.verticalCenter: parent.verticalCenter
                    elide: Text.ElideRight
                    text: (riga.modelData.vendor || "") + (riga.modelData.random ? (riga.modelData.vendor ? " · " : "") + Core.tr("ui.mr_mac_casuale") : "")
                    color: Core.c.dim_text
                    font.family: Core.fontTitoli; font.pixelSize: 12
                }
                Text {
                    width: pag.colonne[3]
                    anchors.verticalCenter: parent.verticalCenter
                    elide: Text.ElideRight
                    text: riga.nuovo ? Core.tr("ui.mr_nuovo") + (riga.modelData.name ? " · " + riga.modelData.name : "")
                          : riga.modelData.known ? (riga.modelData.name || Core.tr("ui.mr_noto")) : Core.tr("ui.mr_sconosciuto")
                    color: riga.nuovo ? Core.c.critical : riga.modelData.known ? Core.c.text : (Core.c.maintenance || "#ffb020")
                    font.family: Core.fontTitoli; font.pixelSize: 12
                    font.weight: riga.nuovo ? Font.Bold : Font.Normal
                }
                Row {
                    width: pag.colonne[4]
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6
                    Pulsante {
                        implicitHeight: 22
                        dimensione: 11
                        contorno: true
                        testo: riga.modelData.known && Core.noti[riga.modelData.mac] !== undefined ? Core.tr("ui.mr_dimentica") : Core.tr("ui.mr_segna_noto")
                        onPremuto: {
                            if (riga.modelData.known && Core.noti[riga.modelData.mac] !== undefined) Core.segnaNoto(riga.modelData.mac, "", true)
                            else { pag.inModifica = riga.modelData.mac; nome.testo = riga.modelData.name || ""; nome.input.forceActiveFocus() }
                        }
                    }
                    Pulsante {
                        implicitHeight: 22
                        dimensione: 11
                        contorno: true
                        testo: Core.tr("ui.mr_porte_di")
                        onPremuto: { Core.bersaglioIniziale = riga.modelData.ip; Core.pagina = "ports" }
                    }
                }
            }
            // nome del dispositivo noto
            Row {
                visible: riga.modifica
                x: 8; y: 36
                spacing: 8
                CampoTesto {
                    id: nome
                    width: 300
                    onInvio: conferma.premuto()
                }
                Pulsante {
                    id: conferma
                    implicitHeight: 30
                    dimensione: 12
                    accento: true
                    testo: Core.tr("ui.mr_salva")
                    onPremuto: { Core.segnaNoto(riga.modelData.mac, nome.testo.trim(), false); pag.inModifica = "" }
                }
                Pulsante {
                    implicitHeight: 30
                    dimensione: 12
                    contorno: true
                    testo: Core.tr("ui.mr_annulla")
                    onPremuto: pag.inModifica = ""
                }
            }
        }
        Text {
            anchors.centerIn: parent
            visible: lista.count === 0 && Core.lavoro === null
            text: pag.s ? Core.tr("ui.mr_nessun_dispositivo") : Core.tr("ui.mr_rete_vuota")
            color: Core.c.dim_text
            font.family: Core.fontTitoli; font.pixelSize: 13
        }
    }
}
