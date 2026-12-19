#!/usr/bin/env python3
# Core:handy — gesti della mano con la webcam (motore)
# Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
#
# Riconosce la mano nei fotogrammi della webcam (MediaPipe Gesture
# Recognizer, tutto in locale) e trasforma pochi gesti in azioni.
# Per non scattare mentre si parla o si gesticola ci vuole l'attivazione:
# la mano aperta tenuta ferma per un attimo; poi, per qualche secondo, un
# gesto tenuto (anche l'indice che punta in una direzione), un colpo della
# mano aperta (sfogliare) o con indice e medio alzati fanno l'azione.
#
# Gesti e azioni in ~/.config/corewm/handy.toml (l'interfaccia grafica lo
# scrive; vedi handy.toml.esempio): si rilegge da solo quando cambia.
# Per l'interfaccia: lo stato in $XDG_RUNTIME_DIR/corewm-handy.json e,
# finché l'interfaccia lo chiede, un'anteprima della webcam.

import argparse
import json
import os
import shutil
import signal
import subprocess
import sys
import threading
import time
import tomllib
import unicodedata

NOME = "corewm-handy"
CREDITI = "Guido Cauli <guido.cauli@gmail.com>"
VERSIONE = "@VERSIONE@"

MODELLO_URL = "https://storage.googleapis.com/mediapipe-models/gesture_recognizer/gesture_recognizer/float16/1/gesture_recognizer.task"
MODELLO_SHA256 = "97952348cf6a6a4915c2ea1496b4b37ebabc50cbbf80571435643c455f2b0482"

# la taratura (corewm-handy calibrate, pagina Taratura): soglie misurate
# sulla mano e sulla webcam di chi la usa
TARATURA = {
    "v_quiete": 0.25,          # sotto questa velocità la mano è ferma (immagini/s)
    "fermo": 0.06,             # quanto può muoversi un gesto tenuto
    "v_sfoglia": 0.6,          # velocità minima di un colpo per sfogliare
    "d_sfoglia": 0.15,         # lunghezza minima di un colpo (frazione dell'immagine)
    "punta_estensione": 0.55,  # indice teso: punta-nocca rispetto al palmo
    "punta_piega": 1.05,       # dita piegate: punta-polso rispetto alla falange
}

# gesti del modello: None, Closed_Fist, Open_Palm, Pointing_Up (qui
# point_up: l'indice che punta si riconosce in quattro direzioni, point_*), Thumb_Down,
# Thumb_Up, Victory, ILoveYou; in più quelli di movimento: swipe_* (un colpo
# della mano aperta, già specchiato: come lo vedi tu), victory_* (un colpo con
# indice e medio alzati), palm_near e palm_far (la mano aperta che si avvicina
# o si allontana)
PREDEFINITI = {
    "gesti": {
        "camera": "0",           # numero di /dev/videoN, oppure un file video (prove)
        "fps": 20,               # fotogrammi al secondo con una mano in vista
        "fps_riposo": 6,         # senza mani da qualche secondo
        "attivazione": 0.4,      # secondi di mano aperta per mettersi in ascolto
        "ascolto": 3.0,          # secondi di ascolto dopo l'attivazione
        "tenuta": 0.2,           # secondi di gesto tenuto per l'azione
        "mano_vicina": True,     # con due mani vale la più vicina (più CPU)
        "movimenti_liberi": True,  # i colpi anche senza attivazione
        "ripeti": 0.45,          # le azioni ripetibili tornano ogni tot secondi
        "soglia": 0.5,           # sicurezza minima del riconoscimento
        "sempre_in_ascolto": False,  # senza attivazione (più comodo, più falsi allarmi)
        "accendi_webcam": True,  # accende la webcam integrata (firmware del portatile) e la rispegne
        "avvisi": True,          # notifica breve su attivazione e azioni
        "anteprima": True,       # immagine della webcam per l'interfaccia (se aperta)
        # le azioni che si ripetono tenendo il gesto (volume, il dito che punta)
        "ripetibili": ["Thumb_Up", "Thumb_Down", "point_left", "point_right", "point_up", "point_down"],
    },
    "azioni": {
        "Thumb_Up": "action:volume-up",
        "Thumb_Down": "action:volume-down",
        "Victory": "action:play-pause",
        "Closed_Fist": "action:mute",
        "ILoveYou": "action:expose",
        # l'indice che punta: il fuoco alla finestra in quella direzione
        "point_left": "action:focus-left",
        "point_right": "action:focus-right",
        "point_up": "action:focus-up",
        "point_down": "action:focus-down",
        # sfogliare con la mano aperta: colonna accanto (o spazio di lavoro)
        "swipe_left": "action:focus-left",
        "swipe_right": "action:focus-right",
        "swipe_up": "workspace:-1",
        "swipe_down": "workspace:+1",
        # indice e medio alzati che si spostano: la finestra si sposta
        "victory_left": "action:move-left",
        "victory_right": "action:move-right",
        "victory_up": "action:move-up",
        "victory_down": "action:move-down",
        # la mano aperta che si avvicina o si allontana
        "palm_near": "action:maximize",
        "palm_far": "action:expose",
    },
    # i gesti usati (gli altri si ignorano, con l'azione che resta salvata)
    "taratura": dict(TARATURA),
    "abilitati": {
        "Thumb_Up": True, "Thumb_Down": True, "Victory": True, "Closed_Fist": True,
        "ILoveYou": True, "swipe_left": True, "swipe_right": True,
        "point_left": True, "point_right": True, "point_up": True, "point_down": True,
        "swipe_up": True, "swipe_down": True,
        "victory_left": True, "victory_right": True, "victory_up": True, "victory_down": True,
        "palm_near": True, "palm_far": True,
    },
}

NOMI = {
    "Thumb_Up": "pollice in su", "Thumb_Down": "pollice in giù", "Victory": "vittoria",
    "Closed_Fist": "pugno", "ILoveYou": "corna", "Open_Palm": "mano aperta",
    "point_left": "indice a sinistra", "point_right": "indice a destra",
    "point_up": "indice in su", "point_down": "indice in giù",
    "swipe_left": "sfoglia a sinistra", "swipe_right": "sfoglia a destra",
    "swipe_up": "sfoglia in alto", "swipe_down": "sfoglia in basso",
    "victory_left": "due dita a sinistra", "victory_right": "due dita a destra",
    "victory_up": "due dita in alto", "victory_down": "due dita in basso",
    "palm_near": "mano che si avvicina", "palm_far": "mano che si allontana",
}


def cartella_dati():
    base = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
    return os.path.join(base, "corewm-handy")


def file_config():
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
    return os.path.join(base, "corewm", "handy.toml")


def leggi_config(percorso=None):
    c = json.loads(json.dumps(PREDEFINITI))
    p = percorso or file_config()
    if os.path.exists(p):
        with open(p, "rb") as f:
            u = tomllib.load(f)
        c["gesti"].update(u.get("gesti", {}))
        c["azioni"].update(u.get("azioni", {}))
        c["abilitati"].update({k: bool(v) for k, v in u.get("abilitati", {}).items()})
        c["taratura"].update({k: float(v) for k, v in u.get("taratura", {}).items() if k in TARATURA})
        # da una versione senza gli spostamenti in alto e in basso: di lato si
        # cambiava spazio di lavoro, ora si cambia colonna (come l'interfaccia)
        a = u.get("azioni", {})
        if "swipe_up" not in a and a.get("swipe_left") == "workspace:-1" and a.get("swipe_right") == "workspace:+1":
            c["azioni"]["swipe_left"], c["azioni"]["swipe_right"] = "action:focus-left", "action:focus-right"
        # da una versione senza l'indice che punta: si ripete tenendolo
        if "point_left" not in a:
            c["gesti"]["ripetibili"] = list(c["gesti"]["ripetibili"]) + [
                p for p in PUNTARE if p not in c["gesti"]["ripetibili"]]
    return c


def modello():
    p = os.path.join(cartella_dati(), "gesture_recognizer.task")
    if not os.path.exists(p):
        sys.exit(f"{NOME}: model missing, run: {NOME} setup")
    return p


def ctl():
    return os.environ.get("COREWM_CTL") or shutil.which("corewmctl") or "corewmctl"


def avviso(cfg, testo):
    if not cfg["gesti"]["avvisi"] or not shutil.which("notify-send"):
        return
    subprocess.Popen(["notify-send", "-a", "Core:handy", "-t", "1200", "-h", "string:x-canonical-private-synchronous:corewm-handy",
                      "-h", "int:transient:1", "Core:handy", testo], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


# letture della webcam non riuscite e riaperture, per l'interfaccia
CAMERA = {"letture_fallite": 0, "riaperture": 0}

# l'esito dell'ultima azione, per l'interfaccia: "" se è andata bene
ESITO = {"azione": "", "errore": ""}


def esegui(azione, prova=False):
    """action:NOME (azione di ION), workspace:+1/-1/N, altrimenti un comando.
    In un thread, per non fermare la webcam; l'errore finisce nel registro e
    nello stato per l'interfaccia (prima si perdeva in silenzio)."""
    if not azione:
        return
    if prova:
        print(f"AZIONE {azione}", flush=True)
        return
    threading.Thread(target=_esegui, args=(azione,), daemon=True).start()


def _esegui(azione):
    def lancia(cmd):
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=10)
        if r.returncode != 0:
            righe = (r.stderr or r.stdout).strip().splitlines()
            raise RuntimeError(righe[-1] if righe else f"exit {r.returncode}")
        return r.stdout
    try:
        if azione.startswith("action:"):
            lancia([ctl(), "action", azione[7:]])
        elif azione.startswith("workspace:"):
            v = azione[10:]
            if v[:1] in "+-":
                ora = attivo(json.loads(lancia([ctl(), "--json", "workspaces"]) or "{}"))
                n = min(7, max(1, ora + int(v)))
            else:
                n = int(v)
            lancia([ctl(), "go", str(n)])
        else:
            lancia(["sh", "-c", azione])
        ESITO.update(azione=azione, errore="")
    except Exception as e:
        ESITO.update(azione=azione, errore=str(e) or type(e).__name__)
        print(f"{NOME}: {azione}: {ESITO['errore']}", file=sys.stderr, flush=True)


