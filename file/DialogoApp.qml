// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Applicazione per tipo: quale app apre un tipo di file (MIME). Elenco delle
// app compatibili secondo xdg (dichiarano il tipo, associate, jolly come
// image/*, tipi padre come text/plain), a richiesta tutte le altre app, e
// app custom: un comando qualsiasi diventa un .desktop utente
// (corewm-custom-*.desktop). La scelta va in ~/.config/mimeapps.list
// (corewmctl default-set / app-custom).
import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: d
    property bool aperto: false
    property bool daAprire: false  // scelta un'app, apre anche i file (core-open)
    property var finestra
    property var pan: null
    property var voci: []          // file scelti (stesso tipo)
    property string tipo: ""
    property var info: null        // default-get: current, name, comment, parents, candidate, others
    property bool tutte: false     // anche le app che non dichiarano il tipo
    property string scelta: ""     // id .desktop selezionato
    property bool terminale: false
    property string errore: ""
    property string filtro: ""
    visible: aperto
    // la tastiera resta nel dialogo aperto
    Modale { attivo: d.aperto }
    focus: aperto
    z: 58

    function apri(p, vs) {
        pan = p; voci = vs; tipo = vs[0].mime || "application/octet-stream"
        info = null; tutte = false; scelta = ""; errore = ""; terminale = false
        nome.testo = ""; comando.testo = ""; cerca.testo = ""
        aperto = true
        carica()
        // fuoco sull'elenco, non nella ricerca: niente cursore che lampeggia
        // (ogni lampeggio ridisegna la finestra); scrivendo si passa alla ricerca
        Qt.callLater(() => d.forceActiveFocus())
    }
    function chiudi() { aperto = false; info = null; if (finestra) finestra.attivo.forceActiveFocus() }
    onApertoChanged: Core.risincronizza()

    function carica(dopo) {
        proc.dopo = dopo || null
        proc.esegui([Core.ctl, "--json", "default-get", tipo].concat(tutte ? ["--all"] : []))
    }
    onTutteChanged: if (aperto) carica()

    // app senza ".desktop" (come le restituisce default-get in current)
    function senza(id) { return String(id || "").replace(/\.desktop$/, "") }
    function eCorrente(a) { return !!info && info.current !== "" && senza(a.id) === info.current }
    function filtra(l) {
        const f = filtro.trim().toLowerCase()
        return !l ? [] : f === "" ? l : l.filter(a => a.name.toLowerCase().indexOf(f) >= 0 || senza(a.id).toLowerCase().indexOf(f) >= 0
                                                    || (a.exec || "").toLowerCase().indexOf(f) >= 0)
    }
    readonly property var compatibili: filtra(info ? info.candidate : [])
    readonly property var altre: filtra(info && tutte ? (info.others || []) : [])
    readonly property var visibili: compatibili.concat(altre)
    readonly property var app: visibili.find(a => a.id === scelta) || null
    // la ricerca nasconde la selezione: passa alla prima visibile (mai a
    // un'app qualsiasi che nessuno ha cercato)
    onVisibiliChanged: if (aperto && info && !app && visibili.length) scelta = compatibili.length || filtro.trim() !== "" ? visibili[0].id : ""

    function motivo(a) {
        switch (a.reason) {
        case "declared": return Core.tr("ui.fm_app_dichiara")
        case "added": return Core.tr("ui.fm_app_associata")
        case "wildcard": return Core.tr("ui.fm_app_jolly", a.via)
        case "parent": return Core.tr("ui.fm_app_padre", a.via)
        }
        return ""
    }

    // assegna l'app selezionata al tipo (e, con apriFile, apre i file)
    function assegna(apriFile) {
        const a = app
        if (!a) return
        proc.dopo = () => {
            finestra.avviso(Core.tr("ui.fm_app_assegnata", a.name, d.tipo), true)
            if (apriFile) d.apriCon(a)
            d.chiudi()
        }
        proc.esegui([Core.ctl, "--json", "default-set", tipo, senza(a.id)])
    }
    function apriCon(a) {
        for (const v of voci)
            Core.richiesta("open", { place: pan.luogo, path: v.path, name: senza(a.id) }, null, e => finestra.avviso(e))
    }
    function apriUnaVolta() {
        if (!app) return
        apriCon(app)
        chiudi()
    }
    function togliDefault() {
        proc.dopo = () => finestra.avviso(Core.tr("ui.fm_app_tolta_default", d.tipo), true)
        proc.esegui([Core.ctl, "--json", "default-set", tipo])
    }
    function aggiungi() {
        if (comando.testo.trim() === "") { comando.errore = true; return }
        const argv = [Core.ctl, "--json", "app-custom", tipo, comando.testo.trim()]
        if (nome.testo.trim() !== "") argv.push("--name", nome.testo.trim())
        if (terminale) argv.push("--terminal")
        proc.dopo = r => { d.scelta = r.app + ".desktop"; nome.testo = ""; comando.testo = ""; d.terminale = false }
        proc.esegui(argv)
    }
    function togliCustom(a) {
        finestra.conferma(Core.tr("ui.fm_app_togli_custom"), Core.tr("ui.fm_app_togli_custom_testo", a.name, a.exec || ""),
                          Core.tr("ui.fm_app_togli"), true, () => {
            if (d.scelta === a.id) d.scelta = ""
            d.forceActiveFocus()
            proc.esegui([Core.ctl, "--json", "app-custom-remove", senza(a.id)])
        })
    }
    function sposta(n) {
        const l = visibili
        if (l.length === 0) return
        const i = l.findIndex(a => a.id === scelta)
        scelta = l[Math.max(0, Math.min(l.length - 1, i < 0 ? 0 : i + n))].id
    }

    // corewmctl: JSON su stdout, errore su stderr; dopo ogni modifica si
    // ricarica l'elenco
    Process {
        id: proc
        property var dopo: null
        property var risposta: null
        function esegui(argv) { d.errore = ""; running = false; command = argv; running = true }
        stdout: StdioCollector {
            onStreamFinished: {
                let r = null
                try { r = text.trim() ? JSON.parse(text) : null } catch (e) { r = null }
                proc.risposta = r
            }
        }
        stderr: StdioCollector {
            onStreamFinished: if (text.trim()) d.errore = text.trim().replace(/^corewmctl:\s*/, "")
        }
        onExited: code => {
            const r = proc.risposta, f = proc.dopo
            proc.risposta = null; proc.dopo = null
            const argv = proc.command
            if (code !== 0) {
                if (argv.indexOf("app-custom") >= 0) comando.errore = true
                return
            }
            if (argv.indexOf("default-get") >= 0) {
                d.info = r
                if (d.scelta === "" && r) {
                    const c = r.candidate.find(a => d.senza(a.id) === r.current)
                    d.scelta = c ? c.id : (r.candidate.length ? r.candidate[0].id : "")
                }
                // nessuna compatibile per il file da aprire: tutte le altre
                if (d.daAprire && r && r.candidate.length === 0 && !d.tutte) d.tutte = true
                if (f) f(r)
                return
            }
            if (f) f(r)
            if (d.aperto) d.carica()
        }
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.6) }
    // un clic fuori dai campi riporta il fuoco nella finestra (Esc, frecce)
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: w => w.accepted = true; onPressed: d.forceActiveFocus() }
    Keys.onEscapePressed: chiudi()
    // frecce: selezione nell'elenco (risalgono anche dal campo di ricerca)
    Keys.onUpPressed: sposta(-1)
    Keys.onDownPressed: sposta(1)
    Keys.onReturnPressed: assegna(daAprire)
    Keys.onEnterPressed: assegna(daAprire)
    // una lettera scritta con il fuoco sull'elenco va nella ricerca
    Keys.onPressed: e => {
        if (e.text && e.text.length === 1 && e.text >= " " && !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier))) {
            cerca.input.forceActiveFocus()
            cerca.input.insert(cerca.input.cursorPosition, e.text)
            e.accepted = true
        }
    }

    // una riga dell'elenco delle app
    component Riga: Rectangle {
        id: riga
        required property var modelData
        readonly property bool sel: d.scelta === modelData.id
        width: parent ? parent.width : 0
        height: Core.alto(40)
        radius: 3
        color: sel ? Core.alfa(Core.c.accent, 0.16) : area.containsMouse ? Core.alfa(Core.c.accent, 0.06) : "transparent"
        border.width: sel ? 1 : 0
        border.color: Core.alfa(Core.c.accent, 0.6)
        Image {
            id: ico
            x: 8; anchors.verticalCenter: parent.verticalCenter
            width: 24; height: 24
            sourceSize: Qt.size(48, 48)
            asynchronous: true
            readonly property string nomeIcona: riga.modelData.icon || "application-x-executable"
            source: nomeIcona === "" ? "" : nomeIcona.indexOf("/") === 0 ? "file://" + nomeIcona : Core.iconaPerNome(nomeIcona)
            onStatusChanged: if (status === Image.Error && nomeIcona !== "application-x-executable") source = Core.iconaPerNome("application-x-executable")
        }
        Column {
            anchors { left: ico.right; leftMargin: 10; right: lato.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
            spacing: 2
            Text {
                width: parent.width
                elide: Text.ElideRight
                text: riga.modelData.name + (d.eCorrente(riga.modelData) ? "  ★" : "")
                color: riga.sel ? Core.c.accent : Core.c.text
                font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
            }
            Text {
                width: parent.width
                elide: Text.ElideMiddle
                text: (riga.modelData.exec || "").replace(/\s+%[fFuUick]/g, "")
                color: Core.c.dim_text
                font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
            }
        }
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onClicked: m => {
                d.scelta = riga.modelData.id
                if (m.button === Qt.RightButton && riga.modelData.custom) {
                    const p = mapToItem(d.finestra, m.x, m.y)
                    d.finestra.menu([{ text: Core.tr("ui.fm_app_togli") + "…", pericolo: true, azione: () => d.togliCustom(riga.modelData) }], p.x, p.y)
                }
            }
            onDoubleClicked: d.assegna(d.daAprire)
        }
        Row {
            id: lato
            anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
            spacing: 8
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: d.motivo(riga.modelData)
                color: riga.modelData.reason === "parent" || riga.modelData.reason === "wildcard" ? Core.c.maintenance : Core.c.dim_text
                font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
            }
            Rectangle {
                visible: !!riga.modelData.custom
                anchors.verticalCenter: parent.verticalCenter
                width: tagCustom.implicitWidth + 10; height: 16; radius: 2
                color: "transparent"
                border.width: 1; border.color: Core.c.accent
                Text { id: tagCustom; anchors.centerIn: parent; text: "CUSTOM"; color: Core.c.accent; font.family: Core.car(9, "text"); font.pixelSize: Core.px(9, "text"); font.hintingPreference: Core.nitido(9, "text"); font.letterSpacing: Core.passo(9, "text") }
            }
            // togli (solo app custom)
            Text {
                visible: !!riga.modelData.custom
                anchors.verticalCenter: parent.verticalCenter
                text: "✕"
                color: togli.containsMouse ? Core.c.critical : Core.c.dim_text
                font.pixelSize: Core.px(12, "titles")
                MouseArea { id: togli; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: d.togliCustom(riga.modelData) }
            }
        }
    }
    component Sezione: Text {
        color: Core.c.dim_text
        font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
    }

    Smussato {
        id: riquadro
        // in una colonna stretta le righe si dividono
        readonly property bool stretto: width < 520
        anchors.centerIn: parent
        width: Math.min(parent.width - (d.daAprire ? 16 : 40), 640)
        height: Math.min(parent.height - (d.daAprire ? 16 : 40), 720)
        riempimento: Core.c.surface
        linea: Core.alfa(Core.c.accent, 0.8)
        Column {
            id: testa
            x: 20; y: 18
            width: parent.width - 40
            spacing: 6
            Text {
                width: parent.width
                elide: Text.ElideRight
                text: Core.tr("ui.fm_app_titolo").toUpperCase()
                color: Core.c.accent
                font.family: Core.car(14, "titles"); font.pixelSize: Core.px(14, "titles"); font.hintingPreference: Core.nitido(14, "titles"); font.letterSpacing: Core.passo(14, "titles", "", 3); font.bold: true
            }
            Text {
                width: parent.width
                elide: Text.ElideMiddle
                text: (d.info && d.info.comment ? d.info.comment + "  ·  " : "") + d.tipo
                      + (d.voci.length === 1 ? "  ·  " + d.voci[0].name : d.voci.length > 1 ? "  ·  " + Core.trN("ui.fm_app_file", d.voci.length) : "")
                color: Core.c.text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
            Text {
                width: parent.width
                wrapMode: Text.Wrap
                text: Core.tr("ui.fm_app_default") + ": " + (d.info && d.info.current ? (d.info.name || d.info.current) : Core.tr("ui.fm_app_nessuna"))
                      + (d.info && d.info.parents && d.info.parents.length ? "   ·   " + Core.tr("ui.fm_app_padri") + ": " + d.info.parents.join(", ") : "")
                color: Core.c.dim_text
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }
            Item { width: 1; height: 4 }
            Flow {
                width: parent.width
                spacing: 12
                CampoTesto {
                    id: cerca
                    width: riquadro.stretto ? parent.width : parent.width - interruttore.width - testoTutte.implicitWidth - 24
                    etichetta: ""
                    onModificato: d.filtro = testo
                    Text {
                        parent: cerca.input
                        visible: !cerca.input.text
                        anchors.verticalCenter: parent.verticalCenter
                        text: Core.tr("ui.fm_app_cerca")
                        color: Core.c.dim_text
                        font: cerca.input.font
                    }
                    onInvio: d.assegna(d.daAprire)
                }
                Text {
                    id: testoTutte
                    height: riquadro.stretto ? interruttore.height : cerca.height
                    verticalAlignment: Text.AlignVCenter
                    text: Core.tr("ui.fm_app_tutte")
                    color: Core.c.text
                    font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
                }
                Item {
                    width: interruttore.width; height: testoTutte.height
                    Rectangle {
                        id: interruttore
                        anchors.verticalCenter: parent.verticalCenter
                        width: 52; height: Core.alto(26); radius: 13
                        color: d.tutte ? Core.alfa(Core.c.accent, 0.25) : Core.c.background
                        border.width: 1
                        border.color: d.tutte ? Core.c.accent : Core.c.inactive_line
                        Rectangle {
                            width: 18; height: 18; radius: 9; y: 4
                            x: d.tutte ? parent.width - width - 4 : 4
                            color: d.tutte ? Core.c.accent : Core.c.dim_text
                            Behavior on x { NumberAnimation { duration: Core.anim } }
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: d.tutte = !d.tutte }
                    }
                }
            }
        }
        Flickable {
            BarraScorrimento {}
            id: scorre
            anchors { left: parent.left; right: parent.right; top: testa.bottom; bottom: piede.top; leftMargin: 20; rightMargin: 20; topMargin: 10; bottomMargin: 10 }
            contentHeight: corpo.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: corpo
                width: scorre.width
                spacing: 4
                Sezione { text: Core.tr("ui.fm_app_compatibili").toUpperCase() }
                Text {
                    visible: !!d.info && d.compatibili.length === 0
                    text: d.info ? Core.tr(d.filtro.trim() ? "ui.fm_app_nessun_risultato" : "ui.fm_nessuna_app") : ""
                    color: Core.c.dim_text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
                Repeater { model: d.compatibili; delegate: Riga {} }
                Item { visible: d.tutte; width: 1; height: 8 }
                Sezione { visible: d.tutte; text: Core.tr("ui.fm_app_altre").toUpperCase() }
                Text {
                    visible: d.tutte && !!d.info && d.altre.length === 0
                    text: Core.tr("ui.fm_app_nessun_risultato")
                    color: Core.c.dim_text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
                Repeater { model: d.altre; delegate: Riga {} }
                Item { width: 1; height: 10 }
                // app custom: un comando qualsiasi
                Sezione { text: Core.tr("ui.fm_app_custom").toUpperCase() }
                Row {
                    width: parent.width
                    spacing: 12
                    CampoTesto { id: nome; width: (parent.width - 12) * 0.35; etichetta: Core.tr("ui.fm_app_nome").toUpperCase() }
                    CampoTesto {
                        id: comando
                        width: (parent.width - 12) * 0.65
                        etichetta: Core.tr("ui.fm_app_comando").toUpperCase()
                        onInvio: d.aggiungi()
                    }
                }
                Text {
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: Core.tr("ui.fm_app_comando_aiuto")
                    color: Core.c.dim_text
                    font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                }
                Item {
                    width: parent.width
                    height: Core.alto(34) * (riquadro.stretto ? 2 : 1)
                    Text {
                        height: Core.alto(34)
                        verticalAlignment: Text.AlignVCenter
                        text: Core.tr("ui.fm_app_terminale")
                        color: Core.c.text
                        font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
                    }
                    Row {
                        anchors { right: parent.right; bottom: parent.bottom; bottomMargin: 2 }
                        spacing: 12
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 52; height: Core.alto(26); radius: 13
                            color: d.terminale ? Core.alfa(Core.c.accent, 0.25) : Core.c.background
                            border.width: 1
                            border.color: d.terminale ? Core.c.accent : Core.c.inactive_line
                            Rectangle {
                                width: 18; height: 18; radius: 9; y: 4
                                x: d.terminale ? parent.width - width - 4 : 4
                                color: d.terminale ? Core.c.accent : Core.c.dim_text
                                Behavior on x { NumberAnimation { duration: Core.anim } }
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: d.terminale = !d.terminale }
                        }
                        Pulsante { implicitHeight: Core.alto(30); dimensione: 12; testo: Core.tr("ui.fm_app_aggiungi"); onPremuto: d.aggiungi() }
                    }
                }
            }
        }
        Column {
            id: piede
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 18; leftMargin: 20; rightMargin: 20 }
            spacing: 10
            Text {
                visible: d.errore !== ""
                width: parent.width
                wrapMode: Text.Wrap
                text: d.errore
                color: Core.c.critical
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
            Item {
                width: parent.width
                height: scelte.height
                Pulsante {
                    id: togliDef
                    visible: !!d.info && d.info.current !== ""
                    implicitHeight: Core.alto(32); dimensione: 12
                    testo: Core.tr("ui.fm_app_togli_default")
                    onPremuto: d.togliDefault()
                }
                // da destra: assegna, una volta, annulla
                Flow {
                    id: scelte
                    anchors.right: parent.right
                    width: parent.width - (togliDef.visible ? togliDef.width + 8 : 0)
                    layoutDirection: Qt.RightToLeft
                    spacing: 8
                    Pulsante {
                        implicitHeight: Core.alto(32); dimensione: 12; accento: true
                        opacity: d.app ? 1 : 0.4
                        testo: Core.tr(d.daAprire ? "ui.fm_app_assegna_apri" : "ui.fm_app_assegna")
                        onPremuto: d.assegna(d.daAprire)
                    }
                    Pulsante {
                        visible: d.voci.length > 0
                        implicitHeight: Core.alto(32); dimensione: 12
                        opacity: d.app ? 1 : 0.4
                        testo: Core.tr("ui.fm_app_apri_una_volta")
                        onPremuto: d.apriUnaVolta()
                    }
                    Pulsante { implicitHeight: Core.alto(32); dimensione: 12; testo: Core.tr("ui.annulla"); onPremuto: d.chiudi() }
                }
            }
        }
    }
}
