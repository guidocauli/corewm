// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Finestra unica dei pannelli a comparsa, una per schermo: menu delle
// finestre e, sul monitor sotto il puntatore, anello, panoramica, elenco
// delle app, ricerca, sessione, errore SSH, istanza (Pannelli.qml). Ogni finestra della shell ha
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
    // i pannelli sono uno solo per tutti gli schermi: a pannelli chiusi
    // passano, già pronti, nella finestra del monitor sotto il puntatore
    readonly property bool ospita: Core.schermoPannelli === modelData
    function ospitali() { if (ospita) Core.scenaPannelli = sv.contentItem }
    onOspitaChanged: ospitali()
    Component.onCompleted: ospitali()
    readonly property bool aperto: menu.aperto || (sv.ospita && Core.pannelliAperti)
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

    // menu contestuale delle finestre: su ogni schermo, sopra il resto
    MenuFinestra { id: menu; schermo: sv.modelData; z: 10 }
}
