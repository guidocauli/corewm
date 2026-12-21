// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il selettore comune di file e cartelle di Core:WM e delle sue app (e,
// attraverso il portale, delle altre app della sessione).
//   apri(cartella, titolo, fatto, filtroNomi)    un file da aprire
//   apriCartella(cartella, titolo, fatto)        una cartella
//   apriSalva(cartella, nome, titolo, fatto)     dove salvare un file
//   multipli: true sceglie più file (Ctrl+clic, Maiusc+clic); fatto riceve
//             allora un array
//   tipi:     [{ nome, modelli: ["*.png", …] }] i tipi di file da mostrare
// A sinistra i luoghi (home, cartelle dell'utente, segnalibri GTK, dischi
// montati, radice); in alto il percorso a briciole con indietro e avanti.
// I file si vedono come lista, icone (con le miniature delle immagini) o
// colonne (nome, dimensione, modifica, tipo) ordinabili; vista e ordine
// restano quelli scelti l'ultima volta, in tutte le app
// (~/.local/state/corewm/scelta-file.json).
// Tasti: Invio apre o sceglie, Backspace o Alt+↑ sale, Alt+← Alt+→
// cronologia, Ctrl+H file nascosti, Ctrl+L scrive il percorso, Ctrl+1/2/3
// lista, icone, colonne, Esc chiude.
// incorporato: true per il selettore in una finestra sua (niente velo).
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io

