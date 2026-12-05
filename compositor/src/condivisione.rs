// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Condivisione del mouse (MouseDesk): il compositore è la sola parte che vede
// e muove il puntatore, quindi l'adattatore nativo sta qui e non in un client.
//
// Comandi IPC (una riga JSON, una risposta):
//   {"cmd":"share-cursor"}                       posizione globale del puntatore
//   {"cmd":"share-warp","x":10,"y":20}           mette il puntatore (senza uscire dai monitor)
//   {"cmd":"share-motion","dx":3,"dy":-2}        movimento relativo come dal mouse
//   {"cmd":"share-button","button":272,"down":true}   codice evdev (BTN_LEFT = 272)
//   {"cmd":"share-axis","dx":0,"dy":120}         rotella in 1/120, positivo = su e a destra
//   {"cmd":"share-stream"}                       questa connessione diventa il canale
//                                                degli eventi del mouse fisico (e ne
//                                                vale la presa: se si chiude, la presa cade)
//   {"cmd":"share-grab","on":true}               con la presa il mouse fisico non arriva
//                                                più alle app: gli eventi vanno al canale
//
// Eventi sul canale: {"event":"motion","dx":1.5,"dy":0}, {"event":"button","button":272,"down":true},
// {"event":"axis","dx":0,"dy":120}, {"event":"released","reason":"key"|"lock"}.
//
// La presa cade da sola quando il canale si chiude o si rompe, quando la
// sessione si blocca (la schermata di sblocco ha sempre il mouse) e con
// Mod+Esc, la via d'uscita se il programma dall'altra parte si pianta.
// Da bloccati gli eventi finti non passano.

use std::{io::Write, os::unix::net::UnixStream};

use serde_json::{json, Value};
use smithay::{
    backend::input::{
        Axis, AxisSource, ButtonState, InputBackend, InputEvent, PointerAxisEvent, PointerButtonEvent,
        PointerMotionEvent,
    },
    input::pointer::AxisFrame,
    utils::{Clock, Logical, Monotonic, Point},
};

use crate::state::CoreWm;

#[derive(Default)]
pub struct Condivisione {
    /// Il canale degli eventi: se si rompe la presa cade e il mouse torna alle app.
    pub flusso: Option<UnixStream>,
    pub presa: bool,
    /// Chi possiede il canale: una connessione che si chiude spegne solo il proprio.
    pub proprietario: u64,
    pub prossimo: u64,
    /// Ultima posizione assoluta (solo backend annidato, dove il mouse è assoluto).
    pub ultimo_assoluto: Option<(f64, f64)>,
    /// Righe non ancora scritte sul canale: si scrive solo a righe intere, così
    /// dall'altra parte non arriva mai mezzo JSON.
    pub in_uscita: Vec<u8>,
    /// Un timer riprova a scrivere l'arretrato finché il canale non lo prende:
    /// l'ultimo evento (un pulsante rilasciato) non resta indietro.
    pub riprova: bool,
}

/// Oltre questo arretrato il canale non legge: gli eventi nuovi si perdono interi.
const MASSIMO_ARRETRATO: usize = 64 * 1024;

/// Millisecondi sullo stesso orologio di libinput (CLOCK_MONOTONIC), come gli
/// eventi veri: i client confrontano i tempi (doppio clic).
fn ms() -> u32 {
    let t: std::time::Duration = Clock::<Monotonic>::new().now().into();
    t.as_millis() as u32
}

impl Condivisione {
    /// Il canale passa alla connessione che lo chiede; restituisce il suo numero.
    pub fn nuovo_flusso(&mut self, f: UnixStream) -> u64 {
        self.prossimo += 1;
        self.flusso = Some(f);
        self.presa = false;
        self.proprietario = self.prossimo;
        self.ultimo_assoluto = None;
        self.in_uscita.clear();
        self.proprietario
    }

    /// La connessione `chi` si è chiusa: se il canale era suo, la presa cade.
    pub fn chiuso(&mut self, chi: u64) {
        if chi != 0 && self.proprietario == chi {
            self.chiudi();
        }
    }

    fn chiudi(&mut self) {
        self.flusso = None;
        self.presa = false;
        self.proprietario = 0;
        self.ultimo_assoluto = None;
        self.in_uscita.clear();
    }

    /// Toglie la presa (Mod+Esc, blocco) e lo dice al canale; true se c'era.
    pub fn rilascia(&mut self, motivo: &str) -> bool {
        if !self.presa {
            return false;
        }
        self.presa = false;
        self.ultimo_assoluto = None;
        self.invia(json!({ "event": "released", "reason": motivo }));
        true
    }

    fn invia(&mut self, v: Value) {
        if self.flusso.is_none() {
            return;
        }
        // il compositore non aspetta mai: una riga che non entra nell'arretrato
        // si perde intera; un canale rotto fa cadere la presa
        let riga = format!("{v}\n");
        if self.in_uscita.len() + riga.len() <= MASSIMO_ARRETRATO {
            self.in_uscita.extend_from_slice(riga.as_bytes());
        }
        self.svuota();
    }

