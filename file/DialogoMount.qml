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
    property bool chiedi: false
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
        if (servePassphrase) chiedi = true
    }
    visible: aperto
    // la tastiera resta nel dialogo aperto
    Modale { attivo: d.aperto }
    z: 58

    readonly property var tipi: [
        { id: "smb", text: "SMB / CIFS", dettaglio: "Windows, Samba" },
        { id: "nfs", text: "NFS", dettaglio: "nfs://" },
        { id: "sftp", text: "SFTP", dettaglio: "sshfs" },
        { id: "ftp", text: "FTP", dettaglio: "ftp://" },
        { id: "webdav", text: "WebDAV", dettaglio: "dav://" },
        { id: "webdavs", text: "WebDAV (TLS)", dettaglio: "davs://" },
        { id: "fuse", text: Core.tr("ui.fm_mount_tipo_fuse"), dettaglio: "rclone, s3fs…" }
    ]
    readonly property bool rete: tipo !== "fuse"
    readonly property var porte: ({ smb: 445, nfs: 2049, sftp: 22, ftp: 21, webdav: 80, webdavs: 443 })

    function apri(m) {
        errore = ""
        vecchio = m ? m.name : ""
        tipo = m ? m.type : "smb"
        chiedi = m ? !!m.ask_password : false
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
    onTipoChanged: Core.risincronizza()

    function dati() {
        return { name: nome.testo.trim(), type: tipo, address: indirizzo.testo.trim(), port: Number(porta.testo) || 0,
                 path: percorso.testo.trim(), user: utente.testo.trim(), domain: dominio.testo.trim(),
                 command: comando.testo.trim(), ask_password: chiedi,
                 identity_file: tipo !== "sftp" ? "" : chiaveAltra ? fileChiave.testo.trim() : abbrevia(chiave) }
    }
    function salva(monta) {
        const m = dati()
        if (porta.testo.trim() !== "" && !/^\d+$/.test(porta.testo.trim())) { porta.errore = true; return }
        Core.richiesta("mount_save", { name: vecchio, mount: m }, s => {
            d.aperto = false
            finestra.caricaLuoghi()
            if (monta) finestra.apriMount(s, false)
            else finestra.avviso(Core.tr("ui.fm_mount_salvato", s.name), true)
        }, e => d.errore = e)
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
            anchors { fill: parent; topMargin: 52; leftMargin: 20; rightMargin: 20; bottomMargin: 62 }
            contentHeight: corpo.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: corpo
                width: scorre.width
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
                    visible: d.rete
                    width: parent.width
                    etichetta: Core.tr(d.tipo === "smb" ? "ui.fm_mount_condivisione" : d.tipo === "nfs" ? "ui.fm_mount_export" : "ui.fm_mount_percorso").toUpperCase()
                    aiuto: Core.tr("ui.fm_mount_percorso_" + d.tipo)
                }
                Row {
                    visible: d.rete && d.tipo !== "nfs"
                    width: parent.width
                    spacing: 12
                    CampoTesto { id: utente; width: d.tipo === "smb" ? (parent.width - 12) / 2 : parent.width; etichetta: Core.tr("ui.fm_mount_utente").toUpperCase() }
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
                // password chiesta al montaggio
                Item {
                    visible: d.rete && d.tipo !== "nfs"
                    width: parent.width
                    height: Math.max(26, testoChiedi.implicitHeight)
                    Text {
                        id: testoChiedi
                        width: parent.width - 70
                        anchors.verticalCenter: parent.verticalCenter
                        wrapMode: Text.Wrap
                        text: d.tipo === "sftp" && (d.chiave || d.chiaveAltra) ? Core.tr("ui.fm_mount_chiedi_passphrase") : Core.tr("ui.fm_mount_chiedi_password")
                        color: Core.c.text
                        font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                    }
                    Rectangle {
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        width: 52; height: Core.alto(26); radius: 13
                        color: d.chiedi ? Core.alfa(Core.c.accent, 0.25) : Core.c.background
                        border.width: 1
                        border.color: d.chiedi ? Core.c.accent : Core.c.inactive_line
                        Rectangle {
                            width: 18; height: 18; radius: 9; y: 4
                            x: d.chiedi ? parent.width - width - 4 : 4
                            color: d.chiedi ? Core.c.accent : Core.c.dim_text
                            Behavior on x { NumberAnimation { duration: Core.anim } }
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: d.chiedi = !d.chiedi }
                    }
                }
                Text {
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: d.tipo === "sftp" && d.servePassphrase && !d.chiedi ? Core.tr("ui.fm_mount_nota_passphrase")
                        : Core.tr(d.tipo === "sftp" ? "ui.fm_mount_nota_sftp" : d.tipo === "fuse" ? "ui.fm_mount_nota_fuse" : "ui.fm_mount_nota_gvfs")
                    color: d.tipo === "sftp" && d.servePassphrase && !d.chiedi ? Core.c.maintenance : Core.c.dim_text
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
            Pulsante { implicitHeight: Core.alto(32); dimensione: 12; accento: true; testo: Core.tr("ui.fm_mount_salva_monta"); onPremuto: d.salva(true) }
        }
    }
}
