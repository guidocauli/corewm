// Core:WM — ION — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//! Cursori in stile Next per tutte le forme con nome (wp_cursor_shape_v1 e
//! i nomi CSS): fondo scuro e tratto color accento, disegnati vettoriali alla
//! scala del monitor. Attesa e avvio in corso hanno un esagono che gira: sei
//! fasi a 10 al secondo, così lo schermo ridisegna solo il cursore e solo
//! mentre un'app lo mostra.

use smithay::{
    backend::{allocator::Fourcc, renderer::element::memory::MemoryRenderBuffer},
    input::pointer::CursorIcon,
    utils::Transform,
};
use tiny_skia::{FillRule, LineCap, LineJoin, Paint, Path, PathBuilder, Pixmap, Stroke, Transform as Tf};

use crate::tema::Tema;

/// Lato logico del cursore.
pub const LATO: f64 = 24.0;
/// Fasi dell'animazione e durata di ognuna.
pub const FASI: u8 = 6;
pub const MS_FASE: u128 = 100;

/// Le forme che girano (attesa, avvio in corso).
pub fn animato(i: CursorIcon) -> bool {
    matches!(i, CursorIcon::Wait | CursorIcon::Progress)
}

/// Fase corrente dell'animazione (0 per i cursori fermi).
pub fn fase(i: CursorIcon, avvio: std::time::Instant) -> u8 {
    if animato(i) {
        ((avvio.elapsed().as_millis() / MS_FASE) % FASI as u128) as u8
    } else {
        0
    }
}

/// Il cursore di ridimensionamento per i lati (ex, ey) di un bordo.
pub fn per_bordo((ex, ey): (i8, i8)) -> CursorIcon {
    if ex == 0 {
        CursorIcon::NsResize
    } else if ey == 0 {
        CursorIcon::EwResize
    } else if (ex > 0) == (ey > 0) {
        CursorIcon::NwseResize
    } else {
        CursorIcon::NeswResize
    }
}

struct Pennello<'a> {
    pix: Pixmap,
    tf: Tf,
    t: &'a Tema,
}

impl Pennello<'_> {
    /// Sagoma piena: fondo scuro, contorno accento.
    fn pieno(&mut self, p: &Path) {
        let mut f = Paint::default();
        f.anti_alias = true;
        f.set_color(self.t.fondo.skia(0.92));
        self.pix.fill_path(p, &f, FillRule::Winding, self.tf, None);
        let mut l = Paint::default();
        l.anti_alias = true;
        l.set_color(self.t.accento.skia(1.0));
        let s = Stroke { width: 1.4, line_join: LineJoin::Round, ..Default::default() };
        self.pix.stroke_path(p, &l, &s, self.tf, None);
    }
    /// Tratto: alone scuro sotto, linea colorata sopra (leggibile su ogni fondo).
    fn tratto(&mut self, p: &Path, largo: f32, colore: tiny_skia::Color) {
        let mut f = Paint::default();
        f.anti_alias = true;
        f.set_color(self.t.fondo.skia(0.95));
        let base = Stroke { width: largo + 2.4, line_cap: LineCap::Round, line_join: LineJoin::Round, ..Default::default() };
        self.pix.stroke_path(p, &f, &base, self.tf, None);
        let mut l = Paint::default();
        l.anti_alias = true;
        l.set_color(colore);
        let s = Stroke { width: largo, line_cap: LineCap::Round, line_join: LineJoin::Round, ..Default::default() };
        self.pix.stroke_path(p, &l, &s, self.tf, None);
    }
    fn accento(&self) -> tiny_skia::Color {
        self.t.accento.skia(1.0)
    }
    fn critico(&self) -> tiny_skia::Color {
        self.t.critico.skia(1.0)
    }
    /// Pallino pieno color accento.
    fn punto(&mut self, x: f32, y: f32, r: f32) {
        if let Some(c) = PathBuilder::from_circle(x, y, r) {
            let mut f = Paint::default();
            f.anti_alias = true;
            f.set_color(self.t.accento.skia(1.0));
            self.pix.fill_path(&c, &f, FillRule::Winding, self.tf, None);
        }
    }
}

