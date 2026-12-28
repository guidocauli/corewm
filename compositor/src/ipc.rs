// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// IPC di Core:WM: socket unix in $XDG_RUNTIME_DIR, una richiesta JSON per riga
// e una risposta JSON per riga. Il percorso arriva ai programmi avviati nella
// sessione con la variabile COREWM_SOCK; lo usa corewmctl.
//
//   {"cmd":"workspaces"}                spazi visibili o con finestre
//   {"cmd":"windows"}                   finestre con spazio, titolo, app, stato, misure
//   {"cmd":"go","number":3}             va allo spazio 3
//   {"cmd":"move","number":3}           porta la finestra attiva nello spazio 3
//   {"cmd":"move","number":3,"stay":true,"app":"foot","title":"…"}
//                                      manda quella finestra nello spazio 3 e resta qui
//   {"cmd":"focus","id":12}             fuoco a una finestra (anche in altri spazi)
//   {"cmd":"shell-ready"}               la shell ha disegnato tutto: parte la
//                                       dissolvenza d'avvio
//   {"cmd":"activation-allow","app":"thunderbird"}  la prossima richiesta di
//                                      attivazione di quell'app (entro 5 s) ha il fuoco
//   {"cmd":"close","id":12}             chiude (senza id: quella attiva)
//   {"cmd":"float","id":12}             tessera <-> fluttuante
//   {"cmd":"minimize","id":12}          riduce nella barra ("restore" la riporta)
//   {"cmd":"maximize","id":12}          massimizza o rimette a posto ("on":true|false per scegliere)
//   {"cmd":"fullscreen","id":12}        schermo intero sì/no ("on" come sopra)
//   {"cmd":"group","id":12}             dentro/fuori dal gruppo di input (senza id: l'attiva)
//   {"cmd":"group-clear"}               nessuna finestra nel gruppo
//   {"cmd":"exec","command":"foot"}     lancia un comando (scenari)
//   {"cmd":"scratch"}                   mostra o nasconde il terminale rapido
//   {"cmd":"exit"}                      termina la sessione
//   {"cmd":"task-rect","app":"foot","output":"DP-1","x":0,"y":0,"w":160,"h":30}
//                                      dov'è nella barra il tasto di una finestra che compare
//   {"cmd":"nest"}                      nido degli spazi (apre o chiude)
//   {"cmd":"dnd-mods"}                  tasti premuti all'ultimo rilascio di un
//                                       trascinamento (ctrl, shift, alt, age_ms)
//   {"cmd":"action","name":"focus-right"}  un'azione delle scorciatoie (vedi [shortcuts])
//   {"cmd":"reload"}                    ricarica tema, configurazione, monitor e shell;
//                                       "ion_updated": serve uscire e rientrare
//   {"cmd":"expose"}                    vista delle finestre dello spazio (Super+Tab)
//   {"cmd":"lock"}                      sessione bloccata? superfici di sblocco vive
//   {"cmd":"outputs"}                   monitor: modi, posizione, scala, specchio, principale
//   {"cmd":"output-set","outputs":[{"name":"DP-1","active":true,"mode":"2560x1440@59951",
//          "position":[0,0],"scale":1.25,"rotation":"normal","mirror":""}]}
//                                      applica e ricorda (mirror "" smette di duplicare)
//   {"cmd":"output-primary","name":"DP-1"}   monitor principale ("" = automatico)
//   {"cmd":"output-new","side":"right"}     dove vanno i monitor nuovi (o "duplicate")
//   {"cmd":"output-arrange","vertical":false}  affianca i monitor senza spazi
//   {"cmd":"share-cursor"} …           condivisione del mouse (vedi condivisione.rs)
//   {"cmd":"version"}
//   {"cmd":"subscribe"}                 da qui in poi una riga a ogni cambio:
//                                       {"event":"state","workspaces":[…],"windows":[…],"pointer":"DP-1"}

use std::{
    io::{Read, Write},
    os::unix::net::{UnixListener, UnixStream},
    path::PathBuf,
};

use serde_json::{json, Value};
use smithay::reexports::calloop::{generic::Generic, Interest, LoopHandle, Mode, PostAction};

use crate::{layout::Rett, state::CoreWm, Dati};

