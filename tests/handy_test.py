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

    def test_gesto_disabilitato(self):
        self.cfg["abilitati"]["Victory"] = False
        self.per(0.8, "Open_Palm")
        self.per(0.6, "Victory")
        self.assertEqual(self.fatte, [])
        self.cfg["abilitati"]["swipe_right"] = self.cfg["abilitati"]["swipe_left"] = False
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
            self.per(0.2, "Victory")
            self.per(0.1, "None")
        self.assertEqual(self.fatte, ["action:play-pause"])

    def test_buco_lungo_interrompe(self):
        self.per(0.4, "Open_Palm")
        self.per(0.5, None)
        self.per(0.4, "Open_Palm")
        self.per(0.6, "Victory")
        self.assertEqual(self.fatte, [])

    def test_sempre_in_ascolto(self):
        self.cfg["gesti"]["sempre_in_ascolto"] = True
        self.m = gesti.Macchina(self.cfg)
        self.per(0.6, "Victory")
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


if __name__ == "__main__":
    unittest.main()
