// Core:Zettel — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// L'anteprima della nota: il Markdown lo prepara corewm-zk (i [[link]] e i
// #tag diventano link zk:, zknew:, tag:), Qt lo mostra. Si rifà poco dopo
// l'ultima modifica e solo se l'anteprima si vede.
// Clic su un collegamento: la nota (o una nuova, se manca); su un tag: le
// note con quel tag; sugli indirizzi web: il browser.
import QtQuick
import "Pezzi.js" as Pezzi

Item {
    id: ap
    signal segui(string bersaglio)
    signal seguiId(string id, string sezione)
    signal seguiTag(string tag)
    property var dati: ({ markdown: "", base: "", tags: [], aliases: [] })
    readonly property var pezzi: Pezzi.dividi(colori(dati.markdown))
    property string _fatto: ""
    // i colori dei link (corewm-zk li segna con color="zk-…"): quelli del tema
    function colori(md) {
        return md.replace(/color="zk-(link|broken|tag)(?::([^"]*))?"/g, (x, tipo, tag) =>
            'color="' + (tipo === "link" ? Core.c.accent : tipo === "broken" ? Core.c.maintenance : Core.coloreTag(decodeURIComponent(tag || ""))) + '"')
    }

    function aggiorna() {
        if (!visible || !Core.corrente) return
        const chiave = Core.corrente + "\u0000" + Core.testo
        if (chiave === _fatto) return
        const id = Core.corrente
        Core.chiedi("render", { note: id, text: Core.testo }, (ok, d) => {
            if (ok && d && id === Core.corrente) { ap.dati = d; ap._fatto = chiave }
        })
    }
    // una nota lunga si mostra dopo una pausa più lunga: rifarla ferma la scrittura
    Timer { id: tRendi; interval: 220 + Math.min(1000, Core.testo.length / 120); onTriggered: ap.aggiorna() }
    Connections {
        target: Core
        function onTestoChanged() { tRendi.restart() }
        function onCorrenteChanged() { fl.contentY = 0; ap.aggiorna() }
        // i nomi delle note cambiano: i link rotti possono non esserlo più
        function onCambiato() { ap._fatto = ""; tRendi.restart() }
    }
    onVisibleChanged: if (visible) aggiorna()
    // reimpaginare una nota lunga a ogni passo di un ridimensionamento lo
    // rallenta: si aspetta la larghezza finale
    property real larga: 100
    function _larghezza() { larga = Math.max(1, fl.width - 52) }
    Timer { id: tLarga; interval: 130; onTriggered: ap._larghezza() }
    Component.onCompleted: _larghezza()

    Flickable {
        BarraScorrimento {}
        id: fl
        anchors.fill: parent
        onWidthChanged: if (Core.testo.length > 20000) tLarga.restart(); else ap._larghezza()
        contentWidth: width
        contentHeight: colonna.height + 44
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: colonna
            x: 26; y: 22
            width: ap.larga
            spacing: 12
            // tag e alias del frontmatter e del testo
            Flow {
                width: parent.width
                spacing: 6
                visible: ap.dati.tags.length + ap.dati.aliases.length > 0
                Repeater {
                    model: ap.dati.aliases
                    Text {
                        required property var modelData
                        text: "≈ " + modelData; color: Core.c.dim_text
                        font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
                        topPadding: 3; bottomPadding: 3
                    }
                }
                Repeater {
                    model: ap.dati.tags
                    Rectangle {
                        required property var modelData
                        width: tt.implicitWidth + 14; height: Core.alto(22)
                        color: Core.alfa(Core.coloreTag(modelData), 0.15)
                        border.width: 1; border.color: Core.alfa(Core.coloreTag(modelData), 0.5)
                        Text { id: tt; anchors.centerIn: parent; text: "#" + parent.modelData; color: Core.coloreTag(parent.modelData); font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text") }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: ap.seguiTag(parent.modelData) }
                    }
                }
            }
            // una nota lunga è divisa in pezzi (Pezzi.js); per numero e non per
            // elenco: un pezzo uguale a prima non si reimpagina
            Column {
                width: parent.width
                spacing: 0
                Repeater {
                    model: ap.pezzi.length
                    Text {
                        id: testo
                        required property int index
                        width: parent.width
                        textFormat: Text.MarkdownText
                        wrapMode: Text.Wrap
                        // prima un segnaposto: la prima volta Qt legge il Markdown
                        // senza il carattere, e codice e margini cambierebbero dopo
                        property bool pronto: false
                        Component.onCompleted: pronto = true
                        text: pronto ? ap.pezzi[index] || "" : "-"
                        baseUrl: ap.dati.base
                        color: Core.c.text
                        linkColor: Core.c.accent
                        font.family: Core.griglia.nome(Core.fontTitoli, (Core.ui.font_size || 15) + 1); font.pixelSize: (Core.ui.font_size || 15) + 1; font.hintingPreference: Core.griglia.nitido(Core.fontTitoli, (Core.ui.font_size || 15) + 1); font.letterSpacing: Core.griglia.passo(Core.fontTitoli, (Core.ui.font_size || 15) + 1)
                        lineHeight: 1.15
                        onLinkActivated: link => {
                            if (link.startsWith("zk:")) {
                                const r = link.slice(3), h = r.indexOf("#")
                                ap.seguiId(decodeURIComponent(h < 0 ? r : r.slice(0, h)), h < 0 ? "" : decodeURIComponent(r.slice(h + 1)))
                            } else if (link.startsWith("zknew:")) ap.segui(decodeURIComponent(link.slice(6)))
                            else if (link.startsWith("tag:")) ap.seguiTag(decodeURIComponent(link.slice(4)))
                            else Qt.openUrlExternally(link)
                        }
                        HoverHandler { cursorShape: testo.hoveredLink ? Qt.PointingHandCursor : Qt.ArrowCursor }
                    }
                }
            }
        }
    }
}
