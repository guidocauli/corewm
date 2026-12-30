// Core:Zettel — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La finestra di Core:Zettel: barra in alto (storia, titolo della nota,
// modi di vista, grafo, nuova nota, menu), a sinistra note, tag e scoperta,
// al centro l'editor e/o l'anteprima (o il grafo di tutto il vault), a
// destra grafo locale, backlink, collegamenti e menzioni, in basso lo stato.
// Tasti: Ctrl+N nuova, Ctrl+O/Ctrl+P salto rapido, Ctrl+F cerca nella nota,
// Ctrl+H cerca e sostituisci, F3 e Maiusc+F3 occorrenza dopo e prima,
// Ctrl+Maiusc+F cerca in tutte le note, Ctrl+Maiusc+G va alla riga, Ctrl+E
// modo (modifica, diviso, anteprima), Ctrl+G grafo, Ctrl+B barra laterale,
// Ctrl+L pannello dei collegamenti, F2 rinomina, Ctrl+S salva,
// Alt+←/→ storia, Ctrl+Più/Meno carattere.
import QtQuick
import Quickshell

Item {
    id: f
    property string iniziale: ""
    property bool vistaGrafo: false
    readonly property string modo: Core.ui.mode || "split"
    readonly property bool laterale: Core.ui.sidebar && width >= 760
    readonly property bool pannello: Core.ui.panel && width >= 1000 && !!Core.corrente && !vistaGrafo
    property real latTrascinata: -1
    property real panTrascinata: -1
    readonly property real larghezzaLat: Math.round(Math.max(200, Math.min(latTrascinata > 0 ? latTrascinata : Core.ui.sidebar_width, width * 0.35)))
    readonly property real larghezzaPan: Math.round(Math.max(240, Math.min(panTrascinata > 0 ? panTrascinata : Core.ui.panel_width, width * 0.35)))

    // apertura con una nota (corewm-zettel NOTA): quando l'elenco c'è
    Connections {
        target: Core
        enabled: f.iniziale !== ""
        function onCambiato() { const n = f.iniziale; f.iniziale = ""; Core.seguiLink(n) }
    }
    // una riga da mostrare appena la nota è caricata (da backlink, ricerca…)
    property var _riga: null
    function vaiAllaRiga(id, n) { _riga = { id: id, n: n }; if (Core.corrente === id) Qt.callLater(applicaRiga) }
    function applicaRiga() {
        if (!_riga || Core.corrente !== _riga.id) return
        const n = _riga.n
        _riga = null
        if (modo === "preview") Core.salvaUi("mode", "split")
        editor.vaiAllaRiga(n)
    }
    Connections {
        target: Core
        function onTestoCaricato() { Qt.callLater(f.applicaRiga) }
        // nota aperta: si scrive subito (se non c'è un dialogo davanti)
        function onNotaAperta() {
            if (!sceltaCartella.visible && !dialogo.aperto && !cartella.aperto && !salto.aperto && !conferma.aperto && f.modo !== "preview") editor.prendiFuoco()
        }
    }

    // nessun dialogo davanti
    readonly property bool libera: !sceltaCartella.visible && !dialogo.aperto && !cartella.aperto && !salto.aperto && !conferma.aperto && !vaiA.visible && !menuPezzi.aperto
    function fuocoEditor() { if (Core.corrente && modo !== "preview") editor.prendiFuoco(); else f.forceActiveFocus() }
    function nuova(titolo) {
        dialogo.apri({
            titolo: Core.tr("ui.zk_nuova_nota"), etichetta: Core.tr("ui.zk_titolo"), valore: titolo || "",
            cartella: Core.corrente ? Core.cartellaDi(Core.corrente) : "",
            // con l'elenco filtrato per tag, la nota nuova parte con quel tag
            tag: laterale.filtroTag ? [laterale.filtroTag] : [],
            bottone: Core.tr("ui.zk_crea"),
            azione: (t, c, tag) => { f.vistaGrafo = false; Core.crea(t, c, "", tag) }
        })
    }
    function rinomina() {
        const n = Core.notaCorrente
        if (!n) return
        dialogo.apri({
            titolo: Core.tr("ui.zk_rinomina"), etichetta: Core.tr("ui.zk_titolo"), valore: n.title,
            cartella: Core.cartellaDi(n.id), aiuto: Core.tr("ui.zk_rinomina_aiuto", n.backlinks || 0),
            bottone: Core.tr("ui.zk_rinomina"),
            azione: (t, c) => Core.rinomina(n.id, t, c === Core.cartellaDi(n.id) ? "" : (c || "/"))
        })
    }
    function elimina() {
        const n = Core.notaCorrente
        if (!n) return
        conferma.chiedi(Core.tr("ui.zk_elimina"), Core.tr("ui.zk_elimina_testo", n.title, n.backlinks || 0), [
            { testo: Core.tr("ui.annulla") },
            { testo: Core.tr("ui.zk_elimina"), pericolo: true, azione: () => Core.elimina(n.id) }
        ])
    }
    // cerca nella nota aperta (o, senza, in tutte)
    function cerca(sost) {
        if (!Core.corrente) { cercaOvunque(); return }
        mostraEditor()
        ricerca.apri(!!sost)
    }
    function cercaOvunque() { if (!Core.ui.sidebar) Core.salvaUi("sidebar", true); laterale.apriRicerca() }
    function mostraEditor() { vistaGrafo = false; if (modo === "preview") Core.salvaUi("mode", "split") }
    function trova(avanti) { if (!Core.corrente) return; mostraEditor(); ricerca.trova(avanti) }
    function chiediRiga() {
        if (!Core.corrente) return
        mostraEditor()
        dialogo.apri({
            titolo: Core.tr("ui.zk_vai_riga"), etichetta: Core.tr("ui.zk_riga_di", editor.inizi.length), valore: String(editor.riga),
            bottone: Core.tr("ui.zk_vai"),
            azione: t => { const n = parseInt(t); if (n > 0) Qt.callLater(() => editor.vaiAllaRiga(n)) }
        })
    }
    // i menu della barra di ricerca (nomi di Core:Edit)
    property var _campoMenu: null
    function menuRegex(x, y) { menuPezzi.apri(ricerca.vociRegex(), x, y) }
    function menuSostituto(x, y) { menuPezzi.apri(ricerca.vociSostituto(), x, y) }
    function menuCampo(i, x, y) {
        _campoMenu = i
        const sel = i.selectedText !== "", v = (t, k, no, a) => ({ testo: Core.tr("ui." + t), tasti: k, disattivo: no, azione: () => { i.forceActiveFocus(); a() } })
        menuPezzi.apri([v("ed_annulla", "Ctrl+Z", !i.canUndo, () => i.undo()), { separatore: true }, v("ed_m_taglia", "Ctrl+X", !sel, () => i.cut()), v("ed_m_copia", "Ctrl+C", !sel, () => i.copy()),
                        v("ed_m_incolla", "Ctrl+V", !i.canPaste, () => i.paste()), { separatore: true }, v("ed_m_tutto", "Ctrl+A", !i.length, () => i.selectAll())], x, y)
    }
    function cambiaModo() {
        const m = ["edit", "split", "preview"]
        Core.salvaUi("mode", m[(m.indexOf(modo) + 1) % 3])
    }
    function grandezza(d) { Core.salvaUi("font_size", Math.max(11, Math.min(26, (Core.ui.font_size || 15) + d))) }

    Shortcut { sequence: "Ctrl+N"; onActivated: f.nuova("") }
    Shortcut { sequences: ["Ctrl+O", "Ctrl+P"]; onActivated: salto.apri() }
    Shortcut { enabled: f.libera; sequence: "Ctrl+F"; onActivated: f.cerca(false) }
    Shortcut { enabled: f.libera; sequence: "Ctrl+H"; onActivated: f.cerca(true) }
    Shortcut { enabled: f.libera; sequence: "F3"; onActivated: f.trova(true) }
    Shortcut { enabled: f.libera; sequence: "Shift+F3"; onActivated: f.trova(false) }
    Shortcut { enabled: f.libera; sequence: "Ctrl+Shift+F"; onActivated: f.cercaOvunque() }
    Shortcut { enabled: f.libera; sequence: "Ctrl+Shift+G"; onActivated: f.chiediRiga() }
    Shortcut { sequence: "Ctrl+E"; onActivated: { f.vistaGrafo = false; f.cambiaModo() } }
    Shortcut { sequence: "Ctrl+G"; onActivated: f.vistaGrafo = !f.vistaGrafo }
    Shortcut { sequence: "Ctrl+B"; onActivated: Core.salvaUi("sidebar", !Core.ui.sidebar) }
    Shortcut { sequence: "Ctrl+L"; onActivated: Core.salvaUi("panel", !Core.ui.panel) }
    Shortcut { sequence: "F2"; onActivated: f.rinomina() }
    Shortcut { sequence: "Ctrl+S"; onActivated: Core.salva(false) }
    Shortcut { sequence: "Alt+Left"; onActivated: Core.indietro() }
    Shortcut { sequence: "Alt+Right"; onActivated: Core.avanti() }
    Shortcut { sequences: ["Ctrl++", "Ctrl+="]; onActivated: f.grandezza(1) }
    Shortcut { sequence: "Ctrl+-"; onActivated: f.grandezza(-1) }
    Shortcut { sequence: "Ctrl+Shift+O"; onActivated: cartella.apri() }
    Shortcut { sequence: "Ctrl+K"; onActivated: vaiA.apri(f.mete()) }

    // Vai a… (Ctrl+K): comandi, viste, tag, cartelle e note
    function mete() {
        const r = []
        const az = Core.tr("ui.zk_meta_azione")
        r.push({ tipo: az, testo: Core.tr("ui.zk_nota") + " (" + Core.tr("ui.zk_meta_nuova") + ")", azione: () => f.nuova("") })
        r.push({ tipo: az, testo: Core.tr("ui.zk_grafo"), azione: () => f.vistaGrafo = !f.vistaGrafo })
        for (const m of [["edit", "ui.zk_modifica"], ["split", "ui.zk_diviso"], ["preview", "ui.zk_anteprima"]])
            r.push({ tipo: az, testo: Core.tr(m[1]), azione: () => { f.vistaGrafo = false; Core.salvaUi("mode", m[0]) } })
        if (Core.corrente) {
            r.push({ tipo: az, testo: Core.tr("ui.zk_cerca_nota"), azione: () => Qt.callLater(() => f.cerca(false)) })
            r.push({ tipo: az, testo: Core.tr("ui.zk_sostituisci"), azione: () => Qt.callLater(() => f.cerca(true)) })
            r.push({ tipo: az, testo: Core.tr("ui.zk_vai_riga"), azione: () => Qt.callLater(f.chiediRiga) })
        }
        r.push({ tipo: az, testo: Core.tr("ui.zk_numeri_riga"), azione: () => Core.salvaUi("line_numbers", !editor.conNumeri) })
        r.push({ tipo: az, testo: Core.tr("ui.zk_apri_cartella"), azione: () => cartella.apri() })
        if (Core.notaCorrente) r.push({ tipo: az, testo: Core.tr("ui.zk_rinomina"), azione: () => f.rinomina() })
        const cartelle = {}
        for (const n of Core.note) {
            const parti = n.id.split("/").slice(0, -1)
            for (let i = 1; i <= parti.length; i++) cartelle[parti.slice(0, i).join("/")] = true
        }
        for (const c of Object.keys(cartelle).sort())
            r.push({ tipo: Core.tr("ui.zk_meta_cartella"), testo: c + "/", azione: () => { if (!Core.ui.sidebar) Core.salvaUi("sidebar", true); laterale.mostraCartella(c) } })
        for (const t of Core.tags)
            r.push({ tipo: Core.tr("ui.zk_meta_tag"), testo: "#" + t.name, azione: () => { if (!Core.ui.sidebar) Core.salvaUi("sidebar", true); laterale.mostraTag(t.name) } })
        for (const n of Core.note)
            r.push({ tipo: Core.tr("ui.zk_nota"), testo: n.title + (n.id.indexOf("/") > 0 ? "  ·  " + n.id.replace(/\/[^\/]*$/, "") : ""), azione: () => { f.vistaGrafo = false; Core.apri(n.id) } })
        return r
    }

    // --- barra in alto ----------------------------------------------------------
    Rectangle {
        id: barra
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: Core.alto(54)
        color: Core.c.surface
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Core.c.inactive_line }
        Row {
            id: sinistra
            anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
            spacing: 6
            Pulsante {
                testo: "◧"; dimensione: 14; width: 36; height: Core.alto(32)
                accento: f.laterale
                visible: f.width >= 760
                onPremuto: Core.salvaUi("sidebar", !Core.ui.sidebar)
            }
            Pulsante { testo: "◀"; dimensione: 13; width: 36; height: Core.alto(32); opacity: Core.posStoria > 0 ? 1 : 0.4; onPremuto: Core.indietro() }
            Pulsante { testo: "▶"; dimensione: 13; width: 36; height: Core.alto(32); opacity: Core.posStoria < Core.storia.length - 1 ? 1 : 0.4; onPremuto: Core.avanti() }
        }
        // il titolo della nota (clic: rinomina) e la cartella
        Item {
            anchors { left: sinistra.right; leftMargin: 14; right: destra.left; rightMargin: 12; top: parent.top; bottom: parent.bottom }
            Text {
                id: titolo
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; verticalCenterOffset: sottotitolo.text ? -7 : 0 }
                elide: Text.ElideRight
                text: f.vistaGrafo ? Core.tr("ui.zk_grafo") : Core.notaCorrente ? Core.notaCorrente.title : "Core:Zettel"
                color: Core.c.text
                font.family: Core.car(18, "titles"); font.pixelSize: Core.px(18, "titles"); font.hintingPreference: Core.nitido(18, "titles"); font.letterSpacing: Core.passo(18, "titles", "", 1); font.weight: Font.Bold
                MouseArea {
                    anchors.fill: parent
                    enabled: !!Core.notaCorrente && !f.vistaGrafo
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: f.rinomina()
                }
            }
            // dove sta la nota: vault › cartelle › file (un clic mostra le note
            // della cartella nella barra laterale)
            Text {
                id: sottotitolo
                visible: f.vistaGrafo || !Core.corrente
                anchors { left: parent.left; right: parent.right; top: titolo.bottom }
                elide: Text.ElideMiddle
                text: f.vistaGrafo ? Core.info.dir : ""
                color: Core.c.dim_text
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }
            Briciole {
                visible: !f.vistaGrafo && !!Core.corrente
                anchors { left: parent.left; right: parent.right; top: titolo.bottom; topMargin: -2 }
                height: Core.alto(18)
                dimensione: 11
                readonly property var cartelle: Core.corrente.indexOf("/") > 0 ? Core.corrente.split("/").slice(0, -1) : []
                voci: [Core.info.dir.replace(/\/+$/, "").replace(/.*\//, "") || "vault"].concat(cartelle)
                      .concat([Core.corrente.replace(/.*\//, "") + ".md" + (Core.sporco ? "  •" : "")])
                onScelto: i => {
                    if (i === voci.length - 1) return
                    if (!Core.ui.sidebar) Core.salvaUi("sidebar", true)
                    laterale.mostraCartella(i === 0 ? "" : cartelle.slice(0, i).join("/"))
                }
            }
        }
        Row {
            id: destra
            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            spacing: 6
            readonly property bool stretta: f.width < 1100
            Repeater {
                model: [["edit", "ui.zk_modifica", "✎"], ["split", "ui.zk_diviso", "◫"], ["preview", "ui.zk_anteprima", "◉"]]
                Pulsante {
                    required property var modelData
                    testo: destra.stretta ? modelData[2] : Core.tr(modelData[1]); dimensione: destra.stretta ? 14 : 12; height: Core.alto(32)
                    width: destra.stretta ? 36 : implicitWidth
                    accento: !f.vistaGrafo && f.modo === modelData[0]
                    onPremuto: { f.vistaGrafo = false; Core.salvaUi("mode", modelData[0]) }
                }
            }
            Item { width: 6; height: 1 }
            Pulsante {
                testo: destra.stretta ? "⬡" : Core.tr("ui.zk_grafo"); dimensione: destra.stretta ? 15 : 12; height: Core.alto(32)
                width: destra.stretta ? 36 : implicitWidth
                accento: f.vistaGrafo
                onPremuto: f.vistaGrafo = !f.vistaGrafo
            }
            Item { width: 6; height: 1 }
            Pulsante { testo: destra.stretta ? "+" : "+ " + Core.tr("ui.zk_nota"); dimensione: destra.stretta ? 15 : 12; height: Core.alto(32); width: destra.stretta ? 36 : implicitWidth; accento: true; onPremuto: f.nuova("") }
            Pulsante {
                testo: "◨"; dimensione: 14; width: 36; height: Core.alto(32)
                visible: f.width >= 1000
                accento: f.pannello
                onPremuto: Core.salvaUi("panel", !Core.ui.panel)
            }
            Pulsante { testo: "≡"; dimensione: 15; width: 40; height: Core.alto(32); onPremuto: menu.visible = !menu.visible }
        }
    }

    // menu dei comandi meno frequenti
    MouseArea {
        anchors.fill: parent
        visible: menu.visible
        z: 49
        onClicked: menu.visible = false
    }
    Smussato {
        id: menu
        visible: false
        z: 50
        anchors { right: parent.right; rightMargin: 12; top: barra.bottom; topMargin: 4 }
        width: 290; height: voci.implicitHeight + 16
        riempimento: Core.c.panel; linea: Core.c.accent
        onVisibleChanged: if (visible) Core.risincronizza()
        Column {
            id: voci
            anchors { fill: parent; margins: 8 }
            Repeater {
                model: [
                    ["ui.zk_apri_cartella", "Ctrl+Shift+O", true, () => cartella.apri()],
                    ["ui.zk_salto", "Ctrl+O", true, () => salto.apri()],
                    ["ui.zk_cerca_nota", "Ctrl+F", !!Core.corrente, () => f.cerca(false)],
                    ["ui.zk_sostituisci", "Ctrl+H", !!Core.corrente, () => f.cerca(true)],
                    ["ui.zk_cerca_tutte", "Ctrl+Shift+F", true, () => f.cercaOvunque()],
                    ["ui.zk_vai_riga", "Ctrl+Shift+G", !!Core.corrente, () => f.chiediRiga()],
                    ["ui.zk_numeri_riga", "", true, () => Core.salvaUi("line_numbers", !editor.conNumeri), editor.conNumeri],
                    ["ui.zk_rinomina", "F2", !!Core.notaCorrente, () => f.rinomina()],
                    ["ui.zk_copia_link", "", !!Core.notaCorrente, () => { Quickshell.clipboardText = "[[" + Core.nomeLinkDi(Core.corrente) + "]]"; Core.avviso = Core.tr("ui.zk_copiato") }],
                    ["ui.zk_mostra_file", "", !!Core.notaCorrente, () => Qt.openUrlExternally("file://" + encodeURI(Core.percorso.slice(0, Core.percorso.lastIndexOf("/"))).replace(/#/g, "%23").replace(/\?/g, "%3F"))],
                    ["ui.zk_grafo_orfane", "", true, () => Core.salvaUi("graph_orphans", !Core.ui.graph_orphans), !!Core.ui.graph_orphans],
                    ["ui.zk_elimina", "", !!Core.notaCorrente, () => f.elimina()]
                ]
                Rectangle {
                    required property var modelData
                    width: voci.width; height: Core.alto(32)
                    opacity: modelData[2] ? 1 : 0.4
                    color: am.containsMouse && modelData[2] ? Core.alfa(Core.c.accent, 0.15) : "transparent"
                    Text {
                        anchors { verticalCenter: parent.verticalCenter; left: parent.left; leftMargin: 10 }
                        text: (parent.modelData.length > 4 ? (parent.modelData[4] ? "☑ " : "☐ ") : "") + Core.tr(parent.modelData[0])
                        color: parent.modelData[0] === "ui.zk_elimina" ? Core.c.critical : Core.c.text
                        font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                    }
                    Text {
                        anchors { verticalCenter: parent.verticalCenter; right: parent.right; rightMargin: 10 }
                        text: Core.tasti(parent.modelData[1]); color: Core.c.dim_text
                        font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                    }
                    MouseArea { id: am; anchors.fill: parent; hoverEnabled: true; onClicked: if (parent.modelData[2]) { menu.visible = false; parent.modelData[3]() } }
                }
            }
        }
    }

    // la nota è cambiata su disco mentre la si modificava
    Rectangle {
        id: avvisoConflitto
        visible: Core.conflitto
        z: 10
        anchors { left: centro.left; right: centro.right; top: barra.bottom }
        height: visible ? 42 : 0
        color: Core.alfa(Core.c.maintenance, 0.18)
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Core.c.maintenance }
        Text {
            anchors { left: parent.left; leftMargin: 14; right: bottoniConflitto.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
            text: Core.tr("ui.zk_conflitto"); elide: Text.ElideRight
            color: Core.c.maintenance; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
        }
        Row {
            id: bottoniConflitto
            anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
            spacing: 6
            Pulsante { testo: Core.tr("ui.zk_ricarica"); dimensione: 11; height: Core.alto(28); onPremuto: Core.ricaricaDaDisco() }
            Pulsante { testo: Core.tr("ui.zk_sovrascrivi"); dimensione: 11; height: Core.alto(28); colore: Core.c.maintenance; accento: true; onPremuto: Core.salva(true) }
        }
    }

    // --- corpo ---------------------------------------------------------------------
    Laterale {
        id: laterale
        anchors { left: parent.left; top: barra.bottom; bottom: stato.top }
        width: f.laterale ? f.larghezzaLat : 0
        visible: f.laterale
        clip: true
        finestra: f
    }
    Rectangle { visible: f.laterale; anchors { left: laterale.right; top: barra.bottom; bottom: stato.top } width: 1; color: Core.c.inactive_line }
    Maniglia {
        visible: f.laterale
        anchors.horizontalCenter: laterale.right
        onTrascina: x => f.latTrascinata = x
        onFine: { if (f.latTrascinata > 0) Core.salvaUi("sidebar_width", f.larghezzaLat); f.latTrascinata = -1 }
        onDoppio: { f.latTrascinata = -1; Core.salvaUi("sidebar_width", Core.uiSerie.sidebar_width) }
    }

    Item {
        id: centro
        anchors { left: laterale.right; leftMargin: f.laterale ? 1 : 0; right: f.pannello ? pannello.left : parent.right; rightMargin: f.pannello ? 1 : 0
                  top: avvisoConflitto.bottom; bottom: stato.top }
        clip: true
        readonly property bool conEditor: !f.vistaGrafo && !!Core.corrente && f.modo !== "preview"
        readonly property bool conAnteprima: !f.vistaGrafo && !!Core.corrente && f.modo !== "edit"
        property real divisione: Core.ui.split || 0.5
        Editor {
            id: editor
            anchors { left: parent.left; top: parent.top; bottom: occorrenze.top }
            width: centro.conAnteprima ? Math.round(parent.width * centro.divisione) : parent.width
            visible: centro.conEditor
            onSegui: b => Core.seguiLink(b)
            onEsci: if (ricerca.aperta) ricerca.chiudi()
            onSeguiTag: t => { Core.salvaUi("sidebar", true); laterale.mostraTag(t.toLowerCase()) }
        }
        Rectangle {
            visible: centro.conEditor && centro.conAnteprima
            x: editor.width; width: 1; height: editor.height
            color: Core.c.inactive_line
        }
        MouseArea {
            visible: centro.conEditor && centro.conAnteprima
            x: editor.width - 4; width: 9; height: editor.height
            cursorShape: Qt.SizeHorCursor
            preventStealing: true
            onPositionChanged: m => { if (pressed) centro.divisione = Math.max(0.2, Math.min(0.8, mapToItem(centro, m.x, 0).x / centro.width)) }
            onReleased: Core.salvaUi("split", Math.round(centro.divisione * 100) / 100)
            onDoubleClicked: { centro.divisione = 0.5; Core.salvaUi("split", 0.5) }
        }
        Anteprima {
            id: anteprima
            anchors { right: parent.right; top: parent.top; bottom: occorrenze.top }
            width: centro.conEditor ? parent.width - editor.width - 1 : parent.width
            visible: centro.conAnteprima
            onSegui: b => Core.seguiLink(b)
            onSeguiId: (id, sez) => Core.apri(id)
            onSeguiTag: t => { Core.salvaUi("sidebar", true); laterale.mostraTag(t) }
        }
        // cerca e sostituisci: la barra di Core:Edit, con l'anteprima sopra
        Occorrenze {
            id: occorrenze
            anchors { left: parent.left; right: parent.right; bottom: ricerca.top }
            ricerca: ricerca
            visible: ricerca.visible && ricerca.elencoAperto
            height: visible ? Math.round(Math.min(Core.alto(190), centro.height * 0.36)) : 0
        }
        Ricerca {
            id: ricerca
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            finestra: f
            ed: editor
            conRighe: true
            massimo: 5000
            nomeElenco: "ui.zk_anteprima"
            // con le espressioni e sostituendo l'anteprima c'è, se non la si toglie
            elencoAperto: Core.ui.search_preview !== false && (regex || sostituzione)
            visible: aperta && centro.conEditor
            onElenco: {
                if (elencoAperto) Core.salvaUi("search_preview", false)
                else { Core.salvaUi("search_preview", true); if (!regex && !sostituzione) sostituzione = true }
            }
        }
        Connections {
            target: Core
            function onNotaAperta() { ricerca.selezione(false); ricerca.ancora = 0 }
        }
        // senza l'editor (anteprima, grafo, nessuna nota) la barra si chiude
        onConEditorChanged: if (!conEditor && ricerca.aperta) ricerca.chiudi()
        Grafo {
            id: grafo
            anchors.fill: parent
            visible: f.vistaGrafo
            orfane: !!Core.ui.graph_orphans
            tag: laterale.filtroTag
            onApri: id => { f.vistaGrafo = false; Core.apri(id) }
        }
        // nessuna nota aperta
        Column {
            visible: !f.vistaGrafo && !Core.corrente
            anchors.centerIn: parent
            width: Math.min(parent.width - 60, 460)
            spacing: 14
            Text {
                width: parent.width; horizontalAlignment: Text.AlignHCenter
                text: "CORE:ZETTEL"; color: Core.c.accent
                font.family: Core.car(22, "titles"); font.pixelSize: Core.px(22, "titles"); font.hintingPreference: Core.nitido(22, "titles"); font.letterSpacing: Core.passo(22, "titles", "", 4); font.weight: Font.Bold
            }
            Text {
                width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                text: Core.note.length ? Core.trN("ui.zk_vuoto_scegli", Core.note.length) : Core.tr("ui.zk_vuoto_nuovo")
                color: Core.c.dim_text; font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 8
                Pulsante { testo: "+ " + Core.tr("ui.zk_nuova_nota"); dimensione: 12; accento: true; onPremuto: f.nuova("") }
                Pulsante { visible: Core.note.length > 0; testo: Core.tr("ui.zk_salto"); dimensione: 12; onPremuto: salto.apri() }
                Pulsante { testo: Core.tr("ui.zk_apri_cartella"); dimensione: 12; onPremuto: cartella.apri() }
            }
            Text {
                width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                text: Core.tr("ui.zk_aiuto_tasti")
                color: Core.alfa(Core.c.dim_text, 0.8); font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                topPadding: 10
            }
        }
    }

    Rectangle { visible: f.pannello; anchors { right: pannello.left; top: barra.bottom; bottom: stato.top } width: 1; color: Core.c.inactive_line }
    PannelloLink {
        id: pannello
        anchors { right: parent.right; top: barra.bottom; bottom: stato.top }
        width: f.pannello ? f.larghezzaPan : 0
        visible: f.pannello
        clip: true
        finestra: f
    }
    Maniglia {
        visible: f.pannello
        anchors.horizontalCenter: pannello.left
        onTrascina: x => f.panTrascinata = f.width - x
        onFine: { if (f.panTrascinata > 0) Core.salvaUi("panel_width", f.larghezzaPan); f.panTrascinata = -1 }
        onDoppio: { f.panTrascinata = -1; Core.salvaUi("panel_width", Core.uiSerie.panel_width) }
    }

    // le parole si contano in una pausa: a ogni tasto, in una nota lunga, si sentirebbe
    property int parole: 0
    function contaParole() { parole = (Core.testo.match(/\S+/g) || []).length }
    Timer { id: tParole; interval: 400; onTriggered: f.contaParole() }
    Connections { target: Core; function onTestoChanged() { tParole.restart() } function onTestoCaricato() { tParole.stop(); f.contaParole() } }

    // --- stato in basso --------------------------------------------------------------
    Rectangle {
        id: stato
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Core.alto(28)
        color: Core.c.surface
        Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: Core.c.inactive_line }
        Text {
            anchors { left: parent.left; leftMargin: 12; right: info.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
            elide: Text.ElideRight
            text: Core.errore || Core.avviso || Core.info.dir
            color: Core.errore ? Core.c.critical : Core.avviso ? Core.c.accent : Core.c.dim_text
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            MouseArea { anchors.fill: parent; enabled: Core.errore !== ""; onClicked: Core.errore = "" }
        }
        Text {
            id: info
            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            text: {
                let t = Core.trN("ui.zk_n_note", Core.note.length)
                if (Core.corrente) {
                    t = Core.trN("ui.zk_n_parole", f.parole) + " · " + t
                    if (centro.conEditor) t = Core.tr("ui.ed_riga_col", editor.riga, editor.colonna) + " · " + t
                    t = (Core.conflitto ? Core.tr("ui.zk_stato_conflitto") : Core.salvando || Core.sporco ? Core.tr("ui.zk_stato_modifiche") : Core.tr("ui.zk_stato_salvato")) + " · " + t
                }
                return t
            }
            color: Core.conflitto ? Core.c.maintenance : Core.c.dim_text
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        }
    }

    component Maniglia: MouseArea {
        id: mn
        signal trascina(real x)
        signal fine()
        signal doppio()
        anchors { top: barra.bottom; bottom: stato.top }
        width: 8
        z: 5
        hoverEnabled: true
        cursorShape: Qt.SizeHorCursor
        preventStealing: true
        onPositionChanged: m => { if (pressed) trascina(mapToItem(f, m.x, 0).x) }
        onReleased: fine()
        onDoubleClicked: doppio()
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 2; height: parent.height
            color: Core.c.accent
            opacity: mn.containsMouse || mn.pressed ? 0.8 : 0
        }
    }

    // --- dialoghi ------------------------------------------------------------------------
    Dialogo { id: dialogo; anchors.fill: parent; scelta: sceltaCartella; onChiuso: f.fuocoEditor() }
    DialogoCartella { id: cartella; anchors.fill: parent; scelta: sceltaCartella; onChiuso: f.fuocoEditor() }
    // il selettore comune di Core:WM (sopra i dialoghi)
    SceltaFile {
        id: sceltaCartella
        // chiuso il selettore, il fuoco torna al dialogo che l'ha aperto
        onVisibleChanged: if (!visible) { if (cartella.aperto) cartella.riprendiFuoco(); else if (dialogo.aperto) dialogo.riprendiFuoco() }
    }
    Menu {
        id: menuPezzi
        anchors.fill: parent
        onChiuso: { const c = f._campoMenu; f._campoMenu = null; Qt.callLater(() => { if (c) c.forceActiveFocus() }) }
    }
    Salto { id: salto; anchors.fill: parent; onChiuso: f.fuocoEditor() }
    VaiA { id: vaiA; onChiuso: f.fuocoEditor() }
    Connections { target: Core; function onVaiAChiesto() { if (!vaiA.visible) vaiA.apri(f.mete()) } }
    Conferma { id: conferma; anchors.fill: parent; onChiuso: f.fuocoEditor() }
    Component.onCompleted: forceActiveFocus()
}
