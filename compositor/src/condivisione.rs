// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Condivisione di mouse e tastiera (CrossPointer): il compositore è la sola
// parte che vede e muove il puntatore e riceve i tasti, quindi l'adattatore
// nativo sta qui e non in un client.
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
//   {"cmd":"share-keys","on":true}               lo stesso per la tastiera (serve il canale);
//                                                indipendente dalla presa del mouse
//   {"cmd":"share-key","code":30,"down":true}    un tasto, codice evdev (KEY_A = 30), come se
//                                                fosse fisico: scorciatoie e sblocco compresi
//
// Eventi sul canale: {"event":"motion","dx":1.5,"dy":0}, {"event":"button","button":272,"down":true},
// {"event":"axis","dx":0,"dy":120}, {"event":"key","code":30,"down":true},
// {"event":"released","reason":"key"|"lock"|"request"}.
//
// Le prese cadono da sole quando il canale si chiude o si rompe, quando la
// sessione si blocca (la schermata di sblocco ha sempre mouse e tastiera) e
// con Mod+Esc, la via d'uscita se il programma dall'altra parte si pianta:
// prima di "released" il canale riceve il rilascio di tasti e pulsanti che
// risultavano ancora premuti. Un tasto o un pulsante premuto prima della
// presa si rilascia sul desktop, così nessuna app lo crede premuto per sempre.
// Gli eventi finti passano anche da bloccati (risvegliano il monitor e
// raggiungono lo sblocco); una presa nuova da bloccati no.

use std::{collections::BTreeSet, io::Write, os::unix::net::UnixStream};

use serde_json::{json, Value};
use smithay::{
    backend::input::{
        Axis, AxisSource, ButtonState, InputBackend, InputEvent, KeyState, KeyboardKeyEvent, PointerAxisEvent,
        PointerButtonEvent, PointerMotionEvent,
    },
    input::{keyboard::Keycode, pointer::AxisFrame},
    utils::{Clock, Logical, Monotonic, Point},
};

use crate::state::CoreWm;

#[derive(Default)]
pub struct Condivisione {
    /// Il canale degli eventi: se si rompe la presa cade e il mouse torna alle app.
    pub flusso: Option<UnixStream>,
    pub presa: bool,
    /// Presa della tastiera: i tasti fisici vanno al canale invece che alle app.
    pub presa_tasti: bool,
    /// Tasti e pulsanti mandati giù sul canale e non ancora su.
    pub tasti_giu: BTreeSet<u32>,
    pub pulsanti_giu: BTreeSet<u32>,
    /// Pulsanti premuti sul desktop: il loro rilascio resta al desktop.
    pub pulsanti_locali: BTreeSet<u32>,
    /// Tasti e pulsanti fisici ancora giù a presa finita: il loro rilascio
    /// non va alle app, che non li hanno mai visti premere.
    pub orfani_tasti: BTreeSet<u32>,
    pub orfani_pulsanti: BTreeSet<u32>,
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
pub(crate) fn ms() -> u32 {
    let t: std::time::Duration = Clock::<Monotonic>::new().now().into();
    t.as_millis() as u32
}

impl Condivisione {
    /// Il canale passa alla connessione che lo chiede; restituisce il suo numero.
    pub fn nuovo_flusso(&mut self, f: UnixStream) -> u64 {
        self.prossimo += 1;
        self.flusso = Some(f);
        self.presa = false;
        self.presa_tasti = false;
        self.tasti_giu.clear();
        self.pulsanti_giu.clear();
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
        self.presa_tasti = false;
        self.tasti_giu.clear();
        self.pulsanti_giu.clear();
        self.proprietario = 0;
        self.ultimo_assoluto = None;
        self.in_uscita.clear();
    }

    /// Toglie le prese di mouse e tastiera (Mod+Esc, blocco) e lo dice al
    /// canale; true se ce n'era una.
    pub fn rilascia(&mut self, motivo: &str) -> bool {
        if !self.presa && !self.presa_tasti {
            return false;
        }
        self.fine_mouse();
        self.fine_tasti();
        self.invia(json!({ "event": "released", "reason": motivo }));
        true
    }

    /// Fine della presa del mouse: dall'altra parte nessun pulsante resta giù.
    pub fn fine_mouse(&mut self) {
        self.presa = false;
        self.ultimo_assoluto = None;
        for b in std::mem::take(&mut self.pulsanti_giu) {
            self.orfani_pulsanti.insert(b);
            self.invia(json!({ "event": "button", "button": b, "down": false }));
        }
    }

