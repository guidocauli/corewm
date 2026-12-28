// tests/curva_test.js — Core:WM — Guido Cauli <guido.cauli@gmail.com>
// La curva disegnata dall'equalizzatore è quella dei filtri di PipeWire:
// valori misurati con PipeWire 1.0.5 (rumore di nove toni, preamplificatore
// a -6 dB, tolto il volume dell'uscita).
const fs = require("fs"), path = require("path")
const src = fs.readFileSync(path.join(__dirname, "..", "shell", "Curva.js"), "utf8").replace(/^\.pragma.*$/m, "")
const { risposta, preamplificatore } = new Function(src + "; return { risposta, preamplificatore }")()
const B = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000], G = [6, -3, 4, 0, -5, 3, 0, 6, -6, 8]
const V = 20 * Math.log10(0.4 ** 3)
let male = 0
for (const [hz, db] of [[31, -27.30], [45, -30.04], [62, -31.80], [125, -26.55], [350, -31.80], [1000, -27.62], [3000, -26.75], [8000, -34.82], [16000, -26.22]]) {
    const v = risposta(G, B, hz) - 6 + V
    if (Math.abs(v - db) > 0.06) { male++; console.log(`MALE ${hz} Hz: ${v.toFixed(2)} dB, misurati ${db}`) }
}
if (preamplificatore([0, 0, 0, 0, 0, 6, 0, 0, 0, 0], B) !== -6) { male++; console.log("MALE preamplificatore") }
if (risposta(new Array(10).fill(0), B, 440) !== 0) { male++; console.log("MALE piatta") }
console.log(male ? `curva: ${male} errori` : "curva: tutto ok")
process.exit(male ? 1 : 0)
