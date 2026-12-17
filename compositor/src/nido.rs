// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Nido degli spazi di lavoro: i sette spazi come esagoni grandi a schermo
// intero, sopra tutto, con dentro le miniature delle loro finestre.
// - Tasto centrale tenuto premuto (fermo): si va verso uno spazio, o sopra
//   il suo esagono, e al rilascio si passa lì. Un clic breve resta dell'app
//   (incolla), e anche un trascinamento partito prima del tempo (scorrimento
//   automatico, pan nei programmi di grafica).
// - Super tenuto premuto da solo (premuto e rilasciato apre l'anello): come
//   il tasto centrale, e in più frecce e 1…7; al rilascio di Super si va
//   allo spazio scelto, Esc annulla.
// - Nel nido aperto, tasto destro tenuto su una miniatura: si prende quella
//   finestra; rilasciato sopra un altro esagono, la finestra va in quello
//   spazio e il nido resta aperto.
// Super+Shift+Tab (o corewmctl nest) lo apre da tastiera: clic, 1…7,
// frecce e Invio scelgono, Esc chiude.

use std::time::Instant;

use smithay::backend::renderer::element::{memory::MemoryRenderBuffer, solid::SolidColorBuffer};
use smithay::utils::{Logical, Point};

use crate::{layout::Rett, state::CoreWm};

/// Coordinate assiali degli spazi (esagoni con il lato piatto in alto), come
/// nella shell: 1 al centro, 2 sopra, poi in senso orario.
pub const POSIZIONI: [(i32, i32); 7] = [(0, 0), (0, -1), (1, -1), (1, 0), (0, 1), (-1, 1), (-1, 0)];

/// Distanza minima dal punto di partenza perché conti la direzione.
pub const SOGLIA_DIREZIONE: f64 = 36.0;
/// Quanto si tiene premuto il tasto centrale prima che si apra il nido.
pub const ATTESA_TASTO_MS: u64 = 450;
/// Quanto si tiene premuto Super da solo prima che si apra il nido.
pub const ATTESA_SUPER_MS: u64 = 450;
/// Spostato più di così prima del tempo, il tasto centrale torna all'app.
pub const SOGLIA_TRASCINA: f64 = 18.0;

pub struct Nido {
    pub uscita: String,
    /// Aperto tenendo premuto il tasto centrale (o Super): si sceglie al rilascio.
    pub tenuto: bool,
    /// Aperto tenendo premuto Super: si sceglie al rilascio di Super.
    pub da_tasto: bool,
    /// Dove stava il puntatore all'apertura.
    pub origine: Point<f64, Logical>,
    pub scelta: Option<u32>,
    pub inizio: Instant,
    /// La finestra che si sta portando in un altro spazio (trascinata col
    /// tasto centrale), con lo spazio da cui viene.
    pub portata: Option<(smithay::desktop::Window, u32)>,
    /// La finestra portata è stata presa col tasto destro (si lascia al suo
    /// rilascio, senza chiudere il nido).
    pub col_destro: bool,
    /// Nido stabile: tasto sinistro premuto qui (un clic sceglie al rilascio,
    /// trascinato oltre la soglia su una miniatura la porta).
    pub sinistro: Option<Point<f64, Logical>>,
    /// Dove sta il puntatore (per l'anteprima della finestra portata).
    pub puntatore: Point<f64, Logical>,
    /// Esagoni disegnati (fondo e contorno per stato), etichette, velo.
    pub esagoni: std::collections::HashMap<(u8, i32, u32), MemoryRenderBuffer>,
    pub etichette: std::collections::HashMap<u32, ((String, bool, u32), MemoryRenderBuffer, (i32, i32))>,
    pub aiuto: Option<((String, u32), MemoryRenderBuffer, (i32, i32))>,
    pub velo: SolidColorBuffer,
    /// Cornice dell'anteprima della finestra portata.
    pub cornice: Option<[SolidColorBuffer; 4]>,
}

