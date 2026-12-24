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

    readonly property bool doppio: Core.opzSi("dual")
    property var attivo: sinistro
    // vista Dischi e file system al posto dei pannelli
    property bool mostraDischi: false
    // finestra stretta (una colonna di ION): la barra laterale non sta accanto
    // ai file, si apre sopra con il pulsante ☰ (o F9) e si chiude scegliendo
    readonly property bool stretta: width < 560
    property bool lateraleSopra: false
    onStrettaChanged: lateraleSopra = false
    function alternaLaterale() {
        if (suggerito) nascondiSuggerimento(suggerito.el)
        if (stretta) lateraleSopra = !lateraleSopra
        else Core.salvaConfig("file.sidebar", Core.opzSi("sidebar") ? "false" : "true")
    }
    readonly property var altro: attivo === sinistro ? destro : sinistro
    property string cartellaCestino: ""
    property string _luoghi: ""
    property var luoghi: ({ places: [], bookmarks: [], volumes: [], host: [], mounts: [], connected: [] })
    onDoppioChanged: { if (!doppio) attivo = sinistro; Core.risincronizza() }
    // le forme smussate vanno ridisegnate quando cambiano misura
    onWidthChanged: Core.risincronizza()
    onHeightChanged: Core.risincronizza()

    // titolo della finestra: la cartella del pannello attivo
    readonly property string titoloAttivo: (attivo.luogo ? attivo.luogo + ":" : "") + attivo.nomeCartella + " — Core:File"
    onTitoloAttivoChanged: titolo(titoloAttivo)

    function caricaLuoghi() {
        Core.richiesta("places", {}, d => {
            const j = JSON.stringify(d)
            if (j === fin._luoghi) return       // uguali: niente da ridisegnare
            // un volume smontato da altri o caduto (il telefono lontano, il NAS
            // spento): i pannelli che erano dentro tornano a casa
            const su = {}
            for (const m of d.mounts || []) if (m.mounted && m.at) su[m.at] = true
            for (const m of fin.luoghi.mounts || []) {
                if (!m.mounted || !m.at || su[m.at]) continue
                let c = false
                for (const p of [sinistro, destro])
                    if (p.luogo === "" && (p.percorso === m.at || p.percorso.indexOf(m.at + "/") === 0)) { p.vai("", Core.home); c = true }
                if (c) fin.avviso(Core.tr("ui.fm_mount_caduto", m.name))
            }
            fin._luoghi = j
            fin.luoghi = d
            fin.cartellaCestino = d.trash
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
    function eseguiOApri(nome, fai) { dialogo.eseguiOApri(nome, fai) }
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
        if (!doppio) Core.salvaConfig("file.dual", "true")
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
            return { place: "", paths: drop.urls.map(u => String(u)).filter(u => u.indexOf("file://") === 0).map(u => decodeURIComponent(u.slice(7))) }
        return { place: "", paths: [] }
    }
    function rilascio(drop, aLuogo, dir) {
        const t = trascinati(drop)
        const daLuogo = t.place
        const percorsi = t.paths.filter(p => p !== dir && !(daLuogo === aLuogo && dir.indexOf(p + "/") === 0))
        if (percorsi.length === 0) return
        const m = drop.modifiers || 0
        drop.accept(Qt.CopyAction)
        // Qt su Wayland non passa i tasti alla destinazione: si chiedono a ION,
        // che li annota al rilascio (valgono se il rilascio è appena avvenuto)
        if (m) { rilascioConTasti(m & Qt.ControlModifier, m & Qt.ShiftModifier, m & Qt.AltModifier, daLuogo, aLuogo, dir, percorsi); return }
        Core.richiesta("dnd_mods", {}, k => {
            const ok = k && !k.none && k.age_ms !== undefined && k.age_ms < 3000
            fin.rilascioConTasti(ok && k.ctrl, ok && k.shift, ok && k.alt, daLuogo, aLuogo, dir, percorsi)
        }, () => fin.rilascioConTasti(false, false, false, daLuogo, aLuogo, dir, percorsi))
    }
    // Ctrl copia, Shift sposta, Alt (o Ctrl+Shift) collega; senza tasti sposta
    // nello stesso luogo e copia tra luoghi diversi (come Thunar e Dolphin)
    function rilascioConTasti(ctrl, shift, alt, daLuogo, aLuogo, dir, percorsi) {
        if (alt || (ctrl && shift)) {
            if (daLuogo !== aLuogo) { avviso(Core.tr("ui.fm_collega_altro_luogo")); return }
            Core.richiesta("connect", { place: aLuogo, paths: percorsi, folder: dir }, null, e => fin.avviso(e))
            return
        }
        const sposta = shift ? true : ctrl ? false : daLuogo === aLuogo
        // spostare nella cartella dove già sono: niente da fare
        const l = sposta && daLuogo === aLuogo ? percorsi.filter(p => (p.replace(/\/[^\/]*$/, "") || "/") !== dir) : percorsi
        if (l.length) attivo.trasferisci(daLuogo, l, aLuogo, dir, sposta)
    }
    function rilascioCestino(drop) {
        const t = trascinati(drop)
        drop.accept(Qt.MoveAction)
        if (t.place !== "" || t.paths.length === 0) { avviso(Core.tr("ui.fm_cestino_solo_locale")); return }
        Core.richiesta("delete", { place: "", paths: t.paths, trash: true }, null, e => fin.avviso(e))
    }
    function rilascioEsterno(drop, luogo, dir) { rilascio(drop, luogo, dir) }
    function proprieta(pan, voci, scheda) { proprieta_.apri(pan.luogo, voci, scheda) }
    // un tag della barra laterale: cerca in tutto l'indice (in:/)
    function cercaTag(tag) {
        const t = "#" + (tag.indexOf(" ") >= 0 ? "\"" + tag + "\"" : tag)
        campoCerca.text = t
        if (attivo.luogo !== "") attivo.vai("", Core.home)
        attivo.cerca(t + " in:/")
        attivo.forceActiveFocus()
    }
    function segnalibro(p) { Core.richiesta("bookmark", { path: p }, () => fin.caricaLuoghi(), e => fin.avviso(e)) }
    function svuotaCestino() {
        conferma(Core.tr("ui.fm_svuota_cestino"), Core.tr("ui.fm_svuota_testo"), Core.tr("ui.fm_svuota_cestino"), true,
                 () => Core.richiesta("empty_trash", {}, null, e => fin.avviso(e)))
    }
    // ordinamento di tutte le viste: criterio e verso, senza aprire le opzioni
    function menuOrdine(chi) {
        const k = Core.opz("order"), giu = Core.opzSi("descending")
        const voci = [{ separatore: true, title: Core.tr("ui.fm_opz_ordina_per") }]
        for (const x of ["name", "size", "date", "created", "type"]) {
            const id = x
            voci.push({ text: Core.tr("ui.fm_ord_" + id) + (k === id ? (giu ? "  ▾" : "  ▴") : ""), accent: k === id,
                        // di nuovo lo stesso criterio: inverte il verso
                        azione: () => k === id ? Core.salvaConfig("file.descending", giu ? "false" : "true")
                                               : Core.salvaConfig("file.order", id) })
        }
        voci.push({ separatore: true, title: Core.tr("ui.fm_opz_verso") },
                  { text: "▴ " + Core.tr("ui.fm_crescente"), accent: !giu, azione: () => Core.salvaConfig("file.descending", "false") },
                  { text: "▾ " + Core.tr("ui.fm_decrescente"), accent: giu, azione: () => Core.salvaConfig("file.descending", "true") },
                  { separatore: true },
                  { text: Core.tr("ui.fm_opz_cartelle_prima"), spunta: true, resta: true, active: () => Core.opzSi("folders_first"),
                    azione: () => Core.salvaConfig("file.folders_first", Core.opzSi("folders_first") ? "false" : "true") })
        menuSotto(voci, chi)
    }
    // menu dei luoghi del pannello: questa macchina o un host
    function menuLuoghi(pan, chi) {
        pan.attivato()
        const voci = [{ text: "⌂ " + Core.tr("ui.fm_questo_pc"), accent: pan.luogo === "", azione: () => pan.vai("", Core.home) }]
        const h = luoghi.host || []
        if (h.length) voci.push({ separatore: true, title: Core.tr("ui.fm_host") })
        for (const x of h) {
            const nome = x.name
            voci.push({ text: "⇄ " + nome + (x.group ? "  · " + x.group : ""), accent: pan.luogo === nome,
                        azione: () => pan.vai(nome, "") })
        }
        const mm = luoghi.mounts || []
        if (mm.length) voci.push({ separatore: true, title: Core.tr("ui.fm_montaggi") })
        for (const x of mm) {
            const m = x
            voci.push({ text: (m.mounted ? "● " : "○ ") + m.name + "  · " + m.type.toUpperCase(), azione: () => fin.apriMount(m, pan !== fin.attivo ? pan : null) })
        }
        voci.push({ separatore: true }, { text: Core.tr("ui.fm_mount_nuovo") + "…", azione: () => dialogoMount.apri(null) })
        menuSotto(voci, chi)
    }
    // dalla barra (corewm-file --connect [NOME]): la connessione a un volume
    // nuovo o il montaggio salvato; "-" = nuovo
    property string rete: ""
    function apriRete() {
        if (!rete || Core.testi["ui.annulla"] === undefined) return      // i testi non sono ancora arrivati
        const n = rete
        if (n === "-") { rete = ""; dialogoMount.apri(null); return }
        // un telefono anche con il suo indirizzo Bluetooth
        const m = (luoghi.mounts || []).find(x => x.name === n || (x.type === "phone" && x.address === n.toUpperCase()))
        if (m) { rete = ""; apriMount(m, false) }
    }
    onLuoghiChanged: if (rete) Qt.callLater(apriRete)
    Connections { target: Core; function onTestiChanged() { if (fin.rete) Qt.callLater(fin.apriRete) } }
    // un montaggio salvato: si monta (chiedendo la password se serve) e si apre
    // nel pannello attivo, o nell'altro (altro: true) o in quello indicato
    function apriMount(m, altro, password) {
        if (m.ask_password && !m.mounted && password === undefined) {
            dialogo.chiediPassword(Core.tr(m.identity_file ? "ui.fm_mount_passphrase_titolo" : "ui.fm_mount_password_titolo", m.name),
                                   m.identity_file ? Core.tr("ui.fm_mount_passphrase_testo", m.identity_file.replace(/^.*\//, ""), m.address)
                                   : m.user ? Core.tr("ui.fm_mount_password_testo", m.user, m.address) : m.address,
                                   pw => fin.apriMount(m, altro, pw))
            return
        }
        avviso(Core.tr(m.type === "phone" && !m.mounted ? "ui.fm_telefono_in_corso" : "ui.fm_mount_in_corso", m.name), true)
        Core.richiesta("mount_open", { name: m.name, text: password || "" }, d => {
            avvisi.visible = false                  // «Connessione…» non serve più
            fin.caricaLuoghi()
            fin.mostraDischi = false
            if (altro === true) fin.apriNellAltro(fin.attivo, "", d.path)
            else (altro ? altro : fin.attivo).vai("", d.path)
        }, e => fin.avviso(e))
    }
    function chiudiMount(m) {
        Core.richiesta("mount_close", { name: m.name }, d => {
            // i pannelli dentro il montaggio tornano a casa
            for (const p of [sinistro, destro])
                if (d.path && p.luogo === "" && (p.percorso === d.path || p.percorso.indexOf(d.path + "/") === 0)) p.vai("", Core.home)
            fin.caricaLuoghi()
        }, e => fin.avviso(e))
    }
    // archivi: creazione e estrazione dirette (dal menu) e procedura guidata
    function comprimi(pan, percorsi, spec) {
        Core.richiesta("archive_create", { place: "", paths: percorsi, folder: pan.percorso, archive: spec }, null, e => fin.avviso(e))
    }
    function estrai(pan, percorsi, spec) {
        Core.richiesta("archive_extract", { place: "", paths: percorsi, extract: spec }, d => {
            if (d && d.password)
                dialogo.chiediPassword(Core.tr("ui.fm_arc_password_titolo"), percorsi.map(p => p.replace(/^.*\//, "")).join(", "),
                                       pw => fin.estrai(pan, percorsi, Object.assign({}, spec, { password: pw })), Core.tr("ui.fm_estrai"))
        }, e => fin.avviso(e))
    }
    // azione personalizzata: conferma (se chiesta), password di sudo in una
    // finestra (se serve), poi l'uscita del comando in una finestra
    function azione(pan, a, percorsi, password, giaConfermata) {
        const nomi = percorsi.map(p => p.replace(/^.*\//, ""))
        if (a.confirm && !giaConfermata) {
            dialogo.conferma(a.name, Core.tr(a.root ? "ui.fm_azione_conferma_root" : "ui.fm_azione_conferma", nomi.join(", ")),
                             a.name, false, () => fin.azione(pan, a, percorsi, password, true))
            return
        }
        Core.richiesta("action_run", { place: "", name: a.id, paths: percorsi, folder: pan.percorso, text: password || "" }, d => {
            if (d && d.password) {
                dialogo.chiediPassword(Core.tr("ui.fm_azione_password_titolo"),
                                       (d.wrong ? Core.tr("ui.fm_azione_password_sbagliata") + "\n" : "") + Core.tr("ui.fm_azione_password_testo", a.name),
                                       pw => fin.azione(pan, a, percorsi, pw, true), Core.tr("ui.fm_azione_esegui"))
                return
            }
            if (d && d.job && a.output) uscita.apri(d.job, a.name)
        }, e => fin.avviso(e))
    }
    // OpenPGP: procedura (cifra, decifra, chiavi), decifratura diretta, importazione
    function pgp(pan, sezione, voci) { dialogoPgp.apri(pan, sezione, voci) }
    function decifra(pan, percorsi) {
        Core.richiesta("pgp_decrypt", { place: "", paths: percorsi, folder: "" }, null, e => fin.avviso(e))
    }
    function importaChiave(percorso) {
        Core.richiesta("pgp_import", { path: percorso }, x => fin.avviso(Core.trN("ui.fm_pgp_importate", x.imported), true), e => fin.avviso(e))
    }
    Connections {
        target: Core
        // chi ha firmato un file decifrato, il nome del file cifrato
        function onLavoroFinito(l) { if (l.type === "pgp") fin.avviso(l.message, true) }
    }
    function procedura(pan, modo, voci) {
        if (modo === "estrai") dialogoArchivio.estrai(pan, voci)
        else if (modo === "cifra") dialogoArchivio.cifraVoci(pan, voci)
        else dialogoArchivio.comprimi(pan, voci)
    }
    // un telefono da ricollegare da solo: salvato con auto = login; tolto il
    // segno, non resta nulla di salvato (l'elenco lo mostra comunque)
    function telefonoAuto(m) {
        const fatto = () => fin.caricaLuoghi()
        if (m.auto === "login") Core.richiesta("mount_remove", { name: m.name, text: "keep" }, fatto, e => fin.avviso(e))
        else Core.richiesta("mount_save", { name: m.saved ? m.name : "", mount: { name: m.name, type: "phone", address: m.address, path: m.path || "", auto: "login" } }, fatto, e => fin.avviso(e))
    }
    function modificaMount(m) { dialogoMount.apri(m) }
    // formattazione di un rimovibile (vista Dischi, barra laterale)
    function formatta(info) { dialogoFormatta.apri(info) }
    function aggiornaDischi() { if (mostraDischi) dischi.aggiorna() }
    function togliMount(m) {
        conferma(Core.tr("ui.fm_mount_rimuovi"), Core.tr("ui.fm_mount_rimuovi_testo", m.name), Core.tr("ui.fm_mount_rimuovi"), true,
                 () => Core.richiesta("mount_remove", { name: m.name }, () => fin.caricaLuoghi(), e => fin.avviso(e)))
    }
    // applicazione per tipo: file dello stesso tipo
    function appPerTipo(pan, vs) { dialogoApp.apri(pan, vs) }
    // apri con: le app compatibili secondo xdg (anche per tipo padre e jolly)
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
                const voci = [{ title: Core.tr("ui.fm_apri_con_titolo", v.mime), separatore: true }]
                for (const a of d.candidate) {
                    const id = a.id
                    voci.push({ text: a.name + (d.current && (id === d.current || id === d.current + ".desktop") ? "  ★" : ""), icon: a.icon,
                        azione: () => {
                            if (fin.ricordaApp) Quickshell.execDetached([Core.ctl, "default-set", v.mime, id])
                            fin.ricordaApp = false
                            Core.richiesta("open", { place: pan.luogo, path: v.path, name: id }, null, e => fin.avviso(e))
                        } })
                }
                if (d.candidate.length === 0) voci.push({ text: Core.tr("ui.fm_nessuna_app"), disattivo: true })
                voci.push({ separatore: true })
                voci.push({ text: Core.tr("ui.fm_app_altra"), azione: () => fin.appPerTipo(pan, [v]) })
                voci.push({ text: Core.tr("ui.fm_ricorda_app"), spunta: true, resta: true,
                            active: () => fin.ricordaApp, azione: () => fin.ricordaApp = !fin.ricordaApp })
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
        if (ctrl && e.key === Qt.Key_K) { vaiA.apri(mete()); return true }
        if (ctrl && e.key === Qt.Key_F) { campoCerca.forceActiveFocus(); campoCerca.selectAll(); return true }
        if (ctrl && e.key === Qt.Key_Q) { Qt.quit(); return true }
        if (ctrl && e.key === Qt.Key_W) { Qt.quit(); return true }
        if (e.key === Qt.Key_F3) { fin.alternaAnteprima(); return true }
        if (e.key === Qt.Key_F9) { alternaLaterale(); return true }
        if (e.key === Qt.Key_Escape && lateraleSopra) { lateraleSopra = false; return true }
        if (ctrl && e.key === Qt.Key_U) { Core.salvaConfig("file.dual", doppio ? "false" : "true"); return true }
        if (ctrl && e.key === Qt.Key_1) { Core.salvaConfig("file.view", "icons"); return true }
        if (ctrl && e.key === Qt.Key_2) { Core.salvaConfig("file.view", "list"); return true }
        if (ctrl && e.key === Qt.Key_3) { Core.salvaConfig("file.view", "compact"); return true }
        if (ctrl && e.key === Qt.Key_4) { Core.salvaConfig("file.view", "columns"); return true }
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
    // Vai a… (Ctrl+K): luoghi, segnalibri, volumi, dischi, host, montaggi e le
    // cartelle visitate di recente
    function mete() {
        const r = []
        const g = laterale.gruppi
        const tipi = { place: "ui.fm_luoghi", bookmark: "ui.fm_segnalibri", volume: "ui.fm_volumi", disks: "ui.fm_dispositivi", net: "ui.fm_host" }
        for (const gr of g)
            for (const v of gr.entries)
                r.push({ tipo: Core.tr(tipi[gr.type] || gr.title), testo: laterale.nome(v, gr.type) + (v.path && gr.type !== "place" ? "  " + v.path : ""),
                         azione: () => laterale.apri(v, gr.type, false) })
        const visti = {}
        for (const t of attivo.indietro.slice().reverse()) {
            const k = t.place + ":" + t.path
            if (visti[k] || !t.path) continue
            visti[k] = true
            r.push({ tipo: Core.tr("ui.fm_recenti_vai"), testo: (t.place ? t.place + ":" : "") + t.path, azione: () => { fin.mostraDischi = false; attivo.vai(t.place, t.path) } })
        }
        return r
    }
    function zoom(d) {
        const misure = [16, 24, 32, 48, 64, 96, 128]
        const i = misure.indexOf(Number(Core.opz("icons")))
        const n = misure[Math.max(0, Math.min(misure.length - 1, (i < 0 ? 2 : i) + d))]
        Core.salvaConfig("file.icons", String(n))
    }

    // pulsante piccolo della barra: un'icona (file/icone) con il suo
    // suggerimento, o un testo breve
    // anteprima: il pannello a destra; nella vista a colonne è già l'ultima colonna
    readonly property bool vistaColonne: attivo ? attivo.aColonne : Core.opz("view") === "columns"
    readonly property bool anteprimaVisibile: Core.opzSi("preview") && !vistaColonne
    function alternaAnteprima() {
        if (vistaColonne) { avviso(Core.tr("ui.fm_anteprima_colonne")); return }
        Core.salvaConfig("file.preview", Core.opzSi("preview") ? "false" : "true")
    }

    component Tasto: Pulsante {
        id: tasto
        property string icona: ""
        property string suggerimento: ""
        implicitHeight: Core.alto(30)
        dimensione: 11
        implicitWidth: icona ? 38 : Math.max(32, metrica.advanceWidth + 28)
        TextMetrics { id: metrica; font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles"); font.bold: true; text: tasto.testo }
        // attivo: fondo scuro sotto l'icona neon, che resta leggibile
        Smussato {
            visible: tasto.icona !== "" && tasto.accento
            anchors.centerIn: parent
            width: 26; height: Core.alto(24)
            smusso: 5
            riempimento: Core.c.background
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
        suggerito = { el: el, text: testo }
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
            testoFumetto.text = fin.suggerito.text
            fumetto.x = Math.max(6, Math.min(fin.width - fumetto.width - 6, p.x + fin.suggerito.el.width / 2 - fumetto.width / 2))
            fumetto.y = p.y + fin.suggerito.el.height + 6
            fumetto.visible = true
        }
    }

    // ============================================================ barra in alto
    Rectangle {
        id: barra
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: Core.alto(46)
        color: Core.c.surface
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Core.alfa(Core.c.accent, 0.35) }
        Item {
            anchors { left: parent.left; leftMargin: 8; right: destra.left; rightMargin: 8; top: parent.top; bottom: parent.bottom }
            id: sinistra
            // quanti pulsanti ci stanno: gli altri passano nel menu «…»
            readonly property var bottoni: [tLat, tVista, tNuova, tastoOrdine, tAnteprima, tNascosti, tDischi, tDoppio]
            readonly property int posti: Math.floor((width + riga.spacing) / (38 + riga.spacing))
            readonly property var fuori: posti >= bottoni.length ? [] : bottoni.slice(Math.max(0, posti - 1))
            clip: true
            Row {
                id: riga
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                Tasto { id: tLat; visible: sinistra.fuori.indexOf(tLat) < 0; icona: "sidebar"; accento: laterale.visible; suggerimento: Core.tr("ui.fm_opz_laterale"); onPremuto: fin.alternaLaterale() }
                Tasto { id: tNuova; visible: sinistra.fuori.indexOf(tNuova) < 0; icona: "new-folder"; suggerimento: Core.tr("ui.fm_sugg_nuova_cartella"); onPremuto: fin.attivo.nuovaCartella() }
                Tasto { id: tDoppio; visible: sinistra.fuori.indexOf(tDoppio) < 0; icona: "double"; accento: fin.doppio; suggerimento: Core.tr("ui.fm_sugg_doppio"); onPremuto: Core.salvaConfig("file.dual", fin.doppio ? "false" : "true") }
                Tasto {
                    id: tVista
                    visible: sinistra.fuori.indexOf(tVista) < 0
                    icona: "vista-" + Core.opz("view")
                    suggerimento: Core.tr("ui.fm_sugg_vista", Core.tr("ui.fm_vista_" + Core.opz("view")))
                    onPremuto: {
                        const l = ["list", "columns", "icons", "compact"]
                        Core.salvaConfig("file.view", l[(l.indexOf(Core.opz("view")) + 1) % l.length])
                    }
                }
                Tasto {
                    id: tastoOrdine
                    visible: sinistra.fuori.indexOf(tastoOrdine) < 0
                    icona: "sort"
                    suggerimento: Core.tr("ui.fm_sugg_ordine", Core.tr("ui.fm_ord_" + Core.opz("order")),
                                          Core.tr(Core.opzSi("descending") ? "ui.fm_decrescente" : "ui.fm_crescente"))
                    onPremuto: fin.menuOrdine(tastoOrdine)
                }
                Tasto { id: tDischi; visible: sinistra.fuori.indexOf(tDischi) < 0; icona: "disks"; accento: fin.mostraDischi; suggerimento: Core.tr("ui.fm_sugg_dischi"); onPremuto: fin.mostraDischi = !fin.mostraDischi }
                Tasto { id: tNascosti; visible: sinistra.fuori.indexOf(tNascosti) < 0; icona: "hidden"; accento: Core.opzSi("hidden"); suggerimento: Core.tr("ui.fm_sugg_nascosti"); onPremuto: Core.salvaConfig("file.hidden", Core.opzSi("hidden") ? "false" : "true") }
                // nella vista a colonne l'anteprima è già l'ultima colonna: il pannello
                // separato non si accende una seconda volta
                Tasto {
                    id: tAnteprima
                    visible: sinistra.fuori.indexOf(tAnteprima) < 0
                    icona: "preview"
                    accento: fin.anteprimaVisibile
                    opacity: fin.vistaColonne ? 0.4 : 1
                    suggerimento: Core.tr(fin.vistaColonne ? "ui.fm_sugg_anteprima_colonne" : "ui.fm_sugg_anteprima")
                    onPremuto: fin.alternaAnteprima()
                }
                Tasto {
                    id: tAltro
                    visible: sinistra.fuori.length > 0
                    testo: "…"
                    implicitWidth: 38
                    onPremuto: fin.menuSotto(sinistra.fuori.map(b => ({
                        text: b.suggerimento, active: () => b.accento,
                        spunta: [tAnteprima, tNascosti, tDischi, tDoppio].indexOf(b) >= 0,
                        // l'ordine apre a sua volta un menu, sotto lo stesso pulsante
                        azione: () => b === tastoOrdine ? Qt.callLater(fin.menuOrdine, tAltro) : b.premuto()
                    })), tAltro)
                }
            }
        }
        Row {
            id: destra
            anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
            spacing: 6
            Smussato {
                width: Math.max(fin.stretta ? 96 : 150, Math.min(280, barra.width * 0.28)); height: Core.alto(30); smusso: 6
                riempimento: Core.c.background
                linea: campoCerca.activeFocus ? Core.c.accent : Core.c.inactive_line
                TextInput {
                    id: campoCerca
                    Keys.onPressed: e => { if (e.key === Qt.Key_K && (e.modifiers & Qt.ControlModifier)) { Core.apriVaiA(); e.accepted = true } }
                    anchors { fill: parent; leftMargin: 10; rightMargin: 26 }
                    verticalAlignment: TextInput.AlignVCenter
                    color: Core.c.text
                    selectionColor: Core.alfa(Core.c.accent, 0.4)
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                    selectByMouse: true
                    clip: true
                    Text {
                        visible: !parent.text && !parent.activeFocus
                        anchors.verticalCenter: parent.verticalCenter
                        text: Core.tr(Core.indiceAttivo ? "ui.fm_cerca_indice" : "ui.fm_cerca_qui")
                        color: Core.c.dim_text
                        font: parent.font
                    }
                    Keys.onReturnPressed: { fin.attivo.cerca(text); fin.attivo.forceActiveFocus() }
                    Keys.onEnterPressed: { fin.attivo.cerca(text); fin.attivo.forceActiveFocus() }
                    Keys.onEscapePressed: { text = ""; fin.attivo.esciRicerca(); fin.attivo.forceActiveFocus() }
                }
                Text {
                    anchors { right: parent.right; rightMargin: 9; verticalCenter: parent.verticalCenter }
                    text: fin.attivo.inRicerca ? "✕" : "⌕"
                    color: Core.c.accent
                    font.pixelSize: Core.px(13, "titles")
                    MouseArea {
                        anchors { fill: parent; margins: -6 }
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { if (fin.attivo.inRicerca) { campoCerca.text = ""; fin.attivo.esciRicerca() } else fin.attivo.cerca(campoCerca.text) }
                    }
                }
            }
            Tasto { icona: "options"; suggerimento: Core.tr("ui.fm_opzioni"); onPremuto: opzioni.aperto = true }
        }
    }

    // ============================================================ corpo
    Item {
        id: corpo
        anchors { left: parent.left; right: parent.right; top: barra.bottom; bottom: coda.top; margins: 6 }

        Laterale {
            id: laterale
            visible: fin.stretta ? fin.lateraleSopra : Core.opzSi("sidebar")
            width: 200
            z: fin.stretta ? 8 : 0
            anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
            finestra: fin
        }
        // un clic fuori chiude la barra laterale aperta sopra i file
        Rectangle {
            visible: fin.lateraleSopra
            z: 7
            anchors { fill: parent; margins: -6 }
            color: Core.alfa(Core.c.background, 0.6)
            MouseArea { anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.AllButtons; onPressed: fin.lateraleSopra = false; onWheel: w => w.accepted = true }
        }
        Item {
            id: pannelli
            readonly property bool accanto: laterale.visible && !fin.stretta
            anchors { left: parent.left; leftMargin: accanto ? laterale.width + 6 : 0; top: parent.top; bottom: parent.bottom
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
            visible: fin.anteprimaVisibile
            // larghezza: trascinando il bordo sinistro ([file] preview_width)
            readonly property int salvata: Number(Core.opz("preview_width")) || 0
            property int trascinata: 0
            readonly property real massima: Math.max(160, corpo.width * 0.7)
            width: !visible ? 0 : Math.max(160, Math.min(massima,
                     trascinata > 0 ? trascinata : salvata > 0 ? salvata : Math.min(360, corpo.width * 0.3)))
            anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
            pannello: fin.attivo
        }
        // maniglia tra pannelli e anteprima
        MouseArea {
            visible: anteprima.visible
            z: 6
            // tutta la fessura tra pannelli e anteprima, più un margine
            width: 12
            x: anteprima.x - 9
            anchors { top: parent.top; bottom: parent.bottom }
            cursorShape: Qt.SizeHorCursor
            hoverEnabled: true
            preventStealing: true
            property real inizioX: 0
            property real inizioL: 0
            onPressed: m => { inizioX = mapToItem(corpo, m.x, 0).x; inizioL = anteprima.width }
            onPositionChanged: m => {
                if (!pressed) return
                const x = mapToItem(corpo, m.x, 0).x
                anteprima.trascinata = Math.round(Math.max(160, Math.min(anteprima.massima, inizioL + inizioX - x)))
            }
            onReleased: {
                if (anteprima.trascinata > 0) Core.salvaConfig("file.preview_width", String(anteprima.trascinata))
            }
            onDoubleClicked: { anteprima.trascinata = 0; Core.salvaConfig("file.preview_width", "") }
            Rectangle {
                anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; bottom: parent.bottom }
                width: 2
                color: parent.pressed || parent.containsMouse ? Core.c.accent : "transparent"
            }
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
        height: Core.alto(26)
        color: Core.c.surface
        Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: Core.c.inactive_line }
        readonly property var pan: fin.attivo
        readonly property var scelte: pan.selezionate()
        readonly property real pesoScelte: scelte.reduce((s, v) => s + (v.dir ? 0 : v.size), 0)
        Text {
            anchors { left: parent.left; leftMargin: 10; right: libero.visible ? libero.left : parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
            elide: Text.ElideRight
            text: {
                const p = stato.pan
                let t = Core.trN("ui.fm_n_elementi", p.elenco.length)
                if (stato.scelte.length === 1) t += "  ·  " + stato.scelte[0].name + (stato.scelte[0].dir ? "" : "  " + Core.misura(stato.scelte[0].size))
                    + (stato.scelte[0].destination ? "  → " + stato.scelte[0].destination : "")
                else if (stato.scelte.length > 1) t += "  ·  " + Core.trN("ui.fm_n_selezionati", stato.scelte.length) + (stato.pesoScelte ? "  " + Core.misura(stato.pesoScelte) : "")
                if (!p.scrivibile) t += "  ·  " + Core.tr("ui.fm_sola_lettura")
                if (Core.appunti) t += "  ·  " + Core.tr(Core.appunti.op === "taglia" ? "ui.fm_appunti_taglia" : "ui.fm_appunti_copia", Core.appunti.paths.length)
                return t
            }
            color: Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
        Text {
            id: libero
            anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
            property string testo: ""
            text: testo
            // stretta: contano gli elementi scelti
            visible: !fin.stretta || stato.scelte.length === 0
            color: Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
        Timer {
            id: chiediLibero
            interval: 300
            onTriggered: {
                const p = stato.pan
                if (!p.percorso) return
                Core.richiesta("free", { place: p.luogo, path: p.percorso },
                    d => libero.testo = Core.tr("ui.fm_libero", Core.misura(d.free), Core.misura(d.total)),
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
    DialogoUscita { id: uscita; anchors.fill: parent; onChiuso: fin.attivo.forceActiveFocus() }
    Proprieta { id: proprieta_; anchors.fill: parent; finestra: fin; onChiuso: fin.attivo.forceActiveFocus() }
    DialogoMount { id: dialogoMount; anchors.fill: parent; finestra: fin }
    DialogoFormatta { id: dialogoFormatta; anchors.fill: parent; finestra: fin }
    DialogoApp { id: dialogoApp; anchors.fill: parent; finestra: fin }
    DialogoArchivio { id: dialogoArchivio; anchors.fill: parent; finestra: fin }
    DialogoPgp { id: dialogoPgp; anchors.fill: parent; finestra: fin }
    OpzioniVista { id: opzioni; anchors.fill: parent; finestra: fin; onApertoChanged: if (!aperto) fin.attivo.forceActiveFocus() }
    VaiA { id: vaiA; onChiuso: fin.attivo.forceActiveFocus() }
    Connections { target: Core; function onVaiAChiesto() { if (!vaiA.visible) vaiA.apri(fin.mete()) } }

    // il fumetto dei suggerimenti, sopra tutto
    Rectangle {
        id: fumetto
        visible: false
        z: 1000
        width: testoFumetto.implicitWidth + 18; height: Core.alto(26)
        color: Core.c.background
        border.width: 1; border.color: Core.c.accent
        Text {
            id: testoFumetto
            anchors.centerIn: parent
            color: Core.c.text
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        }
    }
}