    /// Fine della presa della tastiera: dall'altra parte nessun tasto resta giù.
    pub fn fine_tasti(&mut self) {
        self.presa_tasti = false;
        for k in std::mem::take(&mut self.tasti_giu) {
            self.orfani_tasti.insert(k);
            self.invia(json!({ "event": "key", "code": k, "down": false }));
        }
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
        let preso = match e {
            InputEvent::Keyboard { event, .. } => self.condivisione_tasto(event.key_code(), event.state()),
            InputEvent::PointerButton { event, .. } => {
                self.condivisione_pulsante(event.button_code(), event.state() == ButtonState::Pressed)
            }
            _ if !self.condivisione.presa => {
                self.condivisione.ultimo_assoluto = None;
                false
            }
            _ => self.condivisione_evento(e),
        };
        self.condivisione_riprova();
        preso
    }

    /// Un pulsante fisico: al canale con la presa, salvo il rilascio di uno
    /// premuto prima sul desktop.
    fn condivisione_pulsante(&mut self, b: u32, giu: bool) -> bool {
        let c = &mut self.condivisione;
        if c.orfani_pulsanti.remove(&b) && !giu {
            return true;
        }
        if !c.presa || (!giu && c.pulsanti_locali.contains(&b)) {
            if giu {
                c.pulsanti_locali.insert(b);
            } else {
                c.pulsanti_locali.remove(&b);
            }
            return false;
        }
        if giu {
            c.pulsanti_giu.insert(b);
        } else if !c.pulsanti_giu.remove(&b) {
            // rilascio di un pulsante mai mandato giù: non serve all'altra parte
            return true;
        }
        c.invia(json!({ "event": "button", "button": b, "down": giu }));
        true
    }

