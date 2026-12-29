// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Portachiavi (corewmctl pass, keys): password di pass
// (password store cifrato con GPG: copia negli appunti per poco e fuori
// dalla cronologia, mostra, genera, aggiungi, togli, sincronizza con git),
// chiavi GnuPG (nuova, cerca, importa, esporta, copia, scadenza,
// passphrase, copia di sicurezza, pubblica, certifica, elimina) e stato del
// servizio dei segreti. Le passphrase le chiede pinentry.
import QtQuick
import Quickshell
import Quickshell.Io

Flickable {
    BarraScorrimento { fuori: 8 }
    onContentYChanged: Core.segnaScorrimento()
    id: imp
    contentHeight: col.implicitHeight
    clip: true

    readonly property bool visibile: Core.impostazioniAperte && Core.sezione === "keyring"
    property var archivio: null
    property var chiavi: []
    property var segreti: null
    property string errore: ""
    property string erroreDi: ""
    property string inCorso: ""
    property string avviso: ""
    property string avvisoDi: ""
    property string mostrata: ""             // voce con il contenuto in vista
    property string contenuto: ""
    property string daConfermare: ""         // "azione:oggetto" in attesa del secondo clic
    property string apertaChiave: ""
    readonly property var mie: chiavi.filter(k => k.secret)
    readonly property var vociFiltrate: {
        const v = archivio ? archivio.entries || [] : []
        const f = filtro.testo.trim().toLowerCase()
        return f ? v.filter(x => x.toLowerCase().indexOf(f) >= 0) : v
    }

    component Nota: Text { color: Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text"); wrapMode: Text.WordWrap }
    component Errore: Text { color: Core.c.critical; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text"); wrapMode: Text.WordWrap }
    component Avviso: Text { color: Core.c.accent; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text"); wrapMode: Text.WordWrap }
    component Riga: Text { color: Core.c.text; font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text"); elide: Text.ElideRight }
    component Lettura: Process {
        id: lp
        property var fatto: function (d) {}
        stdout: StdioCollector { onStreamFinished: { try { lp.fatto(JSON.parse(text)) } catch (e) {} } }
    }
    Lettura { id: procArchivio; command: [Core.ctl, "--json", "pass", "status"]; fatto: d => imp.archivio = d }
    Lettura { id: procChiavi; command: [Core.ctl, "--json", "keys", "list"]; fatto: d => imp.chiavi = d }
    Lettura { id: procSegreti; command: [Core.ctl, "--json", "keys", "secrets"]; fatto: d => imp.segreti = d }
    function aggiorna() {
        for (const p of [procArchivio, procChiavi, procSegreti]) { p.running = false; p.running = true }
    }
    onVisibileChanged: if (visibile) aggiorna(); else nascondi()
    Component.onCompleted: if (visibile) aggiorna()

    // --- azioni ----------------------------------------------------------------------
    Process {
        id: procAzione
        property string di: ""
        property var poi: null
        property string segreto: ""
        stdinEnabled: true
        onStarted: { write(segreto); segreto = ""; stdinEnabled = false }
        stdout: StdioCollector { id: outAzione }
        stderr: StdioCollector {
            onStreamFinished: if (text.trim()) { imp.errore = text.trim().replace(/^corewmctl:\s*/, ""); imp.erroreDi = procAzione.di }
        }
        onExited: codice => {
            if (codice === 0 && procAzione.poi) { let d = null; try { d = JSON.parse(outAzione.text) } catch (e) {} procAzione.poi(d) }
            imp.inCorso = ""
            procAzione.stdinEnabled = true
            imp.aggiorna()
        }
    }
    // argv senza "corewmctl --json"; segreto su stdin
    function esegui(di, argv, poi, segreto) {
        if (procAzione.running) return
        errore = ""; erroreDi = ""; avviso = ""; avvisoDi = ""
        inCorso = di
        procAzione.di = di
        procAzione.poi = poi || null
        procAzione.segreto = segreto || ""
        procAzione.command = [Core.ctl, "--json"].concat(argv)
        procAzione.running = true
    }
    function annuncia(di, testo) { avviso = testo; avvisoDi = di }
    // conferma con un secondo clic entro 5 secondi
    function conferma(chiave) {
        if (daConfermare === chiave) { daConfermare = ""; return true }
        daConfermare = chiave; tConferma.restart(); return false
    }
    Timer { id: tConferma; interval: 5000; onTriggered: imp.daConfermare = "" }
    // il contenuto di una voce resta in vista 30 secondi al massimo
    function nascondi() { mostrata = ""; contenuto = "" }
    Timer { id: tNascondi; interval: 30000; onTriggered: imp.nascondi() }
    function data(s) { return s ? Qt.formatDate(new Date(s * 1000), "yyyy-MM-dd") : "" }
    function scade(k) {
        if (!k.expires) return Core.tr("ui.pc_non_scade")
        const giorni = (k.expires * 1000 - Date.now()) / 86400000
        if (giorni < 0) return Core.tr("ui.pc_scaduta", data(k.expires))
        return Core.tr("ui.pc_scade", data(k.expires))
    }
    function impronta(f) { return (f || "").replace(/(.{4})/g, "$1 ").trim() }

    Column {
        id: col
        width: imp.width
        spacing: 12

        Scheda {
            nome: "passwords"
            // --- password ---
            Nota { width: col.width; visible: !!imp.archivio && !imp.archivio.installed; text: Core.tr("ui.pc_senza_pass") }
            // da inizializzare
            Column {
                width: col.width
                spacing: 8
                visible: !!imp.archivio && imp.archivio.installed && !imp.archivio.initialized
                Nota { width: parent.width; text: Core.tr("ui.pc_inizializza_aiuto", imp.archivio ? imp.archivio.dir : "") }
                Nota { width: parent.width; visible: imp.mie.length === 0; text: Core.tr("ui.pc_serve_chiave") }
                Row {
                    spacing: 10
                    visible: imp.mie.length > 0
                    Tendina {
                        id: chiaveInit
                        width: 420
                        voci: imp.mie.map(k => ({ id: k.fingerprint, text: (k.uids[0] || k.keyid) + " · " + k.keyid }))
                        valore: imp.mie.length ? imp.mie[0].fingerprint : ""
                        onScelto: v => valore = v
                    }
                    Pulsante {
                        implicitHeight: Core.alto(30); dimensione: 12; accento: true
                        testo: imp.inCorso === "init" ? "…" : Core.tr("ui.pc_inizializza")
                        onPremuto: imp.esegui("init", ["pass", "init", chiaveInit.valore])
                    }
                }
            }
            // archivio pronto
            Column {
                width: col.width
                spacing: 8
                visible: !!imp.archivio && imp.archivio.initialized
                Nota {
                    width: parent.width
                    text: Core.tr("ui.pc_archivio", imp.archivio ? imp.archivio.dir : "", imp.archivio ? (imp.archivio.entries || []).length : 0)
                          + (imp.archivio && imp.archivio.git ? "  ·  git" : "")
                }
                Row {
                    spacing: 10
                    CampoTesto { id: filtro; width: 300; etichetta: Core.tr("ui.pc_filtra") }
                    Pulsante {
                        anchors.bottom: parent.bottom
                        visible: !!imp.archivio && imp.archivio.git
                        implicitHeight: Core.alto(30); dimensione: 12; contorno: true
                        testo: imp.inCorso === "sync" ? "…" : Core.tr("ui.pc_sincronizza")
                        onPremuto: imp.esegui("sync", ["pass", "sync"], () => imp.annuncia("sync", Core.tr("ui.pc_sincronizzato")))
                    }
                }
                Avviso { width: parent.width; visible: imp.avvisoDi === "sync"; text: imp.avviso }
                Errore { width: parent.width; visible: imp.erroreDi === "sync" && imp.errore !== ""; text: imp.errore }
                Repeater {
                    model: imp.vociFiltrate.slice(0, 150)
                    Column {
                        id: vc
                        required property string modelData
                        width: col.width
                        spacing: 4
                        Item {
                            width: parent.width; height: Core.alto(32)
                            Rectangle { anchors.fill: parent; color: mVoce.containsMouse ? Core.alfa(Core.c.accent, 0.06) : "transparent" }
                            MouseArea { id: mVoce; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                            Riga {
                                anchors { left: parent.left; leftMargin: 8; right: azioniVoce.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                text: vc.modelData
                            }
                            Row {
                                id: azioniVoce
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                spacing: 6
                                Pulsante {
                                    implicitHeight: Core.alto(26); dimensione: 11; accento: true
                                    testo: imp.inCorso === "copia:" + vc.modelData ? "…" : Core.tr("ui.pc_copia")
                                    onPremuto: imp.esegui("copia:" + vc.modelData, ["pass", "copy", vc.modelData], d => imp.annuncia("voce:" + vc.modelData, Core.tr("ui.pc_copiata", d ? d.seconds : 45)))
                                }
                                Pulsante {
                                    implicitHeight: Core.alto(26); dimensione: 11; contorno: true
                                    testo: imp.mostrata === vc.modelData ? Core.tr("ui.pc_nascondi") : imp.inCorso === "mostra:" + vc.modelData ? "…" : Core.tr("ui.pc_mostra")
                                    onPremuto: {
                                        if (imp.mostrata === vc.modelData) { imp.nascondi(); return }
                                        imp.esegui("mostra:" + vc.modelData, ["pass", "show", vc.modelData], d => { imp.mostrata = vc.modelData; imp.contenuto = d ? d.content : ""; tNascondi.restart() })
                                    }
                                }
                                Pulsante {
                                    implicitHeight: Core.alto(26); dimensione: 11
                                    contorno: imp.daConfermare !== "rigenera:" + vc.modelData; accento: !contorno
                                    testo: imp.daConfermare === "rigenera:" + vc.modelData ? Core.tr("ui.pc_conferma") : Core.tr("ui.pc_rigenera")
                                    onPremuto: if (imp.conferma("rigenera:" + vc.modelData)) {
                                        imp.nascondi()
                                        imp.esegui("voce:" + vc.modelData, ["pass", "generate", vc.modelData, lunghezza.valore, "--in-place"].concat(simboli.accento ? [] : ["--no-symbols"]),
                                                   () => imp.annuncia("voce:" + vc.modelData, Core.tr("ui.pc_rigenerata")))
                                    }
                                }
                                Pulsante {
                                    implicitHeight: Core.alto(26); dimensione: 11; colore: Core.c.critical
                                    contorno: imp.daConfermare !== "togli:" + vc.modelData; accento: !contorno
                                    testo: imp.daConfermare === "togli:" + vc.modelData ? Core.tr("ui.pc_conferma") : Core.tr("ui.pc_rimuovi")
                                    onPremuto: if (imp.conferma("togli:" + vc.modelData)) { imp.nascondi(); imp.esegui("voce:" + vc.modelData, ["pass", "remove", vc.modelData]) }
                                }
                            }
                        }
                        Text {
                            width: parent.width - 16; x: 8
                            visible: imp.mostrata === vc.modelData
                            text: imp.contenuto
                            textFormat: Text.PlainText
                            wrapMode: Text.WrapAnywhere
                            color: Core.c.accent; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                        }
                        Avviso { width: parent.width; visible: imp.avvisoDi === "voce:" + vc.modelData; text: imp.avviso }
                        Errore {
                            width: parent.width
                            visible: imp.errore !== "" && (imp.erroreDi === "voce:" + vc.modelData || imp.erroreDi === "copia:" + vc.modelData || imp.erroreDi === "mostra:" + vc.modelData)
                            text: imp.errore
                        }
                    }
                }
                Nota { width: parent.width; visible: imp.vociFiltrate.length > 150; text: Core.tr("ui.pc_altre", imp.vociFiltrate.length - 150) }
                // nuova voce
                Nota { text: Core.tr("ui.pc_nuova") }
                Flow {
                    width: parent.width
                    spacing: 10
                    CampoTesto { id: nomeVoce; width: 240; etichetta: Core.tr("ui.pc_nome_voce"); aiuto: "lavoro/proxmox" }
                    CampoTesto { id: pwVoce; width: 200; etichetta: Core.tr("ui.pc_password_voce"); aiuto: Core.tr("ui.pc_vuota_genera"); Component.onCompleted: input.echoMode = TextInput.Password }
                    CampoTesto { id: utenteVoce; width: 180; etichetta: Core.tr("ui.pc_utente") }
                    CampoTesto { id: urlVoce; width: 260; etichetta: "URL" }
                }
                Row {
                    spacing: 10
                    Text { anchors.verticalCenter: parent.verticalCenter; text: Core.tr("ui.pc_generate"); color: Core.c.text; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text") }
                    Tendina { id: lunghezza; width: 90; voci: [16, 20, 24, 32, 40, 64].map(n => ({ id: String(n), text: String(n) })); valore: "24"; onScelto: v => valore = v }
                    Pulsante { id: simboli; implicitHeight: Core.alto(28); dimensione: 11; accento: true; contorno: !accento; testo: Core.tr("ui.pc_simboli"); onPremuto: accento = !accento }
                    Pulsante {
                        implicitHeight: Core.alto(30); dimensione: 12; accento: true
                        testo: imp.inCorso === "nuova" ? "…" : Core.tr("ui.pc_aggiungi")
                        onPremuto: {
                            const n = nomeVoce.testo.trim()
                            const extra = (utenteVoce.testo.trim() ? "user: " + utenteVoce.testo.trim() + "\n" : "") + (urlVoce.testo.trim() ? "url: " + urlVoce.testo.trim() + "\n" : "")
                            const pulisci = () => { nomeVoce.testo = ""; pwVoce.testo = ""; utenteVoce.testo = ""; urlVoce.testo = ""; imp.annuncia("nuova", Core.tr("ui.pc_aggiunta", n)) }
                            if (pwVoce.testo !== "") {
                                imp.esegui("nuova", ["pass", "insert", n, "--new"], pulisci, pwVoce.testo + "\n" + extra)
                            } else if (extra === "") {
                                imp.esegui("nuova", ["pass", "generate", n, lunghezza.valore].concat(simboli.accento ? [] : ["--no-symbols"]), pulisci)
                            } else {
                                // password generata e righe in più
                                imp.esegui("nuova", ["pass", "insert", n, "--generate", lunghezza.valore].concat(simboli.accento ? [] : ["--no-symbols"]), pulisci, extra)
                            }
                        }
                    }
                }
                Avviso { width: parent.width; visible: imp.avvisoDi === "nuova"; text: imp.avviso }
                Errore { width: parent.width; visible: imp.erroreDi === "nuova" && imp.errore !== ""; text: imp.errore }
            }
            Errore { width: col.width; visible: imp.erroreDi === "init" && imp.errore !== ""; text: imp.errore }

        }
        Scheda {
            nome: "keys"
            // --- chiavi GPG ---
            Nota { width: col.width; text: Core.tr("ui.pc_chiavi_aiuto") }
            Repeater {
                model: imp.chiavi
                Smussato {
                    id: kc
                    required property var modelData
                    readonly property var k: modelData
                    readonly property bool aperta: imp.apertaChiave === k.fingerprint
                    width: col.width
                    height: colK.implicitHeight + 16
                    riempimento: k.secret ? Core.alfa(Core.c.accent, 0.08) : Core.c.surface
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: imp.apertaChiave = kc.aperta ? "" : kc.k.fingerprint }
                    Column {
                        id: colK
                        x: 12; y: 8; width: parent.width - 24
                        spacing: 6
                        Riga { width: parent.width; text: (kc.k.uids[0] || kc.k.keyid) + (kc.k.uids.length > 1 ? "  (+" + (kc.k.uids.length - 1) + ")" : "") }
                        Text {
                            width: parent.width; elide: Text.ElideRight
                            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                            color: kc.k.validity === "e" || kc.k.validity === "r" ? Core.c.critical : Core.c.dim_text
                            text: kc.k.keyid + "  ·  " + kc.k.algo + "  ·  " + imp.scade(kc.k)
                                  + (kc.k.secret ? "  ·  " + Core.tr("ui.pc_tua") : kc.k.validity === "f" || kc.k.validity === "u" ? "  ·  " + Core.tr("ui.pc_verificata") : "")
                                  + (kc.k.validity === "r" ? "  ·  " + Core.tr("ui.pc_revocata") : "")
                        }
                        Column {
                            visible: kc.aperta
                            width: parent.width
                            spacing: 8
                            Text { text: imp.impronta(kc.k.fingerprint); color: Core.c.text; font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text") }
                            Repeater { model: kc.k.uids.slice(1); Nota { required property string modelData; text: modelData } }
                            Nota { visible: !!kc.k.revocation; width: parent.width; text: Core.tr("ui.pc_revoca", kc.k.revocation || "") }
                            Flow {
                                width: parent.width
                                spacing: 6
                                Pulsante { implicitHeight: Core.alto(26); dimensione: 11; contorno: true; testo: Core.tr("ui.pc_copia_pubblica"); onPremuto: imp.esegui(kc.k.fingerprint, ["keys", "copy", kc.k.fingerprint], () => imp.annuncia(kc.k.fingerprint, Core.tr("ui.pc_pubblica_copiata"))) }
                                Pulsante { implicitHeight: Core.alto(26); dimensione: 11; contorno: true; testo: Core.tr("ui.pc_esporta"); onPremuto: imp.esegui(kc.k.fingerprint, ["keys", "export", kc.k.fingerprint], d => imp.annuncia(kc.k.fingerprint, Core.tr("ui.pc_salvata", d ? d.file : ""))) }
                                Pulsante {
                                    visible: kc.k.secret
                                    implicitHeight: Core.alto(26); dimensione: 11; contorno: true
                                    testo: Core.tr("ui.pc_passphrase")
                                    onPremuto: imp.esegui(kc.k.fingerprint, ["keys", "passwd", kc.k.fingerprint], () => imp.annuncia(kc.k.fingerprint, Core.tr("ui.pc_passphrase_cambiata")))
                                }
                                Pulsante {
                                    visible: kc.k.secret
                                    implicitHeight: Core.alto(26); dimensione: 11; contorno: true
                                    testo: Core.tr("ui.pc_copia_sicurezza")
                                    onPremuto: imp.esegui(kc.k.fingerprint, ["keys", "backup", kc.k.fingerprint], d => imp.annuncia(kc.k.fingerprint, Core.tr("ui.pc_copia_salvata", d ? d.file : "")))
                                }
                                Pulsante {
                                    visible: kc.k.secret
                                    implicitHeight: Core.alto(26); dimensione: 11
                                    contorno: imp.daConfermare !== "pubblica:" + kc.k.fingerprint; accento: !contorno
                                    testo: imp.daConfermare === "pubblica:" + kc.k.fingerprint ? Core.tr("ui.pc_conferma") : Core.tr("ui.pc_pubblica")
                                    onPremuto: if (imp.conferma("pubblica:" + kc.k.fingerprint)) imp.esegui(kc.k.fingerprint, ["keys", "publish", kc.k.fingerprint], () => imp.annuncia(kc.k.fingerprint, Core.tr("ui.pc_pubblicata")))
                                }
                                Pulsante {
                                    visible: !kc.k.secret && kc.k.validity !== "f" && kc.k.validity !== "u"
                                    implicitHeight: Core.alto(26); dimensione: 11
                                    contorno: imp.daConfermare !== "certifica:" + kc.k.fingerprint; accento: !contorno
                                    testo: imp.daConfermare === "certifica:" + kc.k.fingerprint ? Core.tr("ui.pc_impronta_giusta") : Core.tr("ui.pc_certifica")
                                    onPremuto: if (imp.conferma("certifica:" + kc.k.fingerprint)) imp.esegui(kc.k.fingerprint, ["keys", "certify", kc.k.fingerprint])
                                }
                                Pulsante {
                                    implicitHeight: Core.alto(26); dimensione: 11; colore: Core.c.critical
                                    contorno: imp.daConfermare !== "elimina:" + kc.k.fingerprint; accento: !contorno
                                    testo: imp.daConfermare === "elimina:" + kc.k.fingerprint ? Core.tr(kc.k.secret ? "ui.pc_conferma_segreta" : "ui.pc_conferma") : Core.tr("ui.pc_elimina")
                                    onPremuto: if (imp.conferma("elimina:" + kc.k.fingerprint)) imp.esegui(kc.k.fingerprint, ["keys", "delete", kc.k.fingerprint].concat(kc.k.secret ? ["--secret"] : []))
                                }
                            }
                            Row {
                                visible: kc.k.secret
                                spacing: 8
                                Text { anchors.verticalCenter: parent.verticalCenter; text: Core.tr("ui.pc_nuova_scadenza"); color: Core.c.text; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text") }
                                Repeater {
                                    model: ["1y", "2y", "5y", "0"]
                                    Pulsante {
                                        required property string modelData
                                        implicitHeight: Core.alto(26); dimensione: 11; contorno: true
                                        testo: modelData === "0" ? Core.tr("ui.pc_mai") : modelData === "1y" ? Core.tr("ui.pc_un_anno") : Core.tr("ui.pc_anni", parseInt(modelData))
                                        onPremuto: imp.esegui(kc.k.fingerprint, ["keys", "expire", kc.k.fingerprint, modelData])
                                    }
                                }
                            }
                            Avviso { width: parent.width; visible: imp.avvisoDi === kc.k.fingerprint; text: imp.avviso }
                            Errore { width: parent.width; visible: imp.erroreDi === kc.k.fingerprint && imp.errore !== ""; text: imp.errore }
                        }
                    }
                }
            }
            // nuova coppia, ricerca, importazione
            Flow {
                width: col.width
                spacing: 10
                CampoTesto { id: nomeChiave; width: 220; etichetta: Core.tr("ui.pc_nome_completo") }
                CampoTesto { id: emailChiave; width: 260; etichetta: "Email" }
                Pulsante {
                    implicitHeight: Core.alto(30); dimensione: 12; accento: true
                    testo: imp.inCorso === "nuovachiave" ? "…" : Core.tr("ui.pc_crea_chiave")
                    onPremuto: imp.esegui("nuovachiave", ["keys", "new", nomeChiave.testo.trim(), emailChiave.testo.trim()], () => { nomeChiave.testo = ""; emailChiave.testo = ""; imp.annuncia("nuovachiave", Core.tr("ui.pc_chiave_creata")) })
                }
            }
            Avviso { width: col.width; visible: imp.avvisoDi === "nuovachiave"; text: imp.avviso }
            Errore { width: col.width; visible: imp.erroreDi === "nuovachiave" && imp.errore !== ""; text: imp.errore }
            Flow {
                width: col.width
                spacing: 10
                CampoTesto { id: cercaChiave; width: 360; etichetta: Core.tr("ui.pc_cerca_chiave"); aiuto: "nome@esempio.it · impronta" }
                Pulsante {
                    implicitHeight: Core.alto(30); dimensione: 12; contorno: true
                    testo: imp.inCorso === "cerca" ? "…" : Core.tr("ui.pc_cerca")
                    onPremuto: imp.esegui("cerca", ["keys", "search", cercaChiave.testo.trim()], d => imp.annuncia("cerca", Core.tr("ui.pc_importate", d ? d.imported : 0)))
                }
                CampoTesto { id: fileChiave; width: 360; etichetta: Core.tr("ui.pc_importa_file"); aiuto: "~/Scaricati/chiave.asc" }
                Pulsante {
                    implicitHeight: Core.alto(30); dimensione: 12; contorno: true
                    testo: imp.inCorso === "importa" ? "…" : Core.tr("ui.pc_importa")
                    onPremuto: {
                        const p = fileChiave.testo.trim().replace(/^~(?=\/)/, Quickshell.env("HOME"))
                        imp.esegui("importa", ["keys", "import", p], d => { fileChiave.testo = ""; imp.annuncia("importa", Core.tr("ui.pc_importate", d ? d.imported : 0)) })
                    }
                }
            }
            Avviso { width: col.width; visible: imp.avvisoDi === "cerca" || imp.avvisoDi === "importa"; text: imp.avviso }
            Errore { width: col.width; visible: (imp.erroreDi === "cerca" || imp.erroreDi === "importa") && imp.errore !== ""; text: imp.errore }

        }
        Scheda {
            nome: "secrets"
            // --- servizio dei segreti ---
            Riga {
                width: col.width
                text: !imp.segreti ? "…" : imp.segreti.running ? Core.tr("ui.pc_segreti_attivo", imp.segreti.program || "?")
                      : imp.segreti.activatable ? Core.tr("ui.pc_segreti_attivabile") : Core.tr("ui.pc_segreti_assente")
            }
            Nota { width: col.width; text: Core.tr("ui.pc_segreti_aiuto") }
            Row {
                spacing: 10
                Nota { anchors.verticalCenter: parent.verticalCenter; text: Core.tr("ui.pc_ssh") }
                Pulsante { implicitHeight: Core.alto(26); dimensione: 11; contorno: true; testo: "SSH"; onPremuto: Core.sezione = "ssh" }
            }
        }
        Item { width: 1; height: 10 }
    }
}
