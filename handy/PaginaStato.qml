// Core:handy — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Stato: preparazione dell'ambiente, motore acceso o spento, webcam, che
// cosa vede ora (con l'anteprima) e come si usa.
import QtQuick

Flickable {
    BarraScorrimento {}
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

        Text {
            visible: Core.testiVecchi
            width: col.width; wrapMode: Text.WordWrap
            text: Core.avvisoTesti
            color: Core.c.maintenance
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        }

        // --- preparazione -------------------------------------------------------
        Titoletto { visible: !Core.pronto || Core.inPreparazione || Core.registroPreparazione !== ""; width: col.width; testo: "ui.hd_preparazione" }
        Text {
            visible: !Core.pronto
            width: col.width; wrapMode: Text.WordWrap
            text: Core.tr("ui.hd_preparazione_aiuto")
            color: Core.c.text
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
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
                BarraScorrimento {}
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
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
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
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        }
        // perché un gesto visto non fa l'azione: non in ascolto, gesto senza
        // azione (o spento), azione non riuscita
        Text {
            readonly property string g: pag.v.gesture || ""
            readonly property bool valido: g !== "" && g !== "None" && g !== "Open_Palm" && (pag.v.score || 0) >= Core.conf.gesti.soglia
            readonly property bool spento: !Core.conf.abilitati[g] || !Core.conf.azioni[g]
            readonly property string motivo: !pag.fresco ? ""
                : pag.v.action_error ? Core.tr("ui.hd_azione_errore", pag.v.action_failed, pag.v.action_error)
                : !valido ? ""
                : spento ? Core.tr("ui.hd_gesto_spento", Core.nomeGesto(g))
                : !pag.v.listening ? Core.tr("ui.hd_non_in_ascolto")
                : ""
            visible: motivo !== ""
            width: col.width; wrapMode: Text.WordWrap
            text: motivo
            color: Core.c.maintenance
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
        // registrazione per la diagnosi: i punti delle mani, non le immagini
        Row {
            visible: Core.acceso
            spacing: 10
            Pulsante {
                implicitHeight: Core.alto(28); dimensione: 11
                enabled: !Core.registrando
                testo: Core.tr(Core.registrando ? "ui.hd_registrando" : "ui.hd_registra")
                onPremuto: Core.registra(15)
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: Core.faseRegistra === ""
                text: Core.fileRegistrazione ? Core.tr("ui.hd_registrato", Core.fileRegistrazione) : Core.tr("ui.hd_registra_aiuto")
                color: Core.c.dim_text
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }
            // il conto alla rovescia, in grande
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: Core.faseRegistra !== ""
                text: Core.tr(Core.faseRegistra === "prepara" ? "ui.hd_registra_preparati" : "ui.hd_registra_resta", Core.contoRegistra)
                color: Core.faseRegistra === "registra" ? Core.c.accent : Core.c.text
                font.family: Core.car(18, "text"); font.pixelSize: Core.px(18, "text"); font.hintingPreference: Core.nitido(18, "text"); font.letterSpacing: Core.passo(18, "text")
            }
        }
        Text {
            visible: pag.fresco
            text: Core.tr("ui.hd_carico", pag.v.ms, pag.v.fps)
                  + (pag.v.read_failures ? "  ·  " + Core.tr("ui.hd_letture_fallite", pag.v.read_failures, pag.v.reopens) : "")
                  + (pag.v.tracking_resets ? "  ·  " + Core.tr("ui.hd_reset_tracciamento", pag.v.tracking_resets) : "")
            color: Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }

        // --- webcam e anteprima ------------------------------------------------------
        Titoletto { width: col.width; testo: "ui.hd_webcam" }
        Row {
            spacing: 10
            Tendina {
                width: 340; height: Core.alto(32)
                voci: Core.webcam.length ? Core.webcam : [{ id: String(Core.conf.gesti.camera), text: String(Core.conf.gesti.camera) }]
                valore: String(Core.conf.gesti.camera)
                vuoto: Core.tr("ui.hd_nessuna_webcam")
                onScelto: id => Core.imposta("gesti", "camera", id)
            }
            Pulsante { implicitHeight: Core.alto(32); dimensione: 11; testo: Core.tr("ui.hd_cerca_webcam"); onPremuto: Core.cercaWebcam() }
        }
        // perché manca o non si legge: permessi, telecamere MIPI, nessun nodo
        Repeater {
            model: Core.consigliWebcam
            Text {
                required property string modelData
                width: col.width; wrapMode: Text.WordWrap
                text: Core.tr("ui.hd_consiglio_" + modelData)
                color: modelData === "perm" || Core.webcam.length === 0 ? Core.c.maintenance : Core.c.dim_text
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }
        }
        // la webcam integrata accesa o spenta dal firmware: dipende dal modello
        Column {
            visible: !!Core.potenza.backend || !!Core.potenza.module
            width: col.width; spacing: 8
            Text {
                width: parent.width; wrapMode: Text.WordWrap
                text: Core.potenza.backend
                      ? Core.tr("ui.hd_power_stato", Core.potenza.model || Core.potenza.backend,
                                Core.tr(Core.potenza.on ? "ui.hd_power_on" : "ui.hd_power_off"))
                      : Core.tr("ui.hd_power_modulo")
                color: Core.potenza.on ? Core.c.text : Core.c.maintenance
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }
            Row {
                spacing: 10
                visible: !!Core.potenza.backend
                Pulsante {
                    implicitHeight: Core.alto(30); dimensione: 11
                    enabled: !!Core.potenza.writable
                    testo: Core.tr(Core.potenza.on ? "ui.hd_power_spegni" : "ui.hd_power_accendi")
                    onPremuto: Core.webcamIntegrata(!Core.potenza.on)
                }
                Interruttore {
                    anchors.verticalCenter: parent.verticalCenter
                    testo: Core.tr("ui.hd_power_avvio")
                    acceso: !!Core.conf.gesti.accendi_webcam
                    onCambiato: x => Core.imposta("gesti", "accendi_webcam", x)
                }
            }
            // senza permesso (o senza driver su MSI): la regola udev, una volta sola
            Row {
                spacing: 10
                visible: (!!Core.potenza.backend && !Core.potenza.writable) || !!Core.potenza.module
                Pulsante {
                    implicitHeight: Core.alto(30); dimensione: 11
                    testo: Core.tr("ui.hd_power_permesso")
                    onPremuto: Core.permessoWebcam()
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "sudo corewm-handy power rule"
                    color: Core.c.dim_text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
            }
            Text {
                visible: (!!Core.potenza.backend && !Core.potenza.writable) || !!Core.potenza.module
                width: parent.width; wrapMode: Text.WordWrap
                text: Core.tr("ui.hd_power_permesso_aiuto")
                color: Core.c.dim_text
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }
            Text {
                visible: Core.erroreWebcam !== ""
                width: parent.width; wrapMode: Text.WordWrap
                text: Core.tr("ui.hd_power_errore", Core.erroreWebcam)
                color: Core.c.maintenance
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }
        }
        Interruttore {
            testo: Core.tr("ui.hd_anteprima")
            acceso: !!Core.conf.gesti.anteprima
            onCambiato: x => Core.imposta("gesti", "anteprima", x)
        }
        Smussato {
            visible: Core.acceso && !!Core.conf.gesti.anteprima
            id: riquadro
            width: 412; height: 312
            riempimento: Core.c.surface; linea: pag.fresco && pag.v.listening ? Core.c.accent : Core.c.inactive_line; smusso: 6
            // due immagini alternate: si carica la nascosta e si mostra solo
            // quando è pronta, così l'anteprima non lampeggia tra un giro e l'altro
            property int mostrata: 0
            readonly property string sorgente: Core.acceso && Core.guarda ? "file://" + Core.fileAnteprima + "?" + Core.giroAnteprima : ""
            onSorgenteChanged: (mostrata === 0 ? img1 : img0).source = sorgente
            // il conto alla rovescia della registrazione anche sull'anteprima,
            // dove si guarda mentre si fanno i gesti
            Rectangle {
                z: 2
                visible: Core.faseRegistra !== ""
                anchors { top: parent.top; right: parent.right; margins: 12 }
                width: contoAnteprima.width + 16; height: contoAnteprima.height + 8
                color: Qt.rgba(0, 0, 0, 0.6)
                Text {
                    id: contoAnteprima
                    anchors.centerIn: parent
                    text: Core.faseRegistra === "prepara" ? Core.tr("ui.hd_registra_preparati", Core.contoRegistra)
                                                          : "● " + Core.contoRegistra + " s"
                    color: Core.faseRegistra === "registra" ? Core.c.accent : Core.c.text
                    font.family: Core.car(16, "text"); font.pixelSize: Core.px(16, "text"); font.hintingPreference: Core.nitido(16, "text"); font.letterSpacing: Core.passo(16, "text")
                }
            }
            Image {
                id: img0
                anchors { fill: parent; margins: 6 }
                fillMode: Image.PreserveAspectFit
                cache: false; asynchronous: true; smooth: false
                visible: riquadro.mostrata === 0
                onStatusChanged: if (status === Image.Ready) riquadro.mostrata = 0
            }
            Image {
                id: img1
                anchors { fill: parent; margins: 6 }
                fillMode: Image.PreserveAspectFit
                cache: false; asynchronous: true; smooth: false
                visible: riquadro.mostrata === 1
                onStatusChanged: if (status === Image.Ready) riquadro.mostrata = 1
            }
        }

        // --- come si usa -------------------------------------------------------------
        Titoletto { width: col.width; testo: "ui.hd_come" }
        Text {
            width: col.width; wrapMode: Text.WordWrap
            text: Core.tr("ui.hd_come_testo")
            color: Core.c.text
            lineHeight: 1.3
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        }
    }
}
