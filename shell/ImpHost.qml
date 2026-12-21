// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Host: l'inventario degli host, lo stesso di Monarch
// (InventarioHost.qml). Le modifiche vanno in hosts.local.toml; Elimina
// toglie gli host anche da hosts.toml (copia in hosts.toml.bak).
import QtQuick

Item {
    id: imp
    InventarioHost {
        id: inv
        anchors { fill: parent; margins: 4 }
        Component.onCompleted: imp.mostra()
    }
    // Esc chiude la conferma dell'inventario, non le Impostazioni
    Binding { target: Core; property: "modaleInventario"; value: !!inv.conferma }
    Component.onDestruction: Core.modaleInventario = false
    // Vai a… → un host: lo si sceglie appena c'è
    function mostra() {
        const n = Core.hostInventario
        if (!n || !Core.hosts.some(h => h.name === n)) return
        Core.hostInventario = ""
        inv.scegli(n)
    }
    Connections {
        target: Core
        function onHostInventarioChanged() { imp.mostra() }
        function onHostsChanged() { if (Core.hostInventario) imp.mostra() }
    }
}
