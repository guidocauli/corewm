// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Area che reagisce a un drag and drop soffermato sopra (file, testo da
// qualunque app): dopo `attesa` ms emette soffermato(), per portare in primo
// piano la finestra di un task o andare a uno spazio di lavoro e lasciare lì
// quello che si trascina. Il rilascio qui non si accetta: l'app di origine non
// deve credere che il contenuto sia stato spostato (e cancellarlo).
import QtQuick

DropArea {
    id: area
    property int attesa: 600
    signal soffermato()
    readonly property bool sopra: containsDrag
    onEntered: attendi.restart()
    onExited: attendi.stop()
    onDropped: d => { attendi.stop(); d.accepted = false }
    Timer { id: attendi; interval: area.attesa; onTriggered: area.soffermato() }
}
