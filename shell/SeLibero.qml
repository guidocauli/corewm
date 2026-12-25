// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Prima di salvare: se il file c'è già si chiede se sovrascriverlo.
//   chiedi(percorso, azione, cartella)   azione() se il percorso è libero o la
//        sovrascrittura è confermata; cartella(p), se c'è, quando il percorso
//        è una cartella (altrimenti si avvisa)
// Tasti: ← → scelgono, Invio conferma (all'inizio è su Annulla), Esc annulla.
import QtQuick
import Quickshell.Io

Item {
    id: sl
    anchors.fill: parent
    visible: false
    z: 1100
    property string percorso: ""
    property string stato: ""          // "file" da sovrascrivere, "cartella", "manca" la cartella
    property bool suSi: false
    property var _azione: null
    property var _cartella: null
    signal chiuso()

    function chiedi(p, azione, cartella) {
        percorso = p; _azione = azione; _cartella = cartella || null
        prova.running = false
        prova.running = true
    }
    function chiudi() { visible = false; _azione = null; chiuso() }
    function si() { const a = _azione; visible = false; _azione = null; if (a) a() }
    Process {
        id: prova
        command: ["sh", "-c", '[ -d "$1" ] && exit 3; [ -e "$1" ] || [ -L "$1" ] && exit 4; [ -d "$(dirname -- "$1")" ] || exit 5; exit 0', "sh", sl.percorso]
        onExited: c => {
            if (!sl._azione) return
            if (c === 3 && sl._cartella) { const f = sl._cartella; sl._azione = null; f(sl.percorso); return }
            if (c < 3 || c > 5) { sl.si(); return }
            sl.stato = c === 3 ? "cartella" : c === 4 ? "file" : "manca"
            sl.suSi = false
            sl.visible = true
            tasti.forceActiveFocus()
            Core.risincronizza()
        }
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.75) }
    MouseArea { anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.AllButtons; onWheel: w => w.accepted = true }
    Item {
        id: tasti
        Keys.onPressed: e => {
            e.accepted = true
            if (e.key === Qt.Key_Escape) sl.chiudi()
            else if (e.key === Qt.Key_Left || e.key === Qt.Key_Right || e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab) sl.suSi = sl.stato === "file" && !sl.suSi
            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { if (sl.suSi) sl.si(); else sl.chiudi() }
        }
    }
    Smussato {
        anchors.centerIn: parent
        width: Math.min(sl.width - 24, 480); height: col.implicitHeight + 36
        riempimento: Core.c.panel
        linea: sl.stato === "file" ? Core.c.maintenance : Core.c.critical
        Column {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 18 }
            spacing: 12
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                text: Core.tr(sl.stato === "file" ? "ui.file_esiste_titolo" : "ui.file_non_salvabile")
                color: sl.stato === "file" ? Core.c.maintenance : Core.c.critical
                font.family: Core.car(15, "titles"); font.pixelSize: Core.px(15, "titles"); font.hintingPreference: Core.nitido(15, "titles"); font.letterSpacing: Core.passo(15, "titles")
            }
            Text {
                width: parent.width
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                textFormat: Text.PlainText
                text: Core.tr(sl.stato === "file" ? "ui.file_esiste_testo" : sl.stato === "cartella" ? "ui.file_e_cartella" : "ui.file_manca_cartella", sl.percorso)
                color: Core.c.text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
            Row {
                spacing: 8
                Pulsante { dimensione: 12; accento: !sl.suSi; testo: Core.tr(sl.stato === "file" ? "ui.annulla" : "ui.chiudi"); onPremuto: sl.chiudi() }
                Pulsante { visible: sl.stato === "file"; dimensione: 12; accento: sl.suSi; testo: Core.tr("ui.file_sovrascrivi"); onPremuto: sl.si() }
            }
        }
    }
}
