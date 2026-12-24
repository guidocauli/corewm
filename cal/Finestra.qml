// Core:Cal — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La finestra di Core:Cal: barra in alto (periodo, viste, ricerca, comandi),
// a sinistra il mese piccolo e i calendari, al centro la vista (mese,
// settimana, giorno, agenda), a destra le attività, in basso lo stato.
// Tasti: ←/→ periodo, T oggi, M/S/G/A viste (anche W/D), N nuovo evento,
// Ctrl+F cerca, Ctrl+R sincronizza, Ctrl+K vai a…, Alt+←/→ cronologia
// (viste e periodi visti), Esc chiude ricerca e dialoghi.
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
    // disposizione: barra in alto compatta quando lo spazio è poco; la
    // barra laterale si nasconde da sé nelle finestre strette
    readonly property bool compatta: width < 1180
    // finestre strettissime: la ricerca è un pulsante e si apre al posto delle viste
    readonly property bool minima: width < 820
    property bool cercaAperta: false
    readonly property bool campoVisibile: !minima || cercaAperta || cerca !== ""
    function apriRicerca() { attivitaSopra = false; cercaAperta = true; Qt.callLater(() => campoCerca.input.forceActiveFocus()) }
    readonly property bool laterale: Core.ui.sidebar && width >= 860
    // una colonna: calendario e attività uno alla volta, a tutta larghezza (le
    // attività si aprono al bisogno, la preferenza salvata non cambia); viste,
    // ricerca e nuova attività passano nel menu ≡
    readonly property bool singola: width < 560
    property bool attivitaSopra: false
    onSingolaChanged: attivitaSopra = false
    readonly property bool attivitaAperte: singola ? attivitaSopra : !!Core.ui.tasks
    // larghezza delle attività: quella scelta, dentro i limiti della finestra
    property real larghezzaTrascinata: -1
    readonly property real larghezzaAttivita: singola ? width : Math.round(Math.max(220, Math.min(larghezzaTrascinata > 0 ? larghezzaTrascinata : Core.ui.tasks_width, width * 0.45)))
    function alternaAttivita() { if (singola) attivitaSopra = !attivitaSopra; else Core.salvaUi("tasks", !attivitaAperte) }

    function mostraVista(v) { vista = v; attivitaSopra = false }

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

    // --- cronologia (vista e giorno) e Vai a… -----------------------------------------
    Cronologia {
        id: cron
        onVai: l => { f.vista = l.v; f.giorno = new Date(l.g) }
    }
    // si segna a navigazione ferma (le frecce scorrono più periodi di seguito)
    Timer { id: tSegna; interval: 600; onTriggered: cron.segna({ v: f.vista, g: f.giorno.getTime() }) }
    onVistaChanged: if (!cron.ripristino) tSegna.restart()
    onGiornoChanged: if (!cron.ripristino) tSegna.restart()
    function mete() {
        const r = []
        const nv = { month: "ui.cal_mese", week: "ui.cal_settimana", day: "ui.cal_giorno", agenda: "ui.cal_agenda" }
        for (const k in nv) r.push({ tipo: Core.tr("ui.cal_meta_vista"), testo: Core.tr(nv[k]), azione: () => f.vista = k })
        r.push({ tipo: Core.tr("ui.cal_meta_vista"), testo: Core.tr("ui.cal_oggi"), azione: () => f.vai("") })
        r.push({ tipo: Core.tr("ui.cal_meta_azione"), testo: Core.tr("ui.cal_nuovo_evento"), azione: () => f.nuovo("event") })
        r.push({ tipo: Core.tr("ui.cal_meta_azione"), testo: Core.tr("ui.cal_nuova_attivita"), azione: () => f.nuovo("todo") })
        r.push({ tipo: Core.tr("ui.cal_meta_azione"), testo: Core.tr("ui.cal_sincronizza"), azione: () => Core.sincronizza("") })
        r.push({ tipo: Core.tr("ui.cal_meta_azione"), testo: Core.tr("ui.cal_account") + "…", azione: () => account.apri() })
        r.push({ tipo: Core.tr("ui.cal_meta_azione"), testo: Core.tr("ui.cal_importa") + "…", azione: () => file.apri("import") })
        r.push({ tipo: Core.tr("ui.cal_meta_azione"), testo: Core.tr("ui.cal_esporta") + "…", azione: () => file.apri("export") })
        r.push({ tipo: Core.tr("ui.cal_meta_azione"), testo: Core.tr("ui.cal_attivita"), azione: () => f.alternaAttivita() })
        // i mesi dell'anno visto: si va al primo del mese
        for (let m = 0; m < 12; m++) {
            const d = new Date(f.giorno.getFullYear(), m, 1)
            r.push({ tipo: Core.tr("ui.cal_mese"), testo: Core.cap(Core.nomeMese(m)) + " " + d.getFullYear(), azione: () => { f.vista = "month"; f.giorno = d } })
        }
        // gli elementi del periodo visto e le attività: si aprono
        const visti = {}
        for (const e of Core.elementi.concat(Core.attivita)) {
            const k = (e.uid || e.id || "") + (e.start || "")
            if (visti[k] || !e.summary) continue
            visti[k] = true
            const q = Core.inizioDi(e)
            r.push({ tipo: Core.tr(e.type === "todo" ? "ui.cal_attivita" : "ui.cal_meta_evento"),
                     testo: e.summary + (q ? "  ·  " + q.getDate() + " " + Core.nomeMese(q.getMonth()).slice(0, 3) : ""),
                     azione: () => { if (q) f.giorno = Core.mezzanotte(q); f.apri(e) } })
        }
        return r
    }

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
        if (dialogo.aperto || account.aperto || file.aperto || conferma.aperto || vaiA.visible) return
        const ctrl = ev.modifiers & Qt.ControlModifier
        if (ctrl && ev.key === Qt.Key_F) { apriRicerca(); ev.accepted = true; return }
        if (ctrl && ev.key === Qt.Key_R) { Core.sincronizza(""); ev.accepted = true; return }
        if (ctrl && ev.key === Qt.Key_T) { alternaAttivita(); ev.accepted = true; return }
        if (ctrl && ev.key === Qt.Key_B) { Core.salvaUi("sidebar", !Core.ui.sidebar); ev.accepted = true; return }
        if (ctrl && ev.key === Qt.Key_K) { vaiA.apri(mete()); ev.accepted = true; return }
        if (ctrl) return
        if (ev.modifiers & Qt.AltModifier) {
            if (ev.key === Qt.Key_Left) { cron.indietro(); ev.accepted = true }
            else if (ev.key === Qt.Key_Right) { cron.avanti(); ev.accepted = true }
            return
        }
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
        height: Core.alto(54)
        color: Core.c.surface
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Core.c.inactive_line }
        Row {
            id: sinistra
            visible: !(f.singola && f.campoVisibile)
            anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
            spacing: 6
            Pulsante {
                testo: "◧"; dimensione: 14; width: 36; height: Core.alto(32)
                accento: f.laterale
                visible: f.width >= 860
                onPremuto: Core.salvaUi("sidebar", !Core.ui.sidebar)
            }
            Pulsante { testo: "◀"; dimensione: 13; width: 36; height: Core.alto(32); onPremuto: f.sposta(-1) }
            Pulsante { visible: !f.singola; testo: f.compatta ? "●" : Core.tr("ui.cal_oggi"); dimensione: 13; height: Core.alto(32); width: f.compatta ? 36 : implicitWidth; onPremuto: f.vai("") }
            Pulsante { testo: "▶"; dimensione: 13; width: 36; height: Core.alto(32); onPremuto: f.sposta(1) }
        }
        // il titolo del periodo: nello spazio libero, rimpicciolito se serve
        Text {
            anchors { left: sinistra.right; leftMargin: f.singola ? 8 : 14; right: destra.left; rightMargin: f.singola ? 8 : 12; verticalCenter: parent.verticalCenter }
            visible: sinistra.visible
            elide: Text.ElideRight
            // una colonna: su due righe, più piccolo
            readonly property int mis: f.singola ? 13 : 19
            fontSizeMode: f.singola ? Text.FixedSize : Text.HorizontalFit
            wrapMode: f.singola ? Text.WordWrap : Text.NoWrap
            maximumLineCount: f.singola ? 2 : 1
            minimumPixelSize: 13
            text: f.titolo
            color: Core.c.text
            font.family: Core.car(mis, "titles"); font.pixelSize: Core.px(mis, "titles"); font.hintingPreference: Core.nitido(mis, "titles"); font.letterSpacing: Core.passo(mis, "titles", "", f.singola ? 0 : 1); font.weight: Font.Bold
        }
        Row {
            id: destra
            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            spacing: 6
            Repeater {
                model: f.singola || (f.minima && f.campoVisibile) ? [] : [["month", "ui.cal_mese"], ["week", "ui.cal_settimana"], ["day", "ui.cal_giorno"], ["agenda", "ui.cal_agenda"]]
                Pulsante {
                    required property var modelData
                    testo: f.compatta ? Core.tr(modelData[1]).charAt(0) : Core.tr(modelData[1]); dimensione: 12; height: Core.alto(32)
                    width: f.compatta ? 34 : implicitWidth
                    accento: f.vista === modelData[0]
                    onPremuto: f.vista = modelData[0]
                }
            }
            Item { width: 8; height: 1 }
            Pulsante {
                visible: !f.campoVisibile && !f.singola
                testo: "⌕"; dimensione: 15; width: 36; height: Core.alto(32)
                onPremuto: f.apriRicerca()
            }
            Item {
                visible: f.campoVisibile
                width: f.compatta ? 140 : 210; height: Core.alto(34)
                anchors.verticalCenter: parent.verticalCenter
                CampoTesto {
                    id: campoCerca
                    width: parent.width
                    testo: f.cerca
                    onModificato: f.cerca = testo
                    Keys.onEscapePressed: { f.cerca = ""; f.cercaAperta = false; f.forceActiveFocus() }
                    // stretta: il campo vuoto si richiude quando perde il fuoco
                    input.onActiveFocusChanged: if (!input.activeFocus && !f.cerca) f.cercaAperta = false
                }
                Text {
                    visible: !campoCerca.testo && !campoCerca.input.activeFocus
                    x: 12; anchors.verticalCenter: parent.verticalCenter
                    text: Core.tr("ui.cal_cerca"); color: Core.c.dim_text
                    font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                }
            }
            Item { width: 8; height: 1 }
            Pulsante { testo: f.compatta ? "+" : "+ " + Core.tr("ui.cal_evento"); dimensione: f.compatta ? 15 : 12; height: Core.alto(32); width: f.compatta ? 36 : implicitWidth; accento: true; onPremuto: f.nuovo("event") }
            Pulsante { visible: !f.singola; testo: f.compatta ? "+☐" : "+ " + Core.tr("ui.cal_attivita_1"); dimensione: 12; height: Core.alto(32); width: f.compatta ? 40 : implicitWidth; onPremuto: f.nuovo("todo") }
            Pulsante {
                id: pSync
                testo: Core.sincronizzando ? "…" : "⟳"
                dimensione: 15; width: 40; height: Core.alto(32)
                visible: Core.account.length > 0 && !f.singola
                onPremuto: if (!Core.sincronizzando) Core.sincronizza("")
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
        width: 250; height: voci.implicitHeight + 16
        riempimento: Core.c.panel; linea: Core.c.accent
        Column {
            id: voci
            anchors { fill: parent; margins: 8 }
            Repeater {
                // [chiave, azione, acceso]
                model: (f.singola ? [
                    ["ui.cal_oggi", () => f.vai("")],
                    ["ui.cal_mese", () => f.mostraVista("month"), f.vista === "month"],
                    ["ui.cal_settimana", () => f.mostraVista("week"), f.vista === "week"],
                    ["ui.cal_giorno", () => f.mostraVista("day"), f.vista === "day"],
                    ["ui.cal_agenda", () => f.mostraVista("agenda"), f.vista === "agenda"],
                    ["ui.cal_cerca", () => f.apriRicerca()],
                    ["ui.cal_nuova_attivita", () => f.nuovo("todo")]
                ].concat(Core.account.length ? [["ui.cal_sincronizza", () => { if (!Core.sincronizzando) Core.sincronizza("") }]] : []) : []).concat([
                    [f.attivitaAperte ? "ui.cal_nascondi_attivita" : "ui.cal_mostra_attivita", () => f.alternaAttivita()],
                    ["ui.cal_account", () => account.apri()],
                    ["ui.cal_importa", () => file.apri("import")],
                    ["ui.cal_esporta", () => file.apri("export")],
                    ["ui.cal_nuovo_calendario", () => laterale.nuovoCalendario()]
                ])
                Rectangle {
                    required property var modelData
                    width: voci.width; height: Core.alto(32)
                    color: am.containsMouse ? Core.alfa(Core.c.accent, 0.15) : "transparent"
                    Text {
                        anchors { verticalCenter: parent.verticalCenter; left: parent.left; leftMargin: 10 }
                        text: Core.tr(modelData[0]); color: modelData[2] ? Core.c.accent : Core.c.text
                        font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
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
        width: f.laterale ? 236 : 0
        visible: f.laterale
        clip: true
        finestra: f
    }
    Rectangle { visible: f.laterale; anchors { left: laterale.right; top: barra.bottom; bottom: stato.top } width: 1; color: Core.c.inactive_line }
    Item {
        id: centro
        visible: !(f.singola && f.attivitaAperte)
        anchors { left: laterale.right; leftMargin: f.laterale ? 1 : 0; right: f.attivitaAperte ? attivita.left : linguetta.left; rightMargin: 1; top: barra.bottom; bottom: stato.top }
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
    Rectangle { visible: f.attivitaAperte; anchors { right: attivita.left; top: barra.bottom; bottom: stato.top } width: 1; color: Core.c.inactive_line }
    PannelloAttivita {
        id: attivita
        anchors { right: parent.right; top: barra.bottom; bottom: stato.top }
        width: f.attivitaAperte ? f.larghezzaAttivita : 0
        visible: f.attivitaAperte
        clip: true
        finestra: f
    }
    // bordo delle attività: trascinato cambia la larghezza (doppio clic: quella di default)
    MouseArea {
        id: maniglia
        visible: f.attivitaAperte && !f.singola
        anchors { top: barra.bottom; bottom: stato.top; horizontalCenter: attivita.left }
        width: 8
        z: 5
        hoverEnabled: true
        cursorShape: Qt.SizeHorCursor
        preventStealing: true
        onPositionChanged: m => {
            if (!pressed) return
            f.larghezzaTrascinata = f.width - mapToItem(f, m.x, 0).x
        }
        onReleased: {
            if (f.larghezzaTrascinata > 0) Core.salvaUi("tasks_width", f.larghezzaAttivita)
            f.larghezzaTrascinata = -1
        }
        onDoubleClicked: { f.larghezzaTrascinata = -1; Core.salvaUi("tasks_width", Core.uiSerie.tasks_width) }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 2; height: parent.height
            color: Core.c.accent
            opacity: maniglia.containsMouse || maniglia.pressed ? 0.8 : 0
        }
    }
    // attività chiuse: una linguetta sul bordo le riapre (con quante sono)
    Rectangle {
        id: linguetta
        visible: !f.attivitaAperte
        anchors { right: parent.right; top: barra.bottom; bottom: stato.top }
        width: visible ? 28 : 0
        color: lm.containsMouse ? Core.alfa(Core.c.accent, 0.1) : Core.c.surface
        Rectangle { anchors { left: parent.left; top: parent.top; bottom: parent.bottom } width: 1; color: Core.c.inactive_line }
        Text {
            anchors.centerIn: parent
            rotation: -90
            text: Core.tr("ui.cal_attivita").toUpperCase() + (Core.attivita.length ? "  " + Core.attivita.filter(e => !Core.fatta(e)).length : "")
            color: Core.c.accent
            font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2); font.weight: Font.Bold
        }
        MouseArea { id: lm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: f.alternaAttivita() }
    }

    // --- stato in basso -------------------------------------------------------------
    Rectangle {
        id: stato
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Core.alto(28)
        color: Core.c.surface
        Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: Core.c.inactive_line }
        Text {
            anchors { left: parent.left; leftMargin: 12; right: info.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
            elide: Text.ElideRight
            text: Core.errore || Core.avviso || (Core.sincronizzando ? Core.tr("ui.cal_sincronizzazione") : "")
            color: Core.errore ? Core.c.critical : Core.c.accent
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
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
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        }
    }

    // --- dialoghi ---------------------------------------------------------------------
    DialogoElemento { id: dialogo; anchors.fill: parent; finestra: f; onChiuso: f.forceActiveFocus() }
    DialogoAccount { id: account; anchors.fill: parent; onChiuso: f.forceActiveFocus() }
    DialogoFile { id: file; anchors.fill: parent; onChiuso: f.forceActiveFocus() }
    Conferma { id: conferma; anchors.fill: parent; onChiuso: f.forceActiveFocus() }
    VaiA { id: vaiA; onChiuso: f.forceActiveFocus() }
    Connections { target: Core; function onVaiAChiesto() { if (!vaiA.visible) vaiA.apri(f.mete()) } }
    // tasti indietro e avanti del mouse: la cronologia
    MouseArea {
        anchors.fill: parent
        z: -1
        acceptedButtons: Qt.BackButton | Qt.ForwardButton
        onPressed: m => { if (m.button === Qt.BackButton) cron.indietro(); else cron.avanti() }
    }
    // per i componenti: chiedere conferma o se cambiare una sola occorrenza
    function chiedi(titolo, testo, bottoni) { conferma.chiedi(titolo, testo, bottoni) }
}
