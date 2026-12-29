// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Accessibilità (corewmctl a11y, [accessibility]): lente,
// filtri colore, cursore, testo delle app, scala dell'interfaccia, alto
// contrasto, animazioni; tasti permanenti, lenti e antirimbalzo, tastiera
// a schermo; avviso visivo, lettore dello schermo (Orca).
import QtQuick
import Quickshell
import Quickshell.Io

Flickable {
    BarraScorrimento { fuori: 8 }
    onContentYChanged: Core.segnaScorrimento()
    id: imp
    contentHeight: col.implicitHeight
    clip: true

    readonly property bool visibile: Core.impostazioniAperte && Core.sezione === "accessibility"
    readonly property var a: Core.a11y
    property var stato: null
    property string errore: ""

    component Nota: Text { color: Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text"); wrapMode: Text.WordWrap }
    component Riga: Text { color: Core.c.text; font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text"); elide: Text.ElideRight }
    // una riga: etichetta a sinistra, controllo a destra
    component Voce: Item {
        id: v
        property string etichetta: ""
        property string aiuto: ""
        default property alias contenuto: posto.data
        width: col.width
        height: Math.max(posto.childrenRect.height, testi.implicitHeight) + 6
        Column {
            id: testi
            anchors { left: parent.left; right: posto.left; rightMargin: 16; verticalCenter: parent.verticalCenter }
            spacing: 2
            Riga { width: parent.width; text: v.etichetta }
            Nota { width: parent.width; visible: v.aiuto !== ""; text: v.aiuto }
        }
        Item {
            id: posto
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            width: childrenRect.width; height: childrenRect.height
        }
    }
    component Interruttore: Pulsante {
        property bool acceso: false
        implicitHeight: Core.alto(30); dimensione: 12
        accento: acceso; contorno: !acceso
        testo: Core.tr(acceso ? "ui.ac_acceso" : "ui.ac_spento")
    }

    Process {
        id: procStato
        command: [Core.ctl, "--json", "a11y", "status"]
        stdout: StdioCollector { onStreamFinished: { try { imp.stato = JSON.parse(text).state } catch (e) {} } }
    }
    function aggiorna() { procStato.running = false; procStato.running = true }
    onVisibileChanged: if (visibile) aggiorna()
    Component.onCompleted: if (visibile) aggiorna()

    // le scritture vanno in fila: ognuna rilegge la configurazione e la porta alle app
    property var coda: []
    Process {
        id: procSet
        stderr: StdioCollector { onStreamFinished: if (text.trim()) imp.errore = text.trim().replace(/^corewmctl:\s*/, "") }
        onExited: { if (imp.coda.length) tProssimo.start(); else imp.aggiorna() }
    }
    Timer { id: tProssimo; interval: 1; onTriggered: imp.avvia() }
    function avvia() {
        if (procSet.running || !coda.length) return
        const c = coda[0]
        coda = coda.slice(1)
        procSet.command = [Core.ctl, "--json", "a11y"].concat(c)
        procSet.running = true
    }
    function imposta(chiave, valore) {
        errore = ""
        coda = coda.concat([["set", chiave].concat(valore === "" ? [] : [String(valore)])])
        avvia()
    }
    function comando(argv) { coda = coda.concat([argv]); avvia() }
    function vale(k, d) { return a[k] !== undefined && a[k] !== "" ? a[k] : d }

    Column {
        id: col
        width: imp.width
        spacing: 12

        Scheda {
            nome: "vision"
            // --- vista ---
            Voce {
                etichetta: Core.tr("ui.ac_lente")
                aiuto: Core.tr("ui.ac_lente_aiuto")
                Row {
                    spacing: 6
                    Pulsante { implicitHeight: Core.alto(30); dimensione: 13; contorno: true; visible: imp.vale("magnifier", "true") === "true"; testo: "−"; onPremuto: imp.comando(["zoom", "out"]) }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: imp.vale("magnifier", "true") === "true"
                        width: 60; horizontalAlignment: Text.AlignHCenter
                        text: Math.round((imp.stato ? imp.stato.zoom : 1) * 100) + "%"
                        color: Core.c.accent; font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
                    }
                    Pulsante { implicitHeight: Core.alto(30); dimensione: 13; contorno: true; visible: imp.vale("magnifier", "true") === "true"; testo: "+"; onPremuto: imp.comando(["zoom", "in"]) }
                    Pulsante { implicitHeight: Core.alto(30); dimensione: 11; contorno: true; visible: imp.vale("magnifier", "true") === "true"; testo: Core.tr("ui.ac_reimposta"); onPremuto: imp.comando(["zoom", "reset"]) }
                    Interruttore { acceso: imp.vale("magnifier", "true") === "true"; onPremuto: imp.imposta("magnifier", acceso ? "false" : "true") }
                }
            }
            Voce {
                etichetta: Core.tr("ui.ac_passo")
                visible: imp.vale("magnifier", "true") === "true"
                Tendina {
                    width: 140
                    voci: [["0.1", "10%"], ["0.25", "25%"], ["0.5", "50%"], ["1", "100%"]].map(x => ({ id: x[0], text: x[1] }))
                    valore: imp.vale("zoom_step", "0.25")
                    onScelto: v => imp.imposta("zoom_step", v)
                }
            }
            Voce {
                etichetta: Core.tr("ui.ac_filtro")
                aiuto: Core.tr("ui.ac_filtro_aiuto")
                Tendina {
                    width: 260
                    voci: ["none", "grayscale", "invert", "protanopia", "deuteranopia", "tritanopia"].map(f => ({ id: f, text: Core.tr("ui.ac_filtro_" + f) }))
                    valore: imp.vale("color_filter", "none")
                    onScelto: v => imp.imposta("color_filter", v === "none" ? "" : v)
                }
            }
            Voce {
                etichetta: Core.tr("ui.ac_cursore")
                aiuto: Core.tr("ui.ac_cursore_aiuto")
                Tendina {
                    width: 140
                    voci: ["24", "32", "48", "64", "96"].map(n => ({ id: n, text: n + " px" }))
                    valore: imp.vale("cursor_size", "24")
                    onScelto: v => imp.imposta("cursor_size", v === "24" ? "" : v)
                }
            }
            Voce {
                etichetta: Core.tr("ui.ac_testo")
                aiuto: Core.tr("ui.ac_testo_aiuto")
                Tendina {
                    width: 140
                    voci: ["1", "1.25", "1.5", "1.75", "2"].map(n => ({ id: n, text: Math.round(n * 100) + "%" }))
                    valore: imp.vale("text_scale", "1")
                    onScelto: v => imp.imposta("text_scale", v === "1" ? "" : v)
                }
            }
            Voce {
                etichetta: Core.tr("ui.ac_interfaccia")
                aiuto: Core.tr("ui.ac_interfaccia_aiuto")
                Tendina {
                    width: 140
                    voci: [["", Core.tr("ui.ac_automatica")], ["1", "100%"], ["1.25", "125%"], ["1.5", "150%"], ["1.75", "175%"], ["2", "200%"]].map(x => ({ id: x[0], text: x[1] }))
                    valore: String(Core.config.scale === "auto" || !Core.config.scale ? "" : Core.config.scale)
                    onScelto: v => Core.salvaConfig("scale", v)
                }
            }
            Voce {
                etichetta: Core.tr("ui.ac_contrasto")
                aiuto: Core.tr("ui.ac_contrasto_aiuto")
                Interruttore {
                    acceso: Core.tema.name === "contrast"
                    onPremuto: {
                        if (acceso) Core.scegliTema(imp.vale("prev_theme", "next"))
                        else { imp.imposta("prev_theme", Core.tema.name || "next"); Core.scegliTema("contrast") }
                        tApplica.restart()
                    }
                }
            }
            Voce {
                etichetta: Core.tr("ui.ac_animazioni")
                aiuto: Core.tr("ui.ac_animazioni_aiuto")
                Interruttore {
                    acceso: Core.config.animations === "off"
                    onPremuto: { Core.salvaConfig("animations", acceso ? "" : "off"); tApplica.restart() }
                }
            }
            // tema e animazioni cambiano dalla configurazione principale: poi alle app
            Timer { id: tApplica; interval: 800; onTriggered: imp.comando(["apply"]) }

        }
        Scheda {
            nome: "keyboard"
            // --- tastiera ---
            Voce {
                etichetta: Core.tr("ui.ac_permanenti")
                aiuto: Core.tr("ui.ac_permanenti_aiuto")
                Interruttore { acceso: imp.vale("sticky_keys", "false") === "true"; onPremuto: imp.imposta("sticky_keys", acceso ? "" : "true") }
            }
            Voce {
                etichetta: Core.tr("ui.ac_lenti")
                aiuto: Core.tr("ui.ac_lenti_aiuto")
                Tendina {
                    width: 140
                    voci: ["0", "200", "300", "500", "800", "1200"].map(n => ({ id: n, text: n === "0" ? Core.tr("ui.ac_spento") : n + " ms" }))
                    valore: imp.vale("slow_keys", "0")
                    onScelto: v => imp.imposta("slow_keys", v === "0" ? "" : v)
                }
            }
            Voce {
                etichetta: Core.tr("ui.ac_antirimbalzo")
                aiuto: Core.tr("ui.ac_antirimbalzo_aiuto")
                Tendina {
                    width: 140
                    voci: ["0", "100", "200", "300", "500", "800"].map(n => ({ id: n, text: n === "0" ? Core.tr("ui.ac_spento") : n + " ms" }))
                    valore: imp.vale("bounce_keys", "0")
                    onScelto: v => imp.imposta("bounce_keys", v === "0" ? "" : v)
                }
            }
            Voce {
                etichetta: Core.tr("ui.ac_tastiera_schermo")
                aiuto: Core.tr("ui.ac_tastiera_schermo_aiuto")
                Interruttore { acceso: Core.tastieraSchermo; onPremuto: Core.alternaTastieraSchermo() }
            }

        }
        Scheda {
            nome: "hearing"
            // --- ascolto e lettura ---
            Voce {
                etichetta: Core.tr("ui.ac_avviso")
                aiuto: Core.tr("ui.ac_avviso_aiuto")
                Row {
                    spacing: 6
                    Pulsante { implicitHeight: Core.alto(30); dimensione: 11; contorno: true; testo: Core.tr("ui.ac_prova"); onPremuto: imp.comando(["flash"]) }
                    Interruttore { acceso: Core.avvisoVisivo; onPremuto: imp.imposta("visual_bell", acceso ? "" : "true") }
                }
            }
            Voce {
                etichetta: Core.tr("ui.ac_lettore")
                aiuto: !imp.stato ? "" : !imp.stato.orca ? Core.tr("ui.ac_senza_orca")
                       : Core.tr(imp.stato.orca_running ? "ui.ac_lettore_attivo" : "ui.ac_lettore_aiuto")
                Interruttore {
                    enabled: !!imp.stato && imp.stato.orca
                    acceso: !!imp.stato && imp.stato.orca_running
                    onPremuto: { imp.comando(["reader", acceso ? "off" : "on"]) }
                }
            }
            Nota { width: col.width; visible: !!imp.stato && imp.stato.orca && !imp.stato.at_spi; text: Core.tr("ui.ac_senza_atspi") }
            Nota { width: col.width; text: Core.tr("ui.ac_scorciatoie") }
            Text { width: col.width; visible: imp.errore !== ""; text: imp.errore; color: Core.c.critical; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text"); wrapMode: Text.WordWrap }
        }
        Item { width: 1; height: 10 }
    }
}
