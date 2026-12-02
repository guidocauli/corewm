// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Scorciatoie: quelle personali ([scorciatoie]: un comando,
// un'azione di ION o "-" per liberare una di serie) e l'elenco di serie.
import QtQuick

Flickable {
    onContentYChanged: Core.segnaScorrimento()
    id: imp
    contentHeight: col.implicitHeight
    clip: true

    readonly property var personali: {
        const m = Core.config.scorciatoie || {}
        return Object.keys(m).sort().map(k => ({ tasti: k, valore: m[k] }))
    }
    // scorciatoie di serie (Mod = Super, o Alt annidato)
    readonly property var diSerie: [
        ["Mod+Invio", "sc_terminale"], ["Mod+Shift+X", "sc_chiudi"], ["Mod+Shift+Spazio", "sc_fluttua"],
        ["Mod+F", "sc_schermo_intero"], ["Mod+M", "sc_massimizza"], ["Mod+Shift+M", "sc_colonna_piena"],
        ["Mod+R", "sc_larghezza"], ["Mod+− / Mod++", "sc_rapporto"], ["Mod+Shift+− / +", "sc_altezza"],
        ["Mod+C", "sc_centra"], ["Mod+I / Mod+U", "sc_impila"], ["Mod+T", "sc_disposizione"], ["Mod+N", "sc_minimizza"],
        ["Mod+Frecce", "sc_fuoco"], ["Mod+Shift+Frecce", "sc_sposta"], ["Mod+1…7", "sc_spazio"], ["Mod+Shift+1…7", "sc_manda"],
        ["Mod+Q W E A S D", "sc_vicini"], ["Mod+Tab", "sc_esposizione"], ["Mod+Shift+Tab", "sc_nido"],
        ["Mod+F1…F5", "sc_linguette"], ["Mod+O", "sc_opzioni"], ["Mod+,", "sc_impostazioni"], ["Mod+G / Mod+Shift+G", "sc_gruppo"],
        ["Mod+Esc", "sc_rilascia"], ["Mod+Shift+Esc", "sc_esci"], ["Mod+Shift+R", "sc_riavvia_shell"]
    ]
    function aggiungi() {
        const t = tasti.testo.trim(), v = valore.testo.trim()
        if (!/^[A-Za-z0-9_+ -]+$/.test(t) || t.indexOf("+") < 0) { tasti.errore = true; return }
        if (!v) { valore.errore = true; return }
        Core.salvaConfig("scorciatoie." + t, v)
        tasti.testo = ""; valore.testo = ""
    }

    Column {
        id: col
        width: parent.width
        spacing: 14

        Titoletto { width: col.width; testo: "ui.sc_personali" }
        Text {
            width: col.width; wrapMode: Text.Wrap
            text: Core.tr("ui.sc_personali_aiuto")
            color: Core.c.testoTenue
            font.family: Core.fontTitoli; font.pixelSize: 11
        }
        Repeater {
            model: imp.personali
            Smussato {
                id: sp
                required property var modelData
                width: col.width; height: 40; smusso: 6
                riempimento: Core.c.superficie
                linea: Core.c.lineaInattiva
                Text {
                    x: 12; anchors.verticalCenter: parent.verticalCenter
                    width: 200; elide: Text.ElideRight
                    text: sp.modelData.tasti
                    color: Core.c.accento
                    font.family: Core.fontMono; font.pixelSize: 13; font.weight: Font.Bold
                }
                Text {
                    x: 220; anchors.verticalCenter: parent.verticalCenter
                    width: sp.width - 220 - togli.width - 24; elide: Text.ElideRight
                    text: sp.modelData.valore === "-" ? Core.tr("ui.sc_liberata") : sp.modelData.valore
                    color: Core.c.testo
                    font.family: Core.fontMono; font.pixelSize: 12
                }
                Pulsante {
                    id: togli
                    anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    implicitHeight: 26; dimensione: 12
                    colore: Core.c.critico
                    testo: Core.tr("ui.togli")
                    onPremuto: Core.salvaConfig("scorciatoie." + sp.modelData.tasti, "")
                }
            }
        }
        Row {
            width: col.width
            spacing: 10
            CampoTesto { id: tasti; width: 200; etichetta: Core.tr("ui.sc_tasti"); onInvio: imp.aggiungi() }
            CampoTesto { id: valore; width: col.width - 200 - aggiungi.width - 20; etichetta: Core.tr("ui.sc_valore"); onInvio: imp.aggiungi() }
            Pulsante { id: aggiungi; y: 21; accento: true; testo: Core.tr("ui.fonte_aggiungi"); onPremuto: imp.aggiungi() }
        }
        Text {
            width: col.width; wrapMode: Text.Wrap
            text: Core.tr("ui.sc_valore_aiuto")
            color: Core.c.testoTenue
            font.family: Core.fontMono; font.pixelSize: 11
        }

        Titoletto { width: col.width; testo: "ui.sc_serie" }
        Grid {
            width: col.width
            columns: 2
            rowSpacing: 6; columnSpacing: 14
            Repeater {
                model: imp.diSerie
                Row {
                    required property var modelData
                    width: (col.width - 14) / 2
                    spacing: 8
                    Text {
                        width: 150
                        text: parent.modelData[0]
                        color: Core.c.accento
                        font.family: Core.fontMono; font.pixelSize: 12
                    }
                    Text {
                        width: parent.width - 158; elide: Text.ElideRight
                        text: Core.tr("ui." + parent.modelData[1])
                        color: Core.c.testo
                        font.family: Core.fontTitoli; font.pixelSize: 12
                    }
                }
            }
        }
        Item { width: 1; height: 10 }
    }
}