fn percorso(f: impl FnOnce(&mut PathBuilder)) -> Path {
    let mut pb = PathBuilder::new();
    f(&mut pb);
    pb.finish().unwrap_or_else(|| PathBuilder::from_rect(tiny_skia::Rect::from_xywh(0.0, 0.0, 1.0, 1.0).unwrap()))
}

/// La freccia di base, eventualmente più piccola e spostata (per i distintivi).
fn freccia(pb: &mut PathBuilder) {
    pb.move_to(1.5, 1.5);
    pb.line_to(1.5, 18.5);
    pb.line_to(6.0, 14.5);
    pb.line_to(9.5, 21.5);
    pb.line_to(12.5, 20.0);
    pb.line_to(9.0, 13.0);
    pb.line_to(15.5, 13.0);
    pb.close();
}

/// Doppia freccia lungo (dx, dy) di raggio r attorno a (cx, cy).
fn doppia(pb: &mut PathBuilder, cx: f32, cy: f32, dx: f32, dy: f32, r: f32) {
    doppia_punte(pb, cx, cy, dx, dy, r, 4.5, 3.8);
}

fn doppia_punte(pb: &mut PathBuilder, cx: f32, cy: f32, dx: f32, dy: f32, r: f32, lungo: f32, largo: f32) {
    let n = (dx * dx + dy * dy).sqrt().max(0.001);
    let (dx, dy) = (dx / n, dy / n);
    let (px, py) = (-dy, dx);
    pb.move_to(cx - dx * r, cy - dy * r);
    pb.line_to(cx + dx * r, cy + dy * r);
    for s in [1.0f32, -1.0] {
        let (tx, ty) = (cx + s * dx * r, cy + s * dy * r);
        pb.move_to(tx - s * dx * lungo + px * largo, ty - s * dy * lungo + py * largo);
        pb.line_to(tx, ty);
        pb.line_to(tx - s * dx * lungo - px * largo, ty - s * dy * lungo - py * largo);
    }
}

/// Vertici di un esagono a punta in alto.
fn esagono(cx: f32, cy: f32, r: f32) -> [(f32, f32); 6] {
    let mut v = [(0.0, 0.0); 6];
    for (k, p) in v.iter_mut().enumerate() {
        let a = (60.0 * k as f32 - 90.0).to_radians();
        *p = (cx + r * a.cos(), cy + r * a.sin());
    }
    v
}

/// Esagono di attesa: lati spenti, uno acceso che gira (con la scia).
fn attesa(p: &mut Pennello, cx: f32, cy: f32, r: f32, fase: u8) {
    let v = esagono(cx, cy, r);
    let tutto = percorso(|pb| {
        pb.move_to(v[0].0, v[0].1);
        for q in &v[1..] {
            pb.line_to(q.0, q.1);
        }
        pb.close();
    });
    let spento = p.t.linea_inattiva.skia(1.0);
    p.tratto(&tutto, 1.6, spento);
    for (k, alfa) in [(0u8, 1.0f32), (1, 0.55)] {
        let i = ((fase + FASI - k) % FASI) as usize;
        let (a, b) = (v[i], v[(i + 1) % 6]);
        let lato = percorso(|pb| {
            pb.move_to(a.0, a.1);
            pb.line_to(b.0, b.1);
        });
        let mut l = Paint::default();
        l.anti_alias = true;
        l.set_color(p.t.accento.skia(alfa));
        let s = Stroke { width: 2.4, line_cap: LineCap::Round, ..Default::default() };
        p.pix.stroke_path(&lato, &l, &s, p.tf, None);
    }
}

/// Distintivo in basso a destra della freccia: un riquadro scuro con dentro
/// il disegno dato.
fn distintivo(p: &mut Pennello, dentro: impl FnOnce(&mut Pennello)) {
    let base = percorso(|pb| pb.push_circle(17.5, 17.5, 5.6));
    p.pieno(&base);
    dentro(p);
}

