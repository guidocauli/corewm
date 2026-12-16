// Core:Cal — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La finestra di Core:Cal: barra in alto (periodo, viste, ricerca, comandi),
// a sinistra il mese piccolo e i calendari, al centro la vista (mese,
// settimana, giorno, agenda), a destra le attività, in basso lo stato.
// Tasti: ←/→ periodo, T oggi, M/S/G/A viste (anche W/D), N nuovo evento,
// Ctrl+F cerca, Ctrl+R sincronizza, Esc chiude ricerca e dialoghi.
import QtQuick

Item {
    id: f
    property string iniziale: ""
    property string nuovoIniziale: ""       // corewm-calendar --new event|todo
    Connections {
        target: Core
        enabled: f.nuovoIniziale !== ""
        function onCalendariChanged() { const t = f.nuovoIniziale; f.nuovoIniziale = ""; f.nuovo(t === "todo" ? "todo" : "event") }
    }
    property string vista: "month"          // month, week, day, agenda
    property date giorno: Core.mezzanotte(new Date())
    property string cerca: ""
    property var risultati: []
    property date oggi: Core.mezzanotte(new Date())

    // il giorno cambia a mezzanotte (anche con la finestra aperta per giorni)
    Timer {
        interval: 60000; running: true; repeat: true
        onTriggered: { const o = Core.mezzanotte(new Date()); if (o.getTime() !== f.oggi.getTime()) f.oggi = o }
    }

    function vai(g) {
        const d = g ? Core.leggiData(g) : null
        giorno = Core.mezzanotte(d || new Date())
        if (g && vista === "agenda") vista = "day"
    }
    function nuovo(tipo, quando, intero) {
        let s = quando
        if (!s) {
            const ora = new Date()
            s = new Date(giorno.getFullYear(), giorno.getMonth(), giorno.getDate(), Math.min(23, ora.getHours() + 1), 0)
        }
        dialogo.nuovo(tipo, s, !!intero)
    }
    function apri(e) { dialogo.modifica(e) }
    function apriAccount() { account.apri() }

    readonly property date inizio: {
        if (vista === "month") return Core.inizioSettimana(new Date(giorno.getFullYear(), giorno.getMonth(), 1))
        if (vista === "week") return Core.inizioSettimana(giorno)
        return giorno
    }
    readonly property int giorni: vista === "month" ? 42 : vista === "week" ? 7 : vista === "day" ? 1 : 31
    onInizioChanged: Qt.callLater(periodo)
    onGiorniChanged: Qt.callLater(periodo)
    function periodo() { Core.periodo(inizio, Core.piuGiorni(inizio, giorni)) }
    Component.onCompleted: { if (iniziale) vai(iniziale); periodo(); forceActiveFocus() }

    function sposta(n) {
        if (vista === "month") giorno = new Date(giorno.getFullYear(), giorno.getMonth() + n, 1)
        else giorno = Core.piuGiorni(giorno, n * (vista === "week" ? 7 : vista === "day" ? 1 : 30))
    }
    readonly property string titolo: {
        if (vista === "month") return Core.cap(Core.nomeMese(giorno.getMonth())) + " " + giorno.getFullYear()
        if (vista === "day") return Core.cap(Core.dataLunga(giorno))
        const fine = Core.piuGiorni(inizio, giorni - 1)
        const m1 = Core.nomeMese(inizio.getMonth()).slice(0, 3), m2 = Core.nomeMese(fine.getMonth()).slice(0, 3)
        return inizio.getDate() + (m1 !== m2 ? " " + m1 : "") + " – " + fine.getDate() + " " + m2 + " " + fine.getFullYear()
    }

    // ricerca: corewm-cal search (tutti i calendari, anche fuori dal periodo)
    Timer {
        id: tCerca
        interval: 250
        onTriggered: {
            const q = f.cerca.trim()
            if (!q) { f.risultati = []; return }
            Core.esegui(["search", q, "--limit", "200"], (c, d) => { if (c === 0 && d && q === f.cerca.trim()) f.risultati = d })
        }
    }
    onCercaChanged: tCerca.restart()
    // dopo una modifica i risultati si rileggono
    Connections { target: Core; function onElementiChanged() { if (f.cerca.trim()) tCerca.restart() } }

    focus: true
    Keys.onPressed: ev => {
        if (dialogo.aperto || account.aperto || file.aperto || conferma.aperto) return
        const ctrl = ev.modifiers & Qt.ControlModifier
        if (ctrl && ev.key === Qt.Key_F) { campoCerca.input.forceActiveFocus(); ev.accepted = true; return }
        if (ctrl && ev.key === Qt.Key_R) { Core.sincronizza(""); ev.accepted = true; return }
        if (ctrl) return
        switch (ev.key) {
        case Qt.Key_Left: case Qt.Key_PageUp: sposta(-1); break
        case Qt.Key_Right: case Qt.Key_PageDown: sposta(1); break
        case Qt.Key_T: vai(""); break
        case Qt.Key_M: vista = "month"; break
        case Qt.Key_S: case Qt.Key_W: vista = "week"; break
        case Qt.Key_G: case Qt.Key_D: vista = "day"; break
        case Qt.Key_A: vista = "agenda"; break
        case Qt.Key_N: nuovo("event"); break
        case Qt.Key_Escape: if (cerca) cerca = ""; break
        default: return
        }
        ev.accepted = true
    }

    // --- barra in alto ----------------------------------------------------------
    Rectangle {
        id: barra
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 54
        color: Core.c.surface
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Core.c.inactive_line }
        Row {
            id: sinistra
            anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
            spacing: 6
            Pulsante { testo: "◀"; dimensione: 13; width: 36; height: 32; onPremuto: f.sposta(-1) }
            Pulsante { testo: Core.tr("ui.cal_oggi"); dimensione: 13; height: 32; onPremuto: f.vai("") }
            Pulsante { testo: "▶"; dimensione: 13; width: 36; height: 32; onPremuto: f.sposta(1) }
        }
        // il titolo del periodo: nello spazio libero, rimpicciolito se serve
        Text {
            anchors { left: sinistra.right; leftMargin: 14; right: destra.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
            elide: Text.ElideRight
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 13
            text: f.titolo
            color: Core.c.text
            font.family: Core.fontTitoli; font.pixelSize: 19; font.weight: Font.Bold; font.letterSpacing: 1
        }
        Row {
            id: destra
            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            spacing: 6
            Repeater {
                model: [["month", "ui.cal_mese"], ["week", "ui.cal_settimana"], ["day", "ui.cal_giorno"], ["agenda", "ui.cal_agenda"]]
                Pulsante {
                    required property var modelData
                    testo: Core.tr(modelData[1]); dimensione: 12; height: 32
                    accento: f.vista === modelData[0]
                    onPremuto: f.vista = modelData[0]
                }
            }
            Item { width: 8; height: 1 }
            Item {
                width: 210; height: 34
                anchors.verticalCenter: parent.verticalCenter
                CampoTesto {
                    id: campoCerca
                    width: parent.width
                    testo: f.cerca
                    onModificato: f.cerca = testo
                    Keys.onEscapePressed: { f.cerca = ""; f.forceActiveFocus() }
                }
                Text {
                    visible: !campoCerca.testo && !campoCerca.input.activeFocus
                    x: 12; anchors.verticalCenter: parent.verticalCenter
                    text: Core.tr("ui.cal_cerca"); color: Core.c.dim_text
                    font.family: Core.fontTitoli; font.pixelSize: 13
                }
            }
            Item { width: 8; height: 1 }
            Pulsante { testo: "+ " + Core.tr("ui.cal_evento"); dimensione: 12; height: 32; accento: true; onPremuto: f.nuovo("event") }
            Pulsante { testo: "+ " + Core.tr("ui.cal_attivita_1"); dimensione: 12; height: 32; onPremuto: f.nuovo("todo") }
            Pulsante {
                id: pSync
                testo: Core.sincronizzando ? "…" : "⟳"
                dimensione: 15; width: 40; height: 32
                visible: Core.account.length > 0
                onPremuto: if (!Core.sincronizzando) Core.sincronizza("")
            }
            Pulsante { testo: "≡"; dimensione: 15; width: 40; height: 32; onPremuto: menu.visible = !menu.visible }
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
        width: 250; height: voci.implicitHeight + 16
        riempimento: Core.c.panel; linea: Core.c.accent
        Column {
            id: voci
            anchors { fill: parent; margins: 8 }
            Repeater {
                model: [
                    ["ui.cal_account", () => account.apri()],
                    ["ui.cal_importa", () => file.apri("import")],
                    ["ui.cal_esporta", () => file.apri("export")],
                    ["ui.cal_nuovo_calendario", () => laterale.nuovoCalendario()]
                ]
                Rectangle {
                    required property var modelData
                    width: voci.width; height: 32
                    color: am.containsMouse ? Core.alfa(Core.c.accent, 0.15) : "transparent"
                    Text {
                        anchors { verticalCenter: parent.verticalCenter; left: parent.left; leftMargin: 10 }
                        text: Core.tr(modelData[0]); color: Core.c.text
                        font.family: Core.fontTitoli; font.pixelSize: 13
                    }
                    MouseArea { id: am; anchors.fill: parent; hoverEnabled: true; onClicked: { menu.visible = false; modelData[1]() } }
                }
            }
        }
    }

    // --- corpo --------------------------------------------------------------------
    Laterale {
        id: laterale
        anchors { left: parent.left; top: barra.bottom; bottom: stato.top }
        width: 236
        finestra: f
    }
    Rectangle { anchors { left: laterale.right; top: barra.bottom; bottom: stato.top } width: 1; color: Core.c.inactive_line }
    Item {
        id: centro
        anchors { left: laterale.right; leftMargin: 1; right: attivita.left; rightMargin: 1; top: barra.bottom; bottom: stato.top }
        clip: true
        VistaMese {
            anchors.fill: parent
            visible: f.vista === "month" && !f.cerca.trim()
            finestra: f
        }
        VistaGiorni {
            anchors.fill: parent
            visible: (f.vista === "week" || f.vista === "day") && !f.cerca.trim()
            finestra: f
        }
        VistaAgenda {
            anchors.fill: parent
            visible: f.vista === "agenda" || !!f.cerca.trim()
            finestra: f
        }
    }
    Rectangle { anchors { right: attivita.left; top: barra.bottom; bottom: stato.top } width: 1; color: Core.c.inactive_line }
    PannelloAttivita {
        id: attivita
        anchors { right: parent.right; top: barra.bottom; bottom: stato.top }
        width: 300
        finestra: f
    }

    // --- stato in basso -------------------------------------------------------------
    Rectangle {
        id: stato
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 28
        color: Core.c.surface
        Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: Core.c.inactive_line }
        Text {
            anchors { left: parent.left; leftMargin: 12; right: info.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
            elide: Text.ElideRight
            text: Core.errore || Core.avviso || (Core.sincronizzando ? Core.tr("ui.cal_sincronizzazione") : "")
            color: Core.errore ? Core.c.critical : Core.c.accent
            font.family: Core.fontMono; font.pixelSize: 12
            MouseArea { anchors.fill: parent; onClicked: Core.errore = "" }
        }
        Text {
            id: info
            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            text: {
                const n = Core.account.filter(a => a.pending > 0).reduce((s, a) => s + a.pending, 0)
                const ultima = Core.account.map(a => a.last_sync).filter(x => x).sort().pop()
                let t = Core.servizioAttivo ? "" : Core.tr("ui.cal_servizio_spento")
                if (n) t += (t ? " · " : "") + Core.tr("ui.cal_in_attesa", n)
                if (ultima) t += (t ? " · " : "") + Core.tr("ui.cal_ultima_sync", Core.oraIso(new Date(ultima)))
                return t
            }
            color: Core.c.dim_text
            font.family: Core.fontMono; font.pixelSize: 12
        }
    }

    // --- dialoghi ---------------------------------------------------------------------
    DialogoElemento { id: dialogo; anchors.fill: parent; finestra: f; onChiuso: f.forceActiveFocus() }
    DialogoAccount { id: account; anchors.fill: parent; onChiuso: f.forceActiveFocus() }
    DialogoFile { id: file; anchors.fill: parent; onChiuso: f.forceActiveFocus() }
    Conferma { id: conferma; anchors.fill: parent; onChiuso: f.forceActiveFocus() }
    // per i componenti: chiedere conferma o se cambiare una sola occorrenza
    function chiedi(titolo, testo, bottoni) { conferma.chiedi(titolo, testo, bottoni) }
}
