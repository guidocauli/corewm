// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Una nuova azione personalizzata, o una da cambiare: nome, tipi di file
// (nomi con * e ?, o tipi MIME), comando con i segnaposto {file}, {files},
// {dir}, {name}, e come eseguirlo (con sudo, mostrando l'uscita, su più
// file, sulle cartelle, con conferma). Di un'azione di serie non si cambia
// il nome; le modifiche si possono annullare con «Ripristina».
import QtQuick

Item {
    id: d
    property bool aperto: false
    property var azione: null              // null: nuova
    property bool root: false
    property bool uscita: true
    property bool multipli: false
    property bool cartelle: false
    property bool conferma: false
    signal salva(var a)
    visible: aperto
    // la tastiera resta nel dialogo aperto
    Modale { attivo: d.aperto }
    z: 70

    function apri(a) {
        azione = a
        nome.testo = a ? a.name : ""
        modelli.testo = a ? (a.patterns || []).join(" ") : ""
        mime.testo = a ? (a.mime || []).join(" ") : ""
        comando.testo = a ? a.command : ""
        root = a ? a.root : false
        uscita = a ? a.output : true
        multipli = a ? a.multiple : false
        cartelle = a ? a.folders : false
        conferma = a ? a.confirm : false
        aperto = true
        ;(a && a.builtin ? comando : nome).input.forceActiveFocus()
        Core.risincronizza()
    }
    function chiudi() { aperto = false }
    function elenco(t) { return t.split(/[\s,;]+/).map(x => x.trim()).filter(x => x) }
    function conferma_() {
        const a = Object.assign({}, azione || {}, {
            name: nome.testo.trim(), patterns: elenco(modelli.testo), mime: elenco(mime.testo), command: comando.testo.trim(),
            root: root, output: uscita, multiple: multipli, folders: cartelle, confirm: conferma
        })
        if (!a.name) { nome.errore = true; return }
        if (!a.patterns.length && !a.mime.length) { modelli.errore = true; return }
        if (!a.command) { comando.errore = true; return }
        salva(a)
        chiudi()
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.6) }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: d.chiudi(); onWheel: w => w.accepted = true }
    Smussato {
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 620)
        height: col.implicitHeight + 36
        riempimento: Core.c.surface
        linea: Core.alfa(Core.c.accent, 0.8)
        MouseArea { anchors.fill: parent }
        Keys.onEscapePressed: d.chiudi()
        Column {
            id: col
            x: 18; y: 18
            width: parent.width - 36
            spacing: 10
            Keys.onEscapePressed: d.chiudi()
            Text {
                text: Core.tr(d.azione ? "ui.fm_azione_modifica" : "ui.fm_azione_nuova").toUpperCase()
                color: Core.c.accent
                font.family: Core.car(14, "titles"); font.pixelSize: Core.px(14, "titles"); font.hintingPreference: Core.nitido(14, "titles"); font.letterSpacing: Core.passo(14, "titles", "", 3); font.bold: true
            }
            CampoTesto {
                id: nome; width: parent.width; mono: false
                etichetta: Core.tr("ui.fm_azione_nome")
                enabled: !(d.azione && d.azione.builtin)
                onInvio: d.conferma_()
                input.Keys.onEscapePressed: d.chiudi()
            }
            Row {
                width: parent.width; spacing: 12
                CampoTesto {
                    id: modelli; width: (parent.width - 12) / 2
                    etichetta: Core.tr("ui.fm_azione_modelli"); aiuto: "*.pkg.tar.zst *.deb"
                    onInvio: d.conferma_()
                    input.Keys.onEscapePressed: d.chiudi()
                }
                CampoTesto {
                    id: mime; width: (parent.width - 12) / 2
                    etichetta: Core.tr("ui.fm_azione_mime"); aiuto: "image/* application/pdf"
                    enabled: !(d.azione && d.azione.builtin)
                    onInvio: d.conferma_()
                    input.Keys.onEscapePressed: d.chiudi()
                }
            }
            CampoTesto {
                id: comando; width: parent.width
                etichetta: Core.tr("ui.fm_azione_comando"); aiuto: Core.tr("ui.fm_azione_comando_aiuto")
                onInvio: d.conferma_()
                input.Keys.onEscapePressed: d.chiudi()
            }
            Flow {
                width: parent.width; spacing: 16
                Repeater {
                    model: [["root", "ui.fm_azione_root"], ["uscita", "ui.fm_azione_uscita"], ["multipli", "ui.fm_azione_multipli"],
                            ["cartelle", "ui.fm_azione_cartelle"], ["conferma", "ui.fm_azione_chiedi_conferma"]]
                    Text {
                        required property var modelData
                        visible: !(modelData[0] === "cartelle" && d.azione && d.azione.builtin)
                        text: (d[modelData[0]] ? "☑ " : "☐ ") + Core.tr(modelData[1])
                        color: Core.c.text; font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: d[parent.modelData[0]] = !d[parent.modelData[0]] }
                    }
                }
            }
            Text {
                visible: d.root
                width: parent.width; wrapMode: Text.Wrap
                text: Core.tr("ui.fm_azione_root_aiuto")
                color: Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }
            Row {
                anchors.right: parent.right
                spacing: 8
                Pulsante { testo: Core.tr("ui.annulla"); dimensione: 12; implicitHeight: Core.alto(32); onPremuto: d.chiudi() }
                Pulsante { testo: Core.tr("ui.fm_azione_salva"); dimensione: 12; implicitHeight: Core.alto(32); accento: true; onPremuto: d.conferma_() }
            }
        }
    }
}
