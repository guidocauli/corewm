// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Una voce delle Impostazioni a pulsanti: etichetta, scelte, aiuto. La chiave
// può essere di una tabella ("input.mouse_mancino").
import QtQuick

Column {
    id: scelta
    property string chiave: ""
    property string etichetta: ""
    property string aiuto: ""
    property string predefinito: ""
    // [{ id: "…", testo: "chiave di testo o testo" }]
    property var valori: []
    readonly property string attuale: {
        const v = Core.valoreConfig(chiave)
        return (v === undefined || v === null || v === "") ? predefinito : String(v)
    }
    spacing: 5

    Text {
        visible: text !== ""
        text: Core.tr(scelta.etichetta)
        color: Core.c.testoTenue
        font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
    }
    Flow {
        width: scelta.width
        spacing: 8
        Repeater {
            model: scelta.valori
            Pulsante {
                required property var modelData
                testo: Core.tr(modelData.testo)
                accento: scelta.attuale === modelData.id
                onPremuto: Core.salvaConfig(scelta.chiave, modelData.id === scelta.predefinito && scelta.chiave.indexOf(".") > 0 ? "" : modelData.id)
            }
        }
    }
    Text {
        visible: text !== ""
        width: scelta.width
        wrapMode: Text.Wrap
        text: scelta.aiuto ? Core.tr(scelta.aiuto) : ""
        color: Core.c.testoTenue
        font.family: Core.fontTitoli; font.pixelSize: 11
    }
}
