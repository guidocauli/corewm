// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La finestra degli archivi: comprimere ed estrarre senza aprire il file
// manager, da altre app, dal terminale o come programma per gli archivi
// (xdg). È la procedura guidata di Core:File in una finestra sua, poi
// l'avanzamento; alla fine «Apri la cartella» o «Chiudi».
//   modo: "estrai"      la procedura di estrazione (contenuto, cartella, opzioni)
//         "estrai-qui"  subito, accanto all'archivio, in una cartella col suo
//                       nome (se l'archivio non ne ha già una sola)
//         "comprimi"    la procedura di creazione dell'archivio
//   cartella: dove estrarre o dove creare l'archivio (vuota: accanto al primo file)
import QtQuick

Item {
    id: fa
    property string modo: "estrai"
    property var percorsi: []
    property string cartella: ""
    signal chiudi()
    signal apriCartella(string dir)
    signal titolo(string t)
    focus: true

    property int lavoro: -1
    property string fine: ""             // "", "fatto", "errore"
    property string erroreFine: ""
    // dove è finito il lavoro: la cartella estratta, o l'archivio creato
    // (Core:File apre la sua cartella e lo sceglie)
    property string risultato: ""
    readonly property string base: cartella || (percorsi.length ? percorsi[0].replace(/\/[^\/]*$/, "") || "/" : Core.home)
    // il pannello che la procedura si aspetta: solo la cartella
    QtObject { id: pan; property string percorso: fa.base }

    function nomeDi(p) { return p.replace(/^.*\//, "") }
    // il titolo (si riscrive quando arrivano i testi)
    readonly property string testoTitolo: (modo === "comprimi" ? Core.tr("ui.fm_comprimi") : Core.tr("ui.fm_estrai")) + ": "
                                         + percorsi.map(nomeDi).join(", ") + " — Core:File"
    onTestoTitoloChanged: titolo(testoTitolo)
    Component.onCompleted: {
        if (percorsi.length === 0) { fine = "errore"; erroreFine = Core.tr("ui.fm_arc_nessun_file"); return }
        Core.richiesta("stat", { place: "", paths: percorsi }, voci => {
            if (modo === "comprimi") dialogo.comprimi(pan, voci)
            else if (modo === "estrai-qui") estraiQui()
            else dialogo.estrai(pan, voci, cartella)
        }, e => { fine = "errore"; erroreFine = e })
    }
    function estraiQui() {
        const spec = { folder: cartella, own_folder: true, overwrite: "rename" }
        Core.richiesta("archive_extract", { place: "", paths: percorsi, extract: spec }, x => {
            // cifrato: la procedura, che chiede la password
            if (x && x.password) {
                Core.richiesta("stat", { place: "", paths: percorsi }, voci => {
                    dialogo.estrai(pan, voci, cartella)
                    dialogo.errore = Core.tr("ui.fm_arc_serve_password")
                })
                return
            }
            if (x && x.job) fa.lavoro = x.job
        }, e => { fine = "errore"; erroreFine = e })
    }
    Connections {
        target: dialogo
        function onLavoroAvviato(id) { fa.lavoro = id }
        // chiusa senza partire (Annulla, Esc): la finestra se ne va
        function onApertoChanged() { if (!dialogo.aperto && fa.lavoro < 0 && fa.fine === "") Qt.callLater(fa.chiudi) }
    }
    // la fine del lavoro (Core.lavori: i lavori finiti restano qualche secondo)
    readonly property var statoLavoro: Core.lavori.find(l => l.id === fa.lavoro) || null
    onStatoLavoroChanged: {
        if (!statoLavoro) return
        if (statoLavoro.state === "done") { risultato = statoLavoro.result || ""; fine = "fatto" }
        else if (statoLavoro.state === "cancelled") Qt.callLater(fa.chiudi)
        else if (statoLavoro.state === "error") { fine = "errore"; erroreFine = statoLavoro.error || "" }
    }

    Rectangle { anchors.fill: parent; color: Core.c.background }
    // in corso: la coda di Core:File (avanzamento, velocità, annulla)
    Column {
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 24 }
        spacing: 16
        visible: !dialogo.aperto
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: fa.fine === "fatto" ? Core.tr(fa.modo === "comprimi" ? "ui.fm_arc_creato" : "ui.fm_arc_estratto")
                : fa.fine === "errore" ? fa.erroreFine
                : fa.lavoro >= 0 ? (fa.modo === "comprimi" ? Core.tr("ui.fm_comprimi") : Core.tr("ui.fm_estrai")) + "…" : ""
            color: fa.fine === "errore" ? Core.c.critical : fa.fine === "fatto" ? Core.c.accent : Core.c.text
            font.family: Core.car(15, "titles"); font.pixelSize: Core.px(15, "titles"); font.hintingPreference: Core.nitido(15, "titles"); font.letterSpacing: Core.passo(15, "titles", "", 1)
        }
        Coda { width: parent.width; visible: fa.fine === "" }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 10
            visible: fa.fine !== ""
            Pulsante {
                visible: fa.fine === "fatto"
                testo: Core.tr("ui.fm_arc_apri_cartella"); dimensione: 13; accento: true
                onPremuto: { fa.apriCartella(fa.risultato || dialogo.arrivo || fa.base); fa.chiudi() }
            }
            Pulsante { testo: Core.tr("ui.chiudi"); dimensione: 13; onPremuto: fa.chiudi() }
        }
    }
    Keys.onEscapePressed: if (!dialogo.aperto && fa.fine !== "") fa.chiudi()
    Keys.onReturnPressed: if (!dialogo.aperto && fa.fine === "fatto") { fa.apriCartella(fa.risultato || dialogo.arrivo || fa.base); fa.chiudi() }

    DialogoArchivio { id: dialogo; anchors.fill: parent }
}
