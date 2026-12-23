// Core:WM — ION — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//! Accessibilità ([accessibility] di corewm.toml, Impostazioni →
//! Accessibilità): lente (zoom attorno al puntatore), filtri colore,
//! dimensione del cursore, tasti permanenti, lenti e antirimbalzo, avviso
//! visivo (lampo dello schermo).
//!
//! La lente ingrandisce attorno al puntatore: il punto sotto il puntatore
//! resta fermo e tutto il resto si allontana. Il mouse continua a indicare
//! esattamente quello che c'è sotto, senza conversioni di coordinate, e
//! portando il puntatore verso un bordo si vede quel bordo.

use std::collections::{HashMap, HashSet};
use std::time::{Duration, Instant};

/// Un filtro colore, applicato all'immagine finale del monitor.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub enum Filtro {
    #[default]
    Nessuno,
    Grigi,
    Inverti,
    Protanopia,
    Deuteranopia,
    Tritanopia,
}

impl Filtro {
    pub fn da_nome(s: &str) -> Filtro {
        match s {
            "grayscale" => Filtro::Grigi,
            "invert" => Filtro::Inverti,
            "protanopia" => Filtro::Protanopia,
            "deuteranopia" => Filtro::Deuteranopia,
            "tritanopia" => Filtro::Tritanopia,
            _ => Filtro::Nessuno,
        }
    }

    /// Matrice 3×3 sul colore (per righe) e inversione prima della matrice.
    pub fn matrice(self) -> ([f32; 9], bool) {
        const I: [f32; 9] = [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0];
        match self {
            Filtro::Nessuno => (I, false),
            Filtro::Inverti => (I, true),
            // luminanza (Rec. 709)
            Filtro::Grigi => ([0.2126, 0.7152, 0.0722, 0.2126, 0.7152, 0.0722, 0.2126, 0.7152, 0.0722], false),
            Filtro::Protanopia => (daltonizza(&SIM_PROTANOPIA), false),
            Filtro::Deuteranopia => (daltonizza(&SIM_DEUTERANOPIA), false),
            Filtro::Tritanopia => (daltonizza(&SIM_TRITANOPIA), false),
        }
    }

    /// Applica il filtro a un pixel (CPU, per pixman).
    pub fn pixel(m: &[f32; 9], inverti: bool, r: u8, g: u8, b: u8) -> (u8, u8, u8) {
        let mut c = [r as f32 / 255.0, g as f32 / 255.0, b as f32 / 255.0];
        if inverti {
            c = [1.0 - c[0], 1.0 - c[1], 1.0 - c[2]];
        }
        let f = |i: usize| ((m[i * 3] * c[0] + m[i * 3 + 1] * c[1] + m[i * 3 + 2] * c[2]).clamp(0.0, 1.0) * 255.0).round() as u8;
        (f(0), f(1), f(2))
    }
}

// Simulazione delle discromatopsie (Machado, Oliveira, Fernandes 2009,
// gravità 1.0), per righe.
const SIM_PROTANOPIA: [f32; 9] = [0.152286, 1.052583, -0.204868, 0.114503, 0.786281, 0.099216, -0.003882, -0.048116, 1.051998];
const SIM_DEUTERANOPIA: [f32; 9] = [0.367322, 0.860646, -0.227968, 0.280085, 0.672501, 0.047413, -0.011820, 0.042940, 0.968881];
const SIM_TRITANOPIA: [f32; 9] = [1.255528, -0.076749, -0.178779, -0.078411, 0.930809, 0.147602, 0.004733, 0.691367, 0.303900];

