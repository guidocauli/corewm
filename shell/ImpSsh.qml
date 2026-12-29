// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → SSH: agente, chiavi in ~/.ssh (nuova, carica, copia la
// pubblica, predefinita), impostazioni delle connessioni e importazione
// degli host da ~/.ssh/config.
import QtQuick
import Quickshell
import Quickshell.Io

Flickable {
    BarraScorrimento { fuori: 8 }
    onContentYChanged: Core.segnaScorrimento()
    id: imp
    contentHeight: col.implicitHeight
    clip: true

    property var chiavi: []
    property var agente: ({ socket: "", active: false, keys: 0, origin: "" })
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
        fatto: d => { imp.esito = Core.tr("ui.ssh_importati", d.imported, d.found); Core.aggiorna() }
    }

    Column {
        id: col
        width: parent.width
        spacing: 14

        Scheda {
            nome: "keys"
            // --- agente -------------------------------------------------------
            Titoletto { width: col.width; testo: "ui.ssh_agente" }
            Row {
                width: col.width
                spacing: 12
                Hex {
                    width: 16; height: 14
                    anchors.verticalCenter: parent.verticalCenter
                    riempimento: imp.agente.active ? Core.c.accent : Core.c.critical
                }
                Text {
                    width: col.width - 200
                    anchors.verticalCenter: parent.verticalCenter
                    wrapMode: Text.Wrap
                    text: imp.agente.active
                        ? Core.tr("ui.ssh_agente_attivo", imp.agente.origin, imp.agente.keys, imp.agente.socket)
                        : Core.tr("ui.ssh_agente_spento")
                    color: Core.c.text
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                }
            }
            Scelta {
                width: col.width
                chiave: "ssh.agent"; etichetta: "ui.ssh_opt_agente"; aiuto: "ui.ssh_opt_agente_aiuto"; predefinito: "true"
                valori: [{ id: "true", text: "ui.attivo" }, { id: "false", text: "ui.disattivo" }]
            }

            // --- chiavi ---------------------------------------------------------
            Titoletto { width: col.width; testo: "ui.ssh_chiavi" }
            Text {
                visible: imp.chiavi.length === 0
                text: Core.tr("ui.ssh_nessuna_chiave")
                color: Core.c.dim_text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
            Repeater {
                model: imp.chiavi
                Smussato {
                    id: sc
                    required property var modelData
                    readonly property bool predefinita: {
                        const c = Core.valoreConfig("ssh.key") || ""
                        return c !== "" && (c === modelData.path || c === "~/.ssh/" + modelData.name)
                    }
                    width: col.width; height: corpoChiave.implicitHeight + 20; smusso: 7
                    riempimento: Core.c.surface
                    linea: sc.predefinita ? Core.c.accent : Core.c.inactive_line
                    Column {
                        id: corpoChiave
                        x: 12; y: 10
                        width: sc.width - 24
                        spacing: 6
                        Row {
                            spacing: 10
                            Text {
                                text: sc.modelData.name
                                color: Core.c.text
                                font.family: Core.car(15, "titles"); font.pixelSize: Core.px(15, "titles"); font.hintingPreference: Core.nitido(15, "titles"); font.letterSpacing: Core.passo(15, "titles"); font.weight: Font.Bold
                            }
                            Text {
                                anchors.baseline: parent.children[0].baseline
                                text: [sc.modelData.type, sc.modelData.bit ? sc.modelData.bit + " bit" : "", sc.modelData.comment].filter(x => x).join(" · ")
                                color: Core.c.dim_text
                                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                            }
                        }
                        Text {
                            width: parent.width; elide: Text.ElideMiddle
                            text: sc.modelData.fingerprint
                                + (sc.modelData.in_agent ? "   ✓ " + Core.tr("ui.ssh_nell_agente") : "")
                                + (sc.modelData.encrypted ? "   🔒 " + Core.tr("ui.ssh_protetta") : "")
                                + (sc.predefinita ? "   ★ " + Core.tr("ui.ssh_predefinita") : "")
                            color: Core.c.dim_text
                            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                        }
                        Flow {
                            width: parent.width
                            spacing: 6
                            Pulsante {
                                visible: !sc.modelData.in_agent
                                implicitHeight: Core.alto(26); dimensione: 12
                                testo: Core.tr("ui.ssh_carica")
                                onPremuto: procAzione.avvia([Core.ctl, "--json", "ssh-key-add", sc.modelData.path])
                            }
                            Pulsante {
                                implicitHeight: Core.alto(26); dimensione: 12
                                testo: Core.tr("ui.ssh_copia_pubblica")
                                onPremuto: { Quickshell.execDetached(["wl-copy", sc.modelData.public_key]); imp.esito = Core.tr("ui.ssh_copiata", sc.modelData.name) }
                            }
                            Pulsante {
                                visible: !sc.predefinita
                                implicitHeight: Core.alto(26); dimensione: 12
                                testo: Core.tr("ui.ssh_usa_predefinita")
                                onPremuto: Core.salvaConfig("ssh.key", "~/.ssh/" + sc.modelData.name)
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

        }
        Scheda {
            nome: "connections"
            // --- connessioni ------------------------------------------------------
            CampoConfig { width: col.width; chiave: "ssh.user"; etichetta: Core.tr("ui.ssh_opt_utente"); aiuto: Core.tr("ui.ssh_opt_utente_aiuto") }
            CampoConfig { width: col.width; chiave: "ssh.port"; etichetta: Core.tr("ui.ssh_opt_porta") }
            CampoConfig { width: col.width; chiave: "ssh.key"; etichetta: Core.tr("ui.ssh_opt_chiave"); aiuto: Core.tr("ui.ssh_opt_chiave_aiuto") }
            Pulsante {
                testo: Core.tr("ui.file_sfoglia")
                onPremuto: sceltaFile.apri("~/.ssh", Core.tr("ui.ssh_scegli_chiave"), p => Core.salvaConfig("ssh.key", p),
                                               // solo le chiavi private (i .pub e i file di configurazione restano grigi)
                                               n => !/\.pub$/.test(n) && ["config", "known_hosts", "known_hosts.old", "authorized_keys", "environment"].indexOf(n) < 0)
            }
            CampoConfig { width: col.width; chiave: "ssh.jump"; etichetta: Core.tr("ui.ssh_opt_salto"); aiuto: Core.tr("ui.ssh_opt_salto_aiuto") }
            CampoConfig { width: col.width; chiave: "ssh.keepalive"; etichetta: Core.tr("ui.ssh_opt_keepalive"); aiuto: Core.tr("ui.ssh_opt_keepalive_aiuto") }
            CampoConfig { width: col.width; chiave: "ssh.options"; etichetta: Core.tr("ui.ssh_opt_opzioni"); aiuto: Core.tr("ui.ssh_opt_opzioni_aiuto") }
            Scelta {
                width: col.width
                chiave: "ssh.forward_agent"; etichetta: "ui.ssh_opt_inoltro"; aiuto: "ui.ssh_opt_inoltro_aiuto"; predefinito: "false"
                valori: [{ id: "true", text: "ui.attivo" }, { id: "false", text: "ui.disattivo" }]
            }
            Scelta {
                width: col.width
                chiave: "ssh.multiplex"; etichetta: "ui.ssh_opt_multiplex"; aiuto: "ui.ssh_opt_multiplex_aiuto"; predefinito: "false"
                valori: [{ id: "true", text: "ui.attivo" }, { id: "false", text: "ui.disattivo" }]
            }

        }
        Scheda {
            nome: "tunnels"
            // --- tunnel -------------------------------------------------------------
            Text {
                width: col.width; wrapMode: Text.Wrap
                text: Core.tr("ui.tunnel_aiuto")
                color: Core.c.dim_text
                font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
            }
            TabellaTunnel { width: col.width }

        }
        Scheda {
            nome: "snippets"
            // --- snippet ------------------------------------------------------------
            Text {
                width: col.width; wrapMode: Text.Wrap
                text: Core.tr("ui.snippet_aiuto")
                color: Core.c.dim_text
                font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
            }
            TabellaSnippet { width: col.width }

        }
        Scheda {
            nome: "connections"
            // --- importazione -----------------------------------------------------
            Titoletto { width: col.width; testo: "ui.ssh_importa_titolo" }
            Text {
                width: col.width; wrapMode: Text.Wrap
                text: Core.tr("ui.ssh_importa_aiuto")
                color: Core.c.dim_text
                font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
            }
            Pulsante {
                testo: Core.tr("ui.ssh_importa")
                onPremuto: procImporta.avvia()
            }
            Text {
                visible: imp.esito !== ""
                width: col.width; wrapMode: Text.Wrap
                text: imp.esito
                color: Core.c.accent
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
        }
        Item { width: 1; height: 10 }
    }
}