/// Geometria del nido in un'area: centro e raggio degli esagoni.
#[derive(Clone, Copy, Debug)]
pub struct Geometria {
    pub cx: f64,
    pub cy: f64,
    pub raggio: f64,
}

const PASSO: f64 = 1.05;
const RADICE3: f64 = 1.732_050_8;

impl Geometria {
    pub fn in_area(a: Rett) -> Geometria {
        // larghezza del nido: 5 raggi (più lo spazio), altezza: 3·√3 raggi
        let r = (a.w as f64 / (5.0 * PASSO + 0.4)).min((a.h as f64 - 70.0) / (3.0 * RADICE3 * PASSO + 0.2));
        Geometria { cx: a.x as f64 + a.w as f64 / 2.0, cy: a.y as f64 + a.h as f64 / 2.0 + 18.0, raggio: r.max(40.0) }
    }

    /// Centro dell'esagono dello spazio n (1…7).
    pub fn centro(&self, n: u32) -> (f64, f64) {
        let (q, r) = POSIZIONI[(n.clamp(1, 7) - 1) as usize];
        let (q, r) = (q as f64, r as f64);
        (self.cx + PASSO * self.raggio * 1.5 * q, self.cy + PASSO * self.raggio * RADICE3 * (r + q / 2.0))
    }

    /// Lo spazio il cui esagono contiene il punto.
    pub fn sotto(&self, x: f64, y: f64) -> Option<u32> {
        (1..=7).find(|&n| {
            let (cx, cy) = self.centro(n);
            let (dx, dy) = ((x - cx).abs(), (y - cy).abs());
            dy <= RADICE3 / 2.0 * self.raggio && RADICE3 * dx + dy <= RADICE3 * self.raggio
        })
    }

    /// Il riquadro (in proporzione `rapporto` = larghezza/altezza) dentro
    /// l'esagono, dove stanno le miniature.
    pub fn interno(&self, n: u32, rapporto: f64) -> Rett {
        let (cx, cy) = self.centro(n);
        let mut w = self.raggio * 1.42;
        let mut h = w / rapporto.max(0.2);
        let max_h = self.raggio * RADICE3 * 0.62;
        if h > max_h {
            h = max_h;
            w = h * rapporto;
        }
        Rett::new((cx - w / 2.0).round() as i32, (cy - h / 2.0 + self.raggio * 0.08).round() as i32, w.round() as i32, h.round() as i32)
    }
}

/// Lo spazio esterno nella direzione (dx, dy) dal centro del nido.
pub fn direzione(dx: f64, dy: f64) -> u32 {
    let a = dy.atan2(dx).to_degrees();
    // angoli dei sei vicini attorno a 1
    let vicini = [(2, -90.0), (3, -30.0), (4, 30.0), (5, 90.0), (6, 150.0), (7, -150.0)];
    let mut migliore = (2, f64::MAX);
    for (n, ang) in vicini {
        let mut d = (a - ang).abs();
        if d > 180.0 {
            d = 360.0 - d;
        }
        if d < migliore.1 {
            migliore = (n, d);
        }
    }
    migliore.0
}

/// Il vicino di n nella direzione di una freccia (dx, dy) sul nido, se c'è.
pub fn vicino(n: u32, dx: i32, dy: i32) -> Option<u32> {
    let (q, r) = POSIZIONI[(n.clamp(1, 7) - 1) as usize];
    // frecce: su/giù = r∓1; destra/sinistra = la cella più vicina in orizzontale
    let candidati: &[(i32, i32)] = match (dx, dy) {
        (0, -1) => &[(0, -1)],
        (0, 1) => &[(0, 1)],
        (1, _) => &[(1, 0), (1, -1)],
        (-1, _) => &[(-1, 0), (-1, 1)],
        _ => &[],
    };
    for (dq, dr) in candidati {
        let p = (q + dq, r + dr);
        if let Some(k) = POSIZIONI.iter().position(|x| *x == p) {
            return Some(k as u32 + 1);
        }
    }
    None
}

