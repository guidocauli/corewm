// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Volumi (componente "volumes" della barra): rimovibili, di rete e dischi,
// con lo spazio occupato. Clic su un volume lo apre (montandolo, se serve);
// a destra smonta ed espelli. Quelli di rete salvati in Core:File ci sono
// anche da scollegati; la password, se la chiedono, la chiede Core:File.
// I dischi di sistema si vedono ma non si smontano da qui.
import QtQuick
import Quickshell

PopupWindow {
    id: pv
    property Item sopra: null
    property string lavoro: ""          // la voce su cui si sta agendo
    property string errore: ""
    property bool tuttiIDischi: false

    visible: false
    // centrata sul componente, senza finire sotto le linguette del bordo destro
    anchor.item: base
    Item {
        id: base
        parent: pv.sopra
        height: 24
        width: pv.implicitWidth
        function metti() {
            const w = pv.sopra ? pv.sopra.QsWindow.window : null
            if (!w) return
            const p = pv.sopra.mapToItem(null, 0, 0), x0 = p.x
            y = -p.y                       // alta quanto la barra: il riquadro resta fuori
            height = w.height
            x = Math.max(8, Math.min(w.width - 48 - width, x0 + (pv.sopra.width - width) / 2)) - x0
        }
    }
    anchor.edges: Core.barraInAlto ? Edges.Bottom : Edges.Top
    anchor.gravity: Core.barraInAlto ? Edges.Bottom : Edges.Top
    anchor.margins.top: Core.barraInAlto ? 6 : -6
    color: "transparent"
    implicitWidth: 400
    implicitHeight: Math.min(560, corpo.implicitHeight + 24)
    onImplicitHeightChanged: if (visible) Qt.callLater(() => { if (pv.visible) pv.anchor.updateAnchor() })

    property real chiusoAlle: 0
    property bool entrato: false
    function alterna() {
        if (!visible && Date.now() - chiusoAlle < 400) return
        if (!visible) base.metti()
        visible = !visible
        if (visible) Qt.callLater(() => { if (pv.visible) pv.anchor.updateAnchor() })
    }
    onVisibleChanged: {
        if (visible) { errore = ""; entrato = false; tuttiIDischi = false; Core.aggiornaVolumi(); chiusura.restart() }
        else chiusoAlle = Date.now()
    }
    // come i menu, ma con più calma; mentre lavora resta aperto
    Timer { id: chiusura; interval: pv.entrato ? 900 : 5000; onTriggered: if (pv.lavoro === "" && !hv.hovered) pv.visible = false }
    HoverHandler { id: hv; onHoveredChanged: if (hovered) { pv.entrato = true; chiusura.stop() } else chiusura.restart() }

    function chiave(v) { return v.saved ? "m:" + v.saved : (v.device || v.point) }
    function fai(v, argv, poi) {
        if (lavoro) return
        lavoro = chiave(v); errore = ""
        Core.volumiFai(argv, (ok, testo) => {
            pv.lavoro = ""
            if (!ok) pv.errore = v.name + ": " + testo
            else if (poi) poi(testo)
            if (!hv.hovered) chiusura.restart()
        })
    }
    function apri(v) {
        if (v.mounted) { if (v.point) { Core.apriCartella(v.point); visible = false } return }
        // la password la chiede Core:File, che poi apre il volume
        if (v.saved && v.ask_password) { Core.connettiVolume(v.saved); visible = false; return }
        fai(v, v.saved ? ["mounts", "connect", v.saved] : ["volumes", "mount", v.device], p => { if (p) { Core.apriCartella(p); pv.visible = false } })
    }
    function smonta(v) { fai(v, v.saved ? ["mounts", "disconnect", v.saved] : ["volumes", "unmount", v.device], null) }

    readonly property var gruppi: {
        const l = Core.volumi, g = (k, t) => ({ titolo: t, voci: l.filter(v => v.kind === k) })
        const d = l.filter(v => v.kind === "disk")
        const primi = d.filter(v => !v.system || v.point === "/" || v.point === "/home")
        return [g("removable", Core.tr("ui.vol_rimovibili")), g("network", Core.tr("ui.vol_rete")),
                { titolo: Core.tr("ui.vol_dischi"), voci: pv.tuttiIDischi ? d : primi, altri: pv.tuttiIDischi ? 0 : d.length - primi.length }].filter(x => x.voci.length > 0)
    }

    component Scritta: Text {
        property int n: 11
        property string zona: "text"
        textFormat: Text.PlainText
        elide: Text.ElideRight
        maximumLineCount: 1
        color: Core.c.dim_text
        font.family: Core.car(n, "bar", zona); font.pixelSize: Core.px(n, "bar", zona); font.hintingPreference: Core.nitido(n, "bar", zona); font.letterSpacing: Core.passo(n, "bar", zona)
    }
    component Tasto: Rectangle {
        id: ts
        property string segno: ""
        property string aiuto: ""
        signal premuto()
        width: Math.max(26, sg.implicitWidth + 14); height: 24
        color: at.containsMouse ? Core.alfa(Core.c.accent, 0.2) : "transparent"
        border.width: 1; border.color: at.containsMouse ? Core.c.accent : Core.c.inactive_line
        Accessible.role: Accessible.Button; Accessible.name: aiuto
        Scritta { id: sg; anchors.centerIn: parent; n: 10; text: ts.segno; color: at.containsMouse ? Core.c.accent : Core.c.text }
        MouseArea { id: at; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ts.premuto() }
    }

    Smussato {
        anchors.fill: parent
        smusso: 9
        riempimento: Core.alfa(Core.c.background, 0.98)
        linea: Core.c.accent
        Flickable {
            BarraScorrimento {}
            anchors { fill: parent; margins: 12 }
            contentHeight: corpo.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: corpo
                width: parent.width
                spacing: 4
                Repeater {
                    model: pv.gruppi
                    Column {
                        id: gr
                        required property var modelData
                        width: corpo.width
                        spacing: 3
                        Scritta { topPadding: 4; bottomPadding: 2; zona: "titles"; text: gr.modelData.titolo.toUpperCase(); font.letterSpacing: 2; color: Core.c.accent }
                        Repeater {
                            model: gr.modelData.voci
                            Item {
                                id: r
                                required property var modelData
                                readonly property bool occupata: pv.lavoro === pv.chiave(modelData)
                                readonly property real quota: modelData.mounted && modelData.total > 0 ? modelData.used / modelData.total : -1
                                width: gr.width; height: 46
                                Rectangle { anchors.fill: parent; color: ar.containsMouse ? Core.alfa(Core.c.accent, 0.1) : Core.alfa(Core.c.surface, 0.6) }
                                MouseArea { id: ar; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pv.apri(r.modelData) }
                                Icona {
                                    x: 8; anchors.verticalCenter: parent.verticalCenter
                                    lato: 22
                                    opacity: r.modelData.mounted ? 1 : 0.45
                                    source: Quickshell.iconPath(r.modelData.kind === "removable" ? "drive-removable-media" : r.modelData.fs === "phone" ? "phone" : r.modelData.kind === "network" ? "folder-remote" : "drive-harddisk", true)
                                }
                                // stato: pieno montato, vuoto no, ambra se qualcosa non va
                                Rectangle {
                                    x: 26; y: 28; width: 8; height: 8; radius: 4
                                    color: r.modelData.stuck || r.modelData.failed ? Core.c.maintenance : r.modelData.mounted ? Core.c.accent : Core.c.background
                                    border.width: 1.5; border.color: r.modelData.stuck || r.modelData.failed ? Core.c.maintenance : r.modelData.mounted ? Core.c.accent : Core.c.dim_text
                                }
                                Scritta {
                                    id: nm
                                    x: 42; y: 6
                                    width: tasti.x - x - 8
                                    n: 12; zona: "titles"
                                    text: r.modelData.name
                                    color: r.modelData.mounted ? Core.c.text : Core.c.dim_text
                                    font.bold: true
                                }
                                Scritta {
                                    x: 42; y: 24
                                    width: tasti.x - x - 8
                                    n: 10
                                    text: r.occupata ? Core.tr("ui.vol_attendi")
                                        : r.modelData.stuck ? Core.tr("ui.vol_muto")
                                        : r.modelData.failed ? Core.tr("ui.vol_fallito")
                                        : r.quota >= 0 ? Core.tr("ui.vol_liberi", Core.byteLeggibili(r.modelData.total - r.modelData.used), Core.byteLeggibili(r.modelData.total))
                                        : (r.modelData.ready ? Core.tr("ui.vol_pronto") : r.modelData.auto === "login" && !r.modelData.mounted ? Core.tr("ui.vol_login") : r.modelData.fs.toUpperCase()) + "  ·  " + r.modelData.detail
                                    color: r.modelData.stuck || r.modelData.failed ? Core.c.maintenance : Core.c.dim_text
                                }
                                Rectangle {
                                    visible: r.quota >= 0
                                    x: 42; y: 40
                                    width: nm.width; height: 3
                                    color: Core.alfa(Core.c.dim_text, 0.25)
                                    Rectangle { width: parent.width * Math.min(1, r.quota); height: parent.height; color: r.quota > 0.95 ? Core.c.critical : r.quota > 0.85 ? Core.c.maintenance : Core.c.accent }
                                }
                                Row {
                                    id: tasti
                                    anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                    spacing: 5
                                    opacity: pv.lavoro ? 0.4 : 1
                                    Tasto { visible: !r.modelData.mounted; segno: Core.tr(r.modelData.saved ? "ui.vol_connetti" : "ui.vol_monta"); aiuto: segno; onPremuto: pv.apri(r.modelData) }
                                    Tasto {
                                        visible: r.modelData.mounted && !r.modelData.system && (!!r.modelData.saved || !!r.modelData.device)
                                        segno: Core.tr(r.modelData.saved ? "ui.vol_scollega" : "ui.vol_smonta"); aiuto: segno; onPremuto: pv.smonta(r.modelData)
                                    }
                                    Tasto { visible: !!r.modelData.disk; segno: "⏏"; aiuto: Core.tr("ui.vol_espelli"); onPremuto: pv.fai(r.modelData, ["volumes", "eject", r.modelData.disk], null) }
                                }
                            }
                        }
                        Tasto { visible: (gr.modelData.altri || 0) > 0; segno: Core.tr("ui.vol_altri", gr.modelData.altri || 0); aiuto: segno; onPremuto: pv.tuttiIDischi = true }
                    }
                }
                Scritta { visible: pv.gruppi.length === 0; text: Core.tr("ui.vol_nessuno") }
                Text {
                    visible: pv.errore !== ""
                    width: parent.width
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                    text: pv.errore
                    color: Core.c.critical
                    font.family: Core.car(11, "bar", "text"); font.pixelSize: Core.px(11, "bar", "text"); font.hintingPreference: Core.nitido(11, "bar", "text"); font.letterSpacing: Core.passo(11, "bar", "text")
                }
                Item { width: 1; height: 2 }
                Row {
                    spacing: 6
                    Tasto { segno: "+ " + Core.tr("ui.vol_nuovo"); aiuto: segno; onPremuto: { Core.connettiVolume(""); pv.visible = false } }
                }
            }
        }
    }
}
