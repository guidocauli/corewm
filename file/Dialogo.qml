// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Dialoghi modali dentro la finestra: chiedere un nome, confermare,
// decidere dei nomi già presenti in una copia.
import QtQuick

Item {
    id: d
    property bool aperto: false
    property string titolo: ""
    property string testo: ""
    property bool campo: false
    property string etichetta: ""
    property var nomi: []
    // [{ testo, accento, pericolo, azione }]
    property var bottoni: []
    property var fatto: null
    signal chiuso()
    visible: aperto
    z: 60

    function chiedi(t, et, valore, f, soloBase) {
        titolo = t; testo = ""; etichetta = et; campo = true; nomi = []; fatto = f
        bottoni = [{ testo: Core.tr("ui.annulla") }, { testo: Core.tr("ui.fm_ok"), accento: true, conferma: true }]
        input.text = valore
        aperto = true
        input.forceActiveFocus()
        // rinominando: selezionato il nome senza estensione
        const i = valore.lastIndexOf(".")
        if (soloBase && i > 0 && !/^\.[^.]*$/.test(valore)) input.select(0, valore.lastIndexOf(".tar.") > 0 ? valore.lastIndexOf(".tar.") : i)
        else input.selectAll()
    }
    function conferma(t, tx, bottone, pericolo, f) {
        titolo = t; testo = tx; campo = false; nomi = []; fatto = f
        bottoni = [{ testo: Core.tr("ui.annulla") }, { testo: bottone, accento: !pericolo, pericolo: pericolo, conferma: true }]
        aperto = true
        tasti.forceActiveFocus()
    }
    function conflitti(l, fai) {
        titolo = Core.tr("ui.fm_conflitti")
        testo = Core.tr("ui.fm_conflitti_testo", l.length)
        campo = false; nomi = l; fatto = null
        bottoni = [{ testo: Core.tr("ui.annulla") },
                   { testo: Core.tr("ui.fm_salta"), azione: () => fai("salta") },
                   { testo: Core.tr("ui.fm_tieni_entrambi"), azione: () => fai("rinomina"), accento: true, conferma: true },
                   { testo: Core.tr("ui.fm_sostituisci"), azione: () => fai("sostituisci"), pericolo: true }]
        aperto = true
        tasti.forceActiveFocus()
    }
    function chiudi() { aperto = false; chiuso() }
    onApertoChanged: if (aperto) Core.risincronizza()
    onNomiChanged: Core.risincronizza()
    function premi(b) {
        const f = fatto, v = input.text.trim()
        if (b.conferma && campo && v === "") return
        chiudi()
        if (b.azione) b.azione()
        else if (b.conferma && f) { if (campo) f(v); else f() }
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.fondo, 0.6) }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: w => w.accepted = true }
    Item {
        id: tasti
        Keys.onEscapePressed: d.chiudi()
        Keys.onReturnPressed: d.premi(d.bottoni.find(b => b.conferma) || {})
        Keys.onEnterPressed: d.premi(d.bottoni.find(b => b.conferma) || {})
    }
    Smussato {
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 520)
        height: col.implicitHeight + 36
        riempimento: Core.c.superficie
        linea: Core.alfa(Core.c.accento, 0.8)
        Column {
            id: col
            x: 18; y: 18
            width: parent.width - 36
            spacing: 12
            Text {
                text: d.titolo.toUpperCase()
                color: Core.c.accento
                font.family: Core.fontTitoli; font.pixelSize: 14; font.bold: true; font.letterSpacing: 3
            }
            Text {
                visible: d.testo !== ""
                width: parent.width
                wrapMode: Text.Wrap
                text: d.testo
                color: Core.c.testo
                font.family: Core.fontMono; font.pixelSize: 12
            }
            Text {
                visible: d.nomi.length > 0
                width: parent.width
                wrapMode: Text.WrapAnywhere
                maximumLineCount: 8
                elide: Text.ElideRight
                text: d.nomi.slice(0, 12).join("\n") + (d.nomi.length > 12 ? "\n…" : "")
                color: Core.c.manutenzione
                font.family: Core.fontMono; font.pixelSize: 11
            }
            CampoTesto {
                id: campoTesto
                visible: d.campo
                width: parent.width
                etichetta: d.etichetta
            }
            Flow {
                width: parent.width
                spacing: 8
                layoutDirection: Qt.RightToLeft
                Repeater {
                    model: d.bottoni.slice().reverse()
                    Pulsante {
                        required property var modelData
                        implicitHeight: 32; dimensione: 12
                        testo: modelData.testo
                        accento: !!modelData.accento
                        colore: modelData.pericolo ? Core.c.critico : Core.c.accento
                        onPremuto: d.premi(modelData)
                    }
                }
            }
        }
    }
    property alias input: campoTesto.input
    Connections {
        target: campoTesto
        function onInvio() { d.premi(d.bottoni.find(b => b.conferma) || {}) }
    }
    Keys.onEscapePressed: chiudi()
}