/// Correzione (daltonizzazione): l'informazione di colore che la persona
/// non distingue si sposta sui canali che distingue.
/// M = I + E·(I − S), con E che porta l'errore del rosso su verde e blu.
fn daltonizza(s: &[f32; 9]) -> [f32; 9] {
    const E: [f32; 9] = [0.0, 0.0, 0.0, 0.7, 1.0, 0.0, 0.7, 0.0, 1.0];
    let mut d = [0f32; 9];
    for i in 0..3 {
        for j in 0..3 {
            d[i * 3 + j] = if i == j { 1.0 } else { 0.0 } - s[i * 3 + j];
        }
    }
    let mut m = [0f32; 9];
    for i in 0..3 {
        for j in 0..3 {
            let mut x = 0.0;
            for k in 0..3 {
                x += E[i * 3 + k] * d[k * 3 + j];
            }
            m[i * 3 + j] = if i == j { 1.0 } else { 0.0 } + x;
        }
    }
    m
}

/// Le impostazioni lette dalla configurazione.
#[derive(Clone, Debug, PartialEq)]
pub struct Accessibilita {
    pub lente: bool,
    pub passo_zoom: f64,
    pub filtro: Filtro,
    /// Lato logico del cursore di ION.
    pub cursore: f64,
    pub permanenti: bool,
    pub lenti_ms: u64,
    pub antirimbalzo_ms: u64,
    pub avviso_visivo: bool,
}

impl Default for Accessibilita {
    fn default() -> Self {
        Accessibilita {
            lente: true,
            passo_zoom: 0.25,
            filtro: Filtro::Nessuno,
            cursore: crate::cursori::LATO,
            permanenti: false,
            lenti_ms: 0,
            antirimbalzo_ms: 0,
            avviso_visivo: false,
        }
    }
}

impl Accessibilita {
    pub fn da_config(v: &serde_json::Value) -> Accessibilita {
        let d = Accessibilita::default();
        let testo = |k: &str| v[k].as_str().map(str::trim).filter(|s| !s.is_empty());
        let numero = |k: &str| testo(k).and_then(|s| s.parse::<f64>().ok());
        let vero = |k: &str| testo(k).map(|s| s == "true");
        Accessibilita {
            lente: vero("magnifier").unwrap_or(d.lente),
            passo_zoom: numero("zoom_step").map(|n| n.clamp(0.1, 1.0)).unwrap_or(d.passo_zoom),
            filtro: testo("color_filter").map(Filtro::da_nome).unwrap_or_default(),
            cursore: numero("cursor_size").map(|n| n.clamp(16.0, 128.0)).unwrap_or(d.cursore),
            permanenti: vero("sticky_keys").unwrap_or(false),
            lenti_ms: numero("slow_keys").map(|n| n.clamp(0.0, 2000.0) as u64).unwrap_or(0),
            antirimbalzo_ms: numero("bounce_keys").map(|n| n.clamp(0.0, 2000.0) as u64).unwrap_or(0),
            avviso_visivo: vero("visual_bell").unwrap_or(false),
        }
    }
}

/// Zoom massimo della lente.
pub const ZOOM_MAX: f64 = 16.0;

/// Il prossimo livello di zoom: si moltiplica per (1 + passo), o si divide.
pub fn zoom_successivo(z: f64, passo: f64, piu: bool) -> f64 {
    let f = 1.0 + passo;
    let n = if piu { z * f } else { z / f };
    // vicino a 1 si torna esattamente a 1 (niente ingrandimento)
    if n < 1.0 + passo / 4.0 {
        1.0
    } else {
        n.min(ZOOM_MAX)
    }
}

// --- tasti ------------------------------------------------------------------------------

/// Codici xkb (evdev + 8) dei modificatori.
pub fn modificatore(codice: u32) -> bool {
    matches!(codice, 50 | 62 | 37 | 105 | 64 | 108 | 133 | 134 | 92)
}

/// Super, sinistro o destro.
pub fn tasto_super(codice: u32) -> bool {
    matches!(codice, 133 | 134)
}

/// Cosa fare di un evento di tastiera.
#[derive(Debug, PartialEq, Eq)]
pub enum Esito {
    /// Passa così com'è.
    Passa,
    /// Si scarta.
    Scarta,
    /// Si scarta ora: un timer dirà se il tasto è stato tenuto abbastanza (tasti lenti).
    Attendi,
    /// Passa, poi si rilasciano i modificatori agganciati (tasti permanenti).
    PassaERilascia(Vec<u32>),
}

