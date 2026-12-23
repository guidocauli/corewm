.pragma library
// Core:Edit — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il Markdown di un file diviso in blocchi, per l'anteprima: ogni blocco si
// disegna da sé (Qt mostra il testo, i recinti di codice hanno i colori della
// sintassi, le immagini si adattano alla larghezza) e ricorda la riga da cui
// viene, così l'anteprima segue l'editor. Cambiando una riga si rifà solo il
// suo blocco.
//   blocchi(testo) → [{ riga, righe, tipo, md, info }]
// tipo: testo, titolo (info: l'ancora), codice (info: il linguaggio),
// citazione, immagine (md: l'indirizzo, info: il testo), linea, dati (il
// frontmatter).

const reRecinto = /^(\s{0,3})(`{3,}|~{3,})\s*([^`]*)$/
const reVoce = /^\s{0,3}(?:[-*+]|\d{1,9}[.)])(\s+|$)/
const reLinea = /^\s{0,3}([-*_])(\s*\1){2,}\s*$/
const reTitolo = /^\s{0,3}(#{1,6})(?:\s+(.*?))?\s*#*\s*$/
const reDef = /^\s{0,3}\[([^\]\n]+)\]:\s*<?([^\s>]+)>?(?:\s+["'(].*["')])?\s*$/
const reImmagine = /^\s*!\[([^\]\n]*)\]\(\s*<?([^\s)>]+)>?(?:\s+"[^"\n]*")?\s*\)\s*$/

function ancora(t) {
    return t.toLowerCase().replace(/<[^>]*>/g, "").replace(/!?\[([^\]]*)\]\([^)]*\)/g, "$1").replace(/[`*~]/g, "")
        .replace(/[^\w\u00c0-\uffff\- ]/g, "").trim().replace(/ /g, "-")
}

function remoto(u) { return /^(https?:)?\/\//i.test(u) }

// il testo di un blocco come lo vuole Qt: i collegamenti nel colore del tema
// (Qt li mostra in blu e non lascia scegliere), quelli con riferimento
// risolti, le immagini della rete come collegamenti: aprire un file non deve
// far partire richieste
function inLinea(t, def, colore) {
    // il codice in linea non si tocca
    const pezzi = t.split(/(`+[^`]*`+)/)
    for (let i = 0; i < pezzi.length; i += 2) {
        let s = pezzi[i]
        s = s.replace(/(!?)\[([^\[\]\n]+)\]\[([^\[\]\n]*)\]/g, (m, e, x, id) => { const u = def[(id || x).toLowerCase()]; return u ? e + "[" + x + "](" + u + ")" : m })
        s = s.replace(/(!?)\[([^\[\]\n]+)\](?![\[(:])/g, (m, e, x) => { const u = def[x.toLowerCase()]; return u ? e + "[" + x + "](" + u + ")" : m })
        s = s.replace(/<img\b[^>]*?\bsrc\s*=\s*["']([^"']*)["'][^>]*>/gi, (m, u) => { const a = /\balt\s*=\s*["']([^"']*)["']/i.exec(m); return "![" + (a ? a[1] : "") + "](" + u + ")" })
        // un'immagine dentro un collegamento (i badge): resta il collegamento
        s = s.replace(/\[!\[([^\]\n]*)\]\([^)\s]+(?:\s+"[^"\n]*")?\)\]\(([^)\s]+)\)/g, (m, x, u) => "[" + (x || u) + "](" + u + ")")
        s = s.replace(/!\[([^\]\n]*)\]\(([^)\s]+)(?:\s+"[^"\n]*")?\)/g, (m, x, u) => remoto(u) ? "[" + (x || u) + "](" + u + ")" : m)
        const fatti = []
        const metti = (x, u) => { fatti.push('[<font color="' + colore + '">' + x + "</font>](" + u + ")"); return "\u0001" + (fatti.length - 1) + "\u0001" }
        s = s.replace(/(!?)\[([^\[\]\n]*)\]\(<?([^()\s>]*(?:\([^()\s]*\)[^()\s>]*)*)>?(?:\s+"[^"\n]*")?\)/g, (m, e, x, u) => e ? m : metti(x || u, u))
        s = s.replace(/<((?:https?:\/\/|mailto:)[^\s<>]+)>/g, (m, u) => metti(u.replace(/[_*]/g, "\\$&"), u))
        s = s.replace(/(^|[\s(])(https?:\/\/[^\s<>()\[\]]*[^\s<>()\[\].,;:!?'"])/g, (m, p, u) => p + metti(u.replace(/[_*]/g, "\\$&"), u))
        s = s.replace(/\u0001(\d+)\u0001/g, (m, n) => fatti[n])
        pezzi[i] = s
    }
    return pezzi.join("")
}

function blocchi(testo, colore) {
    const r = testo.split("\n"), out = [], def = {}
    let i = 0
    colore = colore || "#19f0ff"
    const metti = (da, a, tipo, md, info) => out.push({ riga: da, righe: a - da, tipo: tipo, md: md, info: info || "" })
    if (r[0] === "---") {
        let k = 1
        while (k < r.length && r[k] !== "---" && r[k] !== "...") k++
        if (k < r.length && k > 1) { metti(0, k + 1, "dati", r.slice(1, k).join("\n"), "yaml"); i = k + 1 }
    }
    // le definizioni [id]: indirizzo, fuori dal codice
    let recinto = ""
    for (let k = i; k < r.length; k++) {
        const f = reRecinto.exec(r[k])
        if (f) { if (!recinto) recinto = f[2]; else if (f[2][0] === recinto[0] && f[2].length >= recinto.length && !f[3]) recinto = ""; continue }
        const d = !recinto && reDef.exec(r[k])
        if (d && d[1][0] !== "^") def[d[1].toLowerCase()] = d[2]
    }
    const vuota = k => k >= r.length || !/\S/.test(r[k])
    while (i < r.length) {
        if (vuota(i)) { i++; continue }
        const da = i, l = r[i]
        const f = reRecinto.exec(l)
        if (f) {
            let k = i + 1
            const togli = f[1].length
            while (k < r.length) { const g = reRecinto.exec(r[k]); if (g && g[2][0] === f[2][0] && g[2].length >= f[2].length && !g[3]) break; k++ }
            metti(da, Math.min(r.length, k + 1), "codice", r.slice(i + 1, k).map(x => x.replace(new RegExp("^ {0," + togli + "}"), "")).join("\n"), f[3].trim().split(/[\s,{]/)[0].toLowerCase())
            i = k + 1
            continue
        }
        if (/^\s{0,3}<!--/.test(l)) { while (i < r.length && r[i].indexOf("-->") < 0) i++; i++; continue }
        if (reDef.test(l)) { i++; continue }
        const t = reTitolo.exec(l)
        if (t) { metti(da, da + 1, "titolo", t[1] + " " + inLinea(t[2] || "", def, colore), ancora(t[2] || "")); i++; continue }
        if (reLinea.test(l)) { metti(da, da + 1, "linea", ""); i++; continue }
        const im = reImmagine.exec(l)
        if (im && !remoto(im[2]) && vuota(i + 1)) { metti(da, da + 1, "immagine", im[2], im[1]); i++; continue }
        if (/^(\t| {4})/.test(l)) {
            let k = i, u = i
            while (k < r.length && (vuota(k) || /^(\t| {4})/.test(r[k]))) { if (!vuota(k)) u = k; k++ }
            metti(da, u + 1, "codice", r.slice(i, u + 1).map(x => x.replace(/^(\t| {1,4})/, "")).join("\n"))
            i = u + 1
            continue
        }
        if (/^\s{0,3}>/.test(l)) {
            let k = i
            while (k < r.length && !vuota(k) && (/^\s{0,3}>/.test(r[k]) || !(reVoce.test(r[k]) || reTitolo.test(r[k]) || reRecinto.test(r[k])))) k++
            // gli avvisi di GitHub: > [!NOTE]
            const c = r.slice(i, k).map(x => x.replace(/^\s{0,3}>\s?/, ""))
            const av = /^\s*\[!(\w+)\]\s*$/.exec(c[0])
            metti(da, k, "citazione", inLinea((av ? ["**" + av[1][0].toUpperCase() + av[1].slice(1).toLowerCase() + "**", ""].concat(c.slice(1)) : c).join("\n"), def, colore), av ? av[1].toLowerCase() : "")
            i = k
            continue
        }
        // un elenco va avanti oltre le righe vuote se dopo c'è un'altra voce
        // o una riga rientrata; il resto finisce alla riga vuota
        const elenco = reVoce.test(l)
        let k = i, dentro = "", u = i
        while (k < r.length) {
            const g = reRecinto.exec(elenco ? r[k].replace(/^\s+/, "") : r[k])
            if (dentro) { if (g && g[2][0] === dentro[0] && g[2].length >= dentro.length && !g[3]) dentro = "" }
            else if (vuota(k)) {
                if (!elenco) break
                let p = k
                while (p < r.length && vuota(p)) p++
                if (p >= r.length || !(reVoce.test(r[p]) && !reLinea.test(r[p]) || /^(\t| {2,})/.test(r[p]))) break
            } else if (k > i && (reTitolo.test(r[k]) || g && !elenco || !elenco && /^\s{0,3}>/.test(r[k]) || reLinea.test(r[k]) && !/^\s*[-=]+\s*$/.test(r[k]))) break
            else if (g && elenco && /^\s{0,1}\S/.test(r[k]) && k > i) break
            else if (g && elenco) dentro = g[2]
            u = k
            k++
        }
        const parti = r.slice(i, u + 1)
        // titolo sottolineato
        if (!elenco && parti.length > 1 && /^\s{0,3}(=+|-+)\s*$/.test(parti[parti.length - 1]) && parti[parti.length - 2].indexOf("|") < 0) {
            const tt = parti.slice(0, -1).join(" ")
            metti(da, u + 1, "titolo", (/=/.test(parti[parti.length - 1]) ? "# " : "## ") + inLinea(tt, def, colore), ancora(tt))
        } else metti(da, u + 1, "testo", inLinea(parti.join("\n"), def, colore))
        i = u + 1
    }
    return out
}
