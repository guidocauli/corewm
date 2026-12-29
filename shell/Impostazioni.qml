// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Finestra Impostazioni: menu delle sezioni a gruppi, schede della sezione e
// ricerca di ogni voce. Gruppi, sezioni e schede: MappaImpostazioni.js; ogni
// pagina è in un file suo (Imp….qml). Le modifiche vanno in corewm.local.toml
// e hosts.local.toml.
import QtQuick
import Quickshell
import Quickshell.Widgets
import Quickshell.Wayland
import "MappaImpostazioni.js" as Mappa

FloatingWindow {

    // Una finestra come le altre: ION la apre fluttuante (titolo "Core:WM — …")
    // e la si sposta, ridimensiona e chiude dalla sua barra del titolo.
    // Mentre le opzioni di un host sono aperte si nasconde e ricompare dopo.
    id: finestra
    readonly property bool aperto: Core.impostazioniAperte && !Core.opzioniAperte
    visible: false
    title: "Core:WM — " + Core.tr("ui.impostazioni_titolo")
    implicitWidth: 980
    implicitHeight: 800
    minimumSize: Qt.size(720, 480)
    color: Core.c.background
    onApertoChanged: { visible = aperto; if (aperto) { Core.risincronizza(); cron.segna(Core.luogoImpostazioni) } }
    // chiusa da ION (pulsante della barra, Mod+Q): le Impostazioni sono chiuse
    onVisibleChanged: if (!visible && aperto) Core.impostazioniAperte = false
    Component.onCompleted: visible = aperto

    function chiudi() { Core.impostazioniAperte = false }

    // --- navigazione: briciole, cronologia delle sezioni, Vai a… e collegamenti ----------
    readonly property var sezione: Core.datiSezione
    readonly property var gruppo: Core.gruppiImpostazioni.find(g => g.id === sezione.gruppo) || Core.gruppiImpostazioni[0]
    readonly property var datiScheda: (sezione.schede || []).find(t => t.id === Core.scheda) || null
    Cronologia { id: cron; onVai: l => Core.vaiImpostazioni(l) }
    Connections {
        target: Core
        function onLuogoImpostazioniChanged() {
            if (finestra.aperto) cron.segna(Core.luogoImpostazioni)
            // ogni scheda parte dall'alto
            if (pagina.item && pagina.item.contentY !== undefined) pagina.item.contentY = 0
            segno.via()
        }
        function onVaiAChiesto() { if (finestra.aperto && !vaiA.visible) vaiA.apri(finestra.mete()) }
        function onVocePuntata(testo) { segno.cerca(testo) }
    }
    function sezioneVicina(d) {
        const t = Core.sezioniImpostazioni, i = t.findIndex(x => x.id === Core.sezione)
        Core.vaiImpostazioni(t[(i + d + t.length) % t.length].id)
    }
    Shortcut { sequence: "Ctrl+F"; enabled: finestra.aperto && !vaiA.visible && !sceltaFile.visible; onActivated: vaiA.apri(finestra.mete()) }
    Shortcut { sequence: "Ctrl+Tab"; enabled: finestra.aperto && schede.visible; onActivated: schede.passa(1) }
    Shortcut { sequence: "Ctrl+Shift+Tab"; enabled: finestra.aperto && schede.visible; onActivated: schede.passa(-1) }
    Shortcut { sequence: "Ctrl+PgDown"; enabled: finestra.aperto; onActivated: finestra.sezioneVicina(1) }
    Shortcut { sequence: "Ctrl+PgUp"; enabled: finestra.aperto; onActivated: finestra.sezioneVicina(-1) }
    Shortcut { sequence: "Ctrl+K"; enabled: finestra.aperto; onActivated: vaiA.apri(finestra.mete()) }
    Shortcut { sequence: "Alt+Left"; enabled: finestra.aperto; onActivated: cron.indietro() }
    Shortcut { sequence: "Alt+Right"; enabled: finestra.aperto; onActivated: cron.avanti() }
    // le stesse cose, più in dettaglio, nelle app della suite
    readonly property var collegamenti: ({
        appearance: [["ui.imp_link_inti_temi", () => Core.apriInti("themes")], ["ui.imp_link_inti_sfondi", () => Core.apriInti("wallpapers")]],
        notifications: [["ui.imp_link_inti_notifiche", () => Core.apriInti("notifications")]],
        host: [["ui.imp_link_monarch_inventario", () => Core.apriMonarch("inventory")]],
        workspaces: [["ui.imp_link_monarch_scenari", () => Core.apriMonarch("scenarios")]],
        power: [["ui.imp_link_monarch_sistema", () => Core.apriMonarch("system")]]
    })
    function mete() {
        const r = []
        for (const m of Core.meteImpostazioni)
            r.push({ tipo: m.dove, testo: m.testo, extra: m.extra, azione: () => Core.vaiImpostazioni(m.luogo, m.voce) })
        for (const k in collegamenti)
            for (const c of collegamenti[k]) r.push({ tipo: Core.tr("ui.imp_meta_app"), testo: Core.tr(c[0]), azione: c[1] })
        for (const h of (Core.hosts || [])) r.push({ tipo: Core.tr("ui.imp_meta_host"), testo: h.name || "", azione: () => { Core.hostInventario = h.name; Core.vaiImpostazioni("host/inventory") } })
        return r.filter(x => x.testo)
    }

    Shortcut {
        sequence: "Escape"
        enabled: finestra.aperto && !Core.opzioniAperte && !sceltaFile.visible && !vaiA.visible && !Core.modaleInventario
        onActivated: finestra.chiudi()
    }

    Smussato {
        id: riquadro
        anchors.fill: parent
        riempimento: Core.c.background
        // il contorno (con la barra del titolo) lo disegna ION: niente cornice doppia
        linea: "transparent"
        smusso: 0
        MouseArea { anchors.fill: parent }

        // titolo e chiusura sono nella barra della finestra (ION)

        // --- ricerca fra tutte le voci ---
        Smussato {
            id: cercaVoce
            x: 16; y: 16
            width: menuF.width; height: Core.alto(32); smusso: 7
            riempimento: areaCerca.containsMouse ? Core.alfa(Core.c.accent, 0.12) : Core.c.surface
            linea: activeFocus ? Core.c.accent : Core.c.inactive_line
            activeFocusOnTab: true
            Keys.onReturnPressed: vaiA.apri(finestra.mete())
            Keys.onSpacePressed: vaiA.apri(finestra.mete())
            Text {
                anchors { left: parent.left; leftMargin: 12; right: tastoCerca.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                elide: Text.ElideRight
                text: Core.tr("ui.imp_cerca")
                color: Core.c.dim_text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
            Text {
                id: tastoCerca
                anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                text: "Ctrl+F"
                color: Core.c.dim_text
                font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
            }
            MouseArea { id: areaCerca; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: vaiA.apri(finestra.mete()) }
        }

        // --- menu delle sezioni a gruppi (scorre se non sta in altezza) ---
        Flickable {
            BarraScorrimento { fuori: 4 }
            id: menuF
            anchors { left: cercaVoce.left; top: cercaVoce.bottom; topMargin: 6; bottom: parent.bottom; bottomMargin: 14 }
            width: Core.largo(200) + 32
            contentHeight: menu.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            // la sezione aperta resta in vista (da ricerca, cronologia, tastiera)
            function mostra(y, h) {
                if (y < contentY) contentY = Math.max(0, y - 24)
                else if (y + h > contentY + height) contentY = y + h - height
            }
            Column {
                id: menu
                width: menuF.width
                spacing: 2
                Repeater {
                    model: Core.gruppiImpostazioni
                    Column {
                        id: gruppoMenu
                        required property var modelData
                        width: menu.width
                        spacing: 2
                        Text {
                            topPadding: 5; bottomPadding: 0; leftPadding: 2
                            text: Core.tr(gruppoMenu.modelData.key)
                            color: Core.c.dim_text
                            font.family: Core.car(10, "titles"); font.pixelSize: Core.px(10, "titles"); font.hintingPreference: Core.nitido(10, "titles"); font.letterSpacing: Core.passo(10, "titles", "", 2)
                        }
                        Repeater {
                            model: gruppoMenu.modelData.sezioni
                            Item {
                                id: voce
                                required property var modelData
                                readonly property bool attiva: Core.sezione === modelData.id
                                width: menu.width; height: Core.alto(26)
                                function inVista() { if (attiva) menuF.mostra(gruppoMenu.y + y, height) }
                                onAttivaChanged: inVista()
                                Component.onCompleted: Qt.callLater(inVista)
                                // l'icona a sinistra della tacca, sul fondo scuro: sul colore
                                // principale della sezione scelta non si vedrebbe
                                IconImage {
                                    anchors.verticalCenter: parent.verticalCenter
                                    implicitSize: 22
                                    source: Core.icona("settings-" + voce.modelData.id)
                                    opacity: voce.attiva || area.containsMouse ? 1 : 0.8
                                }
                                Etichetta {
                                    anchors { fill: parent; leftMargin: 32 }
                                    fondo: voce.attiva ? Core.c.accent : (area.containsMouse ? Core.alfa(Core.c.accent, 0.2) : Core.c.panel)
                                    colore: voce.attiva ? Core.c.background : Core.c.text
                                    testo: Core.tr(voce.modelData.key)
                                    dimensione: 13
                                }
                                MouseArea {
                                    id: area
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Core.vaiImpostazioni(voce.modelData.id)
                                }
                            }
                        }
                    }
                }
            }
        }

        // --- briciole e collegamenti ---
        Briciole {
            id: briciole
            anchors { left: menuF.right; leftMargin: 24; right: link.left; rightMargin: 12; top: parent.top; topMargin: 14 }
            height: Core.alto(26)
            cronologia: cron
            voci: [Core.tr(finestra.gruppo.key), Core.tr(finestra.sezione.key)].concat(finestra.datiScheda ? [Core.tr(finestra.datiScheda.key)] : [])
            onScelto: i => Core.vaiImpostazioni(i === 0 ? finestra.gruppo.sezioni[0].id : finestra.sezione.id + (finestra.sezione.schede ? "/" + finestra.sezione.schede[0].id : ""))
        }
        Row {
            id: link
            anchors { right: parent.right; rightMargin: 24; verticalCenter: briciole.verticalCenter }
            spacing: 14
            Repeater {
                model: finestra.collegamenti[Core.sezione] || []
                Text {
                    required property var modelData
                    text: Core.tr(modelData[0]) + " ›"
                    color: Core.c.accent
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                    font.underline: am.containsMouse
                    MouseArea { id: am; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: parent.modelData[1]() }
                }
            }
        }

        // --- schede della sezione ---
        SchedeBarra {
            id: schede
            anchors { left: contenuto.left; right: contenuto.right; top: briciole.bottom; topMargin: 6 }
            visible: voci.length > 0
            voci: finestra.sezione.schede || []
            scelta: Core.scheda
            onScelto: t => Core.vaiImpostazioni(Core.sezione + "/" + t)
        }

        // --- contenuto ---
        Item {
            id: contenuto
            anchors { left: menuF.right; leftMargin: 24; right: parent.right; rightMargin: 24
                      top: schede.visible ? schede.bottom : briciole.bottom; topMargin: schede.visible ? 14 : 8; bottom: stato.top; bottomMargin: 8 }
            Loader {
                id: pagina
                anchors.fill: parent
                source: Mappa.file(Core.sezione, Core.scheda)
            }
            // la voce scelta nella ricerca: la pagina scorre fin lì e la
            // incornicia per un momento
            Rectangle {
                id: segno
                visible: opacity > 0
                opacity: 0
                color: Core.alfa(Core.c.accent, 0.08)
                border.width: 1; border.color: Core.c.accent
                property string testo: ""
                property int prove: 0
                function via() { sfuma.stop(); opacity = 0 }
                function cerca(t) { testo = t; prove = 0; attesa.restart() }
                // l'elemento visibile con quell'etichetta (o titolo)
                function trova(e) {
                    if (!e || !e.visible) return null
                    for (const p of [e.etichetta, e.testo])
                        if (typeof p === "string" && p && Core.tr(p) === testo) return e
                    for (let i = 0; i < e.children.length; i++) { const x = trova(e.children[i]); if (x) return x }
                    return null
                }
                function mostra() {
                    const p = pagina.item
                    const e = p ? trova(p.contentItem || p) : null
                    if (!e) { if (++prove < 8) attesa.restart(); return }
                    if (p.contentY !== undefined) {
                        const y = e.mapToItem(p.contentItem, 0, 0).y
                        p.contentY = Math.max(0, Math.min(p.contentHeight - p.height, y - 40))
                    }
                    const q = e.mapToItem(contenuto, 0, 0)
                    x = q.x - 6; y = q.y - 6; width = Math.min(e.width + 12, contenuto.width - q.x + 12); height = e.height + 12
                    sfuma.restart()
                }
                Timer { id: attesa; interval: 80; onTriggered: segno.mostra() }
                SequentialAnimation {
                    id: sfuma
                    PropertyAction { target: segno; property: "opacity"; value: 1 }
                    PauseAnimation { duration: 1400 }
                    NumberAnimation { target: segno; property: "opacity"; to: 0; duration: 500 }
                }
            }
        }
        Text {
            id: stato
            anchors { left: contenuto.left; right: contenuto.right; bottom: parent.bottom; bottomMargin: 14 }
            height: Core.alto(18)
            elide: Text.ElideRight
            text: Core.errore ? Core.tr("ui.errore", Core.errore) : Core.tr("ui.impostazioni_aiuto")
            color: Core.errore ? Core.c.critical : Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
    }

    // selettore di file (chiavi SSH…), sopra tutta la finestra
    SceltaFile { id: sceltaFile }
    VaiA { id: vaiA; z: 150; largoTipo: 230 }
}
