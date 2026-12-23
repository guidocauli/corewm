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
    function tutti(x) { let l = []; for (const c of x.children || []) { l.push(c); l = l.concat(tutti(c)) } return l }
    function trovate() { return f.ed.trovate.map(x => [x.s, x.e]) }
    function sel() { return [te.selectionStart, te.selectionEnd] }

    Component.onCompleted: {
        coda.push(() => { f.avvio([], false, true); return () => Core.uiPronta && !!f.ed })
        const E = () => f.ed
        const casi = () => {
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
        caso("taglia riga", "a\nb¦b\nc", () => E().taglia(), "a\nc")
        caso("taglia ultima riga", "a\nb¦", () => E().taglia(), "a")
        caso("sostituisce righe", "a\nb\nc¦", () => E().sostituisciRighe(1, 2, ["x", "y"]), "a\nx\ny\nc")
        caso("toglie righe in fondo", "a\nb\nc¦", () => E().sostituisciRighe(1, 3, []), "a")
        caso("toglie tutte le righe", "a\nb¦", () => E().sostituisciRighe(0, 2, []), "")
        caso("aggiunge righe in mezzo", "a\nb¦", () => E().sostituisciRighe(1, 1, ["x"]), "a\nx\nb")
        caso("aggiunge righe in fondo", "a\nb¦", () => E().sostituisciRighe(2, 2, ["x", ""]), "a\nb\nx\n")
        }
        casi()
        // --- a capo automatico: le stesse funzioni, poi le righe spezzate
        coda.push(() => { Core.salvaUi("wrap", true); return () => E().avvolgi })
        casi()
        const lunga = "parola ".repeat(20) + "\tfine"
        coda.push(() => { f.impostaLingua("sh"); metti("uno\n" + lunga + "\n\n# tre\n" + "x".repeat(60)); return () => E().html.indexOf("tre") > 0 })
        coda.push(() => {
            uguale("va a capo", [te.lineCount > 8, E().quanteRighe(), E().nRighe, E().vista.contentWidth === E().vista.width], [true, 5, 5, true])
            uguale("righe e posizioni", [0, 1, 2, 3, 4].map(n => E().rigaDi(E().posRiga(n))), [0, 1, 2, 3, 4])
            uguale("a metà della riga spezzata", E().rigaDi(4 + 100), 1)
            const v = E().visive()
            uguale("numeri", E().numeri.split("\n").filter(x => x), ["1", "2", "3", "4", "5"])
            uguale("fette senza buchi", v.map(x => te.getText(x.da + x.c0, x.da + x.c1)).join(""), te.text.replace(/\n/g, ""))
            const testo = E().html.replace(/<br>/g, "").replace(/<[^>]*>/g, "").replace(/\s+/g, "")
            uguale("si disegna tutto", testo, te.text.replace(/\s+/g, ""))
            te.cursorPosition = 4 + 100
            return () => E().riga === 2
        })
        coda.push(() => { uguale("colonna", E().colonna, 101); E().vaiAllaRiga(4); return () => E().riga === 4 })
        coda.push(() => { uguale("frazione di riga", Math.floor(E().rigaAllaY(E().yRiga(1) + E().lh * 2)), 1); te.select(4, 4 + lunga.length); E().trovate = [{ s: 4, e: 4 + lunga.length }]; return () => E().evidenze.length > 3 })
        coda.push(() => { const e = E().evidenze, m = E().vista.width; uguale("evidenze dentro la vista", e.every(x => x.x >= 0 && x.x + x.w <= m + 12), true); uguale("una per riga dello schermo", new Set(e.map(x => x.y)).size, e.length); E().trovate = []; Core.salvaUi("wrap", false); return () => !E().avvolgi && E().html.indexOf("tre") > 0 })
        coda.push(() => { uguale("di nuovo righe intere", te.lineCount, 5); f.impostaLingua("testo") })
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
        // --- confronto
        const dA = () => f.editore(f.iA), dB = () => f.editore(f.iB), cf = () => { for (const c of r.tutti(f)) if (c.blocchi !== undefined && c.portaQui) return c; return null }
        const pronto = () => cf().valido && !cf()._proc
        coda.push(() => { E().carica("a\nporta = 22\nb\nc\nd\ntolta", false); const u = f.scheda.uid; f.nuova(); E().carica("a\nporta = 2222\nb\nnuova\nc\nd", false); f.confronta(u, f.scheda.uid); return () => f.conDiff && pronto() })
        coda.push(() => {
            uguale("tre differenze", cf().blocchi.map(b => [b.a0, b.a1, b.b0, b.b1]), [[1, 2, 1, 2], [3, 3, 3, 4], [5, 6, 6, 6]])
            uguale("di qua", dA().differenze.map(d => [d.tipo, d.pezzi]), [["cambiato", [[1, 8, 10]]], ["aggiunto", []], ["tolto", []]])
            uguale("righe corrispondenti", [cf().corrispondente(2, true), cf().corrispondente(4, true), cf().corrispondente(4, false), cf().corrispondente(1.5, true)], [2, 5, 3, 1.5])
            uguale("affiancati", [dA().visible, dB().visible, dA().x + dA().width < dB().x], [true, true, true])
            cf().porta(1, false); return pronto
        })
        coda.push(() => { uguale("portata a sinistra", dA().campo.text, "a\nporta = 22\nb\nnuova\nc\nd\ntolta"); uguale("ne restano due", cf().blocchi.length, 2); cf().porta(1, true); return pronto })
        coda.push(() => { uguale("portata a destra", dB().campo.text, "a\nporta = 2222\nb\nnuova\nc\nd\ntolta"); dB().campo.insert(0, "x"); uguale("non vale più", cf().valido, false); return pronto })
        coda.push(() => { uguale("si aggiorna scrivendo", cf().blocchi.map(b => [b.a0, b.a1, b.b0, b.b1]), [[0, 2, 0, 2]]); dB().campo.text = dA().campo.text; return pronto })
        coda.push(() => { uguale("uguali", cf().blocchi.length, 0); const l = []; for (let i = 0; i < 300; i++) l.push("riga " + i); dA().carica(l.join("\n"), false); l.splice(100, 0, ...Array(50).fill("in più")); dB().carica(l.join("\n"), false); return null })
        coda.push(() => pronto)
        coda.push(() => { const v = dA().vista; v.contentY = dA().yRiga(200); return () => dB().vista.contentY > 0 })
        coda.push(() => { const m = e => e.rigaAllaY(e.vista.contentY - e.margine + dA().vista.contentY / (dA().vista.contentHeight - dA().vista.height) * e.vista.height); uguale("scorrono insieme", Math.round(m(dB()) - m(dA())), 50); f.chiudiConfronto(); return () => !f.conDiff })
        coda.push(() => { uguale("chiuso", [f.ed.differenze.length, r.tutti(f).filter(c => c.differenze && c.differenze.length).length], [0, 0]) })
        // --- anteprima
        const an = () => { for (const c of r.tutti(f)) if (c.vaiAncora) return c; return null }
        coda.push(() => { f.impostaLingua("markdown"); E().carica("# Uno\n\nciao [b](b.txt)\n\n```sh\necho\n```\n" + "\nriga\n".repeat(200) + "\n## Fondo\n", false); f.impostaVista("split"); return () => an().visible && an()._blocchi.length > 100 })
        coda.push(() => { uguale("blocchi", an()._blocchi.slice(0, 3).map(b => b.tipo), ["titolo", "testo", "codice"]); uguale("accanto", [E().visible, an().x > E().width - 2], [true, true]); an().vaiAncora("fondo"); return () => E().vista.contentY > 1000 })
        coda.push(() => { te.insert(0, "# Zero\n\n"); return () => an()._blocchi[0].md === "# Zero" })
        coda.push(() => { f.impostaVista("preview"); uguale("solo anteprima", [E().visible, an().x], [false, 0]); f.impostaVista("edit"); f.impostaLingua("testo"); uguale("solo testo", [E().visible, an().visible], [true, false]); E().segnaSalvato(te.text); f.chiudi(f.corrente); f.mostra(nomi().indexOf("b.txt")); E().segnaSalvato(te.text) })
        coda.push(() => { f.chiudiAltre(f.corrente); uguale("chiude le altre", nomi(), ["b.txt"]) })
    }
}
