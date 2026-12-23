// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Contagocce: fotografa lo schermo (grim) e lo mostra fermo; una lente
// ingrandisce i pixel attorno al puntatore e indica il colore. Clic = sceglie,
// Esc o clic destro = annulla, frecce = un pixel alla volta (Invio sceglie).
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

PanelWindow {
    id: cg
    screen: Core.schermoUI
    // si mostra quando la foto è pronta (la cattura avviene prima, a finestra nascosta)
    visible: Core.contagocceAperto && foto.status === Image.Ready
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "black"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "corewm-contagocce"

    property bool pronto: false
    readonly property string file: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/corewm-contagocce.png"
    readonly property string url: "file://" + file
    // pixel fisici per pixel logico (scala del monitor)
    readonly property real fx: foto.sourceSize.width > 0 ? foto.sourceSize.width / Math.max(1, width) : 1
    readonly property real fy: foto.sourceSize.height > 0 ? foto.sourceSize.height / Math.max(1, height) : 1
    // pixel scelto, in coordinate dell'immagine
    property int px: 0
    property int py: 0
    property string colore: "#000000"
    readonly property int zoom: 12

    Connections {
        target: Core
        function onContagocceApertoChanged() {
            if (!Core.contagocceAperto) { cg.pronto = false; return }
            cg.pronto = false
            foto.source = ""
            tela.unloadImage(cg.url)
            cattura.running = false
            cattura.command = ["grim"].concat(cg.screen && cg.screen.name ? ["-o", cg.screen.name] : []).concat([cg.file])
            cattura.running = true
        }
    }
    Process {
        id: cattura
        onExited: code => {
            if (code !== 0) { Core.chiudiContagocce(""); return }
            foto.source = cg.url
            tela.loadImage(cg.url)
        }
    }

    function leggi() {
        const ctx = tela.getContext("2d")
        if (!ctx || !tela.disegnata) return
        const d = ctx.getImageData(cg.px, cg.py, 1, 1).data
        const h = v => ("0" + v.toString(16)).slice(-2)
        cg.colore = "#" + h(d[0]) + h(d[1]) + h(d[2])
    }
    function punta(x, y) {
        cg.px = Math.max(0, Math.min(foto.sourceSize.width - 1, Math.floor(x * cg.fx)))
        cg.py = Math.max(0, Math.min(foto.sourceSize.height - 1, Math.floor(y * cg.fy)))
        leggi()
    }
    function scegli() { leggi(); Core.chiudiContagocce(cg.colore) }

    // l'immagine a misura piena, per leggere i pixel (sotto la foto)
    Canvas {
        id: tela
        property bool disegnata: false
        width: Math.max(1, foto.sourceSize.width); height: Math.max(1, foto.sourceSize.height)
        scale: 1 / cg.fx
        transformOrigin: Item.TopLeft
        onImageLoaded: { disegnata = false; requestPaint() }
        onPaint: {
            const ctx = getContext("2d")
            if (!isImageLoaded(cg.url)) return
            ctx.drawImage(cg.url, 0, 0)
            disegnata = true
            cg.pronto = true
            cg.leggi()
        }
    }
    Image {
        id: foto
        anchors.fill: parent
        cache: false
        smooth: true
        fillMode: Image.Stretch
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.CrossCursor
        onPositionChanged: mouse => cg.punta(mouse.x, mouse.y)
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton) Core.chiudiContagocce("")
            else { cg.punta(mouse.x, mouse.y); cg.scegli() }
        }
    }

    // lente: i pixel attorno al puntatore, ingranditi, con il pixel scelto
    // al centro; resta dentro lo schermo
    Item {
        id: lente
        readonly property real lx: cg.px / cg.fx
        readonly property real ly: cg.py / cg.fy
        width: 168; height: 168 + 34
        x: lx + 24 + width > cg.width ? lx - 24 - width : lx + 24
        y: Math.max(8, Math.min(cg.height - height - 8, ly - height / 2))

        Rectangle {
            id: vetro
            width: 168; height: 168
            color: "black"
            clip: true
            border.width: 0
            Image {
                source: foto.source
                cache: false
                smooth: false
                width: foto.sourceSize.width * cg.zoom
                height: foto.sourceSize.height * cg.zoom
                x: -cg.px * cg.zoom + vetro.width / 2 - cg.zoom / 2
                y: -cg.py * cg.zoom + vetro.height / 2 - cg.zoom / 2
            }
            // griglia leggera dei pixel
            Repeater {
                model: Math.ceil(vetro.width / cg.zoom) + 1
                Rectangle {
                    required property int index
                    x: (vetro.width / 2 - cg.zoom / 2) % cg.zoom + index * cg.zoom
                    width: 1; height: vetro.height
                    color: Qt.rgba(0, 0, 0, 0.25)
                }
            }
            Repeater {
                model: Math.ceil(vetro.height / cg.zoom) + 1
                Rectangle {
                    required property int index
                    y: (vetro.height / 2 - cg.zoom / 2) % cg.zoom + index * cg.zoom
                    height: 1; width: vetro.width
                    color: Qt.rgba(0, 0, 0, 0.25)
                }
            }
            // il pixel scelto
            Rectangle {
                x: vetro.width / 2 - cg.zoom / 2 - 1; y: vetro.height / 2 - cg.zoom / 2 - 1
                width: cg.zoom + 2; height: cg.zoom + 2
                color: "transparent"
                border.width: 2; border.color: "white"
                Rectangle { anchors { fill: parent; margins: 2 } color: "transparent"; border.width: 1; border.color: "black" }
            }
        }
        Smussato {
            anchors.fill: vetro
            riempimento: "transparent"
            linea: Core.c.accent
            spessore: 2
            smusso: 10
        }
        Rectangle {
            y: vetro.height + 6
            width: 168; height: 28
            color: Core.c.background
            border.width: 1; border.color: Core.c.accent
            Row {
                anchors { left: parent.left; leftMargin: 6; verticalCenter: parent.verticalCenter }
                spacing: 8
                Rectangle { width: 18; height: 18; color: cg.colore; border.width: 1; border.color: Core.c.text }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: cg.colore.toUpperCase()
                    color: Core.c.text
                    font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text"); font.weight: Font.Bold
                }
            }
        }
    }

    // suggerimento in alto, su un fondo: leggibile su qualunque schermo
    Rectangle {
        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 14 }
        width: aiuto.implicitWidth + 24; height: 28
        color: Core.alfa(Core.c.background, 0.9)
        border.width: 1; border.color: Core.c.accent
        // non sotto la lente
        opacity: lente.y < y + height + 10 && lente.x + lente.width > x && lente.x < x + width ? 0.15 : 1
        Text {
            id: aiuto
            anchors.centerIn: parent
            text: Core.tr("ui.contagocce_aiuto")
            color: Core.c.text
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        }
    }

    Item {
        focus: true
        anchors.fill: parent
        Keys.onPressed: event => {
            const passo = (event.modifiers & Qt.ShiftModifier) ? 10 : 1
            if (event.key === Qt.Key_Escape) Core.chiudiContagocce("")
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) cg.scegli()
            else if (event.key === Qt.Key_Left) { cg.px = Math.max(0, cg.px - passo); cg.leggi() }
            else if (event.key === Qt.Key_Right) { cg.px = Math.min(foto.sourceSize.width - 1, cg.px + passo); cg.leggi() }
            else if (event.key === Qt.Key_Up) { cg.py = Math.max(0, cg.py - passo); cg.leggi() }
            else if (event.key === Qt.Key_Down) { cg.py = Math.min(foto.sourceSize.height - 1, cg.py + passo); cg.leggi() }
            else return
            event.accepted = true
        }
    }
}