Item {
    id: sf
    anchors.fill: parent
    visible: false
    z: 100
    property string titolo: ""
    // file da evidenziare (es. le chiavi private: senza .pub)
    property var filtro: function (nome) { return true }
    property string selezionato: ""
    property var selezionati: []
    property bool soloCartelle: false
    property bool salva: false
    property bool multipli: false
    property bool incorporato: false
    property var tipi: []
    property int tipo: 0
    property bool nascosti: false
    signal scelto(string percorso)
    signal annullato()
    property var alScelto: null

    readonly property string home: Quickshell.env("HOME") || "/"

    // --- vista e ordine, ricordati fra le aperture e fra le app ----------------
    property string vista: "lista"         // lista, icone, colonne
    property string ordine: "name"         // name, size, time, type
    property bool inverso: false
    readonly property var vistaV: vista === "icone" ? griglia : elenco
    readonly property string dirStato: (Quickshell.env("XDG_STATE_HOME") || (home + "/.local/state")) + "/corewm"
    FileView {
        id: filePref
        path: sf.dirStato + "/scelta-file.json"
        blockLoading: true
        printErrors: false
        onLoaded: {
            try {
                const d = JSON.parse(text())
                if (["lista", "icone", "colonne"].indexOf(d.view) >= 0) sf.vista = d.view
                if (["name", "size", "time", "type"].indexOf(d.sort) >= 0) sf.ordine = d.sort
                sf.inverso = !!d.reversed
            } catch (e) {}
        }
    }
    function cambiaVista(v) {
        if (vista === v) return
        const p = selezionato
        vista = v
        salvaPref()
        // la stessa voce resta corrente nella nuova vista
        Qt.callLater(() => { const i = indiceDi(p); if (i >= 0) vistaV.currentIndex = i; vistaV.forceActiveFocus() })
    }
    function ordina(campo) {
        if (ordine === campo) inverso = !inverso
        else { ordine = campo; inverso = false }
        salvaPref()
    }
    // la cartella di stato può mancare: si scrive dopo il mkdir
    function salvaPref() {
        Quickshell.execDetached(["mkdir", "-p", dirStato])
        scriviPref.restart()
    }
    Timer { id: scriviPref; interval: 300; onTriggered: filePref.setText(JSON.stringify({ view: sf.vista, sort: sf.ordine, reversed: sf.inverso })) }

    // --- icone e dettagli dei file ---------------------------------------------
    property var _icone: ({})
    function icona(nome) {
        if (_icone[nome] !== undefined) return _icone[nome]
        const p = Quickshell.iconPath(nome, true) || Quickshell.iconPath("text-x-generic", true) || ""
        _icone[nome] = p
        return p
    }
    function iconaFile(nome, dir) {
        if (dir) return icona("folder")
        const e = String(nome).toLowerCase().replace(/^.*\./, "")
        return icona(/^(png|jpe?g|gif|webp|bmp|svg|tiff?|ico|avif|heic|xcf|kra)$/.test(e) ? "image-x-generic"
            : /^(mp4|mkv|webm|avi|mov|m4v|mpe?g|ogv)$/.test(e) ? "video-x-generic"
            : /^(mp3|flac|ogg|oga|opus|wav|m4a|aac|wma)$/.test(e) ? "audio-x-generic"
            : /^(zip|tar|gz|tgz|bz2|xz|zst|7z|rar|lz4|lzma|deb|rpm|apk|jar)$/.test(e) ? "package-x-generic"
            : e === "pdf" ? "application-pdf"
            : /^(sh|bash|zsh|py|pl|rb|run|appimage|bin|exe)$/.test(e) ? "application-x-executable"
            : /^(html?|xhtml)$/.test(e) ? "text-html"
            : "text-x-generic")
    }
    // miniatura: solo immagini non enormi (decodifica asincrona, in scala)
    function miniatura(nome, peso) {
        return /\.(png|jpe?g|gif|webp|bmp|svg)$/i.test(nome) && peso < 15 * 1024 * 1024
    }
    function dimensione(b) {
        b = Number(b) || 0
        if (b < 1024) return b + " B"
        const u = ["KB", "MB", "GB", "TB"]
        let i = -1
        do { b /= 1024; i++ } while (b >= 1024 && i < u.length - 1)
        return (b < 10 ? b.toFixed(1) : Math.round(b)) + " " + u[i]
    }
    function tipoFile(nome, dir) {
        if (dir) return Core.tr("ui.file_tipo_cartella")
        const i = String(nome).lastIndexOf(".")
        return i > 0 ? String(nome).slice(i + 1).toLowerCase() : "—"
    }
    function indiceDi(p) {
        for (let i = 0; i < cartelle.count; i++) if (cartelle.get(i, "filePath") === p) return i
        return -1
    }

    function apriCartella(cartella, titolo, fatto) {
        apri(cartella, titolo || Core.tr("ui.file_scegli_cartella"), fatto, null, true)
    }
    function apriSalva(cartella, nome, titolo, fatto) {
        _apri(cartella, titolo || Core.tr("ui.file_salva"), fatto, null, false, true)
        nomeFile.text = nome || ""
        Qt.callLater(() => { nomeFile.forceActiveFocus(); nomeFile.select(0, nomeFile.text.replace(/\.[^.]*$/, "").length || nomeFile.text.length) })
    }
    function apri(cartella, titolo, fatto, filtroNomi, cartelle_) {
        _apri(cartella, titolo, fatto, filtroNomi, cartelle_, false)
    }
    function _apri(cartella, titolo, fatto, filtroNomi, cartelle_, salva_) {
        soloCartelle = !!cartelle_
        salva = !!salva_
        alScelto = fatto || null
        if (filtroNomi) filtro = filtroNomi
        sf.titolo = titolo || ""
        cron.svuota()
        filePref.reload()
        tipo = 0
        nomeFile.text = ""
        vai(cartella || home)
        visible = true
        Qt.callLater(() => sf.vistaV.forceActiveFocus())
    }
    function chiudi() {
        visible = false
        annullato()
    }
    function espandi(c) {
        c = String(c || "")
        return c === "~" ? home : c.indexOf("~/") === 0 ? home + c.slice(1) : c
    }
    function vai(c) {
        if (!c) return
        c = espandi(c).replace(/(.)\/+$/, "$1")
        cartelle.folder = "file://" + c
        percorso.text = c
        selezionato = ""
        selezionati = []
        cron.segna(c)
    }
    function su() {
        const p = aperta.replace(/\/[^\/]+\/?$/, "")
        vai(p === "" ? "/" : p)
    }
    // la cartella aperta (senza file://)
    readonly property string aperta: decodeURIComponent(String(cartelle.folder).replace(/^file:\/\//, ""))
    function abbrevia(p) { return p.indexOf(home + "/") === 0 ? "~" + p.slice(home.length) : p }

    // il percorso a pezzi: ~ per la home
    readonly property var pezzi: {
        const a = aperta
        if (a === home) return [{ t: "~", p: home }]
        if (a.indexOf(home + "/") === 0) {
            const r = [{ t: "~", p: home }]
            let q = home
            for (const x of a.slice(home.length + 1).split("/")) { q += "/" + x; r.push({ t: x, p: q }) }
            return r
        }
        const r = [{ t: "/", p: "/" }]
        let q = ""
        for (const x of a.split("/").filter(x => x)) { q += "/" + x; r.push({ t: x, p: q }) }
        return r
    }

    function conferma() {
        if (soloCartelle) {
            const t = percorso.text.trim().replace(/(.)\/+$/, "$1")
            _fine([t ? espandi(t) : aperta])
            return
        }
        if (salva) {
            const n = nomeFile.text.trim()
            if (!n) { nomeFile.forceActiveFocus(); return }
            const p = n.indexOf("/") === 0 || n.indexOf("~") === 0 ? espandi(n) : aperta.replace(/\/$/, "") + "/" + n
            _fine([p])
            return
        }
        const l = multipli && selezionati.length > 0 ? selezionati : (selezionato ? [selezionato] : [])
        if (l.length === 0) return
        _fine(l)
    }
    function _fine(l) {
        visible = false
        const r = l.map(abbrevia)
        scelto(r[0])
        if (alScelto) alScelto(multipli && !salva && !soloCartelle ? r : r[0])
    }
    function clic(voce, mod) {
        if (voce.fileIsDir) { vai(voce.filePath); return }
        if (salva) { nomeFile.text = voce.fileName; return }
        if (multipli && (mod & Qt.ControlModifier)) {
            const i = selezionati.indexOf(voce.filePath)
            selezionati = i >= 0 ? selezionati.filter(x => x !== voce.filePath) : selezionati.concat([voce.filePath])
        } else if (multipli && (mod & Qt.ShiftModifier) && selezionato) {
            const a = indiceDi(selezionato), b = voce.index
            const s = []
            for (let i = Math.min(a, b); i <= Math.max(a, b); i++) if (!cartelle.isFolder(i)) s.push(cartelle.get(i, "filePath"))
            selezionati = s
        } else {
            selezionati = [voce.filePath]
        }
        selezionato = voce.filePath
        percorso.text = voce.filePath
    }

    // doppio clic su una voce: una cartella si apre, un file si sceglie
    function doppioClic(voce) {
        if (voce.fileIsDir) return
        selezionato = voce.filePath
        if (!multipli || selezionati.length <= 1) selezionati = [voce.filePath]
        if (salva) nomeFile.text = voce.fileName
        conferma()
    }
    function invio(i) {
        if (i < 0) { conferma(); return }
        const p = cartelle.get(i, "filePath")
        if (cartelle.isFolder(i)) vai(p)
        else if (salva) { nomeFile.text = cartelle.get(i, "fileName"); conferma() }
        else { selezionato = p; if (selezionati.indexOf(p) < 0) selezionati = [p]; conferma() }
    }
    // i tasti della lista, delle colonne e delle icone
    function tasto(e, v) {
        const ctrl = e.modifiers & Qt.ControlModifier, alt = e.modifiers & Qt.AltModifier
        if (e.key === Qt.Key_Backspace || (e.key === Qt.Key_Up && alt)) { su(); e.accepted = true }
        else if (e.key === Qt.Key_Left && alt) { cron.indietro(); e.accepted = true }
        else if (e.key === Qt.Key_Right && alt) { cron.avanti(); e.accepted = true }
        else if (e.key === Qt.Key_H && ctrl) { nascosti = !nascosti; e.accepted = true }
        else if (e.key === Qt.Key_L && ctrl) { percorso.forceActiveFocus(); percorso.selectAll(); e.accepted = true }
        else if (ctrl && e.key >= Qt.Key_1 && e.key <= Qt.Key_3) { cambiaVista(["lista", "icone", "colonne"][e.key - Qt.Key_1]); e.accepted = true }
        else if (e.key === Qt.Key_A && ctrl && multipli) {
            const l = []
            for (let i = 0; i < cartelle.count; i++) if (!cartelle.isFolder(i)) l.push(cartelle.get(i, "filePath"))
            selezionati = l
            e.accepted = true
        } else if (e.text && e.text.length === 1 && e.text > " " && !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier))) {
            // la prima voce che comincia con la lettera
            const t = e.text.toLowerCase()
            for (let k = 1; k <= cartelle.count; k++) {
                const i = (v.currentIndex + k) % cartelle.count
                if (String(cartelle.get(i, "fileName")).toLowerCase().indexOf(t) === 0) { v.currentIndex = i; break }
            }
            e.accepted = true
        }
    }

    Cronologia {
        id: cron
        onVai: l => {
            cartelle.folder = "file://" + l
            percorso.text = l
            sf.selezionato = ""
            sf.selezionati = []
        }
    }

    // --- luoghi: home, cartelle dell'utente, segnalibri, dischi -------------
    // (corewmctl places, a ogni apertura: i dischi vanno e vengono)
    property var luoghiDati: [{ name: "", path: home, group: "" }, { name: "/", path: "/", group: "system" }]
    Process {
        id: procLuoghi
        command: [Core.ctl, "--json", "places"]
        stdout: StdioCollector {
            onStreamFinished: { try { const l = JSON.parse(text); if (Array.isArray(l) && l.length) sf.luoghiDati = l } catch (e) {} }
        }
    }
    onVisibleChanged: if (visible) { procLuoghi.running = false; procLuoghi.running = true }
    readonly property var gruppi: ({ bookmarks: "ui.file_luogo_segnalibri", drives: "ui.file_luogo_dischi", system: "ui.file_luogo_sistema" })
    readonly property var luoghi: luoghiDati.map(x => ({
        t: x.path === home ? Core.tr("ui.file_luogo_home") : x.path === "/" ? Core.tr("ui.file_luogo_radice") : x.name,
        p: x.path,
        g: x.group ? Core.tr(gruppi[x.group] || x.group) : ""
    }))
    // stretto: i luoghi si nascondono (si passa per il percorso)
    readonly property bool largo: riquadro.width >= 620

    // velo: un clic fuori chiude
    Rectangle { visible: !sf.incorporato; anchors.fill: parent; color: Core.alfa(Core.c.background, 0.8) }
    MouseArea { visible: !sf.incorporato; anchors.fill: parent; onClicked: sf.chiudi() }

    FolderListModel {
        id: cartelle
        showHidden: sf.nascosti
        showDirsFirst: true
        showDotAndDotDot: false
        sortField: sf.ordine === "size" ? FolderListModel.Size : sf.ordine === "time" ? FolderListModel.Time
                 : sf.ordine === "type" ? FolderListModel.Type : FolderListModel.Name
        // dimensione e data partono dal più grande e dal più recente
        sortReversed: sf.inverso
        showFiles: !sf.soloCartelle
        sortCaseSensitive: false
        nameFilters: sf.tipi.length > 0 && sf.tipo < sf.tipi.length ? sf.tipi[sf.tipo].modelli : []
    }

    Smussato {
        id: riquadro
        width: sf.incorporato ? sf.width : Math.min(860, sf.width - 40)
        height: sf.incorporato ? sf.height : Math.min(560, sf.height - 40)
        anchors.centerIn: parent
        riempimento: Core.c.background
        linea: sf.incorporato ? "transparent" : Core.c.accent
        MouseArea { anchors.fill: parent }

        Etichetta {
            visible: !sf.incorporato
            x: 1; y: 1; taglio: Core.forme.bevel
            testo: sf.titolo || Core.tr(sf.soloCartelle ? "ui.file_scegli_cartella" : sf.salva ? "ui.file_salva" : "ui.file_scegli")
        }

        // i luoghi
        ListView {
            id: luoghiV
            visible: sf.largo
            x: 12; y: sf.incorporato ? 12 : 40
            width: sf.largo ? 170 : 0
            height: parent.height - y - 12
            clip: true
            model: sf.luoghi
            boundsBehavior: Flickable.StopAtBounds
            delegate: Column {
              id: luogoC
              required property var modelData
              required property int index
              width: luoghiV.width
              // il titolo del gruppo prima della sua prima voce
              Text {
                visible: luogoC.modelData.g !== "" && (luogoC.index === 0 || sf.luoghi[luogoC.index - 1].g !== luogoC.modelData.g)
                height: visible ? 24 : 0
                verticalAlignment: Text.AlignBottom
                text: luogoC.modelData.g
                color: Core.c.dim_text
                font.family: Core.fontMono; font.pixelSize: 10
              }
              Rectangle {
                id: luogo
                readonly property var modelData: luogoC.modelData
                width: luoghiV.width
                height: 26
                readonly property bool qui: sf.aperta === modelData.p
                color: qui ? Core.alfa(Core.c.accent, 0.2) : (lma.containsMouse ? Core.alfa(Core.c.accent, 0.08) : "transparent")
                Text {
                    x: 8; width: parent.width - 12
                    anchors.verticalCenter: parent.verticalCenter
                    text: luogo.modelData.t
                    elide: Text.ElideMiddle
                    color: luogo.qui ? Core.c.accent : Core.c.text
                    font.family: Core.fontMono; font.pixelSize: 12
                }
                MouseArea { id: lma; anchors.fill: parent; hoverEnabled: true; onClicked: sf.vai(luogo.modelData.p) }
              }
            }
        }

        Column {
            x: sf.largo ? luoghiV.x + luoghiV.width + 12 : 12
            y: luoghiV.y
            width: parent.width - x - 12
            height: parent.height - y - 12
            spacing: 8

            // briciole, su, nascosti
            Item {
                width: parent.width; height: 30
                Briciole {
                    anchors { left: parent.left; right: azioniSu.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    height: 30
                    cronologia: cron
                    voci: sf.pezzi.map(x => x.t)
                    onScelto: i => sf.vai(sf.pezzi[i].p)
                }
                Row {
                    id: azioniSu
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: 6
                    Pulsante { implicitWidth: 36; height: 30; dimensione: 13; testo: "↑"; onPremuto: sf.su() }
                    Pulsante {
                        implicitWidth: 44; height: 30; dimensione: 12; testo: ".*"
                        accento: sf.nascosti
                        onPremuto: sf.nascosti = !sf.nascosti
                    }
                }
            }
            // percorso scritto, vista e ordine
            Item {
              width: parent.width; height: 32
              Smussato {
                anchors { left: parent.left; right: controlliVista.left; rightMargin: 8 }
                height: 32; smusso: 7
                riempimento: Core.c.surface
                linea: percorso.activeFocus ? Core.c.accent : Core.c.inactive_line
                TextInput {
                    id: percorso
                    selectionColor: Core.alfa(Core.c.accent, 0.4)
                    selectedTextColor: Core.c.text
                    anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                    verticalAlignment: TextInput.AlignVCenter
                    color: Core.c.text
                    font.family: Core.fontMono; font.pixelSize: 12
                    clip: true
                    selectByMouse: true
                    // una cartella: ci si va; un file: lo si sceglie (scegliendo
                    // una cartella, Invio la sceglie)
                    Keys.onReturnPressed: {
                        const t = sf.espandi(text.trim())
                        if (sf.soloCartelle) sf.conferma()
                        else if (/\/$/.test(t)) sf.vai(t)
                        else if (sf.salva) { const i = t.lastIndexOf("/"); if (i > 0) { sf.vai(t.slice(0, i)); nomeFile.text = t.slice(i + 1) } else nomeFile.text = t; sf.conferma() }
                        else { sf.selezionato = t; sf.selezionati = [t]; sf.conferma() }
                    }
                    Keys.onEscapePressed: sf.vistaV.forceActiveFocus()
                }
            }
              Row {
                id: controlliVista
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 4
                Repeater {
                    model: [["lista", "ui.file_vista_lista"], ["icone", "ui.file_vista_icone"], ["colonne", "ui.file_vista_colonne"]]
                    Pulsante {
                        id: pv
                        required property var modelData
                        implicitWidth: 34; height: 30; dimensione: 13
                        testo: ""
                        accento: sf.vista === modelData[0]
                        contorno: sf.vista !== modelData[0]
                        onPremuto: sf.cambiaVista(modelData[0])
                        Accessible.name: Core.tr(modelData[1])
                        // il disegno della vista: righe, quadretti, righe a colonne
                        Item {
                            anchors.centerIn: parent
                            width: 14; height: 12
                            readonly property color tinta: pv.accento ? Core.c.background : Core.c.accent
                            Repeater {
                                model: pv.modelData[0] === "icone" ? 4 : pv.modelData[0] === "colonne" ? 6 : 3
                                Rectangle {
                                    required property int index
                                    readonly property string v: pv.modelData[0]
                                    color: parent.tinta
                                    x: v === "icone" ? (index % 2) * 8 : v === "colonne" ? (index % 2) * 9 : 0
                                    y: v === "icone" ? Math.floor(index / 2) * 7 : v === "colonne" ? Math.floor(index / 2) * 5 : index * 5
                                    width: v === "icone" ? 6 : v === "colonne" ? (index % 2 ? 5 : 7) : 14
                                    height: v === "icone" ? 5 : 2
                                }
                            }
                        }
                    }
                }
                // ordine (nelle colonne anche dalle intestazioni)
                Tendina {
                    visible: sf.largo
                    width: 140; height: 30
                    voci: [["name", "ui.file_col_nome"], ["size", "ui.file_col_dimensione"], ["time", "ui.file_col_modifica"], ["type", "ui.file_col_tipo"]]
                        .map(x => ({ id: x[0], text: Core.tr(x[1]) }))
                    valore: sf.ordine
                    onScelto: v => { if (v !== sf.ordine) sf.ordina(v) }
                }
                Pulsante {
                    implicitWidth: 30; height: 30; dimensione: 12; contorno: true
                    testo: sf.inverso ? "↑" : "↓"
                    onPremuto: { sf.inverso = !sf.inverso; sf.salvaPref() }
                }
              }
            }
            Smussato {
                id: riquadroFile
                width: parent.width
                height: parent.height - 30 - 32 - 34 - (sf.salva || sf.tipi.length > 1 ? 42 : 0) - 8 * (sf.salva || sf.tipi.length > 1 ? 4 : 3)
                smusso: 6
                riempimento: Core.c.surface
                linea: Core.c.inactive_line

                // intestazioni delle colonne: un clic ordina, un secondo inverte
                readonly property real largNome: Math.max(140, width - 12 - largDim - largData - largTipo)
                readonly property real largDim: 110
                readonly property real largData: sf.largo ? 140 : 0
                readonly property real largTipo: width > 520 ? 80 : 0
                Row {
                    id: intest
                    visible: sf.vista === "colonne"
                    x: 6; y: 6
                    height: visible ? 24 : 0
                    Repeater {
                        model: [["name", "ui.file_col_nome", riquadroFile.largNome], ["size", "ui.file_col_dimensione", riquadroFile.largDim],
                                ["time", "ui.file_col_modifica", riquadroFile.largData], ["type", "ui.file_col_tipo", riquadroFile.largTipo]]
                        Item {
                            required property var modelData
                            visible: modelData[2] > 0
                            width: modelData[2]; height: 24
                            readonly property bool attiva: sf.ordine === modelData[0]
                            Text {
                                x: 8; anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 12; elide: Text.ElideRight
                                horizontalAlignment: parent.modelData[0] === "size" ? Text.AlignRight : Text.AlignLeft
                                text: Core.tr(parent.modelData[1]).toUpperCase() + (parent.attiva ? (sf.inverso ? "  ↑" : "  ↓") : "")
                                color: parent.attiva ? Core.c.accent : Core.c.dim_text
                                font.family: Core.fontTitoli; font.pixelSize: 10; font.letterSpacing: 1
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: sf.ordina(parent.modelData[0]) }
                        }
                    }
                }

                // --- lista e colonne ----------------------------------------------
                ListView {
                    id: elenco
                    visible: sf.vista !== "icone"
                    anchors { fill: parent; margins: 6; topMargin: 6 + intest.height }
                    clip: true
                    model: visible ? cartelle : null
                    keyNavigationEnabled: true
                    boundsBehavior: Flickable.StopAtBounds
                    delegate: Rectangle {
                        id: voce
                        required property string fileName
                        required property string filePath
                        required property bool fileIsDir
                        required property var fileSize
                        required property var fileModified
                        required property int index
                        readonly property bool buono: !fileIsDir && sf.filtro(fileName)
                        readonly property bool scelta: sf.selezionati.indexOf(filePath) >= 0 || sf.selezionato === filePath
                        readonly property bool colonne: sf.vista === "colonne"
                        width: elenco.width
                        height: 26
                        color: scelta ? Core.alfa(Core.c.accent, 0.25)
                             : (elenco.currentIndex === index && elenco.activeFocus ? Core.alfa(Core.c.accent, 0.12)
                             : (area.containsMouse ? Core.alfa(Core.c.accent, 0.08) : "transparent"))
                        Icona {
                            id: iconaV
                            x: 6; anchors.verticalCenter: parent.verticalCenter
                            lato: 16
                            source: sf.iconaFile(voce.fileName, voce.fileIsDir)
                        }
                        Text {
                            x: 28; anchors.verticalCenter: parent.verticalCenter
                            width: (voce.colonne ? riquadroFile.largNome : parent.width) - 34; elide: Text.ElideMiddle
                            text: voce.fileIsDir ? voce.fileName + "/" : voce.fileName
                            color: voce.fileIsDir ? Core.c.accent : (voce.buono ? Core.c.text : Core.c.dim_text)
                            font.family: Core.fontMono; font.pixelSize: 12
                        }
                        // colonne: dimensione, modifica, tipo
                        Row {
                            visible: voce.colonne
                            x: riquadroFile.largNome
                            height: parent.height
                            Text {
                                width: riquadroFile.largDim - 8; anchors.verticalCenter: parent.verticalCenter
                                horizontalAlignment: Text.AlignRight
                                text: voce.fileIsDir ? "—" : sf.dimensione(voce.fileSize)
                                color: Core.c.dim_text; font.family: Core.fontMono; font.pixelSize: 11
                            }
                            Item { width: 8; height: 1 }
                            Text {
                                visible: riquadroFile.largData > 0
                                width: riquadroFile.largData; anchors.verticalCenter: parent.verticalCenter
                                leftPadding: 8; elide: Text.ElideRight
                                text: Qt.formatDateTime(voce.fileModified, "yyyy-MM-dd hh:mm")
                                color: Core.c.dim_text; font.family: Core.fontMono; font.pixelSize: 11
                            }
                            Text {
                                visible: riquadroFile.largTipo > 0
                                width: riquadroFile.largTipo; anchors.verticalCenter: parent.verticalCenter
                                leftPadding: 8; elide: Text.ElideRight
                                text: sf.tipoFile(voce.fileName, voce.fileIsDir)
                                color: Core.c.dim_text; font.family: Core.fontMono; font.pixelSize: 11
                            }
                        }
                        MouseArea {
                            id: area
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: m => { elenco.currentIndex = voce.index; sf.clic(voce, m.modifiers) }
                            onDoubleClicked: sf.doppioClic(voce)
                        }
                    }
                    Keys.onReturnPressed: sf.invio(currentIndex)
                    Keys.onEnterPressed: sf.invio(currentIndex)
                    Keys.onEscapePressed: sf.chiudi()
                    Keys.onPressed: e => sf.tasto(e, elenco)
                }

                // --- icone (miniature per le immagini) ------------------------------
                GridView {
                    id: griglia
                    visible: sf.vista === "icone"
                    anchors { fill: parent; margins: 6 }
                    clip: true
                    model: visible ? cartelle : null
                    keyNavigationEnabled: true
                    boundsBehavior: Flickable.StopAtBounds
                    // celle larghe almeno 100 px che riempiono la riga
                    cellWidth: Math.floor(width / Math.max(1, Math.floor(width / 100)))
                    cellHeight: 96
                    delegate: Item {
                        id: cella
                        required property string fileName
                        required property string filePath
                        required property bool fileIsDir
                        required property var fileSize
                        required property int index
                        readonly property bool buono: !fileIsDir && sf.filtro(fileName)
                        readonly property bool scelta: sf.selezionati.indexOf(filePath) >= 0 || sf.selezionato === filePath
                        readonly property bool mini: !fileIsDir && sf.miniatura(fileName, fileSize)
                        width: griglia.cellWidth; height: griglia.cellHeight
                        Rectangle {
                            anchors { fill: parent; margins: 2 }
                            color: cella.scelta ? Core.alfa(Core.c.accent, 0.25)
                                 : (griglia.currentIndex === cella.index && griglia.activeFocus ? Core.alfa(Core.c.accent, 0.12)
                                 : (areaC.containsMouse ? Core.alfa(Core.c.accent, 0.08) : "transparent"))
                        }
                        Image {
                            id: mini
                            visible: cella.mini && status === Image.Ready
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 6; width: 52; height: 48
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            cache: true
                            sourceSize: Qt.size(104, 96)
                            source: cella.mini ? "file://" + cella.filePath : ""
                        }
                        Icona {
                            visible: !mini.visible
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 8; lato: 44
                            source: sf.iconaFile(cella.fileName, cella.fileIsDir)
                        }
                        Text {
                            x: 4; y: 58
                            width: parent.width - 8; height: 32
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WrapAnywhere; maximumLineCount: 2; elide: Text.ElideRight
                            text: cella.fileName
                            color: cella.fileIsDir ? Core.c.accent : (cella.buono ? Core.c.text : Core.c.dim_text)
                            font.family: Core.fontMono; font.pixelSize: 11
                        }
                        MouseArea {
                            id: areaC
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: m => { griglia.currentIndex = cella.index; sf.clic(cella, m.modifiers) }
                            onDoubleClicked: sf.doppioClic(cella)
                        }
                    }
                    Keys.onReturnPressed: sf.invio(currentIndex)
                    Keys.onEnterPressed: sf.invio(currentIndex)
                    Keys.onEscapePressed: sf.chiudi()
                    Keys.onPressed: e => sf.tasto(e, griglia)
                }
                Text {
                    anchors.centerIn: parent
                    visible: cartelle.count === 0 && cartelle.status === FolderListModel.Ready
                    text: Core.tr("ui.file_cartella_vuota")
                    color: Core.c.dim_text
                    font.family: Core.fontMono; font.pixelSize: 12
                }
            }
            // nome del file (salva) e tipo di file
            Row {
                visible: sf.salva || sf.tipi.length > 1
                width: parent.width; height: 34
                spacing: 8
                Smussato {
                    visible: sf.salva
                    width: parent.width - (tipoSel.visible ? tipoSel.width + 8 : 0); height: 34; smusso: 7
                    riempimento: Core.c.surface
                    linea: nomeFile.activeFocus ? Core.c.accent : Core.c.inactive_line
                    Text {
                        id: etNome
                        x: 10; anchors.verticalCenter: parent.verticalCenter
                        text: Core.tr("ui.file_nome") + ":"
                        color: Core.c.dim_text
                        font.family: Core.fontMono; font.pixelSize: 12
                    }
                    TextInput {
                        id: nomeFile
                        selectionColor: Core.alfa(Core.c.accent, 0.4)
                        selectedTextColor: Core.c.text
                        anchors { left: etNome.right; leftMargin: 8; right: parent.right; rightMargin: 10; top: parent.top; bottom: parent.bottom }
                        verticalAlignment: TextInput.AlignVCenter
                        color: Core.c.text
                        font.family: Core.fontMono; font.pixelSize: 12
                        clip: true
                        selectByMouse: true
                        Keys.onReturnPressed: sf.conferma()
                        Keys.onEscapePressed: sf.chiudi()
                    }
                }
                Tendina {
                    id: tipoSel
                    visible: sf.tipi.length > 1
                    width: sf.salva ? 220 : parent.width
                    height: 34
                    voci: sf.tipi.map((t, i) => ({ id: String(i), text: t.nome }))
                    valore: String(sf.tipo)
                    onScelto: s => sf.tipo = Number(s)
                }
            }
            Row {
                spacing: 8
                Pulsante {
                    accento: sf.soloCartelle || sf.salva || sf.selezionato !== "" || sf.selezionati.length > 0
                    testo: Core.tr(sf.soloCartelle ? "ui.file_usa_cartella" : sf.salva ? "ui.salva" : "ui.file_scegli_questo")
                    onPremuto: sf.conferma()
                }
                Pulsante { testo: Core.tr("ui.annulla"); onPremuto: sf.chiudi() }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: sf.multipli && sf.selezionati.length > 1
                    text: Core.tr("ui.file_scelti_n", sf.selezionati.length)
                    color: Core.c.dim_text
                    font.family: Core.fontMono; font.pixelSize: 11
                }
            }
        }
    }
}
