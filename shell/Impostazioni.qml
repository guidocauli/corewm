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
    color: Core.c.background
    onApertoChanged: { visible = aperto; if (aperto) { Core.risincronizza(); cron.segna(Core.sezione) } }
    // chiusa da ION (pulsante della barra, Mod+Q): le Impostazioni sono chiuse
    onVisibleChanged: if (!visible && aperto) Core.impostazioniAperte = false
    Component.onCompleted: visible = aperto

    readonly property var sezioni: Core.sezioniImpostazioni
    // sezioni in file a parte
    readonly property var fileSezioni: ({ ssh: "ImpSsh.qml", schermi: "ImpSchermi.qml", workspaces: "ImpSpazi.qml", input: "ImpInput.qml",
        shortcuts: "ImpScorciatoie.qml", defaults: "ImpPredefinite.qml", notifications: "ImpNotifiche.qml",
        scenarios: "ImpScenari.qml", power: "ImpAlimentazione.qml", audio: "ImpAudio.qml" })

    function chiudi() { Core.impostazioniAperte = false }

    // --- navigazione: briciole, cronologia delle sezioni, Vai a… e collegamenti ----------
    readonly property string nomeSezione: { const x = sezioni.find(v => v.id === Core.sezione); return x ? Core.tr(x.key) : "" }
    Cronologia { id: cron; onVai: l => Core.sezione = l }
    Connections {
        target: Core
        function onSezioneChanged() { if (finestra.aperto) cron.segna(Core.sezione) }
        function onVaiAChiesto() { if (finestra.aperto && !vaiA.visible) vaiA.apri(finestra.mete()) }
    }
    Shortcut { sequence: "Ctrl+K"; enabled: finestra.aperto; onActivated: vaiA.apri(finestra.mete()) }
    Shortcut { sequence: "Alt+Left"; enabled: finestra.aperto; onActivated: cron.indietro() }
    Shortcut { sequence: "Alt+Right"; enabled: finestra.aperto; onActivated: cron.avanti() }
    // le stesse cose, più in dettaglio, nelle app della suite
    readonly property var collegamenti: ({
        appearance: [["ui.imp_link_inti_temi", () => Core.apriInti("themes")], ["ui.imp_link_inti_sfondi", () => Core.apriInti("wallpapers")]],
        notifications: [["ui.imp_link_inti_notifiche", () => Core.apriInti("notifications")]],
        host: [["ui.imp_link_monarch_inventario", () => Core.apriMonarch("inventory")]],
        scenarios: [["ui.imp_link_monarch_scenari", () => Core.apriMonarch("scenarios")]],
        power: [["ui.imp_link_monarch_sistema", () => Core.apriMonarch("system")]]
    })
    function mete() {
        const r = []
        for (const x of sezioni) r.push({ tipo: Core.tr("ui.imp_meta_sezione"), testo: Core.tr(x.key), azione: () => Core.sezione = x.id })
        for (const k in collegamenti)
            for (const c of collegamenti[k]) r.push({ tipo: Core.tr("ui.imp_meta_app"), testo: Core.tr(c[0]), azione: c[1] })
        for (const h of (Core.hosts || [])) r.push({ tipo: Core.tr("ui.imp_meta_host"), testo: h.name || "", azione: () => { Core.sezione = "host" } })
        return r.filter(x => x.testo)
    }

    Shortcut {
        sequence: "Escape"
        enabled: finestra.aperto && !Core.opzioniAperte && !sceltaFile.visible && !vaiA.visible
        onActivated: finestra.chiudi()
    }

    Smussato {
        id: riquadro
        anchors.fill: parent
        riempimento: Core.c.background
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
                        fondo: voce.attiva ? Core.c.accent : (area.containsMouse ? Core.alfa(Core.c.accent, 0.2) : Core.c.panel)
                        colore: voce.attiva ? Core.c.background : Core.c.text
                        testo: Core.tr(voce.modelData.key)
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
            color: Core.c.dim_text
            font.family: Core.fontMono; font.pixelSize: 10
        }

        // --- briciole e collegamenti ---
        Briciole {
            id: briciole
            anchors { left: menu.right; leftMargin: 24; right: link.left; rightMargin: 12; top: parent.top; topMargin: 14 }
            height: 26
            cronologia: cron
            voci: [Core.tr("ui.impostazioni"), finestra.nomeSezione]
            onScelto: i => { if (i === 0) Core.sezione = "generale" }
        }
        Row {
            id: link
            anchors { right: parent.right; rightMargin: 24; verticalCenter: briciole.verticalCenter }
            spacing: 14
            Repeater {
                model: finestra.collegamenti[Core.sezione] || []
                Text {
                    required property var modelData
                    text: Core.tr(modelData[0]) + " ›"
                    color: Core.c.accent
                    font.family: Core.fontMono; font.pixelSize: 11
                    font.underline: am.containsMouse
                    MouseArea { id: am; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: parent.modelData[1]() }
                }
            }
        }

        // --- contenuto ---
        Item {
            id: contenuto
            anchors { left: menu.right; leftMargin: 24; right: parent.right; rightMargin: 24; top: briciole.bottom; topMargin: 8; bottom: stato.top; bottomMargin: 8 }
            Loader {
                anchors.fill: parent
                active: !!finestra.fileSezioni[Core.sezione]
                source: finestra.fileSezioni[Core.sezione] || ""
            }
            Loader {
                anchors.fill: parent
                active: !finestra.fileSezioni[Core.sezione]
                sourceComponent: Core.sezione === "appearance" ? sezAspetto
                               : Core.sezione === "app" ? sezApp
                               : Core.sezione === "host" ? sezHost
                               : Core.sezione === "bar" ? sezBarra
                               : sezGenerale
            }
        }
        Text {
            id: stato
            anchors { left: contenuto.left; right: contenuto.right; bottom: parent.bottom; bottomMargin: 14 }
            height: 18
            elide: Text.ElideRight
            text: Core.errore ? Core.tr("ui.errore", Core.errore) : ""
            color: Core.c.critical
            font.family: Core.fontMono; font.pixelSize: 12
        }
    }

    // selettore di file (chiavi SSH…), sopra tutta la finestra
    SceltaFile { id: sceltaFile }
    VaiA { id: vaiA; z: 150 }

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
                        { key: "layout", label: "ui.opt_disposizione", aiuto: "ui.opt_disposizione_aiuto", predefinito: "columns",
                          valori: [{ id: "columns", text: "ui.disposizione_colonne" }, { id: "stack", text: "ui.disposizione_pila" }] },
                        { key: "animations", label: "ui.opt_animazioni", aiuto: "ui.opt_animazioni_aiuto", predefinito: "normal",
                          valori: [{ id: "off", text: "ui.anim_spente" }, { id: "fast", text: "ui.anim_veloci" },
                                   { id: "normal", text: "ui.anim_normali" }, { id: "slow", text: "ui.anim_lente" }] },
                        { key: "bar.position", label: "ui.opt_posizione_barra", aiuto: "ui.opt_posizione_barra_aiuto", predefinito: "bottom",
                          valori: [{ id: "bottom", text: "ui.barra_in_basso" }, { id: "top", text: "ui.barra_in_alto" }] },
                        { key: "bar.ring_click", label: "ui.opt_clic_anello", aiuto: "ui.opt_clic_anello_aiuto", predefinito: "hex",
                          valori: [{ id: "hex", text: "ui.clic_anello_esagono" }, { id: "classic", text: "ui.clic_anello_classico" }] },
                        { key: "bar.tasks", label: "ui.opt_stile_task", aiuto: "ui.opt_stile_task_aiuto", predefinito: "tiles",
                          valori: [{ id: "tiles", text: "ui.task_stile_tasselli" }, { id: "icons", text: "ui.task_stile_icone" }] },
                        { key: "bar.previews", label: "ui.opt_anteprime", aiuto: "ui.opt_anteprime_aiuto", predefinito: "on",
                          valori: [{ id: "on", text: "ui.attivo" }, { id: "off", text: "ui.disattivo" }] },
                        { key: "bar.preview_delay", label: "ui.opt_ritardo_anteprime", aiuto: "ui.opt_ritardo_anteprime_aiuto", predefinito: "500",
                          valori: [{ id: "150", text: "ui.ritardo_150" }, { id: "500", text: "ui.ritardo_500" }, { id: "1000", text: "ui.ritardo_1000" }] },
                        { key: "group_tasks", label: "ui.opt_raggruppa", aiuto: "ui.opt_raggruppa_aiuto", predefinito: "auto",
                          valori: [{ id: "auto", text: "ui.raggruppa_auto" }, { id: "always", text: "ui.raggruppa_sempre" },
                                   { id: "category", text: "ui.raggruppa_categoria" }, { id: "never", text: "ui.raggruppa_mai" }] },
                        { key: "app_icons", label: "ui.opt_icone_app", aiuto: "ui.opt_icone_app_aiuto", predefinito: "original",
                          valori: [{ id: "original", text: "ui.icone_app_originali" }, { id: "theme", text: "ui.icone_app_tema" }] },
                        { key: "decorations", label: "ui.opt_decorazioni", aiuto: "ui.opt_decorazioni_aiuto", predefinito: "auto",
                          valori: [{ id: "auto", text: "ui.decorazioni_auto" }, { id: "next", text: "ui.decorazioni_next" }] },
                        { key: "adwaita", label: "ui.opt_adwaita", aiuto: "ui.opt_adwaita_aiuto", predefinito: "true",
                          valori: [{ id: "true", text: "ui.attivo" }, { id: "false", text: "ui.disattivo" }] }
                    ]
                    Column {
                        id: scelta
                        required property var modelData
                        width: colGen.width
                        spacing: 5
                        readonly property string attuale: {
                            // chiavi di una tabella (bar.tasks) o semplici
                            const k = modelData.key.split(".")
                            const v = k.length > 1 ? (Core.config[k[0]] || {})[k[1]] : Core.config[modelData.key]
                            return (v === undefined || v === null || v === "" || v === 0) ? modelData.predefinito : String(v)
                        }
                        Text {
                            text: Core.tr(scelta.modelData.label)
                            color: Core.c.dim_text
                            font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
                        }
                        Flow {
                            width: colGen.width
                            spacing: 8
                            Repeater {
                                model: scelta.modelData.valori
                                Pulsante {
                                    required property var modelData
                                    testo: Core.tr(modelData.text)
                                    accento: scelta.attuale === modelData.id
                                    onPremuto: Core.salvaConfig(scelta.modelData.key, modelData.id)
                                }
                            }
                        }
                        Text {
                            width: colGen.width
                            wrapMode: Text.Wrap
                            text: Core.tr(scelta.modelData.aiuto)
                            color: Core.c.dim_text
                            font.family: Core.fontTitoli; font.pixelSize: 11
                        }
                    }
                }
                // cassetti dei task: nome modificabile, elimina, nuovo
                Column {
                    width: colGen.width
                    spacing: 6
                    Text {
                        text: Core.tr("ui.opt_cassetti")
                        color: Core.c.dim_text
                        font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
                    }
                    Repeater {
                        model: Core.cassetti
                        Row {
                            id: rigaCassetto
                            required property string modelData
                            spacing: 8
                            CampoTesto {
                                width: Math.min(colGen.width - 130, 320)
                                testo: rigaCassetto.modelData
                                onInvio: Core.rinominaCassetto(rigaCassetto.modelData, testo)
                            }
                            Pulsante {
                                anchors.verticalCenter: parent.verticalCenter
                                testo: Core.tr("ui.task_elimina_cassetto")
                                colore: Core.c.critical
                                onPremuto: Core.eliminaCassetto(rigaCassetto.modelData)
                            }
                        }
                    }
                    Pulsante {
                        testo: Core.tr("ui.task_nuovo_cassetto")
                        onPremuto: Core.nuovoCassetto()
                    }
                    Text {
                        width: colGen.width
                        wrapMode: Text.Wrap
                        text: Core.tr("ui.opt_cassetti_aiuto")
                        color: Core.c.dim_text
                        font.family: Core.fontTitoli; font.pixelSize: 11
                    }
                }
                // valori numerici: cursori a scorrimento
                Cursore {
                    width: colGen.width
                    chiave: "scale"; etichetta: "ui.opt_scala"; aiuto: "ui.opt_scala_aiuto"; predefinito: "auto"
                    minimo: 0.75; massimo: 3; passo: 0.05; fattore: 100; unita: "%"
                    speciali: [{ id: "auto", text: "ui.scala_auto" }]
                }
                Cursore {
                    width: colGen.width
                    chiave: "column_width"; etichetta: "ui.opt_larghezza"; aiuto: "ui.opt_larghezza_aiuto"; predefinito: "full"
                    minimo: 0.2; massimo: 1; passo: 0.05; fattore: 100; unita: "%"
                    speciali: [{ id: "full", text: "ui.larghezza_piena" }, { id: "auto", text: "ui.larghezza_auto" }]
                }
                Cursore {
                    width: colGen.width
                    chiave: "gap"; etichetta: "ui.opt_fessura"; aiuto: "ui.opt_fessura_aiuto"; predefinito: "theme"
                    minimo: 0; massimo: 64; passo: 1; unita: " px"
                    speciali: [{ id: "theme", text: "ui.fessura_tema" }]
                }
                Cursore {
                    width: colGen.width
                    chiave: "margin"; etichetta: "ui.opt_margine"; aiuto: "ui.opt_margine_aiuto"; predefinito: "0"
                    minimo: 0; massimo: 200; passo: 2; unita: " px"
                }
                Scelta {
                    width: colGen.width
                    chiave: "services.session"; etichetta: "ui.opt_sessione"; aiuto: "ui.opt_sessione_aiuto"; predefinito: "off"
                    valori: [{ id: "restore", text: "ui.opt_sessione_ripristina" }, { id: "off", text: "ui.disattivo" }]
                }
                Scelta {
                    width: colGen.width
                    chiave: "services.detachable_terminals"; etichetta: "ui.opt_pty"; aiuto: "ui.opt_pty_aiuto"; predefinito: "on"
                    valori: [{ id: "on", text: "ui.opt_pty_personali" }, { id: "server", text: "ui.opt_pty_server" }, { id: "off", text: "ui.disattivo" }]
                }
                Cursore {
                    width: colGen.width
                    chiave: "services.host_check"; etichetta: "ui.opt_host_controllo"; aiuto: "ui.opt_host_controllo_aiuto"; predefinito: "60"
                    minimo: 0; massimo: 600; passo: 15; unita: " s"
                    nomi: ({ "0": "ui.disattivo" })
                }
                Repeater {
                    model: [
                        { key: "lock",       label: "ui.opt_blocco",       aiuto: "ui.opt_blocco_aiuto" },
                        { key: "ring_key", label: "ui.opt_tasto_anello", aiuto: "ui.opt_tasto_anello_aiuto" }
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
                            campo.testo = Core.config[modelData.key] || ""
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
                            etichetta: Core.tr(riga.modelData.label)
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
                                Core.salvaConfig(riga.modelData.key, campo.testo.trim())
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
                                Core.salvaConfig(riga.modelData.key, "")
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
                    color: Core.c.dim_text
                    font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
                }
                Row {
                    spacing: 8
                    Repeater {
                        model: ["dark", "light"]
                        Pulsante {
                            required property var modelData
                            testo: Core.tr("ui.schema_" + modelData)
                            accento: (Core.tema.scheme || "dark") === modelData
                            onPremuto: Core.scegliSchema(modelData)
                        }
                    }
                }
                Item { width: 1; height: 4 }
                Row {
                    spacing: 12
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Core.tr("ui.opt_tema")
                        color: Core.c.dim_text
                        font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
                    }
                    Pulsante {
                        implicitHeight: 26; dimensione: 11
                        testo: Core.tr("ui.opt_apri_inti")
                        onPremuto: Core.apriInti("editor", Core.tema.name)
                    }
                }
                Flow {
                    width: parent.width
                    spacing: 12
                    Repeater {
                        model: Core.temiTutti
                        Smussato {
                            id: scheda
                            required property var modelData
                            readonly property bool attivo: Core.tema.name === modelData.name
                            width: 196; height: 96
                            smusso: 8
                            riempimento: modelData.colors.background
                            linea: attivo ? Core.c.accent : Core.c.inactive_line
                            spessore: attivo ? 2 : 1
                            Text {
                                x: 14; y: 12
                                text: scheda.modelData.title
                                color: scheda.modelData.colors.text
                                font.family: Core.fontTitoli; font.pixelSize: 16; font.weight: Font.Bold
                            }
                            Row {
                                x: 14; y: 48
                                spacing: 6
                                Repeater {
                                    model: [scheda.modelData.colors.accent, scheda.modelData.colors.critical,
                                            scheda.modelData.colors.maintenance, scheda.modelData.colors.panel,
                                            scheda.modelData.colors.text]
                                    Hex {
                                        required property var modelData
                                        width: 26; height: 22
                                        riempimento: modelData
                                    }
                                }
                            }
                            Text {
                                anchors { right: parent.right; bottom: parent.bottom; margins: 10 }
                                text: Core.tr("ui.schema_" + (scheda.modelData.scheme || "dark")).toUpperCase()
                                color: scheda.modelData.colors.dim_text
                                font.family: Core.fontTitoli; font.pixelSize: 10; font.letterSpacing: 2
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Core.scegliTema(scheda.modelData.name)
                            }
                            // temi propri: si eliminano (secondo clic per confermare)
                            Pulsante {
                                property bool conferma: false
                                visible: !!scheda.modelData.user
                                anchors { right: parent.right; top: parent.top; margins: 8 }
                                implicitHeight: 22; dimensione: 10
                                colore: Core.c.critical
                                accento: conferma
                                testo: conferma ? Core.tr("ui.elimina") + "?" : "×"
                                onPremuto: conferma ? Core.eliminaTema(scheda.modelData.name) : (conferma = true)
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
                    color: Core.c.dim_text
                    font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
                }
                Text {
                    width: parent.width; wrapMode: Text.WordWrap
                    text: Core.tr("ui.opt_colori_tema_aiuto")
                    color: Core.c.dim_text
                    font.family: Core.fontMono; font.pixelSize: 11
                }
                Repeater {
                    model: [{ key: "primary_color", title: "ui.colore_primario", del_tema: "accent" },
                            { key: "secondary_color", title: "ui.colore_secondario", del_tema: "critical" }]
                    Column {
                        id: sceltaColore
                        required property var modelData
                        readonly property string scelto: Core.valoreConfig(modelData.key) || ""
                        width: colAsp.width
                        spacing: 6
                        property bool aperto: false
                        function applica(v) {
                            v = String(v).trim().toLowerCase()
                            if (v && !/^#[0-9a-f]{6}$/.test(v)) return
                            Core.salvaConfig(modelData.key, v)
                        }
                        Row {
                            spacing: 10
                            Hex {
                                width: 26; height: 22
                                anchors.verticalCenter: parent.verticalCenter
                                riempimento: Core.tema.colors ? Core.tema.colors[sceltaColore.modelData.del_tema] : Core.c.accent
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: Core.tr(sceltaColore.modelData.title) + "  ·  "
                                      + (sceltaColore.scelto ? sceltaColore.scelto : Core.tr("ui.colore_del_tema"))
                                color: Core.c.text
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
                                        tratto: sceltaColore.scelto === parent.modelData ? Core.c.text : "transparent"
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
                                valore: sceltaColore.scelto || (Core.tema.colors ? Core.tema.colors[sceltaColore.modelData.del_tema] : "#19f0ff")
                                onScelto: c => sceltaColore.applica(c)
                            }
                        }
                    }
                }
                // tutti i colori della tavolozza, uno per uno (theme_colors.*):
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
                        model: [["background", "background"], ["surface", "surface"], ["panel", "panel"],
                                ["inactive_line", "inactive_line"], ["text", "text"], ["dim_text", "dim_text"],
                                ["accent", "accent"], ["critical", "critical"], ["maintenance", "maintenance"],
                                ["production", "production"], ["test", "test"]]
                        Column {
                            id: voceTav
                            required property var modelData
                            readonly property string chiave: "theme_colors." + modelData[0]
                            readonly property string scelto: Core.valoreConfig(chiave) || ""
                            readonly property string attuale: Core.tema.colors ? (Core.tema.colors[modelData[1]] || "") : ""
                            property bool aperto: false
                            width: parent.width
                            spacing: 6
                            Rectangle {
                                width: parent.width; height: 38
                                color: Core.c.surface
                                Hex {
                                    x: 10; anchors.verticalCenter: parent.verticalCenter
                                    width: 24; height: 21
                                    riempimento: voceTav.attuale || "transparent"
                                    tratto: Core.c.inactive_line; spessore: 1
                                }
                                Text {
                                    x: 46; anchors.verticalCenter: parent.verticalCenter
                                    text: Core.tr("ui.tav_" + voceTav.modelData[0])
                                    color: Core.c.text
                                    font.family: Core.fontMono; font.pixelSize: 13
                                }
                                Text {
                                    x: 230; anchors.verticalCenter: parent.verticalCenter
                                    text: voceTav.attuale + "  ·  " + (voceTav.scelto ? Core.tr("ui.tav_scelto") : Core.tr("ui.colore_del_tema"))
                                    color: voceTav.scelto ? Core.c.accent : Core.c.dim_text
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
                    chiave: "gradient"
                    etichetta: "ui.opt_gradiente"
                    aiuto: "ui.opt_gradiente_aiuto"
                    predefinito: "100"
                    minimo: 0; massimo: 200; passo: 10
                    unita: "%"
                    nomi: ({ "0": "ui.gradiente_spento" })
                }
                // pulsanti e barre delle finestre: in proporzione al generale
                Repeater {
                    model: [["button_gradient", "ui.opt_gradiente_pulsanti"], ["window_gradient", "ui.opt_gradiente_finestre"]]
                    Cursore {
                        required property var modelData
                        width: colAsp.width
                        chiave: modelData[0]
                        etichetta: modelData[1]
                        aiuto: "ui.opt_gradiente_proprio_aiuto"
                        predefinito: "-1"
                        minimo: 0; massimo: 200; passo: 10
                        unita: "%"
                        nomi: ({ "0": "ui.gradiente_spento" })
                        speciali: [{ id: "-1", text: "ui.gradiente_come_generale", vuoto: true }]
                    }
                }
                Item { width: 1; height: 10 }
                Text {
                    text: Core.tr("ui.opt_lingua")
                    color: Core.c.dim_text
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
            property var scelte: (Core.config.favorites || []).slice()
            function salva(nuove) { scelte = nuove; Core.salvaConfig("favorites", nuove.join(",")) }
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
                    color: Core.c.dim_text
                    font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
                }
                Text {
                    visible: app.scelte.length === 0
                    width: parent.width; wrapMode: Text.WordWrap
                    text: Core.tr("ui.app_vuoto")
                    color: Core.c.dim_text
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
                        color: Core.c.surface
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
                                color: app.installata(sc.modelData) ? Core.c.text : Core.c.dim_text
                                font.family: Core.fontTitoli; font.pixelSize: 14; font.weight: Font.DemiBold
                            }
                            Text {
                                visible: !app.installata(sc.modelData)
                                text: Core.tr("ui.app_non_installata")
                                color: Core.c.maintenance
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
                                implicitWidth: 30; implicitHeight: 22; testo: "×"; colore: Core.c.critical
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
                        color: Core.c.dim_text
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
                        color: areaInst.containsMouse ? Core.alfa(Core.c.accent, 0.12) : "transparent"
                        Icona {
                            x: 10; anchors.verticalCenter: parent.verticalCenter
                            lato: 22
                            source: Core.iconaApp(inst.modelData)
                        }
                        Text {
                            anchors { left: parent.left; leftMargin: 42; right: piu.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                            elide: Text.ElideRight
                            text: inst.modelData.name
                            color: Core.c.text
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
            readonly property var zone: ["left", "center", "right"]
            readonly property var tutti: ["ring", "workspaces", "launchers", "tray", "task", "alarm", "resources", "keyboard", "audio", "network", "clock"]
            readonly property var b: {
                const x = Core.config.bar || {}
                return { left: x.left || [], center: x.center || [], right: x.right || [], launchers: x.launchers || [] }
            }
            readonly property var assenti: tutti.filter(c => zone.every(z => b[z].indexOf(c) < 0))
            readonly property real colonna: (width - 2 * 12) / 3

            function salva(zona, elenco) { Core.salvaConfig("bar." + zona, elenco.join(",")) }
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
                const l = b.launchers.slice(), j = i + d
                if (j < 0 || j >= l.length) return
                const t = l[i]; l[i] = l[j]; l[j] = t
                salva("launchers", l)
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
                const l = b.launchers.slice()
                const prima = l.indexOf(id)
                if (prima < 0) return
                l.splice(prima, 1)
                if (prima < indice) indice--
                l.splice(Math.max(0, Math.min(indice, l.length)), 0, id)
                if (JSON.stringify(l) !== JSON.stringify(b.launchers)) salva("launchers", l)
            }
            // l'elemento che segue il puntatore
            Rectangle {
                id: fantasma
                z: 100
                visible: sb.trascinando
                width: 180; height: 32
                color: Core.alfa(Core.c.accent, 0.85)
                Drag.active: sb.trascinando
                Drag.keys: sb.dati ? [sb.dati.type] : []
                Drag.hotSpot.x: width / 2
                Drag.hotSpot.y: height / 2
                Icona {
                    id: iconaFantasma
                    x: 8; anchors.verticalCenter: parent.verticalCenter
                    lato: 18
                    source: sb.dati && sb.dati.icon ? sb.dati.icon : ""
                }
                Text {
                    anchors { left: parent.left; leftMargin: iconaFantasma.visible ? 32 : 10; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    elide: Text.ElideRight
                    text: sb.dati ? sb.dati.text : ""
                    color: Core.c.background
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
                color: Core.c.accent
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
                        color: Core.c.dim_text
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
                                    onDropped: sb.metti(sb.dati.value, zonaBox.modelData, sb.b[zonaBox.modelData].length)
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    color: dropZona.containsDrag ? Core.alfa(Core.c.accent, 0.06) : "transparent"
                                    border.width: sb.trascinando && sb.dati && sb.dati.type === "comp" ? 1 : 0
                                    border.color: dropZona.containsDrag ? Core.c.accent : Core.c.inactive_line
                                }
                            Column {
                                id: zonaCol
                                readonly property string modelData: zonaBox.modelData
                                width: sb.colonna
                                spacing: 4
                                Text {
                                    text: Core.tr("ui.zona_" + zonaCol.modelData).toUpperCase()
                                    color: Core.c.accent
                                    font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
                                }
                                Repeater {
                                    model: sb.b[zonaCol.modelData]
                                    Rectangle {
                                        id: comp
                                        required property var modelData
                                        required property int index
                                        width: zonaCol.width; height: 34
                                        color: Core.c.surface
                                        border.width: 1; border.color: Core.c.inactive_line
                                        opacity: sb.trascinando && sb.dati && sb.dati.value === comp.modelData ? 0.35 : 1
                                        Maniglia { dati: ({ type: "comp", value: comp.modelData, text: Core.tr("ui.comp_" + comp.modelData) }) }
                                        DropArea {
                                            anchors.fill: parent
                                            keys: ["comp"]
                                            function posto(d) { return comp.index + (d.y > height / 2 ? 1 : 0) }
                                            onEntered: d => sb.mira = { zona: zonaCol.modelData, indice: posto(d) }
                                            onPositionChanged: d => sb.mira = { zona: zonaCol.modelData, indice: posto(d) }
                                            onDropped: d => sb.metti(sb.dati.value, zonaCol.modelData, posto(d))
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
                                            color: Core.c.dim_text
                                            font.pixelSize: 11
                                        }
                                        Text {
                                            anchors { left: parent.left; leftMargin: 22; right: comandiZ.left; rightMargin: 4; verticalCenter: parent.verticalCenter }
                                            elide: Text.ElideRight
                                            text: Core.tr("ui.comp_" + comp.modelData)
                                            color: Core.c.text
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
                                                       visible: zonaCol.modelData !== "left"
                                                       onPremuto: sb.inZona(comp.modelData, zonaCol.modelData === "right" ? "center" : "left") }
                                            Pulsante { implicitWidth: 24; implicitHeight: 22; dimensione: 11; testo: "⇥"
                                                       visible: zonaCol.modelData !== "right"
                                                       onPremuto: sb.inZona(comp.modelData, zonaCol.modelData === "left" ? "center" : "right") }
                                            Pulsante { implicitWidth: 24; implicitHeight: 22; dimensione: 11; testo: "×"; colore: Core.c.critical
                                                       onPremuto: sb.togli(comp.modelData) }
                                        }
                                    }
                                }
                                Text {
                                    visible: sb.b[zonaCol.modelData].length === 0
                                    text: Core.tr("ui.zona_vuota")
                                    color: Core.c.dim_text
                                    font.family: Core.fontMono; font.pixelSize: 11
                                }
                            }
                            }
                        }
                    }

                    // componenti tolti: si rimettono in una zona
                    Item {
                        visible: sb.assenti.length > 0 || (sb.trascinando && sb.dati && sb.dati.type === "comp")
                        width: parent.width
                        height: Math.max(48, colAssenti.implicitHeight + 8)
                        // lasciato qui un componente si toglie dalla barra
                        DropArea {
                            id: dropAssenti
                            anchors.fill: parent
                            keys: ["comp"]
                            onDropped: sb.togli(sb.dati.value)
                            Rectangle {
                                anchors.fill: parent
                                color: dropAssenti.containsDrag ? Core.alfa(Core.c.critical, 0.1) : "transparent"
                                border.width: sb.trascinando && sb.dati && sb.dati.type === "comp" ? 1 : 0
                                border.color: dropAssenti.containsDrag ? Core.c.critical : Core.c.inactive_line
                            }
                        }
                    Column {
                            id: colAssenti
                            y: 4
                            width: parent.width
                            spacing: 4
                            Text {
                                text: Core.tr("ui.barra_assenti")
                                color: Core.c.dim_text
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
                                            Maniglia { dati: ({ type: "comp", value: assente.modelData, text: Core.tr("ui.comp_" + assente.modelData) }) }
                                            text: Core.tr("ui.comp_" + assente.modelData)
                                            color: Core.c.text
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
                        text: Core.tr("ui.comp_launchers").toUpperCase()
                        color: Core.c.accent
                        font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
                    }
                    Row {
                        width: parent.width
                        spacing: 16
                        Column {
                            width: (parent.width - 16) / 2
                            spacing: 4
                            Text {
                                visible: sb.b.launchers.length === 0
                                text: Core.tr("ui.lanciatori_vuoto")
                                color: Core.c.dim_text
                                font.family: Core.fontMono; font.pixelSize: 11
                            }
                            Repeater {
                                model: sb.b.launchers
                                Rectangle {
                                    id: lanc
                                    required property var modelData
                                    required property int index
                                    readonly property var e: Core.app(modelData)
                                    width: parent.width; height: 34
                                    color: Core.c.surface
                                    opacity: sb.trascinando && sb.dati && sb.dati.value === lanc.modelData ? 0.35 : 1
                                    Maniglia { dati: ({ type: "lanc", value: lanc.modelData, text: lanc.e ? lanc.e.name : lanc.modelData, icon: Core.iconaApp(lanc.e) }) }
                                    DropArea {
                                        anchors.fill: parent
                                        keys: ["lanc"]
                                        function posto(d) { return lanc.index + (d.y > height / 2 ? 1 : 0) }
                                        onEntered: d => sb.mira = { zona: "launchers", indice: posto(d) }
                                        onPositionChanged: d => sb.mira = { zona: "launchers", indice: posto(d) }
                                        onDropped: d => sb.metteL(sb.dati.value, posto(d))
                                    }
                                    Aggancio {
                                        y: -4
                                        visible: sb.trascinando && sb.mira && sb.mira.zona === "launchers" && sb.mira.indice === lanc.index
                                    }
                                    Aggancio {
                                        y: parent.height + 1
                                        visible: sb.trascinando && sb.mira && sb.mira.zona === "launchers" && sb.mira.indice === lanc.index + 1
                                                 && lanc.index === sb.b.launchers.length - 1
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
                                        color: lanc.e ? Core.c.text : Core.c.dim_text
                                        font.family: Core.fontTitoli; font.pixelSize: 13
                                    }
                                    Row {
                                        id: comL
                                        anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                                        spacing: 2
                                        Pulsante { implicitWidth: 26; implicitHeight: 22; dimensione: 11; testo: "◂"; onPremuto: sb.spostaL(lanc.index, -1) }
                                        Pulsante { implicitWidth: 26; implicitHeight: 22; dimensione: 11; testo: "▸"; onPremuto: sb.spostaL(lanc.index, 1) }
                                        Pulsante { implicitWidth: 26; implicitHeight: 22; dimensione: 11; testo: "×"; colore: Core.c.critical
                                                   onPremuto: sb.salva("launchers", sb.b.launchers.filter((x, k) => k !== lanc.index)) }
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
                                        .filter(e => !e.noDisplay && sb.b.launchers.indexOf(e.id) < 0
                                                && (e.name.toLowerCase().indexOf(q) >= 0 || e.id.toLowerCase().indexOf(q) >= 0))
                                        .sort((a, b) => a.name.localeCompare(b.name))
                                        .slice(0, 6)
                                }
                                Rectangle {
                                    id: trovata
                                    required property var modelData
                                    width: parent.width; height: 32
                                    color: areaT.containsMouse ? Core.alfa(Core.c.accent, 0.12) : "transparent"
                                    Icona {
                                        x: 8; anchors.verticalCenter: parent.verticalCenter
                                        lato: 18
                                        source: Core.iconaApp(trovata.modelData)
                                    }
                                    Text {
                                        anchors { left: parent.left; leftMargin: 34; right: piuL.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                                        elide: Text.ElideRight
                                        text: trovata.modelData.name
                                        color: Core.c.text
                                        font.family: Core.fontTitoli; font.pixelSize: 13
                                    }
                                    MouseArea { id: areaT; anchors.fill: parent; hoverEnabled: true }
                                    Pulsante {
                                        id: piuL
                                        anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                                        implicitWidth: 30; implicitHeight: 22; testo: "+"
                                        onPremuto: sb.salva("launchers", sb.b.launchers.concat([String(trovata.modelData.id).replace(/\.desktop$/, "")]))
                                    }
                                }
                            }
                        }
                    }

                    Pulsante {
                        testo: Core.tr("ui.barra_ripristina")
                        onPremuto: Core.salvaConfig("bar", "")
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
                if (Core.hosts.some(h => h.name.toLowerCase() === nome.toLowerCase())) {
                    nomeNuovo.errore = true; Core.errore = Core.tr("ui.host_esiste"); return
                }
                const campi = {}
                if (indNuovo.testo.trim()) campi.address = indNuovo.testo.trim()
                if (utNuovo.testo.trim()) campi.user = utNuovo.testo.trim()
                if (sh.ambiente) campi.environment = sh.ambiente
                // un indirizzo con lo schema (https://…) dà già il protocollo
                if (sh.protocollo !== "ssh" && indNuovo.testo.indexOf("://") < 0) campi.protocol = sh.protocollo
                if (Object.keys(campi).length === 0) campi.address = nome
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
                    color: Core.c.accent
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
                        model: [["production", "ui.legenda_production"], ["test", "ui.legenda_test"], ["", "ui.ambiente_nessuno"]]
                        Pulsante {
                            required property var modelData
                            testo: Core.tr(modelData[1])
                            colore: modelData[0] === "" ? Core.c.dim_text : Core.coloreHost({ state: modelData[0] })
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
                    color: Core.c.dim_text
                    font.family: Core.fontMono; font.pixelSize: 11
                }
            }

            Rectangle {
                id: sep
                anchors { top: nuovo.bottom; topMargin: 16 }
                width: parent.width; height: 1
                color: Core.c.inactive_line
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
                    color: Core.c.surface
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
                            text: rh.modelData.name + "   " + rh.modelData.address
                            color: Core.c.text
                            font.family: Core.fontMono; font.pixelSize: 13
                        }
                        Text {
                            text: Core.tr(rh.modelData.origin === "local" ? "ui.host_locale"
                                        : rh.modelData.origin === "both" ? "ui.host_entrambi" : "ui.host_da_file")
                            color: Core.c.dim_text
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
                            visible: rh.modelData.origin !== "primary"
                            colore: Core.c.critical
                            testo: Core.tr(rh.modelData.origin === "both" ? "ui.ripristina" : "ui.elimina")
                            onPremuto: Core.eliminaHost(rh.modelData.name, rh.modelData.origin === "both")
                        }
                    }
                }
            }
        }
    }
}
