// Inti — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Galleria dei temi: anteprima, schema, origine (di serie o proprio);
// applica, modifica nell'editor, esporta, elimina (solo i temi propri),
// importa da un file TOML.
import QtQuick

Item {
    id: pag
    // tema da esportare (barra in alto) e tema da eliminare (secondo clic)
    property string daEsportare: ""
    property string daEliminare: ""

    Column {
        id: testa
        width: parent.width
        spacing: 10
        Row {
            width: parent.width
            spacing: 10
            Titoletto { width: parent.width - importa.width - 10; testo: "ui.in_temi_titolo" }
            Pulsante {
                id: importa
                implicitHeight: Core.alto(30); dimensione: 12
                testo: Core.tr("ui.in_importa")
                onPremuto: scelta.apri("~", Core.tr("ui.in_importa_titolo"), p => Core.importaTema(p), n => /\.toml$/i.test(n))
            }
        }
        Text {
            width: parent.width
            wrapMode: Text.WordWrap
            text: Core.tr("ui.in_temi_aiuto")
            color: Core.c.dim_text
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        }
        // esportazione: percorso modificabile
        Grid {
            columns: pag.width < 560 ? 1 : 3
            verticalItemAlignment: Grid.AlignBottom
            visible: pag.daEsportare !== ""
            spacing: 8
            CampoPercorso {
                id: percorso
                width: pag.width < 560 ? pag.width : Math.min(pag.width - 220, 620)
                modo: "destinazione"
                nomeDefault: pag.daEsportare + ".toml"
                etichetta: Core.tr("ui.in_esporta_in", Core.nomeTema(pag.daEsportare))
                onInvio: esporta.premuto()
            }
            Pulsante {
                id: esporta
                implicitHeight: Core.alto(34); dimensione: 12
                accento: true
                testo: Core.tr("ui.in_esporta")
                onPremuto: percorso.seLibero(() => { Core.esportaTema(pag.daEsportare, percorso.testo); pag.daEsportare = "" })
            }
            Pulsante {
                implicitHeight: Core.alto(34); dimensione: 12
                testo: Core.tr("ui.in_annulla")
                onPremuto: pag.daEsportare = ""
            }
        }
    }

    Flickable {
        BarraScorrimento {}
        id: scorri
        anchors { left: parent.left; right: parent.right; top: testa.bottom; topMargin: 14; bottom: parent.bottom }
        contentHeight: griglia.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Flow {
            id: griglia
            width: scorri.width
            spacing: 14
            Repeater {
                model: Core.temi
                Smussato {
                    id: scheda
                    required property var modelData
                    readonly property bool attivo: Core.attivo === modelData.name
                    width: Math.min(276, scorri.width); height: 254
                    riempimento: Core.c.surface
                    linea: attivo ? Core.c.accent : Core.c.inactive_line
                    Anteprima {
                        // dentro gli angoli smussati della scheda
                        readonly property real margine: Math.max(10, Math.round(Core.forme.bevel * 0.7))
                        x: margine; y: Math.min(margine, 16)
                        width: parent.width - 2 * margine; height: 152 - y
                        compatta: true
                        t: scheda.modelData
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onDoubleClicked: Core.applicaTema(scheda.modelData.name)
                        }
                    }
                    Column {
                        x: 12; y: 160
                        width: parent.width - 24
                        spacing: 4
                        Testo {
                            width: parent.width
                            elide: Text.ElideRight
                            text: scheda.modelData.title || scheda.modelData.name
                            color: scheda.attivo ? Core.c.accent : Core.c.text
                            font.family: Core.car(15, "titles"); font.pixelSize: Core.px(15, "titles"); font.hintingPreference: Core.nitido(15, "titles"); font.letterSpacing: Core.passo(15, "titles"); font.weight: Font.Bold
                        }
                        Testo {
                            width: parent.width
                            elide: Text.ElideRight
                            text: [scheda.modelData.name,
                                   Core.tr(scheda.modelData.scheme === "light" ? "ui.in_chiaro" : "ui.in_scuro"),
                                   Core.tr(scheda.modelData.user ? (scheda.modelData.builtin ? "ui.in_proprio_sopra" : "ui.in_proprio") : "ui.in_di_serie"),
                                   scheda.attivo ? Core.tr("ui.in_attivo_ora") : ""].filter(x => x).join(" · ")
                            color: Core.c.dim_text
                            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                        }
                    }
                    Flow {
                        x: 12; y: 208
                        width: parent.width - 24
                        spacing: 6
                        Pulsante {
                            visible: !scheda.attivo
                            implicitHeight: Core.alto(28); dimensione: 11
                            accento: true
                            testo: Core.tr("ui.in_applica")
                            onPremuto: Core.applicaTema(scheda.modelData.name)
                        }
                        Pulsante {
                            implicitHeight: Core.alto(28); dimensione: 11
                            testo: Core.tr("ui.in_modifica")
                            onPremuto: Core.apriNellEditor(scheda.modelData.name)
                        }
                        Pulsante {
                            implicitHeight: Core.alto(28); dimensione: 11
                            testo: Core.tr("ui.in_esporta")
                            onPremuto: { pag.daEsportare = scheda.modelData.name; percorso.testo = "~/" + scheda.modelData.name + ".toml" }
                        }
                        Pulsante {
                            visible: scheda.modelData.user
                            implicitHeight: Core.alto(28); dimensione: 11
                            colore: Core.c.critical
                            accento: pag.daEliminare === scheda.modelData.name
                            testo: Core.tr(pag.daEliminare === scheda.modelData.name ? "ui.in_conferma" : "ui.in_elimina")
                            onPremuto: {
                                if (pag.daEliminare === scheda.modelData.name) { pag.daEliminare = ""; Core.eliminaTema(scheda.modelData.name) }
                                else { pag.daEliminare = scheda.modelData.name; annullaElimina.restart() }
                            }
                        }
                    }
                }
            }
        }
    }
    // la conferma dell'eliminazione scade
    Timer { id: annullaElimina; interval: 4000; onTriggered: pag.daEliminare = "" }

    SceltaFile { id: scelta }
}
