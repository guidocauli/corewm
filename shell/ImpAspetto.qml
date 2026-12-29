// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Aspetto: tema, colori, caratteri, effetti e icone. Gli
// sfondi (scheda Sfondi) sono in ImpSchermi.qml.
import QtQuick

Flickable {
    BarraScorrimento { fuori: 8 }
    onContentYChanged: Core.segnaScorrimento()
    contentHeight: colAsp.implicitHeight
    clip: true
    Column {
        id: colAsp
        width: parent.width
        spacing: 12
        Scheda {
            nome: "theme"
            Text {
                text: Core.tr("ui.opt_schema").toUpperCase()
                color: Core.c.dim_text
                font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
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
                    text: Core.tr("ui.opt_tema").toUpperCase()
                    color: Core.c.dim_text
                    font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
                }
                Pulsante {
                    implicitHeight: Core.alto(26); dimensione: 11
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
                        width: Core.largo(196); height: Core.alto(96)
                        smusso: 8
                        riempimento: modelData.colors.background
                        linea: attivo ? Core.c.accent : Core.c.inactive_line
                        spessore: attivo ? 2 : 1
                        Text {
                            x: 14; y: 12
                            text: scheda.modelData.title
                            color: scheda.modelData.colors.text
                            font.family: Core.car(16, "titles"); font.pixelSize: Core.px(16, "titles"); font.hintingPreference: Core.nitido(16, "titles"); font.letterSpacing: Core.passo(16, "titles"); font.weight: Font.Bold
                        }
                        Row {
                            x: 14; y: Core.alto(48)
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
                            font.family: Core.car(10, "titles"); font.pixelSize: Core.px(10, "titles"); font.hintingPreference: Core.nitido(10, "titles"); font.letterSpacing: Core.passo(10, "titles", "", 2)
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
                            implicitHeight: Core.alto(22); dimensione: 10
                            colore: Core.c.critical
                            accento: conferma
                            testo: conferma ? Core.tr("ui.elimina") + "?" : "×"
                            onPremuto: conferma ? Core.eliminaTema(scheda.modelData.name) : (conferma = true)
                            Timer { running: parent.conferma; interval: 3000; onTriggered: parent.conferma = false }
                        }
                    }
                }
            }
        }
        Scheda {
            nome: "colors"
            // colori principali, validi con qualunque tema: il resto della
            // tavolozza (pannelli, linee, testo) si ricava da loro
            Text {
                text: Core.tr("ui.opt_colori_tema").toUpperCase()
                color: Core.c.dim_text
                font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
            }
            Text {
                width: parent.width; wrapMode: Text.WordWrap
                text: Core.tr("ui.opt_colori_tema_aiuto")
                color: Core.c.dim_text
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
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
                            font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
                        }
                    }
                    Flow {
                        width: parent.width
                        spacing: 6
                        Repeater {
                            model: ["#19f0ff", "#ff2bd6", "#39ff88", "#ffb000", "#ff5a1f", "#a46bff", "#2a7bff", "#ff3355"]
                            Item {
                                required property var modelData
                                width: 30; height: Core.alto(26)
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
                            implicitHeight: Core.alto(30); dimensione: 11
                            accento: sceltaColore.aperto
                            testo: Core.tr("ui.colore_personalizza")
                            onPremuto: sceltaColore.aperto = !sceltaColore.aperto
                        }
                        Pulsante {
                            implicitHeight: Core.alto(30); dimensione: 11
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
                implicitHeight: Core.alto(30); dimensione: 12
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
                            width: parent.width; height: Core.alto(38)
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
                                font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
                            }
                            Text {
                                x: 230; anchors.verticalCenter: parent.verticalCenter
                                text: voceTav.attuale + "  ·  " + (voceTav.scelto ? Core.tr("ui.tav_scelto") : Core.tr("ui.colore_del_tema"))
                                color: voceTav.scelto ? Core.c.accent : Core.c.dim_text
                                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                            }
                            Row {
                                anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                                spacing: 4
                                Pulsante {
                                    implicitHeight: Core.alto(26); dimensione: 11
                                    accento: voceTav.aperto
                                    testo: Core.tr("ui.colore_personalizza")
                                    onPremuto: voceTav.aperto = !voceTav.aperto
                                }
                                Pulsante {
                                    visible: voceTav.scelto !== ""
                                    implicitHeight: Core.alto(26); dimensione: 11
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
                    implicitHeight: Core.alto(30); dimensione: 12
                    accento: titoloTema.testo.trim() !== ""
                    testo: Core.tr("ui.tema_salva")
                    onPremuto: if (titoloTema.testo.trim()) { Core.salvaTema(titoloTema.testo.trim()); titoloTema.testo = "" }
                }
            }
        }
        Scheda {
            nome: "fonts"
            Caratteri { width: colAsp.width }
        }
        Scheda {
            nome: "effects"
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
            Scelta {
                width: colAsp.width
                chiave: "app_icons"; etichetta: "ui.opt_icone_app"; aiuto: "ui.opt_icone_app_aiuto"; predefinito: "original"
                valori: [{ id: "original", text: "ui.icone_app_originali" }, { id: "theme", text: "ui.icone_app_tema" }]
            }
            Scelta {
                width: colAsp.width
                chiave: "adwaita"; etichetta: "ui.opt_adwaita"; aiuto: "ui.opt_adwaita_aiuto"; predefinito: "true"
                valori: [{ id: "true", text: "ui.attivo" }, { id: "false", text: "ui.disattivo" }]
            }
        }
        Item { width: 1; height: 10 }
    }
}
