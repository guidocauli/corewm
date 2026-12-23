// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → App predefinite: quale app apre ogni tipo di file (browser,
// posta, cartelle, testo, PDF, immagini…), scritto in ~/.config/mimeapps.list
// come vuole la specifica XDG; vale per tutte le app (xdg-open, file manager).
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets

Flickable {
    BarraScorrimento { fuori: 8 }
    onContentYChanged: Core.segnaScorrimento()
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

    // una categoria: titolo e tendina delle app che aprono i suoi tipi
    component Scegli: Column {
        id: sc
        property var voce: null
        property string titolo: ""
        spacing: 6
        Text {
            text: sc.titolo
            color: Core.c.dim_text
            font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
        }
        Tendina {
            width: Math.min(sc.width, 520)
            valore: sc.voce && sc.voce.current ? sc.voce.current.replace(/\.desktop$/, "") : ""
            vuoto: sc.voce && sc.voce.candidate.length === 0 ? Core.tr("ui.mime_nessuna_app") : Core.tr("ui.mime_nessuna")
            voci: !sc.voce ? [] : sc.voce.candidate.map(a => {
                const id = a.id.replace(/\.desktop$/, "")
                const e = Core.app(id)
                return { id: id, text: a.name, icon: (e ? Core.iconaApp(e) : "") || a.icon || "" }
            })
            onScelto: v => procImposta.avvia([Core.ctl, "--json", "default-set", sc.voce.id, v])
        }
    }

    // --- programmi di Core:WM (terminale, monitor, file manager) -------------
    // comando di un .desktop, senza i codici di campo (%u, %F…)
    function comandoDi(e) {
        const c = (e.command && e.command.length ? e.command : String(e.execString || "").split(/\s+/))
            .filter(a => a && !/^%[a-zA-Z]$/.test(a))
        return c.join(" ")
    }
    // le app di una categoria freedesktop, come voci di tendina (comando → nome)
    function programmi(categorie, terminale, attuale) {
        const visti = {}
        const l = []
        for (const e of DesktopEntries.applications.values) {
            if (e.noDisplay || !e.categories || !categorie.some(c => e.categories.indexOf(c) >= 0)) continue
            if (terminale !== undefined && !!e.runInTerminal !== terminale) continue
            const cmd = comandoDi(e)
            if (!cmd || visti[cmd]) continue
            visti[cmd] = true
            l.push({ id: cmd, text: e.name, icon: Core.iconaApp(e), dettaglio: cmd })
        }
        l.sort((a, b) => a.text.localeCompare(b.text))
        if (attuale && !visti[attuale]) l.unshift({ id: attuale, text: attuale, dettaglio: Core.tr("ui.comando_personale") })
        l.push({ id: "\u0001altro", text: Core.tr("ui.altro_comando") })
        return l
    }
    component Programma: Column {
        id: pr
        property string chiave: ""
        property string etichetta: ""
        property string aiuto: ""
        property var categorie: []
        property var terminale: undefined
        property bool altro: false
        readonly property string attuale: { const v = Core.config[chiave]; return v ? String(v) : "" }
        spacing: 6
        Text {
            text: Core.tr(pr.etichetta).toUpperCase()
            color: Core.c.dim_text
            font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
        }
        Tendina {
            width: Math.min(pr.width, 520)
            voci: imp.programmi(pr.categorie, pr.terminale, pr.attuale)
            valore: pr.attuale
            onScelto: v => {
                if (v === "\u0001altro") { pr.altro = true; return }
                pr.altro = false
                Core.salvaConfig(pr.chiave, v)
            }
        }
        CampoConfig {
            visible: pr.altro
            width: Math.min(pr.width, 720)
            chiave: pr.chiave
            etichetta: Core.tr("ui.comando")
            vuotoAmmesso: false
        }
        Text {
            width: pr.width; wrapMode: Text.Wrap
            text: Core.tr(pr.aiuto)
            color: Core.c.dim_text
            font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
        }
    }

    Column {
        id: col
        width: parent.width
        spacing: 16

        Titoletto { width: col.width; testo: "ui.programmi_corewm" }
        Programma { width: col.width; chiave: "terminal"; etichetta: "ui.opt_terminale"; aiuto: "ui.opt_terminale_aiuto"; categorie: ["TerminalEmulator"] }
        Programma { width: col.width; chiave: "monitor"; etichetta: "ui.opt_monitor"; aiuto: "ui.opt_monitor_aiuto"; categorie: ["Monitor"]; terminale: true }
        Programma { width: col.width; chiave: "file_manager"; etichetta: "ui.opt_file_manager"; aiuto: "ui.opt_file_manager_aiuto"; categorie: ["FileManager"] }

        Titoletto { width: col.width; testo: "ui.mime_titolo" }
        Text {
            width: col.width; wrapMode: Text.Wrap
            text: Core.tr("ui.mime_aiuto")
            color: Core.c.dim_text
            font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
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

        Titoletto { width: col.width; testo: "ui.mime_other" }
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
