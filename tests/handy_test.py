#!/usr/bin/env python3
# Core:WM — Guido Cauli <guido.cauli@gmail.com>
# Prova della logica di Core:handy (attivazione, tenuta, ripetizione,
# spostamenti) senza webcam né MediaPipe: python3 tests/handy_test.py
import os, sys, unittest
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "handy"))
os.environ.setdefault("XDG_CONFIG_HOME", "/nonexistent")
import handy as gesti  # noqa: E402


class Prova(unittest.TestCase):
    def setUp(self):
        self.cfg = gesti.leggi_config("/nonexistent/handy.toml")
        self.cfg["gesti"]["avvisi"] = False
        self.fatte = []
        gesti.esegui = lambda a, prova=False: self.fatte.append(a)
        self.m = gesti.Macchina(self.cfg)
        self.t = 0.0

    def per(self, sec, gesto, x=0.5, punteggio=0.9, dx=0.0, y=0.5, dy=0.0):
        n = int(sec * 15)
        for i in range(n):
            k = i / max(n - 1, 1)
            self.m.passo(self.t, gesto, punteggio, x + dx * k, y + dy * k)
            self.t += 1 / 15

    def test_senza_attivazione_niente(self):
        self.per(1.0, "Thumb_Up")
        self.per(1.0, "Victory")
        self.assertEqual(self.fatte, [])

    def test_attivazione_e_gesto(self):
        self.per(0.8, "Open_Palm")
        self.per(0.9, "Victory")
        self.assertEqual(self.fatte, ["action:play-pause"])
        # dopo un'azione si resta in ascolto: un gesto dopo l'altro
        self.per(1.0, "Closed_Fist")
        self.assertEqual(self.fatte, ["action:play-pause", "action:mute"])
        # finito l'ascolto (3 s senza gesti), di nuovo niente
        self.per(3.5, None)
        self.per(1.0, "Thumb_Up")
        self.assertEqual(self.fatte, ["action:play-pause", "action:mute"])

    def test_ripetibile(self):
        self.per(0.8, "Open_Palm")
        self.per(1.5, "Thumb_Up")
        self.assertGreaterEqual(self.fatte.count("action:volume-up"), 3)

    def test_mano_che_si_muove_non_attiva(self):
        # sfogliare vale anche senza attivazione, ma non mette in ascolto
        # (un colpo parte da un attimo di mano ferma)
        self.per(0.2, "Open_Palm", x=0.1)
        self.per(1.0, "Open_Palm", x=0.1, dx=0.6)
        self.per(0.9, "Victory")
        self.assertEqual(self.fatte, ["action:focus-right"])
        # senza movimenti liberi: niente
        self.fatte.clear()
        self.cfg["gesti"]["movimenti_liberi"] = False
        self.m = gesti.Macchina(self.cfg)
        self.per(0.2, "Open_Palm", x=0.1)
        self.per(1.0, "Open_Palm", x=0.1, dx=0.6)
        self.per(0.9, "Victory")
        self.assertEqual(self.fatte, [])

    def test_ritorno_senza_sosta(self):
        # il colpo parte da ferma; il ritorno dal giro in fondo, senza fermarsi
        self.per(0.3, "Open_Palm", x=0.3)
        self.per(0.3, "Open_Palm", x=0.3, dx=0.4)
        self.per(0.3, "Open_Palm", x=0.7, dx=-0.4)
        self.assertEqual(self.fatte, ["action:focus-right"])

    def test_colpo_senza_sosta_non_vale(self):
        # la mano che entra già in movimento non sfoglia
        self.per(0.6, "Open_Palm", x=0.1, dx=0.5)
        self.assertEqual(self.fatte, [])

    def test_colpo_che_esce_dalla_vista(self):
        # da ferma, scatta a destra e sparisce (mossa): vale la velocità
        self.per(0.3, "Open_Palm", x=0.5)
        self.per(0.14, "Open_Palm", x=0.52, dx=0.08)
        self.per(0.4, None)
        self.per(0.3, "Open_Palm", x=0.65, dx=-0.1)          # ritorna in vista
        self.assertEqual(self.fatte, ["action:focus-right"])

    def test_colpo_nascosto_ricompare_lontana(self):
        # sparisce al centro e ricompare a sinistra: il colpo non si è visto
        self.per(0.3, "Open_Palm", x=0.55)
        self.per(0.3, None)
        self.per(0.2, "Open_Palm", x=0.25)
        self.assertEqual(self.fatte, ["action:focus-left"])

    def punti(self, xs, gesto="Open_Palm"):
        for x in xs:
            self.m.passo(self.t, gesto, 0.9, x, 0.5)
            self.t += 1 / 15

    def test_colpo_che_parte_piano(self):
        # parte piano e poi scatta: la media è bassa, il picco no
        # (dalla registrazione del 19/12: 0,50 → 0,70 in 0,35 s)
        self.punti([0.50] * 4 + [0.505, 0.525, 0.58, 0.645, 0.698, 0.699])
        self.assertEqual(self.fatte, ["action:focus-right"])

    def test_colpo_che_rallenta_in_fondo(self):
        # in fondo al colpo la mano rallenta: non deve ripartire da lì
        self.punti([0.515] * 4 + [0.55, 0.6, 0.655, 0.668, 0.657, 0.611, 0.569, 0.55])
        self.assertEqual(self.fatte, ["action:focus-right"])

    def test_colpo_contato_una_volta(self):
        # sparisce scattando e ricompare lontana: un colpo solo
        self.punti([0.5] * 4 + [0.53, 0.6])
        self.per(0.15, None)
        self.punti([0.85, 0.86, 0.86])
        self.assertEqual(self.fatte, ["action:focus-right"])

    # una mano aperta vera (dalla registrazione del 19/12), da ingrandire
    APERTA = [[0.5028, 0.8133], [0.4451, 0.7661], [0.4011, 0.6992], [0.3749, 0.6401], [0.3588, 0.5743],
              [0.4437, 0.5478], [0.425, 0.4645], [0.4075, 0.4169], [0.3921, 0.3717], [0.4829, 0.5463],
              [0.4719, 0.4532], [0.4575, 0.4021], [0.4403, 0.3574], [0.5201, 0.5685], [0.5197, 0.4801],
              [0.5098, 0.4332], [0.4929, 0.3923], [0.5561, 0.6107], [0.5586, 0.5401], [0.5482, 0.4982],
              [0.5297, 0.4613]]

    def mano_scalata(self, k):
        """La mano aperta ingrandita di k attorno al palmo."""
        cx, cy, _ = gesti.misura(self.APERTA)
        return [(cx + (px - cx) * k, cy + (py - cy) * k) for px, py in self.APERTA]

    def scala(self, ks):
        for k in ks:
            p = self.mano_scalata(k)
            x, y, _ = gesti.misura(p)
            self.m.passo(self.t, "Open_Palm", 0.9, x, y, p)
            self.t += 1 / 15

    def test_mano_che_si_avvicina_e_torna(self):
        self.scala([1.0] * 5 + [1.1, 1.25, 1.45, 1.55])        # si avvicina
        self.assertEqual(self.fatte, ["action:maximize"])
        self.scala([1.4, 1.2, 1.0, 1.0])                         # torna: niente
        self.assertEqual(self.fatte, ["action:maximize"])
        self.scala([1.0] * 12 + [0.92, 0.8, 0.7, 0.68])         # si allontana
        self.assertEqual(self.fatte, ["action:maximize", "action:expose"])

    def test_mano_girata_non_si_avvicina(self):
        # girando la mano si stringe solo la larghezza: niente
        for r in [1.0] * 5 + [0.85, 0.7, 0.55, 0.5]:
            p = self.mano_scalata(1.0)
            cx = gesti.misura(p)[0]
            p = [(cx + (px - cx) * r, py) for px, py in p]
            x, y, _ = gesti.misura(p)
            self.m.passo(self.t, "Open_Palm", 0.9, x, y, p)
            self.t += 1 / 15
        self.assertEqual(self.fatte, [])

    def test_avvicinandosi_scende_non_sfoglia(self):
        # spingendo la mano verso la webcam il palmo scende nell'immagine:
        # si avvicina, non sfoglia in basso (dalla registrazione del 19/12)
        cx, cy, _ = gesti.misura(self.APERTA)
        for k, dy in [(1.0, 0.0)] * 5 + [(1.1, 0.08), (1.3, 0.18), (1.6, 0.25), (1.7, 0.27)]:
            p = [(cx + (px - cx) * k, cy + dy + (py - cy) * k) for px, py in self.APERTA]
            x, y, _ = gesti.misura(p)
            self.m.passo(self.t, "Open_Palm", 0.9, x, y, p)
            self.t += 1 / 15
        self.assertEqual(self.fatte, ["action:maximize"])

    def test_mano_lenta_non_si_avvicina(self):
        # avvicinarsi piano (sistemarsi davanti alla webcam) non conta
        self.scala([1.0] * 5 + [1.0 + 0.02 * i for i in range(30)])
        self.assertEqual(self.fatte, [])

    def test_colpi_ripetuti_senza_sosta(self):
        # destra, ritorno, di nuovo destra subito dopo il ritorno
        self.per(0.3, "Open_Palm", x=0.3)
        self.per(0.27, "Open_Palm", x=0.3, dx=0.35)
        self.per(0.33, "Open_Palm", x=0.65, dx=-0.35)
        self.per(0.27, "Open_Palm", x=0.32, dx=0.35)
        self.assertEqual(self.fatte, ["action:focus-right"] * 2)

    def test_forma_dalle_dita(self):
        # mano aperta in movimento: il modello dice None, le dita "aperta"
        P = [[0.5, 0.8]] * 21
        P = [list(p) for p in P]
        for k, (pip, tip) in enumerate(((6, 8), (10, 12), (14, 16), (18, 20))):
            P[pip] = [0.44 + 0.04 * k, 0.6]
            P[tip] = [0.44 + 0.04 * k, 0.45]
        self.assertEqual(gesti.forma_dita(P), "Open_Palm")
        for pip, tip in ((14, 16), (18, 20)):
            P[tip] = [P[pip][0], 0.72]
        self.assertEqual(gesti.forma_dita(P), "Victory")

    def test_colpo_con_mano_persa(self):
        # la webcam sfoca il colpo: la mano c'è prima e dopo, in mezzo no
        self.per(0.5, "Open_Palm", x=0.3)
        self.per(0.25, None)
        self.per(0.3, "Open_Palm", x=0.6)
        self.assertEqual(self.fatte, ["action:focus-right"])

    def test_colpo_con_gesto_sbagliato_a_meta(self):
        # nel movimento il modello scambia la mano aperta per un pugno
        self.per(0.5, "Open_Palm", x=0.3)
        self.per(0.07, "Open_Palm", x=0.35)
        self.per(0.07, "Closed_Fist", x=0.42)
        self.per(0.14, "Open_Palm", x=0.5, dx=0.1)
        self.assertEqual(self.fatte, ["action:focus-right"])

    def test_spostamento(self):
        self.per(0.8, "Open_Palm", x=0.4)
        self.per(0.4, "Open_Palm", x=0.4, dx=0.3)
        self.assertEqual(self.fatte, ["action:focus-right"])

    def test_spostamenti_verticali(self):
        self.per(0.8, "Open_Palm", y=0.6)
        self.per(0.4, "Open_Palm", y=0.6, dy=-0.3)
        self.assertEqual(self.fatte, ["workspace:-1"])
        self.per(1.0, "Open_Palm", y=0.3)              # ferma (resta in ascolto)
        self.per(0.4, "Open_Palm", y=0.3, dy=0.3)
        self.assertEqual(self.fatte, ["workspace:-1", "workspace:+1"])

    def test_ritorno_e_diagonale(self):
        self.per(0.8, "Open_Palm", x=0.3)
        self.per(0.3, "Open_Palm", x=0.3, dx=0.3)       # a destra
        self.per(0.3, "Open_Palm", x=0.6, dx=-0.3)      # la mano che torna: niente
        self.assertEqual(self.fatte, ["action:focus-right"])
        self.per(1.0, "Open_Palm", x=0.4)
        self.per(0.4, "Open_Palm", x=0.4, dx=0.25, y=0.5, dy=0.25)   # diagonale: niente
        self.assertEqual(self.fatte, ["action:focus-right"])

    def test_spostamento_con_mano_persa(self):
        self.per(0.8, "Open_Palm", x=0.3)
        self.per(0.15, "Open_Palm", x=0.3, dx=0.1)
        self.per(0.1, None)                              # persa nel movimento
        self.per(0.15, "None", x=0.45, dx=0.1)
        self.assertEqual(self.fatte, ["action:focus-right"])

    def test_due_dita(self):
        # indice e medio che si spostano: la finestra, non play-pausa
        # un colpo, come la mano aperta: parte da un attimo di mano ferma
        self.per(0.8, "Open_Palm", x=0.3)
        self.per(0.3, "Victory", x=0.3)
        self.per(0.3, "Victory", x=0.3, dx=0.3)
        self.assertEqual(self.fatte, ["action:move-right"])
        self.per(1.0, "Victory", x=0.6)                 # ferma: la vittoria
        self.assertEqual(self.fatte, ["action:move-right", "action:play-pause"])

    def test_due_dita_in_basso_con_buchi(self):
        self.per(0.8, "Open_Palm", y=0.3)
        self.per(0.3, "Victory", y=0.3)
        self.per(0.15, "Victory", y=0.3, dy=0.1)
        self.per(0.1, "None", y=0.46)
        self.per(0.15, "Victory", y=0.52, dy=0.1)
        self.assertEqual(self.fatte, ["action:move-down"])

    def test_due_dita_colpi_col_ritorno(self):
        # con due dita si fanno colpi col ritorno, come con la mano aperta:
        # un'azione per colpo, il ritorno non conta
        self.per(0.8, "Open_Palm", y=0.3)
        for _ in range(3):
            self.per(0.3, "Victory", y=0.3)
            self.per(0.2, "Victory", y=0.3, dy=0.2)
            self.per(0.3, "Victory", y=0.5, dy=-0.2)
        self.assertEqual(self.fatte, ["action:move-down"] * 3)

    def test_due_dita_guarda_le_punte(self):
        # il colpo col polso: il palmo quasi fermo, le punte si spostano
        def mano(px, tx):
            p = [(px, 0.7)] * 21
            p[8] = p[12] = (tx, 0.4)
            return p
        self.per(0.8, "Open_Palm", x=0.5)
        for i in range(5):
            self.m.passo(self.t, "Victory", 0.9, 0.5, 0.6, mano(0.5, 0.5))
            self.t += 1 / 15
        for tx in (0.56, 0.64, 0.72):
            self.m.passo(self.t, "Victory", 0.9, 0.52, 0.6, mano(0.52, tx))
            self.t += 1 / 15
        self.assertEqual(self.fatte, ["action:move-right"])

    def test_sfogliare_un_colpo_solo(self):
        # un colpo lungo della mano aperta fa un'azione sola
        self.per(0.8, "Open_Palm", x=0.2)
        self.per(0.5, "Open_Palm", x=0.2, dx=0.6)
        self.assertEqual(self.fatte, ["action:focus-right"])
        # lento: non è un colpo
        self.per(0.6, "Open_Palm", x=0.8)
        self.per(2.0, "Open_Palm", x=0.8, dx=-0.5)
        self.assertEqual(self.fatte, ["action:focus-right"])

    def test_puntare(self):
        # l'indice che punta a destra, tenuto: il fuoco, poi si ripete
        self.per(0.8, "Open_Palm")
        self.per(0.4, "point_right")
        self.assertEqual(self.fatte, ["action:focus-right"])
        self.per(0.4, "point_right")                    # prima ripetizione dopo 0,6 s
        self.assertEqual(len(self.fatte), 1)
        self.per(1.0, "point_right")
        self.assertGreaterEqual(len(self.fatte), 3)

    def test_geometria_indice(self):
        # 21 punti: polso, pollice, indice teso verso destra, altre dita piegate
        P = [(0.5, 0.6)] * 21
        P = list(P)
        P[0] = (0.40, 0.60)
        for i, p in zip((5, 6, 7, 8), ((0.48, 0.52), (0.53, 0.52), (0.57, 0.52), (0.61, 0.52))):
            P[i] = p
        for mcp, pip, dip, tip in ((9, 10, 11, 12), (13, 14, 15, 16), (17, 18, 19, 20)):
            P[mcp], P[pip], P[dip], P[tip] = (0.48, 0.56), (0.52, 0.57), (0.50, 0.60), (0.47, 0.60)
        self.assertEqual(gesti.punta(P), "right")
        su = [(0.5 + (y - 0.6), 0.6 - (x - 0.4)) for x, y in P]   # ruotata: verso l'alto
        su = [(0.4 + (p[0] - 0.4) * 0.75, p[1]) for p in su]          # coordinate 4:3
        self.assertEqual(gesti.punta(su), "up")
        aperta = list(P)
        aperta[12] = (0.62, 0.56)                               # medio teso: non punta
        self.assertEqual(gesti.punta(aperta), "")

    def test_ritorno_poi_cambio_verso(self):
        self.per(0.8, "Open_Palm", x=0.3)
        self.per(0.3, "Open_Palm", x=0.3, dx=0.2)       # un passo a destra
        self.per(0.3, "Open_Palm", x=0.5, dx=-0.2)      # ritorno: niente
        self.per(0.3, "Open_Palm", x=0.3, dx=0.2)       # di nuovo a destra
        self.assertEqual(self.fatte, ["action:focus-right"] * 2)
        self.per(1.3, "Open_Palm", x=0.5)               # dopo un po' si può cambiare verso
        self.per(0.3, "Open_Palm", x=0.5, dx=-0.2)
        self.assertEqual(self.fatte, ["action:focus-right"] * 2 + ["action:focus-left"])

    def test_mano_piu_vicina(self):
        from types import SimpleNamespace as N
        def mano(cx, cy, r):
            # 21 punti: polso sotto, nocche sopra, larghezza 2r
            pp = [N(x=cx, y=cy + r) for _ in range(21)]
            for i, dx in zip((5, 9, 13, 17), (-r, -r / 3, r / 3, r)):
                pp[i] = N(x=cx + dx, y=cy - r)
            return pp
        res = N(gestures=[[N(category_name="Victory", score=0.9)], [N(category_name="Thumb_Up", score=0.9)]],
                hand_landmarks=[mano(0.3, 0.5, 0.05), mano(0.7, 0.5, 0.1)])
        self.assertEqual(gesti.leggi_risultato(res)[0], "Thumb_Up")            # la più grande
        self.assertEqual(gesti.leggi_risultato(res, (0.3, 0.5))[0], "Thumb_Up")  # chiaramente più vicina
        res.hand_landmarks[1] = mano(0.7, 0.5, 0.055)
        self.assertEqual(gesti.leggi_risultato(res, (0.3, 0.5))[0], "Victory")   # resta quella seguita

    def test_taratura(self):
        # passi sintetici: mano ferma, indice che punta a destra, pugno, colpi
        import tempfile, json, random
        random.seed(3)
        def punti_indice(dx=0.0):
            P = [(0.5, 0.6)] * 21
            P = list(P)
            P[0] = (0.40, 0.60)
            for i, q in zip((5, 6, 7, 8), ((0.48, 0.52), (0.53, 0.52), (0.57, 0.52), (0.61, 0.52))):
                P[i] = q
            for mcp, pip, dip, tip in ((9, 10, 11, 12), (13, 14, 15, 16), (17, 18, 19, 20)):
                P[mcp], P[pip], P[dip], P[tip] = (0.48, 0.56), (0.52, 0.57), (0.50, 0.60), (0.47, 0.60)
            return [[x + dx + random.gauss(0, 0.001), y + random.gauss(0, 0.001)] for x, y in P]
        def pugno():
            P = punti_indice()
            P[6], P[7], P[8] = [0.52, 0.53], [0.50, 0.56], [0.47, 0.56]
            return P
        def scrivi(cartella, nome, fotogrammi):
            with open(os.path.join(cartella, f"tara-{nome}.jsonl"), "w") as f:
                f.write(json.dumps({"aspect": 4 / 3, "label": nome}) + "\n")
                for t, g, sc, p in fotogrammi:
                    f.write(json.dumps({"t": t, "hands": [{"g": g, "s": sc, "p": p}]}) + "\n")
        with tempfile.TemporaryDirectory() as d:
            scrivi(d, "ferma", [(i / 20, "Open_Palm", 0.8, punti_indice()) for i in range(60)])
            scrivi(d, "punta_right", [(i / 20, "None", 0.6, punti_indice()) for i in range(60)])
            scrivi(d, "pugno", [(i / 20, "Closed_Fist", 0.9, pugno()) for i in range(40)])
            # cinque colpi per lato: fermo, colpo rapido, sosta, ritorno lento
            for nome, segno in (("sfoglia_right", 1), ("sfoglia_left", -1)):
                f, t = [], 0.0
                for _ in range(5):
                    for i in range(6):
                        f.append((t, "Open_Palm", 0.8, punti_indice(0))); t += 1 / 20
                    for i in range(1, 6):
                        f.append((t, "Open_Palm", 0.8, punti_indice(segno * 0.3 * i / 5))); t += 1 / 20
                    for i in range(1, 21):
                        f.append((t, "Open_Palm", 0.8, punti_indice(segno * 0.3 * (1 - i / 20)))); t += 1 / 20
                scrivi(d, nome, f)
            r = gesti.calibra(d)
        self.assertGreaterEqual(r["esiti"]["punta_right"], 0.9)
        self.assertGreaterEqual(r["esiti"]["pugno"], 0.9)
        self.assertGreaterEqual(r["colpi"], 8)
        self.assertEqual(r["conteggi"], {"sfoglia_right": [5, 0], "sfoglia_left": [5, 0]})
        t = r["taratura"]
        self.assertTrue(0.12 <= t["v_quiete"] <= 0.4 and 0.03 <= t["fermo"] <= 0.12)
        self.assertLess(t["v_quiete"] * 1.5, t["v_sfoglia"])
        self.assertIn("nohand:vittoria", r["avvisi"])

    def test_migrazione(self):
        import tempfile
        with tempfile.NamedTemporaryFile("w", suffix=".toml", delete=False) as f:
            f.write('[azioni]\nswipe_left = "workspace:-1"\nswipe_right = "workspace:+1"\n')
        c = gesti.leggi_config(f.name)
        os.unlink(f.name)
        self.assertEqual((c["azioni"]["swipe_left"], c["azioni"]["swipe_up"]), ("action:focus-left", "workspace:-1"))
        self.assertIn("point_down", c["gesti"]["ripetibili"])

    def test_soglia(self):
        self.per(0.8, "Open_Palm", punteggio=0.3)
        self.per(0.9, "Victory")
        self.assertEqual(self.fatte, [])

    def test_gesto_disabilitato(self):
        self.cfg["abilitati"]["Victory"] = False
        self.per(0.8, "Open_Palm")
        self.per(0.9, "Victory")
        self.assertEqual(self.fatte, [])
        for g in gesti.SPOSTAMENTI:
            self.cfg["abilitati"][g] = False
        self.per(0.8, "Open_Palm", x=0.4)
        self.per(0.4, "Open_Palm", x=0.4, dx=0.3)
        self.assertEqual(self.fatte, [])

    def test_predefiniti_uguali_all_interfaccia(self):
        # i valori di serie dell'interfaccia (Core.qml) e del motore coincidono
        import json, re
        with open(os.path.join(os.path.dirname(__file__), "..", "handy", "Core.qml")) as f:
            qml = f.read()
        blocco = qml[qml.index("readonly property var predefinita: ({") + 37:]
        blocco = blocco[:blocco.index("\n    })")]
        js = re.sub(r'([{,\s])([A-Za-z_]+):', r'\1"\2":', blocco)
        self.assertEqual(json.loads("{" + js + "}"), gesti.PREDEFINITI)

    def test_toml_esempio(self):
        p = os.path.join(os.path.dirname(__file__), "..", "handy", "handy.toml.esempio")
        self.assertEqual(gesti.leggi_config(p), gesti.PREDEFINITI)

    def test_buchi_tollerati(self):
        # un fotogramma perso ogni tanto non interrompe attivazione né gesto
        for _ in range(4):
            self.per(0.2, "Open_Palm")
            self.per(0.1, None)
        for _ in range(3):
            self.per(0.3, "Victory")
            self.per(0.1, "None")
        self.assertEqual(self.fatte, ["action:play-pause"])

    def test_buco_lungo_interrompe(self):
        self.per(0.4, "Open_Palm")
        self.per(0.5, None)
        self.per(0.4, "Open_Palm")
        self.per(0.9, "Victory")
        self.assertEqual(self.fatte, [])

    def test_sempre_in_ascolto(self):
        self.cfg["gesti"]["sempre_in_ascolto"] = True
        self.m = gesti.Macchina(self.cfg)
        self.per(0.9, "Victory")
        self.assertEqual(self.fatte, ["action:play-pause"])
        self.per(0.3, None)
        self.per(0.6, "Closed_Fist")
        self.assertEqual(self.fatte, ["action:play-pause", "action:mute"])

    def test_avanzamento(self):
        self.per(0.3, "Open_Palm")
        a = self.m.avanzamento(self.t)
        self.assertTrue(0.3 < a < 1.0, a)
        self.per(0.5, "Open_Palm")
        self.assertEqual(self.m.avanzamento(self.t), 0.0)   # già in ascolto

    def test_power(self):
        # corewm-handy power con una radice finta: MSI spenta e bloccata
        import subprocess, tempfile, json
        with tempfile.TemporaryDirectory() as r:
            ec = os.path.join(r, "sys/devices/platform/msi-ec")
            os.makedirs(ec)
            os.makedirs(os.path.join(r, "sys/class/dmi/id"))
            open(os.path.join(r, "sys/class/dmi/id/sys_vendor"), "w").write("Micro-Star International Co., Ltd.\n")
            open(os.path.join(ec, "webcam"), "w").write("off\n")
            open(os.path.join(ec, "webcam_block"), "w").write("on\n")
            exe = os.path.join(os.path.dirname(__file__), "..", "handy", "corewm-handy")
            env = dict(os.environ, COREWM_HANDY_ROOT=r)
            sh = lambda *a: subprocess.run(["sh", exe] + list(a), env=env, capture_output=True, text=True)
            d = json.loads(sh("power", "--json").stdout)
            self.assertEqual((d["backend"], d["on"]), ("msi", False))
            self.assertEqual(json.loads(sh("cameras", "--json").stdout)["hints"], ["poweroff"])
            self.assertEqual(sh("power", "on").stdout.strip(), "switched on")
            self.assertEqual(open(os.path.join(ec, "webcam_block")).read().strip(), "off")
            self.assertTrue(json.loads(sh("power", "--json").stdout)["on"])
            self.assertEqual(sh("power", "on").stdout.strip(), "already on")
            sh("power", "off")
            self.assertEqual(open(os.path.join(ec, "webcam")).read().strip(), "off")
            # senza il driver: si chiede msi-ec
            import shutil
            shutil.rmtree(ec)
            self.assertEqual(json.loads(sh("power", "--json").stdout)["module"], "msi-ec")
            self.assertEqual(sh("power", "on").returncode, 3)

    def test_spazio_attivo(self):
        self.assertEqual(gesti.attivo({"workspaces": [{"number": 1}, {"number": 3, "active": True}]}), 3)
        self.assertEqual(gesti.attivo({"active": 2}), 2)
        self.assertEqual(gesti.attivo([]), 1)


    def test_registrazione_dura_dall_avvio(self):
        # la durata parte quando il motore apre il file, non dalla richiesta
        import json, tempfile, time
        d = tempfile.mkdtemp()
        vecchio = os.environ.get("XDG_RUNTIME_DIR")
        os.environ["XDG_RUNTIME_DIR"] = d
        try:
            r = gesti.Registro()
            self.assertFalse(r.attivo({}, 1.33))
            with open(os.path.join(d, "corewm-handy.record"), "w") as f:
                json.dump({"path": os.path.join(d, "r.jsonl"), "seconds": 15, "until": time.time() - 5}, f)
            r.controllo = 0.0
            self.assertTrue(r.attivo({}, 1.33))
            self.assertGreater(r.fino - time.time(), 14.5)
            r.fino = 0
            self.assertFalse(r.attivo({}, 1.33))
            self.assertFalse(os.path.exists(os.path.join(d, "corewm-handy.record")))
        finally:
            if vecchio is None:
                os.environ.pop("XDG_RUNTIME_DIR", None)
            else:
                os.environ["XDG_RUNTIME_DIR"] = vecchio

if __name__ == "__main__":
    unittest.main()
