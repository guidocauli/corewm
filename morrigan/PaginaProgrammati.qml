// Morrigan — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Scan programmati: li avvia la shell di Core:WM finché la sessione è
// aperta, senza privilegi; se qualcosa cambia arriva una notifica.
import QtQuick

Flickable {
    id: pag
    contentHeight: col.implicitHeight + 20
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    property string tipo: "arp"
    property string profilo: "quick"
    property int ogni: 60
    property string rete: Core.reti.length ? Core.reti[0].cidr : ""
    readonly property var intervalli: [15, 60, 360, 1440, 10080]
    Component.onCompleted: Core.caricaProgrammati()

    function nomeIntervallo(m) { return Core.tr("ui.mr_ogni_" + m) }
    function aggiungi() {
        if (tipo === "ports" && !bersaglio.testo.trim()) { bersaglio.errore = true; return }
        Core.aggiungiProgrammato(tipo, tipo === "arp" ? rete : bersaglio.testo.trim(), profilo, porte.testo.trim(), ogni, notifica.acceso)
        bersaglio.testo = ""
    }

    Column {
        id: col
        width: pag.width
        spacing: 10
        Titoletto { width: parent.width; testo: "ui.mr_sez_programmati" }
        Text {
            width: parent.width
            wrapMode: Text.WordWrap
            text: Core.tr("ui.mr_programmati_aiuto")
            color: Core.c.dim_text
            font.family: Core.fontMono; font.pixelSize: 11
        }

        // --- nuovo ---
        Titoletto { width: parent.width; testo: "ui.mr_nuovo_programmato" }
        Row {
            spacing: 8
            Repeater {
                model: ["arp", "ports", "local"]
                Pulsante {
                    required property var modelData
                    implicitHeight: 28; dimensione: 12
                    accento: pag.tipo === modelData
                    contorno: pag.tipo !== modelData
                    testo: Core.tr("ui.mr_tipo_" + modelData)
                    onPremuto: pag.tipo = modelData
                }
            }
        }
        Tendina {
            visible: pag.tipo === "arp"
            width: 340
            valore: pag.rete
            vuoto: Core.tr("ui.mr_nessuna_rete")
            voci: Core.reti.map(r => ({ id: r.cidr, text: r.interface + " · " + r.cidr }))
            onScelto: v => pag.rete = v
        }
        Row {
            visible: pag.tipo === "ports"
            spacing: 12
            CampoTesto { id: bersaglio; width: 330; etichetta: Core.tr("ui.mr_bersaglio"); onInvio: pag.aggiungi() }
            CampoTesto { id: porte; width: 170; etichetta: Core.tr("ui.mr_porte_opz") }
        }
        Row {
            visible: pag.tipo === "ports"
            spacing: 8
            Repeater {
                model: ["discovery", "quick", "full", "footprint"]
                Pulsante {
                    required property var modelData
                    implicitHeight: 26; dimensione: 12
                    accento: pag.profilo === modelData
                    contorno: pag.profilo !== modelData
                    testo: Core.tr("ui.mr_profilo_" + modelData)
                    onPremuto: pag.profilo = modelData
                }
            }
        }
        Row {
            spacing: 8
            Text { anchors.verticalCenter: parent.verticalCenter; text: Core.tr("ui.mr_frequenza"); color: Core.c.dim_text; font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2; rightPadding: 4 }
            Repeater {
                model: pag.intervalli
                Pulsante {
                    required property var modelData
                    implicitHeight: 26; dimensione: 12
                    accento: pag.ogni === modelData
                    contorno: pag.ogni !== modelData
                    testo: pag.nomeIntervallo(modelData)
                    onPremuto: pag.ogni = modelData
                }
            }
        }
        Row {
            spacing: 18
            Interruttore { id: notifica; y: 3; acceso: true; testo: Core.tr("ui.mr_notifica_cambi") }
            Pulsante { implicitHeight: 30; accento: true; testo: Core.tr("ui.mr_aggiungi"); onPremuto: pag.aggiungi() }
        }

        // --- elenco ---
        Titoletto { width: parent.width; testo: "ui.mr_programmati"; visible: Core.programmati.length > 0 }
        Repeater {
            model: Core.programmati
            Item {
                id: r
                required property var modelData
                width: col.width
                height: 58
                Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Core.c.inactive_line }
                Column {
                    x: 6
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - azioni.width - 20
                    spacing: 2
                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: Core.tr("ui.mr_tipo_" + r.modelData.kind) + (r.modelData.target ? " · " + r.modelData.target : "")
                              + (r.modelData.kind === "ports" ? " · " + Core.tr("ui.mr_profilo_" + (r.modelData.profile || "quick")) : "")
                              + " · " + pag.nomeIntervallo(r.modelData.every)
                        color: r.modelData.enabled ? Core.c.text : Core.c.dim_text
                        font.family: Core.fontTitoli; font.pixelSize: 13
                    }
                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: r.modelData.last && !String(r.modelData.last).startsWith("0001")
                              ? Core.tr("ui.mr_ultimo_giro", Core.quando(r.modelData.last)) + (r.modelData.last_error ? " · " + r.modelData.last_error : "")
                              : Core.tr("ui.mr_mai_eseguito")
                        color: r.modelData.last_error ? Core.c.critical : Core.c.dim_text
                        font.family: Core.fontMono; font.pixelSize: 11
                    }
                }
                Row {
                    id: azioni
                    anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    spacing: 10
                    Interruttore { y: 1; acceso: r.modelData.enabled; testo: Core.tr("ui.mr_attivo"); onCambiato: v => Core.cambiaProgrammato(r.modelData.id, "enabled", v) }
                    Interruttore { y: 1; acceso: r.modelData.notify; testo: Core.tr("ui.mr_notifiche"); onCambiato: v => Core.cambiaProgrammato(r.modelData.id, "notify", v) }
                    Pulsante {
                        implicitHeight: 24; dimensione: 11; contorno: true
                        testo: Core.tr("ui.mr_esegui_ora")
                        enabled: !Core.programmatoInCorso
                        opacity: enabled ? 1 : 0.5
                        onPremuto: Core.eseguiOra(r.modelData.id)
                    }
                    Pulsante {
                        implicitHeight: 24; dimensione: 11; contorno: true
                        colore: Core.c.critical
                        testo: Core.tr("ui.mr_elimina")
                        onPremuto: Core.togliProgrammato(r.modelData.id)
                    }
                }
            }
        }
        Text {
            visible: Core.programmatoInCorso
            text: Core.tr("ui.mr_programmato_in_corso")
            color: Core.c.accent
            font.family: Core.fontMono; font.pixelSize: 11
        }
    }
}
