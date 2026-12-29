// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Una voce di testo delle Impostazioni: campo, Salva e Ripristina. La chiave
// può essere di una tabella ("ssh.utente"); vuoto toglie la voce.
import QtQuick

Row {
    id: riga
    property string chiave: ""
    property string etichetta: ""
    property alias aiuto: campo.aiuto
    // il campo può restare vuoto (Salva toglie la voce)
    property bool vuotoAmmesso: true
    property bool salvato: true
    property bool carico: false
    spacing: 10
    function ricarica() {
        carico = true
        const v = Core.valoreConfig(chiave)
        campo.testo = (v === undefined || v === null) ? "" : String(v)
        carico = false
        salvato = true
    }
    Component.onCompleted: ricarica()
    onChiaveChanged: ricarica()
    Connections {
        target: Core
        function onConfigChanged() { if (riga.salvato) riga.ricarica() }
    }
    CampoTesto {
        id: campo
        etichetta: riga.etichetta.toUpperCase()
        width: riga.width - salva.width - ripristina.width - 20
        onInvio: salva.premuto()
        onModificato: if (!riga.carico) riga.salvato = false
    }
    Pulsante {
        id: salva
        y: campo.etichetta ? 21 : 0
        accento: !riga.salvato
        testo: riga.salvato ? "✓" : Core.tr("ui.salva")
        implicitWidth: 92
        onPremuto: {
            const t = campo.testo.trim()
            if (t === "" && !riga.vuotoAmmesso) { campo.errore = true; return }
            Core.salvaConfig(riga.chiave, t)
            riga.salvato = true
        }
    }
    Pulsante {
        id: ripristina
        y: salva.y
        testo: Core.tr("ui.ripristina")
        implicitWidth: 112
        onPremuto: { riga.salvato = true; Core.salvaConfig(riga.chiave, "") }
    }
}
