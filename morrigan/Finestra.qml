// Morrigan — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La finestra di Morrigan: sezioni a sinistra (Rete, Porte, Locale,
// Storico, Programmati), la pagina della sezione a destra, in basso lo
// stato dello scan in corso e gli errori.
import QtQuick

Item {
    id: fin
    // dalla riga di comando: "scan" con un bersaglio, "arp", "local"
    property string azione: ""
    property string bersaglio: ""
    focus: true

    readonly property var sezioni: [
        { id: "arp", key: "ui.mr_sez_rete" },
        { id: "ports", key: "ui.mr_sez_porte" },
        { id: "cve", key: "ui.mr_sez_cve" },
        { id: "local", key: "ui.mr_sez_locale" },
        { id: "history", key: "ui.mr_sez_storico" },
        { id: "schedules", key: "ui.mr_sez_programmati" }
    ]
    readonly property var file: ({ arp: "PaginaRete.qml", ports: "PaginaPorte.qml", cve: "PaginaCVE.qml", local: "PaginaLocale.qml",
        history: "PaginaStorico.qml", schedules: "PaginaProgrammati.qml" })

    Component.onCompleted: {
        if (azione === "scan") { Core.pagina = "ports"; Core.bersaglioIniziale = bersaglio }
        else if (azione === "arp") Core.pagina = "arp"
        else if (azione === "local") Core.pagina = "local"
    }

    // --- sezioni ---
    Column {
        id: menu
        x: 16; y: 18
        width: 190
        spacing: 4
        Text {
            text: "MORRIGAN"
            color: Core.c.critical
            font.family: Core.fontTitoli; font.pixelSize: 20; font.weight: Font.Bold; font.letterSpacing: 5
            bottomPadding: 2
        }
        Text {
            width: menu.width
            wrapMode: Text.WordWrap
            text: Core.tr("ui.mr_sottotitolo")
            color: Core.c.dim_text
            font.family: Core.fontMono; font.pixelSize: 10
            bottomPadding: 12
        }
        Repeater {
            model: fin.sezioni
            Item {
                id: voce
                required property var modelData
                readonly property bool attiva: Core.pagina === modelData.id
                width: menu.width; height: 32
                Etichetta {
                    anchors.fill: parent
                    fondo: voce.attiva ? Core.c.accent : (area.containsMouse ? Core.alfa(Core.c.accent, 0.2) : Core.c.panel)
                    colore: voce.attiva ? Core.c.background : Core.c.text
                    testo: Core.tr(voce.modelData.key)
                    dimensione: 14
                }
                // scan in corso di questo tipo
                Rectangle {
                    id: puntino
                    visible: Core.lavoro !== null && (Core.lavoro.kind === voce.modelData.id || (voce.modelData.id === "cve" && Core.lavoro.task.indexOf("CVE") === 0))
                    anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    width: 8; height: 8; radius: 4
                    color: voce.attiva ? Core.c.background : Core.c.critical
                    SequentialAnimation on opacity {
                        // solo mentre si vede: prima girava sempre (parent era la voce),
                        // e la finestra si ridisegnava di continuo anche a riposo
                        running: puntino.visible; loops: Animation.Infinite
                        NumberAnimation { to: 0.2; duration: 500 }
                        NumberAnimation { to: 1; duration: 500 }
                    }
                }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Core.pagina = voce.modelData.id
                }
            }
        }
    }
    // strumenti mancanti
    Text {
        anchors { left: menu.left; bottom: parent.bottom; bottomMargin: 18 }
        width: menu.width
        wrapMode: Text.WordWrap
        visible: text !== ""
        text: {
            const m = []
            if (Core.strumenti.nmap === false) m.push("nmap")
            if (Core.strumenti["arp-scan"] === false) m.push("arp-scan")
            if (Core.strumenti.pkexec === false) m.push("pkexec")
            return m.length ? Core.tr("ui.mr_mancano", m.join(", ")) : ""
        }
        color: Core.c.critical
        font.family: Core.fontMono; font.pixelSize: 10
    }

    // --- pagina ---
    Item {
        id: contenuto
        anchors { left: menu.right; leftMargin: 24; right: parent.right; rightMargin: 24; top: parent.top; topMargin: 18; bottom: stato.top; bottomMargin: 8 }
        Loader {
            anchors.fill: parent
            source: fin.file[Core.pagina] || ""
        }
    }

    // --- stato: scan in corso, errori ---
    Item {
        id: stato
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 16; rightMargin: 16; bottomMargin: 10 }
        height: 30
        Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: Core.c.inactive_line }
        Row {
            anchors { left: parent.left; leftMargin: 206; verticalCenter: parent.verticalCenter; verticalCenterOffset: 3 }
            spacing: 12
            visible: Core.lavoro !== null
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Core.lavoro ? Core.tr("ui.mr_in_corso", Core.tr("ui.mr_tipo_" + Core.lavoro.kind))
                      + (Core.lavoro.task ? " · " + Core.lavoro.task : "") : ""
                color: Core.c.accent
                font.family: Core.fontMono; font.pixelSize: 12
            }
            // avanzamento (nmap lo dà; gli altri no: barra che scorre)
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 220; height: 6
                color: Core.c.inactive_line
                clip: true
                Rectangle {
                    visible: Core.lavoro !== null && Core.lavoro.percent >= 0
                    width: Core.lavoro ? parent.width * Math.max(0, Math.min(100, Core.lavoro.percent)) / 100 : 0
                    height: parent.height
                    color: Core.c.accent
                }
                Rectangle {
                    id: scorre
                    visible: Core.lavoro !== null && Core.lavoro.percent < 0
                    width: 60; height: parent.height
                    color: Core.c.accent
                    NumberAnimation on x { from: -60; to: 220; duration: 1200; loops: Animation.Infinite; running: scorre.visible }
                }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: Core.lavoro !== null && Core.lavoro.percent >= 0
                text: Core.lavoro ? Math.round(Core.lavoro.percent) + "%" : ""
                color: Core.c.dim_text
                font.family: Core.fontMono; font.pixelSize: 12
            }
            Pulsante {
                anchors.verticalCenter: parent.verticalCenter
                implicitHeight: 22
                dimensione: 12
                contorno: true
                colore: Core.c.critical
                testo: Core.tr("ui.mr_annulla")
                onPremuto: Core.annulla()
            }
        }
        Text {
            anchors { left: parent.left; leftMargin: 206; right: parent.right; verticalCenter: parent.verticalCenter; verticalCenterOffset: 3 }
            visible: Core.lavoro === null && Core.errore !== ""
            elide: Text.ElideRight
            text: Core.errore
            color: Core.c.critical
            font.family: Core.fontMono; font.pixelSize: 12
        }
    }
}
