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
    // campo per una password: testo nascosto, senza togliere gli spazi
    property bool segreto: false
    signal chiuso()
    visible: aperto
    // la tastiera resta nel dialogo aperto
    Modale { attivo: d.aperto }
    z: 60

    function chiedi(t, et, valore, f, soloBase) {
        titolo = t; testo = ""; etichetta = et; campo = true; nomi = []; fatto = f; segreto = false
        bottoni = [{ text: Core.tr("ui.annulla") }, { text: Core.tr("ui.fm_ok"), accent: true, confirm: true }]
        input.text = valore
        aperto = true
        input.forceActiveFocus()
        // rinominando: selezionato il nome senza estensione
        const i = valore.lastIndexOf(".")
        if (soloBase && i > 0 && !/^\.[^.]*$/.test(valore)) input.select(0, valore.lastIndexOf(".tar.") > 0 ? valore.lastIndexOf(".tar.") : i)
        else input.selectAll()
    }
    function chiediPassword(t, tx, f, bottone) {
        titolo = t; testo = tx; etichetta = Core.tr("ui.fm_mount_password"); campo = true; nomi = []; fatto = f; segreto = true
        bottoni = [{ text: Core.tr("ui.annulla") }, { text: bottone || Core.tr("ui.fm_mount_monta"), accent: true, confirm: true }]
        input.text = ""
        aperto = true
        input.forceActiveFocus()
    }
    function conferma(t, tx, bottone, pericolo, f) {
        titolo = t; testo = tx; campo = false; nomi = []; fatto = f
        bottoni = [{ text: Core.tr("ui.annulla") }, { text: bottone, accent: !pericolo, pericolo: pericolo, confirm: true }]
        aperto = true
        tasti.forceActiveFocus()
    }
    function conflitti(l, fai) {
        titolo = Core.tr("ui.fm_conflitti")
        testo = Core.tr("ui.fm_conflitti_testo", l.length)
        campo = false; nomi = l; fatto = null
        bottoni = [{ text: Core.tr("ui.annulla") },
                   { text: Core.tr("ui.fm_salta"), azione: () => fai("skip") },
                   { text: Core.tr("ui.fm_tieni_entrambi"), azione: () => fai("rename"), accent: true, confirm: true },
                   { text: Core.tr("ui.fm_sostituisci"), azione: () => fai("replace"), pericolo: true }]
        aperto = true
        tasti.forceActiveFocus()
    }
    // file eseguibile o script .sh aperto: eseguire (anche nel terminale) o aprire
    function eseguiOApri(nome, fai) {
        titolo = Core.tr("ui.fm_esegui_titolo")
        testo = Core.tr("ui.fm_esegui_testo", nome)
        campo = false; nomi = []; fatto = null
        bottoni = [{ text: Core.tr("ui.annulla") },
                   { text: Core.tr("ui.fm_apri"), azione: () => fai("open") },
                   { text: Core.tr("ui.fm_esegui_terminale"), azione: () => fai("terminal") },
                   { text: Core.tr("ui.fm_esegui"), azione: () => fai("run"), accent: true, confirm: true }]
        aperto = true
        tasti.forceActiveFocus()
    }
    function chiudi() { aperto = false; input.text = ""; chiuso() }
    onApertoChanged: if (aperto) Core.risincronizza()
    onSegretoChanged: input.echoMode = segreto ? TextInput.Password : TextInput.Normal
    onNomiChanged: Core.risincronizza()
    function premi(b) {
        const f = fatto, v = segreto ? input.text : input.text.trim()
        if (b.confirm && campo && v === "") return
        chiudi()
        if (b.azione) b.azione()
        else if (b.confirm && f) { if (campo) f(v); else f() }
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.6) }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: w => w.accepted = true }
    Item {
        id: tasti
        Keys.onEscapePressed: d.chiudi()
        Keys.onReturnPressed: d.premi(d.bottoni.find(b => b.confirm) || {})
        Keys.onEnterPressed: d.premi(d.bottoni.find(b => b.confirm) || {})
    }
    Smussato {
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 520)
        height: col.implicitHeight + 36
        riempimento: Core.c.surface
        linea: Core.alfa(Core.c.accent, 0.8)
        Column {
            id: col
            x: 18; y: 18
            width: parent.width - 36
            spacing: 12
            Text {
                text: d.titolo.toUpperCase()
                color: Core.c.accent
                font.family: Core.car(14, "titles"); font.pixelSize: Core.px(14, "titles"); font.hintingPreference: Core.nitido(14, "titles"); font.letterSpacing: Core.passo(14, "titles", "", 3); font.bold: true
            }
            Text {
                visible: d.testo !== ""
                width: parent.width
                wrapMode: Text.Wrap
                text: d.testo
                color: Core.c.text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
            Text {
                visible: d.nomi.length > 0
                width: parent.width
                wrapMode: Text.WrapAnywhere
                maximumLineCount: 8
                elide: Text.ElideRight
                text: d.nomi.slice(0, 12).join("\n") + (d.nomi.length > 12 ? "\n…" : "")
                color: Core.c.maintenance
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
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
                        implicitHeight: Core.alto(32); dimensione: 12
                        testo: modelData.text
                        accento: !!modelData.accent
                        colore: modelData.pericolo ? Core.c.critical : Core.c.accent
                        onPremuto: d.premi(modelData)
                    }
                }
            }
        }
    }
    property alias input: campoTesto.input
    Connections {
        target: campoTesto
        function onInvio() { d.premi(d.bottoni.find(b => b.confirm) || {}) }
    }
    Keys.onEscapePressed: chiudi()
}
