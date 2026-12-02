// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Finestra Impostazioni: generale, aspetto (tema e lingua), app preferite,
// host. Le modifiche vanno in corewm.local.toml e hosts.local.toml.
import QtQuick
import Quickshell
import Quickshell.Widgets
import Quickshell.Wayland

FloatingWindow {

    // Una finestra come le altre: ION la apre fluttuante (titolo "Core:WM — …")
    // e la si sposta, ridimensiona e chiude dalla sua barra del titolo.
    // Mentre le opzioni di un host sono aperte si nasconde e ricompare dopo.
    id: finestra
    readonly property bool aperto: Core.impostazioniAperte && !Core.opzioniAperte
    visible: false
    title: "Core:WM — " + Core.tr("ui.impostazioni_titolo")
    implicitWidth: 980
    implicitHeight: 740
    minimumSize: Qt.size(720, 480)
    color: Core.c.fondo
    onApertoChanged: { visible = aperto; if (aperto) Core.risincronizza() }
    // chiusa da ION (pulsante della barra, Mod+Q): le Impostazioni sono chiuse
    onVisibleChanged: if (!visible && aperto) Core.impostazioniAperte = false
    Component.onCompleted: visible = aperto

    readonly property var sezioni: [
        { id: "generale", chiave: "ui.sez_generale" },
        { id: "aspetto",  chiave: "ui.sez_aspetto" },
        { id: "app",      chiave: "ui.sez_app" },
        { id: "barra",    chiave: "ui.sez_barra" },
        { id: "schermi",  chiave: "ui.sez_schermi" },
        { id: "spazi",    chiave: "ui.sez_spazi" },
        { id: "input",    chiave: "ui.sez_input" },
        { id: "scorciatoie", chiave: "ui.sez_scorciatoie" },
        { id: "predefinite", chiave: "ui.sez_predefinite" },
        { id: "notifiche", chiave: "ui.sez_notifiche" },
        { id: "host",     chiave: "ui.sez_host" },
        { id: "ssh",      chiave: "ui.sez_ssh" },
        { id: "scenari",  chiave: "ui.sez_scenari" }
    ]
    // sezioni in file a parte
    readonly property var fileSezioni: ({ ssh: "ImpSsh.qml", schermi: "ImpSchermi.qml", spazi: "ImpSpazi.qml", input: "ImpInput.qml",
        scorciatoie: "ImpScorciatoie.qml", predefinite: "ImpPredefinite.qml", notifiche: "ImpNotifiche.qml",
        scenari: "ImpScenari.qml" })

    function chiudi() { Core.impostazioniAperte = false }

    Shortcut {
        sequence: "Escape"
        enabled: finestra.aperto && !Core.opzioniAperte && !sceltaFile.visible
        onActivated: finestra.chiudi()
    }

    Smussato {
        id: riquadro
        anchors.fill: parent
        riempimento: Core.c.fondo
        // il contorno (con la barra del titolo) lo disegna ION: niente cornice doppia
        linea: "transparent"
        smusso: 0
        MouseArea { anchors.fill: parent }

        // titolo e chiusura sono nella barra della finestra (ION)

        // --- menu delle sezioni ---
        Column {
            id: menu
            x: 16; y: 18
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
            anchors { left: menu.right; leftMargin: 24; right: parent.right; rightMargin: 24; top: parent.top; topMargin: 18; bottom: stato.top; bottomMargin: 8 }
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
    SceltaFile { id: sceltaFile }

    // ============================================================ GENERALE
    Component {
        id: sezGenerale
        Flickable {
            onContentYChanged: Core.segnaScorrimento()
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
                // valori numerici: cursori a scorrimento
                Cursore {
                    width: colGen.width
                    chiave: "scala"; etichetta: "ui.opt_scala"; aiuto: "ui.opt_scala_aiuto"; predefinito: "auto"
                    minimo: 0.75; massimo: 3; passo: 0.05; fattore: 100; unita: "%"
                    speciali: [{ id: "auto", testo: "ui.scala_auto" }]
                }
                Cursore {
                    width: colGen.width
                    chiave: "larghezza_colonne"; etichetta: "ui.opt_larghezza"; aiuto: "ui.opt_larghezza_aiuto"; predefinito: "piena"
                    minimo: 0.2; massimo: 1; passo: 0.05; fattore: 100; unita: "%"
                    speciali: [{ id: "piena", testo: "ui.larghezza_piena" }, { id: "auto", testo: "ui.larghezza_auto" }]
                }
                Cursore {
                    width: colGen.width
                    chiave: "fessura"; etichetta: "ui.opt_fessura"; aiuto: "ui.opt_fessura_aiuto"; predefinito: "tema"
                    minimo: 0; massimo: 64; passo: 1; unita: " px"
                    speciali: [{ id: "tema", testo: "ui.fessura_tema" }]
                }
                Cursore {
                    width: colGen.width
                    chiave: "margine"; etichetta: "ui.opt_margine"; aiuto: "ui.opt_margine_aiuto"; predefinito: "0"
                    minimo: 0; massimo: 200; passo: 2; unita: " px"
                }
                Cursore {
                    width: colGen.width
                    chiave: "blocco_dopo"; etichetta: "ui.opt_blocco_dopo"; aiuto: "ui.opt_blocco_dopo_aiuto"; predefinito: "10"
                    minimo: 0; massimo: 120; passo: 1; unita: " min"
                    nomi: ({ "0": "ui.blocco_mai" })
                }
                Scelta {
                    width: colGen.width
                    chiave: "servizi.sessione"; etichetta: "ui.opt_sessione"; aiuto: "ui.opt_sessione_aiuto"; predefinito: "spento"
                    valori: [{ id: "ripristina", testo: "ui.opt_sessione_ripristina" }, { id: "spento", testo: "ui.disattivo" }]
                }
                Cursore {
                    width: colGen.width
                    chiave: "servizi.host_controllo"; etichetta: "ui.opt_host_controllo"; aiuto: "ui.opt_host_controllo_aiuto"; predefinito: "60"
                    minimo: 0; massimo: 600; passo: 15; unita: " s"
                    nomi: ({ "0": "ui.disattivo" })
                }
                Repeater {
                    model: [
                        { chiave: "blocco",       etichetta: "ui.opt_blocco",       aiuto: "ui.opt_blocco_aiuto" },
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
            onContentYChanged: Core.segnaScorrimento()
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
                            // temi propri: si eliminano (secondo clic per confermare)
                            Pulsante {
                                property bool conferma: false
                                visible: !!scheda.modelData.utente
                                anchors { right: parent.right; top: parent.top; margins: 8 }
                                implicitHeight: 22; dimensione: 10
                                colore: Core.c.critico
                                accento: conferma
                                testo: conferma ? Core.tr("ui.elimina") + "?" : "×"
                                onPremuto: conferma ? Core.eliminaTema(scheda.modelData.nome) : (conferma = true)
                                Timer { running: parent.conferma; interval: 3000; onTriggered: parent.conferma = false }
                            }
                        }
                    }
                }
                Item { width: 1; height: 10 }
                // colori principali, validi con qualunque tema: il resto della
                // tavolozza (pannelli, linee, testo) si ricava da loro
                Text {
                    text: Core.tr("ui.opt_colori_tema")
                    color: Core.c.testoTenue
                    font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
                }
                Text {
                    width: parent.width; wrapMode: Text.WordWrap
                    text: Core.tr("ui.opt_colori_tema_aiuto")
                    color: Core.c.testoTenue
                    font.family: Core.fontMono; font.pixelSize: 11
                }
                Repeater {
                    model: [{ chiave: "colore_primario", titolo: "ui.colore_primario", del_tema: "accento" },
                            { chiave: "colore_secondario", titolo: "ui.colore_secondario", del_tema: "critico" }]
                    Column {
                        id: sceltaColore
                        required property var modelData
                        readonly property string scelto: Core.valoreConfig(modelData.chiave) || ""
                        width: colAsp.width
                        spacing: 6
                        property bool aperto: false
                        function applica(v) {
                            v = String(v).trim().toLowerCase()
                            if (v && !/^#[0-9a-f]{6}$/.test(v)) return
                            Core.salvaConfig(modelData.chiave, v)
                        }
                        Row {
                            spacing: 10
                            Hex {
                                width: 26; height: 22
                                anchors.verticalCenter: parent.verticalCenter
                                riempimento: Core.tema.colori ? Core.tema.colori[sceltaColore.modelData.del_tema] : Core.c.accento
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: Core.tr(sceltaColore.modelData.titolo) + "  ·  "
                                      + (sceltaColore.scelto ? sceltaColore.scelto : Core.tr("ui.colore_del_tema"))
                                color: Core.c.testo
                                font.family: Core.fontMono; font.pixelSize: 13
                            }
                        }
                        Flow {
                            width: parent.width
                            spacing: 6
                            Repeater {
                                model: ["#19f0ff", "#ff2bd6", "#39ff88", "#ffb000", "#ff5a1f", "#a46bff", "#2a7bff", "#ff3355"]
                                Item {
                                    required property var modelData
                                    width: 30; height: 26
                                    // il colore scelto ha un contorno
                                    Hex {
                                        anchors.fill: parent
                                        riempimento: parent.modelData
                                        tratto: sceltaColore.scelto === parent.modelData ? Core.c.testo : "transparent"
                                        spessore: 2
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: sceltaColore.applica(parent.modelData)
                                    }
                                }
                            }
                            Pulsante {
                                implicitHeight: 30; dimensione: 11
                                accento: sceltaColore.aperto
                                testo: Core.tr("ui.colore_personalizza")
                                onPremuto: sceltaColore.aperto = !sceltaColore.aperto
                            }
                            Pulsante {
                                implicitHeight: 30; dimensione: 11
                                visible: sceltaColore.scelto !== ""
                                testo: Core.tr("ui.colore_del_tema")
                                onPremuto: sceltaColore.applica("")
                            }
                        }
                        // selettore RGB/HSL con contagocce
                        Loader {
                            active: sceltaColore.aperto
                            visible: active
                            width: Math.min(sceltaColore.width, 520)
                            sourceComponent: SelettoreColore {
                                width: Math.min(sceltaColore.width, 520)
                                valore: sceltaColore.scelto || (Core.tema.colori ? Core.tema.colori[sceltaColore.modelData.del_tema] : "#19f0ff")
                                onScelto: c => sceltaColore.applica(c)
                            }
                        }
                    }
                }
                // tutti i colori della tavolozza, uno per uno (colori_tema.*):
                // vincono sul tema e su primario e secondario
                Pulsante {
                    id: apriTavolozza
                    property bool aperta: false
                    implicitHeight: 30; dimensione: 12
                    accento: aperta
                    testo: Core.tr("ui.tavolozza_tutti") + (aperta ? "  ▴" : "  ▾")
                    onPremuto: aperta = !aperta
                }
                Column {
                    visible: apriTavolozza.aperta
                    width: parent.width
                    spacing: 4
                    Repeater {
                        model: [["fondo", "fondo"], ["superficie", "superficie"], ["pannello", "pannello"],
                                ["linea_inattiva", "lineaInattiva"], ["testo", "testo"], ["testo_tenue", "testoTenue"],
                                ["accento", "accento"], ["critico", "critico"], ["manutenzione", "manutenzione"],
                                ["produzione", "produzione"], ["test", "test"]]
                        Column {
                            id: voceTav
                            required property var modelData
                            readonly property string chiave: "colori_tema." + modelData[0]
                            readonly property string scelto: Core.valoreConfig(chiave) || ""
                            readonly property string attuale: Core.tema.colori ? (Core.tema.colori[modelData[1]] || "") : ""
                            property bool aperto: false
                            width: parent.width
                            spacing: 6
                            Rectangle {
                                width: parent.width; height: 38
                                color: Core.c.superficie
                                Hex {
                                    x: 10; anchors.verticalCenter: parent.verticalCenter
                                    width: 24; height: 21
                                    riempimento: voceTav.attuale || "transparent"
                                    tratto: Core.c.lineaInattiva; spessore: 1
                                }
                                Text {
                                    x: 46; anchors.verticalCenter: parent.verticalCenter
                                    text: Core.tr("ui.tav_" + voceTav.modelData[0])
                                    color: Core.c.testo
                                    font.family: Core.fontMono; font.pixelSize: 13
                                }
                                Text {
                                    x: 230; anchors.verticalCenter: parent.verticalCenter
                                    text: voceTav.attuale + "  ·  " + (voceTav.scelto ? Core.tr("ui.tav_scelto") : Core.tr("ui.colore_del_tema"))
                                    color: voceTav.scelto ? Core.c.accento : Core.c.testoTenue
                                    font.family: Core.fontMono; font.pixelSize: 11
                                }
                                Row {
                                    anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                                    spacing: 4
                                    Pulsante {
                                        implicitHeight: 26; dimensione: 11
                                        accento: voceTav.aperto
                                        testo: Core.tr("ui.colore_personalizza")
                                        onPremuto: voceTav.aperto = !voceTav.aperto
                                    }
                                    Pulsante {
                                        visible: voceTav.scelto !== ""
                                        implicitHeight: 26; dimensione: 11
                                        testo: Core.tr("ui.colore_del_tema")
                                        onPremuto: Core.salvaConfig(voceTav.chiave, "")
                                    }
                                }
                            }
                            Loader {
                                active: voceTav.aperto
                                visible: active
                                width: Math.min(voceTav.width, 520)
                                sourceComponent: SelettoreColore {
                                    width: Math.min(voceTav.width, 520)
                                    valore: voceTav.attuale || "#000000"
                                    onScelto: c => Core.salvaConfig(voceTav.chiave, c)
                                }
                            }
                        }
                    }
                }
                // il tema attivo, con i colori scelti, diventa un tema proprio
                Row {
                    spacing: 8
                    CampoTesto {
                        id: titoloTema
                        width: 260
                        etichetta: Core.tr("ui.tema_salva_titolo")
                        onInvio: salvaTema.premuto()
                    }
                    Pulsante {
                        id: salvaTema
                        y: 21
                        implicitHeight: 30; dimensione: 12
                        accento: titoloTema.testo.trim() !== ""
                        testo: Core.tr("ui.tema_salva")
                        onPremuto: if (titoloTema.testo.trim()) { Core.salvaTema(titoloTema.testo.trim()); titoloTema.testo = "" }
                    }
                }
                Item { width: 1; height: 10 }
                // gradiente chiaro-scuro di decorazioni, etichette e pulsanti
                Cursore {
                    width: colAsp.width
                    chiave: "gradiente"
                    etichetta: "ui.opt_gradiente"
                    aiuto: "ui.opt_gradiente_aiuto"
                    predefinito: "100"
                    minimo: 0; massimo: 200; passo: 10
                    unita: "%"
                    nomi: ({ "0": "ui.gradiente_spento" })
                }
                // pulsanti e barre delle finestre: come il generale o una intensità propria
                Repeater {
                    model: [["gradiente_pulsanti", "ui.opt_gradiente_pulsanti"], ["gradiente_finestre", "ui.opt_gradiente_finestre"]]
                    Cursore {
                        required property var modelData
                        width: colAsp.width
                        chiave: modelData[0]
                        etichetta: modelData[1]
                        predefinito: "-1"
                        minimo: 0; massimo: 200; passo: 10
                        unita: "%"
                        nomi: ({ "0": "ui.gradiente_spento" })
                        speciali: [{ id: "-1", testo: "ui.gradiente_come_generale", vuoto: true }]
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
                        Icona {
                            id: iconaScelta
                            x: 10; anchors.verticalCenter: parent.verticalCenter
                            lato: 24
                            readonly property var e: Core.app(sc.modelData)
                            source: e ? Core.iconaApp(e) : ""
                        }
                        Column {
                            anchors { left: parent.left; leftMargin: 44; right: comandi.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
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
                        Icona {
                            x: 10; anchors.verticalCenter: parent.verticalCenter
                            lato: 22
                            source: Core.iconaApp(inst.modelData)
                        }
                        Text {
                            anchors { left: parent.left; leftMargin: 42; right: piu.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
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

            // --- trascinamento con aggancio ---------------------------------
            // dati: { tipo: "comp" | "lanc", valore, testo, icona }
            // mira: dove andrebbe lasciato ({ zona, indice }), per la linea di aggancio
            property bool trascinando: false
            property var dati: null
            property var mira: null
            function inizia(d, chi, x, y) { dati = d; trascinando = true; muovi(chi, x, y) }
            function muovi(chi, x, y) {
                const p = chi.mapToItem(sb, x, y)
                fantasma.x = p.x - fantasma.width / 2
                fantasma.y = p.y - fantasma.height / 2
            }
            function finisci() {
                if (!trascinando) return
                fantasma.Drag.drop()
                trascinando = false
                dati = null
                mira = null
            }
            // un componente nella zona, alla posizione indice
            function metti(c, zona, indice) {
                const da = zone.find(z => b[z].indexOf(c) >= 0)
                let l = b[zona].slice()
                const prima = l.indexOf(c)
                if (prima >= 0) { l.splice(prima, 1); if (prima < indice) indice-- }
                l.splice(Math.max(0, Math.min(indice, l.length)), 0, c)
                if (da === zona && JSON.stringify(l) === JSON.stringify(b[zona])) return
                salva(zona, l)     // corewmctl lo toglie dalla zona di prima
            }
            function metteL(id, indice) {
                const l = b.lanciatori.slice()
                const prima = l.indexOf(id)
                if (prima < 0) return
                l.splice(prima, 1)
                if (prima < indice) indice--
                l.splice(Math.max(0, Math.min(indice, l.length)), 0, id)
                if (JSON.stringify(l) !== JSON.stringify(b.lanciatori)) salva("lanciatori", l)
            }
            // l'elemento che segue il puntatore
            Rectangle {
                id: fantasma
                z: 100
                visible: sb.trascinando
                width: 180; height: 32
                color: Core.alfa(Core.c.accento, 0.85)
                Drag.active: sb.trascinando
                Drag.keys: sb.dati ? [sb.dati.tipo] : []
                Drag.hotSpot.x: width / 2
                Drag.hotSpot.y: height / 2
                Icona {
                    id: iconaFantasma
                    x: 8; anchors.verticalCenter: parent.verticalCenter
                    lato: 18
                    source: sb.dati && sb.dati.icona ? sb.dati.icona : ""
                }
                Text {
                    anchors { left: parent.left; leftMargin: iconaFantasma.visible ? 32 : 10; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    elide: Text.ElideRight
                    text: sb.dati ? sb.dati.testo : ""
                    color: Core.c.fondo
                    font.family: Core.fontTitoli; font.pixelSize: 13; font.weight: Font.Bold
                }
            }
            // maniglia: tenendo premuto e muovendo si trascina l'elemento
            component Maniglia: MouseArea {
                id: man
                property var dati: null
                anchors.fill: parent
                preventStealing: true
                cursorShape: sb.trascinando ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                property point da
                onPressed: m => da = Qt.point(m.x, m.y)
                onPositionChanged: m => {
                    if (!pressed) return
                    if (!sb.trascinando && Math.abs(m.x - da.x) + Math.abs(m.y - da.y) > 6) sb.inizia(man.dati, man, m.x, m.y)
                    if (sb.trascinando) sb.muovi(man, m.x, m.y)
                }
                onReleased: sb.finisci()
                onCanceled: { sb.trascinando = false; sb.dati = null; sb.mira = null }
            }
            // linea di aggancio
            component Aggancio: Rectangle {
                width: parent.width; height: 3
                color: Core.c.accento
                z: 5
            }

            Flickable {
                onContentYChanged: Core.segnaScorrimento()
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
                            Item {
                                id: zonaBox
                                required property var modelData
                                width: sb.colonna
                                height: Math.max(zonaCol.implicitHeight + 10, 90)
                                // lasciato nel vuoto della zona: in fondo
                                DropArea {
                                    id: dropZona
                                    anchors.fill: parent
                                    keys: ["comp"]
                                    onEntered: sb.mira = { zona: zonaBox.modelData, indice: sb.b[zonaBox.modelData].length }
                                    onDropped: sb.metti(sb.dati.valore, zonaBox.modelData, sb.b[zonaBox.modelData].length)
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    color: dropZona.containsDrag ? Core.alfa(Core.c.accento, 0.06) : "transparent"
                                    border.width: sb.trascinando && sb.dati && sb.dati.tipo === "comp" ? 1 : 0
                                    border.color: dropZona.containsDrag ? Core.c.accento : Core.c.lineaInattiva
                                }
                            Column {
                                id: zonaCol
                                readonly property string modelData: zonaBox.modelData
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
                                        opacity: sb.trascinando && sb.dati && sb.dati.valore === comp.modelData ? 0.35 : 1
                                        Maniglia { dati: ({ tipo: "comp", valore: comp.modelData, testo: Core.tr("ui.comp_" + comp.modelData) }) }
                                        DropArea {
                                            anchors.fill: parent
                                            keys: ["comp"]
                                            function posto(d) { return comp.index + (d.y > height / 2 ? 1 : 0) }
                                            onEntered: d => sb.mira = { zona: zonaCol.modelData, indice: posto(d) }
                                            onPositionChanged: d => sb.mira = { zona: zonaCol.modelData, indice: posto(d) }
                                            onDropped: d => sb.metti(sb.dati.valore, zonaCol.modelData, posto(d))
                                        }
                                        Aggancio {
                                            y: -4
                                            visible: sb.trascinando && sb.mira && sb.mira.zona === zonaCol.modelData && sb.mira.indice === comp.index
                                        }
                                        Aggancio {
                                            y: parent.height + 1
                                            visible: sb.trascinando && sb.mira && sb.mira.zona === zonaCol.modelData && sb.mira.indice === comp.index + 1
                                                     && comp.index === sb.b[zonaCol.modelData].length - 1
                                        }
                                        Text {
                                            x: 6
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "⋮⋮"
                                            color: Core.c.testoTenue
                                            font.pixelSize: 11
                                        }
                                        Text {
                                            anchors { left: parent.left; leftMargin: 22; right: comandiZ.left; rightMargin: 4; verticalCenter: parent.verticalCenter }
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
                    }

                    // componenti tolti: si rimettono in una zona
                    Item {
                        visible: sb.assenti.length > 0 || (sb.trascinando && sb.dati && sb.dati.tipo === "comp")
                        width: parent.width
                        height: Math.max(48, colAssenti.implicitHeight + 8)
                        // lasciato qui un componente si toglie dalla barra
                        DropArea {
                            id: dropAssenti
                            anchors.fill: parent
                            keys: ["comp"]
                            onDropped: sb.togli(sb.dati.valore)
                            Rectangle {
                                anchors.fill: parent
                                color: dropAssenti.containsDrag ? Core.alfa(Core.c.critico, 0.1) : "transparent"
                                border.width: sb.trascinando && sb.dati && sb.dati.tipo === "comp" ? 1 : 0
                                border.color: dropAssenti.containsDrag ? Core.c.critico : Core.c.lineaInattiva
                            }
                        }
                    Column {
                            id: colAssenti
                            y: 4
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
                                            leftPadding: 4
                                            Maniglia { dati: ({ tipo: "comp", valore: assente.modelData, testo: Core.tr("ui.comp_" + assente.modelData) }) }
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
                                    opacity: sb.trascinando && sb.dati && sb.dati.valore === lanc.modelData ? 0.35 : 1
                                    Maniglia { dati: ({ tipo: "lanc", valore: lanc.modelData, testo: lanc.e ? lanc.e.name : lanc.modelData, icona: Core.iconaApp(lanc.e) }) }
                                    DropArea {
                                        anchors.fill: parent
                                        keys: ["lanc"]
                                        function posto(d) { return lanc.index + (d.y > height / 2 ? 1 : 0) }
                                        onEntered: d => sb.mira = { zona: "lanciatori", indice: posto(d) }
                                        onPositionChanged: d => sb.mira = { zona: "lanciatori", indice: posto(d) }
                                        onDropped: d => sb.metteL(sb.dati.valore, posto(d))
                                    }
                                    Aggancio {
                                        y: -4
                                        visible: sb.trascinando && sb.mira && sb.mira.zona === "lanciatori" && sb.mira.indice === lanc.index
                                    }
                                    Aggancio {
                                        y: parent.height + 1
                                        visible: sb.trascinando && sb.mira && sb.mira.zona === "lanciatori" && sb.mira.indice === lanc.index + 1
                                                 && lanc.index === sb.b.lanciatori.length - 1
                                    }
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
            property string protocollo: "ssh"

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
                // un indirizzo con lo schema (https://…) dà già il protocollo
                if (sh.protocollo !== "ssh" && indNuovo.testo.indexOf("://") < 0) campi.protocollo = sh.protocollo
                if (Object.keys(campi).length === 0) campi.indirizzo = nome
                Core.salvaHost(nome, campi)
                nomeNuovo.testo = ""; indNuovo.testo = ""; utNuovo.testo = ""; sh.ambiente = ""; sh.protocollo = "ssh"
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
                Row {
                    spacing: 6
                    Repeater {
                        model: ["ssh", "sftp", "ftp", "http", "https"]
                        Pulsante {
                            required property var modelData
                            implicitHeight: 28; dimensione: 12
                            testo: modelData.toUpperCase()
                            accento: sh.protocollo === modelData
                            onPremuto: sh.protocollo = modelData
                        }
                    }
                }
                Text {
                    width: parent.width; wrapMode: Text.WordWrap
                    text: Core.tr("ui.host_proto_aiuto")
                    color: Core.c.testoTenue
                    font.family: Core.fontMono; font.pixelSize: 11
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
                    Icona {
                        x: 34; anchors.verticalCenter: parent.verticalCenter
                        lato: 18
                        source: Core.iconaHost(rh.modelData)
                    }
                    Column {
                        x: 60; anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 60 - azioni.width - 16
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
