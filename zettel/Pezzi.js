// Core:Zettel — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Divide il Markdown di una nota lunga in pezzi da mostrare ognuno per sé:
// Qt impagina un testo in un tempo che cresce con il quadrato dei suoi
// paragrafi, e scrivendo si rifà solo il pezzo cambiato.
// Si taglia solo dove un blocco comincia da capo: dopo una riga vuota, fuori
// dal codice e davanti a una riga che non continua un elenco, una citazione,
// un rientro, una tabella o dell'HTML.
.pragma library

const MINIMO = 3000

function dividi(md) {
    if (md.length < MINIMO * 2) return [md]
    const righe = md.split("\n"), out = [], rif = []
    let pezzo = [], lungo = 0, recinto = "", vuota = false
    for (const r of righe) {
        const f = /^\s*(`{3,}|~{3,})/.exec(r)
        const blocco = r !== "" && !/^(\s|[-*+]\s|\d+[.)]\s|>|\||<)/.test(r)
        if (!recinto && vuota && blocco && lungo >= MINIMO) {
            out.push(pezzo.join("\n"))
            pezzo = []; lungo = 0
        }
        if (recinto) { if (f && f[1][0] === recinto[0] && f[1].length >= recinto.length && r.trim() === f[1]) recinto = "" }
        else if (f) recinto = f[1]
        // [nome]: indirizzo vale per tutta la nota
        else if (/^ {0,3}\[[^\]]+\]:\s*\S/.test(r)) rif.push(r)
        pezzo.push(r); lungo += r.length + 1
        vuota = r.trim() === ""
    }
    out.push(pezzo.join("\n"))
    if (!rif.length || out.length === 1) return out
    const coda = "\n\n" + rif.join("\n")
    return out.map(p => p + coda)
}
