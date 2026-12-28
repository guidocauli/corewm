// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Barra del titolo in stile Next, disegnata in software (tiny-skia) e
// caricata come texture: etichetta a trapezio, pulsanti smussati in basso a
// sinistra e in alto a destra, linea inferiore da 1 px.

use ab_glyph::{Font, FontArc, PxScale, ScaleFont};
use tiny_skia::{FillRule, Paint, PathBuilder, Pixmap, Stroke, Transform};

use crate::layout::Rett;
use crate::tema::{Colore, Tema};

pub const BARRA: i32 = 26;
/// Angolo tagliato in alto a sinistra (barra o contenuto) e in basso a destra.
pub const SMUSSO: i32 = 10;
/// Raggio degli altri due angoli.
pub const RAGGIO: i32 = 4;
const LARGH_PULSANTE: i32 = 30;
const MARGINE: i32 = 8;
const SPAZIO: i32 = 4;
const INCLINAZIONE: f32 = 11.0;

/// Le parti della barra su cui si può fare clic.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Parte {
    Titolo,
    Fluttua,
    Minimizza,
    Massimizza,
    Chiudi,
}

/// Rettangoli dei pulsanti (fluttua, riduci, massimizza, chiudi), relativi alla barra.
pub fn pulsanti(larghezza: i32) -> (Rett, Rett, Rett, Rett) {
    let h = BARRA - 8;
    let chiudi = Rett::new(larghezza - MARGINE - LARGH_PULSANTE, 4, LARGH_PULSANTE, h);
    let massimizza = Rett::new(chiudi.x - SPAZIO - LARGH_PULSANTE, 4, LARGH_PULSANTE, h);
    let minimizza = Rett::new(massimizza.x - SPAZIO - LARGH_PULSANTE, 4, LARGH_PULSANTE, h);
    let fluttua = Rett::new(minimizza.x - SPAZIO - LARGH_PULSANTE, 4, LARGH_PULSANTE, h);
    (fluttua, minimizza, massimizza, chiudi)
}

pub fn parte(larghezza: i32, x: f64, y: f64) -> Parte {
    let (fluttua, minimizza, massimizza, chiudi) = pulsanti(larghezza);
    if chiudi.contiene(x, y) {
        Parte::Chiudi
    } else if massimizza.contiene(x, y) {
        Parte::Massimizza
    } else if minimizza.contiene(x, y) {
        Parte::Minimizza
    } else if fluttua.contiene(x, y) {
        Parte::Fluttua
    } else {
        Parte::Titolo
    }
}

/// Tutto ciò che cambia l'aspetto della barra: serve anche da chiave della cache.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct Aspetto {
    pub larghezza: i32,
    pub titolo: String,
    pub attiva: bool,
    pub fluttuante: bool,
    pub massimizzata: bool,
    pub bersaglio: bool,
    /// La finestra ha catturato la tastiera (console remota, VM).
    pub catturata: bool,
    /// Ambiente dell'host collegato: etichetta dopo il titolo.
    pub ambiente: Option<crate::ambienti::Ambiente>,
    /// Nel gruppo di input.
    pub gruppo: bool,
    /// Scala del monitor × 100 (125 = 1,25): la barra si disegna in pixel
    /// fisici, nitida anche con le scale frazionarie.
    pub scala_c: u32,
    /// Intensità del gradiente chiaro-scuro in percentuale (0 = colori pieni,
    /// 100 = di serie, 200 = il doppio): barra ed etichetta, e pulsanti.
    pub gradiente: u16,
    pub gradiente_pulsanti: u16,
    /// Pulsante sotto il puntatore e pulsante tenuto premuto.
    pub sopra: Option<Parte>,
    pub premuto: Option<Parte>,
}

impl Aspetto {
    pub fn scala(&self) -> f32 {
        (self.scala_c.max(25) as f32) / 100.0
    }

    /// Misura in pixel fisici del disegno della barra.
    pub fn misura_px(&self) -> (i32, i32) {
        let s = self.scala();
        (((self.larghezza.max(1) as f32) * s).ceil() as i32, ((BARRA as f32) * s).ceil() as i32)
    }
}

fn colora(c: Colore, alfa: f32) -> Paint<'static> {
    let mut p = Paint::default();
    p.set_color(c.skia(alfa));
    p.anti_alias = true;
    p
}

/// I due estremi del gradiente di un colore: più chiaro (in alto) e più
/// scuro (in basso), secondo l'intensità in percentuale (0 = il colore).
pub fn estremi(c: Colore, intensita: u16) -> (Colore, Colore) {
    let k = intensita.min(300) as f32 / 100.0;
    let chiaro = |v: u8| (v as f32 + (255.0 - v as f32) * (0.14 * k).min(0.9)).round().min(255.0) as u8;
    let scuro = |v: u8| (v as f32 * (1.0 - (0.20 * k).min(0.9))).round() as u8;
    (Colore(chiaro(c.0), chiaro(c.1), chiaro(c.2)), Colore(scuro(c.0), scuro(c.1), scuro(c.2)))
}

