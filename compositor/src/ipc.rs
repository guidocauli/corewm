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
//   {"cmd":"close","id":12}             chiude (senza id: quella attiva)
//   {"cmd":"float","id":12}             tessera <-> fluttuante
//   {"cmd":"minimize","id":12}          riduce nella barra ("restore" la riporta)
//   {"cmd":"maximize","id":12}          massimizza o rimette a posto ("si":true|false per scegliere)
//   {"cmd":"fullscreen","id":12}        schermo intero sì/no ("si" come sopra)
//   {"cmd":"group","id":12}             dentro/fuori dal gruppo di input (senza id: l'attiva)
//   {"cmd":"group-clear"}               nessuna finestra nel gruppo
//   {"cmd":"exec","command":"foot"}     lancia un comando (scenari)
//   {"cmd":"scratch"}                   mostra o nasconde il terminale rapido
//   {"cmd":"exit"}                      termina la sessione
//   {"cmd":"task-rect","app":"foot","output":"DP-1","x":0,"y":0,"w":160,"h":30}
//                                      dov'è nella barra il tasto di una finestra che compare
//   {"cmd":"nest"}                      nido degli spazi (apre o chiude)
//   {"cmd":"action","name":"fuoco-destra"}  un'azione delle scorciatoie (vedi [scorciatoie])
//   {"cmd":"reload"}                    ricarica tema, configurazione, monitor e shell;
//                                       "ion_aggiornato": serve uscire e rientrare
//   {"cmd":"expose"}                    vista delle finestre dello spazio (Super+Tab)
//   {"cmd":"lock"}                      sessione bloccata? superfici di sblocco vive
//   {"cmd":"outputs"}                   monitor: modi, posizione, scala, specchio, principale
//   {"cmd":"output-set","outputs":[{"nome":"DP-1","attivo":true,"modo":"2560x1440@59951",
//          "posizione":[0,0],"scala":1.25,"rotazione":"normal","specchio":""}]}
//                                      applica e ricorda (specchio "" smette di duplicare)
//   {"cmd":"output-primary","nome":"DP-1"}   monitor principale ("" = automatico)
//   {"cmd":"output-new","lato":"destra"}     dove vanno i monitor nuovi (o "duplica")
//   {"cmd":"output-arrange","verticale":false}  affianca i monitor senza spazi
//   {"cmd":"version"}
//   {"cmd":"subscribe"}                 da qui in poi una riga a ogni cambio:
//                                       {"evento":"stato","spazi":[…],"finestre":[…]}
//
// I nomi italiani delle versioni precedenti (spazi, vai, esci…) restano validi.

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
                let _ = lh.insert_source(Generic::new(flusso, Interest::READ, Mode::Level), move |_, flusso, dati| {
                    let mut pezzo = [0u8; 4096];
                    loop {
                        match (&**flusso).read(&mut pezzo) {
                            Ok(0) => return Ok(PostAction::Remove),
                            Ok(n) => buffer.extend_from_slice(&pezzo[..n]),
                            Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => break,
                            Err(_) => return Ok(PostAction::Remove),
                        }
                        if buffer.len() > 1 << 20 {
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
                        if nome_comando(richiesta["cmd"].as_str().unwrap_or("")) == "subscribe" {
                            if let Ok(copia) = (&**flusso).try_clone() {
                                let _ = copia.set_nonblocking(false);
                                // chi non legge non deve bloccare il compositore
                                let _ = copia.set_write_timeout(Some(std::time::Duration::from_millis(200)));
                                let _ = (&copia).write_all(format!("{}\n", stato(&dati)).as_bytes());
                                dati.ipc.iscritti.push(copia);
                            }
                            continue;
                        }
                        let risposta = esegui(dati, &richiesta);
                        let _ = (&**flusso).write_all(format!("{risposta}\n").as_bytes());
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
                    "numero": n,
                    "nome": st.nomi_spazi.get(&n).cloned().unwrap_or_else(|| n.to_string()),
                    "attivo": n == attivo,
                    "visibile": uscita.is_some(),
                    // lo spazio sul monitor principale: lì va l'interfaccia della shell
                    "principale": uscita.is_some() && uscita == primario,
                    "uscita": uscita,
                    "uscite": uscite,
                    "urgente": st.finestre.iter().any(|f| numero(f.spazio) == n && f.urgente),
                    "finestre": st.finestre.iter().filter(|f| numero(f.spazio) == n).count(),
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
                    "misura": [g.size.w, g.size.h],
                    "minima": [min.w, min.h],
                    "massima": [max.w, max.h],
                    "id": f.id,
                    "titolo": titolo,
                    "app": app,
                    "spazio": crate::state::numero(f.spazio),
                    // dove si vede il contenuto (coordinate globali, logiche)
                    "corpo": [f.corpo().x, f.corpo().y, f.corpo().w, f.corpo().h],
                    "monitor": st.uscita_di_riga(f.spazio),
                    "fluttuante": f.fluttuante,
                    "massimizzata": f.massimizzata,
                    "minimizzata": f.minimizzata,
                    "barra_propria": f.csd,
                    "schermo_intero": f.schermo_intero,
                    "catturata": catturate.contains(&f.id),
                    "gruppo": f.gruppo,
                    "attiva": attiva.as_ref() == Some(&f.window),
                    "urgente": f.urgente,
                    "tessera": { "x": f.tessera.x, "y": f.tessera.y, "width": f.tessera.w, "height": f.tessera.h },
                })
            })
            .collect(),
    )
}

