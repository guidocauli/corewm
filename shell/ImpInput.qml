// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Tastiera e mouse: mappa e ripetizione della tastiera,
// mouse e touchpad ([input] di corewm.toml, applicati subito da ION).
import QtQuick

Flickable {
    onContentYChanged: Core.segnaScorrimento()
    id: imp
    contentHeight: col.implicitHeight
    clip: true

    readonly property var siNo: [{ id: "true", testo: "ui.attivo" }, { id: "false", testo: "ui.disattivo" }]
    readonly property var profili: [{ id: "adattivo", testo: "ui.profilo_adattivo" }, { id: "piatto", testo: "ui.profilo_piatto" }]

    Column {
        id: col
        width: parent.width
        spacing: 14

        Titoletto { width: col.width; testo: "ui.input_tastiera" }
        CampoConfig { width: col.width; chiave: "input.tastiera_layout"; etichetta: Core.tr("ui.input_layout"); aiuto: Core.tr("ui.input_layout_aiuto") }
        CampoConfig { width: col.width; chiave: "input.tastiera_variante"; etichetta: Core.tr("ui.input_variante"); aiuto: Core.tr("ui.input_variante_aiuto") }
        CampoConfig { width: col.width; chiave: "input.tastiera_opzioni"; etichetta: Core.tr("ui.input_opzioni"); aiuto: Core.tr("ui.input_opzioni_aiuto") }
        Cursore {
            width: col.width
            chiave: "input.tastiera_ritardo"; etichetta: "ui.input_ritardo"; predefinito: "300"
            minimo: 100; massimo: 1000; passo: 10; unita: " ms"
        }
        Cursore {
            width: col.width
            chiave: "input.tastiera_velocita"; etichetta: "ui.input_velocita_tasti"; predefinito: "30"
            minimo: 5; massimo: 100; passo: 1; unita: "/s"
        }

        Titoletto { width: col.width; testo: "ui.input_mouse" }
        Cursore { width: col.width; chiave: "input.mouse_velocita"; etichetta: "ui.input_velocita"; predefinito: "0"; minimo: -1; massimo: 1; passo: 0.05; decimali: 2 }
        Scelta { width: col.width; chiave: "input.mouse_profilo"; etichetta: "ui.input_profilo"; aiuto: "ui.input_profilo_aiuto"; predefinito: "adattivo"; valori: imp.profili }
        Scelta { width: col.width; chiave: "input.mouse_naturale"; etichetta: "ui.input_naturale"; predefinito: "false"; valori: imp.siNo }
        Scelta { width: col.width; chiave: "input.mouse_mancino"; etichetta: "ui.input_mancino"; predefinito: "false"; valori: imp.siNo }

        Titoletto { width: col.width; testo: "ui.input_touchpad" }
        Scelta { width: col.width; chiave: "input.touchpad_tocco"; etichetta: "ui.input_tocco"; predefinito: "true"; valori: imp.siNo }
        Scelta { width: col.width; chiave: "input.touchpad_naturale"; etichetta: "ui.input_naturale"; predefinito: "false"; valori: imp.siNo }
        Cursore { width: col.width; chiave: "input.touchpad_velocita"; etichetta: "ui.input_velocita"; predefinito: "0"; minimo: -1; massimo: 1; passo: 0.05; decimali: 2 }
        Scelta { width: col.width; chiave: "input.touchpad_profilo"; etichetta: "ui.input_profilo"; predefinito: "adattivo"; valori: imp.profili }
        Scelta { width: col.width; chiave: "input.touchpad_dwt"; etichetta: "ui.input_dwt"; predefinito: "true"; valori: imp.siNo }
        Scelta {
            width: col.width
            chiave: "input.touchpad_clic"; etichetta: "ui.input_clic"; aiuto: "ui.input_clic_aiuto"; predefinito: "aree"
            valori: [{ id: "aree", testo: "ui.clic_aree" }, { id: "dita", testo: "ui.clic_dita" }]
        }
        Scelta { width: col.width; chiave: "input.touchpad_trascina"; etichetta: "ui.input_trascina"; predefinito: "true"; valori: imp.siNo }
        Scelta {
            width: col.width
            chiave: "input.touchpad_scorrimento"; etichetta: "ui.input_scorrimento"; predefinito: "dita"
            valori: [{ id: "dita", testo: "ui.scorrimento_dita" }, { id: "bordo", testo: "ui.scorrimento_bordo" }]
        }
        Scelta { width: col.width; chiave: "input.touchpad_mancino"; etichetta: "ui.input_mancino"; predefinito: "false"; valori: imp.siNo }
        Scelta { width: col.width; chiave: "input.touchpad_gesti"; etichetta: "ui.input_gesti"; aiuto: "ui.input_gesti_aiuto"; predefinito: "true"; valori: imp.siNo }
        Item { width: 1; height: 10 }
    }
}