/// Un colore tra a e b (t da 0 a 1).
pub fn mescola(a: Colore, b: Colore, t: f32) -> Colore {
    let m = |x: u8, y: u8| (x as f32 + (y as f32 - x as f32) * t.clamp(0.0, 1.0)).round() as u8;
    Colore(m(a.0, b.0), m(a.1, b.1), m(a.2, b.2))
}

/// Leggero gradiente verticale dello stesso colore: più chiaro in alto, più
/// scuro in basso (y0..y1 in coordinate logiche della barra); intensità in
/// percentuale (0 = colore pieno).
fn sfumato(c: Colore, alfa: f32, y0: f32, y1: f32, intensita: u16) -> Paint<'static> {
    if intensita == 0 {
        return colora(c, alfa);
    }
    let (alto, basso) = estremi(c, intensita);
    let mut p = colora(c, alfa);
    if let Some(g) = tiny_skia::LinearGradient::new(
        tiny_skia::Point::from_xy(0.0, y0),
        tiny_skia::Point::from_xy(0.0, y1.max(y0 + 1.0)),
        vec![
            tiny_skia::GradientStop::new(0.0, alto.skia(alfa)),
            tiny_skia::GradientStop::new(1.0, basso.skia(alfa)),
        ],
        tiny_skia::SpreadMode::Pad,
        Transform::identity(),
    ) {
        p.shader = g;
    }
    p
}

fn smussato(x: f32, y: f32, w: f32, h: f32) -> tiny_skia::Path {
    // angoli tagliati in alto a destra e in basso a sinistra, come i pulsanti di Next
    let t = (h / 3.0).clamp(3.0, 9.0);
    let mut pb = PathBuilder::new();
    pb.move_to(x, y);
    pb.line_to(x + w - t, y);
    pb.line_to(x + w, y + t);
    pb.line_to(x + w, y + h);
    pb.line_to(x + t, y + h);
    pb.line_to(x, y + h - t);
    pb.close();
    pb.finish().unwrap()
}

fn larghezza_testo(f: &FontArc, s: &str, px: f32, spaziatura: f32) -> f32 {
    let sf = f.as_scaled(PxScale::from(px));
    s.chars().map(|c| sf.h_advance(sf.glyph_id(c)) + spaziatura).sum()
}

/// Accorcia il testo con "…" finché non sta in `massimo` pixel.
fn adatta(f: &FontArc, s: &str, px: f32, spaziatura: f32, massimo: f32) -> String {
    if larghezza_testo(f, s, px, spaziatura) <= massimo {
        return s.to_string();
    }
    let mut v: Vec<char> = s.chars().collect();
    while !v.is_empty() {
        v.pop();
        let prova: String = v.iter().collect::<String>() + "…";
        if larghezza_testo(f, &prova, px, spaziatura) <= massimo {
            return prova;
        }
    }
    String::new()
}

fn scrivi(pix: &mut Pixmap, f: &FontArc, s: &str, px: f32, x: f32, linea_base: f32, c: Colore, spaziatura: f32) {
    // CoreHack Mono sulla griglia: ogni lettera su un pixel intero, in una
    // cella mai più larga di quella misurata con il carattere normale
    // (ab_glyph misura in altezza, ascendente - discendente, non in em)
    let altezza_em = |f: &FontArc| f.height_unscaled() / f.units_per_em().unwrap_or(1.0);
    let griglia = crate::tema::carattere_griglia(px / altezza_em(f));
    let cella = (f.as_scaled(PxScale::from(px)).h_advance(f.glyph_id('0')) + spaziatura).floor();
    let (f, alto) = match &griglia {
        Some((g, em)) => (g, em * altezza_em(g)),
        None => (f, px),
    };
    let sf = f.as_scaled(PxScale::from(alto));
    let (w, h) = (pix.width() as i32, pix.height() as i32);
    let dati = pix.data_mut();
    let mut cx = if griglia.is_some() { x.round() } else { x };
    for ch in s.chars() {
        let id = sf.glyph_id(ch);
        let g = id.with_scale_and_position(alto, ab_glyph::point(cx, linea_base));
        if let Some(o) = f.outline_glyph(g) {
            let b = o.px_bounds();
            o.draw(|gx, gy, copertura| {
                let (px_, py) = (b.min.x as i32 + gx as i32, b.min.y as i32 + gy as i32);
                if px_ < 0 || py < 0 || px_ >= w || py >= h {
                    return;
                }
                let i = ((py * w + px_) * 4) as usize;
                let a = copertura.clamp(0.0, 1.0);
                // fusione "sopra" con alfa premoltiplicato
                for (k, comp) in [c.0, c.1, c.2].iter().enumerate() {
                    let src = *comp as f32 * a;
                    dati[i + k] = (src + dati[i + k] as f32 * (1.0 - a)).round().min(255.0) as u8;
                }
                dati[i + 3] = (255.0 * a + dati[i + 3] as f32 * (1.0 - a)).round().min(255.0) as u8;
            });
        }
        cx += if griglia.is_some() { cella } else { sf.h_advance(id) + spaziatura };
    }
}

