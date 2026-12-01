// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Geometria del tiling: funzioni pure, senza dipendenze da Wayland, così
// si possono provare con i test.

/// Rettangolo in coordinate logiche globali.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub struct Rett {
    pub x: i32,
    pub y: i32,
    pub w: i32,
    pub h: i32,
}

impl Rett {
    pub const fn new(x: i32, y: i32, w: i32, h: i32) -> Self {
        Rett { x, y, w, h }
    }

    pub fn contiene(&self, x: f64, y: f64) -> bool {
        x >= self.x as f64 && y >= self.y as f64 && x < (self.x + self.w) as f64 && y < (self.y + self.h) as f64
    }

    pub fn si_sovrappone(&self, o: &Rett) -> bool {
        self.x < o.x + o.w && o.x < self.x + self.w && self.y < o.y + o.h && o.y < self.y + self.h
    }

    /// La parte della tessera sotto la barra del titolo.
    pub fn corpo(&self, barra: i32) -> Rett {
        Rett::new(self.x, self.y + barra, self.w, (self.h - barra).max(1))
    }

    /// Rettangolo della stessa dimensione centrato in `area`.
    pub fn centrato_in(&self, area: &Rett) -> Rett {
        Rett::new(area.x + (area.w - self.w) / 2, area.y + (area.h - self.h) / 2, self.w, self.h)
    }
}

/// Disposizione principale + pila: la prima tessera a sinistra, le altre
/// impilate a destra. La fessura è la stessa ovunque, anche verso i bordi.
#[cfg_attr(not(test), allow(dead_code))]
pub fn disponi(area: Rett, n: usize, fessura: i32, rapporto: f64) -> Vec<Rett> {
    disponi_pesi(area, &vec![1.0; n], fessura, rapporto)
}

/// Come `disponi`, con l'altezza relativa di ogni tessera della pila
/// (`pesi[0]`, la principale, non conta).
pub fn disponi_pesi(area: Rett, pesi: &[f64], fessura: i32, rapporto: f64) -> Vec<Rett> {
    let n = pesi.len();
    if n == 0 || area.w <= 2 * fessura || area.h <= 2 * fessura {
        return Vec::new();
    }
    let interno = Rett::new(area.x + fessura, area.y + fessura, area.w - 2 * fessura, area.h - 2 * fessura);
    if n == 1 {
        return vec![interno];
    }
    let rapporto = rapporto.clamp(0.15, 0.85);
    let wp = ((interno.w - fessura) as f64 * rapporto).round() as i32;
    let mut v = Vec::with_capacity(n);
    v.push(Rett::new(interno.x, interno.y, wp, interno.h));

    let xs = interno.x + wp + fessura;
    let ws = interno.w - wp - fessura;
    let k = (n - 1) as i32;
    let utile = interno.h - fessura * (k - 1);
    let somma: f64 = pesi[1..].iter().map(|p| p.clamp(0.1, 10.0)).sum();
    let mut y = interno.y;
    let mut usato = 0;
    for i in 0..k {
        let h = if i == k - 1 {
            utile - usato
        } else {
            ((pesi[1 + i as usize].clamp(0.1, 10.0) / somma) * utile as f64).round() as i32
        };
        v.push(Rett::new(xs, y, ws, h.max(1)));
        y += h + fessura;
        usato += h;
    }
    v
}

