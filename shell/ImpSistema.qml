// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Sistema (corewmctl system): data e ora (fuso, NTP, ora a
// mano), lingua e formati del sistema, tastiera del login, utenti
// (aggiungere, password, amministratore, nome, eliminare). Le modifiche
// chiedono l'autorizzazione (polkit); le password passano da stdin.
// La lingua dell'interfaccia di Core:WM è nella stessa scheda.
import QtQuick
import Quickshell
import Quickshell.Io

Flickable {
    BarraScorrimento { fuori: 8 }
    onContentYChanged: Core.segnaScorrimento()
    id: imp
    contentHeight: col.implicitHeight
    clip: true

    readonly property bool visibile: Core.impostazioniAperte && Core.sezione === "system"
    property var ora: null
    property var fusi: []
    property var lingua: null
    property var utenti: []
    property string gruppoAdmin: "wheel"
    property string inCorso: ""
    property string errore: ""
    property string erroreDi: ""
    property string fatto: ""
    property string aperto: ""             // utente con un editor aperto (password, nome)
    property string daEliminare: ""
    property string adesso: ""

    component Nota: Text { color: Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text"); wrapMode: Text.WordWrap }
    component Errore: Text { color: Core.c.critical; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text"); wrapMode: Text.WordWrap }
    component Riga: Text { color: Core.c.text; font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text"); elide: Text.ElideRight }

    // --- letture ---------------------------------------------------------------------
    component Lettura: Process {
        id: lp
        property var fatto: function (d) {}
        stdout: StdioCollector { onStreamFinished: { try { lp.fatto(JSON.parse(text)) } catch (e) {} } }
    }
    Lettura { id: procOra; command: [Core.ctl, "--json", "system", "time"]; fatto: d => imp.ora = d }
    Lettura { id: procFusi; command: [Core.ctl, "--json", "system", "timezones"]; fatto: d => imp.fusi = d }
    Lettura { id: procLingua; command: [Core.ctl, "--json", "system", "locale"]; fatto: d => imp.lingua = d }
    Lettura { id: procUtenti; command: [Core.ctl, "--json", "system", "users"]; fatto: d => { imp.utenti = d.users || []; imp.gruppoAdmin = d.admin_group || "wheel" } }
    function aggiorna() {
        for (const p of [procOra, procLingua, procUtenti]) { p.running = false; p.running = true }
    }
    onVisibileChanged: if (visibile) { aggiorna(); if (!fusi.length) procFusi.running = true }
    Component.onCompleted: if (visibile) { aggiorna(); procFusi.running = true }
    // l'orologio, solo a pagina aperta
    Timer {
        interval: 1000; running: imp.visibile; repeat: true; triggeredOnStart: true
        onTriggered: imp.adesso = Qt.formatDateTime(new Date(), "yyyy-MM-dd HH:mm:ss")
    }

    // --- azioni ------------------------------------------------------------------------
    Process {
        id: procAzione
        property string di: ""
        property string segreto: ""
        stdinEnabled: true
        onStarted: { write(segreto); segreto = ""; stdinEnabled = false }
        stderr: StdioCollector {
            onStreamFinished: if (text.trim()) { imp.errore = text.trim().replace(/^corewmctl:\s*/, ""); imp.erroreDi = procAzione.di }
        }
        onExited: (codice, st) => {
            if (codice === 0) { imp.fatto = procAzione.di; if (imp.erroreDi === procAzione.di) imp.errore = "" }
            if (codice === 0 && procAzione.di === imp.aperto) imp.aperto = ""
            if (codice === 0 && procAzione.di === "nuovo") { nuovoNome.testo = ""; nuovoCompleto.testo = ""; nuovaPw.testo = ""; nuovaPw2.testo = ""; nuovoAdmin.accento = false }
            imp.inCorso = ""
            procAzione.stdinEnabled = true
            imp.aggiorna()
        }
    }
    function esegui(di, argv, segreto) {
        if (procAzione.running) return
        errore = ""; erroreDi = ""; fatto = ""
        inCorso = di
        procAzione.di = di
        procAzione.segreto = segreto || ""
        procAzione.command = [Core.ctl, "--json", "system"].concat(argv)
        procAzione.running = true
    }

    Column {
        id: col
        width: imp.width
        spacing: 12

        Scheda {
            nome: "time"
            // --- data e ora ---
            Riga { width: col.width; text: imp.adesso + (imp.ora && imp.ora.timezone ? "   " + imp.ora.timezone : "") }
            Nota {
                width: col.width
                visible: !!imp.ora
                text: !imp.ora ? "" : imp.ora.ntp ? Core.tr(imp.ora.synced ? "ui.sis_ntp_sincro" : "ui.sis_ntp_attesa") : Core.tr("ui.sis_ntp_spento")
            }
            Row {
                spacing: 10
                Tendina {
                    width: 320
                    // (il fuso attuale anche se l'elenco non lo ha, p.es. Etc/UTC)
                    voci: (imp.ora && imp.ora.timezone && imp.fusi.indexOf(imp.ora.timezone) < 0 ? [imp.ora.timezone] : []).concat(imp.fusi).map(z => ({ id: z, text: z }))
                    valore: imp.ora ? imp.ora.timezone : ""
                    vuoto: Core.tr("ui.sis_fuso")
                    onScelto: z => imp.esegui("fuso", ["time-set", "--timezone", z])
                }
                Pulsante {
                    implicitHeight: Core.alto(30); dimensione: 11
                    visible: !!imp.ora && imp.ora.can_ntp
                    accento: !!imp.ora && imp.ora.ntp; contorno: !accento
                    testo: Core.tr("ui.sis_ntp")
                    onPremuto: imp.esegui("ntp", ["time-set", "--ntp", imp.ora.ntp ? "off" : "on"])
                }
            }
            Row {
                spacing: 10
                visible: !!imp.ora && !imp.ora.ntp
                CampoTesto { id: oraMano; width: 240; etichetta: Core.tr("ui.sis_ora_mano"); aiuto: "2026-12-31 18:30" }
                Pulsante {
                    anchors.bottom: parent.bottom
                    implicitHeight: Core.alto(30); dimensione: 12; contorno: true
                    testo: imp.inCorso === "oramano" ? "…" : Core.tr("ui.sis_imposta")
                    onPremuto: imp.esegui("oramano", ["time-set", "--time", oraMano.testo.trim()])
                }
            }
            Errore { width: col.width; visible: ["fuso", "ntp", "oramano"].indexOf(imp.erroreDi) >= 0 && imp.errore !== ""; text: imp.errore }

        }
        Scheda {
            nome: "language"
            // --- lingua e formati ---
            Titoletto { width: col.width; testo: "ui.sis_lingua_interfaccia" }
            Flow {
                width: col.width
                spacing: 8
                Repeater {
                    model: Core.lingue
                    Pulsante {
                        required property var modelData
                        testo: (Core.nomiLingue[modelData] || modelData) + "  " + modelData.toUpperCase()
                        accento: Core.lingua === modelData
                        onPremuto: Core.scegliLingua(modelData)
                    }
                }
            }
            Titoletto { width: col.width; testo: "ui.sis_lingua" }
            Nota { width: col.width; text: Core.tr("ui.sis_lingua_aiuto") }
            Row {
                spacing: 10
                Column {
                    spacing: 4
                    Nota { text: Core.tr("ui.sis_lingua_sistema") }
                    Tendina {
                        id: scLingua
                        width: 240
                        voci: (imp.lingua ? imp.lingua.locales || [] : []).map(l => ({ id: l, text: l }))
                        valore: imp.lingua ? imp.lingua.lang : ""
                        onScelto: x => valore = x
                    }
                }
                Column {
                    spacing: 4
                    Nota { text: Core.tr("ui.sis_formati") }
                    Tendina {
                        id: scFormati
                        width: 240
                        voci: [{ id: "", text: Core.tr("ui.sis_formati_lingua") }].concat((imp.lingua ? imp.lingua.locales || [] : []).map(l => ({ id: l, text: l })))
                        valore: imp.lingua && imp.lingua.formats !== imp.lingua.lang ? imp.lingua.formats : ""
                        onScelto: x => valore = x
                    }
                }
                Pulsante {
                    anchors.bottom: parent.bottom
                    implicitHeight: Core.alto(30); dimensione: 12; accento: true
                    testo: imp.inCorso === "lingua" ? "…" : Core.tr("ui.sis_applica")
                    onPremuto: imp.esegui("lingua", ["locale-set", scLingua.valore].concat(scFormati.valore ? [scFormati.valore] : []))
                }
            }
            Row {
                spacing: 10
                CampoTesto { id: tastiera; width: 240; etichetta: Core.tr("ui.sis_tastiera_login"); aiuto: "it, us, de…"; testo: imp.lingua ? imp.lingua.x11_layout || "" : "" }
                Pulsante {
                    anchors.bottom: parent.bottom
                    implicitHeight: Core.alto(30); dimensione: 12; contorno: true
                    testo: imp.inCorso === "tastiera" ? "…" : Core.tr("ui.sis_applica")
                    onPremuto: imp.esegui("tastiera", ["keymap-set", tastiera.testo.trim()])
                }
            }
            Nota { width: col.width; visible: imp.fatto === "lingua"; text: Core.tr("ui.sis_lingua_dopo") }
            Errore { width: col.width; visible: ["lingua", "tastiera"].indexOf(imp.erroreDi) >= 0 && imp.errore !== ""; text: imp.errore }

        }
        Scheda {
            nome: "users"
            // --- utenti ---
            Repeater {
                model: imp.utenti
                Smussato {
                    id: sc
                    required property var modelData
                    readonly property var u: modelData
                    width: col.width
                    height: colU.implicitHeight + 16
                    riempimento: u.me ? Core.alfa(Core.c.accent, 0.08) : Core.c.surface
                    Column {
                        id: colU
                        x: 12; y: 8; width: parent.width - 24
                        spacing: 8
                        Item {
                            width: parent.width; height: Core.alto(40)
                            Rectangle {
                                id: avatar
                                width: 36; height: 36; radius: 18
                                anchors.verticalCenter: parent.verticalCenter
                                color: Core.alfa(Core.c.accent, 0.2); border.color: Core.c.accent
                                clip: true
                                Text { anchors.centerIn: parent; visible: !sc.u.icon; text: (sc.u.full_name || sc.u.name).slice(0, 1).toUpperCase(); color: Core.c.accent; font.family: Core.car(16, "titles"); font.pixelSize: Core.px(16, "titles"); font.hintingPreference: Core.nitido(16, "titles"); font.letterSpacing: Core.passo(16, "titles") }
                                Image { anchors.fill: parent; visible: !!sc.u.icon; source: sc.u.icon ? "file://" + sc.u.icon : ""; fillMode: Image.PreserveAspectCrop; sourceSize: Qt.size(72, 72) }
                            }
                            Column {
                                anchors { left: avatar.right; leftMargin: 12; right: bottoni.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                Riga { width: parent.width; text: (sc.u.full_name || sc.u.name) + (sc.u.me ? "  · " + Core.tr("ui.sis_tu") : "") }
                                Nota { width: parent.width; text: sc.u.name + "  ·  " + sc.u.home + (sc.u.admin ? "  ·  " + Core.tr("ui.sis_amministratore") : "") }
                            }
                            Row {
                                id: bottoni
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                spacing: 6
                                Pulsante {
                                    implicitHeight: Core.alto(28); dimensione: 11
                                    visible: sc.u.uid !== 0 && !(sc.u.me && sc.u.admin)
                                    accento: sc.u.admin; contorno: !accento
                                    testo: Core.tr("ui.sis_amministratore")
                                    onPremuto: imp.esegui(sc.u.name, ["user-admin", sc.u.name, sc.u.admin ? "off" : "on"])
                                }
                                Pulsante { implicitHeight: Core.alto(28); dimensione: 11; contorno: true; testo: Core.tr("ui.sis_password"); onPremuto: { imp.aperto = imp.aperto === sc.u.name ? "" : sc.u.name; pw1.testo = ""; pw2.testo = ""; nome.testo = sc.u.full_name } }
                                Pulsante {
                                    implicitHeight: Core.alto(28); dimensione: 11
                                    visible: !sc.u.me && sc.u.uid !== 0
                                    colore: Core.c.critical; contorno: imp.daEliminare !== sc.u.name; accento: imp.daEliminare === sc.u.name
                                    testo: imp.daEliminare === sc.u.name ? Core.tr("ui.sis_conferma_elimina") : Core.tr("ui.sis_elimina")
                                    onPremuto: {
                                        if (imp.daEliminare === sc.u.name) { imp.daEliminare = ""; imp.esegui(sc.u.name, ["user-del", sc.u.name].concat(conHome.accento ? ["--home"] : [])) }
                                        else { imp.daEliminare = sc.u.name; conHome.accento = false; tElimina.restart() }
                                    }
                                }
                                Pulsante {
                                    id: conHome
                                    implicitHeight: Core.alto(28); dimensione: 11
                                    visible: imp.daEliminare === sc.u.name
                                    contorno: !accento
                                    testo: Core.tr("ui.sis_anche_home")
                                    onPremuto: { accento = !accento; tElimina.restart() }
                                }
                            }
                        }
                        // password e nome completo
                        Column {
                            visible: imp.aperto === sc.u.name
                            spacing: 8
                            width: parent.width
                            Row {
                                spacing: 10
                                CampoTesto { id: pw1; width: 220; etichetta: Core.tr("ui.sis_password_nuova"); Component.onCompleted: input.echoMode = TextInput.Password }
                                CampoTesto { id: pw2; width: 220; etichetta: Core.tr("ui.sis_password_ripeti"); Component.onCompleted: input.echoMode = TextInput.Password; onInvio: salvaPw.premuto() }
                                Pulsante {
                                    id: salvaPw
                                    anchors.bottom: parent.bottom
                                    implicitHeight: Core.alto(30); dimensione: 12; accento: true
                                    testo: Core.tr("ui.sis_cambia_password")
                                    onPremuto: {
                                        if (pw1.testo !== pw2.testo || pw1.testo === "") { imp.errore = Core.tr("ui.sis_password_diverse"); imp.erroreDi = sc.u.name; return }
                                        imp.esegui(sc.u.name, ["user-password", sc.u.name], pw1.testo)
                                        pw1.testo = ""; pw2.testo = ""
                                    }
                                }
                            }
                            Row {
                                spacing: 10
                                CampoTesto { id: nome; width: 450; etichetta: Core.tr("ui.sis_nome_completo") }
                                Pulsante {
                                    anchors.bottom: parent.bottom
                                    implicitHeight: Core.alto(30); dimensione: 12; contorno: true
                                    testo: Core.tr("ui.sis_cambia_nome")
                                    onPremuto: imp.esegui(sc.u.name, ["user-name", sc.u.name, nome.testo.trim()])
                                }
                            }
                        }
                        Errore { width: parent.width; visible: imp.erroreDi === sc.u.name && imp.errore !== ""; text: imp.errore }
                    }
                }
            }
            Timer { id: tElimina; interval: 5000; onTriggered: imp.daEliminare = "" }

            // nuovo utente
            Nota { text: Core.tr("ui.sis_nuovo_utente") }
            Flow {
                width: col.width
                spacing: 10
                CampoTesto { id: nuovoNome; width: 180; etichetta: Core.tr("ui.sis_nome_utente"); aiuto: "anna" }
                CampoTesto { id: nuovoCompleto; width: 240; etichetta: Core.tr("ui.sis_nome_completo") }
                CampoTesto { id: nuovaPw; width: 180; etichetta: Core.tr("ui.sis_password"); Component.onCompleted: input.echoMode = TextInput.Password }
                CampoTesto { id: nuovaPw2; width: 180; etichetta: Core.tr("ui.sis_password_ripeti"); Component.onCompleted: input.echoMode = TextInput.Password }
            }
            Row {
                spacing: 10
                Pulsante { id: nuovoAdmin; implicitHeight: Core.alto(30); dimensione: 12; contorno: !accento; testo: Core.tr("ui.sis_amministratore_gruppo", imp.gruppoAdmin); onPremuto: accento = !accento }
                Pulsante {
                    implicitHeight: Core.alto(30); dimensione: 12; accento: true
                    testo: imp.inCorso === "nuovo" ? "…" : Core.tr("ui.sis_crea_utente")
                    onPremuto: {
                        if (nuovaPw.testo !== nuovaPw2.testo || nuovaPw.testo === "") { imp.errore = Core.tr("ui.sis_password_diverse"); imp.erroreDi = "nuovo"; return }
                        let a = ["user-add", nuovoNome.testo.trim()]
                        if (nuovoCompleto.testo.trim()) a = a.concat(["--full", nuovoCompleto.testo.trim()])
                        if (nuovoAdmin.accento) a.push("--admin")
                        imp.esegui("nuovo", a, nuovaPw.testo)
                    }
                }
            }
            Errore { width: col.width; visible: imp.erroreDi === "nuovo" && imp.errore !== ""; text: imp.errore }
        }
        Item { width: 1; height: 10 }
    }
}
