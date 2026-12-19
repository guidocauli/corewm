// Core:handy — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Testo selezionabile e copiabile: si seleziona con il mouse e si copia con
// Ctrl+C; il tasto destro copia la selezione o, senza selezione, tutto il
// testo. Si usa al posto di Text per valori, elenchi e righe.
import QtQuick

TextEdit {
    id: t
    // compatibilità con Text: il testo troppo lungo si taglia al bordo
    property int elide: Text.ElideNone
    property int maximumLineCount: 0
    readOnly: true
    selectByMouse: true
    // in sola lettura Qt non dà la tastiera alla selezione: senza, niente Ctrl+C
    selectByKeyboard: true
    Keys.onPressed: (e) => { if (e.matches(StandardKey.Copy)) { t.copy(); e.accepted = true } }
    activeFocusOnPress: true
    clip: elide !== Text.ElideNone
    textFormat: TextEdit.PlainText
    selectionColor: Core.alfa(Core.c.accent, 0.45)
    selectedTextColor: Core.c.text
    // una selezione sola alla volta: cliccando altrove sparisce
    onActiveFocusChanged: if (!activeFocus) deselect()
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: {
            const tutto = t.selectedText === ""
            if (tutto) t.selectAll()
            t.copy()
            if (tutto) t.deselect()
        }
    }
}
