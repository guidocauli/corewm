// Core:view — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La finestra di Core:view: barra in alto (file, pagina, ingrandimento,
// rotazione, ricerca nei PDF, ispettore, presentazione), a sinistra le
// miniature (le immagini della cartella o le pagine del PDF) e l'indice dei
// PDF, a destra l'ispettore (file, EXIF e posizione delle foto, metadati dei
// PDF). Si trascina un file sulla finestra per aprirlo.
// Tasti: ← → immagine o pagina precedente e successiva, PgSu PgGiù, Home
// Fine; + - 0 (adatta) 1 (1:1); R e Maiusc+R ruotano, H specchia; Ctrl+F
// cerca nel PDF, F3 la prossima; Ctrl+C copia il testo selezionato, Ctrl+A
// seleziona la pagina; Ctrl+O apre, Canc sposta nel cestino; F5
// presentazione, Esc la chiude; Ctrl+I ispettore, Ctrl+B barra laterale.
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell

FocusScope {
    id: f
    property string file: ""
    readonly property string tipo: file ? Core.tipoDi(file) : ""
    readonly property bool pdf: tipo === "pdf"
    property bool presentazione: false
    property var dati: ({})                       // misura, data, EXIF
    signal finito()

    function apri(p) {
        if (!p) return
        if (p.indexOf("file://") === 0) p = decodeURIComponent(p.slice(7))
        if (!Core.tipoDi(p)) { Core.errore = Core.tr("ui.vw_formato", Core.nomeBase(p)); return }
        Core.errore = ""
        file = p
        Core.recente(p)
        if (pdfVista.file !== (pdf ? p : "")) pdfVista.file = pdf ? p : ""
        immagine.file = pdf ? "" : p
        dati = ({})
        leggiDati()
        f.forceActiveFocus()
    }
    function leggiDati() {
        const p = file
        Core.chiedi(["file", p], (ok, d) => { if (ok && p === f.file) dati = Object.assign({}, dati, { file: d }) })
        if (!pdf) Core.chiedi(["exif", p], (ok, d) => { if (ok && p === f.file) dati = Object.assign({}, dati, { exif: d }) })
    }

    // le immagini della stessa cartella, per ← →
    FolderListModel {
        id: cartella
        folder: f.file && !f.pdf ? "file://" + Core.cartellaDi(f.file) : ""
        nameFilters: Core.estImmagini.map(e => "*." + e)
        caseSensitive: false
        showDirs: false
        sortField: FolderListModel.Name
    }
    readonly property int posizione: { cartella.count; return cartella.indexOf("file://" + file) }
    function vicina(n) {
        if (pdf) { pdfVista.avanti(n); return }
        if (cartella.count === 0) return
        let i = posizione < 0 ? 0 : (posizione + n + cartella.count) % cartella.count
        apri(cartella.get(i, "filePath"))
    }
    function prima() { pdf ? pdfVista.vai(1) : (cartella.count && apri(cartella.get(0, "filePath"))) }
    function ultima() { pdf ? pdfVista.vai(pdfVista.pagine) : (cartella.count && apri(cartella.get(cartella.count - 1, "filePath"))) }

    function zoom(k) { pdf ? pdfVista.zoom(k) : immagine.zoom(k) }
    function adattaVista() { pdf ? pdfVista.imposta(pdfVista.adatta === "larghezza" ? "pagina" : "larghezza") : immagine.adattaVista() }
    function unoAUno() {
        if (!pdf) { immagine.unoAUno(); return }
        pdfVista.scala = 96 / 72    // 100%: un punto è 1/72 di pollice, a 96 dpi
        pdfVista.imposta("")
    }
    readonly property real percento: pdf ? pdfVista.scalaVista * 72 / 96 * 100 : immagine.scalaVista * 100

    function copia() {
        const t = pdf ? pdfVista.testoSelezionato() : ""
        if (t) { Quickshell.execDetached(["wl-copy", "--", t]); Core.avviso = Core.tr("ui.vw_copiato") }
        else if (!pdf && file) { Quickshell.execDetached(["sh", "-c", "wl-copy < \"$1\"", "sh", file]); Core.avviso = Core.tr("ui.vw_immagine_copiata") }
    }
    function cestino() {
        if (pdf || !file) return
        const p = file, i = posizione
        Core.esegui(["gio", "trash", "--", p], () => {
            // si controlla che sia sparito (gio non scrive JSON)
            Core.chiedi(["file", p], ok => {
                if (ok) { Core.errore = Core.tr("ui.vw_cestino_no"); return }
                Core.avviso = Core.tr("ui.vw_nel_cestino", Core.nomeBase(p))
                tCestino.i = i
                tCestino.restart()
            })
        })
    }
    Timer {
        id: tCestino
        property int i: 0
        interval: 250
        onTriggered: {
            if (cartella.count === 0) { f.file = ""; immagine.file = ""; return }
            f.apri(cartella.get(Math.min(i, cartella.count - 1), "filePath"))
        }
    }

    function apriFile() {
        sceltaFile.tipi = [{ nome: Core.tr("ui.vw_tipi_tutti"), modelli: ["*.pdf"].concat(Core.estImmagini.map(e => "*." + e)) },
                           { nome: "PDF", modelli: ["*.pdf"] }, { nome: Core.tr("ui.vw_tipi_immagini"), modelli: Core.estImmagini.map(e => "*." + e) }]
        sceltaFile.apri(file ? Core.cartellaDi(file) : Core.home, Core.tr("ui.vw_apri"), p => { if (p) f.apri(p) })
    }

    // presentazione: schermo intero, barre nascoste, avanti da sola
    function avviaPresentazione(si) {
        if (si === presentazione || !file) return
        presentazione = si
        pausa.attiva = false
        Quickshell.execDetached([Core.ctl, "action", "fullscreen"])
        if (pdf) Qt.callLater(() => pdfVista.imposta("pagina"))
        else immagine.adattaVista()
    }
    Timer {
        interval: Math.max(2, Core.ui.slideshow_s || 5) * 1000
        repeat: true
        running: f.presentazione && !pausa.attiva
        onTriggered: f.vicina(1)
    }
    QtObject { id: pausa; property bool attiva: false }

    focus: true
    Keys.onPressed: ev => {
        const ctrl = ev.modifiers & Qt.ControlModifier, shift = ev.modifiers & Qt.ShiftModifier
        let ok = true
        switch (ev.key) {
        case Qt.Key_Right: case Qt.Key_Space: f.vicina(1); break
        case Qt.Key_Left: case Qt.Key_Backspace: f.vicina(-1); break
        case Qt.Key_PageDown: f.pdf ? pdfVista.avanti(1) : f.vicina(1); break
        case Qt.Key_PageUp: f.pdf ? pdfVista.avanti(-1) : f.vicina(-1); break
        case Qt.Key_Home: f.prima(); break
        case Qt.Key_End: f.ultima(); break
        case Qt.Key_Plus: case Qt.Key_Equal: f.zoom(1.2); break
        case Qt.Key_Minus: f.zoom(1 / 1.2); break
        case Qt.Key_0: f.adattaVista(); break
        case Qt.Key_1: f.unoAUno(); break
        case Qt.Key_R: if (!f.pdf) immagine.ruota(shift ? -90 : 90); else ok = false; break
        case Qt.Key_H: if (!f.pdf) { immagine.specchio = !immagine.specchio } else ok = false; break
        case Qt.Key_F5: f.avviaPresentazione(!f.presentazione); break
        case Qt.Key_Escape:
            if (f.presentazione) f.avviaPresentazione(false)
            else if (pdfVista.selezione) pdfVista.selezione = null
            else if (ricerca.visible) ricerca.chiudi()
            else ok = false
            break
        case Qt.Key_Delete: f.cestino(); break
        case Qt.Key_F3: pdfVista.prossimo(shift ? -1 : 1); break
        default:
            ok = false
            if (ctrl) {
                ok = true
                switch (ev.key) {
                case Qt.Key_O: f.apriFile(); break
                case Qt.Key_F: ricerca.apri(); break
                case Qt.Key_C: f.copia(); break
                case Qt.Key_A: if (f.pdf) pdfVista.selezionaPagina(); break
                case Qt.Key_I: Core.salvaUi("inspector", !Core.ui.inspector); break
                case Qt.Key_B: Core.salvaUi("sidebar", !Core.ui.sidebar); break
                case Qt.Key_Q: case Qt.Key_W: f.finito(); break
                default: ok = false
                }
            }
        }
        ev.accepted = ok
    }

    Rectangle { anchors.fill: parent; color: f.presentazione ? "black" : Core.c.background }

    // --- barra in alto ----------------------------------------------------------------
    Rectangle {
        id: testa
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: f.presentazione ? 0 : 42
        visible: !f.presentazione
        color: Core.c.surface
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Core.c.inactive_line }
        Row {
            id: sinistra
            anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
            spacing: 6
            Pulsante { testo: "☰"; dimensione: 13; accento: Core.ui.sidebar; onPremuto: Core.salvaUi("sidebar", !Core.ui.sidebar) }
            Pulsante { testo: "‹"; dimensione: 14; onPremuto: f.vicina(-1) }
            Pulsante { testo: "›"; dimensione: 14; onPremuto: f.vicina(1) }
        }
        Text {
            anchors { left: sinistra.right; leftMargin: 14; right: destra.left; rightMargin: 14; verticalCenter: parent.verticalCenter }
            elide: Text.ElideMiddle
            text: !f.file ? "Core:view" : Core.nomeBase(f.file) + (f.pdf && pdfVista.pagine ? "  ·  " + Core.tr("ui.vw_pagina_di", pdfVista.corrente, pdfVista.pagine)
                  : !f.pdf && cartella.count > 1 && f.posizione >= 0 ? "  ·  " + (f.posizione + 1) + "/" + cartella.count : "")
            color: Core.c.text; font.family: Core.fontTitoli; font.pixelSize: 13
        }
        Row {
            id: destra
            anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
            spacing: 6
            Pulsante { testo: "−"; dimensione: 14; onPremuto: f.zoom(1 / 1.2) }
            Pulsante {
                testo: Math.round(f.percento) + "%"; dimensione: 12
                onPremuto: f.adattaVista()
            }
            Pulsante { testo: "+"; dimensione: 14; onPremuto: f.zoom(1.2) }
            Pulsante {
                visible: f.pdf
                testo: Core.tr(pdfVista.adatta === "pagina" ? "ui.vw_adatta_pagina" : "ui.vw_adatta_larghezza"); dimensione: 12
                accento: pdfVista.adatta !== ""
                onPremuto: pdfVista.imposta(pdfVista.adatta === "larghezza" ? "pagina" : "larghezza")
            }
            Pulsante { visible: !f.pdf; testo: "⟲"; dimensione: 14; onPremuto: immagine.ruota(-90) }
            Pulsante { visible: !f.pdf; testo: "⟳"; dimensione: 14; onPremuto: immagine.ruota(90) }
            Pulsante { visible: f.pdf; testo: Core.tr("ui.vw_cerca"); dimensione: 12; accento: ricerca.visible; onPremuto: ricerca.visible ? ricerca.chiudi() : ricerca.apri() }
            Pulsante { testo: "ⓘ"; dimensione: 13; accento: Core.ui.inspector; onPremuto: Core.salvaUi("inspector", !Core.ui.inspector) }
            Pulsante { testo: "▶"; dimensione: 12; onPremuto: f.avviaPresentazione(true) }
            Pulsante { testo: Core.tr("ui.vw_apri"); dimensione: 12; onPremuto: f.apriFile() }
        }
    }

    // --- ricerca nel PDF ------------------------------------------------------------
    Rectangle {
        id: ricerca
        visible: false
        z: 5
        anchors { right: parent.right; rightMargin: (Core.ui.inspector ? ispettore.width : 0) + 18; top: testa.bottom; topMargin: 8 }
        width: 420; height: 42
        color: Core.c.panel; border.color: Core.c.accent; border.width: 1
        function apri() { if (!f.pdf) return; visible = true; campo.selectAll(); campo.forceActiveFocus() }
        function chiudi() { visible = false; pdfVista.azzeraRicerca(); f.forceActiveFocus() }
        TextInput {
            id: campo
            anchors { left: parent.left; leftMargin: 10; right: esito.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
            color: Core.c.text; selectionColor: Core.alfa(Core.c.accent, 0.35)
            font.family: Core.fontMono; font.pixelSize: 14; clip: true; selectByMouse: true
            Keys.onReturnPressed: ev => { if (ev.modifiers & Qt.ShiftModifier) pdfVista.prossimo(-1); else pdfVista.cerca(text) }
            Keys.onEnterPressed: pdfVista.cerca(text)
            Keys.onEscapePressed: ricerca.chiudi()
            Text { anchors.verticalCenter: parent.verticalCenter; visible: !campo.text; text: Core.tr("ui.vw_cerca_testo"); color: Core.c.dim_text; font: campo.font }
        }
        Text {
            id: esito
            anchors { right: frecce.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
            text: pdfVista.cercando ? "…" : !pdfVista.cercato ? "" : pdfVista.risultati.length === 0 ? Core.tr("ui.vw_nessuna")
                  : (pdfVista.indiceRis + 1) + "/" + pdfVista.risultati.length
            color: pdfVista.cercato && !pdfVista.cercando && pdfVista.risultati.length === 0 ? Core.c.critical : Core.c.dim_text
            font.family: Core.fontTitoli; font.pixelSize: 12
        }
        Row {
            id: frecce
            anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
            spacing: 4
            Pulsante { testo: "↑"; dimensione: 12; onPremuto: pdfVista.prossimo(-1) }
            Pulsante { testo: "↓"; dimensione: 12; onPremuto: pdfVista.prossimo(1) }
        }
    }

    // --- barra laterale: miniature e indice ----------------------------------------
    Laterale {
        id: laterale
        visible: Core.ui.sidebar && !f.presentazione && f.file !== ""
        anchors { left: parent.left; top: testa.bottom; bottom: piede.top }
        width: visible ? (Core.ui.sidebar_width || 190) : 0
        finestra: f
        pdfVista: pdfVista
        cartella: cartella
    }

    // --- la vista ----------------------------------------------------------------------
    Item {
        id: area
        anchors { left: laterale.right; right: ispettore.left; top: testa.bottom; bottom: piede.top }
        clip: true
        VistaImmagine { id: immagine; anchors.fill: parent; visible: !f.pdf && f.file !== "" }
        VistaPdf { id: pdfVista; anchors.fill: parent; visible: f.pdf }
        // in presentazione il clic va avanti, il tasto destro indietro;
        // muovendo il puntatore compaiono i comandi per due secondi
        MouseArea {
            anchors.fill: parent
            enabled: f.presentazione
            hoverEnabled: f.presentazione
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: m => f.vicina(m.button === Qt.RightButton ? -1 : 1)
            onPositionChanged: { comandi.opacity = 1; tComandi.restart() }
        }
        Timer { id: tComandi; interval: 2000; onTriggered: comandi.opacity = 0 }
        Rectangle {
            id: comandi
            visible: f.presentazione && opacity > 0
            opacity: 0
            Behavior on opacity { NumberAnimation { duration: 180 } }
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 30 }
            width: filaComandi.width + 24; height: 52; radius: 6
            color: Core.alfa(Core.c.panel, 0.92); border.color: Core.c.inactive_line
            HoverHandler { onHoveredChanged: if (hovered) tComandi.stop(); else tComandi.restart() }
            Row {
                id: filaComandi
                anchors.centerIn: parent
                spacing: 8
                Pulsante { testo: "‹"; dimensione: 15; onPremuto: f.vicina(-1) }
                Pulsante { testo: pausa.attiva ? "▶" : "❚❚"; dimensione: 13; onPremuto: pausa.attiva = !pausa.attiva }
                Pulsante { testo: "›"; dimensione: 15; onPremuto: f.vicina(1) }
                Pulsante { testo: Core.tr("ui.vw_esci_presentazione"); dimensione: 12; accento: true; onPremuto: f.avviaPresentazione(false) }
            }
        }
        Column {
            anchors.centerIn: parent
            visible: f.file === ""
            spacing: 12
            width: Math.min(520, parent.width - 40)
            Text { text: "Core:view"; color: Core.c.accent; font.family: Core.fontTitoli; font.pixelSize: 22; font.letterSpacing: 2 }
            Text { width: parent.width; wrapMode: Text.Wrap; text: Core.tr("ui.vw_vuoto"); color: Core.c.dim_text; font.family: Core.fontTitoli; font.pixelSize: 13 }
            Pulsante { testo: Core.tr("ui.vw_apri"); accento: true; dimensione: 13; onPremuto: f.apriFile() }
            Item { width: 1; height: 6 }
            Repeater {
                model: (Core.ui.recent || []).slice(0, 10)
                Text {
                    required property var modelData
                    width: parent.width; elide: Text.ElideMiddle
                    text: Core.mostra(modelData)
                    color: sopraR.hovered ? Core.c.accent : Core.c.text
                    font.family: Core.fontMono; font.pixelSize: 13
                    HoverHandler { id: sopraR; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: f.apri(modelData) }
                }
            }
        }
        DropArea {
            anchors.fill: parent
            onDropped: d => { if (d.hasUrls && d.urls.length) f.apri(String(d.urls[0])) }
        }
    }

    // --- ispettore ----------------------------------------------------------------------
    Ispettore {
        id: ispettore
        visible: Core.ui.inspector && !f.presentazione && f.file !== ""
        anchors { right: parent.right; top: testa.bottom; bottom: piede.top }
        width: visible ? 290 : 0
        finestra: f
        immagine: immagine
        pdfVista: pdfVista
    }

    // --- piede: messaggi ----------------------------------------------------------------
    Rectangle {
        id: piede
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: f.presentazione || (!Core.errore && !Core.avviso) ? 0 : 28
        visible: height > 0
        color: Core.c.surface
        Text {
            anchors { left: parent.left; leftMargin: 12; right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            elide: Text.ElideRight
            text: Core.errore || Core.avviso
            color: Core.errore ? Core.c.critical : Core.c.accent
            font.family: Core.fontTitoli; font.pixelSize: 12
        }
        TapHandler { onTapped: { Core.errore = ""; Core.avviso = "" } }
    }
    Timer { id: tAvviso; interval: 2500; onTriggered: Core.avviso = "" }
    Connections { target: Core; function onAvvisoChanged() { if (Core.avviso) tAvviso.restart() } }

    SceltaFile { id: sceltaFile; onVisibleChanged: if (!visible) f.forceActiveFocus() }
}
