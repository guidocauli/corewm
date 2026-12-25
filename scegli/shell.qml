//@ pragma NativeTextRendering
// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il selettore di file di Core:WM in una finestra sua: lo usano
// corewm-scegli (script e programmi) e il portale dei file (corewmctl
// portal), così anche le altre app della sessione scelgono file e cartelle
// con il selettore comune. Le richieste arrivano dall'ambiente:
//   COREWM_SCEGLI_MODO      file, cartella, salva
//   COREWM_SCEGLI_TITOLO, COREWM_SCEGLI_CARTELLA, COREWM_SCEGLI_NOME
//   COREWM_SCEGLI_MULTIPLI  1 per più file
//   COREWM_SCEGLI_TIPI      JSON: [{ "nome": "Immagini", "modelli": ["*.png"] }]
//   COREWM_SCEGLI_USCITA    il file dove scrivere i percorsi scelti (JSON)
// Annullare chiude senza scrivere niente.
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    // un aggiornamento dei pacchetti sostituisce questi file uno alla volta:
    // niente ricarica a metà (errori, e il lavoro aperto andrebbe perso); la
    // versione nuova vale dalla prossima apertura
    settings.watchFiles: false
    id: radice
    readonly property string modo: Quickshell.env("COREWM_SCEGLI_MODO") || "file"
    readonly property string uscita: Quickshell.env("COREWM_SCEGLI_USCITA") || ""
    property bool fatto: false

    FileView {
        id: risultato
        path: radice.uscita
        printErrors: false
        blockWrites: true
    }
    function scrivi(l) {
        if (fatto) return
        fatto = true
        if (uscita) risultato.setText(JSON.stringify(l) + "\n")
        Qt.quit()
    }

    FloatingWindow {
        id: finestra
        onDevicePixelRatioChanged: Core.griglia.finestra = devicePixelRatio
        title: Quickshell.env("COREWM_SCEGLI_TITOLO") || Core.tr(radice.modo === "cartella" ? "ui.file_scegli_cartella" : radice.modo === "salva" ? "ui.file_salva" : "ui.file_scegli")
        color: Core.c.background
        implicitWidth: 900
        implicitHeight: 600
        // una misura massima: ION lo apre fluttuante, al centro, come un dialogo
        minimumSize: Qt.size(520, 380)
        maximumSize: Qt.size(1280, 900)
        visible: true
        onVisibleChanged: if (!visible) Qt.quit()
        SceltaFile {
            id: scelta
            incorporato: true
            multipli: Quickshell.env("COREWM_SCEGLI_MULTIPLI") === "1"
            tipi: { try { return JSON.parse(Quickshell.env("COREWM_SCEGLI_TIPI") || "[]") } catch (e) { return [] } }
            onAnnullato: Qt.quit()
            Component.onCompleted: {
                const da = Quickshell.env("COREWM_SCEGLI_CARTELLA") || ""
                const espandi = l => (Array.isArray(l) ? l : [l]).map(p => scelta.espandi(p))
                const fine = l => radice.scrivi(espandi(l))
                if (radice.modo === "cartella") apriCartella(da, finestra.title, fine)
                else if (radice.modo === "salva") apriSalva(da, Quickshell.env("COREWM_SCEGLI_NOME") || "", finestra.title, fine)
                else apri(da, finestra.title, fine)
            }
        }
    }
}
