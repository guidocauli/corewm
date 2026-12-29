// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Barra: componenti nelle tre zone e lanciatori (si
// trascinano), task, posizione.
import QtQuick
import Quickshell

Item {
    id: sb
    readonly property var zone: ["left", "center", "right"]
    readonly property var tutti: ["ring", "workspaces", "launchers", "tray", "task", "alarm", "resources", "keyboard", "audio", "volumes", "network", "clock"]
    readonly property var b: {
        const x = Core.config.bar || {}
        return { left: x.left || [], center: x.center || [], right: x.right || [], launchers: x.launchers || [] }
    }
    readonly property var assenti: tutti.filter(c => zone.every(z => b[z].indexOf(c) < 0))
    readonly property real colonna: (width - 2 * 12) / 3

    function salva(zona, elenco) { Core.salvaConfig("bar." + zona, elenco.join(",")) }
    function sposta(zona, i, d) {
        const l = b[zona].slice(), j = i + d
        if (j < 0 || j >= l.length) return
        const t = l[i]; l[i] = l[j]; l[j] = t
        salva(zona, l)
    }
    // in un'altra zona (in fondo); corewmctl lo toglie da quella di prima
    function inZona(c, zona) { salva(zona, b[zona].filter(x => x !== c).concat([c])) }
    function togli(c) { for (const z of zone) if (b[z].indexOf(c) >= 0) salva(z, b[z].filter(x => x !== c)) }
    function spostaL(i, d) {
        const l = b.launchers.slice(), j = i + d
        if (j < 0 || j >= l.length) return
        const t = l[i]; l[i] = l[j]; l[j] = t
        salva("launchers", l)
    }

    // --- trascinamento con aggancio ---------------------------------
    // dati: { tipo: "comp" | "lanc", valore, testo, icona }
    // mira: dove andrebbe lasciato ({ zona, indice }), per la linea di aggancio
    property bool trascinando: false
    property var dati: null
    property var mira: null
    function inizia(d, chi, x, y) { dati = d; trascinando = true; muovi(chi, x, y) }
    function muovi(chi, x, y) {
        const p = chi.mapToItem(sb, x, y)
        fantasma.x = p.x - fantasma.width / 2
        fantasma.y = p.y - fantasma.height / 2
    }
    function finisci() {
        if (!trascinando) return
        fantasma.Drag.drop()
        trascinando = false
        dati = null
        mira = null
    }
    // un componente nella zona, alla posizione indice
    function metti(c, zona, indice) {
        const da = zone.find(z => b[z].indexOf(c) >= 0)
        let l = b[zona].slice()
        const prima = l.indexOf(c)
        if (prima >= 0) { l.splice(prima, 1); if (prima < indice) indice-- }
        l.splice(Math.max(0, Math.min(indice, l.length)), 0, c)
        if (da === zona && JSON.stringify(l) === JSON.stringify(b[zona])) return
        salva(zona, l)     // corewmctl lo toglie dalla zona di prima
    }
    function metteL(id, indice) {
        const l = b.launchers.slice()
        const prima = l.indexOf(id)
        if (prima < 0) return
        l.splice(prima, 1)
        if (prima < indice) indice--
        l.splice(Math.max(0, Math.min(indice, l.length)), 0, id)
        if (JSON.stringify(l) !== JSON.stringify(b.launchers)) salva("launchers", l)
    }
    // l'elemento che segue il puntatore
    Rectangle {
        id: fantasma
        z: 100
        visible: sb.trascinando
        width: 180; height: Core.alto(32)
        color: Core.alfa(Core.c.accent, 0.85)
        Drag.active: sb.trascinando
        Drag.keys: sb.dati ? [sb.dati.type] : []
        Drag.hotSpot.x: width / 2
        Drag.hotSpot.y: height / 2
        Icona {
            id: iconaFantasma
            x: 8; anchors.verticalCenter: parent.verticalCenter
            lato: 18
            source: sb.dati && sb.dati.icon ? sb.dati.icon : ""
        }
        Text {
            anchors { left: parent.left; leftMargin: iconaFantasma.visible ? 32 : 10; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
            elide: Text.ElideRight
            text: sb.dati ? sb.dati.text : ""
            color: Core.c.background
            font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles"); font.weight: Font.Bold
        }
    }
    // maniglia: tenendo premuto e muovendo si trascina l'elemento
    component Maniglia: MouseArea {
        id: man
        property var dati: null
        anchors.fill: parent
        preventStealing: true
        cursorShape: sb.trascinando ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        property point da
        onPressed: m => da = Qt.point(m.x, m.y)
        onPositionChanged: m => {
            if (!pressed) return
            if (!sb.trascinando && Math.abs(m.x - da.x) + Math.abs(m.y - da.y) > 6) sb.inizia(man.dati, man, m.x, m.y)
            if (sb.trascinando) sb.muovi(man, m.x, m.y)
        }
        onReleased: sb.finisci()
        onCanceled: { sb.trascinando = false; sb.dati = null; sb.mira = null }
    }
    // linea di aggancio
    component Aggancio: Rectangle {
        width: parent.width; height: 3
        color: Core.c.accent
        z: 5
    }

    Flickable {
        BarraScorrimento { fuori: 8 }
        onContentYChanged: Core.segnaScorrimento()
        anchors.fill: parent
        contentHeight: colBarra.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: colBarra
            width: sb.width
            spacing: 14
            Scheda {
                nome: "components"

                Text {
                    width: parent.width; wrapMode: Text.WordWrap
                    text: Core.tr("ui.barra_aiuto")
                    color: Core.c.dim_text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }

                // le tre zone
                Row {
                    spacing: 12
                    Repeater {
                        model: sb.zone
                        Item {
                            id: zonaBox
                            required property var modelData
                            width: sb.colonna
                            height: Math.max(zonaCol.implicitHeight + 10, 90)
                            // lasciato nel vuoto della zona: in fondo
                            DropArea {
                                id: dropZona
                                anchors.fill: parent
                                keys: ["comp"]
                                onEntered: sb.mira = { zona: zonaBox.modelData, indice: sb.b[zonaBox.modelData].length }
                                onDropped: sb.metti(sb.dati.value, zonaBox.modelData, sb.b[zonaBox.modelData].length)
                            }
                            Rectangle {
                                anchors.fill: parent
                                color: dropZona.containsDrag ? Core.alfa(Core.c.accent, 0.06) : "transparent"
                                border.width: sb.trascinando && sb.dati && sb.dati.type === "comp" ? 1 : 0
                                border.color: dropZona.containsDrag ? Core.c.accent : Core.c.inactive_line
                            }
                        Column {
                            id: zonaCol
                            readonly property string modelData: zonaBox.modelData
                            width: sb.colonna
                            spacing: 4
                            Text {
                                text: Core.tr("ui.zona_" + zonaCol.modelData).toUpperCase()
                                color: Core.c.accent
                                font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
                            }
                            Repeater {
                                model: sb.b[zonaCol.modelData]
                                Rectangle {
                                    id: comp
                                    required property var modelData
                                    required property int index
                                    width: zonaCol.width; height: Core.alto(34)
                                    color: Core.c.surface
                                    border.width: 1; border.color: Core.c.inactive_line
                                    opacity: sb.trascinando && sb.dati && sb.dati.value === comp.modelData ? 0.35 : 1
                                    Maniglia { dati: ({ type: "comp", value: comp.modelData, text: Core.tr("ui.comp_" + comp.modelData) }) }
                                    DropArea {
                                        anchors.fill: parent
                                        keys: ["comp"]
                                        function posto(d) { return comp.index + (d.y > height / 2 ? 1 : 0) }
                                        onEntered: d => sb.mira = { zona: zonaCol.modelData, indice: posto(d) }
                                        onPositionChanged: d => sb.mira = { zona: zonaCol.modelData, indice: posto(d) }
                                        onDropped: d => sb.metti(sb.dati.value, zonaCol.modelData, posto(d))
                                    }
                                    Aggancio {
                                        y: -4
                                        visible: sb.trascinando && sb.mira && sb.mira.zona === zonaCol.modelData && sb.mira.indice === comp.index
                                    }
                                    Aggancio {
                                        y: parent.height + 1
                                        visible: sb.trascinando && sb.mira && sb.mira.zona === zonaCol.modelData && sb.mira.indice === comp.index + 1
                                                 && comp.index === sb.b[zonaCol.modelData].length - 1
                                    }
                                    Text {
                                        x: 6
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "⋮⋮"
                                        color: Core.c.dim_text
                                        font.pixelSize: Core.px(11, "titles")
                                    }
                                    Text {
                                        anchors { left: parent.left; leftMargin: 22; right: comandiZ.left; rightMargin: 4; verticalCenter: parent.verticalCenter }
                                        elide: Text.ElideRight
                                        text: Core.tr("ui.comp_" + comp.modelData)
                                        color: Core.c.text
                                        font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                                    }
                                    Row {
                                        id: comandiZ
                                        anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                                        spacing: 2
                                        Pulsante { implicitWidth: 24; implicitHeight: Core.alto(22); dimensione: 11; testo: "◂"
                                                   enabled: comp.index > 0; opacity: enabled ? 1 : 0.3
                                                   onPremuto: sb.sposta(zonaCol.modelData, comp.index, -1) }
                                        Pulsante { implicitWidth: 24; implicitHeight: Core.alto(22); dimensione: 11; testo: "▸"
                                                   enabled: comp.index < sb.b[zonaCol.modelData].length - 1; opacity: enabled ? 1 : 0.3
                                                   onPremuto: sb.sposta(zonaCol.modelData, comp.index, 1) }
                                        // zone vicine: ⇤ ⇥
                                        Pulsante { implicitWidth: 24; implicitHeight: Core.alto(22); dimensione: 11; testo: "⇤"
                                                   visible: zonaCol.modelData !== "left"
                                                   onPremuto: sb.inZona(comp.modelData, zonaCol.modelData === "right" ? "center" : "left") }
                                        Pulsante { implicitWidth: 24; implicitHeight: Core.alto(22); dimensione: 11; testo: "⇥"
                                                   visible: zonaCol.modelData !== "right"
                                                   onPremuto: sb.inZona(comp.modelData, zonaCol.modelData === "left" ? "center" : "right") }
                                        Pulsante { implicitWidth: 24; implicitHeight: Core.alto(22); dimensione: 11; testo: "×"; colore: Core.c.critical
                                                   onPremuto: sb.togli(comp.modelData) }
                                    }
                                }
                            }
                            Text {
                                visible: sb.b[zonaCol.modelData].length === 0
                                text: Core.tr("ui.zona_vuota")
                                color: Core.c.dim_text
                                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                            }
                        }
                        }
                    }
                }

                // componenti tolti: si rimettono in una zona
                Item {
                    visible: sb.assenti.length > 0 || (sb.trascinando && sb.dati && sb.dati.type === "comp")
                    width: parent.width
                    height: Math.max(48, colAssenti.implicitHeight + 8)
                    // lasciato qui un componente si toglie dalla barra
                    DropArea {
                        id: dropAssenti
                        anchors.fill: parent
                        keys: ["comp"]
                        onDropped: sb.togli(sb.dati.value)
                        Rectangle {
                            anchors.fill: parent
                            color: dropAssenti.containsDrag ? Core.alfa(Core.c.critical, 0.1) : "transparent"
                            border.width: sb.trascinando && sb.dati && sb.dati.type === "comp" ? 1 : 0
                            border.color: dropAssenti.containsDrag ? Core.c.critical : Core.c.inactive_line
                        }
                    }
                Column {
                        id: colAssenti
                        y: 4
                        width: parent.width
                        spacing: 4
                        Text {
                            text: Core.tr("ui.barra_assenti")
                            color: Core.c.dim_text
                            font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
                        }
                        Flow {
                            width: parent.width; spacing: 6
                            Repeater {
                                model: sb.assenti
                                Row {
                                    id: assente
                                    required property var modelData
                                    spacing: 2
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        rightPadding: 4
                                        leftPadding: 4
                                        Maniglia { dati: ({ type: "comp", value: assente.modelData, text: Core.tr("ui.comp_" + assente.modelData) }) }
                                        text: Core.tr("ui.comp_" + assente.modelData)
                                        color: Core.c.text
                                        font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                                    }
                                    Repeater {
                                        model: sb.zone
                                        Pulsante {
                                            required property var modelData
                                            implicitHeight: Core.alto(22); dimensione: 10
                                            testo: "+ " + Core.tr("ui.zona_" + modelData)
                                            onPremuto: sb.inZona(assente.modelData, modelData)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // lanciatori
                Text {
                    text: Core.tr("ui.comp_launchers").toUpperCase()
                    color: Core.c.accent
                    font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
                }
                Row {
                    width: parent.width
                    spacing: 16
                    Column {
                        width: (parent.width - 16) / 2
                        spacing: 4
                        Text {
                            visible: sb.b.launchers.length === 0
                            text: Core.tr("ui.lanciatori_vuoto")
                            color: Core.c.dim_text
                            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                        }
                        Repeater {
                            model: sb.b.launchers
                            Rectangle {
                                id: lanc
                                required property var modelData
                                required property int index
                                readonly property var e: Core.app(modelData)
                                width: parent.width; height: Core.alto(34)
                                color: Core.c.surface
                                opacity: sb.trascinando && sb.dati && sb.dati.value === lanc.modelData ? 0.35 : 1
                                Maniglia { dati: ({ type: "lanc", value: lanc.modelData, text: lanc.e ? lanc.e.name : lanc.modelData, icon: Core.iconaApp(lanc.e) }) }
                                DropArea {
                                    anchors.fill: parent
                                    keys: ["lanc"]
                                    function posto(d) { return lanc.index + (d.y > height / 2 ? 1 : 0) }
                                    onEntered: d => sb.mira = { zona: "launchers", indice: posto(d) }
                                    onPositionChanged: d => sb.mira = { zona: "launchers", indice: posto(d) }
                                    onDropped: d => sb.metteL(sb.dati.value, posto(d))
                                }
                                Aggancio {
                                    y: -4
                                    visible: sb.trascinando && sb.mira && sb.mira.zona === "launchers" && sb.mira.indice === lanc.index
                                }
                                Aggancio {
                                    y: parent.height + 1
                                    visible: sb.trascinando && sb.mira && sb.mira.zona === "launchers" && sb.mira.indice === lanc.index + 1
                                             && lanc.index === sb.b.launchers.length - 1
                                }
                                Icona {
                                    x: 8; anchors.verticalCenter: parent.verticalCenter
                                    lato: 20
                                    source: Core.iconaApp(lanc.e)
                                }
                                Text {
                                    anchors { left: parent.left; leftMargin: 36; right: comL.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                                    elide: Text.ElideRight
                                    text: lanc.e ? lanc.e.name : lanc.modelData
                                    color: lanc.e ? Core.c.text : Core.c.dim_text
                                    font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                                }
                                Row {
                                    id: comL
                                    anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                                    spacing: 2
                                    Pulsante { implicitWidth: 26; implicitHeight: Core.alto(22); dimensione: 11; testo: "◂"; onPremuto: sb.spostaL(lanc.index, -1) }
                                    Pulsante { implicitWidth: 26; implicitHeight: Core.alto(22); dimensione: 11; testo: "▸"; onPremuto: sb.spostaL(lanc.index, 1) }
                                    Pulsante { implicitWidth: 26; implicitHeight: Core.alto(22); dimensione: 11; testo: "×"; colore: Core.c.critical
                                               onPremuto: sb.salva("launchers", sb.b.launchers.filter((x, k) => k !== lanc.index)) }
                                }
                            }
                        }
                    }
                    Column {
                        width: (parent.width - 16) / 2
                        spacing: 4
                        CampoTesto {
                            id: cercaL
                            width: parent.width
                            etichetta: Core.tr("ui.lanciatori_aggiungi")
                            mono: false
                        }
                        Repeater {
                            model: {
                                const q = cercaL.testo.trim().toLowerCase()
                                if (!q) return []
                                return DesktopEntries.applications.values
                                    .filter(e => !e.noDisplay && sb.b.launchers.indexOf(e.id) < 0
                                            && (e.name.toLowerCase().indexOf(q) >= 0 || e.id.toLowerCase().indexOf(q) >= 0))
                                    .sort((a, b) => a.name.localeCompare(b.name))
                                    .slice(0, 6)
                            }
                            Rectangle {
                                id: trovata
                                required property var modelData
                                width: parent.width; height: Core.alto(32)
                                color: areaT.containsMouse ? Core.alfa(Core.c.accent, 0.12) : "transparent"
                                Icona {
                                    x: 8; anchors.verticalCenter: parent.verticalCenter
                                    lato: 18
                                    source: Core.iconaApp(trovata.modelData)
                                }
                                Text {
                                    anchors { left: parent.left; leftMargin: 34; right: piuL.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                                    elide: Text.ElideRight
                                    text: trovata.modelData.name
                                    color: Core.c.text
                                    font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                                }
                                MouseArea { id: areaT; anchors.fill: parent; hoverEnabled: true }
                                Pulsante {
                                    id: piuL
                                    anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                                    implicitWidth: 30; implicitHeight: Core.alto(22); testo: "+"
                                    onPremuto: sb.salva("launchers", sb.b.launchers.concat([String(trovata.modelData.id).replace(/\.desktop$/, "")]))
                                }
                            }
                        }
                    }
                }

                Pulsante {
                    testo: Core.tr("ui.barra_ripristina")
                    onPremuto: Core.salvaConfig("bar", "")
                }
            }
            Scheda {
                nome: "tasks"
                Scelta {
                    width: colBarra.width
                    chiave: "group_tasks"; etichetta: "ui.opt_raggruppa"; aiuto: "ui.opt_raggruppa_aiuto"; predefinito: "auto"
                    valori: [{ id: "auto", text: "ui.raggruppa_auto" }, { id: "always", text: "ui.raggruppa_sempre" }, { id: "category", text: "ui.raggruppa_categoria" }, { id: "never", text: "ui.raggruppa_mai" }]
                }
                Scelta {
                    width: colBarra.width
                    chiave: "bar.tasks"; etichetta: "ui.opt_stile_task"; aiuto: "ui.opt_stile_task_aiuto"; predefinito: "tiles"
                    valori: [{ id: "tiles", text: "ui.task_stile_tasselli" }, { id: "icons", text: "ui.task_stile_icone" }]
                }
                Scelta {
                    width: colBarra.width
                    chiave: "bar.subbar"; etichetta: "ui.opt_sottobarra"; aiuto: "ui.opt_sottobarra_aiuto"; predefinito: "off"
                    valori: [{ id: "on", text: "ui.attivo" }, { id: "off", text: "ui.disattivo" }]
                }
                Scelta {
                    width: colBarra.width
                    chiave: "bar.subbar_delay"; etichetta: "ui.opt_ritardo_sottobarra"; aiuto: "ui.opt_ritardo_sottobarra_aiuto"; predefinito: "80"
                    valori: [{ id: "0", text: "ui.ritardo_0" }, { id: "80", text: "ui.ritardo_80" }, { id: "200", text: "ui.ritardo_200" }]
                }
                Scelta {
                    width: colBarra.width
                    chiave: "bar.previews"; etichetta: "ui.opt_anteprime"; aiuto: "ui.opt_anteprime_aiuto"; predefinito: "on"
                    valori: [{ id: "on", text: "ui.attivo" }, { id: "off", text: "ui.disattivo" }]
                }
                Scelta {
                    width: colBarra.width
                    chiave: "bar.preview_delay"; etichetta: "ui.opt_ritardo_anteprime"; aiuto: "ui.opt_ritardo_anteprime_aiuto"; predefinito: "500"; zeroVuoto: true
                    valori: [{ id: "150", text: "ui.ritardo_150" }, { id: "500", text: "ui.ritardo_500" }, { id: "1000", text: "ui.ritardo_1000" }]
                }
                CampoConfig { width: colBarra.width; chiave: "bar.alert_words"; etichetta: Core.tr("ui.opt_parole_avviso"); aiuto: Core.tr("ui.opt_parole_avviso_aiuto") }
                // cassetti dei task: nome modificabile, elimina, nuovo
                Column {
                    width: colBarra.width
                    spacing: 6
                    Text {
                        text: Core.tr("ui.opt_cassetti")
                        color: Core.c.dim_text
                        font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
                    }
                    Repeater {
                        model: Core.cassetti
                        Row {
                            id: rigaCassetto
                            required property string modelData
                            spacing: 8
                            CampoTesto {
                                width: Math.min(colBarra.width - 130, 320)
                                testo: rigaCassetto.modelData
                                onInvio: Core.rinominaCassetto(rigaCassetto.modelData, testo)
                            }
                            Pulsante {
                                anchors.verticalCenter: parent.verticalCenter
                                testo: Core.tr("ui.task_elimina_cassetto")
                                colore: Core.c.critical
                                onPremuto: Core.eliminaCassetto(rigaCassetto.modelData)
                            }
                        }
                    }
                    Pulsante {
                        testo: Core.tr("ui.task_nuovo_cassetto")
                        onPremuto: Core.nuovoCassetto()
                    }
                    Text {
                        width: colBarra.width
                        wrapMode: Text.Wrap
                        text: Core.tr("ui.opt_cassetti_aiuto")
                        color: Core.c.dim_text
                        font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
                    }
                }
            }
            Scheda {
                nome: "options"
                Scelta {
                    width: colBarra.width
                    chiave: "bar.position"; etichetta: "ui.opt_posizione_barra"; aiuto: "ui.opt_posizione_barra_aiuto"; predefinito: "bottom"
                    valori: [{ id: "bottom", text: "ui.barra_in_basso" }, { id: "top", text: "ui.barra_in_alto" }]
                }
                Scelta {
                    width: colBarra.width
                    chiave: "bar.ring_click"; etichetta: "ui.opt_clic_anello"; aiuto: "ui.opt_clic_anello_aiuto"; predefinito: "hex"
                    valori: [{ id: "hex", text: "ui.clic_anello_esagono" }, { id: "classic", text: "ui.clic_anello_classico" }]
                }
            }
            Item { width: 1; height: 10 }
        }
    }
}
