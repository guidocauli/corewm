.pragma library
// Core:Edit — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// I colori della sintassi, scritti qui (niente librerie): per ogni
// linguaggio commenti, stringhe, parole chiave, tipi, costanti, numeri e
// qualche regola sua (chiavi di YAML e INI, sezioni, variabili della shell,
// titoli Markdown, tag XML, righe di diff e di log).
// Si colora una riga alla volta: ciò che continua sulla riga dopo (commento
// a blocco, stringa su più righe, blocco di codice Markdown) è lo «stato»
// con cui comincia la riga seguente.

function insieme(s) {
    const o = {}
    s.split(/\s+/).forEach(p => { if (p) o[p] = true })
    return o
}

const C_PAROLE = "if else for while do switch case default break continue return goto sizeof typedef struct union enum static extern const volatile inline register"
const C_TIPI = "void char short int long float double signed unsigned bool size_t ssize_t uint8_t uint16_t uint32_t uint64_t int8_t int16_t int32_t int64_t FILE"

// i linguaggi: nome, file (estensioni con il punto, nomi interi, percorsi
// con «/»), primo rigo (#!), regole
const L = {
    testo: { nome: "Plain text" },
    sh: {
        nome: "Shell", file: [".sh", ".bash", ".zsh", ".ksh", ".bashrc", ".bash_profile", ".profile", ".zshrc", "PKGBUILD", ".ebuild", "/etc/profile", "/etc/bash.bashrc", ".envrc"],
        shebang: /^#!.*\b(ba|z|k|da)?sh\b/,
        riga: ["#"], cancellettoParola: true,
        stringhe: ['"', "'"], multiriga: ['"', "'"],
        parole: insieme("if then else elif fi for while until do done case esac in function select time return exit break continue local export readonly declare typeset unset shift source alias set trap eval exec"),
        tipi: insieme("echo printf read cd pwd test true false command builtin let getopts wait kill sudo grep sed awk cat mkdir rm cp mv chmod chown ln find xargs sort uniq head tail cut tr tee systemctl"),
        regole: [[/\$\{[^}]*\}|\$\(\(?|\$[A-Za-z_][A-Za-z0-9_]*|\$[0-9#?@*!$-]/y, "var"]]
    },
    python: {
        nome: "Python", file: [".py", ".pyw", ".pyi", "SConstruct", "SConscript"],
        shebang: /^#!.*\bpython/,
        riga: ["#"], stringhe: ['"""', "'''", '"', "'"], multiriga: ['"""', "'''"], prefissiStringa: /[rRbBfFuU]{1,2}(?=["'])/y,
        parole: insieme("and as assert async await break class continue def del elif else except finally for from global if import in is lambda nonlocal not or pass raise return try while with yield match case"),
        tipi: insieme("int float str bytes bool list dict set tuple object type self cls print len range open super isinstance Exception"),
        costanti: insieme("True False None"),
        regole: [[/@[A-Za-z_][\w.]*/y, "tipo"]]
    },
    go: {
        nome: "Go", file: [".go", "go.mod", "go.sum"],
        riga: ["//"], blocco: [["/*", "*/"]], stringhe: ["`", '"', "'"], multiriga: ["`"],
        parole: insieme("break case chan const continue default defer else fallthrough for func go goto if import interface map package range return select struct switch type var"),
        tipi: insieme("bool byte complex64 complex128 error float32 float64 int int8 int16 int32 int64 rune string uint uint8 uint16 uint32 uint64 uintptr any append cap close copy delete len make new panic print println recover"),
        costanti: insieme("true false nil iota")
    },
    c: {
        nome: "C/C++", file: [".c", ".h", ".cc", ".cpp", ".cxx", ".hpp", ".hh", ".ino"],
        riga: ["//"], blocco: [["/*", "*/"]], stringhe: ['"', "'"],
        parole: insieme(C_PAROLE + " class namespace template typename public private protected virtual override new delete this try catch throw using auto constexpr nullptr"),
        tipi: insieme(C_TIPI + " std string vector"),
        costanti: insieme("true false NULL nullptr"),
        regole: [[/^\s*#\s*[a-z]+/y, "tipo"]]
    },
    rust: {
        nome: "Rust", file: [".rs"],
        riga: ["//"], blocco: [["/*", "*/"]], stringhe: ['"'], multiriga: ['"'],
        parole: insieme("as async await break const continue crate dyn else enum extern fn for if impl in let loop match mod move mut pub ref return self Self static struct super trait type unsafe use where while"),
        tipi: insieme("i8 i16 i32 i64 i128 isize u8 u16 u32 u64 u128 usize f32 f64 bool char str String Vec Option Result Box Rc Arc HashMap Some None Ok Err"),
        costanti: insieme("true false"),
        regole: [[/[A-Za-z_]\w*!/y, "tipo"], [/'[A-Za-z_]\w*(?!')/y, "var"]]
    },
    js: {
        nome: "JavaScript", file: [".js", ".mjs", ".cjs", ".ts", ".tsx", ".jsx", ".qml"],
        shebang: /^#!.*\b(node|deno|bun)\b/,
        riga: ["//"], blocco: [["/*", "*/"]], stringhe: ["`", '"', "'"], multiriga: ["`"],
        parole: insieme("async await break case catch class const continue debugger default delete do else export extends finally for from function if import in instanceof let new of return static super switch this throw try typeof var void while with yield property readonly signal pragma interface type enum implements"),
        tipi: insieme("Array Object String Number Boolean Math JSON Promise Map Set Date RegExp Error console Qt string number boolean any var int real bool color"),
        costanti: insieme("true false null undefined NaN Infinity")
    },
    json: {
        nome: "JSON", file: [".json", ".jsonc", ".geojson", ".ipynb", ".json5"],
        riga: ["//"], stringhe: ['"'],
        costanti: insieme("true false null"),
        chiaveJson: true
    },
    yaml: {
        nome: "YAML", file: [".yml", ".yaml", ".clang-format"],
        riga: ["#"], cancellettoParola: true, stringhe: ['"', "'"],
        costanti: insieme("true false yes no on off null True False Yes No On Off Null TRUE FALSE NULL ~"),
        trattini: true,
        regole: [[/^\s*-(?=\s|$)/y, "segno"], [/^\s*[^\s#'"{}\[\],&*!|>%@`-][^:#]*?:(?=\s|$)/y, "chiave"], [/[&*][\w-]+/y, "var"], [/!!?[\w\/-]+/y, "tipo"], [/^---$|^\.\.\.$/y, "segno"]]
    },
    toml: {
        nome: "TOML", file: [".toml", "Cargo.lock", "Pipfile"],
        riga: ["#"], stringhe: ['"""', "'''", '"', "'"], multiriga: ['"""', "'''"],
        costanti: insieme("true false inf nan"),
        regole: [[/^\s*\[\[?[^\]]*\]\]?/y, "sezione"], [/^\s*[\w."'-]+(?=\s*=)/y, "chiave"]]
    },
    ini: {
        nome: "INI / systemd", file: [".ini", ".cfg", ".service", ".socket", ".timer", ".mount", ".automount", ".path", ".target", ".slice", ".network", ".netdev", ".link", ".desktop", ".repo", ".inf", ".properties", ".conf.d", "/etc/systemd/", "/systemd/system/", ".gitconfig", ".editorconfig", "smb.conf", "php.ini", "my.cnf", ".cnf", ".nmconnection"],
        riga: ["#", ";"], cancellettoParola: true,
        costanti: insieme("true false yes no on off"),
        regole: [[/^\s*\[[^\]]*\]/y, "sezione"], [/^\s*[^=\s#;\[][^=]*?(?=\s*=)/y, "chiave"], [/\$\{[^}]*\}|%[a-zA-Z%]/y, "var"]]
    },
    conf: {
        // file di configurazione «chiave valore» (sshd_config, fstab, hosts,
        // crontab, Apache…): commenti #, prima parola come chiave
        nome: "Configuration", file: [".conf", "sshd_config", "ssh_config", "/.ssh/config", "fstab", "crontab", "/etc/hosts", "hosts.allow", "hosts.deny", "resolv.conf", "sudoers", "/sudoers.d/", "/etc/exports", ".htaccess", "/httpd/", "/apache2/", "named.conf", "chrony.conf", "/etc/sysctl", "limits.conf", ".rules", "/rsyslog", "logrotate", "/etc/default/", "/etc/sysconfig/", ".env"],
        riga: ["#"], cancellettoParola: true, stringhe: ['"'],
        costanti: insieme("yes no on off true false all none any"),
        regole: [[/^\s*<\/?[\w:.-]+[^>]*>/y, "tag"], [/^\s*[A-Za-z_][\w.\/-]*(?=[\s=:])/y, "chiave"], [/\$\{?[A-Za-z_]\w*\}?|%[A-Za-z]/y, "var"], [/\b\d{1,3}(\.\d{1,3}){3}(\/\d{1,2})?\b/y, "numero"]]
    },
    nginx: {
        nome: "nginx", file: ["/nginx/", "nginx.conf", ".nginx"],
        riga: ["#"], cancellettoParola: true, stringhe: ['"', "'"],
        parole: insieme("server location upstream http events stream if return rewrite include map geo split_clients types limit_except"),
        costanti: insieme("on off"),
        regole: [[/^\s*[a-z_][a-z0-9_]*(?=\s|;)/y, "chiave"], [/\$[A-Za-z_]\w*/y, "var"]]
    },
    xml: {
        nome: "XML / HTML", file: [".xml", ".html", ".htm", ".xhtml", ".svg", ".xsl", ".xslt", ".xsd", ".plist", ".ui", ".qrc", ".csproj", ".pom", ".kml", ".gpx", ".rss", ".atom", ".vue"],
        blocco: [["<!--", "-->"]], xml: true
    },
    markdown: {
        nome: "Markdown", file: [".md", ".markdown", ".mkd", "README", ".rst"],
        md: true
    },
    sql: {
        nome: "SQL", file: [".sql", ".psql", ".mysql"],
        riga: ["--", "#"], blocco: [["/*", "*/"]], stringhe: ["'", '"', "`"], maiuscole: true,
        parole: insieme("select from where and or not insert into values update set delete create table drop alter add column index view primary key foreign references join left right inner outer full on group by order having limit offset as distinct union all exists in is null like between case when then else end begin commit rollback transaction grant revoke database schema if default unique check constraint returning with"),
        tipi: insieme("int integer bigint smallint serial bigserial varchar char text boolean bool date time timestamp timestamptz interval numeric decimal real float double json jsonb uuid bytea blob"),
        costanti: insieme("true false null")
    },
    docker: {
        nome: "Dockerfile", file: ["Dockerfile", "Containerfile", ".dockerfile", ".containerfile"],
        riga: ["#"], stringhe: ['"', "'"],
        parole: insieme("FROM RUN CMD LABEL MAINTAINER EXPOSE ENV ADD COPY ENTRYPOINT VOLUME USER WORKDIR ARG ONBUILD STOPSIGNAL HEALTHCHECK SHELL AS"),
        regole: [[/\$\{[^}]*\}|\$[A-Za-z_]\w*/y, "var"]]
    },
    make: {
        nome: "Makefile", file: ["Makefile", "makefile", "GNUmakefile", ".mk", ".mak"],
        riga: ["#"], stringhe: ['"', "'"],
        parole: insieme("ifeq ifneq ifdef ifndef else endif include -include define endef export unexport override .PHONY"),
        regole: [[/\$[({][^)}]*[)}]|\$[@<^?*%+]/y, "var"], [/^[\w.%\/$() -]+?(?=\s*::?(?!=))/y, "chiave"], [/^[\w.-]+(?=\s*[:?+!]?=)/y, "tipo"]]
    },
    diff: {
        nome: "Diff", file: [".diff", ".patch", ".rej"],
        diff: true
    },
    log: {
        nome: "Log", file: [".log", "/var/log/", "messages", "syslog", "dmesg"],
        log: true
    },
    lua: {
        nome: "Lua", file: [".lua"], shebang: /^#!.*\blua/,
        riga: ["--"], blocco: [["--[[", "]]"]], stringhe: ['"', "'"],
        parole: insieme("and break do else elseif end for function goto if in local not or repeat return then until while"),
        costanti: insieme("true false nil")
    },
    perl: {
        nome: "Perl", file: [".pl", ".pm", ".t"], shebang: /^#!.*\bperl/,
        riga: ["#"], cancellettoParola: true, stringhe: ['"', "'"],
        parole: insieme("my our local sub if elsif else unless while until for foreach do last next redo return use require package and or not eq ne lt gt le ge"),
        regole: [[/[$@%][A-Za-z_]\w*|\$\{[^}]*\}/y, "var"]]
    },
    php: {
        nome: "PHP", file: [".php", ".phtml"], shebang: /^#!.*\bphp/,
        riga: ["//", "#"], blocco: [["/*", "*/"]], stringhe: ['"', "'"],
        parole: insieme("abstract and array as break case catch class clone const continue declare default do echo else elseif empty endfor endforeach endif endswitch endwhile extends final finally fn for foreach function global if implements include include_once instanceof interface isset list match namespace new or print private protected public readonly require require_once return static switch throw trait try unset use var while yield"),
        costanti: insieme("true false null TRUE FALSE NULL"),
        regole: [[/\$[A-Za-z_]\w*/y, "var"], [/<\?php|\?>/y, "tag"]]
    }
}

// ordine nel menu
const ordine = ["testo", "sh", "python", "go", "c", "rust", "js", "json", "yaml", "toml", "ini", "conf", "nginx", "xml", "markdown", "sql", "docker", "make", "diff", "log", "lua", "perl", "php"]

function elenco() { return ordine.map(k => ({ id: k, nome: L[k].nome })) }
function nome(id) { return (L[id] || L.testo).nome }
// il commento di riga (per Ctrl+/), "" se non c'è
function commento(id) {
    const l = L[id] || L.testo
    if (l.riga) return l.riga[0]
    if (l.xml || l.md) return ""
    return ""
}

// il linguaggio di un file dal percorso e dalla prima riga
function rileva(percorso, prima) {
    const p = String(percorso || "")
    const base = p.slice(p.lastIndexOf("/") + 1)
    const basso = base.toLowerCase()
    prima = String(prima || "")
    // 1. #! sulla prima riga
    if (prima.startsWith("#!")) {
        for (const k of ordine) if (L[k].shebang && L[k].shebang.test(prima)) return k
    }
    // 2. nome intero
    for (const k of ordine) for (const f of (L[k].file || [])) if (f[0] !== "." && f.indexOf("/") < 0 && (base === f || basso === f.toLowerCase())) return k
    // 3. percorso (cartelle note): prima di .conf, che è generico
    for (const k of ordine) for (const f of (L[k].file || [])) if (f.indexOf("/") >= 0 && (p.indexOf(f) >= 0 || (f.endsWith("/") === false && p.endsWith(f)))) {
        // un .service in /etc/systemd/ è ini; un .conf in /etc/nginx/ è nginx
        return k
    }
    // 4. estensione (anche doppia: .conf.d) e nomi che finiscono così (Dockerfile.dev)
    for (const k of ordine) for (const f of (L[k].file || [])) if (f[0] === "." && (basso.endsWith(f.toLowerCase()) || basso === f.slice(1).toLowerCase())) return k
    if (/^(dockerfile|containerfile)\b/i.test(base)) return "docker"
    if (/^makefile\b/i.test(base)) return "make"
    // 5. contenuto
    if (/^\s*[{\[]/.test(prima) && /^\s*[{\[]\s*("|$|\{|\[)/.test(prima)) return "json"
    if (/^<\?xml|^<!doctype html|^<html/i.test(prima)) return "xml"
    if (/^---\s*$/.test(prima)) return "yaml"
    if (/^\[[\w .-]+\]\s*$/.test(prima)) return "ini"
    if (/^(diff --git|--- |Index: )/.test(prima)) return "diff"
    if (/^#/.test(prima)) return "conf"
    return "testo"
}

// --- colorazione --------------------------------------------------------------

function esc(s) { return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }

// tab → spazi fino alla tabulazione seguente
function espandi(r, tab) {
    if (r.indexOf("\t") < 0) return r
    let o = "", col = 0
    for (let i = 0; i < r.length; i++) {
        const ch = r[i]
        if (ch === "\t") { const n = tab - col % tab; o += " ".repeat(n); col += n }
        else { o += ch; col++ }
    }
    return o
}

// fine di una stringa che comincia a i con il delimitatore d; -1 = continua
function fineStringa(r, i, d, escape) {
    let j = i
    while (j < r.length) {
        if (escape && r[j] === "\\") { j += 2; continue }
        if (r.startsWith(d, j)) return j + d.length
        j++
    }
    return -1
}

// una regola «^…» da provare a metà riga (con il flag y, ^ vale solo a 0)
const _senza = new Map()
function senzaInizio(re) {
    let x = _senza.get(re.source)
    if (!x) { x = new RegExp(re.source.slice(1), "y"); _senza.set(re.source, x) }
    return x
}

const reParola = /[A-Za-z_][A-Za-z0-9_]*/y
const reParolaTrattino = /[A-Za-z_][A-Za-z0-9_-]*/y
const reNumero = /(0[xX][0-9a-fA-F_]+|0[bB][01_]+|0[oO][0-7_]+|\d[\d_]*(\.\d[\d_]*)?([eE][+-]?\d+)?)[a-zA-Z]{0,4}\b/y

// una riga: [pezzi [classe, testo]], stato dopo la riga. stato: null o
// { tipo: "blocco"|"stringa"|"recinto", fine: delimitatore }
function pezzi(id, r, stato) {
    const l = L[id] || L.testo
    const out = []
    const metti = (cl, s) => { if (s) out.push([cl, s]) }
    if (l === L.testo) return { pezzi: [["", r]], stato: null }
    if (l.diff) {
        const cl = /^(\+\+\+|---)/.test(r) ? "chiave" : r[0] === "+" ? "piu" : r[0] === "-" ? "meno" : r.startsWith("@@") ? "sezione"
            : /^(diff |index |Index: |new file|deleted file|similarity|rename )/.test(r) ? "commento" : ""
        return { pezzi: [[cl, r]], stato: null }
    }
    if (l.log) return { pezzi: rigaLog(r), stato: null }
    if (l.md) return rigaMd(r, stato)
    let i = 0
    // stato ereditato
    if (stato) {
        const f = r.indexOf(stato.fine, 0)
        const conEscape = stato.fine !== "`"
        const j = stato.tipo === "stringa" ? fineStringa(r, 0, stato.fine, conEscape) : (f < 0 ? -1 : f + stato.fine.length)
        const cl = stato.tipo === "blocco" ? "commento" : "stringa"
        if (j < 0) return { pezzi: [[cl, r]], stato: stato }
        metti(cl, r.slice(0, j))
        i = j
        stato = null
    }
    let testo = ""
    const svuota = () => { metti("", testo); testo = "" }
    while (i < r.length) {
        const ch = r[i]
        // commento di riga
        if (l.riga) {
            let fatto = false
            for (const c of l.riga) {
                if (r.startsWith(c, i) && (!l.cancellettoParola || c !== "#" || i === 0 || /\s/.test(r[i - 1]))) {
                    // in sh «$#» e «${#x}» non sono commenti: la regola sopra
                    svuota(); metti("commento", r.slice(i)); i = r.length; fatto = true; break
                }
            }
            if (fatto) break
        }
        // commento a blocco
        if (l.blocco) {
            let fatto = false
            for (const b of l.blocco) {
                if (r.startsWith(b[0], i)) {
                    svuota()
                    const f = r.indexOf(b[1], i + b[0].length)
                    if (f < 0) { metti("commento", r.slice(i)); i = r.length; stato = { tipo: "blocco", fine: b[1] } }
                    else { metti("commento", r.slice(i, f + b[1].length)); i = f + b[1].length }
                    fatto = true; break
                }
            }
            if (fatto) continue
        }
        // XML: tag, attributi, entità
        if (l.xml) {
            if (ch === "<") {
                const m = /<\/?[\w:.-]*|<!\w+|<\?\w*/y
                m.lastIndex = i
                const t = m.exec(r)
                if (t) { svuota(); metti("tag", t[0]); i += t[0].length; continue }
            }
            if (ch === ">" || (ch === "/" && r[i + 1] === ">") || (ch === "?" && r[i + 1] === ">")) {
                svuota(); const n = ch === ">" ? 1 : 2; metti("tag", r.slice(i, i + n)); i += n; continue
            }
            if (ch === '"' || ch === "'") {
                svuota(); const j = fineStringa(r, i + 1, ch, false)
                if (j < 0) { metti("stringa", r.slice(i)); i = r.length; stato = { tipo: "stringa", fine: ch } }
                else { metti("stringa", r.slice(i, j)); i = j }
                continue
            }
            if (ch === "&") {
                const m = /&#?\w+;/y
                m.lastIndex = i
                const t = m.exec(r)
                if (t) { svuota(); metti("costante", t[0]); i += t[0].length; continue }
            }
            const m = /[\w:.-]+(?==)/y
            m.lastIndex = i
            const t = m.exec(r)
            if (t && (i === 0 || /\s/.test(r[i - 1]))) { svuota(); metti("chiave", t[0]); i += t[0].length; continue }
            testo += ch; i++
            continue
        }
        // regole del linguaggio (^ solo a inizio riga)
        if (l.regole) {
            let fatto = false
            for (const reg of l.regole) {
                const re = reg[0]
                // ^: a inizio riga (dopo gli spazi; in YAML anche dopo «- »)
                let rr = re
                if (re.source[0] === "^") {
                    if (i > 0 && !(l.trattini ? /^[\s-]*$/ : /^\s*$/).test(r.slice(0, i))) continue
                    if (i > 0) rr = senzaInizio(re)
                }
                rr.lastIndex = i
                const t = rr.exec(r)
                if (t && t[0]) { svuota(); metti(reg[1], t[0]); i += t[0].length; fatto = true; break }
            }
            if (fatto) continue
        }
        // stringhe (con prefisso: r"…", b'…', f"…")
        if (l.stringhe) {
            let pre = ""
            if (l.prefissiStringa) {
                l.prefissiStringa.lastIndex = i
                const p = l.prefissiStringa.exec(r)
                if (p && (i === 0 || !/\w/.test(r[i - 1]))) pre = p[0]
            }
            const k = i + pre.length
            let fatto = false
            for (const d of l.stringhe) {
                if (!r.startsWith(d, k)) continue
                // un apostrofo dentro una parola non apre una stringa (don't)
                if (d === "'" && !pre && i > 0 && /[A-Za-z0-9]/.test(r[i - 1]) && id !== "c" && id !== "rust") continue
                svuota()
                const crudo = d === "`" || (pre && /r/i.test(pre))
                const j = fineStringa(r, k + d.length, d, !crudo || d.length > 1)
                if (j < 0) {
                    metti("stringa", r.slice(i)); i = r.length
                    if (l.multiriga && l.multiriga.indexOf(d) >= 0) stato = { tipo: "stringa", fine: d }
                } else {
                    // JSON: una stringa seguita da «:» è una chiave
                    let cl = "stringa"
                    if (l.chiaveJson && /^\s*:/.test(r.slice(j))) cl = "chiave"
                    metti(cl, r.slice(i, j)); i = j
                }
                fatto = true; break
            }
            if (fatto) continue
        }
        // numeri
        if (/[0-9]/.test(ch) && (i === 0 || !/[\w.]/.test(r[i - 1]))) {
            reNumero.lastIndex = i
            const t = reNumero.exec(r)
            if (t) { svuota(); metti("numero", t[0]); i += t[0].length; continue }
        }
        // parole
        if (/[A-Za-z_]/.test(ch)) {
            const re = id === "sh" || id === "conf" || id === "nginx" ? reParolaTrattino : reParola
            re.lastIndex = i
            const t = re.exec(r)
            const w = t[0]
            const k = l.maiuscole ? w.toLowerCase() : w
            const cl = l.parole && l.parole[k] ? "parola" : l.tipi && l.tipi[k] ? "tipo" : l.costanti && l.costanti[w] ? "costante" : ""
            if (cl) { svuota(); metti(cl, w) } else testo += w
            i += w.length
            continue
        }
        testo += ch; i++
    }
    svuota()
    return { pezzi: out, stato: stato }
}

function rigaLog(r) {
    const out = []
    let resto = r
    // data e ora in testa (ISO, syslog «Dec 22 14:03:01», [123.456])
    const d = /^(\d{4}-\d\d-\d\d[T ][\d:.,]+(Z|[+-]\d\d:?\d\d)?|[A-Z][a-z]{2} [ \d]\d \d\d:\d\d:\d\d|\[\s*\d+\.\d+\])\s*/.exec(resto)
    if (d) { out.push(["commento", d[0]]); resto = resto.slice(d[0].length) }
    const re = /\b(EMERG|ALERT|CRIT(ICAL)?|FATAL|PANIC|ERR(OR)?|FAIL(ED|URE)?|DENIED|WARN(ING)?|NOTICE|INFO|DEBUG|TRACE)\b|\b\d{1,3}(\.\d{1,3}){3}\b/gi
    let u = 0, m
    while ((m = re.exec(resto)) !== null) {
        if (m.index > u) out.push(["", resto.slice(u, m.index)])
        const w = m[0].toUpperCase()
        const cl = m[1] === undefined ? "numero" : /^(EMERG|ALERT|CRIT|FATAL|PANIC|ERR|FAIL|DENIED)/.test(w) ? "meno" : /^WARN|^NOTICE/.test(w) ? "stringa" : "parola"
        out.push([cl, m[0]])
        u = m.index + m[0].length
    }
    if (u < resto.length) out.push(["", resto.slice(u)])
    return out
}

function rigaMd(r, stato) {
    const f = /^\s{0,3}(`{3,}|~{3,})/.exec(r)
    if (stato) {
        if (f && f[1][0] === stato.fine[0] && f[1].length >= stato.fine.length) return { pezzi: [["segno", r]], stato: null }
        return { pezzi: [["stringa", r]], stato: stato }
    }
    if (f) return { pezzi: [["segno", r]], stato: { tipo: "recinto", fine: f[1] } }
    if (/^#{1,6}(\s|$)/.test(r)) return { pezzi: [["parola", r]], stato: null }
    if (/^\s*([-*_])(\s*\1){2,}\s*$/.test(r)) return { pezzi: [["segno", r]], stato: null }
    const out = []
    let resto = r
    const m = /^(\s*(?:>\s?)+|\s*(?:[-*+]|\d+[.)])\s+(?:\[[ xX]\]\s+)?)/.exec(resto)
    if (m) { out.push(["segno", m[0]]); resto = resto.slice(m[0].length) }
    const re = /(`+)[^`]*?\1|!?\[[^\]\n]*\]\([^()\s]+\)|\[\[[^\]\n]+\]\]|(\*\*|__)[^*_\n]+?\2|https?:\/\/[^\s<>()]+/g
    let u = 0, t
    while ((t = re.exec(resto)) !== null) {
        if (t.index > u) out.push(["", resto.slice(u, t.index)])
        out.push([t[1] !== undefined ? "stringa" : t[2] !== undefined ? "tipo" : "chiave", t[0]])
        u = t.index + t[0].length
    }
    if (u < resto.length) out.push(["", resto.slice(u)])
    return { pezzi: out, stato: null }
}

// lo stato fuori da qui è una stringa ("" = nessuno; tipo e delimitatore):
// si confronta e si usa come chiave
function daStr(s) { return s ? { tipo: s[0] === "b" ? "blocco" : s[0] === "s" ? "stringa" : "recinto", fine: s.slice(1) } : null }
function aStr(o) { return o ? o.tipo[0] + o.fine : "" }

// lo stato dopo una riga (senza i pezzi: per arrivare alle righe visibili)
function statoDopo(id, r, stato) { return aStr(pezzi(id, r, daStr(stato)).stato) }

// HTML di una riga (già con i tab espansi), colori { classe: colore }
function html(id, r, stato, colori) {
    const p = pezzi(id, r, daStr(stato))
    let o = ""
    for (const x of p.pezzi) {
        const c = colori[x[0]]
        o += c ? '<span style="color:' + c + '">' + esc(x[1]) + "</span>" : esc(x[1])
    }
    return { html: o, stato: aStr(p.stato) }
}

// le colonne [c0, c1) di una riga già divisa in pezzi, in HTML; i tab si
// espandono dall'inizio della fetta, come fa il campo di testo quando la
// riga va a capo
function fetta(pz, c0, c1, tab, colori) {
    let o = "", i = 0, col = 0
    for (const x of pz) {
        const da = Math.max(c0, i), a = Math.min(c1, i + x[1].length)
        if (a > da) {
            const t = x[1].slice(da - i, a - i)
            let s = ""
            for (const ch of t) {
                if (ch === "\t") { const n = tab - col % tab; s += " ".repeat(n); col += n }
                else { s += ch; col += ch.length }
            }
            const c = colori[x[0]]
            o += c ? '<span style="color:' + c + '">' + esc(s) + "</span>" : esc(s)
        }
        i += x[1].length
        if (i >= c1) break
    }
    return o
}

// il linguaggio di un recinto di codice (```bash, ```yml…)
function daNome(n) {
    n = n.toLowerCase()
    const altri = { bash: "sh", shell: "sh", zsh: "sh", console: "sh", py: "python", golang: "go", javascript: "js", ts: "js", typescript: "js", jsx: "js", tsx: "js", qml: "js",
                    "c++": "c", cpp: "c", h: "c", rs: "rust", yml: "yaml", html: "xml", svg: "xml", md: "markdown", patch: "diff", dockerfile: "docker", makefile: "make", systemd: "ini", desktop: "ini", pl: "perl" }
    if (L[n]) return n
    if (altri[n] && L[altri[n]]) return altri[n]
    for (const k in L) if (L[k].nome.toLowerCase() === n) return k
    return "testo"
}
