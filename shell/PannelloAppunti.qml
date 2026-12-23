// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Appunti: la cronologia della clipboard di sistema (cliphist) in un elenco.
// Un clic seleziona una voce e ne mostra il contenuto intero, modificabile;
// "Copia" la rimette negli appunti (modificata o no), "Elimina" la toglie
// dalla cronologia. Doppio clic: copia subito. Le voci che sembrano password
// sono mascherate (si mostrano a richiesta) e, una volta copiate, vengono
// cancellate dagli appunti dopo 20 secondi.
import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: pannello
    property var voci: []
    property var scelta: null        // { id, testo, segreto, binario }
    property string contenuto: ""    // il testo intero della voce scelta
    property bool caricato: false
    property bool mostra: false      // un segreto mostrato in chiaro
    property bool modificato: false
    property bool senzaCliphist: false
    readonly property var filtrate: {
        const f = filtro.testo.trim().toLowerCase()
        return f ? voci.filter(v => !v.segreto && v.text.toLowerCase().indexOf(f) >= 0) : voci
    }

    // Euristica: una sola parola, 8-64 caratteri, almeno tre classi tra
    // minuscole, maiuscole, cifre e simboli.
    function sembraSegreto(t) {
        if (!t || t.length < 8 || t.length > 64 || /\s/.test(t)) return false
        let classi = 0
        if (/[a-z]/.test(t)) classi++
        if (/[A-Z]/.test(t)) classi++
        if (/[0-9]/.test(t)) classi++
        if (/[^A-Za-z0-9]/.test(t)) classi++
        return classi >= 3
    }

    function ricarica() { lista.running = false; lista.running = true }
    Process {
        id: lista
        command: ["cliphist", "list"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const out = []
                for (const riga of text.split("\n")) {
                    const tab = riga.indexOf("\t")
                    if (tab <= 0) continue
                    const id = riga.slice(0, tab), anteprima = riga.slice(tab + 1)
                    if (!/^\d+$/.test(id)) continue
                    out.push({ id: id, text: anteprima, segreto: pannello.sembraSegreto(anteprima),
                               binario: /^\[\[ binary data/.test(anteprima) })
                    if (out.length >= 200) break
                }
                pannello.voci = out
                // la voce scelta, se c'è ancora
                if (pannello.scelta && !out.some(v => v.id === pannello.scelta.id)) pannello.scelta = null
            }
        }
        onExited: (codice) => { if (codice === 127) pannello.senzaCliphist = true }
    }

    // contenuto intero della voce scelta
    Process {
        id: decodifica
        stdout: StdioCollector {
            onStreamFinished: { pannello.contenuto = text; editor.text = text; pannello.caricato = true; pannello.modificato = false }
        }
    }
    function scegli(v) {
        scelta = v
        caricato = false
        mostra = false
        contenuto = ""
        editor.text = ""
        if (v.binario) { caricato = true; return }
        decodifica.command = ["cliphist", "decode", v.id]
        decodifica.running = false
        decodifica.running = true
    }

    Timer {
        id: cancella
        interval: 20000
        onTriggered: Quickshell.execDetached(["wl-copy", "--clear"])
    }

    // copia la voce: com'è (dalla cronologia) o il testo modificato
    function copia(v, testo) {
        if (testo !== undefined && testo !== null) Quickshell.execDetached(["wl-copy", "--", testo])
        else Quickshell.execDetached(["sh", "-c", 'cliphist decode "$1" | wl-copy', "sh", v.id])
        if (v.segreto) cancella.restart()
        Core.errore = ""
        attesaRicarica.restart()
    }
    function elimina(v) {
        Quickshell.execDetached(["sh", "-c", 'cliphist list | grep -m1 "^$1	" | cliphist delete', "sh", v.id])
        if (scelta && scelta.id === v.id) scelta = null
        attesaRicarica.restart()
    }
    function svuota() {
        Quickshell.execDetached(["cliphist", "wipe"])
        scelta = null
        attesaRicarica.restart()
    }
    // cliphist registra la copia un attimo dopo
    Timer { id: attesaRicarica; interval: 400; onTriggered: pannello.ricarica() }
    // le copie nuove compaiono anche con la linguetta aperta (o fissata)
    Timer { interval: 2000; running: true; repeat: true; onTriggered: if (!lista.running) pannello.ricarica() }

    Column {
        id: testa
        anchors { left: parent.left; right: parent.right; top: parent.top }
        spacing: 6
        Row {
            width: parent.width
            spacing: 6
            CampoTesto {
                id: filtro
                width: parent.width - svuotaBtn.width - 6
                mono: true
            }
            Pulsante {
                id: svuotaBtn
                anchors.bottom: filtro.bottom
                implicitHeight: Core.alto(34)
                dimensione: 11
                colore: Core.c.critical
                enabled: pannello.voci.length > 0
                opacity: enabled ? 1 : 0.4
                testo: Core.tr("ui.appunti_svuota")
                onPremuto: pannello.svuota()
            }
        }
    }

    ListView {
        BarraScorrimento {}
        id: elenco
        anchors { left: parent.left; right: parent.right; top: testa.bottom; topMargin: 8; bottom: dettaglio.visible ? dettaglio.top : parent.bottom; bottomMargin: 8 }
        spacing: 3
        clip: true
        model: pannello.filtrate
        delegate: Rectangle {
            id: voce
            required property var modelData
            readonly property bool scelta: pannello.scelta !== null && pannello.scelta.id === modelData.id
            width: elenco.width; height: Core.alto(32)
            color: scelta ? Core.alfa(Core.c.accent, 0.25) : area.containsMouse ? Core.alfa(Core.c.accent, 0.12) : "transparent"
            border.color: scelta ? Core.c.accent : "transparent"
            border.width: 1
            Text {
                anchors { left: parent.left; right: parent.right; leftMargin: 10; rightMargin: 10; verticalCenter: parent.verticalCenter }
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: voce.modelData.segreto ? "••••••••••••" : voce.modelData.text
                color: voce.modelData.segreto ? Core.c.maintenance : voce.modelData.binario ? Core.c.dim_text : Core.c.text
                font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
            }
            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: pannello.scegli(voce.modelData)
                onDoubleClicked: pannello.copia(voce.modelData)
            }
        }
    }
    Text {
        visible: elenco.count === 0
        anchors.centerIn: elenco
        width: elenco.width - 20
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        text: Core.tr(pannello.senzaCliphist ? "ui.appunti_senza_cliphist" : "ui.appunti_vuoto")
        color: Core.c.dim_text
        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
    }

    // la voce scelta: contenuto intero, modificabile
    Column {
        id: dettaglio
        visible: pannello.scelta !== null
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Math.min(parent.height * 0.5, 280)
        spacing: 6
        Smussato {
            width: parent.width
            height: parent.height - comandi.height - 6
            smusso: 6
            riempimento: Core.c.surface
            linea: editor.activeFocus ? Core.c.accent : Core.c.inactive_line
            Flickable {
                BarraScorrimento {}
                id: scorre
                anchors { fill: parent; margins: 8 }
                contentWidth: width
                contentHeight: editor.contentHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                TextEdit {
                    id: editor
                    width: scorre.width
                    visible: pannello.scelta !== null && !pannello.scelta.binario && (!pannello.scelta.segreto || pannello.mostra)
                    wrapMode: TextEdit.WrapAnywhere
                    textFormat: TextEdit.PlainText
                    selectByMouse: true
                    color: Core.c.text
                    selectionColor: Core.alfa(Core.c.accent, 0.4)
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                    onTextChanged: if (pannello.caricato) pannello.modificato = text !== pannello.contenuto
                    onCursorRectangleChanged: {
                        if (cursorRectangle.y < scorre.contentY) scorre.contentY = cursorRectangle.y
                        else if (cursorRectangle.y + cursorRectangle.height > scorre.contentY + scorre.height)
                            scorre.contentY = cursorRectangle.y + cursorRectangle.height - scorre.height
                    }
                }
            }
            Text {
                anchors.centerIn: parent
                visible: !editor.visible
                text: !pannello.scelta ? "" : pannello.scelta.binario ? Core.tr("ui.appunti_binario")
                    : "••••••••••••"
                color: Core.c.dim_text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
        }
        Flow {
            id: comandi
            width: parent.width
            spacing: 6
            Pulsante {
                accento: true
                dimensione: 12
                testo: Core.tr(pannello.modificato ? "ui.appunti_copia_modificato" : "ui.appunti_copia")
                onPremuto: pannello.copia(pannello.scelta, pannello.modificato ? editor.text : undefined)
            }
            Pulsante {
                visible: pannello.scelta !== null && pannello.scelta.segreto && !pannello.mostra
                dimensione: 12
                testo: Core.tr("ui.appunti_mostra")
                onPremuto: pannello.mostra = true
            }
            Pulsante {
                visible: pannello.modificato
                dimensione: 12
                testo: Core.tr("ui.appunti_ripristina")
                onPremuto: editor.text = pannello.contenuto
            }
            Pulsante {
                dimensione: 12
                colore: Core.c.critical
                testo: Core.tr("ui.appunti_elimina")
                onPremuto: pannello.elimina(pannello.scelta)
            }
        }
    }
}
