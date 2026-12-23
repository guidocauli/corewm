// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Tutte le app a tutto schermo (come Mission Control / Launchpad): ricerca,
// filtro per tipologia (categorie freedesktop), ordine per tipologia o per
// nome. Mod+P o "qs ipc call launcher toggle"; frecce, Invio, Esc.
import QtQuick
import Quickshell
import Quickshell.Wayland

Rectangle {
    id: lan
    // pannello della finestra unica dei pannelli a comparsa (Sovrapposizione.qml):
    // misura fissa dello schermo, così all'apertura non si ridispone nulla
    property var schermo: null
    width: schermo ? schermo.width : 1920
    height: schermo ? schermo.height : 1080
    visible: lan.aperto
    readonly property bool aperto: Core.lanciatoreAperto
    color: lan.aperto ? Core.alfa(Core.c.background, 0.94) : "transparent"
    // il contenuto ha sempre la misura dello schermo: le tessere non si
    // ridispongono a ogni apertura

    // categorie principali freedesktop, nell'ordine in cui compaiono
    readonly property var categorie: ["Network", "Office", "Development", "Graphics", "AudioVideo", "Game",
        "Education", "Science", "Utility", "System", "Settings"]
    property string filtro: ""          // categoria scelta ("" = tutte)
    property string ordine: "category" // "categoria" o "nome"
    property int indice: 0

    function categoriaDi(e) {
        const c = e.categories || []
        for (const k of categorie) if (c.indexOf(k) >= 0) return k
        return "Other"
    }
    // specifica Desktop Entry (Hidden, OnlyShowIn/NotShowIn, TryExec) da corewmctl apps
    function consentita(e) {
        const m = Core.appConsentite
        return !m || m[String(e.id).replace(/\.desktop$/, "")] === true
    }
    function nomeCategoria(k) { return k ? Core.tr("ui.cat_" + k) : Core.tr("ui.cat_tutte") }

    // app visibili: ricerca + filtro; gruppi per categoria o un gruppo solo
    readonly property var gruppi: {
        const q = ricerca.text.trim().toLowerCase()
        const c = (t) => t && String(t).toLowerCase().indexOf(q) >= 0
        const tutte = DesktopEntries.applications.values.filter(e => !e.noDisplay && lan.consentita(e)
            && (!q || c(e.name) || c(e.genericName) || c(e.id) || c(e.comment) || (e.keywords && e.keywords.some(k => c(k))))
            && (!filtro || categoriaDi(e) === filtro))
            .sort((a, b) => a.name.localeCompare(b.name))
        if (ordine === "name" || q) return tutte.length ? [{ name: "", app: tutte }] : []
        const per = {}
        for (const e of tutte) { const k = categoriaDi(e); (per[k] = per[k] || []).push(e) }
        return categorie.concat(["Other"]).filter(k => per[k]).map(k => ({ name: nomeCategoria(k), app: per[k] }))
    }
    // le app in fila, per la tastiera
    readonly property var piatte: {
        const out = []
        for (const g of gruppi) for (const e of g.app) out.push(e)
        return out
    }
    // categorie presenti (per i filtri)
    readonly property var presenti: {
        const s = {}
        for (const e of DesktopEntries.applications.values) if (!e.noDisplay && consentita(e)) s[categoriaDi(e)] = true
        return categorie.concat(["Other"]).filter(k => s[k])
    }

    readonly property real tessera: 128
    readonly property int colonne: Math.max(1, Math.floor((griglia.width + 12) / (tessera + 12)))

    onApertoChanged: if (aperto) {
        ricerca.text = ""; filtro = ""; indice = 0; vista.contentY = 0
        Qt.callLater(() => ricerca.forceActiveFocus())
        Core.risincronizza()
    }
    onGruppiChanged: indice = Math.min(indice, Math.max(0, (piatte || []).length - 1))

    function lancia(e) {
        if (!e) return
        Core.lanciatoreAperto = false
        Core.lanciaApp(e)
    }
    // tiene visibile la tessera scelta
    property var posizioni: ({})
    function mostra(i) {
        // la mappa può avere elementi di un elenco precedente (filtro cambiato)
        const it = posizioni[i]
        let y = 0
        try {
            if (!it || it.n !== i) return
            y = it.mapToItem(griglia, 0, 0).y
        } catch (e) { return }
        if (y < vista.contentY) vista.contentY = Math.max(0, y - 40)
        else if (y + it.height > vista.contentY + vista.height) vista.contentY = y + it.height - vista.height + 20
    }
    onIndiceChanged: mostra(indice)

    Item {
    id: tutto
    width: lan.schermo ? lan.schermo.width : 1920
    height: lan.schermo ? lan.schermo.height : 1080
    MouseArea { anchors.fill: parent; onClicked: Core.lanciatoreAperto = false }

    Column {
        id: testa
        anchors { top: parent.top; topMargin: 48; horizontalCenter: parent.horizontalCenter }
        width: Math.min(parent.width - 80, 1100)
        spacing: 14
        Smussato {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(560, parent.width); height: Core.alto(44, "menu")
            riempimento: Core.c.surface
            linea: Core.c.accent
            smusso: 9
            TextInput {
                id: ricerca
                anchors { fill: parent; leftMargin: 16; rightMargin: 16 }
                verticalAlignment: TextInput.AlignVCenter
                color: Core.c.text
                selectionColor: Core.alfa(Core.c.accent, 0.4)
                font.family: Core.car(16, "menu", "text"); font.pixelSize: Core.px(16, "menu", "text"); font.hintingPreference: Core.nitido(16, "menu", "text"); font.letterSpacing: Core.passo(16, "menu", "text")
                clip: true
                onTextChanged: lan.indice = 0
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !ricerca.text
                    text: Core.tr("ui.lanciatore_cerca")
                    color: Core.c.dim_text
                    font: ricerca.font
                }
                Keys.onPressed: event => {
                    const n = (lan.piatte || []).length
                    if (event.key === Qt.Key_Escape) {
                        if (ricerca.text) ricerca.text = ""; else Core.lanciatoreAperto = false
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        lan.lancia(lan.piatte[lan.indice])
                    } else if (event.key === Qt.Key_Right && (!ricerca.text || ricerca.cursorPosition === ricerca.text.length)) {
                        lan.indice = Math.min(n - 1, lan.indice + 1)
                    } else if (event.key === Qt.Key_Left && (!ricerca.text || ricerca.cursorPosition === 0)) {
                        lan.indice = Math.max(0, lan.indice - 1)
                    } else if (event.key === Qt.Key_Down) {
                        lan.indice = Math.min(n - 1, lan.indice + lan.colonne)
                    } else if (event.key === Qt.Key_Up) {
                        lan.indice = Math.max(0, lan.indice - lan.colonne)
                    } else if (event.key === Qt.Key_Tab) {
                        // Tab: categoria successiva
                        const l = [""].concat(lan.presenti)
                        lan.filtro = l[(l.indexOf(lan.filtro) + 1) % l.length]
                    } else return
                    event.accepted = true
                }
            }
        }
        // filtri per tipologia e ordine
        Flow {
            width: parent.width
            spacing: 6
            Repeater {
                model: [""].concat(lan.presenti)
                Pulsante {
                    required property var modelData
                    implicitHeight: Core.alto(28, "menu"); dimensione: 12
                    testo: lan.nomeCategoria(modelData)
                    accento: lan.filtro === modelData
                    onPremuto: { lan.filtro = modelData; ricerca.forceActiveFocus() }
                }
            }
            Item { width: 18; height: 1 }
            Repeater {
                model: [["category", "ui.ordine_categoria"], ["name", "ui.ordine_nome"]]
                Pulsante {
                    required property var modelData
                    implicitHeight: Core.alto(28, "menu"); dimensione: 12
                    contorno: true
                    testo: Core.tr(modelData[1])
                    accento: lan.ordine === modelData[0]
                    onPremuto: { lan.ordine = modelData[0]; ricerca.forceActiveFocus() }
                }
            }
        }
    }

    Flickable {
        BarraScorrimento {}
        id: vista
        anchors { top: testa.bottom; topMargin: 22; bottom: parent.bottom; bottomMargin: 30; horizontalCenter: parent.horizontalCenter }
        width: testa.width
        contentHeight: griglia.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Behavior on contentY { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

        Column {
            id: griglia
            width: vista.width
            spacing: 18
            Repeater {
                model: lan.gruppi
                Column {
                    id: gruppo
                    required property var modelData
                    required property int index
                    // indice della prima app di questo gruppo nella fila
                    readonly property int primo: {
                        let n = 0
                        for (let i = 0; i < index; i++) n += lan.gruppi[i].app.length
                        return n
                    }
                    width: griglia.width
                    spacing: 10
                    Text {
                        visible: gruppo.modelData.name !== ""
                        text: gruppo.modelData.name.toUpperCase()
                        color: Core.c.dim_text
                        font.family: Core.car(13, "menu", "titles"); font.pixelSize: Core.px(13, "menu", "titles"); font.hintingPreference: Core.nitido(13, "menu", "titles"); font.letterSpacing: Core.passo(13, "menu", "titles", 2); font.weight: Font.Bold
                    }
                    Flow {
                        width: parent.width
                        spacing: 12
                        Repeater {
                            model: gruppo.modelData.app
                            Item {
                                id: voce
                                required property var modelData
                                required property int index
                                readonly property int n: gruppo.primo + index
                                readonly property bool scelta: lan.indice === n
                                width: lan.tessera; height: lan.tessera
                                Component.onCompleted: { lan.posizioni[n] = voce }
                                Smussato {
                                    anchors.fill: parent
                                    smusso: 10
                                    riempimento: voce.scelta ? Core.alfa(Core.c.accent, 0.18) : Core.c.panel
                                    linea: voce.scelta ? Core.c.accent : "transparent"
                                    spessore: voce.scelta ? 2 : 1
                                    scale: voce.scelta ? 1.05 : 1
                                    Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                                }
                                Icona {
                                    id: iconaApp
                                    anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 18 }
                                    lato: 52
                                    // decodifica fuori dal thread dell'interfaccia
                                    asynchronous: true
                                    source: Core.iconaApp(voce.modelData)
                                }
                                // senza icona: l'iniziale in un esagono
                                Hex {
                                    visible: !iconaApp.visible
                                    anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 20 }
                                    width: 54; height: 47
                                    riempimento: Core.alfa(Core.c.accent, 0.18)
                                    tratto: Core.c.accent; spessore: 1
                                    Text {
                                        anchors.centerIn: parent
                                        text: String(voce.modelData.name || "?").charAt(0).toUpperCase()
                                        color: Core.c.accent
                                        font.family: Core.car(24, "menu", "titles"); font.pixelSize: Core.px(24, "menu", "titles"); font.hintingPreference: Core.nitido(24, "menu", "titles"); font.letterSpacing: Core.passo(24, "menu", "titles"); font.weight: Font.Bold
                                    }
                                }
                                Text {
                                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 8 }
                                    height: Core.alto(32, "menu")
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                    text: voce.modelData.name
                                    color: voce.scelta ? Core.c.accent : Core.c.text
                                    font.family: Core.car(12, "menu", "text"); font.pixelSize: Core.px(12, "menu", "text"); font.hintingPreference: Core.nitido(12, "menu", "text"); font.letterSpacing: Core.passo(12, "menu", "text")
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    cursorShape: Qt.PointingHandCursor
                                    onEntered: lan.indice = voce.n
                                    onClicked: mouse => {
                                        if (mouse.button === Qt.RightButton) lan.mostraAzioni(voce, voce.modelData)
                                        else lan.lancia(voce.modelData)
                                    }
                                }

                            }
                        }
                    }
                }
            }
        }
    }

    }

    // clic destro: le azioni del .desktop ([Desktop Action …]); un menu solo
    // per tutte le tessere
    property var appAzioni: null
    function mostraAzioni(tessera, e) {
        if (!e || !e.actions || e.actions.length === 0) return
        azioni.chiudi()
        appAzioni = e
        azioni.sopra = tessera
        azioni.apri()
    }
    MenuNext {
        id: azioni
        titolo: lan.appAzioni ? lan.appAzioni.name : ""
        voci: lan.appAzioni ? (lan.appAzioni.actions || []).map(a => ({
            text: a.name,
            azione: () => { const e = lan.appAzioni; Core.lanciatoreAperto = false; Core.lanciaApp(e, a.id) }
        })) : []
    }

    // descrizione dell'app scelta
    Text {
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 8 }
        width: testa.width
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        readonly property var e: lan.piatte[lan.indice]
        text: e ? e.name + (e.genericName ? " · " + e.genericName : "") + (e.comment ? " — " + e.comment : "") : Core.tr("ui.nessun_risultato")
        color: Core.c.dim_text
        font.family: Core.car(12, "menu", "text"); font.pixelSize: Core.px(12, "menu", "text"); font.hintingPreference: Core.nitido(12, "menu", "text"); font.letterSpacing: Core.passo(12, "menu", "text")
    }
}
