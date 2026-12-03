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

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.6) }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: o.chiudi(); onWheel: w => w.accepted = true }
    Item { id: tasti; Keys.onEscapePressed: o.chiudi() }

    Smussato {
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 680)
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
            anchors { fill: parent; topMargin: 56; leftMargin: 20; rightMargin: 20; bottomMargin: 16 }
            contentHeight: col.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: col
                width: parent.width
                spacing: 14
                readonly property var sino: [{ id: "true", text: "ui.attivo" }, { id: "false", text: "ui.disattivo" }]

                Titoletto { width: col.width; testo: "ui.fm_opz_vista" }
                Scelta { width: col.width; chiave: "file.view"; etichetta: "ui.fm_opz_vista_tipo"; predefinito: "list"
                    valori: [{ id: "icons", text: "ui.fm_vista_icons" }, { id: "list", text: "ui.fm_vista_list" }, { id: "compact", text: "ui.fm_vista_compact" }] }
                Scelta { width: col.width; chiave: "file.icons"; etichetta: "ui.fm_opz_icone"; predefinito: "32"
                    valori: ["16", "24", "32", "48", "64", "96", "128"].map(x => ({ id: x, text: x })) }
                Scelta { width: col.width; chiave: "file.dual"; etichetta: "ui.fm_opz_doppio"; aiuto: "ui.fm_opz_doppio_aiuto"; predefinito: "false"
                    valori: [{ id: "false", text: "ui.fm_singolo" }, { id: "true", text: "ui.fm_doppio" }] }
                Scelta { width: col.width; chiave: "file.sidebar"; etichetta: "ui.fm_opz_laterale"; predefinito: "true"; valori: col.sino }
                Scelta { width: col.width; chiave: "file.preview"; etichetta: "ui.fm_opz_anteprima"; predefinito: "false"; valori: col.sino }
                Scelta { width: col.width; chiave: "file.thumbnails"; etichetta: "ui.fm_opz_miniature"; aiuto: "ui.fm_opz_miniature_aiuto"; predefinito: "true"; valori: col.sino }

                Titoletto { width: col.width; testo: "ui.fm_opz_ordine" }
                Scelta { width: col.width; chiave: "file.order"; etichetta: "ui.fm_opz_ordina_per"; predefinito: "name"
                    valori: [{ id: "name", text: "ui.fm_col_name" }, { id: "size", text: "ui.fm_col_size" },
                             { id: "date", text: "ui.fm_col_date" }, { id: "type", text: "ui.fm_col_type" }] }
                Scelta { width: col.width; chiave: "file.descending"; etichetta: "ui.fm_opz_verso"; predefinito: "false"
                    valori: [{ id: "false", text: "ui.fm_crescente" }, { id: "true", text: "ui.fm_decrescente" }] }
                Scelta { width: col.width; chiave: "file.folders_first"; etichetta: "ui.fm_opz_cartelle_prima"; predefinito: "true"; valori: col.sino }
                Scelta { width: col.width; chiave: "file.hidden"; etichetta: "ui.fm_opz_nascosti"; predefinito: "false"; valori: col.sino }

                Titoletto { width: col.width; testo: "ui.fm_opz_colonne" }
                Repeater {
                    model: ["size", "type", "date", "permissions", "owner"]
                    Scelta {
                        required property string modelData
                        width: col.width
                        chiave: "file.col_" + modelData
                        etichetta: "ui.fm_col_" + modelData
                        predefinito: Core.serie["col_" + modelData]
                        valori: col.sino
                    }
                }
                Scelta { width: col.width; chiave: "file.data"; etichetta: "ui.fm_opz_data"; predefinito: "relative"
                    valori: [{ id: "relative", text: "ui.fm_data_relativa" }, { id: "full_date", text: "ui.fm_data_completa" }, { id: "iso", text: "ui.fm_data_iso" }] }
                Scelta { width: col.width; chiave: "file.sizes"; etichetta: "ui.fm_opz_dimensioni"; predefinito: "readable"
                    valori: [{ id: "readable", text: "ui.fm_dim_leggibili" }, { id: "byte", text: "ui.fm_dim_byte" }] }

                Titoletto { width: col.width; testo: "ui.fm_opz_comportamento" }
                Scelta { width: col.width; chiave: "file.click"; etichetta: "ui.fm_opz_clic"; predefinito: "double"
                    valori: [{ id: "single", text: "ui.fm_clic_singolo" }, { id: "double", text: "ui.fm_clic_doppio" }] }
                Scelta { width: col.width; chiave: "file.trash"; etichetta: "ui.fm_opz_cestino"; aiuto: "ui.fm_opz_cestino_aiuto"; predefinito: "true"; valori: col.sino }
                Scelta { width: col.width; chiave: "file.confirm"; etichetta: "ui.fm_opz_conferma"; predefinito: "true"; valori: col.sino }
                Text {
                    width: col.width
                    wrapMode: Text.Wrap
                    text: Core.tr("ui.fm_opz_tema")
                    color: Core.c.dim_text
                    font.family: Core.fontMono; font.pixelSize: 11
                }
                Text {
                    width: col.width
                    wrapMode: Text.Wrap
                    text: Core.tr("ui.fm_tasti")
                    color: Core.c.dim_text
                    font.family: Core.fontMono; font.pixelSize: 11
                    textFormat: Text.PlainText
                }
            }
        }
    }
}
