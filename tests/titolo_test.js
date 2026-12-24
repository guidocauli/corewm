// prove di shell/Titolo.js: node tests/titolo_test.js
const fs = require("fs")
const src = fs.readFileSync(__dirname + "/../shell/Titolo.js", "utf8").replace(/^\.pragma library\n/, "") + "\nmodule.exports = { terminale, applicazione, segnala }"
const m = new module.constructor(); m._compile(src, "Titolo.js"); const T = m.exports
let err = 0
const ok = (n, a, b) => { a = JSON.stringify(a); b = JSON.stringify(b); if (a !== b) { err++; console.log("MALE", n, "\n  ho    ", a, "\n  voglio", b) } }
const t = s => { const x = T.terminale(s); return [x.utente, x.host, x.testo] }
ok("debian", t("root@pve-01: ~/x"), ["root", "pve-01", "~/x"])
ok("senza spazio", t("guido@ws:/etc/nginx"), ["guido", "ws", "/etc/nginx"])
ok("solo host", t("root@pve-01.elixir.lan"), ["root", "pve-01.elixir.lan", ""])
ok("due punti e niente", t("root@pve-01:"), ["root", "pve-01", ""])
ok("redhat", t("[guido@ws ~]$"), ["guido", "ws", "~"])
ok("in fondo", t("vim nginx.conf — guido@ws:~"), ["guido", "ws", "vim nginx.conf · ~"])
ok("ssh", t("ssh root@pve-01"), ["root", "pve-01", ""])
ok("fish", t("guido@ws ~/src"), ["guido", "ws", "~/src"])
ok("comando", t("htop"), ["", "", "htop"])
ok("vuoto", t(""), ["", "", ""])
ok("chiocciola non host", t("npm i @vue/cli"), ["", "", "npm i @vue/cli"])
ok("git", t("git clone git@github.com:a/b"), ["", "", "git clone git@github.com:a/b"])
ok("app", T.applicazione("Note — Core:Edit", "Core:Edit"), "Note")
ok("app col trattino", T.applicazione("a - b - Mozilla Firefox", "Firefox"), "a - b")
ok("altra app", T.applicazione("Report - finale", "Firefox"), "Report - finale")
ok("solo app", T.applicazione("Firefox", "Firefox"), "Firefox")
ok("parola", ["web-prod-1", "PROD", "prodotti", "x"].map(s => T.segnala(s, ["prod"])), [true, true, false, false])
ok("speciali", [T.segnala("a.b", ["a.b"]), T.segnala("axb", ["a.b"]), T.segnala("c++ (x)", ["c++"]), T.segnala("x", []), T.segnala("x", null)], [true, false, true, false, false])
console.log(err ? "titolo: " + err + " errori" : "titolo: tutto ok")
process.exit(err ? 1 : 0)
