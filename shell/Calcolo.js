// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Calcoli e conversioni per la ricerca dell'anello: aritmetica, subnet IPv4
// (CIDR e maschere), byte e unità, timestamp, esadecimale e binario.
// Ogni risultato è { titolo, dettaglio, copia }: Invio copia `copia`.
.pragma library

// --- aritmetica: + − × ÷ % ^ e parentesi, senza eval ---------------------
function espressione(t) {
    const s = t.replace(/,/g, ".").replace(/×/g, "*").replace(/÷/g, "/").replace(/\s+/g, "")
    if (!/^[0-9.+\-*/%^()]+$/.test(s) || !/[0-9]/.test(s)) return null
    // serve almeno un operatore tra due operandi (un numero da solo non è un calcolo)
    if (!/[0-9.)][+\-*/%^][0-9.(\-]/.test(s)) return null
    let i = 0
    function numero() {
        const m = /^\d*\.?\d+(e[+-]?\d+)?/i.exec(s.slice(i)) || /^\d+\.?/.exec(s.slice(i))
        if (!m) throw new Error("numero")
        i += m[0].length
        return parseFloat(m[0])
    }
    function fattore() {
        if (s[i] === "-") { i++; return -fattore() }
        if (s[i] === "+") { i++; return fattore() }
        if (s[i] === "(") {
            i++
            const v = somma()
            if (s[i] !== ")") throw new Error("parentesi")
            i++
            return v
        }
        return numero()
    }
    function potenza() {
        const b = fattore()
        if (s[i] === "^") { i++; return Math.pow(b, potenza()) }
        return b
    }
    function prodotto() {
        let v = potenza()
        while (s[i] === "*" || s[i] === "/" || s[i] === "%") {
            const op = s[i++]
            const d = potenza()
            v = op === "*" ? v * d : op === "/" ? v / d : v % d
        }
        return v
    }
    function somma() {
        let v = prodotto()
        while (s[i] === "+" || s[i] === "-") {
            const op = s[i++]
            const d = prodotto()
            v = op === "+" ? v + d : v - d
        }
        return v
    }
    try {
        const v = somma()
        if (i !== s.length || !isFinite(v)) return null
        return v
    } catch (e) {
        return null
    }
}

function formatta(v) {
    if (Number.isInteger(v)) return String(v)
    return String(Math.round(v * 1e10) / 1e10)
}

// --- IPv4 -------------------------------------------------------------------
function ipNum(t) {
    const p = t.split(".")
    if (p.length !== 4) return null
    let n = 0
    for (const x of p) {
        if (!/^\d{1,3}$/.test(x) || Number(x) > 255) return null
        n = n * 256 + Number(x)
    }
    return n
}
function ipTesto(n) {
    return [24, 16, 8, 0].map(k => Math.floor(n / Math.pow(2, k)) % 256).join(".")
}
function prefissoDaMaschera(m) {
    // la maschera deve essere fatta di uni seguiti da zeri
    let b = 0, zeri = false
    for (let k = 31; k >= 0; k--) {
        const uno = Math.floor(m / Math.pow(2, k)) % 2 === 1
        if (uno && zeri) return -1
        if (uno) b++; else zeri = true
    }
    return b
}
function subnet(t) {
    let m = /^(\d{1,3}(?:\.\d{1,3}){3})\s*\/\s*(\d{1,2}|\d{1,3}(?:\.\d{1,3}){3})$/.exec(t)
    if (!m) {
        // una maschera da sola: il suo prefisso
        const n = ipNum(t)
        if (n !== null && /^255\./.test(t)) {
            const p = prefissoDaMaschera(n)
            if (p > 0) return [{ titolo: "/" + p, dettaglio: "maschera " + t, copia: "/" + p }]
        }
        return null
    }
    const ip = ipNum(m[1])
    if (ip === null) return null
    let pre
    if (m[2].indexOf(".") >= 0) {
        const mm = ipNum(m[2])
        if (mm === null) return null
        pre = prefissoDaMaschera(mm)
        if (pre < 0) return null
    } else {
        pre = Number(m[2])
        if (pre > 32) return null
    }
    const dim = Math.pow(2, 32 - pre)
    const rete = Math.floor(ip / dim) * dim
    const bcast = rete + dim - 1
    const maschera = Math.pow(2, 32) - dim
    const host = pre >= 31 ? dim : dim - 2
    const primo = pre >= 31 ? rete : rete + 1
    const ultimo = pre >= 31 ? bcast : bcast - 1
    return [
        { titolo: ipTesto(rete) + "/" + pre, dettaglio: "rete", copia: ipTesto(rete) + "/" + pre },
        { titolo: ipTesto(maschera), dettaglio: "maschera", copia: ipTesto(maschera) },
        { titolo: ipTesto(primo) + " – " + ipTesto(ultimo), dettaglio: host + " host", copia: ipTesto(primo) + "-" + ipTesto(ultimo) },
        { titolo: ipTesto(bcast), dettaglio: "broadcast", copia: ipTesto(bcast) }
    ]
}

