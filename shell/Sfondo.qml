// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Sfondo di uno schermo, sul livello di fondo (sotto le finestre).
// [wallpapers] in corewm.toml: una voce per monitor (DP-1 = "…") e "all" per
// gli altri. Valori:
//   "#rrggbb"                              tinta unita
//   "gradient:#rrggbb,#rrggbb[,ANGOLO]"    sfumatura (0 = dall'alto in basso,
//                                          90 = da sinistra a destra)
//   "PERCORSO[|modo]"                      immagine; modo fill (predefinito),
//                                          fit, stretch, center, tile
//   "CARTELLA/[|modo][|every=MIN][|shuffle]"  immagini della cartella a turno
//   "neon:TRAMA[|cell=N][|seed=N][|glow=N]"  trama a esagoni con i colori del
//                                          tema (network, cells, horizon, nodes)
//   "theme"                                solo il colore di fondo del tema
//   "default"                              lo sfondo di serie (anche se "all" dice altro)
// Senza voce c'è lo sfondo di serie (sfondi/corewm-griglia.png, affiancato).
// Impostazioni → Schermi → Sfondi, e Inti → Sfondi.
//
// Carico: niente animazioni continue. Con una cartella l'immagine cambia
// ogni N minuti (dissolvenza di una durata d'animazione del tema, 0 = secca);
// tra un cambio e l'altro il livello non si ridisegna.
import QtQuick
import QtQuick.Shapes
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