def attivo(stato):
    """Lo spazio attivo dal JSON di corewmctl workspaces (forme diverse tollerate)."""
    if isinstance(stato, dict):
        for k in ("active", "current", "workspace"):
            if isinstance(stato.get(k), int):
                return stato[k]
        ws = stato.get("workspaces") or stato.get("spazi") or []
    else:
        ws = stato
    for w in ws:
        if isinstance(w, dict) and (w.get("active") or w.get("focused")):
            return int(w.get("number") or w.get("index") or w.get("n") or 1)
    return 1


TOLLERANZA = 0.3   # secondi di buco tollerati dentro un gesto
# Gli spostamenti sono colpi, dal movimento e non dalla posizione: un colpo
# rapido, come per girare pagina, fa un'azione sola e il ritorno della mano
# si ignora. Con la mano aperta (swipe_*) conta il palmo, con indice e medio
# alzati (victory_*) le loro punte. L'asse principale deve prevalere
# sull'altro (niente diagonali ambigue).
PREVALENZA = 1.5
RITORNO = 0.8          # secondi dopo un colpo in cui il verso opposto è il ritorno
REFRATTARIO = 0.3      # secondi dopo un colpo in cui non ne scatta un altro
DURATA_COLPO = 0.7     # un colpo dura al più tanto dalla partenza
FINESTRA_COLPO = 0.8   # la mano persa fino a tanto non perde la sua forma né il colpo
SALTO = 0.2            # la mano ricompare tanto lontano: il colpo era nascosto
QUIETE = 0.25          # secondi da ferma per poter cambiare verso
# due forme che si spostano: la mano aperta (swipe_*) e indice e medio
# alzati (victory_*); i nomi finiscono con la direzione
FORME = {"Open_Palm": "swipe", "Victory": "victory"}
PUNTARE = ("point_left", "point_right", "point_up", "point_down")
DIREZIONI = ("left", "right", "up", "down")
SPOSTAMENTI = tuple(f"{f}_{d}" for f in ("swipe", "victory") for d in DIREZIONI) + ("palm_near", "palm_far")
OPPOSTA = {"left": "right", "right": "left", "up": "down", "down": "up", "near": "far", "far": "near"}
PROFONDITA = ("palm_near", "palm_far")
VICINANZA = 1.3        # avvicinandosi la grandezza della mano cresce almeno tanto
PALMO_MIN = 0.9        # e la misura più lunga del palmo non cala sotto tanto
                       # (allontanandosi deve calare almeno fin lì)
TENUTA_FORMA = 0.6   # secondi da fermo per la vittoria, che si può anche spostare


