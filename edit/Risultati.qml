// Core:Edit — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// L'elenco delle occorrenze: di una scheda, di tutte le schede o dei file di
// una cartella (corewmctl edit search), con il testo della riga e, se si sta
// sostituendo, come diventerebbe. Un clic (o Invio) ci va. Il bordo alto si
// trascina.
import QtQuick
import Quickshell.Io

Rectangle {
    id: ris
    property bool aperto: false
    property real alta: 220
    property int trovate: 0
    property int file: 0
    property bool inCorso: false
    property string nota: ""
    property bool daFile: false            // risultati su disco
    property bool conNuovo: false          // con il testo che sostituisce
    property var ultima: null              // la richiesta dei risultati su disco
    signal scelto(var voce)
    signal sostituisci(var file)
    signal chiuso()

    ListModel { id: righe }
    property var _voci: []                 // le occorrenze (il modello ne ha solo l'indice)
    property var _file: []
    property int _giro: 0
    property var _proc: null

    function svuota() {
        _giro++
        if (_proc) { _proc.running = false; _proc.destroy(); _proc = null }
        righe.clear(); _voci = []; _file = []
        trovate = 0; file = 0; nota = ""; inCorso = false; daFile = false; conNuovo = false; ultima = null
    }
    function chiudi() { svuota(); aperto = false; chiuso() }
    // un gruppo: { titolo, uid, percorso }, le sue occorrenze
    function aggiungi(g, l, piu) {
        const nuove = [{ testa: true, titolo: g.titolo, n: l.length + (piu ? "+" : ""), voce: -1, mostra: "" }]
        for (const x of l) {
            _voci.push({ uid: g.uid || 0, percorso: g.percorso || "", s: x.s, e: x.e, riga: x.line, testo: (x.text || "").substr(x.at || 0, x.len || 0) })
            nuove.push({ testa: false, titolo: String(x.line), n: "", voce: _voci.length - 1, mostra: _riga(x) })
        }
        if (g.percorso) _file.push(g.percorso)
        righe.append(nuove)
        trovate += l.length
        file++
    }
    function _riga(x) {
        const c = (k, t) => '<font color="' + k + '">' + Core.esc(t) + "</font>"
        const t = x.text || "", a = x.at || 0, b = a + (x.len || 0)
        let prima = Core.inRiga(t.slice(0, a)).replace(/^[\s→]+/, "")
        if (prima.length > 60) prima = "…" + prima.slice(-60)
        let s = Core.esc(prima) + c(Core.c.maintenance, Core.inRiga(t.slice(a, b), 120) || "∅")
        if (x.r !== undefined) s += "&nbsp;⇒&nbsp;" + c(Core.c.accent, Core.inRiga(x.r, 120) || "∅")
        return s + Core.esc(Core.inRiga(t.slice(b), 160))
    }
    // --- nei file ---------------------------------------------------------------------------
    function cercaFile(richiesta) {
        svuota()
        aperto = true
        daFile = true
        conNuovo = richiesta.replace !== undefined
        ultima = richiesta
        inCorso = true
        _proc = compCerca.createObject(ris, { giro: _giro, dati: JSON.stringify(richiesta) })
        _proc.running = true
    }
    function _arrivato(giro, riga) {
        if (giro !== _giro) return
        let d
        try { d = JSON.parse(riga) } catch (e) { return }
        if (d.done) {
            nota = d.truncated ? Core.tr("ui.ed_r_troppe") : d.count === 0 ? Core.tr("ui.ed_r_nessuna", d.read) : d.skipped ? Core.tr("ui.ed_r_saltati", d.skipped) : ""
        } else if (d.error) nota = d.error
        else aggiungi({ titolo: d.rel, percorso: d.path }, d.matches, d.truncated)
    }
    Component {
        id: compCerca
        Process {
            id: pc
            property int giro: 0
            property string dati: ""
            command: [Core.ctl, "edit", "search"]
            stdinEnabled: true
            onStarted: { write(dati); dati = ""; stdinEnabled = false }
            property string tutto: ""
            stdout: SplitParser { onRead: r => { if (r[0] === "{" && r.length > 1) ris._arrivato(pc.giro, r); else pc.tutto += r + "\n" } }
            onExited: {
                if (pc.giro !== ris._giro) return
                ris.inCorso = false
                // un errore arriva come JSON su più righe
                if (pc.tutto) { try { ris.nota = JSON.parse(pc.tutto).error || "" } catch (e) {} }
            }
        }
    }
    function vai(i) {
        const r = i >= 0 && i < righe.count ? righe.get(i) : null
        if (r && !r.testa) { elenco.currentIndex = i; scelto(_voci[r.voce]) }
    }
    // l'occorrenza dopo o prima nell'elenco
    function passo(d) {
        for (let i = elenco.currentIndex + d; i >= 0 && i < righe.count; i += d) if (!righe.get(i).testa) { vai(i); return }
    }

    visible: aperto
    height: aperto ? Math.max(90, Math.min(alta, parent ? parent.height * 0.6 : alta)) : 0
    color: Core.c.surface
    clip: true
    Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: bordo.containsMouse || bordo.pressed ? 3 : 1; color: bordo.containsMouse ? Core.c.accent : Core.c.inactive_line }
    Item {
        id: testa
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6; leftMargin: 12 }
        height: Core.alto(26)
        Testo {
            anchors { left: parent.left; right: tasti.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
            elide: Text.ElideRight
            text: Core.tr("ui.ed_r_titolo", ris.trovate, ris.file) + (ris.inCorso ? "  …" : "") + (ris.nota ? "  —  " + ris.nota : "")
            color: Core.c.accent
        }
        Row {
            id: tasti
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: 6
            Pulsante {
                visible: ris.daFile && ris.conNuovo && ris.trovate > 0 && !ris.inCorso
                height: Core.alto(26); dimensione: 11; colore: Core.c.critical; contorno: true
                testo: Core.tr("ui.ed_r_sostituisci")
                onPremuto: ris.sostituisci(ris._file)
            }
            Pulsante { height: Core.alto(26); implicitWidth: 32; dimensione: 12; testo: "×"; onPremuto: ris.chiudi() }
        }
    }
    ListView {
        id: elenco
        BarraScorrimento {}
        anchors { left: parent.left; right: parent.right; top: testa.bottom; bottom: parent.bottom; margins: 6; topMargin: 2 }
        clip: true
        model: righe
        currentIndex: -1
        boundsBehavior: Flickable.StopAtBounds
        delegate: Rectangle {
            id: v
            required property int index
            required property bool testa
            required property string titolo
            required property string n
            required property string mostra
            width: elenco.width; height: Core.alto(22)
            color: ListView.isCurrentItem && !testa ? Core.alfa(Core.c.accent, 0.2) : areaV.containsMouse && !testa ? Core.alfa(Core.c.accent, 0.08) : "transparent"
            Testo {
                visible: v.testa
                x: 6; width: parent.width - 20; anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideMiddle; textFormat: Text.PlainText
                text: v.titolo + "  (" + v.n + ")"
                color: Core.c.accent
            }
            Testo {
                visible: !v.testa
                x: 6; width: 52; horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter
                zona: "text"; text: v.titolo; color: Core.c.dim_text
            }
            Testo {
                visible: !v.testa
                x: 70; width: parent.width - x - 14; anchors.verticalCenter: parent.verticalCenter
                zona: "text"; textFormat: Text.StyledText; elide: Text.ElideRight; maximumLineCount: 1
                text: v.mostra
            }
            MouseArea { id: areaV; anchors.fill: parent; hoverEnabled: true; onClicked: { elenco.forceActiveFocus(); ris.vai(v.index) } }
        }
        Keys.onUpPressed: ris.passo(-1)
        Keys.onDownPressed: ris.passo(1)
        Keys.onEscapePressed: ris.chiudi()
        Keys.onReturnPressed: ris.vai(currentIndex)
    }
    // il bordo si trascina
    MouseArea {
        id: bordo
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 6
        hoverEnabled: true
        cursorShape: Qt.SizeVerCursor
        property real y0: 0
        onPressed: m => y0 = m.y
        onPositionChanged: m => { if (pressed) ris.alta = Math.max(90, ris.height - (m.y - y0)) }
    }
}
