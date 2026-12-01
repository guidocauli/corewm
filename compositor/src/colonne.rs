// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Disposizione a colonne, come Niri: le finestre stanno in colonne su una
// striscia orizzontale che scorre; ogni colonna ha la sua larghezza (una
// frazione dello schermo, o tutto lo schermo) e può contenere più finestre
// impilate. La vista scorre per tenere visibile la colonna attiva.

use crate::layout::Rett;

/// Larghezze proposte da Mod+R, in frazioni dell'area.
pub const PRESET: [f64; 4] = [1.0 / 3.0, 0.5, 2.0 / 3.0, 1.0];
/// Larghezza delle colonne nuove: tutto lo schermo (corewm.toml
/// larghezza_colonne; 0 = automatica).
pub const LARGHEZZA_NUOVA: f64 = 1.0;
const MIN_LARGHEZZA: f64 = 0.1;

#[derive(Clone, Debug, PartialEq)]
pub struct Colonna {
    pub finestre: Vec<u64>,
    /// Frazione della larghezza utile (0.1…1).
    pub larghezza: f64,
    /// Occupa tutta la larghezza (Mod+F nelle colonne, come in Niri).
    pub piena: bool,
    /// Finestra attiva nella colonna (indice in `finestre`).
    pub attiva: usize,
    /// Larghezza automatica: tutto lo schermo se è l'unica colonna, metà
    /// altrimenti. Si perde quando l'utente sceglie una larghezza.
    pub automatica: bool,
}

impl Colonna {
    /// `larghezza` 0 (o meno) = automatica.
    fn nuova(id: u64, larghezza: f64) -> Colonna {
        let automatica = larghezza <= 0.0;
        let larghezza = if automatica { 0.5 } else { larghezza.clamp(MIN_LARGHEZZA, 1.0) };
        Colonna { finestre: vec![id], larghezza, piena: false, attiva: 0, automatica }
    }
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Striscia {
    pub colonne: Vec<Colonna>,
    pub attiva: usize,
    /// Scorrimento della vista in pixel dall'inizio della striscia.
    pub vista: i32,
    /// La vista resta dov'è anche se la colonna attiva esce (trascinamento
    /// verso il bordo dello schermo).
    pub ferma: bool,
}

/// Dove si aggancia una finestra trascinata su un'altra.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Aggancio {
    /// Colonna nuova a sinistra o a destra di quella del bersaglio.
    Sinistra,
    Destra,
    /// Nella colonna del bersaglio, sopra o sotto di lui.
    Sopra,
    Sotto,
    /// Le due finestre si scambiano il posto.
    Scambio,
}

impl Striscia {
    pub fn colonna_di(&self, id: u64) -> Option<usize> {
        self.colonne.iter().position(|c| c.finestre.contains(&id))
    }

    /// Allinea la striscia alle finestre affiancate dello spazio: toglie quelle
    /// sparite, aggiunge le nuove in una colonna propria a destra di quella
    /// attiva, e rende attiva la colonna della finestra con il fuoco.
    pub fn allinea(&mut self, ids: &[u64], fuoco: Option<u64>) {
        self.allinea_con(ids, fuoco, LARGHEZZA_NUOVA)
    }

    /// Come `allinea`, con la larghezza delle colonne nuove (0 = automatica).
    pub fn allinea_con(&mut self, ids: &[u64], fuoco: Option<u64>, nuova: f64) {
        for c in &mut self.colonne {
            c.finestre.retain(|id| ids.contains(id));
            c.attiva = c.attiva.min(c.finestre.len().saturating_sub(1));
        }
        let prima = self.colonne.len();
        let attiva_id = self.colonne.get(self.attiva).and_then(|c| c.finestre.get(c.attiva)).copied();
        self.colonne.retain(|c| !c.finestre.is_empty());
        if self.colonne.len() != prima {
            self.attiva = attiva_id.and_then(|id| self.colonna_di(id)).unwrap_or(self.attiva.min(self.colonne.len().saturating_sub(1)));
        }
        for &id in ids {
            if self.colonna_di(id).is_none() {
                let dove = if self.colonne.is_empty() { 0 } else { (self.attiva + 1).min(self.colonne.len()) };
                self.colonne.insert(dove, Colonna::nuova(id, nuova));
                self.attiva = dove;
            }
        }
        if let Some(f) = fuoco {
            if let Some(c) = self.colonna_di(f) {
                self.attiva = c;
                let col = &mut self.colonne[c];
                col.attiva = col.finestre.iter().position(|&x| x == f).unwrap_or(0);
            }
        }
        self.attiva = self.attiva.min(self.colonne.len().saturating_sub(1));
    }