/// Zona di aggancio in un riquadro (come sullo schermo): bordi sinistro e
/// destro = colonna accanto, sopra o sotto = nella colonna, centro = scambio.
pub fn zona(t: Rett, x: f64, y: f64) -> crate::colonne::Aggancio {
    use crate::colonne::Aggancio;
    let rx = (x - t.x as f64) / t.w.max(1) as f64;
    let ry = (y - t.y as f64) / t.h.max(1) as f64;
    if rx < 0.25 {
        Aggancio::Sinistra
    } else if rx > 0.75 {
        Aggancio::Destra
    } else if ry < 0.33 {
        Aggancio::Sopra
    } else if ry > 0.67 {
        Aggancio::Sotto
    } else {
        Aggancio::Scambio
    }
}

impl CoreWm {
    /// Apre il nido sull'uscita del puntatore.
    pub fn apri_nido(&mut self, tenuto: bool, origine: Point<f64, Logical>, portata: Option<smithay::desktop::Window>) {
        if self.blocco.is_some() {
            return;
        }
        self.esposizione = None;
        let Some(o) = self.uscita_in(origine).or_else(|| self.uscita()) else { return };
        let portata = portata.and_then(|w| self.finestra(&w).map(|f| (w.clone(), f.spazio)));
        self.nido = Some(Nido {
            uscita: o.name(),
            tenuto,
            da_tasto: false,
            origine,
            scelta: if tenuto { None } else { Some(self.numero_attivo()) },
            inizio: Instant::now(),
            portata,
            col_destro: false,
            sinistro: None,
            puntatore: origine,
            cornice: None,
            esagoni: Default::default(),
            etichette: Default::default(),
            aiuto: None,
            velo: SolidColorBuffer::default(),
        });
        self.aggiorna_scelta_nido(origine);
    }

    pub fn geometria_nido(&self) -> Option<(Geometria, Rett)> {
        let n = self.nido.as_ref()?;
        let o = self.space.outputs().find(|o| o.name() == n.uscita)?.clone();
        let a = self.area_di(&o);
        Some((Geometria::in_area(a), a))
    }

    /// Il puntatore si è mosso: esagono sotto, o direzione dal punto di partenza.
    pub fn aggiorna_scelta_nido(&mut self, p: Point<f64, Logical>) {
        let Some((g, _)) = self.geometria_nido() else { return };
        let Some(n) = self.nido.as_mut() else { return };
        let sotto = g.sotto(p.x, p.y);
        let d = p - n.origine;
        let lontano = (d.x * d.x + d.y * d.y).sqrt() >= SOGLIA_DIREZIONE;
        n.puntatore = p;
        // tenuto (tasto centrale o Super): finché il puntatore resta vicino a
        // dove si è aperto non si sceglie niente, nemmeno l'esagono che
        // capita lì sotto: tenere e rilasciare senza muoversi lascia dove si
        // è (con Super resta la scelta fatta con le frecce)
        if n.tenuto && !lontano && n.portata.is_none() {
            n.scelta = if n.da_tasto { n.scelta } else { None };
            return;
        }
        n.scelta = match (sotto, n.tenuto) {
            (Some(k), _) => Some(k),
            // la finestra portata va solo dove la si lascia, sopra un esagono
            (None, _) if n.portata.is_some() => None,
            (None, true) => Some(direzione(d.x, d.y)),
            (None, false) => n.scelta,
        };
    }

    /// La finestra la cui miniatura sta sotto il punto, con il suo spazio
    /// (le fluttuanti sopra le tessere, come le disegna il nido).
    pub fn finestra_nido_sotto(&self, p: Point<f64, Logical>) -> Option<(smithay::desktop::Window, u32)> {
        self.miniatura_sotto(p, None).map(|(w, k, _)| (w, k))
    }

