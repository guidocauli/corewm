// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Tastiera a schermo (accessibilità, Mod+Alt+K): un livello in basso che non
// prende mai il fuoco; i tasti vanno a ION come tasti fisici (corewmctl
// a11y keys, codici evdev), quindi valgono per l'app con il fuoco, con la
// mappa di tastiera attiva e con le scorciatoie. I modificatori si
// agganciano al tasto dopo; due tocchi li bloccano.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

PanelWindow {
    id: ts
    anchors { bottom: true; left: true; right: true }
    implicitHeight: 300
    exclusionMode: ExclusionMode.Normal
    exclusiveZone: implicitHeight
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "corewm-osk"

    // etichette: la mappa italiana o quella inglese (le lettere sono uguali)
    readonly property bool it: String(Core.layoutAttivo ? Core.layoutAttivo.code : "").toLowerCase().startsWith("it")
    property var agganciati: ({})       // codice → 1 agganciato, 2 bloccato
    readonly property bool maiuscole: !!agganciati[42] || !!agganciati[54]

    // un processo per tutti i tasti
    Process {
        id: tasti
        command: [Core.ctl, "a11y", "keys"]
        stdinEnabled: true
        running: true
    }
    function manda(stato, codice) { if (tasti.running) tasti.write(stato + " " + codice + "\n") }

    function premi(k) {
        if (k.mod) {
            const s = agganciati[k.c] || 0
            const n = Object.assign({}, agganciati)
            if (s === 0) { n[k.c] = 1; manda("press", k.c) }
            else if (s === 1) n[k.c] = 2
            else { delete n[k.c]; manda("release", k.c) }
            agganciati = n
            return
        }
        manda("press", k.c)
        manda("release", k.c)
        // i modificatori agganciati (non bloccati) si liberano dopo il tasto
        const n = {}
        for (const c in agganciati) {
            if (agganciati[c] === 2) n[c] = 2
            else manda("release", c)
        }
        agganciati = n
    }
    // chiusa la tastiera nessun modificatore resta premuto
    Component.onDestruction: { for (const c in agganciati) manda("release", c) }

    // c: codice evdev; t: etichetta; s: con Shift; w: larghezza in unità
    readonly property var righe: [
        [{ c: 1, t: "Esc" }, { c: 2, t: "1", s: "!" }, { c: 3, t: "2", s: it ? "\"" : "@" }, { c: 4, t: "3", s: it ? "£" : "#" }, { c: 5, t: "4", s: "$" },
         { c: 6, t: "5", s: "%" }, { c: 7, t: "6", s: it ? "&" : "^" }, { c: 8, t: "7", s: it ? "/" : "&" }, { c: 9, t: "8", s: it ? "(" : "*" },
         { c: 10, t: "9", s: it ? ")" : "(" }, { c: 11, t: "0", s: it ? "=" : ")" }, { c: 12, t: it ? "'" : "-", s: it ? "?" : "_" },
         { c: 13, t: it ? "ì" : "=", s: it ? "^" : "+" }, { c: 14, t: "⌫", w: 1.6 }],
        [{ c: 15, t: "Tab", w: 1.4 }, { c: 16, t: "q" }, { c: 17, t: "w" }, { c: 18, t: "e" }, { c: 19, t: "r" }, { c: 20, t: "t" },
         { c: 21, t: "y" }, { c: 22, t: "u" }, { c: 23, t: "i" }, { c: 24, t: "o" }, { c: 25, t: "p" },
         { c: 26, t: it ? "è" : "[", s: it ? "é" : "{" }, { c: 27, t: it ? "+" : "]", s: it ? "*" : "}" }, { c: 43, t: it ? "ù" : "\\", s: it ? "§" : "|", w: 1.2 }],
        [{ c: 58, t: "Caps", w: 1.7 }, { c: 30, t: "a" }, { c: 31, t: "s" }, { c: 32, t: "d" }, { c: 33, t: "f" }, { c: 34, t: "g" },
         { c: 35, t: "h" }, { c: 36, t: "j" }, { c: 37, t: "k" }, { c: 38, t: "l" },
         { c: 39, t: it ? "ò" : ";", s: it ? "ç" : ":" }, { c: 40, t: it ? "à" : "'", s: it ? "°" : "\"" }, { c: 28, t: "↵", w: 1.9 }],
        [{ c: 42, t: "Shift", w: 2.2, mod: true }, { c: 44, t: "z" }, { c: 45, t: "x" }, { c: 46, t: "c" }, { c: 47, t: "v" }, { c: 48, t: "b" },
         { c: 49, t: "n" }, { c: 50, t: "m" }, { c: 51, t: ",", s: it ? ";" : "<" }, { c: 52, t: ".", s: it ? ":" : ">" },
         { c: 53, t: it ? "-" : "/", s: it ? "_" : "?" }, { c: 103, t: "↑" }, { c: 54, t: "Shift", w: 1.2, mod: true }],
        [{ c: 29, t: "Ctrl", w: 1.4, mod: true }, { c: 125, t: "Super", w: 1.4, mod: true }, { c: 56, t: "Alt", w: 1.3, mod: true },
         { c: 57, t: "", w: 5.6 }, { c: 100, t: "AltGr", w: 1.3, mod: true }, { c: 105, t: "←" }, { c: 108, t: "↓" }, { c: 106, t: "→" },
         { c: 0, t: "×", chiudi: true }]
    ]

    Rectangle {
        anchors.fill: parent
        color: Core.alfa(Core.c.background, 0.96)
        border.color: Core.c.accent
        Column {
            id: tastiera
            anchors.centerIn: parent
            spacing: 6
            readonly property real unita: Math.min(78, (ts.width - 40) / 15.4)
            Repeater {
                model: ts.righe
                Row {
                    id: riga
                    required property var modelData
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 6
                    Repeater {
                        model: riga.modelData
                        Rectangle {
                            id: tasto
                            required property var modelData
                            readonly property var k: modelData
                            readonly property int stato: k.mod ? (ts.agganciati[k.c] || 0) : 0
                            width: tastiera.unita * (k.w || 1) - 6
                            height: 48
                            radius: 4
                            color: area.pressed ? Core.c.accent : stato === 2 ? Core.c.accent : stato === 1 ? Core.alfa(Core.c.accent, 0.45) : Core.c.surface
                            border.color: area.containsMouse ? Core.c.accent : Core.c.inactive_line
                            Text {
                                anchors.centerIn: parent
                                text: tasto.k.chiudi ? "×" : ts.maiuscole ? (tasto.k.s || tasto.k.t.toUpperCase()) : tasto.k.t
                                color: area.pressed || tasto.stato === 2 ? Core.c.background : tasto.k.chiudi ? Core.c.critical : Core.c.text
                                font.family: Core.fontMono
                                font.pixelSize: tasto.k.t.length > 2 ? 14 : 20
                            }
                            Accessible.role: Accessible.Button
                            Accessible.name: tasto.k.t || "Space"
                            MouseArea {
                                id: area
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: tasto.k.chiudi ? (Core.tastieraSchermo = false) : ts.premi(tasto.k)
                            }
                        }
                    }
                }
            }
        }
    }
}
