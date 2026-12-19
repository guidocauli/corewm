// Core:handy — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Stato: preparazione dell'ambiente, motore acceso o spento, webcam, che
// cosa vede ora (con l'anteprima) e come si usa.
import QtQuick

Flickable {
    id: pag
    clip: true
    contentHeight: col.height + 20
    boundsBehavior: Flickable.StopAtBounds
    Component.onCompleted: Core.guarda = true
    Component.onDestruction: Core.guarda = false
    readonly property var v: Core.vivo
    readonly property bool fresco: Core.acceso && v.time !== undefined && Date.now() / 1000 - v.time < 3

    Column {
        id: col
        width: pag.width
        spacing: 12

        // --- preparazione -------------------------------------------------------
        Titoletto { visible: !Core.pronto || Core.inPreparazione || Core.registroPreparazione !== ""; width: col.width; testo: "ui.hd_preparazione" }
        Text {
            visible: !Core.pronto
            width: col.width; wrapMode: Text.WordWrap
            text: Core.tr("ui.hd_preparazione_aiuto")
            color: Core.c.text
            font.family: Core.fontMono; font.pixelSize: 12
        }
        Row {
            visible: !Core.pronto || Core.inPreparazione
            spacing: 10
            Pulsante {
                accento: !Core.inPreparazione
                testo: Core.tr(Core.inPreparazione ? "ui.hd_preparo" : "ui.hd_prepara")
                onPremuto: Core.prepara()
            }
        }
        Smussato {
            visible: Core.registroPreparazione !== ""
            width: col.width; height: Math.min(180, reg.contentHeight + 20)
            riempimento: Core.c.surface; linea: Core.c.inactive_line; smusso: 6
            Flickable {
                id: fr
                anchors { fill: parent; margins: 10 }
                clip: true
                contentHeight: reg.contentHeight
                boundsBehavior: Flickable.StopAtBounds
                // sempre in fondo: l'ultima riga è quella che conta
                onContentHeightChanged: contentY = Math.max(0, contentHeight - height)
                Testo {
                    id: reg
                    width: fr.width
                    wrapMode: Text.WrapAnywhere
                    text: Core.registroPreparazione
                    color: Core.c.dim_text
                    font.family: Core.fontMono; font.pixelSize: 11
                }
            }
        }

        // --- motore -----------------------------------------------------------------
        Titoletto { width: col.width; testo: "ui.hd_motore" }
        Interruttore {
            testo: Core.tr(Core.acceso ? "ui.hd_motore_acceso" : "ui.hd_motore_spento")
            acceso: Core.acceso
            attivo: Core.pronto
            onCambiato: x => Core.accendi(x)
        }
        Text {
            width: col.width; wrapMode: Text.WordWrap
            visible: Core.acceso
            text: !pag.fresco ? Core.tr("ui.hd_avvio")
                : Core.tr("ui.hd_vede", pag.v.gesture ? Core.nomeGesto(pag.v.gesture === "None" ? "" : pag.v.gesture) || Core.tr("ui.hd_mano_incerta") : Core.tr("ui.hd_nessuna_mano"),
                          Math.round((pag.v.score || 0) * 100))
                  + (pag.v.listening ? "  ·  " + Core.tr("ui.hd_in_ascolto") : "")
                  + (pag.v.last_action ? "  ·  " + Core.tr("ui.hd_ultima", Core.nomeGesto(pag.v.last_action), pag.v.last_action_ago) : "")
            color: pag.fresco && pag.v.listening ? Core.c.accent : Core.c.text
            font.family: Core.fontMono; font.pixelSize: 12
        }
        Text {
            visible: pag.fresco
            text: Core.tr("ui.hd_carico", pag.v.ms, pag.v.fps)
            color: Core.c.dim_text
            font.family: Core.fontMono; font.pixelSize: 11
        }

        // --- webcam e anteprima ------------------------------------------------------
        Titoletto { width: col.width; testo: "ui.hd_webcam" }
        Row {
            spacing: 10
            Tendina {
                width: 340; height: 32
                voci: Core.webcam.length ? Core.webcam : [{ id: String(Core.conf.gesti.camera), text: String(Core.conf.gesti.camera) }]
                valore: String(Core.conf.gesti.camera)
                vuoto: Core.tr("ui.hd_nessuna_webcam")
                onScelto: id => Core.imposta("gesti", "camera", id)
            }
            Pulsante { implicitHeight: 32; dimensione: 11; testo: Core.tr("ui.hd_cerca_webcam"); onPremuto: Core.cercaWebcam() }
        }
        // perché manca o non si legge: permessi, telecamere MIPI, nessun nodo
        Repeater {
            model: Core.consigliWebcam
            Text {
                required property string modelData
                width: col.width; wrapMode: Text.WordWrap
                text: Core.tr("ui.hd_consiglio_" + modelData)
                color: modelData === "perm" || Core.webcam.length === 0 ? Core.c.maintenance : Core.c.dim_text
                font.family: Core.fontMono; font.pixelSize: 11
            }
        }
        Interruttore {
            testo: Core.tr("ui.hd_anteprima")
            acceso: !!Core.conf.gesti.anteprima
            onCambiato: x => Core.imposta("gesti", "anteprima", x)
        }
        Smussato {
            visible: Core.acceso && !!Core.conf.gesti.anteprima
            width: 340; height: 255
            riempimento: Core.c.surface; linea: pag.fresco && pag.v.listening ? Core.c.accent : Core.c.inactive_line; smusso: 6
            Image {
                anchors { fill: parent; margins: 6 }
                fillMode: Image.PreserveAspectFit
                cache: false
                asynchronous: true
                // ricaricata a ogni giro (il motore la riscrive)
                source: Core.acceso && Core.guarda ? "file://" + Core.fileAnteprima + "?" + Core.giroAnteprima : ""
            }
        }

        // --- come si usa -------------------------------------------------------------
        Titoletto { width: col.width; testo: "ui.hd_come" }
        Text {
            width: col.width; wrapMode: Text.WordWrap
            text: Core.tr("ui.hd_come_testo")
            color: Core.c.text
            lineHeight: 1.3
            font.family: Core.fontMono; font.pixelSize: 12
        }
    }
}
