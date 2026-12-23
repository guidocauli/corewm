// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Menu classico (come il menu Start di una volta): dall'esagono della barra
// con [bar] ring_click = "classic". Un elenco con preferiti, applicazioni per
// categoria, documenti recenti, host, scenari, sistema, impostazioni e
// sessione; le voci con il segno › aprono il loro sottomenu a destra al
// passaggio del mouse. Le stesse cose dell'anello, a elenco.
import QtQuick
import Quickshell

PopupWindow {
    id: menu
    property Item sopra: null
    visible: false
    anchor.item: sopra
    anchor.edges: Core.barraInAlto ? Edges.Bottom : Edges.Top
    anchor.gravity: (Core.barraInAlto ? Edges.Bottom : Edges.Top) | Edges.Right
    anchor.margins.top: Core.barraInAlto ? 6 : -6
    color: "transparent"

    readonly property int larghezza: 250
    readonly property int altaVoce: Core.alto(30, "menu")
    // altezza massima di una colonna: il resto scorre
    readonly property int altezzaMax: Math.max(300, (sopra && sopra.Window.window && sopra.Window.window.screen ? sopra.Window.window.screen.height : 1080) * 0.7)
    // colonne aperte: [voci livello 0, voci del sottomenu, …]; scelte: indice
    // aperto per livello; ancore: per ogni sottomenu, dove sta la voce padre
    // (dall'alto con la barra in alto, dal fondo con la barra in basso: il
    // popup cresce verso l'alto e il fondo resta fermo). Le colonne a schermo
    // seguono il ListModel livelli, non questi array: aprire un sottomenu
    // aggiunge o toglie solo le colonne dopo, quelle sotto il mouse restano
    // (rifarle a ogni passaggio faceva lampeggiare l'evidenziazione).
    property var colonne: []
    property var scelte: []
    property var ancore: []
    ListModel { id: livelli }
    function altezzaColonna(v) {
        let h = 12
        for (const x of v) h += x.separatore ? 9 : altaVoce
        return Math.min(altezzaMax, h)
    }
    // y di ogni colonna e altezza del popup: un sottomenu parte all'altezza
    // della voce padre se ci sta, altrimenti si appoggia al bordo
    // Il popup ha un'altezza fissa (la massima di una colonna) e riceve il
    // mouse solo sulle colonne (mask): se crescesse con il sottomenu, nel
    // frame del ridimensionamento il contenuto scorrerebbe sotto il puntatore,
    // che finirebbe su un'altra voce e aprirebbe il suo sottomenu.
    readonly property var geo: {
        const alt = colonne.map(altezzaColonna)
        const h = altezzaMax
        const ys = []
        for (let i = 0; i < alt.length; i++) {
            if (Core.barraInAlto)
                ys.push(i === 0 ? 0 : Math.max(0, Math.min(ancore[i] - 6, h - alt[i])))
            else
                ys.push(i === 0 ? h - alt[i] : Math.max(0, Math.min(h - ancore[i] - 6, h - alt[i])))
        }
        return { h: h, y: ys, alt: alt }
    }
    implicitWidth: Math.max(1, colonne.length * (larghezza + 4))
    implicitHeight: altezzaMax
    component Zona: Region {
        required property int livello
        x: livello * (menu.larghezza + 4)
        y: menu.geo.y[livello] || 0
        width: livello < menu.colonne.length ? menu.larghezza : 0
        height: menu.geo.alt[livello] || 0
    }
    mask: Region {
        Zona { livello: 0 }
        Zona { livello: 1 }
        Zona { livello: 2 }
        Zona { livello: 3 }
        Zona { livello: 4 }
        Zona { livello: 5 }
    }

    // --- voci ------------------------------------------------------------------
    // { text, icon, azione, figli: function () → voci, separatore, dettaglio }
    function voceApp(e) {
        return { text: e.name, icon: Core.iconaApp(e), dettaglio: e.genericName || "", azione: () => Core.lanciaApp(e) }
    }
    readonly property var categorie: [
        ["TerminalEmulator", "terminal"], ["WebBrowser", "browser"], ["Development", "dev"], ["Office", "office"],
        ["Graphics", "graphics"], ["AudioVideo", "media"], ["Audio", "media"], ["Video", "media"],
        ["Network", "network"], ["Game", "games"], ["Science", "science"], ["Education", "science"],
        ["Settings", "settings"], ["System", "system"], ["Utility", "utility"]]
    function categoriaDi(e) {
        const c = e.categories || []
        for (const x of categorie) if (c.indexOf(x[0]) >= 0) return x[1]
        return "other"
    }
    function applicazioni() {
        const per = {}
        for (const e of DesktopEntries.applications.values) {
            if (e.noDisplay) continue
            const m = Core.appConsentite
            if (m && m[String(e.id).replace(/\.desktop$/, "")] !== true) continue
            const k = categoriaDi(e)
            ;(per[k] = per[k] || []).push(e)
        }
        const ordine = ["terminal", "browser", "dev", "office", "graphics", "media", "network", "games", "science", "settings", "system", "utility", "other"]
        return ordine.filter(k => per[k]).map(k => ({
            text: Core.tr("ui.task_cat_" + k),
            icon: Core.icona("category-" + k),
            figli: () => per[k].sort((a, b) => a.name.localeCompare(b.name)).map(voceApp)
        }))
    }
    function principali() {
        const l = []
        for (const id of (Core.config.favorites || [])) {
            const e = Core.app(id)
            if (e) l.push(voceApp(e))
        }
        if (l.length) l.push({ separatore: true })
        l.push({ text: Core.tr("ui.mc_applicazioni"), icon: Core.icona("sector-app"), figli: applicazioni })
        l.push({ text: Core.tr("ui.mc_recenti"), icon: Core.icona("sector-file"), figli: () => {
            const r = (Core.recenti || []).slice(0, 15).map(d => ({ text: d.name, icon: Core.icona("file-document"), dettaglio: d.folder, azione: () => Core.apriDocumento(d.path) }))
            return r.length ? r : [{ text: Core.tr("ui.mc_vuoto"), disattiva: true }]
        } })
        l.push({ text: Core.tr("ui.mc_host"), icon: Core.icona("sector-host"), figli: () => {
            const h = (Core.hosts || []).map(x => ({ text: x.name, icon: Core.iconaHost(x), dettaglio: x.address || "", azione: () => Core.apriHost(x) }))
            return h.length ? h : [{ text: Core.tr("ui.mc_vuoto"), disattiva: true }]
        } })
        l.push({ text: Core.tr("ui.mc_scenari"), icon: Core.icona("sector-scenarios"), figli: () => {
            const s = (Core.scenari || []).map(x => ({ text: x.name, icon: Core.icona("scenario"), dettaglio: x.description || "", azione: () => Core.apriScenario(x) }))
            return s.length ? s : [{ text: Core.tr("ui.mc_vuoto"), disattiva: true }]
        } })
        l.push({ text: Core.tr("ui.mc_sistema"), icon: Core.icona("sector-system"), figli: () => [
            { text: "Monarch", icon: Core.icona("system-monitor"), azione: () => Core.apriMonarch("system") },
            { text: "Inti", icon: Core.icona("settings-theme"), azione: () => Core.apriInti("themes") }
        ].concat(Core.morrigan ? [{ text: "Morrigan", icon: Core.iconaMorrigan(), azione: () => Core.apriMorrigan([]) }] : []).concat([
            // con Monarch come monitor la voce c'è già
            ...(Core.monitorMonarch ? [] : [{ text: Core.tr("ui.sistema_monitor"), icon: Core.icona("system-monitor"), azione: () => Core.apriMonitor() }]),
            { separatore: true },
            { text: Core.tr("ui.cattura_menu"), icon: Core.icona("screenshot-area"), azione: () => Core.apriCattura() },
            { text: Core.tr("ui.app_aggiorna"), icon: Core.icona("sector-app"), azione: () => Core.aggiornaApp(false) }
        ]) })
        l.push({ text: Core.tr("ui.mc_impostazioni"), icon: Core.icona("sector-settings"), figli: () =>
            Core.sezioniImpostazioni.map(z => ({ text: Core.tr(z.key), icon: Core.icona("settings-" + z.id), azione: () => Core.apriImpostazioni(z.id) })) })
        l.push({ separatore: true })
        l.push({ text: Core.tr("ui.mc_blocca"), icon: Core.icona("session-lock"), azione: () => Core.blocca() })
        l.push({ text: Core.tr("ui.mc_sessione"), icon: Core.icona("session-exit"), azione: () => { Core.sessioneAperta = true } })
        return l
    }

    // --- apertura e sottomenu ----------------------------------------------------
    property real chiusoAlle: 0
    function alterna() {
        if (!visible && Date.now() - chiusoAlle < 400) return
        if (visible) { visible = false; return }
        colonne = [principali()]
        scelte = []
        ancore = [0]
        livelli.clear()
        livelli.append({ livello: 0 })
        visible = true
    }
    // passaggio su una voce: il suo sottomenu (o niente) al livello dopo;
    // cima = y della voce nel popup
    function apriLivello(livello, indice, cima) {
        // il ritardo può scadere a menu già chiuso
        if (!visible || !colonne[livello]) return
        // già aperto: niente da rifare
        if (scelte[livello] === indice) return
        const v = colonne[livello][indice]
        const c = colonne.slice(0, livello + 1)
        const a = ancore.slice(0, livello + 1)
        const s = scelte.slice(0, livello)
        s[livello] = indice
        if (v && v.figli) {
            c.push(v.figli())
            a.push(Core.barraInAlto ? cima : geo.h - cima)
        }
        while (livelli.count > livello + 1) livelli.remove(livelli.count - 1)
        colonne = c
        ancore = a
        scelte = s
        if (c.length > livello + 1) livelli.append({ livello: livello + 1 })
    }

    property bool entrato: false
    Timer { id: chiusura; interval: menu.entrato ? 700 : 4000; onTriggered: menu.visible = false }
    HoverHandler {
        onHoveredChanged: {
            if (hovered) { menu.entrato = true; chiusura.stop() }
            else chiusura.restart()
        }
    }
    onVisibleChanged: {
        if (visible) { entrato = false; chiusura.restart() }
        else { attesa.stop(); chiusoAlle = Date.now(); livelli.clear(); colonne = []; scelte = []; ancore = [] }
    }
    // il passaggio aspetta un attimo: attraversando le voci in diagonale verso
    // il sottomenu non si cambia sottomenu
    Timer {
        id: attesa
        interval: 140
        property int livello: -1
        property int indice: -1
        property real cima: 0
        onTriggered: menu.apriLivello(livello, indice, cima)
    }

    Item {
        id: fila
        anchors.fill: parent
        Repeater {
            model: livelli
            Smussato {
                id: colonna
                required property int livello
                // le voci si leggono una volta: la colonna non cambia finché vive
                property var voci: []
                Component.onCompleted: voci = menu.colonne[livello] || []
                x: livello * (menu.larghezza + 4)
                width: menu.larghezza
                height: menu.geo.alt[livello] || 0
                y: menu.geo.y[livello] || 0
                smusso: 8
                sfumato: true
                riempimento: Core.c.background
                linea: Core.c.accent
                ListView {
                    BarraScorrimento {}
                    anchors { fill: parent; margins: 6 }
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: colonna.voci
                    delegate: Item {
                        id: voce
                        required property var modelData
                        required property int index
                        width: ListView.view.width
                        height: modelData.separatore ? 9 : menu.altaVoce
                        readonly property bool aperta: menu.scelte[colonna.livello] === index && !!modelData.figli
                        Rectangle {
                            visible: voce.modelData.separatore === true
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 4 }
                            height: 1
                            color: Core.c.inactive_line
                        }
                        Rectangle {
                            visible: !voce.modelData.separatore
                            anchors.fill: parent
                            color: zona.pressed ? Core.alfa(Core.c.accent, 0.32)
                                 : zona.containsMouse || voce.aperta ? Core.alfa(Core.c.accent, 0.16) : "transparent"
                            Rectangle {
                                visible: zona.containsMouse || voce.aperta
                                width: 2; height: parent.height
                                color: Core.c.accent
                            }
                        }
                        Icona {
                            id: ic
                            visible: !voce.modelData.separatore && source != ""
                            x: 10; anchors.verticalCenter: parent.verticalCenter
                            lato: 18
                            source: voce.modelData.icon || ""
                        }
                        Text {
                            visible: !voce.modelData.separatore
                            anchors { left: parent.left; leftMargin: 36; right: freccia.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                            elide: Text.ElideRight
                            text: voce.modelData.text || ""
                            color: voce.modelData.disattiva ? Core.c.dim_text : zona.containsMouse || voce.aperta ? Core.c.accent : Core.c.text
                            font.family: Core.car(13, "menu", "titles"); font.pixelSize: Core.px(13, "menu", "titles"); font.hintingPreference: Core.nitido(13, "menu", "titles"); font.letterSpacing: Core.passo(13, "menu", "titles")
                        }
                        Text {
                            id: freccia
                            anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                            text: voce.modelData.figli ? "›" : ""
                            color: voce.aperta ? Core.c.accent : Core.c.dim_text
                            font.family: Core.car(14, "menu", "text"); font.pixelSize: Core.px(14, "menu", "text"); font.hintingPreference: Core.nitido(14, "menu", "text"); font.letterSpacing: Core.passo(14, "menu", "text")
                        }
                        MouseArea {
                            id: zona
                            anchors.fill: parent
                            enabled: !voce.modelData.separatore && !voce.modelData.disattiva
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onContainsMouseChanged: if (containsMouse) {
                                attesa.livello = colonna.livello
                                attesa.indice = voce.index
                                attesa.cima = voce.mapToItem(fila, 0, 0).y
                                attesa.restart()
                            }
                            onClicked: {
                                if (voce.modelData.figli) { attesa.stop(); menu.apriLivello(colonna.livello, voce.index, voce.mapToItem(fila, 0, 0).y); return }
                                const a = voce.modelData.azione
                                menu.visible = false
                                if (a) a()
                            }
                        }
                    }
                }
            }
        }
    }
}
