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
    riempimento: Core.c.surface
    linea: Core.c.inactive_line
    smusso: 8

    readonly property var gruppi: [
        { title: "ui.fm_luoghi", type: "place", entries: dati.places || [] },
        { title: "ui.fm_segnalibri", type: "bookmark", entries: dati.bookmarks || [] },
        { title: "ui.fm_dispositivi", type: "disks", entries: [{ name: Core.tr("ui.fm_dischi_voce"), path: "", icon: "drive-harddisk" }] },
        { title: "ui.fm_volumi", type: "volume", entries: dati.volumes || [] },
        { title: "ui.fm_host", type: "host", entries: (dati.host || []).map(h => ({ name: h.name, path: "", icon: "network-server", host: h })) }
    ]
    function nome(v, tipo) {
        if (tipo === "place") {
            if (v.icon === "user-home") return Core.tr("ui.fm_home")
            if (v.icon === "user-trash") return Core.tr("ui.fm_cestino")
            if (v.path === "/") return Core.tr("ui.fm_radice")
        }
        return v.name
    }
    function attivo(v, tipo) {
        if (tipo === "disks") return finestra.mostraDischi
        if (finestra.mostraDischi) return false
        const p = finestra.attivo
        if (tipo === "host") return p.luogo === v.name
        return p.luogo === "" && p.percorso === v.path
    }
    function apri(v, tipo, altro) {
        if (tipo === "disks") { finestra.mostraDischi = true; return }
        finestra.mostraDischi = false
        const p = altro ? null : finestra.attivo
        const luogo = tipo === "host" ? v.name : ""
        if (altro) finestra.apriNellAltro(finestra.attivo, luogo, v.path)
        else p.vai(luogo, v.path)
    }
    function menu(v, tipo, chi, mx, my) {
        if (tipo === "disks") { finestra.mostraDischi = true; return }
        const f = finestra
        const voci = [
            { text: Core.tr("ui.fm_apri"), accent: true, azione: () => lat.apri(v, tipo, false) },
            { text: Core.tr("ui.fm_apri_altro_pannello"), azione: () => lat.apri(v, tipo, true) }
        ]
        if (tipo === "host") {
            const collegato = (dati.connected || []).indexOf(v.name) >= 0
            const montato = (dati.volumes || []).some(x => x.type === "fuse.sshfs" && x.name === v.name)
            voci.push({ separatore: true })
            voci.push({ text: Core.tr("ui.fm_terminale_host"), azione: () => Core.richiesta("terminal", { place: v.name, path: "~" }, null, e => f.avviso(e)) })
            if (!montato) voci.push({ text: Core.tr("ui.fm_monta_sshfs"), azione: () => Core.richiesta("mount", { place: v.name, path: "/" },
                d => { f.caricaLuoghi(); f.attivo.vai("", d.path) }, e => f.avviso(e)) })
            else voci.push({ text: Core.tr("ui.fm_smonta"), azione: () => lat.smonta(v.name) })
        } else if (tipo === "bookmark") {
            voci.push({ separatore: true }, { text: Core.tr("ui.fm_togli_segnalibro"), azione: () => Core.richiesta("bookmark", { path: v.path, text: "remove" }, () => f.caricaLuoghi(), e => f.avviso(e)) })
        } else if (tipo === "volume" && v.type === "fuse.sshfs") {
            voci.push({ separatore: true }, { text: Core.tr("ui.fm_smonta"), azione: () => lat.smonta(v.name) })
        } else if (tipo === "place" && v.icon === "user-trash") {
            voci.push({ separatore: true }, { text: Core.tr("ui.fm_svuota_cestino"), pericolo: true, azione: () => f.svuotaCestino() })
        }
        if (tipo !== "host") voci.push({ text: Core.tr("ui.fm_terminale_qui"), azione: () => Core.richiesta("terminal", { place: "", path: v.path }, null, e => f.avviso(e)) })
        const p = chi.mapToItem(f, mx, my)
        f.menuSotto(voci, chi)
    }
    function smonta(host) {
        // i pannelli dentro il montaggio tornano a casa
        for (const p of [finestra.attivo, finestra.altro])
            if (p.luogo === "" && p.percorso.indexOf("/corewm/sshfs/" + host) >= 0) p.vai("", Core.home)
        Core.richiesta("unmount", { place: host }, () => finestra.caricaLuoghi(), e => finestra.avviso(e))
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
                    visible: modelData.entries.length > 0 || modelData.type === "host"
                    spacing: 1
                    Text {
                        topPadding: 8; bottomPadding: 4
                        text: Core.tr(gruppo.modelData.title).toUpperCase()
                        color: Core.c.dim_text
                        font.family: Core.fontTitoli; font.pixelSize: 10; font.letterSpacing: 2
                    }
                    Text {
                        visible: gruppo.modelData.type === "host" && gruppo.modelData.entries.length === 0
                        width: gruppo.width
                        wrapMode: Text.Wrap
                        text: Core.tr("ui.fm_nessun_host")
                        color: Core.c.inactive_line
                        font.family: Core.fontMono; font.pixelSize: 10
                    }
                    Repeater {
                        model: gruppo.modelData.entries
                        Item {
                            id: voce
                            required property var modelData
                            width: gruppo.width
                            height: 26
                            readonly property bool qui: lat.attivo(modelData, gruppo.modelData.type)
                            readonly property bool collegato: gruppo.modelData.type === "host" && (lat.dati.connected || []).indexOf(modelData.name) >= 0
                            Rectangle {
                                anchors.fill: parent
                                color: voce.qui ? Core.alfa(Core.c.accent, 0.18) : (area.containsMouse || caduta.containsDrag ? Core.alfa(Core.c.accent, 0.08) : "transparent")
                                Rectangle { visible: voce.qui; width: 2; height: parent.height; color: Core.c.accent }
                            }
                            Icona {
                                x: 8; anchors.verticalCenter: parent.verticalCenter
                                lato: 16
                                source: Quickshell.iconPath(voce.modelData.icon, true) || Quickshell.iconPath("folder", true)
                            }
                            Text {
                                x: 32; width: parent.width - 44
                                anchors.verticalCenter: parent.verticalCenter
                                elide: Text.ElideRight
                                text: lat.nome(voce.modelData, gruppo.modelData.type)
                                color: voce.qui ? Core.c.accent : Core.c.text
                                font.family: Core.fontMono; font.pixelSize: 12
                            }
                            Rectangle {
                                visible: voce.collegato
                                anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                width: 6; height: 6; radius: 3
                                color: Core.c.accent
                            }
                            MouseArea {
                                id: area
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                                cursorShape: Qt.PointingHandCursor
                                onClicked: m => {
                                    if (m.button === Qt.RightButton) lat.menu(voce.modelData, gruppo.modelData.type, voce, m.x, m.y)
                                    else lat.apri(voce.modelData, gruppo.modelData.type, m.button === Qt.MiddleButton)
                                }
                            }
                            // rilasciare file su un luogo li copia o sposta lì
                            DropArea {
                                id: caduta
                                anchors.fill: parent
                                enabled: gruppo.modelData.type !== "host" && gruppo.modelData.type !== "disks" && voce.modelData.icon !== "user-trash"
                                keys: ["application/x-corewm-file", "text/uri-list"]
                                onDropped: d => lat.finestra.rilascioEsterno(d, "", voce.modelData.path)
                            }
                            DropArea {
                                anchors.fill: parent
                                enabled: voce.modelData.icon === "user-trash"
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
