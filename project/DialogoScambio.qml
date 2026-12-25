// Core:Project — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Esportazione e importazione: JSON (tutto l'archivio; reimportato si
// unisce senza doppioni, vince la modifica più recente) o CSV (le
// attività, per un foglio di calcolo; da un foglio di calcolo: colonne
// riconosciute dall'intestazione, in inglese o in italiano). Il percorso
// si sceglie con il selettore comune di Core:WM.
import QtQuick

Item {
    id: d
    property bool aperto: false
    property string modo: "export"       // export, import
    property string formato: "json"
    property bool soloProgetto: false
    signal chiuso()
    visible: aperto
    z: 75

    function apri(m) {
        modo = m
        soloProgetto = Core.vista === "project"
        if (m === "export") {
            const giorno = Core.oggiIso(0)
            percorso.testo = "~/" + (soloProgetto && formato === "csv" && Core.progettoCorrente ? nomeFile(Core.progettoCorrente.name) : "core-project-" + giorno) + "." + formato
        } else percorso.testo = ""
        aperto = true
        percorso.input.forceActiveFocus()
        Core.risincronizza()
    }
    function nomeFile(n) { return n.toLowerCase().replace(/[^a-z0-9àèéìòù]+/g, "-").replace(/^-|-$/g, "") || "progetto" }
    function chiudi() { aperto = false; chiuso() }
    function riprendiFuoco() { percorso.input.forceActiveFocus() }
    function cambiaFormato(f) {
        formato = f
        if (modo === "export") percorso.testo = percorso.testo.replace(/\.(json|csv)$/i, "") + "." + f
    }
    function vai() {
        const p = percorso.espandi(percorso.testo)
        if (!p) { percorso.errore = true; return }
        if (modo === "export") percorso.seLibero(() => Core.esporta(p, formato === "csv" && soloProgetto ? Core.progettoVista : "", ok => { if (ok) d.chiudi() }))
        else Core.importa(p, ok => { if (ok) d.chiudi() })
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.7) }
    MouseArea { anchors.fill: parent; onClicked: d.chiudi() }
    Smussato {
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 580); height: colonna.implicitHeight + 40
        riempimento: Core.c.panel; linea: Core.c.accent
        onHeightChanged: Core.risincronizza()
        MouseArea { anchors.fill: parent }
        Column {
            id: colonna
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 20 }
            spacing: 12
            Text {
                text: Core.tr(d.modo === "export" ? "ui.pj_esporta" : "ui.pj_importa"); color: Core.c.accent
                font.family: Core.car(16, "titles"); font.pixelSize: Core.px(16, "titles"); font.hintingPreference: Core.nitido(16, "titles"); font.letterSpacing: Core.passo(16, "titles", "", 1); font.weight: Font.Bold
            }
            Row {
                visible: d.modo === "export"
                spacing: 8
                Pulsante { testo: Core.tr("ui.pj_formato_json"); dimensione: 12; height: Core.alto(30); accento: d.formato === "json"; onPremuto: d.cambiaFormato("json") }
                Pulsante { testo: Core.tr("ui.pj_formato_csv"); dimensione: 12; height: Core.alto(30); accento: d.formato === "csv"; onPremuto: d.cambiaFormato("csv") }
            }
            Text {
                width: parent.width; wrapMode: Text.Wrap
                text: d.modo === "import" ? Core.tr("ui.pj_importa_aiuto") : d.formato === "json" ? Core.tr("ui.pj_json_aiuto") : Core.tr("ui.pj_csv_aiuto")
                color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
            }
            Text {
                visible: d.modo === "export" && d.formato === "csv" && Core.vista === "project"
                text: (d.soloProgetto ? "☑ " : "☐ ") + Core.tr("ui.pj_solo_progetto", Core.progettoCorrente ? Core.progettoCorrente.name : "")
                color: Core.c.text; font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: d.soloProgetto = !d.soloProgetto }
            }
            CampoPercorso {
                id: percorso
                width: parent.width
                etichetta: Core.tr("ui.pj_file")
                modo: d.modo === "export" ? "destinazione" : "file"
                nomeDefault: "core-project." + d.formato
                filtro: n => /\.(json|csv)$/i.test(n)
                onInvio: d.vai()
                input.Keys.onEscapePressed: d.chiudi()
            }
            Row {
                anchors.right: parent.right
                spacing: 8
                Pulsante { testo: Core.tr("ui.annulla"); dimensione: 13; onPremuto: d.chiudi() }
                Pulsante { testo: Core.tr(d.modo === "export" ? "ui.pj_esporta" : "ui.pj_importa"); dimensione: 13; accento: true; onPremuto: d.vai() }
            }
        }
    }
}
