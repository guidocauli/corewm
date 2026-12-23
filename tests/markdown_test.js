// prove di edit/Markdown.js — Guido Cauli <guido.cauli@gmail.com>
// node tests/markdown_test.js
const fs = require("fs")
const src = fs.readFileSync(__dirname + "/../edit/Markdown.js", "utf8").replace(/^\.pragma library\n/, "") + "\nmodule.exports = { blocchi, inLinea, ancora }"
const m = new module.constructor(); m._compile(src, "Markdown.js"); const M = m.exports
let err = 0
const ok = (n, a, b) => { a = JSON.stringify(a); b = JSON.stringify(b); if (a !== b) { err++; console.log("MALE", n, "\n  ho    ", a, "\n  voglio", b) } }
const T = t => M.blocchi(t).map(b => b.tipo + "@" + b.riga + "+" + b.righe)
ok("semplice", T("# Uno\n\nciao\na te\n\n- a\n- b\n\n  sotto\n\n- c\n\nfine"), ["titolo@0+1", "testo@2+2", "testo@5+6", "testo@12+1"])
ok("codice", M.blocchi("a\n```go x\nfunc\n\n# no\n```\nb").map(b => [b.tipo, b.md, b.info]), [["testo", "a", ""], ["codice", "func\n\n# no", "go"], ["testo", "b", ""]])
ok("codice aperto", T("```\na\nb"), ["codice@0+3"])
ok("rientrato", M.blocchi("    a\n\n\tb\n\nc").map(b => [b.tipo, b.md]), [["codice", "a\n\nb"], ["testo", "c"]])
ok("frontmatter", T("---\nx: 1\n---\nciao"), ["dati@0+3", "testo@3+1"])
ok("linea", T("a\n\n---\n\nb"), ["testo@0+1", "linea@2+1", "testo@4+1"])
ok("sottolineato", M.blocchi("Titolo mio\n====\n\nAltro\n---").map(b => [b.tipo, b.md, b.info]), [["titolo", "# Titolo mio", "titolo-mio"], ["titolo", "## Altro", "altro"]])
ok("tabella", T("| a | b |\n|---|---|\n| 1 | 2 |\n\nx"), ["testo@0+3", "testo@4+1"])
ok("citazione", M.blocchi("> a\n> b\n\nc").map(b => [b.tipo, b.md]), [["citazione", "a\nb"], ["testo", "c"]])
ok("avviso", M.blocchi("> [!WARNING]\n> occhio").map(b => [b.md, b.info]), [["**Warning**\n\nocchio", "warning"]])
ok("codice in un elenco", T("- a\n\n  ```sh\n  # x\n\n  y\n  ```\n- b\n\nz"), ["testo@0+8", "testo@9+1"])
ok("commento", T("<!-- a\nb -->\nc"), ["testo@2+1"])
ok("immagine", M.blocchi("![logo](img/a.png)\n\nx").map(b => [b.tipo, b.md, b.info]), [["immagine", "img/a.png", "logo"], ["testo", "x", ""]])
const L = (t, d) => M.inLinea(t, d || {}, "C")
ok("collegamento", L("vedi [a](b.md) e `[c](d)`"), 'vedi [<font color="C">a</font>](b.md) e `[c](d)`')
ok("nudo", L("su https://x.it/a_b. Poi"), 'su [<font color="C">https://x.it/a\\_b</font>](https://x.it/a_b). Poi')
ok("riferimento", L("[a][x] [x] [y]", { x: "u" }), '[<font color="C">a</font>](u) [<font color="C">x</font>](u) [y]')
ok("immagine della rete", L("![b](https://x/y.png)"), '[<font color="C">b</font>](https://x/y.png)')
ok("badge", L("[![CI](https://x/y.svg)](https://z)"), '[<font color="C">CI</font>](https://z)')
ok("immagine locale", L("a ![b](c.png)"), "a ![b](c.png)")
ok("img", L('<img src="https://x/y.png" alt="z">'), '[<font color="C">z</font>](https://x/y.png)')
ok("casella", L("- [ ] a\n- [x] b"), "- [ ] a\n- [x] b")
ok("definizioni", M.blocchi("[a]\n\n[a]: http://b").map(b => b.md), ['[<font color="#19f0ff">a</font>](http://b)'])
ok("ancora", M.ancora("Novità della 2.0: `x`"), "novità-della-20-x")
// ogni riga con del testo è in un blocco, nell'ordine
for (const f of ["README.md", "manuale/it/app/edit.md"]) {
    const t = fs.readFileSync(__dirname + "/../" + f, "utf8"), q = Date.now(), b = M.blocchi(t)
    let fine = 0
    for (const x of b) { if (x.riga < fine) { err++; console.log("MALE", f, "blocchi sovrapposti alla riga", x.riga) } for (let i = fine; i < x.riga; i++) if (/\S/.test(t.split("\n")[i]) && !/^<!--/.test(t.split("\n")[i])) { err++; console.log("MALE", f, "riga persa", i + 1); break } fine = x.riga + x.righe }
    if (Date.now() - q > 1500) { err++; console.log("MALE lento", f) }
}
console.log(err ? "markdown: " + err + " errori" : "markdown: tutto ok")
process.exit(err ? 1 : 0)
