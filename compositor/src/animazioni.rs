// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Animazioni di base delle finestre: comparsa (dal tasto della finestra
// nella barra, se la shell lo indica; se no dissolvenza e leggera salita),
// scomparsa (dissolvenza, poi la richiesta di chiusura all'app) e
// spostamento (le tessere scivolano verso il nuovo posto), riduzione nella
// barra (verso il tasto della finestra) e ripristino (dal tasto). La durata viene da
// corewm.toml (animations = "off" | "fast" | "normal" | "slow" | ms).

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
            "off" | "no" | "0" => 0,
            "fast" => VELOCI,
            "slow" => LENTE,
            "normal" | "" => NORMALI,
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
    /// Da dove compare: il tasto della finestra nella barra (coordinate globali).
    pub origine: Option<Rett>,
    /// La comparsa aspetta (al massimo ATTESA_ORIGINE) che la barra dica dov'è il
    /// tasto della finestra: intanto la finestra non si vede.
    pub attesa_origine: bool,
    /// Scomparsa in corso (chiusura chiesta da Core:WM).
    pub scomparsa: Option<Instant>,
    /// Riduzione nella barra in corso: la finestra rimpicciolisce verso il suo
    /// tasto (`verso`, coordinate globali) o, senza, svanisce scendendo.
    pub riduzione: Option<Instant>,
    pub verso: Option<Rett>,
    /// La riduzione aspetta (al massimo ATTESA_ORIGINE) che la barra dica dov'è
    /// il tasto: intanto la finestra resta ferma.
    pub attesa_verso: bool,
}

/// Quanto si aspetta il tasto della barra prima di comparire con la dissolvenza.
pub const ATTESA_ORIGINE: Duration = Duration::from_millis(120);

/// Come disegnare una finestra in questo istante.
#[derive(Clone, Copy, Debug)]
pub struct Aspetto {
    /// Comparsa dalla barra: la finestra intera, ridotta di `fattore` e con il
    /// centro in `centro` (pixel logici globali).
    pub zoom: Option<(f64, (f64, f64))>,
    /// Spostamento da applicare alla posizione finale (pixel logici).
    pub dx: i32,
    pub dy: i32,
    /// Differenza di misura rispetto a quella finale: chiudendo una tessera
    /// le vicine si allargano (o si allungano nella colonna) poco a poco.
    pub dw: i32,
    pub dh: i32,
    /// Opacità 0…1.
    pub alfa: f32,
}

impl Moto {
    pub fn aspetto(&self, finale: Rett, durata: u32) -> Aspetto {
        let mut a = Aspetto { zoom: None, dx: 0, dy: 0, dw: 0, dh: 0, alfa: 1.0 };
        if durata == 0 {
            return a;
        }
        if self.attesa_origine && self.comparsa.is_some() {
            a.alfa = 0.0;
            return a;
        }
        if let Some((da, t)) = self.da {
            let p = avanzamento(t, durata);
            if p < 1.0 {
                let r = interpola(da, finale, p);
                a.dx = r.x - finale.x;
                a.dy = r.y - finale.y;
                a.dw = r.w - finale.w;
                a.dh = r.h - finale.h;
            }
        }
        if let Some(t) = self.comparsa {
            let p = avanzamento(t, durata);
            match self.origine.filter(|o| o.w > 0 && o.h > 0 && finale.w > 0 && finale.h > 0) {
                Some(o) if p < 1.0 => {
                    // dal tasto: la finestra cresce fino al suo posto
                    let iniziale = (o.w as f64 / finale.w as f64).min(o.h as f64 / finale.h as f64).clamp(0.02, 1.0);
                    let fattore = iniziale + (1.0 - iniziale) * p;
                    let (cx0, cy0) = (o.x as f64 + o.w as f64 / 2.0, o.y as f64 + o.h as f64 / 2.0);
                    let (cx1, cy1) = (
                        (finale.x + a.dx) as f64 + finale.w as f64 / 2.0,
                        (finale.y + a.dy) as f64 + finale.h as f64 / 2.0,
                    );
                    a.zoom = Some((fattore, (cx0 + (cx1 - cx0) * p, cy0 + (cy1 - cy0) * p)));
                    a.alfa *= (0.35 + 0.65 * p) as f32;
                }
                Some(_) => {}
                None => {
                    a.alfa *= p as f32;
                    a.dy += ((1.0 - p) * 18.0).round() as i32;
                }
            }
        }
        if let Some(t) = self.riduzione.filter(|_| !self.attesa_verso) {
            let p = avanzamento(t, durata);
            match self.verso.filter(|o| o.w > 0 && o.h > 0 && finale.w > 0 && finale.h > 0) {
                Some(o) => {
                    // verso il tasto: la finestra si rimpicciolisce fin lì
                    let finale_f = (o.w as f64 / finale.w as f64).min(o.h as f64 / finale.h as f64).clamp(0.02, 1.0);
                    let fattore = 1.0 + (finale_f - 1.0) * p;
                    let (cx0, cy0) = (finale.x as f64 + finale.w as f64 / 2.0, finale.y as f64 + finale.h as f64 / 2.0);
                    let (cx1, cy1) = (o.x as f64 + o.w as f64 / 2.0, o.y as f64 + o.h as f64 / 2.0);
                    a.zoom = Some((fattore, (cx0 + (cx1 - cx0) * p, cy0 + (cy1 - cy0) * p)));
                    a.alfa *= (1.0 - 0.65 * p) as f32;
                }
                None => {
                    a.alfa *= (1.0 - p) as f32;
                    a.dy += (p * 18.0).round() as i32;
                }
            }
        }
        if let Some(t) = self.scomparsa {
            let p = avanzamento(t, durata);
            a.alfa *= (1.0 - p) as f32;
            a.dy += (p * 12.0).round() as i32;
        }
        a
    }