// --- byte -------------------------------------------------------------------
const unita = { b: 1, kb: 1e3, mb: 1e6, gb: 1e9, tb: 1e12, pb: 1e15,
                kib: 1024, mib: Math.pow(1024, 2), gib: Math.pow(1024, 3), tib: Math.pow(1024, 4), pib: Math.pow(1024, 5),
                k: 1024, m: Math.pow(1024, 2), g: Math.pow(1024, 3), t: Math.pow(1024, 4) }
function byte(t) {
    const m = /^([\d.,]+)\s*(b|kb|mb|gb|tb|pb|kib|mib|gib|tib|pib|k|m|g|t)$/i.exec(t)
    if (!m) return null
    const n = parseFloat(m[1].replace(",", "."))
    if (!isFinite(n)) return null
    const b = n * unita[m[2].toLowerCase()]
    const dec = ["B", "KB", "MB", "GB", "TB", "PB"], bin = ["B", "KiB", "MiB", "GiB", "TiB", "PiB"]
    function scala(v, base, nomi) {
        let k = 0
        while (v >= base && k < nomi.length - 1) { v /= base; k++ }
        return formatta(Math.round(v * 100) / 100) + " " + nomi[k]
    }
    const d = scala(b, 1000, dec), bi = scala(b, 1024, bin)
    return [
        { titolo: bi, dettaglio: "binario (1024)", copia: bi },
        { titolo: d, dettaglio: "decimale (1000)", copia: d },
        { titolo: formatta(Math.round(b)) + " B", dettaglio: "byte", copia: String(Math.round(b)) }
    ]
}

// --- timestamp e date -----------------------------------------------------------
function due(n) { return (n < 10 ? "0" : "") + n }
function dataLocale(d) {
    return d.getFullYear() + "-" + due(d.getMonth() + 1) + "-" + due(d.getDate()) + " "
        + due(d.getHours()) + ":" + due(d.getMinutes()) + ":" + due(d.getSeconds())
}
function tempo(t) {
    if (/^\d{9,10}$/.test(t) || /^\d{12,13}$/.test(t)) {
        const ms = t.length >= 12 ? Number(t) : Number(t) * 1000
        const d = new Date(ms)
        return [
            { titolo: dataLocale(d), dettaglio: "timestamp → ora locale", copia: dataLocale(d) },
            { titolo: d.toISOString(), dettaglio: "UTC", copia: d.toISOString() }
        ]
    }
    if (/^\d{4}-\d{2}-\d{2}([ T]\d{2}:\d{2}(:\d{2})?)?(Z|[+-]\d{2}:?\d{2})?$/.test(t)) {
        const d = new Date(t.replace(" ", "T"))
        if (isNaN(d.getTime())) return null
        const s = String(Math.floor(d.getTime() / 1000))
        return [{ titolo: s, dettaglio: "data → timestamp", copia: s }]
    }
    if (t === "now" || t === "adesso" || t === "ora") {
        const d = new Date()
        const s = String(Math.floor(d.getTime() / 1000))
        return [{ titolo: s, dettaglio: "timestamp di adesso", copia: s }]
    }
    return null
}

// --- basi -----------------------------------------------------------------------
function basi(t) {
    let n = null, da = ""
    if (/^0x[0-9a-f]+$/i.test(t)) { n = parseInt(t.slice(2), 16); da = "esadecimale" }
    else if (/^0b[01]+$/i.test(t)) { n = parseInt(t.slice(2), 2); da = "binario" }
    else if (/^0o[0-7]+$/i.test(t)) { n = parseInt(t.slice(2), 8); da = "ottale" }
    if (n === null || !isFinite(n)) return null
    return [
        { titolo: String(n), dettaglio: da + " → decimale", copia: String(n) },
        { titolo: "0x" + n.toString(16), dettaglio: "esadecimale", copia: "0x" + n.toString(16) },
        { titolo: "0b" + n.toString(2), dettaglio: "binario", copia: "0b" + n.toString(2) }
    ]
}

// Tutti i risultati per un testo ([] se non è un calcolo).
function calcola(testo) {
    const t = String(testo).trim().replace(/^=\s*/, "")
    if (!t) return []
    const r = subnet(t) || byte(t) || tempo(t) || basi(t)
    if (r) return r
    const v = espressione(t)
    if (v !== null) return [{ titolo: "= " + formatta(v), dettaglio: t, copia: formatta(v) }]
    return []
}
