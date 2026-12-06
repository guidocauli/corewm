// Morrigan — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Storico: tutti gli scan salvati, dal più recente, con i cambiamenti
// rispetto al precedente; apertura nella sua pagina, report HTML e JSON
// (in Documenti/Morrigan), eliminazione.
import QtQuick

Item {
    id: pag
    property string filtro: ""
    property string daEliminare: ""
    readonly property var elenco: Core.storico.filter(x => !filtro || x.kind === filtro)
    Component.onCompleted: Core.caricaStorico()

    function sintesi(x) {
        if (x.error) return Core.tr("ui.mr_errore") + ": " + x.error
        if (x.kind === "arp") return Core.tr("ui.mr_n_dispositivi", x.devices)
        if (x.kind === "ports") return Core.tr("ui.mr_sintesi_porte", x.hosts, x.open_ports)
            + (x.notes ? " · " + Core.tr("ui.mr_sintesi_note", x.notes) : "")
            + (x.cves ? " · " + Core.tr("ui.mr_sintesi_cve", x.cves, x.cve_critical || 0) : "")
        return Core.tr("ui.mr_sintesi_locale", x.critical, x.warning)
    }

    Column {
        id: testa
        width: parent.width
        spacing: 10
        Titoletto { width: parent.width; testo: "ui.mr_sez_storico" }
        Row {
            spacing: 8
            Repeater {
                model: [{ id: "", k: "ui.mr_tutti" }, { id: "arp", k: "ui.mr_tipo_arp" }, { id: "ports", k: "ui.mr_tipo_ports" }, { id: "local", k: "ui.mr_tipo_local" }]
                Pulsante {
                    required property var modelData
                    implicitHeight: 26
                    dimensione: 12
                    accento: pag.filtro === modelData.id
                    contorno: pag.filtro !== modelData.id
                    testo: Core.tr(modelData.k)
                    onPremuto: pag.filtro = modelData.id
                }
            }
        }
        Text {
            visible: Core.ultimoReport !== ""
            width: parent.width
            elide: Text.ElideMiddle
            text: Core.tr("ui.mr_report_salvato", Core.ultimoReport)
            color: Core.c.dim_text
            font.family: Core.fontMono; font.pixelSize: 11
        }
    }

    ListView {
        id: lista
        anchors { left: parent.left; right: parent.right; top: testa.bottom; topMargin: 12; bottom: parent.bottom }
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: pag.elenco
        delegate: Item {
            id: r
            required property var modelData
            width: lista.width
            height: 46
            Rectangle { anchors.fill: parent; color: zona.containsMouse ? Core.alfa(Core.c.accent, 0.06) : "transparent" }
            Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Core.c.inactive_line }
            MouseArea { id: zona; anchors.fill: parent; hoverEnabled: true; onDoubleClicked: Core.apri(r.modelData.id) }
            Column {
                x: 8
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - azioni.width - 24
                Row {
                    spacing: 10
                    Text { text: Core.quando(r.modelData.started); color: Core.c.text; font.family: Core.fontMono; font.pixelSize: 12 }
                    Text { text: Core.tr("ui.mr_tipo_" + r.modelData.kind); color: Core.c.accent; font.family: Core.fontTitoli; font.pixelSize: 12 }
                    Text { text: r.modelData.target + (r.modelData.profile ? " · " + Core.tr("ui.mr_profilo_" + r.modelData.profile) : ""); color: Core.c.text; font.family: Core.fontMono; font.pixelSize: 12 }
                    Text {
                        text: [r.modelData.privileged ? Core.tr("ui.mr_privilegiato") : "", r.modelData.scheduled ? Core.tr("ui.mr_programmato") : ""].filter(x => x).join(" · ")
                        color: Core.c.dim_text
                        font.family: Core.fontTitoli; font.pixelSize: 11
                    }
                }
                Row {
                    spacing: 10
                    Text {
                        text: pag.sintesi(r.modelData) + " · " + Core.durata(r.modelData.seconds)
                        color: r.modelData.error ? Core.c.critical : Core.c.dim_text
                        font.family: Core.fontMono; font.pixelSize: 11
                    }
                    Text {
                        visible: r.modelData.changes > 0
                        text: Core.tr("ui.mr_n_cambi", r.modelData.changes)
                        color: Core.c.critical
                        font.family: Core.fontMono; font.pixelSize: 11; font.weight: Font.Bold
                    }
                }
            }
            Row {
                id: azioni
                anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                spacing: 6
                Pulsante { implicitHeight: 24; dimensione: 11; contorno: true; testo: Core.tr("ui.mr_apri"); onPremuto: Core.apri(r.modelData.id) }
                Pulsante { implicitHeight: 24; dimensione: 11; contorno: true; testo: "HTML"; onPremuto: Core.report(r.modelData.id, "html", true) }
                Pulsante { implicitHeight: 24; dimensione: 11; contorno: true; testo: "JSON"; onPremuto: Core.report(r.modelData.id, "json", false) }
                Pulsante {
                    implicitHeight: 24; dimensione: 11
                    contorno: pag.daEliminare !== r.modelData.id
                    accento: pag.daEliminare === r.modelData.id
                    colore: Core.c.critical
                    testo: pag.daEliminare === r.modelData.id ? Core.tr("ui.mr_conferma") : Core.tr("ui.mr_elimina")
                    onPremuto: {
                        if (pag.daEliminare === r.modelData.id) { Core.elimina(r.modelData.id); pag.daEliminare = "" }
                        else pag.daEliminare = r.modelData.id
                    }
                }
            }
        }
        Text {
            anchors.centerIn: parent
            visible: lista.count === 0
            text: Core.tr("ui.mr_storico_vuoto")
            color: Core.c.dim_text
            font.family: Core.fontTitoli; font.pixelSize: 13
        }
    }
}
