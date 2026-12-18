// Core:Zettel — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// L'anteprima della nota: il Markdown lo prepara corewm-zk (i [[link]] e i
// #tag diventano link zk:, zknew:, tag:), Qt lo mostra. Si rifà poco dopo
// l'ultima modifica e solo se l'anteprima si vede.
// Clic su un collegamento: la nota (o una nuova, se manca); su un tag: le
// note con quel tag; sugli indirizzi web: il browser.
import QtQuick

Item {
    id: ap
    signal segui(string bersaglio)
    signal seguiId(string id, string sezione)
    signal seguiTag(string tag)
    property var dati: ({ markdown: "", base: "", tags: [], aliases: [] })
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
    Timer { id: tRendi; interval: 220; onTriggered: ap.aggiorna() }
    Connections {
        target: Core
        function onTestoChanged() { tRendi.restart() }
        function onCorrenteChanged() { fl.contentY = 0; ap.aggiorna() }
        // i nomi delle note cambiano: i link rotti possono non esserlo più
        function onCambiato() { ap._fatto = ""; tRendi.restart() }
    }
    onVisibleChanged: if (visible) aggiorna()

    Flickable {
        id: fl
        anchors.fill: parent
        contentWidth: width
        contentHeight: colonna.height + 44
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: colonna
            x: 26; y: 22
            width: fl.width - 52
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
                        font.family: Core.fontTitoli; font.pixelSize: 12
                        topPadding: 3; bottomPadding: 3
                    }
                }
                Repeater {
                    model: ap.dati.tags
                    Rectangle {
                        required property var modelData
                        width: tt.implicitWidth + 14; height: 22
                        color: Core.alfa(Core.coloreTag(modelData), 0.15)
                        border.width: 1; border.color: Core.alfa(Core.coloreTag(modelData), 0.5)
                        Text { id: tt; anchors.centerIn: parent; text: "#" + parent.modelData; color: Core.coloreTag(parent.modelData); font.family: Core.fontMono; font.pixelSize: 12 }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: ap.seguiTag(parent.modelData) }
                    }
                }
            }
            Text {
                id: testo
                width: parent.width
                textFormat: Text.MarkdownText
                wrapMode: Text.Wrap
                text: ap.colori(ap.dati.markdown)
                baseUrl: ap.dati.base
                color: Core.c.text
                linkColor: Core.c.accent
                font.family: Core.fontTitoli; font.pixelSize: (Core.ui.font_size || 15) + 1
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
    Rectangle {
        visible: fl.contentHeight > fl.height
        anchors.right: parent.right; anchors.rightMargin: 2
        width: 4; radius: 2
        color: Core.alfa(Core.c.accent, 0.35)
        height: Math.max(30, fl.height * fl.height / Math.max(1, fl.contentHeight))
        y: (fl.height - height) * fl.contentY / Math.max(1, fl.contentHeight - fl.height)
    }
}
