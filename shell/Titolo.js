.pragma library
// Core:WM — titoli delle finestre dei terminali, per la sottobarra dei task:
// si separano utente, host e il resto (comando o cartella).

// "root@pve-01: ~/x", "[guido@ws ~]$", "vim — guido@ws:~", "ssh root@pve"
function terminale(titolo) {
    const s = String(titolo || "").trim()
    const m = s.match(/^(.*?)(^|[\s\[(])([A-Za-z_][\w.-]*)@([A-Za-z0-9](?:[\w.-]*[A-Za-z0-9])?)(?=$|[\s:\]\)])(.*)$/)
    // git@github.com: è un indirizzo di git, non una sessione
    if (!m || m[3] === "git") return { utente: "", host: "", testo: s }
    let prima = m[1].replace(/[\s\[(]+$/, "").replace(/\s*[-–—|·:]+$/, "").trim()
    let dopo = m[5].replace(/^[\]\)]/, "").replace(/^\s*:\s*/, "").replace(/^\s*[-–—|·]+\s+/, "").replace(/[\]\)]?\s*[$#%]?\s*$/, "").trim()
    if (/^(ssh|mosh|slogin)$/.test(prima)) prima = ""
    return { utente: m[3], host: m[4], testo: prima && dopo ? prima + " · " + dopo : prima || dopo }
}

// "Documento — Applicazione" senza il nome dell'app, che è già sul gruppo
function applicazione(titolo, app) {
    const s = String(titolo || "").trim(), a = String(app || "").trim().toLowerCase()
    const m = s.match(/^(.+?)\s+[-–—|·]\s+([^-–—|·]+)$/)
    if (!m || !a) return s
    const f = m[2].trim().toLowerCase()
    return f === a || f.indexOf(a) >= 0 || a.indexOf(f) >= 0 ? m[1].trim() : s
}

// una delle parole, intera e senza badare alle maiuscole ("prod" è in
// "web-prod-1" e non in "prodotti")
function segnala(titolo, parole) {
    const s = String(titolo || "").toLowerCase()
    // lettera o cifra di qualunque alfabeto (il motore di Qt non ha \p{L})
    const lettera = c => !!c && (/[0-9]/.test(c) || c.toLowerCase() !== c.toUpperCase())
    for (const x of parole || []) {
        const p = String(x || "").toLowerCase()
        if (!p) continue
        for (let i = s.indexOf(p); i >= 0; i = s.indexOf(p, i + 1))
            if (!(lettera(s[i - 1]) && lettera(p[0])) && !(lettera(s[i + p.length]) && lettera(p[p.length - 1]))) return true
    }
    return false
}
