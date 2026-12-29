// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Spazi di lavoro: il nido (tasto centrale, gesture), e per
// ognuno dei sette spazi nome, disposizione e monitor.
import QtQuick
import Quickshell

Flickable {
    BarraScorrimento { fuori: 8 }
    onContentYChanged: Core.segnaScorrimento()
    id: imp
    contentHeight: col.implicitHeight
    clip: true

    readonly property var monitor: {
        const l = [{ id: "", text: "ui.spazio_qualsiasi" }]
        for (let i = 0; i < Quickshell.screens.length; i++)
            l.push({ id: Quickshell.screens[i].name, text: Quickshell.screens[i].name })
        return l
    }

    Column {
        id: col
        // larghezze delle colonne della tabella
        readonly property real cSpazio: 92
        readonly property real cFinestre: 70
        readonly property real cVai: 60
        readonly property real cResto: (col.width - cSpazio - cFinestre - cVai - 3 * 8) / 3 - 8
        width: parent.width
        spacing: 14

        Scheda {
            nome: "spaces"
            // --- i sette spazi, in tabella ---
            Text {
                width: col.width; wrapMode: Text.Wrap
                text: Core.tr("ui.spazi_tabella_aiuto")
                color: Core.c.dim_text
                font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
            }
            Row {
                spacing: 8
                Repeater {
                    model: [[col.cSpazio, "ui.spazio_colonna"], [col.cResto, "ui.spazio_nome"], [col.cResto, "ui.spazio_disposizione"],
                            [col.cResto, "ui.spazio_monitor"], [col.cFinestre, "ui.spazio_finestre"]]
                    Text {
                        required property var modelData
                        width: modelData[0]
                        text: Core.tr(modelData[1]).toUpperCase()
                        color: Core.c.dim_text
                        font.family: Core.car(10, "titles"); font.pixelSize: Core.px(10, "titles"); font.hintingPreference: Core.nitido(10, "titles"); font.letterSpacing: Core.passo(10, "titles", "", 2)
                    }
                }
            }
            Rectangle { width: col.width; height: 1; color: Core.alfa(Core.c.accent, 0.4) }
            Column {
            width: col.width
            Repeater {
                model: [1, 2, 3, 4, 5, 6, 7]
                Rectangle {
                    id: sp
                    required property int modelData
                    required property int index
                    readonly property bool attivo: Core.spazioAttivo() === modelData
                    readonly property var dati: { void Core.giroSpazi; return Core.spazi.find(x => x.number === sp.modelData) || null }
                    width: col.width
                    height: riga.height + 10
                    color: attivo ? Core.alfa(Core.c.accent, 0.08) : (index % 2 ? Core.alfa(Core.c.text, 0.03) : "transparent")
                    Row {
                        id: riga
                        y: 5
                        spacing: 8
                        // numero ed esagono
                        Row {
                            width: col.cSpazio; height: Core.alto(34)
                            spacing: 8
                            Hex {
                                width: 22; height: 19
                                anchors.verticalCenter: parent.verticalCenter
                                riempimento: sp.attivo ? Core.c.accent : Core.c.panel
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: String(sp.modelData)
                                color: sp.attivo ? Core.c.accent : Core.c.text
                                font.family: Core.car(16, "titles"); font.pixelSize: Core.px(16, "titles"); font.hintingPreference: Core.nitido(16, "titles"); font.letterSpacing: Core.passo(16, "titles"); font.weight: Font.Bold
                            }
                        }
                        // nome: si salva con Invio o lasciando il campo
                        Smussato {
                            id: campoNome
                            width: col.cResto; height: Core.alto(34)
                            smusso: 6
                            riempimento: Core.c.surface
                            linea: nome.activeFocus ? Core.c.accent : Core.c.inactive_line
                            readonly property string salvato: { const v = Core.valoreConfig("workspaces." + sp.modelData + ".name"); return v ? String(v) : "" }
                            function salva() {
                                const t = nome.text.trim()
                                if (t !== salvato) Core.salvaConfig("workspaces." + sp.modelData + ".name", t)
                            }
                            TextInput {
                                id: nome
                                anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                                verticalAlignment: TextInput.AlignVCenter
                                text: campoNome.salvato
                                color: Core.c.text
                                selectionColor: Core.alfa(Core.c.accent, 0.4)
                                font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                                selectByMouse: true
                                clip: true
                                Keys.onReturnPressed: { campoNome.salva(); focus = false }
                                Keys.onEnterPressed: { campoNome.salva(); focus = false }
                                Keys.onEscapePressed: { text = campoNome.salvato; focus = false }
                                onActiveFocusChanged: if (!activeFocus) campoNome.salva()
                                Text {
                                    visible: !parent.text && !parent.activeFocus
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Core.tr("ui.spazio", sp.modelData)
                                    color: Core.c.dim_text
                                    font: parent.font
                                }
                            }
                        }
                        Tendina {
                            width: col.cResto
                            latoIcona: 0
                            valore: { const v = Core.valoreConfig("workspaces." + sp.modelData + ".layout"); return v ? String(v) : "" }
                            voci: [{ id: "", text: Core.tr("ui.spazio_come_altri") }, { id: "columns", text: Core.tr("ui.disposizione_colonne") },
                                   { id: "stack", text: Core.tr("ui.disposizione_pila") }]
                            onScelto: v => Core.salvaConfig("workspaces." + sp.modelData + ".layout", v)
                        }
                        Tendina {
                            width: col.cResto
                            // con una riga per monitor lo spazio è su tutti i monitor
                            enabled: Core.valoreConfig("workspaces.monitor") === "separate"
                            opacity: enabled ? 1 : 0.4
                            valore: { const v = Core.valoreConfig("workspaces." + sp.modelData + ".monitor"); return v ? String(v) : "" }
                            voci: imp.monitor.map(m => ({ id: m.id, text: m.id === "" ? Core.tr(m.text) : m.text, icon: m.id === "" ? "" : "video-display" }))
                            onScelto: v => Core.salvaConfig("workspaces." + sp.modelData + ".monitor", v)
                        }
                        Text {
                            width: col.cFinestre; height: Core.alto(34)
                            verticalAlignment: Text.AlignVCenter
                            horizontalAlignment: Text.AlignHCenter
                            text: sp.dati ? String(sp.dati.windows) : "0"
                            color: sp.dati && sp.dati.windows ? Core.c.text : Core.c.dim_text
                            font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
                        }
                        Pulsante {
                            implicitWidth: col.cVai; implicitHeight: Core.alto(30)
                            y: 2
                            dimensione: 11
                            enabled: !sp.attivo
                            opacity: sp.attivo ? 0.4 : 1
                            testo: Core.tr("ui.spazio_vai")
                            onPremuto: Core.vaiA(sp.modelData)
                        }
                    }
                }
            }
            }
        }
        Scheda {
            nome: "rules"
            Text {
                width: col.width; wrapMode: Text.Wrap
                text: Core.tr("ui.regole_aiuto")
                color: Core.c.dim_text
                font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
            }
            TabellaRegole { width: col.width; monitor: imp.monitor }

        }
        Scheda {
            nome: "spaces"
            Titoletto { width: col.width; testo: "ui.spazi_monitor" }
            Scelta {
                width: col.width
                chiave: "workspaces.monitor"; etichetta: ""; aiuto: "ui.spazi_monitor_aiuto"; predefinito: "rows"
                valori: [{ id: "rows", text: "ui.spazi_monitor_righe" }, { id: "separate", text: "ui.spazi_monitor_separati" }]
            }
        }
        Scheda {
            nome: "nest"
            Text {
                width: col.width; wrapMode: Text.Wrap
                text: Core.tr("ui.spazi_nido_aiuto")
                color: Core.c.dim_text
                font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
            }
            Scelta {
                width: col.width
                chiave: "workspaces.middle_click"; etichetta: "ui.spazi_tasto"; aiuto: "ui.spazi_tasto_aiuto"; predefinito: "always"
                valori: [{ id: "always", text: "ui.spazi_tasto_sempre" }, { id: "background", text: "ui.spazi_tasto_sfondo" },
                         { id: "super", text: "ui.spazi_tasto_super" }, { id: "off", text: "ui.disattivo" }]
            }
        }

        Item { width: 1; height: 10 }
    }
}
