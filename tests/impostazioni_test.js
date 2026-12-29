// prove di shell/MappaImpostazioni.js: node tests/impostazioni_test.js
// Ogni sezione e scheda ha il suo file, ogni scheda compare nella pagina,
// ogni testo c'è in tutte le lingue e ogni voce indicizzata sta davvero lì.
const fs = require("fs"), path = require("path")
const dir = path.join(__dirname, "..", "shell")
const src = fs.readFileSync(path.join(dir, "MappaImpostazioni.js"), "utf8").replace(/^\.pragma library\n/, "")
const m = new module.constructor()
m._compile(src + "\nmodule.exports = { gruppi, sezioni, vecchi, voci, luogo, file }", "Mappa.js")
const M = m.exports
let err = 0
const male = t => { err++; console.log("MALE", t) }
const lingue = ["it", "en"].map(l => fs.readFileSync(path.join(__dirname, "..", "backend/internal/i18n/lang", l + ".toml"), "utf8"))
const testo = k => lingue.forEach((t, i) => { if (!new RegExp("^" + k.replace(/^ui\./, "") + " = ", "m").test(t)) male("manca il testo " + k + " (" + ["it", "en"][i] + ")") })
const leggi = f => { try { return fs.readFileSync(path.join(dir, f), "utf8") } catch (e) { male("manca " + f); return "" } }
const nomi = f => [...leggi(f).matchAll(/\bScheda \{\s*nome: "(\w+)"/g)].map(x => x[1])

const usate = {}      // file → schede che la mappa vi mette
const visti = {}
for (const g of M.gruppi) {
    testo(g.key)
    for (const s of g.sezioni) {
        if (visti[s.id]) male("sezione doppia " + s.id)
        visti[s.id] = true
        testo(s.key)
        if (!s.schede) { leggi(s.file); continue }
        for (const t of s.schede) {
            testo(t.key)
            const f = M.file(s.id, t.id)
            const n = nomi(f)
            if (n.length && n.indexOf(t.id) < 0) male(`${s.id}/${t.id}: la scheda non è in ${f}`)
            ;(usate[f] = usate[f] || []).push(t.id)
            // una pagina senza schede sue vale per una scheda sola
            if (!n.length && usate[f].length > 1) male(`${f} non è diviso in schede`)
        }
    }
}
// nessuna scheda resta irraggiungibile
for (const f in usate) for (const n of nomi(f)) if (usate[f].indexOf(n) < 0) male(`${f}: la scheda ${n} non è nella mappa`)
for (const v in M.vecchi) if (!M.luogo(v)) male("nome di prima senza luogo: " + v)
for (const l in M.voci) {
    const x = M.luogo(l)
    if (!x || (l.indexOf("/") > 0 && !x.scheda)) { male("voci di un luogo che non c'è: " + l); continue }
    const t = leggi(M.file(x.sezione, x.scheda))
    for (const k of M.voci[l]) { testo(k); if (t.indexOf('"' + k + '"') < 0) male(`${l}: ${k} non è nella pagina`) }
}
// le voci con una chiave di configurazione si trovano tutte
const indice = new Set([].concat(...Object.values(M.voci)))
for (const f of new Set(M.sezioni.reduce((r, s) => r.concat(s.file, (s.schede || []).map(t => t.file || s.file)), [])))
    for (const x of leggi(f).matchAll(/chiave: "[^"]+";[^\n]*?etichetta: (?:Core\.tr\()?"(ui\.\w+)"/g))
        if (!indice.has(x[1])) male(`${f}: ${x[1]} non è nell'indice della ricerca`)
// e i collegamenti dal resto della shell portano da qualche parte
for (const f of fs.readdirSync(dir).filter(f => f.endsWith(".qml")))
    for (const x of leggi(f).matchAll(/(?:apri|vai)Impostazioni\("([^"]+)"\)/g))
        if (!M.luogo(x[1]) || (x[1].indexOf("/") > 0 && !M.luogo(x[1]).scheda)) male(`${f}: luogo sconosciuto ${x[1]}`)
if (err) process.exit(1)
console.log("impostazioni: tutto ok")
