// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Esposizione (Super+Tab): le finestre dello spazio attivo in piccolo, in
// una griglia, come Aero/Exposé. Tab scorre in ordine; le frecce si muovono
// per righe e colonne (su e giù cambiano riga, alla miniatura più vicina);
// Home e Fine vanno alla prima e all'ultima; mouse o clic scelgono, Invio
// o clic attivano, Esc chiude; S ordina per applicazione (le finestre della
// stessa app vicine). Le azioni di fuoco e di spostamento (anche dai gesti
// di Core:handy) si muovono nella griglia, «maximize» ed «expose-select»
// attivano la scelta, «expose-close» chiude. Le miniature sono le superfici vere, ridotte al momento del
// disegno: si aggiornano mentre le app lavorano.

use std::time::Instant;

use crate::{layout::Rett, state::CoreWm};

pub struct Esposizione {
    /// Monitor su cui si mostra.
    pub uscita: String,
    /// Finestre, nell'ordine della griglia.
    pub ordine: Vec<u64>,
    pub scelta: usize,
    pub per_app: bool,
    pub inizio: Instant,
    /// Barre delle miniature (cache per finestra).
    pub barre: std::collections::HashMap<u64, (crate::decor::Aspetto, smithay::backend::renderer::element::memory::MemoryRenderBuffer)>,
    /// Cornici delle miniature (4 lati per finestra) e velo di fondo.
    pub cornici: std::collections::HashMap<u64, [smithay::backend::renderer::element::solid::SolidColorBuffer; 4]>,
    pub velo: smithay::backend::renderer::element::solid::SolidColorBuffer,
    /// Suggerimento in alto (cache).
    pub aiuto: Option<((String, u32), smithay::backend::renderer::element::memory::MemoryRenderBuffer, (i32, i32))>,
    /// In chiusura: le miniature tornano al posto delle finestre (da `inizio`).
    pub chiude: bool,
}

impl Esposizione {
    /// Avanzamento dell'apertura 0…1 (in chiusura va da 1 a 0).
    pub fn avanzamento(&self, durata: u32) -> f64 {
        let p = crate::animazioni::avanzamento(self.inizio, durata);
        if self.chiude {
            1.0 - p
        } else {
            p
        }
    }
}

/// Una cella della griglia: la miniatura (rettangolo della finestra ridotta,
/// barra compresa) e la riduzione.
#[derive(Clone, Copy, Debug)]
pub struct Cella {
    pub id: u64,
    pub miniatura: Rett,
    pub fattore: f64,
}

/// Altezza della barra sopra ogni miniatura e spazio per il suggerimento.
pub const BARRA_MINI: i32 = 24;
pub const ALTO: i32 = 44;

/// Disposizione in griglia: sceglie il numero di colonne che rende le
/// miniature più grandi. `misure`: (larghezza, altezza) di ogni finestra.
pub fn griglia(area: Rett, misure: &[(i32, i32)], fessura: i32) -> Vec<(Rett, f64)> {
    let n = misure.len();
    if n == 0 {
        return Vec::new();
    }
    let mut migliore: Option<(f64, usize)> = None;
    for colonne in 1..=n {
        let righe = n.div_ceil(colonne);
        let cw = (area.w - fessura * (colonne as i32 - 1)) as f64 / colonne as f64;
        let ch = (area.h - fessura * (righe as i32 - 1)) as f64 / righe as f64;
        if cw < 40.0 || ch < BARRA_MINI as f64 + 30.0 {
            continue;
        }
        // superficie media occupata dalle miniature
        let somma: f64 = misure
            .iter()
            .map(|&(w, h)| {
                let k = (cw / w.max(1) as f64).min((ch - BARRA_MINI as f64) / h.max(1) as f64).min(1.0);
                k * k * (w as f64) * (h as f64)
            })
            .sum();
        if migliore.map(|(s, _)| somma > s).unwrap_or(true) {
            migliore = Some((somma, colonne));
        }
    }
    let colonne = migliore.map(|(_, c)| c).unwrap_or(1);
    let righe = n.div_ceil(colonne);
    let cw = (area.w - fessura * (colonne as i32 - 1)) / colonne as i32;
    let ch = (area.h - fessura * (righe as i32 - 1)) / righe as i32;
    let mut out = Vec::with_capacity(n);
    for (k, &(w, h)) in misure.iter().enumerate() {
        let (c, r) = ((k % colonne) as i32, (k / colonne) as i32);
        // l'ultima riga, se incompleta, si centra
        let in_riga = if r as usize == righe - 1 { n - (righe - 1) * colonne } else { colonne };
        let scarto = (colonne - in_riga) as i32 * (cw + fessura) / 2;
        let cx = area.x + scarto + c * (cw + fessura);
        let cy = area.y + r * (ch + fessura);
        let k = (cw as f64 / w.max(1) as f64).min((ch - BARRA_MINI) as f64 / h.max(1) as f64).min(1.0);
        let (mw, mh) = ((w as f64 * k).round() as i32, (h as f64 * k).round() as i32 + BARRA_MINI);
        out.push((Rett::new(cx + (cw - mw) / 2, cy + (ch - mh) / 2, mw.max(1), mh.max(1)), k));
    }
    out
}

