// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Finestra Impostazioni: generale, aspetto (tema e lingua), app preferite,
// host. Le modifiche vanno in corewm.local.toml e hosts.local.toml.
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: finestra
    // mentre le opzioni di un host sono aperte la finestra si nasconde e
    // ricompare quando si chiudono
    visible: Core.impostazioniAperte && !Core.opzioniAperte
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: Core.alfa(Core.c.fondo, 0.7)
    // sopra le barre del titolo delle finestre (livello Top)
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "corewm-impostazioni"
    onVisibleChanged: if (visible) Core.risincronizza()

    readonly property var sezioni: [
        { id: "generale", chiave: "ui.sez_generale" },
        { id: "aspetto",  chiave: "ui.sez_aspetto" },
        { id: "app",      chiave: "ui.sez_app" },
        { id: "host",     chiave: "ui.sez_host" }
    ]

    function chiudi() { Core.impostazioniAperte = false }

    MouseArea { anchors.fill: parent; onClicked: finestra.chiudi() }

    Shortcut {
        sequence: "Escape"
        enabled: finestra.visible && !Core.opzioniAperte
        onActivated: finestra.chiudi()
    }

    Smussato {
        id: riquadro
        width: Math.min(880, finestra.width - 80)
        height: Math.min(640, finestra.height - 80)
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
            spacing: 6
            Repeater {
                model: finestra.sezioni
                Item {
                    id: voce
                    required property var modelData
                    readonly property bool attiva: Core.sezione === modelData.id
                    width: menu.width; height: 40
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
                sourceComponent: Core.sezione === "aspetto" ? sezAspetto
                               : Core.sezione === "app" ? sezApp
                               : Core.sezione === "host" ? sezHost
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
