// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → App predefinite: quale app apre ogni tipo di file (browser,
// posta, cartelle, testo, PDF, immagini…), scritto in ~/.config/mimeapps.list
// come vuole la specifica XDG; vale per tutte le app (xdg-open, file manager).
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets

Flickable {
    id: imp
    contentHeight: col.implicitHeight
    clip: true

    property var categorie: []
    property var altro: null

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
    Json { id: procElenco; command: [Core.ctl, "--json", "defaults"]; fatto: d => imp.categorie = d || [] }
    Json { id: procImposta; fatto: d => { procElenco.avvia(); if (imp.altro && d.id === imp.altro.id) imp.altro = d } }
    Json { id: procAltro; fatto: d => imp.altro = d }
    Component.onCompleted: procElenco.avvia()

    component Scegli: Column {
        id: sc
        property var voce: null
        property string titolo: ""
        spacing: 6
        Row {
            spacing: 10
            Text {
                text: sc.titolo
                color: Core.c.testoTenue
                font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
            }
            Text {
                text: sc.voce && sc.voce.attuale ? "→ " + (sc.voce.nome || sc.voce.attuale) : "→ " + Core.tr("ui.mime_nessuna")
                color: sc.voce && sc.voce.attuale ? Core.c.accento : Core.c.testoTenue
                font.family: Core.fontMono; font.pixelSize: 12
            }
        }
        Flow {
            width: sc.width
            spacing: 6
            Repeater {
                model: sc.voce ? sc.voce.candidate : []
                Pulsante {
                    required property var modelData
                    readonly property string id: modelData.id.replace(/\.desktop$/, "")
                    implicitHeight: 30; dimensione: 12
                    testo: modelData.nome
                    accento: sc.voce.attuale === id
                    onPremuto: procImposta.avvia([Core.ctl, "--json", "default-set", sc.voce.id, id])
                }
            }
            Text {
                visible: sc.voce && sc.voce.candidate.length === 0
                text: Core.tr("ui.mime_nessuna_app")
                color: Core.c.testoTenue
                font.family: Core.fontMono; font.pixelSize: 11
            }
        }
    }

    Column {
        id: col
        width: parent.width
        spacing: 16

        Titoletto { width: col.width; testo: "ui.mime_titolo" }
        Text {
            width: col.width; wrapMode: Text.Wrap
            text: Core.tr("ui.mime_aiuto")
            color: Core.c.testoTenue
            font.family: Core.fontTitoli; font.pixelSize: 11
        }
        Repeater {
            model: imp.categorie
            Scegli {
                required property var modelData
                width: col.width
                voce: modelData
                titolo: Core.tr("ui.mime_" + modelData.id).toUpperCase()
            }
        }

        Titoletto { width: col.width; testo: "ui.mime_altro" }
        Row {
            width: col.width
            spacing: 10
            CampoTesto {
                id: tipo
                width: col.width - cerca.width - 10
                etichetta: Core.tr("ui.mime_tipo")
                aiuto: Core.tr("ui.mime_tipo_aiuto")
                onInvio: cerca.premuto()
            }
            Pulsante {
                id: cerca
                y: 21
                testo: Core.tr("ui.mime_cerca")
                onPremuto: {
                    const t = tipo.testo.trim()
                    if (!/^[a-z0-9.+-]+\/[A-Za-z0-9.+_-]+$/.test(t)) { tipo.errore = true; return }
                    procAltro.avvia([Core.ctl, "--json", "default-get", t])
                }
            }
        }
        Scegli {
            visible: imp.altro !== null
            width: col.width
            voce: imp.altro
            titolo: imp.altro ? imp.altro.id : ""
        }
        Item { width: 1; height: 10 }
    }
}
