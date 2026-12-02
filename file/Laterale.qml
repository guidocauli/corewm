// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Barra laterale: luoghi, segnalibri (GTK, come Thunar), volumi montati e
// host di Core:WM (SFTP nel pannello, montaggio sshfs, terminale).
// Un clic apre nel pannello attivo; il tasto centrale nell'altro pannello.
import QtQuick
import Quickshell

Smussato {
    id: lat
    property var finestra
    readonly property var dati: finestra.luoghi
    riempimento: Core.c.superficie
    linea: Core.c.lineaInattiva
    smusso: 8

    readonly property var gruppi: [
        { titolo: "ui.fm_luoghi", tipo: "luogo", voci: dati.luoghi || [] },
        { titolo: "ui.fm_segnalibri", tipo: "segnalibro", voci: dati.segnalibri || [] },
        { titolo: "ui.fm_dispositivi", tipo: "dischi", voci: [{ nome: Core.tr("ui.fm_dischi_voce"), percorso: "", icona: "drive-harddisk" }] },
        { titolo: "ui.fm_volumi", tipo: "volume", voci: dati.volumi || [] },
        { titolo: "ui.fm_host", tipo: "host", voci: (dati.host || []).map(h => ({ nome: h.nome, percorso: "", icona: "network-server", host: h })) }
    ]
    function nome(v, tipo) {
        if (tipo === "luogo") {
            if (v.icona === "user-home") return Core.tr("ui.fm_home")
            if (v.icona === "user-trash") return Core.tr("ui.fm_cestino")
            if (v.percorso === "/") return Core.tr("ui.fm_radice")
        }
        return v.nome
    }
    function attivo(v, tipo) {
        if (tipo === "dischi") return finestra.mostraDischi
        if (finestra.mostraDischi) return false
        const p = finestra.attivo
        if (tipo === "host") return p.luogo === v.nome
        return p.luogo === "" && p.percorso === v.percorso
    }
    function apri(v, tipo, altro) {
        if (tipo === "dischi") { finestra.mostraDischi = true; return }
        finestra.mostraDischi = false
        const p = altro ? null : finestra.attivo
        const luogo = tipo === "host" ? v.nome : ""
        if (altro) finestra.apriNellAltro(finestra.attivo, luogo, v.percorso)
        else p.vai(luogo, v.percorso)
    }
    function menu(v, tipo, chi, mx, my) {
        if (tipo === "dischi") { finestra.mostraDischi = true; return }
        const f = finestra
        const voci = [
            { testo: Core.tr("ui.fm_apri"), accento: true, azione: () => lat.apri(v, tipo, false) },
            { testo: Core.tr("ui.fm_apri_altro_pannello"), azione: () => lat.apri(v, tipo, true) }
        ]
        if (tipo === "host") {
            const collegato = (dati.collegati || []).indexOf(v.nome) >= 0
            const montato = (dati.volumi || []).some(x => x.tipo === "fuse.sshfs" && x.nome === v.nome)
            voci.push({ separatore: true })
            voci.push({ testo: Core.tr("ui.fm_terminale_host"), azione: () => Core.richiesta("terminale", { luogo: v.nome, percorso: "~" }, null, e => f.avviso(e)) })
            if (!montato) voci.push({ testo: Core.tr("ui.fm_monta_sshfs"), azione: () => Core.richiesta("monta", { luogo: v.nome, percorso: "/" },
                d => { f.caricaLuoghi(); f.attivo.vai("", d.percorso) }, e => f.avviso(e)) })
            else voci.push({ testo: Core.tr("ui.fm_smonta"), azione: () => lat.smonta(v.nome) })
        } else if (tipo === "segnalibro") {
            voci.push({ separatore: true }, { testo: Core.tr("ui.fm_togli_segnalibro"), azione: () => Core.richiesta("segnalibro", { percorso: v.percorso, testo: "togli" }, () => f.caricaLuoghi(), e => f.avviso(e)) })
        } else if (tipo === "volume" && v.tipo === "fuse.sshfs") {
            voci.push({ separatore: true }, { testo: Core.tr("ui.fm_smonta"), azione: () => lat.smonta(v.nome) })
        } else if (tipo === "luogo" && v.icona === "user-trash") {
            voci.push({ separatore: true }, { testo: Core.tr("ui.fm_svuota_cestino"), pericolo: true, azione: () => f.svuotaCestino() })
        }
        if (tipo !== "host") voci.push({ testo: Core.tr("ui.fm_terminale_qui"), azione: () => Core.richiesta("terminale", { luogo: "", percorso: v.percorso }, null, e => f.avviso(e)) })
        const p = chi.mapToItem(f, mx, my)
        f.menuSotto(voci, chi)
    }
    function smonta(host) {
        // i pannelli dentro il montaggio tornano a casa
        for (const p of [finestra.attivo, finestra.altro])
            if (p.luogo === "" && p.percorso.indexOf("/corewm/sshfs/" + host) >= 0) p.vai("", Core.home)
        Core.richiesta("smonta", { luogo: host }, () => finestra.caricaLuoghi(), e => finestra.avviso(e))
    }

    Flickable {
        anchors { fill: parent; margins: 8 }
        contentHeight: col.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: col
            width: parent.width
            spacing: 2
            Repeater {
                model: lat.gruppi
                Column {
                    id: gruppo
                    required property var modelData
                    width: col.width
                    visible: modelData.voci.length > 0 || modelData.tipo === "host"
                    spacing: 1
                    Text {
                        topPadding: 8; bottomPadding: 4
                        text: Core.tr(gruppo.modelData.titolo).toUpperCase()
                        color: Core.c.testoTenue
                        font.family: Core.fontTitoli; font.pixelSize: 10; font.letterSpacing: 2
                    }
                    Text {
                        visible: gruppo.modelData.tipo === "host" && gruppo.modelData.voci.length === 0
                        width: gruppo.width
                        wrapMode: Text.Wrap
                        text: Core.tr("ui.fm_nessun_host")
                        color: Core.c.lineaInattiva
                        font.family: Core.fontMono; font.pixelSize: 10
                    }
                    Repeater {
                        model: gruppo.modelData.voci
                        Item {
                            id: voce
                            required property var modelData
                            width: gruppo.width
                            height: 26
                            readonly property bool qui: lat.attivo(modelData, gruppo.modelData.tipo)
                            readonly property bool collegato: gruppo.modelData.tipo === "host" && (lat.dati.collegati || []).indexOf(modelData.nome) >= 0
                            Rectangle {
                                anchors.fill: parent
                                color: voce.qui ? Core.alfa(Core.c.accento, 0.18) : (area.containsMouse || caduta.containsDrag ? Core.alfa(Core.c.accento, 0.08) : "transparent")
                                Rectangle { visible: voce.qui; width: 2; height: parent.height; color: Core.c.accento }
                            }
                            Icona {
                                x: 8; anchors.verticalCenter: parent.verticalCenter
                                lato: 16
                                source: Quickshell.iconPath(voce.modelData.icona, true) || Quickshell.iconPath("folder", true)
                            }
                            Text {
                                x: 32; width: parent.width - 44
                                anchors.verticalCenter: parent.verticalCenter
                                elide: Text.ElideRight
                                text: lat.nome(voce.modelData, gruppo.modelData.tipo)
                                color: voce.qui ? Core.c.accento : Core.c.testo
                                font.family: Core.fontMono; font.pixelSize: 12
                            }
                            Rectangle {
                                visible: voce.collegato
                                anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                width: 6; height: 6; radius: 3
                                color: Core.c.accento
                            }
                            MouseArea {
                                id: area
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                                cursorShape: Qt.PointingHandCursor
                                onClicked: m => {
                                    if (m.button === Qt.RightButton) lat.menu(voce.modelData, gruppo.modelData.tipo, voce, m.x, m.y)
                                    else lat.apri(voce.modelData, gruppo.modelData.tipo, m.button === Qt.MiddleButton)
                                }
                            }
                            // rilasciare file su un luogo li copia o sposta lì
                            DropArea {
                                id: caduta
                                anchors.fill: parent
                                enabled: gruppo.modelData.tipo !== "host" && gruppo.modelData.tipo !== "dischi" && voce.modelData.icona !== "user-trash"
                                keys: ["application/x-corewm-file", "text/uri-list"]
                                onDropped: d => lat.finestra.rilascioEsterno(d, "", voce.modelData.percorso)
                            }
                            DropArea {
                                anchors.fill: parent
                                enabled: voce.modelData.icona === "user-trash"
                                keys: ["application/x-corewm-file", "text/uri-list"]
                                onDropped: d => lat.finestra.rilascioCestino(d)
                            }
                        }
                    }
                }
            }
        }
    }
}
