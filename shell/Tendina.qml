// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Elenco a tendina con icone: mostra la voce scelta; un clic apre sotto
// l'elenco delle voci (con un campo per filtrarle se sono tante), un clic
// su una voce la sceglie e richiude. Si apre nel flusso della pagina, così
// non viene tagliato dai contenitori che scorrono.
//   voci: [{ id, testo, icona, dettaglio }]   (icona: percorso o nome del tema)
import QtQuick
import Quickshell

Column {
    id: t
    property var voci: []
    property string valore: ""
    property string vuoto: ""            // testo quando nessuna voce è scelta
    property bool aperta: false
    property int latoIcona: 20
    property int massimo: 280            // altezza massima dell'elenco aperto
    property int larghezzaElenco: 0      // l'elenco aperto può essere più largo
    signal scelto(string scelta)
    spacing: 2

    readonly property var attuale: voci.find(v => v.id === valore) || null
    readonly property var filtrate: {
        const q = filtro.text.trim().toLowerCase()
        if (!q) return voci
        return voci.filter(v => String(v.testo).toLowerCase().indexOf(q) >= 0 || String(v.id).toLowerCase().indexOf(q) >= 0)
    }
    function sorgente(ic) {
        if (!ic) return ""
        if (ic.indexOf("/") === 0 || ic.indexOf("file:") === 0 || ic.indexOf("image:") === 0) return ic
        return Quickshell.iconPath(ic, true)
    }
    function scegli(id) { scelto(id); aperta = false }
    function alterna() {
        aperta = !aperta
        filtro.text = ""
        Core.risincronizza()
    }
    onApertaChanged: if (aperta && voci.length > 12) Qt.callLater(() => filtro.forceActiveFocus())

    // --- la voce scelta ---
    Smussato {
        width: t.width
        height: 34
        smusso: 6
        riempimento: area.containsMouse ? Core.alfa(Core.c.accento, 0.08) : Core.c.superficie
        linea: t.aperta ? Core.c.accento : Core.c.lineaInattiva
        Icona {
            id: iconaScelta
            x: 10
            anchors.verticalCenter: parent.verticalCenter
            lato: t.latoIcona
            source: t.attuale ? t.sorgente(t.attuale.icona) : ""
        }
        Text {
            anchors { left: parent.left; leftMargin: iconaScelta.visible ? t.latoIcona + 18 : 10
                      right: freccia.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
            elide: Text.ElideRight
            text: t.attuale ? t.attuale.testo : (t.vuoto || t.valore || "—")
            color: t.attuale ? Core.c.testo : Core.c.testoTenue
            font.family: Core.fontTitoli; font.pixelSize: 13
        }
        Text {
            id: freccia
            anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
            text: t.aperta ? "▴" : "▾"
            color: Core.c.accento
            font.pixelSize: 12
        }
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: t.alterna()
        }
    }

    // --- l'elenco ---
    Smussato {
        visible: t.aperta
        width: Math.max(t.width, t.larghezzaElenco)
        height: visible ? Math.min(t.massimo, (t.voci.length > 12 ? 36 : 0) + Math.max(1, t.filtrate.length) * 32 + 10) : 0
        smusso: 6
        riempimento: Core.c.fondo
        linea: Core.alfa(Core.c.accento, 0.5)
        Smussato {
            id: campoFiltro
            visible: t.voci.length > 12
            x: 6; y: 6
            width: parent.width - 12
            height: visible ? 28 : 0
            smusso: 5
            riempimento: Core.c.superficie
            linea: filtro.activeFocus ? Core.c.accento : Core.c.lineaInattiva
            TextInput {
                id: filtro
                anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                verticalAlignment: TextInput.AlignVCenter
                color: Core.c.testo
                font.family: Core.fontMono; font.pixelSize: 12
                clip: true
                Keys.onEscapePressed: t.aperta = false
                Keys.onReturnPressed: if (t.filtrate.length > 0) t.scegli(t.filtrate[0].id)
                Text {
                    visible: !parent.text
                    anchors.verticalCenter: parent.verticalCenter
                    text: Core.tr("ui.filtra")
                    color: Core.c.testoTenue
                    font: parent.font
                }
            }
        }
        ListView {
            id: lista
            anchors { fill: parent; margins: 5; topMargin: campoFiltro.visible ? 38 : 5 }
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: t.aperta ? t.filtrate : []
            delegate: Rectangle {
                id: voce
                required property var modelData
                width: lista.width
                height: 32
                color: areaVoce.containsMouse ? Core.alfa(Core.c.accento, 0.15)
                     : (modelData.id === t.valore ? Core.alfa(Core.c.accento, 0.08) : "transparent")
                Rectangle { visible: voce.modelData.id === t.valore; width: 2; height: parent.height; color: Core.c.accento }
                Icona {
                    id: iconaVoce
                    x: 8
                    anchors.verticalCenter: parent.verticalCenter
                    lato: t.latoIcona
                    source: t.sorgente(voce.modelData.icona)
                }
                Text {
                    anchors { left: parent.left; leftMargin: iconaVoce.visible || t.voci.some(v => !!v.icona) ? t.latoIcona + 16 : 10
                              right: dettaglio.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    elide: Text.ElideRight
                    text: voce.modelData.testo
                    color: voce.modelData.id === t.valore ? Core.c.accento : Core.c.testo
                    font.family: Core.fontTitoli; font.pixelSize: 13
                }
                Text {
                    id: dettaglio
                    anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    text: voce.modelData.dettaglio || ""
                    color: Core.c.testoTenue
                    font.family: Core.fontMono; font.pixelSize: 10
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
            x: 12; y: campoFiltro.visible ? 44 : 10
            text: Core.tr("ui.nessun_risultato")
            color: Core.c.testoTenue
            font.family: Core.fontMono; font.pixelSize: 11
        }
    }
}