#[derive(Default)]
pub struct Ipc {
    pub percorso: Option<PathBuf>,
    iscritti: Vec<UnixStream>,
    ultimo: String,
}

impl Drop for Ipc {
    fn drop(&mut self) {
        if let Some(p) = &self.percorso {
            let _ = std::fs::remove_file(p);
        }
    }
}

pub fn avvia(ciclo: &LoopHandle<'static, Dati>, st: &mut CoreWm) -> std::io::Result<()> {
    let base = std::env::var_os("XDG_RUNTIME_DIR").map(PathBuf::from).unwrap_or_else(std::env::temp_dir);
    let percorso = base.join(format!("corewm-{}.sock", st.socket_name.to_string_lossy()));
    let _ = std::fs::remove_file(&percorso);
    let ascolto = UnixListener::bind(&percorso)?;
    ascolto.set_nonblocking(true)?;
    std::env::set_var("COREWM_SOCK", &percorso);
    tracing::info!("IPC: {}", percorso.display());
    st.ipc.percorso = Some(percorso);

    let lh = ciclo.clone();
    ciclo
        .insert_source(Generic::new(ascolto, Interest::READ, Mode::Level), move |_, ascolto, _| {
            while let Ok((flusso, _)) = ascolto.accept() {
                if flusso.set_nonblocking(true).is_err() {
                    continue;
                }
                let mut buffer: Vec<u8> = Vec::new();
                let mut e_flusso: u64 = 0;
                let _ = lh.insert_source(Generic::new(flusso, Interest::READ, Mode::Level), move |_, flusso, dati| {
                    let mut pezzo = [0u8; 4096];
                    loop {
                        match (&**flusso).read(&mut pezzo) {
                            Ok(0) => {
                                dati.condivisione.chiuso(e_flusso);
                                return Ok(PostAction::Remove);
                            }
                            Ok(n) => buffer.extend_from_slice(&pezzo[..n]),
                            Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => break,
                            Err(_) => {
                                dati.condivisione.chiuso(e_flusso);
                                return Ok(PostAction::Remove);
                            }
                        }
                        if buffer.len() > 1 << 20 {
                            dati.condivisione.chiuso(e_flusso);
                            return Ok(PostAction::Remove);
                        }
                    }
                    while let Some(fine) = buffer.iter().position(|b| *b == b'\n') {
                        let riga: Vec<u8> = buffer.drain(..=fine).collect();
                        let testo = String::from_utf8_lossy(&riga).trim().to_string();
                        if testo.is_empty() {
                            continue;
                        }
                        let richiesta: Value = serde_json::from_str(&testo).unwrap_or_else(|_| json!({ "cmd": testo }));
                        if richiesta["cmd"].as_str().unwrap_or("") == "subscribe" {
                            if let Ok(copia) = (&**flusso).try_clone() {
                                let _ = copia.set_nonblocking(false);
                                // chi non legge non deve bloccare il compositore
                                let _ = copia.set_write_timeout(Some(std::time::Duration::from_millis(200)));
                                let _ = (&copia).write_all(format!("{}\n", stato(&dati)).as_bytes());
                                dati.ipc.iscritti.push(copia);
                            }
                            continue;
                        }
                        if richiesta["cmd"].as_str().unwrap_or("") == "share-stream" {
                            if let Ok(copia) = (&**flusso).try_clone() {
                                // non bloccante: un evento che non entra si perde
                                e_flusso = dati.condivisione.nuovo_flusso(copia);
                            }
                            let _ = (&**flusso).write_all(b"{\"ok\":true}\n");
                            continue;
                        }
                        let t0 = std::time::Instant::now();
                        let _l = crate::state::Lento::con("comando IPC", richiesta["cmd"].as_str().unwrap_or("?").to_string());
                        let risposta = esegui(dati, &richiesta);
                        let _ = (&**flusso).write_all(format!("{risposta}\n").as_bytes());
                        crate::state::misura_ipc(richiesta["cmd"].as_str().unwrap_or("?"), t0.elapsed());
                    }
                    Ok(PostAction::Continue)
                });
            }
            Ok(PostAction::Continue)
        })
        .map_err(|e| std::io::Error::other(e.to_string()))?;
    Ok(())
}