/// Disegna la barra e restituisce i pixel RGBA premoltiplicati
/// (`misura_px`: larghezza × BARRA per la scala).
pub fn disegna(a: &Aspetto, tema: &Tema, carattere: Option<&FontArc>) -> Vec<u8> {
    let w = a.larghezza.max(1);
    let h = BARRA;
    // si disegna in coordinate logiche, ingrandite della scala del monitor
    let sc = a.scala();
    let (pw, ph) = a.misura_px();
    let t = Transform::from_scale(sc, sc);
    let mut pix = Pixmap::new(pw as u32, ph as u32).unwrap();
    // sagoma della barra: angolo tagliato in alto a sinistra, arrotondato in
    // alto a destra; fuori resta trasparente
    let (c, rr) = (SMUSSO as f32, RAGGIO as f32);
    let mut sagoma = PathBuilder::new();
    sagoma.move_to(c, 0.0);
    sagoma.line_to(w as f32 - rr, 0.0);
    sagoma.quad_to(w as f32, 0.0, w as f32, rr);
    sagoma.line_to(w as f32, h as f32);
    sagoma.line_to(0.0, h as f32);
    sagoma.line_to(0.0, c);
    sagoma.close();
    if let Some(p) = sagoma.finish() {
        pix.fill_path(&p, &sfumato(tema.superficie, 1.0, 0.0, h as f32, a.gradiente), FillRule::Winding, t, None);
    }
    let (fluttua, minimizza, massimizza, chiudi) = pulsanti(w);

    // etichetta a trapezio con il titolo
    let colore_linea = if a.bersaglio || a.catturata {
        tema.critico
    } else if a.attiva {
        tema.accento
    } else {
        tema.linea_inattiva
    };
    let (fondo_etichetta, colore_titolo) = if a.bersaglio || a.catturata {
        (tema.critico, tema.fondo)
    } else if a.attiva {
        (tema.accento, tema.fondo)
    } else {
        (tema.pannello, tema.testo)
    };
    let px = tema.corpo_titoli;
    let spaziatura = 1.0;
    let titolo = if a.bersaglio {
        format!("» {}", a.titolo)
    } else if a.catturata {
        format!("{} · TASTIERA", a.titolo)
    } else if a.gruppo {
        format!("{} · GRUPPO", a.titolo)
    } else {
        a.titolo.clone()
    };
    let massimo_etichetta = ((w as f32) * 0.6).min(fluttua.x as f32 - 16.0).max(40.0);
    let (testo, larghezza_etichetta) = match carattere {
        Some(f) => {
            let t = adatta(f, &titolo, px, spaziatura, massimo_etichetta - SMUSSO as f32 - 9.0 - INCLINAZIONE - 8.0);
            let lw = (larghezza_testo(f, &t, px, spaziatura) + SMUSSO as f32 + 9.0 + INCLINAZIONE + 10.0).min(massimo_etichetta);
            (t, lw)
        }
        None => (String::new(), massimo_etichetta.min(160.0)),
    };
    // etichetta a filo dello smusso: il lato sinistro segue il taglio
    let mut pb = PathBuilder::new();
    pb.move_to(c, 0.0);
    pb.line_to(larghezza_etichetta, 0.0);
    pb.line_to(larghezza_etichetta - INCLINAZIONE, (h - 1) as f32);
    pb.line_to(0.0, (h - 1) as f32);
    pb.line_to(0.0, c);
    pb.close();
    pix.fill_path(&pb.finish().unwrap(), &sfumato(fondo_etichetta, 1.0, 0.0, (h - 1) as f32, a.gradiente), FillRule::Winding, t, None);
    if let Some(f) = carattere {
        let sf = f.as_scaled(PxScale::from(px));
        let linea_base = ((h - 1) as f32 + sf.ascent() + sf.descent()) / 2.0;
        // il titolo si sposta oltre lo smusso
        scrivi(&mut pix, f, &testo, px * sc, (c + 9.0) * sc, (linea_base * sc).round(), colore_titolo, spaziatura * sc);
    }

    // ambiente dell'host: esagono ed etichetta nel colore dell'ambiente,
    // mai sotto i pulsanti
    if let (Some(amb), Some(f)) = (&a.ambiente, carattere) {
        let x0 = larghezza_etichetta + 8.0;
        let spazio = fluttua.x as f32 - 12.0 - x0;
        if spazio > 40.0 {
            let (cx, cy, r) = (x0 + 7.0, (h - 1) as f32 / 2.0, 6.0);
            let mut pb = PathBuilder::new();
            for k in 0..6 {
                let ang = std::f32::consts::PI / 3.0 * k as f32;
                let (px_, py) = (cx + r * ang.cos(), cy + r * ang.sin());
                if k == 0 { pb.move_to(px_, py) } else { pb.line_to(px_, py) }
            }
            pb.close();
            pix.fill_path(&pb.finish().unwrap(), &colora(amb.colore, 1.0), FillRule::Winding, t, None);
            let pxa = tema.corpo_titoli - 1.0;
            let et = adatta(f, &amb.etichetta, pxa, 1.0, spazio - 22.0);
            let sf = f.as_scaled(PxScale::from(pxa));
            let linea_base = ((h - 1) as f32 + sf.ascent() + sf.descent()) / 2.0;
            scrivi(&mut pix, f, &et, pxa * sc, (x0 + 20.0) * sc, (linea_base * sc).round(), amb.colore, sc);
        }
    }

    // pulsanti
    for (r, parte, colore, pieno) in [
        (fluttua, Parte::Fluttua, tema.accento, a.fluttuante),
        (minimizza, Parte::Minimizza, tema.accento, false),
        (massimizza, Parte::Massimizza, tema.accento, a.massimizzata),
        (chiudi, Parte::Chiudi, tema.critico, a.attiva),
    ] {
        // premuto: pieno, più scuro e spinto giù di un pixel; sotto il
        // puntatore: fondo tinto, contorno pieno e alone
        let giu = a.premuto == Some(parte);
        let sopra = a.sopra == Some(parte) && !giu;
        let spinta = if giu { 1.0 } else { 0.0 };
        let p = smussato(r.x as f32 + 0.5, r.y as f32 + 0.5 + spinta, (r.w - 1) as f32, (r.h - 1) as f32 - spinta);
        let fondo = if giu {
            mescola(colore, tema.fondo, 0.45)
        } else if sopra && pieno {
            estremi(colore, 100).0
        } else if sopra {
            mescola(tema.pannello, colore, 0.4)
        } else if pieno {
            colore
        } else {
            tema.pannello
        };
        if sopra {
            let alone = smussato(r.x as f32 - 1.0, r.y as f32 - 1.0, (r.w + 2) as f32, (r.h + 2) as f32);
            pix.stroke_path(&alone, &colora(colore, 0.35), &Stroke { width: 2.5, ..Default::default() }, t, None);
        }
        pix.fill_path(&p, &sfumato(fondo, 1.0, r.y as f32, (r.y + r.h) as f32, if giu { 0 } else { a.gradiente_pulsanti }), FillRule::Winding, t, None);
        let spessore = if sopra || giu { 1.6 } else { 1.0 };
        pix.stroke_path(&p, &colora(colore, if sopra || giu { 1.0 } else { 0.9 }), &Stroke { width: spessore, ..Default::default() }, t, None);
        let (cx, cy) = (r.x as f32 + r.w as f32 / 2.0, r.y as f32 + r.h as f32 / 2.0 + spinta);
        let icona = if pieno || giu || (sopra && parte == Parte::Chiudi) { tema.fondo } else if sopra { tema.testo } else { colore };
        if r == fluttua {
            // rombo: vuoto in tessera, pieno quando la finestra è fluttuante
            let mut pb = PathBuilder::new();
            pb.move_to(cx, cy - 4.5);
            pb.line_to(cx + 4.5, cy);
            pb.line_to(cx, cy + 4.5);
            pb.line_to(cx - 4.5, cy);
            pb.close();
            let rombo = pb.finish().unwrap();
            if a.fluttuante {
                pix.fill_path(&rombo, &colora(icona, 1.0), FillRule::Winding, t, None);
            } else {
                pix.stroke_path(&rombo, &colora(icona, 1.0), &Stroke { width: 1.5, ..Default::default() }, t, None);
            }
        } else if r == minimizza {
            // trattino in basso: riduci nella barra
            let mut pb = PathBuilder::new();
            pb.move_to(cx - 4.5, cy + 3.5);
            pb.line_to(cx + 4.5, cy + 3.5);
            let linea = pb.finish().unwrap();
            pix.stroke_path(&linea, &colora(icona, 1.0), &Stroke { width: 1.8, ..Default::default() }, t, None);
        } else if r == massimizza {
            // quadrato: grande da massimizzare, due quadrati sovrapposti per tornare indietro
            let quadro = |x: f32, y: f32, l: f32| {
                let mut pb = PathBuilder::new();
                pb.move_to(x, y);
                pb.line_to(x + l, y);
                pb.line_to(x + l, y + l);
                pb.line_to(x, y + l);
                pb.close();
                pb.finish().unwrap()
            };
            let s = Stroke { width: 1.4, ..Default::default() };
            if a.massimizzata {
                pix.stroke_path(&quadro(cx - 2.0, cy - 5.0, 7.0), &colora(icona, 1.0), &s, t, None);
                pix.stroke_path(&quadro(cx - 5.0, cy - 2.0, 7.0), &colora(icona, 1.0), &s, t, None);
            } else {
                pix.stroke_path(&quadro(cx - 4.5, cy - 4.5, 9.0), &colora(icona, 1.0), &s, t, None);
            }
        } else {
            let mut pb = PathBuilder::new();
            pb.move_to(cx - 3.5, cy - 3.5);
            pb.line_to(cx + 3.5, cy + 3.5);
            pb.move_to(cx + 3.5, cy - 3.5);
            pb.line_to(cx - 3.5, cy + 3.5);
            let croce = pb.finish().unwrap();
            pix.stroke_path(&croce, &colora(icona, 1.0), &Stroke { width: 1.8, ..Default::default() }, t, None);
        }
    }

    // linea inferiore
    if let Some(r) = tiny_skia::Rect::from_xywh(0.0, (h - 1) as f32, w as f32, 1.0) {
        pix.fill_rect(r, &colora(colore_linea, 1.0), t, None);
    }
    pix.take()
}

