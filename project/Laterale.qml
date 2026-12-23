// Core:Project — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La barra laterale: la ricerca, le viste personali con i conteggi, i
// progetti (colore, avanzamento, in ritardo) e i tag delle attività aperte.
// I progetti in pausa, chiusi o archiviati stanno in fondo, piegati.
import QtQuick

Item {
    id: lat
    property var finestra: null
    property bool altriAperti: false

    function apriRicerca() { ricerca.input.forceActiveFocus(); ricerca.input.selectAll() }

    readonly property var attivi: Core.progetti.filter(p => p.status === "active")
    readonly property var altri: Core.progetti.filter(p => p.status !== "active")

    CampoTesto {
        id: ricerca
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
        mono: false
        Text {
            parent: ricerca.input
            anchors.verticalCenter: parent.verticalCenter
            visible: !ricerca.input.text && !ricerca.input.activeFocus
            text: Core.tr("ui.pj_cerca"); color: Core.c.dim_text
            font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
        }
        onModificato: Core.cerca = testo
        input.Keys.onEscapePressed: { ricerca.testo = ""; lat.finestra.fuocoElenco() }
        input.Keys.onDownPressed: lat.finestra.fuocoElenco()
    }

    Flickable {
        BarraScorrimento {}
        id: fl
        anchors { left: parent.left; right: parent.right; top: ricerca.bottom; topMargin: 8; bottom: parent.bottom }
        contentHeight: col.implicitHeight + 16
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: col
            width: fl.width
            Repeater {
                model: [["inbox", "▣", "inbox"], ["today", "◉", "today"], ["week", "◫", "week"], ["overdue", "⚠", "overdue"], ["all", "☰", "open"]]
                Voce {
                    required property var modelData
                    icona: modelData[1]
                    testo: Core.tr("ui.pj_vista_" + modelData[0])
                    numero: Core.conteggi[modelData[2]] || 0
                    coloreNumero: modelData[0] === "overdue" && numero > 0 ? Core.c.maintenance : Core.c.dim_text
                    scelta: Core.vista === modelData[0]
                    onClic: Core.mostra(modelData[0])
                }
            }

            Titolo { testo: Core.tr("ui.pj_progetti"); azione: "+"; onPremuto: lat.finestra.nuovoProgetto() }
            Repeater {
                model: lat.attivi
                VoceProgetto { required property var modelData; p: modelData }
            }
            Text {
                visible: lat.attivi.length === 0
                leftPadding: 14; topPadding: 2; bottomPadding: 6
                width: col.width; wrapMode: Text.Wrap
                text: Core.tr("ui.pj_nessun_progetto"); color: Core.c.dim_text
                font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
            }
            Voce {
                visible: lat.altri.length > 0
                icona: lat.altriAperti ? "▾" : "▸"
                testo: Core.tr("ui.pj_altri_progetti")
                numero: lat.altri.length
                onClic: lat.altriAperti = !lat.altriAperti
            }
            Repeater {
                model: lat.altriAperti ? lat.altri : []
                VoceProgetto { required property var modelData; p: modelData }
            }

            Titolo { visible: Core.tags.length > 0; testo: Core.tr("ui.pj_tag") }
            Flow {
                visible: Core.tags.length > 0
                x: 12; width: col.width - 24
                spacing: 6
                Repeater {
                    model: Core.tags
                    Rectangle {
                        required property var modelData
                        readonly property bool attivo: Core.filtroTag === modelData.name
                        height: Core.alto(24); width: tt.implicitWidth + 16
                        color: attivo ? Core.alfa(Core.coloreDi(modelData.name), 0.3) : tm.containsMouse ? Core.alfa(Core.c.accent, 0.12) : "transparent"
                        border.width: 1; border.color: Core.alfa(Core.coloreDi(modelData.name), attivo ? 1 : 0.5)
                        Text {
                            id: tt
                            anchors.centerIn: parent
                            text: "#" + parent.modelData.name + " " + parent.modelData.count
                            color: Core.coloreDi(parent.modelData.name)
                            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                        }
                        MouseArea { id: tm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Core.filtroTag = parent.attivo ? "" : parent.modelData.name }
                    }
                }
            }
        }
    }

    component Titolo: Item {
        id: ti
        property string testo: ""
        property string azione: ""
        signal premuto()
        width: col.width; height: Core.alto(34)
        Text {
            anchors { left: parent.left; leftMargin: 14; bottom: parent.bottom; bottomMargin: 6 }
            text: ti.testo.toUpperCase(); color: Core.c.dim_text
            font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles", "", 2)
        }
        Text {
            visible: ti.azione !== ""
            anchors { right: parent.right; rightMargin: 14; bottom: parent.bottom; bottomMargin: 4 }
            text: ti.azione; color: am.containsMouse ? Core.c.accent : Core.c.dim_text
            font.family: Core.car(16, "titles"); font.pixelSize: Core.px(16, "titles"); font.hintingPreference: Core.nitido(16, "titles"); font.letterSpacing: Core.passo(16, "titles")
            MouseArea { id: am; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ti.premuto() }
        }
    }
    component Voce: Rectangle {
        id: v
        property string icona: ""
        property string testo: ""
        property int numero: 0
        property color coloreNumero: Core.c.dim_text
        property bool scelta: false
        signal clic()
        width: col.width; height: Core.alto(32)
        color: scelta ? Core.alfa(Core.c.accent, 0.16) : vm.containsMouse ? Core.alfa(Core.c.accent, 0.07) : "transparent"
        Rectangle { visible: v.scelta; width: 3; height: parent.height; color: Core.c.accent }
        Text {
            id: ic
            anchors { left: parent.left; leftMargin: 14; verticalCenter: parent.verticalCenter }
            width: 18
            text: v.icona; color: v.scelta ? Core.c.accent : Core.c.dim_text
            font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
        }
        Text {
            anchors { left: ic.right; leftMargin: 8; right: nr.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
            text: v.testo; elide: Text.ElideRight
            color: v.scelta ? Core.c.text : Core.alfa(Core.c.text, 0.85)
            font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
        }
        Text {
            id: nr
            anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
            text: v.numero > 0 ? v.numero : ""
            color: v.coloreNumero; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
        MouseArea { id: vm; anchors.fill: parent; hoverEnabled: true; onClicked: v.clic() }
    }
    component VoceProgetto: Rectangle {
        id: vp
        property var p: null
        readonly property bool scelta: Core.vista === "project" && Core.progettoVista === p.id
        readonly property color colore: Core.coloreProgetto(p)
        width: col.width; height: Core.alto(40)
        color: scelta ? Core.alfa(colore, 0.16) : pm.containsMouse ? Core.alfa(Core.c.accent, 0.07) : "transparent"
        opacity: p.status === "active" ? 1 : 0.65
        Rectangle { visible: vp.scelta; width: 3; height: parent.height; color: vp.colore }
        Rectangle {
            id: pallino
            anchors { left: parent.left; leftMargin: 17; top: parent.top; topMargin: 11 }
            width: 10; height: 10; rotation: 45
            color: vp.p.status === "done" ? "transparent" : vp.colore
            border.width: 1; border.color: vp.colore
        }
        Text {
            anchors { left: parent.left; leftMargin: 40; right: nr.left; rightMargin: 8; top: parent.top; topMargin: 6 }
            text: vp.p.name; elide: Text.ElideRight
            color: Core.c.text; font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
        }
        Text {
            id: nr
            anchors { right: parent.right; rightMargin: 14; top: parent.top; topMargin: 7 }
            text: vp.p.overdue > 0 ? "⚠ " + vp.p.overdue : vp.p.open > 0 ? vp.p.open : ""
            color: vp.p.overdue > 0 ? Core.c.maintenance : Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
        // l'avanzamento
        Rectangle {
            anchors { left: parent.left; leftMargin: 40; right: parent.right; rightMargin: 14; bottom: parent.bottom; bottomMargin: 8 }
            height: 3; color: Core.alfa(Core.c.inactive_line, 0.8)
            Rectangle { width: parent.width * vp.p.progress / 100; height: parent.height; color: vp.colore }
        }
        MouseArea { id: pm; anchors.fill: parent; hoverEnabled: true; onClicked: Core.mostra("project", vp.p.id) }
    }
}
