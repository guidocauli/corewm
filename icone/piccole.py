#!/usr/bin/env python3
# piccole.py — Guido Cauli <guido.cauli@gmail.com>
# Variante "piccole" del tema CoreHack Neon per le misure fino a 32 px (barra,
# linguette, menu): l'alone a strati, bello in grande, in piccolo fa sembrare
# l'icona sfocata. Qui si tolgono gli strati d'alone più larghi e si
# ingrossano le linee piene, poi index.theme sceglie questa cartella per le
# misure 8…32 e "scalable" per le altre.
# Uso: python3 icone/piccole.py icone/CoreHack-Neon
import os
import re
import sys

tema = sys.argv[1] if len(sys.argv) > 1 else "icone/CoreHack-Neon"
sorgente = os.path.join(tema, "scalable")
dest = os.path.join(tema, "piccole")


def opacita(g):
    o = [float(x) for x in re.findall(r'stroke-opacity="([\d.]+)"', g)]
    return max(o) if o else 1.0


def scala_tratti(g, k):
    return re.sub(r'stroke-width="([\d.]+)"', lambda m: 'stroke-width="%g"' % round(float(m.group(1)) * k, 2), g)


def nitida(svg):
    def gruppo(m):
        g = m.group(0)
        if "stroke-width" not in g:
            return g
        o = opacita(g)
        if o <= 0.15:
            return ""                     # alone largo: via
        if o < 0.35:
            return scala_tratti(g, 0.8)   # alone stretto: più vicino alla linea
        if o >= 0.99:
            return scala_tratti(g, 1.65)  # linea piena: più spessa
        return scala_tratti(g, 1.5)       # riflesso bianco
    # solo i gruppi senza gruppi annidati (gli strati)
    return re.sub(r"<g>(?:(?!<g[ >]).)*?</g>", gruppo, svg, flags=re.S)


n = 0
for radice, _, file in os.walk(sorgente):
    for f in file:
        p = os.path.join(radice, f)
        q = os.path.join(dest, os.path.relpath(p, sorgente))
        os.makedirs(os.path.dirname(q), exist_ok=True)
        if os.path.lexists(q):
            os.remove(q)
        if os.path.islink(p):
            os.symlink(os.readlink(p), q)  # stessi nomi alternativi
            continue
        with open(p) as i, open(q, "w") as o:
            o.write(nitida(i.read()))
        n += 1

# index.theme: le cartelle piccole prima, per le misure fino a 32 px
indice = os.path.join(tema, "index.theme")
testo = open(indice).read()
contesti = sorted(d for d in os.listdir(sorgente) if os.path.isdir(os.path.join(sorgente, d)))
cartelle = ["piccole/" + c for c in contesti] + ["scalable/" + c for c in contesti]
testo = re.sub(r"^Directories=.*$", "Directories=" + ",".join(cartelle), testo, flags=re.M)
for c in contesti:
    sezione = "[piccole/%s]" % c
    if sezione not in testo:
        nome = re.search(r"\[scalable/%s\]\nContext=(\w+)" % c, testo)
        testo += "\n%s\nContext=%s\nSize=24\nMinSize=8\nMaxSize=32\nType=Scalable\n" % (sezione, nome.group(1) if nome else "Applications")
    # le grandi da 33 px in su
    testo = re.sub(r"(\[scalable/%s\][^\[]*?MinSize=)\d+" % c, r"\g<1>33", testo)
open(indice, "w").write(testo)
print("piccole: %d icone disegnate in %s" % (n, dest))