/// Stato dei tasti permanenti, lenti e antirimbalzo.
#[derive(Default, Debug)]
pub struct Tasti {
    /// Ultimo rilascio di ogni tasto (antirimbalzo).
    rilasci: HashMap<u32, Instant>,
    /// Tasti la cui pressione è stata scartata: si scarta anche il rilascio.
    scartati: HashSet<u32>,
    /// Tasti premuti in attesa del tempo dei tasti lenti, con il numero di attesa.
    in_attesa: HashMap<u32, u64>,
    attese: u64,
    /// Tasti lenti accettati (premuti abbastanza a lungo).
    accettati: HashSet<u32>,
    /// Modificatori agganciati (premuti e lasciati da soli) e bloccati (due volte).
    pub agganciati: Vec<u32>,
    pub bloccati: Vec<u32>,
    /// Un modificatore premuto: se si rilascia senza altri tasti in mezzo si aggancia.
    solo: Option<u32>,
    /// Tasti non modificatori premuti mentre i modificatori sono agganciati.
    con_agganciati: HashSet<u32>,
}

impl Tasti {
    /// Decide di un evento. `super_anello`: Super da solo apre l'anello, e
    /// non si aggancia.
    pub fn evento(&mut self, a: &Accessibilita, codice: u32, premuto: bool, ora: Instant, super_anello: bool) -> Esito {
        // antirimbalzo: lo stesso tasto ripremuto subito dopo il rilascio
        if a.antirimbalzo_ms > 0 {
            if premuto {
                if let Some(t) = self.rilasci.get(&codice) {
                    if ora.duration_since(*t) < Duration::from_millis(a.antirimbalzo_ms) {
                        self.scartati.insert(codice);
                        return Esito::Scarta;
                    }
                }
            } else {
                if self.scartati.remove(&codice) {
                    return Esito::Scarta;
                }
                self.rilasci.insert(codice, ora);
            }
        } else if !premuto && self.scartati.remove(&codice) {
            return Esito::Scarta;
        }
        // tasti lenti: la pressione vale solo dopo il tempo (i modificatori no:
        // si tengono già premuti per definizione)
        if a.lenti_ms > 0 && !modificatore(codice) {
            if premuto {
                self.attese += 1;
                self.in_attesa.insert(codice, self.attese);
                return Esito::Attendi;
            }
            if self.in_attesa.remove(&codice).is_some() {
                // rilasciato prima del tempo: niente
                return Esito::Scarta;
            }
            // un rilascio mai visto premere (tasto già giù quando i tasti lenti si
            // accendono) passa: scartato, il tasto resterebbe premuto per le app
            self.accettati.remove(&codice);
        }
        self.permanenti(a, codice, premuto, super_anello)
    }

    /// Il timer dei tasti lenti per `codice` (attesa numero `n`) è scaduto:
    /// vero se il tasto è ancora premuto, e allora la pressione vale.
    pub fn scaduto(&mut self, codice: u32, n: u64) -> bool {
        if self.in_attesa.get(&codice) == Some(&n) {
            self.in_attesa.remove(&codice);
            self.accettati.insert(codice);
            return true;
        }
        false
    }

    /// Numero dell'ultima attesa avviata (per il timer).
    pub fn ultima_attesa(&self) -> u64 {
        self.attese
    }

    /// Dopo una pressione accettata dai tasti lenti: tasti permanenti.
    pub fn dopo_lento(&mut self, a: &Accessibilita, codice: u32, super_anello: bool) -> Esito {
        self.permanenti(a, codice, true, super_anello)
    }

