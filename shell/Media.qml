// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Tasti multimediali (riproduci/pausa, successivo, precedente, stop) da ION:
// agiscono sul lettore MPRIS che suona, altrimenti sull'ultimo che ha suonato.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris

Item {
    id: media
    property var ultimo: null
    function lettore() {
        const l = Mpris.players.values
        const suona = l.find(p => p.isPlaying)
        if (suona) { ultimo = suona; return suona }
        if (ultimo && l.indexOf(ultimo) >= 0) return ultimo
        return l.length ? l[l.length - 1] : null
    }
    IpcHandler {
        target: "media"
        function playPause(): void { const p = media.lettore(); if (p && p.canTogglePlaying) p.togglePlaying() }
        function next(): void { const p = media.lettore(); if (p && p.canGoNext) p.next() }
        function previous(): void { const p = media.lettore(); if (p && p.canGoPrevious) p.previous() }
        function stop(): void { const p = media.lettore(); if (p && p.canControl) p.stop() }
    }
}
