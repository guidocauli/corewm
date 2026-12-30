// Core:Zettel — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// I tag di una nota nuova: quelli scelti (un clic li toglie), il campo e una
// riga di suggerimenti, i più usati o quelli che contengono ciò che si
// scrive. Virgola, spazio, Invio o Tab aggiungono; ↑ e ↓ scelgono un
// suggerimento; Backspace a campo vuoto toglie l'ultimo. Invio a campo vuoto
// conferma il dialogo.
import QtQuick

Column {
    id: ct
    property var tag: []
    property alias input: campo.input
    property int scelto: -1
    signal invio()
    signal esci()
    spacing: 7

    // i caratteri di un tag (carattereTag di internal/zk): lettere, cifre, _ - /
    readonly property var reFuori: /[^\w\-\/\u00aa\u00b5\u00ba\u00c0-\u00d6\u00d8-\u00f6\u00f8-\u1fff\u2c00-\u2dff\u3005-\ud7ff\uf900-\ufaff]/
    function metti(l) { tag = l || []; campo.testo = ""; campo.errore = false; scelto = -1 }
    function norma(t) { return t.replace(/^#+/, "").split("/").filter(x => x).join("/") }
    function valido(t) { return t !== "" && !reFuori.test(t) && /[^\d]/.test(t) }
    function aggiungi(t) {
        t = norma(t)
        if (!t) return true
        if (!valido(t)) return false
        if (!tag.some(x => x.toLowerCase() === t.toLowerCase())) tag = tag.concat([t])
        return true
    }
    // ciò che resta nel campo diventa tag; false se non può
    function raccogli() {
        const resto = campo.testo.split(/[\s,;]+/).filter(x => norma(x) && !aggiungi(x))
        campo.testo = resto.join(" ")
        campo.errore = resto.length > 0
        scelto = -1
        return !resto.length
    }
    function togli(i) { tag = tag.filter((x, k) => k !== i); campo.input.forceActiveFocus() }

    readonly property var voci: {
        const q = norma(campo.testo).toLowerCase(), gia = {}
        for (const t of tag) gia[t.toLowerCase()] = true
        const l = Core.tags.filter(x => !gia[x.name] && (!q || x.name.indexOf(q) >= 0))
        const p = x => !q ? 0 : x.name === q ? 3 : x.name.startsWith(q) ? 2 : x.name.indexOf("/" + q) >= 0 ? 1 : 0
        return l.slice().sort((a, b) => p(b) - p(a) || b.count - a.count || a.name.localeCompare(b.name)).slice(0, 12)
    }
    onVociChanged: if (scelto >= voci.length) scelto = -1
    function prendi(i) { const v = voci[i]; if (!v) return; aggiungi(v.name); campo.testo = ""; scelto = -1; campo.input.forceActiveFocus() }

    CampoTesto {
        id: campo
        width: parent.width
        etichetta: Core.tr("ui.zk_tag_nuova")
        onModificato: {
            ct.scelto = -1
            // un separatore chiude il tag (anche incollando un elenco)
            if (/[\s,;]/.test(testo)) Qt.callLater(ct.raccogli)
        }
    }
    // il campo dentro CampoTesto si prende Invio e Backspace: i tasti
    // passano prima di qui (visibile, anche se vuoto: Qt salta gli invisibili)
    Item {
        id: tasti
        Keys.onPressed: ev => {
            ev.accepted = true
            const vuoto = campo.testo.trim() === ""
            switch (ev.key) {
            case Qt.Key_Escape: ct.esci(); return
            case Qt.Key_Down: if (ct.voci.length) ct.scelto = (ct.scelto + 1) % ct.voci.length; return
            case Qt.Key_Up: if (ct.voci.length) ct.scelto = (ct.scelto + ct.voci.length + (ct.scelto < 0 ? 0 : -1)) % ct.voci.length; return
            case Qt.Key_Return: case Qt.Key_Enter:
                if (ct.scelto >= 0) ct.prendi(ct.scelto)
                else if (vuoto) ct.invio()
                else ct.raccogli()
                return
            case Qt.Key_Tab:
                if (ct.scelto >= 0) { ct.prendi(ct.scelto); return }
                if (!vuoto) { ct.raccogli(); return }
                break
            case Qt.Key_Backspace:
                if (campo.testo === "" && ct.tag.length) { ct.togli(ct.tag.length - 1); return }
                break
            }
            ev.accepted = false
        }
    }
    Component.onCompleted: campo.input.Keys.forwardTo = [tasti]
    Text {
        width: parent.width
        visible: campo.errore
        text: Core.tr("ui.zk_tag_sbagliato"); wrapMode: Text.WordWrap
        color: Core.c.critical
        font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
    }

    component Targhetta: Rectangle {
        id: tg
        property string testo: ""
        property string nota: ""
        property bool acceso: false
        property bool pieno: false
        signal premuto()
        readonly property color tinta: Core.coloreTag(testo.toLowerCase())
        width: Math.min(riga.implicitWidth + 16, ct.width); height: Core.alto(24)
        color: Core.alfa(tinta, pieno ? 0.2 : acceso || zona.containsMouse ? 0.25 : 0.06)
        border.width: 1; border.color: acceso ? tinta : Core.alfa(tinta, pieno ? 0.8 : 0.35)
        Accessible.role: Accessible.Button
        Accessible.name: "#" + testo
        Accessible.onPressAction: premuto()
        Row {
            id: riga
            anchors.centerIn: parent
            spacing: 6
            Text {
                text: "#" + tg.testo; color: tg.tinta
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
            Text {
                text: tg.nota; color: Core.c.dim_text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
        }
        MouseArea { id: zona; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tg.premuto() }
    }

    // i tag scelti
    Flow {
        width: parent.width
        spacing: 6
        visible: ct.tag.length > 0
        Repeater {
            model: ct.tag
            Targhetta {
                required property string modelData
                required property int index
                testo: modelData; nota: "×"; pieno: true
                onPremuto: ct.togli(index)
            }
        }
    }
    // i suggerimenti: una riga sola, il dialogo non cambia altezza
    Item {
        id: sugg
        width: parent.width; height: Core.alto(24)
        visible: Core.tags.length > 0
        clip: true
        Row {
            id: filaS
            spacing: 6
            // il suggerimento scelto con le frecce resta in vista
            x: {
                const it = ct.scelto >= 0 ? rs.itemAt(ct.scelto) : null
                return it ? -Math.max(0, it.x + it.width - sugg.width) : 0
            }
            Repeater {
                id: rs
                model: ct.voci
                Targhetta {
                    required property var modelData
                    required property int index
                    testo: modelData.name; nota: String(modelData.count); acceso: index === ct.scelto
                    onPremuto: ct.prendi(index)
                }
            }
        }
    }
}
