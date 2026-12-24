// Inti — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Sfondi: uno per tutti i monitor e, se serve, uno per ciascuno. Tipi: di
// serie, colore del tema, tinta unita, sfumatura, immagine (con anteprime
// della cartella), cartella a rotazione. Scrive [wallpapers] in corewm.toml
// con corewmctl config-set; la shell lo rilegge subito.
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io

Item {
    id: pag
    // finestra stretta: il monitor si sceglie da una tendina
    readonly property bool stretto: width < 560
    Component.onCompleted: { Core.caricaUscite(); scegli("all") }

    // monitor scelto e bozza della sua voce
    property string monitor: "all"
    property var bozza: Core.leggiSfondo("")
    readonly property var voci: Core.config.wallpapers || ({})
    readonly property string proprio: voci[monitor] || ""
    function scegli(m) {
        monitor = m
        const v = voci[m] || (m === "all" ? "" : voci["all"] || "")
        const o = Core.leggiSfondo(v)
        if (!o.percorso) o.percorso = Core.cartellaImmagini + "/"
        bozza = o
        cartella.testo = cartellaDi(o.percorso)
        aperto = ""
        toccata = false
    }
    // toccata: la bozza ha modifiche non salvate; altrimenti segue corewm.toml
    // (che arriva dopo l'apertura della pagina e cambia dopo ogni salvataggio)
    property bool toccata: false
    onVociChanged: if (!toccata) scegli(monitor)
    function metti(k, v) { const o = Object.assign({}, bozza); o[k] = v; bozza = o; toccata = true }
    function cartellaDi(p) { return p.slice(-1) === "/" ? p.slice(0, -1) : p.replace(/\/[^\/]*$/, "") }
    function espandi(p) { return Core.espandi(p) }
    function applica() { toccata = false; Core.salvaSfondo(monitor, Core.scriviSfondo(bozza, monitor)) }
    // colore aperto nel selettore: "colore", "da", "a"
    property string aperto: ""

    // --- miniatura di uno sfondo al neon, con i colori del tema ------------------
    component Neon: Item {
        id: nn
        property string voce: ""
        readonly property string richiesta: voce ? [voce, "--size", "480x270", "--colors",
            [Core.c.background, Core.c.panel, Core.c.inactive_line, Core.c.accent, Core.c.critical].join(",")].join("\n") : ""
        onRichiestaChanged: attesa.restart()
        Component.onCompleted: attesa.restart()
        Timer { id: attesa; interval: 150; onTriggered: { p.running = false; if (nn.richiesta) { p.command = [Core.ctl, "wallpaper"].concat(nn.richiesta.split("\n")); p.running = true } else imNeon.source = "" } }
        Process { id: p; stdout: StdioCollector { onStreamFinished: { const f = text.trim(); if (f) imNeon.source = "file://" + f } } }
        Image { id: imNeon; anchors.fill: parent; asynchronous: true; smooth: true; mipmap: true; fillMode: Image.PreserveAspectCrop }
    }

    // --- anteprima di una voce, in piccolo (ferma) ------------------------------
    component Mini: Rectangle {
        id: mini
        property string voce: ""
        readonly property var o: Core.leggiSfondo(voce)
        color: o.tipo === "tinta" ? o.colore : Core.c.background
        clip: true
        gradient: o.tipo === "sfumatura" ? sfum : null
        Gradient {
            id: sfum
            // approssimata: verticale o orizzontale secondo l'angolo
            orientation: (o.angolo >= 45 && o.angolo < 135) || (o.angolo >= 225 && o.angolo < 315) ? Gradient.Horizontal : Gradient.Vertical
            GradientStop { position: 0; color: mini.o.angolo >= 135 && mini.o.angolo < 315 ? mini.o.a : mini.o.da }
            GradientStop { position: 1; color: mini.o.angolo >= 135 && mini.o.angolo < 315 ? mini.o.da : mini.o.a }
        }
        FolderListModel {
            id: primaImm
            folder: mini.o.tipo === "cartella" ? Core.urlCartella(pag.espandi(mini.o.percorso)) : ""
            nameFilters: ["*.png", "*.jpg", "*.jpeg", "*.webp", "*.bmp", "*.PNG", "*.JPG", "*.JPEG", "*.WEBP"]
            showDirs: false
        }
        Image {
            anchors.fill: parent
            asynchronous: true
            sourceSize: Qt.size(width * 2, height * 2)
            fillMode: Image.PreserveAspectCrop
            source: mini.o.tipo === "immagine" ? Core.urlDi(pag.espandi(mini.o.percorso))
                  : mini.o.tipo === "cartella" && primaImm.count > 0 ? Core.urlDi(primaImm.get(0, "filePath")) : ""
        }
        Neon { anchors.fill: parent; visible: mini.o.tipo === "neon"; voce: visible ? mini.voce : "" }
        Text {
            visible: mini.o.tipo === "serie" || mini.o.tipo === "tema"
            anchors.centerIn: parent
            text: Core.tr(mini.o.tipo === "serie" ? "ui.in_sf_serie" : "ui.in_sf_tema")
            color: Core.c.dim_text
            font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
        }
        Text {
            visible: mini.o.tipo === "cartella"
            anchors { right: parent.right; bottom: parent.bottom; margins: 4 }
            text: "▦ " + primaImm.count
            color: "white"; style: Text.Outline; styleColor: "black"
            font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
        }
    }

    // --- monitor a sinistra -------------------------------------------------------
    Tendina {
        id: tendinaMonitor
        visible: pag.stretto
        z: 5
        width: parent.width; height: Core.alto(30)
        voci: ["all"].concat(Core.uscite.map(u => u.name)).map(n => ({ id: n, text: n === "all" ? Core.tr("ui.in_sf_tutti") : n }))
        valore: pag.monitor
        onScelto: n => pag.scegli(n)
    }
    Column {
        id: colMonitor
        visible: !pag.stretto
        width: 250
        spacing: 10
        Titoletto { width: parent.width; testo: "ui.in_sf_monitor" }
        Repeater {
            model: ["all"].concat(Core.uscite.map(u => u.name))
            Item {
                id: vm
                required property string modelData
                readonly property bool scelto: pag.monitor === modelData
                readonly property string proprio: pag.voci[modelData] || ""
                width: colMonitor.width; height: 150
                Smussato {
                    anchors.fill: parent
                    smusso: Math.min(Core.forme.bevel, 8)
                    riempimento: vm.scelto ? Core.alfa(Core.c.accent, 0.12) : Core.c.surface
                    linea: vm.scelto ? Core.c.accent : Core.c.inactive_line
                }
                Mini {
                    x: 10; y: 10
                    width: parent.width - 20; height: 100
                    voce: vm.proprio || (vm.modelData === "all" ? "" : pag.voci["all"] || "")
                }
                Text {
                    x: 10; y: 116
                    width: parent.width - 20
                    elide: Text.ElideRight
                    text: vm.modelData === "all" ? Core.tr("ui.in_sf_tutti") : vm.modelData
                    color: vm.scelto ? Core.c.accent : Core.c.text
                    font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles"); font.weight: Font.Bold
                }
                Text {
                    x: 10; y: 132
                    width: parent.width - 20
                    elide: Text.ElideRight
                    visible: vm.modelData !== "all" && !vm.proprio
                    text: Core.tr("ui.in_sf_come_tutti")
                    color: Core.c.dim_text
                    font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: pag.scegli(vm.modelData) }
            }
        }
    }

    // --- voce del monitor scelto ------------------------------------------------------
    Flickable {
        BarraScorrimento {}
        id: scorri
        anchors { left: pag.stretto ? parent.left : colMonitor.right; leftMargin: pag.stretto ? 0 : 24; right: parent.right; top: pag.stretto ? tendinaMonitor.bottom : parent.top; topMargin: pag.stretto ? 12 : 0; bottom: parent.bottom }
        contentHeight: modulo.height + 20
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: modulo
            width: scorri.width - 12
            spacing: 10
            Titoletto {
                width: parent.width
                testo: pag.monitor === "all" ? Core.tr("ui.in_sf_tutti").toUpperCase() : pag.monitor
            }
            Flow {
                width: parent.width
                spacing: 8
                Repeater {
                    model: [["serie", "ui.in_sf_serie"], ["neon", "ui.in_sf_neon"], ["tema", "ui.in_sf_tema"], ["tinta", "ui.in_sf_tinta"],
                            ["sfumatura", "ui.in_sf_sfumatura"], ["immagine", "ui.in_sf_immagine"], ["cartella", "ui.in_sf_cartella"]]
                    Pulsante {
                        required property var modelData
                        implicitHeight: Core.alto(30); dimensione: 12
                        accento: pag.bozza.tipo === modelData[0]
                        testo: Core.tr(modelData[1])
                        onPremuto: pag.metti("tipo", modelData[0])
                    }
                }
                Pulsante {
                    visible: pag.monitor !== "all" && pag.proprio !== ""
                    implicitHeight: Core.alto(30); dimensione: 12
                    testo: Core.tr("ui.in_sf_usa_tutti")
                    onPremuto: { Core.salvaSfondo(pag.monitor, ""); pag.scegli(pag.monitor) }
                }
            }
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                text: Core.tr("ui.in_sf_aiuto_" + pag.bozza.tipo)
                color: Core.c.dim_text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }

            // trame al neon: un clic sceglie e applica
            Column {
                visible: pag.bozza.tipo === "neon"
                width: parent.width
                spacing: 10
                Flow {
                    width: parent.width
                    spacing: 10
                    Repeater {
                        model: Core.trameNeon
                        Item {
                            id: tn
                            required property string modelData
                            readonly property bool scelta: pag.bozza.trama === modelData
                            width: Math.min(256, (modulo.width - 10) / 2); height: width * 9 / 16 + 24
                            Neon {
                                width: parent.width; height: parent.height - 24
                                voce: pag.bozza.tipo === "neon" ? Core.voceNeon(tn.modelData, pag.bozza.cella, pag.bozza.seme, pag.bozza.luce) : ""
                                Rectangle { anchors.fill: parent; color: "transparent"; border.width: tn.scelta ? 2 : 1; border.color: tn.scelta ? Core.c.accent : an.containsMouse ? Core.alfa(Core.c.accent, 0.5) : Core.c.inactive_line }
                            }
                            Text {
                                anchors { left: parent.left; bottom: parent.bottom }
                                text: Core.tr("ui.in_sf_neon_" + tn.modelData)
                                color: tn.scelta ? Core.c.accent : Core.c.text
                                font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
                            }
                            MouseArea { id: an; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { pag.metti("trama", tn.modelData); pag.applica() } }
                        }
                    }
                }
                Regolatore { width: Math.min(parent.width, 480); etichetta: Core.tr("ui.in_sf_neon_cella"); minimo: 20; massimo: 120; passo: 2; valore: pag.bozza.cella; onCambiato: v => pag.metti("cella", v) }
                Regolatore { width: Math.min(parent.width, 480); etichetta: Core.tr("ui.in_sf_neon_luce"); minimo: 30; massimo: 200; passo: 5; unita: "%"; valore: pag.bozza.luce; onCambiato: v => pag.metti("luce", v) }
                Row {
                    spacing: 8
                    Pulsante { implicitHeight: Core.alto(32); dimensione: 12; testo: Core.tr("ui.in_sf_neon_altro"); onPremuto: pag.metti("seme", pag.bozza.seme % 9999 + 1) }
                    Pulsante { implicitHeight: Core.alto(32); dimensione: 12; accento: true; testo: Core.tr("ui.in_applica"); onPremuto: pag.applica() }
                }
            }

            // tinta unita
            Column {
                visible: pag.bozza.tipo === "tinta"
                width: parent.width
                spacing: 8
                SelettoreColore {
                    width: Math.min(parent.width, 480)
                    conContagocce: false
                    valore: pag.bozza.colore
                    onScelto: c => { pag.metti("colore", c); pag.applica() }
                }
            }

            // sfumatura: due colori e angolo
            Column {
                visible: pag.bozza.tipo === "sfumatura"
                width: parent.width
                spacing: 8
                Rectangle {
                    width: Math.min(parent.width, 480); height: 90
                    rotation: 0
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: pag.bozza.da }
                        GradientStop { position: 1; color: pag.bozza.a }
                    }
                    border.color: Core.c.inactive_line
                }
                Repeater {
                    model: [["da", "ui.in_sf_da"], ["a", "ui.in_sf_a"]]
                    Column {
                        id: rc
                        required property var modelData
                        width: modulo.width
                        spacing: 6
                        Row {
                            spacing: 10
                            Rectangle { width: 40; height: Core.alto(22); color: pag.bozza[rc.modelData[0]]; border.color: Core.c.inactive_line }
                            Text { anchors.verticalCenter: parent.verticalCenter; text: Core.tr(rc.modelData[1]) + "  " + pag.bozza[rc.modelData[0]]; color: Core.c.text; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text") }
                            Pulsante {
                                implicitHeight: Core.alto(24); dimensione: 11
                                accento: pag.aperto === rc.modelData[0]
                                testo: Core.tr("ui.in_modifica")
                                onPremuto: pag.aperto = pag.aperto === rc.modelData[0] ? "" : rc.modelData[0]
                            }
                        }
                        Loader {
                            active: pag.aperto === rc.modelData[0]
                            visible: active
                            sourceComponent: SelettoreColore {
                                width: Math.min(modulo.width, 480)
                                conContagocce: false
                                valore: pag.bozza[rc.modelData[0]]
                                onScelto: c => { pag.metti(rc.modelData[0], c); pag.aperto = "" }
                            }
                        }
                    }
                }
                Regolatore {
                    width: Math.min(parent.width, 480)
                    etichetta: Core.tr("ui.in_sf_angolo")
                    minimo: 0; massimo: 355; passo: 5; unita: "°"
                    valore: pag.bozza.angolo
                    onCambiato: v => pag.metti("angolo", v)
                }
                Pulsante {
                    implicitHeight: Core.alto(32); dimensione: 12
                    accento: true
                    testo: Core.tr("ui.in_applica")
                    onPremuto: pag.applica()
                }
            }

            // immagine o cartella: cartella da sfogliare con le anteprime
            Column {
                visible: pag.bozza.tipo === "immagine" || pag.bozza.tipo === "cartella"
                width: parent.width
                spacing: 8
                Grid {
                    columns: pag.stretto ? 1 : 2
                    verticalItemAlignment: Grid.AlignBottom
                    spacing: 10
                    CampoTesto {
                        id: cartella
                        width: pag.stretto ? modulo.width : Math.min(modulo.width - 140, 520)
                        etichetta: Core.tr("ui.in_sf_cartella_imm")
                        onInvio: vista.folder = Core.urlCartella(pag.espandi(testo.trim()))
                    }
                    Pulsante {
                        implicitHeight: Core.alto(34); dimensione: 11
                        testo: Core.tr("ui.in_sf_sfoglia")
                        // cartella a rotazione: si sceglie la cartella; immagine:
                        // un'immagine qualsiasi (conta anche la sua cartella)
                        onPremuto: pag.bozza.tipo === "cartella"
                            ? scelta.apriCartella(cartella.testo || "~", "", p => { cartella.testo = p; vista.folder = Core.urlCartella(pag.espandi(p)) })
                            : scelta.apri(cartella.testo || "~", Core.tr("ui.in_sf_scegli"),
                            p => { cartella.testo = pag.cartellaDi(p); if (pag.bozza.tipo === "immagine") { pag.metti("percorso", p); pag.applica() } },
                            n => /\.(png|jpe?g|webp|bmp)$/i.test(n))
                    }
                }
                Flow {
                    width: parent.width
                    spacing: 8
                    Text { height: Core.alto(26); verticalAlignment: Text.AlignVCenter; text: Core.tr("ui.in_sf_modo"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 1) }
                    Repeater {
                        model: ["fill", "fit", "stretch", "center", "tile"]
                        Pulsante {
                            required property string modelData
                            implicitHeight: Core.alto(26); dimensione: 11
                            accento: pag.bozza.modo === modelData
                            testo: Core.tr("ui.sfondi_modo_" + modelData)
                            onPremuto: { pag.metti("modo", modelData); if (pag.bozza.tipo === "immagine" && pag.bozza.percorso.slice(-1) !== "/") pag.applica() }
                        }
                    }
                }
                // rotazione
                Column {
                    visible: pag.bozza.tipo === "cartella"
                    width: parent.width
                    spacing: 8
                    Regolatore {
                        width: Math.min(parent.width, 480)
                        etichetta: Core.tr("ui.in_sf_ogni")
                        minimo: 1; massimo: 1440; passo: 1; unita: " min"
                        valore: pag.bozza.ogni
                        onCambiato: v => pag.metti("ogni", v)
                    }
                    Interruttore {
                        testo: Core.tr("ui.in_sf_a_caso")
                        acceso: pag.bozza.aCaso
                        onCambiato: v => pag.metti("aCaso", v)
                    }
                    Pulsante {
                        implicitHeight: Core.alto(32); dimensione: 12
                        accento: true
                        enabled: vista.count > 0
                        opacity: enabled ? 1 : 0.4
                        testo: Core.tr("ui.in_sf_usa_cartella", vista.count)
                        onPremuto: { pag.metti("percorso", pag.espandi(cartella.testo.trim()) + "/"); pag.applica() }
                    }
                }
                Text {
                    visible: vista.count === 0
                    text: Core.tr("ui.in_sf_nessuna_imm")
                    color: Core.c.maintenance
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                }
                // anteprime: un clic sceglie l'immagine (tipo Immagine)
                GridView {
                    BarraScorrimento {}
                    id: griglia
                    width: parent.width
                    height: Math.min(Math.ceil(count / Math.max(1, Math.floor(width / cellWidth))) * cellHeight, 520)
                    cellWidth: Math.min(176, Math.max(110, Math.floor(width / 2))); cellHeight: 120
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    interactive: contentHeight > height
                    model: FolderListModel {
                        id: vista
                        folder: Core.urlCartella(pag.espandi(cartella.testo.trim()))
                        nameFilters: ["*.png", "*.jpg", "*.jpeg", "*.webp", "*.bmp", "*.PNG", "*.JPG", "*.JPEG", "*.WEBP"]
                        showDirs: false
                        sortField: FolderListModel.Name
                    }
                    delegate: Item {
                        id: cella
                        required property string filePath
                        required property string fileName
                        readonly property bool scelta: pag.bozza.tipo === "immagine" && pag.espandi(pag.bozza.percorso) === filePath
                        width: griglia.cellWidth; height: griglia.cellHeight
                        Rectangle {
                            x: 4; y: 4
                            width: parent.width - 8; height: 96
                            color: Core.c.surface
                            border.color: cella.scelta ? Core.c.accent : (am.containsMouse ? Core.alfa(Core.c.accent, 0.5) : Core.c.inactive_line)
                            border.width: cella.scelta ? 2 : 1
                            Image {
                                anchors { fill: parent; margins: 2 }
                                asynchronous: true
                                // miniatura piccola: niente immagini intere in memoria
                                sourceSize: Qt.size(320, 184)
                                fillMode: Image.PreserveAspectCrop
                                source: Core.urlDi(cella.filePath)
                                clip: true
                            }
                        }
                        Text {
                            x: 4; y: 102
                            width: parent.width - 8
                            elide: Text.ElideMiddle
                            text: cella.fileName
                            color: cella.scelta ? Core.c.accent : Core.c.dim_text
                            font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                        }
                        MouseArea {
                            id: am
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: pag.bozza.tipo === "immagine"
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: { pag.metti("percorso", cella.filePath); pag.applica() }
                        }
                    }
                }
            }

            // di serie e colore del tema: si applicano con un clic
            Pulsante {
                visible: pag.bozza.tipo === "serie" || pag.bozza.tipo === "tema"
                implicitHeight: Core.alto(32); dimensione: 12
                accento: true
                testo: Core.tr("ui.in_applica")
                onPremuto: pag.applica()
            }
        }
    }

    SceltaFile { id: scelta }
}