/// Mano che indica (il dito ha la punta in (9.5, 1.2)).
fn mano(pb: &mut PathBuilder) {
    pb.move_to(7.5, 3.0);
    pb.quad_to(7.5, 1.2, 9.5, 1.2);
    pb.quad_to(11.5, 1.2, 11.5, 3.0);
    pb.line_to(11.5, 9.0);
    pb.quad_to(13.0, 8.2, 14.5, 9.2);
    pb.quad_to(16.0, 8.6, 17.2, 9.8);
    pb.quad_to(18.8, 9.6, 19.2, 11.2);
    pb.line_to(19.2, 16.0);
    pb.quad_to(19.2, 21.5, 14.0, 21.5);
    pb.line_to(11.0, 21.5);
    pb.quad_to(8.5, 21.5, 7.0, 19.5);
    pb.line_to(3.0, 14.0);
    pb.quad_to(2.2, 12.6, 3.4, 11.9);
    pb.quad_to(4.6, 11.2, 5.8, 12.4);
    pb.line_to(7.5, 14.0);
    pb.close();
}

/// Mano aperta (afferra) e chiusa (afferrato).
fn palmo(pb: &mut PathBuilder, chiusa: bool) {
    if chiusa {
        pb.move_to(5.0, 12.0);
        pb.line_to(5.0, 9.5);
        pb.quad_to(5.0, 8.0, 6.5, 8.0);
        pb.quad_to(8.0, 8.0, 8.0, 9.5);
        pb.quad_to(8.0, 7.5, 9.5, 7.5);
        pb.quad_to(11.0, 7.5, 11.0, 9.0);
        pb.quad_to(11.0, 7.0, 12.5, 7.0);
        pb.quad_to(14.0, 7.0, 14.0, 8.5);
        pb.quad_to(14.0, 7.5, 15.5, 7.5);
        pb.quad_to(17.0, 7.5, 17.0, 9.0);
        pb.line_to(17.0, 11.0);
        pb.line_to(18.5, 10.5);
        pb.quad_to(20.0, 10.2, 20.0, 11.8);
    } else {
        pb.move_to(5.0, 13.0);
        pb.line_to(5.0, 6.5);
        pb.quad_to(5.0, 5.0, 6.5, 5.0);
        pb.quad_to(8.0, 5.0, 8.0, 6.5);
        pb.line_to(8.0, 4.5);
        pb.quad_to(8.0, 3.0, 9.5, 3.0);
        pb.quad_to(11.0, 3.0, 11.0, 4.5);
        pb.line_to(11.0, 4.0);
        pb.quad_to(11.0, 2.5, 12.5, 2.5);
        pb.quad_to(14.0, 2.5, 14.0, 4.0);
        pb.line_to(14.0, 5.0);
        pb.quad_to(14.0, 3.5, 15.5, 3.5);
        pb.quad_to(17.0, 3.5, 17.0, 5.0);
        pb.line_to(17.0, 11.0);
        pb.line_to(18.5, 9.5);
        pb.quad_to(19.8, 8.4, 20.6, 9.6);
        pb.quad_to(21.2, 10.6, 20.2, 11.8);
    }
    pb.line_to(16.5, 17.0);
    pb.quad_to(15.0, 20.5, 11.5, 20.5);
    pb.line_to(9.5, 20.5);
    pb.quad_to(5.0, 20.5, 5.0, 16.0);
    pb.close();
}

/// Lente con + o − (o niente).
fn lente(p: &mut Pennello, segno: Option<bool>) {
    let c = percorso(|pb| pb.push_circle(9.5, 9.5, 6.5));
    p.pieno(&c);
    let manico = percorso(|pb| {
        pb.move_to(14.3, 14.3);
        pb.line_to(20.5, 20.5);
    });
    let a = p.accento();
    p.tratto(&manico, 2.4, a);
    if let Some(piu) = segno {
        let s = percorso(|pb| {
            pb.move_to(6.5, 9.5);
            pb.line_to(12.5, 9.5);
            if piu {
                pb.move_to(9.5, 6.5);
                pb.line_to(9.5, 12.5);
            }
        });
        let mut l = Paint::default();
        l.anti_alias = true;
        l.set_color(a);
        p.pix.stroke_path(&s, &l, &Stroke { width: 1.6, line_cap: LineCap::Round, ..Default::default() }, p.tf, None);
    }
}

