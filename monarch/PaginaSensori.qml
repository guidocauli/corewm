// Monarch — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Sensori: temperature, ventole e altre letture hwmon per chip; batterie;
// GPU.
import QtQuick

Flickable {
    BarraScorrimento {}
    id: pag
    contentHeight: col.height + 20
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    readonly property var s: Core.sys
    readonly property var chip: {
        const m = {}
        for (const x of (s ? s.sensors : [])) (m[x.chip] = m[x.chip] || []).push(x)
        return Object.keys(m).sort().map(k => ({ nome: k, voci: m[k] }))
    }
    function unita(k) { return k === "temp" ? "°C" : k === "fan" ? " rpm" : k === "power" ? " W" : k === "in" ? " V" : k === "curr" ? " A" : "" }
    Column {
        id: col
        width: pag.width
        spacing: 12
        Testo {
            visible: !!pag.s && pag.chip.length === 0 && pag.s.batteries.length === 0 && pag.s.gpus.length === 0
            text: Core.tr("ui.mo_nessun_sensore")
            color: Core.c.dim_text
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        }
        Repeater {
            model: pag.chip
            Column {
                id: ch
                required property var modelData
                width: col.width
                spacing: 6
                Titoletto { width: parent.width; testo: ch.modelData.nome }
                Flow {
                    width: parent.width
                    spacing: 16
                    Repeater {
                        model: ch.modelData.voci
                        BarraUso {
                            required property var modelData
                            width: (col.width - 32) / 3
                            etichetta: modelData.label
                            testo: (modelData.kind === "temp" ? modelData.value.toFixed(1) : Math.round(modelData.value * 100) / 100) + pag.unita(modelData.kind)
                                   + (modelData.crit ? "  ·  crit " + Math.round(modelData.crit) : modelData.max ? "  ·  max " + Math.round(modelData.max) : "")
                            // temperature: rispetto al critico (o 100 °C); ventole: senza barra piena
                            valore: modelData.kind === "temp" ? 100 * modelData.value / (modelData.crit || modelData.max || 100)
                                  : modelData.max ? 100 * modelData.value / modelData.max : 0
                        }
                    }
                }
            }
        }
        Titoletto { visible: !!pag.s && pag.s.batteries.length > 0; width: parent.width; testo: "ui.mo_batterie" }
        Repeater {
            model: pag.s ? pag.s.batteries : []
            BarraUso {
                required property var modelData
                width: col.width / 2
                etichetta: modelData.name + "  ·  " + modelData.status
                valore: modelData.capacity
                colore: modelData.capacity < 15 ? Core.c.critical : Core.c.accent
                testo: modelData.capacity + "%" + (modelData.power_w ? "  ·  " + modelData.power_w.toFixed(1) + " W" : "")
            }
        }
        Titoletto { visible: !!pag.s && pag.s.gpus.length > 0; width: parent.width; testo: "ui.mo_gpu" }
        Repeater {
            model: pag.s ? pag.s.gpus : []
            BarraUso {
                required property var modelData
                width: col.width / 2
                etichetta: modelData.name + (modelData.temp ? "  ·  " + Math.round(modelData.temp) + "°C" : "")
                valore: modelData.busy
                testo: Core.percento(modelData.busy) + (modelData.mem_total ? "  ·  " + Core.misura(modelData.mem_used) + " / " + Core.misura(modelData.mem_total) : "")
            }
        }
    }
}
