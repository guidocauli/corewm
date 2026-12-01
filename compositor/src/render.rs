// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Cosa si disegna su un'uscita, dall'alto in basso: cursore (solo da TTY),
// livelli superiori, finestre con le loro barre e bordi, livelli inferiori.

use std::sync::Mutex;

use smithay::{
    backend::{
        allocator::Fourcc,
        renderer::{
            element::{
                memory::{MemoryRenderBuffer, MemoryRenderBufferRenderElement},
                solid::SolidColorRenderElement,
                surface::{render_elements_from_surface_tree, WaylandSurfaceRenderElement},
                AsRenderElements, Kind,
            },
            ImportAll, ImportMem, Renderer,
        },
    },
    desktop::{layer_map_for_output, Window},
    input::pointer::{CursorImageAttributes, CursorImageStatus},
    output::Output,
    utils::{Point, Scale, Transform},
    wayland::{compositor::with_states, shell::wlr_layer::Layer},
};
use tiny_skia::{FillRule, Paint, PathBuilder, Pixmap, Stroke};

use crate::{
    decor::{self, Aspetto, BARRA},
    layout::Rett,
    state::CoreWm,
    tema::Tema,
};

smithay::backend::renderer::element::render_elements! {
    pub Elemento<R> where R: ImportAll + ImportMem;
    Superficie=WaylandSurfaceRenderElement<R>,
    Memoria=MemoryRenderBufferRenderElement<R>,
    Ritaglio=smithay::backend::renderer::element::utils::CropRenderElement<WaylandSurfaceRenderElement<R>>,
    RitaglioMemoria=smithay::backend::renderer::element::utils::CropRenderElement<MemoryRenderBufferRenderElement<R>>,
    RitaglioTinta=smithay::backend::renderer::element::utils::CropRenderElement<SolidColorRenderElement>,
    Tinta=SolidColorRenderElement,
}

fn livelli<R: Renderer + ImportAll + ImportMem>(r: &mut R, o: &Output, strato: Layer, scala: Scale<f64>, v: &mut Vec<Elemento<R>>)
where
    R::TextureId: Clone + Send + 'static,
{
    let mappa = layer_map_for_output(o);
    for l in mappa.layers_on(strato).rev() {
        let Some(g) = mappa.layer_geometry(l) else { continue };
        let el: Vec<WaylandSurfaceRenderElement<R>> =
            l.render_elements(r, g.loc.to_physical_precise_round(scala), scala, 1.0);
        v.extend(el.into_iter().map(Elemento::Superficie));
    }
}

/// Elementi da disegnare, dal più in alto al più in basso.
pub fn elementi<R: Renderer + ImportAll + ImportMem>(r: &mut R, st: &mut CoreWm, o: &Output, con_cursore: bool) -> Vec<Elemento<R>>
where
    R::TextureId: Clone + Send + 'static,
{
    let mut v = Vec::new();
    let scala = Scale::from(o.current_scale().fractional_scale());
    let geo_o = st.space.output_geometry(o).unwrap_or_default();

    if con_cursore {
        cursore(r, st, o, scala, &mut v);
    }

    // sessione bloccata: solo la superficie di sblocco di questo monitor
    if let Some(b) = &st.blocco {
        for (n, l) in b {
            if *n == o.name() && l.alive() {
                let el: Vec<WaylandSurfaceRenderElement<R>> =
                    render_elements_from_surface_tree(r, l.wl_surface(), (0, 0), scala, 1.0, Kind::Unspecified);
                v.extend(el.into_iter().map(Elemento::Superficie));
            }
        }
        return v;
    }

    livelli(r, o, Layer::Overlay, scala, &mut v);

    let c = Contesto {
        geo_o,
        schermo: smithay::utils::Rectangle::<i32, smithay::utils::Logical>::from_size(geo_o.size).to_physical_precise_round(scala),
        scala,
        attiva: st.attiva(),
        bersaglio: st.bersaglio.clone(),
        sorgente: st.trascina.as_ref().filter(|t| t.mosso).map(|t| t.window.clone()),
        tema: st.tema.clone(),
        carattere: st.carattere.clone(),
        catturate: st.catturate(),
    };
    let ordine: Vec<Window> = st.space.elements().rev().cloned().collect();
    use crate::state::PianoAlto;
    // schermo intero e suoi dialoghi: sopra la barra della shell
    let intere: Vec<Window> = ordine
        .iter()
        .filter(|w| w.z_index_sopra_intero() && st.space.outputs_for_element(w).contains(o))
        .cloned()
        .collect();
    let altre: Vec<Window> = ordine.iter().filter(|w| !w.z_index_sopra_intero()).cloned().collect();

    // una finestra a schermo intero copre anche la barra della shell
    for w in &intere {
        disegna_finestra(r, st, w, &c, &mut v);
    }
    livelli(r, o, Layer::Top, scala, &mut v);
    // i nodi stanno sopra le tessere e sotto le fluttuanti
    let mut nodi_messi = false;
    for w in &altre {
        let tessera = st.indice(w).map(|i| !st.finestre[i].fluttuante).unwrap_or(false);
        if tessera && !nodi_messi {
            nodi(r, st, o, &c, &mut v);
            nodi_messi = true;
        }
        disegna_finestra(r, st, w, &c, &mut v);
    }

    livelli(r, o, Layer::Bottom, scala, &mut v);
    livelli(r, o, Layer::Background, scala, &mut v);
    v
}

