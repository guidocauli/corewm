// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Task manager per la barra: un tassello smussato per finestra, o per app
// (o per categoria, host, ambiente) quando le finestre si raggruppano
// (group_tasks: "auto" quando non stanno nella barra, "always", "category",
// "host", "environment", "never"). Sui tasselli, in tutte e due le viste:
// richiesta di attenzione (bordo critico che lampeggia tre volte), ambiente
// dell'host (striscia o esagono), spazio di lavoro se è un altro, terminale
// sganciabile, audio, tastiera catturata, app che non risponde (Forza
// chiusura nel menu), avanzamento e contatori delle app (LauncherEntry),
// app in avvio. Mod+Ctrl+1…9 attiva l'N-esimo task; la rotella su un gruppo
// passa da una sua finestra all'altra. Aspetto
// ([bar] tasks): "tiles" (tasselli con il titolo, che si stringono fino alla
// sola icona) o "icons" (icone grandi). Se non bastano scorrono con la rotella.
// Le voci si riordinano trascinandole; trascinate su un cassetto ([bar]
// drawers) ci finiscono dentro, e dal cassetto si riportano nella barra.
// Clic: se è la finestra attiva la riduce nella barra, se è ridotta la
// ripristina com'era, altrimenti la porta in primo piano; su un gruppo apre
// l'elenco delle sue finestre, su un cassetto il suo contenuto. Clic
// centrale: chiude. Clic destro: menu (anche sul vuoto della barra).
// Usa il protocollo wlr-foreign-toplevel-management di ION.
import QtQuick
import QtQuick.Shapes
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets

