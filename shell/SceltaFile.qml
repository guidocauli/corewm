// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Selettore di file dentro la finestra che lo apre (Impostazioni, Opzioni
// dell'host): percorso modificabile, cartella superiore, cartelle e file
// (anche nascosti), doppio clic o Scegli. apri(cartella, filtro) lo mostra;
// scelto(percorso) dice quale file.
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell

Item {
    id: sf
    anchors.fill: parent
    visible: false
    z: 100
    property string titolo: ""
    // file da evidenziare (es. le chiavi private: senza .pub)
    property var filtro: function (nome) { return true }
    property string selezionato: ""
    signal scelto(string percorso)
    // chi apre il selettore dice cosa fare con il file scelto
    property var alScelto: null

    readonly property string home: Quickshell.env("HOME") || "/"
    // filtro facoltativo: quali file evidenziare (se manca resta quello di prima)
    function apri(cartella, titolo, fatto, filtroNomi) {
        alScelto = fatto || null
        if (filtroNomi) filtro = filtroNomi
        sf.titolo = titolo || ""
        let c = cartella || home
        if (c.indexOf("~") === 0) c = home + c.slice(1)
        cartelle.folder = "file://" + c
        percorso.text = c
        selezionato = ""
        visible = true
        Qt.callLater(() => elenco.forceActiveFocus())
    }
    function chiudi() { visible = false }
    function vai(c) {
        if (!c) return
        if (c.indexOf("~") === 0) c = home + c.slice(1)
        cartelle.folder = "file://" + c
        percorso.text = c
        selezionato = ""
    }
    function su() {
        const c = String(cartelle.folder).replace(/^file:\/\//, "")
        const p = c.replace(/\/[^\/]+\/?$/, "")
        vai(p === "" ? "/" : p)
    }
    function conferma() {
        if (!selezionato) return
        const p = selezionato.indexOf(home + "/") === 0 ? "~" + selezionato.slice(home.length) : selezionato
        chiudi()
        scelto(p)
        if (alScelto) alScelto(p)
    }

    // velo: un clic fuori chiude
    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.fondo, 0.8) }
    MouseArea { anchors.fill: parent; onClicked: sf.chiudi() }

    FolderListModel {
        id: cartelle
        showHidden: true
        showDirsFirst: true
        showDotAndDotDot: false
        sortCaseSensitive: false
    }

    Smussato {
        width: Math.min(620, sf.width - 40)
        height: Math.min(480, sf.height - 40)
        anchors.centerIn: parent
        riempimento: Core.c.fondo
        linea: Core.c.accento
        MouseArea { anchors.fill: parent }

        Etichetta { x: 1; y: 1; taglio: Core.forme.smusso; testo: sf.titolo || Core.tr("ui.file_scegli") }
        Column {
            x: 16; y: 40
            width: parent.width - 32
            height: parent.height - 56
            spacing: 8
            Row {
                width: parent.width
                spacing: 6
                Pulsante { implicitWidth: 40; testo: "↑"; onPremuto: sf.su() }
                Pulsante { implicitWidth: 40; testo: "~"; onPremuto: sf.vai(sf.home) }
                Smussato {
                    width: parent.width - 92; height: 34; smusso: 7
                    riempimento: Core.c.superficie
                    linea: percorso.activeFocus ? Core.c.accento : Core.c.lineaInattiva
                    TextInput {
                        id: percorso
                        anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                        verticalAlignment: TextInput.AlignVCenter
                        color: Core.c.testo
                        font.family: Core.fontMono; font.pixelSize: 12
                        clip: true
                        selectByMouse: true
                        // un percorso di file: lo si sceglie; di cartella: ci si va
                        Keys.onReturnPressed: {
                            const t = text.trim()
                            if (/\/$/.test(t)) sf.vai(t.replace(/\/$/, ""))
                            else { sf.selezionato = t.indexOf("~") === 0 ? sf.home + t.slice(1) : t; sf.conferma() }
                        }
                    }
                }
            }
            Smussato {
                width: parent.width
                height: parent.height - 34 - 8 - 34 - 8
                smusso: 6
                riempimento: Core.c.superficie
                linea: Core.c.lineaInattiva
                ListView {
                    id: elenco
                    anchors { fill: parent; margins: 6 }
                    clip: true
                    model: cartelle
                    keyNavigationEnabled: true
                    delegate: Rectangle {
                        id: voce
                        required property string fileName
                        required property string filePath
                        required property bool fileIsDir
                        required property int index
                        readonly property bool buono: !fileIsDir && sf.filtro(fileName)
                        width: elenco.width
                        height: 26
                        color: sf.selezionato === filePath ? Core.alfa(Core.c.accento, 0.25)
                             : (area.containsMouse ? Core.alfa(Core.c.accento, 0.1) : "transparent")
                        Text {
                            x: 8; anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 16; elide: Text.ElideMiddle
                            text: (voce.fileIsDir ? "▸ " + voce.fileName + "/" : "   " + voce.fileName)
                            color: voce.fileIsDir ? Core.c.accento : (voce.buono ? Core.c.testo : Core.c.testoTenue)
                            font.family: Core.fontMono; font.pixelSize: 12
                        }
                        MouseArea {
                            id: area
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: {
                                elenco.currentIndex = voce.index
                                if (voce.fileIsDir) sf.vai(voce.filePath)
                                else { sf.selezionato = voce.filePath; percorso.text = voce.filePath }
                            }
                            onDoubleClicked: if (!voce.fileIsDir) { sf.selezionato = voce.filePath; sf.conferma() }
                        }
                    }
                    Keys.onReturnPressed: {
                        const i = currentIndex
                        if (i < 0) return
                        const p = cartelle.get(i, "filePath")
                        if (cartelle.isFolder(i)) sf.vai(p)
                        else { sf.selezionato = p; sf.conferma() }
                    }
                    Keys.onEscapePressed: sf.chiudi()
                    Keys.onBackPressed: sf.su()
                }
            }
            Row {
                spacing: 8
                Pulsante {
                    accento: sf.selezionato !== ""
                    testo: Core.tr("ui.file_scegli_questo")
                    onPremuto: sf.conferma()
                }
                Pulsante { testo: Core.tr("ui.annulla"); onPremuto: sf.chiudi() }
            }
        }
    }
}
