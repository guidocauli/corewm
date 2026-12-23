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
            font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
        }
        Smussato {
            width: parent.width; height: Core.alto(36); smusso: 8
            riempimento: Core.c.surface
            linea: cerca.activeFocus ? Core.c.accent : Core.c.inactive_line
            TextInput {
                id: cerca
                anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                verticalAlignment: TextInput.AlignVCenter
                color: Core.c.text
                font.family: Core.car(14, "text"); font.pixelSize: Core.px(14, "text"); font.hintingPreference: Core.nitido(14, "text"); font.letterSpacing: Core.passo(14, "text")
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
                        font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                    }
                }
            }
        }
    }

    ListView {
        BarraScorrimento {}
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
                font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles", "", 2); font.weight: Font.Bold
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
                        font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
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
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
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
        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
    }

    // tunnel dell'host scelto: un clic li apre o li chiude
    Flow {
        id: tunnelHost
        anchors { left: parent.left; right: parent.right; bottom: piede.top; bottomMargin: 8 }
        spacing: 6
        readonly property var miei: pannello.scelto ? Core.tunnel.filter(t => t.host === pannello.scelto.name) : []
        visible: miei.length > 0
        Text {
            height: Core.alto(24); verticalAlignment: Text.AlignVCenter
            text: Core.tr("ui.tunnel").toUpperCase()
            color: Core.c.dim_text
            font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles", "", 2)
        }
        Repeater {
            model: tunnelHost.miei
            Pulsante {
                required property var modelData
                implicitHeight: Core.alto(24); dimensione: 11
                accento: modelData.active
                testo: (modelData.active ? "⇄ " : "") + modelData.name + " · " + modelData.type + " " + modelData.spec
                onPremuto: Core.alternaTunnel(modelData.name)
            }
        }
    }

    // azioni sull'host scelto: pulsanti a icona con il suggerimento
    component Azione: Pulsante {
        id: az
        property string icona: ""
        property string suggerimento: ""
        // serve un host scelto (gli altri: nuovo host, impostazioni SSH)
        property bool perHost: true
        readonly property bool attiva: !perHost || piede.scelto
        implicitHeight: Core.alto(38)
        implicitWidth: piede.lato
        dimensione: 12
        opacity: attiva ? 1 : 0.4
        // etichetta accanto all'icona (solo il pulsante principale)
        property string etichetta: ""
        Row {
            anchors.centerIn: parent
            spacing: 8
            Icona {
                anchors.verticalCenter: parent.verticalCenter
                lato: 22
                source: Qt.resolvedUrl("icone/" + az.icona + ".svg")
            }
            Text {
                visible: az.etichetta !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: az.etichetta
                color: az.accento ? Core.c.background : Core.c.text
                font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles", "", 1); font.bold: true
            }
        }
        onPuntatoChanged: puntato ? pannello.suggerisci(az, suggerimento) : pannello.nascondi(az)
    }
    // il suggerimento sopra il pulsante, dopo una breve attesa
    property var suggerito: null
    function suggerisci(el, t) { suggerito = { el: el, text: t }; attesaFumetto.restart() }
    function nascondi(el) { if (suggerito && suggerito.el === el) { suggerito = null; attesaFumetto.stop(); fumetto.visible = false } }
    Timer {
        id: attesaFumetto
        interval: 450
        onTriggered: {
            if (!pannello.suggerito) return
            const el = pannello.suggerito.el
            testoFumetto.text = pannello.suggerito.text
            const p = el.mapToItem(pannello, 0, 0)
            fumetto.x = Math.max(0, Math.min(p.x + el.width / 2 - fumetto.width / 2, pannello.width - fumetto.width))
            fumetto.y = p.y - fumetto.height - 6
            fumetto.visible = true
        }
    }

    Column {
        id: piede
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        spacing: 6
        readonly property bool scelto: !!pannello.scelto
        readonly property bool ssh: !pannello.scelto || !pannello.scelto.protocol || pannello.scelto.protocol === "ssh"
        // sei pulsanti per riga; il primo della prima riga è largo il doppio
        readonly property real lato: (width - 5 * spacing) / 6
        Row {
            spacing: piede.spacing
            Azione {
                implicitWidth: piede.lato * 2 + piede.spacing
                accento: piede.scelto
                icona: "host-act-connect"
                // ssh, o "Apri" per gli host web e di file
                etichetta: Core.tr(piede.ssh ? "ui.host_ssh_breve" : "ui.host_apri")
                suggerimento: Core.tr(piede.ssh ? "ui.sugg_host_ssh" : "ui.sugg_host_apri")
                onPremuto: if (pannello.scelto) Core.apriHost(pannello.scelto)
            }
            Azione {
                icona: "host-act-sftp"; suggerimento: Core.tr("ui.sugg_host_sftp")
                onPremuto: if (pannello.scelto) Core.esegui(["sftp", pannello.scelto.name])
            }
            Azione {
                icona: "host-act-ping"; suggerimento: Core.tr("ui.sugg_host_ping")
                onPremuto: if (pannello.scelto) Core.esegui(["ping", pannello.scelto.name])
            }
            Azione {
                visible: Core.morrigan !== ""
                icona: "host-act-scan"; suggerimento: Core.tr("ui.sugg_host_morrigan")
                onPremuto: if (pannello.scelto) Core.apriMorrigan(["--scan", pannello.scelto.name])
            }
            Azione {
                icona: "host-act-multi"; perHost: false
                suggerimento: Core.tr("ui.sugg_host_multi")
                // con un host scelto propone il suo gruppo (o l'host stesso)
                onPremuto: Core.apriMulti(pannello.scelto ? (pannello.scelto.group ? "group:" + pannello.scelto.group : pannello.scelto.name) : "")
            }
        }
        Row {
            spacing: piede.spacing
            Azione {
                icona: "host-act-key"; suggerimento: Core.tr("ui.sugg_host_chiave")
                onPremuto: if (pannello.scelto) Core.esegui(["ssh-copy-id", pannello.scelto.name])
            }
            Azione {
                icona: "host-act-options"; suggerimento: Core.tr("ui.sugg_host_opzioni")
                onPremuto: if (pannello.scelto) Core.apriOpzioni(pannello.scelto)
            }
            Azione {
                icona: "host-act-maintenance"
                colore: Core.c.maintenance
                accento: !!(pannello.scelto && pannello.scelto.maintenance)
                suggerimento: Core.tr(pannello.scelto && pannello.scelto.maintenance ? "ui.sugg_host_manutenzione_off" : "ui.sugg_host_manutenzione_on")
                onPremuto: if (pannello.scelto) Core.alternaManutenzione(pannello.scelto)
            }
            Azione {
                icona: "host-act-monitor"; suggerimento: Core.tr("ui.sugg_host_monarch")
                onPremuto: if (pannello.scelto) Core.apriMonarchHost(pannello.scelto.name)
            }
            Azione {
                icona: "host-act-new"; perHost: false; suggerimento: Core.tr("ui.sugg_host_nuovo")
                onPremuto: Core.apriImpostazioni("host")
            }
            Azione {
                icona: "host-act-settings"; perHost: false; suggerimento: Core.tr("ui.sugg_host_imp_ssh")
                onPremuto: Core.apriImpostazioni("ssh")
            }
        }
    }

    Smussato {
        id: fumetto
        visible: false
        z: 10
        width: Math.min(pannello.width, testoFumetto.implicitWidth + 20)
        height: testoFumetto.implicitHeight + 12
        smusso: 5
        riempimento: Core.c.background
        linea: Core.alfa(Core.c.accent, 0.7)
        Text {
            id: testoFumetto
            x: 10; y: 6
            width: Math.min(implicitWidth, pannello.width - 20)
            wrapMode: Text.Wrap
            color: Core.c.text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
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