/// Giunzioni tra le tessere: i punti nelle fessure dove si incontrano gli
/// angoli di almeno due tessere, esclusi quelli sul perimetro. ION ci disegna
/// i nodi esagonali di Next.
pub fn giunzioni(tessere: &[Rett], fessura: i32) -> Vec<(i32, i32)> {
    if tessere.len() < 2 {
        return Vec::new();
    }
    // coordinate raddoppiate: il centro della fessura può cadere a metà pixel
    let g = fessura;
    let mut conta: std::collections::HashMap<(i32, i32), u32> = Default::default();
    for r in tessere {
        for p in [
            (2 * r.x - g, 2 * r.y - g),
            (2 * (r.x + r.w) + g, 2 * r.y - g),
            (2 * r.x - g, 2 * (r.y + r.h) + g),
            (2 * (r.x + r.w) + g, 2 * (r.y + r.h) + g),
        ] {
            *conta.entry(p).or_default() += 1;
        }
    }
    let (x0, y0) = (tessere.iter().map(|r| r.x).min().unwrap() * 2, tessere.iter().map(|r| r.y).min().unwrap() * 2);
    let x1 = tessere.iter().map(|r| r.x + r.w).max().unwrap() * 2;
    let y1 = tessere.iter().map(|r| r.y + r.h).max().unwrap() * 2;
    let mut v: Vec<(i32, i32)> = conta
        .into_iter()
        .filter(|&((x, y), n)| n >= 2 && x > x0 && x < x1 && y > y0 && y < y1)
        .map(|((x, y), _)| (x.div_euclid(2), y.div_euclid(2)))
        .collect();
    v.sort();
    v
}

#[cfg(test)]
mod test {
    use super::*;

    #[test]
    fn giunzioni_principale_e_pila() {
        let area = Rett::new(0, 0, 1000, 800);
        assert!(giunzioni(&disponi(area, 1, 8, 0.5), 8).is_empty());
        // due tessere affiancate: nessun incrocio interno
        assert!(giunzioni(&disponi(area, 2, 8, 0.5), 8).is_empty());
        let t = disponi(area, 4, 8, 0.5);
        let g = giunzioni(&t, 8);
        assert_eq!(g.len(), 2);
        for (x, y) in g {
            // nel mezzo della fessura verticale, tra due tessere della pila
            assert_eq!(x, t[1].x - 4);
            assert!(t[1..].iter().any(|r| r.y + r.h + 4 == y));
        }
    }

    const AREA: Rett = Rett::new(0, 0, 1440, 860);

    #[test]
    fn una_tessera_occupa_tutto_meno_la_fessura() {
        assert_eq!(disponi(AREA, 1, 8, 0.5), vec![Rett::new(8, 8, 1424, 844)]);
    }

    #[test]
    fn nessuna_sovrapposizione_e_fessure_costanti() {
        for n in 2..9 {
            let v = disponi(AREA, n, 8, 0.55);
            assert_eq!(v.len(), n);
            for (i, a) in v.iter().enumerate() {
                assert!(a.w > 0 && a.h > 0, "tessera vuota con n={n}");
                assert!(a.x >= 8 && a.y >= 8 && a.x + a.w <= 1432 && a.y + a.h <= 852);
                for b in &v[i + 1..] {
                    assert!(!a.si_sovrappone(b), "{a:?} e {b:?} si sovrappongono con n={n}");
                }
            }
            // la pila riempie l'altezza fino al bordo, con fessure da 8
            let ultima = v.last().unwrap();
            assert_eq!(ultima.y + ultima.h, 852);
            for c in v[1..].windows(2) {
                assert_eq!(c[1].y - (c[0].y + c[0].h), 8);
            }
            assert_eq!(v[1].x - (v[0].x + v[0].w), 8);
        }
    }

    #[test]
    fn area_troppo_piccola() {
        assert!(disponi(Rett::new(0, 0, 10, 10), 3, 8, 0.5).is_empty());
        assert!(disponi(AREA, 0, 8, 0.5).is_empty());
    }

    #[test]
    fn corpo_e_centro() {
        let t = Rett::new(10, 20, 300, 200);
        assert_eq!(t.corpo(32), Rett::new(10, 52, 300, 168));
        assert_eq!(Rett::new(0, 0, 100, 50).centrato_in(&Rett::new(0, 0, 300, 150)), Rett::new(100, 50, 100, 50));
        assert!(t.contiene(10.0, 20.0) && !t.contiene(310.0, 20.0));
    }
}
