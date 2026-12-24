// Inti — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Notifiche: storico con ricerca, regole per app (muta, priorità, suono),
// Non disturbare a tempo e a orario, opzioni dello storico. Il motore è in
// corewmctl (notif-*, dnd); la shell applica regole e Non disturbare.
import QtQuick

Item {
    id: pag
    // finestra stretta: i filtri uno sotto l'altro
    readonly property bool stretto: width < 560
    property string scheda: "history"
    readonly property var schede: [
        { id: "history", key: "ui.in_nt_storico" },
        { id: "rules", key: "ui.in_nt_regole" },
        { id: "dnd", key: "ui.in_nt_dnd" }
    ]
    Component.onCompleted: { Core.caricaNotifiche(); cerca() }

    // --- storico ---------------------------------------------------------------
    property string filtroApp: ""
    property bool soloCritiche: false
    function cerca() { Core.cercaStorico(ricerca.testo.trim(), filtroApp, soloCritiche) }
    Timer { id: attesaRicerca; interval: 300; onTriggered: pag.cerca() }
    // mentre la pagina è aperta: lo storico cresce e Non disturbare si può
    // cambiare anche dal pannello della shell o da corewmctl
    Timer {
        interval: 10000; repeat: true
        running: pag.visible
        onTriggered: { Core.caricaNotifiche(); if (pag.scheda === "history") pag.cerca() }
    }
    property bool confermaSvuota: false
    Timer { id: annullaSvuota; interval: 4000; onTriggered: pag.confermaSvuota = false }

    function coloreUrgenza(u) { return u === "critical" ? Core.c.critical : u === "low" ? Core.c.dim_text : Core.c.accent }
    function nomeUrgenza(u) { return Core.tr(u === "critical" ? "ui.in_nt_critica" : u === "low" ? "ui.in_nt_bassa" : "ui.in_nt_normale") }
    function quando(t) {
        const d = new Date(t)
        if (isNaN(d.getTime())) return t
        const oggi = new Date()
        return d.toDateString() === oggi.toDateString() ? Qt.formatTime(d, "hh:mm") : Qt.formatDateTime(d, "dd/MM hh:mm")
    }

    Flow {
        id: testa
        width: parent.width
        spacing: 6
        Repeater {
            model: pag.schede
            Pulsante {
                required property var modelData
                implicitHeight: Core.alto(30); dimensione: 12
                accento: pag.scheda === modelData.id
                testo: Core.tr(modelData.key)
                onPremuto: { pag.scheda = modelData.id; if (modelData.id !== "history") Core.caricaNotifiche() }
            }
        }
    }

    // ===== storico =====
    Item {
        id: vistaStorico
        visible: pag.scheda === "history"
        anchors { left: parent.left; right: parent.right; top: testa.bottom; topMargin: 14; bottom: parent.bottom }
        Grid {
            id: filtri
            columns: pag.stretto ? 1 : pag.width < 820 ? 2 : 4
            verticalItemAlignment: Grid.AlignBottom
            width: parent.width
            spacing: 10
            CampoTesto {
                id: ricerca
                width: pag.stretto ? parent.width : filtri.columns === 2 ? parent.width - appScelta.width - 10 : Math.max(200, parent.width - appScelta.width - critiche.width - svuota.width - 3 * 10)
                etichetta: Core.tr("ui.in_nt_cerca")
                onModificato: attesaRicerca.restart()
                onInvio: pag.cerca()
            }
            Column {
                id: appScelta
                width: pag.stretto ? parent.width : 230
                spacing: 5
                Text { text: Core.tr("ui.in_nt_app"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2) }
                Tendina {
                    width: parent.width
                    voci: [{ id: "", text: Core.tr("ui.in_nt_tutte") }].concat(Core.appNotifiche.map(a => ({ id: a.app, text: a.app + "  (" + a.count + ")" })))
                    valore: pag.filtroApp
                    onScelto: s => { pag.filtroApp = s; pag.cerca() }
                }
            }
            Interruttore {
                id: critiche
                testo: Core.tr("ui.in_nt_solo_critiche")
                acceso: pag.soloCritiche
                onCambiato: v => { pag.soloCritiche = v; pag.cerca() }
            }
            Pulsante {
                id: svuota
                implicitHeight: Core.alto(34); dimensione: 11
                colore: Core.c.critical
                accento: pag.confermaSvuota
                testo: Core.tr(pag.confermaSvuota ? "ui.in_conferma" : "ui.in_nt_svuota")
                onPremuto: {
                    if (pag.confermaSvuota) { pag.confermaSvuota = false; Core.svuotaStorico(() => Core.avviso = Core.tr("ui.in_nt_svuotato")) }
                    else { pag.confermaSvuota = true; annullaSvuota.restart() }
                }
            }
        }
        Text {
            id: conteggio
            anchors { top: filtri.bottom; topMargin: 8 }
            text: !Core.impNotifiche.history ? Core.tr("ui.in_nt_storico_spento")
                : Core.storico.length >= 500 ? Core.tr("ui.in_nt_prime", 500) : Core.tr("ui.in_nt_quante", Core.storico.length)
            color: Core.impNotifiche.history ? Core.c.dim_text : Core.c.maintenance
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
        ListView {
            BarraScorrimento {}
            id: elenco
            anchors { left: parent.left; right: parent.right; top: conteggio.bottom; topMargin: 8; bottom: parent.bottom }
            clip: true
            spacing: 6
            boundsBehavior: Flickable.StopAtBounds
            model: Core.storico
            delegate: Smussato {
                id: voce
                required property var modelData
                width: elenco.width - 10
                height: corpo.implicitHeight + 16
                smusso: Math.min(Core.forme.bevel, 7)
                riempimento: Core.c.surface
                linea: modelData.urgency === "critical" ? Core.c.critical : Core.c.inactive_line
                opacity: modelData.muted ? 0.7 : 1
                Column {
                    id: corpo
                    x: 12; y: 8
                    width: parent.width - 24
                    spacing: 3
                    Row {
                        width: parent.width
                        spacing: 10
                        Testo {
                            text: pag.quando(voce.modelData.time)
                            color: Core.c.dim_text
                            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                        }
                        Testo {
                            text: (voce.modelData.app || "").toUpperCase()
                            color: pag.coloreUrgenza(voce.modelData.urgency)
                            font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2); font.weight: Font.Bold
                        }
                        Text {
                            text: [pag.nomeUrgenza(voce.modelData.urgency), voce.modelData.level || "",
                                   voce.modelData.muted ? Core.tr("ui.in_nt_mutata") : "",
                                   voce.modelData.dnd ? Core.tr("ui.in_nt_in_dnd") : ""].filter(x => x).join(" · ")
                            color: Core.c.dim_text
                            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                        }
                    }
                    Testo {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        text: voce.modelData.title
                        color: Core.c.text
                        font.family: Core.car(14, "titles"); font.pixelSize: Core.px(14, "titles"); font.hintingPreference: Core.nitido(14, "titles"); font.letterSpacing: Core.passo(14, "titles"); font.weight: Font.Bold
                    }
                    Testo {
                        visible: text !== ""
                        width: parent.width
                        wrapMode: Text.WrapAnywhere
                        text: voce.modelData.text
                        color: Core.c.dim_text
                        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                    }
                }
            }
        }
        Text {
            visible: Core.storicoCaricato && Core.storico.length === 0
            anchors.centerIn: elenco
            text: Core.tr("ui.in_nt_vuoto")
            color: Core.c.dim_text
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        }
    }

    // ===== regole per app =====
    Flickable {
        BarraScorrimento {}
        id: vistaRegole
        visible: pag.scheda === "rules"
        anchors { left: parent.left; right: parent.right; top: testa.bottom; topMargin: 14; bottom: parent.bottom }
        contentHeight: colRegole.height + 20
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        // app con una regola o nello storico; "*" vale per tutte le altre
        readonly property var righe: {
            const l = [{ app: "*", count: -1 }]
            const viste = { "*": true }
            for (const r of (Core.impNotifiche.rules || [])) {
                const k = String(r.app).toLowerCase()
                if (!viste[k]) { viste[k] = true; l.push({ app: r.app, count: 0 }) }
            }
            for (const a of Core.appNotifiche) {
                const k = String(a.app).toLowerCase()
                if (viste[k]) { const x = l.find(y => String(y.app).toLowerCase() === k); if (x && x.count >= 0) x.count = a.count; continue }
                viste[k] = true
                l.push({ app: a.app, count: a.count })
            }
            return l
        }
        Column {
            id: colRegole
            width: vistaRegole.width - 12
            spacing: 10
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                text: Core.tr("ui.in_nt_regole_aiuto")
                color: Core.c.dim_text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
            Row {
                spacing: 10
                CampoTesto {
                    id: nuovaApp
                    width: Math.min(280, colRegole.width - aggiungi.width - 10)
                    etichetta: Core.tr("ui.in_nt_aggiungi_app")
                    onInvio: aggiungi.premuto()
                }
                Pulsante {
                    id: aggiungi
                    anchors.bottom: parent.bottom
                    implicitHeight: Core.alto(34); dimensione: 12
                    testo: Core.tr("ui.in_nt_aggiungi")
                    // una regola nuova parte con il suono predefinito: si vede subito nell'elenco
                    onPremuto: { const a = nuovaApp.testo.trim(); if (a) { Core.impostaRegola(a, "sound", "default"); nuovaApp.testo = "" } }
                }
            }
            Repeater {
                model: vistaRegole.righe
                Smussato {
                    id: riga
                    required property var modelData
                    readonly property var regola: (Core.impNotifiche, Core.regolaDi(modelData.app))
                    readonly property string priorita: regola ? (regola.priority || "") : ""
                    readonly property string suono: regola ? (regola.sound || "") : ""
                    readonly property bool suonoFile: suono !== "" && suono !== "default"
                    width: colRegole.width
                    height: interno.implicitHeight + 20
                    smusso: Math.min(Core.forme.bevel, 7)
                    riempimento: Core.c.surface
                    linea: regola ? Core.c.accent : Core.c.inactive_line
                    Column {
                        id: interno
                        x: 12; y: 10
                        width: parent.width - 24
                        spacing: 8
                        Item {
                            width: parent.width; height: Core.alto(22)
                            Testo {
                                anchors.verticalCenter: parent.verticalCenter
                                text: riga.modelData.app === "*" ? Core.tr("ui.in_nt_tutte_le_altre") : riga.modelData.app
                                color: Core.c.text
                                font.family: Core.car(14, "titles"); font.pixelSize: Core.px(14, "titles"); font.hintingPreference: Core.nitido(14, "titles"); font.letterSpacing: Core.passo(14, "titles"); font.weight: Font.Bold
                            }
                            Text {
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                text: riga.modelData.count > 0 ? Core.tr("ui.in_nt_nello_storico", riga.modelData.count) : ""
                                color: Core.c.dim_text
                                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                            }
                        }
                        Flow {
                            width: parent.width
                            spacing: 8
                            Interruttore {
                                testo: Core.tr("ui.in_nt_muta")
                                acceso: !!(riga.regola && riga.regola.mute)
                                onCambiato: v => Core.impostaRegola(riga.modelData.app, "mute", v ? "on" : "off")
                            }
                            Item { width: 12; height: 1 }
                            Text {
                                height: Core.alto(26); verticalAlignment: Text.AlignVCenter
                                text: Core.tr("ui.in_nt_priorita")
                                color: Core.c.dim_text
                                font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 1)
                            }
                            Repeater {
                                model: [["", "ui.in_nt_dell_app"], ["low", "ui.in_nt_bassa"], ["normal", "ui.in_nt_normale"], ["critical", "ui.in_nt_critica"]]
                                Pulsante {
                                    required property var modelData
                                    implicitHeight: Core.alto(26); dimensione: 11
                                    accento: riga.priorita === modelData[0]
                                    colore: modelData[0] === "critical" ? Core.c.critical : Core.c.accent
                                    testo: Core.tr(modelData[1])
                                    onPremuto: Core.impostaRegola(riga.modelData.app, "priority", modelData[0] || "app")
                                }
                            }
                        }
                        Flow {
                            width: parent.width
                            spacing: 8
                            Text {
                                height: Core.alto(26); verticalAlignment: Text.AlignVCenter
                                text: Core.tr("ui.in_nt_suono")
                                color: Core.c.dim_text
                                font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 1)
                            }
                            Pulsante {
                                implicitHeight: Core.alto(26); dimensione: 11
                                accento: riga.suono === ""
                                testo: Core.tr("ui.in_nt_nessuno")
                                onPremuto: Core.impostaRegola(riga.modelData.app, "sound", "none")
                            }
                            Pulsante {
                                implicitHeight: Core.alto(26); dimensione: 11
                                accento: riga.suono === "default"
                                testo: Core.tr("ui.in_nt_suono_default")
                                onPremuto: Core.impostaRegola(riga.modelData.app, "sound", "default")
                            }
                            Pulsante {
                                implicitHeight: Core.alto(26); dimensione: 11
                                accento: riga.suonoFile
                                testo: riga.suonoFile ? riga.suono.split("/").pop() : Core.tr("ui.in_nt_suono_file")
                                onPremuto: scelta.apri("/usr/share/sounds", Core.tr("ui.in_nt_scegli_suono"),
                                    p => Core.impostaRegola(riga.modelData.app, "sound", Core.espandi(p)),
                                    n => /\.(oga|ogg|wav|flac|mp3)$/i.test(n))
                            }
                            Pulsante {
                                visible: riga.suono !== ""
                                implicitHeight: Core.alto(26); dimensione: 11
                                testo: Core.tr("ui.in_nt_prova")
                                onPremuto: Core.provaSuono(riga.suono)
                            }
                            Pulsante {
                                visible: !!riga.regola
                                implicitHeight: Core.alto(26); dimensione: 11
                                testo: Core.tr("ui.in_nt_togli_regola")
                                onPremuto: Core.togliRegola(riga.modelData.app)
                            }
                        }
                    }
                }
            }
        }
    }

    // ===== Non disturbare e opzioni dello storico =====
    Flickable {
        BarraScorrimento {}
        id: vistaDnd
        visible: pag.scheda === "dnd"
        anchors { left: parent.left; right: parent.right; top: testa.bottom; topMargin: 14; bottom: parent.bottom }
        contentHeight: colDnd.height + 20
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        // ora corrente per lo stato (ogni 30 s; la scadenza si vede entro mezzo minuto)
        property date adesso: new Date()
        Timer { interval: 30000; repeat: true; running: vistaDnd.visible; onTriggered: vistaDnd.adesso = new Date() }
        readonly property real fino: Core.impNotifiche.dnd_until ? Date.parse(Core.impNotifiche.dnd_until) : 0
        readonly property bool attivo: fino > adesso.getTime()
        Column {
            id: colDnd
            width: Math.min(vistaDnd.width - 12, 760)
            spacing: 10
            Titoletto { width: parent.width; testo: "ui.in_nt_dnd_tempo" }
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                text: vistaDnd.attivo ? Core.tr("ui.in_nt_dnd_fino", Qt.formatDateTime(new Date(vistaDnd.fino), "dddd hh:mm")) : Core.tr("ui.in_nt_dnd_spento")
                color: vistaDnd.attivo ? Core.c.maintenance : Core.c.dim_text
                font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
            }
            Flow {
                width: parent.width
                spacing: 8
                Repeater {
                    model: [[30, "ui.in_nt_30m"], [60, "ui.in_nt_1h"], [120, "ui.in_nt_2h"], [240, "ui.in_nt_4h"], [480, "ui.in_nt_8h"]]
                    Pulsante {
                        required property var modelData
                        implicitHeight: Core.alto(30); dimensione: 12
                        testo: Core.tr(modelData[1])
                        onPremuto: Core.notif(["dnd", "for", String(modelData[0])], Core.tr("ui.in_nt_dnd_acceso"))
                    }
                }
                Pulsante {
                    visible: vistaDnd.attivo
                    implicitHeight: Core.alto(30); dimensione: 12
                    colore: Core.c.critical; accento: true
                    testo: Core.tr("ui.in_nt_dnd_disattiva")
                    onPremuto: Core.notif(["dnd", "off"], Core.tr("ui.in_nt_dnd_spento_ora"))
                }
            }
            Row {
                spacing: 10
                CampoTesto {
                    id: finoAlle
                    width: 160
                    etichetta: Core.tr("ui.in_nt_fino_alle")
                    testo: "08:00"
                    onInvio: attivaFino.premuto()
                }
                Pulsante {
                    id: attivaFino
                    anchors.bottom: parent.bottom
                    implicitHeight: Core.alto(34); dimensione: 12
                    testo: Core.tr("ui.in_nt_attiva")
                    onPremuto: {
                        const v = finoAlle.testo.trim()
                        finoAlle.errore = !/^\d{1,2}:\d{2}$/.test(v)
                        if (!finoAlle.errore) Core.notif(["dnd", "until", v.length === 4 ? "0" + v : v], Core.tr("ui.in_nt_dnd_acceso"))
                    }
                }
            }

            Titoletto { width: parent.width; testo: "ui.in_nt_dnd_orario" }
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                text: Core.tr("ui.in_nt_dnd_orario_aiuto")
                color: Core.c.dim_text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
            Row {
                spacing: 10
                CampoTesto {
                    id: orario
                    width: Math.min(220, colDnd.width - salvaOrario.width - 10)
                    etichetta: Core.tr("ui.in_nt_orario")
                    testo: ((Core.config.services || {}).do_not_disturb) || ""
                    onInvio: salvaOrario.premuto()
                }
                Pulsante {
                    id: salvaOrario
                    anchors.bottom: parent.bottom
                    implicitHeight: Core.alto(34); dimensione: 12
                    testo: Core.tr("ui.in_ed_salva")
                    onPremuto: {
                        const v = orario.testo.replace(/\s/g, "")
                        orario.errore = !(v === "" || v === "always" || v === "off" || /^\d{1,2}:\d{2}-\d{1,2}:\d{2}$/.test(v))
                        if (!orario.errore) Core.salvaOrarioDnd(v === "off" ? "" : v)
                    }
                }
            }

            Titoletto { width: parent.width; testo: "ui.in_nt_opzioni_storico" }
            Interruttore {
                testo: Core.tr("ui.in_nt_registra")
                acceso: !!Core.impNotifiche.history
                onCambiato: v => Core.notif(["notif-set", "history", v ? "on" : "off"])
            }
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                text: Core.tr("ui.in_nt_registra_aiuto")
                color: Core.c.dim_text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
            // i limiti si salvano poco dopo l'ultimo movimento del cursore
            Regolatore {
                id: giorni
                width: parent.width
                etichetta: Core.tr("ui.in_nt_giorni")
                minimo: 1; massimo: 365; unita: " " + Core.tr("ui.in_nt_gg")
                valore: Core.impNotifiche.keep_days || 30
                onCambiato: v => { valore = v; salvaGiorni.restart() }
            }
            Timer { id: salvaGiorni; interval: 700; onTriggered: Core.notif(["notif-set", "keep_days", String(Math.round(giorni.valore))]) }
            Regolatore {
                id: voci
                width: parent.width
                etichetta: Core.tr("ui.in_nt_voci")
                minimo: 100; massimo: 50000; passo: 100
                valore: Core.impNotifiche.keep_entries || 5000
                onCambiato: v => { valore = v; salvaVoci.restart() }
            }
            Timer { id: salvaVoci; interval: 700; onTriggered: Core.notif(["notif-set", "keep_entries", String(Math.round(voci.valore))]) }
        }
    }

    SceltaFile { id: scelta }
}
