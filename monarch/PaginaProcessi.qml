// Monarch — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Processi: elenco o albero, filtro, ordinamento per colonna; sul processo
// scelto termina, uccidi, sospendi/riprendi, priorità (con pkexec per i
// processi degli altri utenti).
import QtQuick
import Quickshell

Item {
    id: pag
    property string filtro: ""
    property string ordine: "cpu"
    property bool giu: true
    property bool albero: false
    property bool soloMiei: false
    property int scelto: 0
    property bool comeRoot: false
    readonly property string io: Core.host && Core.hostDef && Core.hostDef.user ? Core.hostDef.user : Quickshell.env("USER") || ""
    Connections { target: Core; function onHostChanged() { pag.scelto = 0 } }

    readonly property var elenco: {
        const s = Core.sys
        if (!s || !s.processes) return []
        const q = filtro.trim().toLowerCase()
        let l = s.processes.filter(p => (!soloMiei || p.user === io)
            && (!q || p.name.toLowerCase().indexOf(q) >= 0 || p.cmd.toLowerCase().indexOf(q) >= 0 || String(p.pid) === q || p.user === q
                || (p.unit || "").toLowerCase() === q))
        const k = ordine, d = giu ? -1 : 1
        const cmp = (a, b) => {
            const x = k === "name" || k === "user" ? String(a[k]).localeCompare(String(b[k])) : (a[k] - b[k])
            return (x || a.pid - b.pid) * d
        }
        if (!albero || q) return l.sort(cmp)
        // albero: figli sotto i genitori, ordinati allo stesso modo
        const figli = {}, pid = {}
        for (const p of l) pid[p.pid] = true
        for (const p of l) { const g = pid[p.ppid] ? p.ppid : 0; (figli[g] = figli[g] || []).push(p) }
        const out = []
        const visita = (g, liv) => {
            for (const p of (figli[g] || []).sort(cmp)) { out.push(Object.assign({ livello: liv }, p)); if (liv < 30) visita(p.pid, liv + 1) }
        }
        visita(0, 0)
        return out
    }
    readonly property var proc: elenco.find(p => p.pid === scelto) || null
    // navigazione: da altre sezioni (filtro, ordine, processo) e briciole
    function apriCon(o) {
        if (o.filtro !== undefined) campo.text = o.filtro
        if (o.ordine) { ordine = o.ordine; giu = true }
        if (o.pid) scelto = o.pid
    }
    readonly property var briciole: proc ? [proc.pid + " · " + proc.name] : []
    function vaiBriciola(i) { if (i < 0) scelto = 0 }
    function segnale(sig) {
        if (!proc) return
        const ferma = sig === "TERM" || sig === "KILL" || sig === "STOP"
        Core.esegiSuHost(["signal", String(proc.pid), sig].concat(comeRoot ? ["--root"] : []), null,
            ferma ? Core.tr("ui.mo_conferma_segnale", sig, proc.pid + " · " + proc.name, Core.host) : "")
    }

    // --- testa: filtro e opzioni ---
    Flow {
        id: testa
        width: parent.width
        spacing: 12
        Smussato {
            width: Math.min(320, testa.width); height: Core.alto(32); smusso: 6
            riempimento: Core.c.surface
            linea: campo.activeFocus ? Core.c.accent : Core.c.inactive_line
            TextInput {
                id: campo
                Keys.onPressed: e => { if (e.key === Qt.Key_K && (e.modifiers & Qt.ControlModifier)) { Core.apriVaiA(); e.accepted = true } }
                anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                verticalAlignment: TextInput.AlignVCenter
                color: Core.c.text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                clip: true
                onTextChanged: pag.filtro = text
                Keys.onEscapePressed: text = ""
                Text { visible: !parent.text; anchors.verticalCenter: parent.verticalCenter; text: Core.tr("ui.mo_filtra_processi"); color: Core.c.dim_text; font: parent.font }
            }
        }
        Interruttore { testo: Core.tr("ui.mo_albero"); acceso: pag.albero; onCambiato: v => pag.albero = v }
        Interruttore { testo: Core.tr("ui.mo_solo_miei"); acceso: pag.soloMiei; onCambiato: v => pag.soloMiei = v }
        Testo {
            text: Core.tr("ui.mo_processi_mostrati", pag.elenco.length)
            color: Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
    }

    // --- colonne ---
    // finestra stretta: prima spariscono thread, nice, stato e utente
    readonly property var nascoste: {
        const opz = [["threads", 60], ["nice", 50], ["state", 50], ["user", 100]]
        let fisse = 70 + 100 + 70 + 90 + 60 + 50 + 50
        const out = {}
        for (const [id, l] of opz) { if (width - 12 - fisse >= 220) break; out[id] = true; fisse -= l }
        return out
    }
    function mostra(id) { return !nascoste[id] }
    readonly property var colonneTutte: [
        { id: "pid", key: "ui.mo_col_pid", larg: 70 },
        { id: "name", key: "ui.mo_col_nome", larg: 0 },
        { id: "user", key: "ui.mo_col_utente", larg: 100 },
        { id: "cpu", key: "ui.mo_col_cpu", larg: 70 },
        { id: "rss", key: "ui.mo_col_memoria", larg: 90 },
        { id: "threads", key: "ui.mo_col_thread", larg: 60 },
        { id: "nice", key: "ui.mo_col_nice", larg: 50 },
        { id: "state", key: "ui.mo_col_stato", larg: 50 }
    ]
    readonly property var colonne: colonneTutte.filter(c => mostra(c.id))
    readonly property real largNome: Math.max(120, width - colonne.reduce((s, c) => s + c.larg, 0) - 12)
    Row {
        id: intestazione
        anchors { top: testa.bottom; topMargin: 12 }
        x: 6
        Repeater {
            model: pag.colonne
            Item {
                required property var modelData
                width: modelData.larg || pag.largNome; height: Core.alto(22)
                Testo {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Core.tr(parent.modelData.key).toUpperCase() + (pag.ordine === parent.modelData.id ? (pag.giu ? " ▾" : " ▴") : "")
                    color: pag.ordine === parent.modelData.id ? Core.c.accent : Core.c.dim_text
                    font.family: Core.car(10, "titles"); font.pixelSize: Core.px(10, "titles"); font.hintingPreference: Core.nitido(10, "titles"); font.letterSpacing: Core.passo(10, "titles", "", 2)
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const id = parent.modelData.id
                        if (pag.ordine === id) pag.giu = !pag.giu
                        else { pag.ordine = id; pag.giu = id !== "name" && id !== "user" && id !== "pid" }
                    }
                }
            }
        }
    }
    ListView {
        BarraScorrimento {}
        id: lista
        anchors { top: intestazione.bottom; left: parent.left; right: parent.right; bottom: azioni.top; bottomMargin: 8 }
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: pag.elenco
        reuseItems: true
        delegate: Rectangle {
            id: riga
            required property var modelData
            required property int index
            width: lista.width; height: Core.alto(24)
            color: pag.scelto === modelData.pid ? Core.alfa(Core.c.accent, 0.2) : (index % 2 ? Core.alfa(Core.c.surface, 0.5) : "transparent")
            Row {
                x: 6
                anchors.verticalCenter: parent.verticalCenter
                Testo { width: 70; text: riga.modelData.pid; color: Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text") }
                Testo {
                    width: pag.largNome; elide: Text.ElideRight
                    text: (riga.modelData.livello ? "  ".repeat(riga.modelData.livello) + "└ " : "") + riga.modelData.name
                          + (riga.modelData.cmd && riga.modelData.cmd !== riga.modelData.name ? "   " + riga.modelData.cmd : "")
                    color: Core.c.text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                    textFormat: Text.PlainText
                    maximumLineCount: 1
                }
                Testo { visible: pag.mostra("user"); width: 100; elide: Text.ElideRight; text: riga.modelData.user; color: riga.modelData.user === pag.io ? Core.c.accent : Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text") }
                Testo { width: 70; text: riga.modelData.cpu.toFixed(1); color: riga.modelData.cpu > 50 ? Core.c.critical : Core.c.text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text") }
                Testo { width: 90; text: Core.misura(riga.modelData.rss); color: Core.c.text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text") }
                Testo { visible: pag.mostra("threads"); width: 60; text: riga.modelData.threads; color: Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text") }
                Testo { visible: pag.mostra("nice"); width: 50; text: riga.modelData.nice; color: riga.modelData.nice !== 0 ? Core.c.accent : Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text") }
                Testo { visible: pag.mostra("state"); width: 50; text: riga.modelData.state; color: riga.modelData.state === "Z" || riga.modelData.state === "D" ? Core.c.critical : Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text") }
            }
            // la pressione sceglie la riga e passa oltre: il testo sotto resta selezionabile
            MouseArea { anchors.fill: parent; onPressed: (m) => { pag.scelto = riga.modelData.pid; m.accepted = false } }
        }
    }

    // --- azioni sul processo scelto ---
    Flow {
        id: azioni
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        spacing: 8
        opacity: pag.proc ? 1 : 0.45
        Testo {
            width: 220; elide: Text.ElideRight
            text: pag.proc ? pag.proc.pid + " · " + pag.proc.name : Core.tr("ui.mo_nessun_processo")
            color: Core.c.accent
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        }
        Pulsante { implicitHeight: Core.alto(30); dimensione: 12; testo: Core.tr("ui.mo_termina"); onPremuto: pag.segnale("TERM") }
        Pulsante { implicitHeight: Core.alto(30); dimensione: 12; colore: Core.c.critical; contorno: true; testo: Core.tr("ui.mo_uccidi"); onPremuto: pag.segnale("KILL") }
        Pulsante {
            implicitHeight: Core.alto(30); dimensione: 12
            testo: Core.tr(pag.proc && pag.proc.state === "T" ? "ui.mo_riprendi" : "ui.mo_sospendi")
            onPremuto: pag.segnale(pag.proc && pag.proc.state === "T" ? "CONT" : "STOP")
        }
        Testo { text: Core.tr("ui.mo_priorita"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles") }
        Repeater {
            model: [-10, -5, 0, 5, 10, 19]
            Pulsante {
                required property int modelData
                implicitHeight: Core.alto(30); implicitWidth: 44; dimensione: 12
                accento: !!pag.proc && pag.proc.nice === modelData
                testo: (modelData > 0 ? "+" : "") + modelData
                onPremuto: if (pag.proc) Core.esegiSuHost(["renice", String(pag.proc.pid), String(modelData)].concat(pag.comeRoot || modelData < pag.proc.nice ? ["--root"] : []))
            }
        }
        Interruttore {
            testo: Core.tr(Core.host ? "ui.mo_come_root_sudo" : "ui.mo_come_root")
            acceso: pag.comeRoot
            onCambiato: v => pag.comeRoot = v
        }
        // il servizio systemd del processo
        Collegamento {
            visible: !!pag.proc && !!pag.proc.unit && /\.service$/.test(pag.proc.unit)
            height: Core.alto(30); verticalAlignment: Text.AlignVCenter
            testo: pag.proc ? Core.tr("ui.mo_link_servizio", pag.proc.unit) : ""
            onPremuto: Core.naviga("services", null, { servizio: pag.proc.unit, utente: !!pag.proc.user_unit })
        }
    }
}