fn spazi(st: &CoreWm) -> Value {
    use crate::state::numero;
    let attivo = st.numero_attivo();
    let primario = st.primario().map(|o| o.name());
    let mut numeri: Vec<u32> = st.spazi_attivi.values().map(|k| numero(*k)).collect();
    numeri.extend(st.finestre.iter().map(|f| numero(f.spazio)).filter(|n| *n > 0));
    numeri.sort_unstable();
    numeri.dedup();
    Value::Array(
        numeri
            .into_iter()
            .map(|n| {
                // con le righe lo spazio si vede su tutti i monitor: conta il principale
                let mut uscite: Vec<String> =
                    st.spazi_attivi.iter().filter(|(_, v)| numero(**v) == n).map(|(k, _)| k.clone()).collect();
                uscite.sort_by_key(|u| Some(u) != primario.as_ref());
                let uscita = uscite.first().cloned();
                json!({
                    "number": n,
                    "name": st.nomi_spazi.get(&n).cloned().unwrap_or_else(|| n.to_string()),
                    "active": n == attivo,
                    "visible": uscita.is_some(),
                    // lo spazio sul monitor principale: lì va l'interfaccia della shell
                    "primary": uscita.is_some() && uscita == primario,
                    "output": uscita,
                    "outputs": uscite,
                    "urgent": st.finestre.iter().any(|f| numero(f.spazio) == n && f.urgente),
                    "windows": st.finestre.iter().filter(|f| numero(f.spazio) == n).count(),
                })
            })
            .collect(),
    )
}

fn finestre(st: &CoreWm) -> Value {
    // con la tastiera a un livello della shell (anello, linguette) la finestra
    // attiva resta l'ultima usata nello spazio
    let attiva = st.attiva().or_else(|| {
        let id = st.ultima.get(&st.spazio_attivo()).copied()?;
        st.finestre.iter().find(|f| f.id == id).map(|f| f.window.clone())
    });
    let catturate = st.catturate();
    Value::Array(
        st.finestre
            .iter()
            .filter(|f| f.verificata)
            .map(|f| {
                let (titolo, app) = CoreWm::titolo(&f.window);
                let (min, max) = crate::state::misure(&f.window);
                let g = f.window.geometry();
                json!({
                    "size_mm": [g.size.w, g.size.h],
                    "min": [min.w, min.h],
                    "max": [max.w, max.h],
                    "id": f.id,
                    "pid": st.pid_di(&f.window),
                    "title": titolo,
                    "app": app,
                    "workspace": crate::state::numero(f.spazio),
                    // dove si vede il contenuto (coordinate globali, logiche)
                    "body": [f.corpo().x, f.corpo().y, f.corpo().w, f.corpo().h],
                    "monitor": st.uscita_di_riga(f.spazio),
                    "floating": f.fluttuante,
                    "maximized": f.massimizzata,
                    "minimized": f.minimizzata,
                    "own_bar": f.csd,
                    "fullscreen": f.schermo_intero,
                    "captured": catturate.contains(&f.id),
                    "group": f.gruppo,
                    "active": attiva.as_ref() == Some(&f.window),
                    "urgent": f.urgente,
                    // ordine d'uso: più alto, più recente (sottobarra dei task)
                    "used": f.uso,
                    // dialogo: la finestra che l'ha aperto, e se vi è agganciato
                    "parent": st.indice(&f.window).and_then(|i| st.indice_genitore(i)).map(|p| st.finestre[p].id),
                    "attached": st.e_agganciata(&f.window),
                    // il client non risponde al ping da più di 5 s
                    "hung": st.non_risponde(&f.window),
                    "tile": { "x": f.tessera.x, "y": f.tessera.y, "width": f.tessera.w, "height": f.tessera.h },
                })
            })
            .collect(),
    )
}

pub fn stato(st: &CoreWm) -> Value {
    // il monitor sotto il puntatore: anello, elenco delle app e ricerca si aprono lì
    let puntatore = st.seat.get_pointer().and_then(|p| st.uscita_sotto(p.current_location())).map(|o| o.name());
    json!({ "event": "state", "workspaces": spazi(st), "windows": finestre(st), "keyboard": st.stato_layout(), "pointer": puntatore })
}

