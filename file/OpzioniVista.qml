// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Opzioni di visualizzazione e comportamento (come le preferenze di Thunar),
// salvate in [file] di corewm.toml: valgono anche per le prossime finestre.
import QtQuick

Item {
    id: o
    property bool aperto: false
    visible: aperto
    z: 55
    function chiudi() { aperto = false }
    onApertoChanged: if (aperto) { tasti.forceActiveFocus(); Core.risincronizza() }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.fondo, 0.6) }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: o.chiudi(); onWheel: w => w.accepted = true }
    Item { id: tasti; Keys.onEscapePressed: o.chiudi() }

    Smussato {
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 680)
        height: parent.height - 40
        riempimento: Core.c.superficie
        linea: Core.alfa(Core.c.accento, 0.8)
        MouseArea { anchors.fill: parent; onWheel: w => w.accepted = false }
        Etichetta { x: 0; y: 14; testo: Core.tr("ui.fm_opzioni").toUpperCase(); dimensione: 13 }
        Pulsante {
            anchors { right: parent.right; top: parent.top; margins: 12 }
            implicitHeight: 30; dimensione: 11; accento: true
            testo: Core.tr("ui.chiudi")
            onPremuto: o.chiudi()
        }
        Flickable {
            anchors { fill: parent; topMargin: 56; leftMargin: 20; rightMargin: 20; bottomMargin: 16 }
            contentHeight: col.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: col
                width: parent.width
                spacing: 14
                readonly property var sino: [{ id: "true", testo: "ui.attivo" }, { id: "false", testo: "ui.disattivo" }]

                Titoletto { width: col.width; testo: "ui.fm_opz_vista" }
                Scelta { width: col.width; chiave: "file.vista"; etichetta: "ui.fm_opz_vista_tipo"; predefinito: "lista"
                    valori: [{ id: "icone", testo: "ui.fm_vista_icone" }, { id: "lista", testo: "ui.fm_vista_lista" }, { id: "compatta", testo: "ui.fm_vista_compatta" }] }
                Scelta { width: col.width; chiave: "file.icone"; etichetta: "ui.fm_opz_icone"; predefinito: "32"
                    valori: ["16", "24", "32", "48", "64", "96", "128"].map(x => ({ id: x, testo: x })) }
                Scelta { width: col.width; chiave: "file.doppio"; etichetta: "ui.fm_opz_doppio"; aiuto: "ui.fm_opz_doppio_aiuto"; predefinito: "false"
                    valori: [{ id: "false", testo: "ui.fm_singolo" }, { id: "true", testo: "ui.fm_doppio" }] }
                Scelta { width: col.width; chiave: "file.barra_laterale"; etichetta: "ui.fm_opz_laterale"; predefinito: "true"; valori: col.sino }
                Scelta { width: col.width; chiave: "file.anteprima"; etichetta: "ui.fm_opz_anteprima"; predefinito: "false"; valori: col.sino }
                Scelta { width: col.width; chiave: "file.miniature"; etichetta: "ui.fm_opz_miniature"; aiuto: "ui.fm_opz_miniature_aiuto"; predefinito: "true"; valori: col.sino }

                Titoletto { width: col.width; testo: "ui.fm_opz_ordine" }
                Scelta { width: col.width; chiave: "file.ordine"; etichetta: "ui.fm_opz_ordina_per"; predefinito: "nome"
                    valori: [{ id: "nome", testo: "ui.fm_col_nome" }, { id: "dimensione", testo: "ui.fm_col_dimensione" },
                             { id: "data", testo: "ui.fm_col_data" }, { id: "tipo", testo: "ui.fm_col_tipo" }] }
                Scelta { width: col.width; chiave: "file.decrescente"; etichetta: "ui.fm_opz_verso"; predefinito: "false"
                    valori: [{ id: "false", testo: "ui.fm_crescente" }, { id: "true", testo: "ui.fm_decrescente" }] }
                Scelta { width: col.width; chiave: "file.cartelle_prima"; etichetta: "ui.fm_opz_cartelle_prima"; predefinito: "true"; valori: col.sino }
                Scelta { width: col.width; chiave: "file.nascosti"; etichetta: "ui.fm_opz_nascosti"; predefinito: "false"; valori: col.sino }

                Titoletto { width: col.width; testo: "ui.fm_opz_colonne" }
                Repeater {
                    model: ["dimensione", "tipo", "data", "permessi", "proprietario"]
                    Scelta {
                        required property string modelData
                        width: col.width
                        chiave: "file.col_" + modelData
                        etichetta: "ui.fm_col_" + modelData
                        predefinito: Core.serie["col_" + modelData]
                        valori: col.sino
                    }
                }
                Scelta { width: col.width; chiave: "file.data"; etichetta: "ui.fm_opz_data"; predefinito: "relativa"
                    valori: [{ id: "relativa", testo: "ui.fm_data_relativa" }, { id: "completa", testo: "ui.fm_data_completa" }, { id: "iso", testo: "ui.fm_data_iso" }] }
                Scelta { width: col.width; chiave: "file.dimensioni"; etichetta: "ui.fm_opz_dimensioni"; predefinito: "leggibili"
                    valori: [{ id: "leggibili", testo: "ui.fm_dim_leggibili" }, { id: "byte", testo: "ui.fm_dim_byte" }] }

                Titoletto { width: col.width; testo: "ui.fm_opz_comportamento" }
                Scelta { width: col.width; chiave: "file.clic"; etichetta: "ui.fm_opz_clic"; predefinito: "doppio"
                    valori: [{ id: "singolo", testo: "ui.fm_clic_singolo" }, { id: "doppio", testo: "ui.fm_clic_doppio" }] }
                Scelta { width: col.width; chiave: "file.cestino"; etichetta: "ui.fm_opz_cestino"; aiuto: "ui.fm_opz_cestino_aiuto"; predefinito: "true"; valori: col.sino }
                Scelta { width: col.width; chiave: "file.conferma"; etichetta: "ui.fm_opz_conferma"; predefinito: "true"; valori: col.sino }
                Text {
                    width: col.width
                    wrapMode: Text.Wrap
                    text: Core.tr("ui.fm_opz_tema")
                    color: Core.c.testoTenue
                    font.family: Core.fontMono; font.pixelSize: 11
                }
                Text {
                    width: col.width
                    wrapMode: Text.Wrap
                    text: Core.tr("ui.fm_tasti")
                    color: Core.c.testoTenue
                    font.family: Core.fontMono; font.pixelSize: 11
                    textFormat: Text.PlainText
                }
            }
        }
    }
}