    /// Scrive quanto il canale accetta, senza bloccare.
    pub fn svuota(&mut self) {
        let Some(f) = self.flusso.as_mut() else { return };
        while !self.in_uscita.is_empty() {
            match f.write(&self.in_uscita) {
                Ok(0) => break,
                Ok(n) => {
                    self.in_uscita.drain(..n);
                }
                Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => break,
                Err(e) if e.kind() == std::io::ErrorKind::Interrupted => continue,
                Err(_) => {
                    self.chiudi();
                    return;
                }
            }
        }
    }
}

impl CoreWm {
    /// Arretrato sul canale: si riprova ogni pochi millisecondi finché non è vuoto.
    pub fn condivisione_riprova(&mut self) {
        use smithay::reexports::calloop::timer::{TimeoutAction, Timer};
        if self.condivisione.in_uscita.is_empty() || self.condivisione.riprova {
            return;
        }
        self.condivisione.riprova = true;
        let passo = std::time::Duration::from_millis(5);
        let _ = self.ciclo.insert_source(Timer::from_duration(passo), move |_, _, st| {
            st.condivisione.svuota();
            if st.condivisione.in_uscita.is_empty() || st.condivisione.flusso.is_none() {
                st.condivisione.riprova = false;
                TimeoutAction::Drop
            } else {
                TimeoutAction::ToDuration(passo)
            }
        });
    }

    /// Toglie la presa (Mod+Esc, blocco) avvisando il canale; true se c'era.
    pub fn condivisione_rilascia(&mut self, motivo: &str) -> bool {
        let c = self.condivisione.rilascia(motivo);
        self.condivisione_riprova();
        c
    }

    /// Con la presa, il mouse fisico va al canale invece che al desktop.
    /// Restituisce true se l'evento è stato preso.
    pub fn condivisione_intercetta<I: InputBackend>(&mut self, e: &InputEvent<I>) -> bool {
        if !self.condivisione.presa {
            self.condivisione.ultimo_assoluto = None;
            return false;
        }
        let preso = self.condivisione_evento(e);
        self.condivisione_riprova();
        preso
    }

    fn condivisione_evento<I: InputBackend>(&mut self, e: &InputEvent<I>) -> bool {
        match e {
            InputEvent::PointerMotion { event, .. } => {
                let d = event.delta();
                self.condivisione.invia(json!({ "event": "motion", "dx": d.x, "dy": d.y }));
                true
            }
            InputEvent::PointerMotionAbsolute { event, .. } => {
                // finestra annidata: il mouse è assoluto, il movimento è la differenza
                use smithay::backend::input::AbsolutePositionEvent;
                let Some(o) = self.uscita() else { return true };
                let geo = self.space.output_geometry(&o).unwrap_or_default();
                let q = event.position_transformed(geo.size);
                if let Some((x, y)) = self.condivisione.ultimo_assoluto.replace((q.x, q.y)) {
                    let (dx, dy) = (q.x - x, q.y - y);
                    if dx != 0.0 || dy != 0.0 {
                        self.condivisione.invia(json!({ "event": "motion", "dx": dx, "dy": dy }));
                    }
                }
                true
            }
            InputEvent::PointerButton { event, .. } => {
                let giu = event.state() == ButtonState::Pressed;
                self.condivisione.invia(json!({ "event": "button", "button": event.button_code(), "down": giu }));
                true
            }
            InputEvent::PointerAxis { event, .. } => {
                // in 1/120, positivo = su / destra (Wayland: positivo = giù / destra)
                let v = |a: Axis, segno: f64| {
                    let q = event
                        .amount_v120(a)
                        .unwrap_or_else(|| event.amount(a).unwrap_or(0.0) * 120.0 / 15.0);
                    (q * segno).round() as i64
                };
                let (dx, dy) = (v(Axis::Horizontal, 1.0), v(Axis::Vertical, -1.0));
                if dx != 0 || dy != 0 {
                    self.condivisione.invia(json!({ "event": "axis", "dx": dx, "dy": dy }));
                }
                true
            }
            _ => false,
        }
    }

    fn punto(&self) -> Option<Point<f64, Logical>> {
        self.seat.get_pointer().map(|p| p.current_location())
    }
}

