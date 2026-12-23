// Core:Zettel — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// A destra, per la nota aperta: il grafo locale (profondità 1 o 2), i
// collegamenti in entrata (con la riga che li contiene), quelli in uscita
// (i rotti si possono creare con un clic) e le menzioni non collegate:
// note che nominano questa (titolo, nome del file, alias) senza un link;
// "Collega" trasforma la menzione in [[collegamento]].
import QtQuick

Item {
    id: p
    required property var finestra
    property var menzioni: []
    property bool cercaMenzioni: true
    property bool _menzioniFatte: false

    function caricaMenzioni() {
        if (!Core.corrente || !visible) return
        const id = Core.corrente
        Core.chiedi("mentions", { note: id, max: 100 }, (ok, d) => { if (ok && d && id === Core.corrente) { p.menzioni = d; p._menzioniFatte = true } })
    }
    Timer { id: tMenz; interval: 600; onTriggered: p.caricaMenzioni() }
    Connections {
        target: Core
        function onCorrenteChanged() { p.menzioni = []; p._menzioniFatte = false; tMenz.restart() }
        function onCambiato() { tMenz.restart() }
    }
    onVisibleChanged: if (visible && !_menzioniFatte) tMenz.restart()
    readonly property var uscenti: {
        // un collegamento per nota (i rotti per bersaglio)
        const visti = {}, out = []
        for (const c of Core.dettagli.links || []) {
            const k = c.id || ("?" + c.target.toLowerCase())
            if (visti[k] || c.id === Core.corrente) continue
            visti[k] = true
            out.push(c)
        }
        return out
    }
    readonly property int nMenzioni: menzioni.reduce((s, m) => s + m.lines.length, 0)

    function esc(s) { return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
    function riga(r, col) {
        const a = Array.from(r.text)
        return esc(a.slice(0, r.from).join("")) + '<font color="' + col + '">' + esc(a.slice(r.from, r.to).join("")) + "</font>" + esc(a.slice(r.to).join(""))
    }

    // --- grafo locale -----------------------------------------------------------------
    Item {
        id: testaGrafo
        x: 0; y: 0
        width: p.width; height: Core.alto(30)
        Text {
            x: 12; anchors.verticalCenter: parent.verticalCenter
            text: Core.tr("ui.zk_grafo_locale").toUpperCase(); color: Core.c.accent
            font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles", "", 2); font.weight: Font.Bold
        }
        Row {
            anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
            spacing: 4
            Repeater {
                model: [1, 2]
                Pulsante {
                    required property var modelData
                    testo: String(modelData); dimensione: 11; width: 26; height: Core.alto(22)
                    accento: (Core.ui.local_depth || 1) === modelData
                    onPremuto: Core.salvaUi("local_depth", modelData)
                }
            }
        }
    }
    Grafo {
        id: locale
        anchors { left: parent.left; right: parent.right; top: testaGrafo.bottom }
        height: Math.min(260, p.height * 0.36)
        compatto: true
        centro: Core.corrente
        profondita: Core.ui.local_depth || 1
        onApri: id => Core.apri(id)
    }
    Rectangle { anchors { left: parent.left; right: parent.right; top: locale.bottom } height: 1; color: Core.c.inactive_line }

    // --- elenchi ----------------------------------------------------------------------
    Flickable {
        BarraScorrimento {}
        id: fl
        anchors { left: parent.left; right: parent.right; top: locale.bottom; topMargin: 1; bottom: parent.bottom }
        clip: true
        contentHeight: col.height + 20
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: col
            width: fl.width
            // in entrata
            Sezione {
                titolo: Core.tr("ui.zk_in_entrata") + "  " + (Core.dettagli.backlinks || []).length
                vuoto: (Core.dettagli.backlinks || []).length === 0 ? Core.tr("ui.zk_nessun_backlink") : ""
            }
            Repeater {
                model: Core.dettagli.backlinks || []
                Column {
                    id: bl
                    required property var modelData
                    width: col.width
                    Voce {
                        testo: bl.modelData.title
                        onScelta: Core.apri(bl.modelData.id)
                    }
                    Repeater {
                        model: bl.modelData.lines
                        Text {
                            required property var modelData
                            x: 22; width: col.width - 34
                            textFormat: Text.StyledText
                            text: p.riga(modelData, Core.c.accent)
                            wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
                            color: Core.c.dim_text
                            font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
                            bottomPadding: 5
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: { Core.apri(bl.modelData.id); p.finestra.vaiAllaRiga(bl.modelData.id, parent.modelData.line) }
                            }
                        }
                    }
                }
            }
            // in uscita
            Sezione {
                titolo: Core.tr("ui.zk_in_uscita") + "  " + p.uscenti.length
                vuoto: p.uscenti.length === 0 ? Core.tr("ui.zk_nessun_link") : ""
            }
            Repeater {
                model: p.uscenti
                Voce {
                    required property var modelData
                    testo: modelData.id ? (modelData.title || modelData.id) : modelData.target
                    dettaglio: modelData.id ? "" : Core.tr("ui.zk_crea")
                    rotto: !modelData.id
                    onScelta: modelData.id ? Core.apri(modelData.id) : Core.crea(modelData.target, "")
                }
            }
            // menzioni
            Sezione {
                titolo: Core.tr("ui.zk_menzioni") + "  " + (p._menzioniFatte ? p.nMenzioni : "…")
                vuoto: p._menzioniFatte && p.menzioni.length === 0 ? Core.tr("ui.zk_nessuna_menzione") : ""
            }
            Repeater {
                model: p.menzioni
                Column {
                    id: mz
                    required property var modelData
                    width: col.width
                    Voce {
                        testo: mz.modelData.title
                        onScelta: Core.apri(mz.modelData.id)
                    }
                    Repeater {
                        model: mz.modelData.lines
                        Item {
                            id: rm
                            required property var modelData
                            x: 22; width: col.width - 30
                            height: Math.max(tr1.height, 24) + 4
                            Text {
                                id: tr1
                                width: parent.width - bc.width - 8
                                textFormat: Text.StyledText
                                text: p.riga(rm.modelData, Core.c.maintenance)
                                wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
                                color: Core.c.dim_text
                                font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: { Core.apri(mz.modelData.id); p.finestra.vaiAllaRiga(mz.modelData.id, rm.modelData.line) }
                                }
                            }
                            Pulsante {
                                id: bc
                                anchors.right: parent.right
                                testo: Core.tr("ui.zk_collega"); dimensione: 10; height: Core.alto(22)
                                onPremuto: Core.collega(mz.modelData.id, rm.modelData, Core.corrente, ok => { if (ok) p.caricaMenzioni() })
                            }
                        }
                    }
                }
            }
        }
    }

    component Sezione: Item {
        property string titolo: ""
        property string vuoto: ""
        width: col.width
        height: 34 + (vuoto ? 20 : 0)
        Text {
            x: 12; y: 12
            text: parent.titolo.toUpperCase(); color: Core.c.accent
            font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles", "", 2); font.weight: Font.Bold
        }
        Text {
            visible: parent.vuoto !== ""
            x: 12; y: 32
            text: parent.vuoto; color: Core.c.dim_text
            font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
        }
    }
    component Voce: Rectangle {
        id: vv
        property string testo: ""
        property string dettaglio: ""
        property bool rotto: false
        signal scelta()
        width: col.width; height: Core.alto(26)
        color: vma.containsMouse ? Core.alfa(Core.c.accent, 0.08) : "transparent"
        Text {
            x: 12; anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 24 - dt.width
            text: (vv.rotto ? "? " : "") + vv.testo; elide: Text.ElideRight
            textFormat: Text.PlainText
            color: vv.rotto ? Core.c.maintenance : Core.c.text
            font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
        }
        Text {
            id: dt
            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            text: vv.dettaglio; color: Core.c.dim_text
            font.family: Core.car(10, "titles"); font.pixelSize: Core.px(10, "titles"); font.hintingPreference: Core.nitido(10, "titles"); font.letterSpacing: Core.passo(10, "titles")
        }
        MouseArea { id: vma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: vv.scelta() }
    }
}
