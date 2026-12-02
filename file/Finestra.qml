// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La finestra di Core:File: barra degli strumenti, luoghi a sinistra, uno o
// due pannelli indipendenti, anteprima, coda delle operazioni, barra di
// stato; e i livelli sopra: menu, dialoghi, proprietà, opzioni di vista.
import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: fin
    property string iniziale: ""
    signal titolo(string t)
    focus: true

    readonly property bool doppio: Core.opzSi("doppio")
    property var attivo: sinistro
    // vista Dischi e file system al posto dei pannelli
    property bool mostraDischi: false
    readonly property var altro: attivo === sinistro ? destro : sinistro
    property string cartellaCestino: ""
    property string _luoghi: ""
    property var luoghi: ({ luoghi: [], segnalibri: [], volumi: [], host: [], collegati: [] })
    onDoppioChanged: { if (!doppio) attivo = sinistro; Core.risincronizza() }
    // le forme smussate vanno ridisegnate quando cambiano misura
    onWidthChanged: Core.risincronizza()
    onHeightChanged: Core.risincronizza()

    // titolo della finestra: la cartella del pannello attivo
    readonly property string titoloAttivo: (attivo.luogo ? attivo.luogo + ":" : "") + attivo.nomeCartella + " — Core:File"
    onTitoloAttivoChanged: titolo(titoloAttivo)

    function caricaLuoghi() {
        Core.richiesta("luoghi", {}, d => {
            const j = JSON.stringify(d)
            if (j === fin._luoghi) return       // uguali: niente da ridisegnare
            fin._luoghi = j
            fin.luoghi = d
            fin.cartellaCestino = d.cestino
        })
    }
    Timer { interval: 5000; running: true; repeat: true; onTriggered: fin.caricaLuoghi() }
    Component.onCompleted: {
        caricaLuoghi()
        // CARTELLA, HOST:CARTELLA o file:///…
        let l = "", p = iniziale.replace(/^file:\/\//, "")
        const m = /^([A-Za-z0-9_.@-]+):(\/.*)?$/.exec(p)
        if (m && p.indexOf("/") !== 0) { l = m[1]; p = m[2] || "" }
        p = decodeURIComponent(p)
        sinistro.vaiA(l, p || Core.home)
        destro.vai("", Core.home, true)
        sinistro.forceActiveFocus()
    }

    // --- servizi per i pannelli ----------------------------------------------
    function avviso(t, buono) { avvisi.mostra(String(t), buono) }
    function chiedi(titolo, etichetta, valore, fatto, soloBase) { dialogo.chiedi(titolo, etichetta, valore, fatto, soloBase) }
    function conferma(titolo, testo, bottone, pericolo, fatto) { dialogo.conferma(titolo, testo, bottone, pericolo, fatto) }
    function conflitti(nomi, fai) { dialogo.conflitti(nomi, fai) }
    // menu: x, y nel pannello attivo (se mancano, al centro)
    function menu(voci, x, y) {
        const p = attivo.mapToItem(fin, x === undefined ? attivo.width / 2 : x, y === undefined ? attivo.height / 3 : y)
        menuFile.apri(voci, p.x, p.y)
    }
    function menuSotto(voci, chi) {
        const p = chi.mapToItem(fin, 0, chi.height + 2)
        menuFile.apri(voci, p.x, p.y)
    }
    function apriNellAltro(pan, luogo, percorso) {
        if (!doppio) Core.salvaConfig("file.doppio", "true")
        const a = pan === sinistro ? destro : sinistro
        a.vai(luogo, percorso)
    }
    function versoAltro(pan, sposta) {
        if (!doppio) return
        const a = pan === sinistro ? destro : sinistro
        const p = pan.percorsiSelezionati()
        if (p.length === 0) return
        if (a.inRicerca) { avviso(Core.tr("ui.fm_destinazione_ricerca")); return }
        pan.trasferisci(pan.luogo, p, a.luogo, a.percorso, sposta)
    }
    // file rilasciati: da Core:File (luogo e percorsi) o da altre app (file://)
    function trascinati(drop) {
        if (drop.formats.indexOf("application/x-corewm-file") >= 0) {
            try { return JSON.parse(drop.getDataAsString("application/x-corewm-file")) } catch (e) {}
        }
        if (drop.hasUrls)
            return { luogo: "", percorsi: drop.urls.map(u => String(u)).filter(u => u.indexOf("file://") === 0).map(u => decodeURIComponent(u.slice(7))) }
        return { luogo: "", percorsi: [] }
    }
    function rilascio(drop, aLuogo, dir) {
        const t = trascinati(drop)
        const daLuogo = t.luogo
        const percorsi = t.percorsi.filter(p => p !== dir && !(daLuogo === aLuogo && dir.indexOf(p + "/") === 0))
        if (percorsi.length === 0) return
        const m = drop.modifiers || 0
        drop.accept(Qt.CopyAction)
        // Ctrl copia, Shift sposta, Ctrl+Shift collega; di serie sposta nello
        // stesso luogo e copia tra luoghi diversi (come Thunar)
        if ((m & Qt.ControlModifier) && (m & Qt.ShiftModifier)) {
            if (daLuogo !== aLuogo) { avviso(Core.tr("ui.fm_collega_altro_luogo")); return }
            Core.richiesta("collega", { luogo: aLuogo, percorsi: percorsi, cartella: dir }, null, e => fin.avviso(e))
            return
        }
        const sposta = (m & Qt.ShiftModifier) ? true : (m & Qt.ControlModifier) ? false : daLuogo === aLuogo
        // spostare nella cartella dove già sono: niente da fare
        const l = sposta && daLuogo === aLuogo ? percorsi.filter(p => (p.replace(/\/[^\/]*$/, "") || "/") !== dir) : percorsi
        if (l.length) attivo.trasferisci(daLuogo, l, aLuogo, dir, sposta)
    }
    function rilascioCestino(drop) {
        const t = trascinati(drop)
        drop.accept(Qt.MoveAction)
        if (t.luogo !== "" || t.percorsi.length === 0) { avviso(Core.tr("ui.fm_cestino_solo_locale")); return }
        Core.richiesta("elimina", { luogo: "", percorsi: t.percorsi, cestino: true }, null, e => fin.avviso(e))
    }
    function rilascioEsterno(drop, luogo, dir) { rilascio(drop, luogo, dir) }
    function proprieta(pan, voci) { proprieta_.apri(pan.luogo, voci) }
    function segnalibro(p) { Core.richiesta("segnalibro", { percorso: p }, () => fin.caricaLuoghi(), e => fin.avviso(e)) }
    function svuotaCestino() {
        conferma(Core.tr("ui.fm_svuota_cestino"), Core.tr("ui.fm_svuota_testo"), Core.tr("ui.fm_svuota_cestino"), true,
                 () => Core.richiesta("svuota_cestino", {}, null, e => fin.avviso(e)))
    }
    // menu dei luoghi del pannello: questa macchina o un host
    function menuLuoghi(pan, chi) {
        pan.attivato()
        const voci = [{ testo: "⌂ " + Core.tr("ui.fm_questo_pc"), accento: pan.luogo === "", azione: () => pan.vai("", Core.home) }]
        const h = luoghi.host || []
        if (h.length) voci.push({ separatore: true, titolo: Core.tr("ui.fm_host") })
        for (const x of h) {
            const nome = x.nome
            voci.push({ testo: "⇄ " + nome + (x.gruppo ? "  · " + x.gruppo : ""), accento: pan.luogo === nome,
                        azione: () => pan.vai(nome, "") })
        }
        if (h.length === 0) voci.push({ separatore: true }, { testo: Core.tr("ui.fm_nessun_host"), disattivo: true })
        menuSotto(voci, chi)
    }
    // apri con: le app che dichiarano il tipo
    function apriCon(pan, v, x, y) {
        appPer.pan = pan; appPer.voce = v; appPer.punto = Qt.point(x === undefined ? pan.width / 2 : x, y === undefined ? pan.height / 3 : y)
        appPer.command = [Core.ctl, "--json", "default-get", v.mime || "application/octet-stream"]
        appPer.running = true
    }
    Process {
        id: appPer
        property var pan
        property var voce
        property point punto
        property bool ricorda: false
        stdout: StdioCollector {
            onStreamFinished: {
                let d
                try { d = JSON.parse(text) } catch (e) { return }
                const v = appPer.voce, pan = appPer.pan
                const voci = [{ titolo: Core.tr("ui.fm_apri_con_titolo", v.mime), separatore: true }]
                for (const a of d.candidate) {
                    const id = a.id
                    voci.push({ testo: a.nome + (d.attuale && (id === d.attuale || id === d.attuale + ".desktop") ? "  ★" : ""), icona: a.icona,
                        azione: () => {
                            if (fin.ricordaApp) Quickshell.execDetached([Core.ctl, "default-set", v.mime, id])
                            fin.ricordaApp = false
                            Core.richiesta("apri", { luogo: pan.luogo, percorso: v.percorso, nome: id }, null, e => fin.avviso(e))
                        } })
                }
                if (d.candidate.length === 0) voci.push({ testo: Core.tr("ui.fm_nessuna_app"), disattivo: true })
                voci.push({ separatore: true })
                voci.push({ testo: Core.tr("ui.fm_ricorda_app"), spunta: true, resta: true,
                            attiva: () => fin.ricordaApp, azione: () => fin.ricordaApp = !fin.ricordaApp })
                fin.ricordaApp = false
                fin.menu(voci, appPer.punto.x, appPer.punto.y)
            }
        }
    }
    property bool ricordaApp: false

    // --- tasti della finestra ----------------------------------------------------
    function tasto(e) {
        const ctrl = e.modifiers & Qt.ControlModifier, alt = e.modifiers & Qt.AltModifier
        if (e.key === Qt.Key_Tab && doppio) { altro.attivato(); altro.forceActiveFocus(); return true }
        if (ctrl && e.key === Qt.Key_L) { attivo.modificaPercorso(); return true }
        if (ctrl && e.key === Qt.Key_F) { campoCerca.forceActiveFocus(); campoCerca.selectAll(); return true }
        if (ctrl && e.key === Qt.Key_Q) { Qt.quit(); return true }
        if (ctrl && e.key === Qt.Key_W) { Qt.quit(); return true }
        if (e.key === Qt.Key_F3) { Core.salvaConfig("file.anteprima", Core.opzSi("anteprima") ? "false" : "true"); return true }
        if (e.key === Qt.Key_F9) { Core.salvaConfig("file.barra_laterale", Core.opzSi("barra_laterale") ? "false" : "true"); return true }
        if (ctrl && e.key === Qt.Key_U) { Core.salvaConfig("file.doppio", doppio ? "false" : "true"); return true }
        if (ctrl && e.key === Qt.Key_1) { Core.salvaConfig("file.vista", "icone"); return true }
        if (ctrl && e.key === Qt.Key_2) { Core.salvaConfig("file.vista", "lista"); return true }
        if (ctrl && e.key === Qt.Key_3) { Core.salvaConfig("file.vista", "compatta"); return true }
        if (ctrl && (e.key === Qt.Key_Plus || e.key === Qt.Key_Equal)) { zoom(1); return true }
        if (ctrl && e.key === Qt.Key_Minus) { zoom(-1); return true }
        if (alt && (e.key === Qt.Key_Return || e.key === Qt.Key_Enter)) {
            const s = attivo.selezionate()
            if (s.length) proprieta(attivo, s)
            return true
        }
        if (e.key === Qt.Key_F5 && doppio) { versoAltro(attivo, false); return true }
        if (e.key === Qt.Key_F6 && doppio) { versoAltro(attivo, true); return true }
        return false
    }
    function zoom(d) {
        const misure = [16, 24, 32, 48, 64, 96, 128]
        const i = misure.indexOf(Number(Core.opz("icone")))
        const n = misure[Math.max(0, Math.min(misure.length - 1, (i < 0 ? 2 : i) + d))]
        Core.salvaConfig("file.icone", String(n))
    }

    // pulsante piccolo della barra: un'icona (file/icone) con il suo
    // suggerimento, o un testo breve
    component Tasto: Pulsante {
        id: tasto
        property string icona: ""
        property string suggerimento: ""
        implicitHeight: 30
        dimensione: 11
        implicitWidth: icona ? 38 : Math.max(32, metrica.advanceWidth + 28)
        TextMetrics { id: metrica; font.family: Core.fontTitoli; font.pixelSize: 11; font.bold: true; text: tasto.testo }
        // attivo: fondo scuro sotto l'icona neon, che resta leggibile
        Smussato {
            visible: tasto.icona !== "" && tasto.accento
            anchors.centerIn: parent
            width: 26; height: 24
            smusso: 5
            riempimento: Core.c.fondo
            linea: "transparent"
        }
        Icona {
            visible: tasto.icona !== ""
            anchors.centerIn: parent
            lato: 20
            source: tasto.icona ? Qt.resolvedUrl("icone/" + tasto.icona + ".svg") : ""
        }
        onPuntatoChanged: puntato ? fin.suggerisci(tasto, suggerimento) : fin.nascondiSuggerimento(tasto)
    }

    // suggerimento dei pulsanti della barra: compare dopo una breve attesa
    property var suggerito: null
    function suggerisci(el, testo) {
        if (!testo) return
        suggerito = { el: el, testo: testo }
        attesaSuggerimento.restart()
    }
    function nascondiSuggerimento(el) {
        if (suggerito && suggerito.el === el) { suggerito = null; attesaSuggerimento.stop(); fumetto.visible = false }
    }
    Timer {
        id: attesaSuggerimento
        interval: 450
        onTriggered: {
            if (!fin.suggerito) return
            const p = fin.suggerito.el.mapToItem(fin, 0, 0)
            testoFumetto.text = fin.suggerito.testo
            fumetto.x = Math.max(6, Math.min(fin.width - fumetto.width - 6, p.x + fin.suggerito.el.width / 2 - fumetto.width / 2))
            fumetto.y = p.y + fin.suggerito.el.height + 6
            fumetto.visible = true
        }
    }

    // ============================================================ barra in alto
    Rectangle {
        id: barra
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 46
        color: Core.c.superficie
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Core.alfa(Core.c.accento, 0.35) }
        Item {
            anchors { left: parent.left; right: destra.left; rightMargin: 8; top: parent.top; bottom: parent.bottom }
            clip: true
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                Etichetta { testo: "CORE:FILE"; dimensione: 13; anchors.verticalCenter: parent.verticalCenter }
                Tasto { icona: "nuova-cartella"; suggerimento: Core.tr("ui.fm_sugg_nuova_cartella"); onPremuto: fin.attivo.nuovaCartella() }
                Tasto { icona: "doppio"; accento: fin.doppio; suggerimento: Core.tr("ui.fm_sugg_doppio"); onPremuto: Core.salvaConfig("file.doppio", fin.doppio ? "false" : "true") }
                Tasto {
                    icona: "vista-" + Core.opz("vista")
                    suggerimento: Core.tr("ui.fm_sugg_vista", Core.tr("ui.fm_vista_" + Core.opz("vista")))
                    onPremuto: {
                        const l = ["lista", "icone", "compatta"]
                        Core.salvaConfig("file.vista", l[(l.indexOf(Core.opz("vista")) + 1) % l.length])
                    }
                }
                Tasto { icona: "dischi"; accento: fin.mostraDischi; suggerimento: Core.tr("ui.fm_sugg_dischi"); onPremuto: fin.mostraDischi = !fin.mostraDischi }
                Tasto { icona: "nascosti"; accento: Core.opzSi("nascosti"); suggerimento: Core.tr("ui.fm_sugg_nascosti"); onPremuto: Core.salvaConfig("file.nascosti", Core.opzSi("nascosti") ? "false" : "true") }
                Tasto { icona: "anteprima"; accento: Core.opzSi("anteprima"); suggerimento: Core.tr("ui.fm_sugg_anteprima"); onPremuto: Core.salvaConfig("file.anteprima", Core.opzSi("anteprima") ? "false" : "true") }
            }
        }
        Row {
            id: destra
            anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
            spacing: 6
            Smussato {
                width: Math.max(150, Math.min(280, barra.width * 0.28)); height: 30; smusso: 6
                riempimento: Core.c.fondo
                linea: campoCerca.activeFocus ? Core.c.accento : Core.c.lineaInattiva
                TextInput {
                    id: campoCerca
                    anchors { fill: parent; leftMargin: 10; rightMargin: 26 }
                    verticalAlignment: TextInput.AlignVCenter
                    color: Core.c.testo
                    selectionColor: Core.alfa(Core.c.accento, 0.4)
                    font.family: Core.fontMono; font.pixelSize: 12
                    selectByMouse: true
                    clip: true
                    Text {
                        visible: !parent.text && !parent.activeFocus
                        anchors.verticalCenter: parent.verticalCenter
                        text: Core.tr("ui.fm_cerca_qui")
                        color: Core.c.testoTenue
                        font: parent.font
                    }
                    Keys.onReturnPressed: { fin.attivo.cerca(text); fin.attivo.forceActiveFocus() }
                    Keys.onEnterPressed: { fin.attivo.cerca(text); fin.attivo.forceActiveFocus() }
                    Keys.onEscapePressed: { text = ""; fin.attivo.esciRicerca(); fin.attivo.forceActiveFocus() }
                }
                Text {
                    anchors { right: parent.right; rightMargin: 9; verticalCenter: parent.verticalCenter }
                    text: fin.attivo.inRicerca ? "✕" : "⌕"
                    color: Core.c.accento
                    font.pixelSize: 13
                    MouseArea {
                        anchors { fill: parent; margins: -6 }
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { if (fin.attivo.inRicerca) { campoCerca.text = ""; fin.attivo.esciRicerca() } else fin.attivo.cerca(campoCerca.text) }
                    }
                }
            }
            Tasto { icona: "opzioni"; suggerimento: Core.tr("ui.fm_opzioni"); onPremuto: opzioni.aperto = true }
        }
    }

    // ============================================================ corpo
    Item {
        id: corpo
        anchors { left: parent.left; right: parent.right; top: barra.bottom; bottom: coda.top; margins: 6 }

        Laterale {
            id: laterale
            visible: Core.opzSi("barra_laterale")
            width: visible ? 200 : 0
            anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
            finestra: fin
        }
        Item {
            id: pannelli
            anchors { left: laterale.right; leftMargin: laterale.visible ? 6 : 0; top: parent.top; bottom: parent.bottom
                      right: anteprima.left; rightMargin: anteprima.visible ? 6 : 0 }
            Pannello {
                id: sinistro
                finestra: fin
                attivo: fin.attivo === sinistro
                onAttivato: fin.attivo = sinistro
                anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                width: fin.doppio ? (parent.width - 6) / 2 : parent.width
            }
            Pannello {
                id: destro
                visible: fin.doppio
                finestra: fin
                attivo: fin.attivo === destro
                onAttivato: fin.attivo = destro
                anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
                width: (parent.width - 6) / 2
            }
        }
        // dischi, partizioni e file system: sopra i pannelli
        Dischi {
            id: dischi
            finestra: fin
            visible: fin.mostraDischi
            z: 5
            anchors.fill: pannelli
        }
        Anteprima {
            id: anteprima
            visible: Core.opzSi("anteprima")
            width: visible ? Math.min(360, corpo.width * 0.3) : 0
            anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
            pannello: fin.attivo
        }
    }

    // coda delle operazioni (copie, spostamenti, eliminazioni)
    Coda {
        id: coda
        anchors { left: parent.left; right: parent.right; bottom: stato.top; leftMargin: 6; rightMargin: 6 }
    }

    // ============================================================ barra di stato
    Rectangle {
        id: stato
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 26
        color: Core.c.superficie
        Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: Core.c.lineaInattiva }
        readonly property var pan: fin.attivo
        readonly property var scelte: pan.selezionate()
        readonly property real pesoScelte: scelte.reduce((s, v) => s + (v.dir ? 0 : v.dimensione), 0)
        Text {
            anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
            text: {
                const p = stato.pan
                let t = Core.trN("ui.fm_n_elementi", p.elenco.length)
                if (stato.scelte.length === 1) t += "  ·  " + stato.scelte[0].nome + (stato.scelte[0].dir ? "" : "  " + Core.misura(stato.scelte[0].dimensione))
                    + (stato.scelte[0].destinazione ? "  → " + stato.scelte[0].destinazione : "")
                else if (stato.scelte.length > 1) t += "  ·  " + Core.trN("ui.fm_n_selezionati", stato.scelte.length) + (stato.pesoScelte ? "  " + Core.misura(stato.pesoScelte) : "")
                if (!p.scrivibile) t += "  ·  " + Core.tr("ui.fm_sola_lettura")
                if (Core.appunti) t += "  ·  " + Core.tr(Core.appunti.op === "taglia" ? "ui.fm_appunti_taglia" : "ui.fm_appunti_copia", Core.appunti.percorsi.length)
                return t
            }
            color: Core.c.testoTenue
            font.family: Core.fontMono; font.pixelSize: 11
        }
        Text {
            id: libero
            anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
            property string testo: ""
            text: testo
            color: Core.c.testoTenue
            font.family: Core.fontMono; font.pixelSize: 11
        }
        Timer {
            id: chiediLibero
            interval: 300
            onTriggered: {
                const p = stato.pan
                if (!p.percorso) return
                Core.richiesta("libero", { luogo: p.luogo, percorso: p.percorso },
                    d => libero.testo = Core.tr("ui.fm_libero", Core.misura(d.libero), Core.misura(d.totale)),
                    () => libero.testo = "")
            }
        }
        Connections {
            target: stato.pan
            function onPercorsoChanged() { chiediLibero.restart() }
            function onLuogoChanged() { chiediLibero.restart() }
        }
        onPanChanged: chiediLibero.restart()
    }

    // ============================================================ livelli sopra
    Avvisi { id: avvisi; anchors { horizontalCenter: parent.horizontalCenter; bottom: stato.top; bottomMargin: coda.height + 14 } }
    MenuFile { id: menuFile; anchors.fill: parent; finestra: fin; onChiuso: fin.attivo.forceActiveFocus() }
    Dialogo { id: dialogo; anchors.fill: parent; onChiuso: fin.attivo.forceActiveFocus() }
    Proprieta { id: proprieta_; anchors.fill: parent; finestra: fin; onChiuso: fin.attivo.forceActiveFocus() }
    OpzioniVista { id: opzioni; anchors.fill: parent; onApertoChanged: if (!aperto) fin.attivo.forceActiveFocus() }

    // il fumetto dei suggerimenti, sopra tutto
    Rectangle {
        id: fumetto
        visible: false
        z: 1000
        width: testoFumetto.implicitWidth + 18; height: 26
        color: Core.c.fondo
        border.width: 1; border.color: Core.c.accento
        Text {
            id: testoFumetto
            anchors.centerIn: parent
            color: Core.c.testo
            font.family: Core.fontMono; font.pixelSize: 12
        }
    }
}
