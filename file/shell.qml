//@ pragma NativeTextRendering
// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il file manager di Core:WM: un'app a sé (finestre normali, in tiling
// come le altre), con il motore in corewmctl fm-serve.
//   corewm-file [CARTELLA | HOST:CARTELLA]
//   corewm-file --connect [NOME]
//   corewm-file --open-with FILE [TIPO]
//   corewm-file --extract | --extract-here | --extract-to DIR | --compress FILE…
// Più finestre nello stesso processo: corewm-file, se Core:File è già
// avviato, gli chiede una finestra nuova (qs ipc call file open CARTELLA,
// qs ipc call file archive MODO PERCORSI CARTELLA) invece di avviarne un
// altro; il processo finisce con l'ultima finestra.
// Con l'opzione separate_process ogni finestra ha un processo suo.
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    // un aggiornamento dei pacchetti sostituisce questi file uno alla volta:
    // niente ricarica a metà (errori, e il lavoro aperto andrebbe perso); la
    // versione nuova vale dalla prossima apertura
    settings.watchFiles: false
    id: radice
    // finestre aperte: { n, cartella } o, per gli archivi, { n, archivi: { modo, percorsi, cartella } }
    property var finestre: {
        const m = Quickshell.env("COREWM_FILE_ARCHIVE_MODE") || ""
        if (m) return [{ n: 1, cartella: "", archivi: radice.leggiArchivi(m, Quickshell.env("COREWM_FILE_ARCHIVE_PATHS") || "", Quickshell.env("COREWM_FILE_ARCHIVE_DIR") || "") }]
        const a = Quickshell.env("COREWM_FILE_OPEN_WITH") || ""
        if (a) return [{ n: 1, cartella: "", app: { percorso: a, tipo: Quickshell.env("COREWM_FILE_OPEN_TYPE") || "" } }]
        return [{ n: 1, cartella: Quickshell.env("COREWM_FILE_DIR") || "", rete: Quickshell.env("COREWM_FILE_NETWORK") || "" }]
    }
    property int prossima: 2
    function leggiArchivi(modo, percorsi, cartella) {
        const m = ["estrai", "estrai-qui", "comprimi"].indexOf(modo) >= 0 ? modo
                : ({ extract: "estrai", "extract-here": "estrai-qui", "extract-to": "estrai", compress: "comprimi" })[modo] || "estrai"
        return { modo: m, percorsi: percorsi.split("\n").filter(x => x !== ""), cartella: cartella }
    }
    function apri(cartella, rete) {
        finestre = finestre.concat([{ n: prossima, cartella: cartella || "", rete: rete || "" }])
        prossima++
    }
    function apriArchivi(modo, percorsi, cartella) {
        finestre = finestre.concat([{ n: prossima, cartella: "", archivi: leggiArchivi(modo, percorsi, cartella) }])
        prossima++
    }
    function apriCon(percorso, tipo) {
        finestre = finestre.concat([{ n: prossima, cartella: "", app: { percorso: percorso, tipo: tipo } }])
        prossima++
    }
    function chiudi(n) {
        finestre = finestre.filter(f => f.n !== n)
        if (finestre.length === 0) Qt.quit()
    }

    IpcHandler {
        target: "file"
        // una finestra nuova nella cartella (vuoto: la home)
        function open(dir: string): void { radice.apri(dir) }
        // un volume di rete: il montaggio salvato con quel nome, "-" uno nuovo
        function network(name: string): void { radice.apri("", name || "-") }
        // con quale app aprire un file (core-open, per i tipi senza un'app)
        function openWith(path: string, mime: string): void { radice.apriCon(path, mime) }
        // archivi: modo extract | extract-here | extract-to | compress, i
        // percorsi uno per riga, la cartella di arrivo (vuota: accanto)
        function archive(mode: string, paths: string, dir: string): void { radice.apriArchivi(mode, paths, dir) }
    }

    Variants {
        model: radice.finestre
        FloatingWindow {
            id: finestra
            onDevicePixelRatioChanged: Core.griglia.finestra = devicePixelRatio
            required property var modelData
            title: "Core:File"
            color: Core.c.background
            implicitWidth: modelData.archivi || modelData.app ? 720 : 1180
            implicitHeight: modelData.archivi || modelData.app ? 620 : 740
            visible: true
            onVisibleChanged: if (!visible) radice.chiudi(modelData.n)
            Loader {
                anchors.fill: parent
                sourceComponent: finestra.modelData.archivi ? cArchivi : finestra.modelData.app ? cApp : cFile
                focus: true
            }
            Component {
                id: cFile
                Finestra {
                    iniziale: finestra.modelData.cartella
                    rete: finestra.modelData.rete || ""
                    onTitolo: t => finestra.title = t
                }
            }
            Component {
                id: cApp
                FinestraApp {
                    percorso: finestra.modelData.app.percorso
                    tipo: finestra.modelData.app.tipo
                    onTitolo: t => finestra.title = t
                    onChiudi: radice.chiudi(finestra.modelData.n)
                }
            }
            Component {
                id: cArchivi
                FinestraArchivi {
                    modo: finestra.modelData.archivi.modo
                    percorsi: finestra.modelData.archivi.percorsi
                    cartella: finestra.modelData.archivi.cartella
                    onTitolo: t => finestra.title = t
                    onChiudi: radice.chiudi(finestra.modelData.n)
                    onApriCartella: d => radice.apri(d)
                }
            }
        }
    }
}