    /// Solo lo spostamento e la misura (senza la salita di comparsa e
    /// scomparsa): il rettangolo da cui ripartire se la disposizione cambia ancora.
    pub fn posizione(&self, finale: Rett, durata: u32) -> Rett {
        match self.da {
            Some((da, t)) if durata > 0 => {
                let p = avanzamento(t, durata);
                if p < 1.0 {
                    interpola(da, finale, p)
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
        durata > 0
            && (self.attesa_origine
                || self.da.map(|(_, t)| vivo(t)).unwrap_or(false)
                || self.comparsa.map(vivo).unwrap_or(false)
                || self.riduzione.is_some()
                || self.scomparsa.is_some())
    }
}

/// Per quanto una richiesta di chiusura vale ancora: un'app che chiede
/// conferma e si chiude entro questo tempo svanisce con l'istantanea presa
/// alla richiesta; dopo, sparisce e basta.
pub const SCADENZA_CHIUSURA: u64 = 120;

/// Il contenuto di una finestra al momento della richiesta di chiusura.
pub struct Istantanea {
    pub buf: smithay::backend::renderer::element::memory::MemoryRenderBuffer,
    /// misura in pixel fisici
    pub px: (i32, i32),
    /// misura logica della finestra (la geometria non si legge più dopo
    /// che la superficie è sparita)
    pub logica: (i32, i32),
    pub quando: Instant,
}

/// Una finestra chiusa che svanisce: istantanea del contenuto e barra.
pub struct Fantasma {
    pub contenuto: Istantanea,
    /// dove stava il contenuto (geometria della finestra, coordinate globali)
    pub dove: Rett,
    pub barra: Option<(smithay::backend::renderer::element::memory::MemoryRenderBuffer, (i32, i32))>,
    pub tessera: Rett,
    pub spazio: u32,
    pub inizio: Instant,
}

impl CoreWm {
    /// Rettangolo visibile ora (con l'animazione di spostamento).
    pub fn tessera_visibile(&self, i: usize) -> Rett {
        let f = &self.finestre[i];
        f.moto.posizione(f.tessera, self.anim_ms)
    }

    /// Chiusura: la richiesta arriva subito all'app e la finestra resta
    /// com'è, così un'app che chiede conferma (lavori non salvati) mostra la
    /// sua domanda sopra la finestra intera. Con le animazioni si prende
    /// un'istantanea del contenuto: se l'app si chiude davvero, è quella a
    /// svanire al suo posto (toplevel_destroyed → fantasma).
    pub fn chiudi_animata(&mut self, w: &Window) {
        let durata = self.anim_ms;
        let Some(f) = self.finestra_mut(w) else { return };
        if durata > 0 && !f.schermo_intero {
            f.chiusura = Some(Instant::now());
            let id = f.id;
            if !self.istantanee_da_fare.contains(&id) {
                self.istantanee_da_fare.push(id);
            }
            // l'istantanea si fa al prossimo disegno, prima dell'invio
            self.chiusure.push((w.clone(), Instant::now(), false));
            return;
        }
        if let Some(t) = w.toplevel() {
            t.send_close();
        }
    }

    /// La finestra chiusa dall'app dopo la richiesta: la sua istantanea
    /// (con la barra) svanisce dove stava la finestra.
    pub fn fantasma_da(&mut self, f: &crate::state::Finestra, loc: Option<smithay::utils::Point<i32, smithay::utils::Logical>>) {
        if self.anim_ms == 0 || f.schermo_intero || f.minimizzata || f.fuori_vista {
            self.istantanee.remove(&f.id);
            return;
        }
        let recente = f.chiusura.map(|t| t.elapsed() < Duration::from_secs(SCADENZA_CHIUSURA)).unwrap_or(false);
        let Some(ist) = self.istantanee.remove(&f.id).filter(|_| recente) else { return };
        let Some(loc) = loc else { return };
        let (lw, lh) = ist.logica;
        self.fantasmi.push(Fantasma {
            dove: Rett::new(loc.x, loc.y, lw.max(1), lh.max(1)),
            contenuto: ist,
            barra: f.deco.as_ref().filter(|_| f.ha_barra()).map(|(k, b)| (b.clone(), k.misura_px())),
            tessera: f.tessera,
            spazio: f.spazio,
            inizio: Instant::now(),
        });
    }

    /// Avanzamento della dissolvenza di un fantasma (0 → 1).
    pub fn avanzamento_fantasma(&self, f: &Fantasma) -> f64 {
        avanzamento(f.inizio, self.anim_ms)
    }

    /// Comincia la comparsa di una finestra nuova: se c'è la barra con le
    /// attività, aspetta un attimo che dica dov'è il tasto della finestra.
    pub fn inizia_comparsa(&mut self, w: &Window) {
        let barra = self.anim_ms > 0 && self.barra_attivita();
        if let Some(f) = self.finestra_mut(w) {
            f.moto.comparsa = Some(Instant::now());
            f.moto.origine = None;
            f.moto.attesa_origine = barra;
        }
    }

    /// Comincia la riduzione nella barra di una finestra visibile: resta in
    /// scena finché non è finita (vedi passo_animazioni).
    pub fn inizia_riduzione(&mut self, w: &Window) {
        let durata = self.anim_ms;
        let barra = durata > 0 && self.barra_attivita();
        let visibile = self.finestra(w).map(|f| self.visibile(f.spazio) && !f.fuori_vista && !f.schermo_intero && f.verificata).unwrap_or(false);
        if let Some(f) = self.finestra_mut(w) {
            if durata == 0 || !visibile {
                f.moto.riduzione = None;
                return;
            }
            f.moto.comparsa = None;
            f.moto.riduzione = Some(Instant::now());
            f.moto.verso = None;
            f.moto.attesa_verso = barra;
        }
        // scende verso la barra sopra alle altre finestre
        self.space.raise_element(w, false);
    }

    /// La barra della shell c'è (layer "corewm-barra" su un'uscita)?
    fn barra_attivita(&self) -> bool {
        self.uscite().iter().any(|o| {
            smithay::desktop::layer_map_for_output(o).layers().any(|l| l.namespace() == "corewm-barra")
        })
    }

    /// La barra dice dove sta il tasto di una finestra (app, uscita e
    /// rettangolo relativo alla barra): la finestra più recente di quell'app che
    /// sta comparendo parte da lì.
    pub fn origine_da_barra(&mut self, app: &str, uscita: &str, r: Rett) -> bool {
        let Some(o) = self.uscite().into_iter().find(|o| o.name() == uscita) else { return false };
        let base = {
            let mappa = smithay::desktop::layer_map_for_output(&o);
            let Some(l) = mappa.layers().find(|l| l.namespace() == "corewm-barra").cloned() else { return false };
            let Some(g) = mappa.layer_geometry(&l) else { return false };
            g.loc
        };
        let geo = self.space.output_geometry(&o).unwrap_or_default();
        let globale = Rett::new(geo.loc.x + base.x + r.x, geo.loc.y + base.y + r.y, r.w, r.h);
        let limite = ATTESA_ORIGINE + Duration::from_millis(400);
        let scelta = self
            .finestre
            .iter()
            .enumerate()
            .filter(|(_, f)| f.moto.origine.is_none() && f.moto.comparsa.map(|t| t.elapsed() < limite).unwrap_or(false))
            .filter(|(_, f)| CoreWm::titolo(&f.window).1 == app)
            .max_by_key(|(_, f)| f.moto.comparsa)
            .map(|(i, _)| i);
        let Some(i) = scelta else {
            // nessuna comparsa in attesa: forse una riduzione verso quel tasto
            let riducente = self
                .finestre
                .iter()
                .enumerate()
                .filter(|(_, f)| f.moto.attesa_verso && f.moto.riduzione.is_some())
                .filter(|(_, f)| CoreWm::titolo(&f.window).1 == app)
                .max_by_key(|(_, f)| f.moto.riduzione)
                .map(|(i, _)| i);
            let Some(i) = riducente else { return false };
            let f = &mut self.finestre[i];
            f.moto.verso = Some(globale);
            f.moto.attesa_verso = false;
            f.moto.riduzione = Some(Instant::now());
            return true;
        };
        let f = &mut self.finestre[i];
        // se la dissolvenza è già partita da un pezzo, il salto si vedrebbe
        if !f.moto.attesa_origine && f.moto.comparsa.map(|t| t.elapsed() > Duration::from_millis(40)).unwrap_or(true) {
            return false;
        }
        f.moto.origine = Some(globale);
        f.moto.attesa_origine = false;
        f.moto.comparsa = Some(Instant::now());
        true
    }

    /// A ogni giro del ciclo: chiusure da inviare e finestre che non si sono
    /// chiuse (un'app che chiede di salvare torna visibile).
    pub fn passo_animazioni(&mut self) {
        if std::mem::take(&mut self.ridisponi) {
            self.disponi();
        }
        // finestre uscite dalla vista scorrendo: a fine animazione escono di scena
        let ora = Instant::now();
        let finite: Vec<usize> = (0..self.finestre.len())
            .filter(|&i| self.finestre[i].uscente_fino.map(|t| t <= ora).unwrap_or(false))
            .collect();
        let scivolate: Vec<usize> = (0..self.finestre.len())
            .filter(|&i| self.finestre[i].scivola.as_ref().map(|(_, t, _)| *t <= ora).unwrap_or(false))
            .collect();
        if !finite.is_empty() || !scivolate.is_empty() {
            for i in finite {
                self.finestre[i].uscente_fino = None;
            }
            for i in scivolate {
                self.finestre[i].scivola = None;
            }
            self.disponi_senza_moto();
        }
        // riduzioni: dopo l'attesa del tasto si parte comunque; a fine
        // animazione la finestra esce di scena
        let durata_rid = Duration::from_millis(self.anim_ms as u64);
        let mut ridotte = false;
        for f in self.finestre.iter_mut() {
            if let Some(t) = f.moto.riduzione {
                if f.moto.attesa_verso {
                    if t.elapsed() >= ATTESA_ORIGINE {
                        f.moto.attesa_verso = false;
                        f.moto.riduzione = Some(Instant::now());
                    }
                } else if t.elapsed() >= durata_rid || !f.minimizzata {
                    f.moto.riduzione = None;
                    f.moto.verso = None;
                    ridotte = true;
                }
            }
        }
        if ridotte {
            self.disponi_senza_moto();
        }
        // comparse che hanno aspettato abbastanza il tasto della barra
        for f in self.finestre.iter_mut() {
            if f.moto.attesa_origine && f.moto.comparsa.map(|t| t.elapsed() >= ATTESA_ORIGINE).unwrap_or(true) {
                f.moto.attesa_origine = false;
                f.moto.comparsa = Some(Instant::now());
            }
        }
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
        // fantasmi finiti
        let durata = self.anim_ms;
        self.fantasmi.retain(|f| avanzamento(f.inizio, durata) < 1.0);
        // le istantanee di finestre che non si sono chiuse (hanno chiesto
        // conferma, o rifiutato) scadono
        let scadute: Vec<u64> = self
            .istantanee
            .iter()
            .filter(|(id, i)| i.quando.elapsed() > Duration::from_secs(SCADENZA_CHIUSURA) || !self.finestre.iter().any(|f| f.id == **id))
            .map(|(id, _)| *id)
            .collect();
        for id in scadute {
            self.istantanee.remove(&id);
        }
        if self.chiusure.is_empty() {
            return;
        }
        // la richiesta di chiusura parte dopo l'istantanea (fatta al disegno),
        // o comunque entro un attimo (niente disegni: monitor spento)
        let mut tenute = Vec::new();
        for (w, t, inviata) in std::mem::take(&mut self.chiusure) {
            if inviata || !w.alive() || self.indice(&w).is_none() {
                continue;
            }
            let id = self.finestra(&w).map(|f| f.id).unwrap_or(0);
            let pronta = !self.istantanee_da_fare.contains(&id);
            if pronta || t.elapsed() >= Duration::from_millis(100) {
                self.istantanee_da_fare.retain(|x| *x != id);
                if let Some(tl) = w.toplevel() {
                    tl.send_close();
                }
            } else {
                tenute.push((w, t, false));
            }
        }
        self.chiusure = tenute;
    }

    /// Ci sono animazioni in corso (servono fotogrammi anche senza danni).
    pub fn animazioni_in_corso(&self) -> bool {
        let vista = self.esposizione_uscente.is_some() || self.esposizione.as_ref().map(|e| e.avanzamento(self.anim_ms) < 1.0).unwrap_or(false);
        vista || !self.fantasmi.is_empty() || !self.chiusure.is_empty() || self.finestre.iter().any(|f| f.moto.in_corso(self.anim_ms))
    }
}

#[cfg(test)]
mod test {
    use super::*;

    #[test]
    fn durate() {
        use serde_json::json;
        assert_eq!(durata_da_config(&json!("off")), 0);
        assert_eq!(durata_da_config(&json!("slow")), LENTE);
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
