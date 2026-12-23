// Core:Zettel — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La cartella delle note (il vault): un percorso (anche ~/…; si crea se
// manca), quelle aperte di recente, quella di zettelnote e quella di
// default; «Sfoglia…» apre il selettore comune delle cartelle. Qui si sceglie anche come nominare i file delle note nuove:
// come il titolo (Obsidian) o in minuscolo con i trattini (zettelnote).
import QtQuick

Item {
    id: d
    property bool aperto: false
    property var scelta: null               // il selettore comune (SceltaFile)
    signal chiuso()
    visible: aperto
    z: 75

    function apri() {
        campo.testo = Core.info.dir || ""
        aperto = true
        campo.input.forceActiveFocus()
        campo.input.selectAll()
        Core.risincronizza()
    }
    function chiudi() { aperto = false; chiuso() }
    function riprendiFuoco() { campo.input.forceActiveFocus() }
    function usa(dir) {
        if (!dir.trim()) { campo.errore = true; return }
        Core.apriCartella(dir.trim(), ok => { if (ok) d.chiudi() })
    }
    readonly property var proposte: {
        const out = [], visti = {}
        const add = (p, nota) => { if (p && !visti[p]) { visti[p] = true; out.push({ dir: p, nota: nota }) } }
        for (const r of Core.info.recent || []) add(r, "")
        add(Core.info.zettelnote_dir, "zettelnote")
        add(Core.info.default_dir, Core.tr("ui.zk_default"))
        return out
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.7) }
    MouseArea { anchors.fill: parent; onClicked: d.chiudi() }
    Smussato {
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 600); height: colonna.implicitHeight + 40
        riempimento: Core.c.panel; linea: Core.c.accent
        onHeightChanged: Core.risincronizza()
        MouseArea { anchors.fill: parent }
        Column {
            id: colonna
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 20 }
            spacing: 12
            Text {
                text: Core.tr("ui.zk_cartella_note"); color: Core.c.accent
                font.family: Core.car(16, "titles"); font.pixelSize: Core.px(16, "titles"); font.hintingPreference: Core.nitido(16, "titles"); font.letterSpacing: Core.passo(16, "titles", "", 1); font.weight: Font.Bold
            }
            Item {
                width: parent.width
                height: campo.height
                CampoTesto {
                    id: campo
                    width: parent.width - sfoglia.width - 8
                    etichetta: Core.tr("ui.zk_percorso")
                    aiuto: Core.tr("ui.zk_percorso_aiuto")
                    onInvio: d.usa(testo)
                    Keys.onEscapePressed: d.chiudi()
                }
                // allineato al campo (sotto l'etichetta)
                Pulsante {
                    id: sfoglia
                    anchors.right: parent.right
                    y: campo.children[0].visible ? campo.children[0].height + campo.spacing : 0
                    height: Core.alto(34)
                    testo: Core.tr("ui.sfoglia"); dimensione: 12
                    visible: !!d.scelta
                    onPremuto: d.scelta.apriCartella(campo.testo.trim() || Core.info.dir || "~", "", p => { campo.testo = p; d.usa(p) })
                }
            }
            Repeater {
                model: d.proposte
                Rectangle {
                    required property var modelData
                    width: colonna.width; height: Core.alto(30)
                    color: pm.containsMouse ? Core.alfa(Core.c.accent, 0.12) : Core.alfa(Core.c.surface, 0.6)
                    border.width: modelData.dir === Core.info.dir ? 1 : 0; border.color: Core.c.accent
                    Text {
                        anchors { left: parent.left; leftMargin: 10; right: nt.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                        text: parent.modelData.dir; elide: Text.ElideMiddle
                        color: Core.c.text; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                    }
                    Text {
                        id: nt
                        anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        text: parent.modelData.nota; color: Core.c.dim_text
                        font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
                    }
                    MouseArea { id: pm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: d.usa(parent.modelData.dir) }
                }
            }
            Text {
                text: Core.tr("ui.zk_nomi_file"); color: Core.c.dim_text
                font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
                topPadding: 6
            }
            Row {
                spacing: 8
                Repeater {
                    model: [["title", "ui.zk_nomi_titolo"], ["slug", "ui.zk_nomi_slug"]]
                    Pulsante {
                        required property var modelData
                        testo: Core.tr(modelData[1]); dimensione: 12; height: Core.alto(30)
                        accento: Core.info.filenames === modelData[0]
                        onPremuto: Core.impostaNomi(modelData[0])
                    }
                }
            }
            Text {
                width: parent.width; wrapMode: Text.Wrap
                text: Core.tr("ui.zk_nomi_aiuto")
                color: Core.c.dim_text; font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
            }
            Row {
                anchors.right: parent.right
                spacing: 8
                Pulsante { testo: Core.tr("ui.annulla"); dimensione: 13; onPremuto: d.chiudi() }
                Pulsante { testo: Core.tr("ui.zk_apri"); dimensione: 13; accento: true; onPremuto: d.usa(campo.testo) }
            }
        }
    }
}
