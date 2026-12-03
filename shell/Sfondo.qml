// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Sfondo di uno schermo, sul livello di fondo (sotto le finestre).
// [sfondi] in corewm.toml: una voce per monitor (DP-1 = "…") e "tutti" per
// gli altri. Valore: "#rrggbb" (tinta unita) o "PERCORSO[|modo]", modo
// riempi (predefinito), adatta, estendi, centra, affianca. Senza voce c'è
// lo sfondo di serie (sfondi/corewm-griglia.png, affiancato); "tema" usa
// solo il colore di fondo del tema. Impostazioni → Schermi → Sfondi.
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: sfondo
    required property var modelData
    screen: modelData

    // la voce del monitor, altrimenti quella per tutti
    readonly property string voce: {
        const t = Core.config.wallpapers || {}
        const v = t[modelData.name] || t["tutti"] || ""
        return v === "theme" ? "" : (v || Core.sfondoDiSerie)
    }
    readonly property bool tinta: voce.indexOf("#") === 0
    readonly property string percorso: {
        if (!voce || tinta) return ""
        let p = voce.split("|")[0]
        if (p.indexOf("~/") === 0) p = (Quickshell.env("HOME") || "") + p.slice(1)
        return p.indexOf("file:") === 0 ? p : "file://" + p
    }
    readonly property string modo: voce.indexOf("|") > 0 ? voce.split("|")[1] : "fill"

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: tinta ? voce : Core.c.background
    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "corewm-sfondo"

    Image {
        anchors.fill: parent
        visible: sfondo.percorso !== "" && status === Image.Ready
        source: sfondo.percorso
        asynchronous: true
        cache: false
        smooth: true
        // l'immagine decodificata alla misura dello schermo, non intera
        sourceSize: sfondo.modo === "tile" || sfondo.modo === "center"
            ? undefined : Qt.size(sfondo.width * sfondo.modelData.devicePixelRatio, sfondo.height * sfondo.modelData.devicePixelRatio)
        fillMode: ({
            riempi: Image.PreserveAspectCrop, adatta: Image.PreserveAspectFit,
            estendi: Image.Stretch, centra: Image.Pad, affianca: Image.Tile
        })[sfondo.modo] || Image.PreserveAspectCrop
        onStatusChanged: if (status === Image.Error) console.warn("corewm: sfondo non leggibile:", sfondo.percorso)
    }
}