/// Una riga di testo su fondo trasparente, alta `alto` pixel logici, in
/// pixel fisici a `scala`. Restituisce i pixel e la misura.
pub fn riga_di_testo(testo: &str, colore: Colore, carattere: Option<&FontArc>, px: f32, alto: i32, scala: f32) -> (Vec<u8>, (i32, i32)) {
    let lw = match carattere {
        Some(f) => larghezza_testo(f, testo, px, 1.0).ceil() as i32 + 4,
        None => 4,
    };
    let (pw, ph) = (((lw as f32) * scala).ceil().max(1.0) as i32, ((alto as f32) * scala).ceil().max(1.0) as i32);
    let mut pix = Pixmap::new(pw as u32, ph as u32).unwrap();
    if let Some(f) = carattere {
        let sf = f.as_scaled(PxScale::from(px * scala));
        let base = ((ph as f32) + sf.ascent() + sf.descent()) / 2.0;
        scrivi(&mut pix, f, testo, px * scala, 2.0 * scala, base.round(), colore, scala);
    }
    (pix.take(), (pw, ph))
}

/// Suggerimento (tooltip): testo in un riquadro smussato con il contorno
/// dell'accento, in pixel fisici a `scala`. Restituisce i pixel e la misura
/// (fisica).
pub fn fumetto(testo: &str, tema: &Tema, carattere: Option<&FontArc>, scala: f32) -> (Vec<u8>, (i32, i32)) {
    let px = 12.0;
    let lw = match carattere {
        Some(f) => larghezza_testo(f, testo, px, 1.0).ceil() as i32 + 20,
        None => 40,
    };
    let alto = 24;
    let (pw, ph) = (((lw as f32) * scala).ceil().max(1.0) as i32, ((alto as f32) * scala).ceil().max(1.0) as i32);
    let mut pix = Pixmap::new(pw as u32, ph as u32).unwrap();
    let t = Transform::from_scale(scala, scala);
    let p = smussato(0.5, 0.5, lw as f32 - 1.0, alto as f32 - 1.0);
    pix.fill_path(&p, &colora(tema.superficie, 0.96), FillRule::Winding, t, None);
    pix.stroke_path(&p, &colora(tema.accento, 0.9), &Stroke { width: 1.0, ..Default::default() }, t, None);
    if let Some(f) = carattere {
        let sf = f.as_scaled(PxScale::from(px * scala));
        let base = ((ph as f32) + sf.ascent() + sf.descent()) / 2.0;
        scrivi(&mut pix, f, testo, px * scala, 10.0 * scala, base.round(), tema.testo, scala);
    }
    (pix.take(), (pw, ph))
}

