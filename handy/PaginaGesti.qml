// Core:handy — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Gesti: per ognuno una casella (usato o no), l'azione da un elenco (o un
// comando) e, se ha senso, la ripetizione tenendo il gesto.
import QtQuick

Flickable {
    BarraScorrimento {}
    id: pag
    clip: true
    contentHeight: col.height + 20
    boundsBehavior: Flickable.StopAtBounds

    Column {
        id: col
        width: pag.width
        spacing: 10

        Titoletto { width: col.width; testo: "ui.hd_sez_gesti" }
        Text {
            visible: Core.testiVecchi
            width: col.width; wrapMode: Text.WordWrap
            text: Core.avvisoTesti
            color: Core.c.maintenance
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        }
        Text {
            width: col.width; wrapMode: Text.WordWrap
            text: Core.tr("ui.hd_gesti_aiuto")
            color: Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
        // l'attivazione: sempre la mano aperta, ferma
        Item {
            width: col.width; height: Core.alto(34)
            Casella { anchors.verticalCenter: parent.verticalCenter; scelta: true; attivo: false }
            Text {
                x: 30; width: 220; anchors.verticalCenter: parent.verticalCenter
                text: Core.tr("ui.hd_g_palmo")
                color: Core.c.text
                font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
            }
            Text {
                x: 260; anchors.verticalCenter: parent.verticalCenter
                width: parent.width - x; elide: Text.ElideRight
                text: Core.tr("ui.hd_attivazione_fissa")
                color: Core.c.dim_text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
        }
        Repeater {
            model: Core.gesti
            Item {
                id: riga
                required property var modelData
                readonly property string gid: modelData.id
                readonly property bool usato: !!Core.conf.abilitati[gid]
                readonly property string azione: Core.conf.azioni[gid] || ""
                // «Comando…» scelto e non ancora scritto: il campo resta
                property bool comandoScelto: false
                readonly property string tipo: comandoScelto ? "custom" : Core.tipoAzione(azione)
                width: col.width
                height: 34 + (tipo === "custom" ? 72 : 0)
                Casella {
                    y: 5
                    scelta: riga.usato
                    onCambiata: x => Core.imposta("abilitati", riga.gid, x)
                }
                Text {
                    x: 30; y: 8; width: 220
                    elide: Text.ElideRight
                    text: Core.tr(riga.modelData.key)
                    color: riga.usato ? Core.c.text : Core.c.dim_text
                    font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                }
                Tendina {
                    x: 260; y: 0
                    width: Math.min(300, riga.width - 260 - 190); height: Core.alto(32)
                    opacity: riga.usato ? 1 : 0.5
                    voci: Core.azioni.map(a => ({ id: a.id, text: Core.tr(a.key) }))
                    valore: riga.tipo
                    vuoto: Core.tr("ui.hd_nessuna_azione")
                    onScelto: id => {
                        riga.comandoScelto = id === "custom"
                        if (id !== "custom") Core.imposta("azioni", riga.gid, id)
                        else if (Core.tipoAzione(riga.azione) !== "custom") Core.imposta("azioni", riga.gid, "")
                    }
                }
                Casella {
                    x: Math.min(300, riga.width - 260 - 190) + 276; y: 5
                    visible: riga.modelData.ripetibile
                    attivo: riga.usato
                    testo: Core.tr("ui.hd_ripeti")
                    scelta: Core.ripetibile(riga.gid)
                    onCambiata: x => Core.impostaRipetibile(riga.gid, x)
                }
                CampoTesto {
                    visible: riga.tipo === "custom"
                    x: 260; y: 38
                    width: riga.width - 260
                    aiuto: Core.tr("ui.hd_comando_aiuto")
                    testo: riga.azione
                    onModificato: if (testo !== riga.azione) Core.imposta("azioni", riga.gid, testo)
                }
            }
        }
        Item { width: 1; height: 6 }
        Pulsante { dimensione: 11; testo: Core.tr("ui.hd_ripristina"); onPremuto: Core.ripristina() }
    }
}