    fn larghezza_px(&self, c: &Colonna, utile: i32, fessura: i32) -> i32 {
        if c.piena {
            return utile;
        }
        let frazione = if c.automatica {
            if self.colonne.len() == 1 { 1.0 } else { 0.5 }
        } else {
            c.larghezza
        };
        if frazione >= 0.999 {
            return utile;
        }
        let w = (frazione * (utile + fessura) as f64).round() as i32 - fessura;
        w.clamp(60.min(utile), utile)
    }

    /// Calcola i rettangoli: per ogni finestra (id, rettangolo, visibile).
    /// `peso(id)` dà l'altezza relativa delle finestre impilate in colonna.
    pub fn disponi(&mut self, area: Rett, fessura: i32, peso: &dyn Fn(u64) -> f64) -> Vec<(u64, Rett, bool)> {
        let utile_w = (area.w - 2 * fessura).max(1);
        let utile_h = (area.h - 2 * fessura).max(1);
        let larghezze: Vec<i32> = self.colonne.iter().map(|c| self.larghezza_px(c, utile_w, fessura)).collect();
        let mut inizio = Vec::with_capacity(larghezze.len());
        let mut x = 0;
        for w in &larghezze {
            inizio.push(x);
            x += w + fessura;
        }
        // la vista segue la colonna attiva
        if let (Some(&a0), Some(&aw), false) = (inizio.get(self.attiva), larghezze.get(self.attiva), self.ferma) {
            if a0 < self.vista {
                self.vista = a0;
            } else if a0 + aw > self.vista + utile_w {
                self.vista = a0 + aw - utile_w;
            }
        }
        let totale = (x - fessura).max(0);
        self.vista = self.vista.clamp(0, (totale - utile_w).max(0));

        let mut v = Vec::new();
        for (k, c) in self.colonne.iter().enumerate() {
            let cx = area.x + fessura + inizio[k] - self.vista;
            let cw = larghezze[k];
            let visibile = cx + cw > area.x && cx < area.x + area.w;
            let n = c.finestre.len() as i32;
            let pesi: Vec<f64> = c.finestre.iter().map(|&id| peso(id).clamp(0.1, 10.0)).collect();
            let somma: f64 = pesi.iter().sum();
            let disponibile = (utile_h - fessura * (n - 1)).max(n);
            let mut y = area.y + fessura;
            let mut usato = 0;
            for (i, &id) in c.finestre.iter().enumerate() {
                let h = if i as i32 == n - 1 {
                    disponibile - usato
                } else {
                    ((pesi[i] / somma) * disponibile as f64).round() as i32
                };
                v.push((id, Rett::new(cx, y, cw, h.max(1)), visibile));
                y += h + fessura;
                usato += h;
            }
        }
        v
    }

    /// La colonna più vicina al centro della vista (fine di una gesture).
    pub fn colonna_al_centro(&self, area: Rett, fessura: i32) -> Option<usize> {
        let utile_w = (area.w - 2 * fessura).max(1);
        let centro = self.vista + utile_w / 2;
        let mut x = 0;
        let mut migliore: Option<(usize, i32)> = None;
        for (k, c) in self.colonne.iter().enumerate() {
            let w = self.larghezza_px(c, utile_w, fessura);
            let d = (x + w / 2 - centro).abs();
            if migliore.map(|(_, m)| d < m).unwrap_or(true) {
                migliore = Some((k, d));
            }
            x += w + fessura;
        }
        migliore.map(|(k, _)| k)
    }