    fn permanenti(&mut self, a: &Accessibilita, codice: u32, premuto: bool, super_anello: bool) -> Esito {
        if !a.permanenti {
            return Esito::Passa;
        }
        let agganciabile = modificatore(codice) && !(super_anello && tasto_super(codice));
        if agganciabile {
            if premuto {
                // già agganciato: la seconda volta si blocca, la terza si libera
                if let Some(i) = self.agganciati.iter().position(|c| *c == codice) {
                    self.agganciati.remove(i);
                    self.bloccati.push(codice);
                    return Esito::Scarta;
                }
                if let Some(i) = self.bloccati.iter().position(|c| *c == codice) {
                    self.bloccati.remove(i);
                    // la pressione si scarta, il rilascio passa e libera il tasto
                    self.scartati.insert(u32::MAX);
                    self.solo = None;
                    return Esito::Scarta;
                }
                self.solo = Some(codice);
                return Esito::Passa;
            }
            if self.scartati.remove(&u32::MAX) {
                return Esito::Passa;
            }
            if self.solo == Some(codice) {
                // premuto e lasciato da solo: resta premuto (agganciato)
                self.solo = None;
                if !self.agganciati.contains(&codice) && !self.bloccati.contains(&codice) {
                    self.agganciati.push(codice);
                }
                return Esito::Scarta;
            }
            if self.agganciati.contains(&codice) || self.bloccati.contains(&codice) {
                return Esito::Scarta;
            }
            return Esito::Passa;
        }
        // un tasto normale
        self.solo = None;
        if premuto {
            if !self.agganciati.is_empty() {
                self.con_agganciati.insert(codice);
            }
            return Esito::Passa;
        }
        if self.con_agganciati.remove(&codice) && self.con_agganciati.is_empty() {
            let r = std::mem::take(&mut self.agganciati);
            return Esito::PassaERilascia(r);
        }
        Esito::Passa
    }

    /// Un pulsante del mouse: un modificatore tenuto (Ctrl+clic) non è «da
    /// solo» e non si aggancia; al rilascio del pulsante si liberano quelli
    /// agganciati, come dopo un tasto.
    pub fn pulsante(&mut self, premuto: bool) -> Vec<u32> {
        self.solo = None;
        if premuto || !self.con_agganciati.is_empty() {
            return Vec::new();
        }
        std::mem::take(&mut self.agganciati)
    }

    /// Tasti lenti cambiati: le attese in corso non valgono più (il timer
    /// premerebbe un tasto che nessuno rilascia).
    pub fn azzera_lenti(&mut self) {
        self.in_attesa.clear();
        self.accettati.clear();
    }

    /// Spenti i tasti permanenti: i modificatori ancora tenuti da rilasciare.
    pub fn da_rilasciare(&mut self) -> Vec<u32> {
        let mut v = std::mem::take(&mut self.agganciati);
        v.append(&mut self.bloccati);
        self.solo = None;
        self.con_agganciati.clear();
        v
    }
}

/// Durata del lampo dell'avviso visivo.
pub const LAMPO_MS: u64 = 220;
/// Pausa minima fra l'inizio di un lampo e il successivo.
pub const LAMPO_PAUSA_MS: u64 = 500;

/// Opacità del lampo, da 0.35 a 0 in LAMPO_MS (None: finito).
pub fn opacita_lampo(da: Instant, ora: Instant) -> Option<f32> {
    let t = ora.saturating_duration_since(da).as_millis() as f32 / LAMPO_MS as f32;
    if t >= 1.0 {
        None
    } else {
        Some(0.35 * (1.0 - t))
    }
}

// --- in ION ------------------------------------------------------------------------------

use smithay::backend::input::KeyState;
use smithay::input::keyboard::Keycode;

