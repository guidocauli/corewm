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
// Tasti: Invio apre o sceglie, Backspace o Alt+↑ sale, Alt+← Alt+→
// cronologia, Ctrl+H file nascosti, Ctrl+L scrive il percorso, Esc chiude.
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
        tipo = 0
        nomeFile.text = ""
        vai(cartella || home)
        visible = true
        Qt.callLater(() => elenco.forceActiveFocus())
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
            const a = elenco.indiceDi(selezionato), b = voce.index
            const s = []
            for (let i = Math.min(a, b); i <= Math.max(a, b); i++) if (!cartelle.isFolder(i)) s.push(cartelle.get(i, "filePath"))
            selezionati = s
        } else {
            selezionati = [voce.filePath]
        }
        selezionato = voce.filePath
        percorso.text = voce.filePath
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
            // percorso scritto
            Smussato {
                width: parent.width; height: 32; smusso: 7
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
                    Keys.onEscapePressed: elenco.forceActiveFocus()
                }
            }
            Smussato {
                width: parent.width
                height: parent.height - 30 - 32 - 34 - (sf.salva || sf.tipi.length > 1 ? 42 : 0) - 8 * (sf.salva || sf.tipi.length > 1 ? 4 : 3)
                smusso: 6
                riempimento: Core.c.surface
                linea: Core.c.inactive_line
                ListView {
                    id: elenco
                    anchors { fill: parent; margins: 6 }
                    clip: true
                    model: cartelle
                    keyNavigationEnabled: true
                    boundsBehavior: Flickable.StopAtBounds
                    function indiceDi(p) {
                        for (let i = 0; i < cartelle.count; i++) if (cartelle.get(i, "filePath") === p) return i
                        return -1
                    }
                    delegate: Rectangle {
                        id: voce
                        required property string fileName
                        required property string filePath
                        required property bool fileIsDir
                        required property int index
                        readonly property bool buono: !fileIsDir && sf.filtro(fileName)
                        readonly property bool scelta: sf.selezionati.indexOf(filePath) >= 0 || sf.selezionato === filePath
                        width: elenco.width
                        height: 26
                        color: scelta ? Core.alfa(Core.c.accent, 0.25)
                             : (elenco.currentIndex === index && elenco.activeFocus ? Core.alfa(Core.c.accent, 0.12)
                             : (area.containsMouse ? Core.alfa(Core.c.accent, 0.08) : "transparent"))
                        Text {
                            x: 8; anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 16; elide: Text.ElideMiddle
                            text: (voce.fileIsDir ? "▸ " + voce.fileName + "/" : "   " + voce.fileName)
                            color: voce.fileIsDir ? Core.c.accent : (voce.buono ? Core.c.text : Core.c.dim_text)
                            font.family: Core.fontMono; font.pixelSize: 12
                        }
                        MouseArea {
                            id: area
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: m => { elenco.currentIndex = voce.index; sf.clic(voce, m.modifiers) }
                            onDoubleClicked: if (!voce.fileIsDir) { sf.selezionato = voce.filePath; if (!sf.multipli || sf.selezionati.length <= 1) sf.selezionati = [voce.filePath]; if (sf.salva) nomeFile.text = voce.fileName; sf.conferma() }
                        }
                    }
                    Keys.onReturnPressed: {
                        const i = currentIndex
                        if (i < 0) { sf.conferma(); return }
                        const p = cartelle.get(i, "filePath")
                        if (cartelle.isFolder(i)) sf.vai(p)
                        else if (sf.salva) { nomeFile.text = cartelle.get(i, "fileName"); sf.conferma() }
                        else { sf.selezionato = p; if (sf.selezionati.indexOf(p) < 0) sf.selezionati = [p]; sf.conferma() }
                    }
                    Keys.onEscapePressed: sf.chiudi()
                    Keys.onPressed: e => {
                        if (e.key === Qt.Key_Backspace || (e.key === Qt.Key_Up && (e.modifiers & Qt.AltModifier))) { sf.su(); e.accepted = true }
                        else if (e.key === Qt.Key_Left && (e.modifiers & Qt.AltModifier)) { cron.indietro(); e.accepted = true }
                        else if (e.key === Qt.Key_Right && (e.modifiers & Qt.AltModifier)) { cron.avanti(); e.accepted = true }
                        else if (e.key === Qt.Key_H && (e.modifiers & Qt.ControlModifier)) { sf.nascosti = !sf.nascosti; e.accepted = true }
                        else if (e.key === Qt.Key_L && (e.modifiers & Qt.ControlModifier)) { percorso.forceActiveFocus(); percorso.selectAll(); e.accepted = true }
                        else if (e.key === Qt.Key_A && (e.modifiers & Qt.ControlModifier) && sf.multipli) {
                            const s = []
                            for (let i = 0; i < cartelle.count; i++) if (!cartelle.isFolder(i)) s.push(cartelle.get(i, "filePath"))
                            sf.selezionati = s
                            e.accepted = true
                        } else if (e.text && e.text.length === 1 && e.text > " " && !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier))) {
                            // la prima voce che comincia con la lettera
                            const t = e.text.toLowerCase()
                            for (let k = 1; k <= cartelle.count; k++) {
                                const i = (currentIndex + k) % cartelle.count
                                if (String(cartelle.get(i, "fileName")).toLowerCase().indexOf(t) === 0) { currentIndex = i; break }
                            }
                            e.accepted = true
                        }
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: cartelle.count === 0 && cartelle.status === FolderListModel.Ready
                        text: Core.tr("ui.file_cartella_vuota")
                        color: Core.c.dim_text
                        font.family: Core.fontMono; font.pixelSize: 12
                    }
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