class Macchina:
    """Attivazione, ascolto, gesti tenuti e spostamenti laterali."""

    def __init__(self, cfg, prova=False):
        self.cfg, self.prova = cfg, prova
        g = cfg["gesti"]
        self.t_att, self.t_ascolto, self.t_tenuta = float(g["attivazione"]), float(g["ascolto"]), float(g["tenuta"])
        self.t_ripeti, self.soglia = float(g["ripeti"]), float(g["soglia"])
        self.ascolto_fino = 0.0
        self.palmo_da = None       # da quando la mano aperta è ferma
        self.gesto, self.gesto_da = None, 0.0
        self.ultima_azione = -1e9
        self.traccia = []          # (t, x, y del palmo) recenti, per la velocità
        self.ancora = None         # da dove si conta il passo
        self.verso = ""            # il verso del movimento in corso (dopo un passo)
        self.quieto_da = None      # da quando la mano è ferma
        tara = cfg.get("taratura", TARATURA)
        self.v_quiete = float(tara.get("v_quiete", TARATURA["v_quiete"]))
        self.fermo = float(tara.get("fermo", TARATURA["fermo"]))
        self.v_sfoglia = max(0.6, float(tara.get("v_sfoglia", TARATURA["v_sfoglia"])))
        # con un minimo: sotto, anche abbassare il braccio sembra un colpo
        self.d_sfoglia = max(0.12, float(tara.get("d_sfoglia", TARATURA["d_sfoglia"])))
        # la mano a riposo prima di un colpo (velocità da un fotogramma
        # all'altro): poco più della quiete
        self.v_riposo = min(max(0.25, 2 * self.v_quiete), 0.35)
        self.forma = ""            # la forma che si sposta: swipe o victory
        self.t_colpo, self.verso_colpo = -10.0, ""   # per sfogliare
        # la mano aperta che si avvicina o si allontana
        self.zeta, self.armato_z, self.t_z, self.verso_z = [], None, -10.0, ""
        self.grandezze = []        # (t, grandezza) della mano aperta nell'ultimo secondo
        self.uscita_vista = False
        self.armato = self.armato_y = None
        self.picco = [0.0, 0.0]
        self.storia = []           # (t, x, y) della mano nell'ultimo secondo
        self.candidata, self.forma_t, self.altro = ("", 0), -10.0, 0
        # spostamenti anche senza attivazione (un colpo di mano aperta è già
        # un gesto voluto)
        self.liberi = bool(g.get("movimenti_liberi", True))
        self.ripetizioni = 0
        self.gesto_pos = (0.0, 0.0)
        self.ultima = ("", 0.0)    # ultima azione fatta (gesto, t), per l'interfaccia
        self.sempre = bool(g.get("sempre_in_ascolto", False))
        self.buco_da = None        # da quando la mano manca o non è riconosciuta

    def in_ascolto(self, t):
        return self.sempre or t < self.ascolto_fino

    def avanzamento(self, t):
        """0…1: quanto manca all'ascolto con la mano aperta ferma (per l'anteprima)."""
        if self.in_ascolto(t) or self.palmo_da is None or self.t_att <= 0:
            return 0.0
        return min(1.0, (t - self.palmo_da[0]) / self.t_att)

    def azzera_movimento(self):
        self.traccia, self.ancora, self.verso, self.quieto_da = [], None, "", None
        self.armato = self.armato_y = None
        self.picco = [0.0, 0.0]

    def aggiorna_forma(self, t, gesto, dalle_dita=False):
        """La forma che si muove ("swipe", "victory" o ""); dalle_dita: letta
        dalla geometria delle dita (il modello era incerto), meno sicura."""
        if gesto in FORME:
            f = FORME[gesto]
            self.altro = 0
            if f != self.forma:
                # una forma nuova vale subito se non ce n'era una, altrimenti
                # dopo tre fotogrammi (qualche fotogramma sbagliato nel
                # movimento no)
                self.candidata = (f, self.candidata[1] + 1 if self.candidata[0] == f else 1)
                if not self.forma or self.candidata[1] >= (3 if dalle_dita else 2):
                    self.azzera_movimento()
                    self.storia = self.storia[-1:]
                    self.forma = f
            self.forma_t = t
        elif gesto is None:
            if self.forma and t - self.forma_t > FINESTRA_COLPO:
                self.forma = ""
        elif gesto != "None":
            # un altro gesto riconosciuto per qualche fotogramma: la forma finisce
            self.altro += 1
            if self.altro >= 3 and self.forma:
                self.forma = ""
                self.azzera_movimento()
        return self.forma

    def velocita(self, t, x, y):
        """Aggiorna la traccia e la quiete; la velocità sugli ultimi 0,15 s."""
        self.traccia = [p for p in self.traccia if t - p[0] <= 0.3] + [(t, x, y)]
        t0, x0, y0 = next(p for p in self.traccia if t - p[0] <= 0.15)
        if t - t0 < 0.03:
            return None        # un punto solo (traccia appena azzerata): non si sa
        v = ((x - x0) ** 2 + (y - y0) ** 2) ** 0.5 / (t - t0)
        if v < self.v_quiete:
            if self.quieto_da is None:
                self.quieto_da = t
            if t - self.quieto_da >= QUIETE:
                self.verso = ""
        else:
            self.quieto_da = None
        return v

    def sfoglia(self, t, x, y):
        """Un colpo della mano aperta: la direzione o "".
        Un colpo vero parte da ferma: la mano sta un attimo sotto
        la velocità di riposo, poi scatta. Il ritorno invece parte dal fondo
        del colpo senza fermarsi (la mano gira e torna): così si distinguono
        anche quando sono veloci uguali. Nel colpo la webcam sfoca e il
        modello perde la mano per qualche fotogramma: conta dove era a riposo
        e dove è ora."""
        self.velocita(t, x, y)
        # la velocità da un fotogramma all'altro, per asse
        va = None
        if len(self.traccia) >= 2:
            (ta, xa, ya), (tb, xb, yb) = self.traccia[-2], self.traccia[-1]
            if 0 < tb - ta <= 0.2:
                va = ((xb - xa) / (tb - ta), (yb - ya) / (tb - ta))
                # il picco dalla partenza: chi parte piano e poi scatta ha la
                # media bassa ma il picco alto
                for asse in (0, 1):
                    self.picco[asse] = max(self.picco[asse], abs(va[asse]))
        # prima il colpo con la partenza di prima: in fondo al colpo la mano
        # rallenta, e riarmare subito lo perderebbe
        candidati = []
        for asse, origine in ((0, self.armato), (1, self.armato_y)):
            if origine is None:
                continue
            t0, x0, y0 = origine
            dt = t - t0
            if dt > DURATA_COLPO:
                if asse == 0:
                    self.armato = None    # troppo lento per un colpo
                else:
                    self.armato_y = None
                continue
            dx, dy = x - x0, y - y0
            lungo, largo = (dx, dy) if asse == 0 else (dy, dx)
            if dt <= 0 or abs(lungo) < self.d_sfoglia:
                continue
            if abs(lungo) / dt < self.v_sfoglia and self.picco[asse] < max(self.v_sfoglia, 0.8):
                continue
            if abs(lungo) < abs(largo) * PREVALENZA:
                continue
            # in alto o in basso con la mano che intanto cresce o cala molto:
            # si avvicina o si allontana (il palmo sale o scende), non sfoglia
            if asse == 1 and self.profonda(t0):
                continue
            d = ("right" if lungo > 0 else "left") if asse == 0 else ("down" if lungo > 0 else "up")
            candidati.append((abs(lungo), d))
        if candidati:
            # il ritorno subito dopo un colpo (anche con una piccola sosta in fondo)
            return self.conta_colpo(t, max(candidati)[1])
        # poi la partenza: un attimo di mano quasi ferma lungo l'asse del
        # colpo (anche un solo fotogramma a 15 fps) prima di partire; nel giro
        # in fondo al colpo la mano non si ferma mai del tutto. Per asse
        # perché la mano, ferma di lato, spesso scende o sale un po' mentre
        # si prepara
        if va is not None:
            ta, xa, ya = self.traccia[-2]
            if abs(va[0]) < self.v_riposo:
                self.armato, self.picco[0] = (t, x, y), 0.0
            if abs(va[1]) < self.v_riposo:
                self.armato_y, self.picco[1] = (t, x, y), 0.0
            # colpi ripetuti nello stesso verso: dopo il ritorno la mano
            # riparte subito, senza fermarsi; l'inversione vale come
            # partenza se il colpo nuovo va come quello di prima
            if len(self.traccia) >= 3 and t - self.t_colpo < 2.5:
                t0, x0, y0 = self.traccia[-3]
                if 0 < ta - t0 <= 0.2:
                    for asse, (p0, p1, p2) in enumerate(((x0, xa, x), (y0, ya, y))):
                        nuovo = p2 - p1
                        if (p1 - p0) * nuovo < 0 and abs(nuovo) > 0.005:
                            d = ("right" if nuovo > 0 else "left") if asse == 0 else ("down" if nuovo > 0 else "up")
                            if d == self.verso_colpo:
                                self.picco[asse] = abs(va[asse])
                                if asse == 0:
                                    self.armato = (ta, xa, ya)
                                else:
                                    self.armato_y = (ta, xa, ya)
        return ""
    def colpo_nascosto(self, t, gesto, x, y):
        """La direzione di un colpo che la webcam non ha visto intero, o "".
        - la mano sparisce mentre scatta da ferma: vale la sua velocità
          nell'ultimo fotogramma visto e quanto si era già spostata
        - la mano ricompare lontana (SALTO) dopo un attimo: il colpo è
          avvenuto mentre non si vedeva"""
        if gesto is None:
            if self.uscita_vista or len(self.traccia) < 2:
                return ""
            self.uscita_vista = True
            (ta, xa, ya), (tb, xb, yb) = self.traccia[-2], self.traccia[-1]
            if t - tb > 0.15 or not 0 < tb - ta <= 0.2:
                return ""
            vx, vy = (xb - xa) / (tb - ta), (yb - ya) / (tb - ta)
            for asse, origine in ((0, self.armato), (1, self.armato_y)):
                if origine is None or tb - origine[0] > DURATA_COLPO:
                    continue
                if asse == 1 and self.profonda(origine[0]):
                    continue
                v_lungo, v_largo = (vx, vy) if asse == 0 else (vy, vx)
                fatto = (xb - origine[1]) if asse == 0 else (yb - origine[2])
                if abs(v_lungo) >= max(self.v_sfoglia, 0.8) and abs(v_lungo) >= abs(v_largo) * PREVALENZA \
                        and fatto * v_lungo > 0 and abs(fatto) >= 0.3 * self.d_sfoglia:
                    d = ("right" if v_lungo > 0 else "left") if asse == 0 else ("down" if v_lungo > 0 else "up")
                    return self.conta_colpo(t, d)
            return ""
        self.uscita_vista = False
        if not self.traccia:
            return ""
        tb, xb, yb = self.traccia[-1]
        if not 0.12 <= t - tb <= FINESTRA_COLPO:
            return ""
        dx, dy = x - xb, y - yb
        if max(abs(dx), abs(dy)) < max(SALTO, 1.5 * self.d_sfoglia):
            return ""
        if abs(dx) >= abs(dy) * PREVALENZA:
            d = "right" if dx > 0 else "left"
        elif abs(dy) >= abs(dx) * PREVALENZA:
            d = "down" if dy > 0 else "up"
        else:
            return ""
        self.traccia = [(t, x, y)]
        return self.conta_colpo(t, d)

    def profonda(self, t0):
        """La mano aperta è cresciuta o calata molto da t0 a ora: si sta
        avvicinando o allontanando."""
        if self.forma != "swipe" or not self.grandezze:
            return False
        g0 = min(self.grandezze, key=lambda p: abs(p[0] - t0))
        if abs(g0[0] - t0) >= 0.1:
            return False
        r = self.grandezze[-1][1] / g0[1]
        return r >= 1.25 or r <= 0.8

    def profondita(self, t, punti, x, y):
        """La mano aperta che si avvicina ("near") o si allontana ("far"), o "".
        Conta la grandezza di tutta la mano (il rettangolo che contiene i 21
        punti): avvicinandosi cresce molto, girando la mano (come nello
        sfogliare) cambia poco. Spingendo la mano verso la webcam il palmo si
        inclina e scende nell'immagine: conta solo lo spostamento di lato (di
        lato è un colpo). La misura più lunga del palmo (polso e nocche) non
        deve calare avvicinandosi e deve calare allontanandosi: girando la mano
        resta quella di lungo il braccio. Parte da un attimo di mano ferma e il
        ritorno non conta, come i colpi."""
        xs, ys = [p[0] for p in punti], [p[1] for p in punti]
        k = ((max(xs) - min(xs)) * (max(ys) - min(ys))) ** 0.5
        d = lambda i, j: ((punti[i][0] - punti[j][0]) ** 2 + (punti[i][1] - punti[j][1]) ** 2) ** 0.5
        m = max(d(0, 5), d(0, 17), d(5, 17), d(0, 9))
        if k <= 1e-6 or m <= 1e-6:
            return ""
        prima = self.zeta[-1] if self.zeta else None
        self.zeta = [(t, k, m, x)]
        self.grandezze = [p for p in self.grandezze if t - p[0] <= 1.0] + [(t, k)]
        risultato = ""
        if self.armato_z is not None:
            t0, k0, m0, x0 = self.armato_z
            if t - t0 > DURATA_COLPO:
                self.armato_z = None
            elif abs(x - x0) > 0.1:
                pass                       # si sposta di lato: è un colpo
            elif k / k0 >= VICINANZA and m / m0 >= PALMO_MIN:
                risultato = "near"
            elif k / k0 <= 1 / VICINANZA and m / m0 <= PALMO_MIN:
                risultato = "far"
        if risultato:
            self.armato_z = None
            if t - self.t_z < REFRATTARIO or t - self.t_colpo < 0.5:
                return ""
            if risultato == OPPOSTA.get(self.verso_z) and t - self.t_z < RITORNO:
                return ""                  # il ritorno
            self.verso_z, self.t_z = risultato, t
            return risultato
        # la partenza: misure quasi ferme da un fotogramma all'altro
        if prima is not None and 0 < t - prima[0] <= 0.2:
            dt = t - prima[0]
            if abs(k / prima[1] - 1) / dt < 0.6 and abs(m / prima[2] - 1) / dt < 0.6:
                self.armato_z = (t, k, m, x)
        return ""

    def conta_colpo(self, t, d):
        """Un colpo in direzione d, se non è il ritorno di quello prima."""
        self.armato = self.armato_y = None
        self.picco = [0.0, 0.0]
        # due colpi a pochi centesimi l'uno dall'altro sono lo stesso (visto
        # mentre spariva e quando è ricomparsa)
        if t - self.t_colpo < REFRATTARIO:
            return ""
        if d == OPPOSTA.get(self.verso_colpo) and t - self.t_colpo < RITORNO:
            return ""
        self.verso_colpo, self.t_colpo = d, t
        return d

    def passo(self, t, gesto, punteggio, x, y=0.5, punti=None, aspetto=4 / 3):
        """gesto: nome o None; x, y: posizione del polso 0…1 (x specchiata);
        punti: i 21 punti della mano, per la forma che si muove."""
        if gesto is not None and punteggio < self.soglia:
            gesto = "None"
        # la forma per i movimenti: quella del modello se sicura, altrimenti
        # quella delle dita (nel movimento il modello sbaglia spesso)
        gesto_forma = gesto
        if gesto == "None" and punti:
            gesto_forma = forma_dita(punti, aspetto) or "None"
        # la mano che si muove: dove è stata nell'ultimo secondo e con quale
        # forma è partita (aperta o con indice e medio alzati). Nel movimento
        # il modello la sfoca e sbaglia il gesto: la forma resta quella di
        # partenza finché un'altra non si vede per qualche fotogramma
        if gesto is not None:
            self.storia = [p for p in self.storia if t - p[0] <= 1.0] + [(t, x, y)]
        forma_prima = self.forma
        forma = self.aggiorna_forma(t, gesto_forma, gesto_forma != gesto)
        libero = self.in_ascolto(t) or self.liberi
        d = ""
        # il colpo che la webcam non vede: la mano sparisce mentre scatta
        # (mossa, il modello la perde) o ricompare lontana dopo un attimo
        # dove si guarda il movimento: il palmo per la mano aperta, le punte
        # di indice e medio per le due dita (il colpo con due dita si fa
        # col polso: le punte si spostano molto più del palmo). Entrambi sono
        # colpi: uno per azione, il ritorno della mano non conta
        quale = forma or forma_prima
        mx, my = x, y
        if quale == "victory" and punti and len(punti) > 12:
            mx, my = (punti[8][0] + punti[12][0]) / 2, (punti[8][1] + punti[12][1]) / 2
        if libero and quale and t - self.t_z >= 0.5 and any(self.abilitato(f"{quale}_{v}") for v in DIREZIONI):
            d = self.colpo_nascosto(t, gesto, mx, my)
            if d:
                forma = quale
        nome = f"{forma}_{d}" if d else ""
        # la mano aperta che si avvicina o si allontana: prima dello
        # sfogliare, perché spingendo la mano verso la webcam il palmo scende
        # e sembrerebbe un colpo in basso
        if not d and gesto is not None and libero and forma == "swipe" and punti and len(punti) > 17 \
                and any(self.abilitato(p) for p in PROFONDITA):
            z = self.profondita(t, punti, x, y)
            if z and self.abilitato(f"palm_{z}"):
                d, nome = z, f"palm_{z}"
                self.armato = self.armato_y = None
        if not d and gesto is not None and libero and forma and any(self.abilitato(f"{forma}_{v}") for v in DIREZIONI):
            # dopo un avvicinamento la mano che si sposta ancora non sfoglia
            if t - self.t_z >= 0.5:
                d = self.sfoglia(t, mx, my)
                nome = f"{forma}_{d}" if d else ""
        if d:
            if True:
                prima = self.ascolto_fino
                in_ascolto = self.in_ascolto(t)
                self.azione(t, nome, fine=False)
                # in ascolto si resta in ascolto (più spostamenti di fila);
                # uno spostamento libero non mette in ascolto gli altri gesti
                self.ascolto_fino = max(prima, t + self.t_ascolto) if in_ascolto else prima
                # il gesto fermo (vittoria) riparte da capo
                self.gesto = None
                return
        elif gesto is None and self.traccia and t - self.traccia[-1][0] > FINESTRA_COLPO:
            # la mano persa nel movimento per un attimo non azzera il conto;
            # persa più a lungo sì (il verso resta: se rientra tornando
            # indietro, non scatta)
            verso = self.verso
            self.azzera_movimento()
            self.verso = verso
        # un fotogramma perso o non riconosciuto (succede spesso, anche con la
        # mano ferma) non interrompe un gesto tenuto né l'attivazione
        if gesto in (None, "None"):
            if self.buco_da is None:
                self.buco_da = t
            if t - self.buco_da < TOLLERANZA and (self.gesto is not None or self.palmo_da is not None):
                return
        else:
            self.buco_da = None
        # mano aperta: attivazione (ferma) o resta in ascolto
        if gesto == "Open_Palm":
            if self.in_ascolto(t):
                self.ascolto_fino = max(self.ascolto_fino, t + 1.0)
            else:
                if self.palmo_da is None or abs(x - self.palmo_da[1]) > 0.08 or abs(y - self.palmo_da[2]) > 0.08:
                    self.palmo_da = (t, x, y)   # appena comparsa o si muove: non ancora
                elif t - self.palmo_da[0] >= self.t_att:
                    self.palmo_da = None
                    self.ascolto_fino = t + self.t_ascolto
                    self.log(t, "in ascolto")
                    avviso(self.cfg, "In ascolto")
            self.gesto = None
            return
        self.palmo_da = None
        if not self.in_ascolto(t) or gesto in (None, "None"):
            self.gesto = None
            return
        # un gesto tenuto sta fermo: se si sposta, il conto riparte (così
        # indice e medio che si spostano non fanno anche l'azione della vittoria)
        if gesto != self.gesto or abs(x - self.gesto_pos[0]) > self.fermo or abs(y - self.gesto_pos[1]) > self.fermo:
            self.gesto, self.gesto_da, self.gesto_pos = gesto, t, (x, y)
            return
        tenuto = t - self.gesto_da
        # una forma che ha anche gli spostamenti (indice e medio) aspetta un
        # po' di più ferma: prima di spostarla di solito la si alza e si esita
        attesa = self.t_tenuta
        if gesto in FORME and any(self.abilitato(f"{FORME[gesto]}_{d}") for d in DIREZIONI):
            attesa = max(attesa, TENUTA_FORMA)
        if tenuto >= attesa and self.abilitato(gesto):
            ripetibile = gesto in self.cfg["gesti"]["ripetibili"]
            # le ripetizioni come i tasti: la prima dopo una pausa più lunga
            ripeti = max(self.t_ripeti, 0.6) if self.ripetizioni == 0 else self.t_ripeti
            if self.ultima_azione < self.gesto_da:
                self.ripetizioni = 0
                self.azione(t, gesto, fine=not ripetibile)
            elif ripetibile and t - self.ultima_azione >= ripeti:
                self.ripetizioni += 1
                self.azione(t, gesto, fine=False)

    def abilitato(self, gesto):
        return bool(self.cfg["abilitati"].get(gesto, False)) and bool(self.cfg["azioni"].get(gesto, ""))

    def azione(self, t, gesto, fine=True):
        if not self.abilitato(gesto):
            return
        self.ultima = (gesto, t)
        a = self.cfg["azioni"].get(gesto, "")
        self.log(t, f"{NOMI.get(gesto, gesto)} → {a or '(niente)'}")
        if a:
            esegui(a, self.prova)
            if not self.prova and not gesto.startswith("Thumb"):
                avviso(self.cfg, NOMI.get(gesto, gesto))
        self.ultima_azione = t
        # dopo un'azione si resta in ascolto per il tempo pieno: un gesto
        # dopo l'altro senza riattivare (prima l'ascolto si chiudeva e i
        # gesti seguenti sembravano non letti); lo stesso gesto tenuto non
        # si ripete se non è ripetibile
        self.ascolto_fino = max(self.ascolto_fino, t + self.t_ascolto)

    def log(self, t, testo):
        if self.prova or os.environ.get("COREWM_GESTI_DEBUG"):
            print(f"{t:8.2f} {testo}", flush=True)