pub fn stato(st: &CoreWm) -> Value {
    json!({ "evento": "stato", "spazi": spazi(st), "finestre": finestre(st) })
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
    st.attiva()
}

/// I monitor noti, per le Impostazioni e corewmctl.
fn monitor(st: &CoreWm) -> Value {
    let primario = st.primario().map(|o| o.name());
    let descr = st.descrivi_uscite();
    json!({
        "primario": primario,
        "primario_scelto": st.monitor_generale.primario,
        "nuovi": st.monitor_generale.nuovi.nome(),
        "annidato": st.tty.is_none(),
        "elenco": descr.iter().map(|d| {
            let (lw, lh) = st.uscite_note.iter().find(|o| o.name() == d.nome).map(|o| st.misura_logica(o)).unwrap_or((0, 0));
            json!({
                "nome": d.nome,
                "descrizione": d.descrizione,
                "marca": d.marca,
                "modello": d.modello,
                "mm": [d.mm.0, d.mm.1],
                "attivo": d.attivo,
                "specchio": st.specchi.get(&d.nome),
                "modo": d.corrente.map(|m| format!("{}x{}@{}", m.size.w, m.size.h, m.refresh)),
                "preferito": d.preferito.map(|m| format!("{}x{}@{}", m.size.w, m.size.h, m.refresh)),
                "modi": d.modi.iter().map(|m| format!("{}x{}@{}", m.size.w, m.size.h, m.refresh)).collect::<Vec<_>>(),
                "posizione": [d.posizione.0, d.posizione.1],
                "logica": [lw, lh],
                "scala": d.scala,
                // scala scelta per questo monitor (monitor.toml) o quella generale
                "scala_propria": crate::uscite::ricordata(&d.nome).and_then(|r| r.scala).is_some(),
                "rotazione": crate::uscite::trasf_nome(d.rotazione),
                "spazio": st.spazi_attivi.get(&d.nome).map(|k| crate::state::numero(*k)),
            })
        }).collect::<Vec<_>>(),
    })
}

/// Un monitor da configurare, dal JSON di output-set.
fn cambio_da(x: &Value) -> Result<crate::uscite::Cambio, String> {
    let nome = x["nome"].as_str().filter(|s| !s.is_empty()).ok_or("monitor senza nome")?.to_string();
    let modo = match x["modo"].as_str().filter(|s| !s.is_empty()) {
        None => None,
        Some(m) => {
            let (dim, f) = m.split_once('@').unwrap_or((m, "0"));
            let (w, h) = dim.split_once('x').ok_or(format!("modo non valido: {m}"))?;
            Some((
                w.parse().map_err(|_| format!("modo non valido: {m}"))?,
                h.parse().map_err(|_| format!("modo non valido: {m}"))?,
                f.parse().map_err(|_| format!("modo non valido: {m}"))?,
            ))
        }
    };
    let posizione = x["posizione"].as_array().and_then(|a| Some((a.first()?.as_f64()? as i32, a.get(1)?.as_f64()? as i32)));
    // "generale": il monitor torna alla scala di corewm.toml (o automatica)
    let scala = if x["scala"].as_str() == Some("generale") { Some(0.0) } else { x["scala"].as_f64().filter(|s| (0.25..=8.0).contains(s)) };
    if x["scala"].is_number() && scala.is_none() {
        return Err("scala fuori misura (0.25–8)".into());
    }
    let rotazione = match x["rotazione"].as_str() {
        None => None,
        Some(r) => Some(crate::uscite::trasf_da_nome(r).ok_or(format!("rotazione non valida: {r}"))?),
    };
    Ok(crate::uscite::Cambio {
        nome,
        attivo: x["attivo"].as_bool().unwrap_or(true),
        modo,
        posizione,
        rotazione,
        scala,
        specchio: x["specchio"].as_str().map(|s| s.to_string()),
    })
}

