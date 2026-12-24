// Inti — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Editor dei temi: dati del tema, schema, derivazione da primario e
// secondario, tutti i colori, forme, animazioni e caratteri; a destra
// l'anteprima, i contrasti e il salvataggio. Le modifiche restano nella
// bozza di Inti: la shell e ION le vedono solo con Salva e applica (o
// salvando il tema attivo), così non si ridisegna il desktop a ogni passo.
import QtQuick

Item {
    id: ed
    // finestra stretta: modulo e anteprima uno alla volta
    readonly property bool stretto: width < 560
    property bool guarda: false
    readonly property var b: Core.bozza
    // colore aperto nel selettore (uno alla volta)
    property string aperto: ""
    // tema da aprire dopo la conferma (la bozza ha modifiche)
    property string inSospeso: ""

    Component.onCompleted: if (!Core.bozza) Core.apriNellEditor(Core.attivo)

    readonly property var colori: [
        ["background", "ui.in_c_background"], ["surface", "ui.in_c_surface"], ["panel", "ui.in_c_panel"],
        ["inactive_line", "ui.in_c_inactive_line"], ["text", "ui.in_c_text"], ["dim_text", "ui.in_c_dim_text"],
        ["accent", "ui.in_c_accent"], ["critical", "ui.in_c_critical"], ["maintenance", "ui.in_c_maintenance"],
        ["production", "ui.in_c_production"], ["test", "ui.in_c_test"]
    ]
    readonly property var famiglie: Qt.fontFamilies().map(f => ({ id: f, text: f }))

    // riga di un colore: campione, nome, valore; un clic apre il selettore
    component RigaColore: Column {
        id: riga
        property string chiave: ""
        property string nome: ""
        property string valore: ""
        property var alColore: function (c) {}
        width: parent ? parent.width : 300
        spacing: 6
        readonly property bool espansa: ed.aperto === chiave
        Item {
            width: riga.width; height: Core.alto(30)
            Rectangle {
                anchors.fill: parent
                color: area.containsMouse || riga.espansa ? Core.alfa(Core.c.accent, 0.12) : "transparent"
            }
            Rectangle {
                id: campione
                x: 6; width: 40; height: Core.alto(22)
                anchors.verticalCenter: parent.verticalCenter
                color: Core.valido(riga.valore) ? riga.valore : "transparent"
                border.color: Core.c.inactive_line; border.width: 1
            }
            Text {
                anchors { left: campione.right; leftMargin: 12; verticalCenter: parent.verticalCenter }
                text: riga.nome
                color: Core.c.text
                font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
            }
            Text {
                anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                text: riga.valore || Core.tr("ui.in_nessuno")
                color: Core.c.dim_text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: ed.aperto = riga.espansa ? "" : riga.chiave
            }
        }
        Loader {
            active: riga.espansa
            visible: active
            x: 6
            sourceComponent: SelettoreColore {
                width: Math.min(riga.width - 12, 480)
                conContagocce: false
                valore: Core.valido(riga.valore) ? riga.valore : Core.c.accent
                onScelto: c => riga.alColore(c)
            }
        }
    }

    Text {
        visible: !ed.b
        anchors.centerIn: parent
        text: Core.tr("ui.in_ed_carico")
        color: Core.c.dim_text
        font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
    }

    Row {
        id: scelteVista
        visible: ed.stretto && !!ed.b
        spacing: 6
        Pulsante { implicitHeight: Core.alto(30); dimensione: 12; accento: !ed.guarda; testo: Core.tr("ui.in_sez_editor"); onPremuto: ed.guarda = false }
        Pulsante { implicitHeight: Core.alto(30); dimensione: 12; accento: ed.guarda; testo: Core.tr("ui.in_ed_vedi_salva"); onPremuto: ed.guarda = true }
    }

    // --- modulo a sinistra ----------------------------------------------------
    Flickable {
        BarraScorrimento {}
        id: scorri
        visible: !!ed.b && !(ed.stretto && ed.guarda)
        anchors { left: parent.left; top: ed.stretto ? scelteVista.bottom : parent.top; topMargin: ed.stretto ? 12 : 0; bottom: parent.bottom
                  right: ed.stretto ? parent.right : scorriDestra.left; rightMargin: ed.stretto ? 0 : 24 }
        contentHeight: modulo.height + 20
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: modulo
            width: scorri.width - 12
            spacing: 10

            Titoletto { width: parent.width; testo: "ui.in_ed_partenza" }
            Flow {
                width: parent.width
                spacing: 10
                Tendina {
                    width: Math.min(300, parent.width)
                    voci: Core.temi.map(t => ({ id: t.name, text: (t.title || t.name) + (t.user ? "" : " · " + Core.tr("ui.in_di_serie")) }))
                    valore: Core.bozzaOrigine
                    onScelto: s => { if (Core.modificata && s !== Core.bozzaOrigine) ed.inSospeso = s; else if (s !== Core.bozzaOrigine) Core.apriNellEditor(s) }
                }
                Pulsante {
                    implicitHeight: Core.alto(34); dimensione: 12
                    testo: Core.tr("ui.in_ed_attivo")
                    onPremuto: { if (Core.modificata) ed.inSospeso = Core.attivo; else Core.apriNellEditor(Core.attivo) }
                }
            }
            Flow {
                visible: ed.inSospeso !== ""
                width: parent.width
                spacing: 10
                Text {
                    width: Math.min(implicitWidth, parent.width); wrapMode: Text.WordWrap
                    height: Math.max(Core.alto(28), implicitHeight); verticalAlignment: Text.AlignVCenter
                    text: Core.tr("ui.in_ed_perdi")
                    color: Core.c.maintenance
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                }
                Pulsante {
                    implicitHeight: Core.alto(28); dimensione: 11
                    colore: Core.c.critical; accento: true
                    testo: Core.tr("ui.in_ed_apri_comunque")
                    onPremuto: { const s = ed.inSospeso; ed.inSospeso = ""; Core.apriNellEditor(s) }
                }
                Pulsante {
                    implicitHeight: Core.alto(28); dimensione: 11
                    testo: Core.tr("ui.in_annulla")
                    onPremuto: ed.inSospeso = ""
                }
            }
            Text {
                visible: Core.bozzaDiSerie
                width: parent.width
                wrapMode: Text.WordWrap
                text: Core.tr("ui.in_ed_di_serie")
                color: Core.c.dim_text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }

            Titoletto { width: parent.width; testo: "ui.in_ed_dati" }
            CampoTesto {
                id: titolo
                width: parent.width
                etichetta: Core.tr("ui.in_ed_titolo")
                onModificato: Core.metti(null, "title", testo)
            }
            Row {
                width: parent.width
                spacing: 10
                CampoTesto {
                    id: autore
                    width: (parent.width - 10) / 2
                    etichetta: Core.tr("ui.in_ed_autore")
                    onModificato: Core.metti(null, "author", testo)
                }
                CampoTesto {
                    id: descrizione
                    width: (parent.width - 10) / 2
                    etichetta: Core.tr("ui.in_ed_descrizione")
                    onModificato: Core.metti(null, "description", testo)
                }
            }
            // i campi si riscrivono quando arriva un tema, non a ogni tasto
            Connections {
                target: Core
                function onCaricataChanged() { ed.riempi() }
            }

            Titoletto { width: parent.width; testo: "ui.in_ed_schema" }
            Row {
                spacing: 8
                Repeater {
                    model: [["dark", "ui.in_ed_scuro"], ["light", "ui.in_ed_chiaro"]]
                    Pulsante {
                        required property var modelData
                        implicitHeight: Core.alto(30); dimensione: 12
                        accento: ed.b && ed.b.scheme === modelData[0]
                        testo: Core.tr(modelData[1])
                        onPremuto: Core.metti(null, "scheme", modelData[0])
                    }
                }
            }
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                text: Core.tr("ui.in_ed_schema_aiuto")
                color: Core.c.dim_text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }

            Titoletto { width: parent.width; testo: "ui.in_ed_derivazione" }
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                text: Core.tr("ui.in_ed_derivazione_aiuto")
                color: Core.c.dim_text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
            RigaColore {
                chiave: "primary"
                nome: Core.tr("ui.in_c_primary")
                valore: ed.b ? (ed.b.colors.primary || "") : ""
                alColore: c => Core.deriva(c, "")
            }
            RigaColore {
                chiave: "secondary"
                nome: Core.tr("ui.in_c_secondary")
                valore: ed.b ? (ed.b.colors.secondary || "") : ""
                alColore: c => Core.deriva("", c)
            }

            Titoletto { width: parent.width; testo: "ui.in_ed_colori" }
            Repeater {
                model: ed.colori
                RigaColore {
                    required property var modelData
                    chiave: modelData[0]
                    nome: Core.tr(modelData[1])
                    valore: ed.b ? (ed.b.colors[modelData[0]] || "") : ""
                    alColore: c => Core.metti("colors", modelData[0], c)
                }
            }

            Titoletto { width: parent.width; testo: "ui.in_ed_forme" }
            Regolatore {
                width: parent.width
                etichetta: Core.tr("ui.in_ed_fessura")
                minimo: 0; massimo: 64; unita: " px"
                valore: ed.b ? ed.b.shapes.gap : 0
                onCambiato: v => Core.metti("shapes", "gap", Math.round(v))
            }
            Regolatore {
                width: parent.width
                etichetta: Core.tr("ui.in_ed_linea")
                minimo: 1; massimo: 8; unita: " px"
                valore: ed.b ? ed.b.shapes.line : 1
                onCambiato: v => Core.metti("shapes", "line", Math.round(v))
            }
            Regolatore {
                width: parent.width
                etichetta: Core.tr("ui.in_ed_smusso")
                minimo: 0; massimo: 32; unita: " px"
                valore: ed.b ? ed.b.shapes.bevel : 0
                onCambiato: v => Core.metti("shapes", "bevel", Math.round(v))
            }
            Regolatore {
                width: parent.width
                etichetta: Core.tr("ui.in_ed_trasparenza")
                minimo: 0; massimo: 0.9; passo: 0.05; fattore: 100; unita: "%"
                valore: ed.b ? (ed.b.shapes.transparency || 0) : 0
                onCambiato: v => Core.metti("shapes", "transparency", v)
            }
            Titoletto { width: parent.width; testo: "ui.in_ed_animazioni" }
            Regolatore {
                width: parent.width
                etichetta: Core.tr("ui.in_ed_durata")
                minimo: 0; massimo: 1000; passo: 10; unita: " ms"
                valore: ed.b ? ed.b.shapes.animation_ms : 0
                onCambiato: v => Core.metti("shapes", "animation_ms", Math.round(v))
            }
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                text: Core.tr("ui.in_ed_durata_aiuto")
                color: Core.c.dim_text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
            Interruttore {
                testo: Core.tr("ui.in_ed_particelle")
                acceso: ed.b ? !!ed.b.shapes.particles : false
                onCambiato: v => Core.metti("shapes", "particles", v)
            }

            Titoletto { width: parent.width; testo: "ui.in_ed_caratteri" }
            Row {
                width: parent.width
                spacing: 10
                Column {
                    width: (parent.width - 10) / 2
                    spacing: 5
                    Text { text: Core.tr("ui.in_ed_car_titoli"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2) }
                    Tendina {
                        width: parent.width
                        voci: ed.famiglie
                        valore: ed.b ? ed.b.fonts.titles : ""
                        vuoto: ed.b ? ed.b.fonts.titles : ""
                        onScelto: s => Core.metti("fonts", "titles", s)
                    }
                }
                Column {
                    width: (parent.width - 10) / 2
                    spacing: 5
                    Text { text: Core.tr("ui.in_ed_car_mono"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2) }
                    Tendina {
                        width: parent.width
                        voci: ed.famiglie
                        valore: ed.b ? ed.b.fonts.mono : ""
                        vuoto: ed.b ? ed.b.fonts.mono : ""
                        onScelto: s => Core.metti("fonts", "mono", s)
                    }
                }
            }
        }
    }

    function riempi() {
        if (!Core.bozza) return
        titolo.testo = Core.bozza.title || ""
        autore.testo = Core.bozza.author || ""
        descrizione.testo = Core.bozza.description || ""
        aperto = ""
    }
    // la pagina si apre con un tema già nella bozza
    Timer { interval: 0; running: true; onTriggered: ed.riempi() }

    // --- anteprima e salvataggio a destra ---------------------------------------
    Flickable {
        BarraScorrimento {}
        id: scorriDestra
        visible: !!ed.b && (!ed.stretto || ed.guarda)
        anchors { right: parent.right; top: ed.stretto ? scelteVista.bottom : parent.top; topMargin: ed.stretto ? 12 : 0; bottom: parent.bottom }
        width: ed.stretto ? ed.width : Math.min(460, ed.width * 0.45)
        contentHeight: destra.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: destra
            width: scorriDestra.width - (scorriDestra.contentHeight > scorriDestra.height ? 12 : 0)
            spacing: 10
            Titoletto { width: parent.width; testo: "ui.in_ed_anteprima" }
            Anteprima {
                width: parent.width; height: 320
                t: ed.b
            }
            // contrasti WCAG: 4,5 per il testo, 3 per testo secondario e accento
            Repeater {
                model: [["text", "background", 4.5, "ui.in_ct_testo"], ["dim_text", "background", 3, "ui.in_ct_secondario"],
                        ["accent", "background", 3, "ui.in_ct_accento"], ["text", "panel", 4.5, "ui.in_ct_pannello"],
                        ["critical", "background", 3, "ui.in_ct_critico"]]
                Item {
                    required property var modelData
                    readonly property real valore: ed.b ? Core.contrasto(ed.b.colors[modelData[0]], ed.b.colors[modelData[1]]) : 0
                    readonly property bool basso: valore < modelData[2]
                    width: destra.width; height: Core.alto(18)
                    Text {
                        text: Core.tr(parent.modelData[3])
                        color: Core.c.dim_text
                        font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                    }
                    Text {
                        anchors.right: parent.right
                        text: parent.valore.toFixed(1) + ":1" + (parent.basso ? "  " + Core.tr("ui.in_ct_basso") : "")
                        color: parent.basso ? Core.c.maintenance : Core.c.text
                        font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                    }
                }
            }
            Item { width: 1; height: 4 }
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                text: Core.modificata ? Core.tr("ui.in_ed_modificato") : (Core.bozzaDi ? Core.tr("ui.in_ed_salvato_come", Core.bozzaDi) : "")
                color: Core.modificata ? Core.c.maintenance : Core.c.dim_text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
            Flow {
                width: parent.width
                spacing: 8
                Pulsante {
                    visible: Core.bozzaDi !== ""
                    implicitHeight: Core.alto(32); dimensione: 12
                    accento: Core.modificata
                    testo: Core.tr("ui.in_ed_salva")
                    onPremuto: Core.salvaBozza(false, false)
                }
                Pulsante {
                    implicitHeight: Core.alto(32); dimensione: 12
                    accento: Core.modificata && Core.bozzaDi === ""
                    testo: Core.tr("ui.in_ed_salva_nuovo")
                    onPremuto: Core.salvaBozza(true, false)
                }
                Pulsante {
                    implicitHeight: Core.alto(32); dimensione: 12
                    testo: Core.tr(Core.bozzaDi !== "" ? "ui.in_ed_salva_applica" : "ui.in_ed_salva_nuovo_applica")
                    onPremuto: Core.salvaBozza(false, true)
                }
                Pulsante {
                    visible: Core.modificata
                    implicitHeight: Core.alto(32); dimensione: 12
                    testo: Core.tr("ui.in_ed_ripristina")
                    onPremuto: Core.apriNellEditor(Core.bozzaOrigine)
                }
            }
        }
    }
}