def apri_riconoscitore(video, mani=2):
    import mediapipe as mp
    from mediapipe.tasks.python import BaseOptions, vision
    modo = vision.RunningMode.VIDEO if video else vision.RunningMode.IMAGE
    opz = vision.GestureRecognizerOptions(base_options=BaseOptions(model_asset_path=modello()),
                                          running_mode=modo, num_hands=mani,
                                          min_hand_detection_confidence=0.5, min_hand_presence_confidence=0.5,
                                          min_tracking_confidence=0.6)
    return mp, vision.GestureRecognizer.create_from_options(opz)


def chiudi(ric):
    """Chiude il riconoscitore una volta sola: il suo __del__ lo richiuderebbe
    a interprete già smontato, con un errore nel registro."""
    ric.close()
    ric.close = lambda: None


def misura(punti):
    """Centro del palmo (polso e nocche: non salta quando cambiano le dita)
    e grandezza della mano (polso-nocca del medio e larghezza delle nocche,
    che non cambiano con le dita): più grande vuol dire più vicina."""
    palmo = [punti[i] for i in (0, 5, 9, 13, 17)]
    x, y = sum(p[0] for p in palmo) / 5, sum(p[1] for p in palmo) / 5
    d = lambda a, b: ((punti[a][0] - punti[b][0]) ** 2 + (punti[a][1] - punti[b][1]) ** 2) ** 0.5
    return x, y, d(0, 9) + d(5, 17)


def leggi_risultato(res, prec=None, aspetto=4 / 3, tara=None):
    """(gesto, punteggio, x e y del centro del palmo, punti della mano) o
    (None, 0, 0, 0, []) senza mani. Con due mani vale la più vicina (la più
    grande); quella seguita finora resta finché l'altra non è chiaramente
    più vicina, così non si salta da una mano all'altra. prec: (x, y) della
    mano seguita nel fotogramma prima."""
    if not res.gestures or not res.hand_landmarks:
        return None, 0.0, 0.0, 0.0, []
    mani = []
    for i in range(min(len(res.gestures), len(res.hand_landmarks))):
        punti = [(p.x, p.y) for p in res.hand_landmarks[i]]
        x, y, g = misura(punti)
        mani.append((g, x, y, i, punti))
    scelta = max(mani)
    if prec is not None and len(mani) > 1:
        seguita = min(mani, key=lambda m: (m[1] - prec[0]) ** 2 + (m[2] - prec[1]) ** 2)
        if scelta[0] < seguita[0] * 1.25:
            scelta = seguita
    _, x, y, i, punti = scelta
    c = res.gestures[i][0]
    nome, sicurezza = c.category_name, c.score
    # l'indice che punta in una direzione (il modello conosce solo in su)
    if nome in ("Pointing_Up", "None") or sicurezza < 0.5:
        t_ = tara or TARATURA
        d = punta(punti, aspetto, t_.get("punta_estensione", 0.55), t_.get("punta_piega", 1.05)) \
            or ("up" if nome == "Pointing_Up" else "")
        if d:
            nome, sicurezza = f"point_{d}", max(sicurezza, 0.8)
    return nome, sicurezza, x, y, punti