impl crate::state::CoreWm {
    /// Nuove impostazioni di accessibilità (dalla configurazione).
    pub fn applica_a11y(&mut self, nuove: Accessibilita) {
        if nuove == self.a11y {
            return;
        }
        let vecchie = std::mem::replace(&mut self.a11y, nuove);
        // spenti i tasti permanenti: si liberano i modificatori agganciati
        if vecchie.permanenti && !self.a11y.permanenti {
            for c in self.tasti_a11y.da_rilasciare() {
                self.tasto_inoltra(Keycode::new(c), KeyState::Released, 0);
            }
        }
        if vecchie.lenti_ms != self.a11y.lenti_ms {
            self.tasti_a11y.azzera_lenti();
        }
        if vecchie.cursore != self.a11y.cursore {
            self.cursori.clear();
        }
        if !self.a11y.lente {
            self.zoom = 1.0;
        }
        if vecchie.filtro != self.a11y.filtro {
            self.filtro_acceso = true;
        }
        crate::tty::ridisegna_tutto(self);
    }

    /// Il filtro colore in uso (Nessuno se spento con Mod+Alt+C).
    pub fn filtro_attivo(&self) -> Filtro {
        if self.filtro_acceso {
            self.a11y.filtro
        } else {
            Filtro::Nessuno
        }
    }

    /// Lente: +1 ingrandisce, -1 riduce, 0 torna a 1.
    pub fn cambia_zoom(&mut self, verso: i8) {
        if !self.a11y.lente && verso != 0 {
            return;
        }
        self.zoom = match verso {
            0 => 1.0,
            v => zoom_successivo(self.zoom, self.a11y.passo_zoom, v > 0),
        };
        crate::tty::ridisegna_tutto(self);
    }

    /// Imposta lo zoom (IPC), da 1 a ZOOM_MAX.
    pub fn imposta_zoom(&mut self, z: f64) {
        self.zoom = if self.a11y.lente { z.clamp(1.0, ZOOM_MAX) } else { 1.0 };
        crate::tty::ridisegna_tutto(self);
    }

    /// Mod+Alt+C: spegne e riaccende il filtro scelto.
    pub fn alterna_filtro(&mut self) {
        if self.a11y.filtro == Filtro::Nessuno {
            return;
        }
        self.filtro_acceso = !self.filtro_acceso;
        crate::tty::ridisegna_tutto(self);
    }

    /// Avviso visivo: un lampo dello schermo (campanello delle app, suoni di
    /// sistema). Senza avviso visivo attivo non fa niente.
    pub fn lampeggia(&mut self, sempre: bool) {
        if !self.a11y.avviso_visivo && !sempre {
            return;
        }
        // al più due lampi al secondo: di più, a schermo intero, è un rischio
        // per chi ha crisi fotosensibili (WCAG 2.3.1: non più di tre)
        let ora = Instant::now();
        if self.ultimo_lampo.is_some_and(|t| ora.duration_since(t) < Duration::from_millis(LAMPO_PAUSA_MS)) {
            return;
        }
        self.ultimo_lampo = Some(ora);
        self.lampo = Some(ora);
        crate::tty::ridisegna_tutto(self);
        // un ridisegno a fine lampo, per toglierlo
        let _ = self.ciclo.insert_source(
            smithay::reexports::calloop::timer::Timer::from_duration(Duration::from_millis(LAMPO_MS + 20)),
            |_, _, st| {
                st.lampo = None;
                crate::tty::ridisegna_tutto(st);
                smithay::reexports::calloop::timer::TimeoutAction::Drop
            },
        );
    }

