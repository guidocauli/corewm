// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Scorciatoie: quelle personali ([scorciatoie]: un comando,
// un'azione di ION o "-" per liberare una di serie) e l'elenco di serie.
import QtQuick

Flickable {
    BarraScorrimento { fuori: 8 }
    onContentYChanged: Core.segnaScorrimento()
    id: imp
    contentHeight: col.implicitHeight
    clip: true

    readonly property var personali: {
        const m = Core.config.shortcuts || {}
        return Object.keys(m).sort().map(k => ({ tasti: k, value: m[k] }))
    }
    // scorciatoie di serie (Mod = Super, o Alt annidato)
    readonly property var diSerie: [
        ["Mod+Invio", "sc_terminale"], ["Mod+Q / Mod+Shift+X", "sc_chiudi"], ["Mod+Shift+Spazio", "sc_fluttua"],
        ["Mod+F", "sc_schermo_intero"], ["Mod+M", "sc_massimizza"], ["Mod+Shift+M", "sc_colonna_piena"],
        ["Mod+R", "sc_larghezza"], ["Mod+− / Mod++", "sc_rapporto"], ["Mod+Shift+− / +", "sc_altezza"],
        ["Mod+C", "sc_centra"], ["Mod+I / Mod+U", "sc_impila"], ["Mod+T", "sc_disposizione"], ["Mod+N", "sc_minimizza"],
        ["Mod+Frecce", "sc_fuoco"], ["Mod+Shift+Frecce", "sc_sposta"], ["Mod+1…7", "sc_spazio"], ["Mod+Shift+1…7", "sc_manda"],
        ["Mod+Esc / Mod+Shift+Tab", "sc_nido"], ["Mod+Tab", "sc_esposizione"], ["Mod+Space", "sc_ricerca"], ["Ctrl+Mod", "sc_nido"],
        ["Mod+F1…F5", "sc_linguette"], ["Mod+O", "sc_opzioni"], ["Mod+L", "sc_blocca"], ["Mod+P", "sc_lanciatore"], ["Mod+,", "sc_impostazioni"], ["Mod+G / Mod+Shift+G", "sc_gruppo"],
        ["XF86Audio…", "sc_multimediali"], ["Mod+Esc", "sc_rilascia"], ["Mod+Shift+Esc", "sc_esci"], ["Mod+Shift+R", "sc_riavvia_shell"],
        ["Mod+Alt++ / − / 0", "sc_lente"], ["Mod+Alt+C", "sc_filtro"], ["Mod+Alt+K", "sc_tastiera_schermo"], ["Mod+Alt+S", "sc_lettore"], ["Ctrl+Stamp", "sc_registra"]
    ]
    function aggiungi() {
        const t = tasti.testo.trim(), v = valore.testo.trim()
        if (!/^[A-Za-z0-9_+ -]+$/.test(t) || t.indexOf("+") < 0) { tasti.errore = true; return }
        if (!v) { valore.errore = true; return }
        Core.salvaConfig("shortcuts." + t, v)
        tasti.testo = ""; valore.testo = ""
    }

    Column {
        id: col
        width: parent.width
        spacing: 14

        CampoConfig { width: col.width; chiave: "ring_key"; vuotoAmmesso: false; etichetta: Core.tr("ui.opt_tasto_anello"); aiuto: Core.tr("ui.opt_tasto_anello_aiuto") }
        Titoletto { width: col.width; testo: "ui.sc_personali" }
        Text {
            width: col.width; wrapMode: Text.Wrap
            text: Core.tr("ui.sc_personali_aiuto")
            color: Core.c.dim_text
            font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
        }
        Repeater {
            model: imp.personali
            Smussato {
                id: sp
                required property var modelData
                width: col.width; height: Core.alto(40); smusso: 6
                riempimento: Core.c.surface
                linea: Core.c.inactive_line
                Text {
                    x: 12; anchors.verticalCenter: parent.verticalCenter
                    width: 200; elide: Text.ElideRight
                    text: sp.modelData.tasti
                    color: Core.c.accent
                    font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text"); font.weight: Font.Bold
                }
                Text {
                    x: 220; anchors.verticalCenter: parent.verticalCenter
                    width: sp.width - 220 - togli.width - 24; elide: Text.ElideRight
                    text: sp.modelData.value === "-" ? Core.tr("ui.sc_liberata") : sp.modelData.value
                    color: Core.c.text
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                }
                Pulsante {
                    id: togli
                    anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    implicitHeight: Core.alto(26); dimensione: 12
                    colore: Core.c.critical
                    testo: Core.tr("ui.togli")
                    onPremuto: Core.salvaConfig("shortcuts." + sp.modelData.tasti, "")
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
            color: Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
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
                        color: Core.c.accent
                        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                    }
                    Text {
                        width: parent.width - 158; elide: Text.ElideRight
                        text: Core.tr("ui." + parent.modelData[1])
                        color: Core.c.text
                        font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
                    }
                }
            }
        }
        Item { width: 1; height: 10 }
    }
}
