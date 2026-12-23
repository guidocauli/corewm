// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Note: un file per nota (.md o .txt) nella cartella delle note (di serie
// Documenti/Note). Elenco con titolo (prima riga), data ed estratto; un clic
// apre la nota in anteprima (Markdown resa, testo semplice com'è) e
// "Modifica" la apre da scrivere, salvata da sola mentre si scrive. Le note
// nuove si aprono già da scrivere.
import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Io

Item {
    id: pannello
    property var note: []
    property string cartella: ""
    property string filtro: ""
    // nota aperta: percorso, o "" per l'elenco
    property string aperta: ""
    property bool markdown: true
    property bool anteprima: false
    property bool carico: false
    property bool modificata: false
    property bool confermaElimina: false

    function ricarica() { procElenco.avvia() }
    Component.onCompleted: ricarica()
    Connections {
        target: Core
        function onLinguettaChanged() { if (Core.linguetta === "notes") pannello.ricarica() }
    }

    // modifica: aperta da scrivere (le note nuove); altrimenti in anteprima
    function apri(n, modifica) {
        salvaSubito()
        aperta = n.path
        markdown = n.markdown
        anteprima = !modifica
        confermaElimina = false
        carico = true
        area.text = ""
        file.path = n.path
        file.reload()
    }
    function chiudiNota() {
        salvaSubito()
        aperta = ""
        file.path = ""
        ricarica()
        Qt.callLater(() => cerca.forceActiveFocus())
    }
    function salvaSubito() {
        if (aperta && modificata) { salva.stop(); file.setText(area.text); modificata = false }
    }
    function nuova(txt) {
        procNuova.command = [Core.ctl, "--json", "note-new"].concat(txt ? ["--txt"] : []).concat(filtro.trim() ? [filtro.trim()] : [])
        procNuova.running = true
    }
    function quandoDi(iso) {
        const d = new Date(iso)
        const oggi = new Date()
        if (d.toDateString() === oggi.toDateString()) return Qt.formatTime(d, "hh:mm")
        if (d.getFullYear() === oggi.getFullYear()) return Qt.formatDate(d, "d MMM")
        return Qt.formatDate(d, "d MMM yyyy")
    }
    readonly property var filtrate: {
        const q = filtro.trim().toLowerCase()
        if (!q) return note
        return note.filter(n => (n.title + " " + n.excerpt + " " + n.file).toLowerCase().indexOf(q) >= 0)
    }

    // cambio della cartella delle note: salvata in corewm.toml (notes_dir),
    // poi l'elenco si rilegge quando la configurazione è cambiata
    property var _sf: null
    property bool _cartellaNuova: false
    Component { id: cSf; SceltaFile { z: 1000 } }
    function sfogliaCartella() {
        const radice = pannello.Window.contentItem
        if (!radice) return
        if (!_sf) _sf = cSf.createObject(radice)
        _sf.apriCartella(pannello.cartella || "~", "", p => { pannello._cartellaNuova = true; Core.salvaConfig("notes_dir", p) })
    }
    Connections {
        target: Core
        function onConfigChanged() { if (pannello._cartellaNuova) { pannello._cartellaNuova = false; pannello.ricarica() } }
    }

    component Json: Process {
        id: p
        property var fatto: function (d) {}
        function avvia() { running = false; running = true }
        stdout: StdioCollector {
            onStreamFinished: { if (!text) return; try { p.fatto(JSON.parse(text)) } catch (e) {} }
        }
        stderr: StdioCollector { onStreamFinished: if (text) console.warn("corewm note:", text.trim()) }
    }
    Json {
        id: procElenco
        command: [Core.ctl, "--json", "notes"]
        fatto: d => { pannello.note = d.notes || []; pannello.cartella = d.folder || "" }
    }
    Json {
        id: procNuova
        fatto: d => { if (d.path) { pannello.filtro = ""; cerca.text = ""; pannello.apri({ path: d.path, markdown: !/\.txt$/.test(d.path) }, true) } }
    }
    Json {
        id: procElimina
        fatto: d => { pannello.aperta = ""; pannello.modificata = false; file.path = ""; pannello.ricarica() }
    }

    FileView {
        id: file
        printErrors: false
        atomicWrites: true
        blockLoading: false
        watchChanges: false
        onLoaded: {
            pannello.carico = true
            area.text = text()
            pannello.carico = false
            pannello.modificata = false
            area.cursorPosition = area.text.length
            if (pannello.anteprima) vistaNota.forceActiveFocus()
            else area.forceActiveFocus()
        }
    }
    Timer {
        id: salva
        interval: 700
        onTriggered: if (pannello.aperta) { file.setText(area.text); pannello.modificata = false }
    }

    // ================================================================ ELENCO
    Item {
        anchors.fill: parent
        visible: pannello.aperta === ""

        Row {
            id: testa
            width: parent.width
            spacing: 6
            Smussato {
                width: parent.width - nuovaMd.width - nuovaTxt.width - 12; height: Core.alto(34); smusso: 8
                riempimento: Core.c.surface
                linea: cerca.activeFocus ? Core.c.accent : Core.c.inactive_line
                TextInput {
                    id: cerca
                    anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                    verticalAlignment: TextInput.AlignVCenter
                    color: Core.c.text
                    font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
                    clip: true
                    focus: true
                    onTextChanged: pannello.filtro = text
                    Keys.onReturnPressed: {
                        if (pannello.filtrate.length > 0 && pannello.filtro.trim() !== "") pannello.apri(pannello.filtrate[0])
                        else pannello.nuova(false)
                    }
                    Keys.onDownPressed: elenco.incrementCurrentIndex()
                    Keys.onUpPressed: elenco.decrementCurrentIndex()
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !cerca.text
                        text: Core.tr("ui.note_cerca")
                        color: Core.c.dim_text
                        font: cerca.font
                    }
                }
            }
            Pulsante { id: nuovaMd; implicitWidth: 52; testo: "+MD"; dimensione: 12; accento: true; onPremuto: pannello.nuova(false) }
            Pulsante { id: nuovaTxt; implicitWidth: 52; testo: "+TXT"; dimensione: 12; onPremuto: pannello.nuova(true) }
        }

        ListView {
            BarraScorrimento {}
            id: elenco
            anchors { top: testa.bottom; topMargin: 10; bottom: piede.top; bottomMargin: 6; left: parent.left; right: parent.right }
            clip: true
            spacing: 6
            model: pannello.filtrate
            delegate: Smussato {
                id: voce
                required property var modelData
                required property int index
                width: elenco.width
                height: corpo.implicitHeight + 16
                smusso: 6
                riempimento: area.containsMouse || elenco.currentIndex === index ? Core.alfa(Core.c.accent, 0.12) : Core.c.surface
                linea: elenco.currentIndex === index ? Core.c.accent : Core.c.inactive_line
                Column {
                    id: corpo
                    x: 10; y: 8
                    width: voce.width - 20
                    spacing: 3
                    Row {
                        width: parent.width
                        Text {
                            width: parent.width - quando.width
                            elide: Text.ElideRight
                            text: voce.modelData.title
                            color: Core.c.text
                            font.family: Core.car(14, "titles"); font.pixelSize: Core.px(14, "titles"); font.hintingPreference: Core.nitido(14, "titles"); font.letterSpacing: Core.passo(14, "titles"); font.weight: Font.Bold
                        }
                        Text {
                            id: quando
                            text: (voce.modelData.markdown ? "MD · " : "TXT · ") + pannello.quandoDi(voce.modelData.modified)
                            color: Core.c.dim_text
                            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                        }
                    }
                    Text {
                        visible: text !== ""
                        width: parent.width
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        text: voce.modelData.excerpt
                        color: Core.c.dim_text
                        font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                    }
                }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: pannello.apri(voce.modelData)
                }
            }
            Keys.onReturnPressed: if (currentIndex >= 0) pannello.apri(pannello.filtrate[currentIndex])
        }
        Text {
            visible: elenco.count === 0
            anchors.centerIn: elenco
            width: elenco.width; wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            text: pannello.note.length === 0 ? Core.tr("ui.note_vuote") : Core.tr("ui.note_nessuna")
            color: Core.c.dim_text
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        }
        // la cartella delle note (notes_dir), dal selettore comune
        Pulsante {
            id: cambiaCartella
            anchors { right: parent.right; bottom: parent.bottom; bottomMargin: -4 }
            implicitHeight: Core.alto(22); dimensione: 10
            testo: Core.tr("ui.sfoglia")
            onPremuto: pannello.sfogliaCartella()
        }
        Text {
            id: piede
            anchors { left: parent.left; right: cambiaCartella.left; rightMargin: 8; bottom: parent.bottom }
            elide: Text.ElideMiddle
            text: Core.tr("ui.note_cartella", pannello.cartella, pannello.note.length)
            color: Core.c.dim_text
            font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: if (pannello.cartella) Core.apriDocumento(pannello.cartella)
            }
        }
    }

    // ================================================================ NOTA
    Item {
        id: vistaNota
        anchors.fill: parent
        visible: pannello.aperta !== ""
        // in anteprima: Esc torna all'elenco, Invio (o M) apre da modificare
        Keys.onEscapePressed: pannello.chiudiNota()
        Keys.onReturnPressed: if (pannello.anteprima) vista.premuto()
        Keys.onPressed: e => { if (pannello.anteprima && e.key === Qt.Key_M) { vista.premuto(); e.accepted = true } }

        Row {
            id: barraNota
            width: parent.width
            spacing: 6
            Pulsante { implicitWidth: 44; testo: "‹"; onPremuto: pannello.chiudiNota() }
            Text {
                width: parent.width - 44 - vista.width - 6 - elimina.width - 18
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
                text: {
                    const r = area.text.split("\n").find(x => x.trim() !== "")
                    return r ? r.replace(/^#+\s*/, "") : Core.tr("ui.note_senza_titolo")
                }
                color: Core.c.text
                font.family: Core.car(14, "titles"); font.pixelSize: Core.px(14, "titles"); font.hintingPreference: Core.nitido(14, "titles"); font.letterSpacing: Core.passo(14, "titles"); font.weight: Font.Bold
            }
            // anteprima ⇄ modifica
            Pulsante {
                id: vista
                implicitWidth: 100; dimensione: 12
                accento: pannello.anteprima
                testo: Core.tr(pannello.anteprima ? "ui.note_modifica" : "ui.note_anteprima")
                onPremuto: {
                    pannello.salvaSubito()
                    pannello.anteprima = !pannello.anteprima
                    if (pannello.anteprima) vistaNota.forceActiveFocus()
                    else { area.cursorPosition = area.text.length; area.forceActiveFocus() }
                }
            }
            Pulsante {
                id: elimina
                implicitWidth: pannello.confermaElimina ? 112 : 80; dimensione: 12
                colore: Core.c.critical
                accento: pannello.confermaElimina
                testo: pannello.confermaElimina ? Core.tr("ui.note_conferma") : Core.tr("ui.note_elimina")
                onPremuto: {
                    if (!pannello.confermaElimina) { pannello.confermaElimina = true; return }
                    salva.stop()
                    procElimina.command = [Core.ctl, "--json", "note-del", pannello.aperta]
                    procElimina.avvia()
                }
            }
        }
        Smussato {
            anchors { top: barraNota.bottom; topMargin: 8; bottom: statoNota.top; bottomMargin: 4; left: parent.left; right: parent.right }
            smusso: 7
            riempimento: Core.c.surface
            linea: area.activeFocus ? Core.c.accent : Core.c.inactive_line
            Flickable {
                BarraScorrimento {}
                id: scorri
                anchors { fill: parent; margins: 10 }
                contentHeight: pannello.anteprima ? resa.implicitHeight : area.implicitHeight
                clip: true
                TextEdit {
                    id: area
                    visible: !pannello.anteprima
                    width: scorri.width
                    wrapMode: TextEdit.Wrap
                    color: Core.c.text
                    selectionColor: Core.alfa(Core.c.accent, 0.4)
                    selectByMouse: true
                    font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
                    onTextChanged: if (!pannello.carico && pannello.aperta) { pannello.modificata = true; salva.restart() }
                    Keys.onEscapePressed: pannello.chiudiNota()
                    onCursorRectangleChanged: {
                        // il cursore resta visibile mentre si scrive
                        if (cursorRectangle.y < scorri.contentY) scorri.contentY = cursorRectangle.y
                        else if (cursorRectangle.y + cursorRectangle.height > scorri.contentY + scorri.height)
                            scorri.contentY = cursorRectangle.y + cursorRectangle.height - scorri.height
                    }
                }
                Text {
                    id: resa
                    visible: pannello.anteprima
                    width: scorri.width
                    wrapMode: Text.Wrap
                    // Markdown reso; il testo semplice com'è
                    textFormat: pannello.markdown ? Text.MarkdownText : Text.PlainText
                    text: area.text
                    color: Core.c.text
                    linkColor: Core.c.accent
                    font.family: Core.car(13, pannello.markdown ? "titles" : "text")
                    font.pixelSize: Core.px(13, pannello.markdown ? "titles" : "text")
                    font.hintingPreference: Core.nitido(13, pannello.markdown ? "titles" : "text")
                    font.letterSpacing: Core.passo(13, pannello.markdown ? "titles" : "text")
                    onLinkActivated: url => Qt.openUrlExternally(url)
                    // doppio clic sull'anteprima: si modifica
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton
                        cursorShape: resa.hoveredLink ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: m => { const l = resa.linkAt(m.x, m.y); if (l) Qt.openUrlExternally(l) }
                        onDoubleClicked: vista.premuto()
                    }
                }
            }
        }
        Text {
            id: statoNota
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            elide: Text.ElideMiddle
            text: (pannello.modificata ? Core.tr("ui.note_salvataggio") : Core.tr("ui.note_salvata")) + " · " + pannello.aperta.replace(/^.*\//, "")
            color: Core.c.dim_text
            font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
        }
    }
}
