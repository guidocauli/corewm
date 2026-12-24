// Core:view — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Esporta l'immagine ritoccata: formato (PNG, JPEG, WebP, TIFF, BMP),
// qualità per JPEG e WebP, misura (le proporzioni restano). Poi si sceglie
// dove con il selettore: apri(nome, cartella, misura, fatto(percorso, formato,
// qualità, misura)).
import QtQuick

Item {
    id: d
    property bool aperto: false
    property var scelta: null                   // il selettore di file
    property var fatto: null
    property string formato: "png"
    property int qualita: 90
    property size originale: Qt.size(1, 1)
    property int larghezza: 1
    property string nome: ""
    property string cartella: ""
    signal chiuso()
    visible: aperto
    z: 85
    readonly property int altezza: Math.max(1, Math.round(larghezza * originale.height / Math.max(1, originale.width)))
    readonly property var formati: [{ id: "png", text: "PNG" }, { id: "jpg", text: "JPEG" }, { id: "webp", text: "WebP" }, { id: "tiff", text: "TIFF" }, { id: "bmp", text: "BMP" }]

    function apri(nome_, cartella_, misura, poi) {
        nome = nome_.replace(/\.[^.]*$/, ""); cartella = cartella_; originale = misura; larghezza = misura.width; fatto = poi
        const e = (nome_.match(/\.([^.]+)$/) || ["", "png"])[1].toLowerCase()
        formato = e === "jpeg" || e === "jpg" ? "jpg" : formati.some(f => f.id === e) ? e : "png"
        campoL.testo = String(larghezza)
        aperto = true
        Core.risincronizza()
    }
    function chiudi() { aperto = false; chiuso() }
    function avanti() {
        const l = parseInt(campoL.testo)
        if (!(l >= 1 && l <= 30000)) { campoL.errore = true; return }
        campoL.errore = false
        larghezza = l
        aperto = false
        const f = fatto, fm = formato, q = qualita, m = Qt.size(larghezza, altezza)
        scelta.apriSalva(cartella, nome + "." + fm, Core.tr("ui.vw_esporta"), p => { if (p && f) f(Core.espandi(p), fm, q, m); d.chiuso() })
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.7) }
    MouseArea { anchors.fill: parent; onClicked: d.chiudi() }
    Smussato {
        anchors.centerIn: parent
        width: Math.min(460, d.width - 32); height: col.implicitHeight + 40
        riempimento: Core.c.panel; linea: Core.c.accent
        onHeightChanged: Core.risincronizza()
        MouseArea { anchors.fill: parent }
        Column {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 20 }
            spacing: 12
            Text { text: Core.tr("ui.vw_esporta"); color: Core.c.accent; font.family: Core.car(16, "titles"); font.pixelSize: Core.px(16, "titles"); font.hintingPreference: Core.nitido(16, "titles"); font.letterSpacing: Core.passo(16, "titles", "", 1); font.weight: Font.Bold }
            Flow {
                width: parent.width; spacing: 6
                Repeater {
                    model: d.formati
                    Pulsante { required property var modelData; testo: modelData.text; dimensione: 12; accento: d.formato === modelData.id; onPremuto: d.formato = modelData.id }
                }
            }
            Row {
                visible: d.formato === "jpg" || d.formato === "webp"
                spacing: 10
                Text { anchors.verticalCenter: parent.verticalCenter; text: Core.tr("ui.vw_qualita", d.qualita); color: Core.c.text; font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles"); width: 120 }
                Cursore { width: 240; anchors.verticalCenter: parent.verticalCenter; da: 10; a: 100; valore: d.qualita; onMosso: v => d.qualita = Math.round(v) }
            }
            Row {
                spacing: 10
                CampoTesto { id: campoL; width: 150; etichetta: Core.tr("ui.vw_larghezza_px"); onInvio: d.avanti() }
                Text {
                    anchors.bottom: parent.bottom; anchors.bottomMargin: 8
                    text: "× " + Math.max(1, Math.round((parseInt(campoL.testo) || 0) * d.originale.height / Math.max(1, d.originale.width))) + " px"
                    color: Core.c.dim_text; font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
                }
            }
            Row {
                anchors.right: parent.right
                spacing: 8
                Pulsante { testo: Core.tr("ui.vw_annulla"); dimensione: 13; onPremuto: d.chiudi() }
                Pulsante { testo: Core.tr("ui.vw_avanti"); dimensione: 13; accento: true; onPremuto: d.avanti() }
            }
        }
    }
}
