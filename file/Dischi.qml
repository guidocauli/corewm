// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Dischi e file system: panoramica dello spazio occupato sui file system dei
// dischi, i dischi con partizioni e volumi (LUKS, LVM), i rimovibili con
// monta, smonta ed espelli (udisks2), e tutti i montaggi (dischi, rete,
// memoria, altri). Un clic su un file system montato lo apre nel pannello.
import QtQuick
import Quickshell

Smussato {
    id: vista
    property var finestra
    property var dati: ({ dischi: [], montaggi: [], usato: 0, totale: 0, udisks: false })
    property bool carico: false
    riempimento: Core.c.superficie
    linea: Core.c.lineaInattiva
    smusso: 8

    function aggiorna() {
        Core.richiesta("dischi", {}, d => { vista.dati = d; vista.carico = true }, e => vista.finestra.avviso(e))
    }
    onVisibleChanged: if (visible) aggiorna()
    // i rimovibili vanno e vengono: si rilegge mentre la vista è aperta
    Timer { interval: 4000; repeat: true; running: vista.visible; onTriggered: vista.aggiorna() }

    function frazione(u, t) { return t > 0 ? Math.max(0, Math.min(1, u / t)) : 0 }
    function apri(punto) { finestra.mostraDischi = false; finestra.attivo.vai("", punto) }
    function monta(dev) {
        Core.richiesta("monta_disp", { percorso: dev }, d => { vista.aggiorna(); finestra.caricaLuoghi(); if (d.percorso) vista.apri(d.percorso) },
                       e => finestra.avviso(e))
    }
    function smonta(dev, punto) {
        // i pannelli dentro il file system tornano alla cartella home
        for (const p of [finestra.attivo, finestra.altro])
            if (p.luogo === "" && (p.percorso === punto || p.percorso.indexOf(punto + "/") === 0)) p.vai("", Core.home)
        Core.richiesta("smonta_disp", { percorso: dev }, () => { vista.aggiorna(); finestra.caricaLuoghi() }, e => finestra.avviso(e))
    }
    function espelli(disco) {
        Core.richiesta("espelli", { percorso: disco.percorso }, () => {
            vista.aggiorna(); finestra.caricaLuoghi()
            finestra.avviso(Core.tr("ui.fm_espulso", disco.modello || disco.nome), true)
        }, e => finestra.avviso(e))
    }
    // file system che si possono montare (non swap, contenitori LUKS o LVM)
    function montabile(x) {
        return x.fs && ["swap", "crypto_LUKS", "LVM2_member", "linux_raid_member", "zfs_member"].indexOf(x.fs) < 0
    }
    // punti di montaggio di sistema: niente "Smonta"
    function diSistema(p) { return ["/", "/boot", "/boot/efi", "/efi", "/home", "/usr", "/var", "/nix"].indexOf(p) >= 0 }
    function iconaDisco(d) {
        if (d.tipo === "rom") return "media-optical"
        if (d.rimovibile || d.trasporto === "usb") return "drive-removable-media-usb"
        if (d.trasporto === "nvme") return "drive-harddisk-solidstate"
        return "drive-harddisk"
    }
    function iconaCategoria(c) {
        return { disco: "drive-harddisk", rimovibile: "drive-removable-media", rete: "folder-remote", memoria: "media-memory" }[c] || "folder"
    }

    // barra d'uso: si accende oltre il 90%
    component Uso: Item {
        id: uso
        property real usato: 0
        property real totale: 0
        readonly property real f: vista.frazione(usato, totale)
        height: 6
        Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.accento, 0.15) }
        Rectangle {
            width: parent.width * uso.f; height: parent.height
            color: uso.f > 0.9 ? Core.c.critico : Core.c.accento
        }
    }
    component Tastino: Pulsante { implicitHeight: 24; dimensione: 10 }

    Flickable {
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
                width: col.width; height: 30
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
                    text: Core.tr("ui.fm_dischi_panoramica", Core.misura(vista.dati.usato), Core.misura(vista.dati.totale),
                                  Math.round(100 * vista.frazione(vista.dati.usato, vista.dati.totale)))
                    color: Core.c.testo
                    font.family: Core.fontMono; font.pixelSize: 13
                }
                Uso { width: col.width; height: 10; usato: vista.dati.usato; totale: vista.dati.totale }
                Text {
                    visible: vista.carico && !vista.dati.udisks
                    text: Core.tr("ui.fm_dischi_senza_udisks")
                    color: Core.c.manutenzione
                    font.family: Core.fontMono; font.pixelSize: 11
                }
            }

            // --- dischi e partizioni ------------------------------------------
            Text {
                topPadding: 6
                text: Core.tr("ui.fm_dischi_dischi").toUpperCase()
                color: Core.c.testoTenue
                font.family: Core.fontTitoli; font.pixelSize: 11; font.letterSpacing: 2
            }
            Repeater {
                model: vista.dati.dischi
                Rectangle {
                    id: disco
                    required property var modelData
                    width: col.width
                    height: colDisco.implicitHeight + 16
                    color: Core.c.fondo
                    border.width: 1; border.color: Core.c.lineaInattiva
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
                                    text: (disco.modelData.modello || disco.modelData.nome) + "  ·  " + Core.misura(disco.modelData.dimensione)
                                    color: Core.c.testo
                                    font.family: Core.fontTitoli; font.pixelSize: 13; font.weight: Font.Bold
                                }
                                Text {
                                    text: disco.modelData.percorso
                                          + (disco.modelData.trasporto ? "  ·  " + disco.modelData.trasporto.toUpperCase() : "")
                                          + (disco.modelData.rimovibile ? "  ·  " + Core.tr("ui.fm_rimovibile") : "")
                                          + (disco.modelData.sola_lettura ? "  ·  " + Core.tr("ui.fm_sola_lettura") : "")
                                    color: Core.c.testoTenue
                                    font.family: Core.fontMono; font.pixelSize: 10
                                }
                            }
                            Tastino {
                                visible: disco.modelData.rimovibile && vista.dati.udisks
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                testo: Core.tr("ui.fm_espelli")
                                onPremuto: vista.espelli(disco.modelData)
                            }
                        }
                        // parti: partizioni, volumi LUKS e LVM (rientrano col livello)
                        // file system sull'intero disco (senza partizioni, come certe
                        // chiavette): il disco stesso è l'unica parte
                        Repeater {
                            model: disco.modelData.parti.length > 0 ? disco.modelData.parti
                                 : (disco.modelData.fs || (disco.modelData.montaggi || []).length > 0 ? [Object.assign({}, disco.modelData, { livello: 1 })] : [])
                            Rectangle {
                                id: parte
                                required property var modelData
                                readonly property bool montata: (modelData.montaggi || []).length > 0
                                readonly property string punto: montata ? modelData.montaggi[0] : ""
                                width: colDisco.width; height: 40
                                color: zonaParte.containsMouse && montata ? Core.alfa(Core.c.accento, 0.08) : "transparent"
                                Rectangle {
                                    x: (parte.modelData.livello - 1) * 16
                                    width: 2; height: parent.height
                                    color: parte.montata ? Core.c.accento : Core.c.lineaInattiva
                                }
                                Column {
                                    x: (parte.modelData.livello - 1) * 16 + 10
                                    width: parent.width - x - azioniParte.width - 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 3
                                    Text {
                                        width: parent.width; elide: Text.ElideRight
                                        text: (parte.modelData.etichetta || parte.modelData.nome) + "  ·  "
                                              + (parte.modelData.fs || parte.modelData.tipo) + "  ·  " + Core.misura(parte.modelData.dimensione)
                                              + (parte.montata ? "  →  " + parte.modelData.montaggi.join(", ") : "")
                                        color: parte.montata ? Core.c.testo : Core.c.testoTenue
                                        font.family: Core.fontMono; font.pixelSize: 12
                                    }
                                    Row {
                                        visible: parte.montata && parte.modelData.totale > 0
                                        spacing: 8
                                        Uso { width: 220; anchors.verticalCenter: parent.verticalCenter; usato: parte.modelData.usato; totale: parte.modelData.totale }
                                        Text {
                                            text: Core.tr("ui.fm_usato_di", Core.misura(parte.modelData.usato), Core.misura(parte.modelData.totale))
                                            color: Core.c.testoTenue
                                            font.family: Core.fontMono; font.pixelSize: 10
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
                                    Tastino {
                                        visible: !parte.montata && vista.montabile(parte.modelData) && vista.dati.udisks
                                        testo: Core.tr("ui.fm_monta")
                                        onPremuto: vista.monta(parte.modelData.percorso)
                                    }
                                    Tastino {
                                        visible: parte.montata && !vista.diSistema(parte.punto) && vista.dati.udisks
                                        testo: Core.tr("ui.fm_smonta_disp")
                                        onPremuto: vista.smonta(parte.modelData.percorso, parte.punto)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // --- tutti i file system montati -----------------------------------
            Text {
                topPadding: 6
                text: Core.tr("ui.fm_dischi_montaggi").toUpperCase()
                color: Core.c.testoTenue
                font.family: Core.fontTitoli; font.pixelSize: 11; font.letterSpacing: 2
            }
            Repeater {
                model: vista.dati.montaggi
                Rectangle {
                    id: mont
                    required property var modelData
                    width: col.width; height: 40
                    color: zonaMont.containsMouse ? Core.alfa(Core.c.accento, 0.08) : "transparent"
                    Icona {
                        x: 6; anchors.verticalCenter: parent.verticalCenter
                        lato: 20
                        source: Quickshell.iconPath(vista.iconaCategoria(mont.modelData.categoria), true) || Quickshell.iconPath("folder", true)
                    }
                    Column {
                        x: 36; width: parent.width - 36 - 230
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Text {
                            width: parent.width; elide: Text.ElideMiddle
                            text: mont.modelData.punto + (mont.modelData.sola_lettura ? "  ·  " + Core.tr("ui.fm_sola_lettura") : "")
                            color: Core.c.testo
                            font.family: Core.fontMono; font.pixelSize: 12
                        }
                        Text {
                            width: parent.width; elide: Text.ElideMiddle
                            text: Core.tr("ui.fm_cat_" + mont.modelData.categoria) + "  ·  " + mont.modelData.fs + "  ·  " + mont.modelData.sorgente
                            color: Core.c.testoTenue
                            font.family: Core.fontMono; font.pixelSize: 10
                        }
                    }
                    Column {
                        anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                        width: 210
                        spacing: 3
                        visible: mont.modelData.totale > 0
                        Uso { width: parent.width; usato: mont.modelData.usato; totale: mont.modelData.totale }
                        Text {
                            text: Core.tr("ui.fm_usato_di", Core.misura(mont.modelData.usato), Core.misura(mont.modelData.totale))
                                  + "  ·  " + Core.tr("ui.fm_libero_n", Core.misura(mont.modelData.libero))
                            color: Core.c.testoTenue
                            font.family: Core.fontMono; font.pixelSize: 10
                        }
                    }
                    MouseArea {
                        id: zonaMont
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: vista.apri(mont.modelData.punto)
                    }
                }
            }
            Text {
                visible: vista.carico && vista.dati.dischi.length === 0
                text: Core.tr("ui.fm_dischi_nessuno")
                color: Core.c.testoTenue
                font.family: Core.fontMono; font.pixelSize: 12
            }
        }
    }
}