/// 2: stesso app_id; 1: stesso a meno del dominio ("org.mozilla.thunderbird"
/// e "thunderbird", "org.gnome.Evolution.desktop" ed "evolution"); 0: diverse
pub fn stessa_app(a: &str, b: &str) -> u8 {
    let norma = |x: &str| x.trim_end_matches(".desktop").to_ascii_lowercase();
    let (a, b) = (norma(a), norma(b));
    if a.is_empty() || b.is_empty() {
        return 0;
    }
    if a == b {
        return 2;
    }
    let corto = |x: &str| x.rsplit('.').next().unwrap_or(x).to_string();
    u8::from(corto(&a) == corto(&b))
}

fn finestra_da(st: &CoreWm, r: &Value) -> Option<smithay::desktop::Window> {
    if let Some(id) = r["id"].as_u64() {
        return st.finestre.iter().find(|f| f.id == id).map(|f| f.window.clone());
    }
    // dalla shell (elenco wlr): app e titolo
    if let Some(titolo) = r["title"].as_str() {
        let app = r["app"].as_str().unwrap_or("");
        return st
            .finestre
            .iter()
            .find(|f| {
                let (t, a) = CoreWm::titolo(&f.window);
                t == titolo && (app.is_empty() || a == app)
            })
            .map(|f| f.window.clone());
    }
    // solo l'app (Monarch già aperto: corewmctl window-focus --app …)
    if let Some(app) = r["app"].as_str().filter(|a| !a.is_empty()) {
        // uguale, poi a meno del dominio: "org.mozilla.thunderbird" e
        // "thunderbird", "org.gnome.Evolution" ed "evolution"
        let ids: Vec<(smithay::desktop::Window, String)> =
            st.finestre.iter().map(|f| (f.window.clone(), CoreWm::titolo(&f.window).1)).collect();
        return ids
            .iter()
            .find(|(_, a)| stessa_app(a, app) == 2)
            .or_else(|| ids.iter().find(|(_, a)| stessa_app(a, app) == 1))
            .map(|(w, _)| w.clone());
    }
    st.attiva()
}

/// I monitor noti, per le Impostazioni e corewmctl.
fn monitor(st: &CoreWm) -> Value {
    let primario = st.primario().map(|o| o.name());
    let descr = st.descrivi_uscite();
    json!({
        "primary": primario,
        "primary_chosen": st.monitor_generale.primario,
        "new_outputs": st.monitor_generale.nuovi.nome(),
        "nested": st.tty.is_none(),
        "list": descr.iter().map(|d| {
            let (lw, lh) = st.uscite_note.iter().find(|o| o.name() == d.nome).map(|o| st.misura_logica(o)).unwrap_or((0, 0));
            json!({
                "name": d.nome,
                "description": d.descrizione,
                "make": d.marca,
                "model": d.modello,
                "mm": [d.mm.0, d.mm.1],
                "active": d.attivo,
                "mirror": st.specchi.get(&d.nome),
                "mode": d.corrente.map(|m| format!("{}x{}@{}", m.size.w, m.size.h, m.refresh)),
                "preferred": d.preferito.map(|m| format!("{}x{}@{}", m.size.w, m.size.h, m.refresh)),
                "modes": d.modi.iter().map(|m| format!("{}x{}@{}", m.size.w, m.size.h, m.refresh)).collect::<Vec<_>>(),
                "position": [d.posizione.0, d.posizione.1],
                "logical": [lw, lh],
                "scale": d.scala,
                // scala scelta per questo monitor (monitor.toml) o quella generale
                "own_scale": crate::uscite::ricordata(&d.nome).and_then(|r| r.scala).is_some(),
                "rotation": crate::uscite::trasf_nome(d.rotazione),
                "workspace": st.spazi_attivi.get(&d.nome).map(|k| crate::state::numero(*k)),
            })
        }).collect::<Vec<_>>(),
    })
}