impl CoreWm {
    /// Super+Tab: apre la vista, o passa alla finestra successiva se è aperta.
    pub fn alterna_esposizione(&mut self) {
        if self.esposizione.is_some() {
            self.esposizione_passo(1);
            return;
        }
        // non sopra lo schermo di blocco
        if self.blocco.is_some() {
            return;
        }
        let Some(o) = self.uscita() else { return };
        let Some(n) = self.spazi_attivi.get(&o.name()).copied() else { return };
        let attiva = self.attiva().and_then(|w| self.finestra(&w).map(|f| f.id));
        let ordine: Vec<u64> = self.finestre.iter().filter(|f| f.spazio == n && f.verificata).map(|f| f.id).collect();
        if ordine.is_empty() {
            return;
        }
        let scelta = attiva.and_then(|a| ordine.iter().position(|&x| x == a)).unwrap_or(0);
        self.esposizione = Some(Esposizione {
            uscita: o.name(),
            ordine,
            scelta,
            per_app: self.esposizione_per_app,
            inizio: Instant::now(),
            barre: Default::default(),
            cornici: Default::default(),
            velo: Default::default(),
            aiuto: None,
            chiude: false,
        });
        self.esposizione_uscente = None;
        if self.esposizione_per_app {
            self.esposizione_ordina();
        }
    }

    fn esposizione_ordina(&mut self) {
        let chiave = |st: &CoreWm, id: u64| {
            let f = st.finestre.iter().find(|f| f.id == id);
            let (titolo, app) = f.map(|f| CoreWm::titolo(&f.window)).unwrap_or_default();
            (app.to_lowercase(), titolo.to_lowercase(), id)
        };
        let Some(e) = self.esposizione.as_ref() else { return };
        let scelta = e.ordine.get(e.scelta).copied();
        let mut ordine = e.ordine.clone();
        if e.per_app {
            ordine.sort_by_key(|&id| chiave(self, id));
        } else {
            // ordine di apertura
            ordine.sort_by_key(|&id| self.finestre.iter().position(|f| f.id == id).unwrap_or(usize::MAX));
        }
        if let Some(e) = self.esposizione.as_mut() {
            e.scelta = scelta.and_then(|s| ordine.iter().position(|&x| x == s)).unwrap_or(0);
            e.ordine = ordine;
        }
    }

    pub fn esposizione_passo(&mut self, passo: isize) {
        if let Some(e) = self.esposizione.as_mut() {
            let n = e.ordine.len() as isize;
            if n > 0 {
                e.scelta = ((e.scelta as isize + passo).rem_euclid(n)) as usize;
            }
        }
    }

    /// Frecce: la miniatura vicina nella direzione (dx, dy) della griglia.
    pub fn esposizione_direzione(&mut self, dx: isize, dy: isize) {
        let celle = self.esposizione_celle();
        let Some(e) = self.esposizione.as_mut() else { return };
        // i centri nell'ordine della vista
        let centri: Vec<(f64, f64)> = e
            .ordine
            .iter()
            .map(|id| {
                celle
                    .iter()
                    .find(|c| c.id == *id)
                    .map(|c| (c.miniatura.x as f64 + c.miniatura.w as f64 / 2.0, c.miniatura.y as f64 + c.miniatura.h as f64 / 2.0))
                    .unwrap_or((0.0, 0.0))
            })
            .collect();
        if !centri.is_empty() {
            e.scelta = vicina(&centri, e.scelta.min(centri.len() - 1), dx, dy);
        }
    }

