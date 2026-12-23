// Core:Cal — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Agenda: i giorni del periodo con qualcosa in programma, uno sotto l'altro.
// Con la ricerca mostra i risultati (in tutti i calendari) per data.
import QtQuick

Item {
    id: v
    required property var finestra
    readonly property bool ricerca: !!finestra.cerca.trim()
    // righe: { giorno: Date } per le intestazioni, { e } per gli elementi
    readonly property var righe: {
        if (!visible) return []
        const out = []
        if (ricerca) {
            const senza = [], perData = {}
            for (const e of finestra.risultati) {
                const s = Core.inizioDi(e)
                if (!s) { senza.push(e); continue }
                const k = Core.giornoIso(s)
                ;(perData[k] = perData[k] || []).push(e)
            }
            for (const k of Object.keys(perData).sort()) {
                out.push({ giorno: Core.leggiData(k) })
                for (const e of Core.ordina(perData[k])) out.push({ e: e })
            }
            if (senza.length) {
                out.push({ titolo: Core.tr("ui.cal_senza_data") })
                for (const e of senza) out.push({ e: e })
            }
            return out
        }
        for (let i = 0; i < finestra.giorni; i++) {
            const g = Core.piuGiorni(finestra.inizio, i)
            const l = Core.ordina(Core.delGiorno(Core.elementi, g))
            if (!l.length) continue
            out.push({ giorno: g })
            for (const e of l) out.push({ e: e })
        }
        return out
    }

    Text {
        anchors.centerIn: parent
        visible: v.righe.length === 0
        text: v.ricerca ? Core.tr("ui.cal_nessun_risultato") : Core.tr("ui.cal_niente_in_programma")
        color: Core.c.dim_text
        font.family: Core.car(14, "titles"); font.pixelSize: Core.px(14, "titles"); font.hintingPreference: Core.nitido(14, "titles"); font.letterSpacing: Core.passo(14, "titles")
    }
    ListView {
        BarraScorrimento {}
        id: elenco
        anchors { fill: parent; margins: 14 }
        clip: true
        model: v.righe
        boundsBehavior: Flickable.StopAtBounds
        reuseItems: true
        delegate: Item {
            id: riga
            required property var modelData
            readonly property var e: modelData.e || null
            width: elenco.width
            height: e ? 46 : 40
            // intestazione del giorno
            Text {
                visible: !riga.e
                anchors { left: parent.left; bottom: parent.bottom; bottomMargin: 6 }
                text: riga.modelData.titolo || (riga.modelData.giorno ? Core.cap(Core.dataLunga(riga.modelData.giorno)) : "")
                color: riga.modelData.giorno && riga.modelData.giorno.getTime() === v.finestra.oggi.getTime() ? Core.c.accent : Core.c.text
                font.family: Core.car(14, "titles"); font.pixelSize: Core.px(14, "titles"); font.hintingPreference: Core.nitido(14, "titles"); font.letterSpacing: Core.passo(14, "titles", "", 1); font.weight: Font.Bold
            }
            Rectangle {
                visible: !riga.e
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: 1; color: Core.c.inactive_line
            }
            // elemento
            Rectangle {
                visible: !!riga.e
                anchors { fill: parent; topMargin: 3; bottomMargin: 3 }
                color: am.containsMouse ? Core.alfa(Core.c.accent, 0.08) : "transparent"
                Rectangle { width: 4; height: parent.height; color: riga.e ? Core.coloreDi(riga.e) : "transparent" }
                Text {
                    id: quando
                    x: 16; width: 120
                    anchors.verticalCenter: parent.verticalCenter
                    text: riga.e ? (riga.e.type === "todo" ? (Core.fatta(riga.e) ? "☑ " : "☐ ") + Core.orario(riga.e) : Core.orario(riga.e)) : ""
                    color: Core.c.dim_text; elide: Text.ElideRight
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                }
                Column {
                    anchors { left: quando.right; leftMargin: 10; right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    Text {
                        width: parent.width; elide: Text.ElideRight
                        text: riga.e ? riga.e.summary : ""
                        color: Core.c.text
                        font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                        font.strikeout: !!riga.e && Core.fatta(riga.e)
                    }
                    Text {
                        width: parent.width; elide: Text.ElideRight
                        text: riga.e ? [riga.e.location, riga.e.calendar_name].filter(x => x).join(" · ") : ""
                        color: Core.c.dim_text
                        font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
                    }
                }
                MouseArea { id: am; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (riga.e) v.finestra.apri(riga.e) }
            }
        }
    }
}