/// Un monitor da configurare, dal JSON di output-set.
fn cambio_da(x: &Value) -> Result<crate::uscite::Cambio, String> {
    let nome = x["name"].as_str().filter(|s| !s.is_empty()).ok_or("monitor without name")?.to_string();
    let modo = match x["mode"].as_str().filter(|s| !s.is_empty()) {
        None => None,
        Some(m) => {
            let (dim, f) = m.split_once('@').unwrap_or((m, "0"));
            let (w, h) = dim.split_once('x').ok_or(format!("invalid mode: {m}"))?;
            Some((
                w.parse().map_err(|_| format!("invalid mode: {m}"))?,
                h.parse().map_err(|_| format!("invalid mode: {m}"))?,
                f.parse().map_err(|_| format!("invalid mode: {m}"))?,
            ))
        }
    };
    let posizione = x["position"].as_array().and_then(|a| Some((a.first()?.as_f64()? as i32, a.get(1)?.as_f64()? as i32)));
    // "general": il monitor torna alla scala di corewm.toml (o automatica)
    let scala = if x["scale"].as_str() == Some("general") { Some(0.0) } else { x["scale"].as_f64().filter(|s| (0.25..=8.0).contains(s)) };
    if x["scale"].is_number() && scala.is_none() {
        return Err("scale out of range (0.25–8)".into());
    }
    let rotazione = match x["rotation"].as_str() {
        None => None,
        Some(r) => Some(crate::uscite::trasf_da_nome(r).ok_or(format!("invalid rotation: {r}"))?),
    };
    Ok(crate::uscite::Cambio {
        nome,
        attivo: x["active"].as_bool().unwrap_or(true),
        modo,
        posizione,
        rotazione,
        scala,
        specchio: x["mirror"].as_str().map(|s| s.to_string()),
    })
}

