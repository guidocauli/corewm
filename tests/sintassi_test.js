// Core:Edit — Guido Cauli <guido.cauli@gmail.com>
// Prova dei colori della sintassi (edit/Sintassi.js): node tests/sintassi_test.js
const fs = require("fs")
const src = fs.readFileSync(process.argv[2] || __dirname + "/../edit/Sintassi.js", "utf8").replace(/^\.pragma library\n/, "") + "\nmodule.exports = { rileva, pezzi, statoDopo, html, espandi, elenco, commento, daStr }"
const m = new module.constructor(); m._compile(src, "Sintassi.js"); const S = m.exports
let err = 0
const ok = (c, msg) => { if (!c) { console.log("FALLITO:", msg); err++ } }
const r = (p, prima) => S.rileva(p, prima)
ok(r("/etc/nginx/sites-available/default.conf") === "nginx", "nginx " + r("/etc/nginx/sites-available/default.conf"))
ok(r("/etc/ssh/sshd_config") === "conf", "sshd")
ok(r("/etc/systemd/system/x.service") === "ini", "service")
ok(r("/home/a/x.service") === "ini", "service2")
ok(r("/tmp/script", "#!/bin/bash") === "sh", "shebang")
ok(r("/tmp/s", "#!/usr/bin/env python3") === "python", "py shebang")
ok(r("/x/Dockerfile.dev") === "docker", "docker")
ok(r("/x/Makefile") === "make", "make")
ok(r("/x/a.yaml") === "yaml", "yaml")
ok(r("/etc/hosts") === "conf", "hosts")
ok(r("/x/main.go") === "go", "go")
ok(r("/var/log/syslog") === "log", "log")
ok(r("/x/a.json") === "json", "json")
ok(r("/x/README.md") === "markdown", "md")
ok(r("/x/nota") === "testo", "testo")
ok(r("/x/config.toml") === "toml", "toml")
ok(r("/etc/fstab") === "conf", "fstab")
const P = (id, l, st) => S.pezzi(id, l, S.daStr(st || "")).pezzi.map(x => x[0] + ":" + x[1]).join("|")
// stati multiriga
let st = S.statoDopo("go", "/* inizio", ""); ok(st === "b*/", "blocco " + st)
ok(S.statoDopo("go", "ancora */ x", st) === "", "fine blocco")
st = S.statoDopo("python", 'x = """doc', ""); ok(st === 's"""', "triple " + st)
ok(P("python", 'fine""" + 1', st).startsWith('stringa:fine"""'), "fine triple")
st = S.statoDopo("markdown", "```go", ""); ok(st === "r```", "recinto")
ok(S.statoDopo("markdown", "```", st) === "", "fine recinto")
ok(S.statoDopo("sh", "a='uno", "") === "s'", "sh multiriga")
ok(S.statoDopo("c", 'char c = \'"\';', "") === "", "char c")
ok(S.espandi("a\tb", 4) === "a   b", "tab")
ok(S.html("sh", "a<b & c", "", {}).html === "a&lt;b &amp; c", "esc")
// ogni testo intero rimane (nessun carattere perso)
for (const id of S.elenco().map(x => x.id)) for (const l of ['echo "a" # b', 'x = 1 /* y */ z', '<a b="c">', "  - k: v", "", "\t\tx", "'", '"""', "--[[ c ]]", "€ unicode é"]) {
    const t = S.pezzi(id, l, null).pezzi.map(x => x[1]).join("")
    ok(t === l, id + " perde testo: " + JSON.stringify(l) + " → " + JSON.stringify(t))
}
// velocità: 20000 righe
const righe = fs.readFileSync(__dirname + "/../backend/cmd/corewmctl/main.go", "utf8").split("\n")
let t0 = Date.now(), s = ""
for (let k = 0; k < 20; k++) for (const l of righe) s = S.statoDopo("go", l, s)
// (velocità: righe al millisecondo, solo per informazione)
if (process.env.VELOCITA) console.log("righe/ms", (righe.length * 20 / (Date.now() - t0)).toFixed(0))
console.log(err ? "sintassi: " + err + " errori" : "sintassi: tutto ok")
process.exit(err ? 1 : 0)
