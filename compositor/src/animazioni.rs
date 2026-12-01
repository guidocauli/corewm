// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Animazioni di base delle finestre: comparsa (dissolvenza e leggera
// salita), scomparsa (dissolvenza, poi la richiesta di chiusura all'app) e
// spostamento (le tessere scivolano verso il nuovo posto). La durata viene da
// corewm.toml (animazioni = "spente" | "veloci" | "normali" | "lente" | ms).

use std::time::{Duration, Instant};

use smithay::{desktop::Window, utils::IsAlive};

use crate::{layout::Rett, state::CoreWm};

/// Durate predefinite in millisecondi.
pub const VELOCI: u32 = 110;
pub const NORMALI: u32 = 180;
pub const LENTE: u32 = 320;

/// Valore di corewm.toml: nome o millisecondi (0 = spente).
pub fn durata_da_config(v: &serde_json::Value) -> u32 {
    match v {
        serde_json::Value::Number(n) => n.as_u64().unwrap_or(NORMALI as u64).min(2000) as u32,
        serde_json::Value::String(s) => match s.trim() {
            "spente" | "off" | "no" | "0" => 0,
            "veloci" | "fast" => VELOCI,
            "lente" | "slow" => LENTE,
            "normali" | "normal" | "" => NORMALI,
            t => t.parse::<u32>().map(|n| n.min(2000)).unwrap_or(NORMALI),
        },
        _ => NORMALI,
    }
}

/// Avanzamento 0…1 di un'animazione iniziata in `da`, con uscita morbida.
pub fn avanzamento(da: Instant, durata_ms: u32) -> f64 {
    if durata_ms == 0 {
        return 1.0;
    }
    let t = (da.elapsed().as_secs_f64() * 1000.0 / durata_ms as f64).clamp(0.0, 1.0);
    // ease-out cubica
    1.0 - (1.0 - t).powi(3)
}

/// Rettangolo a metà strada.
pub fn interpola(a: Rett, b: Rett, p: f64) -> Rett {
    let l = |x: i32, y: i32| (x as f64 + (y - x) as f64 * p).round() as i32;
    Rett::new(l(a.x, b.x), l(a.y, b.y), l(a.w, b.w), l(a.h, b.h))
}

/// Stato dell'animazione di una finestra.
#[derive(Clone, Copy, Debug, Default)]
pub struct Moto {
    /// Spostamento in corso: da dove (posizione visibile allora) e quando.
    pub da: Option<(Rett, Instant)>,
    /// Comparsa in corso.
    pub comparsa: Option<Instant>,
    /// Scomparsa in corso (chiusura chiesta da Core:WM).
    pub scomparsa: Option<Instant>,
}

/// Come disegnare una finestra in questo istante.
#[derive(Clone, Copy, Debug)]
pub struct Aspetto {
    /// Spostamento da applicare alla posizione finale (pixel logici).
    pub dx: i32,
    pub dy: i32,
    /// Opacità 0…1.
    pub alfa: f32,
}

impl Moto {
    pub fn aspetto(&self, finale: Rett, durata: u32) -> Aspetto {
        let mut a = Aspetto { dx: 0, dy: 0, alfa: 1.0 };
        if durata == 0 {
            return a;
        }
        if let Some((da, t)) = self.da {
            let p = avanzamento(t, durata);
            if p < 1.0 {
                let r = interpola(da, finale, p);
                a.dx = r.x - finale.x;
                a.dy = r.y - finale.y;
            }
        }
        if let Some(t) = self.comparsa {
            let p = avanzamento(t, durata);
            a.alfa *= p as f32;
            a.dy += ((1.0 - p) * 18.0).round() as i32;
        }
        if let Some(t) = self.scomparsa {
            let p = avanzamento(t, durata);
            a.alfa *= (1.0 - p) as f32;
            a.dy += (p * 12.0).round() as i32;
        }
        a
    }

    /// Solo lo spostamento (senza la salita di comparsa e scomparsa): la
    /// posizione da cui ripartire se la disposizione cambia ancora.
    pub fn posizione(&self, finale: Rett, durata: u32) -> Rett {
        match self.da {
            Some((da, t)) if durata > 0 => {
                let p = avanzamento(t, durata);
                if p < 1.0 {
                    let r = interpola(da, finale, p);
                    Rett::new(r.x, r.y, finale.w, finale.h)
                } else {
                    finale
                }
            }
            _ => finale,
        }
    }