/// Il pulsante della fluttuante su un dialogo: lo aggancia alla finestra che
/// l'ha aperto o lo sgancia.
pub fn testo_aggancio(staccata: bool, it: bool) -> &'static str {
    match (staccata, it) {
        (true, true) => "Aggancia alla finestra",
        (true, false) => "Attach to window",
        (false, true) => "Sgancia dalla finestra",
        (false, false) => "Detach from window",
    }
}

/// Il testo del suggerimento di un pulsante della barra.
pub fn testo_pulsante(parte: Parte, fluttuante: bool, massimizzata: bool, it: bool) -> &'static str {
    match (parte, it) {
        (Parte::Fluttua, true) if fluttuante => "Rimetti in tessera",
        (Parte::Fluttua, true) => "Rendi fluttuante",
        (Parte::Fluttua, false) if fluttuante => "Back to tiling",
        (Parte::Fluttua, false) => "Float",
        (Parte::Minimizza, true) => "Riduci a icona",
        (Parte::Minimizza, false) => "Minimize",
        (Parte::Massimizza, true) if massimizzata => "Ripristina",
        (Parte::Massimizza, true) => "Massimizza",
        (Parte::Massimizza, false) if massimizzata => "Restore",
        (Parte::Massimizza, false) => "Maximize",
        (Parte::Chiudi, true) => "Chiudi",
        (Parte::Chiudi, false) => "Close",
        (Parte::Titolo, _) => "",
    }
}

/// Gli angoli della cornice di una finestra.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Angolo {
    /// In alto a sinistra, tagliato (solo per le app con la barra propria).
    AltoSinistra,
    /// In alto a destra, arrotondato (solo per le app con la barra propria).
    AltoDestra,
    /// In basso a sinistra, arrotondato.
    BassoSinistra,
    /// In basso a destra, tagliato.
    BassoDestra,
}