/// Simbolo "vietato": cerchio con la barra, centro (cx, cy) e raggio r.
fn vietato(p: &mut Pennello, cx: f32, cy: f32, r: f32, largo: f32) {
    let c = percorso(|pb| {
        pb.push_circle(cx, cy, r);
        let d = r * std::f32::consts::FRAC_1_SQRT_2;
        pb.move_to(cx - d, cy - d);
        pb.line_to(cx + d, cy + d);
    });
    let k = p.critico();
    p.tratto(&c, largo, k);
}

/// Disegna il cursore `icona` (fase per quelli animati) alla scala data.
/// Restituisce l'immagine (pixel della scala) e la punta in coordinate logiche.
pub fn disegna(t: &Tema, icona: CursorIcon, fase: u8, scala: f64) -> (MemoryRenderBuffer, (i32, i32), (f64, f64)) {
    let (pix, punta) = disegna_pixmap(t, icona, fase, scala);
    let (w, h) = (pix.width() as i32, pix.height() as i32);
    let buf = MemoryRenderBuffer::from_slice(&pix.take(), Fourcc::Abgr8888, (w, h), 1, Transform::Normal, None);
    (buf, (w, h), punta)
}

/// Lato logico del distintivo del trascinamento.
pub const LATO_DISTINTIVO: f64 = 20.0;

/// Fase (nella cache dei cursori) dei distintivi del trascinamento: forme
/// Copy e Alias con questa fase sono il «+» e gli anelli, non i cursori.
pub const FASE_DISTINTIVO: u8 = 255;

/// L'azione di un trascinamento secondo i tasti premuti, per il distintivo:
/// None = sposta (niente distintivo), Copy = «+», Alias = anelli (collega).
pub fn distintivo_per_tasti(ctrl: bool, shift: bool, alt: bool) -> Option<CursorIcon> {
    if alt || (ctrl && shift) {
        Some(CursorIcon::Alias)
    } else if ctrl {
        Some(CursorIcon::Copy)
    } else {
        None
    }
}

/// Il distintivo accanto all'icona trascinata: un tondo scuro con «+»
/// (copia) o due anelli intrecciati (collega).
pub fn distintivo_trascinamento(t: &Tema, forma: CursorIcon, scala: f64) -> (MemoryRenderBuffer, (i32, i32), (f64, f64)) {
    let lato_px = ((LATO_DISTINTIVO * scala).round() as u32).max(8);
    // disegnato su una griglia di 16 e portato al lato del distintivo
    let k = lato_px as f32 / 16.0;
    let mut p = Pennello { pix: Pixmap::new(lato_px, lato_px).unwrap(), tf: Tf::from_scale(k, k), t };
    p.pieno(&percorso(|pb| pb.push_circle(8.0, 8.0, 7.0)));
    let mut l = Paint::default();
    l.anti_alias = true;
    l.set_color(p.accento());
    if forma == CursorIcon::Alias {
        let anelli = percorso(|pb| {
            pb.push_circle(6.0, 8.0, 2.7);
            pb.push_circle(10.0, 8.0, 2.7);
        });
        p.pix.stroke_path(&anelli, &l, &Stroke { width: 1.3, ..Default::default() }, p.tf, None);
    } else {
        let piu = percorso(|pb| {
            pb.move_to(4.6, 8.0);
            pb.line_to(11.4, 8.0);
            pb.move_to(8.0, 4.6);
            pb.line_to(8.0, 11.4);
        });
        p.pix.stroke_path(&piu, &l, &Stroke { width: 1.7, line_cap: LineCap::Round, ..Default::default() }, p.tf, None);
    }
    let (w, h) = (p.pix.width() as i32, p.pix.height() as i32);
    let buf = MemoryRenderBuffer::from_slice(&p.pix.take(), Fourcc::Abgr8888, (w, h), 1, Transform::Normal, None);
    (buf, (w, h), (LATO_DISTINTIVO / 2.0, LATO_DISTINTIVO / 2.0))
}

#[cfg(test)]
fn immagine(t: &Tema, icona: CursorIcon, fase: u8, scala: f64) -> Pixmap {
    disegna_pixmap(t, icona, fase, scala).0
}

