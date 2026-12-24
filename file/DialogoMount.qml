// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Nuovo montaggio (o modifica di uno salvato): SFTP, SMB, NFS, FTP, WebDAV
// o un comando FUSE. Si salva in mounts.toml e compare tra gli host della
// barra laterale; le password non si salvano (si chiedono al montaggio).
import QtQuick

Item {
    id: d
    property bool aperto: false
    property var finestra
    property string vecchio: ""          // nome del montaggio modificato ("" = nuovo)
    property string tipo: "smb"
    property string modoPw: ""           // "" nessuna, "ask" chiesta, "save" nel portachiavi
    property bool eraSalvata: false
    property string auto: ""             // "temp", "", "login", "boot"
    readonly property bool conAvvio: tipo === "smb" || tipo === "nfs" || tipo === "iscsi"
    // montaggio di sistema (systemd, da amministratore)
    readonly property bool sistema: tipo === "iscsi" || auto === "boot"
    readonly property bool conChiave: tipo === "sftp" && (chiave !== "" || chiaveAltra)
    property bool solaLettura: false
    property bool attendi: false
    // iSCSI
    property var bersagli: []
    property var volumi: []
    property string volume: ""
    property string iniziatore: ""
    property string cercando: ""         // "t", "v"
    property bool salvando: false
    readonly property int senzaFS: volumi.filter(v => !v.uuid).length
    component Voce: Text {
        color: Core.c.dim_text
        font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
    }
    component Nota: Text {
        width: parent ? parent.width : 100
        wrapMode: Text.Wrap
        color: Core.c.dim_text
        font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
    }
    component Commuta: Item {
        id: cm
        property string testo: ""
        property bool acceso: false
        signal cambiato()
        width: parent ? parent.width : 200
        height: Math.max(26, tc.implicitHeight)
        Text {
            id: tc
            x: 62; width: parent.width - 62
            anchors.verticalCenter: parent.verticalCenter
            wrapMode: Text.Wrap
            text: cm.testo
            color: Core.c.text
            font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
        }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 50; height: 24; radius: 12
            color: cm.acceso ? Core.alfa(Core.c.accent, 0.25) : Core.c.background
            border.width: 1; border.color: cm.acceso ? Core.c.accent : Core.c.inactive_line
            Rectangle { width: 16; height: 16; radius: 8; y: 4; x: cm.acceso ? 30 : 4; color: cm.acceso ? Core.c.accent : Core.c.dim_text }
        }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: cm.cambiato() }
    }
    function cercaTarget() {
        errore = ""; cercando = "t"; bersagli = []
        Core.richiesta("iscsi_targets", { mount: dati() }, r => {
            d.cercando = ""; d.bersagli = r.targets || []; d.iniziatore = r.initiator || ""
            if (d.bersagli.length === 0) d.errore = Core.tr("ui.fm_mount_nessun_target")
            else if (d.bersagli.length === 1) target.testo = d.bersagli[0].target
        }, e => { d.cercando = ""; d.errore = e })
    }
    function cercaVolumi() {
        errore = ""; cercando = "v"; volumi = []
        Core.richiesta("iscsi_volumes", { mount: dati(), text: segreta.testo }, r => {
            d.cercando = ""; d.volumi = r || []
            const u = d.volumi.filter(v => v.uuid)
            if (u.length === 1) d.volume = u[0].uuid
            else if (d.volumi.length === 0) d.errore = Core.tr("ui.fm_mount_nessun_volume")
        }, e => { d.cercando = ""; d.errore = e })
    }
    property string errore: ""
    // sftp: chiave specifica ("" = default: agente, chiavi di default, ~/.ssh/config)
    property string chiave: ""
    property bool chiaveAltra: false        // un file fuori dall'elenco di ~/.ssh
    property var chiavi: []                 // corewmctl: ssh_keys
    function abbrevia(p) { return p.indexOf(Core.home + "/") === 0 ? "~" + p.slice(Core.home.length) : p }
    function espandi(p) { return p.indexOf("~/") === 0 ? Core.home + p.slice(1) : p }
    readonly property var chiaveScelta: chiavi.find(k => k.path === espandi(chiave)) || null
    // la passphrase serve se la chiave è protetta e non è già nell'agente
    readonly property bool servePassphrase: !!chiaveScelta && chiaveScelta.encrypted && !chiaveScelta.in_agent
    readonly property var vociChiave: [{ id: "", text: Core.tr("ui.fm_mount_chiave_default"), dettaglio: Core.tr("ui.fm_mount_chiave_default_d") }]
        .concat(chiavi.map(k => ({ id: k.path, text: k.name,
            dettaglio: [k.type, k.encrypted ? Core.tr("ui.fm_mount_chiave_protetta") : "", k.in_agent ? Core.tr("ui.fm_mount_chiave_agente") : ""].filter(x => x).join(" · ") })))
        .concat([{ id: "#altra", text: Core.tr("ui.fm_mount_chiave_altra") }])
    function scegliChiave(v) {
        errore = ""
        if (v === "#altra") { chiaveAltra = true; chiave = ""; fileChiave.testo = ""; Qt.callLater(() => fileChiave.input.forceActiveFocus()); return }
        chiaveAltra = false
        chiave = v
        // chiave protetta e non nell'agente: la passphrase si chiede al montaggio
        if (servePassphrase && modoPw === "") modoPw = "ask"
    }
    visible: aperto
    // la tastiera resta nel dialogo aperto
    Modale { attivo: d.aperto }
    z: 58

    readonly property var tipi: [
        { id: "smb", text: "SMB / CIFS", dettaglio: "Windows, Samba" },
        { id: "nfs", text: "NFS", dettaglio: "nfs://" },
        { id: "sftp", text: "SFTP", dettaglio: "sshfs" },
        { id: "iscsi", text: "iSCSI", dettaglio: "SAN" },
        { id: "ftp", text: "FTP", dettaglio: "ftp://" },
        { id: "webdav", text: "WebDAV", dettaglio: "dav://" },
        { id: "webdavs", text: "WebDAV (TLS)", dettaglio: "davs://" },
        { id: "fuse", text: Core.tr("ui.fm_mount_tipo_fuse"), dettaglio: "rclone, s3fs…" }
    ]
    readonly property bool rete: tipo !== "fuse"
    readonly property var porte: ({ smb: 445, nfs: 2049, sftp: 22, ftp: 21, webdav: 80, webdavs: 443, iscsi: 3260 })

    function apri(m) {
        errore = ""
        vecchio = m ? m.name : ""
        tipo = m ? m.type : "smb"
        modoPw = m ? (m.save_password ? "save" : m.ask_password ? "ask" : "") : ""
        eraSalvata = !!m && (!!m.save_password || (!!m.system && !!m.user))
        auto = m ? (m.temporary ? "temp" : m.auto || "") : ""
        segreta.testo = ""
        punto.testo = m && m.system ? (m.point || "") : ""
        opzioni.testo = m ? (m.options || "") : ""
        solaLettura = !!m && !!m.read_only
        attendi = !!m && !!m.wait
        target.testo = m ? (m.target || "") : ""
        volume = m ? (m.volume || "") : ""
        bersagli = []; volumi = []; iniziatore = ""; cercando = ""; salvando = false
        nome.testo = m ? m.name : ""
        indirizzo.testo = m ? (m.address || "") : ""
        porta.testo = m && m.port ? String(m.port) : ""
        percorso.testo = m ? (m.path || "") : ""
        utente.testo = m ? (m.user || "") : ""
        dominio.testo = m ? (m.domain || "") : ""
        comando.testo = m ? (m.command || "") : ""
        chiave = m ? (m.identity_file || "") : ""
        chiaveAltra = false
        fileChiave.testo = chiave
        Core.richiesta("ssh_keys", {}, l => {
            d.chiavi = l || []
            // un file salvato che non è tra le chiavi di ~/.ssh: "Altro file"
            if (d.chiave && !d.chiaveScelta) { d.chiaveAltra = true; fileChiave.testo = d.chiave }
        }, () => d.chiavi = [])
        aperto = true
        Qt.callLater(() => nome.input.forceActiveFocus())
    }
    function chiudi() { aperto = false; if (finestra) finestra.attivo.forceActiveFocus() }
    onApertoChanged: Core.risincronizza()
    onTipoChanged: {
        if (!conAvvio && auto === "boot") auto = "login"
        if (tipo === "iscsi" && auto !== "") auto = "boot"
        Core.risincronizza()
    }

    function dati() {
        return { name: nome.testo.trim(), type: tipo, address: indirizzo.testo.trim(), port: Number(porta.testo) || 0,
                 path: percorso.testo.trim(), user: utente.testo.trim(), domain: dominio.testo.trim(),
                 command: comando.testo.trim(),
                 ask_password: !sistema && rete && tipo !== "nfs" && modoPw === "ask", save_password: !sistema && rete && tipo !== "nfs" && modoPw === "save",
                 auto: auto === "temp" ? "" : auto, temporary: auto === "temp",
                 point: sistema ? punto.testo.trim() : "", options: sistema ? opzioni.testo.trim() : "", read_only: sistema && solaLettura, wait: sistema && attendi,
                 target: target.testo.trim(), volume: volume,
                 identity_file: tipo !== "sftp" ? "" : chiaveAltra ? fileChiave.testo.trim() : abbrevia(chiave) }
    }
    function salva(monta) {
        const m = dati()
        if (porta.testo.trim() !== "" && !/^\d+$/.test(porta.testo.trim())) { porta.errore = true; return }
        // una password nuova serve la prima volta; nelle modifiche vuota = resta quella
        if (!eraSalvata && segreta.testo === "" && (m.save_password || (sistema && m.user))) { errore = Core.tr("ui.fm_mount_pw_manca"); return }
        if (salvando) return
        salvando = true; errore = ""
        Core.richiesta("mount_save", { name: vecchio, mount: m, text: segreta.testo }, s => {
            d.salvando = false
            segreta.testo = ""
            d.aperto = false
            finestra.caricaLuoghi()
            if (monta) finestra.apriMount(s, false)
            else finestra.avviso(Core.tr("ui.fm_mount_salvato", s.name), true)
        }, e => { d.salvando = false; d.errore = e })
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.6) }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: w => w.accepted = true }
    Keys.onEscapePressed: chiudi()

    Smussato {
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 580)
        height: Math.min(parent.height - 40, corpo.implicitHeight + 120)
        riempimento: Core.c.surface
        linea: Core.alfa(Core.c.accent, 0.8)
        Text {
            x: 20; y: 18
            text: (d.vecchio ? Core.tr("ui.fm_mount_modifica") : Core.tr("ui.fm_mount_nuovo")).toUpperCase()
            color: Core.c.accent
            font.family: Core.car(14, "titles"); font.pixelSize: Core.px(14, "titles"); font.hintingPreference: Core.nitido(14, "titles"); font.letterSpacing: Core.passo(14, "titles", "", 3); font.bold: true
        }
        Flickable {
            BarraScorrimento {}
            id: scorre
            anchors { fill: parent; topMargin: 52; leftMargin: 20; rightMargin: 8; bottomMargin: 62 }
            contentHeight: corpo.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: corpo
                width: scorre.width - 12
                spacing: 12
                Row {
                    width: parent.width
                    spacing: 12
                    CampoTesto { id: nome; width: (parent.width - 12) / 2; etichetta: Core.tr("ui.fm_mount_nome").toUpperCase() }
                    Column {
                        width: (parent.width - 12) / 2
                        spacing: 5
                        Text {
                            text: Core.tr("ui.fm_mount_tipo").toUpperCase()
                            color: Core.c.dim_text
                            font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
                        }
                        Tendina {
                            width: parent.width
                            latoIcona: 0
                            voci: d.tipi
                            valore: d.tipo
                            onScelto: v => d.tipo = v
                        }
                    }
                }
                Row {
                    visible: d.rete
                    width: parent.width
                    spacing: 12
                    CampoTesto {
                        id: indirizzo
                        width: parent.width - 112
                        etichetta: Core.tr("ui.fm_mount_indirizzo").toUpperCase()
                        aiuto: Core.tr("ui.fm_mount_indirizzo_aiuto")
                    }
                    CampoTesto {
                        id: porta
                        width: 100
                        etichetta: Core.tr("ui.fm_mount_porta").toUpperCase()
                        Text {
                            parent: porta.input
                            visible: !porta.input.text
                            anchors.verticalCenter: parent.verticalCenter
                            text: String(d.porte[d.tipo] || "")
                            color: Core.c.dim_text
                            font: porta.input.font
                        }
                    }
                }
                CampoTesto {
                    id: percorso
                    visible: d.rete && d.tipo !== "iscsi"
                    width: parent.width
                    etichetta: Core.tr(d.tipo === "smb" ? "ui.fm_mount_condivisione" : d.tipo === "nfs" ? "ui.fm_mount_export" : "ui.fm_mount_percorso").toUpperCase()
                    aiuto: Core.tr("ui.fm_mount_percorso_" + d.tipo)
                }
                Row {
                    visible: d.rete && d.tipo !== "nfs"
                    width: parent.width
                    spacing: 12
                    CampoTesto { id: utente; width: d.tipo === "smb" ? (parent.width - 12) / 2 : parent.width; etichetta: Core.tr(d.tipo === "iscsi" ? "ui.fm_mount_utente_chap" : "ui.fm_mount_utente").toUpperCase() }
                    CampoTesto { id: dominio; visible: d.tipo === "smb"; width: (parent.width - 12) / 2; etichetta: Core.tr("ui.fm_mount_dominio").toUpperCase() }
                }
                // sftp: la chiave da usare
                Row {
                    visible: d.tipo === "sftp"
                    width: parent.width
                    spacing: 12
                    Column {
                        width: d.chiaveAltra ? (parent.width - 12) / 2 : parent.width
                        spacing: 5
                        Text {
                            text: Core.tr("ui.fm_mount_chiave").toUpperCase()
                            color: Core.c.dim_text
                            font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
                        }
                        Tendina {
                            width: parent.width
                            latoIcona: 0
                            larghezzaElenco: Math.max(width, 360)
                            voci: d.vociChiave
                            valore: d.chiaveAltra ? "#altra" : (d.chiaveScelta ? d.chiaveScelta.path : d.chiave)
                            onScelto: v => d.scegliChiave(v)
                        }
                    }
                    CampoPercorso {
                        id: fileChiave
                        modo: "file"; inizio: "~/.ssh"
                        titolo: Core.tr("ui.ssh_scegli_chiave")
                        filtro: n => !/\.pub$/.test(n) && !/^(known_hosts|config|authorized_keys)/.test(n)
                        visible: d.chiaveAltra
                        width: (parent.width - 12) / 2
                        etichetta: Core.tr("ui.fm_mount_chiave_file").toUpperCase()
                        aiuto: Core.tr("ui.fm_mount_chiave_file_aiuto")
                    }
                }
                CampoTesto {
                    id: comando
                    visible: !d.rete
                    width: parent.width
                    etichetta: Core.tr("ui.fm_mount_comando").toUpperCase()
                    aiuto: Core.tr("ui.fm_mount_comando_aiuto")
                }
                // iSCSI: target e volume, letti dal server (da amministratore)
                Column {
                    visible: d.tipo === "iscsi"
                    width: parent.width
                    spacing: 10
                    Row {
                        width: parent.width
                        spacing: 12
                        CampoTesto { id: target; width: parent.width - bTarget.width - 12; etichetta: Core.tr("ui.fm_mount_target").toUpperCase(); onModificato: { d.volumi = []; d.volume = "" } }
                        Pulsante { id: bTarget; y: 21; implicitHeight: Core.alto(34); dimensione: 12; testo: Core.tr(d.cercando === "t" ? "ui.fm_mount_cerco" : "ui.fm_mount_cerca_target"); opacity: d.cercando ? 0.5 : 1; onPremuto: if (!d.cercando) d.cercaTarget() }
                    }
                    Flow {
                        visible: d.bersagli.length > 0
                        width: parent.width
                        spacing: 6
                        Repeater {
                            model: d.bersagli
                            Pulsante {
                                required property var modelData
                                implicitHeight: Core.alto(26); dimensione: 10; contorno: true
                                accento: target.testo === modelData.target
                                testo: modelData.target
                                onPremuto: { target.testo = modelData.target; d.volumi = []; d.volume = "" }
                            }
                        }
                    }
                    Row {
                        width: parent.width
                        spacing: 12
                        Column {
                            width: parent.width - bVolumi.width - 12
                            spacing: 5
                            Voce { text: Core.tr("ui.fm_mount_volume").toUpperCase() }
                            Tendina {
                                width: parent.width
                                latoIcona: 0
                                larghezzaElenco: Math.max(width, 380)
                                voci: (d.volume && !d.volumi.some(v => v.uuid === d.volume) ? [{ id: d.volume, text: "UUID " + d.volume }] : [])
                                    .concat(d.volumi.filter(v => v.uuid).map(v => ({ id: v.uuid, text: (v.label || v.device) + "  ·  " + v.fs, dettaglio: Core.misura(v.size) + "  ·  " + v.uuid })))
                                valore: d.volume
                                onScelto: v => d.volume = v
                            }
                        }
                        Pulsante { id: bVolumi; y: 21; implicitHeight: Core.alto(34); dimensione: 12; testo: Core.tr(d.cercando === "v" ? "ui.fm_mount_cerco" : "ui.fm_mount_cerca_volumi"); opacity: d.cercando || !target.testo ? 0.5 : 1; onPremuto: if (!d.cercando && target.testo) d.cercaVolumi() }
                    }
                    Nota { visible: d.senzaFS > 0; text: Core.tr("ui.fm_mount_senza_fs", d.senzaFS); color: Core.c.maintenance }
                    Nota { visible: d.iniziatore !== ""; text: Core.tr("ui.fm_mount_iniziatore", d.iniziatore) }
                }
                // password: come si tiene
                Row {
                    visible: d.rete && d.tipo !== "nfs"
                    width: parent.width
                    spacing: 12
                    Column {
                        visible: !d.sistema
                        width: (parent.width - 12) / 2
                        spacing: 5
                        Voce { text: Core.tr(d.conChiave ? "ui.fm_mount_passphrase" : "ui.fm_mount_password").toUpperCase() }
                        Tendina {
                            width: parent.width
                            latoIcona: 0
                            voci: [{ id: "", text: Core.tr("ui.fm_mount_pw_nessuna") }, { id: "ask", text: Core.tr("ui.fm_mount_pw_chiedi") }, { id: "save", text: Core.tr("ui.fm_mount_pw_salva"), dettaglio: Core.tr("ui.fm_mount_pw_salva_d") }]
                            valore: d.modoPw
                            onScelto: v => d.modoPw = v
                        }
                    }
                    CampoTesto {
                        id: segreta
                        visible: d.sistema ? utente.testo !== "" : d.modoPw === "save"
                        width: d.sistema ? parent.width : (parent.width - 12) / 2
                        etichetta: Core.tr(d.tipo === "iscsi" ? "ui.fm_mount_chap" : d.conChiave ? "ui.fm_mount_passphrase" : "ui.fm_mount_password").toUpperCase()
                        aiuto: d.vecchio && d.eraSalvata ? Core.tr("ui.fm_mount_pw_uguale") : ""
                        input.echoMode: TextInput.Password
                        input.inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                    }
                }
                // quando si collega
                Column {
                    width: parent.width
                    spacing: 5
                    Voce { text: Core.tr("ui.fm_mount_ricollega").toUpperCase() }
                    Flow {
                        width: parent.width
                        spacing: 6
                        Repeater {
                            model: [["temp", "ui.fm_mount_auto_temp"], ["", "ui.fm_mount_auto_mano"], ["login", "ui.fm_mount_auto_login"], ["boot", "ui.fm_mount_auto_boot"]]
                                .filter(x => x[0] !== "boot" || d.conAvvio).filter(x => d.tipo !== "iscsi" || x[0] === "" || x[0] === "boot")
                            Pulsante {
                                required property var modelData
                                implicitHeight: Core.alto(28); dimensione: 11
                                accento: d.auto === modelData[0]
                                testo: Core.tr(modelData[1])
                                onPremuto: d.auto = modelData[0]
                            }
                        }
                    }
                    Nota { text: Core.tr("ui.fm_mount_auto_d_" + (d.auto || "mano")) }
                }
                // montaggi di sistema
                CampoTesto {
                    id: punto
                    visible: d.sistema
                    width: parent.width
                    etichetta: Core.tr("ui.fm_mount_punto").toUpperCase()
                    aiuto: Core.tr("ui.fm_mount_punto_aiuto")
                }
                Row {
                    visible: d.sistema
                    width: parent.width
                    spacing: 12
                    Column {
                        width: (parent.width - 12) / 2
                        spacing: 8
                        Commuta { testo: Core.tr("ui.fm_mount_sola_lettura"); acceso: d.solaLettura; onCambiato: d.solaLettura = !d.solaLettura }
                        Commuta { testo: Core.tr("ui.fm_mount_attendi"); acceso: d.attendi; onCambiato: d.attendi = !d.attendi }
                    }
                    CampoTesto { id: opzioni; width: (parent.width - 12) / 2; etichetta: Core.tr("ui.fm_mount_opzioni").toUpperCase(); aiuto: d.tipo === "smb" ? "vers=3.1.1,seal" : d.tipo === "nfs" ? "vers=4.2,nconnect=4" : "noatime" }
                }
                Nota { visible: d.sistema; text: Core.tr(d.attendi ? "ui.fm_mount_attendi_si" : "ui.fm_mount_attendi_no") }
                Text {
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: d.tipo === "sftp" && d.servePassphrase && d.modoPw === "" ? Core.tr("ui.fm_mount_nota_passphrase")
                        : Core.tr(d.tipo === "sftp" ? "ui.fm_mount_nota_sftp" : d.tipo === "fuse" ? "ui.fm_mount_nota_fuse" : d.tipo === "iscsi" ? "ui.fm_mount_nota_iscsi" : d.sistema ? "ui.fm_mount_nota_sistema" : "ui.fm_mount_nota_gvfs")
                    color: d.tipo === "sftp" && d.servePassphrase && d.modoPw === "" ? Core.c.maintenance : Core.c.dim_text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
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
            Pulsante { implicitHeight: Core.alto(32); dimensione: 12; testo: Core.tr("ui.fm_mount_salva"); onPremuto: d.salva(false) }
            Pulsante { implicitHeight: Core.alto(32); dimensione: 12; accento: true; testo: Core.tr(d.salvando ? "ui.fm_mount_salvo" : "ui.fm_mount_salva_monta"); onPremuto: d.salva(true) }
        }
    }
}