/// Nodi esagonali alle giunzioni tra le tessere del monitor. Niente nodi se
/// una finestra massimizzata o a schermo intero copre lo spazio.
fn nodi<R: Renderer + ImportAll + ImportMem>(r: &mut R, st: &mut CoreWm, o: &Output, c: &Contesto, v: &mut Vec<Elemento<R>>)
where
    R::TextureId: Clone + Send + 'static,
{
    let Some(n) = st.spazi_attivi.get(&o.name()).copied() else { return };
    let sullo_spazio: Vec<usize> = (0..st.finestre.len())
        .filter(|&i| st.finestre[i].spazio == n && st.finestre[i].verificata && !st.finestre[i].fuori_vista && !st.finestre[i].minimizzata)
        .collect();
    if sullo_spazio.iter().any(|&i| st.finestre[i].massimizzata || st.finestre[i].schermo_intero) {
        return;
    }
    let tessere: Vec<(Rett, bool)> = sullo_spazio
        .iter()
        .filter(|&&i| !st.finestre[i].fluttuante)
        .map(|&i| (st.finestre[i].tessera, c.attiva.as_ref() == Some(&st.finestre[i].window)))
        .collect();
    let rett: Vec<Rett> = tessere.iter().map(|t| t.0).collect();
    let punti = crate::layout::giunzioni(&rett, c.tema.fessura);
    if punti.is_empty() {
        return;
    }
    let lato = (c.tema.fessura + 8).clamp(10, 28);
    for (k, (x, y)) in punti.into_iter().enumerate() {
        // acceso se tocca la tessera attiva
        let vicino = c.tema.fessura.max(1);
        let accesa = tessere.iter().any(|(t, a)| {
            *a && x >= t.x - vicino && x <= t.x + t.w + vicino && y >= t.y - vicino && y <= t.y + t.h + vicino
        });
        // un buffer per nodo: lo stesso buffer in due punti avrebbe lo stesso Id
        // e confonderebbe il calcolo delle zone da ridisegnare
        let chiave = (k, lato, accesa, c.tema.accento, c.tema.fondo);
        let buf = st.nodi.entry(chiave).or_insert_with(|| {
            let pixel = crate::decor::nodo(lato, c.tema.accento, c.tema.fondo, accesa);
            MemoryRenderBuffer::from_slice(&pixel, Fourcc::Abgr8888, (lato, lato), 1, Transform::Normal, None)
        });
        let pos = Point::from((x - lato / 2 - c.geo_o.loc.x, y - lato / 2 - c.geo_o.loc.y));
        if let Ok(e) = MemoryRenderBufferRenderElement::from_buffer(
            r,
            pos.to_f64().to_physical(c.scala),
            buf,
            None,
            None,
            None,
            Kind::Unspecified,
        ) {
            v.push(Elemento::Memoria(e));
        }
    }
}

struct Contesto {
    geo_o: smithay::utils::Rectangle<i32, smithay::utils::Logical>,
    /// Il monitor in coordinate fisiche relative (per ritagliare).
    schermo: smithay::utils::Rectangle<i32, smithay::utils::Physical>,
    scala: Scale<f64>,
    attiva: Option<Window>,
    bersaglio: Option<Window>,
    sorgente: Option<Window>,
    tema: Tema,
    carattere: Option<ab_glyph::FontArc>,
    catturate: Vec<u64>,
}

