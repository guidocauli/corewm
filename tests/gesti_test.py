#!/usr/bin/env python3
# Core:WM — Guido Cauli <guido.cauli@gmail.com>
# Prova della logica dei gesti (attivazione, tenuta, ripetizione,
# spostamenti) senza webcam né MediaPipe: python3 tests/gesti_test.py
import os, sys, unittest
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "gesti"))
os.environ.setdefault("XDG_CONFIG_HOME", "/nonexistent")
import gesti  # noqa: E402


class Prova(unittest.TestCase):
    def setUp(self):
        self.cfg = gesti.leggi_config("/nonexistent/gesti.toml")
        self.cfg["gesti"]["avvisi"] = False
        self.fatte = []
        gesti.esegui = lambda a, prova=False: self.fatte.append(a)
        self.m = gesti.Macchina(self.cfg)
        self.t = 0.0

    def per(self, sec, gesto, x=0.5, punteggio=0.9, dx=0.0):
        n = int(sec * 15)
        for i in range(n):
            self.m.passo(self.t, gesto, punteggio, x + dx * i / max(n - 1, 1))
            self.t += 1 / 15

    def test_senza_attivazione_niente(self):
        self.per(1.0, "Thumb_Up")
        self.per(1.0, "Victory")
        self.assertEqual(self.fatte, [])

    def test_attivazione_e_gesto(self):
        self.per(0.8, "Open_Palm")
        self.per(0.6, "Victory")
        self.assertEqual(self.fatte, ["action:play-pause"])
        # dopo l'azione l'ascolto è chiuso: un altro gesto non fa nulla
        self.per(1.0, "Closed_Fist")
        self.assertEqual(self.fatte, ["action:play-pause"])

    def test_ripetibile(self):
        self.per(0.8, "Open_Palm")
        self.per(1.5, "Thumb_Up")
        self.assertGreaterEqual(self.fatte.count("action:volume-up"), 3)

    def test_mano_che_si_muove_non_attiva(self):
        self.per(1.0, "Open_Palm", x=0.1, dx=0.6)
        self.per(0.6, "Victory")
        self.assertEqual(self.fatte, [])

    def test_spostamento(self):
        self.per(0.8, "Open_Palm", x=0.4)
        self.per(0.4, "Open_Palm", x=0.4, dx=0.3)
        self.assertEqual(self.fatte, ["workspace:+1"])

    def test_soglia(self):
        self.per(0.8, "Open_Palm", punteggio=0.3)
        self.per(0.6, "Victory")
        self.assertEqual(self.fatte, [])

    def test_spazio_attivo(self):
        self.assertEqual(gesti.attivo({"workspaces": [{"number": 1}, {"number": 3, "active": True}]}), 3)
        self.assertEqual(gesti.attivo({"active": 2}), 2)
        self.assertEqual(gesti.attivo([]), 1)


if __name__ == "__main__":
    unittest.main()
