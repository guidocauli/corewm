// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Procedura OpenPGP (GnuPG), in tre sezioni:
//   Cifra:   destinatari dal portachiavi, firma, contenitore (un file così
//            com'è, zip o tar), .gpg o .asc, nome e cartella
//   Decifra: file cifrati e cartella di arrivo; dice chi ha firmato
//   Chiavi:  il portachiavi, esportazione delle chiavi pubbliche,
//            importazione da file, nuova coppia di chiavi
// Le passphrase le chiede GnuPG (pinentry), mai Core:File.
import QtQuick

Item {
    id: d
    property bool aperto: false
    property var finestra
    property var pan: null
    property string sezione: "cifra"     // cifra | decifra | chiavi
    property var percorsi: []
    property var chiavi: []
    property bool caricando: false
    property string errore: ""
    property string esito: ""
    property string filtro: ""
    property var scelte: ({})            // impronta → true (destinatari)
    property string firma: ""
    property string contenitore: "auto"
    property bool testo: false
    visible: aperto
    // la tastiera resta nel dialogo aperto
    Modale { attivo: d.aperto }
    z: 58

    readonly property var mie: chiavi.filter(k => k.secret && k.sign && k.validity !== "e" && k.validity !== "r")
    readonly property int quanteScelte: Object.keys(scelte).filter(k => scelte[k]).length

    function nomeDi(p) { return p.replace(/^.*\//, "") }
    function gruppi(f) { return (f || "").replace(/(.{4})/g, "$1 ").trim() }
    function stato(k) {
        if (k.validity === "r") return { t: Core.tr("ui.fm_pgp_revocata"), c: Core.c.critical }
        if (k.validity === "e") return { t: Core.tr("ui.fm_pgp_scaduta"), c: Core.c.critical }
        if (k.secret) return { t: Core.tr("ui.fm_pgp_tua"), c: Core.c.accent }
        if (k.validity === "f" || k.validity === "u") return { t: Core.tr("ui.fm_pgp_verificata"), c: Core.c.accent }
        if (k.validity === "m") return { t: Core.tr("ui.fm_pgp_marginale"), c: Core.c.maintenance }
        return { t: Core.tr("ui.fm_pgp_non_verificata"), c: Core.c.dim_text }
    }
    function usabile(k) { return k.encrypt && k.validity !== "e" && k.validity !== "r" }

    function carica() {
        caricando = true
        Core.richiesta("pgp_keys", {}, l => {
            d.chiavi = l || []
            d.caricando = false
            // le mie chiavi già scelte (così il file lo riapro anch'io) e la prima per firmare
            const s = Object.assign({}, d.scelte)
            for (const k of d.chiavi) if (k.secret && d.usabile(k) && s[k.fingerprint] === undefined) s[k.fingerprint] = true
            d.scelte = s
            if (!d.firma && d.mie.length) d.firma = d.mie[0].fingerprint
        }, e => { d.errore = e; d.caricando = false })
    }
    function apri(p, sez, voci) {
        pan = p; sezione = sez; percorsi = (voci || []).map(v => v.path); errore = ""; esito = ""; filtro = ""
        scelte = ({}); firma = ""; contenitore = "auto"; testo = false
        nome.testo = voci && voci.length === 1 ? voci[0].name : (p.percorso.replace(/^.*\//, "") || "cifrato")
        cartella.testo = p.percorso
        aperto = true
        carica()
    }
    function chiudi() { aperto = false; if (pan) pan.forceActiveFocus() }
    onApertoChanged: Core.risincronizza()
    onSezioneChanged: { errore = ""; esito = ""; Core.risincronizza() }

    function conferma() {
        errore = ""
        if (sezione === "cifra") {
            const r = Object.keys(scelte).filter(k => scelte[k])
            if (!r.length) { errore = Core.tr("ui.fm_pgp_scegli"); return }
            if (!percorsi.length) { errore = Core.tr("ui.fm_pgp_niente"); return }
            Core.richiesta("pgp_encrypt", { place: "", paths: percorsi, folder: cartella.testo.trim(),
                pgp: { recipients: r, signer: firma, container: contenitore, armor: testo, name: nome.testo.trim() } },
                () => d.chiudi(), e => d.errore = e)
        } else if (sezione === "decifra") {
            if (!percorsi.length) { errore = Core.tr("ui.fm_pgp_niente"); return }
            Core.richiesta("pgp_decrypt", { place: "", paths: percorsi, folder: cartella.testo.trim() }, () => d.chiudi(), e => d.errore = e)
        }
    }
    function importa(p) {
        errore = ""; esito = ""
        Core.richiesta("pgp_import", { path: p }, x => { d.esito = Core.trN("ui.fm_pgp_importate", x.imported); d.carica() }, e => d.errore = e)
    }
    function esporta(k) {
        errore = ""; esito = ""
        Core.richiesta("pgp_export", { name: k.fingerprint, folder: pan.percorso }, x => d.esito = Core.tr("ui.fm_pgp_esportata", x.path), e => d.errore = e)
    }
    function genera() {
        errore = ""; esito = Core.tr("ui.fm_pgp_genero")
        Core.richiesta("pgp_generate", { name: nuovoNome.testo.trim(), text: nuovaEmail.testo.trim() }, x => {
            d.esito = Core.tr("ui.fm_pgp_creata", d.gruppi(x.fingerprint))
            nuovoNome.testo = ""; nuovaEmail.testo = ""
            d.carica()
        }, e => { d.esito = ""; d.errore = e })
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.6) }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: w => w.accepted = true }
    Keys.onEscapePressed: chiudi()

    component Riga: Item {
        id: riga
        property string etichetta: ""
        default property alias controllo: posto.data
        width: parent ? parent.width : 0
        height: Math.max(34, posto.childrenRect.height)
        Text {
            width: 150
            anchors.verticalCenter: parent.verticalCenter
            wrapMode: Text.Wrap
            text: riga.etichetta
            color: Core.c.dim_text
            font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 1)
        }
        Item { id: posto; x: 160; width: riga.width - 160; height: childrenRect.height }
    }
    component Spunta: Rectangle {
        property bool acceso: false
        width: 16; height: 16
        color: acceso ? Core.alfa(Core.c.accent, 0.25) : "transparent"
        border.width: 1
        border.color: acceso ? Core.c.accent : Core.c.inactive_line
        Text { anchors.centerIn: parent; visible: parent.acceso; text: "✓"; color: Core.c.accent; font.pixelSize: Core.px(12, "titles"); font.bold: true }
    }
    // una chiave: nomi, impronta, stato
    component VoceChiave: Item {
        id: vc
        property var k: ({})
        height: Math.max(44, testi.implicitHeight + 10)
        Column {
            id: testi
            x: d.sezione === "cifra" ? 34 : 10; y: 5
            width: parent.width - x - statoChiave.width - 16
            spacing: 2
            Text {
                width: parent.width; elide: Text.ElideRight
                text: (vc.k.uids || []).join("  ·  ") || vc.k.keyid
                color: Core.c.text
                font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
            }
            Text {
                width: parent.width; elide: Text.ElideRight
                text: d.gruppi(vc.k.fingerprint) + "  ·  " + vc.k.algo
                      + (vc.k.expires ? "  ·  " + Core.tr("ui.fm_pgp_scade", Qt.formatDate(new Date(vc.k.expires * 1000), "d MMM yyyy")) : "")
                color: Core.c.dim_text
                font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
            }
        }
        Text {
            id: statoChiave
            anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
            text: d.stato(vc.k).t
            color: d.stato(vc.k).c
            font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
        }
    }

    Smussato {
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 700)
        height: Math.min(parent.height - 40, corpo.implicitHeight + 150)
        riempimento: Core.c.surface
        linea: Core.alfa(Core.c.accent, 0.8)
        Text {
            x: 20; y: 18
            text: "OPENPGP"
            color: Core.c.accent
            font.family: Core.car(14, "titles"); font.pixelSize: Core.px(14, "titles"); font.hintingPreference: Core.nitido(14, "titles"); font.letterSpacing: Core.passo(14, "titles", "", 3); font.bold: true
        }
        // sezioni
        Row {
            x: 140; y: 12
            spacing: 2
            Repeater {
                model: ["cifra", "decifra", "chiavi"]
                Item {
                    required property string modelData
                    width: etSez.implicitWidth + 24; height: Core.alto(30)
                    Text {
                        id: etSez
                        anchors.centerIn: parent
                        text: Core.tr("ui.fm_pgp_sez_" + parent.modelData)
                        color: d.sezione === parent.modelData ? Core.c.accent : (zonaSez.containsMouse ? Core.c.text : Core.c.dim_text)
                        font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                    }
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width; height: 2
                        color: d.sezione === parent.modelData ? Core.c.accent : (zonaSez.containsMouse ? Core.alfa(Core.c.accent, 0.4) : "transparent")
                    }
                    MouseArea { id: zonaSez; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: d.sezione = parent.modelData }
                }
            }
        }
        Flickable {
            BarraScorrimento {}
            id: scorre
            anchors { fill: parent; topMargin: 56; leftMargin: 20; rightMargin: 20; bottomMargin: 64 }
            contentHeight: corpo.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: corpo
                width: scorre.width
                spacing: 10

                Text {
                    visible: d.sezione !== "chiavi"
                    width: parent.width
                    wrapMode: Text.WrapAnywhere
                    maximumLineCount: 3
                    elide: Text.ElideRight
                    text: d.percorsi.length ? d.percorsi.map(d.nomeDi).join(", ") : Core.tr("ui.fm_pgp_niente")
                    color: d.percorsi.length ? Core.c.text : Core.c.dim_text
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                }

                // ------------------------------------------------- cifra
                Text {
                    visible: d.sezione === "cifra"
                    text: Core.tr("ui.fm_pgp_destinatari", d.quanteScelte)
                    color: Core.c.dim_text
                    font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 1)
                }
                CampoTesto {
                    id: cerca
                    visible: d.sezione === "cifra" && d.chiavi.length > 6
                    width: parent.width
                    aiuto: Core.tr("ui.fm_pgp_filtra")
                    onTestoChanged: d.filtro = testo.toLowerCase()
                }
                Smussato {
                    visible: d.sezione === "cifra" || d.sezione === "chiavi"
                    width: parent.width
                    height: Math.min(260, Math.max(50, elencoChiavi.contentHeight + 8))
                    smusso: 6
                    riempimento: Core.c.background
                    linea: Core.c.inactive_line
                    ListView {
                        BarraScorrimento {}
                        id: elencoChiavi
                        anchors { fill: parent; margins: 4 }
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: d.chiavi.filter(k => !d.filtro || d.sezione !== "cifra"
                                   || (k.uids || []).join(" ").toLowerCase().indexOf(d.filtro) >= 0 || k.fingerprint.toLowerCase().indexOf(d.filtro) >= 0)
                        delegate: Rectangle {
                            id: rigaK
                            required property var modelData
                            readonly property bool scelta: d.scelte[modelData.fingerprint] === true
                            readonly property bool attiva: d.sezione === "chiavi" || d.usabile(modelData)
                            width: elencoChiavi.width
                            height: voceK.height
                            color: zonaK.containsMouse && rigaK.attiva ? Core.alfa(Core.c.accent, 0.08) : "transparent"
                            opacity: attiva ? 1 : 0.45
                            Spunta {
                                visible: d.sezione === "cifra"
                                x: 10; anchors.verticalCenter: parent.verticalCenter
                                acceso: rigaK.scelta
                            }
                            VoceChiave {
                                id: voceK
                                width: parent.width - (d.sezione === "chiavi" ? 96 : 0)
                                k: rigaK.modelData
                            }
                            MouseArea {
                                id: zonaK
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: d.sezione === "cifra" && rigaK.attiva
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    const s = Object.assign({}, d.scelte)
                                    s[rigaK.modelData.fingerprint] = !rigaK.scelta
                                    d.scelte = s
                                }
                            }
                            Pulsante {
                                visible: d.sezione === "chiavi"
                                anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                                implicitHeight: Core.alto(26); dimensione: 10
                                testo: Core.tr("ui.fm_pgp_esporta")
                                onPremuto: d.esporta(rigaK.modelData)
                            }
                        }
                    }
                    Text {
                        visible: d.chiavi.length === 0
                        anchors.centerIn: parent
                        width: parent.width - 20
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        text: d.caricando ? "…" : Core.tr("ui.fm_pgp_nessuna_chiave")
                        color: Core.c.dim_text
                        font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                    }
                }
                Riga {
                    visible: d.sezione === "cifra"
                    etichetta: Core.tr("ui.fm_pgp_firma")
                    Tendina {
                        width: parent.width
                        latoIcona: 0
                        voci: [{ id: "", text: Core.tr("ui.fm_pgp_senza_firma") }].concat(d.mie.map(k => ({ id: k.fingerprint, text: (k.uids || [])[0] || k.keyid, dettaglio: k.keyid.slice(-8) })))
                        valore: d.firma
                        onScelto: v => d.firma = v
                    }
                }
                Riga {
                    visible: d.sezione === "cifra"
                    etichetta: Core.tr("ui.fm_pgp_contenitore")
                    Tendina {
                        width: parent.width
                        latoIcona: 0
                        voci: [{ id: "auto", text: Core.tr("ui.fm_pgp_auto") }, { id: "zip", text: "zip", dettaglio: Core.tr("ui.fm_pgp_zip_nota") },
                               { id: "tar", text: "tar", dettaglio: "Linux, macOS" }]
                        valore: d.contenitore
                        onScelto: v => d.contenitore = v
                    }
                }
                Riga {
                    visible: d.sezione === "cifra"
                    etichetta: Core.tr("ui.fm_pgp_formato")
                    Tendina {
                        width: parent.width
                        latoIcona: 0
                        voci: [{ id: "bin", text: ".gpg", dettaglio: Core.tr("ui.fm_pgp_binario") }, { id: "asc", text: ".asc", dettaglio: Core.tr("ui.fm_pgp_testo") }]
                        valore: d.testo ? "asc" : "bin"
                        onScelto: v => d.testo = v === "asc"
                    }
                }
                Riga {
                    visible: d.sezione === "cifra"
                    etichetta: Core.tr("ui.fm_pgp_nome_file")
                    CampoTesto { id: nome; width: parent.width }
                }
                Riga {
                    visible: d.sezione !== "chiavi"
                    etichetta: d.sezione === "cifra" ? Core.tr("ui.fm_arc_cartella") : Core.tr("ui.fm_arc_estrai_in")
                    CampoPercorso { id: cartella; width: parent.width; modo: "cartella"; tilde: false }
                }
                Text {
                    visible: d.sezione !== "chiavi"
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: Core.tr(d.sezione === "cifra" ? "ui.fm_pgp_nota_cifra" : "ui.fm_pgp_nota_decifra")
                    color: Core.c.dim_text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }

                // ------------------------------------------------ chiavi
                Text {
                    visible: d.sezione === "chiavi"
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: Core.tr("ui.fm_pgp_nota_chiavi")
                    color: Core.c.dim_text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
                Riga {
                    visible: d.sezione === "chiavi"
                    etichetta: Core.tr("ui.fm_pgp_importa")
                    Row {
                        width: parent.width
                        spacing: 8
                        // il file della chiave: scritto o scelto con il selettore comune
                        CampoPercorso {
                            id: daImportare; width: parent.width - 110; aiuto: Core.tr("ui.fm_pgp_importa_aiuto")
                            modo: "file"; tilde: false
                            inizio: pan && pan.percorso ? pan.percorso : "~"
                            filtro: n => /\.(asc|key|pub|gpg|pgp)$/i.test(n)
                            onInvio: d.importa(daImportare.testo.trim())
                        }
                        Pulsante { implicitHeight: Core.alto(32); dimensione: 11; testo: Core.tr("ui.fm_pgp_importa_bottone"); onPremuto: d.importa(daImportare.testo.trim()) }
                    }
                }
                Riga {
                    visible: d.sezione === "chiavi"
                    etichetta: Core.tr("ui.fm_pgp_nuova")
                    Column {
                        width: parent.width
                        spacing: 6
                        CampoTesto { id: nuovoNome; width: parent.width; aiuto: Core.tr("ui.fm_pgp_nome") }
                        CampoTesto { id: nuovaEmail; width: parent.width; aiuto: Core.tr("ui.fm_pgp_email") }
                        Pulsante { implicitHeight: Core.alto(30); dimensione: 11; testo: Core.tr("ui.fm_pgp_crea"); onPremuto: d.genera() }
                        Text {
                            width: parent.width
                            wrapMode: Text.Wrap
                            text: Core.tr("ui.fm_pgp_nuova_nota")
                            color: Core.c.dim_text
                            font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                        }
                    }
                }

                Text {
                    visible: d.esito !== ""
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: d.esito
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
            Pulsante { implicitHeight: Core.alto(32); dimensione: 12; testo: d.sezione === "chiavi" ? Core.tr("ui.chiudi") : Core.tr("ui.annulla"); onPremuto: d.chiudi() }
            Pulsante {
                visible: d.sezione !== "chiavi"
                implicitHeight: Core.alto(32); dimensione: 12; accento: true
                testo: d.sezione === "cifra" ? Core.tr("ui.fm_cifra") : Core.tr("ui.fm_pgp_decifra")
                onPremuto: d.conferma()
            }
        }
    }
}
