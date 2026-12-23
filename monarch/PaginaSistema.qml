// Monarch — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Sistema: CPU (totale e per core), memoria e swap, rete, dischi, file
// system, carico; grafici degli ultimi due minuti.
import QtQuick

Flickable {
    BarraScorrimento {}
    id: pag
    contentHeight: col.height + 20
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    readonly property var s: Core.sys
    readonly property real largo: width > 900 ? (width - 16) / 2 : width

    Column {
        id: col
        width: pag.width
        spacing: 14
        Testo {
            visible: !pag.s
            width: parent.width; wrapMode: Text.Wrap
            text: Core.erroreSys ? Core.erroreSys : Core.host ? Core.tr("ui.mo_host_connessione", Core.host) : Core.tr("ui.mo_in_lettura")
            color: Core.erroreSys ? Core.c.critical : Core.c.dim_text
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        }
        Pulsante { visible: !pag.s && Core.erroreSys !== ""; implicitHeight: Core.alto(30); dimensione: 12; testo: Core.tr("ui.mo_host_riprova"); onPremuto: Core.riprovaHost() }
        Flow {
            visible: !!pag.s
            width: pag.width
            spacing: 16
            // --- CPU ---
            Column {
                width: pag.largo
                spacing: 6
                Item {
                    width: parent.width; height: tCpu.height
                    Titoletto { id: tCpu; width: parent.width; testo: "ui.mo_cpu" }
                    Collegamento { visible: parent.width > width + 130; anchors { right: parent.right; top: parent.top; topMargin: 8 } testo: Core.tr("ui.mo_link_processi_cpu"); onPremuto: Core.naviga("processes", null, { ordine: "cpu" }) }
                }
                Testo {
                    width: parent.width; elide: Text.ElideRight
                    text: pag.s ? Core.percento(pag.s.cpu.total) + " · " + pag.s.cpu.model + " · " + Core.tr("ui.mo_carico", pag.s.load.map(x => x.toFixed(2)).join("  ")) : ""
                    color: Core.c.text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
                Grafico { width: parent.width; height: 120; valori: Core.storiaCpu; massimo: 100 }
                Flow {
                    width: parent.width
                    spacing: 6
                    Repeater {
                        model: pag.s ? pag.s.cpu.cores : []
                        Item {
                            id: nucleo
                            required property var modelData
                            required property int index
                            width: pag.s && pag.s.cpu.cores.length > 16 ? 56 : 92; height: Core.alto(40)
                            Grafico { anchors.fill: parent; valori: Core.storiaCore[nucleo.index] || []; massimo: 100; colore: Core.coloreUso(nucleo.modelData) }
                            Testo {
                                x: 4; y: 2
                                text: nucleo.index + " · " + Math.round(nucleo.modelData) + "%"
                                color: Core.c.text
                                font.family: Core.car(9, "text"); font.pixelSize: Core.px(9, "text"); font.hintingPreference: Core.nitido(9, "text"); font.letterSpacing: Core.passo(9, "text")
                            }
                        }
                    }
                }
            }
            // --- memoria ---
            Column {
                width: pag.largo
                spacing: 6
                Item {
                    width: parent.width; height: tMem.height
                    Titoletto { id: tMem; width: parent.width; testo: "ui.mo_memoria" }
                    Collegamento { visible: parent.width > width + 130; anchors { right: parent.right; top: parent.top; topMargin: 8 } testo: Core.tr("ui.mo_link_processi_mem"); onPremuto: Core.naviga("processes", null, { ordine: "rss" }) }
                }
                Testo {
                    width: parent.width; elide: Text.ElideRight
                    text: pag.s ? Core.tr("ui.mo_memoria_uso", Core.misura(pag.s.memory.used), Core.misura(pag.s.memory.total), Core.misura(pag.s.memory.cached)) : ""
                    color: Core.c.text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
                Grafico { width: parent.width; height: 120; valori: Core.storiaMem; massimo: 100; colore: Core.c.critical }
                BarraUso {
                    width: parent.width
                    etichetta: Core.tr("ui.mo_ram")
                    valore: pag.s && pag.s.memory.total ? 100 * pag.s.memory.used / pag.s.memory.total : 0
                    testo: pag.s ? Core.misura(pag.s.memory.used) + " / " + Core.misura(pag.s.memory.total) : ""
                }
                BarraUso {
                    width: parent.width
                    visible: !!pag.s && pag.s.memory.swap_total > 0
                    etichetta: Core.tr("ui.mo_swap")
                    valore: pag.s && pag.s.memory.swap_total ? 100 * pag.s.memory.swap_used / pag.s.memory.swap_total : 0
                    testo: pag.s ? Core.misura(pag.s.memory.swap_used) + " / " + Core.misura(pag.s.memory.swap_total) : ""
                }
                Testo {
                    text: pag.s ? Core.tr("ui.mo_processi_n", pag.s.processes_total, pag.s.threads_total) : ""
                    color: Core.c.dim_text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
            }
        }
        Flow {
            visible: !!pag.s
            width: pag.width
            spacing: 16
            // --- rete ---
            Column {
                width: pag.largo
                spacing: 6
                Titoletto { width: parent.width; testo: "ui.mo_rete" }
                Testo {
                    width: parent.width; elide: Text.ElideRight
                    text: Core.tr("ui.mo_rete_uso", Core.velocita(Core.storiaRx[Core.storiaRx.length - 1] || 0), Core.velocita(Core.storiaTx[Core.storiaTx.length - 1] || 0))
                    color: Core.c.text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
                Grafico { width: parent.width; height: 100; valori: Core.storiaRx; valori2: Core.storiaTx }
                Repeater {
                    model: pag.s ? pag.s.net : []
                    Row {
                        required property var modelData
                        readonly property real c: (pag.largo - 30) / 4
                        spacing: 10
                        Testo { width: c; elide: Text.ElideRight; text: (modelData.up ? "● " : "○ ") + modelData.name; color: modelData.up ? Core.c.accent : Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text") }
                        Testo { width: c; elide: Text.ElideRight; text: "↓ " + Core.velocita(modelData.rx_rate); color: Core.c.text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text") }
                        Testo { width: c; elide: Text.ElideRight; text: "↑ " + Core.velocita(modelData.tx_rate); color: Core.c.critical; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text") }
                        Testo { width: c; elide: Text.ElideRight; text: Core.misura(modelData.rx_total) + " / " + Core.misura(modelData.tx_total); color: Core.c.dim_text; font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text") }
                    }
                }
            }
            // --- dischi ---
            Column {
                width: pag.largo
                spacing: 6
                Titoletto { width: parent.width; testo: "ui.mo_dischi" }
                Testo {
                    width: parent.width; elide: Text.ElideRight
                    text: Core.tr("ui.mo_dischi_uso", Core.velocita(Core.storiaLetti[Core.storiaLetti.length - 1] || 0), Core.velocita(Core.storiaScritti[Core.storiaScritti.length - 1] || 0))
                    color: Core.c.text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
                Grafico { width: parent.width; height: 100; valori: Core.storiaLetti; valori2: Core.storiaScritti }
                Repeater {
                    model: pag.s ? pag.s.disks : []
                    Row {
                        required property var modelData
                        readonly property real c: (pag.largo - 30) / 4
                        spacing: 10
                        Testo { width: c; elide: Text.ElideRight; text: modelData.name; color: Core.c.accent; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text") }
                        Testo { width: c; elide: Text.ElideRight; text: "R " + Core.velocita(modelData.read_rate); color: Core.c.text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text") }
                        Testo { width: c; elide: Text.ElideRight; text: "W " + Core.velocita(modelData.write_rate); color: Core.c.critical; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text") }
                        Testo { width: c; elide: Text.ElideRight; text: Core.tr("ui.mo_occupato", Core.percento(modelData.busy)); color: Core.c.dim_text; font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text") }
                    }
                }
            }
        }
        // --- file system ---
        Item {
            visible: !!pag.s
            width: parent.width; height: tFs.height
            Titoletto { id: tFs; width: parent.width; testo: "ui.mo_filesystem" }
            Collegamento { visible: !Core.host && parent.width > width + 130; anchors { right: parent.right; top: parent.top; topMargin: 8 } testo: Core.tr("ui.mo_link_spazio"); onPremuto: Core.naviga("system", { spazio: "" }, null) }
        }
        Flow {
            visible: !!pag.s
            width: parent.width
            spacing: 16
            Repeater {
                model: pag.s ? pag.s.filesystems : []
                // un clic analizza lo spazio occupato del file system
                BarraUso {
                    id: fs
                    required property var modelData
                    width: pag.largo
                    etichetta: modelData.mount + "  ·  " + modelData.device + "  ·  " + modelData.type
                    valore: modelData.total ? 100 * modelData.used / modelData.total : 0
                    testo: (areaFs.containsMouse ? Core.tr("ui.mo_du_analizza") + " ›  " : "") + Core.misura(modelData.used) + " / " + Core.misura(modelData.total)
                    MouseArea {
                        id: areaFs
                        enabled: !Core.host        // l'analisi è solo di questa macchina
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Core.naviga("system", { spazio: fs.modelData.mount }, null)
                    }
                }
            }
        }
        // --- GPU ---
        Titoletto { visible: !!pag.s && pag.s.gpus.length > 0; width: parent.width; testo: "ui.mo_gpu" }
        Repeater {
            model: pag.s ? pag.s.gpus : []
            BarraUso {
                required property var modelData
                width: pag.largo
                etichetta: modelData.name + (modelData.temp ? "  ·  " + Math.round(modelData.temp) + "°C" : "")
                valore: modelData.busy
                testo: Core.percento(modelData.busy) + (modelData.mem_total ? "  ·  " + Core.misura(modelData.mem_used) + " / " + Core.misura(modelData.mem_total) : "")
            }
        }
    }
}
