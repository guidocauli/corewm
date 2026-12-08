// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Opzioni di visualizzazione e comportamento (come le preferenze di Thunar),
// salvate in [file] di corewm.toml: valgono anche per le prossime finestre.
// Ogni voce è una riga: etichetta a sinistra, controllo a destra
// (interruttore, elenco a tendina, cursore a gradini, elenco di colonne).
import QtQuick

Item {
    id: o
    property bool aperto: false
    visible: aperto
    z: 55
    function chiudi() { aperto = false }
    onApertoChanged: if (aperto) { tasti.forceActiveFocus(); Core.risincronizza() }

    // elenco a tendina per un'opzione di [file]
    component SceltaOpz: Tendina {
        property string opzione: ""
        width: parent ? parent.width : 250
        latoIcona: voci.some(v => !!v.icon) ? 18 : 0
        valore: Core.opz(opzione)
        onScelto: v => Core.salvaConfig("file." + opzione, v === Core.serie[opzione] ? "" : v)
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.6) }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: o.chiudi(); onWheel: w => w.accepted = true }
    Item { id: tasti; Keys.onEscapePressed: o.chiudi() }

    Smussato {
        id: riquadro
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 760)
        height: parent.height - 40
        riempimento: Core.c.surface
        linea: Core.alfa(Core.c.accent, 0.8)
        MouseArea { anchors.fill: parent; onWheel: w => w.accepted = false }
        Etichetta { x: 0; y: 14; testo: Core.tr("ui.fm_opzioni").toUpperCase(); dimensione: 13 }
        Pulsante {
            anchors { right: parent.right; top: parent.top; margins: 12 }
            implicitHeight: 30; dimensione: 11; accento: true
            testo: Core.tr("ui.chiudi")
            onPremuto: o.chiudi()
        }
        Flickable {
            id: scorre
            anchors { fill: parent; topMargin: 56; leftMargin: 20; rightMargin: 20; bottomMargin: 16 }
            contentHeight: col.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: col
                width: scorre.width - 8
                spacing: 4
                readonly property int largC: Math.min(260, Math.max(190, width * 0.38))

                // --- vista ---
                Titoletto { width: col.width; testo: "ui.fm_opz_vista" }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_vista_tipo"; aiuto: "ui.fm_opz_vista_aiuto"
                    SceltaOpz {
                        opzione: "view"
                        voci: ["list", "columns", "icons", "compact"].map(x => ({
                            id: x, text: Core.tr("ui.fm_vista_" + x), icon: Qt.resolvedUrl("icone/vista-" + x + ".svg").toString() }))
                    }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_icone"; aiuto: "ui.fm_opz_icone_aiuto"
                    Gradini { width: parent.width; opzione: "icons"; valori: [16, 24, 32, 48, 64, 96, 128]; unita: " px" }
                }
                // carattere e corpo di elenchi, colonne, icone e barra dei percorsi
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_carattere"; aiuto: "ui.fm_opz_carattere_aiuto"
                    SceltaOpz {
                        opzione: "font"
                        voci: [{ id: "", text: Core.tr("ui.fm_opz_carattere_default", Core.fontMono) }]
                            .concat(Qt.fontFamilies().map(f => ({ id: f, text: f })))
                    }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_corpo"
                    Gradini { width: parent.width; opzione: "font_size"; valori: [9, 10, 11, 12, 13, 14, 15, 16, 18, 20, 22, 24]; unita: " px" }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_doppio"; aiuto: "ui.fm_opz_doppio_aiuto"
                    Interruttore { anchors.right: parent.right; opzione: "dual" }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_laterale"
                    Interruttore { anchors.right: parent.right; opzione: "sidebar" }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_anteprima"; aiuto: "ui.fm_opz_anteprima_aiuto"
                    Interruttore {
                        anchors.right: parent.right; opzione: "preview"
                        // nella vista a colonne l'anteprima è già l'ultima colonna
                        enabled: Core.opz("view") !== "columns"
                        opacity: enabled ? 1 : 0.4
                    }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_miniature"; aiuto: "ui.fm_opz_miniature_aiuto"
                    Interruttore { anchors.right: parent.right; opzione: "thumbnails" }
                }

                // --- ordine e filtro ---
                Titoletto { width: col.width; testo: "ui.fm_opz_ordine" }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_ordina_per"
                    SceltaOpz {
                        opzione: "order"
                        voci: ["name", "size", "date", "created", "type"].map(x => ({ id: x, text: Core.tr("ui.fm_ord_" + x) }))
                    }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_verso"
                    SceltaOpz {
                        opzione: "descending"
                        voci: [{ id: "false", text: Core.tr("ui.fm_crescente"), dettaglio: "A → Z" },
                               { id: "true", text: Core.tr("ui.fm_decrescente"), dettaglio: "Z → A" }]
                    }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_cartelle_prima"
                    Interruttore { anchors.right: parent.right; opzione: "folders_first" }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_nascosti"
                    Interruttore { anchors.right: parent.right; opzione: "hidden" }
                }

                // --- colonne della vista a lista ---
                Titoletto { width: col.width; testo: "ui.fm_opz_colonne" }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_colonne_visibili"; aiuto: "ui.fm_opz_colonne_aiuto"
                    Smussato {
                        width: parent.width
                        height: elencoColonne.height + 8
                        smusso: 6
                        riempimento: Core.c.background
                        linea: Core.c.inactive_line
                        Column {
                            id: elencoColonne
                            x: 4; y: 4
                            width: parent.width - 8
                            Repeater {
                                model: ["size", "type", "date", "permissions", "owner"]
                                Rectangle {
                                    id: rigaCol
                                    required property string modelData
                                    readonly property bool acceso: Core.opz("col_" + modelData) === "true"
                                    width: elencoColonne.width
                                    height: 30
                                    color: zonaCol.containsMouse ? Core.alfa(Core.c.accent, 0.08) : "transparent"
                                    Rectangle {
                                        id: casella
                                        x: 8
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 16; height: 16
                                        color: rigaCol.acceso ? Core.alfa(Core.c.accent, 0.25) : "transparent"
                                        border.width: 1
                                        border.color: rigaCol.acceso ? Core.c.accent : Core.c.inactive_line
                                        Text {
                                            anchors.centerIn: parent
                                            visible: rigaCol.acceso
                                            text: "✓"
                                            color: Core.c.accent
                                            font.pixelSize: 12; font.bold: true
                                        }
                                    }
                                    Text {
                                        anchors { left: casella.right; leftMargin: 10; verticalCenter: parent.verticalCenter }
                                        text: Core.tr("ui.fm_col_" + rigaCol.modelData)
                                        color: rigaCol.acceso ? Core.c.text : Core.c.dim_text
                                        font.family: Core.fontTitoli; font.pixelSize: 13
                                    }
                                    MouseArea {
                                        id: zonaCol
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            const k = "col_" + rigaCol.modelData, n = rigaCol.acceso ? "false" : "true"
                                            Core.salvaConfig("file." + k, n === Core.serie[k] ? "" : n)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // --- formati ---
                Titoletto { width: col.width; testo: "ui.fm_opz_formati" }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_data"
                    SceltaOpz {
                        opzione: "date"
                        voci: [{ id: "relative", text: Core.tr("ui.fm_data_relativa") },
                               { id: "full_date", text: Core.tr("ui.fm_data_completa"), dettaglio: Qt.formatDateTime(new Date(), "d MMM yyyy hh:mm") },
                               { id: "iso", text: Core.tr("ui.fm_data_iso") }]
                    }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_dimensioni"
                    SceltaOpz {
                        opzione: "sizes"
                        voci: [{ id: "readable", text: Core.tr("ui.fm_dim_leggibili"), dettaglio: "1.5 MB" },
                               { id: "byte", text: Core.tr("ui.fm_dim_byte"), dettaglio: Number(1572864).toLocaleString(Qt.locale(), "f", 0) }]
                    }
                }

                // --- comportamento ---
                Titoletto { width: col.width; testo: "ui.fm_opz_comportamento" }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_clic"
                    SceltaOpz {
                        opzione: "click"
                        voci: [{ id: "double", text: Core.tr("ui.fm_clic_doppio") }, { id: "single", text: Core.tr("ui.fm_clic_singolo") }]
                    }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_cestino"; aiuto: "ui.fm_opz_cestino_aiuto"
                    Interruttore { anchors.right: parent.right; opzione: "trash" }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_conferma"
                    Interruttore { anchors.right: parent.right; opzione: "confirm" }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_processo"; aiuto: "ui.fm_opz_processo_aiuto"
                    Interruttore { anchors.right: parent.right; opzione: "separate_process" }
                }

                // --- tasti ---
                Titoletto { width: col.width; testo: "ui.fm_opz_tasti" }
                Grid {
                    id: griglia
                    width: col.width
                    columns: 2
                    columnSpacing: 16
                    rowSpacing: 5
                    leftPadding: 10
                    readonly property var righe: Core.tr("ui.fm_tasti_elenco").split("\n").filter(r => r.indexOf("\t") > 0).map(r => r.split("\t"))
                    readonly property int largTasti: 190
                    Repeater {
                        model: griglia.righe.length * 2
                        Text {
                            required property int index
                            readonly property var riga: griglia.righe[Math.floor(index / 2)]
                            readonly property bool tasto: index % 2 === 0
                            width: tasto ? griglia.largTasti : col.width - griglia.largTasti - 26
                            wrapMode: Text.Wrap
                            text: riga ? riga[tasto ? 0 : 1] : ""
                            color: tasto ? Core.c.accent : Core.c.text
                            font.family: Core.fontMono; font.pixelSize: 11
                        }
                    }
                }
                Text {
                    width: col.width
                    topPadding: 10
                    leftPadding: 10
                    wrapMode: Text.Wrap
                    text: Core.tr("ui.fm_opz_tema")
                    color: Core.c.dim_text
                    font.family: Core.fontMono; font.pixelSize: 11
                }
            }
        }
    }
}
