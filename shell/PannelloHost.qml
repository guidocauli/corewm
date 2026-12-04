// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Pannello Host: ricerca, legenda, elenco per gruppi, SSH e opzioni.
import QtQuick

Item {
    id: pannello
    property string filtro: ""
    property var scelto: null

    function righe() {
        const q = filtro.trim().toLowerCase()
        const c = (t) => t && String(t).toLowerCase().indexOf(q) >= 0
        const out = []
        let gruppo = null
        for (const h of Core.hosts) {
            if (q && !(c(h.name) || c(h.address) || c(h.group) || c(h.type) || c(h.purpose) || c(h.protocol) || c(h.url))) continue
            const g = h.group || ""
            if (g !== gruppo) { out.push({ intestazione: true, text: g.toUpperCase() || "—" }); gruppo = g }
            out.push({ intestazione: false, host: h })
        }
        return out
    }

    Component.onCompleted: cerca.forceActiveFocus()

    Column {
        id: testa
        width: parent.width
        spacing: 8
        Text {
            text: Core.tr("ui.host_cerca")
            color: Core.c.dim_text
            font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
        }
        Smussato {
            width: parent.width; height: 36; smusso: 8
            riempimento: Core.c.surface
            linea: cerca.activeFocus ? Core.c.accent : Core.c.inactive_line
            TextInput {
                id: cerca
                anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                verticalAlignment: TextInput.AlignVCenter
                color: Core.c.text
                font.family: Core.fontMono; font.pixelSize: 14
                clip: true
                onTextChanged: pannello.filtro = text
                Keys.onReturnPressed: if (pannello.scelto) Core.apriHost(pannello.scelto)
                Keys.onDownPressed: elenco.incrementCurrentIndex()
                Keys.onUpPressed: elenco.decrementCurrentIndex()
            }
        }
        Row {
            spacing: 14
            Repeater {
                model: [["production", "ui.legenda_production"], ["test", "ui.legenda_test"], ["maintenance", "ui.legenda_maintenance"]]
                Row {
                    required property var modelData
                    spacing: 6
                    Hex {
                        width: 12; height: 10
                        anchors.verticalCenter: parent.verticalCenter
                        riempimento: Core.coloreHost({ state: parent.modelData[0] })
                    }
                    Text {
                        text: Core.tr(parent.modelData[1])
                        color: Core.c.dim_text
                        font.family: Core.fontMono; font.pixelSize: 11
                    }
                }
            }
        }
    }

    ListView {
        id: elenco
        anchors { top: testa.bottom; topMargin: 12; bottom: tunnelHost.visible ? tunnelHost.top : piede.top; bottomMargin: 12; left: parent.left; right: parent.right }
        clip: true
        model: pannello.righe()
        onCurrentIndexChanged: {
            const v = model[currentIndex]
            if (v && !v.intestazione) pannello.scelto = v.host
        }
        delegate: Item {
            id: voce
            required property var modelData
            required property int index
            width: elenco.width
            height: modelData.intestazione ? 30 : 32
            readonly property bool attiva: !modelData.intestazione && pannello.scelto && pannello.scelto.name === modelData.host.name

            Text {
                visible: voce.modelData.intestazione
                anchors { left: parent.left; leftMargin: 8; bottom: parent.bottom; bottomMargin: 4 }
                text: voce.modelData.text || ""
                color: Core.c.dim_text
                font.family: Core.fontTitoli; font.pixelSize: 13; font.weight: Font.Bold; font.letterSpacing: 2
            }
            Rectangle {
                visible: !voce.modelData.intestazione
                anchors.fill: parent
                color: voce.attiva ? Core.alfa(Core.c.accent, 0.12) : "transparent"
                Row {
                    anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                    spacing: 12
                    Hex {
                        width: 16; height: 14
                        anchors.verticalCenter: parent.verticalCenter
                        riempimento: Core.coloreHost(voce.modelData.host)
                        // stato dal controllo periodico: verde ssh, giallo solo ping, rosso giù
                        Rectangle {
                            visible: Core.coloreStato(voce.modelData.host ? voce.modelData.host.name : "") !== "transparent"
                            width: 7; height: 7; radius: 3.5
                            anchors { right: parent.right; bottom: parent.bottom; rightMargin: -3; bottomMargin: -3 }
                            color: Core.coloreStato(voce.modelData.host ? voce.modelData.host.name : "")
                            border.width: 1; border.color: Core.c.background
                        }
                    }
                    // tipo di connessione: ssh, http, https, ftp, sftp
                    Icona {
                        lato: 18
                        anchors.verticalCenter: parent.verticalCenter
                        source: Core.iconaHost(voce.modelData.host)
                    }
                    Text {
                        width: 150; elide: Text.ElideRight
                        text: voce.modelData.host ? voce.modelData.host.name : ""
                        color: Core.c.text
                        font.family: Core.fontMono; font.pixelSize: 13
                    }
                }
                Text {
                    anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    width: Math.max(0, parent.width - 220)
                    horizontalAlignment: Text.AlignRight
                    elide: Text.ElideLeft
                    // utente@indirizzo:porta, come lo userà ssh (anche con [ssh] di serie)
                    text: {
                        const h = voce.modelData.host
                        if (!h) return ""
                        // host web, ftp, sftp: l'indirizzo che si aprirà
                        if (h.protocol && h.protocol !== "ssh") return h.url
                        const ssh = Core.config.ssh || {}
                        const u = h.user || ssh.user || ""
                        const p = h.port || Number(ssh.port || 0)
                        return (u ? u + "@" : "") + h.address + (p && p !== 22 ? ":" + p : "") + (h.jump && h.jump !== "-" ? "  ↪ " + h.jump : "")
                    }
                    color: Core.c.dim_text
                    font.family: Core.fontMono; font.pixelSize: 12
                }
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: mouse => {
                        elenco.currentIndex = voce.index
                        pannello.scelto = voce.modelData.host
                        if (mouse.button === Qt.RightButton) Core.apriOpzioni(voce.modelData.host)
                    }
                    onDoubleClicked: Core.apriHost(voce.modelData.host)
                }
            }
        }
    }
    Text {
        visible: Core.hosts.length === 0
        anchors.centerIn: elenco
        width: elenco.width; wrapMode: Text.WordWrap
        horizontalAlignment: Text.AlignHCenter
        text: Core.tr("ui.host_vuoto")
        color: Core.c.dim_text
        font.family: Core.fontMono; font.pixelSize: 12
    }

    // tunnel dell'host scelto: un clic li apre o li chiude
    Flow {
        id: tunnelHost
        anchors { left: parent.left; right: parent.right; bottom: piede.top; bottomMargin: 8 }
        spacing: 6
        readonly property var miei: pannello.scelto ? Core.tunnel.filter(t => t.host === pannello.scelto.name) : []
        visible: miei.length > 0
        Text {
            height: 24; verticalAlignment: Text.AlignVCenter
            text: Core.tr("ui.tunnel").toUpperCase()
            color: Core.c.dim_text
            font.family: Core.fontTitoli; font.pixelSize: 11; font.letterSpacing: 2
        }
        Repeater {
            model: tunnelHost.miei
            Pulsante {
                required property var modelData
                implicitHeight: 24; dimensione: 11
                accento: modelData.active
                testo: (modelData.active ? "⇄ " : "") + modelData.name + " · " + modelData.type + " " + modelData.spec
                onPremuto: Core.alternaTunnel(modelData.name)
            }
        }
    }

    Grid {
        id: piede
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        columns: 3
        spacing: 6
        readonly property real largo: (width - 12) / 3
        readonly property bool scelto: !!pannello.scelto
        Pulsante {
            implicitWidth: piede.largo
            accento: piede.scelto
            // ssh, o "Apri" per gli host web e di file
            testo: Core.tr(pannello.scelto && pannello.scelto.protocol && pannello.scelto.protocol !== "ssh" ? "ui.host_apri" : "ui.host_ssh")
            onPremuto: if (pannello.scelto) Core.apriHost(pannello.scelto)
        }
        Pulsante {
            implicitWidth: piede.largo
            testo: Core.tr("ui.host_sftp")
            onPremuto: if (pannello.scelto) Core.esegui(["sftp", pannello.scelto.name])
        }
        Pulsante {
            implicitWidth: piede.largo
            testo: Core.tr("ui.host_copia_chiave")
            onPremuto: if (pannello.scelto) Core.esegui(["ssh-copy-id", pannello.scelto.name])
        }
        Pulsante {
            implicitWidth: piede.largo
            testo: Core.tr("ui.host_ping")
            onPremuto: if (pannello.scelto) Core.esegui(["ping", pannello.scelto.name])
        }
        Pulsante {
            implicitWidth: piede.largo
            testo: Core.tr("ui.host_opzioni")
            onPremuto: if (pannello.scelto) Core.apriOpzioni(pannello.scelto)
        }
        Pulsante {
            implicitWidth: piede.largo
            colore: Core.c.maintenance
            accento: !!(pannello.scelto && pannello.scelto.maintenance)
            testo: Core.tr("ui.host_manutenzione")
            onPremuto: if (pannello.scelto) Core.alternaManutenzione(pannello.scelto)
        }
        Pulsante {
            implicitWidth: piede.largo
            testo: Core.tr("ui.host_nuovo_breve")
            onPremuto: Core.apriImpostazioni("host")
        }
        Pulsante {
            implicitWidth: piede.largo
            testo: Core.tr("ui.host_impostazioni_ssh")
            onPremuto: Core.apriImpostazioni("ssh")
        }
        Pulsante {
            implicitWidth: piede.largo
            testo: Core.tr("ui.host_morrigan")
            onPremuto: if (pannello.scelto) Core.apriMorrigan(["--scan", pannello.scelto.name])
        }
        Pulsante {
            implicitWidth: piede.largo
            testo: Core.tr("ui.host_multi")
            // con un host scelto propone il suo gruppo (o l'host stesso)
            onPremuto: Core.apriMulti(pannello.scelto ? (pannello.scelto.group ? "group:" + pannello.scelto.group : pannello.scelto.name) : "")
        }
    }

    // dopo un salvataggio l'elenco cambia: ritrova l'host scelto
    Connections {
        target: Core
        function onHostsChanged() {
            if (!pannello.scelto) return
            for (const h of Core.hosts)
                if (h.name === pannello.scelto.name) { pannello.scelto = h; return }
        }
    }
}
