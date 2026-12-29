// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Una scheda di una pagina delle Impostazioni: si vede quando è quella scelta
// (Core.scheda). Le voci restano nella stessa pagina: passando da una scheda
// all'altra i campi non si perdono.
import QtQuick

Column {
    property string nome: ""
    visible: Core.scheda === nome
    width: parent ? parent.width : 0
    spacing: parent && parent.spacing !== undefined ? parent.spacing : 14
}
