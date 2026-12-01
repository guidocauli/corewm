// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Notifiche: fonti oltre al servizio D-Bus delle app. Ogni
// fonte va in [notifiche] di corewm.toml come "tipo|parametri".
import QtQuick

Flickable {
    id: imp
    contentHeight: col.implicitHeight
    clip: true

    property string tipo: "journal"
    readonly property var fonti: {
        const m = Core.config.notifiche || {}
        return Object.keys(m).sort().map(k => ({ nome: k, valore: m[k], parti: m[k].split("|") }))
    }
    readonly property var tipi: [
        { id: "journal", testo: "ui.fonte_journal" },
        { id: "comando", testo: "ui.fonte_comando" },
        { id: "file",    testo: "ui.fonte_file" },
        { id: "ntfy",    testo: "ui.fonte_ntfy" }
    ]
    function descrivi(f) {
        const p = f.parti
        switch (p[0]) {
        case "journal": return Core.tr("ui.fonte_desc_journal", p[1], p[2] || Core.tr("ui.fonte_tutte_unita"))
        case "comando": return Core.tr("ui.fonte_desc_comando", p[1], p.slice(2).join("|"))
        case "file":    return Core.tr("ui.fonte_desc_file", p[1], p.slice(2).join("|") || "*")
        case "ntfy":    return Core.tr("ui.fonte_desc_ntfy", p[1])
        }
        return f.valore
    }
    function aggiungi() {
        const nome = nomeFonte.testo.trim()
        if (!/^[A-Za-z0-9][A-Za-z0-9_.-]*$/.test(nome)) { nomeFonte.errore = true; return }
        const a = par1.testo.trim(), b = par2.testo.trim()
        let v = ""
        switch (tipo) {
        case "journal": v = "journal|" + (a || "err") + (b ? "|" + b : ""); break
        case "comando":
            if (!b) { par2.errore = true; return }
            v = "comando|" + (a || "300") + "|" + b; break
        case "file":
            if (!a) { par1.errore = true; return }
            v = "file|" + a + (b ? "|" + b : ""); break
        case "ntfy":
            if (!/^https?:\/\//.test(a)) { par1.errore = true; return }
            v = "ntfy|" + a; break
        }
        Core.salvaConfig("notifiche." + nome, v)
        nomeFonte.testo = ""; par1.testo = ""; par2.testo = ""
    }

    Column {
        id: col
        width: parent.width
        spacing: 14

        Titoletto { width: col.width; testo: "ui.fonti_titolo" }
        Text {
            width: col.width; wrapMode: Text.Wrap
            text: Core.tr("ui.fonti_aiuto")
            color: Core.c.testoTenue
            font.family: Core.fontTitoli; font.pixelSize: 11
        }
        Text {
            visible: imp.fonti.length === 0
            text: Core.tr("ui.fonti_nessuna")
            color: Core.c.testoTenue
            font.family: Core.fontMono; font.pixelSize: 12
        }
        Repeater {
            model: imp.fonti
            Smussato {
                id: sf
                required property var modelData
                width: col.width; height: 54; smusso: 7
                riempimento: Core.c.superficie
                linea: Core.c.lineaInattiva
                Column {
                    x: 12; anchors.verticalCenter: parent.verticalCenter
                    width: sf.width - togli.width - 36
                    spacing: 3
                    Text {
                        text: sf.modelData.nome + "  ·  " + sf.modelData.parti[0]
                        color: Core.c.accento
                        font.family: Core.fontTitoli; font.pixelSize: 13; font.weight: Font.Bold; font.letterSpacing: 1
                    }
                    Text {
                        width: parent.width; elide: Text.ElideRight
                        text: imp.descrivi(sf.modelData)
                        color: Core.c.testoTenue
                        font.family: Core.fontMono; font.pixelSize: 11
                    }
                }
                Pulsante {
                    id: togli
                    anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    implicitHeight: 26; dimensione: 12
                    colore: Core.c.critico
                    testo: Core.tr("ui.togli")
                    onPremuto: Core.salvaConfig("notifiche." + sf.modelData.nome, "")
                }
            }
        }

        Titoletto { width: col.width; testo: "ui.fonte_nuova" }
        Flow {
            width: col.width
            spacing: 8
            Repeater {
                model: imp.tipi
                Pulsante {
                    required property var modelData
                    testo: Core.tr(modelData.testo)
                    accento: imp.tipo === modelData.id
                    onPremuto: { imp.tipo = modelData.id; par1.errore = false; par2.errore = false }
                }
            }
        }
        Text {
            width: col.width; wrapMode: Text.Wrap
            text: Core.tr("ui.fonte_aiuto_" + imp.tipo)
            color: Core.c.testoTenue
            font.family: Core.fontTitoli; font.pixelSize: 11
        }
        CampoTesto { id: nomeFonte; width: col.width; etichetta: Core.tr("ui.fonte_nome"); onInvio: imp.aggiungi() }
        CampoTesto {
            id: par1
            width: col.width
            etichetta: Core.tr("ui.fonte_p1_" + imp.tipo)
            onInvio: imp.aggiungi()
        }
        CampoTesto {
            id: par2
            visible: imp.tipo !== "ntfy"
            width: col.width
            etichetta: Core.tr("ui.fonte_p2_" + imp.tipo)
            onInvio: imp.aggiungi()
        }
        Pulsante { accento: true; testo: Core.tr("ui.fonte_aggiungi"); onPremuto: imp.aggiungi() }
        Item { width: 1; height: 10 }
    }
}
