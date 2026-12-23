//@ pragma NativeTextRendering
// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Prova delle funzioni di Core:Edit dentro la sua finestra (tests/edit.sh lo
// mette al posto di shell.qml): ogni caso prepara un testo, chiama la
// funzione e confronta; l'ultima riga dice quanti sono andati male.
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    id: r
    readonly property string dir: Quickshell.env("EDIT_PROVA")
    property int ok: 0
    property int male: 0
    property var coda: []
    function uguale(nome, ho, voglio) {
        const a = JSON.stringify(ho), b = JSON.stringify(voglio)
        if (a === b) { ok++; return }
        male++
        console.log("MALE", nome, "\n   ho    ", a, "\n   voglio", b)
    }
    FloatingWindow {
        implicitWidth: 1000; implicitHeight: 700
        Finestra { id: f; anchors.fill: parent; attiva: true }
    }
    // i passi in fila; un passo che aspetta restituisce la condizione
    property var _attesa: null
    property int _giri: 0
    Timer {
        interval: 40; repeat: true; running: true
        onTriggered: {
            if (r._attesa) {
                if (!r._attesa() && ++r._giri < 150) return
                if (r._giri >= 150) { r.male++; console.log("MALE tempo scaduto prima di", r.coda.length) }
                r._attesa = null; r._giri = 0
                return
            }
            if (!r.coda.length) { stop(); console.log("FINE ok=" + r.ok + " male=" + r.male); Qt.quit(); return }
            const p = r.coda.shift()
            try { r._attesa = p() || null } catch (e) { r.male++; console.log("MALE eccezione", e, e.stack) }
        }
    }
    readonly property var te: f.ed ? f.ed.campo : null
    readonly property var ric: { for (const c of f.children) if (c.ambito !== undefined) return c; return null }
    // testo con la selezione fra ‹ e ›, il cursore è ¦
    function metti(t) {
        const a = t.indexOf("‹"), b = t.indexOf("›") - 1, c = t.indexOf("¦")
        f.ed.carica(t.replace(/[‹›¦]/g, ""), false)
        if (a >= 0) te.select(a, b); else if (c >= 0) te.cursorPosition = c
    }
    // t → fn → vuole; poi un solo Annulla torna com'era
    function caso(nome, t, fn, vuole) {
        coda.push(() => { metti(t); return null })
        coda.push(() => {
            const prima = te.text
            fn()
            uguale(nome, te.text, vuole)
            if (te.text !== prima) { te.undo(); uguale(nome + " (annulla)", te.text, prima) }
        })
    }
    function opzioni(o) { for (const k of ["search_regex", "search_case", "search_word", "search_extended"]) Core.salvaUi(k, !!o[k.slice(7)]) }
    function cerca(o, testo, con) {
        opzioni(o)
        ric.apri(con !== undefined)
        ric.scriviCerca(testo)
        if (con !== undefined) ric.scriviSostituto(con)
    }
    function trovate() { return f.ed.trovate.map(x => [x.s, x.e]) }
    function sel() { return [te.selectionStart, te.selectionEnd] }

    Component.onCompleted: {
        coda.push(() => { f.avvio([], false, true); return () => Core.uiPronta && !!f.ed })
        const E = () => f.ed
        caso("ordina", "c\na\nb\n¦", () => E().ordina(""), "a\nb\nc\n")
        caso("ordina selezione", "z\n‹c\na›\nb", () => E().ordina(""), "z\na\nc\nb")
        caso("ordina indietro", "a\nc\nb¦", () => E().ordina("indietro"), "c\nb\na")
        caso("ordina numeri", "x10\nx9\nsenza\nx-1¦", () => E().ordina("numeri"), "x-1\nx9\nx10\nsenza")
        caso("inverti", "a\nb\nc\n¦", () => E().inverti(), "c\nb\na\n")
        caso("doppie", "a\nb\na\nb\nc¦", () => E().togliDoppie(), "a\nb\nc")
        caso("vuote", "a\n\n  \nb\n¦", () => E().togliVuote(), "a\nb\n")
        caso("spazi in fondo", "a  \nb\t\n c¦", () => E().togliSpaziFine(), "a\nb\n c")
        caso("tab in spazi", "\ta\tb¦", () => E().tabInSpazi(), "    a   b")
        caso("spazi in tab", "      a  b\n    c¦", () => E().spaziInTab(), "\t  a  b\n\tc")
        caso("unisci", "a  ¦\n   b\nc", () => E().unisciRighe(), "a b\nc")
        caso("unisci selezione", "‹a\nb\n\nc›\nd", () => E().unisciRighe(), "a b c\nd")
        caso("maiuscole", "uno ‹due› tre", () => E().maiuscole("su"), "uno DUE tre")
        caso("minuscole parola", "uno DU¦E tre", () => E().maiuscole("giu"), "uno due tre")
        caso("iniziali", "‹l'uomo che è qui›", () => E().maiuscole("iniziali"), "L'uomo Che È Qui")
        caso("scambia", "‹aB cD›", () => E().maiuscole("inverti"), "Ab Cd")
        caso("duplica riga", "a\nb¦\nc", () => E().duplica(), "a\nb\nb\nc")
        caso("duplica selezione", "a‹bc›d", () => E().duplica(), "abcbcd")
        caso("cancella riga", "a\nb¦\nc", () => E().cancellaRiga(), "a\nc")
        caso("cancella ultima", "a\nb¦", () => E().cancellaRiga(), "a")
        caso("riga su", "a\nb¦\nc", () => E().spostaRighe(true), "b\na\nc")
        caso("riga giù", "a¦\nb\nc", () => E().spostaRighe(false), "b\na\nc")
        caso("riga giù in fondo", "a\nb¦", () => E().spostaRighe(false), "a\nb")
        caso("rientra", "‹a\nb›", () => E().rientra(true), "    a\n    b")
        caso("esci dal rientro", "‹    a\n\tb›", () => E().rientra(false), "a\nb")
        caso("a capo su selezione", "    a‹bc›d", () => E().aCapo(), "    a\n    d")
        caso("a capo fra graffe", "x {¦}", () => E().aCapo(), "x {\n    \n}")
        caso("colonna testo", "‹ab\nc\ndef›", () => E().colonnaTesto({ numeri: false, testo: "# " }), "# ab\n# c\n# def")
        caso("colonna numeri", "a‹b\n\ncd›", () => E().colonnaTesto({ numeri: true, da: 9, passo: 1, zeri: true }), "a09b\n 10\nc11d")
        coda.push(() => { metti("f(a[1], {b: (2)})¦"); return null })
        coda.push(() => { uguale("parentesi", E().parentesi(), [16, 1]); te.cursorPosition = 0; uguale("nessuna parentesi", E().parentesi(), null) })
        // senza colori si vede anche l'ultima riga
        coda.push(() => { metti("prima\nultima"); return null })
        coda.push(() => { uguale("ultima riga disegnata", E().html.indexOf("ultima") >= 0, true); te.insert(te.length, " nuova"); return null })
        coda.push(() => { uguale("ultima riga mentre si scrive", E().html.indexOf("nuova") >= 0, true) })
        // segnalibri che seguono le righe
        coda.push(() => { metti("1\n2\n3\n4\n5"); E().segnalibri = []; E().segna(2); E().segna(4); return null })
        coda.push(() => { te.insert(0, "x\ny\n"); return null })
        coda.push(() => { uguale("segnalibri giù", E().segnalibri, [4, 6]); te.remove(0, 4); return null })
        coda.push(() => { uguale("segnalibri su", E().segnalibri, [2, 4]); te.remove(4, 6); return null })
        coda.push(() => { uguale("segnalibro sotto una riga tolta", E().segnalibri, [2, 3]); E().segnalibri = [] })
        // ricerca
        const valida = () => ric.valida && !ric.inCorso
        coda.push(() => { metti("uno due\nUno tre uno¦"); te.cursorPosition = 0; cerca({}, "uno"); return valida })
        coda.push(() => { uguale("trovate", trovate(), [[0, 3], [8, 11], [16, 19]]); uguale("prima", sel(), [0, 3]); ric.trova(true); uguale("dopo", sel(), [8, 11]); ric.trova(true); ric.trova(true); uguale("ricomincia", sel(), [0, 3]); ric.trova(false); uguale("indietro", sel(), [16, 19]); uguale("quale", ric.qui, 2) })
        coda.push(() => { cerca({ case: true }, "Uno"); return valida })
        coda.push(() => { uguale("maiuscole contano", trovate(), [[8, 11]]) })
        coda.push(() => { cerca({ regex: true }, "("); return () => ric.errore !== "" })
        coda.push(() => { uguale("espressione sbagliata", [ric.valida, ric.errore !== ""], [false, true]) })
        coda.push(() => { metti("nome=uno\nnome=due"); cerca({ regex: true }, "(?<=nome=)(?<v>\\w+)", "<${v}>"); return valida })
        coda.push(() => { uguale("gruppi", E().trovate.map(x => [x.r, x.g[0].n]), [["<uno>", "v"], ["<due>", "v"]]); ric.sostituisci(); return valida })
        coda.push(() => { uguale("sostituisce una", te.text, "nome=<uno>\nnome=due"); uguale("e va alla prossima", sel(), [16, 19]); ric.sostituisci(); return valida })
        coda.push(() => { uguale("sostituisce l'altra", te.text, "nome=<uno>\nnome=<due>") })
        coda.push(() => { metti("a\nb\nc"); cerca({ regex: true }, "^", "# "); return valida })
        coda.push(() => { ric.sostituisciTutte(); return () => te.text !== "a\nb\nc" })
        coda.push(() => { uguale("inizio riga", te.text, "# a\n# b\n# c"); te.undo(); uguale("inizio riga (annulla)", te.text, "a\nb\nc") })
        coda.push(() => { metti("x x\n‹x x\nx›\nx"); cerca({}, "x", "yy"); return valida })
        coda.push(() => { uguale("nella selezione", [ric.nellaSelezione, trovate()], [true, [[4, 5], [6, 7], [8, 9]]]); ric.sostituisciTutte(); return () => te.text.indexOf("y") >= 0 })
        coda.push(() => { uguale("solo nella selezione", te.text, "x x\nyy yy\nyy\nx"); ric.selezione(false) })
        coda.push(() => { metti("a\tb\tc"); cerca({ extended: true }, "\\t", "\\n"); return valida })
        coda.push(() => { ric.sostituisciTutte(); return () => te.text.indexOf("\t") < 0 })
        coda.push(() => { uguale("sequenze", te.text, "a\nb\nc"); ric.chiudi(); uguale("chiusa", trovate(), []) })
        // il testo cambia con la barra aperta: si ricerca da sé
        coda.push(() => { metti("ab ab"); cerca({}, "ab"); return valida })
        coda.push(() => { te.insert(0, "ab "); uguale("non vale più", ric.valida, false); return valida })
        coda.push(() => { uguale("ricercate", trovate().length, 3); ric.chiudi() })
        // cerca la selezione
        coda.push(() => { metti("foo.x fooxx ‹foo.x›"); te.select(0, 5); ric.cercaSelezione(true); return valida })
        coda.push(() => { uguale("cerca la selezione", sel(), [12, 17]) })
        // schede
        coda.push(() => { E()._modificato = false; f.apri("", dir + "/a.txt"); return () => f.scheda && f.scheda.percorso === dir + "/a.txt" && f.scheda.caricato })
        coda.push(() => { f.apri("", dir + "/b.txt"); return () => f.scheda.percorso === dir + "/b.txt" && f.scheda.caricato })
        coda.push(() => { f.apri("", dir + "/c.txt"); return () => f.scheda.percorso === dir + "/c.txt" && f.scheda.caricato })
        const nomi = () => { const l = []; for (let i = 0; f.schedaA(i); i++) l.push(Core.nomeBase(f.schedaA(i).percorso)); return l }
        coda.push(() => {
            const n = nomi().filter(x => x)
            uguale("aperte", n, ["a.txt", "b.txt", "c.txt"])
            const da = nomi().indexOf("c.txt"), a = nomi().indexOf("a.txt")
            f.sposta(da, a)
            uguale("spostata", nomi().filter(x => x), ["c.txt", "a.txt", "b.txt"])
            uguale("resta la corrente", [Core.nomeBase(f.scheda.percorso), te.text], ["c.txt", "terzo\n"])
            f.mostra(nomi().indexOf("b.txt"))
            uguale("editor della scheda", te.text, "secondo\n")
            f.chiudi(f.corrente)
            uguale("chiusa", nomi().filter(x => x), ["c.txt", "a.txt"])
            f.riapriChiusa()
            return () => f.scheda.percorso === dir + "/b.txt" && f.scheda.caricato
        })
        coda.push(() => { uguale("riaperta", te.text, "secondo\n"); te.insert(0, "x"); return () => E().modificato })
        coda.push(() => { f.salva(f.corrente); return () => !E().modificato })
        coda.push(() => { uguale("salvata", f.scheda.avviso, ""); f.salvaSessione(); uguale("sessione", Core.ui.session.map(x => Core.nomeBase(x.path)), ["c.txt", "a.txt", "b.txt"]) })
        coda.push(() => { f.chiudiAltre(f.corrente); uguale("chiude le altre", nomi(), ["b.txt"]) })
    }
}