    /// Un tasto (fisico o condiviso) passa prima dai tasti permanenti, lenti
    /// e antirimbalzo.
    pub(crate) fn tasto_fisico(&mut self, codice: Keycode, stato: KeyState, tempo: u32) {
        let a = self.a11y.clone();
        if !a.permanenti && a.lenti_ms == 0 && a.antirimbalzo_ms == 0 {
            return self.tasto_inoltra(codice, stato, tempo);
        }
        let super_anello = matches!(self.tasto_anello, Some(crate::tasti::Combinazione::Solo(_)));
        let c = codice.raw();
        match self.tasti_a11y.evento(&a, c, stato == KeyState::Pressed, Instant::now(), super_anello) {
            Esito::Passa => self.tasto_inoltra(codice, stato, tempo),
            Esito::Scarta => {}
            Esito::PassaERilascia(v) => {
                self.tasto_inoltra(codice, stato, tempo);
                for m in v {
                    self.tasto_inoltra(Keycode::new(m), KeyState::Released, tempo);
                }
            }
            Esito::Attendi => {
                let n = self.tasti_a11y.ultima_attesa();
                let ms = a.lenti_ms;
                let _ = self.ciclo.insert_source(
                    smithay::reexports::calloop::timer::Timer::from_duration(Duration::from_millis(ms)),
                    move |_, _, st| {
                        if st.tasti_a11y.scaduto(c, n) {
                            let a = st.a11y.clone();
                            let t = tempo.wrapping_add(ms as u32);
                            match st.tasti_a11y.dopo_lento(&a, c, super_anello) {
                                Esito::Scarta | Esito::Attendi => {}
                                _ => st.tasto_inoltra(Keycode::new(c), KeyState::Pressed, t),
                            }
                        }
                        smithay::reexports::calloop::timer::TimeoutAction::Drop
                    },
                );
            }
        }
    }
}

#[cfg(test)]
mod test {
    use super::*;

    #[test]
    fn filtri() {
        let (m, inv) = Filtro::Grigi.matrice();
        assert!(!inv);
        assert_eq!(Filtro::pixel(&m, false, 255, 255, 255), (255, 255, 255));
        let (g, _, _) = Filtro::pixel(&m, false, 255, 0, 0);
        assert_eq!(g, 54);
        let (m, inv) = Filtro::Inverti.matrice();
        assert_eq!(Filtro::pixel(&m, inv, 0, 10, 255), (255, 245, 0));
        // la daltonizzazione lascia invariati i grigi
        for f in [Filtro::Protanopia, Filtro::Deuteranopia, Filtro::Tritanopia] {
            let (m, _) = f.matrice();
            let (r, g, b) = Filtro::pixel(&m, false, 128, 128, 128);
            assert!((r as i32 - 128).abs() <= 2 && (g as i32 - 128).abs() <= 2 && (b as i32 - 128).abs() <= 2, "{f:?}");
        }
        assert_eq!(Filtro::da_nome("tritanopia"), Filtro::Tritanopia);
        assert_eq!(Filtro::da_nome("x"), Filtro::Nessuno);
    }

    #[test]
    fn config() {
        let a = Accessibilita::da_config(&serde_json::json!({"color_filter": "invert", "cursor_size": "48", "slow_keys": "300", "sticky_keys": "true", "magnifier": "false"}));
        assert_eq!(a.filtro, Filtro::Inverti);
        assert_eq!(a.cursore, 48.0);
        assert_eq!(a.lenti_ms, 300);
        assert!(a.permanenti && !a.lente);
        assert_eq!(Accessibilita::da_config(&serde_json::json!(null)), Accessibilita::default());
    }

    #[test]
    fn zoom() {
        assert_eq!(zoom_successivo(1.0, 0.25, true), 1.25);
        assert_eq!(zoom_successivo(1.25, 0.25, false), 1.0);
        assert_eq!(zoom_successivo(1.0, 0.25, false), 1.0);
        assert_eq!(zoom_successivo(15.0, 0.5, true), ZOOM_MAX);
    }

