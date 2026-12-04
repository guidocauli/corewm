// Monarch — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La finestra di Monarch: sezioni a sinistra con un riassunto dal vivo,
// la pagina a destra, in basso gli errori.
import QtQuick

Item {
    id: fin
    property string sezione: "system"
    focus: true

    readonly property var sezioni: [
        { id: "system", key: "ui.mo_sez_sistema" },
        { id: "processes", key: "ui.mo_sez_processi" },
        { id: "services", key: "ui.mo_sez_servizi" },
        { id: "sensors", key: "ui.mo_sez_sensori" },
        { id: "inventory", key: "ui.mo_sez_inventario" },
        { id: "scenarios", key: "ui.mo_sez_scenari" }
    ]
    readonly property var file: ({ system: "PaginaSistema.qml", processes: "PaginaProcessi.qml", services: "PaginaServizi.qml",
        sensors: "PaginaSensori.qml", inventory: "PaginaInventario.qml", scenarios: "PaginaScenari.qml" })
    // riassunto accanto alla voce
    function riassunto(id) {
        const s = Core.sys
        if (!s) return ""
        switch (id) {
        case "system": return Core.percento(s.cpu.total) + " · " + Core.percento(s.memory.total ? 100 * s.memory.used / s.memory.total : 0)
        case "processes": return String(s.processes_total)
        case "sensors": {
            const t = (s.sensors || []).filter(x => x.kind === "temp").map(x => x.value)
            return t.length ? Math.round(Math.max.apply(null, t)) + "°" : ""
        }
        case "inventory": return String(Core.hosts.length)
        case "scenarios": {
            const n = Core.scenari.filter(x => x.running > 0).length
            return n ? "▶ " + n : String(Core.scenari.length)
        }
        }
        return ""
    }

    Column {
        id: menu
        x: 16; y: 18
        width: 200
        spacing: 4
        Text {
            text: "MONARCH"
            color: Core.c.accent
            font.family: Core.fontTitoli; font.pixelSize: 20; font.weight: Font.Bold; font.letterSpacing: 5
            bottomPadding: 2
        }
        Text {
            width: menu.width
            wrapMode: Text.WordWrap
            text: Core.sys ? Core.sys.host + " · " + Core.sys.kernel + " · " + Core.tr("ui.mo_acceso_da", Core.durata(Core.sys.uptime)) : ""
            color: Core.c.dim_text
            font.family: Core.fontMono; font.pixelSize: 10
            bottomPadding: 12
        }
        Repeater {
            model: fin.sezioni
            Item {
                id: voce
                required property var modelData
                readonly property bool attiva: fin.sezione === modelData.id
                width: menu.width; height: 32
                Etichetta {
                    anchors.fill: parent
                    fondo: voce.attiva ? Core.c.accent : (area.containsMouse ? Core.alfa(Core.c.accent, 0.2) : Core.c.panel)
                    colore: voce.attiva ? Core.c.background : Core.c.text
                    testo: Core.tr(voce.modelData.key)
                    dimensione: 14
                }
                Text {
                    anchors { right: parent.right; rightMargin: 22; verticalCenter: parent.verticalCenter }
                    text: (Core.giro, Core.scenari, Core.hosts, fin.riassunto(voce.modelData.id))
                    color: voce.attiva ? Core.c.background : Core.c.dim_text
                    font.family: Core.fontMono; font.pixelSize: 10
                }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: fin.sezione = voce.modelData.id
                }
            }
        }
    }

    Item {
        id: contenuto
        anchors { left: menu.right; leftMargin: 24; right: parent.right; rightMargin: 24; top: parent.top; topMargin: 18; bottom: stato.top; bottomMargin: 8 }
        Loader {
            anchors.fill: parent
            source: fin.file[fin.sezione] || fin.file.system
        }
    }

    Item {
        id: stato
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 16; rightMargin: 16; bottomMargin: 10 }
        height: 26
        Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: Core.c.inactive_line }
        Text {
            anchors { left: parent.left; leftMargin: 224; right: parent.right; verticalCenter: parent.verticalCenter; verticalCenterOffset: 3 }
            elide: Text.ElideRight
            text: Core.errore
            color: Core.c.critical
            font.family: Core.fontMono; font.pixelSize: 12
            MouseArea { anchors.fill: parent; onClicked: Core.errore = "" }
        }
    }
}