fn disegna_pixmap(t: &Tema, icona: CursorIcon, fase: u8, scala: f64) -> (Pixmap, (f64, f64)) {
    let lato_px = ((LATO * scala).round() as u32).max(8);
    let s = lato_px as f32 / LATO as f32;
    let mut p = Pennello { pix: Pixmap::new(lato_px, lato_px).unwrap(), tf: Tf::from_scale(s, s), t };
    use CursorIcon as C;
    let punta = match icona {
        C::Pointer => {
            p.pieno(&percorso(mano));
            let a = p.accento();
            let dita = percorso(|pb| {
                for x in [11.5f32, 14.5, 17.2] {
                    pb.move_to(x, 10.6);
                    pb.line_to(x, 13.4);
                }
            });
            let mut l = Paint::default();
            l.anti_alias = true;
            l.set_color(a);
            p.pix.stroke_path(&dita, &l, &Stroke { width: 1.0, line_cap: LineCap::Round, ..Default::default() }, p.tf, None);
            (9.5, 1.5)
        }
        C::Grab | C::Grabbing => {
            let chiusa = icona == C::Grabbing;
            p.pieno(&percorso(|pb| palmo(pb, chiusa)));
            let a = p.accento();
            let (da, a_y) = if chiusa { (9.6, 11.6) } else { (7.0, 11.0) };
            let dita = percorso(|pb| {
                for x in [8.0f32, 11.0, 14.0] {
                    pb.move_to(x, da);
                    pb.line_to(x, a_y);
                }
            });
            let mut l = Paint::default();
            l.anti_alias = true;
            l.set_color(a);
            p.pix.stroke_path(&dita, &l, &Stroke { width: 1.0, line_cap: LineCap::Round, ..Default::default() }, p.tf, None);
            (12.0, 12.0)
        }
        C::Text | C::VerticalText => {
            let v = icona == C::VerticalText;
            let i = percorso(|pb| {
                let (a, b) = if v { ((5.0, 12.0), (19.0, 12.0)) } else { ((12.0, 5.0), (12.0, 19.0)) };
                pb.move_to(a.0, a.1);
                pb.line_to(b.0, b.1);
                for (x, y) in [a, b] {
                    if v {
                        pb.move_to(x, y - 3.0);
                        pb.line_to(x, y + 3.0);
                    } else {
                        pb.move_to(x - 3.0, y);
                        pb.line_to(x + 3.0, y);
                    }
                }
            });
            let a = p.accento();
            p.tratto(&i, 1.6, a);
            (12.0, 12.0)
        }
        C::Crosshair => {
            let c = percorso(|pb| {
                for (dx, dy) in [(1.0f32, 0.0f32), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0)] {
                    pb.move_to(12.0 + dx * 3.5, 12.0 + dy * 3.5);
                    pb.line_to(12.0 + dx * 10.0, 12.0 + dy * 10.0);
                }
            });
            let a = p.accento();
            p.tratto(&c, 1.4, a);
            p.punto(12.0, 12.0, 1.3);
            (12.0, 12.0)
        }
        C::Cell => {
            let c = percorso(|pb| {
                pb.move_to(9.5, 3.5);
                pb.line_to(14.5, 3.5);
                pb.line_to(14.5, 9.5);
                pb.line_to(20.5, 9.5);
                pb.line_to(20.5, 14.5);
                pb.line_to(14.5, 14.5);
                pb.line_to(14.5, 20.5);
                pb.line_to(9.5, 20.5);
                pb.line_to(9.5, 14.5);
                pb.line_to(3.5, 14.5);
                pb.line_to(3.5, 9.5);
                pb.line_to(9.5, 9.5);
                pb.close();
            });
            p.pieno(&c);
            (12.0, 12.0)
        }
        C::Move | C::AllScroll | C::AllResize => {
            let c = percorso(|pb| {
                doppia_punte(pb, 12.0, 12.0, 1.0, 0.0, 9.5, 3.2, 3.0);
                doppia_punte(pb, 12.0, 12.0, 0.0, 1.0, 9.5, 3.2, 3.0);
            });
            let a = p.accento();
            p.tratto(&c, 1.6, a);
            if icona == C::AllScroll {
                p.punto(12.0, 12.0, 1.6);
            }
            (12.0, 12.0)
        }
        C::EResize | C::WResize | C::EwResize | C::NResize | C::SResize | C::NsResize | C::NeResize | C::SwResize
        | C::NeswResize | C::NwResize | C::SeResize | C::NwseResize => {
            let (dx, dy) = match icona {
                C::EResize | C::WResize | C::EwResize => (1.0, 0.0),
                C::NResize | C::SResize | C::NsResize => (0.0, 1.0),
                C::NeResize | C::SwResize | C::NeswResize => (1.0, -1.0),
                _ => (1.0, 1.0),
            };
            let c = percorso(|pb| doppia(pb, 12.0, 12.0, dx, dy, 9.5));
            let a = p.accento();
            p.tratto(&c, 1.6, a);
            (12.0, 12.0)
        }
        C::ColResize | C::RowResize => {
            let col = icona == C::ColResize;
            // due linee (il divisorio) e una freccia per parte
            let c = percorso(|pb| {
                let mut seg = |x0: f32, y0: f32, x1: f32, y1: f32| {
                    if col {
                        pb.move_to(x0, y0);
                        pb.line_to(x1, y1);
                    } else {
                        pb.move_to(y0, x0);
                        pb.line_to(y1, x1);
                    }
                };
                seg(10.5, 6.0, 10.5, 18.0);
                seg(13.5, 6.0, 13.5, 18.0);
                for (base, punta) in [(8.0f32, 2.0f32), (16.0, 22.0)] {
                    let d = (punta - base).signum();
                    seg(base, 12.0, punta, 12.0);
                    seg(punta - d * 3.2, 9.0, punta, 12.0);
                    seg(punta, 12.0, punta - d * 3.2, 15.0);
                }
            });
            let a = p.accento();
            p.tratto(&c, 1.6, a);
            (12.0, 12.0)
        }
        C::ZoomIn | C::ZoomOut => {
            lente(&mut p, Some(icona == C::ZoomIn));
            (9.5, 9.5)
        }
        C::NotAllowed => {
            vietato(&mut p, 12.0, 12.0, 8.5, 2.0);
            (12.0, 12.0)
        }
        C::Wait => {
            attesa(&mut p, 12.0, 12.0, 9.0, fase);
            (12.0, 12.0)
        }
        // la freccia, da sola o con un distintivo
        _ => {
            p.pieno(&percorso(freccia));
            match icona {
                C::Progress => distintivo(&mut p, |p| attesa(p, 17.5, 17.5, 3.6, fase)),
                C::Help => distintivo(&mut p, |p| {
                    let d = percorso(|pb| {
                        pb.move_to(15.6, 16.0);
                        pb.quad_to(15.6, 14.3, 17.5, 14.3);
                        pb.quad_to(19.4, 14.3, 19.4, 15.9);
                        pb.quad_to(19.4, 17.0, 17.5, 17.7);
                        pb.line_to(17.5, 18.6);
                    });
                    let mut l = Paint::default();
                    l.anti_alias = true;
                    l.set_color(p.accento());
                    p.pix.stroke_path(&d, &l, &Stroke { width: 1.3, line_cap: LineCap::Round, ..Default::default() }, p.tf, None);
                    p.punto(17.5, 20.6, 0.8);
                }),
                C::Copy => distintivo(&mut p, |p| {
                    let d = percorso(|pb| {
                        pb.move_to(14.8, 17.5);
                        pb.line_to(20.2, 17.5);
                        pb.move_to(17.5, 14.8);
                        pb.line_to(17.5, 20.2);
                    });
                    let mut l = Paint::default();
                    l.anti_alias = true;
                    l.set_color(p.accento());
                    p.pix.stroke_path(&d, &l, &Stroke { width: 1.5, line_cap: LineCap::Round, ..Default::default() }, p.tf, None);
                }),
                C::Alias => distintivo(&mut p, |p| {
                    let d = percorso(|pb| {
                        pb.move_to(15.0, 20.0);
                        pb.quad_to(15.0, 15.3, 19.8, 15.3);
                        pb.move_to(17.8, 13.6);
                        pb.line_to(19.8, 15.3);
                        pb.line_to(17.8, 17.0);
                    });
                    let mut l = Paint::default();
                    l.anti_alias = true;
                    l.set_color(p.accento());
                    p.pix.stroke_path(&d, &l, &Stroke { width: 1.3, line_cap: LineCap::Round, line_join: LineJoin::Round, ..Default::default() }, p.tf, None);
                }),
                C::ContextMenu | C::DndAsk => distintivo(&mut p, |p| {
                    let d = percorso(|pb| {
                        for y in [15.3f32, 17.5, 19.7] {
                            pb.move_to(15.2, y);
                            pb.line_to(19.8, y);
                        }
                    });
                    let mut l = Paint::default();
                    l.anti_alias = true;
                    l.set_color(p.accento());
                    p.pix.stroke_path(&d, &l, &Stroke { width: 1.1, line_cap: LineCap::Round, ..Default::default() }, p.tf, None);
                }),
                C::NoDrop => vietato(&mut p, 17.5, 17.5, 4.6, 1.5),
                _ => {}
            }
            (1.0, 1.0)
        }
    };
    (p.pix, punta)
}