Item {
    id: attivita
    required property var schermo
    // la barra che mostra i suggerimenti (tooltip)
    property var suggeritore: null
    clip: true

    // aspetto: tasselli con il titolo o icone grandi
    readonly property bool aIcone: (Core.config.bar || {}).tasks === "icons"
    readonly property int spazio: aIcone ? 4 : 6
    readonly property int minimo: aIcone ? 46 : 34      // solo icona
    readonly property int massimo: aIcone ? 46 : 190
    readonly property int altezzaT: aIcone ? 46 : 30

    // solo le finestre di questo schermo (se il compositore lo dice)
    readonly property var finestre: {
        const v = ToplevelManager.toplevels.values
        return v.filter(t => !t.screens || t.screens.length === 0 || t.screens.indexOf(attivita.schermo) >= 0)
    }

    // finestre nuove: si dice a ION dov'è il loro tasto, così compaiono da lì
    // (anche alla riduzione nella barra e al ripristino, più sotto)
    property var viste: []
    property var daSegnalare: []
    Component.onCompleted: viste = finestre.slice()
    onFinestreChanged: {
        const nuove = finestre.filter(t => viste.indexOf(t) < 0)
        viste = finestre.slice()
        if (nuove.length === 0) return
        daSegnalare = daSegnalare.concat(nuove)
        segnala.restart()
    }
    // riduzione e ripristino: ION anima la finestra verso il suo tasto (o da
    // lì), quindi anche allora gli si dice dove sta
    Repeater {
        model: attivita.finestre
        delegate: Item {
            required property var modelData
            Connections {
                target: modelData
                function onMinimizedChanged() {
                    attivita.daSegnalare = attivita.daSegnalare.concat([modelData])
                    segnala.restart()
                }
            }
        }
    }
    Timer {
        id: segnala
        interval: 15   // dopo la disposizione dei tasselli
        onTriggered: {
            for (const t of attivita.daSegnalare) {
                for (let k = 0; k < riga.children.length; k++) {
                    const c = riga.children[k]
                    if (!c.gruppo || c.gruppo.indexOf(t) < 0) continue
                    const p = c.mapToItem(null, 0, 0)
                    Core.esegui(["task-rect", t.appId || "", attivita.schermo ? attivita.schermo.name : "",
                                 String(Math.round(p.x)), String(Math.round(p.y)),
                                 String(Math.round(c.width)), String(Math.round(c.height))])
                    break
                }
            }
            attivita.daSegnalare = []
        }
    }

    readonly property string modo: {
        const m = Core.config.group_tasks
        return ["always", "never", "category", "host", "environment"].indexOf(m) >= 0 ? m : "auto"
    }
    // finestre fuori dai cassetti (quelle nei cassetti stanno nel loro tassello)
    readonly property var libere: finestre.filter(t => (Core.cassettoTask, Core.cassettoDi(t) === ""))
    // in "auto" si raggruppa quando i tasselli non starebbero nemmeno come
    // icone; con la sottobarra sempre
    readonly property bool raggruppa: modo === "auto" && Core.sottobarra || modo === "always" || modo === "category" || modo === "host" || modo === "environment"
        || (modo === "auto" && (libere.length + Core.cassetti.length) * (minimo + spazio) - spazio > width)

    // categoria dell'app (voce .desktop) per il raggruppamento per tipo
    readonly property var categorie: [
        ["TerminalEmulator", "terminal"], ["WebBrowser", "browser"], ["Development", "dev"], ["Office", "office"],
        ["Graphics", "graphics"], ["AudioVideo", "media"], ["Audio", "media"], ["Video", "media"],
        ["Network", "network"], ["Game", "games"], ["Science", "science"], ["Education", "science"],
        ["Settings", "settings"], ["System", "system"], ["Utility", "utility"]]
    function categoria(t) {
        const a = Core.app(t.appId)
        const c = a && a.categories ? a.categories : []
        for (const x of categorie) if (c.indexOf(x[0]) >= 0) return x[1]
        return "other"
    }
    function chiaveGruppo(t) {
        if (modo === "category") return "cat:" + categoria(t)
        // per host o per ambiente: le finestre senza host restano per app
        if (modo === "host" || modo === "environment") {
            const h = host(t)
            const e = h ? (h.environment || h.state || "") : ""
            if (modo === "host" && h) return "host:" + h.name.toLowerCase()
            if (modo === "environment" && e && e !== "maintenance") return "env:" + e
        }
        return (t.appId || t.title || "?").toLowerCase()
    }
    function coloreAmbiente(n) {
        const e = (Core.ambientiDef || []).find(x => x.name === n)
        return e && e.color ? e.color : n === "production" ? Core.c.production : n === "test" ? Core.c.test : Core.c.dim_text
    }
    function nomeAmbiente(n) {
        const e = (Core.ambientiDef || []).find(x => x.name === n)
        return e && e.label ? e.label : Core.trAmbiente(n)
    }

    // le voci della barra: una per finestra, per app o per categoria, più i
    // cassetti, nell'ordine scelto trascinando (le nuove in fondo)
    readonly property var voci: {
        const l = []
        if (!raggruppa) {
            for (const t of libere) l.push({ id: "f:" + Core.idTask(t), tipo: "f", key: "f", windows: [t] })
        } else {
            const indice = {}
            for (const t of libere) {
                const k = chiaveGruppo(t)
                if (indice[k] === undefined) { indice[k] = l.length; l.push({ id: "g:" + k, tipo: "g", key: k, windows: [] }) }
                l[indice[k]].windows.push(t)
            }
        }
        for (const d of Core.cassetti)
            l.push({ id: "d:" + d, tipo: "d", key: d, nome: d, windows: finestre.filter(t => Core.cassettoDi(t) === d) })
        const o = Core.ordineTask
        const pos = v => { const i = o.indexOf(v.id); return i < 0 ? 1e6 : i }
        const ord = l.map((v, i) => ({ v: v, i: i })).sort((a, b) => (pos(a.v) - pos(b.v)) || (a.i - b.i)).map(x => x.v)
        // app in avvio: in fondo, solo sulla barra del monitor con il fuoco
        if (stoFuoco) for (const a of Core.avvii) ord.push({ id: a.chiave, tipo: "a", key: a.id, windows: [], avvio: a })
        return ord
    }
    // questa barra è sul monitor con il fuoco (o l'unica)
    readonly property bool stoFuoco: Quickshell.screens.length < 2 || !Core.monitorAttivo
        || (attivita.schermo && attivita.schermo.name === Core.monitorAttivo)
    // gli spazi visibili su questo monitor (per l'esagono dello spazio)
    readonly property var spaziQui: Core.spazi.filter(x => x.visible && (x.outputs || [x.output]).indexOf(attivita.schermo ? attivita.schermo.name : "") >= 0)
        .map(x => x.number)

    // Mod+Ctrl+1…9: l'N-esimo task (un gruppo passa alla finestra successiva)
    Connections {
        target: Core
        function onAttivaTaskN(n) {
            if (!attivita.stoFuoco) return
            const v = attivita.voci.filter(x => x.tipo !== "a" && x.windows.length > 0)[n - 1]
            if (!v) return
            if (v.windows.length === 1) attivita.alterna(v.windows[0])
            else attivita.ciclaGruppo(v.windows, 1)
        }
    }
    // la finestra successiva (o precedente) di un gruppo, ripristinandola se ridotta
    // Con la sottobarra il giro è per uso, sull'ordine di quando è cominciato
    // (come Alt+Tab): altrimenti si rimbalzerebbe tra le ultime due.
    property var giro: null
    Timer { id: fineGiro; interval: 1500; onTriggered: attivita.giro = null }
    function ciclaGruppo(ws, verso) {
        if (!ws.length) return
        if (Core.sottobarra) {
            const stesso = giro && giro.lista.some(t => ws.indexOf(t) >= 0)
            const l = stesso ? giro.lista.filter(t => ws.indexOf(t) >= 0) : Core.perUso(ws)
            let i = stesso ? l.indexOf(giro.ora) : l.findIndex(t => t.activated)
            i = i < 0 ? (verso > 0 ? 0 : l.length - 1) : (i + verso + l.length) % l.length
            giro = { lista: l, ora: l[i] }
            fineGiro.restart()
            l[i].activate()
            return
        }
        const i = ws.findIndex(t => t.activated)
        const t = ws[((i < 0 ? (verso > 0 ? -1 : 0) : i) + verso + ws.length) % ws.length]
        t.activate()
    }
    readonly property int n: voci.length
    // larghezza dei tasselli: si stringono fino a mostrare solo l'icona
    readonly property real larghezza: n === 0 ? 0
        : Math.max(minimo, Math.min(massimo, Math.floor((width - (n - 1) * spazio) / n)))

    // icone degli stati (dal tema, una volta sola)
    property var _iconeStato: ({})
    function iconaStato(n) {
        if (_iconeStato[n] === undefined) _iconeStato[n] = Quickshell.iconPath(n, true) || ""
        return _iconeStato[n]
    }
    // puntini delle app in avvio: un passo ogni 400 ms, solo mentre ce ne sono
    property int passoAvvio: 0
    readonly property string puntini: [" ·", " ··", " ···"][passoAvvio % 3]
    Timer {
        interval: 400; repeat: true
        running: attivita.stoFuoco && Core.avvii.length > 0 && attivita.visible
        onTriggered: attivita.passoAvvio++
    }

    // --- trascinamento: riordino e cassetti -------------------------------------
    property string trascinato: ""        // id della voce trascinata
    property var vociTrascinate: []       // le sue finestre
    property real xTrascina: 0            // posizione del puntatore nella riga
    // voce sotto il puntatore e se il punto cade al centro di un cassetto
    readonly property int sotto: trascinato === "" ? -1
        : Math.max(0, Math.min(n - 1, Math.floor(xTrascina / (larghezza + spazio))))
    readonly property bool suCassetto: {
        if (sotto < 0 || !voci[sotto] || voci[sotto].tipo !== "d" || voci[sotto].id === trascinato) return false
        const dentro = xTrascina - sotto * (larghezza + spazio)
        return dentro > larghezza * 0.2 && dentro < larghezza * 0.8
    }
    function iniziaTrascina(v) { trascinato = v.id; vociTrascinate = v.windows }
    function fineTrascina() {
        if (trascinato === "") return
        if (suCassetto) {
            if (vociTrascinate.length) Core.mettiInCassetto(vociTrascinate, voci[sotto].nome)
        } else {
            // nuovo ordine: la voce trascinata al posto sotto il puntatore
            // (le app in avvio non si ricordano)
            const ids = voci.filter(v => v.tipo !== "a").map(v => v.id)
            const da = ids.indexOf(trascinato)
            if (da >= 0 && sotto >= 0 && sotto !== da) {
                ids.splice(da, 1)
                ids.splice(sotto, 0, trascinato)
                // si tengono le voci di altre barre e quelle sparite per ora
                const altri = Core.ordineTask.filter(x => ids.indexOf(x) < 0)
                Core.riordinaTask(ids.concat(altri))
            }
        }
        trascinato = ""
        vociTrascinate = []
    }
    // dal cassetto alla barra: la finestra torna libera, accanto al cassetto
    function fuoriDalCassetto(t, nome) {
        Core.mettiInCassetto([t], "")
        const ids = voci.filter(v => v.tipo !== "a").map(v => v.id)
        const i = ids.indexOf("d:" + nome)
        const nuovo = raggruppa ? "g:" + chiaveGruppo(t) : "f:" + Core.idTask(t)
        if (ids.indexOf(nuovo) < 0) ids.splice(i < 0 ? ids.length : i + 1, 0, nuovo)
        Core.riordinaTask(ids.concat(Core.ordineTask.filter(x => ids.indexOf(x) < 0)))
    }

    // clic sul tassello: attiva -> ridotta, ridotta -> ripristinata, altrimenti in primo piano
    function alterna(t) {
        if (t.minimized) t.activate()
        else if (t.activated) t.minimized = true
        else t.activate()
    }

    function host(t) {
        const m = (t.title || "").match(/(?:^|\s)[\w.-]+@([\w.-]+)/)
        if (!m) return null
        const nome = m[1]
        const h = Core.hosts.find(x => x.name === nome || x.name.split(".")[0] === nome)
        return h || { name: nome }
    }

    function etichetta(t, h) {
        if (h) return h.name.split(".")[0]
        const a = Core.app(t.appId)
        if (t.title && t.title.length <= 24) return t.title
        return a && a.name ? a.name : (t.appId || t.title || "?")
    }

    function nomeApp(t) {
        const a = Core.app(t.appId)
        return a && a.name ? a.name : (t.appId || t.title || "?")
    }

    // voci del menu di una finestra
    // sposta: le voci "nello spazio N" sono aperte; rifai(aperto) ridisegna il menu
    function vociFinestra(t, h, sposta, rifai) {
        const info = Core.infoTask(t)
        const a = Core.app(t.appId)
        // azioni dell'app (.desktop: "Nuova finestra anonima"…) e file recenti
        const azioni = a && a.actions ? a.actions.slice(0, 6).map(x => ({ text: x.name, azione: () => {
            if (a.id && x.id) Core.lanciaId(a.id, x.id, "", []); else x.execute() } })) : []
        const recenti = (recentiMenu.app === idApp(t) ? recentiMenu.file : []).map(d => ({ text: "   " + d.name, azione: () => {
            if (a && a.id) Core.lanciaId(a.id, "", "", [d.path]) } }))
        // il processo: termina, forza la chiusura, i processi in Monarch
        const processo = info && info.pid ? [
            { text: Core.tr("ui.task_termina"), azione: () => Core.terminaProcesso(info.pid, false) },
            { text: Core.tr("ui.task_forza_chiusura"), pericolo: true, azione: () => Core.terminaProcesso(info.pid, true) },
            { text: Core.tr("ui.task_processi"), azione: () => Core.apriMonarch("processes") }] : []
        const spazi = []
        if (sposta) {
            for (let k = 1; k <= 7; k++) {
                const nome = Core.config.workspaces ? Core.config.workspaces[k + ".name"] : ""
                spazi.push({ text: "   " + Core.tr("ui.spazio", k) + (nome ? " · " + nome : ""),
                             azione: () => Core.esegui(["move", String(k), "--stay", "--app", t.appId || "", "--title", t.title || ""]) })
            }
        }
        return senzaDoppi([
            // non risponde: prima di tutto la chiusura forzata
            ...(info && info.hung && info.pid ? [{ text: Core.tr("ui.task_forza_chiusura_bloccata"), pericolo: true, azione: () => Core.terminaProcesso(info.pid, true) },
                                                 { separatore: true }] : []),
            ...(azioni.length ? azioni.concat([{ separatore: true }]) : []),
            ...(recenti.length ? [{ text: Core.tr("ui.task_recenti"), active: false }].concat(recenti).concat([{ separatore: true }]) : []),
            { text: t.minimized ? Core.tr("ui.task_ripristina") : Core.tr("ui.task_riduci"), azione: () => { t.minimized = !t.minimized } },
            { text: t.maximized ? Core.tr("ui.task_demassimizza") : Core.tr("ui.task_massimizza"), azione: () => { t.maximized = !t.maximized } },
            { text: Core.tr("ui.task_sposta") + (sposta ? " ▾" : " ▸"), resta: true, azione: () => { if (rifai) rifai(!sposta) } },
            ...spazi,
            ...(h ? [{ text: Core.tr("ui.task_host"), azione: () => Core.apriOpzioniHost(h.name) }] : []),
            // terminale sganciabile (ptscry): la finestra la riconosce corewmctl
            ...(Core.pty.enabled && Core.eTerminale(t.appId) && t.appId !== "corewm-scratch"
                ? [{ text: Core.tr("ui.pty_sgancia"), azione: () => Core.ptyFai(["detach", "--app", t.appId || "", "--title", t.title || ""]) }] : []),
            ...vociCassetto([t]),
            ...vociLanciatore(t),
            ...processo,
            ...(processo.length ? [{ separatore: true }] : []),
            { text: Core.tr("ui.task_chiudi"), pericolo: true, azione: () => t.close() }
        ])
    }
    // niente separatori di fila, né in cima o in fondo
    function senzaDoppi(l) {
        const r = []
        for (const v of l) {
            if (v.separatore && (r.length === 0 || r[r.length - 1].separatore)) continue
            r.push(v)
        }
        while (r.length && r[r.length - 1].separatore) r.pop()
        return r
    }
    // file recenti dell'app, letti all'apertura del menu (poi il menu si rifà)
    property var recentiMenu: ({ app: "", file: [] })
    property var rifaiMenu: null
    function leggiRecenti(t, rifai) {
        const id = idApp(t)
        rifaiMenu = rifai
        if (!id) return
        procRecentiApp.app = id
        procRecentiApp.command = [Core.ctl, "--json", "recent", "5", "--app", id]
        procRecentiApp.running = false
        procRecentiApp.running = true
    }
    Process {
        id: procRecentiApp
        property string app: ""
        stdout: StdioCollector {
            onStreamFinished: {
                let l = []
                try { l = JSON.parse(text) || [] } catch (e) { l = [] }
                const prima = JSON.stringify(attivita.recentiMenu)
                attivita.recentiMenu = { app: procRecentiApp.app, file: l }
                if (JSON.stringify(attivita.recentiMenu) !== prima && attivita.rifaiMenu) attivita.rifaiMenu(false)
            }
        }
    }

    // spostare finestre in un cassetto (o fuori)
    function vociCassetto(ts) {
        const dentro = Core.cassettoDi(ts[0])
        const v = [{ separatore: true }]
        for (const d of Core.cassetti)
            if (d !== dentro) v.push({ text: Core.tr("ui.task_nel_cassetto", d), azione: () => Core.mettiInCassetto(ts, d) })
        v.push({ text: Core.tr("ui.task_nuovo_cassetto_con"), azione: () => Core.mettiInCassetto(ts, Core.nuovoCassetto()) })
        if (dentro) v.push({ text: Core.tr("ui.task_fuori_cassetto"), azione: () => attivita.fuoriDalCassetto(ts[0], dentro) })
        return v
    }
    // menu del vuoto della barra: aspetto, raggruppamento, cassetti
    function vociBarra() {
        const s = { text: Core.tr("ui.task_sottobarra"), spunta: Core.sottobarra, azione: () => Core.salvaConfig("bar.subbar", Core.sottobarra ? "" : "on") }
        const g = m => ({ text: Core.tr("ui.task_raggruppa_" + m), spunta: attivita.modo === m, azione: () => Core.salvaConfig("group_tasks", m) })
        return [
            { text: Core.tr("ui.task_stile_tasselli"), spunta: !attivita.aIcone, azione: () => Core.salvaConfig("bar.tasks", "") },
            { text: Core.tr("ui.task_stile_icone"), spunta: attivita.aIcone, azione: () => Core.salvaConfig("bar.tasks", "icons") },
            { separatore: true },
            g("auto"), g("always"), g("category"), g("host"), g("environment"), g("never"), s,
            { separatore: true },
            { text: Core.tr("ui.task_nuovo_cassetto"), azione: () => Core.nuovoCassetto() },
            ...(Core.ordineTask.length ? [{ text: Core.tr("ui.task_ordine_apertura"), azione: () => Core.riordinaTask([]) }] : [])
        ]
    }

    // l'app della finestra tra i lanciatori della barra: aggiungi o togli
    function idApp(t) { const a = Core.app(t.appId); return a && a.id ? a.id : (t.appId || "") }
    function lanciatori() { const b = Core.config.bar || {}; return (b.launchers || []).slice() }
    function vociLanciatore(t) {
        const id = idApp(t)
        if (!id) return []
        const l = lanciatori()
        const c = l.indexOf(id) >= 0 || l.indexOf(id.replace(/\.desktop$/, "")) >= 0
        return [{ separatore: true }, c
            ? { text: Core.tr("ui.task_togli_lanciatore"), azione: () => Core.salvaConfig("bar.launchers", l.filter(x => x !== id && x !== id.replace(/\.desktop$/, "")).join(",")) }
            : { text: Core.tr("ui.task_aggiungi_lanciatore"), azione: () => Core.salvaConfig("bar.launchers", l.concat([id]).join(",")) },
            { separatore: true }]
    }

    // elenco delle finestre di un gruppo, con "chiudi tutte"
    function vociGruppo(g) {
        const v = g.windows.map(t => ({
            // pallino pieno: finestra aperta; vuoto: ridotta
            text: t.title || nomeApp(t),
            pallino: t.minimized ? "vuoto" : "pieno",
            azione: () => attivita.alterna(t)
        }))
        v.push(...vociCassetto(g.windows))
        if (["category", "host", "environment"].indexOf(attivita.modo) < 0) v.push(...vociLanciatore(g.windows[0]))
        if (v[v.length - 1].separatore !== true) v.push({ separatore: true })
        v.push({ text: Core.tr("ui.task_chiudi_tutte"), pericolo: true, azione: () => g.windows.forEach(t => t.close()) })
        return senzaDoppi(v)
    }

    // anteprime delle finestre al passaggio sui task ([bar] previews)
    AnteprimaTask { id: anteprima; onVisibleChanged: if (!visible) attivita.anteprimaSotto = false }

    // --- sottobarra di un gruppo ([bar] subbar) -------------------------------------
    property bool anteprimaSotto: false   // l'anteprima è di un tassello della sottobarra
    SottoBarra {
        id: barraGruppo
        attivita: attivita
        occupata: menuSotto.visible || (attivita.anteprimaSotto && anteprima.visible)
        onSosta: (ancora, t) => {
            if (!ancora || menuSotto.visible) return
            if (Core.anteprimeTask) { attivita.anteprimaSotto = true; anteprima.entra(ancora, [t]) }
            else if (attivita.suggeritore) attivita.suggeritore.suggerisci(ancora, t.title || attivita.nomeApp(t))
        }
        onLasciata: {
            if (attivita.anteprimaSotto) { if (visible) anteprima.esce(); else anteprima.chiudi() }
            if (attivita.suggeritore) attivita.suggeritore.nascondi()
        }
        onFinestraChiusa: anteprima.chiudi()
        onMenuChiesto: (ancora, t) => {
            anteprima.chiudi()
            const v = Core.vistaTask(t, Core.infoTask(t))
            const rifai = aperto => { menuSotto.voci = attivita.vociFinestra(t, v.h, aperto, rifai) }
            menuSotto.sopra = ancora
            rifai(false)
            menuSotto.alterna()
            if (menuSotto.visible) attivita.leggiRecenti(t, rifai)
        }
        onScelta: t => t.activate()
    }
    MenuNext { id: menuSotto; versoIlBasso: Core.barraInAlto; larghezza: 220 }
    // il gruppo aperto cambia (finestre nuove o chiuse) o sparisce
    onVociChanged: {
        if (!barraGruppo.visible) return
        const v = voci.find(x => x.id === barraGruppo.chiave)
        if (v) barraGruppo.aggiorna(v.windows); else barraGruppo.chiudi()
    }

    // il vuoto della barra: menu con aspetto, raggruppamento e cassetti
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        onClicked: { menuBarra.voci = attivita.vociBarra(); menuBarra.alterna() }
        MenuNext {
            versoIlBasso: Core.barraInAlto
            id: menuBarra
            sopra: parent
            titolo: Core.tr("ui.task_menu_barra")
            larghezza: 260
        }
    }

    Flickable {
        id: scorrimento
        anchors.fill: parent
        contentWidth: riga.width
        contentHeight: height
        interactive: false
        // con troppi gruppi la riga scorre con la rotella
        WheelHandler {
            // sotto Wayland Qt dà anche la rotella del mouse come touchpad
            acceptedDevices: PointerDevice.AllDevices
            onWheel: ev => {
                const max = Math.max(0, scorrimento.contentWidth - scorrimento.width)
                scorrimento.contentX = Math.max(0, Math.min(max, scorrimento.contentX - ev.angleDelta.y / 2))
            }
        }

        Row {
            id: riga
            anchors.verticalCenter: parent.verticalCenter
            spacing: attivita.spazio
            Repeater {
                model: attivita.voci
                Item {
                    id: tassello
                    required property var modelData
                    required property int index
                    readonly property bool cassetto: modelData.tipo === "d"
                    // app in avvio: segnaposto finché non compare la finestra
                    readonly property bool inAvvio: modelData.tipo === "a"
                    readonly property var gruppo: modelData.windows
                    readonly property bool multiplo: !cassetto && gruppo.length > 1
                    readonly property bool perCategoria: modelData.tipo === "g" && modelData.key.indexOf("cat:") === 0
                    readonly property bool perHost: modelData.tipo === "g" && modelData.key.indexOf("host:") === 0
                    readonly property bool perAmbiente: modelData.tipo === "g" && modelData.key.indexOf("env:") === 0
                    readonly property var primo: gruppo.length ? gruppo[0] : null
                    // l'host: della finestra, o del gruppo per host
                    readonly property var h: (multiplo && !perHost) || cassetto || !primo ? null : attivita.host(primo)
                    // --- stati da ION e dalle app ----------------------------------------
                    readonly property var infos: cassetto ? [] : gruppo.map(t => (Core.taskIon, Core.infoTask(t)))
                    readonly property var info: !multiplo && infos.length ? infos[0] : null
                    readonly property var lanciatore: !cassetto && primo ? (Core.vociLauncher, Core.launcherDi(primo)) : null
                    readonly property bool urgente: infos.some(i => i && i.urgent) || !!(lanciatore && lanciatore.urgent)
                    // con la sottobarra: il gruppo ha i suoi modi (hover, clic, rotella)
                    readonly property bool conSotto: Core.sottobarra && gruppo.length > 1
                    // un host di produzione o una parola di [bar] alert_words nel gruppo
                    readonly property bool avviso: Core.sottobarra && !cassetto && gruppo.some((t, k) => (Core.terminali, Core.vistaTask(t, infos[k]).avviso))
                    readonly property bool bloccata: infos.some(i => i && i.hung)
                    readonly property bool catturata: infos.some(i => i && i.captured)
                    readonly property bool suona: !cassetto && gruppo.some((t, k) => Core.suonaTask(t, infos[k]))
                    readonly property bool sganciabile: !!(info && Core.ptyDelTask(info))
                    // lo spazio della finestra, se non è visibile su questo monitor
                    readonly property int altroSpazio: info && info.workspace > 0 && attivita.spaziQui.indexOf(info.workspace) < 0 ? info.workspace % 100 : 0
                    readonly property real avanzamento: lanciatore && lanciatore.progress !== undefined ? lanciatore.progress : -1
                    readonly property int contatore: lanciatore && lanciatore.count !== undefined ? lanciatore.count : 0
                    // colore dell'ambiente dell'host (striscia o esagono)
                    readonly property string ambienteGruppo: perAmbiente ? modelData.key.slice(4) : ""
                    readonly property color coloreAmbiente: h && h.state ? Core.coloreHost(h)
                        : ambienteGruppo ? attivita.coloreAmbiente(ambienteGruppo) : "transparent"
                    readonly property bool conAmbiente: !!(h && h.state) || ambienteGruppo !== ""
                    readonly property bool attiva: gruppo.some(t => t.activated)
                    readonly property bool tutteRidotte: !cassetto && gruppo.length > 0 && gruppo.every(t => t.minimized)
                    readonly property bool sopra: area.containsMouse
                    // trascinamento: la voce trascinata si attenua; il cassetto bersaglio si accende
                    readonly property bool trascinata: attivita.trascinato === modelData.id
                    readonly property bool bersaglio: attivita.suCassetto && attivita.sotto === index
                    readonly property bool posto: attivita.trascinato !== "" && !attivita.suCassetto && attivita.sotto === index && !trascinata
                    // colore del bordo: bersaglio, attenzione, attiva, sotto il mouse,
                    // non risponde, normale (l'ambiente è nella striscia in basso)
                    readonly property color tinta: bersaglio ? Core.c.accent
                        : urgente ? Core.c.critical
                        : avviso ? Core.c.maintenance
                        : attiva ? Core.c.accent : sopra ? Core.alfa(Core.c.accent, 0.7)
                        : bloccata ? Core.alfa(Core.c.dim_text, 0.8) : Core.c.inactive_line
                    width: attivita.larghezza
                    height: attivita.altezzaT
                    opacity: trascinata ? 0.35 : 1
                    readonly property real taglio: attivita.aIcone ? 9 : 7
                    // testo della voce
                    readonly property string scritta: {
                        if (cassetto) return modelData.nome || ""
                        if (inAvvio) return modelData.avvio.nome
                        if (perCategoria) return Core.tr("ui.task_cat_" + modelData.key.slice(4))
                        if (perHost) return h ? h.name.split(".")[0] : modelData.key.slice(5)
                        if (perAmbiente) return attivita.nomeAmbiente(modelData.key.slice(4))
                        if (!primo) return ""
                        return (multiplo ? attivita.nomeApp(primo) : attivita.etichetta(primo, h)) || ""
                    }

                    // tassello in stile Next: angoli tagliati in alto a sinistra e in
                    // basso a destra, come le finestre; a sinistra la cella dell'icona
                    // icone grandi: niente tassello, un alone sotto il mouse (più
                    // forte sul cassetto bersaglio) e un trattino sotto l'attiva
                    Shape {
                        visible: attivita.aIcone && (tassello.sopra || tassello.bersaglio || tassello.attiva)
                        anchors.fill: parent
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            strokeColor: "transparent"
                            fillGradient: RadialGradient {
                                centerX: tassello.width / 2; centerY: tassello.height / 2
                                centerRadius: Math.min(tassello.width, tassello.height) / 2
                                focalX: centerX; focalY: centerY
                                GradientStop { position: 0; color: Core.alfa(Core.c.accent, tassello.bersaglio ? 0.55 : tassello.sopra ? 0.38 : 0.14) }
                                GradientStop { position: 0.55; color: Core.alfa(Core.c.accent, tassello.bersaglio ? 0.2 : tassello.sopra ? 0.12 : 0.04) }
                                GradientStop { position: 1; color: "transparent" }
                            }
                            PathPolyline { path: [Qt.point(0, 0), Qt.point(tassello.width, 0), Qt.point(tassello.width, tassello.height), Qt.point(0, tassello.height), Qt.point(0, 0)] }
                        }
                    }
                    Rectangle {
                        visible: attivita.aIcone && (tassello.attiva || tassello.avviso || tassello.multiplo || (tassello.cassetto && tassello.gruppo.length > 0))
                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 1 }
                        width: tassello.attiva || tassello.avviso ? 16 : 6; height: 2
                        color: tassello.avviso ? Core.c.maintenance : tassello.attiva ? Core.c.accent : Core.alfa(Core.c.dim_text, 0.8)
                    }
                    Shape {
                        visible: !attivita.aIcone
                        anchors.fill: parent
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            fillColor: tassello.bersaglio ? Core.alfa(Core.c.accent, 0.3)
                                     : tassello.attiva ? Core.alfa(Core.c.accent, 0.16)
                                     : tassello.sopra ? Core.alfa(Core.c.panel, 0.95)
                                     : tassello.tutteRidotte ? "transparent" : Core.alfa(Core.c.panel, 0.45)
                            strokeColor: tassello.tutteRidotte && !tassello.sopra ? Core.alfa(tassello.tinta, 0.55) : tassello.tinta
                            strokeWidth: tassello.bersaglio ? 2 : 1
                            strokeStyle: tassello.tutteRidotte || tassello.cassetto || tassello.inAvvio ? ShapePath.DashLine : ShapePath.SolidLine
                            dashPattern: [3, 3]
                            PathPolyline {
                                path: [Qt.point(tassello.taglio + 0.5, 0.5), Qt.point(tassello.width - 0.5, 0.5),
                                       Qt.point(tassello.width - 0.5, tassello.height - tassello.taglio - 0.5),
                                       Qt.point(tassello.width - tassello.taglio - 0.5, tassello.height - 0.5),
                                       Qt.point(0.5, tassello.height - 0.5), Qt.point(0.5, tassello.taglio + 0.5),
                                       Qt.point(tassello.taglio + 0.5, 0.5)]
                            }
                        }
                        // cella dell'icona, più scura, con il lato destro inclinato (solo tasselli)
                        ShapePath {
                            fillColor: attivita.aIcone ? "transparent"
                                     : tassello.attiva ? Core.alfa(Core.c.accent, 0.28) : Core.alfa(Core.c.background, 0.55)
                            strokeColor: "transparent"
                            PathPolyline {
                                path: [Qt.point(tassello.taglio + 1, 1), Qt.point(31, 1), Qt.point(26, tassello.height - 1),
                                       Qt.point(1, tassello.height - 1), Qt.point(1, tassello.taglio + 1), Qt.point(tassello.taglio + 1, 1)]
                            }
                        }
                    }
                    // segno di dove finisce la voce trascinata
                    Rectangle {
                        visible: tassello.posto
                        x: attivita.trascinato !== "" && attivita.voci.findIndex(v => v.id === attivita.trascinato) > tassello.index ? -attivita.spazio / 2 - 1 : tassello.width + attivita.spazio / 2 - 1
                        width: 2; height: tassello.height
                        color: Core.c.accent
                    }

                    // icona: dell'app, o del cassetto (con le icone delle prime finestre)
                    Icona {
                        id: icona
                        visible: !tassello.cassetto && source != ""
                        x: attivita.aIcone ? (tassello.width - lato) / 2 : 7
                        anchors.verticalCenter: parent.verticalCenter
                        lato: attivita.aIcone ? 34 : 18
                        source: tassello.inAvvio ? Core.iconaPerId(tassello.modelData.key) : tassello.primo ? Core.iconaPerId(tassello.primo.appId) : ""
                        // attiva più brillante, le altre un po' spente; minimizzate
                        // anche desaturate. L'effetto (una texture ferma, ridisegnata
                        // solo quando cambia lo stato) c'è solo dove serve.
                        opacity: tassello.inAvvio ? 0.45 : tassello.bloccata ? 0.5 : tassello.tutteRidotte ? 0.7 : tassello.attiva || tassello.sopra ? 1 : 0.8
                        layer.enabled: tassello.attiva || tassello.tutteRidotte || tassello.bloccata
                        layer.effect: MultiEffect {
                            brightness: tassello.attiva && !tassello.bloccata ? 0.14 : 0
                            saturation: tassello.bloccata ? -1 : tassello.tutteRidotte ? -0.6 : tassello.attiva ? 0.1 : 0
                        }
                    }
                    Text {
                        visible: !tassello.cassetto && !icona.visible && !tassello.inAvvio
                        x: attivita.aIcone ? (tassello.width - width) / 2 : 9
                        anchors.verticalCenter: parent.verticalCenter
                        text: tassello.primo ? String(tassello.primo.appId || tassello.primo.title || "?").charAt(0).toUpperCase() : ""
                        color: tassello.attiva ? Core.c.accent : Core.c.dim_text
                        font.family: Core.car(attivita.aIcone ? 20 : 13, "bar", "titles"); font.pixelSize: Core.px(attivita.aIcone ? 20 : 13, "bar", "titles"); font.hintingPreference: Core.nitido(attivita.aIcone ? 20 : 13, "bar", "titles"); font.letterSpacing: Core.passo(attivita.aIcone ? 20 : 13, "bar", "titles"); font.bold: true
                    }
                    // cassetto: tre righe (un cassetto chiuso) o le icone che contiene
                    Item {
                        visible: tassello.cassetto
                        x: attivita.aIcone ? (tassello.width - width) / 2 : 6
                        anchors.verticalCenter: parent.verticalCenter
                        width: attivita.aIcone ? 28 : 20; height: width
                        Repeater {
                            model: tassello.cassetto ? tassello.gruppo.slice(0, 4) : []
                            Icona {
                                required property var modelData
                                required property int index
                                lato: parent.width / 2 - 1
                                x: (index % 2) * (parent.width / 2 + 1); y: Math.floor(index / 2) * (parent.width / 2 + 1)
                                source: Core.iconaPerId(modelData.appId)
                            }
                        }
                        Column {
                            visible: tassello.gruppo.length === 0
                            anchors.centerIn: parent
                            spacing: 3
                            Repeater {
                                model: 3
                                Rectangle { width: attivita.aIcone ? 22 : 16; height: 2; color: tassello.bersaglio ? Core.c.accent : Core.c.dim_text }
                            }
                        }
                    }
                    Row {
                        visible: !attivita.aIcone
                        anchors { left: parent.left; leftMargin: 36; right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        spacing: 7
                        Text {
                            visible: tassello.width > 70
                            width: tassello.width - 46 - (tassello.multiplo || tassello.cassetto ? 22 : 0) - stati.width
                            anchors.verticalCenter: parent.verticalCenter
                            text: tassello.scritta + (tassello.inAvvio ? attivita.puntini : "")
                            elide: Text.ElideRight
                            color: tassello.attiva ? Core.c.text : tassello.tutteRidotte ? Core.alfa(Core.c.dim_text, 0.7) : Core.c.dim_text
                            font.family: Core.car(12, "bar", "text")
                            font.pixelSize: Core.px(12, "bar", "text")
                            font.hintingPreference: Core.nitido(12, "bar", "text")
                            font.letterSpacing: Core.passo(12, "bar", "text")
                            font.italic: tassello.tutteRidotte || tassello.cassetto || tassello.inAvvio
                        }
                    }
                    // numero di finestre del gruppo o del cassetto
                    Hex {
                        visible: tassello.multiplo || (tassello.cassetto && tassello.gruppo.length > 0)
                        anchors {
                            right: parent.right; rightMargin: attivita.aIcone ? 1 : 9
                            verticalCenter: attivita.aIcone ? undefined : parent.verticalCenter
                            bottom: attivita.aIcone ? parent.bottom : undefined; bottomMargin: attivita.aIcone ? 1 : 0
                        }
                        width: Math.max(attivita.aIcone ? 16 : 18, numero.implicitWidth + 8); height: attivita.aIcone ? 14 : 16
                        riempimento: tassello.attiva ? Core.c.accent : Core.c.inactive_line
                        Text {
                            id: numero
                            anchors.centerIn: parent
                            text: tassello.gruppo.length
                            color: tassello.attiva ? Core.c.background : Core.c.text
                            font.family: Core.car(attivita.aIcone ? 9 : 10, "bar", "text"); font.pixelSize: Core.px(attivita.aIcone ? 9 : 10, "bar", "text"); font.hintingPreference: Core.nitido(attivita.aIcone ? 9 : 10, "bar", "text"); font.letterSpacing: Core.passo(attivita.aIcone ? 9 : 10, "bar", "text"); font.bold: true
                        }
                    }
                    // linea inferiore piena sulla finestra attiva, dal taglio in giù
                    Rectangle {
                        visible: tassello.attiva
                        anchors { left: parent.left; bottom: parent.bottom; leftMargin: attivita.aIcone ? tassello.taglio : 1 }
                        width: parent.width - 2 * tassello.taglio - (attivita.aIcone ? 0 : -tassello.taglio + 1)
                        height: 2
                        color: Core.c.accent
                    }

                    // --- stati sul tassello (tasselli e icone grandi) -------------------
                    // ambiente dell'host: striscia in alto nei tasselli, esagono nelle icone
                    Rectangle {
                        visible: tassello.conAmbiente && !attivita.aIcone
                        x: tassello.taglio + 1; y: 1
                        width: tassello.width - tassello.taglio - 2; height: 2
                        color: tassello.coloreAmbiente
                    }
                    Hex {
                        visible: tassello.conAmbiente && attivita.aIcone
                        x: 2; y: 2
                        width: 10; height: 9
                        riempimento: tassello.coloreAmbiente
                    }
                    // spazio di lavoro, se non è visibile su questo monitor
                    Hex {
                        visible: tassello.altroSpazio > 0
                        x: attivita.aIcone ? 1 : 2
                        y: tassello.height - height - (attivita.aIcone ? 3 : 1)
                        width: 15; height: 13
                        riempimento: Core.c.panel
                        Text {
                            anchors.centerIn: parent
                            text: tassello.altroSpazio
                            color: Core.c.accent
                            font.family: Core.car(9, "bar", "text"); font.pixelSize: Core.px(9, "bar", "text"); font.hintingPreference: Core.nitido(9, "bar", "text"); font.letterSpacing: Core.passo(9, "bar", "text"); font.bold: true
                        }
                    }
                    // stati in alto a destra: non risponde, tastiera catturata,
                    // terminale sganciabile, audio
                    Row {
                        id: stati
                        anchors { right: parent.right; rightMargin: attivita.aIcone ? 2 : 3; top: parent.top; topMargin: 2 }
                        spacing: 1
                        layoutDirection: Qt.RightToLeft
                        Repeater {
                            model: [tassello.bloccata ? "dialog-warning" : "", tassello.catturata ? "input-keyboard" : "",
                                    tassello.sganciabile ? "utilities-terminal" : "", tassello.suona ? "audio-volume-high" : ""].filter(x => x)
                            Icona {
                                required property var modelData
                                lato: attivita.aIcone ? 11 : 10
                                source: attivita.iconaStato(modelData)
                            }
                        }
                    }
                    // contatore pubblicato dall'app (mail non lette…), sull'angolo dell'icona
                    Hex {
                        visible: tassello.contatore > 0 && !tassello.multiplo && icona.visible
                        x: icona.x + icona.width - width / 2 - 1
                        y: icona.y - 3
                        width: Math.max(14, numContatore.implicitWidth + 7); height: 12
                        riempimento: Core.c.critical
                        Text {
                            id: numContatore
                            anchors.centerIn: parent
                            text: tassello.contatore > 99 ? "99+" : tassello.contatore
                            color: Core.c.background
                            font.family: Core.car(8, "bar", "text"); font.pixelSize: Core.px(8, "bar", "text"); font.hintingPreference: Core.nitido(8, "bar", "text"); font.letterSpacing: Core.passo(8, "bar", "text"); font.bold: true
                        }
                    }
                    // avanzamento pubblicato dall'app (download, copia…)
                    Rectangle {
                        visible: tassello.avanzamento >= 0
                        x: tassello.taglio; y: tassello.height - 5
                        width: tassello.width - 2 * tassello.taglio; height: 2
                        color: Core.alfa(Core.c.dim_text, 0.35)
                        Rectangle {
                            width: parent.width * Math.max(0, Math.min(1, tassello.avanzamento))
                            height: parent.height
                            color: Core.c.accent
                        }
                    }
                    // app in avvio (icone grandi): tre puntini sotto l'icona
                    Text {
                        visible: tassello.inAvvio && attivita.aIcone
                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: -2 }
                        text: attivita.puntini
                        color: Core.c.accent
                        font.family: Core.car(10, "bar", "text"); font.pixelSize: Core.px(10, "bar", "text"); font.hintingPreference: Core.nitido(10, "bar", "text"); font.letterSpacing: Core.passo(10, "bar", "text"); font.bold: true
                    }
                    // richiesta di attenzione: bordo critico che si accende tre volte,
                    // poi resta (niente animazione continua)
                    Shape {
                        id: attenzione
                        visible: tassello.urgente
                        anchors.fill: parent
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            fillColor: "transparent"
                            strokeColor: Core.c.critical
                            strokeWidth: 2
                            PathPolyline {
                                path: [Qt.point(tassello.taglio + 1, 1), Qt.point(tassello.width - 1, 1),
                                       Qt.point(tassello.width - 1, tassello.height - tassello.taglio - 1),
                                       Qt.point(tassello.width - tassello.taglio - 1, tassello.height - 1),
                                       Qt.point(1, tassello.height - 1), Qt.point(1, tassello.taglio + 1),
                                       Qt.point(tassello.taglio + 1, 1)]
                            }
                        }
                        SequentialAnimation on opacity {
                            id: lampeggio
                            running: false
                            loops: 3
                            NumberAnimation { from: 1; to: 0.15; duration: 280 }
                            NumberAnimation { from: 0.15; to: 1; duration: 280 }
                        }
                    }
                    onUrgenteChanged: if (urgente) lampeggio.restart(); else lampeggio.stop()

                    // un file (o altro) trascinato da un'app e tenuto sopra il task:
                    // la finestra viene in primo piano, per lasciarlo lì
                    SoffermaTrascina {
                        anchors.fill: parent
                        enabled: !tassello.cassetto && !tassello.inAvvio
                        onSoffermato: {
                            const g = tassello.gruppo.filter(t => !t.activated)
                            if (g.length) Core.attivaDaTrascinamento(g[0])
                        }
                    }
                    // rotella su un gruppo: passa da una sua finestra all'altra
                    WheelHandler {
                        // sotto Wayland Qt dà anche la rotella del mouse come touchpad
                        acceptedDevices: PointerDevice.AllDevices
                        enabled: tassello.multiplo
                        // a scatti (120): il touchpad manda tanti passi piccoli
                        property real accumulo: 0
                        onWheel: ev => {
                            ev.accepted = true
                            if (tassello.conSotto) barraGruppo.sospendi(tassello.modelData.id)
                            if (accumulo * ev.angleDelta.y < 0) accumulo = 0
                            accumulo += ev.angleDelta.y
                            if (Math.abs(accumulo) < 120) return
                            attivita.ciclaGruppo(tassello.gruppo, accumulo < 0 ? 1 : -1)
                            accumulo = 0
                        }
                    }
                    // suggerimento con le risorse del processo, quando arrivano
                    Connections {
                        target: Core
                        enabled: tassello.sopra && !Core.anteprimeTask && !!attivita.suggeritore
                        function onProcTaskChanged() { area.suggerisci() }
                    }
                    MouseArea {
                        id: area
                        anchors.fill: parent
                        hoverEnabled: true
                        function suggerisci() {
                            const g = tassello.gruppo
                            if (tassello.inAvvio) { attivita.suggeritore.suggerisci(tassello, Core.tr("ui.task_in_avvio", tassello.scritta)); return }
                            const t = tassello.cassetto
                                ? tassello.scritta + " · " + Core.nFinestre(g.length)
                                : tassello.multiplo
                                ? tassello.scritta + " · " + Core.nFinestre(g.length)
                                : (g[0].title || attivita.nomeApp(g[0])) + (g[0].minimized ? "\n" + Core.tr("ui.sugg_ridotta") : "")
                                  + (tassello.bloccata ? "\n" + Core.tr("ui.task_non_risponde") : "")
                                  + (tassello.info && Core.procTask && Core.procTask.pid === tassello.info.pid ? "\n" + Core.testoProc(Core.procTask) : "")
                            attivita.suggeritore.suggerisci(tassello, t)
                        }
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                        cursorShape: attivita.trascinato !== "" ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                        preventStealing: true
                        // trascinamento: oltre 8 px con il tasto sinistro premuto
                        property real inizioX: 0
                        property bool mosso: false
                        onPressed: m => {
                            inizioX = m.x; mosso = false; anteprima.chiudi()
                            if (m.button === Qt.RightButton) { barraGruppo.chiudi(); if (tassello.conSotto) barraGruppo.sospesa = tassello.modelData.id }
                        }
                        // le app in avvio non si trascinano
                        onPositionChanged: m => {
                            if (!(pressed && (m.buttons & Qt.LeftButton))) return
                            if (!mosso && !tassello.inAvvio && Math.abs(m.x - inizioX) > 8) {
                                mosso = true
                                if (attivita.suggeritore) attivita.suggeritore.nascondi(tassello)
                                barraGruppo.chiudi()
                                attivita.iniziaTrascina(tassello.modelData)
                            }
                            if (mosso) attivita.xTrascina = tassello.mapToItem(riga, m.x, 0).x
                        }
                        onReleased: m => { if (mosso) attivita.fineTrascina() }
                        onCanceled: { if (mosso) { attivita.trascinato = ""; attivita.vociTrascinate = [] } mosso = false }
                        onContainsMouseChanged: {
                            if (tassello.conSotto) {
                                if (containsMouse && attivita.trascinato === "" && !menu.visible) { anteprima.chiudi(); barraGruppo.entra(tassello, tassello.gruppo, tassello.modelData.id) }
                                else barraGruppo.esce()
                                return
                            }
                            // con le anteprime niente suggerimento: titolo e spazio sono nel riquadro
                            if (Core.anteprimeTask) {
                                if (containsMouse && attivita.trascinato === "" && tassello.gruppo.length) anteprima.entra(tassello, tassello.gruppo)
                                else anteprima.esce()
                                return
                            }
                            if (!attivita.suggeritore || attivita.trascinato !== "") return
                            if (!containsMouse) { attivita.suggeritore.nascondi(tassello); return }
                            // una finestra: CPU e memoria del suo processo (arrivano dopo)
                            if (!tassello.multiplo && !tassello.cassetto && tassello.info) Core.leggiProc(tassello.info.pid)
                            suggerisci()
                        }
                        onClicked: mouse => {
                            if (mosso) { mosso = false; return }
                            if (attivita.suggeritore) attivita.suggeritore.nascondi(tassello)
                            const g = tassello.gruppo
                            if (tassello.inAvvio) {
                                // clic destro o centrale: smetti di aspettare
                                if (mouse.button !== Qt.LeftButton) Core.avvii = Core.avvii.filter(x => x.chiave !== tassello.modelData.id)
                                return
                            }
                            if (tassello.cassetto) {
                                if (mouse.button === Qt.RightButton) {
                                    menu.voci = [
                                        { text: Core.tr("ui.task_apri_cassetto"), azione: () => contenuto.alterna() },
                                        { text: Core.tr("ui.task_rinomina_cassetto"), azione: () => Core.apriImpostazioni("general") },
                                        { separatore: true },
                                        { text: Core.tr("ui.task_elimina_cassetto"), pericolo: true, azione: () => Core.eliminaCassetto(tassello.modelData.nome) }]
                                    menu.alterna()
                                } else if (mouse.button === Qt.LeftButton) { barraGruppo.chiudi(); barraGruppo.sospesa = tassello.modelData.id; contenuto.alterna() }
                            } else if (mouse.button === Qt.MiddleButton) {
                                if (!tassello.multiplo) g[0].close()
                            } else if (mouse.button === Qt.RightButton) {
                                const rifai = aperto => { menu.voci = attivita.vociFinestra(g[0], tassello.h, aperto, rifai) }
                                menu.voci = tassello.multiplo ? attivita.vociGruppo(tassello.modelData)
                                                              : attivita.vociFinestra(g[0], tassello.h, false, rifai)
                                menu.alterna()
                                // i file recenti dell'app arrivano dopo: il menu si rifà
                                if (!tassello.multiplo && menu.visible) attivita.leggiRecenti(g[0], rifai)
                            } else if (tassello.conSotto) {
                                // l'ultima usata in primo piano; se il gruppo ha già il
                                // fuoco, apre o chiude la sottobarra
                                if (tassello.attiva) barraGruppo.alterna(tassello, g, tassello.modelData.id)
                                else { barraGruppo.chiudi(); barraGruppo.sospesa = tassello.modelData.id; Core.perUso(g)[0].activate() }
                            } else if (tassello.multiplo) {
                                menu.voci = attivita.vociGruppo(tassello.modelData)
                                menu.alterna()
                            } else {
                                attivita.alterna(g[0])
                            }
                        }
                    }

                    MenuNext {
                        versoIlBasso: Core.barraInAlto
                        id: menu
                        sopra: tassello
                        titolo: tassello.multiplo || tassello.cassetto ? tassello.scritta.toUpperCase() : ""
                        larghezza: tassello.multiplo ? 300 : 220
                    }
                    // il contenuto del cassetto (solo per i cassetti)
                    Loader {
                        id: contenuto
                        active: tassello.cassetto
                        function alterna() { if (item) item.alterna() }
                        sourceComponent: CassettoTask {
                            sopra: tassello
                            nome: tassello.modelData.nome || ""
                            finestre: tassello.gruppo
                            alAttiva: t => attivita.alterna(t)
                            alFuori: t => attivita.fuoriDalCassetto(t, tassello.modelData.nome)
                        }
                    }
                }
            }
        }
    }
}
