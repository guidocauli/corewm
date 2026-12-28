// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// I pannelli a comparsa, uno solo per tutti gli schermi: stanno nella
// finestra (Sovrapposizione.qml) del monitor sotto il puntatore e ci si
// spostano da chiusi, senza ricrearsi.
import QtQuick

Item {
    id: pannelli
    readonly property var schermo: Core.schermoPannelli
    parent: Core.scenaPannelli
    // nell'ordine di sovrapposizione (l'ultimo sta sopra)
    readonly property bool aperto: anello.aperto || panoramica.aperto || lanciatore.aperto || ricerca.aperto
                                   || sessione.aperto || errore.aperto || istanza.aperto
    Binding { target: Core; property: "pannelliAperti"; value: pannelli.aperto }
    Anello { id: anello; schermo: pannelli.schermo }
    Panoramica { id: panoramica; schermo: pannelli.schermo }
    Lanciatore { id: lanciatore; schermo: pannelli.schermo }
    Ricerca { id: ricerca; schermo: pannelli.schermo }
    Sessione { id: sessione; schermo: pannelli.schermo }
    ErroreSsh { id: errore; schermo: pannelli.schermo }
    Istanza { id: istanza; schermo: pannelli.schermo }
}