    #[test]
    fn antirimbalzo_e_lenti() {
        let a = Accessibilita { antirimbalzo_ms: 100, ..Default::default() };
        let mut t = Tasti::default();
        let o = Instant::now();
        assert_eq!(t.evento(&a, 38, true, o, true), Esito::Passa);
        assert_eq!(t.evento(&a, 38, false, o, true), Esito::Passa);
        assert_eq!(t.evento(&a, 38, true, o + Duration::from_millis(30), true), Esito::Scarta);
        assert_eq!(t.evento(&a, 38, false, o + Duration::from_millis(40), true), Esito::Scarta);
        assert_eq!(t.evento(&a, 38, true, o + Duration::from_millis(300), true), Esito::Passa);

        let a = Accessibilita { lenti_ms: 200, ..Default::default() };
        let mut t = Tasti::default();
        assert_eq!(t.evento(&a, 38, true, o, true), Esito::Attendi);
        let n = t.ultima_attesa();
        // rilasciato prima: niente
        assert_eq!(t.evento(&a, 38, false, o, true), Esito::Scarta);
        assert!(!t.scaduto(38, n));
        // tenuto: vale, e il rilascio passa
        assert_eq!(t.evento(&a, 38, true, o, true), Esito::Attendi);
        assert!(t.scaduto(38, t.ultima_attesa()));
        assert_eq!(t.evento(&a, 38, false, o, true), Esito::Passa);
        // già premuto quando i tasti lenti si accendono: il rilascio passa
        assert_eq!(t.evento(&a, 40, false, o, true), Esito::Passa);
        // spenti durante l'attesa: il timer non preme più nulla
        assert_eq!(t.evento(&a, 39, true, o, true), Esito::Attendi);
        t.azzera_lenti();
        assert!(!t.scaduto(39, t.ultima_attesa()));
        // i modificatori non aspettano
        assert_eq!(t.evento(&a, 50, true, o, true), Esito::Passa);
    }

    #[test]
    fn permanenti() {
        let a = Accessibilita { permanenti: true, ..Default::default() };
        let mut t = Tasti::default();
        let o = Instant::now();
        // Shift premuto e lasciato: agganciato
        assert_eq!(t.evento(&a, 50, true, o, true), Esito::Passa);
        assert_eq!(t.evento(&a, 50, false, o, true), Esito::Scarta);
        assert_eq!(t.agganciati, vec![50]);
        // il tasto dopo passa e poi si rilascia Shift
        assert_eq!(t.evento(&a, 38, true, o, true), Esito::Passa);
        assert_eq!(t.evento(&a, 38, false, o, true), Esito::PassaERilascia(vec![50]));
        assert!(t.agganciati.is_empty());
        // Ctrl due volte: bloccato fino alla terza
        t.evento(&a, 37, true, o, true);
        t.evento(&a, 37, false, o, true);
        assert_eq!(t.evento(&a, 37, true, o, true), Esito::Scarta);
        assert_eq!(t.evento(&a, 37, false, o, true), Esito::Scarta);
        assert_eq!(t.bloccati, vec![37]);
        assert_eq!(t.evento(&a, 38, true, o, true), Esito::Passa);
        assert_eq!(t.evento(&a, 38, false, o, true), Esito::Passa);
        assert_eq!(t.evento(&a, 37, true, o, true), Esito::Scarta);
        assert_eq!(t.evento(&a, 37, false, o, true), Esito::Passa);
        assert!(t.bloccati.is_empty());
        // combinazione normale (Shift tenuto + tasto): nessun aggancio
        t.evento(&a, 50, true, o, true);
        t.evento(&a, 38, true, o, true);
        t.evento(&a, 38, false, o, true);
        assert_eq!(t.evento(&a, 50, false, o, true), Esito::Passa);
        assert!(t.agganciati.is_empty());
        // Ctrl+clic: il modificatore non si aggancia
        t.evento(&a, 37, true, o, true);
        assert!(t.pulsante(true).is_empty());
        assert!(t.pulsante(false).is_empty());
        assert_eq!(t.evento(&a, 37, false, o, true), Esito::Passa);
        // Ctrl agganciato e poi un clic: dopo il clic si libera
        t.evento(&a, 37, true, o, true);
        t.evento(&a, 37, false, o, true);
        assert!(t.pulsante(true).is_empty());
        assert_eq!(t.pulsante(false), vec![37]);
        // Super con l'anello: non si aggancia
        assert_eq!(t.evento(&a, 133, true, o, true), Esito::Passa);
        assert_eq!(t.evento(&a, 133, false, o, true), Esito::Passa);
        // senza anello su Super: sì
        t.evento(&a, 133, true, o, false);
        assert_eq!(t.evento(&a, 133, false, o, false), Esito::Scarta);
    }
}
