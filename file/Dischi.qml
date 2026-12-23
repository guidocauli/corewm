// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Dischi e file system: panoramica dello spazio occupato sui file system dei
// dischi, i dischi con partizioni e volumi (LUKS, LVM), i rimovibili con
// monta, smonta, espelli e formatta (udisks2), e tutti i montaggi (dischi, rete,
// memoria, altri). Un clic su un file system montato lo apre nel pannello.
import QtQuick
import Quickshell

Smussato {
    id: vista
    property var finestra
    property var dati: ({ disks: [], mounts: [], used: 0, total: 0, udisks: false })
    property bool carico: false
    riempimento: Core.c.surface
    linea: Core.c.inactive_line
    smusso: 8

    function aggiorna() {
        Core.richiesta("disks", {}, d => { vista.dati = d; vista.carico = true }, e => vista.finestra.avviso(e))
    }
    onVisibleChanged: if (visible) aggiorna()
    // i rimovibili vanno e vengono: si rilegge mentre la vista è aperta
    Timer { interval: 4000; repeat: true; running: vista.visible; onTriggered: vista.aggiorna() }

    function frazione(u, t) { return t > 0 ? Math.max(0, Math.min(1, u / t)) : 0 }
    function apri(punto) { finestra.mostraDischi = false; finestra.attivo.vai("", punto) }
    function monta(dev) {
        Core.richiesta("mount_device", { path: dev }, d => { vista.aggiorna(); finestra.caricaLuoghi(); if (d.path) vista.apri(d.path) },
                       e => finestra.avviso(e))
    }
    function smonta(dev, punto) {
        // i pannelli dentro il file system tornano alla cartella home
        for (const p of [finestra.attivo, finestra.altro])
            if (p.luogo === "" && (p.percorso === punto || p.percorso.indexOf(punto + "/") === 0)) p.vai("", Core.home)
        Core.richiesta("unmount_device", { path: dev }, () => { vista.aggiorna(); finestra.caricaLuoghi() }, e => finestra.avviso(e))
    }
    // attiva o disattiva un gruppo LVM (pkexec: chiede la password all'agente polkit)
    function lvm(op, nome) {
        Core.richiesta(op, { name: nome }, () => { vista.aggiorna(); finestra.caricaLuoghi() }, e => finestra.avviso(e))
    }
    function espelli(disco) {
        Core.richiesta("eject", { path: disco.path }, () => {
            vista.aggiorna(); finestra.caricaLuoghi()
            finestra.avviso(Core.tr("ui.fm_espulso", disco.model || disco.name), true)
        }, e => finestra.avviso(e))
    }
    // file system che si possono montare (non swap, contenitori LUKS o LVM)
    function montabile(x) {
        return x.fs && ["swap", "crypto_LUKS", "LVM2_member", "linux_raid_member", "zfs_member"].indexOf(x.fs) < 0
    }
    // si formatta: rimovibile, scrivibile, con i file system montati (se ce
    // ne sono) solo dove si montano i rimovibili (il resto lo rifiuta il backend)
    function puntoRimovibile(p) { return /^\/(run\/media|media|mnt)\//.test(p) }
    function formattabile(x, tutti) {
        if (!vista.dati.udisks || !x.removable || x.read_only) return false
        return tutti.every(y => (y.mounts || []).every(m => vista.puntoRimovibile(m)))
    }
    function formatta(x, intero, tutti) {
        const montati = tutti.reduce((l, y) => l.concat(y.mounts || []), [])
        finestra.formatta({ path: x.path, size: x.size, model: x.model || "", label: intero ? "" : (x.label || ""),
                            whole: intero, mounted: montati.length > 0, mounts: montati })
    }
    // punti di montaggio di sistema: niente "Smonta"
    function diSistema(p) { return ["/", "/boot", "/boot/efi", "/efi", "/home", "/usr", "/var", "/nix"].indexOf(p) >= 0 }
    function iconaDisco(d) {
        if (d.type === "rom") return "media-optical"
        if (d.removable || d.transport === "usb") return "drive-removable-media-usb"
        if (d.transport === "nvme") return "drive-harddisk-solidstate"
        return "drive-harddisk"
    }
    function iconaCategoria(c) {
        return { disk: "drive-harddisk", removable: "drive-removable-media", network: "folder-remote", memory: "media-memory" }[c] || "folder"
    }

    // barra d'uso: si accende oltre il 90%
    component Uso: Item {
        id: uso
        property real usato: 0
        property real totale: 0
        readonly property real f: vista.frazione(usato, totale)
        height: 6
        Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.accent, 0.15) }
        Rectangle {
            width: parent.width * uso.f; height: parent.height
            color: uso.f > 0.9 ? Core.c.critical : Core.c.accent
        }
    }
    component Tastino: Pulsante { implicitHeight: Core.alto(24); dimensione: 10 }
    // una riga di volume: partizione, LUKS, LV (rientra col livello), con
    // apri, monta, smonta; un PV dice il suo gruppo (o «Attiva LVM»)
    component RigaVolume: Rectangle {
                                id: parte
                                property var v: ({})
                                property string etichetta: ""
                                readonly property var modelData: v
                                readonly property bool montata: (modelData.mounts || []).length > 0
                                readonly property string punto: montata ? modelData.mounts[0] : ""
                                height: Core.alto(40)
                                color: zonaParte.containsMouse && montata ? Core.alfa(Core.c.accent, 0.08) : "transparent"
                                Rectangle {
                                    x: (parte.modelData.level - 1) * 16
                                    width: 2; height: parent.height
                                    color: parte.montata ? Core.c.accent : Core.c.inactive_line
                                }
                                Column {
                                    x: (parte.modelData.level - 1) * 16 + 10
                                    width: parent.width - x - azioniParte.width - 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 3
                                    Text {
                                        width: parent.width; elide: Text.ElideRight
                                        text: (parte.etichetta || parte.modelData.label || parte.modelData.name) + "  ·  "
                                              + (parte.modelData.fs === "LVM2_member" ? Core.tr("ui.fm_lvm_pv_di", parte.modelData.group || "—")
                                                 : (parte.modelData.fs || parte.modelData.type)) + "  ·  " + Core.misura(parte.modelData.size)
                                              + (parte.montata ? "  →  " + parte.modelData.mounts.join(", ") : "")
                                        color: parte.montata ? Core.c.text : Core.c.dim_text
                                        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                                    }
                                    Row {
                                        visible: parte.montata && parte.modelData.total > 0
                                        spacing: 8
                                        Uso { width: 220; anchors.verticalCenter: parent.verticalCenter; usato: parte.modelData.used; totale: parte.modelData.total }
                                        Text {
                                            text: Core.tr("ui.fm_usato_di", Core.misura(parte.modelData.used), Core.misura(parte.modelData.total))
                                            color: Core.c.dim_text
                                            font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                                        }
                                    }
                                }
                                MouseArea {
                                    id: zonaParte
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: parte.montata ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: if (parte.montata) vista.apri(parte.punto)
                                }
                                Row {
                                    id: azioniParte
                                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                    spacing: 4
                                    Tastino {
                                        visible: parte.montata
                                        testo: Core.tr("ui.fm_apri")
                                        onPremuto: vista.apri(parte.punto)
                                    }
                                    // lo spazio occupato del file system, in Monarch
                                    Tastino {
                                        visible: parte.montata && !!Core.monarch
                                        testo: Core.tr("ui.fm_spazio_monarch")
                                        onPremuto: Core.analizzaSpazio(parte.punto)
                                    }
                                    Tastino {
                                        visible: !parte.montata && vista.montabile(parte.modelData) && vista.dati.udisks
                                        testo: Core.tr("ui.fm_monta")
                                        onPremuto: vista.monta(parte.modelData.path)
                                    }
                                    Tastino {
                                        visible: parte.modelData.fs === "LVM2_member" && !parte.modelData.group
                                        testo: Core.tr("ui.fm_lvm_attiva")
                                        onPremuto: vista.lvm("lvm_activate", "")
                                    }
                                    Tastino {
                                        visible: parte.montata && !vista.diSistema(parte.punto) && vista.dati.udisks
                                        testo: Core.tr("ui.fm_smonta_disp")
                                        onPremuto: vista.smonta(parte.modelData.path, parte.punto)
                                    }
                                    Tastino {
                                        visible: parte.modelData.type === "part" && vista.formattabile(parte.modelData, [parte.modelData])
                                        testo: Core.tr("ui.fm_formatta")
                                        onPremuto: vista.formatta(parte.modelData, false, [parte.modelData])
                                    }
                                }
                            }


    Flickable {
        BarraScorrimento {}
        id: scorri
        anchors { fill: parent; margins: 12 }
        contentHeight: col.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: col
            width: scorri.width
            spacing: 10

            // --- panoramica -------------------------------------------------
            Item {
                width: col.width; height: Core.alto(30)
                Etichetta { testo: Core.tr("ui.fm_dischi_titolo"); dimensione: 13; anchors.verticalCenter: parent.verticalCenter }
                Row {
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: 6
                    Tastino { testo: Core.tr("ui.fm_aggiorna"); onPremuto: vista.aggiorna() }
                    Tastino { testo: "×"; onPremuto: vista.finestra.mostraDischi = false }
                }
            }
            Column {
                width: col.width
                spacing: 4
                Text {
                    text: Core.tr("ui.fm_dischi_panoramica", Core.misura(vista.dati.used), Core.misura(vista.dati.total),
                                  Math.round(100 * vista.frazione(vista.dati.used, vista.dati.total)))
                    color: Core.c.text
                    font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
                }
                Uso { width: col.width; height: 10; usato: vista.dati.used; totale: vista.dati.total }
                Text {
                    visible: vista.carico && !vista.dati.udisks
                    text: Core.tr("ui.fm_dischi_senza_udisks")
                    color: Core.c.maintenance
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
            }

            // --- dischi e partizioni ------------------------------------------
            Text {
                topPadding: 6
                text: Core.tr("ui.fm_dischi_dischi").toUpperCase()
                color: Core.c.dim_text
                font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles", "", 2)
            }
            Repeater {
                model: vista.dati.disks
                Rectangle {
                    id: disco
                    required property var modelData
                    width: col.width
                    height: colDisco.implicitHeight + 16
                    color: Core.c.background
                    border.width: 1; border.color: Core.c.inactive_line
                    Column {
                        id: colDisco
                        x: 8; y: 8; width: parent.width - 16
                        spacing: 4
                        Item {
                            width: parent.width; height: 32
                            Icona {
                                anchors.verticalCenter: parent.verticalCenter
                                lato: 28
                                source: Quickshell.iconPath(vista.iconaDisco(disco.modelData), true) || Quickshell.iconPath("drive-harddisk", true)
                            }
                            Column {
                                x: 38; anchors.verticalCenter: parent.verticalCenter
                                Text {
                                    text: (disco.modelData.model || disco.modelData.name) + "  ·  " + Core.misura(disco.modelData.size)
                                    color: Core.c.text
                                    font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles"); font.weight: Font.Bold
                                }
                                Text {
                                    text: disco.modelData.path
                                          + (disco.modelData.transport ? "  ·  " + disco.modelData.transport.toUpperCase() : "")
                                          + (disco.modelData.removable ? "  ·  " + Core.tr("ui.fm_rimovibile") : "")
                                          + (disco.modelData.read_only ? "  ·  " + Core.tr("ui.fm_sola_lettura") : "")
                                    color: Core.c.dim_text
                                    font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                                }
                            }
                            Row {
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                spacing: 4
                                Tastino {
                                    readonly property var tutti: [disco.modelData].concat(disco.modelData.parts)
                                    visible: disco.modelData.type === "disk" && vista.formattabile(disco.modelData, tutti)
                                    testo: Core.tr("ui.fm_formatta_disco")
                                    onPremuto: vista.formatta(disco.modelData, true, tutti)
                                }
                                Tastino {
                                    visible: disco.modelData.removable && vista.dati.udisks
                                    testo: Core.tr("ui.fm_espelli")
                                    onPremuto: vista.espelli(disco.modelData)
                                }
                            }
                        }
                        // parti: partizioni, volumi LUKS e LVM (rientrano col livello)
                        // file system sull'intero disco (senza partizioni, come certe
                        // chiavette): il disco stesso è l'unica parte
                        Repeater {
                            model: disco.modelData.parts.length > 0 ? disco.modelData.parts
                                 : (disco.modelData.fs || (disco.modelData.mounts || []).length > 0 ? [Object.assign({}, disco.modelData, { level: 1 })] : [])
                            RigaVolume {
                                required property var modelData
                                width: colDisco.width
                                v: modelData
                            }
                        }
                    }
                }
            }

            // --- gruppi di volumi LVM -------------------------------------------
            Text {
                visible: (vista.dati.groups || []).length > 0
                topPadding: 6
                text: Core.tr("ui.fm_lvm_gruppi").toUpperCase()
                color: Core.c.dim_text
                font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles", "", 2)
            }
            Repeater {
                model: vista.dati.groups || []
                Rectangle {
                    id: gruppo
                    required property var modelData
                    width: col.width
                    height: colGruppo.implicitHeight + 16
                    color: Core.c.background
                    border.width: 1; border.color: Core.c.inactive_line
                    Column {
                        id: colGruppo
                        x: 8; y: 8; width: parent.width - 16
                        spacing: 4
                        Item {
                            width: parent.width; height: 46
                            Icona {
                                y: 2
                                lato: 28
                                source: Quickshell.iconPath("drive-multidisk", true) || Quickshell.iconPath("drive-harddisk", true)
                            }
                            Column {
                                x: 38; width: parent.width - 38 - azioniGruppo.width - 8
                                spacing: 3
                                Text {
                                    text: gruppo.modelData.name + "  ·  LVM  ·  " + Core.misura(gruppo.modelData.size)
                                          + (gruppo.modelData.active ? "" : "  ·  " + Core.tr("ui.fm_lvm_inattivo"))
                                    color: Core.c.text
                                    font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles"); font.weight: Font.Bold
                                }
                                Text {
                                    width: parent.width; elide: Text.ElideRight
                                    text: Core.tr("ui.fm_lvm_pv", (gruppo.modelData.pvs || []).join(", ") || "—")
                                    color: Core.c.dim_text
                                    font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                                }
                                Row {
                                    spacing: 8
                                    Uso { width: 220; anchors.verticalCenter: parent.verticalCenter; usato: gruppo.modelData.used; totale: gruppo.modelData.size }
                                    Text {
                                        text: Core.tr(gruppo.modelData.exact ? "ui.fm_lvm_spazio" : "ui.fm_lvm_spazio_stima",
                                                      Core.misura(gruppo.modelData.used), Core.misura(gruppo.modelData.free))
                                        color: Core.c.dim_text
                                        font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                                    }
                                }
                            }
                            Row {
                                id: azioniGruppo
                                anchors { right: parent.right; top: parent.top }
                                spacing: 4
                                Tastino {
                                    visible: gruppo.modelData.active
                                    testo: Core.tr("ui.fm_lvm_disattiva")
                                    onPremuto: vista.finestra.conferma(Core.tr("ui.fm_lvm_disattiva"),
                                        Core.tr("ui.fm_lvm_disattiva_testo", gruppo.modelData.name), Core.tr("ui.fm_lvm_disattiva"), true,
                                        () => vista.lvm("lvm_deactivate", gruppo.modelData.name))
                                }
                                Tastino {
                                    visible: !gruppo.modelData.active
                                    testo: Core.tr("ui.fm_lvm_attiva")
                                    onPremuto: vista.lvm("lvm_activate", gruppo.modelData.name)
                                }
                            }
                        }
                        // volumi logici, con quello che contengono (LUKS, file system)
                        Repeater {
                            model: gruppo.modelData.lvs || []
                            Column {
                                id: volume
                                required property var modelData
                                width: colGruppo.width
                                RigaVolume {
                                    width: parent.width
                                    v: Object.assign({}, volume.modelData, { level: 1 })
                                    etichetta: volume.modelData.name
                                }
                                Repeater {
                                    model: volume.modelData.parts || []
                                    RigaVolume {
                                        required property var modelData
                                        width: volume.width
                                        v: Object.assign({}, modelData, { level: modelData.level + 1 })
                                    }
                                }
                            }
                        }
                        Text {
                            visible: (gruppo.modelData.lvs || []).length === 0
                            leftPadding: 10
                            text: Core.tr("ui.fm_lvm_nessun_lv")
                            color: Core.c.dim_text
                            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                        }
                    }
                }
            }

            // --- tutti i file system montati -----------------------------------
            Text {
                topPadding: 6
                text: Core.tr("ui.fm_dischi_montaggi").toUpperCase()
                color: Core.c.dim_text
                font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles", "", 2)
            }
            Repeater {
                model: vista.dati.mounts
                Rectangle {
                    id: mont
                    required property var modelData
                    width: col.width; height: Core.alto(40)
                    color: zonaMont.containsMouse ? Core.alfa(Core.c.accent, 0.08) : "transparent"
                    Icona {
                        x: 6; anchors.verticalCenter: parent.verticalCenter
                        lato: 20
                        source: Quickshell.iconPath(vista.iconaCategoria(mont.modelData.category), true) || Quickshell.iconPath("folder", true)
                    }
                    Column {
                        x: 36; width: parent.width - 36 - 230 - (Core.monarch ? 120 : 0)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Text {
                            width: parent.width; elide: Text.ElideMiddle
                            text: mont.modelData.point + (mont.modelData.read_only ? "  ·  " + Core.tr("ui.fm_sola_lettura") : "")
                            color: Core.c.text
                            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                        }
                        Text {
                            width: parent.width; elide: Text.ElideMiddle
                            text: Core.tr("ui.fm_cat_" + mont.modelData.category) + "  ·  " + mont.modelData.fs + "  ·  " + mont.modelData.source
                            color: Core.c.dim_text
                            font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                        }
                    }
                    Column {
                        anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                        width: 210
                        spacing: 3
                        visible: mont.modelData.total > 0
                        Uso { width: parent.width; usato: mont.modelData.used; totale: mont.modelData.total }
                        Text {
                            text: Core.tr("ui.fm_usato_di", Core.misura(mont.modelData.used), Core.misura(mont.modelData.total))
                                  + "  ·  " + Core.tr("ui.fm_libero_n", Core.misura(mont.modelData.free))
                            color: Core.c.dim_text
                            font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                        }
                    }
                    MouseArea {
                        id: zonaMont
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                        // clic: apre; clic centrale: lo spazio occupato in Monarch
                        onClicked: m => { if (m.button === Qt.MiddleButton) Core.analizzaSpazio(mont.modelData.point); else vista.apri(mont.modelData.point) }
                    }
                    Tastino {
                        anchors { right: parent.right; rightMargin: 222; verticalCenter: parent.verticalCenter }
                        visible: !!Core.monarch && (mont.modelData.category === "disk" || mont.modelData.category === "removable" || mont.modelData.category === "network")
                        testo: Core.tr("ui.fm_spazio_monarch")
                        onPremuto: Core.analizzaSpazio(mont.modelData.point)
                    }
                }
            }
            Text {
                visible: vista.carico && vista.dati.disks.length === 0
                text: Core.tr("ui.fm_dischi_nessuno")
                color: Core.c.dim_text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
        }
    }
}