    /// La miniatura sotto il punto (esclusa `esclusa`), con spazio e riquadro.
    pub fn miniatura_sotto(&self, p: Point<f64, Logical>, esclusa: Option<&smithay::desktop::Window>) -> Option<(smithay::desktop::Window, u32, Rett)> {
        let (g, area) = self.geometria_nido()?;
        let k = g.sotto(p.x, p.y)?;
        let rapporto = area.w.max(1) as f64 / area.h.max(1) as f64;
        let interno = g.interno(k, rapporto);
        // la riga dello spazio k sul monitor del nido, e la sua area
        let riga = self.riga(k, &self.nido.as_ref()?.uscita);
        let area = self.area_di_riga(riga).unwrap_or(area);
        let fattore = (interno.w as f64 / area.w.max(1) as f64).min(interno.h as f64 / area.h.max(1) as f64);
        let mut ordine: Vec<usize> = (0..self.finestre.len())
            .filter(|&i| self.finestre[i].spazio == riga && self.finestre[i].verificata && !self.finestre[i].minimizzata)
            .filter(|&i| Some(&self.finestre[i].window) != esclusa)
            .collect();
        ordine.sort_by_key(|&i| (!self.finestre[i].fluttuante, !self.finestre[i].massimizzata));
        ordine.into_iter().find_map(|i| {
            let c = self.finestre[i].corpo();
            let r = Rett::new(
                (interno.x as f64 + (c.x - area.x) as f64 * fattore).round() as i32,
                (interno.y as f64 + (c.y - area.y) as f64 * fattore).round() as i32,
                ((c.w as f64 * fattore).round() as i32).max(1),
                ((c.h as f64 * fattore).round() as i32).max(1),
            );
            (r.contiene(p.x, p.y) && interno.contiene(p.x, p.y)).then(|| (self.finestre[i].window.clone(), k, r))
        })
    }

    /// Tasto destro premuto nel nido: su una miniatura la si prende. Vero se
    /// è stata presa.
    pub fn prendi_nel_nido(&mut self, p: Point<f64, Logical>) -> bool {
        let Some(presa) = self.finestra_nido_sotto(p) else { return false };
        if let Some(n) = self.nido.as_mut() {
            n.portata = Some(presa);
            n.col_destro = true;
            n.puntatore = p;
        }
        self.aggiorna_scelta_nido(p);
        true
    }

    /// Tasto destro rilasciato: la finestra presa va nello spazio sotto il
    /// puntatore (se è un altro) e il nido resta aperto.
    pub fn lascia_nel_nido(&mut self, p: Point<f64, Logical>) {
        let Some((g, _)) = self.geometria_nido() else { return };
        let Some(n) = self.nido.as_mut() else { return };
        if !n.col_destro {
            return;
        }
        n.col_destro = false;
        let Some((w, _)) = n.portata.take() else { return };
        // lasciata sulla miniatura di una tessera: si aggancia a lei, come
        // trascinando sullo schermo (anche in un altro spazio)
        let bersaglio = self
            .miniatura_sotto(p, Some(&w))
            .filter(|(b, _, _)| self.finestra(b).map(|f| !f.fluttuante).unwrap_or(false))
            .filter(|_| self.finestra(&w).map(|f| !f.fluttuante && !f.schermo_intero).unwrap_or(false));
        if let Some((b, _, r)) = bersaglio {
            let z = zona(r, p.x, p.y);
            let attivo = self.spazio_attivo();
            self.aggancia_in(&w, &b, z, false);
            // sparita dalla vista: il fuoco va a un'altra finestra di qui
            let visibile = self.finestra(&w).map(|f| self.visibile(f.spazio)).unwrap_or(false);
            if !visibile && self.attiva().as_ref() == Some(&w) {
                let p = self.preferita(attivo);
                self.imposta_fuoco(p);
            }
        } else if let Some(k) = g.sotto(p.x, p.y) {
            self.manda_in(&w, k);
        }
        self.aggiorna_scelta_nido(p);
    }

