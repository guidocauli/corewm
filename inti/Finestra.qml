// Inti — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La finestra di Inti: sezioni a sinistra, la pagina a destra con le
// briciole in testa, in basso avvisi ed errori. Ctrl+K: vai a… (sezioni e
// temi); Alt+←/→: le sezioni viste.
import QtQuick

Item {
    id: fin
    focus: true

    readonly property var sezioni: [
        { id: "themes", key: "ui.in_sez_temi" },
        { id: "editor", key: "ui.in_sez_editor" },
        { id: "wallpapers", key: "ui.in_sez_sfondi" },
        { id: "notifications", key: "ui.in_sez_notifiche" }
    ]
    readonly property var file: ({ themes: "PaginaTemi.qml", editor: "PaginaEditor.qml", wallpapers: "PaginaSfondi.qml",
        notifications: "PaginaNotifiche.qml" })
    function riassunto(id) {
        switch (id) {
        case "themes": return String(Core.temi.length)
        case "editor": return Core.modificata ? "●" : ""
        case "notifications": {
            const f = Core.impNotifiche.dnd_until ? Date.parse(Core.impNotifiche.dnd_until) : 0
            return f > Date.now() ? Core.tr("ui.in_nt_dnd_breve") : ""
        }
        }
        return ""
    }

    // finestra stretta: al posto del menu, una tendina in alto
    readonly property bool stretta: width > 0 && width < 640
    Tendina {
        id: barra
        visible: fin.stretta
        x: 16; y: 12; z: 6
        width: fin.width - 32; height: Core.alto(30)
        voci: fin.sezioni.map(s => ({ id: s.id, text: Core.tr(s.key) }))
        valore: Core.sezione
        onScelto: s => Core.sezione = s
    }

    Column {
        id: menu
        visible: !fin.stretta
        x: 16; y: 18
        width: 200
        spacing: 4
        Text {
            text: "INTI"
            color: Core.c.accent
            font.family: Core.car(20, "titles"); font.pixelSize: Core.px(20, "titles"); font.hintingPreference: Core.nitido(20, "titles"); font.letterSpacing: Core.passo(20, "titles", "", 5); font.weight: Font.Bold
            bottomPadding: 2
        }
        Text {
            width: menu.width
            wrapMode: Text.WordWrap
            text: Core.tr("ui.in_attivo", Core.nomeTema(Core.attivo))
            color: Core.c.dim_text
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
                    text: (Core.temi, Core.modificata, Core.impNotifiche, fin.riassunto(voce.modelData.id))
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
        for (const x of sezioni) r.push({ tipo: Core.tr("ui.in_meta_sezione"), testo: Core.tr(x.key), azione: () => Core.sezione = x.id })
        for (const t of Core.temi) {
            r.push({ tipo: Core.tr("ui.in_meta_applica"), testo: t.title || t.name, azione: () => Core.applicaTema(t.name) })
            r.push({ tipo: Core.tr("ui.in_meta_modifica"), testo: t.title || t.name, azione: () => { Core.apriNellEditor(t.name); Core.sezione = "editor" } })
        }
        return r
    }
    Briciole {
        id: briciole
        anchors { left: fin.stretta ? parent.left : menu.right; leftMargin: fin.stretta ? 16 : 24; right: parent.right; rightMargin: fin.stretta ? 16 : 24; top: fin.stretta ? barra.bottom : parent.top; topMargin: fin.stretta ? 6 : 14 }
        height: Core.alto(26)
        cronologia: cron
        voci: ["Inti", fin.nomeSezione]
        onScelto: i => { if (i === 0) Core.sezione = "themes" }
    }
    VaiA { id: vaiA; z: 50 }

    Item {
        id: contenuto
        anchors { left: fin.stretta ? parent.left : menu.right; leftMargin: fin.stretta ? 16 : 24; right: parent.right; rightMargin: fin.stretta ? 16 : 24; top: briciole.bottom; topMargin: 8; bottom: stato.top; bottomMargin: 8 }
        Loader {
            anchors.fill: parent
            source: fin.file[Core.sezione] || fin.file.themes
        }
    }

    Item {
        id: stato
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 16; rightMargin: 16; bottomMargin: 10 }
        height: Core.alto(26)
        Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: Core.c.inactive_line }
        Text {
            anchors { left: parent.left; leftMargin: fin.stretta ? 0 : 224; right: parent.right; verticalCenter: parent.verticalCenter; verticalCenterOffset: 3 }
            elide: Text.ElideRight
            text: Core.errore || Core.avviso
            color: Core.errore ? Core.c.critical : Core.c.dim_text
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            MouseArea { anchors.fill: parent; onClicked: { Core.errore = ""; Core.avviso = "" } }
        }
    }
    // l'avviso sparisce da solo dopo qualche secondo
    Timer { id: scadenza; interval: 6000; onTriggered: Core.avviso = "" }
    Connections { target: Core; function onAvvisoChanged() { if (Core.avviso) scadenza.restart() } }
}