def metriche_dita(punti, aspetto=4 / 3):
    """Le misure su cui si decide se l'indice punta: estensione dell'indice
    (punta-nocca / palmo), se la punta è oltre la falange, la piega più
    aperta fra medio, anulare e mignolo (punta-polso / falange-polso) e il
    vettore dell'indice."""
    d = lambda a, b: (((punti[a][0] - punti[b][0]) * aspetto) ** 2 + (punti[a][1] - punti[b][1]) ** 2) ** 0.5
    palmo = d(0, 9) or 1e-6
    piega = max(d(0, t) / (d(0, p) or 1e-6) for p, t in ((10, 12), (14, 16), (18, 20)))
    vx, vy = (punti[8][0] - punti[5][0]) * aspetto, punti[8][1] - punti[5][1]
    return d(5, 8) / palmo, d(0, 8) >= d(0, 6), piega, vx, vy


def forma_dita(punti, aspetto=4 / 3):
    """La forma della mano dalle dita, senza il modello: "Open_Palm" (indice,
    medio e almeno un'altra tesa), "Victory" (indice e medio tesi, anulare e
    mignolo piegati) o "". Nel movimento il modello dà spesso "None" o una
    sicurezza bassa anche con la mano aperta: le dita invece si leggono bene."""
    if len(punti) < 21:
        return ""
    d = lambda a, b: (((punti[a][0] - punti[b][0]) * aspetto) ** 2 + (punti[a][1] - punti[b][1]) ** 2) ** 0.5
    r = [d(0, t) / (d(0, p) or 1e-6) for p, t in ((6, 8), (10, 12), (14, 16), (18, 20))]
    tese = [x >= 1.12 for x in r]
    if tese[0] and tese[1] and (tese[2] or tese[3]):
        return "Open_Palm"
    # vittoria: anulare e mignolo chiaramente piegati (con la mano girata nel
    # movimento sembrano piegati a metà anche se la mano è aperta)
    if r[0] >= 1.15 and r[1] >= 1.15 and r[2] <= 0.92 and r[3] <= 0.92:
        return "Victory"
    return ""


def punta(punti, aspetto=4 / 3, estensione=0.55, piega_max=1.05):
    """La direzione dell'indice teso con medio, anulare e mignolo piegati
    ("left", "right", "up", "down") o "". Le coordinate sono normalizzate
    sull'immagine: x si moltiplica per larghezza/altezza per gli angoli."""
    if len(punti) < 21:
        return ""
    est, oltre, piega, vx, vy = metriche_dita(punti, aspetto)
    # l'indice teso: la punta lontana dalla nocca e più lontana dal polso
    # della sua seconda falange; le altre dita piegate: la punta non più
    # lontana dal polso della falange
    if est < estensione or not oltre or piega > piega_max:
        return ""
    if abs(vx) >= abs(vy) * 1.2:
        return "right" if vx > 0 else "left"
    if abs(vy) >= abs(vx) * 1.2:
        return "down" if vy > 0 else "up"
    return ""


# le ossa della mano tra i 21 punti di MediaPipe (polso 0, pollice 1-4, …)
OSSA = [(0, 1), (1, 2), (2, 3), (3, 4), (0, 5), (5, 6), (6, 7), (7, 8), (5, 9), (9, 10), (10, 11),
        (11, 12), (9, 13), (13, 14), (14, 15), (15, 16), (13, 17), (0, 17), (17, 18), (18, 19), (19, 20)]


def disegna(cv2, img, m, t, gesto, punteggio, punti):
    """Sull'anteprima (già ridotta): la mano vista, il gesto con la sua
    sicurezza, lo stato dell'ascolto e l'avanzamento dell'attivazione."""
    h, w = img.shape[:2]
    ascolto = m.in_ascolto(t)
    valido = gesto not in (None, "None") and punteggio >= m.soglia
    colore = (80, 220, 255) if ascolto else (200, 200, 200)   # BGR: ambra in ascolto
    if punti:
        pp = [(int(x * w), int(y * h)) for x, y in punti]
        for a, b in OSSA:
            cv2.line(img, pp[a], pp[b], colore, 1, cv2.LINE_AA)
        for p in pp:
            cv2.circle(img, p, 2, colore, -1, cv2.LINE_AA)
    if gesto is not None:
        # i caratteri Hershey di OpenCV sono solo ASCII: niente accenti né %
        nome = NOMI.get(gesto, "mano") if gesto != "None" else "mano"
        nome = unicodedata.normalize("NFKD", nome).encode("ascii", "ignore").decode()
        testo = f"{nome} {punteggio:.2f}"
        cv2.putText(img, testo, (6, 16), cv2.FONT_HERSHEY_SIMPLEX, 0.45, (0, 0, 0), 3, cv2.LINE_AA)
        cv2.putText(img, testo, (6, 16), cv2.FONT_HERSHEY_SIMPLEX, 0.45,
                    (120, 255, 120) if valido else (160, 160, 160), 1, cv2.LINE_AA)
    if ascolto:
        cv2.rectangle(img, (0, 0), (w - 1, h - 1), (80, 220, 255), 2)
    a = m.avanzamento(t)
    if a > 0:
        cv2.rectangle(img, (0, h - 5), (int(w * a), h - 1), (80, 220, 255), -1)


def runtime(nome):
    return os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", nome)


class Stato:
    """Lo stato per l'interfaccia (JSON scritto in modo atomico, al più 4 volte
    al secondo) e l'anteprima JPEG, solo mentre l'interfaccia è aperta: lo
    dice $XDG_RUNTIME_DIR/corewm-handy.watch, toccato da lei ogni 2 s."""

    def __init__(self, cfg):
        self.cfg = cfg
        self.file = runtime("corewm-handy.json")
        self.anteprima = runtime("corewm-handy.jpg")
        self.ultima_scrittura = 0.0
        self._quando, self._guardato = -10.0, False

    def guardato(self):
        # controllato al più una volta al secondo (si chiede a ogni fotogramma)
        ora = time.monotonic()
        if ora - self._quando >= 1.0:
            self._quando = ora
            try:
                self._guardato = time.time() - os.path.getmtime(runtime("corewm-handy.watch")) < 5
            except OSError:
                self._guardato = False
        return self._guardato

    def scrivi(self, m, t, gesto, punteggio, ms, fps, img=None, punti=()):
        ora = time.monotonic()
        # l'anteprima a ogni fotogramma (fluida), lo stato al più 4 volte al secondo
        if img is not None and self.cfg["gesti"]["anteprima"] and self.guardato():
            import cv2
            p = cv2.resize(img, (400, int(img.shape[0] * 400 / img.shape[1])), interpolation=cv2.INTER_AREA)
            disegna(cv2, p, m, t, gesto, punteggio, punti)
            ok, buf = cv2.imencode(".jpg", p, [cv2.IMWRITE_JPEG_QUALITY, 75])
            if ok:
                with open(self.anteprima + ".tmp", "wb") as f:
                    f.write(buf.tobytes())
                os.replace(self.anteprima + ".tmp", self.anteprima)
        if ora - self.ultima_scrittura < 0.25:
            return
        self.ultima_scrittura = ora
        g, ta = m.ultima
        d = {"on": True, "pid": os.getpid(), "gesture": gesto or "", "score": round(punteggio, 2),
             "listening": m.in_ascolto(t), "last_action": g, "last_action_ago": round(t - ta, 1) if g else -1,
             "ms": round(ms, 1), "fps": fps, "time": time.time(),
             "read_failures": CAMERA["letture_fallite"], "reopens": CAMERA["riaperture"],
             "tracking_resets": CAMERA.get("reset", 0),
             "action_error": ESITO["errore"], "action_failed": ESITO["azione"] if ESITO["errore"] else ""}
        tmp = self.file + ".tmp"
        with open(tmp, "w") as f:
            json.dump(d, f)
        os.replace(tmp, self.file)

    def chiudi(self):
        for p in (self.file, self.anteprima):
            try:
                os.remove(p)
            except OSError:
                pass


def blocca():
    """Una sola istanza: il PID in $XDG_RUNTIME_DIR/corewm-handy.pid."""
    p = runtime("corewm-handy.pid")
    vivo = pid_vivo(p)
    # lo stesso PID dopo il riavvio da sé (execv): il file resta suo
    if vivo and vivo != os.getpid():
        sys.exit(f"{NOME}: already running (pid {vivo})")
    with open(p, "w") as f:
        f.write(str(os.getpid()))
    return p


def pid_vivo(p):
    try:
        pid = int(open(p).read().strip())
        os.kill(pid, 0)
        with open(f"/proc/{pid}/cmdline", "rb") as f:
            if b"handy" not in f.read():
                return 0
        return pid
    except Exception:
        return 0


def webcam_integrata(comando):
    """Accende ("on") o rispegne ("off") la webcam integrata dal firmware del
    portatile (corewm-handy power): dipende dal modello (MSI, Lenovo IdeaPad).
    Vero se l'ha accesa ora (era spenta)."""
    import subprocess
    exe = os.environ.get("COREWM_HANDY_BIN") or "corewm-handy"
    args = [exe, "power", comando] + (["--wait"] if comando == "on" else [])
    try:
        r = subprocess.run(args, capture_output=True, text=True, timeout=10)
    except (OSError, subprocess.TimeoutExpired):
        return False
    if r.returncode not in (0, 3) and r.stderr.strip():
        print(r.stderr.strip(), file=sys.stderr, flush=True)
    return comando == "on" and r.returncode == 0 and r.stdout.strip() == "switched on"


