// Core:Project — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Scelta di un'attività (per una dipendenza): un campo che filtra per
// titolo, prima quelle dello stesso progetto; il tipo di legame (FS: dopo
// la fine dell'altra; SS: con l'inizio; FF: finisce con l'altra; SF).
// ↑↓ e Invio, Esc annulla.
import QtQuick

Item {
    id: d
    property bool aperto: false
    property string titolo: ""
    property string progetto: ""
    property var esclusi: []
    property var fatto: null
    property string tipo: "FS"
    property var tutte: []
    property int indice: 0
    signal chiuso()
    visible: aperto
    z: 78

    function apri(t, prog, escl, poi) {
        titolo = t; progetto = prog || ""; esclusi = escl || []; fatto = poi; tipo = "FS"; indice = 0
        campo.testo = ""
        tutte = []
        Core.chiedi("view", { filter: { view: "all", project: progetto } }, (ok, l) => {
            if (!ok || !l) return
            // poi le altre (aperte) degli altri progetti
            Core.chiedi("view", { filter: { view: "all" } }, (ok2, l2) => {
                const visti = {}
                for (const x of l) visti[x.id] = true
                d.tutte = l.concat(ok2 && l2 ? l2.filter(x => !visti[x.id]) : [])
            })
        })
        aperto = true
        campo.input.forceActiveFocus()
        Core.risincronizza()
    }
    function chiudi() { aperto = false; chiuso() }
    readonly property var filtrate: {
        const q = campo.testo.trim().toLowerCase()
        return tutte.filter(x => esclusi.indexOf(x.id) < 0 && (!q || x.title.toLowerCase().indexOf(q) >= 0)).slice(0, 200)
    }
    function scegli(i) {
        const x = filtrate[i]
        if (!x) return
        const f = fatto, t = tipo
        chiudi()
        if (f) f(x.id, t)
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.7) }
    MouseArea { anchors.fill: parent; onClicked: d.chiudi() }
    Smussato {
        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 80 }
        width: Math.min(parent.width - 40, 600); height: Math.min(parent.height - 120, 520)
        riempimento: Core.c.panel; linea: Core.c.accent
        onHeightChanged: Core.risincronizza()
        MouseArea { anchors.fill: parent }
        Text {
            id: tt
            anchors { left: parent.left; top: parent.top; margins: 20 }
            text: d.titolo; color: Core.c.accent
            font.family: Core.car(16, "titles"); font.pixelSize: Core.px(16, "titles"); font.hintingPreference: Core.nitido(16, "titles"); font.letterSpacing: Core.passo(16, "titles", "", 1); font.weight: Font.Bold
        }
        Row {
            id: tipi
            anchors { left: parent.left; top: tt.bottom; margins: 20; topMargin: 12 }
            spacing: 6
            Repeater {
                model: ["FS", "SS", "FF", "SF"]
                Pulsante {
                    required property string modelData
                    testo: Core.tr("ui.pj_dip_" + modelData); dimensione: 11; height: Core.alto(28)
                    accento: d.tipo === modelData
                    onPremuto: d.tipo = modelData
                }
            }
        }
        CampoTesto {
            id: campo
            anchors { left: parent.left; right: parent.right; top: tipi.bottom; margins: 20; topMargin: 12 }
            mono: false
            onModificato: d.indice = 0
            onInvio: d.scegli(d.indice)
            input.Keys.onEscapePressed: d.chiudi()
            input.Keys.onDownPressed: { d.indice = Math.min(d.filtrate.length - 1, d.indice + 1); lv.positionViewAtIndex(d.indice, ListView.Contain) }
            input.Keys.onUpPressed: { d.indice = Math.max(0, d.indice - 1); lv.positionViewAtIndex(d.indice, ListView.Contain) }
        }
        ListView {
            BarraScorrimento {}
            id: lv
            anchors { left: parent.left; right: parent.right; top: campo.bottom; bottom: parent.bottom; margins: 20; topMargin: 10 }
            model: d.filtrate
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            delegate: Rectangle {
                required property var modelData
                required property int index
                width: lv.width; height: Core.alto(32)
                color: index === d.indice ? Core.alfa(Core.c.accent, 0.18) : vm.containsMouse ? Core.alfa(Core.c.accent, 0.08) : "transparent"
                Text {
                    anchors { left: parent.left; leftMargin: 10; right: pn.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    text: parent.modelData.title; elide: Text.ElideRight
                    color: Core.c.text; font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                }
                Text {
                    id: pn
                    anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    text: parent.modelData.project_name || Core.tr("ui.pj_vista_inbox")
                    width: Math.min(implicitWidth, 180); elide: Text.ElideRight
                    color: Core.c.dim_text; font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
                }
                MouseArea { id: vm; anchors.fill: parent; hoverEnabled: true; onClicked: d.scegli(parent.index) }
            }
        }
    }
}