/// Una finestra: bordi, barra del titolo (tranne a schermo intero e per le
/// app con la barra propria) e superfici.
fn disegna_finestra<R: Renderer + ImportAll + ImportMem>(r: &mut R, st: &mut CoreWm, w: &Window, c: &Contesto, v: &mut Vec<Elemento<R>>)
where
    R::TextureId: Clone + Send + 'static,
{
    let Some(i) = st.indice(w) else { return };
    let (titolo, _) = CoreWm::titolo(w);
    let ambiente = crate::ambienti::host_da_titolo(&titolo).and_then(|h| st.ambienti.di(&h).cloned());
    let geo_o = c.geo_o;
    let scala = c.scala;
    let rel = |x: i32, y: i32| Point::from((x - geo_o.loc.x, y - geo_o.loc.y));
    let alfa = if c.sorgente.as_ref() == Some(w) { 0.55 } else { 1.0 };
    let f = &mut st.finestre[i];

    if !f.schermo_intero {
        let a = Aspetto {
            larghezza: f.tessera.w.max(1),
            titolo,
            attiva: c.attiva.as_ref() == Some(w),
            fluttuante: f.fluttuante,
            bersaglio: c.bersaglio.as_ref() == Some(w),
            catturata: c.catturate.contains(&f.id),
            ambiente,
            gruppo: f.gruppo,
            scala_c: (scala.x * 100.0).round() as u32,
        };
        if f.ha_barra() && f.deco.as_ref().map(|(k, _)| k != &a).unwrap_or(true) {
            let pixel = decor::disegna(&a, &c.tema, c.carattere.as_ref());
            let buf = MemoryRenderBuffer::from_slice(&pixel, Fourcc::Abgr8888, a.misura_px(), 1, Transform::Normal, None);
            f.deco = Some((a.clone(), buf));
        }

        // bordi da 1 px intorno al corpo (sopra il client, che può disegnare fino al margine)
        let corpo = f.corpo();
        let colore = if a.bersaglio || a.catturata {
            c.tema.critico
        } else if let Some(amb) = &a.ambiente {
            // il contorno dice sempre in che ambiente si sta lavorando
            amb.colore
        } else if a.attiva {
            c.tema.accento
        } else {
            c.tema.linea_inattiva
        };
        // con un ambiente il contorno è più spesso, per vederlo a colpo d'occhio
        let sp = if a.ambiente.is_some() { 2 } else { 1 };
        // senza barra Next (app con la barra propria) il contorno chiude
        // anche il lato di sopra
        let mut lati = vec![
            Rett::new(corpo.x, corpo.y, sp, corpo.h),
            Rett::new(corpo.x + corpo.w - sp, corpo.y, sp, corpo.h),
            Rett::new(corpo.x, corpo.y + corpo.h - sp, corpo.w, sp),
        ];
        if !f.ha_barra() {
            lati.push(Rett::new(corpo.x, corpo.y, corpo.w, sp));
        }
        for (k, l) in lati.iter().enumerate() {
            f.bordi[k].update((l.w.max(1), l.h.max(1)), colore.f32());
            let e = SolidColorRenderElement::from_buffer(&f.bordi[k], rel(l.x, l.y).to_physical_precise_round(scala), scala, 1.0, Kind::Unspecified);
            if let Some(e) = smithay::backend::renderer::element::utils::CropRenderElement::from_element(e, scala, c.schermo) {
                v.push(Elemento::RitaglioTinta(e));
            }
        }
        if let Some((k, buf)) = f.deco.as_ref().filter(|_| f.ha_barra()) {
            let (pw, ph) = k.misura_px();
            if let Ok(e) = MemoryRenderBufferRenderElement::from_buffer(
                r,
                rel(f.tessera.x, f.tessera.y).to_f64().to_physical(scala),
                buf,
                Some(alfa),
                // tutto il buffer (in pixel fisici, scala 1)…
                Some(smithay::utils::Rectangle::from_size((pw as f64, ph as f64).into())),
                // …steso sulla misura logica della barra
                Some((f.tessera.w.max(1), BARRA).into()),
                Kind::Unspecified,
            ) {
                if let Some(e) = smithay::backend::renderer::element::utils::CropRenderElement::from_element(e, scala, c.schermo) {
                    v.push(Elemento::RitaglioMemoria(e));
                }
            }
        }
    }

    let Some(loc) = st.space.element_location(w) else { return };
    let origine = loc - w.geometry().loc;
    let posizione = rel(origine.x, origine.y).to_physical_precise_round(scala);
    let Some(superficie) = w.toplevel().map(|t| t.wl_surface().clone()) else { return };

    // menu e popup dell'app: liberi, possono uscire dalla finestra
    for (popup, scarto) in smithay::desktop::PopupManager::popups_for_surface(&superficie) {
        let p = posizione + (w.geometry().loc + scarto - popup.geometry().loc).to_physical_precise_round(scala);
        let el: Vec<WaylandSurfaceRenderElement<R>> =
            render_elements_from_surface_tree(r, popup.wl_surface(), p, scala, alfa, Kind::Unspecified);
        v.extend(el.into_iter().map(Elemento::Superficie));
    }

    // la finestra resta dentro il suo spazio: un'app che si allarga da sé
    // (foot quando cambia il carattere con Ctrl +/−) viene ritagliata
    let corpo = st.finestre.get(i).map(|f| f.corpo()).unwrap_or_default();
    let ritaglio = smithay::utils::Rectangle::<i32, smithay::utils::Logical>::new(
        rel(corpo.x, corpo.y),
        (corpo.w.max(1), corpo.h.max(1)).into(),
    )
    .to_physical_precise_round(scala)
    // e dentro il suo monitor (colonne a metà sul bordo)
    .intersection(c.schermo)
    .unwrap_or_default();
    let el: Vec<WaylandSurfaceRenderElement<R>> =
        render_elements_from_surface_tree(r, &superficie, posizione, scala, alfa, Kind::Unspecified);
    v.extend(el.into_iter().filter_map(|e| {
        smithay::backend::renderer::element::utils::CropRenderElement::from_element(e, scala, ritaglio).map(Elemento::Ritaglio)
    }));
}