    /// Home e Fine: la prima o l'ultima miniatura.
    pub fn esposizione_estremo(&mut self, ultima: bool) {
        if let Some(e) = self.esposizione.as_mut() {
            e.scelta = if ultima { e.ordine.len().saturating_sub(1) } else { 0 };
        }
    }

    /// S: ordine per applicazione sì/no (ricordato per la volta successiva).
    pub fn esposizione_commuta_ordine(&mut self) {
        if let Some(e) = self.esposizione.as_mut() {
            e.per_app = !e.per_app;
            self.esposizione_per_app = e.per_app;
        }
        self.esposizione_ordina();
    }

    /// Chiude la vista; con `scegli` attiva la finestra scelta.
    pub fn chiudi_esposizione(&mut self, scegli: bool) {
        let Some(mut e) = self.esposizione.take() else { return };
        let id = e.ordine.get(e.scelta).copied();
        // le miniature tornano al loro posto (l'input è già delle finestre)
        if self.anim_ms > 0 && self.blocco.is_none() {
            // chiusa a metà apertura: riparte da dove era arrivata
            let q = e.avanzamento(self.anim_ms);
            let t = 1.0 - q.clamp(0.0, 1.0).cbrt();
            let gia = std::time::Duration::from_secs_f64(self.anim_ms as f64 / 1000.0 * t);
            e.inizio = Instant::now().checked_sub(gia).unwrap_or_else(Instant::now);
            e.chiude = true;
            self.esposizione_uscente = Some(e);
        }
        if !scegli {
            return;
        }
        let Some(id) = id else { return };
        let w = self.finestre.iter().find(|f| f.id == id).map(|f| f.window.clone());
        if let Some(w) = w {
            self.dai_fuoco(Some(w));
        }
    }

    /// Le celle della vista, in coordinate globali.
    pub fn esposizione_celle(&self) -> Vec<Cella> {
        match self.esposizione.as_ref() {
            Some(e) => self.celle_di(e),
            None => Vec::new(),
        }
    }

    /// Le celle di una vista (aperta o in chiusura).
    pub fn celle_di(&self, e: &Esposizione) -> Vec<Cella> {
        let Some(o) = self.space.outputs().find(|o| o.name() == e.uscita).cloned() else { return Vec::new() };
        let a = self.area_di(&o);
        let margine = 36;
        let area = Rett::new(a.x + margine, a.y + ALTO, a.w - 2 * margine, a.h - ALTO - margine);
        let finestre: Vec<(u64, (i32, i32))> = e
            .ordine
            .iter()
            .filter_map(|&id| {
                let f = self.finestre.iter().find(|f| f.id == id)?;
                let g = f.window.geometry();
                Some((id, (g.size.w.max(1), g.size.h.max(1))))
            })
            .collect();
        let misure: Vec<(i32, i32)> = finestre.iter().map(|x| x.1).collect();
        griglia(area, &misure, 28)
            .into_iter()
            .zip(finestre)
            .map(|((r, k), (id, _))| Cella { id, miniatura: r, fattore: k })
            .collect()
    }

    /// La finestra sotto il puntatore nella vista.
    pub fn esposizione_sotto(&self, x: f64, y: f64) -> Option<usize> {
        let celle = self.esposizione_celle();
        let e = self.esposizione.as_ref()?;
        celle
            .iter()
            .find(|c| c.miniatura.contiene(x, y))
            .and_then(|c| e.ordine.iter().position(|&id| id == c.id))
    }
}

