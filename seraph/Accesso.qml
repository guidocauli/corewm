// Seraph — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Accesso: utente, richieste di PAM (password, codici, avvisi) tramite
// greetd, sessione, spegnimento. Il protocollo di greetd:
//   create_session(utente) → messaggi di autenticazione (uno o più, con o
//   senza risposta) → pronto → start_session(comando, ambiente)
// Un accesso non riuscito chiude la sessione di greetd: se ne apre un'altra
// dopo l'attesa configurata (fail_delay), così i tentativi non corrono.
import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: a
    // la finestra è cambiata (l'accesso segue il mouse): il fuoco torna al campo
    function riprendiFuoco() {
        if (utente !== "") campo.forceActiveFocus()
        else if (altroUtente) campoNome.forceActiveFocus()
    }

    // --- stato ------------------------------------------------------------------
    property string utente: ""
    property string sessione: ""
    property string richiesta: ""    // la domanda di PAM in corso ("Password: ")
    property bool eco: false          // la risposta si vede (nome, codice) o no (password)
    property bool inAttesa: false     // risposta inviata, greetd non ha ancora risposto
    property bool fermo: false        // attesa dopo un errore
    property string avviso: ""        // messaggi informativi di PAM
    property string errore: ""
    property bool altroUtente: false  // nome scritto a mano invece che dall'elenco
    readonly property var utenti: Core.info.users || []
    readonly property var sessioni: Core.info.sessions || []
    readonly property var sessioneScelta: sessioni.find(s => s.id === sessione) || null
    readonly property bool nascosti: !!(Core.info.config && Core.info.config.hide_users)

    // scelte iniziali: l'ultimo utente e l'ultima sessione, o i default
    property bool iniziato: false
    Connections {
        target: Core
        function onProntoChanged() { a.inizia() }
    }
    Component.onCompleted: if (Core.pronto) inizia()
    function inizia() {
        if (iniziato || !Core.pronto) return
        iniziato = true
        const ultima = Core.info.last || {}
        const def = (Core.info.config || {}).default_session || ""
        const ids = sessioni.map(s => s.id)
        sessione = ids.indexOf(ultima.session) >= 0 ? ultima.session
                 : ids.indexOf(def) >= 0 ? def
                 : ids.indexOf("corewm") >= 0 ? "corewm" : (ids[0] || "")
        if (nascosti || utenti.length === 0) { altroUtente = true; Qt.callLater(() => campoNome.forceActiveFocus()); return }
        const u = utenti.find(x => x.name === ultima.user) || (utenti.length === 1 ? utenti[0] : null)
        if (u) scegli(u.name)
    }

    // --- greetd -------------------------------------------------------------------
    // Il protocollo passa da corewmctl seraph-greetd (righe JSON su stdin e
    // stdout), che legge i messaggi di greetd per intero anche quando arrivano
    // a pezzi. Ogni richiesta ha una sola risposta, nello stesso ordine: la
    // coda dice a quale richiesta risponde greetd.
    readonly property bool disponibile: Quickshell.env("GREETD_SOCK") !== "" && ponte.running
    property var coda: []              // "crea", "risposta", "avvio", "annulla"
    property bool sessioneAperta: false
    function manda(o, per) {
        coda = coda.concat([per])
        ponte.write(JSON.stringify(o) + "\n")
    }
    function chiudiSessione() {
        if (!sessioneAperta) return
        sessioneAperta = false
        manda({ type: "cancel_session" }, "annulla")
    }
    Process {
        id: ponte
        command: [Core.ctl, "seraph-greetd"]
        running: Quickshell.env("GREETD_SOCK") !== ""
        stdinEnabled: true
        stdout: SplitParser { onRead: riga => { try { a.risposta(JSON.parse(riga)) } catch (e) {} } }
        onExited: { a.coda = []; a.sessioneAperta = false; a.inAttesa = false; a.richiesta = "" }
    }
    function risposta(r) {
        const per = coda.length ? coda[0] : ""
        coda = coda.slice(1)
        if (per === "annulla") return
        if (r.type === "auth_message") {
            const t = r.auth_message_type
            if (t === "secret" || t === "visible") {
                inAttesa = false
                richiesta = String(r.auth_message || "").trim() || Core.tr("ui.seraph_password")
                eco = t === "visible"
                Qt.callLater(() => campo.forceActiveFocus())
            } else {
                // avviso o errore di PAM senza domanda: si conferma e si va avanti
                if (t === "error") errore = r.auth_message || ""
                else avviso = r.auth_message || ""
                manda({ type: "post_auth_message_response" }, "risposta")
            }
        } else if (r.type === "success") {
            if (per === "avvio") { Qt.quit(); return }
            // autenticato: si avvia la sessione scelta
            avvia()
        } else if (r.type === "error") {
            // greetd vuole che la sessione si annulli dopo un errore
            chiudiSessione()
            richiesta = ""; inAttesa = false
            errore = r.error_type === "auth_error" ? Core.tr("ui.seraph_fallito") : (r.description || "")
            fermo = true
            pausa.restart()
        }
    }
    function scegli(nome) {
        if (!disponibile || fermo) return
        nome = String(nome).trim()
        if (!nome) return
        errore = ""; avviso = ""; richiesta = ""; inAttesa = true
        campo.text = ""
        chiudiSessione()
        utente = nome
        sessioneAperta = true
        manda({ type: "create_session", username: nome }, "crea")
    }
    function rispondi() {
        if (inAttesa || fermo || richiesta === "") return
        const r = campo.text
        campo.text = ""
        inAttesa = true
        manda({ type: "post_auth_message_response", response: r }, "risposta")
    }
    function annulla() {
        chiudiSessione()
        utente = ""; richiesta = ""; avviso = ""; inAttesa = false; campo.text = ""
        if (nascosti || utenti.length === 0) { altroUtente = true; campoNome.text = ""; campoNome.forceActiveFocus() }
    }
    function avvia() {
        const s = sessioneScelta
        if (!s) { errore = Core.tr("ui.seraph_senza_sessione"); chiudiSessione(); inAttesa = false; return }
        Core.ricorda(utente, s.id)
        richiesta = ""; inAttesa = true
        manda({ type: "start_session", cmd: s.argv, env: s.env }, "avvio")
    }
    // dopo un errore: una nuova sessione di greetd per lo stesso utente
    Timer {
        id: pausa
        interval: Math.max(1, Number((Core.info.config || {}).fail_delay) || 2) * 1000
        onTriggered: {
            a.fermo = false
            if (a.utente) a.scegli(a.utente)
        }
    }

    // --- aspetto ------------------------------------------------------------------
    // posizione fissa: scegliere l'utente non sposta nulla
    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.round(parent.height * 0.24)
        width: 460
        spacing: 18

        Orologio { anchors.horizontalCenter: parent.horizontalCenter }
        Item { width: 1; height: 16 }

        // utenti: un pulsante ciascuno, o il nome da scrivere
        // utenti: elenco a tendina, con la voce per scrivere un altro nome
        Tendina {
            id: sceltaUtente
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width
            visible: !a.altroUtente && !a.nascosti && a.utenti.length > 0
            voci: a.utenti.map(u => ({ id: u.name, text: u.full ? u.full + " (" + u.name + ")" : u.name }))
                  .concat([{ id: "\u0001altro", text: Core.tr("ui.seraph_altro_utente") }])
            valore: a.utente
            vuoto: Core.tr("ui.seraph_scegli_utente")
            onScelto: n => {
                if (n === "\u0001altro") { a.annulla(); a.altroUtente = true; campoNome.forceActiveFocus() }
                else a.scegli(n)
            }
        }
        Casella {
            id: casellaNome
            visible: a.altroUtente && a.utente === ""
            TextInput {
                id: campoNome
                anchors { fill: parent; leftMargin: 16; rightMargin: 16 }
                verticalAlignment: TextInput.AlignVCenter
                color: Core.c.text
                font.family: Core.car(18, "text"); font.pixelSize: Core.px(18, "text"); font.hintingPreference: Core.nitido(18, "text"); font.letterSpacing: Core.passo(18, "text")
                maximumLength: 64
                enabled: !a.fermo
                Keys.onReturnPressed: a.scegli(text)
                Keys.onEnterPressed: a.scegli(text)
                Keys.onEscapePressed: if (!a.nascosti && a.utenti.length > 0) a.altroUtente = false
                Text {
                    visible: !parent.text
                    anchors.verticalCenter: parent.verticalCenter
                    text: Core.tr("ui.seraph_utente")
                    color: Core.c.dim_text
                    font: parent.font
                }
            }
        }

        // utente scelto: nome e macchina
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: a.utente !== "" && (a.altroUtente || a.nascosti)
            spacing: 10
            Hex { width: 26; height: 22; anchors.verticalCenter: parent.verticalCenter; riempimento: Core.c.accent }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: a.utente + "@" + (Core.info.hostname || "")
                color: Core.c.text
                font.family: Core.car(16, "text"); font.pixelSize: Core.px(16, "text"); font.hintingPreference: Core.nitido(16, "text"); font.letterSpacing: Core.passo(16, "text")
            }
        }
        Casella {
            visible: a.utente !== ""
            linea: a.errore ? Core.c.critical : (campo.activeFocus ? Core.c.accent : Core.c.inactive_line)
            TextInput {
                id: campo
                anchors { fill: parent; leftMargin: 16; rightMargin: 16 }
                verticalAlignment: TextInput.AlignVCenter
                echoMode: a.eco ? TextInput.Normal : TextInput.Password
                passwordCharacter: "●"
                color: Core.c.text
                font.family: Core.car(18, "text"); font.pixelSize: Core.px(18, "text"); font.hintingPreference: Core.nitido(18, "text"); font.letterSpacing: Core.passo(18, "text")
                enabled: !a.inAttesa && !a.fermo && a.richiesta !== ""
                // niente copia della password, niente menu
                selectByMouse: false
                onTextChanged: if (text) a.errore = ""
                Keys.onReturnPressed: a.rispondi()
                Keys.onEnterPressed: a.rispondi()
                Keys.onEscapePressed: a.annulla()
                Text {
                    visible: !parent.text
                    anchors.verticalCenter: parent.verticalCenter
                    text: a.fermo ? Core.tr("ui.seraph_attendi") : a.inAttesa ? Core.tr("ui.seraph_verifica") : a.richiesta
                    color: Core.c.dim_text
                    font: parent.font
                }
            }
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            visible: text !== ""
            text: a.avviso
            color: Core.c.dim_text
            font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            visible: text !== ""
            text: !a.disponibile ? Core.tr("ui.seraph_no_greetd") : a.errore
            color: Core.c.critical
            font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
        }
    }

    // in basso: sessione, macchina, spegnimento
    Row {
        anchors { left: parent.left; bottom: parent.bottom; margins: 24 }
        spacing: 10
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: Core.tr("ui.seraph_sessione")
            color: Core.c.dim_text
            font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
        }
        Tendina {
            width: 260
            anchors.verticalCenter: parent.verticalCenter
            voci: a.sessioni.map(s => ({ id: s.id, text: s.name + (s.type === "x11" ? " (X11)" : ""), dettaglio: s.comment || "" }))
            valore: a.sessione
            vuoto: Core.tr("ui.seraph_senza_sessione")
            onScelto: s => a.sessione = s
        }
    }
    Row {
        anchors { right: parent.right; bottom: parent.bottom; margins: 24 }
        spacing: 8
        visible: (Core.info.config || {}).power_buttons !== false
        Pulsante { implicitHeight: 30; dimensione: 12; testo: Core.tr("ui.seraph_sospendi"); onPremuto: Core.energia("suspend") }
        Pulsante { implicitHeight: 30; dimensione: 12; testo: Core.tr("ui.seraph_riavvia"); onPremuto: Core.energia("reboot") }
        Pulsante { implicitHeight: 30; dimensione: 12; colore: Core.c.critical; testo: Core.tr("ui.seraph_spegni"); onPremuto: Core.energia("poweroff") }
    }
    Text {
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 30 }
        visible: parent.width > 1000   // su schermi stretti finirebbe sulla sessione
        text: "SERAPH · CORE:WM"
        color: Core.alfa(Core.c.dim_text, 0.6)
        font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles", "", 4)
    }

    component Casella: Smussato {
        width: parent.width; height: 48; smusso: 10
        riempimento: Core.c.surface
        linea: Core.c.inactive_line
    }
}
