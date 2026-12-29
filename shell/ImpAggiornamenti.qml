// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Aggiornamenti (corewmctl pkg): aggiornamenti disponibili
// del sistema (pacman, apt, dnf, zypper), dell'AUR (paru o yay, nel
// terminale) e di Flatpak; aggiornare, cercare, installare e togliere
// pacchetti. Le operazioni di sistema chiedono l'autorizzazione (polkit);
// l'uscita del gestore dei pacchetti si segue qui.
import QtQuick
import Quickshell
import Quickshell.Io

Flickable {
    BarraScorrimento { fuori: 8 }
    onContentYChanged: Core.segnaScorrimento()
    id: imp
    contentHeight: col.implicitHeight
    clip: true

    readonly property bool visibile: Core.impostazioniAperte && Core.sezione === "updates"
    property var info: null
    readonly property var agg: Core.aggiornamenti
    readonly property var lista: agg ? agg.updates || [] : []
    readonly property var sistema: lista.filter(a => a.source === "system")
    readonly property var aur: lista.filter(a => a.source === "aur")
    readonly property var flatpak: lista.filter(a => a.source === "flatpak")
    property bool tutti: false               // la lista intera, oltre le prime 40 righe
    property bool controllo: false
    // l'operazione e la sua uscita stanno in Core: continuano anche a pagina chiusa
    readonly property string inCorso: Core.pkgInCorso
    readonly property string errore: Core.pkgErrore
    readonly property string esito: Core.pkgEsito
    property int righeViste: -1
    property string cercato: ""
    property var risultati: null
    property bool cercando: false
    property string daTogliere: ""

    component Nota: Text { color: Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text"); wrapMode: Text.WordWrap }
    component Errore: Text { color: Core.c.critical; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text"); wrapMode: Text.WordWrap }
    component Riga: Text { color: Core.c.text; font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text"); elide: Text.ElideRight }

    Process {
        id: procInfo
        command: [Core.ctl, "--json", "pkg", "info"]
        stdout: StdioCollector { onStreamFinished: { try { imp.info = JSON.parse(text) } catch (e) {} } }
    }
    Process {
        id: procControlla
        command: [Core.ctl, "--json", "pkg", "updates"]
        onStarted: imp.controllo = true
        stdout: StdioCollector { onStreamFinished: { try { Core.leggiAggiornamenti(JSON.parse(text), true) } catch (e) {} } }
        onExited: imp.controllo = false
    }
    function controlla() { if (!procControlla.running) procControlla.running = true }
    onVisibileChanged: if (visibile) { procInfo.running = true; if (!Core.aggiornamenti) controlla() }
    Component.onCompleted: if (visibile) { procInfo.running = true; if (!Core.aggiornamenti) controlla() }

    // --- operazioni (uscita riga per riga) -----------------------------------------
    Connections {
        target: Core
        function onPkgFinito() {
            if (!imp.visibile) return
            procInfo.running = true
            imp.controlla()
            if (imp.cercato) imp.cerca(imp.cercato)
        }
    }
    // l'area dell'uscita si ridisegna al più cinque volte al secondo
    Timer {
        interval: 200; repeat: true; triggeredOnStart: true
        running: imp.righeViste !== Core.pkgContaRighe
        onTriggered: { imp.righeViste = Core.pkgContaRighe; uscita.text = Core.pkgRighe.join("\n"); scorriUscita.restart() }
    }
    Timer { id: scorriUscita; interval: 1; onTriggered: fUscita.contentY = Math.max(0, uscita.height - fUscita.height) }
    function opera(di, argv) { Core.pkgOpera(di, argv) }

    // --- ricerca ---------------------------------------------------------------------
    Process {
        id: procCerca
        stdout: StdioCollector {
            onStreamFinished: { try { imp.risultati = JSON.parse(text) } catch (e) { imp.risultati = { packages: [] } } }
        }
        stderr: StdioCollector { onStreamFinished: if (text.trim()) imp.risultati = { packages: [], error: text.trim().replace(/^corewmctl:\s*/, "") } }
        onExited: imp.cercando = false
    }
    function cerca(q) {
        q = q.trim()
        if (!q || q.startsWith("-")) return
        cercato = q
        cercando = true
        procCerca.running = false
        procCerca.command = [Core.ctl, "--json", "pkg", "search", q]
        procCerca.running = true
    }

    Column {
        id: col
        width: imp.width
        spacing: 12

        Scheda {
            nome: "updates"
            Riga {
                width: col.width
                text: !imp.info ? "…" : (imp.info.distro || "Linux") + "   ·   " + (imp.info.system || Core.tr("ui.agg_nessun_gestore"))
                      + (imp.info.aur ? "  ·  AUR: " + imp.info.aur : "") + (imp.info.flatpak ? "  ·  Flatpak" : "")
            }
            Nota { width: col.width; visible: !!imp.info && !imp.info.system; text: Core.tr("ui.agg_nessun_gestore_aiuto") }
            Nota { width: col.width; visible: !!imp.info && imp.info.system === "pacman" && !imp.info.check; text: Core.tr("ui.agg_checkupdates") }
            Text {
                width: col.width
                visible: !!(imp.agg && imp.agg.reboot) || !!(imp.info && imp.info.reboot)
                color: Core.c.maintenance; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text"); wrapMode: Text.WordWrap
                text: Core.tr("ui.agg_riavvio")
            }
            Riga {
                width: col.width
                text: imp.controllo ? Core.tr("ui.agg_controllo") : !imp.agg ? "" : imp.lista.length === 0 ? Core.tr("ui.agg_nessuno")
                      : Core.tr("ui.agg_disponibili", imp.sistema.length, imp.aur.length, imp.flatpak.length)
            }
            Flow {
                width: col.width
                spacing: 8
                Pulsante { implicitHeight: Core.alto(30); dimensione: 12; contorno: true; testo: imp.controllo ? "…" : Core.tr("ui.agg_controlla"); onPremuto: imp.controlla() }
                Pulsante {
                    implicitHeight: Core.alto(30); dimensione: 12; contorno: true
                    visible: !!imp.info && imp.info.system !== "" && imp.info.system !== "pacman"
                    testo: imp.inCorso === "refresh" ? "…" : Core.tr("ui.agg_indici")
                    onPremuto: imp.opera("refresh", ["refresh"])
                }
                Pulsante {
                    implicitHeight: Core.alto(30); dimensione: 12; accento: true
                    visible: imp.sistema.length > 0
                    testo: imp.inCorso === "upgrade" ? "…" : Core.tr("ui.agg_aggiorna_sistema")
                    onPremuto: imp.opera("upgrade", ["upgrade"])
                }
                Pulsante {
                    implicitHeight: Core.alto(30); dimensione: 12; accento: true
                    visible: imp.flatpak.length > 0
                    testo: imp.inCorso === "flatpak" ? "…" : Core.tr("ui.agg_aggiorna_flatpak")
                    onPremuto: imp.opera("flatpak", ["flatpak-upgrade"])
                }
                Pulsante {
                    implicitHeight: Core.alto(30); dimensione: 12; contorno: true
                    visible: imp.aur.length > 0
                    testo: Core.tr("ui.agg_aggiorna_aur")
                    onPremuto: Core.esegui(["pkg", "aur-upgrade"])
                }
            }
            Nota { width: col.width; visible: !!imp.info && imp.info.system === "pacman"; text: Core.tr("ui.agg_pacman_aiuto") }
            Repeater {
                model: imp.agg && imp.agg.warnings ? imp.agg.warnings : []
                Errore { required property var modelData; width: col.width; text: modelData }
            }
        }
        // uscita del gestore dei pacchetti
        Rectangle {
            width: col.width
            height: 200
            visible: imp.inCorso !== "" || uscita.text !== ""
            color: Core.alfa(Core.c.surface, 0.8); border.color: Core.c.inactive_line
            Flickable {
                BarraScorrimento {}
                id: fUscita
                anchors.fill: parent; anchors.margins: 8
                clip: true
                contentHeight: uscita.height
                Text {
                    id: uscita
                    width: fUscita.width
                    color: Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                    wrapMode: Text.WrapAnywhere
                    textFormat: Text.PlainText
                }
            }
        }
        Text {
            width: col.width
            visible: imp.esito !== "" && imp.inCorso === ""
            color: Core.c.accent; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            text: Core.tr("ui.agg_fatto")
        }
        Errore { width: col.width; visible: imp.errore !== "" && imp.inCorso === ""; text: imp.errore }

        Scheda {
            nome: "updates"
            // elenco degli aggiornamenti
            Column {
                width: col.width
                visible: imp.lista.length > 0
            Repeater {
                model: imp.tutti ? imp.lista : imp.lista.slice(0, 40)
                Item {
                    required property var modelData
                    width: col.width; height: Core.alto(22)
                    Text {
                        id: fonte
                        width: 70
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.source === "system" ? (imp.info ? imp.info.system : "") : modelData.source
                        color: modelData.source === "system" ? Core.c.accent : Core.c.production
                        font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                    }
                    Text {
                        anchors { left: fonte.right; right: parent.right; verticalCenter: parent.verticalCenter }
                        text: modelData.name + "   " + (modelData.from ? modelData.from + " → " : "") + modelData.to
                        color: Core.c.text; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text"); elide: Text.ElideMiddle
                    }
                }
            }
            }
            Pulsante {
                implicitHeight: Core.alto(26); dimensione: 11; contorno: true
                visible: imp.lista.length > 40
                testo: imp.tutti ? Core.tr("ui.agg_meno") : Core.tr("ui.agg_tutti", imp.lista.length)
                onPremuto: imp.tutti = !imp.tutti
            }
            Row {
                spacing: 8
                Text { anchors.verticalCenter: parent.verticalCenter; text: Core.tr("ui.agg_automatico"); color: Core.c.text; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text") }
                Pulsante {
                    implicitHeight: Core.alto(28); dimensione: 11
                    accento: Core.controlloAggiornamenti; contorno: !accento
                    testo: Core.tr(Core.controlloAggiornamenti ? "ui.agg_ogni_giorno" : "ui.agg_spento")
                    onPremuto: Core.salvaConfig("services.update_check", Core.controlloAggiornamenti ? "off" : "daily")
                }
            }
        }
        Scheda {
            nome: "packages"
            Row {
                spacing: 10
                CampoTesto { id: ricerca; width: 360; etichetta: Core.tr("ui.agg_cerca"); aiuto: "vim, gimp, ripgrep…"; onInvio: imp.cerca(testo) }
                Pulsante {
                    anchors.bottom: parent.bottom
                    implicitHeight: Core.alto(30); dimensione: 12; contorno: true
                    testo: imp.cercando ? "…" : Core.tr("ui.agg_cerca_pulsante")
                    onPremuto: imp.cerca(ricerca.testo)
                }
            }
            Errore { width: col.width; visible: !!(imp.risultati && imp.risultati.error); text: imp.risultati ? imp.risultati.error || "" : "" }
            Nota {
                width: col.width
                visible: !!imp.risultati && !imp.risultati.error && !imp.cercando && (imp.risultati.packages || []).length === 0
                text: Core.tr("ui.agg_nessun_risultato")
            }
            Repeater {
                model: imp.risultati ? imp.risultati.packages || [] : []
                Smussato {
                    id: pr
                    required property var modelData
                    readonly property var p: modelData
                    readonly property string chiave: p.source + ":" + p.name
                    width: col.width
                    height: Core.alto(50)
                    riempimento: Core.c.surface
                    Column {
                        anchors { left: parent.left; leftMargin: 12; right: azioni.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        Riga {
                            width: parent.width
                            text: (pr.p.title ? pr.p.title + "  ·  " : "") + pr.p.name + (pr.p.version ? "  " + pr.p.version : "")
                            color: pr.p.installed ? Core.c.accent : Core.c.text
                        }
                        Nota { width: parent.width; elide: Text.ElideRight; maximumLineCount: 1; text: (pr.p.source === "flatpak" ? "Flatpak · " : "") + (pr.p.description || "") }
                    }
                    Row {
                        id: azioni
                        anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        spacing: 6
                        Pulsante {
                            implicitHeight: Core.alto(28); dimensione: 11; accento: true
                            visible: !pr.p.installed
                            enabled: imp.inCorso === ""
                            testo: imp.inCorso === pr.chiave ? "…" : Core.tr("ui.agg_installa")
                            onPremuto: imp.opera(pr.chiave, pr.p.source === "flatpak" ? ["flatpak-install", pr.p.remote, pr.p.name] : ["install", pr.p.name])
                        }
                        Pulsante {
                            implicitHeight: Core.alto(28); dimensione: 11
                            visible: pr.p.installed
                            enabled: imp.inCorso === ""
                            colore: Core.c.critical; contorno: imp.daTogliere !== pr.chiave; accento: imp.daTogliere === pr.chiave
                            testo: imp.inCorso === pr.chiave ? "…" : imp.daTogliere === pr.chiave ? Core.tr("ui.agg_conferma") : Core.tr("ui.agg_rimuovi")
                            onPremuto: {
                                if (imp.daTogliere !== pr.chiave) { imp.daTogliere = pr.chiave; tTogli.restart(); return }
                                imp.daTogliere = ""
                                imp.opera(pr.chiave, pr.p.source === "flatpak" ? ["flatpak-remove", pr.p.name] : ["remove", pr.p.name])
                            }
                        }
                    }
                }
            }
            Timer { id: tTogli; interval: 5000; onTriggered: imp.daTogliere = "" }
        }
        Item { width: 1; height: 10 }
    }
}
