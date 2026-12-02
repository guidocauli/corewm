// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Alimentazione: azioni per inattività (attenuazione, blocco,
// riposo dei monitor, sospensione) con l'alimentatore e a batteria, livelli
// della batteria, coperchio. I tempi li conta ION ([alimentazione]).
import QtQuick
import Quickshell
import Quickshell.Io

Flickable {
    onContentYChanged: Core.segnaScorrimento()
    id: imp
    contentHeight: col.implicitHeight
    clip: true

    // { inattivo_s, inibito, attenuato, a_riposo, coperchio_chiuso, batteria: { percento, a_batteria } | null }
    property var stato: null

    Process {
        id: procStato
        command: [Core.ctl, "--json", "power"]
        stdout: StdioCollector {
            onStreamFinished: { try { imp.stato = JSON.parse(text) } catch (e) { imp.stato = null } }
        }
    }
    Timer {
        interval: 2000; running: Core.impostazioniAperte; repeat: true; triggeredOnStart: true
        onTriggered: { procStato.running = false; procStato.running = true }
    }

    readonly property var mai: ({ "0": "ui.blocco_mai" })
    readonly property var eredita: [{ id: "-1", testo: "ui.alim_eredita" }]
    readonly property var azioniSistema: [
        { id: "sospendi", testo: "ui.alim_sospendi" }, { id: "iberna", testo: "ui.alim_iberna" },
        { id: "ibrida", testo: "ui.alim_ibrida" }, { id: "spegni", testo: "ui.alim_spegni" }]
    readonly property var azioniCoperchio: [
        { id: "default", testo: "ui.alim_logind" }, { id: "nessuna", testo: "ui.alim_nessuna" },
        { id: "blocca", testo: "ui.alim_blocca" }, { id: "spegni_schermo", testo: "ui.alim_spegni_schermo" }].concat(azioniSistema)

    function minuti(s) {
        const m = Math.floor(s / 60)
        return m > 0 ? m + " min " + (s % 60) + " s" : s + " s"
    }

    Column {
        id: col
        width: parent.width
        spacing: 14

        // --- stato --------------------------------------------------------
        Titoletto { width: col.width; testo: "ui.alim_stato" }
        Text {
            width: col.width
            wrapMode: Text.WordWrap
            color: Core.c.testo
            font.family: Core.fontMono; font.pixelSize: 13
            text: {
                const s = imp.stato
                if (!s) return Core.tr("ui.alim_stato_assente")
                let r = []
                r.push(s.batteria ? Core.tr(s.batteria.a_batteria ? "ui.alim_batteria_scarica" : "ui.alim_batteria_carica", s.batteria.percento)
                                  : Core.tr("ui.alim_nessuna_batteria"))
                r.push(Core.tr("ui.alim_inattivo", imp.minuti(s.inattivo_s || 0)))
                if (s.inibito) r.push(Core.tr("ui.alim_inibito"))
                if (s.coperchio_chiuso) r.push(Core.tr("ui.alim_coperchio_chiuso"))
                return r.join("  ·  ")
            }
        }
        Row {
            spacing: 10
            Pulsante {
                testo: Core.tr("ui.alim_riposo_ora")
                onPremuto: Core.esegui(["dpms", "off"])
            }
            Pulsante {
                testo: Core.tr("ui.alim_blocca_ora")
                onPremuto: Core.blocca()
            }
        }

        // --- inattività ---------------------------------------------------
        Titoletto { width: col.width; testo: "ui.alim_inattivita" }
        Text {
            width: col.width
            wrapMode: Text.WordWrap
            color: Core.c.testoTenue
            font.family: Core.fontMono; font.pixelSize: 12
            text: Core.tr("ui.alim_inattivita_aiuto")
        }
        Cursore {
            width: col.width
            chiave: "alimentazione.attenua"; etichetta: "ui.alim_attenua"; aiuto: "ui.alim_attenua_aiuto"; predefinito: "9"
            minimo: 0; massimo: 240; passo: 1; unita: " min"; nomi: imp.mai
        }
        Cursore {
            width: col.width
            chiave: "blocco_dopo"; etichetta: "ui.opt_blocco_dopo"; aiuto: "ui.opt_blocco_dopo_aiuto"; predefinito: "10"
            minimo: 0; massimo: 240; passo: 1; unita: " min"; nomi: imp.mai
        }
        Cursore {
            width: col.width
            chiave: "alimentazione.spegni_schermo"; etichetta: "ui.alim_spegni_schermo_dopo"; aiuto: "ui.alim_spegni_schermo_aiuto"; predefinito: "15"
            minimo: 0; massimo: 240; passo: 1; unita: " min"; nomi: imp.mai
        }
        Cursore {
            width: col.width
            chiave: "alimentazione.sospendi"; etichetta: "ui.alim_sospendi_dopo"; aiuto: "ui.alim_sospendi_aiuto"; predefinito: "0"
            minimo: 0; massimo: 480; passo: 5; unita: " min"; nomi: imp.mai
        }
        Scelta {
            width: col.width
            chiave: "alimentazione.azione_inattivita"; etichetta: "ui.alim_azione_inattivita"; aiuto: "ui.alim_azione_inattivita_aiuto"
            predefinito: "sospendi"; valori: imp.azioniSistema
        }

        // --- a batteria ---------------------------------------------------
        Titoletto { width: col.width; testo: "ui.alim_a_batteria" }
        Cursore {
            width: col.width
            chiave: "alimentazione.attenua_batteria"; etichetta: "ui.alim_attenua"; predefinito: "-1"
            minimo: 0; massimo: 240; passo: 1; unita: " min"; nomi: imp.mai; speciali: imp.eredita
        }
        Cursore {
            width: col.width
            chiave: "alimentazione.spegni_schermo_batteria"; etichetta: "ui.alim_spegni_schermo_dopo"; predefinito: "5"
            minimo: 0; massimo: 240; passo: 1; unita: " min"; nomi: imp.mai; speciali: imp.eredita
        }
        Cursore {
            width: col.width
            chiave: "alimentazione.sospendi_batteria"; etichetta: "ui.alim_sospendi_dopo"; predefinito: "-1"
            minimo: 0; massimo: 480; passo: 5; unita: " min"; nomi: imp.mai; speciali: imp.eredita
        }

        // --- livelli della batteria ---------------------------------------
        Titoletto { width: col.width; testo: "ui.alim_livelli" }
        Cursore {
            width: col.width
            chiave: "alimentazione.batteria_bassa"; etichetta: "ui.alim_batteria_bassa"; aiuto: "ui.alim_batteria_bassa_aiuto"; predefinito: "10"
            minimo: 0; massimo: 50; passo: 1; unita: "%"; nomi: ({ "0": "ui.disattivo" })
        }
        Cursore {
            width: col.width
            chiave: "alimentazione.batteria_critica"; etichetta: "ui.alim_batteria_critica"; aiuto: "ui.alim_batteria_critica_aiuto"; predefinito: "5"
            minimo: 0; massimo: 30; passo: 1; unita: "%"; nomi: ({ "0": "ui.disattivo" })
        }
        Scelta {
            width: col.width
            chiave: "alimentazione.azione_critica"; etichetta: "ui.alim_azione_critica"
            predefinito: "sospendi"; valori: [{ id: "nessuna", testo: "ui.alim_nessuna" }].concat(imp.azioniSistema)
        }

        // --- coperchio ----------------------------------------------------
        Titoletto { width: col.width; testo: "ui.alim_coperchio" }
        Scelta {
            width: col.width
            chiave: "alimentazione.coperchio"; etichetta: "ui.alim_coperchio_batteria"; aiuto: "ui.alim_coperchio_aiuto"
            predefinito: "default"; valori: imp.azioniCoperchio
        }
        Scelta {
            width: col.width
            chiave: "alimentazione.coperchio_alimentato"; etichetta: "ui.alim_coperchio_alimentato"
            predefinito: "eredita"; valori: [{ id: "eredita", testo: "ui.alim_eredita" }].concat(imp.azioniCoperchio)
        }
        Item { width: 1; height: 10 }
    }
}
