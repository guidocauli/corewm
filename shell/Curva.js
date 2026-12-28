// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Curva dell'equalizzatore: la risposta dei filtri biquad di PipeWire, con la
// stessa formula di backend/internal/audio/eq.go (tests/curva_test.js).
.pragma library

function risposta(guadagni, bande, hz) {
    var fs = 48000, w = 2 * Math.PI * hz / fs, tot = 0
    var c1 = Math.cos(w), s1 = Math.sin(w), c2 = Math.cos(2 * w), s2 = Math.sin(2 * w)
    for (var i = 0; i < bande.length; i++) {
        var g = guadagni[i]
        if (!g) continue
        var a = Math.pow(10, g / 40), w0 = 2 * Math.PI * bande[i] / fs, cw = Math.cos(w0)
        var q = i === 0 || i === bande.length - 1 ? 0.7 : 1.41
        var al = Math.sin(w0) / (2 * q), r = 2 * Math.sqrt(a) * al
        var b0, b1, b2, a0, a1, a2
        if (i === 0) {
            b0 = a * ((a + 1) - (a - 1) * cw + r); b1 = 2 * a * ((a - 1) - (a + 1) * cw); b2 = a * ((a + 1) - (a - 1) * cw - r)
            a0 = (a + 1) + (a - 1) * cw + r; a1 = -2 * ((a - 1) + (a + 1) * cw); a2 = (a + 1) + (a - 1) * cw - r
        } else if (i === bande.length - 1) {
            b0 = a * ((a + 1) + (a - 1) * cw + r); b1 = -2 * a * ((a - 1) + (a + 1) * cw); b2 = a * ((a + 1) + (a - 1) * cw - r)
            a0 = (a + 1) - (a - 1) * cw + r; a1 = 2 * ((a - 1) - (a + 1) * cw); a2 = (a + 1) - (a - 1) * cw - r
        } else {
            b0 = 1 + al * a; b1 = -2 * cw; b2 = 1 - al * a
            a0 = 1 + al / a; a1 = -2 * cw; a2 = 1 - al / a
        }
        var n = Math.hypot(b0 + b1 * c1 + b2 * c2, b1 * s1 + b2 * s2)
        var d = Math.hypot(a0 + a1 * c1 + a2 * c2, a1 * s1 + a2 * s2)
        tot += 20 * Math.log10(n / d)
    }
    return tot
}

// il preamplificatore automatico: abbassa quanto il picco della curva
function preamplificatore(guadagni, bande) {
    var m = 0
    for (var i = 0; i <= 240; i++) m = Math.max(m, risposta(guadagni, bande, 20 * Math.pow(1000, i / 240)))
    return -Math.ceil(m * 10) / 10
}