    /// Porta la vista a centrare la colonna attiva (Mod+C).
    pub fn centra(&mut self, area: Rett, fessura: i32) {
        let utile_w = (area.w - 2 * fessura).max(1);
        let mut x = 0;
        for (k, c) in self.colonne.iter().enumerate() {
            let w = self.larghezza_px(c, utile_w, fessura);
            if k == self.attiva {
                self.vista = (x + w / 2 - utile_w / 2).max(0);
                return;
            }
            x += w + fessura;
        }
    }

    pub fn finestra_attiva(&self) -> Option<u64> {
        self.colonne.get(self.attiva).and_then(|c| c.finestre.get(c.attiva)).copied()
    }

    /// Colonna a sinistra (-1) o a destra (1): restituisce la finestra da attivare.
    pub fn fuoco_colonna(&mut self, passo: isize) -> Option<u64> {
        let n = self.colonne.len() as isize;
        let k = self.attiva as isize + passo;
        if n == 0 || k < 0 || k >= n {
            return None;
        }
        self.attiva = k as usize;
        self.finestra_attiva()
    }

    /// Finestra sopra (-1) o sotto (1) nella stessa colonna.
    pub fn fuoco_in_colonna(&mut self, passo: isize) -> Option<u64> {
        let c = self.colonne.get_mut(self.attiva)?;
        let k = c.attiva as isize + passo;
        if k < 0 || k >= c.finestre.len() as isize {
            return None;
        }
        c.attiva = k as usize;
        c.finestre.get(c.attiva).copied()
    }

    /// Sposta la colonna attiva a sinistra o a destra.
    pub fn sposta_colonna(&mut self, passo: isize) -> bool {
        let k = self.attiva as isize + passo;
        if k < 0 || k >= self.colonne.len() as isize {
            return false;
        }
        self.colonne.swap(self.attiva, k as usize);
        self.attiva = k as usize;
        true
    }

    /// Sposta la finestra in su o in giù nella sua colonna.
    pub fn sposta_in_colonna(&mut self, id: u64, passo: isize) -> bool {
        let Some(k) = self.colonna_di(id) else { return false };
        let c = &mut self.colonne[k];
        let i = c.finestre.iter().position(|&x| x == id).unwrap_or(0);
        let j = i as isize + passo;
        if j < 0 || j >= c.finestre.len() as isize {
            return false;
        }
        c.finestre.swap(i, j as usize);
        c.attiva = j as usize;
        true
    }

    /// Porta la finestra nella colonna a sinistra (Mod+I), in fondo.
    pub fn inserisci_a_sinistra(&mut self, id: u64) -> bool {
        let Some(k) = self.colonna_di(id) else { return false };
        if k == 0 {
            return false;
        }
        self.colonne[k].finestre.retain(|&x| x != id);
        let dest = k - 1;
        self.colonne[dest].finestre.push(id);
        self.colonne[dest].attiva = self.colonne[dest].finestre.len() - 1;
        if self.colonne[k].finestre.is_empty() {
            self.colonne.remove(k);
        } else {
            let c = &mut self.colonne[k];
            c.attiva = c.attiva.min(c.finestre.len() - 1);
        }
        self.attiva = dest;
        true
    }

    /// Toglie la finestra dalla colonna e le dà una colonna propria a destra (Mod+U).
    pub fn estrai(&mut self, id: u64) -> bool {
        let Some(k) = self.colonna_di(id) else { return false };
        if self.colonne[k].finestre.len() < 2 {
            return false;
        }
        self.colonne[k].finestre.retain(|&x| x != id);
        let c = &mut self.colonne[k];
        c.attiva = c.attiva.min(c.finestre.len() - 1);
        let mut nuova = Colonna::nuova(id, self.colonne[k].larghezza);
        nuova.automatica = self.colonne[k].automatica;
        self.colonne.insert(k + 1, nuova);
        self.attiva = k + 1;
        true
    }