    /// Ancora qualcosa da disegnare?
    pub fn in_corso(&self, durata: u32) -> bool {
        let vivo = |t: Instant| t.elapsed() < Duration::from_millis(durata as u64);
        durata > 0 && (self.da.map(|(_, t)| vivo(t)).unwrap_or(false) || self.comparsa.map(vivo).unwrap_or(false) || self.scomparsa.is_some())
    }
}

impl CoreWm {
    /// Rettangolo visibile ora (con l'animazione di spostamento).
    pub fn tessera_visibile(&self, i: usize) -> Rett {
        let f = &self.finestre[i];
        f.moto.posizione(f.tessera, self.anim_ms)
    }

    /// Chiusura con dissolvenza: la richiesta arriva all'app alla fine.
    pub fn chiudi_animata(&mut self, w: &Window) {
        let durata = self.anim_ms;
        let Some(f) = self.finestra_mut(w) else { return };
        if durata == 0 || f.schermo_intero {
            if let Some(t) = w.toplevel() {
                t.send_close();
            }
            return;
        }
        if f.moto.scomparsa.is_none() {
            f.moto.scomparsa = Some(Instant::now());
            self.chiusure.push((w.clone(), Instant::now(), false));
        }
    }

    /// A ogni giro del ciclo: chiusure da inviare e finestre che non si sono
    /// chiuse (un'app che chiede di salvare torna visibile).
    pub fn passo_animazioni(&mut self) {
        // vista delle finestre: via quelle chiuse nel frattempo
        if let Some(e) = self.esposizione.as_mut() {
            let vive: Vec<u64> = self.finestre.iter().map(|f| f.id).collect();
            if e.ordine.iter().any(|id| !vive.contains(id)) {
                let scelta = e.ordine.get(e.scelta).copied();
                e.ordine.retain(|id| vive.contains(id));
                e.scelta = scelta.and_then(|s| e.ordine.iter().position(|&x| x == s)).unwrap_or(0).min(e.ordine.len().saturating_sub(1));
            }
            if e.ordine.is_empty() {
                self.esposizione = None;
            }
        }
        if self.chiusure.is_empty() {
            return;
        }
        let durata = Duration::from_millis(self.anim_ms as u64);
        let mut tenute = Vec::new();
        for (w, t, inviata) in std::mem::take(&mut self.chiusure) {
            if !w.alive() || self.indice(&w).is_none() {
                continue;
            }
            let passato = t.elapsed();
            if !inviata && passato >= durata {
                if let Some(tl) = w.toplevel() {
                    tl.send_close();
                }
                tenute.push((w, t, true));
            } else if inviata && passato >= durata + Duration::from_millis(600) {
                // ancora viva: l'app ha rifiutato o chiede conferma
                if let Some(f) = self.finestra_mut(&w) {
                    f.moto.scomparsa = None;
                    f.moto.comparsa = Some(Instant::now());
                }
            } else {
                tenute.push((w, t, inviata));
            }
        }
        self.chiusure = tenute;
    }

    /// Ci sono animazioni in corso (servono fotogrammi anche senza danni).
    pub fn animazioni_in_corso(&self) -> bool {
        self.finestre.iter().any(|f| f.moto.in_corso(self.anim_ms))
    }
}

#[cfg(test)]
mod test {
    use super::*;

    #[test]
    fn durate() {
        use serde_json::json;
        assert_eq!(durata_da_config(&json!("spente")), 0);
        assert_eq!(durata_da_config(&json!("lente")), LENTE);
        assert_eq!(durata_da_config(&json!(250)), 250);
        assert_eq!(durata_da_config(&json!("x")), NORMALI);
    }

    #[test]
    fn interpolazione() {
        let a = Rett::new(0, 0, 100, 100);
        let b = Rett::new(100, 50, 100, 100);
        assert_eq!(interpola(a, b, 0.5), Rett::new(50, 25, 100, 100));
        assert_eq!(avanzamento(Instant::now() - Duration::from_secs(1), 100), 1.0);
        assert_eq!(avanzamento(Instant::now(), 0), 1.0);
    }
}