impl Angolo {
    /// Lato del quadrato dell'angolo, in pixel logici.
    pub fn lato(self) -> i32 {
        match self {
            Angolo::AltoSinistra | Angolo::BassoDestra => SMUSSO,
            _ => RAGGIO,
        }
    }
}

/// Il tratto del contorno in un angolo (taglio o arco), su fondo trasparente:
/// lato × lato logici, disegnato a `scala` (pixel fisici). Restituisce i pixel
/// e la loro misura.
pub fn angolo(a: Angolo, colore: Colore, spessore: i32, scala: f32) -> (Vec<u8>, (i32, i32)) {
    let l = a.lato() as f32;
    let px = ((l * scala).ceil() as i32).max(1);
    let mut pix = Pixmap::new(px as u32, px as u32).unwrap();
    let t = Transform::from_scale(scala, scala);
    let sp = spessore as f32;
    let m = sp / 2.0;
    let mut pb = PathBuilder::new();
    match a {
        Angolo::AltoSinistra => {
            pb.move_to(m, l);
            pb.line_to(l, m);
        }
        Angolo::BassoDestra => {
            pb.move_to(0.0, l - m);
            pb.line_to(l - m, 0.0);
        }
        Angolo::AltoDestra => {
            pb.move_to(0.0, m);
            pb.quad_to(l - m, m, l - m, l);
        }
        Angolo::BassoSinistra => {
            pb.move_to(m, 0.0);
            pb.quad_to(m, l - m, l, l - m);
        }
    }
    if let Some(p) = pb.finish() {
        let tratto = Stroke { width: sp, ..Default::default() };
        pix.stroke_path(&p, &colora(colore, 1.0), &tratto, t, None);
    }
    (pix.take(), (px, px))
}

/// Misura in pixel fisici del buffer di un angolo.
pub fn angolo_px(a: Angolo, scala: f32) -> (i32, i32) {
    let px = ((a.lato() as f32 * scala).ceil() as i32).max(1);
    (px, px)
}

/// Strisce di un angolo, in pixel fisici, dal bordo verso l'interno: per ogni
/// riga quanto togliere dal lato (taglio: lineare; arco: quarto di cerchio).
pub fn rientri(a: Angolo, scala: f64) -> Vec<i32> {
    let l = (a.lato() as f64 * scala).round() as i32;
    (0..l)
        .map(|i| match a {
            Angolo::AltoSinistra | Angolo::BassoDestra => l - i,
            _ => {
                let r = l as f64;
                let y = r - i as f64 - 0.5;
                (r - (r * r - y * y).max(0.0).sqrt()).round() as i32
            }
        })
        .collect()
}

/// Che cosa si trascina: decide l'elemento sotto il mouse quando l'app non
/// dà un'icona sua (e per le tessere spostate con il mouse).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Trascinato {
    File,
    Testo,
    Immagine,
    Altro,
    Finestra,
}

impl Trascinato {
    /// Dai tipi MIME offerti dalla sorgente.
    pub fn da_tipi(tipi: &[String]) -> Self {
        let ha = |p: &str| tipi.iter().any(|t| t.starts_with(p));
        if ha("text/uri-list") || ha("x-special/gnome-copied-files") || ha("application/x-kde4-urilist") {
            Trascinato::File
        } else if ha("image/") {
            Trascinato::Immagine
        } else if ha("text/") || ha("UTF8_STRING") || ha("STRING") || ha("TEXT") {
            Trascinato::Testo
        } else {
            Trascinato::Altro
        }
    }
}

/// Lato in pixel dell'elemento sotto il mouse durante un trascinamento.
pub const LATO_TRASCINATO: i32 = 30;