    /// La frazione che la colonna occupa davvero (anche se automatica).
    pub fn frazione(&self, k: usize) -> f64 {
        match self.colonne.get(k) {
            Some(c) if c.piena => 1.0,
            Some(c) if c.automatica => if self.colonne.len() == 1 { 1.0 } else { 0.5 },
            Some(c) => c.larghezza,
            None => 0.5,
        }
    }

    /// Mod+R: la larghezza proposta successiva (1/3 → 1/2 → 2/3 → tutta → 1/3).
    pub fn larghezza_successiva(&mut self) {
        // da "piena" (Mod+Shift+M) si riparte dalla larghezza di prima
        let attuale = match self.colonne.get(self.attiva) {
            Some(c) if c.piena && !c.automatica => c.larghezza,
            _ => self.frazione(self.attiva),
        };
        let Some(c) = self.colonne.get_mut(self.attiva) else { return };
        c.piena = false;
        c.automatica = false;
        c.larghezza = attuale;
        let dopo = PRESET.iter().find(|&&p| p > c.larghezza + 0.01).copied().unwrap_or(PRESET[0]);
        c.larghezza = dopo;
    }

    pub fn cambia_larghezza(&mut self, delta: f64) {
        let attuale = self.frazione(self.attiva);
        let Some(c) = self.colonne.get_mut(self.attiva) else { return };
        c.piena = false;
        c.automatica = false;
        c.larghezza = attuale;
        c.larghezza = (c.larghezza + delta).clamp(MIN_LARGHEZZA, 1.0);
    }

    pub fn imposta_larghezza(&mut self, k: usize, l: f64) {
        if let Some(c) = self.colonne.get_mut(k) {
            c.piena = false;
            c.automatica = false;
            c.larghezza = l.clamp(MIN_LARGHEZZA, 1.0);
        }
    }

    pub fn commuta_piena(&mut self) {
        if let Some(c) = self.colonne.get_mut(self.attiva) {
            c.piena = !c.piena;
        }
    }

    /// Aggancia la finestra `id` a `bersaglio` (trascinamento): colonna nuova
    /// accanto, larga `larghezza` (0 = automatica), o dentro la sua colonna.
    /// Restituisce le finestre della colonna di arrivo.
    pub fn aggancia(&mut self, id: u64, bersaglio: u64, dove: Aggancio, larghezza: f64) -> Vec<u64> {
        if id == bersaglio || self.colonna_di(bersaglio).is_none() {
            return Vec::new();
        }
        if dove == Aggancio::Scambio {
            self.scambia(id, bersaglio);
            return self.colonna_di(id).map(|k| self.colonne[k].finestre.clone()).unwrap_or_default();
        }
        for c in &mut self.colonne {
            c.finestre.retain(|&x| x != id);
            c.attiva = c.attiva.min(c.finestre.len().saturating_sub(1));
        }
        self.colonne.retain(|c| !c.finestre.is_empty());
        let Some(k) = self.colonna_di(bersaglio) else { return Vec::new() };
        match dove {
            Aggancio::Sinistra | Aggancio::Destra => {
                let dove_k = if dove == Aggancio::Destra { k + 1 } else { k };
                self.colonne.insert(dove_k, Colonna::nuova(id, larghezza));
                self.attiva = dove_k;
            }
            _ => {
                let c = &mut self.colonne[k];
                let i = c.finestre.iter().position(|&x| x == bersaglio).unwrap_or(0);
                let pos = if dove == Aggancio::Sotto { i + 1 } else { i };
                c.finestre.insert(pos, id);
                c.attiva = pos;
                self.attiva = k;
            }
        }
        self.colonna_di(id).map(|k| self.colonne[k].finestre.clone()).unwrap_or_default()
    }

