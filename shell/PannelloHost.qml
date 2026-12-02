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
            if (q && !(c(h.nome) || c(h.indirizzo) || c(h.gruppo) || c(h.tipo) || c(h.scopo) || c(h.protocollo) || c(h.url))) continue
            const g = h.gruppo || ""
            if (g !== gruppo) { out.push({ intestazione: true, testo: g.toUpperCase() || "—" }); gruppo = g }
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
            color: Core.c.testoTenue
            font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
        }
        Smussato {
            width: parent.width; height: 36; smusso: 8
            riempimento: Core.c.superficie
            linea: cerca.activeFocus ? Core.c.accento : Core.c.lineaInattiva
            TextInput {
                id: cerca
                anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                verticalAlignment: TextInput.AlignVCenter
                color: Core.c.testo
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
                model: [["produzione", "ui.legenda_produzione"], ["test", "ui.legenda_test"], ["manutenzione", "ui.legenda_manutenzione"]]
                Row {
                    required property var modelData
                    spacing: 6
                    Hex {
                        width: 12; height: 10
                        anchors.verticalCenter: parent.verticalCenter
                        riempimento: Core.coloreHost({ stato: parent.modelData[0] })
                    }
                    Text {
                        text: Core.tr(parent.modelData[1])
                        color: Core.c.testoTenue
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
            readonly property bool attiva: !modelData.intestazione && pannello.scelto && pannello.scelto.nome === modelData.host.nome

            Text {
                visible: voce.modelData.intestazione
                anchors { left: parent.left; leftMargin: 8; bottom: parent.bottom; bottomMargin: 4 }
                text: voce.modelData.testo || ""
                color: Core.c.testoTenue
                font.family: Core.fontTitoli; font.pixelSize: 13; font.weight: Font.Bold; font.letterSpacing: 2
            }
            Rectangle {
                visible: !voce.modelData.intestazione
                anchors.fill: parent
                color: voce.attiva ? Core.alfa(Core.c.accento, 0.12) : "transparent"
                Row {
                    anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                    spacing: 12
                    Hex {
                        width: 16; height: 14
                        anchors.verticalCenter: parent.verticalCenter
                        riempimento: Core.coloreHost(voce.modelData.host)
                        // stato dal controllo periodico: verde ssh, giallo solo ping, rosso giù
                        Rectangle {
                            visible: Core.coloreStato(voce.modelData.host ? voce.modelData.host.nome : "") !== "transparent"
                            width: 7; height: 7; radius: 3.5
                            anchors { right: parent.right; bottom: parent.bottom; rightMargin: -3; bottomMargin: -3 }
                            color: Core.coloreStato(voce.modelData.host ? voce.modelData.host.nome : "")
                            border.width: 1; border.color: Core.c.fondo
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
                        text: voce.modelData.host ? voce.modelData.host.nome : ""
                        color: Core.c.testo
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
                        if (h.protocollo && h.protocollo !== "ssh") return h.url
                        const ssh = Core.config.ssh || {}
                        const u = h.utente || ssh.utente || ""
                        const p = h.porta || Number(ssh.porta || 0)
                        return (u ? u + "@" : "") + h.indirizzo + (p && p !== 22 ? ":" + p : "") + (h.salto && h.salto !== "-" ? "  ↪ " + h.salto : "")
                    }
                    color: Core.c.testoTenue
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
        color: Core.c.testoTenue
        font.family: Core.fontMono; font.pixelSize: 12
    }

    // tunnel dell'host scelto: un clic li apre o li chiude
    Flow {
        id: tunnelHost
        anchors { left: parent.left; right: parent.right; bottom: piede.top; bottomMargin: 8 }
        spacing: 6
        readonly property var miei: pannello.scelto ? Core.tunnel.filter(t => t.host === pannello.scelto.nome) : []
        visible: miei.length > 0
        Text {
            height: 24; verticalAlignment: Text.AlignVCenter
            text: Core.tr("ui.tunnel").toUpperCase()
            color: Core.c.testoTenue
            font.family: Core.fontTitoli; font.pixelSize: 11; font.letterSpacing: 2
        }
        Repeater {
            model: tunnelHost.miei
            Pulsante {
                required property var modelData
                implicitHeight: 24; dimensione: 11
                accento: modelData.attivo
                testo: (modelData.attivo ? "⇄ " : "") + modelData.nome + " · " + modelData.tipo + " " + modelData.spec
                onPremuto: Core.alternaTunnel(modelData.nome)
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
            testo: Core.tr(pannello.scelto && pannello.scelto.protocollo && pannello.scelto.protocollo !== "ssh" ? "ui.host_apri" : "ui.host_ssh")
            onPremuto: if (pannello.scelto) Core.apriHost(pannello.scelto)
        }
        Pulsante {
            implicitWidth: piede.largo
            testo: Core.tr("ui.host_sftp")
            onPremuto: if (pannello.scelto) Core.esegui(["sftp", pannello.scelto.nome])
        }
        Pulsante {
            implicitWidth: piede.largo
            testo: Core.tr("ui.host_copia_chiave")
            onPremuto: if (pannello.scelto) Core.esegui(["ssh-copy-id", pannello.scelto.nome])
        }
        Pulsante {
            implicitWidth: piede.largo
            testo: Core.tr("ui.host_ping")
            onPremuto: if (pannello.scelto) Core.esegui(["ping", pannello.scelto.nome])
        }
        Pulsante {
            implicitWidth: piede.largo
            testo: Core.tr("ui.host_opzioni")
            onPremuto: if (pannello.scelto) Core.apriOpzioni(pannello.scelto)
        }
        Pulsante {
            implicitWidth: piede.largo
            colore: Core.c.manutenzione
            accento: !!(pannello.scelto && pannello.scelto.manutenzione)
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
            testo: Core.tr("ui.host_multi")
            // con un host scelto propone il suo gruppo (o l'host stesso)
            onPremuto: Core.apriMulti(pannello.scelto ? (pannello.scelto.gruppo ? "gruppo:" + pannello.scelto.gruppo : pannello.scelto.nome) : "")
        }
    }

    // dopo un salvataggio l'elenco cambia: ritrova l'host scelto
    Connections {
        target: Core
        function onHostsChanged() {
            if (!pannello.scelto) return
            for (const h of Core.hosts)
                if (h.nome === pannello.scelto.nome) { pannello.scelto = h; return }
        }
    }
}