def run(args):
    cfg = leggi_config(args.config)
    g = cfg["gesti"]
    sorgente = args.camera if args.camera is not None else str(g["camera"])
    import cv2
    file_video = not sorgente.isdigit()
    accesa_qui = False
    if not file_video and not args.dry_run and g.get("accendi_webcam", True):
        accesa_qui = webcam_integrata("on")
    # riavviato da sé dopo un aggiornamento: la webcam l'aveva accesa lui
    accesa_qui = accesa_qui or os.environ.pop("COREWM_HANDY_ACCESA", "") == "1"
    cam = cv2.VideoCapture(sorgente if file_video else int(sorgente), cv2.CAP_ANY if file_video else cv2.CAP_V4L2)
    if not cam.isOpened():
        if accesa_qui:
            webcam_integrata("off")
        dev = f"/dev/video{sorgente}"
        if not file_video and not os.path.exists(dev):
            sys.exit(f"{NOME}: camera {dev} not found (switched off by the laptop? see: {NOME} cameras, {NOME} power)")
        if not file_video and not os.access(dev, os.R_OK | os.W_OK):
            sys.exit(f"{NOME}: no permission on {dev} (see: {NOME} cameras)")
        sys.exit(f"{NOME}: cannot open camera {sorgente} (busy, or not a capture device; see: {NOME} cameras)")
    if not file_video:
        cam.set(cv2.CAP_PROP_FRAME_WIDTH, 640)
        cam.set(cv2.CAP_PROP_FRAME_HEIGHT, 480)
        cam.set(cv2.CAP_PROP_BUFFERSIZE, 1)
        # 30 fotogrammi al secondo dalla webcam: meno mosso nei colpi (si
        # leggono poi al ritmo del motore)
        cam.set(cv2.CAP_PROP_FPS, 30)
    pidfile = None if args.dry_run else blocca()
    fermo = {"si": False}
    signal.signal(signal.SIGTERM, lambda *_: fermo.update(si=True))
    signal.signal(signal.SIGINT, lambda *_: fermo.update(si=True))
    # due mani per scegliere la più vicina (circa il doppio della CPU)
    mani = 2 if g.get("mano_vicina", True) else 1
    mp, ric = apri_riconoscitore(True, mani)
    m = Macchina(cfg, prova=args.dry_run)
    stato = None if args.dry_run else Stato(cfg)
    percorso_cfg = args.config or file_config()
    def data_cfg():
        try:
            return os.path.getmtime(percorso_cfg)
        except OSError:
            return 0.0
    data = data_cfg()
    # il motore aggiornato (make install) mentre gira: si riavvia da sé,
    # altrimenti resterebbe la versione vecchia finché non lo si spegne
    codice = os.path.abspath(sys.argv[0])
    def data_codice():
        try:
            return os.path.getmtime(codice)
        except OSError:
            return 0.0
    data_avvio = data_codice()
    riavvia = False
    errore_cfg = ""
    controllo_cfg = time.monotonic()
    fps_vivo, fps_riposo = float(g["fps"]), float(g["fps_riposo"])
    if file_video:
        fps_vivo = fps_riposo = cam.get(cv2.CAP_PROP_FPS) or 15.0
    registro = None if args.dry_run else Registro()
    t0 = time.monotonic()
    ultima_mano = -100.0
    qualita, ultimo_reset, prec_q = [], -100.0, None
    prec = None

    def veloce(t):
        return (registro is not None and registro.f is not None) or t - ultima_mano < 3 or (m.in_ascolto(t) and not m.sempre) or bool(
            stato and cfg["gesti"]["anteprima"] and stato.guardato())
    persi = 0
    n = 0
    lavoro = 0.0
    if not args.dry_run:
        avviso(cfg, "Webcam accesa: mano aperta ferma per mettersi in ascolto")
    try:
        while not fermo["si"]:
            inizio = time.monotonic()
            ok, img = cam.read()
            if not ok:
                if file_video:
                    break
                # webcam scollegata o dopo una sospensione: si riapre ogni 2 s
                # (e si scrive nel registro: ogni riapertura riaccende la luce)
                CAMERA["letture_fallite"] += 1
                if persi == 0:
                    print(f"{NOME}: camera read failed", file=sys.stderr, flush=True)
                time.sleep(0.5)
                persi += 1
                if persi % 4 == 0:
                    CAMERA["riaperture"] += 1
                    print(f"{NOME}: camera reopened ({CAMERA['riaperture']})", file=sys.stderr, flush=True)
                    cam.release()
                    cam = cv2.VideoCapture(int(sorgente), cv2.CAP_V4L2)
                    cam.set(cv2.CAP_PROP_FRAME_WIDTH, 640)
                    cam.set(cv2.CAP_PROP_FRAME_HEIGHT, 480)
                    cam.set(cv2.CAP_PROP_BUFFERSIZE, 1)
                    cam.set(cv2.CAP_PROP_FPS, 30)
                continue
            persi = 0
            # tempo: reale con la webcam, dei fotogrammi con un file
            t = n / fps_vivo if file_video else inizio - t0
            img = cv2.flip(img, 1)   # specchio: destra è la tua destra
            if img.shape[1] > 640:
                img = cv2.resize(img, (640, int(img.shape[0] * 640 / img.shape[1])))
            rgb = cv2.cvtColor(img, cv2.COLOR_BGR2RGB)
            res = ric.recognize_for_video(mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb), int(t * 1000))
            gesto, punteggio, x, y, punti = leggi_risultato(res, prec, img.shape[1] / img.shape[0], cfg.get("taratura"))
            # il tracciamento di MediaPipe a volte resta agganciato a una
            # mano letta male (punti storti, gesto mai riconosciuto) e non la
            # cerca più da capo: se per 2 s la mano c'è ma quasi mai un gesto
            # sicuro, il riconoscitore si riapre
            # buona: un gesto sicuro, una forma leggibile dalle dita (anche con
            # il modello incerto) o la mano che si muove (nel movimento il
            # modello sbaglia, ma il tracciamento va bene: riaprirlo lì
            # interrompeva i colpi)
            mossa = bool(prec_q and punti and abs(x - prec_q[0]) + abs(y - prec_q[1]) > 0.02)
            prec_q = (x, y) if punti else None
            leggibile = bool(punti) and (forma_dita(punti, img.shape[1] / img.shape[0]) != "" or
                                         punta(punti, img.shape[1] / img.shape[0]) != "")
            qualita.append((t, gesto is not None, mossa or leggibile or
                            (gesto not in (None, "None") and punteggio >= float(cfg["gesti"]["soglia"]))))
            qualita = [q for q in qualita if t - q[0] <= 3.0]
            if not file_video and len(qualita) >= 15 and t - ultimo_reset > 8 and qualita[-1][0] - qualita[0][0] > 2.7:
                viste = sum(1 for q in qualita if q[1])
                buone = sum(1 for q in qualita if q[2])
                if viste >= 0.9 * len(qualita) and buone <= 0.15 * viste:
                    chiudi(ric)
                    mp, ric = apri_riconoscitore(True, mani)
                    ultimo_reset, qualita = t, []
                    CAMERA["reset"] = CAMERA.get("reset", 0) + 1
                    print(f"{NOME}: hand tracking reset ({CAMERA['reset']})", file=sys.stderr, flush=True)
            if registro and registro.attivo(cfg, img.shape[1] / img.shape[0]):
                registro.scrivi(t, res, gesto)
            prec = (x, y) if gesto is not None else None
            if gesto is not None:
                ultima_mano = t
            if args.debug:
                print(f"{t:8.2f} {gesto} {punteggio:.2f} x={x:.2f} y={y:.2f}", flush=True)
            # durante la taratura i gesti non fanno azioni (anche tra un
            # passo e l'altro: l'interfaccia tocca corewm-handy.pause)
            if not (registro and registro.in_pausa()):
                m.passo(t, gesto, punteggio, x, y, punti, img.shape[1] / img.shape[0])
            n += 1
            lavoro += time.monotonic() - inizio
            if stato:
                fps_ora = fps_vivo if veloce(t) else fps_riposo
                stato.scrivi(m, t, gesto, punteggio, 1000 * (time.monotonic() - inizio), fps_ora, img, punti)
            # la configurazione cambiata (dall'interfaccia): si rilegge
            if time.monotonic() - controllo_cfg > 1.0:
                controllo_cfg = time.monotonic()
                dc = data_codice()
                if not file_video and dc != data_avvio and dc and time.time() - dc > 1.5:
                    # cambiato da più di un attimo (non a metà scrittura)
                    print(f"{NOME}: engine updated, restarting", file=sys.stderr, flush=True)
                    riavvia = True
                    break
                d = data_cfg()
                if d != data:
                    try:
                        nuova = leggi_config(args.config)
                        cfg.clear()
                        cfg.update(nuova)
                        m = Macchina(cfg, prova=args.dry_run)
                        nuove = 2 if cfg["gesti"].get("mano_vicina", True) else 1
                        if nuove != mani:
                            chiudi(ric)
                            mani = nuove
                            mp, ric = apri_riconoscitore(True, mani)
                        if not file_video:
                            fps_vivo, fps_riposo = float(cfg["gesti"]["fps"]), float(cfg["gesti"]["fps_riposo"])
                        data = d
                    except Exception as e:
                        # scritto a metà o sbagliato: si riprova al giro dopo,
                        # intanto resta la configurazione di prima
                        if str(e) != errore_cfg:
                            print(f"{NOME}: {percorso_cfg}: {e}", file=sys.stderr)
                        errore_cfg = str(e)
            if file_video and not args.dry_run:
                # un video come webcam (prove): alla sua velocità
                attesa = 1.0 / fps_vivo - (time.monotonic() - inizio)
                if attesa > 0:
                    time.sleep(attesa)
            elif not file_video:
                # senza mani da 3 s si va piano (meno CPU e batteria), ma non
                # mentre si guarda l'anteprima: andrebbe a scatti
                fps = fps_vivo if veloce(t) else fps_riposo
                attesa = 1.0 / fps - (time.monotonic() - inizio)
                if attesa > 0:
                    time.sleep(attesa)
    finally:
        cam.release()
        chiudi(ric)
        if registro:
            registro.chiudi()
        if accesa_qui and not riavvia:
            webcam_integrata("off")
        if stato:
            stato.chiudi()
        if pidfile and not riavvia:
            try:
                os.remove(pidfile)
            except OSError:
                pass
        if args.debug or args.dry_run:
            print(f"{n} fotogrammi, {1000 * lavoro / max(n, 1):.0f} ms per fotogramma", flush=True)
    if riavvia:
        if accesa_qui:
            os.environ["COREWM_HANDY_ACCESA"] = "1"
        os.execv(sys.executable, [sys.executable, "-I", codice] + sys.argv[1:])


