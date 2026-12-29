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
    // il valore 0 vuol dire "non impostato"
    property bool zeroVuoto: false
    readonly property string attuale: {
        const v = Core.valoreConfig(chiave)
        return (v === undefined || v === null || v === "" || (zeroVuoto && Number(v) === 0)) ? predefinito : String(v)
    }
    spacing: 5

    Text {
        visible: text !== ""
        text: Core.tr(scelta.etichetta).toUpperCase()
        color: Core.c.dim_text
        font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
    }
    Flow {
        width: scelta.width
        spacing: 8
        Repeater {
            model: scelta.valori
            Pulsante {
                required property var modelData
                testo: Core.tr(modelData.text)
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
        color: Core.c.dim_text
        font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
    }
}