PanelWindow {
    id: sfondo
    required property var modelData
    screen: modelData

    // la voce del monitor, altrimenti quella per tutti
    readonly property string voce: {
        const t = Core.config.wallpapers || {}
        const v = t[modelData.name] || t["all"] || ""
        return v === "theme" ? "" : (v && v !== "default" ? v : Core.sfondoDiSerie)
    }
    readonly property bool tinta: voce.indexOf("#") === 0
    readonly property bool sfumata: voce.indexOf("gradient:") === 0
    // al neon: la disegna corewmctl wallpaper alla misura dello schermo, con i
    // colori del tema; se cambiano, un altro disegno prende il posto di questo
    readonly property bool neon: voce.indexOf("neon:") === 0
    property string disegnato: ""
    readonly property string richiesta: neon && width > 0 && height > 0
        ? [voce, "--size", Math.round(width * modelData.devicePixelRatio) + "x" + Math.round(height * modelData.devicePixelRatio),
           "--colors", [Core.c.background, Core.c.panel, Core.c.inactive_line, Core.c.accent, Core.c.critical].join(",")].join("\n") : ""
    // la misura arriva in più passi all'avvio: si aspetta che stia ferma
    onRichiestaChanged: if (neon) attesaNeon.restart(); else disegnato = ""
    Timer {
        id: attesaNeon
        interval: 120
        onTriggered: { procNeon.running = false; procNeon.command = [Core.ctl, "wallpaper"].concat(sfondo.richiesta.split("\n")); procNeon.running = true }
    }
    Process {
        id: procNeon
        stdout: StdioCollector { onStreamFinished: { const p = text.trim(); if (p && sfondo.neon) sfondo.disegnato = p } }
        stderr: StdioCollector { onStreamFinished: if (text.trim()) console.warn("corewm: sfondo:", text.trim()) }
    }
    readonly property var parti: voce.split("|")
    readonly property string base: {
        if (!voce || tinta || sfumata || neon) return ""
        let p = parti[0]
        if (p.indexOf("~/") === 0) p = (Quickshell.env("HOME") || "") + p.slice(1)
        return p.replace(/^file:\/\//, "")
    }
    // una cartella: le sue immagini a turno
    readonly property bool cartella: base !== "" && base.slice(-1) === "/"
    // modi anche con i nomi italiani delle versioni precedenti
    readonly property var nomiModi: ({ riempi: "fill", adatta: "fit", estendi: "stretch", centra: "center", affianca: "tile" })
    readonly property string modo: {
        for (const o of parti.slice(1)) {
            const m = nomiModi[o] || o
            if (["fill", "fit", "stretch", "center", "tile"].indexOf(m) >= 0) return m
        }
        return "fill"
    }
    readonly property int ogni: {
        for (const o of parti.slice(1)) if (o.indexOf("every=") === 0) return Math.max(1, Number(o.slice(6)) || 30)
        return 30
    }
    readonly property bool aCaso: parti.indexOf("shuffle") > 0
    // sfumatura: due colori e angolo
    readonly property var sfumatura: {
        if (!sfumata) return null
        const p = voce.slice(9).split(",")
        return { da: p[0] || "#000000", a: p[1] || "#000000", angolo: Number(p[2] || 0) }
    }

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: tinta ? voce : (sfumata ? sfumatura.da : Core.c.background)
    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "corewm-sfondo"

    // --- sfumatura: una forma ferma, si ridisegna solo se cambia ---------------
    Shape {
        anchors.fill: parent
        visible: sfondo.sfumata
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            id: tracciato
            strokeColor: "transparent"
            // angolo 0: dall'alto in basso; 90: da sinistra a destra
            readonly property real r: (sfondo.sfumatura ? sfondo.sfumatura.angolo : 0) * Math.PI / 180
            readonly property real cx: sfondo.width / 2
            readonly property real cy: sfondo.height / 2
            // mezza lunghezza della sfumatura: copre lo schermo a ogni angolo
            readonly property real l: (Math.abs(sfondo.width * Math.sin(r)) + Math.abs(sfondo.height * Math.cos(r))) / 2
            fillGradient: LinearGradient {
                x1: tracciato.cx - Math.sin(tracciato.r) * tracciato.l; y1: tracciato.cy - Math.cos(tracciato.r) * tracciato.l
                x2: tracciato.cx + Math.sin(tracciato.r) * tracciato.l; y2: tracciato.cy + Math.cos(tracciato.r) * tracciato.l
                GradientStop { position: 0; color: sfondo.sfumatura ? sfondo.sfumatura.da : "black" }
                GradientStop { position: 1; color: sfondo.sfumatura ? sfondo.sfumatura.a : "black" }
            }
            PathRectangle { x: 0; y: 0; width: sfondo.width; height: sfondo.height }
        }
    }

    // --- immagini della cartella ------------------------------------------------
    FolderListModel {
        id: elenco
        folder: sfondo.cartella ? Core.urlCartella(sfondo.base) : ""
        nameFilters: ["*.png", "*.jpg", "*.jpeg", "*.webp", "*.bmp", "*.PNG", "*.JPG", "*.JPEG", "*.WEBP"]
        showDirs: false
        sortField: FolderListModel.Name
        onStatusChanged: if (status === FolderListModel.Ready) sfondo.prossima(true)
    }
    property int indice: -1
    property string corrente: ""
    function prossima(inizio) {
        const n = elenco.count
        if (!cartella || n === 0) { corrente = ""; return }
        if (aCaso) {
            let i = Math.floor(Math.random() * n)
            if (n > 1 && i === indice) i = (i + 1) % n
            indice = i
        } else indice = inizio && indice < 0 ? 0 : (indice + 1) % n
        corrente = Core.urlDi(elenco.get(indice, "filePath"))
    }
    onCartellaChanged: { indice = -1; corrente = "" }
    onBaseChanged: indice = -1
    Timer {
        interval: sfondo.ogni * 60000
        running: sfondo.cartella && elenco.count > 1
        repeat: true
        onTriggered: sfondo.prossima(false)
    }

    readonly property string percorso: neon ? (disegnato ? "file://" + disegnato : "") : cartella ? corrente : (base ? Core.urlDi(base) : "")

    // due immagini: la nuova si carica in quella libera, compare sopra la
    // vecchia (in dissolvenza) e poi la vecchia si libera
    function carica() {
        if (percorso === "") { a.source = ""; b.source = ""; a.sopra = false; b.sopra = false; return }
        if (a.source == percorso || b.source == percorso) return
        const libera = a.sopra ? b : a
        libera.source = percorso
    }
    onPercorsoChanged: carica()
    Component.onCompleted: carica()
    function pronta(im, altra) {
        if (im.status !== Image.Ready || im.source != percorso) return
        altra.sopra = false
        im.sopra = true
        im.opacity = 1
    }
    function apparsa(im, altra) { if (im.sopra && im.opacity === 1 && altra.source != "") altra.source = "" }

    component Strato: Image {
        id: im
        anchors.fill: parent
        property bool sopra: false
        visible: source != "" && status === Image.Ready
        z: sopra ? 1 : 0
        opacity: 0
        Behavior on opacity { enabled: Core.anim > 0 && im.sopra; NumberAnimation { duration: Math.max(Core.anim * 4, 300) } }
        // un'immagine nuova parte trasparente (senza animazione: non è sopra)
        onSourceChanged: if (!sopra) opacity = 0
        asynchronous: true
        cache: false
        smooth: true
        // l'immagine decodificata alla misura dello schermo, non intera
        sourceSize: sfondo.modo === "tile" || sfondo.modo === "center"
            ? undefined : Qt.size(sfondo.width * sfondo.modelData.devicePixelRatio, sfondo.height * sfondo.modelData.devicePixelRatio)
        fillMode: ({ fill: Image.PreserveAspectCrop, fit: Image.PreserveAspectFit, stretch: Image.Stretch,
                     center: Image.Pad, tile: Image.Tile })[sfondo.modo] || Image.PreserveAspectCrop
    }
    Strato {
        id: a
        onStatusChanged: { if (status === Image.Error) console.warn("corewm: sfondo non leggibile:", source); sfondo.pronta(a, b) }
        onOpacityChanged: sfondo.apparsa(a, b)
    }
    Strato {
        id: b
        onStatusChanged: { if (status === Image.Error) console.warn("corewm: sfondo non leggibile:", source); sfondo.pronta(b, a) }
        onOpacityChanged: sfondo.apparsa(b, a)
    }
}
