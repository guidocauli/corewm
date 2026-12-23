// Core:handy — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Regolazioni: tempi dell'attivazione e dei gesti, sicurezza del
// riconoscimento, fotogrammi al secondo (CPU e batteria), avvisi.
import QtQuick

Flickable {
    BarraScorrimento {}
    id: pag
    clip: true
    contentHeight: col.height + 20
    boundsBehavior: Flickable.StopAtBounds
    readonly property var g: Core.conf.gesti

    Column {
        id: col
        width: Math.min(pag.width, 640)
        spacing: 14

        Titoletto { width: col.width; testo: "ui.hd_reg_tempi" }
        Interruttore {
            testo: Core.tr("ui.hd_reg_liberi")
            acceso: !!pag.g.movimenti_liberi
            onCambiato: v => Core.imposta("gesti", "movimenti_liberi", v)
        }
        Text {
            width: col.width; wrapMode: Text.WordWrap
            text: Core.tr("ui.hd_reg_liberi_aiuto")
            color: Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
        Interruttore {
            testo: Core.tr("ui.hd_reg_sempre")
            acceso: !!pag.g.sempre_in_ascolto
            onCambiato: v => Core.imposta("gesti", "sempre_in_ascolto", v)
        }
        Text {
            width: col.width; wrapMode: Text.WordWrap
            text: Core.tr("ui.hd_reg_sempre_aiuto")
            color: Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
        Regolatore {
            width: col.width; etichetta: Core.tr("ui.hd_reg_attivazione")
            valore: pag.g.attivazione; minimo: 0.2; massimo: 2.0; passo: 0.05; decimali: 2; unita: " s"
            onCambiato: v => Core.imposta("gesti", "attivazione", v)
        }
        Regolatore {
            width: col.width; etichetta: Core.tr("ui.hd_reg_ascolto")
            valore: pag.g.ascolto; minimo: 1; massimo: 10; passo: 0.5; decimali: 1; unita: " s"
            onCambiato: v => Core.imposta("gesti", "ascolto", v)
        }
        Regolatore {
            width: col.width; etichetta: Core.tr("ui.hd_reg_tenuta")
            valore: pag.g.tenuta; minimo: 0.1; massimo: 1.5; passo: 0.05; decimali: 2; unita: " s"
            onCambiato: v => Core.imposta("gesti", "tenuta", v)
        }
        Regolatore {
            width: col.width; etichetta: Core.tr("ui.hd_reg_ripeti")
            valore: pag.g.ripeti; minimo: 0.2; massimo: 2.0; passo: 0.05; decimali: 2; unita: " s"
            onCambiato: v => Core.imposta("gesti", "ripeti", v)
        }

        Titoletto { width: col.width; testo: "ui.hd_reg_riconoscimento" }
        Interruttore {
            testo: Core.tr("ui.hd_reg_mano_vicina")
            acceso: !!pag.g.mano_vicina
            onCambiato: v => Core.imposta("gesti", "mano_vicina", v)
        }
        Text {
            width: col.width; wrapMode: Text.WordWrap
            text: Core.tr("ui.hd_reg_mano_vicina_aiuto")
            color: Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
        Regolatore {
            width: col.width; etichetta: Core.tr("ui.hd_reg_soglia")
            valore: pag.g.soglia; minimo: 0.3; massimo: 0.95; passo: 0.05; decimali: 0; fattore: 100; unita: " %"
            onCambiato: v => Core.imposta("gesti", "soglia", v)
        }
        Text {
            width: col.width; wrapMode: Text.WordWrap
            text: Core.tr("ui.hd_reg_soglia_aiuto")
            color: Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
        Regolatore {
            width: col.width; etichetta: Core.tr("ui.hd_reg_fps")
            valore: pag.g.fps; minimo: 5; massimo: 30; passo: 1; unita: " fps"
            onCambiato: v => Core.imposta("gesti", "fps", v)
        }
        Regolatore {
            width: col.width; etichetta: Core.tr("ui.hd_reg_fps_riposo")
            valore: pag.g.fps_riposo; minimo: 1; massimo: 15; passo: 1; unita: " fps"
            onCambiato: v => Core.imposta("gesti", "fps_riposo", v)
        }
        Text {
            width: col.width; wrapMode: Text.WordWrap
            text: Core.tr("ui.hd_reg_fps_aiuto")
            color: Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }

        Titoletto { width: col.width; testo: "ui.hd_reg_avvisi" }
        Interruttore {
            testo: Core.tr("ui.hd_reg_avvisi_testo")
            acceso: !!pag.g.avvisi
            onCambiato: v => Core.imposta("gesti", "avvisi", v)
        }
        Titoletto { width: col.width; testo: "ui.hd_tray_titolo" }
        Interruttore {
            testo: Core.tr("ui.hd_tray_icona")
            acceso: Core.trayAvvio
            onCambiato: v => Core.impostaTray(v)
        }
        Text {
            width: col.width; wrapMode: Text.WordWrap
            text: Core.tr("ui.hd_tray_icona_aiuto")
            color: Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
        Item { width: 1; height: 6 }
        Pulsante { dimensione: 11; testo: Core.tr("ui.hd_ripristina"); onPremuto: Core.ripristina() }
    }
}
