// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Indicatore a schermo dei tasti Fn (luminosità dello schermo e della
// tastiera, modalità aereo, Bluetooth, un solo monitor, errori) e delle
// schermate (anteprima: clic = apre il file). In basso al centro, come quello
// del volume; sparisce dopo un secondo e mezzo (le schermate dopo quattro).
// Come il cassetto resta sempre sulla scena (1×1 quando è nascosto).
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: osd
    visible: true
    property bool mostra: false
    // durante una cattura dal vivo l'indicatore si toglie dallo schermo
    readonly property bool inVista: mostra && !Core.catturaInCorso
    readonly property var d: Core.osdSistema || ({ tipo: "" })
    // schermata o registrazione finita: anteprima, nome del file, clic apre
    readonly property bool cattura: d.tipo === "shot" || d.tipo === "rec"
    readonly property bool video: d.tipo === "rec"
    readonly property bool barra: d.tipo === "brightness" || d.tipo === "keyboard"
    anchors { bottom: true }
    margins.bottom: osd.inVista ? 90 : 0
    implicitWidth: osd.inVista ? (cattura || d.tipo === "error" || d.tipo === "apps" ? 460 : 320) : 1
    implicitHeight: osd.inVista ? (cattura ? 92 : 62) : 1
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "corewm-osd"
    // solo l'anteprima della schermata prende i clic
    mask: Region { item: osd.cattura && osd.inVista ? fondo : null }
    Binding { target: osd.contentItem; property: "visible"; value: osd.inVista }

    onDChanged: if (Core.osdSistema) { mostra = true; nascondi.interval = cattura || d.tipo === "apps" ? 4000 : d.tipo === "error" ? 3000 : 1500; nascondi.restart() }
    Timer { id: nascondi; interval: 1500; onTriggered: osd.mostra = false }

    readonly property string icona: ({
        brightness: "osd-brightness", keyboard: "osd-keyboard-brightness", airplane: "osd-airplane",
        bluetooth: "osd-bluetooth", "display-single": "display-external", shot: "screenshot-area", apps: "sector-app"
    })[d.tipo] || ""
    readonly property string titolo: d.tipo === "brightness" ? Core.tr("ui.osd_luminosita")
        : d.tipo === "keyboard" ? Core.tr("ui.osd_luce_tastiera")
        : d.tipo === "airplane" ? Core.tr(d.acceso ? "ui.osd_aereo_on" : "ui.osd_aereo_off")
        : d.tipo === "bluetooth" ? Core.tr(d.acceso ? "ui.osd_bluetooth_on" : "ui.osd_bluetooth_off")
        : d.tipo === "display-single" ? Core.tr("ui.osd_un_monitor")
        : d.tipo === "shot" ? Core.tr(d.acceso ? "ui.osd_schermata_appunti" : "ui.osd_schermata")
        : d.tipo === "rec" ? Core.tr("ui.registrazione_salvata")
        : d.tipo === "error" || d.tipo === "apps" ? String(d.testo || "") : ""

    Smussato {
        id: fondo
        anchors.fill: parent
        riempimento: Core.alfa(Core.c.background, 0.94)
        linea: osd.d.tipo === "error" ? Core.c.critical : Core.c.accent
        // anteprima della schermata
        Image {
            id: anteprima
            visible: osd.cattura
            anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
            width: 112; height: 68
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            cache: false
            sourceSize: Qt.size(224, 136)
            source: osd.video ? (osd.d.anteprima ? "file://" + osd.d.anteprima : "")
                : osd.cattura && osd.d.file ? "file://" + osd.d.file : ""
        }
        Icona {
            id: ic
            visible: !osd.cattura && source != ""
            anchors { left: parent.left; leftMargin: 14; verticalCenter: parent.verticalCenter }
            lato: 30
            source: osd.icona ? Core.icona(osd.icona) : ""
            opacity: (osd.d.tipo === "airplane" || osd.d.tipo === "bluetooth") && !osd.d.acceso ? 0.45 : 1
        }
        Column {
            anchors {
                left: osd.cattura ? anteprima.right : ic.visible ? ic.right : parent.left
                leftMargin: osd.cattura || ic.visible ? 12 : 16
                right: perc.visible ? perc.left : annota.visible ? annota.left : cartella.visible ? cartella.left : parent.right; rightMargin: 12
                verticalCenter: parent.verticalCenter
            }
            spacing: 8
            Text {
                width: parent.width
                elide: Text.ElideRight
                maximumLineCount: 2
                wrapMode: osd.d.tipo === "error" || osd.d.tipo === "apps" ? Text.WordWrap : Text.NoWrap
                text: osd.titolo
                color: osd.d.tipo === "error" ? Core.c.critical : osd.barra ? Core.c.dim_text : Core.c.text
                font.family: Core.car(osd.barra ? 12 : 13, "notifications", "titles"); font.pixelSize: Core.px(osd.barra ? 12 : 13, "notifications", "titles"); font.hintingPreference: Core.nitido(osd.barra ? 12 : 13, "notifications", "titles"); font.letterSpacing: Core.passo(osd.barra ? 12 : 13, "notifications", "titles")
            }
            Text {
                visible: osd.cattura
                width: parent.width
                elide: Text.ElideMiddle
                text: String(osd.d.file || "").replace(/^.*\//, "")
                color: Core.c.dim_text
                font.family: Core.car(11, "notifications", "text"); font.pixelSize: Core.px(11, "notifications", "text"); font.hintingPreference: Core.nitido(11, "notifications", "text"); font.letterSpacing: Core.passo(11, "notifications", "text")
            }
            Text {
                visible: osd.cattura
                text: Core.tr(osd.video ? "ui.osd_registrazione_apri" : "ui.osd_schermata_apri")
                color: Core.c.accent
                font.family: Core.car(11, "notifications", "text"); font.pixelSize: Core.px(11, "notifications", "text"); font.hintingPreference: Core.nitido(11, "notifications", "text"); font.letterSpacing: Core.passo(11, "notifications", "text")
            }
            Rectangle {
                visible: osd.barra
                width: parent.width
                height: 6
                color: Core.c.inactive_line
                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, (osd.d.valore || 0) / 100))
                    height: parent.height
                    color: Core.c.accent
                    Behavior on width { NumberAnimation { duration: 120 } }
                }
            }
        }
        Text {
            id: perc
            visible: osd.barra
            anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
            width: 50
            horizontalAlignment: Text.AlignRight
            text: (osd.d.valore || 0) + "%"
            color: Core.c.accent
            font.family: Core.car(16, "notifications", "text"); font.pixelSize: Core.px(16, "notifications", "text"); font.hintingPreference: Core.nitido(16, "notifications", "text"); font.letterSpacing: Core.passo(16, "notifications", "text"); font.weight: Font.Bold
        }
        MouseArea {
            anchors.fill: parent
            enabled: osd.cattura
            cursorShape: Qt.PointingHandCursor
            onClicked: { Core.apriFile(osd.d.file); osd.mostra = false }
        }
        // «Annota»: la schermata in Core:view, pronta per i segni
        Pulsante {
            id: annota
            visible: osd.cattura && !osd.video && Core.coreView !== ""
            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            testo: Core.tr("ui.osd_annota"); dimensione: 12; accento: true
            onPremuto: { Quickshell.execDetached([Core.coreView, "--edit", osd.d.file]); osd.mostra = false }
        }
        // registrazione: la cartella dei video
        Pulsante {
            id: cartella
            visible: osd.video
            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            testo: Core.tr("ui.osd_cartella"); dimensione: 12; accento: true
            onPremuto: { Core.apriFile(String(osd.d.file).replace(/\/[^\/]*$/, "")); osd.mostra = false }
        }
    }
}
