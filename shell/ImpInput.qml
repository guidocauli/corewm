// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Tastiera e mouse: mappa e ripetizione della tastiera,
// mouse e touchpad ([input] di corewm.toml, applicati subito da ION).
import QtQuick

Flickable {
    BarraScorrimento { fuori: 8 }
    onContentYChanged: Core.segnaScorrimento()
    id: imp
    contentHeight: col.implicitHeight
    clip: true

    readonly property var siNo: [{ id: "true", text: "ui.attivo" }, { id: "false", text: "ui.disattivo" }]
    readonly property var profili: [{ id: "adaptive", text: "ui.profilo_adattivo" }, { id: "flat", text: "ui.profilo_piatto" }]

    Column {
        id: col
        width: parent.width
        spacing: 14

        Scheda {
            nome: "keyboard"
            CampoConfig { width: col.width; chiave: "input.keyboard_layout"; etichetta: Core.tr("ui.input_layout"); aiuto: Core.tr("ui.input_layout_aiuto") }
            CampoConfig { width: col.width; chiave: "input.keyboard_variant"; etichetta: Core.tr("ui.input_variante"); aiuto: Core.tr("ui.input_variante_aiuto") }
            CampoConfig { width: col.width; chiave: "input.keyboard_options"; etichetta: Core.tr("ui.input_opzioni"); aiuto: Core.tr("ui.input_opzioni_aiuto") }
            Cursore {
                width: col.width
                chiave: "input.keyboard_delay"; etichetta: "ui.input_ritardo"; predefinito: "300"
                minimo: 100; massimo: 1000; passo: 10; unita: " ms"
            }
            Cursore {
                width: col.width
                chiave: "input.keyboard_rate"; etichetta: "ui.input_velocita_tasti"; predefinito: "30"
                minimo: 5; massimo: 100; passo: 1; unita: "/s"
            }

        }
        Scheda {
            nome: "mouse"
            Cursore { width: col.width; chiave: "input.mouse_speed"; etichetta: "ui.input_velocita"; predefinito: "0"; minimo: -1; massimo: 1; passo: 0.05; decimali: 2 }
            Scelta { width: col.width; chiave: "input.mouse_profile"; etichetta: "ui.input_profilo"; aiuto: "ui.input_profilo_aiuto"; predefinito: "adaptive"; valori: imp.profili }
            Scelta { width: col.width; chiave: "input.mouse_natural"; etichetta: "ui.input_naturale"; predefinito: "false"; valori: imp.siNo }
            Scelta { width: col.width; chiave: "input.mouse_left_handed"; etichetta: "ui.input_mancino"; predefinito: "false"; valori: imp.siNo }

        }
        Scheda {
            nome: "touchpad"
            Scelta { width: col.width; chiave: "input.touchpad_tap"; etichetta: "ui.input_tocco"; predefinito: "true"; valori: imp.siNo }
            Scelta { width: col.width; chiave: "input.touchpad_natural"; etichetta: "ui.input_naturale"; predefinito: "false"; valori: imp.siNo }
            Cursore { width: col.width; chiave: "input.touchpad_speed"; etichetta: "ui.input_velocita"; predefinito: "0"; minimo: -1; massimo: 1; passo: 0.05; decimali: 2 }
            Scelta { width: col.width; chiave: "input.touchpad_profile"; etichetta: "ui.input_profilo"; predefinito: "adaptive"; valori: imp.profili }
            Scelta { width: col.width; chiave: "input.touchpad_dwt"; etichetta: "ui.input_dwt"; aiuto: "ui.input_dwt_aiuto"; predefinito: "true"; valori: imp.siNo }
            Scelta { width: col.width; chiave: "input.touchpad_off_with_mouse"; etichetta: "ui.input_mouse_esterno"; aiuto: "ui.input_mouse_esterno_aiuto"; predefinito: "false"; valori: imp.siNo }
            Scelta {
                width: col.width
                chiave: "input.touchpad_click"; etichetta: "ui.input_clic"; aiuto: "ui.input_clic_aiuto"; predefinito: "areas"
                valori: [{ id: "areas", text: "ui.clic_aree" }, { id: "fingers", text: "ui.clic_dita" }]
            }
            Scelta { width: col.width; chiave: "input.touchpad_drag"; etichetta: "ui.input_trascina"; predefinito: "true"; valori: imp.siNo }
            Scelta {
                width: col.width
                chiave: "input.touchpad_scroll"; etichetta: "ui.input_scorrimento"; aiuto: "ui.input_scorrimento_aiuto"; predefinito: "fingers"
                valori: [{ id: "fingers", text: "ui.scorrimento_dita" }, { id: "edge", text: "ui.scorrimento_bordo" }]
            }
            Scelta { width: col.width; chiave: "input.touchpad_left_handed"; etichetta: "ui.input_mancino"; predefinito: "false"; valori: imp.siNo }
            Scelta { width: col.width; chiave: "input.touchpad_gestures"; etichetta: "ui.input_gesti"; aiuto: "ui.input_gesti_aiuto"; predefinito: "true"; valori: imp.siNo }
        }
        Item { width: 1; height: 10 }
    }
}
