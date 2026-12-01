// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Icona nitida: si chiede al tema (o al file SVG) esattamente la misura in
// pixel fisici dello schermo, scala frazionaria compresa. Così il tema sceglie
// la variante giusta (CoreHack Neon ha le "piccole" fino a 32 px) e non si
// ingrandisce né si rimpicciolisce un'immagine già disegnata.
import QtQuick
import QtQuick.Window

Image {
    id: icona
    property real lato: 16
    width: lato
    height: lato
    readonly property int px: Math.max(1, Math.ceil(lato * (Screen.devicePixelRatio || 1)))
    sourceSize: Qt.size(px, px)
    fillMode: Image.PreserveAspectFit
    smooth: true
    asynchronous: false
    visible: source != "" && status !== Image.Error
}
