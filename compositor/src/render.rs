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
            gles::GlesRenderer,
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
    pub Elemento<=GlesRenderer>;
    Superficie=WaylandSurfaceRenderElement<GlesRenderer>,
    Memoria=MemoryRenderBufferRenderElement<GlesRenderer>,
    Tinta=SolidColorRenderElement,
}

fn livelli(r: &mut GlesRenderer, o: &Output, strato: Layer, scala: Scale<f64>, v: &mut Vec<Elemento>) {
    let mappa = layer_map_for_output(o);
    for l in mappa.layers_on(strato).rev() {
        let Some(g) = mappa.layer_geometry(l) else { continue };
        let el: Vec<WaylandSurfaceRenderElement<GlesRenderer>> =
            l.render_elements(r, g.loc.to_physical_precise_round(scala), scala, 1.0);
        v.extend(el.into_iter().map(Elemento::Superficie));
    }
}

/// Elementi da disegnare, dal più in alto al più in basso.
pub fn elementi(r: &mut GlesRenderer, st: &mut CoreWm, o: &Output, con_cursore: bool) -> Vec<Elemento> {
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
                let el: Vec<WaylandSurfaceRenderElement<GlesRenderer>> =
                    render_elements_from_surface_tree(r, l.wl_surface(), (0, 0), scala, 1.0, Kind::Unspecified);
                v.extend(el.into_iter().map(Elemento::Superficie));
            }
        }
        return v;
    }

    livelli(r, o, Layer::Overlay, scala, &mut v);

    let c = Contesto {
        geo_o,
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
    for w in &altre {
        disegna_finestra(r, st, w, &c, &mut v);
    }

    livelli(r, o, Layer::Bottom, scala, &mut v);
    livelli(r, o, Layer::Background, scala, &mut v);
    v
}

struct Contesto {
    geo_o: smithay::utils::Rectangle<i32, smithay::utils::Logical>,
    scala: Scale<f64>,
    attiva: Option<Window>,
    bersaglio: Option<Window>,
    sorgente: Option<Window>,
    tema: Tema,
    carattere: Option<ab_glyph::FontArc>,
    catturate: Vec<u64>,
}

/// Una finestra: bordi, barra del titolo (tranne a schermo intero) e superfici.
fn disegna_finestra(r: &mut GlesRenderer, st: &mut CoreWm, w: &Window, c: &Contesto, v: &mut Vec<Elemento>) {
    let Some(i) = st.indice(w) else { return };
    let (titolo, _) = CoreWm::titolo(w);
    let ambiente = crate::ambienti::host_da_titolo(&titolo).and_then(|h| st.ambienti.di(&h).cloned());
    let geo_o = c.geo_o;
    let scala = c.scala;
    let rel = |x: i32, y: i32| Point::from((x - geo_o.loc.x, y - geo_o.loc.y));
    let alfa = if c.sorgente.as_ref() == Some(w) { 0.55 } else { 1.0 };
    let f = &mut st.finestre[i];

    if f.ha_barra() {
        let a = Aspetto {
            larghezza: f.tessera.w.max(1),
            titolo,
            attiva: c.attiva.as_ref() == Some(w),
            fluttuante: f.fluttuante,
            bersaglio: c.bersaglio.as_ref() == Some(w),
            catturata: c.catturate.contains(&f.id),
            ambiente,
        };
        if f.deco.as_ref().map(|(k, _)| k != &a).unwrap_or(true) {
            let pixel = decor::disegna(&a, &c.tema, c.carattere.as_ref());
            let buf = MemoryRenderBuffer::from_slice(&pixel, Fourcc::Abgr8888, (a.larghezza, BARRA), 1, Transform::Normal, None);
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
        let lati = [
            Rett::new(corpo.x, corpo.y, sp, corpo.h),
            Rett::new(corpo.x + corpo.w - sp, corpo.y, sp, corpo.h),
            Rett::new(corpo.x, corpo.y + corpo.h - sp, corpo.w, sp),
        ];
        for (k, l) in lati.iter().enumerate() {
            f.bordi[k].update((l.w.max(1), l.h.max(1)), colore.f32());
            v.push(Elemento::Tinta(SolidColorRenderElement::from_buffer(
                &f.bordi[k],
                rel(l.x, l.y).to_physical_precise_round(scala),
                scala,
                1.0,
                Kind::Unspecified,
            )));
        }
        if let Some((_, buf)) = &f.deco {
            if let Ok(e) = MemoryRenderBufferRenderElement::from_buffer(
                r,
                rel(f.tessera.x, f.tessera.y).to_f64().to_physical(scala),
                buf,
                Some(alfa),
                None,
                None,
                Kind::Unspecified,
            ) {
                v.push(Elemento::Memoria(e));
            }
        }
    }

    let Some(loc) = st.space.element_location(w) else { return };
    let origine = loc - w.geometry().loc;
    let el: Vec<WaylandSurfaceRenderElement<GlesRenderer>> =
        w.render_elements(r, rel(origine.x, origine.y).to_physical_precise_round(scala), scala, alfa);
    v.extend(el.into_iter().map(Elemento::Superficie));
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

fn cursore(r: &mut GlesRenderer, st: &mut CoreWm, o: &Output, scala: Scale<f64>, v: &mut Vec<Elemento>) {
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
            let el: Vec<WaylandSurfaceRenderElement<GlesRenderer>> = render_elements_from_surface_tree(
                r,
                &s,
                (rel - punta.to_f64()).to_physical(scala).to_i32_round(),
                scala,
                1.0,
                Kind::Cursor,
            );
            v.extend(el.into_iter().map(Elemento::Superficie));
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
