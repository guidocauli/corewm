// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Alimentazione: azioni per inattività (attenuazione, blocco,
// riposo dei monitor, sospensione) con l'alimentatore e a batteria, livelli
// della batteria, coperchio. I tempi li conta ION ([alimentazione]).
import QtQuick
import Quickshell
import Quickshell.Io

Flickable {
    BarraScorrimento { fuori: 8 }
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
    readonly property var eredita: [{ id: "-1", text: "ui.alim_eredita" }]
    readonly property var azioniSistema: [
        { id: "suspend", text: "ui.alim_sospendi" }, { id: "hibernate", text: "ui.alim_iberna" },
        { id: "hybrid_sleep", text: "ui.alim_ibrida" }, { id: "poweroff", text: "ui.alim_spegni" }]
    readonly property var azioniCoperchio: [
        { id: "default", text: "ui.alim_logind" }, { id: "none", text: "ui.alim_nessuna" },
        { id: "lock", text: "ui.alim_blocca" }, { id: "screen_off", text: "ui.alim_spegni_schermo" }].concat(azioniSistema)

    function minuti(s) {
        const m = Math.floor(s / 60)
        return m > 0 ? m + " min " + (s % 60) + " s" : s + " s"
    }

    Column {
        id: col
        width: parent.width
        spacing: 14

        Scheda {
            nome: "idle"
            // --- stato --------------------------------------------------------
            Titoletto { width: col.width; testo: "ui.alim_stato" }
            Text {
                width: col.width
                wrapMode: Text.WordWrap
                color: Core.c.text
                font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
                text: {
                    const s = imp.stato
                    if (!s) return Core.tr("ui.alim_stato_assente")
                    let r = []
                    r.push(s.battery ? Core.tr(s.battery.on_battery ? "ui.alim_batteria_scarica" : "ui.alim_batteria_carica", s.battery.percent)
                                      : Core.tr("ui.alim_nessuna_batteria"))
                    r.push(Core.tr("ui.alim_inattivo", imp.minuti(s.idle_s || 0)))
                    if (s.inhibited) r.push(Core.tr("ui.alim_inibito"))
                    if (s.lid_closed) r.push(Core.tr("ui.alim_coperchio_chiuso"))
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
                color: Core.c.dim_text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                text: Core.tr("ui.alim_inattivita_aiuto")
            }
            Cursore {
                width: col.width
                chiave: "power.dim"; etichetta: "ui.alim_attenua"; aiuto: "ui.alim_attenua_aiuto"; predefinito: "9"
                minimo: 0; massimo: 240; passo: 1; unita: " min"; nomi: imp.mai
            }
            Cursore {
                width: col.width
                chiave: "lock_after"; etichetta: "ui.opt_blocco_dopo"; aiuto: "ui.opt_blocco_dopo_aiuto"; predefinito: "10"
                minimo: 0; massimo: 240; passo: 1; unita: " min"; nomi: imp.mai
            }
            CampoConfig { width: col.width; chiave: "lock"; vuotoAmmesso: false; etichetta: Core.tr("ui.opt_blocco"); aiuto: Core.tr("ui.opt_blocco_aiuto") }
            Cursore {
                width: col.width
                chiave: "power.screen_off"; etichetta: "ui.alim_spegni_schermo_dopo"; aiuto: "ui.alim_spegni_schermo_aiuto"; predefinito: "15"
                minimo: 0; massimo: 240; passo: 1; unita: " min"; nomi: imp.mai
            }
            Cursore {
                width: col.width
                chiave: "power.suspend"; etichetta: "ui.alim_sospendi_dopo"; aiuto: "ui.alim_sospendi_aiuto"; predefinito: "0"
                minimo: 0; massimo: 480; passo: 5; unita: " min"; nomi: imp.mai
            }
            Scelta {
                width: col.width
                chiave: "power.idle_action"; etichetta: "ui.alim_azione_inattivita"; aiuto: "ui.alim_azione_inattivita_aiuto"
                predefinito: "suspend"; valori: imp.azioniSistema
            }

        }
        Scheda {
            nome: "battery"
            // --- a batteria ---------------------------------------------------
            Titoletto { width: col.width; testo: "ui.alim_a_batteria" }
            Cursore {
                width: col.width
                chiave: "power.dim_battery"; etichetta: "ui.alim_attenua"; predefinito: "-1"
                minimo: 0; massimo: 240; passo: 1; unita: " min"; nomi: imp.mai; speciali: imp.eredita
            }
            Cursore {
                width: col.width
                chiave: "power.screen_off_battery"; etichetta: "ui.alim_spegni_schermo_dopo"; predefinito: "5"
                minimo: 0; massimo: 240; passo: 1; unita: " min"; nomi: imp.mai; speciali: imp.eredita
            }
            Cursore {
                width: col.width
                chiave: "power.suspend_battery"; etichetta: "ui.alim_sospendi_dopo"; predefinito: "-1"
                minimo: 0; massimo: 480; passo: 5; unita: " min"; nomi: imp.mai; speciali: imp.eredita
            }

            // --- livelli della batteria ---------------------------------------
            Titoletto { width: col.width; testo: "ui.alim_livelli" }
            Cursore {
                width: col.width
                chiave: "power.battery_low"; etichetta: "ui.alim_batteria_bassa"; aiuto: "ui.alim_batteria_bassa_aiuto"; predefinito: "10"
                minimo: 0; massimo: 50; passo: 1; unita: "%"; nomi: ({ "0": "ui.disattivo" })
            }
            Cursore {
                width: col.width
                chiave: "power.battery_critical"; etichetta: "ui.alim_batteria_critica"; aiuto: "ui.alim_batteria_critica_aiuto"; predefinito: "5"
                minimo: 0; massimo: 30; passo: 1; unita: "%"; nomi: ({ "0": "ui.disattivo" })
            }
            Scelta {
                width: col.width
                chiave: "power.critical_action"; etichetta: "ui.alim_azione_critica"
                predefinito: "suspend"; valori: [{ id: "none", text: "ui.alim_nessuna" }].concat(imp.azioniSistema)
            }

        }
        Scheda {
            nome: "lid"
            // --- coperchio ----------------------------------------------------
            Scelta {
                width: col.width
                chiave: "power.lid"; etichetta: "ui.alim_coperchio_batteria"; aiuto: "ui.alim_coperchio_aiuto"
                predefinito: "default"; valori: imp.azioniCoperchio
            }
            Scelta {
                width: col.width
                chiave: "power.lid_ac"; etichetta: "ui.alim_coperchio_alimentato"
                predefinito: "inherit"; valori: [{ id: "inherit", text: "ui.alim_eredita" }].concat(imp.azioniCoperchio)
            }
        }
        Item { width: 1; height: 10 }
    }
}
