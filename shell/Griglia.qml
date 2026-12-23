// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// CoreHack Mono sulla griglia dei pixel. A una scala frazionaria (150%, 125%)
// le aste e la larghezza di una lettera non sono un numero intero di pixel:
// ogni lettera cade in un punto diverso e il testo sembra sfocato. Qui si
// carica una versione del font disegnata per ogni corpo fisico (fonts/griglia,
// una famiglia "CHM 18" per 18 pixel reali) e si dà ai testi:
//   nome(f, px)        la famiglia da usare al posto di f
//   nitido(f, px)      hinting pieno: Qt mette ogni lettera su un pixel intero
//   passo(f, px, e)    la spaziatura che riporta la cella alla sua larghezza,
//                      più e pixel logici (font.letterSpacing dei titoli)
// Altri font, altri corpi o scala 1: tutto resta com'era.
import QtQuick

Item {
    id: g
    // { dir, scale, sizes } da "corewmctl --json theme"; scale 0 = monitor con
    // scale diverse
    property var dati: null
    // la scala della finestra dell'app (devicePixelRatio), più affidabile di
    // quella del tema ma stabile solo dopo l'apertura: vale quando si ferma
    property real finestra: 0
    property real _ferma: 0
    readonly property real scala: _ferma || (dati && dati.scale) || 0
    onFinestraChanged: attesa.restart()
    Timer { id: attesa; interval: 250; onTriggered: g._ferma = g.finestra }

    // i corpi che servono a questa scala
    readonly property var corpi: {
        const r = []
        if (!dati || !dati.dir || !dati.sizes || scala <= 1) return r
        for (let n = 9; n <= 24; n++) if (dati.sizes.indexOf(n * scala) >= 0) r.push(n * scala)
        return r
    }
    // corpo fisico -> famiglia, quando il file è caricato
    property var pronti: ({})
    onCorpiChanged: Qt.callLater(_aggiorna)
    function _aggiorna() {
        const p = {}
        for (let i = 0; i < caricatori.count; i++) {
            const c = caricatori.objectAt(i)
            if (c && c.pronto) p[c.corpo] = "CHM " + c.corpo
        }
        if (JSON.stringify(p) !== JSON.stringify(pronti)) pronti = p
    }
    Instantiator {
        id: caricatori
        model: g.corpi
        delegate: Item {
            required property var modelData
            readonly property real corpo: modelData
            readonly property bool pronto: normale.status === FontLoader.Ready && grassetto.status === FontLoader.Ready
            onProntoChanged: Qt.callLater(g._aggiorna)
            FontLoader { id: normale; source: "file://" + g.dati.dir + "/CHM-" + modelData + ".ttf" }
            FontLoader { id: grassetto; source: "file://" + g.dati.dir + "/CHM-" + modelData + "b.ttf" }
        }
    }

    function nome(f, px) { return (f === "CoreHack Mono" && pronti[px * scala]) || f }
    function nitido(f, px) { return f === "CoreHack Mono" && pronti[px * scala] ? Font.PreferFullHinting : Font.PreferDefaultHinting }
    function passo(f, px, e) {
        if (f !== "CoreHack Mono" || !pronti[px * scala]) return e || 0
        // la cella del font (genfont_griglia.py); con l'hinting pieno Qt
        // arrotonda l'avanzamento a un pixel logico
        const cella = Math.round(0.55 * px * scala) / scala
        // Qt tiene 1/64 di pixel e tronca: per eccesso, o le lettere scalano
        // di un pixel a sinistra
        const p = cella - Math.round(cella) + Math.round((e || 0) * scala) / scala
        return Math.ceil(p * 64 - 0.001) / 64
    }
}