    /// Scambia due finestre ovunque siano nella striscia (trascinamento).
    pub fn scambia(&mut self, a: u64, b: u64) {
        for c in &mut self.colonne {
            for x in &mut c.finestre {
                if *x == a {
                    *x = b;
                } else if *x == b {
                    *x = a;
                }
            }
        }
    }
}

#[cfg(test)]
mod test {
    use super::*;

    #[test]
    fn aggancio() {
        let mut s = Striscia::default();
        s.allinea_con(&[1, 2, 3], None, 0.5);
        // ordine: 1, 3, 2? le nuove vanno a destra della attiva
        let ordine = |s: &Striscia| s.colonne.iter().map(|c| c.finestre.clone()).collect::<Vec<_>>();
        let prima = ordine(&s);
        assert_eq!(prima.len(), 3);
        // 3 sotto 1: due colonne, la prima con 1 e 3
        let col = s.aggancia(3, 1, Aggancio::Sotto, 0.5);
        assert_eq!(col, vec![1, 3]);
        assert_eq!(s.colonne.len(), 2);
        // 3 sopra 1
        assert_eq!(s.aggancia(3, 1, Aggancio::Sopra, 0.5), vec![3, 1]);
        // 1 a destra di 2: colonna nuova dopo quella di 2, la colonna di 3 resta
        s.aggancia(1, 2, Aggancio::Destra, 0.5);
        let k2 = s.colonna_di(2).unwrap();
        assert_eq!(s.colonna_di(1), Some(k2 + 1));
        assert_eq!(s.colonne[s.colonna_di(3).unwrap()].finestre, vec![3]);
        // a sinistra
        s.aggancia(3, 1, Aggancio::Sinistra, 0.5);
        assert_eq!(s.colonna_di(3).unwrap() + 1, s.colonna_di(1).unwrap());
        assert_eq!(s.attiva, s.colonna_di(3).unwrap());
        // scambio e casi degeneri
        let a = (s.colonna_di(1), s.colonna_di(2));
        s.aggancia(1, 2, Aggancio::Scambio, 0.5);
        assert_eq!((s.colonna_di(2), s.colonna_di(1)), a);
        assert!(s.aggancia(1, 1, Aggancio::Sotto, 0.5).is_empty());
        assert!(s.aggancia(1, 99, Aggancio::Sotto, 0.5).is_empty());
        assert_eq!(s.colonne.iter().map(|c| c.finestre.len()).sum::<usize>(), 3);
    }

    fn uno(_: u64) -> f64 {
        1.0
    }

    #[test]
    fn larghezza_piena_e_automatica() {
        let area = Rett::new(0, 0, 1000, 800);
        // predefinita: tutto lo schermo
        let mut s = Striscia::default();
        s.allinea(&[1], Some(1));
        assert_eq!(s.disponi(area, 10, &uno)[0].1.w, 980);
        // automatica: piena da sola, metà con un'altra
        let mut s = Striscia::default();
        s.allinea_con(&[1], Some(1), 0.0);
        assert_eq!(s.disponi(area, 10, &uno)[0].1.w, 980);
        s.allinea_con(&[1, 2], Some(1), 0.0);
        let r = s.disponi(area, 10, &uno);
        assert!(r.iter().all(|x| x.1.w == 485 && x.2), "{r:?}");
        // Mod+R parte dalla larghezza vera
        s.larghezza_successiva();
        assert!(!s.colonne[0].automatica);
        assert!((s.colonne[0].larghezza - 2.0 / 3.0).abs() < 1e-9);
    }

    #[test]
    fn colonne_nuove_a_destra_dell_attiva() {
        let mut s = Striscia::default();
        s.allinea_con(&[1], Some(1), 0.5);
        s.allinea_con(&[1, 2], Some(1), 0.5);
        s.allinea_con(&[1, 2, 3], Some(1), 0.5);
        // 3 è entrata subito a destra di 1, prima di 2
        assert_eq!(s.colonne.iter().map(|c| c.finestre[0]).collect::<Vec<_>>(), vec![1, 3, 2]);
        s.allinea_con(&[1, 2], Some(2), 0.5);
        assert_eq!(s.colonne.len(), 2);
        assert_eq!(s.finestra_attiva(), Some(2));
    }

