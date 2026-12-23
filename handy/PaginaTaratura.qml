// Core:handy — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Taratura: una sequenza di passi guidati (mano ferma, indice che punta
// nelle quattro direzioni, colpi per sfogliare, gesti fermi), registrati dal
// motore senza fare azioni; poi le soglie misurate sulla mano e sulla webcam
// di chi la usa, con quanto si riconosce passo per passo. Si applicano solo
// con «Applica».
import QtQuick

Flickable {
    BarraScorrimento {}
    id: pag
    clip: true
    contentHeight: col.height + 20
    boundsBehavior: Flickable.StopAtBounds
    Component.onCompleted: Core.guarda = true
    Component.onDestruction: Core.guarda = false
    readonly property var v: Core.vivo
    readonly property bool fresco: Core.acceso && v.time !== undefined && Date.now() / 1000 - v.time < 3
    readonly property bool inCorso: Core.faseTaratura === "prepara" || Core.faseTaratura === "registra" || Core.faseTaratura === "calcola"
    readonly property var passo: Core.passoTaratura >= 0 ? Core.passiTaratura[Core.passoTaratura] : null

    Column {
        id: col
        width: Math.min(pag.width, 720)
        spacing: 12

        Titoletto { width: col.width; testo: "ui.hd_sez_taratura" }
        Text {
            width: col.width; wrapMode: Text.WordWrap
            text: Core.tr("ui.hd_tara_aiuto")
            color: Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
        Text {
            visible: !Core.acceso
            width: col.width; wrapMode: Text.WordWrap
            text: Core.tr("ui.hd_tara_motore")
            color: Core.c.maintenance
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        }
        Row {
            spacing: 10
            Pulsante {
                implicitHeight: Core.alto(32); dimensione: 12
                enabled: Core.acceso && !pag.inCorso
                testo: Core.tr(Core.faseTaratura === "fatto" ? "ui.hd_tara_ripeti" : "ui.hd_tara_inizia")
                onPremuto: Core.iniziaTaratura()
            }
            Pulsante {
                visible: pag.inCorso || Core.faseTaratura === "errore"
                implicitHeight: Core.alto(32); dimensione: 12
                testo: Core.tr("ui.hd_tara_annulla")
                onPremuto: Core.annullaTaratura()
            }
        }

        // --- il passo in corso: che cosa fare, conto alla rovescia ----------------
        Smussato {
            visible: pag.inCorso && pag.passo !== null
            // contentHeight: l'altezza del testo già andato a capo
            width: col.width; height: riga1.contentHeight + (riga2.visible ? 8 + riga2.contentHeight : 0) + 36
            riempimento: Core.c.surface
            linea: Core.faseTaratura === "registra" ? Core.c.accent : Core.c.inactive_line
            smusso: 8
            Column {
                id: istruzione
                x: 16; y: 18
                width: col.width - 32
                spacing: 8
                Text {
                    id: riga1
                    text: Core.faseTaratura === "calcola" ? Core.tr("ui.hd_tara_calcolo")
                        : Core.tr("ui.hd_tara_passo", Core.passoTaratura + 1, Core.passiTaratura.length)
                          + "  ·  " + Core.tr(Core.faseTaratura === "prepara" ? "ui.hd_tara_preparati" : "ui.hd_tara_registra", Core.contoTaratura)
                    color: Core.faseTaratura === "registra" ? Core.c.accent : Core.c.dim_text
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                }
                Text {
                    id: riga2
                    visible: Core.faseTaratura !== "calcola"
                    width: col.width - 32; wrapMode: Text.WordWrap
                    text: pag.passo ? Core.tr(pag.passo.key) : ""
                    color: Core.c.text
                    font.family: Core.car(20, "text"); font.pixelSize: Core.px(20, "text"); font.hintingPreference: Core.nitido(20, "text"); font.letterSpacing: Core.passo(20, "text")
                }
            }
        }
        Text {
            visible: Core.faseTaratura === "errore"
            width: col.width; wrapMode: Text.WordWrap
            text: Core.tr("ui.hd_tara_errore")
            color: Core.c.maintenance
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        }

        // l'anteprima, per vedere che la mano è inquadrata
        Smussato {
            id: riquadro
            visible: Core.acceso && (pag.inCorso || Core.faseTaratura === "")
            width: 412; height: 312
            riempimento: Core.c.surface; linea: Core.c.inactive_line; smusso: 6
            property int mostrata: 0
            readonly property string sorgente: Core.acceso && Core.guarda ? "file://" + Core.fileAnteprima + "?" + Core.giroAnteprima : ""
            onSorgenteChanged: (mostrata === 0 ? img1 : img0).source = sorgente
            Image {
                id: img0
                anchors { fill: parent; margins: 6 }
                fillMode: Image.PreserveAspectFit
                cache: false; asynchronous: true; smooth: false
                visible: riquadro.mostrata === 0
                onStatusChanged: if (status === Image.Ready) riquadro.mostrata = 0
            }
            Image {
                id: img1
                anchors { fill: parent; margins: 6 }
                fillMode: Image.PreserveAspectFit
                cache: false; asynchronous: true; smooth: false
                visible: riquadro.mostrata === 1
                onStatusChanged: if (status === Image.Ready) riquadro.mostrata = 1
            }
        }

        // --- l'esito: quanto si riconosce con le soglie nuove -------------------
        Titoletto { visible: Core.faseTaratura === "fatto"; width: col.width; testo: "ui.hd_tara_esito_titolo" }
        Repeater {
            model: Core.faseTaratura === "fatto" && Core.esitoTaratura ? Core.passiTaratura : []
            Row {
                required property var modelData
                readonly property real quota: Core.esitoTaratura.esiti[modelData.id] || 0
                spacing: 12
                Text {
                    width: 330; elide: Text.ElideRight
                    text: Core.tr(modelData.key + "_breve")
                    color: Core.c.text
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 160; height: 6; radius: 3
                    color: Core.c.inactive_line
                    Rectangle {
                        width: parent.width * parent.parent.quota; height: parent.height; radius: 3
                        color: parent.parent.quota >= 0.8 ? Core.c.accent : Core.c.maintenance
                    }
                }
                Text {
                    text: Math.round(parent.quota * 100) + " %"
                    color: parent.quota >= 0.8 ? Core.c.text : Core.c.maintenance
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                }
            }
        }
        Repeater {
            model: Core.faseTaratura === "fatto" && Core.esitoTaratura ? Core.esitoTaratura.avvisi : []
            Text {
                required property string modelData
                width: col.width; wrapMode: Text.WordWrap
                // nohand:PASSO, returns:PASSO:N, noflick
                readonly property var parti: modelData.split(":")
                readonly property var passo: Core.passiTaratura.find(p => p.id === parti[1])
                text: parti[0] === "nohand" && passo ? Core.tr("ui.hd_tara_avviso_nomano", Core.tr(passo.key + "_breve"))
                      : parti[0] === "returns" && passo ? Core.tr("ui.hd_tara_avviso_ritorni", Core.tr(passo.key + "_breve"), parti[2])
                      : Core.tr("ui.hd_tara_avviso_" + parti[0])
                color: Core.c.maintenance
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }
        }
        Text {
            visible: Core.faseTaratura === "fatto" && !!Core.esitoTaratura
            width: col.width; wrapMode: Text.WordWrap
            text: Core.esitoTaratura ? Core.tr("ui.hd_tara_valori",
                    Math.round(Core.esitoTaratura.taratura.v_quiete * 100), Math.round(Core.esitoTaratura.taratura.v_sfoglia * 100),
                    Math.round(Core.esitoTaratura.taratura.d_sfoglia * 100),
                    Math.round((Core.esitoTaratura.gesti.soglia || Core.conf.gesti.soglia) * 100)) : ""
            color: Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
        Row {
            visible: Core.faseTaratura === "fatto"
            spacing: 10
            Pulsante { implicitHeight: Core.alto(32); dimensione: 12; testo: Core.tr("ui.hd_tara_applica"); onPremuto: Core.applicaTaratura() }
            Pulsante { implicitHeight: Core.alto(32); dimensione: 12; testo: Core.tr("ui.hd_tara_scarta"); onPremuto: Core.annullaTaratura() }
        }
        Item { width: 1; height: 8 }
        Pulsante {
            visible: Core.faseTaratura === ""
            dimensione: 11
            testo: Core.tr("ui.hd_tara_ripristina")
            onPremuto: Core.ripristinaTaratura()
        }
    }
}
