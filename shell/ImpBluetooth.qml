// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Bluetooth, su BlueZ (corewmctl bt): adattatore acceso o
// spento, dispositivi abbinati (connetti, si ricollega da solo, uscita audio,
// batteria, dimentica), ricerca e abbinamento dei dispositivi vicini.
import QtQuick
import Quickshell
import Quickshell.Io

Flickable {
    BarraScorrimento { fuori: 8 }
    onContentYChanged: Core.segnaScorrimento()
    id: imp
    contentHeight: col.implicitHeight
    clip: true

    // { available, error?, adapter: { present, name, address, powered, … }, devices: [...] }
    property var stato: null
    property bool cercando: false
    property bool senzaNome: false     // anche i dispositivi senza nome
    property string inCorso: ""        // MAC dell'operazione in corso
    property string errore: ""
    property string erroreDi: ""
    property string daDimenticare: ""
    property string avviso: ""          // riuscito, ma con qualcosa da sapere
    readonly property bool visibile: Core.impostazioniAperte && Core.sezione === "bluetooth"
    readonly property bool disponibile: !!(stato && stato.available)
    readonly property var adattatore: disponibile ? stato.adapter : null
    readonly property bool acceso: !!(adattatore && adattatore.present && adattatore.powered)
    readonly property var abbinati: acceso ? stato.devices.filter(d => d.paired) : []
    readonly property var vicini: acceso ? stato.devices.filter(d => !d.paired && (imp.senzaNome || !d.unnamed)) : []

    Process {
        id: procStato
        command: [Core.ctl, "--json", "bt", "status"]
        stdout: StdioCollector {
            onStreamFinished: { try { imp.stato = JSON.parse(text) } catch (e) { imp.stato = { available: false, reason: "error", error: "" } } }
        }
    }
    function aggiorna() { if (!procStato.running) procStato.running = true }
    // ogni 5 s con la pagina aperta (ogni 2 s durante la ricerca)
    Timer {
        interval: imp.cercando ? 2000 : 5000; running: imp.visibile; repeat: true; triggeredOnStart: true
        onTriggered: imp.aggiorna()
    }

    Process {
        id: procCerca
        command: [Core.ctl, "--json", "bt", "scan", "30"]
        onExited: { imp.cercando = false; imp.aggiorna() }
    }
    function cerca() {
        if (procCerca.running) return
        cercando = true
        procCerca.running = true
    }

    Process {
        id: procAzione
        property string di: ""
        stderr: StdioCollector {
            onStreamFinished: if (text.trim()) { imp.errore = text.trim().replace(/^corewmctl:\s*/, ""); imp.erroreDi = procAzione.di }
        }
        stdout: SplitParser {
            onRead: riga => { try { imp.avviso = JSON.parse(riga).warning || "" } catch (e) { } }
        }
        onExited: (esito, st) => {
            if (esito === 0 && imp.erroreDi === procAzione.di) imp.errore = ""
            imp.inCorso = ""
            procStato.running = false
            procStato.running = true
        }
    }
    function esegui(di, argv) {
        if (procAzione.running) return
        errore = ""
        erroreDi = ""
        avviso = ""
        inCorso = di
        // la ricerca in corso rallenta l'abbinamento: la ferma solo chi l'ha avviata
        if (argv[0] === "pair" && procCerca.running) procCerca.running = false
        procAzione.di = di
        procAzione.command = [Core.ctl, "--json", "bt"].concat(argv)
        procAzione.running = true
    }

    // l'abbinamento in corso si ferma chiudendo chi l'ha chiesto
    function ferma() { if (procAzione.running) procAzione.running = false }
    // BlueZ mancante: si installa, poi si attiva
    Connections {
        target: Core
        function onPkgFinito() {
            if (Core.pkgEsito === "bluetooth") imp.esegui("enable", ["enable"])
            else if (Core.pkgErrore !== "" && imp.visibile) { imp.errore = Core.pkgErrore; imp.erroreDi = "enable" }
        }
    }

    // il tipo dal nome dell'icona di BlueZ
    function tipo(icona) {
        const k = ({ "audio-headset": "ui.bt_cuffie", "audio-headphones": "ui.bt_cuffie", "audio-card": "ui.bt_altoparlante",
                     "input-mouse": "ui.bt_mouse", "input-keyboard": "ui.bt_tastiera", "input-gaming": "ui.bt_controller",
                     "input-tablet": "ui.bt_tavoletta", "phone": "ui.bt_telefono", "computer": "ui.bt_computer" })[icona]
        return k ? Core.tr(k) : ""
    }
    // l'icona del tipo se il tema ce l'ha, poi una vicina, poi quella del Bluetooth
    readonly property var vicine: ({ "audio-headset": "audio-headphones", "audio-headphones": "audio-headset", "audio-card": "audio-speakers",
                                     "input-gaming": "input-gamepad", "phone": "smartphone" })
    function iconaDi(icona) {
        return (icona && (Core.iconaPerNome(icona) || (vicine[icona] && Core.iconaPerNome(vicine[icona]))))
               || Core.iconaPerNome("bluetooth") || Core.icona("bluetooth")
    }

    component Riga: Text {
        color: Core.c.text
        font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
        elide: Text.ElideRight
    }
    component Nota: Text {
        color: Core.c.dim_text
        font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        wrapMode: Text.WordWrap
    }
    component Errore: Text {
        color: Core.c.critical
        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        wrapMode: Text.WordWrap
    }

    Column {
        id: col
        width: parent.width
        spacing: 14

        // --- adattatore -----------------------------------------------------
        Titoletto { width: col.width; testo: "ui.bt_adattatore" }
        Nota {
            width: col.width
            visible: imp.stato !== null && (!imp.disponibile || !imp.adattatore.present)
            color: Core.c.text; font.pixelSize: Core.px(13, "titles")
            text: {
                if (!imp.stato) return ""
                if (!imp.disponibile) return imp.stato.reason === "missing" ? Core.tr("ui.bt_manca") : imp.stato.reason === "inactive" ? Core.tr("ui.bt_servizio_fermo") : imp.stato.error
                const a = imp.adattatore
                return a.reason === "kernel" ? Core.tr("ui.bt_no_kernel", a.detail) : a.reason === "firmware" ? Core.tr("ui.bt_no_firmware") + "\n" + a.detail : Core.tr("ui.bt_nessun_adattatore")
            }
        }
        Pulsante {
            readonly property bool manca: !!imp.stato && imp.stato.reason === "missing"
            readonly property bool installo: Core.pkgInCorso === "bluetooth"
            visible: !!imp.stato && !imp.disponibile
            implicitHeight: Core.alto(30); dimensione: 12; accento: true
            testo: Core.tr(installo ? "ui.bt_installo" : imp.inCorso === "enable" ? "ui.bt_attivo_in_corso" : manca ? "ui.bt_installa" : "ui.bt_attiva")
            onPremuto: {
                if (installo || imp.inCorso !== "") return
                imp.errore = ""
                if (manca) Core.pkgOpera("bluetooth", ["install", "bluez"])
                else imp.esegui("enable", ["enable"])
            }
        }
        Errore { width: col.width; visible: imp.erroreDi === "enable" && imp.errore !== ""; text: imp.errore }
        Flow {
            width: col.width
            visible: !!(imp.adattatore && imp.adattatore.present)
            spacing: 12
            Pulsante {
                implicitHeight: Core.alto(30); dimensione: 12
                accento: imp.acceso; contorno: !accento
                testo: imp.inCorso === "power" ? "…" : Core.tr(imp.acceso ? "ui.bt_acceso" : "ui.bt_spento")
                onPremuto: imp.esegui("power", ["power", imp.acceso ? "off" : "on"])
            }
            // gli altri dispositivi vedono il computer e possono chiedere l'abbinamento
            Pulsante {
                visible: imp.acceso
                implicitHeight: Core.alto(30); dimensione: 12
                accento: !!imp.adattatore && imp.adattatore.discoverable; contorno: !accento
                testo: imp.inCorso === "visible" ? "…" : Core.tr(accento ? "ui.bt_visibile_si" : "ui.bt_visibile")
                onPremuto: imp.esegui("visible", ["visible", accento ? "off" : "on"])
            }
            Riga {
                height: Core.alto(30); verticalAlignment: Text.AlignVCenter
                text: imp.adattatore ? imp.adattatore.name + "  ·  " + imp.adattatore.address : ""
            }
        }
        Errore { width: col.width; visible: (imp.erroreDi === "power" || imp.erroreDi === "visible") && imp.errore !== ""; text: imp.errore }
        Nota { width: col.width; visible: imp.acceso; text: imp.adattatore ? Core.tr("ui.bt_visibile_aiuto", imp.adattatore.name) : "" }

        // --- abbinati ----------------------------------------------------------
        Titoletto { width: col.width; testo: "ui.bt_abbinati"; visible: imp.acceso }
        Nota { width: col.width; visible: imp.acceso && imp.abbinati.length === 0; text: Core.tr("ui.bt_nessun_abbinato") }
        Repeater {
            model: imp.abbinati
            Smussato {
                id: da
                required property var modelData
                width: col.width
                // dopo la disposizione: cambiata durante, la colonna non si riordina
                readonly property real serve: testaDa.height + (erroreDa.visible ? erroreDa.height + 6 : 0) + 16
                function misura() { height = serve }
                height: 52
                onServeChanged: Qt.callLater(misura)
                Component.onCompleted: misura()
                smusso: 7
                riempimento: modelData.connected ? Core.alfa(Core.c.accent, 0.10) : Core.c.surface
                linea: modelData.connected ? Core.c.accent : Core.c.inactive_line
                Column {
                    id: colDa
                    anchors { left: parent.left; right: parent.right; leftMargin: 12; rightMargin: 10; top: parent.top; topMargin: 8 }
                    spacing: 6
                    Item {
                        id: testaDa
                        // senza spazio per il nome i pulsanti vanno sotto
                        readonly property bool sotto: width - azDa.largo < 300
                        width: parent.width; height: sotto ? 42 + azDa.height : 36
                        Icona { id: icDa; lato: 22; y: 7; source: imp.iconaDi(da.modelData.icon) }
                        Column {
                            x: 34; y: (36 - height) / 2
                            width: testaDa.width - x - (testaDa.sotto ? 0 : azDa.width + 10)
                            Riga { width: parent.width; font.bold: da.modelData.connected; text: da.modelData.name }
                            Nota {
                                width: parent.width
                                elide: Text.ElideRight; wrapMode: Text.NoWrap
                                text: [imp.tipo(da.modelData.icon), da.modelData.connected ? Core.tr("ui.bt_connesso") : "",
                                       da.modelData.battery >= 0 ? Core.tr("ui.bt_batteria", da.modelData.battery) : "",
                                       da.modelData.address].filter(x => x).join("  ·  ")
                            }
                        }
                        Flow {
                            id: azDa
                            // larghezza su una riga sola
                            readonly property real largo: {
                                let l = 0
                                for (const p of children) if (p.visible) l += p.width + spacing
                                return Math.max(0, l - spacing)
                            }
                            width: testaDa.sotto ? testaDa.width - x : largo
                            x: testaDa.sotto ? 34 : testaDa.width - largo
                            y: testaDa.sotto ? 42 : (36 - height) / 2
                            spacing: 6
                            Pulsante {
                                // i file del telefono in Core:File (app Core:Link)
                                visible: da.modelData.icon === "phone"
                                implicitHeight: Core.alto(28); dimensione: 11; contorno: true
                                testo: Core.tr("ui.bt_file")
                                onPremuto: Core.connettiVolume(da.modelData.address)
                            }
                            Pulsante {
                                visible: da.modelData.audio && da.modelData.connected
                                implicitHeight: Core.alto(28); dimensione: 11; contorno: true
                                testo: Core.tr("ui.bt_uscita_audio")
                                onPremuto: imp.esegui(da.modelData.address, ["audio", da.modelData.address])
                            }
                            Pulsante {
                                implicitHeight: Core.alto(28); dimensione: 11
                                accento: !da.modelData.connected; contorno: !accento
                                testo: imp.inCorso === da.modelData.address ? "…" : Core.tr(da.modelData.connected ? "ui.bt_disconnetti" : "ui.bt_connetti")
                                onPremuto: imp.esegui(da.modelData.address, [da.modelData.connected ? "disconnect" : "connect", da.modelData.address])
                            }
                            Pulsante {
                                implicitHeight: Core.alto(28); dimensione: 11
                                accento: da.modelData.trusted; contorno: !accento
                                testo: Core.tr("ui.bt_ricollega")
                                onPremuto: imp.esegui(da.modelData.address, ["trust", da.modelData.address, da.modelData.trusted ? "off" : "on"])
                            }
                            Pulsante {
                                implicitHeight: Core.alto(28); dimensione: 11
                                colore: Core.c.critical
                                accento: imp.daDimenticare === da.modelData.address; contorno: !accento
                                testo: Core.tr(imp.daDimenticare === da.modelData.address ? "ui.rete_conferma_dimentica" : "ui.rete_dimentica")
                                onPremuto: {
                                    if (imp.daDimenticare === da.modelData.address) { imp.daDimenticare = ""; imp.esegui(da.modelData.address, ["remove", da.modelData.address]) }
                                    else { imp.daDimenticare = da.modelData.address; annulla.restart() }
                                }
                            }
                        }
                    }
                    Errore { id: erroreDa; width: parent.width; visible: imp.erroreDi === da.modelData.address && imp.errore !== ""; text: imp.errore }
                }
            }
        }
        Nota { width: col.width; visible: imp.avviso !== ""; color: Core.c.maintenance; text: imp.avviso }
        Nota { width: col.width; visible: imp.abbinati.some(d => d.icon === "phone"); text: Core.tr("ui.bt_link_aiuto") }
        Timer { id: annulla; interval: 4000; onTriggered: imp.daDimenticare = "" }

        // --- vicini ------------------------------------------------------------
        Titoletto { width: col.width; testo: "ui.bt_vicini"; visible: imp.acceso }
        Row {
            visible: imp.acceso
            spacing: 10
            Pulsante {
                implicitHeight: Core.alto(30); dimensione: 12
                accento: imp.cercando; contorno: !accento
                testo: Core.tr(imp.cercando ? "ui.bt_cerco" : "ui.bt_cerca")
                onPremuto: imp.cerca()
            }
            Pulsante {
                implicitHeight: Core.alto(30); dimensione: 12
                accento: imp.senzaNome; contorno: !accento
                testo: Core.tr("ui.bt_senza_nome")
                onPremuto: imp.senzaNome = !imp.senzaNome
            }
        }
        Nota {
            width: col.width
            visible: imp.acceso
            text: Core.tr(imp.vicini.length === 0 ? (imp.cercando ? "ui.bt_cerco_aiuto" : "ui.bt_nessun_vicino") : "ui.bt_abbina_aiuto")
        }
        Repeater {
            model: imp.vicini
            Smussato {
                id: dv
                required property var modelData
                width: col.width
                height: colDv.implicitHeight + 16
                smusso: 7
                riempimento: Core.c.surface
                linea: Core.c.inactive_line
                Column {
                    id: colDv
                    anchors { left: parent.left; right: parent.right; leftMargin: 12; rightMargin: 10; top: parent.top; topMargin: 8 }
                    spacing: 6
                    Item {
                        width: parent.width; height: 32
                        Icona { id: icDv; lato: 20; anchors.verticalCenter: parent.verticalCenter; source: imp.iconaDi(dv.modelData.icon) }
                        Column {
                            anchors { left: icDv.right; leftMargin: 12; right: abb.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                            Riga { width: parent.width; text: dv.modelData.name }
                            Nota {
                                width: parent.width; elide: Text.ElideRight; wrapMode: Text.NoWrap
                                visible: !dv.modelData.unnamed || imp.inCorso === dv.modelData.address
                                text: imp.inCorso === dv.modelData.address ? Core.tr("ui.bt_abbino") : [imp.tipo(dv.modelData.icon), dv.modelData.address].filter(x => x).join("  ·  ")
                            }
                        }
                        Pulsante {
                            id: abb
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            implicitHeight: Core.alto(28); dimensione: 11; accento: true
                            // durante l'abbinamento lo annulla
                            readonly property bool qui: imp.inCorso === dv.modelData.address
                            opacity: imp.inCorso !== "" && !qui ? 0.4 : 1
                            testo: Core.tr(qui ? "ui.bt_annulla" : "ui.bt_abbina")
                            onPremuto: if (qui) imp.ferma(); else imp.esegui(dv.modelData.address, ["pair", dv.modelData.address])
                        }
                    }
                    Errore { width: parent.width; visible: imp.erroreDi === dv.modelData.address && imp.errore !== ""; text: imp.errore }
                }
            }
        }
        Item { width: 1; height: 10 }
    }
}
