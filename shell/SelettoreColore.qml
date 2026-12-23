// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Selettore di colore: anteprima, valore #rrggbb, cursori RGB o HSL e
// contagocce con lente. "Applica" emette scelto("#rrggbb").
import QtQuick

Column {
    id: sel
    // colore di partenza (#rrggbb)
    property string valore: "#19f0ff"
    property string modo: "hsl"
    // il contagocce c'è solo nella shell (Inti lo nasconde)
    property bool conContagocce: true
    signal scelto(string colore)
    spacing: 8

    // stato: rgb e hsl in 0..1; la tinta resta anche quando il grigio la perde
    property real r: 0
    property real g: 0
    property real b: 0
    property real h: 0
    property real s: 0
    property real l: 0
    readonly property color colore: Qt.rgba(r, g, b, 1)
    readonly property string esadecimale: {
        const x = v => ("0" + Math.round(v * 255).toString(16)).slice(-2)
        return "#" + x(r) + x(g) + x(b)
    }

    function daEsadecimale(t) {
        t = String(t || "").trim().toLowerCase()
        if (!/^#[0-9a-f]{6}$/.test(t)) return false
        const c = Qt.color(t)
        r = c.r; g = c.g; b = c.b
        daRgb()
        return true
    }
    function daRgb() {
        const c = Qt.rgba(r, g, b, 1)
        if (c.hslHue >= 0) h = c.hslHue
        s = c.hslSaturation; l = c.hslLightness
        campo.testo = esadecimale
    }
    function daHsl() {
        const c = Qt.hsla(h, s, l, 1)
        r = c.r; g = c.g; b = c.b
        campo.testo = esadecimale
    }
    Component.onCompleted: daEsadecimale(valore)
    onValoreChanged: daEsadecimale(valore)

    // cursore con la traccia sfumata: f(t) dà il colore della traccia in t
    component Traccia: Item {
        id: tr
        property string nome: ""
        property real valore: 0
        property var f: function (t) { return "black" }
        property string testo: ""
        signal mosso(real v)
        width: parent ? parent.width : 300
        height: Core.alto(26)
        Text {
            id: nomeT
            width: 22
            anchors.verticalCenter: parent.verticalCenter
            text: tr.nome
            color: Core.c.dim_text
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text"); font.weight: Font.Bold
        }
        Rectangle {
            id: traccia
            anchors { left: nomeT.right; right: numero.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
            height: 14
            border.width: 1; border.color: Core.c.inactive_line
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: tr.f(0.0) }
                GradientStop { position: 1 / 6; color: tr.f(1 / 6) }
                GradientStop { position: 2 / 6; color: tr.f(2 / 6) }
                GradientStop { position: 3 / 6; color: tr.f(3 / 6) }
                GradientStop { position: 4 / 6; color: tr.f(4 / 6) }
                GradientStop { position: 5 / 6; color: tr.f(5 / 6) }
                GradientStop { position: 1.0; color: tr.f(1.0) }
            }
            Rectangle {
                x: tr.valore * (traccia.width - width)
                anchors.verticalCenter: parent.verticalCenter
                width: 8; height: Core.alto(22)
                color: tr.f(tr.valore)
                border.width: 2; border.color: Core.c.text
            }
            MouseArea {
                anchors { fill: parent; topMargin: -6; bottomMargin: -6 }
                cursorShape: Qt.PointingHandCursor
                function a(x) { tr.mosso(Math.max(0, Math.min(1, x / Math.max(1, width)))) }
                onPressed: mouse => a(mouse.x)
                onPositionChanged: mouse => { if (pressed) a(mouse.x) }
                // durante lo scorrimento della pagina la rotella è della pagina
                onWheel: wheel => {
                    if (Core.paginaInScorrimento()) { wheel.accepted = false; Core.segnaScorrimento(); return }
                    tr.mosso(Math.max(0, Math.min(1, tr.valore + (wheel.angleDelta.y > 0 ? 1 : -1) / 255)))
                }
            }
        }
        Text {
            id: numero
            width: 44
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            horizontalAlignment: Text.AlignRight
            text: tr.testo
            color: Core.c.text
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        }
    }

    Row {
        spacing: 10
        // anteprima: il colore sulla tavolozza del tema
        Smussato {
            width: 64; height: 64
            riempimento: sel.colore
            linea: Core.c.text
            smusso: 8
        }
        Column {
            spacing: 6
            Row {
                spacing: 6
                CampoTesto {
                    id: campo
                    width: 120
                    onInvio: if (!sel.daEsadecimale(testo)) errore = true; else errore = false
                    onModificato: if (sel.daEsadecimale(testo)) errore = false
                }
                Pulsante {
                    visible: sel.conContagocce
                    implicitHeight: Core.alto(30); dimensione: 11
                    testo: Core.tr("ui.contagocce")
                    onPremuto: Core.apriContagocce(function (c) { sel.daEsadecimale(c) })
                }
            }
            Row {
                spacing: 4
                Repeater {
                    model: ["rgb", "hsl"]
                    Pulsante {
                        required property var modelData
                        implicitHeight: Core.alto(24); dimensione: 11
                        testo: modelData.toUpperCase()
                        accento: sel.modo === modelData
                        onPremuto: sel.modo = modelData
                    }
                }
            }
        }
    }

    // RGB
    Column {
        visible: sel.modo === "rgb"
        width: sel.width
        spacing: 4
        Traccia {
            nome: "R"; valore: sel.r; testo: Math.round(sel.r * 255)
            f: function (t) { return Qt.rgba(t, sel.g, sel.b, 1) }
            onMosso: v => { sel.r = v; sel.daRgb() }
        }
        Traccia {
            nome: "G"; valore: sel.g; testo: Math.round(sel.g * 255)
            f: function (t) { return Qt.rgba(sel.r, t, sel.b, 1) }
            onMosso: v => { sel.g = v; sel.daRgb() }
        }
        Traccia {
            nome: "B"; valore: sel.b; testo: Math.round(sel.b * 255)
            f: function (t) { return Qt.rgba(sel.r, sel.g, t, 1) }
            onMosso: v => { sel.b = v; sel.daRgb() }
        }
    }
    // HSL
    Column {
        visible: sel.modo === "hsl"
        width: sel.width
        spacing: 4
        Traccia {
            nome: "H"; valore: sel.h; testo: Math.round(sel.h * 360) + "°"
            f: function (t) { return Qt.hsla(Math.min(t, 0.999), Math.max(sel.s, 0.6), 0.5, 1) }
            onMosso: v => { sel.h = Math.min(v, 0.999); sel.daHsl() }
        }
        Traccia {
            nome: "S"; valore: sel.s; testo: Math.round(sel.s * 100) + "%"
            f: function (t) { return Qt.hsla(sel.h, t, sel.l, 1) }
            onMosso: v => { sel.s = v; sel.daHsl() }
        }
        Traccia {
            nome: "L"; valore: sel.l; testo: Math.round(sel.l * 100) + "%"
            f: function (t) { return Qt.hsla(sel.h, sel.s, t, 1) }
            onMosso: v => { sel.l = v; sel.daHsl() }
        }
    }
    Pulsante {
        implicitHeight: Core.alto(30); dimensione: 12
        accento: true
        testo: Core.tr("ui.applica") + "  " + sel.esadecimale
        onPremuto: sel.scelto(sel.esadecimale)
    }
}
