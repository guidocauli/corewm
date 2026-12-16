// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Linguette sul bordo destro. Lo spazio occupato è riservato, così le
// tessere non ci finiscono sotto; l'area vuota lascia passare i clic.
import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland

PanelWindow {

    // sul monitor principale: lo schermo lo dà shell.qml, che ricrea la
    // finestra quando il principale cambia (non la sposta da viva)
    id: striscia
    anchors { top: true; bottom: true; right: true }
    implicitWidth: 34
    exclusiveZone: 34
    color: "transparent"
    WlrLayershell.namespace: "corewm-linguette"
    mask: Region { item: colonna }

    // altezza di una linguetta: 134 px, meno se lo schermo è basso (scala alta)
    readonly property real alta: Math.max(70, Math.min(134, (striscia.height - 40) / voci.length - 8))

    // terminali aperti (tutti gli spazi), per l'elenco della linguetta Terminale
    readonly property var terminaliNoti: ["foot", "footclient", "kitty", "alacritty", "org.wezfurlong.wezterm", "xterm", "uxterm",
        "org.gnome.terminal", "gnome-terminal", "org.gnome.console", "konsole", "org.kde.konsole", "xfce4-terminal",
        "terminator", "tilix", "com.gexperts.tilix", "st", "urxvt", "ghostty", "com.mitchellh.ghostty", "corewm-scratch"]
    function terminaliAperti() {
        return ToplevelManager.toplevels.values.filter(t => {
            const id = (t.appId || "").toLowerCase()
            if (terminaliNoti.indexOf(id) >= 0) return true
            const e = Core.app(t.appId)
            return !!(e && e.categories && e.categories.indexOf("TerminalEmulator") >= 0)
        })
    }

    readonly property var voci: [
        { id: "terminal", key: "ui.linguetta_terminale" },
        { id: "notifications", key: "ui.linguetta_notifiche" },
        { id: "clipboard",   key: "ui.linguetta_appunti" },
        { id: "host",      key: "ui.linguetta_host" },
        { id: "notes",      key: "ui.linguetta_note" },
        { id: "audio",      key: "ui.linguetta_audio" }
    ].concat(Core.calendario ? [{ id: "calendar", key: "ui.linguetta_calendario" }] : [])

    Column {
        id: colonna
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        spacing: 8

        Repeater {
            model: striscia.voci
            Item {
                id: voce
                required property var modelData
                readonly property bool aperta: Core.linguetta === modelData.id
                readonly property int contatore: modelData.id === "notifications" ? Core.quanteNotifiche : 0
                width: 34; height: striscia.alta

                Shape {
                    anchors.fill: parent
                    // antialiasing senza framebuffer MSAA: leggero anche senza GPU
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        id: pathLinguetta
                        readonly property color pieno: Core.forza(voce.aperta ? Core.c.accent
                                 : (voce.contatore > 0 && Core.critiche > 0 ? Core.c.critical
                                 : (area.containsMouse ? Core.alfa(Core.c.accent, 0.3) : Core.c.panel)))
                        // gradiente chiaro-scuro lungo la linguetta
                        fillGradient: LinearGradient {
                            x1: 0; y1: 0; x2: 0; y2: voce.height
                            GradientStop { position: 0; color: Core.piuChiaro(pathLinguetta.pieno) }
                            GradientStop { position: 1; color: Core.piuScuro(pathLinguetta.pieno) }
                        }
                        strokeColor: "transparent"
                        // trapezio con il lato lungo verso lo schermo
                        PathPolyline {
                            path: [Qt.point(0, 10), Qt.point(34, 0), Qt.point(34, voce.height), Qt.point(0, voce.height - 10), Qt.point(0, 10)]
                        }
                    }
                }
                // icona della linguetta, in basso (su fondo scuro quando è aperta)
                readonly property string icona: Core.icona("tab-" + modelData.id)
                Item {
                    id: iconaL
                    visible: voce.icona !== "" && striscia.alta >= 96
                    anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 10 }
                    width: 24; height: 24
                    Rectangle {
                        anchors.fill: parent
                        visible: voce.aperta
                        radius: 3
                        color: Core.c.background
                    }
                    Icona {
                        anchors.centerIn: parent
                        lato: 20
                        source: voce.icona
                    }
                }
                // il nome sta nello spazio libero tra contatore e icona: se non
                // ci entra si rimpicciolisce invece di finire sotto di loro
                readonly property real sopraUsato: voce.contatore > 0 && !iconaL.visible ? 35 : 8
                readonly property real sottoUsato: iconaL.visible ? (voce.contatore > 0 ? 48 : 38) : 6
                Text {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: (voce.sopraUsato - voce.sottoUsato) / 2
                    width: Math.max(10, voce.height - voce.sopraUsato - voce.sottoUsato)
                    horizontalAlignment: Text.AlignHCenter
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: 7
                    rotation: -90
                    text: Core.tr(voce.modelData.key)
                    color: voce.aperta || (voce.contatore > 0 && Core.critiche > 0) ? Core.c.background : Core.c.accent
                    font.family: Core.fontTitoli; font.pixelSize: striscia.alta < 115 ? 11 : 13; font.weight: Font.Bold
                    font.letterSpacing: striscia.alta < 115 || voce.contatore > 0 ? 1 : 2
                }
                // contatore: sull'angolo dell'icona (o in alto senza icona), così
                // il nome della linguetta ha tutto lo spazio
                Hex {
                    visible: voce.contatore > 0
                    x: iconaL.visible ? iconaL.x + iconaL.width - 14 : (parent.width - width) / 2
                    y: iconaL.visible ? iconaL.y - 10 : 12
                    width: 22; height: 19
                    riempimento: Core.c.critical
                    Text {
                        anchors.centerIn: parent
                        text: voce.contatore > 9 ? "9+" : voce.contatore
                        color: Core.c.background
                        font.family: Core.fontMono; font.pixelSize: 11; font.weight: Font.Bold
                    }
                }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { attesa.stop(); terminali.chiudi(); Core.alternaLinguetta(voce.modelData.id) }
                    // linguetta Terminale: fermandosi sopra compare l'elenco dei terminali aperti
                    onContainsMouseChanged: {
                        if (voce.modelData.id !== "terminal") return
                        if (containsMouse) attesa.restart(); else attesa.stop()
                    }
                }
                Timer {
                    id: attesa
                    interval: 450
                    onTriggered: if (striscia.terminaliAperti().length > 0) terminali.apriSenzaFretta()
                }
                MenuNext {
                    id: terminali
                    sopra: voce
                    aSinistra: true
                    larghezza: 300
                    titolo: Core.tr("ui.terminali_aperti")
                    voci: voce.modelData.id !== "terminal" ? [] : striscia.terminaliAperti().map(t => ({
                        text: (t.activated ? "▸ " : "") + (t.title || t.appId) + (t.minimized ? " ·" : ""),
                        azione: () => t.activate()
                    })).concat([{ separatore: true },
                                { text: "+ " + Core.tr("ui.terminale_nuovo"), azione: () => Core.apriTerminale() }])
                }
            }
        }
    }
}
