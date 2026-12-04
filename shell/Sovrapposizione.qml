// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Finestra unica dei pannelli a comparsa, una per schermo: menu delle
// finestre e, sul monitor principale, anello, panoramica, elenco delle app,
// ricerca, sessione, errore SSH, istanza. Ogni finestra della shell ha
// il suo contesto grafico e il suo thread di disegno (decine di MB anche a
// 1×1): una sola superficie per tutti ne risparmia sette.
// Resta sempre sulla scena (1×1, trasparente, senza input né tastiera) e si
// apre ingrandendosi quando un pannello è aperto: niente superfici create e
// distrutte a ogni apertura.
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: sv
    required property var modelData
    screen: modelData
    visible: true
    // l'interfaccia (anello, elenco delle app, ricerca…) solo sul monitor
    // principale: quando cambia si ricrea sul nuovo, come prima le finestre
    readonly property bool principale: Core.schermoUI === modelData
    readonly property bool aperto: menu.aperto || (ui.item !== null && ui.item.aperto)
    anchors { top: true; left: true; bottom: sv.aperto; right: sv.aperto }
    implicitWidth: 1
    implicitHeight: 1
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: sv.aperto ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "corewm-sovrapposizione"
    mask: Region { width: sv.aperto ? sv.width : 0; height: sv.aperto ? sv.height : 0 }
    Binding { target: sv.contentItem; property: "visible"; value: sv.aperto }

    Loader {
        id: ui
        active: sv.principale
        sourceComponent: Item {
            // pannelli nell'ordine di sovrapposizione (l'ultimo sta sopra)
            readonly property bool aperto: anello.aperto || panoramica.aperto || lanciatore.aperto || ricerca.aperto
                                           || sessione.aperto || errore.aperto || istanza.aperto
            Anello { id: anello; schermo: sv.modelData }
            Panoramica { id: panoramica; schermo: sv.modelData }
            Lanciatore { id: lanciatore; schermo: sv.modelData }
            Ricerca { id: ricerca; schermo: sv.modelData }
            Sessione { id: sessione; schermo: sv.modelData }
            ErroreSsh { id: errore; schermo: sv.modelData }
            Istanza { id: istanza; schermo: sv.modelData }
        }
    }
    // menu contestuale delle finestre: su ogni schermo, sopra il resto
    MenuFinestra { id: menu; schermo: sv.modelData }
}
