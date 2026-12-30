// Core:Zettel — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Dialogo con un campo (e, se serve, un secondo campo per la cartella):
// nuova nota, rinomina. apri({ titolo, etichetta, valore, cartella,
// tag, aiuto, bottone, azione(valore, cartella, tag) }): cartella e tag si
// chiedono solo se ci sono. Invio conferma, Esc annulla.
import QtQuick
import Quickshell

Item {
    id: d
    property bool aperto: false
    property var opz: ({})
    property var scelta: null               // il selettore comune (SceltaFile)
    signal chiuso()
    visible: aperto
    z: 75

    function apri(o) {
        opz = o
        campo.testo = o.valore || ""
        campoCartella.testo = o.cartella || ""
        campoTag.metti(o.tag)
        campo.errore = false
        aperto = true
        campo.input.forceActiveFocus()
        campo.input.selectAll()
        Core.risincronizza()
    }
    function chiudi() { aperto = false; chiuso() }
    function riprendiFuoco() { campoCartella.input.forceActiveFocus() }
    // la cartella scelta torna relativa al vault (fuori dal vault non vale)
    function sfoglia() {
        const casa = Quickshell.env("HOME") || "/"
        const base = Core.info.dir
        const rel = campoCartella.testo.trim().replace(/^\/+|\/+$/g, "")
        d.scelta.apriCartella(rel ? base + "/" + rel : base, "", p => {
            const ass = (p.indexOf("~") === 0 ? casa + p.slice(1) : p).replace(/\/+$/, "")
            if (ass === base) { campoCartella.testo = ""; return }
            if (ass.indexOf(base + "/") !== 0) { Core.errore = Core.tr("ui.zk_fuori_cartella"); campoCartella.errore = true; return }
            campoCartella.testo = ass.slice(base.length + 1)
        })
    }
    function conferma() {
        const v = campo.testo.trim()
        if (!v) { campo.errore = true; return }
        // un tag scritto e non ancora aggiunto vale; se è sbagliato si resta qui
        if (opz.tag !== undefined && !campoTag.raccogli()) { campoTag.input.forceActiveFocus(); return }
        const a = opz.azione, c = campoCartella.testo.trim(), t = campoTag.tag
        chiudi()
        if (a) a(v, c, t)
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.7) }
    MouseArea { anchors.fill: parent; onClicked: d.chiudi() }
    Smussato {
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 520); height: colonna.implicitHeight + 40
        riempimento: Core.c.panel; linea: Core.c.accent
        onHeightChanged: Core.risincronizza()
        MouseArea { anchors.fill: parent }
        Column {
            id: colonna
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 20 }
            spacing: 14
            Text {
                text: d.opz.titolo || ""; color: Core.c.accent
                font.family: Core.car(16, "titles"); font.pixelSize: Core.px(16, "titles"); font.hintingPreference: Core.nitido(16, "titles"); font.letterSpacing: Core.passo(16, "titles", "", 1); font.weight: Font.Bold
            }
            CampoTesto {
                id: campo
                width: parent.width
                etichetta: d.opz.etichetta || ""
                aiuto: d.opz.aiuto || ""
                mono: false
                onInvio: d.conferma()
                Keys.onEscapePressed: d.chiudi()
            }
            CampoTag {
                id: campoTag
                visible: d.opz.tag !== undefined
                width: parent.width
                onInvio: d.conferma()
                onEsci: d.chiudi()
            }
            Item {
                visible: d.opz.cartella !== undefined
                width: parent.width
                height: campoCartella.height
                CampoTesto {
                    id: campoCartella
                    width: parent.width - sfoglia.width - 8
                    etichetta: Core.tr("ui.zk_cartella")
                    aiuto: Core.tr("ui.zk_cartella_aiuto")
                    onInvio: d.conferma()
                    Keys.onEscapePressed: d.chiudi()
                }
                // una sottocartella del vault, scelta col selettore comune
                Pulsante {
                    id: sfoglia
                    anchors.right: parent.right
                    y: campoCartella.children[0].visible ? campoCartella.children[0].height + campoCartella.spacing : 0
                    height: Core.alto(34)
                    testo: Core.tr("ui.sfoglia"); dimensione: 12
                    visible: !!d.scelta
                    onPremuto: d.sfoglia()
                }
            }
            Row {
                anchors.right: parent.right
                spacing: 8
                Pulsante { testo: Core.tr("ui.annulla"); dimensione: 13; onPremuto: d.chiudi() }
                Pulsante { testo: d.opz.bottone || "OK"; dimensione: 13; accento: true; onPremuto: d.conferma() }
            }
        }
    }
}
