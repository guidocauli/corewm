// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Host → Controllo: ogni quanto si prova se gli host rispondono.
import QtQuick

Column {
    id: col
    spacing: 14
    Cursore {
        width: col.width
        chiave: "services.host_check"; etichetta: "ui.opt_host_controllo"; aiuto: "ui.opt_host_controllo_aiuto"; predefinito: "60"
        minimo: 0; massimo: 600; passo: 15; unita: " s"
        nomi: ({ "0": "ui.disattivo" })
    }
}