const LATO_CURSORE: u32 = 24;

/// Freccia in stile Next: fondo scuro, bordo color accento.
pub fn disegna_cursore(t: &Tema) -> MemoryRenderBuffer {
    let mut pix = Pixmap::new(LATO_CURSORE, LATO_CURSORE).unwrap();
    let mut pb = PathBuilder::new();
    pb.move_to(1.5, 1.5);
    pb.line_to(1.5, 18.5);
    pb.line_to(6.0, 14.5);
    pb.line_to(9.5, 21.5);
    pb.line_to(12.5, 20.0);
    pb.line_to(9.0, 13.0);
    pb.line_to(15.5, 13.0);
    pb.close();
    let p = pb.finish().unwrap();
    let mut riempi = Paint::default();
    riempi.set_color(t.fondo.skia(0.92));
    riempi.anti_alias = true;
    pix.fill_path(&p, &riempi, FillRule::Winding, tiny_skia::Transform::identity(), None);
    let mut linea = Paint::default();
    linea.set_color(t.accento.skia(1.0));
    linea.anti_alias = true;
    pix.stroke_path(&p, &linea, &Stroke { width: 1.4, ..Default::default() }, tiny_skia::Transform::identity(), None);
    MemoryRenderBuffer::from_slice(
        &pix.take(),
        Fourcc::Abgr8888,
        (LATO_CURSORE as i32, LATO_CURSORE as i32),
        1,
        Transform::Normal,
        None,
    )
}