    #[test]
    fn la_vista_segue_la_colonna_attiva() {
        let area = Rett::new(0, 0, 1000, 800);
        let mut s = Striscia::default();
        s.allinea_con(&[1, 2, 3], Some(1), 0.5);
        let r = s.disponi(area, 10, &uno);
        // ordine 1 2 3; tre colonne da metà: la prima e la seconda in vista, la terza fuori
        assert!(r.iter().find(|x| x.0 == 1).unwrap().2);
        assert_eq!(s.vista, 0);
        assert!(!r.iter().find(|x| x.0 == 3).unwrap().2);
        s.allinea_con(&[1, 2, 3], Some(3), 0.5);
        let r = s.disponi(area, 10, &uno);
        let w3 = r.iter().find(|x| x.0 == 3).unwrap().1;
        assert!(w3.x >= area.x && w3.x + w3.w <= area.x + area.w, "{w3:?}");
        assert!(s.vista > 0);
        assert!(!r.iter().find(|x| x.0 == 1).unwrap().2, "la prima esce dalla vista");
    }

    #[test]
    fn colonna_piena_e_preset() {
        let area = Rett::new(0, 0, 1000, 800);
        let mut s = Striscia::default();
        s.allinea_con(&[1], Some(1), 0.5);
        s.commuta_piena();
        let r = s.disponi(area, 10, &uno);
        assert_eq!(r[0].1, Rett::new(10, 10, 980, 780));
        s.larghezza_successiva();
        assert!(!s.colonne[0].piena);
        assert!((s.colonne[0].larghezza - 2.0 / 3.0).abs() < 1e-9);
        s.larghezza_successiva();
        assert!((s.colonne[0].larghezza - 1.0).abs() < 1e-9);
        s.larghezza_successiva();
        assert!((s.colonne[0].larghezza - 1.0 / 3.0).abs() < 1e-9);
    }

    #[test]
    fn impila_ed_estrai() {
        let area = Rett::new(0, 0, 1000, 800);
        let mut s = Striscia::default();
        s.allinea_con(&[1, 2], Some(2), 0.5);
        assert!(s.inserisci_a_sinistra(2));
        assert_eq!(s.colonne.len(), 1);
        assert_eq!(s.colonne[0].finestre, vec![1, 2]);
        let r = s.disponi(area, 10, &|id| if id == 2 { 3.0 } else { 1.0 });
        let (a, b) = (r[0].1, r[1].1);
        assert_eq!(a.y + a.h + 10, b.y);
        assert!(b.h > 2 * a.h, "pesi: {a:?} {b:?}");
        assert!(s.sposta_in_colonna(2, -1));
        assert_eq!(s.colonne[0].finestre, vec![2, 1]);
        assert!(s.estrai(2));
        assert_eq!(s.colonne.len(), 2);
        assert_eq!(s.colonne[1].finestre, vec![2]);
        assert!(!s.estrai(2));
    }

    #[test]
    fn spostamenti_e_fuoco() {
        let mut s = Striscia::default();
        s.allinea_con(&[1], Some(1), 0.5);
        s.allinea_con(&[1, 2], Some(1), 0.5);
        s.allinea_con(&[1, 2, 3], Some(1), 0.5);
        // ordine: 1 3 2
        assert_eq!(s.fuoco_colonna(1), Some(3));
        assert!(s.sposta_colonna(1));
        assert_eq!(s.colonne.iter().map(|c| c.finestre[0]).collect::<Vec<_>>(), vec![1, 2, 3]);
        assert!(!s.sposta_colonna(1));
        assert_eq!(s.fuoco_colonna(1), None);
        s.scambia(1, 3);
        assert_eq!(s.colonne.iter().map(|c| c.finestre[0]).collect::<Vec<_>>(), vec![3, 2, 1]);
    }
}
