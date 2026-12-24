// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Con quale applicazione aprire un file, in una finestra sua: la usa
// core-open (l'xdg-open di Core:WM) per i tipi senza un'app, invece di
// ripiegare sul browser.
//   percorso: il file; tipo: il suo tipo MIME (vuoto: dal nome)
import QtQuick

Item {
    id: fa
    property string percorso: ""
    property string tipo: ""
    signal chiudi()
    signal titolo(string t)
    focus: true

    // ciò che il dialogo si aspetta dalla finestra di Core:File
    readonly property var attivo: fa
    property string luogo: ""
    property string errore: ""
    function avviso(t, buono) { if (!buono) errore = String(t) }
    function conferma(a, b, c, pericolo, fatto) { dialogo.conferma(a, b, c, pericolo, fatto) }
    function menu(voci, x, y) { menuFile.apri(voci, x, y) }

    readonly property string testoTitolo: percorso.replace(/^.*\//, "") + " — " + Core.tr("ui.fm_app_titolo")
    onTestoTitoloChanged: titolo(testoTitolo)
    Component.onCompleted: Core.richiesta("stat", { place: "", paths: [percorso] }, voci => {
        if (tipo) voci[0].mime = tipo
        app.apri(fa, voci)
    }, e => { fa.errore = e })

    Rectangle { anchors.fill: parent; color: Core.c.background }
    Column {
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 24 }
        spacing: 16
        visible: !app.aperto && fa.errore !== ""
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: fa.errore
            color: Core.c.critical
            font.family: Core.car(15, "titles"); font.pixelSize: Core.px(15, "titles"); font.hintingPreference: Core.nitido(15, "titles"); font.letterSpacing: Core.passo(15, "titles", "", 1)
        }
        Pulsante { anchors.horizontalCenter: parent.horizontalCenter; testo: Core.tr("ui.chiudi"); dimensione: 13; onPremuto: fa.chiudi() }
    }
    Keys.onEscapePressed: if (!app.aperto) fa.chiudi()

    DialogoApp {
        id: app
        anchors.fill: parent
        finestra: fa
        daAprire: true
        // scelta o annullata: la finestra se ne va, dopo aver avviato l'app
        onApertoChanged: if (!aperto) fine.restart()
    }
    // il tempo di sapere se l'app è partita (altrimenti resta l'errore)
    Timer { id: fine; interval: 400; onTriggered: if (fa.errore === "") fa.chiudi() }
    MenuFile { id: menuFile; anchors.fill: parent; finestra: fa; onChiuso: app.forceActiveFocus() }
    Dialogo { id: dialogo; anchors.fill: parent; onChiuso: app.forceActiveFocus() }
}
