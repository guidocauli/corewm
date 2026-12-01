// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Finestra Impostazioni: generale, aspetto (tema e lingua), app preferite,
// host. Le modifiche vanno in corewm.local.toml e hosts.local.toml.
import QtQuick
import Quickshell
import Quickshell.Widgets
import Quickshell.Wayland

PanelWindow {
    id: finestra
    // mentre le opzioni di un host sono aperte la finestra si nasconde e
    // ricompare quando si chiudono
    // Resta sempre sulla scena (1×1, trasparente, senza input né tastiera)
    // e si apre ingrandendosi: niente superfici create e distrutte a ogni
    // apertura, che su alcune macchine facevano sparire la shell.
    visible: true
    readonly property bool aperto: Core.impostazioniAperte && !Core.opzioniAperte
    anchors { top: true; left: true; bottom: finestra.aperto; right: finestra.aperto }
    implicitWidth: 1
    implicitHeight: 1
    exclusionMode: ExclusionMode.Ignore
    color: finestra.aperto ? Core.alfa(Core.c.fondo, 0.7) : "transparent"
    // sopra le barre del titolo delle finestre (livello Top)
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: !finestra.aperto ? WlrKeyboardFocus.None : (WlrKeyboardFocus.Exclusive)
    WlrLayershell.namespace: "corewm-impostazioni"
    mask: Region { width: finestra.aperto ? finestra.width : 0; height: finestra.aperto ? finestra.height : 0 }
    Binding { target: finestra.contentItem; property: "visible"; value: finestra.aperto }
    onApertoChanged: if (aperto) Core.risincronizza()

    readonly property var sezioni: [
        { id: "generale", chiave: "ui.sez_generale" },
        { id: "aspetto",  chiave: "ui.sez_aspetto" },
        { id: "app",      chiave: "ui.sez_app" },
        { id: "barra",    chiave: "ui.sez_barra" },
        { id: "spazi",    chiave: "ui.sez_spazi" },
        { id: "input",    chiave: "ui.sez_input" },
        { id: "scorciatoie", chiave: "ui.sez_scorciatoie" },
        { id: "predefinite", chiave: "ui.sez_predefinite" },
        { id: "notifiche", chiave: "ui.sez_notifiche" },
        { id: "host",     chiave: "ui.sez_host" },
        { id: "ssh",      chiave: "ui.sez_ssh" }
    ]
    // sezioni in file a parte
    readonly property var fileSezioni: ({ ssh: "ImpSsh.qml", spazi: "ImpSpazi.qml", input: "ImpInput.qml",
        scorciatoie: "ImpScorciatoie.qml", predefinite: "ImpPredefinite.qml", notifiche: "ImpNotifiche.qml" })

    function chiudi() { Core.impostazioniAperte = false }

    MouseArea { anchors.fill: parent; onClicked: finestra.chiudi() }

    Shortcut {
        sequence: "Escape"
        enabled: finestra.aperto && !Core.opzioniAperte && !sceltaFile.visible
        onActivated: finestra.chiudi()
    }

    Smussato {
        id: riquadro
        width: Math.min(960, finestra.width - 80)
        height: Math.min(720, finestra.height - 80)
        anchors.centerIn: parent
        riempimento: Core.c.fondo
        linea: Core.c.accento
        MouseArea { anchors.fill: parent }

        Rectangle {
            anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 26; leftMargin: 1; rightMargin: 1 }
            height: 1
            color: Core.c.accento
        }
        Etichetta { x: 1; y: 1; height: 26; testo: Core.tr("ui.impostazioni_titolo") }
        Pulsante {
            anchors { right: parent.right; rightMargin: 14; top: parent.top; topMargin: 4 }
            implicitHeight: 18; implicitWidth: 34
            testo: "×"
            onPremuto: finestra.chiudi()
        }

        // --- menu delle sezioni ---
        Column {
            id: menu
            x: 16; y: 46
            width: 190
            spacing: 4
            Repeater {
                model: finestra.sezioni
                Item {
                    id: voce
                    required property var modelData
                    readonly property bool attiva: Core.sezione === modelData.id
                    width: menu.width; height: 32
                    Etichetta {
                        anchors.fill: parent
                        fondo: voce.attiva ? Core.c.accento : (area.containsMouse ? Core.alfa(Core.c.accento, 0.2) : Core.c.pannello)
                        colore: voce.attiva ? Core.c.fondo : Core.c.testo
                        testo: Core.tr(voce.modelData.chiave)
                        dimensione: 14
                    }
                    MouseArea {
                        id: area
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Core.sezione = voce.modelData.id
                    }
                }
            }
        }
        Text {
            anchors { left: menu.left; bottom: parent.bottom; bottomMargin: 18 }
            width: menu.width
            wrapMode: Text.WordWrap
            text: Core.tr("ui.impostazioni_aiuto")
            color: Core.c.testoTenue
            font.family: Core.fontMono; font.pixelSize: 10
        }

        // --- contenuto ---
        Item {
            id: contenuto
            anchors { left: menu.right; leftMargin: 24; right: parent.right; rightMargin: 24; top: parent.top; topMargin: 46; bottom: stato.top; bottomMargin: 8 }
            Loader {
                anchors.fill: parent
                active: !!finestra.fileSezioni[Core.sezione]
                source: finestra.fileSezioni[Core.sezione] || ""
            }
            Loader {
                anchors.fill: parent
                active: !finestra.fileSezioni[Core.sezione]
                sourceComponent: Core.sezione === "aspetto" ? sezAspetto
                               : Core.sezione === "app" ? sezApp
                               : Core.sezione === "host" ? sezHost
                               : Core.sezione === "barra" ? sezBarra
                               : sezGenerale
            }
        }
        Text {
            id: stato
            anchors { left: contenuto.left; right: contenuto.right; bottom: parent.bottom; bottomMargin: 14 }
            height: 18
            elide: Text.ElideRight
            text: Core.errore ? Core.tr("ui.errore", Core.errore) : ""
            color: Core.c.critico
            font.family: Core.fontMono; font.pixelSize: 12
        }
    }

    // selettore di file (chiavi SSH…), sopra tutta la finestra
    SceltaFile {
        id: sceltaFile
        // solo le chiavi private (i .pub e i file di configurazione restano grigi)
        filtro: n => !/\.pub$/.test(n) && ["config", "known_hosts", "known_hosts.old", "authorized_keys", "environment"].indexOf(n) < 0
    }

    // ============================================================ GENERALE
    Component {
        id: sezGenerale
        Flickable {
            contentHeight: colGen.implicitHeight
            clip: true
            Column {
                id: colGen
                width: parent.width
                spacing: 16
                // scelte a pulsanti: disposizione delle tessere (colonne come
                // Niri o principale + pila), barre delle app, colori Adwaita
                Repeater {
                    model: [
                        { chiave: "disposizione", etichetta: "ui.opt_disposizione", aiuto: "ui.opt_disposizione_aiuto", predefinito: "colonne",
                          valori: [{ id: "colonne", testo: "ui.disposizione_colonne" }, { id: "pila", testo: "ui.disposizione_pila" }] },
                        { chiave: "scala", etichetta: "ui.opt_scala", aiuto: "ui.opt_scala_aiuto", predefinito: "auto",
                          valori: [{ id: "auto", testo: "ui.scala_auto" }, { id: "1", testo: "100%" }, { id: "1.25", testo: "125%" },
                                   { id: "1.5", testo: "150%" }, { id: "1.75", testo: "175%" }, { id: "2", testo: "200%" }] },
                        { chiave: "larghezza_colonne", etichetta: "ui.opt_larghezza", aiuto: "ui.opt_larghezza_aiuto", predefinito: "piena",
                          valori: [{ id: "piena", testo: "ui.larghezza_piena" }, { id: "auto", testo: "ui.larghezza_auto" }, { id: "0.5", testo: "ui.larghezza_meta" }] },
                        { chiave: "fessura", etichetta: "ui.opt_fessura", aiuto: "ui.opt_fessura_aiuto", predefinito: "tema",
                          valori: [{ id: "tema", testo: "ui.fessura_tema" }, { id: "0", testo: "0" }, { id: "4", testo: "4" }, { id: "8", testo: "8" },
                                   { id: "12", testo: "12" }, { id: "16", testo: "16" }, { id: "24", testo: "24" }, { id: "32", testo: "32" }] },
                        { chiave: "margine", etichetta: "ui.opt_margine", aiuto: "ui.opt_margine_aiuto", predefinito: "0",
                          valori: [{ id: "0", testo: "0" }, { id: "8", testo: "8" }, { id: "16", testo: "16" }, { id: "32", testo: "32" },
                                   { id: "48", testo: "48" }, { id: "64", testo: "64" }] },
                        { chiave: "animazioni", etichetta: "ui.opt_animazioni", aiuto: "ui.opt_animazioni_aiuto", predefinito: "normali",
                          valori: [{ id: "spente", testo: "ui.anim_spente" }, { id: "veloci", testo: "ui.anim_veloci" },
                                   { id: "normali", testo: "ui.anim_normali" }, { id: "lente", testo: "ui.anim_lente" }] },
                        { chiave: "raggruppa_task", etichetta: "ui.opt_raggruppa", aiuto: "ui.opt_raggruppa_aiuto", predefinito: "auto",
                          valori: [{ id: "auto", testo: "ui.raggruppa_auto" }, { id: "sempre", testo: "ui.raggruppa_sempre" }, { id: "mai", testo: "ui.raggruppa_mai" }] },
                        { chiave: "decorazioni", etichetta: "ui.opt_decorazioni", aiuto: "ui.opt_decorazioni_aiuto", predefinito: "auto",
                          valori: [{ id: "auto", testo: "ui.decorazioni_auto" }, { id: "next", testo: "ui.decorazioni_next" }] },
                        { chiave: "adwaita", etichetta: "ui.opt_adwaita", aiuto: "ui.opt_adwaita_aiuto", predefinito: "true",
                          valori: [{ id: "true", testo: "ui.attivo" }, { id: "false", testo: "ui.disattivo" }] }
                    ]
                    Column {
                        id: scelta
                        required property var modelData
                        width: colGen.width
                        spacing: 5
                        readonly property string attuale: {
                            const v = Core.config[modelData.chiave]
                            return (v === undefined || v === null || v === "") ? modelData.predefinito : String(v)
                        }
                        Text {
                            text: Core.tr(scelta.modelData.etichetta)
                            color: Core.c.testoTenue
                            font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
                        }
                        Flow {
                            width: colGen.width
                            spacing: 8
                            Repeater {
                                model: scelta.modelData.valori
                                Pulsante {
                                    required property var modelData
                                    testo: Core.tr(modelData.testo)
                                    accento: scelta.attuale === modelData.id
                                    onPremuto: Core.salvaConfig(scelta.modelData.chiave, modelData.id)
                                }
                            }
                        }
                        Text {
                            width: colGen.width
                            wrapMode: Text.Wrap
                            text: Core.tr(scelta.modelData.aiuto)
                            color: Core.c.testoTenue
                            font.family: Core.fontTitoli; font.pixelSize: 11
                        }
                    }
                }
                Repeater {
                    model: [
                        { chiave: "terminale",    etichetta: "ui.opt_terminale",    aiuto: "ui.opt_terminale_aiuto" },
                        { chiave: "monitor",      etichetta: "ui.opt_monitor",      aiuto: "ui.opt_monitor_aiuto" },
                        { chiave: "file_manager", etichetta: "ui.opt_file_manager", aiuto: "ui.opt_file_manager_aiuto" },
                        { chiave: "blocco",       etichetta: "ui.opt_blocco",       aiuto: "ui.opt_blocco_aiuto" },
                        { chiave: "blocco_dopo",  etichetta: "ui.opt_blocco_dopo",  aiuto: "ui.opt_blocco_dopo_aiuto" },
                        { chiave: "tasto_anello", etichetta: "ui.opt_tasto_anello", aiuto: "ui.opt_tasto_anello_aiuto" }
                    ]
                    Row {
                        id: riga
                        required property var modelData
                        required property int index
                        width: colGen.width
                        spacing: 10
                        // salvato: il campo mostra il valore in uso; diventa
                        // falso appena l'utente lo modifica
                        property bool salvato: true
                        property bool carico: false
                        function ricarica() {
                            carico = true
                            campo.testo = Core.config[modelData.chiave] || ""
                            carico = false
                            salvato = true
                        }
                        Component.onCompleted: ricarica()
                        Connections {
                            target: Core
                            function onConfigChanged() { if (riga.salvato) riga.ricarica() }
                        }
                        CampoTesto {
                            id: campo
                            width: riga.width - salva.width - ripristina.width - 20
                            etichetta: Core.tr(riga.modelData.etichetta)
                            aiuto: Core.tr(riga.modelData.aiuto)
                            onInvio: salva.premuto()
                            onModificato: if (!riga.carico) riga.salvato = false
                        }
                        Pulsante {
                            id: salva
                            y: 21
                            accento: !riga.salvato
                            testo: riga.salvato ? "✓" : Core.tr("ui.salva")
                            implicitWidth: 92
                            onPremuto: {
                                if (campo.testo.trim() === "") { campo.errore = true; return }
                                Core.salvaConfig(riga.modelData.chiave, campo.testo.trim())
                                riga.salvato = true
                            }
                        }
                        Pulsante {
                            id: ripristina
                            y: 21
                            testo: Core.tr("ui.ripristina")
                            implicitWidth: 112
                            onPremuto: {
                                // al ritorno di corewmctl il campo mostra il valore effettivo
                                riga.salvato = true
                                Core.salvaConfig(riga.modelData.chiave, "")
                            }
                        }
                    }
                }
            }
        }
    }

    // ============================================================ ASPETTO
    Component {
        id: sezAspetto
        Flickable {
            contentHeight: colAsp.implicitHeight
            clip: true
            Column {
                id: colAsp
                width: parent.width
                spacing: 12
                Text {
                    text: Core.tr("ui.opt_schema")
                    color: Core.c.testoTenue
                    font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
                }
                Row {
                    spacing: 8
                    Repeater {
                        model: ["scuro", "chiaro"]
                        Pulsante {
                            required property var modelData
                            testo: Core.tr("ui.schema_" + modelData)
                            accento: (Core.tema.schema || "scuro") === modelData
                            onPremuto: Core.scegliSchema(modelData)
                        }
                    }
                }
                Item { width: 1; height: 4 }
                Text {
                    text: Core.tr("ui.opt_tema")
                    color: Core.c.testoTenue
                    font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
                }
                Flow {
                    width: parent.width
                    spacing: 12
                    Repeater {
                        model: Core.temiTutti
                        Smussato {
                            id: scheda
                            required property var modelData
                            readonly property bool attivo: Core.tema.nome === modelData.nome
                            width: 196; height: 96
                            smusso: 8
                            riempimento: modelData.colori.fondo
                            linea: attivo ? Core.c.accento : Core.c.lineaInattiva
                            spessore: attivo ? 2 : 1
                            Text {
                                x: 14; y: 12
                                text: scheda.modelData.titolo
                                color: scheda.modelData.colori.testo
                                font.family: Core.fontTitoli; font.pixelSize: 16; font.weight: Font.Bold
                            }
                            Row {
                                x: 14; y: 48
                                spacing: 6
                                Repeater {
                                    model: [scheda.modelData.colori.accento, scheda.modelData.colori.critico,
                                            scheda.modelData.colori.manutenzione, scheda.modelData.colori.pannello,
                                            scheda.modelData.colori.testo]
                                    Hex {
                                        required property var modelData
                                        width: 26; height: 22
                                        riempimento: modelData
                                    }
                                }
                            }
                            Text {
                                anchors { right: parent.right; bottom: parent.bottom; margins: 10 }
                                text: Core.tr("ui.schema_" + (scheda.modelData.schema || "scuro")).toUpperCase()
                                color: scheda.modelData.colori.testoTenue
                                font.family: Core.fontTitoli; font.pixelSize: 10; font.letterSpacing: 2
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Core.scegliTema(scheda.modelData.nome)
                            }
                        }
                    }
                }
                Item { width: 1; height: 10 }
                Text {
                    text: Core.tr("ui.opt_lingua")
                    color: Core.c.testoTenue
                    font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
                }
                Flow {
                    width: parent.width
                    spacing: 8
                    Repeater {
                        model: Core.lingue
                        Pulsante {
                            required property var modelData
                            testo: (Core.nomiLingue[modelData] || modelData) + "  " + modelData.toUpperCase()
                            accento: Core.lingua === modelData
                            onPremuto: Core.scegliLingua(modelData)
                        }
                    }
                }
            }
        }
    }

    // ============================================================ APP
    Component {
        id: sezApp
        Item {
            id: app
            property var scelte: (Core.config.preferiti || []).slice()
            function salva(nuove) { scelte = nuove; Core.salvaConfig("preferiti", nuove.join(",")) }
            function nome(id) { const e = Core.app(id); return e ? e.name : id }
            function installata(id) { return !!Core.app(id) }
            function sposta(i, d) {
                const n = scelte.slice(), j = i + d
                if (j < 0 || j >= n.length) return
                const t = n[i]; n[i] = n[j]; n[j] = t
                salva(n)
            }
            readonly property real meta: (width - 16) / 2

            // sinistra: le scelte, in ordine
            Column {
                width: app.meta; height: parent.height
                spacing: 8
                Text {
                    text: Core.tr("ui.app_nell_anello")
                    color: Core.c.testoTenue
                    font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
                }
                Text {
                    visible: app.scelte.length === 0
                    width: parent.width; wrapMode: Text.WordWrap
                    text: Core.tr("ui.app_vuoto")
                    color: Core.c.testoTenue
                    font.family: Core.fontMono; font.pixelSize: 11
                }
                ListView {
                    width: parent.width; height: parent.height - 30
                    clip: true
                    spacing: 4
                    model: app.scelte
                    delegate: Rectangle {
                        id: sc
                        required property var modelData
                        required property int index
                        width: ListView.view.width; height: 38
                        color: Core.c.superficie
                        Column {
                            anchors { left: parent.left; leftMargin: 10; right: comandi.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                            Text {
                                width: parent.width
                                elide: Text.ElideRight
                                text: app.nome(sc.modelData)
                                color: app.installata(sc.modelData) ? Core.c.testo : Core.c.testoTenue
                                font.family: Core.fontTitoli; font.pixelSize: 14; font.weight: Font.DemiBold
                            }
                            Text {
                                visible: !app.installata(sc.modelData)
                                text: Core.tr("ui.app_non_installata")
                                color: Core.c.manutenzione
                                font.family: Core.fontMono; font.pixelSize: 10
                            }
                        }
                        Row {
                            id: comandi
                            anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                            spacing: 3
                            Pulsante { implicitWidth: 30; implicitHeight: 22; testo: "▲"; onPremuto: app.sposta(sc.index, -1) }
                            Pulsante { implicitWidth: 30; implicitHeight: 22; testo: "▼"; onPremuto: app.sposta(sc.index, 1) }
                            Pulsante {
                                implicitWidth: 30; implicitHeight: 22; testo: "×"; colore: Core.c.critico
                                onPremuto: app.salva(app.scelte.filter((x, k) => k !== sc.index))
                            }
                        }
                    }
                }
            }

            // destra: le app installate
            Column {
                x: app.meta + 16
                width: app.meta; height: parent.height
                spacing: 8
                CampoTesto {
                    id: cerca
                    width: parent.width
                    etichetta: Core.tr("ui.app_installate")
                    mono: false
                    Text {
                        parent: cerca.input
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !cerca.testo
                        text: Core.tr("ui.app_cerca")
                        color: Core.c.testoTenue
                        font: cerca.input.font
                    }
                }
                ListView {
                    width: parent.width; height: parent.height - 70
                    clip: true
                    spacing: 4
                    model: {
                        const q = cerca.testo.trim().toLowerCase()
                        return DesktopEntries.applications.values
                            .filter(e => !e.noDisplay && !app.scelte.some(x => Core.app(x) === e)
                                    && (!q || e.name.toLowerCase().indexOf(q) >= 0 || e.id.toLowerCase().indexOf(q) >= 0))
                            .sort((a, b) => a.name.localeCompare(b.name))
                    }
                    delegate: Rectangle {
                        id: inst
                        required property var modelData
                        width: ListView.view.width; height: 34
                        color: areaInst.containsMouse ? Core.alfa(Core.c.accento, 0.12) : "transparent"
                        Text {
                            anchors { left: parent.left; leftMargin: 10; right: piu.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                            elide: Text.ElideRight
                            text: inst.modelData.name
                            color: Core.c.testo
                            font.family: Core.fontTitoli; font.pixelSize: 14
                        }
                        MouseArea { id: areaInst; anchors.fill: parent; hoverEnabled: true }
                        Pulsante {
                            id: piu
                            anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                            implicitWidth: 30; implicitHeight: 22; testo: "+"
                            onPremuto: app.salva(app.scelte.concat([inst.modelData.id]))
                        }
                    }
                }
            }
        }
    }

    // ============================================================ BARRA
    // Componenti nelle tre zone (ordine e zona) e lanciatori.
    Component {
        id: sezBarra
        Item {
            id: sb
            readonly property var zone: ["sinistra", "centro", "destra"]
            readonly property var tutti: ["anello", "spazi", "lanciatori", "tray", "task", "allarme", "risorse", "rete", "ora"]
            readonly property var b: {
                const x = Core.config.barra || {}
                return { sinistra: x.sinistra || [], centro: x.centro || [], destra: x.destra || [], lanciatori: x.lanciatori || [] }
            }
            readonly property var assenti: tutti.filter(c => zone.every(z => b[z].indexOf(c) < 0))
            readonly property real colonna: (width - 2 * 12) / 3

            function salva(zona, elenco) { Core.salvaConfig("barra." + zona, elenco.join(",")) }
            function sposta(zona, i, d) {
                const l = b[zona].slice(), j = i + d
                if (j < 0 || j >= l.length) return
                const t = l[i]; l[i] = l[j]; l[j] = t
                salva(zona, l)
            }
            // in un'altra zona (in fondo); corewmctl lo toglie da quella di prima
            function inZona(c, zona) { salva(zona, b[zona].filter(x => x !== c).concat([c])) }
            function togli(c) { for (const z of zone) if (b[z].indexOf(c) >= 0) salva(z, b[z].filter(x => x !== c)) }
            function spostaL(i, d) {
                const l = b.lanciatori.slice(), j = i + d
                if (j < 0 || j >= l.length) return
                const t = l[i]; l[i] = l[j]; l[j] = t
                salva("lanciatori", l)
            }

            Flickable {
                anchors.fill: parent
                contentHeight: colBarra.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Column {
                    id: colBarra
                    width: sb.width
                    spacing: 14

                    Text {
                        width: parent.width; wrapMode: Text.WordWrap
                        text: Core.tr("ui.barra_aiuto")
                        color: Core.c.testoTenue
                        font.family: Core.fontMono; font.pixelSize: 11
                    }

                    // le tre zone
                    Row {
                        spacing: 12
                        Repeater {
                            model: sb.zone
                            Column {
                                id: zonaCol
                                required property var modelData
                                width: sb.colonna
                                spacing: 4
                                Text {
                                    text: Core.tr("ui.zona_" + zonaCol.modelData).toUpperCase()
                                    color: Core.c.accento
                                    font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
                                }
                                Repeater {
                                    model: sb.b[zonaCol.modelData]
                                    Rectangle {
                                        id: comp
                                        required property var modelData
                                        required property int index
                                        width: zonaCol.width; height: 34
                                        color: Core.c.superficie
                                        border.width: 1; border.color: Core.c.lineaInattiva
                                        Text {
                                            anchors { left: parent.left; leftMargin: 8; right: comandiZ.left; rightMargin: 4; verticalCenter: parent.verticalCenter }
                                            elide: Text.ElideRight
                                            text: Core.tr("ui.comp_" + comp.modelData)
                                            color: Core.c.testo
                                            font.family: Core.fontTitoli; font.pixelSize: 13
                                        }
                                        Row {
                                            id: comandiZ
                                            anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                                            spacing: 2
                                            Pulsante { implicitWidth: 24; implicitHeight: 22; dimensione: 11; testo: "◂"
                                                       enabled: comp.index > 0; opacity: enabled ? 1 : 0.3
                                                       onPremuto: sb.sposta(zonaCol.modelData, comp.index, -1) }
                                            Pulsante { implicitWidth: 24; implicitHeight: 22; dimensione: 11; testo: "▸"
                                                       enabled: comp.index < sb.b[zonaCol.modelData].length - 1; opacity: enabled ? 1 : 0.3
                                                       onPremuto: sb.sposta(zonaCol.modelData, comp.index, 1) }
                                            // zone vicine: ⇤ ⇥
                                            Pulsante { implicitWidth: 24; implicitHeight: 22; dimensione: 11; testo: "⇤"
                                                       visible: zonaCol.modelData !== "sinistra"
                                                       onPremuto: sb.inZona(comp.modelData, zonaCol.modelData === "destra" ? "centro" : "sinistra") }
                                            Pulsante { implicitWidth: 24; implicitHeight: 22; dimensione: 11; testo: "⇥"
                                                       visible: zonaCol.modelData !== "destra"
                                                       onPremuto: sb.inZona(comp.modelData, zonaCol.modelData === "sinistra" ? "centro" : "destra") }
                                            Pulsante { implicitWidth: 24; implicitHeight: 22; dimensione: 11; testo: "×"; colore: Core.c.critico
                                                       onPremuto: sb.togli(comp.modelData) }
                                        }
                                    }
                                }
                                Text {
                                    visible: sb.b[zonaCol.modelData].length === 0
                                    text: Core.tr("ui.zona_vuota")
                                    color: Core.c.testoTenue
                                    font.family: Core.fontMono; font.pixelSize: 11
                                }
                            }
                        }
                    }

                    // componenti tolti: si rimettono in una zona
                    Column {
                        visible: sb.assenti.length > 0
                        width: parent.width
                        spacing: 4
                        Text {
                            text: Core.tr("ui.barra_assenti")
                            color: Core.c.testoTenue
                            font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
                        }
                        Flow {
                            width: parent.width; spacing: 6
                            Repeater {
                                model: sb.assenti
                                Row {
                                    id: assente
                                    required property var modelData
                                    spacing: 2
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        rightPadding: 4
                                        text: Core.tr("ui.comp_" + assente.modelData)
                                        color: Core.c.testo
                                        font.family: Core.fontTitoli; font.pixelSize: 13
                                    }
                                    Repeater {
                                        model: sb.zone
                                        Pulsante {
                                            required property var modelData
                                            implicitHeight: 22; dimensione: 10
                                            testo: "+ " + Core.tr("ui.zona_" + modelData)
                                            onPremuto: sb.inZona(assente.modelData, modelData)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // lanciatori
                    Text {
                        text: Core.tr("ui.comp_lanciatori").toUpperCase()
                        color: Core.c.accento
                        font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
                    }
                    Row {
                        width: parent.width
                        spacing: 16
                        Column {
                            width: (parent.width - 16) / 2
                            spacing: 4
                            Text {
                                visible: sb.b.lanciatori.length === 0
                                text: Core.tr("ui.lanciatori_vuoto")
                                color: Core.c.testoTenue
                                font.family: Core.fontMono; font.pixelSize: 11
                            }
                            Repeater {
                                model: sb.b.lanciatori
                                Rectangle {
                                    id: lanc
                                    required property var modelData
                                    required property int index
                                    readonly property var e: Core.app(modelData)
                                    width: parent.width; height: 34
                                    color: Core.c.superficie
                                    Icona {
                                        x: 8; anchors.verticalCenter: parent.verticalCenter
                                        lato: 20
                                        source: Core.iconaApp(lanc.e)
                                    }
                                    Text {
                                        anchors { left: parent.left; leftMargin: 36; right: comL.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                                        elide: Text.ElideRight
                                        text: lanc.e ? lanc.e.name : lanc.modelData
                                        color: lanc.e ? Core.c.testo : Core.c.testoTenue
                                        font.family: Core.fontTitoli; font.pixelSize: 13
                                    }
                                    Row {
                                        id: comL
                                        anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                                        spacing: 2
                                        Pulsante { implicitWidth: 26; implicitHeight: 22; dimensione: 11; testo: "◂"; onPremuto: sb.spostaL(lanc.index, -1) }
                                        Pulsante { implicitWidth: 26; implicitHeight: 22; dimensione: 11; testo: "▸"; onPremuto: sb.spostaL(lanc.index, 1) }
                                        Pulsante { implicitWidth: 26; implicitHeight: 22; dimensione: 11; testo: "×"; colore: Core.c.critico
                                                   onPremuto: sb.salva("lanciatori", sb.b.lanciatori.filter((x, k) => k !== lanc.index)) }
                                    }
                                }
                            }
                        }
                        Column {
                            width: (parent.width - 16) / 2
                            spacing: 4
                            CampoTesto {
                                id: cercaL
                                width: parent.width
                                etichetta: Core.tr("ui.lanciatori_aggiungi")
                                mono: false
                            }
                            Repeater {
                                model: {
                                    const q = cercaL.testo.trim().toLowerCase()
                                    if (!q) return []
                                    return DesktopEntries.applications.values
                                        .filter(e => !e.noDisplay && sb.b.lanciatori.indexOf(e.id) < 0
                                                && (e.name.toLowerCase().indexOf(q) >= 0 || e.id.toLowerCase().indexOf(q) >= 0))
                                        .sort((a, b) => a.name.localeCompare(b.name))
                                        .slice(0, 6)
                                }
                                Rectangle {
                                    id: trovata
                                    required property var modelData
                                    width: parent.width; height: 32
                                    color: areaT.containsMouse ? Core.alfa(Core.c.accento, 0.12) : "transparent"
                                    Icona {
                                        x: 8; anchors.verticalCenter: parent.verticalCenter
                                        lato: 18
                                        source: Core.iconaApp(trovata.modelData)
                                    }
                                    Text {
                                        anchors { left: parent.left; leftMargin: 34; right: piuL.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                                        elide: Text.ElideRight
                                        text: trovata.modelData.name
                                        color: Core.c.testo
                                        font.family: Core.fontTitoli; font.pixelSize: 13
                                    }
                                    MouseArea { id: areaT; anchors.fill: parent; hoverEnabled: true }
                                    Pulsante {
                                        id: piuL
                                        anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                                        implicitWidth: 30; implicitHeight: 22; testo: "+"
                                        onPremuto: sb.salva("lanciatori", sb.b.lanciatori.concat([String(trovata.modelData.id).replace(/\.desktop$/, "")]))
                                    }
                                }
                            }
                        }
                    }

                    Pulsante {
                        testo: Core.tr("ui.barra_ripristina")
                        onPremuto: Core.salvaConfig("barra", "")
                    }
                }
            }
        }
    }

    // ============================================================ HOST
    Component {
        id: sezHost
        Item {
            id: sh
            property string ambiente: ""

            function aggiungi() {
                const nome = nomeNuovo.testo.trim()
                if (!nome) { nomeNuovo.errore = true; Core.errore = Core.tr("ui.nome_obbligatorio"); return }
                if (!/^[A-Za-z0-9][A-Za-z0-9.-]*$/.test(nome)) { nomeNuovo.errore = true; Core.errore = Core.tr("ui.nome_non_valido"); return }
                if (Core.hosts.some(h => h.nome.toLowerCase() === nome.toLowerCase())) {
                    nomeNuovo.errore = true; Core.errore = Core.tr("ui.host_esiste"); return
                }
                const campi = {}
                if (indNuovo.testo.trim()) campi.indirizzo = indNuovo.testo.trim()
                if (utNuovo.testo.trim()) campi.utente = utNuovo.testo.trim()
                if (sh.ambiente) campi.ambiente = sh.ambiente
                if (Object.keys(campi).length === 0) campi.indirizzo = nome
                Core.salvaHost(nome, campi)
                nomeNuovo.testo = ""; indNuovo.testo = ""; utNuovo.testo = ""; sh.ambiente = ""
            }

            // nuovo host
            Column {
                id: nuovo
                width: parent.width
                spacing: 10
                Text {
                    text: Core.tr("ui.host_nuovo")
                    color: Core.c.accento
                    font.family: Core.fontTitoli; font.pixelSize: 13; font.weight: Font.Bold; font.letterSpacing: 2
                }
                Row {
                    width: parent.width
                    spacing: 10
                    readonly property real terzo: (width - 20) / 3
                    CampoTesto { id: nomeNuovo; width: parent.terzo; etichetta: Core.tr("ui.campo_nome"); onInvio: sh.aggiungi() }
                    CampoTesto { id: indNuovo; width: parent.terzo; etichetta: Core.tr("ui.campo_indirizzo"); onInvio: sh.aggiungi() }
                    CampoTesto { id: utNuovo; width: parent.terzo; etichetta: Core.tr("ui.campo_utente"); onInvio: sh.aggiungi() }
                }
                Row {
                    spacing: 6
                    Repeater {
                        model: [["produzione", "ui.legenda_produzione"], ["test", "ui.legenda_test"], ["", "ui.ambiente_nessuno"]]
                        Pulsante {
                            required property var modelData
                            testo: Core.tr(modelData[1])
                            colore: modelData[0] === "" ? Core.c.testoTenue : Core.coloreHost({ stato: modelData[0] })
                            accento: sh.ambiente === modelData[0]
                            onPremuto: sh.ambiente = modelData[0]
                        }
                    }
                    Item { width: 20; height: 1 }
                    Pulsante { testo: Core.tr("ui.aggiungi"); accento: true; onPremuto: sh.aggiungi() }
                }
            }

            Rectangle {
                id: sep
                anchors { top: nuovo.bottom; topMargin: 16 }
                width: parent.width; height: 1
                color: Core.c.lineaInattiva
            }

            // elenco
            ListView {
                anchors { top: sep.bottom; topMargin: 10; bottom: parent.bottom; left: parent.left; right: parent.right }
                clip: true
                spacing: 4
                model: Core.hosts
                delegate: Rectangle {
                    id: rh
                    required property var modelData
                    width: ListView.view.width; height: 40
                    color: Core.c.superficie
                    Hex {
                        x: 10; anchors.verticalCenter: parent.verticalCenter
                        width: 16; height: 14
                        riempimento: Core.coloreHost(rh.modelData)
                    }
                    Column {
                        x: 36; anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 36 - azioni.width - 16
                        Text {
                            width: parent.width; elide: Text.ElideRight
                            text: rh.modelData.nome + "   " + rh.modelData.indirizzo
                            color: Core.c.testo
                            font.family: Core.fontMono; font.pixelSize: 13
                        }
                        Text {
                            text: Core.tr(rh.modelData.origine === "locale" ? "ui.host_locale"
                                        : rh.modelData.origine === "entrambi" ? "ui.host_entrambi" : "ui.host_da_file")
                            color: Core.c.testoTenue
                            font.family: Core.fontMono; font.pixelSize: 10
                        }
                    }
                    Row {
                        id: azioni
                        anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                        spacing: 4
                        Pulsante {
                            implicitHeight: 26
                            testo: Core.tr("ui.modifica")
                            onPremuto: Core.apriOpzioni(rh.modelData)
                        }
                        Pulsante {
                            implicitHeight: 26
                            visible: rh.modelData.origine !== "principale"
                            colore: Core.c.critico
                            testo: Core.tr(rh.modelData.origine === "entrambi" ? "ui.ripristina" : "ui.elimina")
                            onPremuto: Core.eliminaHost(rh.modelData.nome, rh.modelData.origine === "entrambi")
                        }
                    }
                }
            }
        }
    }
}