/// Elemento sotto il mouse durante un trascinamento: tessera smussata scura
/// con il bordo d'accento e il simbolo del contenuto (documento, testo,
/// immagine, finestra), RGBA premoltiplicato, LATO_TRASCINATO × LATO_TRASCINATO.
pub fn trascinato(tipo: Trascinato, tema: &Tema) -> Vec<u8> {
    let l = LATO_TRASCINATO as f32;
    let mut pix = Pixmap::new(LATO_TRASCINATO as u32, LATO_TRASCINATO as u32).unwrap();
    let t = Transform::identity();
    let fondo = smussato(1.0, 1.0, l - 2.0, l - 2.0);
    pix.fill_path(&fondo, &colora(tema.fondo, 0.92), FillRule::Winding, t, None);
    pix.stroke_path(&fondo, &colora(tema.accento, 1.0), &Stroke { width: 1.4, ..Default::default() }, t, None);
    let tratto = Stroke { width: 1.5, ..Default::default() };
    let segno = colora(tema.accento, 1.0);
    let mut pb = PathBuilder::new();
    match tipo {
        Trascinato::File => {
            // foglio con l'angolo piegato
            pb.move_to(10.0, 7.5);
            pb.line_to(17.5, 7.5);
            pb.line_to(21.5, 11.5);
            pb.line_to(21.5, 22.5);
            pb.line_to(10.0, 22.5);
            pb.close();
            pb.move_to(17.5, 7.5);
            pb.line_to(17.5, 11.5);
            pb.line_to(21.5, 11.5);
        }
        Trascinato::Testo => {
            // righe di testo
            for (y, x1) in [(10.0, 21.0), (14.0, 21.0), (18.0, 21.0), (22.0, 16.0)] {
                pb.move_to(9.0, y);
                pb.line_to(x1, y);
            }
        }
        Trascinato::Immagine => {
            // cornice con monte e sole
            pb.move_to(8.0, 9.0);
            pb.line_to(22.0, 9.0);
            pb.line_to(22.0, 21.0);
            pb.line_to(8.0, 21.0);
            pb.close();
            pb.move_to(9.5, 19.5);
            pb.line_to(14.0, 14.0);
            pb.line_to(17.0, 17.0);
            pb.line_to(18.5, 15.5);
            pb.line_to(20.5, 19.5);
            pb.push_circle(18.0, 12.5, 1.2);
        }
        Trascinato::Finestra => {
            // finestra con la barra del titolo
            pb.move_to(8.0, 9.0);
            pb.line_to(22.0, 9.0);
            pb.line_to(22.0, 21.0);
            pb.line_to(8.0, 21.0);
            pb.close();
            pb.move_to(8.0, 12.5);
            pb.line_to(22.0, 12.5);
        }
        Trascinato::Altro => {
            // tre punti
            for x in [10.5, 15.0, 19.5] {
                pb.push_circle(x, 15.0, 1.4);
            }
        }
    }
    if let Some(p) = pb.finish() {
        pix.stroke_path(&p, &segno, &tratto, t, None);
    }
    pix.take()
}

/// Nodo esagonale (lato × lato, RGBA premoltiplicato): fondo scuro, bordo
/// nel colore dato; acceso ha anche un punto al centro.
pub fn nodo(lato: i32, colore: Colore, fondo: Colore, acceso: bool) -> Vec<u8> {
    let mut pix = Pixmap::new(lato as u32, lato as u32).unwrap();
    let c = lato as f32 / 2.0;
    let esagono = |r: f32| {
        let mut pb = PathBuilder::new();
        for k in 0..6 {
            // punta in alto, come gli esagoni della shell
            let ang = std::f32::consts::PI / 3.0 * k as f32 - std::f32::consts::FRAC_PI_2;
            let (x, y) = (c + r * ang.cos(), c + r * ang.sin());
            if k == 0 { pb.move_to(x, y) } else { pb.line_to(x, y) }
        }
        pb.close();
        pb.finish().unwrap()
    };
    let p = esagono(c - 1.0);
    pix.fill_path(&p, &colora(fondo, 1.0), FillRule::Winding, Transform::identity(), None);
    pix.stroke_path(&p, &colora(colore, if acceso { 1.0 } else { 0.5 }), &Stroke { width: 1.4, ..Default::default() }, Transform::identity(), None);
    if acceso {
        pix.fill_path(&esagono((c - 1.0) * 0.4), &colora(colore, 1.0), FillRule::Winding, Transform::identity(), None);
    }
    pix.take()
}

/// Esagono con il lato piatto in alto (nido degli spazi): fondo e contorno,
/// raggio in pixel fisici. Restituisce i pixel e la misura.
pub fn esagono_piatto(raggio: f32, fondo: Option<(Colore, f32)>, contorno: Option<(Colore, f32, f32)>) -> (Vec<u8>, (i32, i32)) {
    let sp = contorno.map(|c| c.2).unwrap_or(0.0);
    let w = (2.0 * raggio + sp + 2.0).ceil() as i32;
    let h = (3f32.sqrt() * raggio + sp + 2.0).ceil() as i32;
    let mut pix = Pixmap::new(w.max(1) as u32, h.max(1) as u32).unwrap();
    let (cx, cy) = (w as f32 / 2.0, h as f32 / 2.0);
    let mut pb = PathBuilder::new();
    for k in 0..6 {
        let ang = std::f32::consts::PI / 3.0 * k as f32;
        let (x, y) = (cx + raggio * ang.cos(), cy + raggio * ang.sin());
        if k == 0 {
            pb.move_to(x, y)
        } else {
            pb.line_to(x, y)
        }
    }
    pb.close();
    if let Some(p) = pb.finish() {
        if let Some((c, a)) = fondo {
            pix.fill_path(&p, &colora(c, a), FillRule::Winding, Transform::identity(), None);
        }
        if let Some((c, a, l)) = contorno {
            pix.stroke_path(&p, &colora(c, a), &Stroke { width: l, ..Default::default() }, Transform::identity(), None);
        }
    }
    (pix.take(), (w, h))
}

#[cfg(test)]
mod test {
    use super::*;

