// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Procedura guidata degli archivi, come in 7-Zip:
//   comprimi: nome, cartella, formato, livello di compressione, volumi,
//             password (e nomi cifrati), un archivio per ogni elemento;
//   estrai:   contenuto dell'archivio, cartella di arrivo, cartella col nome
//             dell'archivio, file già presenti, password.
import QtQuick

Item {
    id: d
    property bool aperto: false
    property var finestra
    property var pan: null
    property string modo: "comprimi"     // comprimi | estrai
    property var percorsi: []
    property string errore: ""
    // comprimi
    property string formato: "zip"
    property int livello: 5
    property string volume: ""
    property bool separati: false
    property bool nomiCifrati: false
    // «Cifra…»: 7z AES-256 con i nomi cifrati, password obbligatoria
    property bool cifra: false
    // robustezza della password: bit stimati (lunghezza × alfabeto usato,
    // ripetizioni e sequenze penalizzate) → 0 debole, 1 discreta, 2 robusta
    function bit(pw) {
        if (!pw) return 0
        let alfabeto = 0
        if (/[a-z]/.test(pw)) alfabeto += 26
        if (/[A-Z]/.test(pw)) alfabeto += 26
        if (/[0-9]/.test(pw)) alfabeto += 10
        if (/[^a-zA-Z0-9]/.test(pw)) alfabeto += 33
        // caratteri uguali di fila o in sequenza (aaa, 123, abc) contano poco
        let utili = 1
        for (let i = 1; i < pw.length; i++) {
            const x = pw.charCodeAt(i) - pw.charCodeAt(i - 1)
            utili += (x === 0 || x === 1 || x === -1) ? 0.25 : 1
        }
        return Math.round(utili * Math.log2(Math.max(2, alfabeto)))
    }
    readonly property int bitPassword: bit(password.testo)
    readonly property int forza: bitPassword >= 80 ? 2 : bitPassword >= 50 ? 1 : 0
    property var misura: null            // { file, folders, byte }
    // estrai
    property var elenco: null            // { entries, count, size, encrypted }
    property bool propriaCartella: true
    property string sovrascrivi: "rename"
    // il lavoro partito (per chi aspetta la fine: la finestra degli archivi)
    signal lavoroAvviato(int id)
    // la cartella scritta nella procedura (dove si crea o si estrae)
    readonly property string arrivo: cartella.testo
    visible: aperto
    // la tastiera resta nel dialogo aperto
    Modale { attivo: d.aperto }
    z: 58

    readonly property var fmt: Core.formatoArchivio(formato) || { id: formato, ext: "." + formato, password: false, volumes: false }
    readonly property var livelli: [
        { id: "0", text: Core.tr("ui.fm_arc_liv_0") }, { id: "1", text: Core.tr("ui.fm_arc_liv_1") },
        { id: "3", text: Core.tr("ui.fm_arc_liv_3") }, { id: "5", text: Core.tr("ui.fm_arc_liv_5") },
        { id: "7", text: Core.tr("ui.fm_arc_liv_7") }, { id: "9", text: Core.tr("ui.fm_arc_liv_9") }]
    readonly property var volumi: [
        { id: "", text: Core.tr("ui.fm_arc_vol_nessuno") }, { id: "10m", text: "10 MB" }, { id: "100m", text: "100 MB" },
        { id: "650m", text: "650 MB", dettaglio: "CD" }, { id: "700m", text: "700 MB", dettaglio: "CD" },
        { id: "1g", text: "1 GB" }, { id: "4092m", text: "4092 MB", dettaglio: "FAT32" },
        { id: "4480m", text: "4480 MB", dettaglio: "DVD" }, { id: "altro", text: Core.tr("ui.fm_arc_vol_altro") }]

    function nomeDi(p) { return p.replace(/^.*\//, "") }
    // nome proposto: l'elemento (senza estensione se è un file) o la cartella
    function base(voci) {
        if (voci.length === 1) {
            const v = voci[0]
            return v.dir ? v.name : (v.name.replace(/\.[^.]+$/, "") || v.name)
        }
        return pan ? (pan.percorso.replace(/^.*\//, "") || "archivio") : "archivio"
    }
    function cifraVoci(p, voci) {
        comprimi(p, voci)
        cifra = true
        formato = "7z"
        nomiCifrati = true
    }
    function comprimi(p, voci) {
        cifra = false
        pan = p; modo = "comprimi"; percorsi = voci.map(v => v.path); errore = ""
        separati = false; nomiCifrati = false; volume = ""; misura = null
        if (!Core.formatoArchivio(formato) || !Core.formatoArchivio(formato).available) formato = "zip"
        nome.testo = base(voci)
        cartella.testo = p.percorso
        password.testo = ""; conferma.testo = ""; volumeAltro.testo = ""
        aperto = true
        Core.richiesta("size", { place: "", paths: percorsi }, x => d.misura = x)
        Qt.callLater(() => { nome.input.forceActiveFocus(); nome.input.selectAll() })
    }
    // dest: la cartella di arrivo proposta (vuota: quella del pannello)
    function estrai(p, voci, dest) {
        pan = p; modo = "estrai"; percorsi = voci.map(v => v.path); errore = ""
        elenco = null; propriaCartella = true; sovrascrivi = "rename"
        cartella.testo = dest || p.percorso
        passwordEstrai.testo = ""
        aperto = true
        if (percorsi.length === 1)
            Core.richiesta("archive_list", { place: "", path: percorsi[0] }, x => d.elenco = x, e => d.errore = e)
    }
    function chiudi() { daSostituire = []; aperto = false; password.testo = ""; conferma.testo = ""; passwordEstrai.testo = ""; if (pan && pan.forceActiveFocus) pan.forceActiveFocus() }
    onApertoChanged: Core.risincronizza()
    onModoChanged: Core.risincronizza()

    // sostituzione da confermare: i nomi che l'estrazione sostituirebbe
    property var daSostituire: []
    function conferma_(sostituzioneConfermata) {
        errore = ""
        if (modo === "comprimi") {
            if (cifra && password.testo === "") { errore = Core.tr("ui.fm_arc_serve_password_nuova"); password.input.forceActiveFocus(); return }
            if (fmt.password && password.testo !== conferma.testo) { errore = Core.tr("ui.fm_arc_password_diverse"); return }
            const vol = volume === "altro" ? volumeAltro.testo.trim().toLowerCase() : volume
            const spec = { format: formato, name: nome.testo.trim(), level: livello, volume: fmt.volumes ? vol : "",
                           password: fmt.password ? password.testo : "", encrypt_names: formato === "7z" && nomiCifrati,
                           separate: separati && percorsi.length > 1 }
            Core.richiesta("archive_create", { place: "", paths: percorsi, folder: cartella.testo.trim(), archive: spec },
                           x => { if (x && x.job) d.lavoroAvviato(x.job); d.chiudi() }, e => d.errore = e)
        } else {
            const spec = { folder: cartella.testo.trim(), own_folder: propriaCartella, overwrite: sovrascrivi, password: passwordEstrai.testo,
                           confirmed: sostituzioneConfermata === true }
            Core.richiesta("archive_extract", { place: "", paths: percorsi, extract: spec }, x => {
                if (x && x.confirm_replace) { d.daSostituire = x.names || []; return }
                if (x && x.password) { d.errore = Core.tr("ui.fm_arc_serve_password"); passwordEstrai.input.forceActiveFocus(); return }
                if (x && x.job) d.lavoroAvviato(x.job)
                d.chiudi()
            }, e => d.errore = e)
        }
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.6) }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: w => w.accepted = true }
    Keys.onEscapePressed: chiudi()

    // riga: etichetta a sinistra, controllo a destra
    component Riga: Item {
        id: riga
        property string etichetta: ""
        default property alias controllo: posto.data
        width: parent ? parent.width : 0
        height: Math.max(34, posto.childrenRect.height)
        Text {
            width: 170
            anchors.verticalCenter: parent.verticalCenter
            wrapMode: Text.Wrap
            text: riga.etichetta
            color: Core.c.dim_text
            font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 1)
        }
        Item {
            id: posto
            x: 180
            width: riga.width - 180
            height: childrenRect.height
        }
    }
    component Interruttore2: Item {
        id: sw
        property bool acceso: false
        signal cambiato()
        width: 52; height: Core.alto(26)
        Rectangle {
            anchors.fill: parent; radius: 13
            color: sw.acceso ? Core.alfa(Core.c.accent, 0.25) : Core.c.background
            border.width: 1; border.color: sw.acceso ? Core.c.accent : Core.c.inactive_line
            Rectangle {
                width: 18; height: 18; radius: 9; y: 4
                x: sw.acceso ? parent.width - width - 4 : 4
                color: sw.acceso ? Core.c.accent : Core.c.dim_text
                Behavior on x { NumberAnimation { duration: Core.anim } }
            }
        }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: sw.cambiato() }
    }

    Smussato {
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 640)
        height: Math.min(parent.height - 40, corpo.implicitHeight + 124)
        riempimento: Core.c.surface
        linea: Core.alfa(Core.c.accent, 0.8)
        Text {
            x: 20; y: 18
            width: parent.width - 40
            elide: Text.ElideRight
            text: (d.cifra && d.modo === "comprimi" ? Core.tr("ui.fm_arc_titolo_cifra")
                   : d.modo === "comprimi" ? Core.tr("ui.fm_arc_titolo_comprimi") : Core.tr("ui.fm_arc_titolo_estrai")).toUpperCase()
            color: Core.c.accent
            font.family: Core.car(14, "titles"); font.pixelSize: Core.px(14, "titles"); font.hintingPreference: Core.nitido(14, "titles"); font.letterSpacing: Core.passo(14, "titles", "", 3); font.bold: true
        }
        Flickable {
            BarraScorrimento {}
            id: scorre
            anchors { fill: parent; topMargin: 52; leftMargin: 20; rightMargin: 20; bottomMargin: 64 }
            contentHeight: corpo.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: corpo
                width: scorre.width
                spacing: 10

                // cosa: elementi da comprimere o archivi da estrarre
                Text {
                    width: parent.width
                    wrapMode: Text.WrapAnywhere
                    maximumLineCount: 3
                    elide: Text.ElideRight
                    text: d.percorsi.map(d.nomeDi).join(", ")
                          + (d.modo === "comprimi" && d.misura ? "  ·  " + Core.trN("ui.fm_n_elementi", d.misura.file + d.misura.folders) + ", " + Core.misura(d.misura.byte) : "")
                    color: Core.c.text
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                }

                // ---------------------------------------------- comprimi
                Riga {
                    visible: d.modo === "comprimi" && !(d.separati && d.percorsi.length > 1)
                    etichetta: Core.tr("ui.fm_arc_nome")
                    CampoTesto {
                        id: nome
                        width: parent.width
                        Text {
                            parent: nome.input
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            text: d.fmt.ext
                            color: Core.c.dim_text
                            font: nome.input.font
                        }
                    }
                }
                Riga {
                    etichetta: d.modo === "comprimi" ? Core.tr("ui.fm_arc_cartella") : Core.tr("ui.fm_arc_estrai_in")
                    CampoPercorso { id: cartella; width: parent.width; modo: "cartella"; tilde: false }
                }
                Text {
                    visible: d.modo === "comprimi" && d.cifra
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: Core.tr("ui.fm_arc_cifra_nota")
                    color: Core.c.dim_text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
                Riga {
                    visible: d.modo === "comprimi" && !d.cifra
                    etichetta: Core.tr("ui.fm_arc_formato")
                    Tendina {
                        width: parent.width
                        latoIcona: 0
                        voci: Core.formatiArchivio.filter(f => f.available).map(f => ({ id: f.id, text: f.ext,
                              dettaglio: f.password ? Core.tr("ui.fm_arc_con_password") : "" }))
                        valore: d.formato
                        onScelto: v => d.formato = v
                    }
                }
                Text {
                    visible: d.modo === "comprimi" && !d.cifra && Core.formatiArchivio.some(f => !f.available)
                    width: parent.width
                    leftPadding: 180
                    wrapMode: Text.Wrap
                    text: Core.tr("ui.fm_arc_mancano", Core.formatiArchivio.filter(f => !f.available).map(f => f.ext + " (" + f.tool + ")").join(", "))
                    color: Core.c.dim_text
                    font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                }
                Riga {
                    visible: d.modo === "comprimi"
                    etichetta: Core.tr("ui.fm_arc_livello")
                    Tendina {
                        width: parent.width
                        latoIcona: 0
                        voci: d.livelli
                        valore: String(d.livello)
                        onScelto: v => d.livello = Number(v)
                    }
                }
                Riga {
                    visible: d.modo === "comprimi" && d.fmt.volumes
                    etichetta: Core.tr("ui.fm_arc_volumi")
                    Column {
                        width: parent.width
                        spacing: 6
                        Tendina {
                            width: parent.width
                            latoIcona: 0
                            voci: d.volumi
                            valore: d.volume
                            onScelto: v => d.volume = v
                        }
                        CampoTesto {
                            id: volumeAltro
                            visible: d.volume === "altro"
                            width: parent.width
                            aiuto: Core.tr("ui.fm_arc_vol_aiuto")
                        }
                    }
                }
                Riga {
                    visible: d.modo === "comprimi" && d.fmt.password
                    etichetta: Core.tr("ui.fm_mount_password")
                    CampoTesto { id: password; width: parent.width }
                }
                Riga {
                    visible: d.modo === "comprimi" && d.fmt.password
                    etichetta: Core.tr("ui.fm_arc_conferma")
                    CampoTesto { id: conferma; width: parent.width }
                }
                // robustezza della password
                Riga {
                    visible: d.modo === "comprimi" && d.fmt.password && password.testo !== ""
                    etichetta: Core.tr("ui.fm_arc_robustezza")
                    Row {
                        width: parent.width
                        spacing: 10
                        Repeater {
                            model: 3
                            Rectangle {
                                required property int index
                                anchors.verticalCenter: parent.verticalCenter
                                width: 40; height: 6
                                color: index <= d.forza ? [Core.c.critical, Core.c.maintenance, Core.c.accent][d.forza] : Core.c.inactive_line
                            }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Core.tr(["ui.fm_arc_debole", "ui.fm_arc_discreta", "ui.fm_arc_robusta"][d.forza]) + "  ·  ~" + d.bitPassword + " bit"
                            color: [Core.c.critical, Core.c.maintenance, Core.c.accent][d.forza]
                            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                        }
                    }
                }
                Text {
                    visible: d.modo === "comprimi" && d.fmt.password && password.testo !== "" && d.forza < 2
                    width: parent.width
                    leftPadding: 180
                    wrapMode: Text.Wrap
                    text: Core.tr("ui.fm_arc_consiglio")
                    color: Core.c.dim_text
                    font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                }
                Riga {
                    visible: d.modo === "comprimi" && !d.cifra && d.formato === "7z" && password.testo !== ""
                    etichetta: Core.tr("ui.fm_arc_nomi_cifrati")
                    Interruttore2 { acceso: d.nomiCifrati; onCambiato: d.nomiCifrati = !d.nomiCifrati }
                }
                Riga {
                    visible: d.modo === "comprimi" && d.percorsi.length > 1
                    etichetta: Core.tr("ui.fm_arc_separati")
                    Interruttore2 { acceso: d.separati; onCambiato: d.separati = !d.separati }
                }

                // ------------------------------------------------ estrai
                Riga {
                    // i file compressi da soli (.gz, .xz…) si estraggono sempre lì
                    visible: d.modo === "estrai" && !d.percorsi.every(p => Core.fileCompresso(p))
                    etichetta: Core.tr("ui.fm_arc_propria")
                    Interruttore2 { acceso: d.propriaCartella; onCambiato: d.propriaCartella = !d.propriaCartella }
                }
                Riga {
                    visible: d.modo === "estrai"
                    etichetta: Core.tr("ui.fm_arc_esistenti")
                    Tendina {
                        width: parent.width
                        latoIcona: 0
                        voci: [{ id: "rename", text: Core.tr("ui.fm_arc_rinomina") }, { id: "skip", text: Core.tr("ui.fm_arc_salta") },
                               { id: "replace", text: Core.tr("ui.fm_arc_sostituisci") }]
                        valore: d.sovrascrivi
                        onScelto: v => d.sovrascrivi = v
                    }
                }
                Riga {
                    visible: d.modo === "estrai"
                    etichetta: Core.tr("ui.fm_mount_password")
                    CampoTesto {
                        id: passwordEstrai
                        width: parent.width
                        aiuto: d.elenco && d.elenco.encrypted ? Core.tr("ui.fm_arc_cifrato") : Core.tr("ui.fm_arc_password_se")
                    }
                }
                // contenuto (un archivio solo)
                Text {
                    visible: d.modo === "estrai" && d.percorsi.length === 1
                    text: d.elenco ? Core.tr("ui.fm_arc_contenuto", d.elenco.count, Core.misura(d.elenco.size)) : Core.tr("ui.fm_arc_leggo")
                    color: Core.c.dim_text
                    font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 1)
                }
                Smussato {
                    visible: d.modo === "estrai" && !!d.elenco && d.elenco.entries.length > 0
                    width: parent.width
                    height: Math.min(220, (d.elenco ? d.elenco.entries.length : 0) * Core.alto(22) + 10)
                    smusso: 6
                    riempimento: Core.c.background
                    linea: Core.c.inactive_line
                    ListView {
                        BarraScorrimento {}
                        id: contenuto
                        anchors { fill: parent; margins: 5 }
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: d.elenco ? d.elenco.entries : []
                        delegate: Item {
                            required property var modelData
                            width: contenuto.width
                            height: Core.alto(22)
                            Text {
                                anchors { left: parent.left; leftMargin: 6; right: misuraVoce.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                elide: Text.ElideMiddle
                                text: parent.modelData.name + (parent.modelData.dir ? "/" : "")
                                color: parent.modelData.dir ? Core.c.accent : Core.c.text
                                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                            }
                            Text {
                                id: misuraVoce
                                anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                text: parent.modelData.dir ? "" : Core.misura(parent.modelData.size)
                                color: Core.c.dim_text
                                font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                            }
                        }
                    }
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
            Pulsante { implicitHeight: Core.alto(32); dimensione: 12; testo: Core.tr("ui.annulla"); onPremuto: d.chiudi() }
            Pulsante {
                implicitHeight: Core.alto(32); dimensione: 12; accento: true
                testo: d.modo === "estrai" ? Core.tr("ui.fm_estrai") : d.cifra ? Core.tr("ui.fm_cifra") : Core.tr("ui.fm_comprimi")
                onPremuto: d.conferma_()
            }
        }
    }
    // avviso prima di sostituire: elenco di ciò che c'è già, Annulla o Sostituisci
    Item {
        anchors.fill: parent
        visible: d.daSostituire.length > 0
        z: 10
        onVisibleChanged: if (visible) { tastiSost.forceActiveFocus(); Core.risincronizza() }
        Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.7) }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: w => w.accepted = true }
        Item {
            id: tastiSost
            Keys.onEscapePressed: d.daSostituire = []
            Keys.onReturnPressed: { d.daSostituire = []; d.conferma_(true) }
        }
        Smussato {
            anchors.centerIn: parent
            width: Math.min(parent.width - 40, 520)
            height: colSost.implicitHeight + 36
            riempimento: Core.c.surface
            linea: Core.c.critical
            Column {
                id: colSost
                x: 18; y: 18
                width: parent.width - 36
                spacing: 10
                Text {
                    text: Core.tr("ui.fm_arc_sostituire_titolo").toUpperCase()
                    color: Core.c.critical
                    font.family: Core.car(14, "titles"); font.pixelSize: Core.px(14, "titles"); font.hintingPreference: Core.nitido(14, "titles"); font.letterSpacing: Core.passo(14, "titles", "", 3); font.bold: true
                }
                Text {
                    width: parent.width; wrapMode: Text.Wrap
                    text: Core.tr("ui.fm_arc_sostituire_testo", cartella.testo.trim() || (d.percorsi.length ? d.percorsi[0].replace(/\/[^\/]*$/, "") : ""))
                    color: Core.c.text; font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                }
                Text {
                    width: parent.width; wrapMode: Text.Wrap
                    text: d.daSostituire.slice(0, 12).join("\n") + (d.daSostituire.length > 12 ? "\n" + Core.tr("ui.fm_arc_e_altri", d.daSostituire.length - 12) : "")
                    color: Core.c.dim_text; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                }
                Row {
                    anchors.right: parent.right
                    spacing: 8
                    Pulsante { implicitHeight: Core.alto(32); dimensione: 12; testo: Core.tr("ui.annulla"); onPremuto: d.daSostituire = [] }
                    Pulsante {
                        implicitHeight: Core.alto(32); dimensione: 12; colore: Core.c.critical; accento: true
                        testo: Core.tr("ui.fm_arc_sostituisci")
                        onPremuto: { d.daSostituire = []; d.conferma_(true) }
                    }
                }
            }
        }
    }
    Component.onCompleted: {
        password.input.echoMode = TextInput.Password
        conferma.input.echoMode = TextInput.Password
        passwordEstrai.input.echoMode = TextInput.Password
    }
}
