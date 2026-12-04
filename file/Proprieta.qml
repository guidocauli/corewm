// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Proprietà di uno o più elementi: generale (tipo, posizione, dimensione
// totale), permessi (griglia rwx, ottale, ricorsivo), ACL (getfacl/setfacl,
// anche su un host) e checksum (md5, sha1, sha256, sha512, con confronto).
import QtQuick

Item {
    id: pr
    property var finestra
    property bool aperto: false
    property string luogo: ""
    property var voci: []
    readonly property var prima: voci.length ? voci[0] : null
    readonly property bool una: voci.length === 1
    property string scheda: "generale"
    property var conteggio: null
    property var dettagli: null
    property string modo: "644"
    property string modoIniziale: "644"
    property bool ricorsivo: false
    property string acl: ""
    property string erroreAcl: ""
    property string algoritmo: "sha256"
    property string somma: ""
    property bool calcolo: false
    signal chiuso()
    visible: aperto
    z: 55

    function apri(l, v) {
        luogo = l; voci = v; scheda = "generale"
        conteggio = null; dettagli = null; acl = ""; erroreAcl = ""; somma = ""; calcolo = false; ricorsivo = false
        aperto = true
        tasti.forceActiveFocus()
        const percorsi = v.map(x => x.path)
        Core.richiesta("stat", { place: l, paths: percorsi }, d => {
            pr.dettagli = d
            pr.modo = pr.modoIniziale = d[0].mode
            ottale.testo = pr.modo
        }, e => pr.finestra.avviso(e))
        Core.richiesta("size", { place: l, paths: percorsi }, d => pr.conteggio = d, e => pr.conteggio = { error: e })
    }
    function chiudi() { aperto = false; chiuso() }
    onApertoChanged: if (aperto) Core.risincronizza()
    onSchedaChanged: Core.risincronizza()
    onModoChanged: if (ottale.testo !== modo) ottale.testo = modo
    function caricaAcl() {
        erroreAcl = ""
        Core.richiesta("acl", { place: luogo, path: prima.path }, d => pr.acl = d.text, e => pr.erroreAcl = e)
    }
    function calcola(a) {
        algoritmo = a; somma = ""; calcolo = true
        const p = prima.path
        Core.richiesta("checksum", { place: luogo, path: p, algorithm: a }, d => { if (pr.prima && pr.prima.path === p && pr.algoritmo === d.algorithm) { pr.somma = d.value; pr.calcolo = false } },
                       e => { pr.calcolo = false; pr.somma = ""; pr.finestra.avviso(e) })
    }
    // un bit della griglia dei permessi
    function bit(chi, quale) { return (parseInt(modo.slice(-3)[chi], 8) & quale) !== 0 }
    function cambiaBit(chi, quale) {
        const s = modo.length > 3 ? modo.slice(0, modo.length - 3) : ""
        const t = modo.slice(-3).split("").map(Number)
        t[chi] ^= quale
        modo = s + t.join("")
    }
    function applicaModo() {
        Core.richiesta("chmod", { place: luogo, paths: voci.map(v => v.path), mode: modo, recursive: ricorsivo },
            () => { pr.modoIniziale = pr.modo; pr.finestra.avviso(Core.tr("ui.fm_permessi_applicati"), true) }, e => pr.finestra.avviso(e))
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.6) }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: pr.chiudi(); onWheel: w => w.accepted = true }
    Item { id: tasti; Keys.onEscapePressed: pr.chiudi() }
    Keys.onEscapePressed: chiudi()

    Smussato {
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 600)
        height: Math.min(parent.height - 40, 520)
        riempimento: Core.c.surface
        linea: Core.alfa(Core.c.accent, 0.8)
        MouseArea { anchors.fill: parent }

        // testata
        Row {
            id: testa
            x: 18; y: 16
            spacing: 12
            Icona { lato: 40; source: pr.prima ? Core.iconaDi(pr.prima, 40) : "" }
            Column {
                width: 480
                anchors.verticalCenter: parent.verticalCenter
                Text {
                    width: parent.width
                    elide: Text.ElideMiddle
                    text: pr.una ? pr.prima.name : Core.trN("ui.fm_n_elementi", pr.voci.length)
                    color: Core.c.accent
                    font.family: Core.fontMono; font.pixelSize: 15; font.bold: true
                }
                Text {
                    width: parent.width
                    elide: Text.ElideLeft
                    text: (pr.luogo ? pr.luogo + ":" : "") + (pr.prima ? (pr.prima.path.replace(/\/[^\/]*$/, "") || "/") : "")
                    color: Core.c.dim_text
                    font.family: Core.fontMono; font.pixelSize: 11
                }
            }
        }
        // schede
        Row {
            id: schede
            x: 18; y: testa.y + testa.height + 12
            spacing: 6
            Repeater {
                model: [{ id: "generale", t: "ui.fm_generale" }, { id: "permissions", t: "ui.fm_permessi" },
                        { id: "acl", t: "ui.fm_acl" }, { id: "checksum", t: "ui.fm_checksum" }]
                Pulsante {
                    required property var modelData
                    visible: modelData.id === "generale" || modelData.id === "permissions" || (pr.una && (modelData.id === "acl" || !pr.prima.dir))
                    implicitHeight: 28; dimensione: 11
                    testo: Core.tr(modelData.t)
                    accento: pr.scheda === modelData.id
                    onPremuto: {
                        pr.scheda = modelData.id
                        if (modelData.id === "acl" && !pr.acl) pr.caricaAcl()
                    }
                }
            }
        }
        Rectangle { x: 18; y: schede.y + schede.height + 8; width: parent.width - 36; height: 1; color: Core.c.inactive_line }

        Item {
            id: corpo
            anchors { left: parent.left; right: parent.right; top: schede.bottom; bottom: piede.top; margins: 18; topMargin: 18 }
            clip: true

            // --- generale ---
            Grid {
                visible: pr.scheda === "generale"
                columns: 2
                columnSpacing: 16
                rowSpacing: 7
                Repeater {
                    model: {
                        if (!pr.prima) return []
                        const v = pr.dettagli && pr.una ? pr.dettagli[0] : pr.prima
                        const c = pr.conteggio
                        const dim = !c ? Core.tr("ui.fm_calcolo") : c.error ? c.error
                            : Core.misura(c.byte) + "  (" + Number(c.byte).toLocaleString(Qt.locale(), "f", 0) + " B)"
                              + (c.folders || c.file > 1 ? "  ·  " + Core.tr("ui.fm_file_cartelle", c.file, c.folders) : "")
                        const r = []
                        if (pr.una) {
                            r.push([Core.tr("ui.fm_col_type"), v.dir ? Core.tr("ui.fm_cartella") + (v.type === "link" ? " (link)" : "") : v.mime])
                            if (v.destination) r.push([Core.tr("ui.fm_destinazione"), v.destination + (v.broken ? "  ✕" : "")])
                        }
                        r.push([Core.tr("ui.fm_col_size"), dim])
                        if (pr.una) {
                            r.push([Core.tr("ui.fm_col_date"), Qt.formatDateTime(new Date(v.changed * 1000), "yyyy-MM-dd hh:mm:ss")])
                            if (v.created) r.push([Core.tr("ui.fm_col_created"), Qt.formatDateTime(new Date(v.created * 1000), "yyyy-MM-dd hh:mm:ss")])
                            r.push([Core.tr("ui.fm_col_owner"), v.owner + ":" + v.group])
                            r.push([Core.tr("ui.fm_col_permissions"), v.permissions + "  (" + v.mode + ")"])
                        }
                        r.push([Core.tr("ui.fm_luogo"), pr.luogo || Core.tr("ui.fm_questo_pc")])
                        return r
                    }
                    delegate: Repeater {
                        required property var modelData
                        model: modelData
                        Text {
                            required property var modelData
                            required property int index
                            width: index === 0 ? 130 : corpo.width - 150
                            wrapMode: Text.WrapAnywhere
                            text: index === 0 ? modelData.toUpperCase() : modelData
                            color: index === 0 ? Core.c.dim_text : Core.c.text
                            font.family: index === 0 ? Core.fontTitoli : Core.fontMono
                            font.pixelSize: index === 0 ? 10 : 12
                            font.letterSpacing: index === 0 ? 2 : 0
                        }
                    }
                }
            }

            // --- permessi ---
            Column {
                visible: pr.scheda === "permissions"
                width: corpo.width
                spacing: 10
                Grid {
                    columns: 4
                    columnSpacing: 18
                    rowSpacing: 8
                    Repeater {
                        model: ["", "ui.fm_lettura", "ui.fm_scrittura", "ui.fm_esecuzione",
                                "ui.fm_proprietario", "0:4", "0:2", "0:1",
                                "ui.fm_gruppo", "1:4", "1:2", "1:1",
                                "ui.fm_altri", "2:4", "2:2", "2:1"]
                        Item {
                            required property string modelData
                            required property int index
                            width: index % 4 === 0 ? 120 : 90
                            height: 26
                            readonly property bool casella: modelData.indexOf(":") > 0
                            readonly property int chi: casella ? Number(modelData[0]) : 0
                            readonly property int quale: casella ? Number(modelData.slice(2)) : 0
                            Text {
                                visible: !parent.casella
                                anchors.verticalCenter: parent.verticalCenter
                                text: parent.modelData ? Core.tr(parent.modelData).toUpperCase() : ""
                                color: Core.c.dim_text
                                font.family: Core.fontTitoli; font.pixelSize: 10; font.letterSpacing: 2
                            }
                            Rectangle {
                                visible: parent.casella
                                anchors.verticalCenter: parent.verticalCenter
                                width: 20; height: 20
                                color: parent.casella && pr.bit(parent.chi, parent.quale) ? Core.c.accent : "transparent"
                                border.width: 1
                                border.color: Core.c.accent
                                MouseArea {
                                    anchors { fill: parent; margins: -4 }
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: pr.cambiaBit(parent.parent.chi, parent.parent.quale)
                                }
                            }
                        }
                    }
                }
                Row {
                    spacing: 10
                    CampoTesto {
                        id: ottale
                        width: 120
                        etichetta: Core.tr("ui.fm_ottale")
                        onModificato: if (/^[0-7]{3,4}$/.test(testo) && testo !== pr.modo) pr.modo = testo
                    }
                    Column {
                        anchors.bottom: parent.bottom
                        spacing: 4
                        Row {
                            spacing: 8
                            visible: pr.voci.some(v => v.dir)
                            Rectangle {
                                width: 16; height: 16
                                anchors.verticalCenter: parent.verticalCenter
                                color: pr.ricorsivo ? Core.c.accent : "transparent"
                                border.width: 1; border.color: Core.c.accent
                                MouseArea { anchors.fill: parent; onClicked: pr.ricorsivo = !pr.ricorsivo }
                            }
                            Text {
                                text: Core.tr("ui.fm_ricorsivo")
                                color: Core.c.text
                                font.family: Core.fontMono; font.pixelSize: 12
                            }
                        }
                        Pulsante {
                            implicitHeight: 30; dimensione: 11
                            accento: pr.modo !== pr.modoIniziale || pr.ricorsivo
                            testo: Core.tr("ui.fm_applica")
                            onPremuto: pr.applicaModo()
                        }
                    }
                }
                Text {
                    width: corpo.width
                    wrapMode: Text.Wrap
                    text: Core.tr("ui.fm_permessi_aiuto")
                    color: Core.c.dim_text
                    font.family: Core.fontMono; font.pixelSize: 10
                }
            }

            // --- ACL ---
            Column {
                visible: pr.scheda === "acl"
                width: corpo.width
                spacing: 10
                Smussato {
                    width: corpo.width
                    height: 160
                    smusso: 6
                    riempimento: Core.c.background
                    Flickable {
                        anchors { fill: parent; margins: 10 }
                        contentHeight: testoAcl.implicitHeight
                        contentWidth: testoAcl.implicitWidth
                        clip: true
                        Text {
                            id: testoAcl
                            text: pr.erroreAcl || pr.acl || Core.tr("ui.fm_calcolo")
                            color: pr.erroreAcl ? Core.c.critical : Core.c.text
                            font.family: Core.fontMono; font.pixelSize: 12
                        }
                    }
                }
                Row {
                    spacing: 8
                    CampoTesto {
                        id: voceAcl
                        width: 240
                        etichetta: Core.tr("ui.fm_voce_acl")
                        aiuto: Core.tr("ui.fm_voce_acl_aiuto")
                    }
                    Pulsante {
                        anchors.top: parent.top; anchors.topMargin: 20
                        implicitHeight: 32; dimensione: 11
                        testo: Core.tr("ui.fm_aggiungi")
                        onPremuto: Core.richiesta("setacl", { place: pr.luogo, path: pr.prima.path, entry: voceAcl.testo, recursive: pr.ricorsivo },
                            () => { voceAcl.testo = ""; pr.caricaAcl() }, e => pr.erroreAcl = e)
                    }
                    Pulsante {
                        anchors.top: parent.top; anchors.topMargin: 20
                        implicitHeight: 32; dimensione: 11
                        colore: Core.c.critical
                        testo: Core.tr("ui.fm_togli")
                        onPremuto: Core.richiesta("setacl", { place: pr.luogo, path: pr.prima.path, entry: "-x:" + voceAcl.testo.replace(/:[rwxX-]*$/, ""), recursive: pr.ricorsivo },
                            () => { voceAcl.testo = ""; pr.caricaAcl() }, e => pr.erroreAcl = e)
                    }
                }
            }

            // --- checksum ---
            Column {
                visible: pr.scheda === "checksum"
                width: corpo.width
                spacing: 10
                Row {
                    spacing: 6
                    Repeater {
                        model: ["md5", "sha1", "sha256", "sha512"]
                        Pulsante {
                            required property string modelData
                            implicitHeight: 28; dimensione: 11
                            testo: modelData.toUpperCase()
                            accento: pr.algoritmo === modelData && (pr.somma !== "" || pr.calcolo)
                            onPremuto: pr.calcola(modelData)
                        }
                    }
                }
                Smussato {
                    width: corpo.width
                    height: Math.max(40, valore.implicitHeight + 20)
                    smusso: 6
                    riempimento: Core.c.background
                    Text {
                        id: valore
                        x: 10; width: parent.width - 20
                        anchors.verticalCenter: parent.verticalCenter
                        wrapMode: Text.WrapAnywhere
                        text: pr.calcolo ? Core.tr("ui.fm_calcolo") : (pr.somma || Core.tr("ui.fm_scegli_algoritmo"))
                        color: pr.somma ? Core.c.text : Core.c.dim_text
                        font.family: Core.fontMono; font.pixelSize: 12
                    }
                }
                Row {
                    spacing: 8
                    CampoTesto {
                        id: confronto
                        width: corpo.width - 110
                        etichetta: Core.tr("ui.fm_confronta")
                    }
                    Pulsante {
                        anchors.top: parent.top; anchors.topMargin: 20
                        implicitHeight: 32; dimensione: 11
                        enabled: pr.somma !== ""
                        testo: Core.tr("ui.fm_copia")
                        onPremuto: Core.copiaTesto(pr.somma)
                    }
                }
                Text {
                    visible: confronto.testo.trim() !== "" && pr.somma !== ""
                    text: confronto.testo.trim().toLowerCase() === pr.somma ? "✓ " + Core.tr("ui.fm_coincide") : "✕ " + Core.tr("ui.fm_non_coincide")
                    color: confronto.testo.trim().toLowerCase() === pr.somma ? Core.c.accent : Core.c.critical
                    font.family: Core.fontMono; font.pixelSize: 12; font.bold: true
                }
            }
        }
        Row {
            id: piede
            anchors { right: parent.right; bottom: parent.bottom; margins: 16 }
            Pulsante { implicitHeight: 32; dimensione: 12; testo: Core.tr("ui.chiudi"); accento: true; onPremuto: pr.chiudi() }
        }
    }
}