    /// Manda una finestra in un altro spazio restando dove si è.
    pub fn manda_in(&mut self, w: &smithay::desktop::Window, n: u32) {
        let attivo = self.spazio_attivo();
        // con le righe la finestra resta sul suo monitor (o va su quello del nido)
        let monitor = self
            .finestra(w)
            .and_then(|f| self.uscita_di_riga(f.spazio))
            .or_else(|| self.nido.as_ref().map(|n| n.uscita.clone()))
            .or_else(|| self.uscita_attiva.clone())
            .unwrap_or_default();
        let k = self.riga(n, &monitor);
        let Some(f) = self.finestra_mut(w) else { return };
        if f.spazio == k {
            return;
        }
        f.spazio = k;
        let id = f.id;
        self.ultima.insert(k, id);
        self.disponi();
        if self.uscita_di_spazio(k).is_none() {
            // sparita dalla vista: il fuoco va a un'altra finestra di qui
            let p = self.preferita(attivo);
            self.imposta_fuoco(p);
        }
    }

    /// Chiude il nido; con `vai` va allo spazio scelto, o ci manda la
    /// finestra portata.
    pub fn chiudi_nido(&mut self, vai: bool) {
        let Some(n) = self.nido.take() else { return };
        if !vai {
            return;
        }
        let Some(k) = n.scelta else { return };
        if let Some((w, _)) = n.portata {
            self.manda_in(&w, k);
        } else if k != self.numero_attivo() {
            self.vai(k);
        }
    }

    /// Tasti nel nido: 1…7 vanno, frecce scelgono, Invio va, Esc chiude.
    pub fn tasto_nido(&mut self, codice: i8) {
        match codice {
            1..=7 => {
                if let Some(n) = self.nido.as_mut() {
                    n.scelta = Some(codice as u32);
                }
                self.chiudi_nido(true);
            }
            10 => self.chiudi_nido(true),
            11 => self.chiudi_nido(false),
            20..=23 => {
                let (dx, dy) = [(0, -1), (1, 0), (0, 1), (-1, 0)][(codice - 20) as usize];
                let attivo = self.numero_attivo();
                if let Some(n) = self.nido.as_mut() {
                    let da = n.scelta.unwrap_or(attivo);
                    if let Some(v) = vicino(da, dx, dy) {
                        n.scelta = Some(v);
                    }
                }
            }
            _ => {}
        }
    }
}

#[cfg(test)]
mod test {
    use super::*;

    #[test]
    fn geometria() {
        let g = Geometria::in_area(Rett::new(0, 0, 1920, 1040));
        // ogni centro è dentro il suo esagono, e gli esagoni non si toccano
        for n in 1..=7 {
            let (x, y) = g.centro(n);
            assert_eq!(g.sotto(x, y), Some(n));
            assert!(x > 0.0 && x < 1920.0 && y > 0.0 && y < 1040.0, "{n} fuori: {x},{y}");
        }
        let (x2, y2) = g.centro(2);
        assert!(y2 < g.cy && (x2 - g.cx).abs() < 1.0);
        assert_eq!(g.sotto(0.0, 0.0), None);
        // il riquadro interno sta nell'esagono
        let r = g.interno(4, 16.0 / 9.0);
        for (x, y) in [(r.x, r.y), (r.x + r.w, r.y), (r.x, r.y + r.h), (r.x + r.w, r.y + r.h)] {
            assert_eq!(g.sotto(x as f64, y as f64), Some(4));
        }
    }

    #[test]
    fn direzioni() {
        assert_eq!(direzione(0.0, -10.0), 2);
        assert_eq!(direzione(10.0, -6.0), 3);
        assert_eq!(direzione(10.0, 6.0), 4);
        assert_eq!(direzione(0.0, 10.0), 5);
        assert_eq!(direzione(-10.0, 6.0), 6);
        assert_eq!(direzione(-10.0, -6.0), 7);
        assert_eq!(vicino(1, 0, -1), Some(2));
        assert_eq!(vicino(1, 1, 0), Some(4));
        assert_eq!(vicino(2, 0, -1), None);
        assert_eq!(vicino(7, 1, 0), Some(1));
    }
}
