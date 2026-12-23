// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Formattazione di un disco rimovibile o di una sua partizione (udisks2;
// l'autorizzazione la chiede polkit). Il file system si sceglie da un elenco
// che dice, per ognuno, se lo strumento mkfs c'è e altrimenti il pacchetto
// da installare; per il disco intero anche la tabella delle partizioni (GPT,
// MBR o nessuna). I file system montati si smontano prima.
import QtQuick

Item {
    id: d
    property bool aperto: false
    property var finestra
    property var disp: null            // il dispositivo: partizione o disco
    property bool intero: false        // disco intero
    property string nomeDisco: ""
    property var tipi: []              // format_types
    property string famiglia: "deb"
    property string fs: "exfat"
    property string tabella: "gpt"
    property bool lavora: false
    property string errore: ""
    readonly property var scelto: tipi.find(t => t.fs === fs) || null
    readonly property bool montato: !!disp && (disp.mounted || false)
    visible: aperto
    // la tastiera resta nel dialogo aperto
    Modale { attivo: d.aperto }
    z: 58

    // dev: percorso del dispositivo; info: { name, size, model, label,
    // mounted, whole } dalla vista Dischi o dalla barra laterale
    function apri(info) {
        errore = ""
        lavora = false
        disp = info
        intero = !!info.whole
        nomeDisco = (info.model ? info.model + " · " : "") + info.path + " · " + Core.misura(info.size || 0)
        etichetta.testo = info.label || ""
        tabella = "gpt"
        Core.richiesta("format_types", {}, r => {
            d.tipi = r.types || []
            d.famiglia = r.family || "deb"
            // il primo disponibile fra quelli più portabili
            const pref = ["exfat", "vfat", "ext4"].find(f => (d.tipi.find(t => t.fs === f) || {}).available)
            d.fs = pref || (d.tipi.find(t => t.available) || { fs: "exfat" }).fs
        }, e => d.errore = e)
        aperto = true
        Qt.callLater(() => etichetta.input.forceActiveFocus())
    }
    function chiudi() { if (lavora) return; aperto = false; if (finestra) finestra.attivo.forceActiveFocus() }
    onApertoChanged: Core.risincronizza()

    // lunghezza dell'etichetta come la conta il file system (byte o UTF-16)
    function lunghezza(s) {
        if (!scelto) return s.length
        if (["ntfs", "exfat", "f2fs"].indexOf(scelto.fs) >= 0) return s.length
        return unescape(encodeURIComponent(s)).length
    }
    readonly property bool etichettaLunga: !!scelto && lunghezza(etichetta.testo) > scelto.max_label
    readonly property bool pronto: !!scelto && scelto.available && !etichettaLunga && !lavora

    function formatta() {
        if (!pronto) return
        errore = ""
        lavora = true
        const spec = { fs: fs, label: etichetta.testo, table: intero ? tabella : "" }
        const dev = disp.path
        // i pannelli dentro i file system che si smontano tornano alla home
        if (finestra) for (const p of [finestra.attivo, finestra.altro])
            for (const m of (disp.mounts || []))
                if (p.luogo === "" && (p.percorso === m || p.percorso.indexOf(m + "/") === 0)) p.vai("", Core.home)
        Core.richiesta("format_device", { path: dev, format: spec }, () => {
            d.lavora = false
            d.aperto = false
            d.finestra.caricaLuoghi()
            d.finestra.aggiornaDischi()
            d.finestra.avviso(Core.tr("ui.fm_fmt_fatto", dev, d.scelto ? d.scelto.name : d.fs), true)
        }, e => { d.lavora = false; d.errore = e })
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.6) }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: w => w.accepted = true }
    Keys.onEscapePressed: chiudi()

    component Titoletto: Text {
        color: Core.c.dim_text
        font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
    }
    // una scelta dell'elenco: pallino, nome, nota a destra
    component Scelta: Rectangle {
        id: sc
        property bool attiva: false
        property bool disponibile: true
        property string nome: ""
        property string nota: ""
        property string nota2: ""
        signal scelta()
        height: Math.max(30, colSc.implicitHeight + 10)
        color: attiva ? Core.alfa(Core.c.accent, 0.14) : areaSc.containsMouse && disponibile ? Core.alfa(Core.c.accent, 0.06) : "transparent"
        border.width: attiva ? 1 : 0
        border.color: Core.alfa(Core.c.accent, 0.6)
        Rectangle {
            x: 8; anchors.verticalCenter: parent.verticalCenter
            width: 12; height: 12; radius: 6
            color: "transparent"
            border.width: 1; border.color: sc.disponibile ? Core.c.accent : Core.c.inactive_line
            Rectangle { anchors.centerIn: parent; width: 6; height: 6; radius: 3; visible: sc.attiva; color: Core.c.accent }
        }
        Text {
            x: 30; width: 90
            anchors.verticalCenter: parent.verticalCenter
            text: sc.nome
            color: sc.disponibile ? Core.c.text : Core.c.dim_text
            font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles"); font.weight: Font.Bold
        }
        Column {
            id: colSc
            x: 124; width: parent.width - x - 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Text {
                width: parent.width; wrapMode: Text.Wrap
                text: sc.nota
                color: sc.disponibile ? Core.c.text : Core.c.dim_text
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }
            Text {
                visible: sc.nota2 !== ""
                width: parent.width; wrapMode: Text.Wrap
                text: sc.nota2
                color: Core.c.maintenance
                font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
            }
        }
        MouseArea {
            id: areaSc
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: sc.disponibile ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: if (sc.disponibile) sc.scelta()
        }
    }

    Smussato {
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 600)
        height: Math.min(parent.height - 40, corpo.implicitHeight + 120)
        riempimento: Core.c.surface
        linea: Core.alfa(Core.c.critical, 0.8)
        Text {
            x: 20; y: 18
            text: Core.tr(d.intero ? "ui.fm_fmt_titolo_disco" : "ui.fm_fmt_titolo").toUpperCase()
            color: Core.c.critical
            font.family: Core.car(14, "titles"); font.pixelSize: Core.px(14, "titles"); font.hintingPreference: Core.nitido(14, "titles"); font.letterSpacing: Core.passo(14, "titles", "", 3); font.bold: true
        }
        Flickable {
            BarraScorrimento {}
            id: scorre
            anchors { fill: parent; topMargin: 52; leftMargin: 20; rightMargin: 20; bottomMargin: 62 }
            contentHeight: corpo.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: corpo
                width: scorre.width
                spacing: 12
                Column {
                    width: parent.width
                    spacing: 5
                    Titoletto { text: Core.tr("ui.fm_fmt_dispositivo").toUpperCase() }
                    Text {
                        width: parent.width; elide: Text.ElideRight
                        text: d.nomeDisco
                        color: Core.c.text
                        font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
                    }
                }
                // file system, con lo strumento che serve
                Column {
                    width: parent.width
                    spacing: 3
                    Titoletto { text: Core.tr("ui.fm_fmt_fs").toUpperCase(); bottomPadding: 2 }
                    Repeater {
                        model: d.tipi
                        Scelta {
                            required property var modelData
                            width: corpo.width
                            attiva: d.fs === modelData.fs
                            disponibile: modelData.available && !d.lavora
                            nome: modelData.name
                            nota: Core.tr("ui.fm_fmt_n_" + modelData.fs)
                            nota2: modelData.available ? "" : Core.tr("ui.fm_fmt_mancante", modelData.tool, modelData.packages[d.famiglia] || "")
                            onScelta: d.fs = modelData.fs
                        }
                    }
                }
                CampoTesto {
                    id: etichetta
                    width: parent.width
                    etichetta: Core.tr("ui.fm_fmt_etichetta").toUpperCase()
                    // (errore lo azzera il campo a ogni modifica: la lunghezza la dice l'aiuto)
                    aiuto: !d.scelto ? "" : Core.tr(d.etichettaLunga ? "ui.fm_fmt_etichetta_lunga" : "ui.fm_fmt_etichetta_aiuto", d.scelto.max_label)
                    onInvio: d.formatta()
                }
                // disco intero: la tabella delle partizioni
                Column {
                    visible: d.intero
                    width: parent.width
                    spacing: 3
                    Titoletto { text: Core.tr("ui.fm_fmt_tabella").toUpperCase(); bottomPadding: 2 }
                    Repeater {
                        model: [{ id: "gpt", text: "GPT" }, { id: "dos", text: "MBR" }, { id: "", text: Core.tr("ui.fm_fmt_tab_nessuna") }]
                        Scelta {
                            required property var modelData
                            width: corpo.width
                            attiva: d.tabella === modelData.id
                            disponibile: !d.lavora
                            nome: modelData.text
                            nota: Core.tr("ui.fm_fmt_tab_" + (modelData.id || "nessuna") + "_d")
                            onScelta: d.tabella = modelData.id
                        }
                    }
                }
                Text {
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: Core.tr(d.intero ? "ui.fm_fmt_avviso_disco" : "ui.fm_fmt_avviso", d.disp ? d.disp.path : "")
                          + (d.montato ? " " + Core.tr("ui.fm_fmt_smonta_prima") : "")
                    color: Core.c.critical
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                }
                Text {
                    visible: d.lavora
                    text: Core.tr("ui.fm_fmt_in_corso")
                    color: Core.c.accent
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                }
                Text {
                    visible: d.errore !== ""
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: d.errore
                    color: Core.c.critical
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                }
            }
        }
        Row {
            anchors { right: parent.right; bottom: parent.bottom; margins: 18 }
            spacing: 8
            Pulsante { implicitHeight: Core.alto(32); dimensione: 12; testo: Core.tr("ui.annulla"); enabled: !d.lavora; opacity: enabled ? 1 : 0.4; onPremuto: d.chiudi() }
            Pulsante {
                implicitHeight: Core.alto(32); dimensione: 12
                accento: true; colore: Core.c.critical
                testo: Core.tr("ui.fm_fmt_esegui")
                enabled: d.pronto
                opacity: enabled ? 1 : 0.4
                onPremuto: d.formatta()
            }
        }
    }
}
