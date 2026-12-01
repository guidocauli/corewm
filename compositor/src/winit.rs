// corewm-comp — Guido Cauli <guido.cauli@gmail.com>
//
// Backend annidato: Core:WM gira in una finestra dentro la sessione corrente.
// Serve allo sviluppo; l'avvio da TTY (DRM/KMS) è il passo successivo.

use std::time::Duration;

use smithay::{
    backend::{
        allocator::Fourcc,
        renderer::{
            damage::OutputDamageTracker,
            element::{
                memory::{MemoryRenderBuffer, MemoryRenderBufferRenderElement},
                solid::SolidColorRenderElement,
                surface::WaylandSurfaceRenderElement,
                AsRenderElements, Kind,
            },
            gles::GlesRenderer,
        },
        winit::{self, WinitEvent},
    },
    desktop::{layer_map_for_output, Window},
    output::{Mode, Output, PhysicalProperties, Subpixel},
    reexports::calloop::EventLoop,
    utils::{Point, Rectangle, Scale, Transform},
    wayland::shell::wlr_layer::Layer,
};

use crate::{
    decor::{self, Aspetto, BARRA},
    layout::Rett,
    state::CoreWm,
    Dati,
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
fn elementi(r: &mut GlesRenderer, st: &mut CoreWm, o: &Output) -> Vec<Elemento> {
    let mut v = Vec::new();
    let scala = Scale::from(o.current_scale().fractional_scale());
    let geo_o = st.space.output_geometry(o).unwrap_or_default();

    livelli(r, o, Layer::Overlay, scala, &mut v);
    livelli(r, o, Layer::Top, scala, &mut v);

    let attiva = st.attiva();
    let bersaglio = st.bersaglio.clone();
    let sorgente = st.trascina.as_ref().filter(|t| t.mosso).map(|t| t.window.clone());
    let tema = st.tema.clone();
    let carattere = st.carattere.clone();
    let ordine: Vec<Window> = st.space.elements().rev().cloned().collect();

    for w in ordine {
        let Some(i) = st.indice(&w) else { continue };
        let (titolo, _) = CoreWm::titolo(&w);
        let f = &mut st.finestre[i];
        let rel = |x: i32, y: i32| Point::from((x - geo_o.loc.x, y - geo_o.loc.y));
        let a = Aspetto {
            larghezza: f.tessera.w.max(1),
            titolo,
            attiva: attiva.as_ref() == Some(&w),
            fluttuante: f.fluttuante,
            bersaglio: bersaglio.as_ref() == Some(&w),
        };
        if f.deco.as_ref().map(|(k, _)| k != &a).unwrap_or(true) {
            let pixel = decor::disegna(&a, &tema, carattere.as_ref());
            let buf = MemoryRenderBuffer::from_slice(&pixel, Fourcc::Abgr8888, (a.larghezza, BARRA), 1, Transform::Normal, None);
            f.deco = Some((a.clone(), buf));
        }

        // bordi da 1 px intorno al corpo (sopra il client, che può disegnare fino al margine)
        let corpo = f.tessera.corpo(BARRA);
        let colore = if a.bersaglio {
            tema.critico
        } else if a.attiva {
            tema.accento
        } else {
            tema.linea_inattiva
        };
        let lati = [
            Rett::new(corpo.x, corpo.y, 1, corpo.h),
            Rett::new(corpo.x + corpo.w - 1, corpo.y, 1, corpo.h),
            Rett::new(corpo.x, corpo.y + corpo.h - 1, corpo.w, 1),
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

        let alfa = if sorgente.as_ref() == Some(&w) { 0.55 } else { 1.0 };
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

        let Some(loc) = st.space.element_location(&w) else { continue };
        let origine = loc - w.geometry().loc;
        let el: Vec<WaylandSurfaceRenderElement<GlesRenderer>> =
            w.render_elements(r, rel(origine.x, origine.y).to_physical_precise_round(scala), scala, alfa);
        v.extend(el.into_iter().map(Elemento::Superficie));
    }

    livelli(r, o, Layer::Bottom, scala, &mut v);
    livelli(r, o, Layer::Background, scala, &mut v);
    v
}

pub fn avvia(event_loop: &mut EventLoop<Dati>, dati: &mut Dati) -> Result<(), Box<dyn std::error::Error>> {
    let (mut backend, winit) = winit::init::<GlesRenderer>()?;
    let modo = Mode { size: backend.window_size(), refresh: 60_000 };
    let output = Output::new(
        "winit".to_string(),
        PhysicalProperties {
            size: (0, 0).into(),
            subpixel: Subpixel::Unknown,
            make: "Core:WM".into(),
            model: "annidato".into(),
        },
    );
    let _globale = output.create_global::<CoreWm>(&dati.display_handle);
    output.change_current_state(Some(modo), Some(Transform::Flipped180), None, Some((0, 0).into()));
    output.set_preferred(modo);
    dati.state.space.map_output(&output, (0, 0));

    let mut danni = OutputDamageTracker::from_output(&output);

    event_loop.handle().insert_source(winit, move |evento, _, dati| {
        let st = &mut dati.state;
        match evento {
            WinitEvent::Resized { size, .. } => {
                output.change_current_state(Some(Mode { size, refresh: 60_000 }), None, None, None);
                layer_map_for_output(&output).arrange();
                st.disponi();
            }
            WinitEvent::Input(e) => st.gestisci_input(e),
            WinitEvent::Redraw => {
                let size = backend.window_size();
                let fondo = st.tema.fondo.f32();
                {
                    let (r, mut fb) = match backend.bind() {
                        Ok(x) => x,
                        Err(e) => {
                            tracing::warn!("bind: {e}");
                            return;
                        }
                    };
                    let el = elementi(r, st, &output);
                    if let Err(e) = danni.render_output(r, &mut fb, 0, &el, fondo) {
                        tracing::warn!("disegno: {e:?}");
                    }
                }
                let _ = backend.submit(Some(&[Rectangle::from_size(size)]));

                let t = st.avvio.elapsed();
                for w in st.space.elements() {
                    w.send_frame(&output, t, Some(Duration::ZERO), |_, _| Some(output.clone()));
                }
                for l in layer_map_for_output(&output).layers() {
                    l.send_frame(&output, t, Some(Duration::ZERO), |_, _| Some(output.clone()));
                }
                st.space.refresh();
                st.popups.cleanup();
                layer_map_for_output(&output).cleanup();
                let _ = dati.display_handle.flush_clients();
                backend.window().request_redraw();
            }
            WinitEvent::CloseRequested => st.loop_signal.stop(),
            _ => {}
        }
    })?;
    Ok(())
}