fn esegui(st: &mut CoreWm, r: &Value) -> Value {
    let ok = json!({ "ok": true });
    let errore = |e: &str| json!({ "ok": false, "error": e });
    let numero = r["number"].as_u64().or(r["number"].as_u64()).map(|n| n as u32);
    let cmd = r["cmd"].as_str().unwrap_or("");
    // le domande non cambiano niente sullo schermo: niente risveglio (un
    // programma che chiede di continuo la posizione del puntatore terrebbe
    // ION al ritmo pieno del monitor)
    if !matches!(cmd, "version" | "workspaces" | "lock" | "windows" | "outputs" | "share-cursor" | "task-rect") {
        crate::tty::sveglia(st);
    }
    if let Some(v) = crate::condivisione::esegui(st, cmd, r) {
        return v;
    }
    match cmd {
        "version" => json!({ "ok": true, "program": "corewm-ion", "version": crate::VERSIONE }),
        "workspaces" => json!({ "ok": true, "workspaces": spazi(st) }),
        "lock" => json!({
            "ok": true,
            "locked": st.blocco.is_some(),
            "surfaces": st.blocco.as_ref().map(|b| b.iter().filter(|(_, l)| l.alive()).count()).unwrap_or(0),
            "inhibited": !st.inibitori.is_empty(),
        }),
        "windows" => json!({ "ok": true, "windows": finestre(st) }),
        // posto per la prossima finestra di un'app (ripristino della sessione):
        // {"cmd":"place","app":"firefox","rule":"spazio=2, monitor=DP-1"}
        "place" => match (r["app"].as_str(), r["rule"].as_str()) {
            (Some(app), Some(regola)) if !app.is_empty() => {
                let secondi = r["timeout"].as_u64().unwrap_or(90).clamp(5, 600);
                st.posti.push((
                    crate::state::Regola::da_testo(app, regola),
                    std::time::Instant::now() + std::time::Duration::from_secs(secondi),
                ));
                ok
            }
            _ => errore("place: app and rule required"),
        },
        "go" => match numero {
            Some(n) if (1..=crate::state::SPAZI_MAX).contains(&n) => {
                st.vai(n);
                ok
            }
            _ => errore("invalid workspace number"),
        },
        "move" => match numero {
            // con "stay" la finestra (id, o app e titolo, o l'attiva) va nello
            // spazio e si resta dove si è
            Some(n) if (1..=crate::state::SPAZI_MAX).contains(&n) && r["stay"].as_bool() == Some(true) => match finestra_da(st, r) {
                Some(w) => {
                    st.manda_in(&w, n);
                    ok
                }
                None => errore("window not found"),
            },
            Some(n) if (1..=crate::state::SPAZI_MAX).contains(&n) => {
                st.sposta_in(n);
                ok
            }
            _ => errore("invalid workspace number"),
        },
        "activation-allow" => match r["app"].as_str().filter(|a| !a.is_empty()) {
            Some(app) => {
                st.attivazioni_concesse.retain(|(_, t)| t.elapsed().as_secs() < 5);
                st.attivazioni_concesse.push((app.to_string(), std::time::Instant::now()));
                ok
            }
            None => errore("missing app"),
        },
        "focus" => match finestra_da(st, r) {
            Some(w) => {
                st.dai_fuoco(Some(w));
                ok
            }
            None => errore("window not found"),
        },
        "close" => match finestra_da(st, r) {
            Some(w) => {
                st.chiudi(&w);
                ok
            }
            None => errore("window not found"),
        },
        "float" => match finestra_da(st, r) {
            Some(w) => {
                st.commuta_fluttuante(&w);
                ok
            }
            None => errore("window not found"),
        },
        "group" => match finestra_da(st, r) {
            Some(w) => {
                st.alterna_gruppo(&w);
                ok
            }
            None => errore("window not found"),
        },
        "minimize" | "restore" => match finestra_da(st, r) {
            Some(w) => {
                st.imposta_minimizzata(&w, cmd == "minimize");
                ok
            }
            None => errore("window not found"),
        },
        "maximize" | "fullscreen" => match finestra_da(st, r) {
            Some(w) => {
                let (m, si) = st.finestra(&w).map(|f| (f.massimizzata, f.schermo_intero)).unwrap_or((false, false));
                let ora = if cmd == "maximize" { m } else { si };
                let voluto = r["on"].as_bool().or(r["si"].as_bool()).unwrap_or(!ora);
                st.dai_fuoco(Some(w.clone()));
                if cmd == "maximize" {
                    st.imposta_massimizzata(&w, voluto);
                } else {
                    st.imposta_schermo_intero(&w, voluto);
                }
                ok
            }
            None => errore("window not found"),
        },
        "group-clear" => {
            st.svuota_gruppo();
            ok
        }
        // lancia un comando nell'ambiente della sessione (scenari)
        "exec" => match r["command"].as_str().or(r["command"].as_str()).map(str::trim).filter(|c| !c.is_empty()) {
            Some(c) => {
                st.esegui(c);
                ok
            }
            None => errore("command missing"),
        },
        // layout di tastiera: senza "layout" lo stato, altrimenti next, prev o l'indice
        "keyboard-layout" => match r["layout"].as_str().map(String::from).or_else(|| r["layout"].as_u64().map(|n| n.to_string())) {
            None => json!({ "ok": true, "keyboard": st.stato_layout() }),
            Some(q) if st.scegli_layout(&q) => json!({ "ok": true, "keyboard": st.stato_layout() }),
            Some(q) => errore(&format!("layout not found: {q}")),
        },
        "scratch" => json!({ "ok": true, "exists": st.alterna_scratch() }),
        "action" => match r["name"].as_str().or(r["name"].as_str()).and_then(crate::input::azione_da_nome) {
            Some(a) => {
                st.esegui_azione(a);
                ok
            }
            None => errore("unknown action (see the actions of [shortcuts])"),
        },
        "reload" => {
            let aggiornato = st.ricarica_tutto();
            json!({ "ok": true, "ion_updated": aggiornato, "version": crate::VERSIONE })
        }
        // miniatura di una finestra in PNG (anteprime dei task): si disegna al
        // prossimo fotogramma; il file compare quando è pronto
        "thumbnail" => {
            let id = r["id"].as_u64().unwrap_or(0);
            let lw = r["width"].as_i64().unwrap_or(440).clamp(16, 1600) as i32;
            let lh = r["height"].as_i64().unwrap_or(280).clamp(16, 1200) as i32;
            if !st.finestre.iter().any(|f| f.id == id) {
                errore("thumbnail: no such window")
            } else {
                let dir = std::env::var_os("XDG_RUNTIME_DIR").map(std::path::PathBuf::from).unwrap_or_else(std::env::temp_dir).join("corewm").join("miniature");
                let file = dir.join(format!("{id}.png"));
                st.miniature.retain(|m| m.finestra != id);
                st.miniature.push(crate::screencopy::Miniatura { finestra: id, file: file.clone(), massimo: (lw, lh) });
                crate::tty::sveglia(st);
                json!({ "ok": true, "file": file.to_string_lossy() })
            }
        }
        "setenv" => match r["vars"].as_object() {
            Some(m) => match crate::sessione::imposta_ambiente(st, m) {
                Ok(c) => json!({ "ok": true, "changed": c }),
                Err(e) => errore(&e),
            },
            None => errore("setenv: vars {NAME: value}"),
        },
        // accessibilità: lente, filtro, lampo, tasti dalla tastiera a schermo
        "zoom" => {
            match r["action"].as_str().unwrap_or("") {
                "in" => st.cambia_zoom(1),
                "out" => st.cambia_zoom(-1),
                "reset" => st.cambia_zoom(0),
                "set" => st.imposta_zoom(r["value"].as_f64().unwrap_or(1.0)),
                _ => {}
            }
            json!({ "ok": true, "zoom": st.zoom, "magnifier": st.a11y.lente })
        }
        "color-filter" => {
            if r["action"].as_str() == Some("toggle") {
                st.alterna_filtro();
            }
            json!({ "ok": true, "on": st.filtro_attivo() != crate::accessibilita::Filtro::Nessuno })
        }
        "flash" => {
            st.lampeggia(r["always"].as_bool().unwrap_or(false));
            ok
        }
        "key" => match (r["code"].as_u64(), r["state"].as_str()) {
            // codice evdev (come in /usr/include/linux/input-event-codes.h)
            (Some(c), Some(stato @ ("press" | "release"))) if c < 768 => {
                let stato = if stato == "press" { smithay::backend::input::KeyState::Pressed } else { smithay::backend::input::KeyState::Released };
                let ms = (st.avvio.elapsed().as_millis() & 0xffff_ffff) as u32;
                st.tasto_fisico(smithay::input::keyboard::Keycode::new(c as u32 + 8), stato, ms);
                ok
            }
            _ => errore("key: code (evdev) and state press|release"),
        },
        "dnd-mods" => match st.ultimo_rilascio {
            Some((ctrl, shift, alt, quando)) => json!({
                "ok": true, "ctrl": ctrl, "shift": shift, "alt": alt,
                "age_ms": quando.elapsed().as_millis() as u64
            }),
            None => json!({ "ok": true, "none": true }),
        },
        "nest" => {
            st.esegui_azione(crate::input::Azione::Nido);
            json!({ "ok": true, "open": st.nido.is_some() })
        }
        "task-rect" => {
            let n = |k: &str| r[k].as_f64().unwrap_or(0.0).round() as i32;
            let app = r["app"].as_str().unwrap_or("");
            let uscita = r["output"].as_str().unwrap_or("");
            let ok = st.origine_da_barra(app, uscita, Rett::new(n("x"), n("y"), n("w"), n("h")));
            json!({ "ok": true, "used": ok })
        }
        "expose" => {
            st.alterna_esposizione();
            ok
        }
        "dpms" => {
            // riposo dei monitor: off, on, toggle o status; "output" = un monitor solo
            let scelti: Vec<smithay::output::Output> = match r["output"].as_str().filter(|n| !n.is_empty() && *n != "*") {
                Some(n) => st.uscite_note.iter().filter(|o| o.name() == n).cloned().collect(),
                None => st.uscite_note.clone(),
            };
            if scelti.is_empty() {
                return errore("unknown monitor");
            }
            let modo = r["mode"].as_str().unwrap_or("status");
            for o in &scelti {
                let riposo = match modo {
                    "off" | "poweroff" => Some(true),
                    "on" | "accendi" => Some(false),
                    "toggle" | "alterna" => Some(!st.a_riposo(o)),
                    "status" | "state" => None,
                    _ => return errore("mode: off, on, toggle or status"),
                };
                match riposo {
                    Some(true) => {
                        st.imposta_riposo(o, true);
                        st.alimentazione.tregua = Some(std::time::Instant::now() + std::time::Duration::from_millis(1500));
                    }
                    Some(false) => {
                        st.imposta_riposo(o, false);
                        st.attivita();
                    }
                    None => {}
                }
            }
            let stato: serde_json::Map<String, Value> = st.uscite_note.iter().map(|o| (o.name(), json!(!st.a_riposo(o)))).collect();
            json!({ "ok": true, "on": stato })
        }
        "power" => {
            let b = st.alimentazione.batteria;
            json!({
                "ok": true,
                "idle_s": st.secondi_inattivo(),
                "inhibited": !st.inibitori.is_empty(),
                "dimmed": st.alimentazione.attenuato_da.is_some(),
                "standby": st.alimentazione.riposo.iter().cloned().collect::<Vec<_>>(),
                "lid_closed": st.alimentazione.coperchio_chiuso,
                "battery": b.map(|b| json!({ "percent": b.percento, "on_battery": b.a_batteria })),
            })
        }
        "outputs" => json!({ "ok": true, "monitor": monitor(st) }),
        "output-set" => {
            let Some(l) = r["outputs"].as_array() else { return errore("outputs list missing") };
            let mut cambi = Vec::new();
            for x in l {
                match cambio_da(x) {
                    Ok(c) => cambi.push(c),
                    Err(e) => return errore(&e),
                }
            }
            if st.applica_uscite(&cambi, false, true) {
                st.aggiorna_elenchi();
                json!({ "ok": true, "monitor": monitor(st) })
            } else {
                errore("monitor configuration not applicable (mode missing, invalid mirror or no monitor on)")
            }
        }
        "output-primary" => {
            let n = r["name"].as_str().unwrap_or("").trim().to_string();
            if !n.is_empty() && !st.uscite_note.iter().any(|o| o.name() == n) {
                return errore("unknown monitor");
            }
            st.imposta_primario(if n.is_empty() { None } else { Some(n) });
            json!({ "ok": true, "monitor": monitor(st) })
        }
        "output-new" => match crate::uscite::Nuovi::da_nome(r["side"].as_str().unwrap_or("")) {
            Some(n) => {
                st.imposta_nuovi(n);
                ok
            }
            None => errore("side: right, left, above, below or duplicate"),
        },
        "output-arrange" => {
            st.affianca_uscite(r["vertical"].as_bool().unwrap_or(false));
            st.aggiorna_elenchi();
            json!({ "ok": true, "monitor": monitor(st) })
        }
        "shell-ready" => {
            st.dissolvenza.shell_pronta = true;
            ok
        }
        "exit" => {
            st.esci_con_dissolvenza();
            ok
        }
        "" => errore("cmd missing"),
        altro => errore(&format!("unknown command: {altro}")),
    }
}

