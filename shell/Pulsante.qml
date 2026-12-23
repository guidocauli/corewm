// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Pulsante rettangolare con gli angoli in basso a sinistra e in alto a
// destra smussati; "accento" lo rende pieno. Con "icona" l'icona sta sopra
// e il testo, piccolo, sotto (fine sessione).
import QtQuick
import QtQuick.Shapes

Item {
    id: pulsante
    property alias testo: t.text
    property bool accento: false
    property color colore: Core.c.accent
    // contorno sottile come i pulsanti delle barre del titolo delle finestre
    property bool contorno: false
    // dimensione del taglio sugli angoli smussati
    readonly property real taglio: Math.max(3, Math.min(9, height / 3))
    // dimensione del testo; i pulsanti piccoli (icone) la riducono
    property int dimensione: 15
    // icona sopra il testo (percorso; "" = solo testo) e il suo lato
    property string icona: ""
    property int lato: 40
    readonly property bool conIcona: icona !== ""
    signal premuto()
    // lettore dello schermo (AT-SPI): un pulsante con il suo testo
    Accessible.role: Accessible.Button
    Accessible.name: testo
    Accessible.onPressAction: premuto()
    // il puntatore è sopra il pulsante (per i suggerimenti)
    readonly property bool puntato: area.containsMouse
    implicitHeight: conIcona ? lato + t.font.pixelSize + 30 : 34
    // misura del testo alla sua dimensione vera (prima era sempre 15 px: i
    // pulsanti piccoli venivano troppo larghi e uscivano dai pannelli)
    implicitWidth: Math.max(conIcona ? lato + 44 : 0, Math.ceil(misura.advanceWidth + t.font.letterSpacing * misura.text.length) + (dimensione >= 14 ? 44 : 30))

    TextMetrics { id: misura; font.family: Core.car(pulsante.dimensione, "titles"); font.pixelSize: Core.px(pulsante.dimensione, "titles"); font.hintingPreference: Core.nitido(pulsante.dimensione, "titles"); font.letterSpacing: Core.passo(pulsante.dimensione, "titles", "", pulsante.dimensione >= 14 ? 2 : 0); font.weight: Font.Bold; text: t.text }
    activeFocusOnTab: true

    Shape {
        anchors.fill: parent
        // antialiasing senza framebuffer MSAA: leggero anche senza GPU
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            id: forma
            readonly property color pieno: Core.forza(pulsante.accento ? pulsante.colore
                     : (area.containsMouse || pulsante.activeFocus ? Core.alfa(pulsante.colore, 0.25) : Core.c.panel))
            // leggero gradiente dello stesso colore, come i pulsanti delle finestre
            fillGradient: LinearGradient {
                x1: 0; y1: 0; x2: 0; y2: pulsante.height
                GradientStop { position: 0; color: Core.piuChiaro(forma.pieno, Core.gradientePulsanti) }
                GradientStop { position: 1; color: Core.piuScuro(forma.pieno, Core.gradientePulsanti) }
            }
            strokeColor: pulsante.contorno ? Core.forza(pulsante.colore) : "transparent"
            strokeWidth: 1
            joinStyle: ShapePath.MiterJoin
            PathPolyline {
                // angoli smussati: in alto a destra e in basso a sinistra; col
                // contorno la linea sta a mezzo pixel dentro, nitida
                readonly property real o: pulsante.contorno ? 0.5 : 0
                readonly property real r: pulsante.width - o
                readonly property real b: pulsante.height - o
                path: [Qt.point(o, o), Qt.point(r - pulsante.taglio, o),
                       Qt.point(r, o + pulsante.taglio), Qt.point(r, b),
                       Qt.point(o + pulsante.taglio, b), Qt.point(o, b - pulsante.taglio),
                       Qt.point(o, o)]
            }
        }
    }
    // pieno (accento): l'icona, spesso dello stesso colore, su un fondo scuro
    Rectangle {
        visible: pulsante.conIcona && pulsante.accento
        anchors.centerIn: img
        width: pulsante.lato + 14; height: width; radius: width / 2
        color: Core.alfa(Core.c.background, 0.85)
    }
    Image {
        id: img
        visible: pulsante.conIcona
        source: pulsante.icona
        width: pulsante.lato; height: pulsante.lato
        sourceSize: Qt.size(pulsante.lato, pulsante.lato)
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.round((pulsante.height - pulsante.lato - 8 - t.font.pixelSize) / 2)
        asynchronous: true
        smooth: true
    }
    Text {
        id: t
        anchors.centerIn: pulsante.conIcona ? undefined : parent
        anchors.horizontalCenter: pulsante.conIcona ? parent.horizontalCenter : undefined
        y: pulsante.conIcona ? img.y + pulsante.lato + 8 : 0
        width: Math.max(0, pulsante.width - 24)
        horizontalAlignment: Text.AlignHCenter
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: 10
        color: pulsante.accento ? Core.c.background : pulsante.colore
        font.family: Core.car(pulsante.dimensione, "titles")
        font.pixelSize: Core.px(pulsante.dimensione, "titles")
        font.hintingPreference: Core.nitido(pulsante.dimensione, "titles")
        font.letterSpacing: Core.passo(pulsante.dimensione, "titles", "", pulsante.dimensione >= 14 ? 2 : 0)
        font.weight: Font.Bold
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: mouse => { mouse.accepted = true; pulsante.premuto() }
    }
    Keys.onReturnPressed: pulsante.premuto()
    Keys.onSpacePressed: pulsante.premuto()
}