/// I nomi italiani dei comandi (fino alla 0.6) restano accettati.
fn nome_comando(c: &str) -> &str {
    match c {
        "versione" => "version",
        "spazi" => "workspaces",
        "blocco" => "lock",
        "finestre" => "windows",
        "vai" => "go",
        "sposta" => "move",
        "fuoco" => "focus",
        "chiudi" => "close",
        "fluttua" => "float",
        "gruppo" => "group",
        "gruppo-svuota" => "group-clear",
        "minimizza" => "minimize",
        "ripristina" => "restore",
        "esegui" => "exec",
        "esci" => "exit",
        "segui" => "subscribe",
        "nido" => "nest",
        altro => altro,
    }
}

fn esegui(st: &mut CoreWm, r: &Value) -> Value {
    let ok = json!({ "ok": true });
    let errore = |e: &str| json!({ "ok": false, "errore": e });
    let numero = r["number"].as_u64().or(r["numero"].as_u64()).map(|n| n as u32);
    let cmd = nome_comando(r["cmd"].as_str().unwrap_or(""));
    match cmd {
        "version" => json!({ "ok": true, "programma": "corewm-ion", "versione": env!("CARGO_PKG_VERSION") }),
        "workspaces" => json!({ "ok": true, "spazi": spazi(st) }),
        "lock" => json!({
            "ok": true,
            "bloccato": st.blocco.is_some(),
            "superfici": st.blocco.as_ref().map(|b| b.iter().filter(|(_, l)| l.alive()).count()).unwrap_or(0),
            "inibito": !st.inibitori.is_empty(),
        }),
        "windows" => json!({ "ok": true, "finestre": finestre(st) }),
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
            _ => errore("place: app e rule"),
        },
        "go" => match numero {
            Some(n) if (1..=crate::state::SPAZI_MAX).contains(&n) => {
                st.vai(n);
                ok
            }
            _ => errore("numero di spazio non valido"),
        },
        "move" => match numero {
            // con "stay" la finestra (id, o app e titolo, o l'attiva) va nello
            // spazio e si resta dove si è
            Some(n) if (1..=crate::state::SPAZI_MAX).contains(&n) && r["stay"].as_bool() == Some(true) => match finestra_da(st, r) {
                Some(w) => {
                    st.manda_in(&w, n);
                    ok
                }
                None => errore("finestra non trovata"),
            },
            Some(n) if (1..=crate::state::SPAZI_MAX).contains(&n) => {
                st.sposta_in(n);
                ok
            }
            _ => errore("numero di spazio non valido"),
        },
        "focus" => match finestra_da(st, r) {
            Some(w) => {
                st.dai_fuoco(Some(w));
                ok
            }
            None => errore("finestra non trovata"),
        },
        "close" => match finestra_da(st, r) {
            Some(w) => {
                st.chiudi(&w);
                ok
            }
            None => errore("finestra non trovata"),
        },
        "float" => match finestra_da(st, r) {
            Some(w) => {
                st.commuta_fluttuante(&w);
                ok
            }
            None => errore("finestra non trovata"),
        },
        "group" => match finestra_da(st, r) {
            Some(w) => {
                st.alterna_gruppo(&w);
                ok
            }
            None => errore("finestra non trovata"),
        },
        "minimize" | "restore" => match finestra_da(st, r) {
            Some(w) => {
                st.imposta_minimizzata(&w, cmd == "minimize");
                ok
            }
            None => errore("finestra non trovata"),
        },
        "maximize" | "fullscreen" => match finestra_da(st, r) {
            Some(w) => {
                let (m, si) = st.finestra(&w).map(|f| (f.massimizzata, f.schermo_intero)).unwrap_or((false, false));
                let ora = if cmd == "maximize" { m } else { si };
                let voluto = r["si"].as_bool().unwrap_or(!ora);
                st.dai_fuoco(Some(w.clone()));
                if cmd == "maximize" {
                    st.imposta_massimizzata(&w, voluto);
                } else {
                    st.imposta_schermo_intero(&w, voluto);
                }
                ok
            }
            None => errore("finestra non trovata"),
        },
        "group-clear" => {
            st.svuota_gruppo();
            ok
        }
        // lancia un comando nell'ambiente della sessione (scenari)
        "exec" => match r["command"].as_str().or(r["comando"].as_str()).map(str::trim).filter(|c| !c.is_empty()) {
            Some(c) => {
                st.esegui(c);
                ok
            }
            None => errore("comando mancante"),
        },
        "scratch" => json!({ "ok": true, "esiste": st.alterna_scratch() }),
        "action" => match r["name"].as_str().or(r["nome"].as_str()).and_then(crate::input::azione_da_nome) {
            Some(a) => {
                st.esegui_azione(a);
                ok
            }
            None => errore("azione sconosciuta (vedi le azioni di [scorciatoie])"),
        },
        "reload" => {
            let aggiornato = st.ricarica_tutto();
            json!({ "ok": true, "ion_aggiornato": aggiornato, "versione": env!("CARGO_PKG_VERSION") })
        }
        "nest" => {
            st.esegui_azione(crate::input::Azione::Nido);
            json!({ "ok": true, "aperto": st.nido.is_some() })
        }
        "task-rect" => {
            let n = |k: &str| r[k].as_f64().unwrap_or(0.0).round() as i32;
            let app = r["app"].as_str().unwrap_or("");
            let uscita = r["output"].as_str().unwrap_or("");
            let ok = st.origine_da_barra(app, uscita, Rett::new(n("x"), n("y"), n("w"), n("h")));
            json!({ "ok": true, "usato": ok })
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
                return errore("monitor sconosciuto");
            }
            let modo = r["mode"].as_str().unwrap_or("status");
            for o in &scelti {
                let riposo = match modo {
                    "off" | "spegni" => Some(true),
                    "on" | "accendi" => Some(false),
                    "toggle" | "alterna" => Some(!st.a_riposo(o)),
                    "status" | "stato" => None,
                    _ => return errore("modo: off, on, toggle o status"),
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
            json!({ "ok": true, "acceso": stato })
        }
        "power" => {
            let b = st.alimentazione.batteria;
            json!({
                "ok": true,
                "inattivo_s": st.secondi_inattivo(),
                "inibito": !st.inibitori.is_empty(),
                "attenuato": st.alimentazione.attenuato_da.is_some(),
                "a_riposo": st.alimentazione.riposo.iter().cloned().collect::<Vec<_>>(),
                "coperchio_chiuso": st.alimentazione.coperchio_chiuso,
                "batteria": b.map(|b| json!({ "percento": b.percento, "a_batteria": b.a_batteria })),
            })
        }
        "outputs" => json!({ "ok": true, "monitor": monitor(st) }),
        "output-set" => {
            let Some(l) = r["outputs"].as_array() else { return errore("manca l'elenco outputs") };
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
                errore("configurazione dei monitor non applicabile (modo assente, specchio non valido o nessun monitor acceso)")
            }
        }
        "output-primary" => {
            let n = r["nome"].as_str().unwrap_or("").trim().to_string();
            if !n.is_empty() && !st.uscite_note.iter().any(|o| o.name() == n) {
                return errore("monitor sconosciuto");
            }
            st.imposta_primario(if n.is_empty() { None } else { Some(n) });
            json!({ "ok": true, "monitor": monitor(st) })
        }
        "output-new" => match crate::uscite::Nuovi::da_nome(r["lato"].as_str().unwrap_or("")) {
            Some(n) => {
                st.imposta_nuovi(n);
                ok
            }
            None => errore("lato: destra, sinistra, sopra, sotto o duplica"),
        },
        "output-arrange" => {
            st.affianca_uscite(r["verticale"].as_bool().unwrap_or(false));
            st.aggiorna_elenchi();
            json!({ "ok": true, "monitor": monitor(st) })
        }
        "exit" => {
            st.loop_signal.stop();
            ok
        }
        "" => errore("manca cmd"),
        altro => errore(&format!("comando sconosciuto: {altro}")),
    }
}

/// Manda lo stato agli iscritti quando cambia (chiamata a ogni giro del ciclo).
pub fn notifica(st: &mut CoreWm) {
    if st.ipc.iscritti.is_empty() {
        return;
    }
    let testo = stato(st).to_string();
    if testo == st.ipc.ultimo {
        return;
    }
    let riga = format!("{testo}\n");
    st.ipc.iscritti.retain(|c| (&*c).write_all(riga.as_bytes()).is_ok());
    st.ipc.ultimo = testo;
}
