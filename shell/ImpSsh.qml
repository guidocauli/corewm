// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → SSH: agente, chiavi in ~/.ssh (nuova, carica, copia la
// pubblica, predefinita), impostazioni delle connessioni e importazione
// degli host da ~/.ssh/config.
import QtQuick
import Quickshell
import Quickshell.Io

Flickable {
    onContentYChanged: Core.segnaScorrimento()
    id: imp
    contentHeight: col.implicitHeight
    clip: true

    property var chiavi: []
    property var agente: ({ socket: "", attivo: false, chiavi: 0, origine: "" })
    property string esito: ""

    function aggiorna() { procChiavi.avvia(); procAgente.avvia() }
    Component.onCompleted: aggiorna()
    // dopo un'azione nel terminale (passphrase) l'elenco si rilegge da solo
    Timer { interval: 4000; running: Core.impostazioniAperte; repeat: true; onTriggered: imp.aggiorna() }

    component Json: Process {
        id: p
        property var fatto: function (d) {}
        function avvia(argv) { if (argv) command = argv; running = false; running = true }
        stdout: StdioCollector {
            onStreamFinished: { if (!text) return; try { p.fatto(JSON.parse(text)) } catch (e) {} }
        }
        stderr: StdioCollector {
            onStreamFinished: if (text) Core.errore = text.trim().replace(/^corewmctl:\s*/, "")
        }
    }
    Json { id: procChiavi; command: [Core.ctl, "--json", "ssh-keys"]; fatto: d => imp.chiavi = d || [] }
    Json { id: procAgente; command: [Core.ctl, "--json", "ssh-agent"]; fatto: d => imp.agente = d }
    Json { id: procAzione; fatto: d => { if (d && d.socket !== undefined) imp.agente = d; imp.aggiorna() } }
    Json {
        id: procImporta
        command: [Core.ctl, "--json", "ssh-import"]
        fatto: d => { imp.esito = Core.tr("ui.ssh_importati", d.importati, d.trovati); Core.aggiorna() }
    }

    Column {
        id: col
        width: parent.width
        spacing: 14

        // --- agente -------------------------------------------------------
        Titoletto { width: col.width; testo: "ui.ssh_agente" }
        Row {
            width: col.width
            spacing: 12
            Hex {
                width: 16; height: 14
                anchors.verticalCenter: parent.verticalCenter
                riempimento: imp.agente.attivo ? Core.c.accento : Core.c.critico
            }
            Text {
                width: col.width - 200
                anchors.verticalCenter: parent.verticalCenter
                wrapMode: Text.Wrap
                text: imp.agente.attivo
                    ? Core.tr("ui.ssh_agente_attivo", imp.agente.origine, imp.agente.chiavi, imp.agente.socket)
                    : Core.tr("ui.ssh_agente_spento")
                color: Core.c.testo
                font.family: Core.fontMono; font.pixelSize: 12
            }
        }
        Scelta {
            width: col.width
            chiave: "ssh.agente"; etichetta: "ui.ssh_opt_agente"; aiuto: "ui.ssh_opt_agente_aiuto"; predefinito: "true"
            valori: [{ id: "true", testo: "ui.attivo" }, { id: "false", testo: "ui.disattivo" }]
        }

        // --- chiavi ---------------------------------------------------------
        Titoletto { width: col.width; testo: "ui.ssh_chiavi" }
        Text {
            visible: imp.chiavi.length === 0
            text: Core.tr("ui.ssh_nessuna_chiave")
            color: Core.c.testoTenue
            font.family: Core.fontMono; font.pixelSize: 12
        }
        Repeater {
            model: imp.chiavi
            Smussato {
                id: sc
                required property var modelData
                readonly property bool predefinita: {
                    const c = Core.valoreConfig("ssh.chiave") || ""
                    return c !== "" && (c === modelData.percorso || c === "~/.ssh/" + modelData.nome)
                }
                width: col.width; height: corpoChiave.implicitHeight + 20; smusso: 7
                riempimento: Core.c.superficie
                linea: sc.predefinita ? Core.c.accento : Core.c.lineaInattiva
                Column {
                    id: corpoChiave
                    x: 12; y: 10
                    width: sc.width - 24
                    spacing: 6
                    Row {
                        spacing: 10
                        Text {
                            text: sc.modelData.nome
                            color: Core.c.testo
                            font.family: Core.fontTitoli; font.pixelSize: 15; font.weight: Font.Bold
                        }
                        Text {
                            anchors.baseline: parent.children[0].baseline
                            text: [sc.modelData.tipo, sc.modelData.bit ? sc.modelData.bit + " bit" : "", sc.modelData.commento].filter(x => x).join(" · ")
                            color: Core.c.testoTenue
                            font.family: Core.fontMono; font.pixelSize: 11
                        }
                    }
                    Text {
                        width: parent.width; elide: Text.ElideMiddle
                        text: sc.modelData.impronta
                            + (sc.modelData.nell_agente ? "   ✓ " + Core.tr("ui.ssh_nell_agente") : "")
                            + (sc.modelData.protetta ? "   🔒 " + Core.tr("ui.ssh_protetta") : "")
                            + (sc.predefinita ? "   ★ " + Core.tr("ui.ssh_predefinita") : "")
                        color: Core.c.testoTenue
                        font.family: Core.fontMono; font.pixelSize: 11
                    }
                    Flow {
                        width: parent.width
                        spacing: 6
                        Pulsante {
                            visible: !sc.modelData.nell_agente
                            implicitHeight: 26; dimensione: 12
                            testo: Core.tr("ui.ssh_carica")
                            onPremuto: procAzione.avvia([Core.ctl, "--json", "ssh-key-add", sc.modelData.percorso])
                        }
                        Pulsante {
                            implicitHeight: 26; dimensione: 12
                            testo: Core.tr("ui.ssh_copia_pubblica")
                            onPremuto: { Quickshell.execDetached(["wl-copy", sc.modelData.pubblica]); imp.esito = Core.tr("ui.ssh_copiata", sc.modelData.nome) }
                        }
                        Pulsante {
                            visible: !sc.predefinita
                            implicitHeight: 26; dimensione: 12
                            testo: Core.tr("ui.ssh_usa_predefinita")
                            onPremuto: Core.salvaConfig("ssh.chiave", "~/.ssh/" + sc.modelData.nome)
                        }
                    }
                }
            }
        }
        Row {
            width: col.width
            spacing: 10
            CampoTesto {
                id: nuovaChiave
                width: col.width - crea.width - 10
                etichetta: Core.tr("ui.ssh_nuova")
                aiuto: Core.tr("ui.ssh_nuova_aiuto")
                onInvio: crea.premuto()
            }
            Pulsante {
                id: crea
                y: 21
                accento: nuovaChiave.testo.trim() !== ""
                testo: Core.tr("ui.ssh_crea")
                onPremuto: {
                    const n = nuovaChiave.testo.trim()
                    if (!/^[A-Za-z0-9_.-]+$/.test(n)) { nuovaChiave.errore = true; return }
                    Core.esegui(["ssh-key-new", n])
                    nuovaChiave.testo = ""
                }
            }
        }

        // --- connessioni ------------------------------------------------------
        Titoletto { width: col.width; testo: "ui.ssh_connessioni" }
        CampoConfig { width: col.width; chiave: "ssh.utente"; etichetta: Core.tr("ui.ssh_opt_utente"); aiuto: Core.tr("ui.ssh_opt_utente_aiuto") }
        CampoConfig { width: col.width; chiave: "ssh.porta"; etichetta: Core.tr("ui.ssh_opt_porta") }
        CampoConfig { width: col.width; chiave: "ssh.chiave"; etichetta: Core.tr("ui.ssh_opt_chiave"); aiuto: Core.tr("ui.ssh_opt_chiave_aiuto") }
        Pulsante {
            testo: Core.tr("ui.file_sfoglia")
            onPremuto: sceltaFile.apri("~/.ssh", Core.tr("ui.ssh_scegli_chiave"), p => Core.salvaConfig("ssh.chiave", p),
                                           // solo le chiavi private (i .pub e i file di configurazione restano grigi)
                                           n => !/\.pub$/.test(n) && ["config", "known_hosts", "known_hosts.old", "authorized_keys", "environment"].indexOf(n) < 0)
        }
        CampoConfig { width: col.width; chiave: "ssh.salto"; etichetta: Core.tr("ui.ssh_opt_salto"); aiuto: Core.tr("ui.ssh_opt_salto_aiuto") }
        CampoConfig { width: col.width; chiave: "ssh.keepalive"; etichetta: Core.tr("ui.ssh_opt_keepalive"); aiuto: Core.tr("ui.ssh_opt_keepalive_aiuto") }
        CampoConfig { width: col.width; chiave: "ssh.opzioni"; etichetta: Core.tr("ui.ssh_opt_opzioni"); aiuto: Core.tr("ui.ssh_opt_opzioni_aiuto") }
        Scelta {
            width: col.width
            chiave: "ssh.inoltro_agente"; etichetta: "ui.ssh_opt_inoltro"; aiuto: "ui.ssh_opt_inoltro_aiuto"; predefinito: "false"
            valori: [{ id: "true", testo: "ui.attivo" }, { id: "false", testo: "ui.disattivo" }]
        }
        Scelta {
            width: col.width
            chiave: "ssh.multiplex"; etichetta: "ui.ssh_opt_multiplex"; aiuto: "ui.ssh_opt_multiplex_aiuto"; predefinito: "false"
            valori: [{ id: "true", testo: "ui.attivo" }, { id: "false", testo: "ui.disattivo" }]
        }

        // --- tunnel -------------------------------------------------------------
        Titoletto { width: col.width; testo: "ui.tunnel_titolo" }
        Text {
            width: col.width; wrapMode: Text.Wrap
            text: Core.tr("ui.tunnel_aiuto")
            color: Core.c.testoTenue
            font.family: Core.fontTitoli; font.pixelSize: 11
        }
        TabellaTunnel { width: col.width }

        // --- snippet ------------------------------------------------------------
        Titoletto { width: col.width; testo: "ui.snippet_titolo" }
        Text {
            width: col.width; wrapMode: Text.Wrap
            text: Core.tr("ui.snippet_aiuto")
            color: Core.c.testoTenue
            font.family: Core.fontTitoli; font.pixelSize: 11
        }
        TabellaSnippet { width: col.width }

        // --- importazione -----------------------------------------------------
        Titoletto { width: col.width; testo: "ui.ssh_importa_titolo" }
        Text {
            width: col.width; wrapMode: Text.Wrap
            text: Core.tr("ui.ssh_importa_aiuto")
            color: Core.c.testoTenue
            font.family: Core.fontTitoli; font.pixelSize: 11
        }
        Pulsante {
            testo: Core.tr("ui.ssh_importa")
            onPremuto: procImporta.avvia()
        }
        Text {
            visible: imp.esito !== ""
            width: col.width; wrapMode: Text.Wrap
            text: imp.esito
            color: Core.c.accento
            font.family: Core.fontMono; font.pixelSize: 12
        }
        Item { width: 1; height: 10 }
    }
}
