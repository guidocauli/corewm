// Core:handy — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La finestra di Core:handy: sezioni a sinistra (con il motore acceso o
// spento), la pagina a destra con le briciole in testa, in basso gli errori.
// Ctrl+K: vai a… (sezioni, gesti, comandi); Alt+←/→: le sezioni viste.
import QtQuick

Item {
    id: fin
    focus: true

    readonly property var sezioni: [
        { id: "status", key: "ui.hd_sez_stato" },
        { id: "gestures", key: "ui.hd_sez_gesti" },
        { id: "tuning", key: "ui.hd_sez_regolazioni" },
        { id: "calibration", key: "ui.hd_sez_taratura" }
    ]
    readonly property var file: ({ status: "PaginaStato.qml", gestures: "PaginaGesti.qml", tuning: "PaginaRegolazioni.qml", calibration: "PaginaTaratura.qml" })
    function riassunto(id) {
        switch (id) {
        case "status": return Core.acceso ? Core.tr("ui.hd_acceso_breve") : ""
        case "gestures": return String(Core.gesti.filter(g => Core.conf.abilitati[g.id]).length) + "/" + Core.gesti.length
        }
        return ""
    }

    Column {
        id: menu
        x: 16; y: 18
        width: 200
        spacing: 4
        Text {
            text: "CORE:HANDY"
            color: Core.c.accent
            font.family: Core.car(20, "titles"); font.pixelSize: Core.px(20, "titles"); font.hintingPreference: Core.nitido(20, "titles"); font.letterSpacing: Core.passo(20, "titles", "", 3); font.weight: Font.Bold
            bottomPadding: 2
        }
        Text {
            width: menu.width
            wrapMode: Text.WordWrap
            text: !Core.pronto ? Core.tr("ui.hd_da_preparare") : Core.acceso ? Core.tr("ui.hd_motore_acceso") : Core.tr("ui.hd_motore_spento")
            color: Core.acceso ? Core.c.accent : Core.c.dim_text
            font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
            bottomPadding: 12
        }
        Repeater {
            model: fin.sezioni
            Item {
                id: voce
                required property var modelData
                readonly property bool attiva: Core.sezione === modelData.id
                width: menu.width; height: Core.alto(32)
                Etichetta {
                    anchors.fill: parent
                    fondo: voce.attiva ? Core.c.accent : (area.containsMouse ? Core.alfa(Core.c.accent, 0.2) : Core.c.panel)
                    colore: voce.attiva ? Core.c.background : Core.c.text
                    testo: Core.tr(voce.modelData.key)
                    dimensione: 14
                }
                Text {
                    anchors { right: parent.right; rightMargin: 22; verticalCenter: parent.verticalCenter }
                    text: (Core.acceso, Core.conf, fin.riassunto(voce.modelData.id))
                    color: voce.attiva ? Core.c.background : Core.c.dim_text
                    font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Core.sezione = voce.modelData.id
                }
            }
        }
        Item { width: 1; height: 14 }
        // acceso e spento da ogni pagina
        Interruttore {
            testo: Core.tr("ui.hd_motore")
            acceso: Core.acceso
            attivo: Core.pronto
            onCambiato: v => Core.accendi(v)
        }
    }

    // --- navigazione: briciole, cronologia delle sezioni, Vai a… --------------------------
    readonly property string nomeSezione: { const x = sezioni.find(v => v.id === Core.sezione); return x ? Core.tr(x.key) : "" }
    Cronologia { id: cron; onVai: l => Core.sezione = l }
    Connections {
        target: Core
        function onSezioneChanged() { cron.segna(Core.sezione) }
        function onVaiAChiesto() { if (!vaiA.visible) vaiA.apri(fin.mete()) }
    }
    Component.onCompleted: cron.segna(Core.sezione)
    Shortcut { sequence: "Ctrl+K"; onActivated: vaiA.apri(fin.mete()) }
    Shortcut { sequence: "Alt+Left"; onActivated: cron.indietro() }
    Shortcut { sequence: "Alt+Right"; onActivated: cron.avanti() }
    function mete() {
        const r = []
        for (const x of sezioni) r.push({ tipo: Core.tr("ui.hd_meta_sezione"), testo: Core.tr(x.key), azione: () => Core.sezione = x.id })
        for (const g of Core.gesti) r.push({ tipo: Core.tr("ui.hd_meta_gesto"), testo: Core.tr(g.key), azione: () => Core.sezione = "gestures" })
        const az = Core.tr("ui.hd_meta_azione")
        if (Core.pronto) r.push({ tipo: az, testo: Core.tr(Core.acceso ? "ui.hd_spegni" : "ui.hd_accendi"), azione: () => Core.accendi(!Core.acceso) })
        r.push({ tipo: az, testo: Core.tr("ui.hd_prepara"), azione: () => { Core.sezione = "status"; Core.prepara() } })
        r.push({ tipo: az, testo: Core.tr("ui.hd_ripristina"), azione: () => Core.ripristina() })
        return r
    }
    Briciole {
        id: briciole
        anchors { left: menu.right; leftMargin: 24; right: parent.right; rightMargin: 24; top: parent.top; topMargin: 14 }
        height: Core.alto(26)
        cronologia: cron
        voci: ["Core:handy", fin.nomeSezione]
        onScelto: i => { if (i === 0) Core.sezione = "status" }
    }
    VaiA { id: vaiA; z: 50 }

    Item {
        id: contenuto
        anchors { left: menu.right; leftMargin: 24; right: parent.right; rightMargin: 24; top: briciole.bottom; topMargin: 8; bottom: stato.top; bottomMargin: 8 }
        Loader {
            anchors.fill: parent
            source: fin.file[Core.sezione] || fin.file.status
        }
    }

    Item {
        id: stato
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 16; rightMargin: 16; bottomMargin: 10 }
        height: Core.alto(26)
        Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: Core.c.inactive_line }
        Text {
            anchors { left: parent.left; leftMargin: 224; right: parent.right; verticalCenter: parent.verticalCenter; verticalCenterOffset: 3 }
            elide: Text.ElideRight
            text: Core.errore
            color: Core.c.critical
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            MouseArea { anchors.fill: parent; onClicked: Core.errore = "" }
        }
    }
}