    #[test]
    fn zone_dei_pulsanti() {
        let (f, r, m, c) = pulsanti(600);
        assert_eq!(parte(600, (m.x + 5) as f64, 10.0), Parte::Massimizza);
        assert_eq!(parte(600, (r.x + 5) as f64, 10.0), Parte::Minimizza);
        assert_eq!(c, Rett::new(600 - MARGINE - LARGH_PULSANTE, 4, LARGH_PULSANTE, BARRA - 8));
        assert_eq!(f.x + f.w + SPAZIO, r.x);
        assert_eq!(r.x + r.w + SPAZIO, m.x);
        assert_eq!(m.x + m.w + SPAZIO, c.x);
        assert_eq!(parte(600, (c.x + 5) as f64, 10.0), Parte::Chiudi);
        assert_eq!(parte(600, (f.x + 5) as f64, 10.0), Parte::Fluttua);
        assert_eq!(parte(600, 30.0, 10.0), Parte::Titolo);
    }

    #[test]
    fn disegno_senza_carattere() {
        let a = Aspetto { larghezza: 400, titolo: "root@pve-01: ~".into(), attiva: true, fluttuante: false, massimizzata: false, bersaglio: false, catturata: false, ambiente: None, gruppo: false, scala_c: 100, gradiente: 100, gradiente_pulsanti: 100, sopra: None, premuto: None };
        let px = disegna(&a, &Tema::default(), None);
        assert_eq!(px.len(), 400 * BARRA as usize * 4);
        // l'angolo in alto a sinistra è tagliato (trasparente); subito dopo lo
        // smusso c'è l'etichetta attiva: accento sfumato, più chiaro in alto e
        // più scuro in basso
        let t = Tema::default();
        assert_eq!(px[3], 0);
        let pixel = |y: usize| {
            let i = (y * 400 + SMUSSO as usize + 2) * 4;
            [px[i] as i32, px[i + 1] as i32, px[i + 2] as i32, px[i + 3] as i32]
        };
        let (alto, basso) = (pixel(2), pixel(BARRA as usize - 3));
        assert_eq!((alto[3], basso[3]), (255, 255));
        let lum = |p: [i32; 4]| p[0] + p[1] + p[2];
        let accento = t.accento.0 as i32 + t.accento.1 as i32 + t.accento.2 as i32;
        assert!(lum(alto) >= accento && lum(basso) < accento, "{alto:?} {basso:?}");
        // stessa tinta: il canale più forte resta quello dell'accento
        assert!(basso[2] >= basso[0]);
    }

    #[test]
    fn gradiente_spento() {
        // gradiente 0: l'etichetta ha lo stesso colore in alto e in basso
        let a = Aspetto { larghezza: 400, titolo: "x".into(), attiva: true, fluttuante: false, massimizzata: false, bersaglio: false, catturata: false, ambiente: None, gruppo: false, scala_c: 100, gradiente: 0, gradiente_pulsanti: 0, sopra: None, premuto: None };
        let px = disegna(&a, &Tema::default(), None);
        let t = Tema::default();
        let pixel = |y: usize| {
            let i = (y * 400 + SMUSSO as usize + 2) * 4;
            [px[i], px[i + 1], px[i + 2]]
        };
        assert_eq!(pixel(2), [t.accento.0, t.accento.1, t.accento.2]);
        assert_eq!(pixel(BARRA as usize - 3), pixel(2));
    }

    #[test]
    fn disegno_strettissimo() {
        let a = Aspetto { larghezza: 20, titolo: "x".into(), attiva: false, fluttuante: true, massimizzata: true, bersaglio: true, catturata: true, ambiente: None, gruppo: false, scala_c: 100, gradiente: 100, gradiente_pulsanti: 100, sopra: None, premuto: None };
        assert_eq!(disegna(&a, &Tema::default(), None).len(), 20 * BARRA as usize * 4);
    }

    #[test]
    fn rientri_degli_angoli() {
        // taglio: dal pieno al nulla; arco: decrescente
        assert_eq!(rientri(Angolo::BassoDestra, 1.0), (1..=SMUSSO).rev().collect::<Vec<_>>());
        let a = rientri(Angolo::BassoSinistra, 1.0);
        assert_eq!(a.len(), RAGGIO as usize);
        assert!(a.windows(2).all(|w| w[0] >= w[1]) && a[0] > 0);
        let (px, (w, h)) = angolo(Angolo::BassoDestra, Tema::default().accento, 2, 1.5);
        assert_eq!((w, h), (15, 15));
        assert_eq!(px.len(), 15 * 15 * 4);
    }

    #[test]
    fn disegno_in_scala() {
        let a = Aspetto { larghezza: 400, titolo: "x".into(), attiva: true, fluttuante: false, massimizzata: false, bersaglio: false, catturata: false, ambiente: None, gruppo: false, scala_c: 125, gradiente: 100, gradiente_pulsanti: 100, sopra: None, premuto: None };
        assert_eq!(a.misura_px(), (500, 33));
        assert_eq!(disegna(&a, &Tema::default(), None).len(), 500 * 33 * 4);
    }
}
