// Core:Cal — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Importa ed esporta: iCalendar (.ics), todo.txt, CSV (Outlook, Google e
// fogli di calcolo), Markdown (anche le attività di Obsidian) e Org-mode.
// Il formato si riconosce dall'estensione, o si sceglie.
import QtQuick

Item {
    id: d
    property bool aperto: false
    property string modo: "import"          // import, export
    property string formato: ""             // "" = dall'estensione
    property string calendario: ""
    property string esito: ""
    signal chiuso()
    visible: aperto
    z: 60

    readonly property var estensioni: ({ ics: ".ics", todotxt: ".txt", csv: ".csv", markdown: ".md", org: ".org" })
    readonly property var vociFormato: [
        { id: "", text: Core.tr("ui.cal_formato_auto") },
        { id: "ics", text: "iCalendar (.ics)" }, { id: "todotxt", text: "todo.txt" }, { id: "csv", text: "CSV" },
        { id: "markdown", text: "Markdown" }, { id: "org", text: "Org-mode" }]
    readonly property var vociCalendario: modo === "export"
        ? [{ id: "", text: Core.tr("ui.cal_tutti_visibili") }].concat(Core.calendari.map(c => ({ id: c.id, text: c.name })))
        : Core.scrivibili.map(c => ({ id: c.id, text: c.name }))

    function apri(m) {
        modo = m; esito = ""; formato = m === "export" ? "ics" : ""
        calendario = m === "export" ? "" : ((Core.scrivibili.find(c => !c.hidden) || Core.scrivibili[0] || {}).id || "")
        percorso.testo = m === "export" ? "~/" + Core.tr("ui.cal_file_esportato") + ".ics" : ""
        aperto = true
        percorso.input.forceActiveFocus()
        Core.risincronizza()
    }
    function chiudi() { aperto = false; Core.errore = ""; chiuso() }
    function espandi(p) { p = String(p || "").trim(); return p.indexOf("~") === 0 ? Core.home + p.slice(1) : p }
    // cambiando formato in esportazione cambia l'estensione del file
    onFormatoChanged: if (modo === "export" && formato && percorso.testo) {
        percorso.testo = percorso.testo.replace(/\.(ics|txt|csv|md|markdown|org)$/i, "") + estensioni[formato]
    }
    function esegui() {
        const p = espandi(percorso.testo)
        if (!p) { percorso.errore = true; return }
        esito = ""
        if (modo === "import") {
            if (!calendario) { Core.errore = Core.tr("ui.cal_nessun_calendario"); return }
            Core.esegui(["import", p, "--calendar", calendario].concat(formato ? ["--format", formato] : []), (c, r) => {
                if (c !== 0 || !r) return
                d.esito = Core.tr("ui.cal_importati", r.added, r.updated, r.skipped)
                Core.ricarica()
            })
        } else {
            const cals = calendario ? [calendario] : Core.visibili
            percorso.seLibero(() => Core.esegui(["export", "--output", p, "--format", formato || "ics"].concat(cals.length ? ["--calendar", cals.join(",")] : []), c => {
                if (c === 0) d.esito = Core.tr("ui.cal_esportato", p)
            }))
        }
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.7) }
    MouseArea { anchors.fill: parent; onClicked: d.chiudi() }
    Smussato {
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 560)
        height: colonna.implicitHeight + 40
        riempimento: Core.c.panel; linea: Core.c.accent
        onHeightChanged: Core.risincronizza()
        Keys.onEscapePressed: d.chiudi()
        MouseArea { anchors.fill: parent }
        Column {
            id: colonna
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 20 }
            spacing: 12
            Text {
                text: d.modo === "import" ? Core.tr("ui.cal_importa") : Core.tr("ui.cal_esporta")
                color: Core.c.accent
                font.family: Core.car(16, "titles"); font.pixelSize: Core.px(16, "titles"); font.hintingPreference: Core.nitido(16, "titles"); font.letterSpacing: Core.passo(16, "titles", "", 1); font.weight: Font.Bold
            }
            CampoPercorso {
                id: percorso
                width: parent.width
                // importa: un file; esporta: «Salva come» (cartella e nome)
                modo: d.modo === "import" ? "file" : "destinazione"
                nomeDefault: Core.tr("ui.cal_file_esportato") + (d.estensioni[d.formato || "ics"] || ".ics")
                filtro: n => /\.(ics|ical|ifb|txt|csv|md|markdown|org)$/i.test(n)
                etichetta: Core.tr("ui.cal_file")
                aiuto: d.modo === "import" ? Core.tr("ui.cal_import_aiuto") : ""
                onInvio: d.esegui()
                Keys.onEscapePressed: d.chiudi()
            }
            Row {
                width: parent.width; spacing: 12
                Column {
                    width: (parent.width - 12) / 2; spacing: 5
                    Text { text: Core.tr("ui.cal_formato"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2) }
                    Tendina {
                        width: parent.width
                        voci: d.modo === "import" ? d.vociFormato : d.vociFormato.slice(1)
                        valore: d.formato
                        onScelto: x => d.formato = x
                    }
                }
                Column {
                    width: (parent.width - 12) / 2; spacing: 5
                    Text { text: d.modo === "import" ? Core.tr("ui.cal_nel_calendario") : Core.tr("ui.cal_calendario"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2) }
                    Tendina {
                        width: parent.width
                        voci: d.vociCalendario
                        valore: d.calendario
                        onScelto: x => d.calendario = x
                    }
                }
            }
            Text {
                width: parent.width; wrapMode: Text.Wrap
                visible: d.esito !== ""
                text: d.esito; color: Core.c.accent
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
            Item {
                width: parent.width; height: Core.alto(34)
                Row {
                    anchors.right: parent.right
                    spacing: 8
                    Pulsante { testo: Core.tr("ui.cal_chiudi"); dimensione: 13; onPremuto: d.chiudi() }
                    Pulsante { testo: d.modo === "import" ? Core.tr("ui.cal_importa") : Core.tr("ui.cal_esporta"); dimensione: 13; accento: true; onPremuto: d.esegui() }
                }
            }
        }
    }
}
