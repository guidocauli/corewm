// Core:Cal — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Nuovo calendario o modifica di uno esistente: nome (solo per i locali:
// quelli degli account prendono il nome dal server) e colore; i locali si
// possono eliminare, con conferma.
import QtQuick

Item {
    id: d
    property bool aperto: false
    property var cal: null                  // null: nuovo
    property string colore: "#19f0ff"
    property bool chiedeConferma: false
    readonly property var colori: ["#19f0ff", "#ff2bd6", "#ffb020", "#3ddc84", "#8f7bff", "#ff5c5c", "#4aa8ff", "#e0e060", "#7f97ab"]
    visible: aperto
    z: 70

    function apri(c) {
        cal = c; chiedeConferma = false
        nome.testo = c ? c.name : ""
        colore = c ? c.color : colori[Core.calendari.length % colori.length]
        aperto = true
        nome.input.forceActiveFocus()
        Core.risincronizza()
    }
    function chiudi() { aperto = false; Core.errore = "" }
    function salva() {
        const n = nome.testo.trim()
        if (!n) { nome.errore = true; return }
        const argv = cal ? ["calendar-set", cal.id, "--color", colore].concat(cal.account ? [] : ["--name", n])
                         : ["calendar-add", n, "--color", colore]
        Core.esegui(argv, c => { if (c === 0) { d.chiudi(); Core.caricaCalendari() } })
    }
    function elimina() {
        if (!chiedeConferma) { chiedeConferma = true; return }
        Core.esegui(["calendar-remove", cal.id], c => { if (c === 0) { d.chiudi(); Core.caricaCalendari() } })
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.7) }
    MouseArea { anchors.fill: parent; onClicked: d.chiudi() }
    Smussato {
        anchors.centerIn: parent
        width: 420; height: colonna.implicitHeight + 40
        riempimento: Core.c.panel; linea: Core.c.accent
        onHeightChanged: Core.risincronizza()
        MouseArea { anchors.fill: parent }
        Keys.onEscapePressed: d.chiudi()
        Column {
            id: colonna
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 20 }
            spacing: 14
            Text {
                text: d.cal ? Core.tr("ui.cal_modifica_calendario") : Core.tr("ui.cal_nuovo_calendario")
                color: Core.c.accent
                font.family: Core.car(16, "titles"); font.pixelSize: Core.px(16, "titles"); font.hintingPreference: Core.nitido(16, "titles"); font.letterSpacing: Core.passo(16, "titles", "", 1); font.weight: Font.Bold
            }
            CampoTesto {
                id: nome
                width: parent.width
                etichetta: Core.tr("ui.cal_nome")
                mono: false
                input.readOnly: !!d.cal && !!d.cal.account
                onInvio: d.salva()
                Keys.onEscapePressed: d.chiudi()
            }
            Text {
                text: Core.tr("ui.cal_colore"); color: Core.c.dim_text
                font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
            }
            Row {
                spacing: 8
                Repeater {
                    model: d.colori
                    Rectangle {
                        required property var modelData
                        width: 30; height: 30
                        color: modelData
                        border.width: Qt.colorEqual(d.colore, modelData) ? 3 : 0
                        border.color: Core.c.text
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: d.colore = parent.modelData }
                    }
                }
            }
            Text {
                width: parent.width; wrapMode: Text.Wrap
                visible: d.chiedeConferma
                text: Core.tr("ui.cal_elimina_calendario_testo", d.cal ? d.cal.name : "")
                color: Core.c.critical
                font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
            }
            Item {
                width: parent.width; height: Core.alto(34)
                Pulsante {
                    visible: !!d.cal && !d.cal.account
                    testo: d.chiedeConferma ? Core.tr("ui.cal_elimina_davvero") : Core.tr("ui.cal_elimina")
                    dimensione: 13; colore: Core.c.critical; accento: d.chiedeConferma
                    onPremuto: d.elimina()
                }
                Row {
                    anchors.right: parent.right
                    spacing: 8
                    Pulsante { testo: Core.tr("ui.annulla"); dimensione: 13; onPremuto: d.chiudi() }
                    Pulsante { testo: Core.tr("ui.cal_salva"); dimensione: 13; accento: true; onPremuto: d.salva() }
                }
            }
        }
    }
}
