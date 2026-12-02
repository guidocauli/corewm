// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Spazi di lavoro: il nido (tasto centrale, gesture), e per
// ognuno dei sette spazi nome, disposizione e monitor.
import QtQuick
import Quickshell

Flickable {
    onContentYChanged: Core.segnaScorrimento()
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

        // --- i sette spazi, in tabella ---
        Titoletto { width: col.width; testo: "ui.spazi_tabella" }
        Text {
            width: col.width; wrapMode: Text.Wrap
            text: Core.tr("ui.spazi_tabella_aiuto")
            color: Core.c.testoTenue
            font.family: Core.fontTitoli; font.pixelSize: 11
        }
        // larghezze delle colonne
        readonly property real cSpazio: 92
        readonly property real cFinestre: 70
        readonly property real cVai: 60
        readonly property real cResto: (col.width - cSpazio - cFinestre - cVai - 3 * 8) / 3 - 8
        Row {
            spacing: 8
            Repeater {
                model: [[col.cSpazio, "ui.spazio_colonna"], [col.cResto, "ui.spazio_nome"], [col.cResto, "ui.spazio_disposizione"],
                        [col.cResto, "ui.spazio_monitor"], [col.cFinestre, "ui.spazio_finestre"]]
                Text {
                    required property var modelData
                    width: modelData[0]
                    text: Core.tr(modelData[1]).toUpperCase()
                    color: Core.c.testoTenue
                    font.family: Core.fontTitoli; font.pixelSize: 10; font.letterSpacing: 2
                }
            }
        }
        Rectangle { width: col.width; height: 1; color: Core.alfa(Core.c.accento, 0.4) }
        Column {
        width: col.width
        Repeater {
            model: [1, 2, 3, 4, 5, 6, 7]
            Rectangle {
                id: sp
                required property int modelData
                required property int index
                readonly property bool attivo: Core.spazioAttivo() === modelData
                readonly property var dati: { void Core.giroSpazi; return Core.spazi.find(x => x.numero === sp.modelData) || null }
                width: col.width
                height: riga.height + 10
                color: attivo ? Core.alfa(Core.c.accento, 0.08) : (index % 2 ? Core.alfa(Core.c.testo, 0.03) : "transparent")
                Row {
                    id: riga
                    y: 5
                    spacing: 8
                    // numero ed esagono
                    Row {
                        width: col.cSpazio; height: 34
                        spacing: 8
                        Hex {
                            width: 22; height: 19
                            anchors.verticalCenter: parent.verticalCenter
                            riempimento: sp.attivo ? Core.c.accento : Core.c.pannello
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: String(sp.modelData)
                            color: sp.attivo ? Core.c.accento : Core.c.testo
                            font.family: Core.fontTitoli; font.pixelSize: 16; font.weight: Font.Bold
                        }
                    }
                    // nome: si salva con Invio o lasciando il campo
                    Smussato {
                        id: campoNome
                        width: col.cResto; height: 34
                        smusso: 6
                        riempimento: Core.c.superficie
                        linea: nome.activeFocus ? Core.c.accento : Core.c.lineaInattiva
                        readonly property string salvato: { const v = Core.valoreConfig("spazi." + sp.modelData + ".nome"); return v ? String(v) : "" }
                        function salva() {
                            const t = nome.text.trim()
                            if (t !== salvato) Core.salvaConfig("spazi." + sp.modelData + ".nome", t)
                        }
                        TextInput {
                            id: nome
                            anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                            verticalAlignment: TextInput.AlignVCenter
                            text: campoNome.salvato
                            color: Core.c.testo
                            selectionColor: Core.alfa(Core.c.accento, 0.4)
                            font.family: Core.fontTitoli; font.pixelSize: 13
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
                                color: Core.c.testoTenue
                                font: parent.font
                            }
                        }
                    }
                    Tendina {
                        width: col.cResto
                        latoIcona: 0
                        valore: { const v = Core.valoreConfig("spazi." + sp.modelData + ".disposizione"); return v ? String(v) : "" }
                        voci: [{ id: "", testo: Core.tr("ui.spazio_come_altri") }, { id: "colonne", testo: Core.tr("ui.disposizione_colonne") },
                               { id: "pila", testo: Core.tr("ui.disposizione_pila") }]
                        onScelto: v => Core.salvaConfig("spazi." + sp.modelData + ".disposizione", v)
                    }
                    Tendina {
                        width: col.cResto
                        // con una riga per monitor lo spazio è su tutti i monitor
                        enabled: Core.valoreConfig("spazi.monitor") === "separati"
                        opacity: enabled ? 1 : 0.4
                        valore: { const v = Core.valoreConfig("spazi." + sp.modelData + ".monitor"); return v ? String(v) : "" }
                        voci: imp.monitor.map(m => ({ id: m.id, testo: m.id === "" ? Core.tr(m.testo) : m.testo, icona: m.id === "" ? "" : "video-display" }))
                        onScelto: v => Core.salvaConfig("spazi." + sp.modelData + ".monitor", v)
                    }
                    Text {
                        width: col.cFinestre; height: 34
                        verticalAlignment: Text.AlignVCenter
                        horizontalAlignment: Text.AlignHCenter
                        text: sp.dati ? String(sp.dati.finestre) : "0"
                        color: sp.dati && sp.dati.finestre ? Core.c.testo : Core.c.testoTenue
                        font.family: Core.fontMono; font.pixelSize: 13
                    }
                    Pulsante {
                        implicitWidth: col.cVai; implicitHeight: 30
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
        Titoletto { width: col.width; testo: "ui.regole_titolo" }
        Text {
            width: col.width; wrapMode: Text.Wrap
            text: Core.tr("ui.regole_aiuto")
            color: Core.c.testoTenue
            font.family: Core.fontTitoli; font.pixelSize: 11
        }
        TabellaRegole { width: col.width; monitor: imp.monitor }

        Titoletto { width: col.width; testo: "ui.spazi_monitor" }
        Scelta {
            width: col.width
            chiave: "spazi.monitor"; etichetta: ""; aiuto: "ui.spazi_monitor_aiuto"; predefinito: "righe"
            valori: [{ id: "righe", testo: "ui.spazi_monitor_righe" }, { id: "separati", testo: "ui.spazi_monitor_separati" }]
        }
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

        Item { width: 1; height: 10 }
    }
}
