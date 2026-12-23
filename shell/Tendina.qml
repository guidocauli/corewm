// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Elenco a tendina con icone: mostra la voce scelta; un clic apre l'elenco
// delle voci (con un campo per filtrarle se sono tante), un clic su una voce
// la sceglie e richiude. L'elenco si apre sopra il resto della finestra (non
// sposta le righe sotto e non lo tagliano i contenitori che scorrono): sotto
// la casella, o sopra se sotto non c'è posto; un clic fuori lo chiude.
//   voci: [{ id, text, icon, dettaglio, carattere }]   (icon: percorso o nome
//   del tema; carattere: la famiglia con cui scrivere la voce)
import QtQuick
import QtQuick.Window
import Quickshell

Item {
    id: t
    implicitWidth: 200
    implicitHeight: Core.alto(34)
    property var voci: []
    property string valore: ""
    property string vuoto: ""            // testo quando nessuna voce è scelta
    property bool aperta: false
    property int latoIcona: 20
    property int massimo: 280            // altezza massima dell'elenco aperto
    property int larghezzaElenco: 0      // l'elenco aperto può essere più largo
    signal scelto(string scelta)
    Accessible.role: Accessible.ComboBox
    Accessible.name: attuale ? attuale.text || attuale.testo || "" : vuoto

    readonly property var attuale: voci.find(v => v.id === valore) || null
    readonly property var filtrate: {
        const q = filtro.text.trim().toLowerCase()
        if (!q) return voci
        return voci.filter(v => String(v.text).toLowerCase().indexOf(q) >= 0 || String(v.id).toLowerCase().indexOf(q) >= 0)
    }
    function sorgente(ic) {
        if (!ic) return ""
        if (ic.indexOf("/") === 0 || ic.indexOf("file:") === 0 || ic.indexOf("image:") === 0) return ic
        return Core.iconaPerNome(ic)
    }
    function scegli(id) { scelto(id); aperta = false }
    function alterna() {
        aperta = !aperta
        filtro.text = ""
        if (aperta) posiziona()
        Core.risincronizza()
    }
    // dove va l'elenco, nelle coordinate del livello sopra la finestra
    property real elencoX: 0
    property real elencoY: 0
    function posiziona() {
        const livello = strato.parent
        if (!livello) return
        const p = t.mapToItem(livello, 0, 0)
        const h = elenco.altezza
        const sotto = livello.height - (p.y + t.height) - 6
        elencoY = (h > sotto && p.y - 6 > sotto) ? Math.max(4, p.y - h - 2) : p.y + t.height + 2
        elencoX = Math.max(4, Math.min(p.x, livello.width - elenco.width - 4))
    }
    // chiusa se la casella sparisce (pagina cambiata, finestra chiusa)
    onVisibleChanged: if (!visible) aperta = false
    Component.onDestruction: aperta = false
    onApertaChanged: if (aperta && voci.length > 12) Qt.callLater(() => filtro.forceActiveFocus())

    // --- la voce scelta ---
    Smussato {
        width: t.width
        height: Core.alto(34)
        smusso: 6
        riempimento: area.containsMouse ? Core.alfa(Core.c.accent, 0.08) : Core.c.surface
        linea: t.aperta ? Core.c.accent : Core.c.inactive_line
        Icona {
            id: iconaScelta
            x: 10
            anchors.verticalCenter: parent.verticalCenter
            lato: t.latoIcona
            source: t.attuale ? t.sorgente(t.attuale.icon) : ""
        }
        Text {
            anchors { left: parent.left; leftMargin: iconaScelta.visible ? t.latoIcona + 18 : 10
                      right: freccia.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
            elide: Text.ElideRight
            text: t.attuale ? t.attuale.text : (t.vuoto || t.valore || "—")
            color: t.attuale ? Core.c.text : Core.c.dim_text
            font.family: Core.griglia.nome((t.attuale && t.attuale.carattere) || Core.fontTitoli, Core.px(13, "titles")); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.griglia.nitido((t.attuale && t.attuale.carattere) || Core.fontTitoli, Core.px(13, "titles")); font.letterSpacing: Core.griglia.passo((t.attuale && t.attuale.carattere) || Core.fontTitoli, Core.px(13, "titles"))
        }
        Text {
            id: freccia
            anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
            text: t.aperta ? "▴" : "▾"
            color: Core.c.accent
            font.pixelSize: Core.px(12, "titles")
        }
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: t.alterna()
        }
    }

    // --- l'elenco, sopra la finestra ---
    Item {
        id: strato
        parent: t.aperta && t.Window.contentItem ? t.Window.contentItem : t
        // per i dialoghi modali (Core:File): l'elenco appartiene alla tendina
        readonly property Item genitoreLogico: t
        width: parent ? parent.width : 0
        height: parent ? parent.height : 0
        z: 100000
        visible: t.aperta
        onParentChanged: if (t.aperta) t.posiziona()
        // un clic o la rotella fuori dall'elenco lo chiudono
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: t.aperta = false
            onWheel: t.aperta = false
        }
    Smussato {
        id: elenco
        readonly property real altezza: Math.min(t.massimo, (t.voci.length > 12 ? Core.alto(30) + 6 : 0) + Math.max(1, t.filtrate.length) * Core.alto(32) + 10)
        x: t.elencoX; y: t.elencoY
        width: Math.max(t.width, t.larghezzaElenco)
        height: altezza
        // i clic sui bordi e la rotella qui non chiudono
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: ev => ev.accepted = true }
        onAltezzaChanged: if (t.aperta) t.posiziona()
        smusso: 6
        riempimento: Core.c.background
        linea: Core.alfa(Core.c.accent, 0.5)
        Smussato {
            id: campoFiltro
            visible: t.voci.length > 12
            x: 6; y: 6
            width: parent.width - 12
            height: visible ? Core.alto(28) : 0
            smusso: 5
            riempimento: Core.c.surface
            linea: filtro.activeFocus ? Core.c.accent : Core.c.inactive_line
            TextInput {
                id: filtro
                anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                verticalAlignment: TextInput.AlignVCenter
                color: Core.c.text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                clip: true
                Keys.onEscapePressed: t.aperta = false
                Keys.onReturnPressed: if (t.filtrate.length > 0) t.scegli(t.filtrate[0].id)
                Text {
                    visible: !parent.text
                    anchors.verticalCenter: parent.verticalCenter
                    text: Core.tr("ui.filtra")
                    color: Core.c.dim_text
                    font: parent.font
                }
            }
        }
        ListView {
            BarraScorrimento {}
            id: lista
            anchors { fill: parent; margins: 5; topMargin: campoFiltro.visible ? campoFiltro.height + 10 : 5 }
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: t.aperta ? t.filtrate : []
            delegate: Rectangle {
                id: voce
                required property var modelData
                width: lista.width
                height: Core.alto(32)
                color: areaVoce.containsMouse ? Core.alfa(Core.c.accent, 0.15)
                     : (modelData.id === t.valore ? Core.alfa(Core.c.accent, 0.08) : "transparent")
                Rectangle { visible: voce.modelData.id === t.valore; width: 2; height: parent.height; color: Core.c.accent }
                Icona {
                    id: iconaVoce
                    x: 8
                    anchors.verticalCenter: parent.verticalCenter
                    lato: t.latoIcona
                    source: t.sorgente(voce.modelData.icon)
                }
                Text {
                    anchors { left: parent.left; leftMargin: iconaVoce.visible || t.voci.some(v => !!v.icon) ? t.latoIcona + 16 : 10
                              right: dettaglio.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    elide: Text.ElideRight
                    text: voce.modelData.text
                    color: voce.modelData.id === t.valore ? Core.c.accent : Core.c.text
                    font.family: Core.griglia.nome(voce.modelData.carattere || Core.fontTitoli, Core.px(13, "titles")); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.griglia.nitido(voce.modelData.carattere || Core.fontTitoli, Core.px(13, "titles")); font.letterSpacing: Core.griglia.passo(voce.modelData.carattere || Core.fontTitoli, Core.px(13, "titles"))
                }
                Text {
                    id: dettaglio
                    anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    text: voce.modelData.dettaglio || ""
                    color: Core.c.dim_text
                    font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                }
                MouseArea {
                    id: areaVoce
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    // la scelta passa dalla radice: chiudendo, il delegato sparisce
                    onClicked: t.scegli(voce.modelData.id)
                }
            }
        }
        Text {
            visible: t.filtrate.length === 0
            x: 12; y: campoFiltro.visible ? campoFiltro.height + 16 : 10
            text: Core.tr("ui.nessun_risultato")
            color: Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
    }
    }
}