#[cfg(test)]
mod prove {
    use super::*;

    /// Ogni forma si disegna, a ogni scala, con la punta dentro il riquadro.
    /// Con COREWM_CURSORI=file.png salva anche il campionario.
    #[test]
    fn tutte_le_forme() {
        use CursorIcon as C;
        let forme = [
            C::Default, C::ContextMenu, C::Help, C::Pointer, C::Progress, C::Wait, C::Cell, C::Crosshair, C::Text,
            C::VerticalText, C::Alias, C::Copy, C::Move, C::NoDrop, C::NotAllowed, C::Grab, C::Grabbing, C::EResize,
            C::NResize, C::NeResize, C::NwResize, C::ColResize, C::RowResize, C::AllScroll, C::ZoomIn, C::ZoomOut,
            C::DndAsk, C::AllResize,
        ];
        let t = Tema::default();
        let scala = 3.0;
        let lato = (LATO * scala) as u32;
        let mut foglio = Pixmap::new(lato * 7 + 8, lato * 4 + 8).unwrap();
        foglio.fill(tiny_skia::Color::from_rgba8(120, 120, 130, 255));
        for f in forme.iter() {
            for sc in [1.0, 1.25, 1.5, 2.0] {
                let (_, px, (x, y)) = disegna(&t, *f, 0, sc);
                assert_eq!(px.0, (LATO * sc).round() as i32);
                assert!(x >= 0.0 && y >= 0.0 && x < LATO && y < LATO, "{f:?}");
            }
        }
        if let Ok(file) = std::env::var("COREWM_CURSORI") {
            for (k, f) in forme.iter().enumerate() {
                let pix = super::immagine(&t, *f, 2, scala);
                let (cx, cy) = ((k % 7) as i32 * lato as i32 + 4, (k / 7) as i32 * lato as i32 + 4);
                foglio.draw_pixmap(cx, cy, pix.as_ref(), &tiny_skia::PixmapPaint::default(), Tf::identity(), None);
            }
            foglio.save_png(file).unwrap();
        }
    }
}

#[cfg(test)]
mod prove_distintivo {
    use super::*;

    #[test]
    fn tasti_e_distintivi() {
        assert_eq!(distintivo_per_tasti(false, false, false), None);
        assert_eq!(distintivo_per_tasti(false, true, false), None); // Shift sposta: niente
        assert_eq!(distintivo_per_tasti(true, false, false), Some(CursorIcon::Copy));
        assert_eq!(distintivo_per_tasti(false, false, true), Some(CursorIcon::Alias));
        assert_eq!(distintivo_per_tasti(true, true, false), Some(CursorIcon::Alias));
        let t = Tema::default();
        for f in [CursorIcon::Copy, CursorIcon::Alias] {
            let (_, px, c) = distintivo_trascinamento(&t, f, 2.0);
            assert_eq!(px, (40, 40));
            assert_eq!(c, (10.0, 10.0));
        }
    }
}
