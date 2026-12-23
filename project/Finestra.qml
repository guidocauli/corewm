// Core:Project — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La finestra di Core:Project: in alto la vista (o il progetto con il suo
// avanzamento), la cattura veloce e i comandi; a sinistra viste, progetti e
// tag; al centro l'elenco (o l'albero WBS, o la bacheca); a destra il
// dettaglio dell'attività scelta; in basso lo stato.
// Tasti: Ctrl+N cattura, Ctrl+Shift+N nuovo progetto, Ctrl+F cerca,
// Ctrl+1…5 viste, Ctrl+B barra laterale, Ctrl+I dettaglio, Ctrl+T albero/
// bacheca; nell'elenco ↑↓ scelta, Spazio chiusa, Invio dettaglio, Canc
// elimina, Tab/Maiusc+Tab sotto/fuori, Alt+↑↓ sposta; Ctrl+K vai a…,
// Alt+←/→ cronologia (viste, progetti, attività aperte).
import QtQuick
import Quickshell

Item {
    id: f
    property string iniziale: ""
    readonly property bool laterale: Core.ui.sidebar && width >= 720
    readonly property bool conDettaglio: Core.ui.detail && width >= 980 && !!Core.selezionata
    property real latTrascinata: -1
    property real detTrascinata: -1
    readonly property real larghezzaLat: Math.round(Math.max(190, Math.min(latTrascinata > 0 ? latTrascinata : Core.ui.sidebar_width, width * 0.3)))
    readonly property real larghezzaDet: Math.round(Math.max(300, Math.min(detTrascinata > 0 ? detTrascinata : Core.ui.detail_width, width * 0.45)))

    function nomeVista() {
        if (Core.vista === "project") return Core.progettoCorrente ? Core.progettoCorrente.name : ""
        return Core.tr("ui.pj_vista_" + Core.vista)
    }
    // corewm-project PROGETTO: per ID o nome (anche l'inizio)
    function apriProgetto(rif) {
        const r = String(rif).toLowerCase()
        const p = Core.progetti.find(x => x.id === rif) || Core.progetti.find(x => x.name.toLowerCase() === r)
                  || Core.progetti.find(x => x.name.toLowerCase().indexOf(r) === 0)
        if (p) Core.mostra("project", p.id)
        else Core.errore = Core.tr("ui.pj_progetto_non_trovato", rif)
    }
    Connections {
        target: Core
        enabled: f.iniziale !== ""
        function onRicaricato() { const p = f.iniziale; f.iniziale = ""; f.apriProgetto(p) }
    }
    function cattura() { campoCattura.input.forceActiveFocus() }
    function nuovoProgetto() { dialogoProgetto.apri(null) }
    function modificaProgetto() { if (Core.progettoCorrente) dialogoProgetto.apri(Core.progettoCorrente) }
    function eliminaSelezionata() {
        const t = Core.dettaglio ? Core.dettaglio.task : Core.perId[Core.selezionata]
        if (!t) return
        conferma.chiedi(Core.tr("ui.pj_elimina"), t.children > 0 ? Core.tr("ui.pj_elimina_testo_figli", t.title, t.children) : Core.tr("ui.pj_elimina_testo", t.title), [
            { testo: Core.tr("ui.annulla") },
            { testo: Core.tr("ui.pj_elimina"), pericolo: true, azione: () => Core.elimina(t.id) }
        ])
    }
    function fuocoElenco() { if (Core.modo === "board") bacheca.forceActiveFocus(); else elenco.forceActiveFocus() }

    Shortcut { sequence: "Ctrl+N"; onActivated: f.cattura() }
    Shortcut { sequence: "Ctrl+Shift+N"; onActivated: f.nuovoProgetto() }
    Shortcut { sequence: "Ctrl+F"; onActivated: { if (!Core.ui.sidebar) Core.salvaUi("sidebar", true); laterale.apriRicerca() } }
    Shortcut { sequence: "Ctrl+B"; onActivated: Core.salvaUi("sidebar", !Core.ui.sidebar) }
    Shortcut { sequence: "Ctrl+I"; onActivated: Core.salvaUi("detail", !Core.ui.detail) }
    Shortcut { sequence: "Ctrl+T"; enabled: Core.vista === "project"; onActivated: Core.salvaUi("mode", Core.modo === "tree" ? "board" : "tree") }
    Shortcut { sequence: "Ctrl+1"; onActivated: Core.mostra("inbox") }
    Shortcut { sequence: "Ctrl+2"; onActivated: Core.mostra("today") }
    Shortcut { sequence: "Ctrl+3"; onActivated: Core.mostra("week") }
    Shortcut { sequence: "Ctrl+4"; onActivated: Core.mostra("overdue") }
    Shortcut { sequence: "Ctrl+5"; onActivated: Core.mostra("all") }
    Shortcut { sequence: "Ctrl+K"; onActivated: vaiA.apri(f.mete()) }
    Shortcut { sequence: "Alt+Left"; onActivated: cron.indietro() }
    Shortcut { sequence: "Alt+Right"; onActivated: cron.avanti() }

    // --- cronologia: vista, progetto e attività aperta ---------------------------------
    Cronologia {
        id: cron
        onVai: l => {
            if (l.v !== Core.vista || (l.p || "") !== Core.progettoVista) Core.mostra(l.v, l.p)
            Core.seleziona(l.s || "")
        }
    }
    Timer { id: tSegna; interval: 400; onTriggered: cron.segna({ v: Core.vista, p: Core.progettoVista, s: Core.selezionata }) }
    Connections {
        target: Core
        function onVistaChanged() { if (!cron.ripristino) tSegna.restart() }
        function onProgettoVistaChanged() { if (!cron.ripristino) tSegna.restart() }
        function onSelezionataChanged() { if (!cron.ripristino) tSegna.restart() }
        function onVaiAChiesto() { if (!vaiA.visible) vaiA.apri(f.mete()) }
    }
    // tasti indietro e avanti del mouse
    MouseArea {
        anchors.fill: parent
        z: -1
        acceptedButtons: Qt.BackButton | Qt.ForwardButton
        onPressed: m => { if (m.button === Qt.BackButton) cron.indietro(); else cron.avanti() }
    }

    // Vai a… (Ctrl+K): viste, progetti, tag, attività della vista e comandi
    function mete() {
        const r = []
        for (const v of ["inbox", "today", "week", "overdue", "all"])
            r.push({ tipo: Core.tr("ui.pj_meta_vista"), testo: Core.tr("ui.pj_vista_" + v), azione: () => Core.mostra(v) })
        for (const p of Core.progetti)
            r.push({ tipo: Core.tr("ui.pj_progetto"), testo: p.name + "  ·  " + p.progress + "%", azione: () => Core.mostra("project", p.id) })
        for (const t of Core.tags)
            r.push({ tipo: Core.tr("ui.pj_meta_tag"), testo: "#" + t.name, azione: () => { if (!Core.ui.sidebar) Core.salvaUi("sidebar", true); Core.filtroTag = t.name } })
        for (const t of Core.attivita)
            r.push({ tipo: Core.tr("ui.pj_meta_attivita"), testo: t.title + (t.project_name ? "  ·  " + t.project_name : ""), azione: () => { Core.seleziona(t.id); if (!Core.ui.detail) Core.salvaUi("detail", true) } })
        const az = Core.tr("ui.pj_meta_azione")
        r.push({ tipo: az, testo: Core.tr("ui.pj_meta_cattura"), azione: () => f.cattura() })
        r.push({ tipo: az, testo: Core.tr("ui.pj_progetto") + " (" + Core.tr("ui.pj_meta_nuovo") + ")", azione: () => f.nuovoProgetto() })
        if (Core.vista === "project") r.push({ tipo: az, testo: Core.tr("ui.pj_modifica_progetto"), azione: () => f.modificaProgetto() })
        r.push({ tipo: az, testo: Core.tr("ui.pj_esporta"), azione: () => scambio.apri("export") })
        r.push({ tipo: az, testo: Core.tr("ui.pj_importa"), azione: () => scambio.apri("import") })
        return r
    }

    // --- barra in alto ------------------------------------------------------------
    Rectangle {
        id: barra
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: Core.alto(54)
        color: Core.c.surface
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Core.c.inactive_line }
        Pulsante {
            id: btLat
            anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
            testo: "◧"; dimensione: 14; width: 36; height: Core.alto(32)
            accento: f.laterale
            visible: f.width >= 720
            onPremuto: Core.salvaUi("sidebar", !Core.ui.sidebar)
        }
        Item {
            id: titoli
            anchors { left: btLat.visible ? btLat.right : parent.left; leftMargin: 14; top: parent.top; bottom: parent.bottom }
            width: Math.min(Math.max(titolo.implicitWidth, 120), barra.width * 0.3)
            Text {
                id: titolo
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; verticalCenterOffset: sottotitolo.text ? -7 : 0 }
                elide: Text.ElideRight
                text: f.nomeVista() || "Core:Project"
                color: Core.vista === "project" ? Core.coloreProgetto(Core.progettoCorrente) : Core.c.text
                font.family: Core.car(18, "titles"); font.pixelSize: Core.px(18, "titles"); font.hintingPreference: Core.nitido(18, "titles"); font.letterSpacing: Core.passo(18, "titles", "", 1); font.weight: Font.Bold
                MouseArea {
                    anchors.fill: parent
                    enabled: Core.vista === "project"
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: f.modificaProgetto()
                }
            }
            Text {
                id: sottotitolo
                anchors { left: parent.left; right: parent.right; top: titolo.bottom }
                elide: Text.ElideRight
                text: {
                    const p = Core.progettoCorrente
                    if (Core.vista === "project" && p)
                        return Core.tr("ui.pj_stato_" + p.status) + " · " + p.progress + "% · " + Core.trN("ui.pj_n_aperte", p.open)
                               + (p.due ? " · " + Core.tr("ui.pj_entro", Core.dataBreve(p.due)) : "")
                    return Core.trN("ui.pj_n_attivita", Core.attivita.length)
                }
                color: Core.c.dim_text
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }
        }
        // cattura veloce: "testo #tag !2 @venerdì"
        CampoTesto {
            id: campoCattura
            anchors { left: titoli.right; leftMargin: 16; right: destra.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
            mono: false
            Text {
                parent: campoCattura.input
                anchors.verticalCenter: parent.verticalCenter
                visible: !campoCattura.input.text && !campoCattura.input.activeFocus
                text: Core.vista === "project" && Core.progettoCorrente ? Core.tr("ui.pj_cattura_progetto", Core.progettoCorrente.name) : Core.tr("ui.pj_cattura")
                color: Core.c.dim_text; elide: Text.ElideRight; width: parent.width
                font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
            }
            onInvio: Core.cattura(testo, ok => { if (ok) campoCattura.testo = "" })
            input.Keys.onEscapePressed: { campoCattura.testo = ""; f.fuocoElenco() }
        }
        Row {
            id: destra
            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            spacing: 6
            readonly property bool stretta: f.width < 1150
            Repeater {
                model: Core.vista === "project" ? [["tree", "ui.pj_albero", "☰"], ["board", "ui.pj_bacheca", "▥"]] : []
                Pulsante {
                    required property var modelData
                    testo: destra.stretta ? modelData[2] : Core.tr(modelData[1]); dimensione: destra.stretta ? 14 : 12; height: Core.alto(32)
                    width: destra.stretta ? 36 : implicitWidth
                    accento: Core.modo === modelData[0]
                    onPremuto: { Core.salvaUi("mode", modelData[0]); Core.caricaVista() }
                }
            }
            Item { width: 6; height: 1; visible: Core.vista === "project" }
            Pulsante {
                testo: destra.stretta ? "+" : "+ " + Core.tr("ui.pj_progetto"); dimensione: destra.stretta ? 15 : 12; height: Core.alto(32)
                width: destra.stretta ? 36 : implicitWidth
                onPremuto: f.nuovoProgetto()
            }
            Pulsante {
                testo: "◨"; dimensione: 14; width: 36; height: Core.alto(32)
                visible: f.width >= 980
                accento: Core.ui.detail
                onPremuto: Core.salvaUi("detail", !Core.ui.detail)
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
        width: 300; height: voci.implicitHeight + 16
        riempimento: Core.c.panel; linea: Core.c.accent
        onVisibleChanged: if (visible) Core.risincronizza()
        Column {
            id: voci
            anchors { fill: parent; margins: 8 }
            Repeater {
                model: [
                    ["ui.pj_modifica_progetto", "", Core.vista === "project", () => f.modificaProgetto()],
                    ["ui.pj_mostra_chiuse", "", true, () => { Core.salvaUi("closed", !Core.ui.closed); Core.caricaVista() }, !!Core.ui.closed],
                    ["ui.pj_esporta", "", true, () => scambio.apri("export")],
                    ["ui.pj_importa", "", true, () => scambio.apri("import")],
                    ["ui.pj_pubblica_cal", "", true, () => Core.chiedi("publish", {}, (ok, n) => { if (ok) Core.avviso = Core.trN("ui.pj_pubblicate", n) })],
                    ["ui.pj_elimina_progetto", "", Core.vista === "project", () => {
                        const p = Core.progettoCorrente
                        conferma.chiedi(Core.tr("ui.pj_elimina_progetto"), Core.tr("ui.pj_elimina_progetto_testo", p.name, p.open + p.closed), [
                            { testo: Core.tr("ui.annulla") },
                            { testo: Core.tr("ui.pj_elimina"), pericolo: true, azione: () => Core.eliminaProgetto(p.id) }
                        ])
                    }]
                ]
                Rectangle {
                    required property var modelData
                    width: voci.width; height: Core.alto(32)
                    opacity: modelData[2] ? 1 : 0.4
                    color: am.containsMouse && modelData[2] ? Core.alfa(Core.c.accent, 0.15) : "transparent"
                    Text {
                        anchors { verticalCenter: parent.verticalCenter; left: parent.left; leftMargin: 10 }
                        text: (parent.modelData.length > 4 ? (parent.modelData[4] ? "☑ " : "☐ ") : "") + Core.tr(parent.modelData[0])
                        color: parent.modelData[0] === "ui.pj_elimina_progetto" ? Core.c.critical : Core.c.text
                        font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                    }
                    MouseArea { id: am; anchors.fill: parent; hoverEnabled: true; onClicked: if (parent.modelData[2]) { menu.visible = false; parent.modelData[3]() } }
                }
            }
        }
    }

    // --- corpo -------------------------------------------------------------------------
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
        anchors { left: laterale.right; leftMargin: f.laterale ? 1 : 0; right: f.conDettaglio ? dettaglio.left : parent.right; rightMargin: f.conDettaglio ? 1 : 0
                  top: barra.bottom; bottom: stato.top }
        clip: true
        Elenco {
            id: elenco
            anchors.fill: parent
            visible: Core.modo !== "board"
            finestra: f
        }
        Bacheca {
            id: bacheca
            anchors.fill: parent
            visible: Core.modo === "board"
        }
        // vista vuota
        Column {
            visible: Core.attivita.length === 0
            anchors.centerIn: parent
            width: Math.min(parent.width - 60, 460)
            spacing: 14
            Text {
                width: parent.width; horizontalAlignment: Text.AlignHCenter
                text: Core.progetti.length === 0 && Core.conteggi.open === 0 ? "CORE:PROJECT" : Core.tr("ui.pj_niente")
                color: Core.c.accent
                font.family: Core.car(20, "titles"); font.pixelSize: Core.px(20, "titles"); font.hintingPreference: Core.nitido(20, "titles"); font.letterSpacing: Core.passo(20, "titles", "", 4); font.weight: Font.Bold
            }
            Text {
                width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                text: Core.progetti.length === 0 && Core.conteggi.open === 0 ? Core.tr("ui.pj_benvenuto") : Core.tr("ui.pj_vuota_" + Core.vista)
                color: Core.c.dim_text; font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 8
                Pulsante { testo: Core.tr("ui.pj_nuova_attivita"); dimensione: 12; accento: true; onPremuto: f.cattura() }
                Pulsante { testo: "+ " + Core.tr("ui.pj_progetto"); dimensione: 12; onPremuto: f.nuovoProgetto() }
            }
            Text {
                width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                text: Core.tr("ui.pj_aiuto_cattura")
                color: Core.alfa(Core.c.dim_text, 0.8); font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                topPadding: 10
            }
        }
    }

    Rectangle { visible: f.conDettaglio; anchors { right: dettaglio.left; top: barra.bottom; bottom: stato.top } width: 1; color: Core.c.inactive_line }
    Dettaglio {
        id: dettaglio
        anchors { right: parent.right; top: barra.bottom; bottom: stato.top }
        width: f.conDettaglio ? f.larghezzaDet : 0
        visible: f.conDettaglio
        clip: true
        finestra: f
    }
    Maniglia {
        visible: f.conDettaglio
        anchors.horizontalCenter: dettaglio.left
        onTrascina: x => f.detTrascinata = f.width - x
        onFine: { if (f.detTrascinata > 0) Core.salvaUi("detail_width", f.larghezzaDet); f.detTrascinata = -1 }
        onDoppio: { f.detTrascinata = -1; Core.salvaUi("detail_width", Core.uiSerie.detail_width) }
    }

    // --- stato in basso ------------------------------------------------------------------
    Rectangle {
        id: stato
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Core.alto(28)
        color: Core.c.surface
        Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: Core.c.inactive_line }
        Text {
            anchors { left: parent.left; leftMargin: 12; right: info.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
            elide: Text.ElideRight
            text: Core.errore || Core.avviso || Core.tr("ui.pj_aiuto_tasti")
            color: Core.errore ? Core.c.critical : Core.avviso ? Core.c.accent : Core.c.dim_text
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            MouseArea { anchors.fill: parent; enabled: Core.errore !== ""; onClicked: Core.errore = "" }
        }
        Text {
            id: info
            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            text: Core.trN("ui.pj_n_aperte", Core.conteggi.open) + (Core.conteggi.overdue ? " · " + Core.trN("ui.pj_n_ritardo", Core.conteggi.overdue) : "")
            color: Core.conteggi.overdue ? Core.c.maintenance : Core.c.dim_text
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

    // --- dialoghi ----------------------------------------------------------------------------
    DialogoProgetto { id: dialogoProgetto; anchors.fill: parent; onChiuso: f.fuocoElenco() }
    DialogoScambio { id: scambio; anchors.fill: parent; onChiuso: f.fuocoElenco() }
    SceltaAttivita { id: sceltaAttivita; anchors.fill: parent; onChiuso: f.fuocoElenco() }
    Conferma { id: conferma; anchors.fill: parent; onChiuso: f.fuocoElenco() }
    VaiA { id: vaiA; onChiuso: f.fuocoElenco() }
    readonly property alias sceltaAttivita: sceltaAttivita
    Component.onCompleted: { elenco.forceActiveFocus(); tSegna.start() }
}