/// Esegue un comando "share-*"; None se non è uno di loro.
pub fn esegui(st: &mut CoreWm, cmd: &str, r: &Value) -> Option<Value> {
    let errore = |e: &str| json!({ "ok": false, "error": e });
    let n = |k: &str| r[k].as_f64();
    let finto = matches!(cmd, "share-warp" | "share-motion" | "share-button" | "share-axis");
    if (finto || (cmd == "share-grab" && r["on"].as_bool().unwrap_or(true))) && st.blocco.is_some() {
        return Some(errore("session locked"));
    }
    Some(match cmd {
        "share-cursor" => match st.punto() {
            Some(p) => json!({ "ok": true, "x": p.x, "y": p.y, "grabbed": st.condivisione.presa }),
            None => errore("no pointer"),
        },
        "share-warp" => match (n("x"), n("y")) {
            (Some(x), Some(y)) => {
                let p = st.dentro_le_uscite(Point::from((x, y)));
                st.movimento(p, ms());
                json!({ "ok": true, "x": p.x, "y": p.y })
            }
            _ => errore("x and y needed"),
        },
        "share-motion" => match (n("dx"), n("dy")) {
            (Some(dx), Some(dy)) => {
                let Some(prima) = st.punto() else { return Some(errore("no pointer")) };
                let p = st.dentro_le_uscite(prima + Point::from((dx, dy)));
                st.movimento(p, ms());
                json!({ "ok": true, "x": p.x, "y": p.y })
            }
            _ => errore("dx and dy needed"),
        },
        "share-button" => match r["button"].as_u64() {
            Some(b) => {
                let stato = if r["down"].as_bool().unwrap_or(true) { ButtonState::Pressed } else { ButtonState::Released };
                st.pulsante(b as u32, stato, ms());
                json!({ "ok": true })
            }
            None => errore("button needed"),
        },
        "share-axis" => {
            let (dx, dy) = (r["dx"].as_f64().unwrap_or(0.0), r["dy"].as_f64().unwrap_or(0.0));
            let Some(p) = st.seat.get_pointer() else { return Some(errore("no pointer")) };
            let mut frame = AxisFrame::new(ms()).source(AxisSource::Wheel);
            for (asse, v120) in [(Axis::Horizontal, dx), (Axis::Vertical, -dy)] {
                if v120 != 0.0 {
                    frame = frame.value(asse, v120 * 15.0 / 120.0).v120(asse, v120 as i32);
                }
            }
            p.axis(st, frame);
            p.frame(st);
            json!({ "ok": true })
        }
        "share-grab" => {
            let on = r["on"].as_bool().unwrap_or(true);
            if on && st.condivisione.flusso.is_none() {
                return Some(errore("open a share-stream first"));
            }
            if on {
                st.condivisione.presa = true;
            } else {
                st.condivisione_rilascia("request");
            }
            json!({ "ok": true, "grabbed": on })
        }
        _ => return None,
    })
}

#[cfg(test)]
mod prove {
    use super::*;
    use std::io::{BufRead, BufReader, Read};

    // canale che non legge: l'arretrato resta limitato e dall'altra parte
    // arrivano solo righe intere
    #[test]
    fn righe_intere_e_arretrato_limitato() {
        let (a, b) = UnixStream::pair().unwrap();
        a.set_nonblocking(true).unwrap();
        let mut c = Condivisione::default();
        let chi = c.nuovo_flusso(a);
        c.presa = true;
        for i in 0..50_000 {
            c.invia(json!({ "event": "motion", "dx": i, "dy": -i }));
        }
        assert!(c.in_uscita.len() <= MASSIMO_ARRETRATO);
        assert!(c.flusso.is_some() && c.presa);
        // si legge tutto quello che c'è, svuotando l'arretrato: solo righe intere
        b.set_nonblocking(true).unwrap();
        let mut tutto = Vec::new();
        let mut pezzo = [0u8; 65536];
        for _ in 0..200 {
            c.svuota();
            match (&b).read(&mut pezzo) {
                Ok(n) if n > 0 => tutto.extend_from_slice(&pezzo[..n]),
                _ => {
                    if c.in_uscita.is_empty() {
                        break;
                    }
                }
            }
        }
        assert!(c.in_uscita.is_empty());
        assert_eq!(tutto.last(), Some(&b'\n'));
        for riga in tutto.split(|&x| x == b'\n').filter(|r| !r.is_empty()) {
            let v: Value = serde_json::from_slice(riga).expect("riga intera");
            assert_eq!(v["event"], "motion");
        }
        // il proprietario che si chiude fa cadere la presa
        c.chiuso(chi + 1);
        assert!(c.presa);
        c.chiuso(chi);
        assert!(!c.presa && c.flusso.is_none() && c.in_uscita.is_empty());
    }

    #[test]
    fn rilascio_avvisa_il_canale() {
        let (a, b) = UnixStream::pair().unwrap();
        a.set_nonblocking(true).unwrap();
        let mut c = Condivisione::default();
        c.nuovo_flusso(a);
        assert!(!c.rilascia("key"));
        c.presa = true;
        assert!(c.rilascia("key"));
        let mut riga = String::new();
        BufReader::new(b).read_line(&mut riga).unwrap();
        assert_eq!(riga.trim(), r#"{"event":"released","reason":"key"}"#);
    }
}
