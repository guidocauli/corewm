// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Finestre: disposizione e distanze, comportamento (dialoghi,
// barre del titolo, animazioni), sessione.
import QtQuick

Flickable {
    BarraScorrimento { fuori: 8 }
    onContentYChanged: Core.segnaScorrimento()
    contentHeight: col.implicitHeight
    clip: true
    Column {
        id: col
        width: parent.width
        spacing: 16
        Scheda {
            nome: "layout"
            Scelta {
                width: col.width
                chiave: "layout"; etichetta: "ui.opt_disposizione"; aiuto: "ui.opt_disposizione_aiuto"; predefinito: "columns"
                valori: [{ id: "columns", text: "ui.disposizione_colonne" }, { id: "stack", text: "ui.disposizione_pila" }]
            }
            Cursore {
                width: col.width
                chiave: "column_width"; etichetta: "ui.opt_larghezza"; aiuto: "ui.opt_larghezza_aiuto"; predefinito: "full"
                minimo: 0.2; massimo: 1; passo: 0.05; fattore: 100; unita: "%"
                speciali: [{ id: "full", text: "ui.larghezza_piena" }, { id: "auto", text: "ui.larghezza_auto" }]
            }
            Cursore {
                width: col.width
                chiave: "gap"; etichetta: "ui.opt_fessura"; aiuto: "ui.opt_fessura_aiuto"; predefinito: "theme"
                minimo: 0; massimo: 64; passo: 1; unita: " px"
                speciali: [{ id: "theme", text: "ui.fessura_tema" }]
            }
            Cursore {
                width: col.width
                chiave: "margin"; etichetta: "ui.opt_margine"; aiuto: "ui.opt_margine_aiuto"; predefinito: "0"
                minimo: 0; massimo: 200; passo: 2; unita: " px"
            }
        }
        Scheda {
            nome: "behavior"
            Scelta {
                width: col.width
                chiave: "dialogs"; etichetta: "ui.opt_dialoghi"; aiuto: "ui.opt_dialoghi_aiuto"; predefinito: "attached"
                valori: [{ id: "attached", text: "ui.dialoghi_agganciati" }, { id: "free", text: "ui.dialoghi_liberi" }]
            }
            Scelta {
                width: col.width
                chiave: "decorations"; etichetta: "ui.opt_decorazioni"; aiuto: "ui.opt_decorazioni_aiuto"; predefinito: "auto"
                valori: [{ id: "auto", text: "ui.decorazioni_auto" }, { id: "next", text: "ui.decorazioni_next" }]
            }
            Scelta {
                width: col.width
                chiave: "animations"; etichetta: "ui.opt_animazioni"; aiuto: "ui.opt_animazioni_aiuto"; predefinito: "normal"
                valori: [{ id: "off", text: "ui.anim_spente" }, { id: "fast", text: "ui.anim_veloci" },
                         { id: "normal", text: "ui.anim_normali" }, { id: "slow", text: "ui.anim_lente" }]
            }
        }
        Scheda {
            nome: "session"
            Scelta {
                width: col.width
                chiave: "services.session"; etichetta: "ui.opt_sessione"; aiuto: "ui.opt_sessione_aiuto"; predefinito: "off"
                valori: [{ id: "restore", text: "ui.opt_sessione_ripristina" }, { id: "off", text: "ui.disattivo" }]
            }
            Scelta {
                width: col.width
                chiave: "services.detachable_terminals"; etichetta: "ui.opt_pty"; aiuto: "ui.opt_pty_aiuto"; predefinito: "on"
                valori: [{ id: "on", text: "ui.opt_pty_personali" }, { id: "server", text: "ui.opt_pty_server" }, { id: "off", text: "ui.disattivo" }]
            }
        }
        Item { width: 1; height: 10 }
    }
}