class Registro:
    """La registrazione per la diagnosi: per ogni fotogramma le mani viste
    (gesto, sicurezza, 21 punti), senza immagini. La chiede corewm-handy
    record scrivendo $XDG_RUNTIME_DIR/corewm-handy.record (JSON: path, seconds o until);
    alla fine il file di richiesta sparisce."""

    def __init__(self):
        self.richiesta = runtime("corewm-handy.record")
        self.f = None
        self.fino = 0.0
        self.controllo = 0.0
        self.pausa = False
        self._quando_pausa, self._pausa_file = -10.0, False

    def attivo(self, cfg, aspetto):
        ora = time.monotonic()
        # controllo frequente (basta uno stat): la durata parte da qui, non
        # da quando è stata scritta la richiesta
        if self.f is None and ora - self.controllo > 0.1:
            self.controllo = ora
            if not os.path.exists(self.richiesta):
                return False
            try:
                with open(self.richiesta) as f:
                    d = json.load(f)
                self.f = open(d["path"], "w")
                self.fino = time.time() + float(d["seconds"]) if "seconds" in d else float(d["until"])
                self.pausa = bool(d.get("pause"))
                self.f.write(json.dumps({"corewm_handy": VERSIONE, "aspect": round(aspetto, 4), "config": cfg,
                                         "label": d.get("label", "")}) + "\n")
            except (OSError, ValueError, KeyError):
                self.f = None
        if self.f is not None and time.time() > self.fino:
            self.f.close()
            self.f = None
            try:
                os.remove(self.richiesta)
            except OSError:
                pass
        return self.f is not None

    def in_pausa(self):
        if self.pausa and self.f is not None:
            return True
        ora = time.monotonic()
        if ora - self._quando_pausa > 0.5:
            self._quando_pausa = ora
            try:
                self._pausa_file = time.time() - os.path.getmtime(runtime("corewm-handy.pause")) < 4
            except OSError:
                self._pausa_file = False
        return self._pausa_file

    def scrivi(self, t, res, scelto):
        mani = []
        for i in range(min(len(res.gestures), len(res.hand_landmarks))):
            c = res.gestures[i][0]
            mani.append({"g": c.category_name, "s": round(c.score, 3),
                         "p": [[round(p.x, 4), round(p.y, 4)] for p in res.hand_landmarks[i]]})
        self.f.write(json.dumps({"t": round(t, 3), "hands": mani, "chosen": scelto}) + "\n")

    def chiudi(self):
        if self.f is not None:
            self.f.close()
            self.f = None
            try:
                os.remove(self.richiesta)
            except OSError:
                pass


def replay(args):
    """Ripassa una registrazione nella macchina dei gesti, senza webcam né
    MediaPipe: che cosa vede e che cosa farebbe, fotogramma per fotogramma."""
    from types import SimpleNamespace as N
    with open(args.file) as f:
        righe = [json.loads(x) for x in f if x.strip()]
    testa = righe[0]
    cfg = leggi_config(args.config) if args.config else json.loads(json.dumps(testa.get("config") or PREDEFINITI))
    cfg["gesti"]["avvisi"] = False
    m = Macchina(cfg, prova=True)
    os.environ["COREWM_GESTI_DEBUG"] = "1"
    prec = None
    for r in righe[1:]:
        res = N(gestures=[[N(category_name=h["g"], score=h["s"])] for h in r["hands"]],
                hand_landmarks=[[N(x=p[0], y=p[1]) for p in h["p"]] for h in r["hands"]])
        gesto, s, x, y, punti = leggi_risultato(res, prec, testa.get("aspect", 4 / 3), cfg.get("taratura"))
        prec = (x, y) if gesto is not None else None
        if args.verbose:
            extra = ""
            if punti:
                extra = f" punta={punta(punti, testa.get('aspect', 4 / 3)) or '-'} " + " ".join(
                    f"{h['g']}:{h['s']:.2f}" for h in r["hands"])
            print(f"{r['t']:8.2f} {gesto or '-':<12} {s:.2f} x={x:.2f} y={y:.2f}"
                  f"{' ASCOLTO' if m.in_ascolto(r['t']) else ''}{extra}", flush=True)
        m.passo(r["t"], gesto, s, x, y, punti, testa.get("aspect", 4 / 3))


# --- taratura ---------------------------------------------------------------
# I passi della taratura (la pagina Taratura li registra uno per uno con
# corewm-handy record --label): che cosa si chiede di fare e che cosa ci si
# aspetta di vedere.
PASSI_TARATURA = {
    "ferma": "Open_Palm", "punta_right": "point_right", "punta_left": "point_left",
    "punta_up": "point_up", "punta_down": "point_down",
    "sfoglia_right": "swipe_right", "sfoglia_left": "swipe_left",
    "pugno": "Closed_Fist", "pollice": "Thumb_Up", "vittoria": "Victory",
}


def _quantile(v, q):
    if not v:
        return None
    v = sorted(v)
    return v[min(len(v) - 1, max(0, int(round(q * (len(v) - 1)))))]


def _limita(v, a, b):
    return max(a, min(b, v))


def _carica_passo(percorso):
    """[(t, gesto del modello, sicurezza, punti)] della mano più vicina."""
    out, aspetto = [], 4 / 3
    try:
        with open(percorso) as f:
            righe = [json.loads(x) for x in f if x.strip()]
    except OSError:
        return out, aspetto
    if righe:
        aspetto = righe[0].get("aspect", aspetto)
    for r in righe[1:]:
        if r.get("hands"):
            h = max(r["hands"], key=lambda h: misura(h["p"])[2])
            out.append((r["t"], h["g"], h["s"], [tuple(p) for p in h["p"]]))
    return out, aspetto


def _carica_grezzo(percorso):
    """[(t, mani)] di ogni fotogramma, anche senza mani (per i colpi che la
    webcam non vede)."""
    try:
        with open(percorso) as f:
            righe = [json.loads(x) for x in f if x.strip()]
    except OSError:
        return []
    return [(r["t"], r.get("hands") or []) for r in righe[1:]]


def _colpi(grezzo, segno):
    """I colpi verso segno (+1 a destra, -1 a sinistra): (lunghezza, velocità).
    Un colpo è un tratto in cui la mano va da quel lato, anche sparendo per
    un attimo nel mezzo (la mossa)."""
    pos = [(t, misura(max(m, key=lambda h: misura(h["p"])[2])["p"])[0]) for t, m in grezzo if m]
    colpi, inizio = [], None
    for (ta, xa), (tb, xb) in list(zip(pos, pos[1:])) + [((1e9, 0), (1e9 + 1, 0))]:
        dt = tb - ta
        avanti = 0 < dt <= FINESTRA_COLPO and (xb - xa) * segno > 0 and abs(xb - xa) / dt > 0.3
        if avanti:
            if inizio is None:
                inizio = (ta, xa)
            fine = (tb, xb)
            continue
        if inizio is not None:
            d, durata = abs(fine[1] - inizio[1]), fine[0] - inizio[0]
            if d >= 0.06 and durata > 0:
                colpi.append((d, d / durata))
        inizio = None
    return colpi


def _conta_colpi(grezzo, aspetto, tara, soglia, atteso):
    """Quanti colpi la macchina dei gesti riconosce in un passo, con le soglie
    nuove: (giusti, sbagliati). Così si contano anche i ritorni scambiati
    per colpi."""
    from types import SimpleNamespace as N
    cfg = json.loads(json.dumps(PREDEFINITI))
    cfg["taratura"], cfg["gesti"]["soglia"] = dict(tara), soglia
    cfg["gesti"].update(avvisi=False, movimenti_liberi=True, sempre_in_ascolto=False)
    m = Macchina(cfg)          # non prova: niente righe di registro su stdout
    fatti = []
    m.azione = lambda t, g, fine=True: fatti.append(g)
    prec = None
    for t, mani in grezzo:
        res = N(gestures=[[N(category_name=h["g"], score=h["s"])] for h in mani],
                hand_landmarks=[[N(x=p[0], y=p[1]) for p in h["p"]] for h in mani])
        g, sc, x, y, punti = leggi_risultato(res, prec, aspetto, tara)
        prec = (x, y) if g is not None else None
        m.passo(t, g, sc, x, y, punti, aspetto)
    giusti = sum(1 for f in fatti if f == atteso)
    return giusti, sum(1 for f in fatti if f.startswith("swipe_") and f != atteso)