/// Manda lo stato agli iscritti quando cambia (chiamata a ogni giro del ciclo).
pub fn notifica(st: &mut CoreWm) {
    if st.ipc.iscritti.is_empty() {
        return;
    }
    let t0 = std::time::Instant::now();
    let _l = crate::state::Lento::nuovo("notifica agli iscritti IPC");
    notifica_ora(st);
    crate::state::misura_ipc("(notifica agli iscritti)", t0.elapsed());
}

fn notifica_ora(st: &mut CoreWm) {
    let testo = stato(st).to_string();
    if testo == st.ipc.ultimo {
        return;
    }
    let riga = format!("{testo}\n");
    st.ipc.iscritti.retain(|c| (&*c).write_all(riga.as_bytes()).is_ok());
    st.ipc.ultimo = testo;
}

#[cfg(test)]
mod prove {
    use super::stessa_app;

    #[test]
    fn app_con_e_senza_dominio() {
        assert_eq!(stessa_app("thunderbird", "thunderbird"), 2);
        assert_eq!(stessa_app("org.mozilla.Thunderbird", "thunderbird"), 1);
        assert_eq!(stessa_app("org.gnome.Evolution", "org.gnome.Evolution.desktop"), 2);
        assert_eq!(stessa_app("org.gnome.Evolution", "Evolution"), 1);
        assert_eq!(stessa_app("foot", "firefox"), 0);
        assert_eq!(stessa_app("", "foot"), 0);
    }
}
