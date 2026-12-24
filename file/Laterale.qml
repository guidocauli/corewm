// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Barra laterale: luoghi, segnalibri (GTK, come Thunar), dispositivi (i file
// system dei rimovibili: monta e apri, smonta, espelli, formatta), volumi
// montati e host: quelli di Core:WM con SFTP (nel pannello, montaggio
// sshfs, terminale)
// e i montaggi salvati (SMB, NFS, SFTP, FTP, WebDAV, FUSE; + ne aggiunge);
// i tag più usati dell'indice dei documenti (un clic li cerca ovunque).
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
        { title: "ui.fm_dispositivi", type: "disks", entries: [{ name: Core.tr("ui.fm_dischi_voce"), path: "", icon: "drive-harddisk" }]
            .concat((dati.removables || []).map(r => ({ name: r.name, path: r.mount, icon: r.optical ? "media-optical" : "drive-removable-media-usb",
                                                        kind: "removable", dev: r }))) },
        { title: "ui.fm_volumi", type: "volume", entries: dati.volumes || [] },
        { title: "ui.fm_host", type: "net", entries: (dati.host || []).map(h => ({ name: h.name, path: "", icon: "network-server", kind: "host", host: h }))
            .concat((dati.mounts || []).map(m => ({ name: m.name, path: "", icon: m.type === "phone" ? "phone" : m.type === "fuse" ? "drive-harddisk" : "folder-remote", kind: "mount", mount: m }))) }
    ]
    // il tipo di una voce: nel gruppo degli host è quello della voce
    function tipoDi(v, tipo) { return tipo === "net" || (tipo === "disks" && v.kind) ? v.kind : tipo }
    function nome(v, tipo) {
        if (tipo === "place") {
            if (v.icon === "user-home") return Core.tr("ui.fm_home")
            if (v.icon === "user-trash") return Core.tr("ui.fm_cestino")
            if (v.path === "/") return Core.tr("ui.fm_radice")
        }
        return v.name
    }
    function attivo(v, tipo) {
        tipo = tipoDi(v, tipo)
        if (tipo === "mount") return false
        if (tipo === "disks") return finestra.mostraDischi
        if (finestra.mostraDischi) return false
        const p = finestra.attivo
        if (tipo === "host") return p.luogo === v.name
        return p.luogo === "" && p.percorso === v.path
    }
    function apri(v, tipo, altro) {
        finestra.lateraleSopra = false
        tipo = tipoDi(v, tipo)
        if (tipo === "disks") { finestra.mostraDischi = true; return }
        if (tipo === "mount") { finestra.apriMount(v.mount, altro); return }
        // rimovibile non montato: si monta, poi si apre
        if (tipo === "removable" && !v.path) { montaRimovibile(v.dev, altro); return }
        finestra.mostraDischi = false
        const p = altro ? null : finestra.attivo
        const luogo = tipo === "host" ? v.name : ""
        if (altro) finestra.apriNellAltro(finestra.attivo, luogo, v.path)
        else p.vai(luogo, v.path)
    }
    function menu(v, tipo, chi, mx, my) {
        tipo = tipoDi(v, tipo)
        if (tipo === "disks") { finestra.mostraDischi = true; return }
        const f = finestra
        const voci = [
            { text: Core.tr("ui.fm_apri"), accent: true, azione: () => lat.apri(v, tipo, false) },
            { text: Core.tr("ui.fm_apri_altro_pannello"), azione: () => lat.apri(v, tipo, true) }
        ]
        if (tipo === "removable") {
            const r = v.dev
            if (!v.path) voci.splice(0, 2,
                { text: Core.tr("ui.fm_monta_apri"), accent: true, azione: () => lat.montaRimovibile(r, false) },
                { text: Core.tr("ui.fm_monta"), azione: () => Core.richiesta("mount_device", { path: r.path }, () => f.caricaLuoghi(), e => f.avviso(e)) })
            voci.push({ separatore: true })
            if (v.path) voci.push({ text: Core.tr("ui.fm_smonta_disp"), azione: () => lat.smontaRimovibile(r) })
            if (!r.optical) voci.push({ text: Core.tr("ui.fm_espelli"), azione: () => lat.espelli(r) })
            // si formatta una partizione o un disco senza partizioni (non i volumi LUKS o LVM)
            if (!r.optical && (r.type === "part" || r.type === "disk")) voci.push({ text: Core.tr("ui.fm_formatta"), pericolo: true, azione: () =>
                f.formatta({ path: r.path, size: r.size, model: "", label: r.label || "", whole: r.path === r.disk,
                             mounted: !!r.mount, mounts: r.mount ? [r.mount] : [] }) })
            if (v.path) voci.push({ text: Core.tr("ui.fm_terminale_qui"), azione: () => Core.richiesta("terminal", { place: "", path: v.path }, null, e => f.avviso(e)) })
            f.menuSotto(voci, chi)
            return
        }
        if (tipo === "host") {
            const collegato = (dati.connected || []).indexOf(v.name) >= 0
            const montato = (dati.volumes || []).some(x => x.type === "fuse.sshfs" && x.name === v.name)
            voci.push({ separatore: true })
            voci.push({ text: Core.tr("ui.fm_terminale_host"), azione: () => Core.richiesta("terminal", { place: v.name, path: "~" }, null, e => f.avviso(e)) })
            if (!montato) voci.push({ text: Core.tr("ui.fm_monta_sshfs"), azione: () => Core.richiesta("mount", { place: v.name, path: "/" },
                d => { f.caricaLuoghi(); f.attivo.vai("", d.path) }, e => f.avviso(e)) })
            else voci.push({ text: Core.tr("ui.fm_smonta"), azione: () => lat.smonta(v.name) })
        } else if (tipo === "mount") {
            const m = v.mount
            voci.push({ separatore: true })
            if (m.mounted) voci.push({ text: Core.tr("ui.fm_mount_smonta"), azione: () => f.chiudiMount(m) })
            else voci.push({ text: Core.tr("ui.fm_mount_monta"), azione: () => f.apriMount(m, false) })
            if (m.type === "phone") {
                // si ricollega da solo ogni volta che il telefono si connette
                voci.push({ text: (m.auto === "login" ? "✓ " : "") + Core.tr("ui.fm_telefono_auto"), azione: () => f.telefonoAuto(m) })
            } else if (m.saved) {
                voci.push({ text: Core.tr("ui.fm_mount_modifica") + "…", azione: () => f.modificaMount(m) })
                voci.push({ text: Core.tr("ui.fm_mount_rimuovi"), pericolo: true, azione: () => f.togliMount(m) })
            }
        } else if (tipo === "bookmark") {
            voci.push({ separatore: true }, { text: Core.tr("ui.fm_togli_segnalibro"), azione: () => Core.richiesta("bookmark", { path: v.path, text: "remove" }, () => f.caricaLuoghi(), e => f.avviso(e)) })
        } else if (tipo === "volume" && v.type === "fuse.sshfs") {
            voci.push({ separatore: true }, { text: Core.tr("ui.fm_smonta"), azione: () => lat.smonta(v.name) })
        } else if (tipo === "place" && v.icon === "user-trash") {
            voci.push({ separatore: true }, { text: Core.tr("ui.fm_svuota_cestino"), pericolo: true, azione: () => f.svuotaCestino() })
        }
        if (tipo !== "host" && tipo !== "mount") voci.push({ text: Core.tr("ui.fm_terminale_qui"), azione: () => Core.richiesta("terminal", { place: "", path: v.path }, null, e => f.avviso(e)) })
        const p = chi.mapToItem(f, mx, my)
        f.menuSotto(voci, chi)
    }
    // rimovibili: monta (e apre), smonta, espelli
    function montaRimovibile(r, altro) {
        Core.richiesta("mount_device", { path: r.path }, d => {
            finestra.caricaLuoghi()
            finestra.aggiornaDischi()
            if (!d.path) return
            finestra.mostraDischi = false
            if (altro) finestra.apriNellAltro(finestra.attivo, "", d.path)
            else finestra.attivo.vai("", d.path)
        }, e => finestra.avviso(e))
    }
    function fuoriDa(punto) {
        for (const p of [finestra.attivo, finestra.altro])
            if (p.luogo === "" && (p.percorso === punto || p.percorso.indexOf(punto + "/") === 0)) p.vai("", Core.home)
    }
    function smontaRimovibile(r) {
        fuoriDa(r.mount)
        Core.richiesta("unmount_device", { path: r.path }, () => { finestra.caricaLuoghi(); finestra.aggiornaDischi() }, e => finestra.avviso(e))
    }
    function espelli(r) {
        // i pannelli dentro i file system del disco tornano alla home
        for (const x of (dati.removables || []))
            if (x.disk === r.disk && x.mount) fuoriDa(x.mount)
        Core.richiesta("eject", { path: r.disk }, () => {
            finestra.caricaLuoghi(); finestra.aggiornaDischi()
            finestra.avviso(Core.tr("ui.fm_espulso", r.name), true)
        }, e => finestra.avviso(e))
    }
    function smonta(host) {
        // i pannelli dentro il montaggio tornano a casa
        for (const p of [finestra.attivo, finestra.altro])
            if (p.luogo === "" && p.percorso.indexOf("/corewm/sshfs/" + host) >= 0) p.vai("", Core.home)
        Core.richiesta("unmount", { place: host }, () => finestra.caricaLuoghi(), e => finestra.avviso(e))
    }

    Flickable {
        BarraScorrimento {}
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
                    visible: modelData.entries.length > 0 || modelData.type === "net"
                    spacing: 1
                    Item {
                        width: gruppo.width
                        height: titoloGruppo.implicitHeight
                        Text {
                            id: titoloGruppo
                            topPadding: 8; bottomPadding: 4
                            text: Core.tr(gruppo.modelData.title).toUpperCase()
                            color: Core.c.dim_text
                            font.family: Core.car(10, "titles"); font.pixelSize: Core.px(10, "titles"); font.hintingPreference: Core.nitido(10, "titles"); font.letterSpacing: Core.passo(10, "titles", "", 2)
                        }
                        // + : nuovo montaggio
                        Rectangle {
                            visible: gruppo.modelData.type === "net"
                            anchors { right: parent.right; rightMargin: 4; bottom: parent.bottom; bottomMargin: 2 }
                            width: 20; height: Core.alto(18); radius: 3
                            color: piu.containsMouse ? Core.alfa(Core.c.accent, 0.18) : "transparent"
                            border.width: piu.containsMouse ? 1 : 0
                            border.color: Core.alfa(Core.c.accent, 0.6)
                            Text {
                                anchors.centerIn: parent
                                text: "+"
                                color: Core.c.accent
                                font.family: Core.car(14, "text"); font.pixelSize: Core.px(14, "text"); font.hintingPreference: Core.nitido(14, "text"); font.letterSpacing: Core.passo(14, "text"); font.bold: true
                            }
                            MouseArea {
                                id: piu
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { lat.finestra.nascondiSuggerimento(parent); lat.finestra.modificaMount(null) }
                                onContainsMouseChanged: containsMouse ? lat.finestra.suggerisci(parent, Core.tr("ui.fm_mount_nuovo")) : lat.finestra.nascondiSuggerimento(parent)
                            }
                        }
                    }
                    Repeater {
                        model: gruppo.modelData.entries
                        Item {
                            id: voce
                            required property var modelData
                            width: gruppo.width
                            height: Math.max(26, Core.corpo + 14)
                            readonly property bool qui: lat.attivo(modelData, gruppo.modelData.type)
                            readonly property bool collegato: modelData.kind === "host" ? (lat.dati.connected || []).indexOf(modelData.name) >= 0
                                                            : modelData.kind === "mount" ? modelData.mount.mounted
                                                            : modelData.kind === "removable" && !!modelData.path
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
                                x: 32; width: parent.width - 44 - tipoVoce.width
                                anchors.verticalCenter: parent.verticalCenter
                                elide: Text.ElideRight
                                text: lat.nome(voce.modelData, gruppo.modelData.type)
                                color: voce.qui ? Core.c.accent : Core.c.text
                                font.family: Core.griglia.nome(Core.carattere, Core.corpo); font.pixelSize: Core.corpo; font.hintingPreference: Core.griglia.nitido(Core.carattere, Core.corpo); font.letterSpacing: Core.griglia.passo(Core.carattere, Core.corpo)
                            }
                            Text {
                                id: tipoVoce
                                anchors { right: parent.right; rightMargin: 20; verticalCenter: parent.verticalCenter }
                                text: voce.modelData.kind === "mount" ? (voce.modelData.mount.failed ? "! " : voce.modelData.mount.auto ? "↻ " : "") + (voce.modelData.mount.type === "phone" ? "BT" : voce.modelData.mount.type.toUpperCase())
                                    : voce.modelData.kind === "host" ? "SFTP"
                                    : voce.modelData.kind === "removable" ? voce.modelData.dev.fs.toUpperCase() : ""
                                color: voce.modelData.kind === "mount" && voce.modelData.mount.failed ? Core.c.maintenance : Core.c.dim_text
                                font.family: Core.car(9, "text"); font.pixelSize: Core.px(9, "text"); font.hintingPreference: Core.nitido(9, "text"); font.letterSpacing: Core.passo(9, "text")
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
                                enabled: gruppo.modelData.type !== "net" && (gruppo.modelData.type !== "disks" || !!voce.modelData.path) && voce.modelData.icon !== "user-trash"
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
            // tag dell'indice dei documenti: i più usati, come etichette
            Text {
                visible: Core.indiceAttivo && Core.tagIndice.length > 0
                topPadding: 8; bottomPadding: 4
                text: Core.tr("ui.fm_tag").toUpperCase()
                color: Core.c.dim_text
                font.family: Core.car(10, "titles"); font.pixelSize: Core.px(10, "titles"); font.hintingPreference: Core.nitido(10, "titles"); font.letterSpacing: Core.passo(10, "titles", "", 2)
            }
            Flow {
                visible: Core.indiceAttivo && Core.tagIndice.length > 0
                width: col.width
                spacing: 4
                leftPadding: 6
                Repeater {
                    // prima quelli dell'utente, poi gli automatici, poi gli argomenti
                    model: ["user", "tag", "topic"].reduce((l, k) => l.concat(Core.tagIndice.filter(t => t.kind === k)), []).slice(0, 16)
                    Rectangle {
                        id: et
                        required property var modelData
                        readonly property color tinta: modelData.kind === "user" ? Core.c.accent : Core.c.dim_text
                        width: testoEt.implicitWidth + 12; height: Core.alto(20); radius: 3
                        color: areaEt.containsMouse ? Core.alfa(Core.c.accent, 0.15) : "transparent"
                        border.width: 1
                        border.color: Core.alfa(et.tinta, 0.5)
                        Text {
                            id: testoEt
                            anchors.centerIn: parent
                            text: "#" + et.modelData.tag
                            color: areaEt.containsMouse ? Core.c.accent : et.tinta
                            font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                        }
                        MouseArea {
                            id: areaEt
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: lat.finestra.cercaTag(et.modelData.tag)
                        }
                    }
                }
            }
        }
    }
}
