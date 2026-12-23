// Core:Zettel — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// A sinistra: il campo di ricerca e tre schede.
//   Note: tutte le note (per titolo o per data), filtrate dal tag scelto e
//         dal testo del campo (titolo, nome, alias); con il campo pieno,
//         sotto, anche i risultati nel testo delle note (con le righe).
//   Tag:  i tag, annidati (#a/b sotto #a), con quante note li usano.
//   Scopri: note orfane, collegamenti rotti, note senza tag.
import QtQuick

Item {
    id: l
    required property var finestra
    property string scheda: "notes"
    property string cerca: ""
    property string filtroTag: ""
    property string filtroCartella: ""      // le note di una cartella del vault (dalle briciole)
    property var risultati: []
    property var scoperta: ({ orphans: [], broken: [], untagged: [] })

    function apriRicerca() { scheda = "notes"; campo.input.forceActiveFocus(); campo.input.selectAll() }
    function mostraTag(t) { filtroTag = t; scheda = "notes" }
    function mostraCartella(c) { filtroCartella = c; scheda = "notes" }

    // elenco filtrato
    readonly property var elenco: {
        const q = cerca.trim().toLowerCase()
        let l2 = Core.note
        if (filtroTag) l2 = l2.filter(n => (n.tags || []).some(t => t === filtroTag || t.startsWith(filtroTag + "/")))
        if (filtroCartella) l2 = l2.filter(n => n.id.startsWith(filtroCartella + "/"))
        if (q && !q.startsWith("#")) l2 = l2.filter(n => n.title.toLowerCase().indexOf(q) >= 0 || n.id.toLowerCase().indexOf(q) >= 0
                                             || (n.aliases || []).some(a => a.toLowerCase().indexOf(q) >= 0))
        if (Core.ui.sort === "mtime") l2 = l2.slice().sort((a, b) => b.mtime - a.mtime)
        return l2
    }
    // ricerca nel testo (dal motore), senza le note già trovate per titolo
    Timer {
        id: tCerca
        interval: 260
        onTriggered: {
            const q = l.cerca.trim()
            if (q.length < 2) { l.risultati = []; return }
            Core.chiedi("search", { query: (l.filtroTag ? "#" + l.filtroTag + " " : "") + q, max: 60 }, (ok, d) => {
                if (ok && d && q === l.cerca.trim()) l.risultati = d
            })
        }
    }
    onCercaChanged: tCerca.restart()
    onFiltroTagChanged: tCerca.restart()
    Connections { target: Core; function onCambiato() { if (l.cerca.trim()) tCerca.restart(); if (l.scheda === "discover") l.scopri() } }
    onSchedaChanged: if (scheda === "discover") scopri()
    function scopri() { Core.chiedi("discover", {}, (ok, d) => { if (ok && d) l.scoperta = d }) }
    // l'elenco cambia solo se cambiano le note o il loro ordine: così la
    // lista non si riavvolge a ogni salvataggio (titoli ed estratti si
    // aggiornano da soli, dalla voce in Core.perId)
    property var ids: []
    readonly property var idsCalcolati: elenco.map(n => n.id)
    onIdsCalcolatiChanged: if (JSON.stringify(idsCalcolati) !== JSON.stringify(ids)) ids = idsCalcolati
    readonly property var nelTesto: {
        const gia = {}
        for (const id of ids) gia[id] = true
        return risultati.filter(r => !gia[r.id] || cerca.trim().startsWith("#"))
    }

    // --- ricerca ------------------------------------------------------------------
    Item {
        id: testa
        x: 10; y: 10
        width: l.width - 20; height: Core.alto(34)
        CampoTesto {
            id: campo
            width: parent.width
            mono: false
            testo: l.cerca
            onModificato: l.cerca = testo
            onInvio: {
                const v = lista.voci
                if (v.length) Core.apri(v[0].id)
                else if (l.cerca.trim() && !l.cerca.trim().startsWith("#")) l.finestra.nuova(l.cerca.trim())
            }
            Keys.onEscapePressed: { l.cerca = ""; l.finestra.fuocoEditor() }
            Keys.onDownPressed: lista.forceActiveFocus()
        }
        Text {
            visible: !campo.testo && !campo.input.activeFocus
            x: 12; anchors.verticalCenter: parent.verticalCenter
            text: Core.tr("ui.zk_cerca"); color: Core.c.dim_text
            font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
        }
    }
    // --- schede -----------------------------------------------------------------------
    Row {
        id: schede
        x: 10; y: testa.y + testa.height + 8
        spacing: 4
        Repeater {
            model: [["notes", "ui.zk_note"], ["tags", "ui.zk_tag"], ["discover", "ui.zk_scopri"]]
            Pulsante {
                required property var modelData
                testo: Core.tr(modelData[1]); dimensione: 12; height: Core.alto(28)
                width: (l.width - 20 - 8) / 3
                accento: l.scheda === modelData[0]
                onPremuto: l.scheda = modelData[0]
            }
        }
    }
    // filtro attivo: cartella e/o tag (✕ li toglie)
    Rectangle {
        id: filtro
        visible: (l.filtroTag !== "" || l.filtroCartella !== "") && l.scheda === "notes"
        readonly property color colore: l.filtroTag ? Core.coloreTag(l.filtroTag) : Core.c.accent
        x: 10; y: schede.y + schede.height + 6
        width: l.width - 20; height: visible ? 26 : 0
        color: Core.alfa(colore, 0.12)
        border.width: 1; border.color: Core.alfa(colore, 0.5)
        Text {
            anchors { left: parent.left; leftMargin: 8; right: xf.left; verticalCenter: parent.verticalCenter }
            text: (l.filtroCartella ? "▸ " + l.filtroCartella + "/" : "") + (l.filtroTag && l.filtroCartella ? "  " : "") + (l.filtroTag ? "#" + l.filtroTag : "")
            elide: Text.ElideMiddle
            color: filtro.colore; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        }
        Text {
            id: xf
            anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
            text: "✕"; color: Core.c.text; font.pixelSize: Core.px(12, "text")
        }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { l.filtroTag = ""; l.filtroCartella = "" } }
    }
    // ordine
    Row {
        id: ordine
        visible: l.scheda === "notes"
        anchors { right: parent.right; rightMargin: 12 }
        y: (filtro.visible ? filtro.y + filtro.height : schede.y + schede.height) + 6
        height: visible ? 20 : 0
        spacing: 10
        Text {
            text: Core.trN("ui.zk_n_note", l.elenco.length); color: Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
        Repeater {
            model: [["title", "ui.zk_per_titolo"], ["mtime", "ui.zk_per_data"]]
            Text {
                required property var modelData
                text: Core.tr(modelData[1])
                color: (Core.ui.sort || "title") === modelData[0] ? Core.c.accent : Core.c.dim_text
                font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles"); font.underline: om.containsMouse
                MouseArea { id: om; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Core.salvaUi("sort", parent.modelData[0]) }
            }
        }
    }

    // --- Note ------------------------------------------------------------------------------
    ListView {
        BarraScorrimento {}
        id: lista
        visible: l.scheda === "notes"
        anchors { left: parent.left; right: parent.right; top: ordine.bottom; topMargin: 4; bottom: parent.bottom }
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        // note per titolo, poi (con la ricerca) i risultati nel testo
        readonly property var voci: l.ids.map(id => ({ id: id, righe: [] }))
            .concat(l.nelTesto.map(r => ({ id: r.id, righe: r.lines, testo: true })))
        model: voci
        currentIndex: -1
        keyNavigationEnabled: true
        Keys.onReturnPressed: if (currentIndex >= 0) Core.apri(voci[currentIndex].id)
        Keys.onUpPressed: { if (currentIndex <= 0) campo.input.forceActiveFocus(); else decrementCurrentIndex() }
        reuseItems: true
        cacheBuffer: 400
        delegate: Rectangle {
            id: voce
            required property var modelData
            required property int index
            readonly property bool primoTesto: !!modelData.testo && (index === 0 || !lista.voci[index - 1].testo)
            readonly property var n: Core.perId[modelData.id] || null
            width: lista.width
            height: contenuto.height + 12 + (primoTesto ? 24 : 0)
            color: modelData.id === Core.corrente ? Core.alfa(Core.c.accent, 0.16)
                 : (lista.currentIndex === index && lista.activeFocus) || vm.containsMouse ? Core.alfa(Core.c.accent, 0.07) : "transparent"
            Text {
                visible: voce.primoTesto
                x: 12; y: 6
                text: Core.tr("ui.zk_nel_testo").toUpperCase(); color: Core.c.accent
                font.family: Core.car(10, "titles"); font.pixelSize: Core.px(10, "titles"); font.hintingPreference: Core.nitido(10, "titles"); font.letterSpacing: Core.passo(10, "titles", "", 2)
            }
            Rectangle {
                visible: voce.modelData.id === Core.corrente
                width: 3; height: parent.height; color: Core.c.accent
            }
            Column {
                id: contenuto
                x: 12; y: 6 + (voce.primoTesto ? 24 : 0)
                width: parent.width - 24
                spacing: 2
                Item {
                    width: parent.width; height: tit.height
                    Text {
                        id: tit
                        width: parent.width - info.width - 6
                        text: voce.n ? voce.n.title : voce.modelData.id; elide: Text.ElideRight
                        color: Core.c.text
                        font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles"); font.weight: voce.modelData.id === Core.corrente ? Font.Bold : Font.Normal
                    }
                    Text {
                        id: info
                        anchors.right: parent.right
                        anchors.verticalCenter: tit.verticalCenter
                        text: voce.n ? (Core.ui.sort === "mtime" ? Core.dataBreve(voce.n.mtime)
                              : (voce.n.backlinks ? "←" + voce.n.backlinks : "")) : ""
                        color: Core.c.dim_text
                        font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                    }
                }
                Text {
                    width: parent.width
                    visible: text !== ""
                    text: Core.cartellaDi(voce.modelData.id)
                    elide: Text.ElideMiddle
                    color: Core.alfa(Core.c.accent, 0.6)
                    font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                }
                Text {
                    width: parent.width
                    visible: text !== "" && !voce.modelData.testo
                    text: voce.n ? voce.n.excerpt || "" : ""
                    maximumLineCount: 2; wrapMode: Text.Wrap; elide: Text.ElideRight
                    color: Core.c.dim_text
                    font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
                }
                Repeater {
                    model: voce.modelData.righe
                    Text {
                        required property var modelData
                        width: contenuto.width
                        textFormat: Text.StyledText
                        text: l.evidenziaRiga(modelData)
                        maximumLineCount: 2; wrapMode: Text.Wrap; elide: Text.ElideRight
                        color: Core.c.dim_text
                        font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
                    }
                }
            }
            MouseArea {
                id: vm
                anchors.fill: parent
                hoverEnabled: true
                onClicked: {
                    lista.currentIndex = voce.index
                    Core.apri(voce.modelData.id)
                    if (voce.modelData.righe.length) l.finestra.vaiAllaRiga(voce.modelData.id, voce.modelData.righe[0].line)
                }
            }
        }
    }
    function esc(s) { return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
    // la riga con la parte trovata in risalto (from/to in caratteri)
    function evidenziaRiga(r) {
        const t = r.text
        // from/to contano i caratteri (rune): in JS le coppie surrogate contano due
        const a = Array.from(t)
        return esc(a.slice(0, r.from).join("")) + '<font color="' + Core.c.accent + '">' + esc(a.slice(r.from, r.to).join("")) + "</font>" + esc(a.slice(r.to).join(""))
    }
    Text {
        visible: l.scheda === "notes" && lista.voci.length === 0
        anchors { left: parent.left; right: parent.right; top: ordine.bottom; margins: 16 }
        wrapMode: Text.Wrap
        text: Core.note.length === 0 ? Core.tr("ui.zk_nessuna_nota") : Core.tr("ui.zk_nessun_risultato")
        color: Core.c.dim_text
        font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
    }

    // --- Tag ------------------------------------------------------------------------------------
    ListView {
        BarraScorrimento {}
        id: listaTag
        visible: l.scheda === "tags"
        anchors { left: parent.left; right: parent.right; top: schede.bottom; topMargin: 8; bottom: parent.bottom }
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: Core.tags.filter(t => !l.cerca.trim() || t.name.indexOf(l.cerca.trim().toLowerCase().replace(/^#/, "")) >= 0)
        delegate: Rectangle {
            required property var modelData
            readonly property int livello: modelData.name.split("/").length - 1
            width: listaTag.width; height: Core.alto(28)
            color: tm.containsMouse ? Core.alfa(Core.c.accent, 0.08) : "transparent"
            Text {
                x: 14 + parent.livello * 16
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - x - 50
                text: "#" + (parent.livello ? parent.modelData.name.split("/").pop() : parent.modelData.name)
                elide: Text.ElideRight
                color: Core.coloreTag(parent.modelData.name)
                font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
            }
            Text {
                anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                text: parent.modelData.count; color: Core.c.dim_text
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }
            MouseArea { id: tm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { l.cerca = ""; l.mostraTag(parent.modelData.name) } }
        }
    }
    Text {
        visible: l.scheda === "tags" && Core.tags.length === 0
        anchors { left: parent.left; right: parent.right; top: schede.bottom; margins: 16 }
        wrapMode: Text.Wrap
        text: Core.tr("ui.zk_nessun_tag")
        color: Core.c.dim_text
        font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
    }

    // --- Scopri --------------------------------------------------------------------------------
    Flickable {
        BarraScorrimento {}
        id: fs
        visible: l.scheda === "discover"
        anchors { left: parent.left; right: parent.right; top: schede.bottom; topMargin: 8; bottom: parent.bottom }
        clip: true
        contentHeight: colScopri.height + 20
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: colScopri
            width: fs.width
            Repeater {
                model: [
                    { chiave: "broken", titolo: "ui.zk_rotti", aiuto: "ui.zk_rotti_aiuto" },
                    { chiave: "orphans", titolo: "ui.zk_orfane", aiuto: "ui.zk_orfane_aiuto" },
                    { chiave: "untagged", titolo: "ui.zk_senza_tag", aiuto: "ui.zk_senza_tag_aiuto" }
                ]
                Column {
                    id: sez
                    required property var modelData
                    readonly property var voci: l.scoperta[modelData.chiave] || []
                    property bool aperta: modelData.chiave !== "untagged"
                    width: colScopri.width
                    Rectangle {
                        width: parent.width; height: Core.alto(30)
                        color: "transparent"
                        Text {
                            x: 12; anchors.verticalCenter: parent.verticalCenter
                            text: (sez.aperta ? "▾ " : "▸ ") + Core.tr(sez.modelData.titolo).toUpperCase() + "  " + sez.voci.length
                            color: sez.voci.length ? Core.c.accent : Core.c.dim_text
                            font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles", "", 2); font.weight: Font.Bold
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: sez.aperta = !sez.aperta }
                    }
                    Text {
                        visible: sez.aperta
                        x: 12; width: parent.width - 24
                        text: Core.tr(sez.modelData.aiuto); wrapMode: Text.Wrap
                        color: Core.c.dim_text; font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
                        bottomPadding: 4
                    }
                    Repeater {
                        model: sez.aperta ? sez.voci.slice(0, 300) : []
                        Rectangle {
                            required property var modelData
                            width: sez.width; height: Core.alto(26)
                            color: sm.containsMouse ? Core.alfa(Core.c.accent, 0.08) : "transparent"
                            Text {
                                x: 20; anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 32
                                elide: Text.ElideRight
                                textFormat: Text.PlainText
                                text: sez.modelData.chiave === "broken" ? parent.modelData.title + "  →  [[" + parent.modelData.target + "]]" : parent.modelData.title
                                color: sez.modelData.chiave === "broken" ? Core.c.maintenance : Core.c.text
                                font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
                            }
                            MouseArea {
                                id: sm
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Core.apri(parent.modelData.id)
                                    if (parent.modelData.line) l.finestra.vaiAllaRiga(parent.modelData.id, parent.modelData.line)
                                }
                            }
                        }
                    }
                    Item { width: 1; height: 8 }
                }
            }
        }
    }
}