/// Doppia freccia Next per ridimensionare, nel verso dei lati (orizzontale,
/// verticale o diagonale), con la punta al centro.
pub fn disegna_cursore_bordo(t: &Tema, (ex, ey): (i8, i8)) -> MemoryRenderBuffer {
    let lato = LATO_CURSORE as f32;
    let mut pix = Pixmap::new(LATO_CURSORE, LATO_CURSORE).unwrap();
    let (c, r) = (lato / 2.0, lato / 2.0 - 2.5);
    let n = ((ex as f32).powi(2) + (ey as f32).powi(2)).sqrt().max(1.0);
    let (dx, dy) = (ex as f32 / n, ey as f32 / n);
    let (px, py) = (-dy, dx);
    let mut pb = PathBuilder::new();
    pb.move_to(c - dx * r, c - dy * r);
    pb.line_to(c + dx * r, c + dy * r);
    for s in [1.0f32, -1.0] {
        let (tx, ty) = (c + s * dx * r, c + s * dy * r);
        pb.move_to(tx - s * dx * 5.0 + px * 4.0, ty - s * dy * 5.0 + py * 4.0);
        pb.line_to(tx, ty);
        pb.line_to(tx - s * dx * 5.0 - px * 4.0, ty - s * dy * 5.0 - py * 4.0);
    }
    let p = pb.finish().unwrap();
    let mut fondo = Paint::default();
    fondo.set_color(t.fondo.skia(0.95));
    fondo.anti_alias = true;
    pix.stroke_path(&p, &fondo, &Stroke { width: 4.0, line_cap: tiny_skia::LineCap::Round, ..Default::default() }, tiny_skia::Transform::identity(), None);
    let mut linea = Paint::default();
    linea.set_color(t.accento.skia(1.0));
    linea.anti_alias = true;
    pix.stroke_path(&p, &linea, &Stroke { width: 1.6, line_cap: tiny_skia::LineCap::Round, ..Default::default() }, tiny_skia::Transform::identity(), None);
    MemoryRenderBuffer::from_slice(&pix.take(), Fourcc::Abgr8888, (LATO_CURSORE as i32, LATO_CURSORE as i32), 1, Transform::Normal, None)
}

fn cursore<R: Renderer + ImportAll + ImportMem>(r: &mut R, st: &mut CoreWm, o: &Output, scala: Scale<f64>, v: &mut Vec<Elemento<R>>)
where
    R::TextureId: Clone + Send + 'static,
{
    let Some(p) = st.seat.get_pointer() else { return };
    let geo_o = st.space.output_geometry(o).unwrap_or_default();
    let pos = p.current_location();
    if !geo_o.to_f64().contains(pos) {
        return;
    }
    let rel = pos - geo_o.loc.to_f64();
    // la superficie del cursore di un client può essere morta: si torna alla freccia
    if let CursorImageStatus::Surface(s) = &st.cursore {
        if !smithay::utils::IsAlive::alive(s) {
            st.cursore = CursorImageStatus::default_named();
        }
    }
    match st.cursore.clone() {
        CursorImageStatus::Hidden => {}
        CursorImageStatus::Surface(s) => {
            let punta = with_states(&s, |stati| {
                stati
                    .data_map
                    .get::<Mutex<CursorImageAttributes>>()
                    .map(|a| a.lock().unwrap().hotspot)
                    .unwrap_or_default()
            });
            let el: Vec<WaylandSurfaceRenderElement<R>> = render_elements_from_surface_tree(
                r,
                &s,
                (rel - punta.to_f64()).to_physical(scala).to_i32_round(),
                scala,
                1.0,
                Kind::Cursor,
            );
            v.extend(el.into_iter().map(Elemento::Superficie));
        }
        CursorImageStatus::Named(_) if st.sul_bordo.is_some() => {
            let b = st.sul_bordo.unwrap_or((1, 1));
            if st.cursore_bordo.as_ref().map(|(x, _)| *x != b).unwrap_or(true) {
                st.cursore_bordo = Some((b, disegna_cursore_bordo(&st.tema, b)));
            }
            if let Some((_, buf)) = &st.cursore_bordo {
                let meta = LATO_CURSORE as f64 / 2.0;
                if let Ok(e) = MemoryRenderBufferRenderElement::from_buffer(
                    r,
                    (rel - Point::from((meta, meta))).to_physical(scala),
                    buf,
                    None,
                    None,
                    None,
                    Kind::Cursor,
                ) {
                    v.push(Elemento::Memoria(e));
                }
            }
        }
        CursorImageStatus::Named(_) => {
            if st.cursore_buf.is_none() {
                st.cursore_buf = Some(disegna_cursore(&st.tema));
            }
            if let Some(buf) = &st.cursore_buf {
                if let Ok(e) = MemoryRenderBufferRenderElement::from_buffer(
                    r,
                    (rel - Point::from((1.0, 1.0))).to_physical(scala),
                    buf,
                    None,
                    None,
                    None,
                    Kind::Cursor,
                ) {
                    v.push(Elemento::Memoria(e));
                }
            }
        }
    }
}