/// La miniatura vicina a `i` nella direzione (dx, dy). Le miniature della
/// stessa riga hanno lo stesso centro verticale (sono centrate nella loro
/// cella). Destra e sinistra: la successiva nella riga, o in ordine
/// (passando alla riga dopo); su e giù: la riga accanto, la miniatura con il
/// centro più vicino in orizzontale (anche nell'ultima riga, centrata); oltre
/// il bordo si resta dove si è.
pub fn vicina(centri: &[(f64, f64)], i: usize, dx: isize, dy: isize) -> usize {
    let n = centri.len();
    if n == 0 || i >= n {
        return 0;
    }
    let (cx, cy) = centri[i];
    let stessa_riga = |y: f64| (y - cy).abs() <= 4.0;
    if dy == 0 {
        // nella riga, poi in ordine (avanti e indietro, con il giro)
        let riga: Vec<usize> = (0..n).filter(|&k| stessa_riga(centri[k].1)).collect();
        let accanto = riga
            .iter()
            .copied()
            .filter(|&k| if dx > 0 { centri[k].0 > cx + 1.0 } else { centri[k].0 < cx - 1.0 })
            .min_by(|&a, &b| (centri[a].0 - cx).abs().total_cmp(&(centri[b].0 - cx).abs()));
        return accanto.unwrap_or(((i as isize + dx.signum()).rem_euclid(n as isize)) as usize);
    }
    // la riga accanto: quella con il centro verticale più vicino nella direzione
    let righe: Vec<usize> = (0..n)
        .filter(|&k| if dy > 0 { centri[k].1 > cy + 4.0 } else { centri[k].1 < cy - 4.0 })
        .collect();
    let Some(y_riga) = righe.iter().map(|&k| centri[k].1).min_by(|a, b| (a - cy).abs().total_cmp(&(b - cy).abs())) else {
        return i;
    };
    righe
        .into_iter()
        .filter(|&k| (centri[k].1 - y_riga).abs() <= 4.0)
        .min_by(|&a, &b| (centri[a].0 - cx).abs().total_cmp(&(centri[b].0 - cx).abs()))
        .unwrap_or(i)
}

#[cfg(test)]
mod test {
    use super::*;

    #[test]
    fn griglia_dentro_l_area() {
        let area = Rett::new(0, 0, 1600, 900);
        let misure = vec![(1600, 900); 5];
        let celle = griglia(area, &misure, 20);
        assert_eq!(celle.len(), 5);
        for (r, k) in &celle {
            assert!(r.x >= 0 && r.y >= 0 && r.x + r.w <= 1600 && r.y + r.h <= 900, "{r:?}");
            assert!(*k > 0.0 && *k <= 1.0);
        }
        // nessuna sovrapposizione
        for i in 0..celle.len() {
            for j in i + 1..celle.len() {
                let (a, b) = (celle[i].0, celle[j].0);
                assert!(a.x + a.w <= b.x || b.x + b.w <= a.x || a.y + a.h <= b.y || b.y + b.h <= a.y);
            }
        }
    }

    #[test]
    fn frecce_per_righe_e_colonne() {
        // 5 finestre: 3 nella prima riga, 2 centrate nella seconda
        let area = Rett::new(0, 0, 1500, 900);
        let celle = griglia(area, &vec![(1600, 900); 5], 20);
        let centri: Vec<(f64, f64)> =
            celle.iter().map(|(r, _)| (r.x as f64 + r.w as f64 / 2.0, r.y as f64 + r.h as f64 / 2.0)).collect();
        // prima riga 0 1 2, seconda 3 4 (sotto, fra 0-1 e 1-2)
        assert!((centri[0].1 - centri[2].1).abs() < 1.0 && centri[3].1 > centri[0].1 + 10.0, "{centri:?}");
        assert_eq!(vicina(&centri, 0, 1, 0), 1);
        assert_eq!(vicina(&centri, 2, 1, 0), 3); // fine riga: la successiva in ordine
        assert_eq!(vicina(&centri, 3, -1, 0), 2);
        assert_eq!(vicina(&centri, 4, 1, 0), 0); // l'ultima: si ricomincia
        assert_eq!(vicina(&centri, 0, 0, 1), 3); // giù: la più vicina sotto
        assert_eq!(vicina(&centri, 2, 0, 1), 4);
        assert_eq!(vicina(&centri, 4, 0, -1), vicina(&centri, 4, 0, -1).min(2));
        assert!([1, 2].contains(&vicina(&centri, 4, 0, -1)));
        assert_eq!(vicina(&centri, 1, 0, -1), 1); // oltre il bordo: resta
        assert_eq!(vicina(&centri, 3, 0, 1), 3);
    }

    #[test]
    fn una_finestra_piccola_non_si_ingrandisce() {
        let celle = griglia(Rett::new(0, 0, 1600, 900), &[(300, 200)], 20);
        assert_eq!(celle[0].1, 1.0);
    }
}