def _velocita(fotogrammi, finestra=0.1):
    """[(t, x, y, v)]: la velocità del centro del palmo su circa 0,1 s."""
    pos = [(t, *misura(p)[:2]) for t, _, _, p in fotogrammi]
    out, j = [], 0
    for i, (t, x, y) in enumerate(pos):
        while j < i and t - pos[j][0] > finestra:
            j += 1
        t0, x0, y0 = pos[j]
        v = ((x - x0) ** 2 + (y - y0) ** 2) ** 0.5 / (t - t0) if t > t0 else 0.0
        out.append((t, x, y, v))
    return out


def calibra(cartella):
    """Le soglie dalla registrazione dei passi (file tara-PASSO.jsonl nella
    cartella): ciò che si misura, ciò che si imposta e quanto si riconosce
    con le soglie nuove."""
    passi, aspetto = {}, 4 / 3
    for nome in PASSI_TARATURA:
        passi[nome], a = _carica_passo(os.path.join(cartella, f"tara-{nome}.jsonl"))
        if passi[nome]:
            aspetto = a
        # i primi e gli ultimi fotogrammi di un passo fermo: la mano che
        # arriva in posizione o se ne va (non per sfogliare, tutto movimento)
        f = passi[nome]
        if not nome.startswith("sfoglia") and len(f) >= 10:
            k = len(f) // 10
            passi[nome] = f[k:len(f) - k]
    tara, gesti, esiti, avvisi = dict(TARATURA), {}, {}, []
    for nome, f in passi.items():
        if len(f) < 5:
            avvisi.append(f"nohand:{nome}")
    # mano ferma: il tremolio e lo scivolare (velocità e distanza dal centro)
    ferma = passi["ferma"]
    if len(ferma) >= 5:
        vel = _velocita(ferma)
        tremolio = _quantile([v for *_, v in vel[2:]], 0.9) or 0.05
        tara["v_quiete"] = round(_limita(1.8 * tremolio, 0.12, 0.4), 3)
        mx = sorted(x for _, x, _, _ in vel)[len(vel) // 2]
        my = sorted(y for _, _, y, _ in vel)[len(vel) // 2]
        scarto = _quantile([max(abs(x - mx), abs(y - my)) for _, x, y, _ in vel], 0.8) or 0.01
        tara["fermo"] = round(_limita(3 * scarto, 0.03, 0.12), 3)
    # indice che punta: le misure delle dita, contro mano aperta, vittoria e pugno
    pos = [metriche_dita(p, aspetto) for n in ("punta_right", "punta_left", "punta_up", "punta_down") for *_, p in passi[n]]
    aperte = [metriche_dita(p, aspetto) for n in ("ferma", "vittoria") for *_, p in passi[n]]
    pugni = [metriche_dita(p, aspetto) for *_, p in passi["pugno"]]
    if len(pos) >= 10:
        est_p = _quantile([m[0] for m in pos], 0.1)
        est_n = _quantile([m[0] for m in pugni], 0.9) if pugni else None
        tara["punta_estensione"] = round(_limita((est_p + est_n) / 2 if est_n is not None and est_n < est_p else est_p * 0.95, 0.3, 0.9), 3)
        pie_p = _quantile([m[2] for m in pos], 0.9)
        pie_n = _quantile([m[2] for m in aperte], 0.1) if aperte else None
        tara["punta_piega"] = round(_limita((pie_p + pie_n) / 2 if pie_n is not None and pie_n > pie_p else pie_p * 1.03, 0.85, 1.4), 3)
    # sfogliare: a destra e a sinistra in due passi; dei colpi conta solo il
    # verso chiesto (i ritorni vanno dall'altra parte)
    grezzi = {n: _carica_grezzo(os.path.join(cartella, f"tara-{n}.jsonl")) for n in ("sfoglia_right", "sfoglia_left")}
    colpi = _colpi(grezzi["sfoglia_right"], 1) + _colpi(grezzi["sfoglia_left"], -1)
    if len(colpi) >= 3:
        tara["v_sfoglia"] = round(_limita(0.6 * sorted(c[1] for c in colpi)[len(colpi) // 2], 0.6, 1.5), 3)
        tara["d_sfoglia"] = round(_limita(0.6 * sorted(c[0] for c in colpi)[len(colpi) // 2], 0.12, 0.3), 3)
        # poi le soglie che riconoscono più colpi giusti senza ritorni, provate
        # sulla registrazione stessa (a parità, le più alte: meno falsi allarmi)
        migliore = None
        for d in (0.12, 0.15, tara["d_sfoglia"], 0.2, 0.25):
            for v in (0.6, 0.8, tara["v_sfoglia"], 1.0, 1.2):
                prova = dict(tara, d_sfoglia=d, v_sfoglia=v)
                punti_ = 0
                for n, atteso in (("sfoglia_right", "swipe_right"), ("sfoglia_left", "swipe_left")):
                    if grezzi[n]:
                        giusti, sbagliati = _conta_colpi(grezzi[n], aspetto, prova, PREDEFINITI["gesti"]["soglia"], atteso)
                        punti_ += min(giusti, 5) - 2 * sbagliati
                chiave = (punti_, d, v)
                if migliore is None or chiave > migliore:
                    migliore = chiave
        tara["d_sfoglia"], tara["v_sfoglia"] = round(migliore[1], 3), round(migliore[2], 3)
    elif any(grezzi.values()):
        avvisi.append("noflick")
    tara["v_sfoglia"] = max(tara["v_sfoglia"], round(1.6 * tara["v_quiete"], 3))
    # sicurezza minima: dai gesti fermi riconosciuti dal modello
    punteggi = [s for n, atteso in PASSI_TARATURA.items() if atteso and not atteso.startswith("point_")
                for _, g, s, _ in passi[n] if g == atteso]
    if len(punteggi) >= 10:
        gesti["soglia"] = round(_limita((_quantile(punteggi, 0.25) or 0.5) - 0.05, 0.3, 0.7), 2)
    soglia = gesti.get("soglia", PREDEFINITI["gesti"]["soglia"])
    conteggi = {}
    # quanto si riconosce ora, passo per passo
    for nome, atteso in PASSI_TARATURA.items():
        f = passi[nome]
        if not f:
            esiti[nome] = 0.0
        elif nome.startswith("sfoglia"):
            # cinque colpi chiesti; i ritorni contati come colpi tolgono
            giusti, sbagliati = _conta_colpi(grezzi[nome], aspetto, tara, soglia, atteso)
            conteggi[nome] = [giusti, sbagliati]
            esiti[nome] = round(max(0, min(giusti, 5) - sbagliati) / 5, 2)
            if sbagliati:
                avvisi.append(f"returns:{nome}:{sbagliati}")
        elif atteso.startswith("point_"):
            ok = sum(1 for *_, p in f if punta(p, aspetto, tara["punta_estensione"], tara["punta_piega"]) == atteso[6:])
            esiti[nome] = round(ok / len(f), 2)
        else:
            ok = sum(1 for _, g, s, p in f if g == atteso and s >= soglia)
            esiti[nome] = round(ok / len(f), 2)
    return {"taratura": tara, "gesti": gesti, "esiti": esiti, "colpi": len(colpi), "conteggi": conteggi, "avvisi": avvisi}


def calibrate(args):
    d = calibra(args.cartella)
    if args.json:
        print(json.dumps(d))
        return
    for k, v in d["taratura"].items():
        print(f"{k} = {v}")
    for k, v in d["gesti"].items():
        print(f"{k} = {v}")
    for k, v in d["esiti"].items():
        print(f"{k}: {int(v * 100)}%")
    for a in d["avvisi"]:
        print(f"warning: {a}")


def test(args):
    mp, ric = apri_riconoscitore(False)
    for f in args.immagini:
        t = time.monotonic()
        res = ric.recognize(mp.Image.create_from_file(f))
        g, s, *_ = leggi_risultato(res)
        print(f"{f}: {g or '(nessuna mano)'} {s:.2f} ({1000 * (time.monotonic() - t):.0f} ms)")
    chiudi(ric)


def main():
    ap = argparse.ArgumentParser(prog=NOME, description=f"Core:handy — {CREDITI}: hand gestures from the webcam")
    ap.add_argument("--version", action="version", version=f"{NOME} {VERSIONE} — {CREDITI}")
    sub = ap.add_subparsers(dest="cmd")
    r = sub.add_parser("run", help="watch the webcam and run actions (default)")
    r.add_argument("--camera", help="camera number (/dev/videoN) or a video file")
    r.add_argument("--config", help="configuration file (default ~/.config/corewm/handy.toml)")
    r.add_argument("--debug", action="store_true", help="print every recognized frame")
    r.add_argument("--dry-run", action="store_true", help="print the actions instead of running them")
    ca = sub.add_parser("calibrate", help="thresholds from the calibration steps (tara-STEP.jsonl in DIR)")
    ca.add_argument("cartella")
    ca.add_argument("--json", action="store_true")
    rp = sub.add_parser("replay", help="replay a diagnostic recording (corewm-handy record)")
    rp.add_argument("file")
    rp.add_argument("--config", help="configuration to use instead of the recorded one")
    rp.add_argument("-v", "--verbose", action="store_true", help="print every frame")
    t = sub.add_parser("test", help="recognize the gesture in images")
    t.add_argument("immagini", nargs="+")
    args = ap.parse_args()
    if args.cmd in (None, "run"):
        if args.cmd is None:
            args = ap.parse_args(["run"] + sys.argv[1:])
        run(args)
    elif args.cmd == "calibrate":
        calibrate(args)
    elif args.cmd == "replay":
        replay(args)
    elif args.cmd == "test":
        test(args)


if __name__ == "__main__":
    main()
