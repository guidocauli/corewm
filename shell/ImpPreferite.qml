// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Applicazioni → Preferite: le app dell'anello, in ordine.
import QtQuick
import Quickshell

Item {
    id: app
    property var scelte: (Core.config.favorites || []).slice()
    function salva(nuove) { scelte = nuove; Core.salvaConfig("favorites", nuove.join(",")) }
    function nome(id) { const e = Core.app(id); return e ? e.name : id }
    function installata(id) { return !!Core.app(id) }
    function sposta(i, d) {
        const n = scelte.slice(), j = i + d
        if (j < 0 || j >= n.length) return
        const t = n[i]; n[i] = n[j]; n[j] = t
        salva(n)
    }
    readonly property real meta: (width - 16) / 2

    // sinistra: le scelte, in ordine
    Column {
        width: app.meta; height: parent.height
        spacing: 8
        Text {
            text: Core.tr("ui.app_nell_anello")
            color: Core.c.dim_text
            font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
        }
        Text {
            visible: app.scelte.length === 0
            width: parent.width; wrapMode: Text.WordWrap
            text: Core.tr("ui.app_vuoto")
            color: Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
        ListView {
            BarraScorrimento {}
            width: parent.width; height: parent.height - 30
            clip: true
            spacing: 4
            model: app.scelte
            delegate: Rectangle {
                id: sc
                required property var modelData
                required property int index
                width: ListView.view.width; height: Core.alto(38)
                color: Core.c.surface
                Icona {
                    id: iconaScelta
                    x: 10; anchors.verticalCenter: parent.verticalCenter
                    lato: 24
                    readonly property var e: Core.app(sc.modelData)
                    source: e ? Core.iconaApp(e) : ""
                }
                Column {
                    anchors { left: parent.left; leftMargin: 44; right: comandi.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: app.nome(sc.modelData)
                        color: app.installata(sc.modelData) ? Core.c.text : Core.c.dim_text
                        font.family: Core.car(14, "titles"); font.pixelSize: Core.px(14, "titles"); font.hintingPreference: Core.nitido(14, "titles"); font.letterSpacing: Core.passo(14, "titles"); font.weight: Font.DemiBold
                    }
                    Text {
                        visible: !app.installata(sc.modelData)
                        text: Core.tr("ui.app_non_installata")
                        color: Core.c.maintenance
                        font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                    }
                }
                Row {
                    id: comandi
                    anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    spacing: 3
                    Pulsante { implicitWidth: 30; implicitHeight: Core.alto(22); testo: "▲"; onPremuto: app.sposta(sc.index, -1) }
                    Pulsante { implicitWidth: 30; implicitHeight: Core.alto(22); testo: "▼"; onPremuto: app.sposta(sc.index, 1) }
                    Pulsante {
                        implicitWidth: 30; implicitHeight: Core.alto(22); testo: "×"; colore: Core.c.critical
                        onPremuto: app.salva(app.scelte.filter((x, k) => k !== sc.index))
                    }
                }
            }
        }
    }

    // destra: le app installate
    Column {
        x: app.meta + 16
        width: app.meta; height: parent.height
        spacing: 8
        CampoTesto {
            id: cerca
            width: parent.width
            etichetta: Core.tr("ui.app_installate")
            mono: false
            Text {
                parent: cerca.input
                anchors.verticalCenter: parent.verticalCenter
                visible: !cerca.testo
                text: Core.tr("ui.app_cerca")
                color: Core.c.dim_text
                font: cerca.input.font
            }
        }
        ListView {
            BarraScorrimento {}
            width: parent.width; height: parent.height - 70
            clip: true
            spacing: 4
            model: {
                const q = cerca.testo.trim().toLowerCase()
                return DesktopEntries.applications.values
                    .filter(e => !e.noDisplay && !app.scelte.some(x => Core.app(x) === e)
                            && (!q || e.name.toLowerCase().indexOf(q) >= 0 || e.id.toLowerCase().indexOf(q) >= 0))
                    .sort((a, b) => a.name.localeCompare(b.name))
            }
            delegate: Rectangle {
                id: inst
                required property var modelData
                width: ListView.view.width; height: Core.alto(34)
                color: areaInst.containsMouse ? Core.alfa(Core.c.accent, 0.12) : "transparent"
                Icona {
                    x: 10; anchors.verticalCenter: parent.verticalCenter
                    lato: 22
                    source: Core.iconaApp(inst.modelData)
                }
                Text {
                    anchors { left: parent.left; leftMargin: 42; right: piu.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    elide: Text.ElideRight
                    text: inst.modelData.name
                    color: Core.c.text
                    font.family: Core.car(14, "titles"); font.pixelSize: Core.px(14, "titles"); font.hintingPreference: Core.nitido(14, "titles"); font.letterSpacing: Core.passo(14, "titles")
                }
                MouseArea { id: areaInst; anchors.fill: parent; hoverEnabled: true }
                Pulsante {
                    id: piu
                    anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    implicitWidth: 30; implicitHeight: Core.alto(22); testo: "+"
                    onPremuto: app.salva(app.scelte.concat([inst.modelData.id]))
                }
            }
        }
    }
}
