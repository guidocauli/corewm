// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Spazi di lavoro: il nido (tasto centrale, gesture), e per
// ognuno dei sette spazi nome, disposizione e monitor.
import QtQuick
import Quickshell

Flickable {
    id: imp
    contentHeight: col.implicitHeight
    clip: true

    readonly property var monitor: {
        const l = [{ id: "", testo: "ui.spazio_qualsiasi" }]
        for (let i = 0; i < Quickshell.screens.length; i++)
            l.push({ id: Quickshell.screens[i].name, testo: Quickshell.screens[i].name })
        return l
    }

    Column {
        id: col
        width: parent.width
        spacing: 14

        Titoletto { width: col.width; testo: "ui.spazi_nido" }
        Text {
            width: col.width; wrapMode: Text.Wrap
            text: Core.tr("ui.spazi_nido_aiuto")
            color: Core.c.testoTenue
            font.family: Core.fontTitoli; font.pixelSize: 11
        }
        Scelta {
            width: col.width
            chiave: "spazi.tasto_centrale"; etichetta: "ui.spazi_tasto"; aiuto: "ui.spazi_tasto_aiuto"; predefinito: "sempre"
            valori: [{ id: "sempre", testo: "ui.spazi_tasto_sempre" }, { id: "sfondo", testo: "ui.spazi_tasto_sfondo" },
                     { id: "super", testo: "ui.spazi_tasto_super" }, { id: "spento", testo: "ui.disattivo" }]
        }
        Scelta {
            width: col.width
            chiave: "input.touchpad_gesti"; etichetta: "ui.input_gesti"; aiuto: "ui.input_gesti_aiuto"; predefinito: "true"
            valori: [{ id: "true", testo: "ui.attivo" }, { id: "false", testo: "ui.disattivo" }]
        }

        Repeater {
            model: [1, 2, 3, 4, 5, 6, 7]
            Column {
                id: sp
                required property int modelData
                width: col.width
                spacing: 8
                Row {
                    spacing: 10
                    topPadding: 8
                    Hex {
                        width: 22; height: 19
                        anchors.verticalCenter: parent.verticalCenter
                        riempimento: Core.spazioAttivo() === sp.modelData ? Core.c.accento : Core.c.pannello
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Core.tr("ui.spazio", sp.modelData).toUpperCase()
                        color: Core.c.accento
                        font.family: Core.fontTitoli; font.pixelSize: 14; font.weight: Font.Bold; font.letterSpacing: 2
                    }
                }
                CampoConfig { width: sp.width; chiave: "spazi." + sp.modelData + ".nome"; etichetta: Core.tr("ui.spazio_nome") }
                Scelta {
                    width: sp.width
                    chiave: "spazi." + sp.modelData + ".disposizione"; etichetta: "ui.spazio_disposizione"; predefinito: ""
                    valori: [{ id: "", testo: "ui.spazio_come_altri" }, { id: "colonne", testo: "ui.disposizione_colonne" }, { id: "pila", testo: "ui.disposizione_pila" }]
                }
                Scelta {
                    width: sp.width
                    chiave: "spazi." + sp.modelData + ".monitor"; etichetta: "ui.spazio_monitor"; predefinito: ""
                    valori: imp.monitor
                }
            }
        }
        Item { width: 1; height: 10 }
    }
}
