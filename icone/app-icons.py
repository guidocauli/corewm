#!/usr/bin/env python3
# app-icons.py — CoreHack Neon: un'icona propria per ogni programma —
# Guido Cauli <guido.cauli@gmail.com>
#
# Il tema aveva un disegno per famiglia (un globo per tutti i browser, un
# prompt per tutti i terminali) e i programmi erano link a quel disegno. Qui
# ogni programma ha il suo: la sagoma della famiglia, così si capisce che cosa
# è, e dentro un emblema o un monogramma al neon, diverso per ogni programma.
# Niente loghi: emblemi originali e iniziali del nome.
#
# I nomi generici (web-browser, utilities-terminal, mail-client…) restano sul
# disegno di famiglia; i nomi alternativi di uno stesso programma
# (org.kde.konsole, konsole) puntano alla sua icona.
#
#   python3 app-icons.py [cartella apps]     (di serie: CoreHack-Neon/scalable/apps)
#   python3 app-icons.py --check             solo i controlli, senza scrivere

import os, re, sys

QUI = os.path.dirname(os.path.abspath(__file__))
APPS = os.path.join(QUI, "CoreHack-Neon", "scalable", "apps")

# --- disegno a quattro strati, come il resto del tema -------------------------

def svg(titolo, elementi, colori):
    a, b = colori
    def strato(w, op, colore="url(#g0)"):
        if op is None:
            extra = f' fill="none" stroke="{colore}" stroke-width="{w}"'
        else:
            extra = f' fill="none" fill-opacity="0" stroke="{colore}" stroke-width="{w}" stroke-opacity="{op}"'
        if colore == "#ffffff":
            extra = f' fill="none" stroke="#ffffff" stroke-width="{w}" stroke-opacity="{op}"'
        return "<g>" + "".join(e[:-2] + extra + "/>" for e in elementi) + "</g>"
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">
<!-- {titolo} - CoreHack Neon (app-icons.py), Guido Cauli <guido.cauli@gmail.com> -->
<defs><linearGradient id="g0" gradientUnits="userSpaceOnUse" x1="8" y1="8" x2="56" y2="56"><stop offset="0" stop-color="{a}"/><stop offset="1" stop-color="{b}"/></linearGradient></defs>
<g fill="none" stroke-linecap="round" stroke-linejoin="round">
{strato(7.6, 0.07)}
{strato(4.8, 0.24)}
{strato(3, None)}
{strato(0.84, 0.4, "#ffffff")}
</g>
</svg>
'''

# --- percorsi: traslazione e scala (solo comandi assoluti M L H V Q C Z) ---------

def trasforma(d, f):
    """Applica f(x, y) -> (x, y) a un percorso assoluto; H e V diventano L."""
    t = re.findall(r"[MLHVQCZ]|-?\d*\.?\d+", d)
    out, i, cmd, cx, cy = [], 0, None, 0.0, 0.0
    while i < len(t):
        if t[i] in "MLHVQCZ":
            cmd = t[i]; i += 1
            if cmd == "Z":
                out.append("Z"); continue
        n = {"M": 2, "L": 2, "H": 1, "V": 1, "Q": 4, "C": 6}[cmd]
        v = [float(x) for x in t[i:i + n]]; i += n
        if cmd == "H":
            cmd2, v = "L", [v[0], cy]
        elif cmd == "V":
            cmd2, v = "L", [cx, v[0]]
        else:
            cmd2 = cmd
        pts = []
        for k in range(0, len(v), 2):
            x, y = f(v[k], v[k + 1])
            pts.append(f"{x:.2f} {y:.2f}")
        cx, cy = v[-2], v[-1]
        out.append(cmd2 + " ".join(pts))
        if cmd == "M":
            cmd = "L"
    return " ".join(out)

def p(d):
    return f'<path d="{d}"/>'

def cerchio(x, y, r):
    return f'<circle cx="{x:.2f}" cy="{y:.2f}" r="{r:.2f}"/>'

# --- caratteri a un tratto (griglia 6×10, M e W larghe 7) -------------------------

LETTERE = {
    "A": "M0 10 L3 0 L6 10 M1.2 6.2 H4.8",
    "B": "M0 0 H3.4 Q5.8 0 5.8 2.5 Q5.8 5 3.4 5 H0 M3.4 5 Q6.2 5 6.2 7.5 Q6.2 10 3.4 10 H0 V0",
    "C": "M6 1.6 Q4.8 0 3.2 0 Q0 0 0 5 Q0 10 3.2 10 Q4.8 10 6 8.4",
    "D": "M0 0 H2.6 Q6 0 6 5 Q6 10 2.6 10 H0 Z",
    "E": "M6 0 H0 V10 H6 M0 5 H4.6",
    "F": "M6 0 H0 V10 M0 5 H4.6",
    "G": "M6 1.6 Q4.8 0 3.2 0 Q0 0 0 5 Q0 10 3.2 10 Q6 10 6 6.2 V5.4 H3.6",
    "H": "M0 0 V10 M6 0 V10 M0 5 H6",
    "I": "M3 0 V10 M1 0 H5 M1 10 H5",
    "J": "M6 0 V7 Q6 10 3 10 Q0 10 0 7",
    "K": "M0 0 V10 M6 0 L0 6.2 M2 4.4 L6 10",
    "L": "M0 0 V10 H6",
    "M": "M0 10 V0 L3.5 6 L7 0 V10",
    "N": "M0 10 V0 L6 10 V0",
    "O": "M3 0 Q0 0 0 5 Q0 10 3 10 Q6 10 6 5 Q6 0 3 0 Z",
    "P": "M0 10 V0 H3.4 Q6 0 6 2.7 Q6 5.4 3.4 5.4 H0",
    "Q": "M3 0 Q0 0 0 5 Q0 10 3 10 Q6 10 6 5 Q6 0 3 0 Z M3.8 7 L6.4 10.4",
    "R": "M0 10 V0 H3.4 Q6 0 6 2.7 Q6 5.4 3.4 5.4 H0 M3 5.4 L6 10",
    "S": "M6 1.5 Q5 0 3 0 Q0 0 0 2.6 Q0 4.6 3 5 Q6 5.4 6 7.5 Q6 10 3 10 Q1 10 0 8.5",
    "T": "M0 0 H6 M3 0 V10",
    "U": "M0 0 V7 Q0 10 3 10 Q6 10 6 7 V0",
    "V": "M0 0 L3 10 L6 0",
    "W": "M0 0 L1.75 10 L3.5 3.2 L5.25 10 L7 0",
    "X": "M0 0 L6 10 M6 0 L0 10",
    "Y": "M0 0 L3 5 L6 0 M3 5 V10",
    "Z": "M0 0 H6 L0 10 H6",
    "1": "M1 2.2 L3.6 0 V10 M1 10 H6",
}
LARGHE = {"M": 7, "W": 7}

def monogramma(testo, cx, cy, h):
    """Le lettere centrate in (cx, cy), nel quadrato di lato 2h."""
    passo = 2.4
    larg = sum(LARGHE.get(c, 6) for c in testo) + passo * (len(testo) - 1)
    k = min(2 * h / larg, 2 * h * 0.62 / 10) if len(testo) > 1 else 2 * h * 0.62 / 10
    x0 = cx - larg * k / 2
    y0 = cy - 10 * k / 2
    el, x = [], x0
    for c in testo:
        d = LETTERE[c]
        el.append(p(trasforma(d, lambda a, b, x=x: (x + a * k, y0 + b * k))))
        x += (LARGHE.get(c, 6) + passo) * k
    return el

# --- emblemi (riquadro ±10) ----------------------------------------------------

EMBLEMI = {
    "orme": [("c", 0, 0, 0)],  # sostituito sotto (ovali)
    "tessere": ["M-9 -9 H-1 V-1 H-9 Z", "M1 -9 H9 V-1 H1 Z", "M-9 1 H-1 V9 H-9 Z", "M1 1 H9 V9 H1 Z"],
    "frecce": ["M-9 -7 L-2 0 L-9 7", "M1 -7 L8 0 L1 7"],
    "mirino": [("c", 0, 0, 7.5), "M0 -10 V-4 M0 4 V10 M-10 0 H-4 M4 0 H10"],
    "occhio": ["M-10 0 Q0 -10 10 0 Q0 10 -10 0 Z", ("c", 0, 0, 3.2)],
    "chiave": [("c", -5, 0, 4.5), "M-0.5 0 H10 M6 0 V4 M9 0 V3"],
    "piuma": ["M8 -10 Q-8 -6 -6 8 Q6 6 8 -10 Z", "M-8 10 L4 -4"],
    "mouse": ["M0 -10 Q7 -10 7 -2 V3 Q7 10 0 10 Q-7 10 -7 3 V-2 Q-7 -10 0 -10 Z", "M0 -10 V-3 M-7 -3 H7"],
    "lente": [("c", -2, -2, 6.5), "M2.6 2.6 L9 9"],
    "occhiali": [("c", -5.5, 1, 4.2), ("c", 5.5, 1, 4.2), "M-1.3 0 Q0 -1.5 1.3 0", "M-9.7 0 L-10 -4 M9.7 0 L10 -4"],
    "fulmine": ["M3 -10 L-6 1 H0 L-3 10 L6 -1 H0 Z"],
    "artigli": ["M-8 -8 Q-4 0 -7 9", "M-1 -9 Q3 0 0 9", "M6 -8 Q10 0 7 9"],
    "lampadina": ["M-4 5 Q-8 1 -8 -3 Q-8 -10 0 -10 Q8 -10 8 -3 Q8 1 4 5 Z", "M-4 8 H4 M-2 10.5 H2"],
    "nota": ["M-3 7 V-9 L7 -6 V4", ("c", -6, 7, 3), ("c", 4, 4, 3)],
    "goccia": ["M0 -10 Q8 0 8 4 Q8 10 0 10 Q-8 10 -8 4 Q-8 0 0 -10 Z"],
    "cancelletto": ["M-3 -9 L-5 9 M4 -9 L2 9 M-9 -3 H9 M-10 3 H8"],
    "frattale": ["M0 -9 L9 8 H-9 Z", "M-4.5 -0.5 H4.5 L0 8 Z"],
    "scatola": ["M-9 -3 L0 -8 L9 -3 V6 L0 10 L-9 6 Z", "M-9 -3 L0 2 L9 -3 M0 2 V10"],
    "conchiglia": ["M0 0 Q2 -2 3 0 Q4 3 0 4 Q-5 4 -5 0 Q-5 -6 1 -6 Q8 -6 8 1 Q8 9 0 9 Q-9 9 -9 0"],
    "stella": ["M0 -10 L2.6 -3.2 L9.5 -3.1 L4.2 1.4 L6 8.6 L0 4.6 L-6 8.6 L-4.2 1.4 L-9.5 -3.1 L-2.6 -3.2 Z"],
    "formaggio": ["M-9 7 V-1 L8 -7 V7 Z", "M-9 -1 H8", ("c", -3, 3, 1.6), ("c", 3, 1.5, 1.3)],
    "tazzina": ["M-8 -3 H5 V3 Q5 9 -1.5 9 Q-8 9 -8 3 Z", "M5 -1 Q9 -1 9 2 Q9 5 5 5", "M-4 -9 Q-2 -7 -4 -5 M0 -9 Q2 -7 0 -5"],
    "biglia": [("c", 0, 0, 9), "M-7 -4 Q0 2 7 -5", "M-6 6 Q1 -1 8 3"],
    "cursori": ["M-6 -9 V9 M0 -9 V9 M6 -9 V9", "M-8.5 3 H-3.5 M-2.5 -4 H2.5 M3.5 1 H8.5"],
    "foglia": ["M-9 9 Q-9 -9 9 -9 Q9 9 -9 9 Z", "M-9 9 L4 -4"],
    "galassia": ["M0 0 Q3 -3 0 -5 Q-6 -7 -7 0 Q-7 8 2 8 Q10 7 9 -2 Q8 -10 -2 -10"],
    "elmetto": ["M-9 4 Q-9 -9 0 -9 Q9 -9 9 4 Z", "M-10 4 H10", "M-4 -2 H4"],
    "lecca": [("c", 0, -3, 6.5), "M0 -3 Q2 -5 0 -6 Q-3 -6 -3 -3 Q-3 1 1 1 Q5 1 5 -3", "M0 3.5 V10"],
    "torre": ["M-6 10 V-4 H6 V10 M-6 -4 V-9 H-3 V-6 H0 V-9 H3 V-6 H6 V-4"],
    "ingranaggio": [("c", 0, 0, 6), ("c", 0, 0, 2.2), "M0 -6 V-9.5 M0 6 V9.5 M-6 0 H-9.5 M6 0 H9.5 M-4.2 -4.2 L-6.7 -6.7 M4.2 4.2 L6.7 6.7 M-4.2 4.2 L-6.7 6.7 M4.2 -4.2 L6.7 -6.7"],
    "omega": ["M-9 9 H-4 Q-9 5 -9 -1 Q-9 -9 0 -9 Q9 -9 9 -1 Q9 5 4 9 H9"],
}
# orme: due impronte ovali
EMBLEMI["orme"] = ["M-6 -9 Q-2 -9 -2 -3 Q-2 1 -5 1 Q-9 1 -9 -3 Q-9 -9 -6 -9 Z", "M-5 4 V5", "M5 -3 Q9 -3 9 3 Q9 7 6 7 Q2 7 2 3 Q2 -3 5 -3 Z", "M6 10 V10.4"]

def emblema(nome, cx, cy, h):
    k = h / 10
    f = lambda x, y: (cx + x * k, cy + y * k)
    el = []
    for e in EMBLEMI[nome]:
        if isinstance(e, tuple):
            _, x, y, r = e
            X, Y = f(x, y)
            el.append(cerchio(X, Y, r * k))
        else:
            el.append(p(trasforma(e, f)))
    return el

# --- famiglie: sagoma, centro e raggio dell'emblema ------------------------------

def esagono(r=24, cx=32, cy=32):
    import math
    v = [(cx + r * math.cos(math.radians(60 * i - 90)), cy + r * math.sin(math.radians(60 * i - 90))) for i in range(6)]
    return "M" + " L".join(f"{x:.1f} {y:.1f}" for x, y in v) + " Z"

SAGOME = {
    "cassaforte": (["M32 6 L54 14 V30 C54 44 44 52 32 58 C20 52 10 44 10 30 V14 Z"], (32, 30, 11)),
    "terminale": (["M6 10 H58 V54 H6 Z", "M6 18 H58", "M11 14 H12 M16 14 H17"], (32, 36, 11)),
    "virtuale": (["M6 8 H58 V44 H6 Z", "M32 44 V52", "M20 54 H44", "M10 12 H14"], (32, 26, 11)),
    "documento": (["M14 6 H40 L50 16 V58 H14 Z", "M40 6 V16 H50"], (32, 38, 10.5)),
    "calcolatrice": (["M14 6 H50 V58 H14 Z", "M20 12 H44 V22 H20 Z"], (32, 40, 10.5)),
    "caratteri": (["M8 8 H56 V56 H8 Z", "M8 16 H16 V8"], (32, 34, 13)),
    "lanciatore": (["M6 18 H58 V46 H6 Z", "M48 26 L52 32 L48 38"], (26, 32, 8.5)),
    "cuffie": (["M10 42 V32 C10 12 54 12 54 32 V42", "M8 36 H16 V54 H8 Z", "M48 36 H56 V54 H48 Z"], (32, 39, 9.5)),
    "remoto": (["M6 8 H58 V42 H6 Z", "M20 52 H44 M25 48 L20 52 L25 56 M39 48 L44 52 L39 56"], (32, 25, 11)),
    "cattura": (["M6 18 V6 H18", "M46 6 H58 V18", "M58 46 V58 H46", "M18 58 H6 V46"], (32, 32, 14)),
    "esagono": ([esagono(25)], (32, 32, 13)),
    "gamepad": (["M14 20 H50 C60 20 62 46 53 49 C46 51 44 42 39 42 H25 C20 42 18 51 11 49 C2 46 4 20 14 20 Z"], (32, 30, 8.5)),
    "codice": (["M14 18 L5 32 L14 46", "M50 18 L59 32 L50 46"], (32, 32, 12)),
    "borsa": (["M12 22 H52 L48 56 H16 Z", "M22 22 C22 10 42 10 42 22"], (32, 39, 10)),
    "tavolozza": (["M32 7 C14 7 6 20 6 32 C6 46 18 57 30 57 C36 57 37 51 33 47 C30 44 32 40 38 40 H46 C54 40 58 34 58 27 C58 15 46 7 32 7 Z"], (28, 25, 9.5)),
    "archivio": (["M14 6 H50 V58 H14 Z", "M32 6 V10 M28 10 H32 M32 14 H36 M28 18 H32"], (32, 39, 10.5)),
    "onda": (["M6 10 H58 V54 H6 Z", "M11 46 L17 46 L20 40 L24 50 L28 43 L32 47 L36 42 L40 48 L44 44 L47 46 L53 46"], (32, 25, 10)),
    "libro": (["M6 12 C16 8 26 10 32 15 C38 10 48 8 58 12 V52 C48 48 38 50 32 55 C26 50 16 48 6 52 Z"], (32, 32, 12)),
    "disco": (["M4 16 H60 V48 H4 Z", "M10 42 H16"], (35, 31, 10.5)),
    "busta": (["M6 14 H58 V50 H6 Z", "M6 14 L16 22 M58 14 L48 22"], (32, 33, 12)),
    "globo": (["<circle cx=\"32\" cy=\"32\" r=\"23\"/>"], (32, 32, 13)),
    "indicatore": (["M4 50 C4 12 60 12 60 50 Z", "M12 40 L16 37 M32 22 V26 M52 40 L48 37"], (32, 40, 9.5)),
    "cartella": (["M6 14 H24 L30 20 H58 V52 H6 Z"], (32, 37, 11)),
    "pellicola": (["M6 10 H58 V54 H6 Z", "M11 15 V18 M11 24 V27 M11 33 V36 M11 42 V45 M11 50 V51", "M53 15 V18 M53 24 V27 M53 33 V36 M53 42 V45 M53 50 V51"], (32, 32, 12)),
    "fotocamera": (["M6 20 H20 L24 13 H40 L44 20 H58 V52 H6 Z"], (32, 36, 11)),
    "fumetto": (["M8 10 H56 V44 H28 L16 55 V44 H8 Z"], (32, 27, 11)),
    "registra": (["M6 14 H44 V50 H6 Z", "M44 26 L58 18 V46 L44 38"], (25, 32, 11)),
    "rombo": (["M32 4 L60 32 L32 60 L4 32 Z"], (32, 32, 12)),
    "foto": (["M6 12 H58 V52 H6 Z", "M6 20 L14 12 M50 12 L58 20 M6 44 L14 52 M58 44 L50 52"], (32, 32, 12)),
    "calendario": (["M8 14 H56 V56 H8 Z", "M8 24 H56", "M20 8 V18 M44 8 V18"], (32, 40, 10.5)),
    "quadrato": (["M12 6 H52 Q58 6 58 12 V52 Q58 58 52 58 H12 Q6 58 6 52 V12 Q6 6 12 6 Z"], (32, 32, 14)),
    "orologio": ([esagono(25), "M32 9 V13 M55 32 H51 M32 55 V51 M9 32 H13"], (32, 33, 11)),
    "mappa": (["M6 14 L22 8 L42 14 L58 8 V50 L42 56 L22 50 L6 56 Z"], (32, 32, 11)),
    "nuvola": (["M16 48 H48 C58 48 60 34 50 32 C50 20 34 16 28 26 C18 22 10 30 14 38 C6 40 8 48 16 48 Z"], (32, 38, 8)),
    "griglia": (["M6 8 H58 V56 H6 Z", "M6 18 H58 M18 8 V56"], (38, 37, 12)),
    "aiuto": ([esagono(25)], (32, 32, 13)),
    "lavagna": (["M6 8 H58 V44 H6 Z", "M32 44 V50 M24 58 L32 50 L40 58"], (32, 26, 11)),
    "lucchetto": (["M12 28 H52 V58 H12 Z", "M20 28 V20 C20 6 44 6 44 20 V28"], (32, 43, 9.5)),
}

# --- programmi ------------------------------------------------------------------
# famiglia: (sagoma, disegno di base, nome generico del disegno di base,
#            [nomi generici che restano sul disegno di base],
#            [(nome, [alias], emblema o monogramma)])

F = {
 "password": ("cassaforte", "1password", "password-manager", [], [
    ("1password", [], "1P"), ("bitwarden", ["com.bitwarden.desktop"], "BW"),
    ("keepassxc", ["org.keepassxc.KeePassXC"], "KX"), ("kwalletmanager", ["org.kde.kwalletmanager5"], "KW"),
    ("secrets", ["org.gnome.World.Secrets"], "@chiave"), ("seahorse", ["org.gnome.seahorse.Application"], "SH")]),
 "terminali": ("terminale", "Alacritty", "utilities-terminal", ["terminal", "x-terminal-emulator"], [
    ("Alacritty", [], "@frecce"), ("tilix", ["com.gexperts.Tilix"], "@tessere"), ("com.mitchellh.ghostty", [], "GH"),
    ("foot", [], "@orme"), ("gnome-terminal", ["org.gnome.Terminal"], "GT"), ("kgx", ["org.gnome.Console"], "CN"),
    ("kitty", [], "KI"), ("konsole", ["org.kde.konsole"], "KO"), ("lxterminal", [], "LX"), ("mate-terminal", [], "MT"),
    ("org.wezfurlong.wezterm", [], "WZ"), ("xfce4-terminal", ["org.xfce.terminal"], "XF"),
    ("terminator", [], "@mirino"), ("xterm", [], "X"), ("mini.xterm", [], "XM")]),
 "virtuali": ("virtuale", "VirtualBox", "virtual-machine", [], [
    ("VirtualBox", ["virtualbox"], "VB"), ("gnome-boxes", ["org.gnome.Boxes"], "BX"),
    ("virt-manager", ["org.virt_manager.virt-manager"], "VM"), ("virt-viewer", [], "@occhio"),
    ("proxmox", [], "PX"), ("qemu", [], "Q"), ("quickgui", [], "QG"), ("vmware-workstation", [], "VW")]),
 "scrittura": ("documento", "abiword", "office-writer", [], [
    ("abiword", [], "AB"), ("libreoffice-writer", ["org.libreoffice.LibreOffice.writer"], "LW"),
    ("libreoffice-main", ["libreoffice-startcenter", "org.libreoffice.LibreOffice"], "LO"),
    ("onlyoffice-desktopeditors", [], "OO"), ("wps-office-wpsmain", [], "WR")]),
 "calcolatrici": ("calcolatrice", "accessories-calculator", "accessories-calculator", [], [
    ("galculator", [], "GA"), ("gnome-calculator", ["org.gnome.Calculator"], "GC"),
    ("qalculate", ["io.github.Qalculate", "qalculate-gtk"], "Q"), ("kcalc", ["org.kde.kcalc"], "KC"), ("mate-calc", [], "MC"),
    ("libreoffice-math", ["org.libreoffice.LibreOffice.math"], "LM")]),
 "caratteri": ("caratteri", "accessories-character-map", "accessories-character-map", ["fonts", "preferences-desktop-font"], [
    ("font-manager", [], "FM"), ("gnome-font-viewer", ["org.gnome.font-viewer"], "FV"), ("gucharmap", [], "@omega"),
    ("org.gnome.Characters", [], "CH"), ("kfontview", ["org.kde.kfontview"], "KF")]),
 "editor": ("documento", "accessories-text-editor", "accessories-text-editor", ["text-editor"], [
    ("emacs", [], "EM"), ("featherpad", [], "FP"), ("gedit", ["org.gnome.gedit"], "GE"),
    ("gnome-text-editor", ["org.gnome.TextEditor"], "TE"), ("vim", ["gvim"], "V"), ("nvim", [], "NV"),
    ("kate", ["org.kde.kate"], "KA"), ("kwrite", ["org.kde.kwrite"], "KW"), ("mousepad", ["org.xfce.mousepad"], "@mouse"),
    ("nano", [], "NA"), ("pluma", [], "@piuma"), ("xed", [], "XE")]),
 "lanciatori": ("lanciatore", "albert", "system-run", ["gnome-run"], [
    ("albert", [], "AL"), ("fuzzel", [], "FZ"), ("krunner", [], "KR"), ("xfce4-appfinder", ["org.xfce.appfinder"], "@lente"),
    ("rofi", [], "RO"), ("ulauncher", [], "U"), ("wofi", [], "WO")]),
 "musica": ("cuffie", "amarok", "multimedia-audio-player", ["music-player"], [
    ("amarok", [], "AM"), ("audacious", [], "AC"), ("cantata", [], "@nota"), ("clementine", [], "CL"),
    ("spotify", ["com.spotify.Client"], "SP"), ("deadbeef", [], "DB"), ("elisa", ["org.kde.elisa"], "EL"),
    ("io.bassi.Amberol", [], "AB"), ("lollypop", ["org.gnome.Lollypop"], "@lecca"), ("org.gnome.Music", [], "GM"),
    ("rhythmbox", ["org.gnome.Rhythmbox3"], "RB"), ("quodlibet", [], "QL"), ("strawberry", [], "ST")]),
 "remoto": ("remoto", "anydesk", "preferences-desktop-remote-desktop", [], [
    ("anydesk", [], "AD"), ("krdc", ["org.kde.krdc"], "KD"), ("org.gnome.Connections", [], "CO"),
    ("remmina", ["org.remmina.Remmina"], "RM"), ("rustdesk", [], "RD"), ("teamviewer", [], "TV"),
    ("tigervnc", [], "TG"), ("vinagre", [], "VI"), ("vncviewer", [], "VN")]),
 "catture": ("cattura", "applets-screenshooter", "applets-screenshooter", [], [
    ("gnome-screenshot", ["org.gnome.Screenshot"], "GS"), ("deepin-screenshot", [], "DP"),
    ("flameshot", ["org.flameshot.Flameshot"], "FS"), ("ksnip", [], "KS"), ("spectacle", ["org.kde.spectacle"], "@occhiali"),
    ("xfce4-screenshooter", ["org.xfce.screenshooter"], "XC"), ("screengrab", [], "SG")]),
 "3d": ("esagono", "applications-3d", "applications-3d", [], [
    ("blender", ["org.blender.Blender"], "BL"), ("freecad", ["org.freecadweb.FreeCAD"], "FC"),
    ("meshlab", [], "ML"), ("openscad", [], "OS")]),
 "giochi": ("gamepad", "applications-games-launcher", "applications-games-launcher", [], [
    ("bottles", ["com.usebottles.bottles"], "BT"), ("heroic", ["com.heroicgameslauncher.hgl"], "HE"),
    ("steam", ["com.valvesoftware.Steam"], "ST"), ("itch", ["io.itch.itch"], "IT"), ("lutris", ["net.lutris.Lutris"], "LU"),
    ("minigalaxy", [], "@galassia"), ("retroarch", ["org.libretro.RetroArch"], "RA"), ("playonlinux", [], "PL"), ("wine", [], "WI")]),
 "ide": ("codice", "applications-ide", "applications-ide", ["code-editor"], [
    ("org.gnome.Builder", ["builder"], "BU"), ("code", ["com.visualstudio.code", "visual-studio-code"], "VS"),
    ("code-oss", [], "CO"), ("codium", ["com.vscodium.codium", "vscodium"], "VC"), ("zed", ["dev.zed.Zed"], "Z"),
    ("geany", ["org.geany.Geany"], "GY"), ("jetbrains-goland", [], "GO"), ("jetbrains-idea", [], "IJ"),
    ("jetbrains-pycharm", [], "PC"), ("kdevelop", ["org.kde.kdevelop"], "KD"), ("lapce", [], "LA"),
    ("neovide", [], "ND"), ("sublime-text", [], "SU")]),
 "negozi": ("borsa", "applications-other-store", "applications-other-store", ["system-software-install", "system-software-update"], [
    ("com.github.tchx84.Flatseal", [], "FS"), ("gnome-software", ["org.gnome.Software"], "GS"),
    ("io.github.flattool.Warehouse", [], "WH"), ("mintinstall", [], "MI"), ("mintupdate", [], "MU"), ("octopi", [], "OC"),
    ("plasma-discover", ["org.kde.discover"], "DI"), ("pamac-manager", ["pamac"], "PM"), ("synaptic", [], "SY"),
    ("update-manager", [], "UM"), ("software-properties", [], "SP")]),
 "pittura": ("tavolozza", "applications-painting", "applications-painting", ["image-editor"], [
    ("pinta", ["com.github.PintaProject.Pinta"], "PI"), ("darktable", [], "DT"), ("gimp", ["org.gimp.GIMP"], "GP"),
    ("inkscape", ["org.inkscape.Inkscape"], "IK"), ("kolourpaint", ["org.kde.kolourpaint"], "KP"),
    ("krita", ["org.kde.krita"], "KR"), ("mypaint", [], "MP"), ("rawtherapee", [], "RT"),
    ("libreoffice-draw", ["org.libreoffice.LibreOffice.draw"], "LD"), ("display-im6.q16", ["display-im7.q16", "imagemagick"], "IM")]),
 "archivi": ("archivio", "archive-manager", "archive-manager", ["utilities-file-archiver"], [
    ("ark", ["org.kde.ark"], "AR"), ("engrampa", [], "EN"), ("file-roller", ["org.gnome.FileRoller", "org.gnome.ArchiveManager"], "FR"),
    ("peazip", [], "PZ"), ("xarchiver", [], "XA")]),
 "audio": ("onda", "ardour", "audio-editor", [], [
    ("ardour", [], "AD"), ("audacity", ["org.audacityteam.Audacity"], "AU"), ("easyeffects", ["com.github.wwmm.easyeffects"], "@cursori"),
    ("lmms", ["io.lmms.LMMS"], "LM"), ("kwave", [], "KV"), ("tenacity", ["org.tenacityaudio.Tenacity"], "TE")]),
 "documenti": ("libro", "atril", "document-viewer", [], [
    ("atril", [], "AT"), ("calibre-ebook-viewer", [], "CV"), ("calibre-gui", [], "CA"),
    ("foliate", ["com.github.johnfactotum.Foliate"], "@foglia"), ("evince", ["org.gnome.Evince"], "EV"),
    ("okular", ["org.kde.okular"], "OK"), ("org.gnome.Papers", [], "PA"), ("qpdfview", [], "QP"),
    ("xreader", [], "XR"), ("zathura", [], "ZA")]),
 "dischi": ("disco", "baobab", "disk-usage-analyzer", ["drive-harddisk-utility"], [
    ("baobab", ["org.gnome.baobab"], "BB"), ("filelight", ["org.kde.filelight"], "FL"),
    ("gnome-disks", ["gnome-disk-utility", "org.gnome.DiskUtility"], "GD"), ("gparted", [], "GP"),
    ("partitionmanager", ["org.kde.partitionmanager"], "PM")]),
 "posta": ("busta", "betterbird", "internet-mail", ["mail-client"], [
    ("betterbird", [], "BB"), ("thunderbird", ["org.mozilla.Thunderbird"], "@fulmine"), ("claws-mail", [], "@artigli"),
    ("evolution", ["org.gnome.Evolution"], "EO"), ("geary", ["org.gnome.Geary"], "GE"), ("kmail", ["org.kde.kmail2"], "KM")]),
 "browser": ("globo", "brave-browser", "web-browser", ["internet-web-browser"], [
    ("brave-browser", ["com.brave.Browser"], "BR"), ("chromium", ["chromium-browser", "org.chromium.Chromium"], "CR"),
    ("google-chrome", [], "GC"), ("firefox", ["org.mozilla.firefox", "firefox-esr"], "FF"), ("microsoft-edge", [], "ED"),
    ("epiphany", ["org.gnome.Epiphany"], "@lampadina"), ("falkon", ["org.kde.falkon"], "FK"), ("floorp", [], "FL"),
    ("librewolf", [], "LW"), ("opera", [], "OP"), ("vivaldi", [], "VV"), ("waterfox", [], "@goccia"),
    ("zen-browser", ["io.github.zen_browser.zen"], "ZN")]),
 "monitor": ("indicatore", "btop", "utilities-system-monitor", [], [
    ("btop", [], "BT"), ("com.github.stsdc.monitor", [], "MO"), ("gnome-system-monitor", ["org.gnome.SystemMonitor"], "GS"),
    ("htop", [], "HT"), ("io.missioncenter.MissionCenter", [], "MC"), ("ksysguard", [], "KS"), ("lxtask", [], "LT"),
    ("mate-system-monitor", [], "MS"), ("org.gnome.Usage", [], "US"),
    ("plasma-systemmonitor", ["org.kde.plasma-systemmonitor"], "PS"), ("xfce4-taskmanager", [], "XT")]),
 "file": ("cartella", "caja", "system-file-manager", ["file-manager"], [
    ("caja", [], "@scatola"), ("dolphin", ["org.kde.dolphin"], "DO"), ("nautilus", ["org.gnome.Nautilus", "org.gnome.Files"], "@conchiglia"),
    ("nemo", [], "NE"), ("thunar", ["org.xfce.thunar"], "TH"), ("pcmanfm", [], "PF"), ("pcmanfm-qt", [], "PQ"),
    ("spacefm", [], "@stella")]),
 "video": ("pellicola", "celluloid", "multimedia-video-player", ["video-player"], [
    ("celluloid", ["io.github.celluloid_player.Celluloid"], "CE"), ("dragonplayer", [], "DR"), ("haruna", ["org.kde.haruna"], "HA"),
    ("mpv", ["io.mpv.Mpv"], "MP"), ("kodi", [], "KO"), ("org.gnome.Showtime", [], "SH"), ("totem", ["org.gnome.Totem"], "@torre"),
    ("vlc", ["org.videolan.VLC"], "VL"), ("parole", ["org.xfce.Parole"], "PA"), ("smplayer", [], "SM"), ("xplayer", [], "XP")]),
 "webcam": ("fotocamera", "cheese", "camera-web", [], [
    ("cheese", ["org.gnome.Cheese"], "@formaggio"), ("guvcview", [], "GV"), ("kamoso", ["org.kde.kamoso"], "KM"),
    ("org.gnome.Snapshot", [], "SN"), ("webcamoid", [], "WC")]),
 "chat": ("fumetto", "com.discordapp.Discord", "internet-chat", [], [
    ("discord", ["com.discordapp.Discord"], "DC"), ("slack", ["com.slack.Slack"], "SL"), ("element-desktop", ["im.riot.Riot"], "EL"),
    ("empathy", [], "EM"), ("fractal", ["org.gnome.Fractal"], "@frattale"), ("hexchat", ["io.github.Hexchat"], "@cancelletto"),
    ("konversation", [], "KV"), ("signal-desktop", ["org.signal.Signal"], "SI"),
    ("telegram-desktop", ["telegram", "org.telegram.desktop"], "TG"), ("pidgin", [], "PI"), ("polari", [], "PO"),
    ("teams", [], "TM"), ("whatsapp", [], "WA"), ("zoom", ["us.zoom.Zoom"], "ZM")]),
 "registratori": ("registra", "com.obsproject.Studio", "screen-recorder", [], [
    ("com.obsproject.Studio", ["obs", "obs-studio"], "OB"), ("peek", ["com.uploadedlobster.peek"], "PK"),
    ("io.github.seadve.Kooha", [], "KH"), ("kazam", [], "KZ"), ("simplescreenrecorder", [], "SR"), ("vokoscreenNG", [], "VK")]),
 "torrent": ("rombo", "com.transmissionbt.Transmission", "torrent-client", [], [
    ("transmission", ["com.transmissionbt.Transmission", "transmission-gtk", "transmission-qt"], "TR"),
    ("fragments", ["de.haeckerfelix.Fragments"], "FG"), ("deluge", [], "DE"), ("ktorrent", ["org.kde.ktorrent"], "KT"),
    ("qbittorrent", ["org.qbittorrent.qBittorrent"], "QB")]),
 "immagini": ("foto", "digikam-viewer", "image-viewer", ["multimedia-photo-viewer"], [
    ("digikam-viewer", [], "DK"), ("eog", ["org.gnome.eog"], "EG"), ("org.gnome.Loupe", [], "@lente"), ("eom", [], "EM"),
    ("feh", [], "FE"), ("gthumb", ["org.gnome.gThumb"], "GT"), ("gwenview", ["org.kde.gwenview"], "GW"),
    ("nomacs", [], "NO"), ("shotwell", ["org.gnome.Shotwell"], "SW"), ("ristretto", ["org.xfce.ristretto"], "@tazzina"),
    ("xviewer", [], "XV")]),
 "calendari": ("calendario", "evolution-calendar", "office-calendar", [], [
    ("evolution-calendar", [], "EC"), ("gnome-calendar", ["org.gnome.Calendar"], "GC"),
    ("korganizer", ["org.kde.korganizer"], "KO"), ("merkuro", ["org.kde.merkuro.calendar"], "ME")]),
 "git": ("quadrato", "git-cola", "git-client", [], [
    ("git-cola", [], "CL"), ("git-gui", [], "GU"), ("gitg", ["org.gnome.gitg"], "GT"),
    ("github-desktop", ["io.github.shiftey.Desktop"], "GH"), ("gitkraken", [], "GK"), ("lazygit", [], "LG"),
    ("qgit", [], "QG"), ("sublime-merge", [], "SM")]),
 "orologi": ("orologio", "gnome-clocks", "preferences-system-time-app", [], [
    ("gnome-clocks", ["org.gnome.clocks"], "GC"), ("kclock", ["org.kde.kclock"], "KC")]),
 "mappe": ("mappa", "gnome-maps", "maps", [], [
    ("gnome-maps", ["org.gnome.Maps"], "GM"), ("marble", ["org.kde.marble"], "@biglia")]),
 "meteo": ("nuvola", "gnome-weather", "weather", [], [
    ("gnome-weather", ["org.gnome.Weather"], "GW"), ("kweather", ["org.kde.kweather"], "KW")]),
 "fogli": ("griglia", "gnumeric", "office-spreadsheet", [], [
    ("gnumeric", [], "GN"), ("libreoffice-calc", ["org.libreoffice.LibreOffice.calc"], "LC"), ("wps-office-etmain", [], "ET"),
    ("libreoffice-base", ["org.libreoffice.LibreOffice.base"], "LB")]),
 "aiuto": ("aiuto", "help-about", "help-about", ["help-browser", "help-contents", "system-help"], [
    ("khelpcenter", ["org.kde.khelpcenter"], "KH"), ("yelp", ["org.gnome.Yelp"], "YE")]),
 "presentazioni": ("lavagna", "libreoffice-impress", "office-presentation", [], [
    ("libreoffice-impress", ["org.libreoffice.LibreOffice.impress"], "LI"), ("wps-office-wppmain", [], "WP")]),
 "salvaschermo": ("lucchetto", "light-locker", "preferences-desktop-screensaver", [], [
    ("light-locker", [], "LL"), ("xfce4-screensaver", [], "XS"), ("xscreensaver", [], "XX")]),
}

# le tinte del tema: dentro una famiglia ogni programma prende la successiva,
# partendo da quella del disegno di famiglia
TINTE = [("#00e5ff", "#2a7bff"), ("#ff2e97", "#b04dff"), ("#39ff82", "#00c8ff"), ("#ffc13b", "#ff6a3d"),
         ("#966eff", "#00e5ff"), ("#ff4d5e", "#ff2e97"), ("#00e5ff", "#7b74ff"), ("#b04dff", "#ff2e97"),
         ("#2d7dff", "#00e5ff"), ("#00e5ff", "#ff2e97")]

def tinta(colori, i):
    k = TINTE.index(colori) if colori in TINTE else 0
    return TINTE[(k + i) % len(TINTE)]

def colori_di(file):
    t = open(file).read()
    m = re.search(r'stop offset="0" stop-color="(#[0-9a-fA-F]+)"/><stop offset="1" stop-color="(#[0-9a-fA-F]+)"', t)
    return (m.group(1), m.group(2))

def interno(segno, cx, cy, h):
    if segno.startswith("@"):
        return emblema(segno[1:], cx, cy, h)
    return monogramma(segno, cx, cy, h)

def costruisci(apps, scrivi=True):
    errori = []
    fatti, link = 0, 0
    tutti = {}
    for fam, (sag, base, generico, generici, prog) in F.items():
        fg = os.path.join(apps, generico + ".svg")
        fb = os.path.join(apps, base + ".svg")
        if generico != base and os.path.isfile(fg) and not os.path.islink(fg):
            fb = fg          # già separato in un giro precedente
        elif os.path.islink(fb):
            fb = os.path.join(apps, os.readlink(fb))
        if not os.path.exists(fb):
            errori.append(f"{fam}: manca il disegno di base {base}")
            continue
        colori = colori_di(fb)
        disegno_base = open(fb).read()
        if fb != fg and "(app-icons.py)" in disegno_base:
            errori.append(f"{fam}: {base} è già l'icona di un programma e manca {generico}")
        segni = set()
        for nome, alias, segno in prog:
            if segno in segni:
                errori.append(f"{fam}: segno {segno} usato due volte")
            segni.add(segno)
            for n in [nome] + alias:
                if n in tutti:
                    errori.append(f"{n}: in {fam} e in {tutti[n]}")
                tutti[n] = fam
            if not segno.startswith("@"):
                for c in segno:
                    if c not in LETTERE:
                        errori.append(f"{nome}: lettera {c} senza disegno")
            elif segno[1:] not in EMBLEMI:
                errori.append(f"{nome}: emblema {segno} inesistente")
        if generico in generici:
            errori.append(f"{fam}: {generico} tra i propri generici")
        for n in [generico] + generici:
            if n in tutti:
                errori.append(f"{n}: generico e programma")
        # ogni nome che oggi punta al disegno di famiglia deve avere un posto
        noti = {generico, *generici, base} | {n for nome, alias, _ in prog for n in [nome] + alias}
        for f in os.listdir(apps):
            q = os.path.join(apps, f)
            if os.path.islink(q) and os.readlink(q) == base + ".svg" and f[:-4] not in noti:
                errori.append(f"{fam}: {f[:-4]} non è né un programma né un generico")
        if not scrivi or errori:
            continue
        sagoma, (cx, cy, h) = SAGOME[sag]
        # il disegno di famiglia resta sotto il nome generico
        def metti_file(nome, testo):
            f = os.path.join(apps, nome + ".svg")
            if os.path.lexists(f):
                os.remove(f)
            open(f, "w").write(testo)
        def metti_link(nome, verso):
            f = os.path.join(apps, nome + ".svg")
            if os.path.lexists(f):
                os.remove(f)
            os.symlink(verso + ".svg", f)
        if generico != base or not any(n == base for n, _, _ in prog):
            if generico != base:
                metti_file(generico, disegno_base.replace(f"<!-- {base} ", f"<!-- {generico} ", 1))
        for n in generici:
            metti_link(n, generico); link += 1
        for i, (nome, alias, segno) in enumerate(prog):
            el = [p(d) if not d.startswith("<") else d for d in sagoma] + interno(segno, cx, cy, h)
            metti_file(nome, svg(nome, el, tinta(colori, i))); fatti += 1
            for a in alias:
                metti_link(a, nome); link += 1
    return errori, fatti, link

if __name__ == "__main__":
    solo = "--check" in sys.argv
    arg = [a for a in sys.argv[1:] if not a.startswith("--")]
    apps = arg[0] if arg else APPS
    errori, fatti, link = costruisci(apps, scrivi=False)
    if errori:
        print("\n".join(errori)); sys.exit(1)
    if solo:
        print("ok"); sys.exit(0)
    errori, fatti, link = costruisci(apps)
    if errori:
        print("\n".join(errori)); sys.exit(1)
    # nessun link rotto
    rotti = [f for f in os.listdir(apps) if os.path.islink(os.path.join(apps, f)) and not os.path.exists(os.path.join(apps, f))]
    if rotti:
        print("link rotti:", rotti); sys.exit(1)
    print(f"{fatti} icone di programma, {link} nomi alternativi")