    /// Un tasto fisico: al canale con la presa della tastiera. Mod+Esc toglie
    /// le prese; il rilascio di un tasto premuto prima sul desktop resta al desktop.
    fn condivisione_tasto(&mut self, codice: Keycode, stato: KeyState) -> bool {
        // il codice xkb è evdev + 8
        let k = codice.raw().saturating_sub(8);
        let giu = stato == KeyState::Pressed;
        if self.condivisione.orfani_tasti.remove(&k) && !giu {
            return true;
        }
        if !self.condivisione.presa_tasti {
            return false;
        }
        if !giu && !self.condivisione.tasti_giu.contains(&k) {
            let locale = self.seat.get_keyboard().map(|kb| kb.pressed_keys().contains(&codice)).unwrap_or(false);
            if locale {
                return false;
            }
            return true;
        }
        // Mod+Esc: i tasti non arrivano a xkb, quindi il modificatore si
        // riconosce dai tasti mandati giù (Super 125/126, Alt 56/100)
        if giu && k == 1 {
            let m = &self.condivisione.tasti_giu;
            let mod_giu = match self.modificatore {
                crate::state::Modificatore::Super => m.contains(&125) || m.contains(&126),
                crate::state::Modificatore::Alt => m.contains(&56) || m.contains(&100),
            };
            if mod_giu {
                tracing::info!("mouse e tastiera rilasciati dalla condivisione");
                self.condivisione.rilascia("key");
                self.condivisione.orfani_tasti.insert(1);
                return true;
            }
        }
        let c = &mut self.condivisione;
        if giu {
            c.tasti_giu.insert(k);
        } else {
            c.tasti_giu.remove(&k);
        }
        c.invia(json!({ "event": "key", "code": k, "down": giu }));
        true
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

    /// Mouse e tastiera condivisi contano come attività, come quelli fisici:
    /// azzerano l'inattività e risvegliano i monitor a riposo.
    fn attivita_condivisa(&mut self) {
        self.idle.notify_activity(&self.seat);
        self.attivita();
    }

    fn punto(&self) -> Option<Point<f64, Logical>> {
        self.seat.get_pointer().map(|p| p.current_location())
    }
}

/// Esegue un comando "share-*"; None se non è uno di loro.
pub fn esegui(st: &mut CoreWm, cmd: &str, r: &Value) -> Option<Value> {
    let errore = |e: &str| json!({ "ok": false, "error": e });
    let n = |k: &str| r[k].as_f64();
    // da bloccati nessuna presa nuova: mouse e tastiera fisici restano allo sblocco
    let prende = matches!(cmd, "share-grab" | "share-keys") && r["on"].as_bool().unwrap_or(true);
    if prende && st.blocco.is_some() {
        return Some(errore("session locked"));
    }
    Some(match cmd {
        "share-cursor" => match st.punto() {
            Some(p) => json!({
                "ok": true, "x": p.x, "y": p.y,
                "grabbed": st.condivisione.presa, "keys": st.condivisione.presa_tasti,
            }),
            None => errore("no pointer"),
        },
        "share-warp" => match (n("x"), n("y")) {
            (Some(x), Some(y)) => {
                let p = st.dentro_le_uscite(Point::from((x, y)));
                st.attivita_condivisa();
                st.movimento(p, ms());
                json!({ "ok": true, "x": p.x, "y": p.y })
            }
            _ => errore("x and y needed"),
        },
        "share-motion" => match (n("dx"), n("dy")) {
            (Some(dx), Some(dy)) => {
                if st.punto().is_none() {
                    return Some(errore("no pointer"));
                }
                st.attivita_condivisa();
                // come il mouse fisico: blocco, confine e moto relativo compresi
                let t = ms();
                st.moto_relativo((dx, dy).into(), (dx, dy).into(), t as u64 * 1000, t);
                // dov'è davvero: fermo, se un gioco lo tiene bloccato
                let p = st.punto().unwrap_or_default();
                json!({ "ok": true, "x": p.x, "y": p.y })
            }
            _ => errore("dx and dy needed"),
        },
        "share-button" => match r["button"].as_u64() {
            Some(b) => {
                let stato = if r["down"].as_bool().unwrap_or(true) { ButtonState::Pressed } else { ButtonState::Released };
                st.attivita_condivisa();
                st.pulsante(b as u32, stato, ms());
                json!({ "ok": true })
            }
            None => errore("button needed"),
        },
        "share-axis" => {
            let (dx, dy) = (r["dx"].as_f64().unwrap_or(0.0), r["dy"].as_f64().unwrap_or(0.0));
            let Some(p) = st.seat.get_pointer() else { return Some(errore("no pointer")) };
            st.attivita_condivisa();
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
        "share-key" => match r["code"].as_u64() {
            Some(c) if (1..=247).contains(&c) => {
                let stato = if r["down"].as_bool().unwrap_or(true) { KeyState::Pressed } else { KeyState::Released };
                st.attivita_condivisa();
                st.tasto_fisico(Keycode::new(c as u32 + 8), stato, ms());
                json!({ "ok": true })
            }
            _ => errore("code 1..247 needed"),
        },
        "share-keys" => {
            let on = r["on"].as_bool().unwrap_or(true);
            if on && st.condivisione.flusso.is_none() {
                return Some(errore("open a share-stream first"));
            }
            if on {
                st.condivisione.presa_tasti = true;
            } else {
                st.condivisione.fine_tasti();
                st.condivisione_riprova();
            }
            json!({ "ok": true, "keys": on })
        }
        "share-grab" => {
            let on = r["on"].as_bool().unwrap_or(true);
            if on && st.condivisione.flusso.is_none() {
                return Some(errore("open a share-stream first"));
            }
            if on {
                st.condivisione.presa = true;
            } else {
                st.condivisione.fine_mouse();
                st.condivisione_riprova();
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

    // a presa finita l'altra parte riceve il rilascio di quanto era giù, e
    // il rilascio fisico che arriva dopo non tocca le app
    #[test]
    fn rilascio_senza_tasti_bloccati() {
        let (a, b) = UnixStream::pair().unwrap();
        a.set_nonblocking(true).unwrap();
        let mut c = Condivisione::default();
        c.nuovo_flusso(a);
        c.presa_tasti = true;
        assert!(c.rilascia("lock"));
        c.presa = true;
        c.presa_tasti = true;
        c.tasti_giu.insert(125);
        c.pulsanti_giu.insert(272);
        assert!(c.rilascia("key"));
        assert!(!c.presa && !c.presa_tasti && c.tasti_giu.is_empty() && c.pulsanti_giu.is_empty());
        assert!(c.orfani_tasti.contains(&125) && c.orfani_pulsanti.contains(&272));
        drop(c);
        let righe: Vec<Value> = BufReader::new(b)
            .lines()
            .map(|r| serde_json::from_str(&r.unwrap()).unwrap())
            .collect();
        assert_eq!(righe.len(), 4);
        assert_eq!(righe[0]["reason"], "lock");
        assert_eq!(righe[1], json!({ "event": "button", "button": 272, "down": false }));
        assert_eq!(righe[2], json!({ "event": "key", "code": 125, "down": false }));
        assert_eq!(righe[3]["reason"], "key");
    }
}
