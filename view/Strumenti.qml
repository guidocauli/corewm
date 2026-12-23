// Core:view — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La barra degli strumenti di modifica, sotto quella in alto: per le
// immagini (ritaglio, rotazione, regolazioni, segni) o per i PDF (pagine,
// annotazioni, moduli, password); colori, spessore, annulla e ripeti,
// salva, esporta. Va a capo se la finestra è stretta.
import QtQuick

Rectangle {
    id: sb
    property var w                        // la finestra
    readonly property bool pdf: w.pdf
    color: Core.c.panel
    implicitHeight: flusso.implicitHeight + 12
    Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Core.c.inactive_line }

    readonly property var colori: ["#ff2b4d", "#ffb020", "#3ddc84", "#19f0ff", "#2d6bff", "#111111", "#ffffff"]

    component Strumento: Pulsante {
        property string nome: ""
        dimensione: 12
        accento: sb.w.strumento === nome
        onPremuto: sb.w.strumento = nome
    }
    component Sep: Rectangle { width: 1; height: Core.alto(26); color: Core.c.inactive_line }

    Flow {
        id: flusso
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6; leftMargin: 10; rightMargin: 10 }
        spacing: 6

        // --- immagini ---
        Strumento { visible: !sb.pdf; nome: "sposta"; testo: Core.tr("ui.vw_t_sposta") }
        Strumento { visible: !sb.pdf; nome: "ritaglia"; testo: Core.tr("ui.vw_t_ritaglia") }
        Pulsante { visible: !sb.pdf && sb.w.strumento === "ritaglia"; testo: Core.tr("ui.vw_applica"); dimensione: 12; accento: true; onPremuto: sb.w.editor.applicaRitaglio() }
        Pulsante { visible: !sb.pdf && !!sb.w.editor && !!sb.w.editor.st.taglio; testo: Core.tr("ui.vw_togli_ritaglio"); dimensione: 12; onPremuto: sb.w.editor.togliRitaglio() }
        Sep { visible: !sb.pdf }
        Pulsante { visible: !sb.pdf; testo: "⟲"; dimensione: 13; onPremuto: sb.w.editor.ruota(-90) }
        Pulsante { visible: !sb.pdf; testo: "⟳"; dimensione: 13; onPremuto: sb.w.editor.ruota(90) }
        Pulsante { visible: !sb.pdf; testo: "⇋"; dimensione: 13; onPremuto: sb.w.editor.specchia() }
        Pulsante { visible: !sb.pdf; testo: Core.tr("ui.vw_regola"); dimensione: 12; accento: regola.visible; onPremuto: regola.visible = !regola.visible }
        Sep { visible: !sb.pdf }

        // --- PDF: testo selezionato ---
        Strumento { visible: sb.pdf; nome: "testo"; testo: Core.tr("ui.vw_t_seleziona") }
        Pulsante { visible: sb.pdf; testo: Core.tr("ui.vw_t_evidenzia"); dimensione: 12; onPremuto: sb.w.marcaSelezione("highlight") }
        Pulsante { visible: sb.pdf; testo: Core.tr("ui.vw_t_sottolinea"); dimensione: 12; onPremuto: sb.w.marcaSelezione("underline") }
        Pulsante { visible: sb.pdf; testo: Core.tr("ui.vw_t_barra"); dimensione: 12; onPremuto: sb.w.marcaSelezione("strike") }
        Sep { visible: sb.pdf }
        Strumento { visible: sb.pdf; nome: "nota"; testo: Core.tr("ui.vw_t_nota") }
        Strumento { visible: sb.pdf; nome: "scrivi"; testo: Core.tr("ui.vw_t_testo") }

        // --- segni (entrambi) ---
        Strumento { nome: "freccia"; testo: "↗" }
        Strumento { nome: "linea"; testo: "╱" }
        Strumento { nome: "rett"; testo: "▭" }
        Strumento { nome: "ellisse"; testo: "◯" }
        Strumento { nome: "penna"; testo: Core.tr("ui.vw_t_penna") }
        Strumento { visible: !sb.pdf; nome: "evid"; testo: Core.tr("ui.vw_t_evidenziatore") }
        Strumento { visible: !sb.pdf; nome: "testo"; testo: Core.tr("ui.vw_t_testo") }
        Strumento { visible: !sb.pdf; nome: "oscura"; testo: Core.tr("ui.vw_t_oscura") }
        Strumento { visible: !sb.pdf; nome: "pixel"; testo: Core.tr("ui.vw_t_pixella") }
        Strumento { visible: sb.pdf; nome: "firma"; testo: Core.tr("ui.vw_t_firma") }
        Strumento { visible: sb.pdf; nome: "gomma"; testo: Core.tr("ui.vw_t_gomma") }
        Sep {}
        // colori e spessore
        Repeater {
            model: sb.colori
            Rectangle {
                required property var modelData
                width: 22; height: 22; radius: 11
                color: modelData
                border.width: Qt.colorEqual(sb.w.colore, modelData) ? 3 : 1
                border.color: Qt.colorEqual(sb.w.colore, modelData) ? Core.c.accent : Core.c.inactive_line
                TapHandler { onTapped: sb.w.colore = modelData }
            }
        }
        Repeater {
            model: 3
            Rectangle {
                required property int index
                width: 26; height: 26
                color: sb.w.livello === index + 1 ? Core.alfa(Core.c.accent, 0.2) : "transparent"
                border.color: sb.w.livello === index + 1 ? Core.c.accent : Core.c.inactive_line
                Rectangle { anchors.centerIn: parent; width: 16; height: [2, 4, 7][index]; radius: height / 2; color: Core.c.text }
                TapHandler { onTapped: sb.w.livello = index + 1 }
            }
        }
        Sep {}

        // --- PDF: pagine ---
        Pulsante { visible: sb.pdf; testo: "⟲"; dimensione: 13; onPremuto: sb.w.ruotaPagine(-90) }
        Pulsante { visible: sb.pdf; testo: "⟳"; dimensione: 13; onPremuto: sb.w.ruotaPagine(90) }
        Pulsante { visible: sb.pdf; testo: "↑"; dimensione: 13; onPremuto: sb.w.spostaPagine(-1) }
        Pulsante { visible: sb.pdf; testo: "↓"; dimensione: 13; onPremuto: sb.w.spostaPagine(1) }
        Pulsante { visible: sb.pdf; testo: Core.tr("ui.vw_elimina_pagine"); dimensione: 12; colore: Core.c.critical; onPremuto: sb.w.eliminaPagine() }
        Pulsante { visible: sb.pdf; testo: Core.tr("ui.vw_estrai"); dimensione: 12; onPremuto: sb.w.estraiPagine() }
        Pulsante { visible: sb.pdf; testo: Core.tr("ui.vw_inserisci"); dimensione: 12; onPremuto: sb.w.inserisciPdf(false) }
        Pulsante { visible: sb.pdf; testo: Core.tr("ui.vw_unisci"); dimensione: 12; onPremuto: sb.w.inserisciPdf(true) }
        Sep { visible: sb.pdf }
        Pulsante { visible: sb.pdf && sb.w.campi.length > 0; testo: Core.tr("ui.vw_compila"); dimensione: 12; accento: sb.w.strumento === "compila"; onPremuto: sb.w.strumento = "compila" }
        Pulsante { visible: sb.pdf; testo: Core.tr(sb.w.password ? "ui.vw_password_togli" : "ui.vw_password_metti"); dimensione: 12; onPremuto: sb.w.cambiaPassword() }
        Sep { visible: sb.pdf }

        // --- comuni ---
        Pulsante { testo: "↶"; dimensione: 13; onPremuto: sb.w.annulla() }
        Pulsante { testo: "↷"; dimensione: 13; onPremuto: sb.w.ripeti() }
        Pulsante { testo: Core.tr("ui.vw_salva"); dimensione: 12; accento: sb.w.modificato; onPremuto: sb.w.salva() }
        Pulsante { testo: Core.tr(sb.pdf ? "ui.vw_salva_come" : "ui.vw_esporta"); dimensione: 12; onPremuto: sb.w.salvaCome() }
        Pulsante { visible: !sb.pdf; testo: Core.tr("ui.vw_copia"); dimensione: 12; onPremuto: sb.w.copiaModificata() }
        Pulsante { testo: Core.tr("ui.vw_fine"); dimensione: 12; onPremuto: sb.w.esciModifica() }
    }

    // regolazioni dell'immagine
    Rectangle {
        id: regola
        visible: false
        parent: sb.parent
        z: 30
        x: 10; y: sb.y + sb.height + 6
        width: 340; height: colR.implicitHeight + 24
        color: Core.c.panel; border.color: Core.c.accent
        Column {
            id: colR
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
            spacing: 10
            Repeater {
                model: [{ k: "luce", t: "ui.vw_luce" }, { k: "contrasto", t: "ui.vw_contrasto" }, { k: "saturazione", t: "ui.vw_saturazione" }]
                Row {
                    required property var modelData
                    spacing: 10
                    Text { width: 100; text: Core.tr(modelData.t); color: Core.c.text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles"); anchors.verticalCenter: parent.verticalCenter }
                    Cursore {
                        width: 200; da: -1; a: 1; zero: 0
                        valore: sb.w.editor ? sb.w.editor.st.reg[modelData.k] : 0
                        onMosso: v => sb.w.editor.regola(modelData.k, Math.round(v * 100) / 100)
                    }
                }
            }
            Pulsante {
                testo: Core.tr("ui.vw_reimposta"); dimensione: 12
                onPremuto: sb.w.editor.cambia(n => n.reg = { luce: 0, contrasto: 0, saturazione: 0 })
            }
        }
    }
    onVisibleChanged: if (!visible) regola.visible = false
}
