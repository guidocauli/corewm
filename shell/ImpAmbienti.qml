// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Ambienti: production e test (di serie) più quelli creati qui
// o scritti in hosts.toml ([environment.NOME]). Per ognuno: etichetta,
// colore, conferma prima di connettersi, evidenziazione delle barre del
// titolo; si rinomina e si elimina (spostando gli host che lo usano). Le
// modifiche vanno in hosts.local.toml (corewmctl env-set, env-rename, env-del).
import QtQuick

Flickable {
    BarraScorrimento { fuori: 8 }
    id: imp
    onContentYChanged: Core.segnaScorrimento()
    contentHeight: col.implicitHeight + 24
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    property string aperto: ""          // ambiente con il pannello di modifica
    Component.onCompleted: Core.caricaAmbienti()

    readonly property var tavolozza: {
        const v = []
        for (const c of [Core.c.production, Core.c.test, Core.c.accent, "#ff3b3b", "#ff8a1f", "#ffe14a", "#7dff4a",
                         "#20e3b2", "#2d9bff", "#7a5cff", "#c35cff", "#ffffff"]) {
            const k = String(c).toLowerCase()
            if (v.indexOf(k) < 0) v.push(k)
        }
        return v
    }
    function nome(e) { return e.label || Core.trAmbiente(e.name) }
    function colore(e) { return e.color || (e.name === "production" ? Core.c.production : e.name === "test" ? Core.c.test : Core.c.dim_text) }
    // un comando env-*, poi si rilegge (gli host cambiano colore ed etichetta)
    function fai(argv, poi) {
        Core.invEsegui(argv, c => {
            Core.invCarica()
            if (c === 0 && poi) poi()
        })
    }
    readonly property bool nomeValido: /^[A-Za-z0-9][A-Za-z0-9_.-]{0,39}$/.test(nuovo.testo.trim()) && nuovo.testo.trim() !== "maintenance"
        && !(Core.ambientiDef || []).some(e => e.name.toLowerCase() === nuovo.testo.trim().toLowerCase())
    function crea() {
        const n = nuovo.testo.trim()
        if (!nomeValido) { nuovo.errore = true; return }
        fai(["env-set", n], () => { nuovo.testo = ""; imp.aperto = n })
    }

    component Titolo: Text {
        color: Core.c.dim_text
        font.family: Core.car(10, "titles"); font.pixelSize: Core.px(10, "titles"); font.hintingPreference: Core.nitido(10, "titles"); font.letterSpacing: Core.passo(10, "titles", "", 2)
    }
    component Aiuto: Text {
        wrapMode: Text.Wrap
        color: Core.c.dim_text
        font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
    }

    Column {
        id: col
        x: 4
        width: imp.width - 16
        spacing: 12

        Aiuto { width: parent.width; text: Core.tr("ui.amb_intro") }

        // --- nuovo ambiente -------------------------------------------------------
        Row {
            spacing: 8
            CampoTesto {
                id: nuovo
                width: Math.max(140, Math.min(320, col.width - 140))
                etichetta: Core.tr("ui.amb_nuovo")
                onInvio: imp.crea()
            }
            Pulsante {
                anchors.bottom: nuovo.bottom
                implicitHeight: Core.alto(34); dimensione: 12
                accento: imp.nomeValido
                opacity: imp.nomeValido ? 1 : 0.5
                testo: "+ " + Core.tr("ui.amb_crea")
                onPremuto: imp.crea()
            }
        }
        Aiuto {
            width: parent.width
            text: nuovo.testo.trim() && !imp.nomeValido ? Core.tr("ui.amb_nome_non_valido") : Core.tr("ui.amb_nome_aiuto")
            color: nuovo.testo.trim() && !imp.nomeValido ? Core.c.critical : Core.c.dim_text
        }

        // --- elenco ------------------------------------------------------------------
        Repeater {
            model: Core.ambientiDef || []
            Smussato {
                id: voce
                required property var modelData
                readonly property var e: modelData
                readonly property bool espanso: imp.aperto === e.name
                // si può rinominare o eliminare solo quello che sta in hosts.local.toml
                readonly property bool locale: !e.builtin && e.origin !== "primary" && e.origin !== "both"
                width: col.width
                height: testaV.height + (espanso ? corpo.implicitHeight + 16 : 0) + 16
                smusso: 8
                riempimento: Core.alfa(Core.c.surface, espanso ? 0.8 : 0.5)
                linea: espanso ? Core.alfa(imp.colore(e), 0.8) : Core.c.inactive_line

                // intestazione: colore, nome, etichetta, host, origine
                Item {
                    id: testaV
                    x: 12; y: 8
                    width: parent.width - 24; height: Core.alto(30)
                    Rectangle {
                        id: tassello
                        anchors.verticalCenter: parent.verticalCenter
                        width: 14; height: 14
                        color: imp.colore(voce.e)
                    }
                    Text {
                        id: etV
                        x: 24; anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, parent.width * 0.4)
                        elide: Text.ElideRight
                        text: imp.nome(voce.e).toUpperCase()
                        color: imp.colore(voce.e)
                        font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles", "", 1); font.bold: true
                    }
                    Text {
                        anchors { left: etV.right; leftMargin: 10; right: destraV.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        elide: Text.ElideRight
                        text: voce.e.name + "  ·  " + Core.tr("ui.amb_host", voce.e.hosts)
                              + (voce.e.builtin ? "  ·  " + Core.tr("ui.amb_di_serie") : "")
                              + (voce.e.origin === "primary" || voce.e.origin === "both" ? "  ·  hosts.toml" : "")
                              + (voce.e.confirm ? "  ·  " + Core.tr("ui.amb_conferma_breve") : "")
                        color: Core.c.dim_text
                        font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                    }
                    Text {
                        id: destraV
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        text: voce.espanso ? "▴" : "▾"
                        color: Core.c.dim_text; font.pixelSize: Core.px(12, "titles")
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: imp.aperto = voce.espanso ? "" : voce.e.name
                    }
                }

                // pannello di modifica
                Column {
                    id: corpo
                    visible: voce.espanso
                    x: 12; y: testaV.y + testaV.height + 8
                    width: parent.width - 24
                    spacing: 10

                    // etichetta
                    Row {
                        spacing: 8
                        CampoTesto {
                            id: campoEt
                            width: Math.max(140, Math.min(320, corpo.width - 120))
                            etichetta: Core.tr("ui.amb_etichetta")
                            Component.onCompleted: testo = voce.e.label
                            onInvio: imp.fai(["env-set", voce.e.name, "label=" + testo.trim()])
                        }
                        Pulsante {
                            visible: campoEt.testo.trim() !== voce.e.label
                            anchors.bottom: campoEt.bottom
                            implicitHeight: Core.alto(34); dimensione: 11; accento: true
                            testo: Core.tr("ui.salva")
                            onPremuto: imp.fai(["env-set", voce.e.name, "label=" + campoEt.testo.trim()])
                        }
                    }
                    Aiuto { width: corpo.width; text: Core.tr("ui.amb_etichetta_aiuto", Core.trAmbiente(voce.e.name)) }

                    // colore
                    Titolo { text: Core.tr("ui.inv_colore").toUpperCase() }
                    Flow {
                        width: corpo.width
                        spacing: 6
                        Repeater {
                            model: [""].concat(imp.tavolozza)
                            Item {
                                id: tc
                                required property var modelData
                                readonly property bool scelto: String(voce.e.color).toLowerCase() === modelData
                                width: modelData === "" ? Math.max(60, defT.implicitWidth + 16) : 28; height: Core.alto(24)
                                Rectangle {
                                    anchors.fill: parent
                                    color: tc.modelData || "transparent"
                                    border.width: tc.scelto ? 2 : 1
                                    border.color: tc.scelto ? Core.c.text : Core.c.inactive_line
                                }
                                Text {
                                    id: defT
                                    visible: tc.modelData === ""
                                    anchors.centerIn: parent
                                    text: "Default"
                                    color: tc.scelto ? Core.c.text : Core.c.dim_text
                                    font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: imp.fai(["env-set", voce.e.name, "color=" + tc.modelData])
                                }
                            }
                        }
                        CampoTesto {
                            id: campoCol
                            width: 120
                            etichetta: ""
                            Component.onCompleted: testo = voce.e.color
                            onInvio: if (/^(#[0-9a-fA-F]{6})?$/.test(testo.trim())) imp.fai(["env-set", voce.e.name, "color=" + testo.trim()])
                                     else errore = true
                            onModificato: errore = false
                        }
                    }

                    // conferma e evidenziazione
                    Repeater {
                        model: [["confirm", "ui.amb_conferma", "ui.amb_conferma_aiuto"], ["highlight", "ui.amb_evidenzia", "ui.amb_evidenzia_aiuto"]]
                        Column {
                            id: opz
                            required property var modelData
                            readonly property bool attivo: !!voce.e[modelData[0]]
                            width: corpo.width
                            spacing: 4
                            Titolo { text: Core.tr(opz.modelData[1]).toUpperCase() }
                            Row {
                                spacing: 6
                                Pulsante {
                                    implicitHeight: Core.alto(26); dimensione: 10
                                    accento: opz.attivo; contorno: !opz.attivo
                                    testo: Core.tr("ui.attivo")
                                    onPremuto: if (!opz.attivo) imp.fai(["env-set", voce.e.name, opz.modelData[0] + "=on"])
                                }
                                Pulsante {
                                    implicitHeight: Core.alto(26); dimensione: 10
                                    accento: !opz.attivo; contorno: opz.attivo
                                    testo: Core.tr("ui.disattivo")
                                    onPremuto: if (opz.attivo) imp.fai(["env-set", voce.e.name, opz.modelData[0] + "=off"])
                                }
                            }
                            Aiuto { width: parent.width; text: Core.tr(opz.modelData[2]) }
                        }
                    }

                    // rinomina
                    Row {
                        visible: voce.locale
                        spacing: 8
                        CampoTesto {
                            id: campoNome
                            width: Math.max(140, Math.min(320, corpo.width - 140))
                            etichetta: Core.tr("ui.amb_rinomina")
                            Component.onCompleted: testo = voce.e.name
                            onInvio: rinomina.premuto()
                        }
                        Pulsante {
                            id: rinomina
                            readonly property string nuovoNome: campoNome.testo.trim()
                            readonly property bool valido: nuovoNome !== voce.e.name && /^[A-Za-z0-9][A-Za-z0-9_.-]{0,39}$/.test(nuovoNome)
                                && nuovoNome !== "maintenance" && !(Core.ambientiDef || []).some(x => x.name === nuovoNome)
                            anchors.bottom: campoNome.bottom
                            implicitHeight: Core.alto(34); dimensione: 11
                            accento: valido; opacity: valido ? 1 : 0.5
                            testo: Core.tr("ui.amb_rinomina_fai")
                            onPremuto: if (valido) { const n = nuovoNome; imp.fai(["env-rename", voce.e.name, n], () => imp.aperto = n) }
                        }
                    }
                    Aiuto {
                        visible: !voce.e.builtin && !voce.locale
                        width: corpo.width
                        text: Core.tr("ui.amb_in_hosts_toml")
                    }

                    // elimina, spostando gli host
                    Flow {
                        visible: voce.locale
                        width: corpo.width
                        spacing: 8
                        Tendina {
                            id: dove
                            visible: voce.e.hosts > 0
                            width: 220
                            valore: ""
                            voci: [{ id: "", text: Core.tr("ui.amb_sposta_nessuno") }]
                                .concat((Core.ambientiDef || []).filter(x => x.name !== voce.e.name).map(x => ({ id: x.name, text: Core.tr("ui.amb_sposta_in", imp.nome(x)) })))
                            onScelto: v => valore = v
                        }
                        Pulsante {
                            implicitHeight: Core.alto(30); dimensione: 11
                            contorno: true; colore: Core.c.critical
                            testo: Core.tr("ui.elimina")
                            onPremuto: {
                                const a = ["env-del", voce.e.name]
                                if (voce.e.hosts > 0) a.push.apply(a, dove.valore ? ["--move", dove.valore] : ["--none"])
                                imp.fai(a, () => imp.aperto = "")
                            }
                        }
                        Aiuto {
                            visible: voce.e.hosts > 0
                            width: corpo.width
                            text: Core.tr("ui.amb_elimina_aiuto", voce.e.hosts)
                        }
                    }
                }
            }
        }
    }
}
