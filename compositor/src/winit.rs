// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Backend annidato: Core:WM gira in una finestra dentro la sessione corrente.
// Serve allo sviluppo; l'avvio da TTY (DRM/KMS) è il passo successivo.

use std::time::Duration;

use smithay::{
    backend::{
        renderer::{damage::OutputDamageTracker, gles::GlesRenderer},
        winit::{self, WinitEvent},
    },
    desktop::layer_map_for_output,
    output::{Mode, Output, PhysicalProperties, Subpixel},
    reexports::calloop::EventLoop,
    utils::{Rectangle, Transform},
};

use crate::{render::elementi, state::CoreWm, Dati};

pub fn avvia(event_loop: &mut EventLoop<Dati>, dati: &mut Dati) -> Result<(), Box<dyn std::error::Error>> {
    let (mut backend, winit) = winit::init::<GlesRenderer>()?;
    let modo = Mode { size: backend.window_size(), refresh: 60_000 };
    let output = Output::new(
        "winit".to_string(),
        PhysicalProperties {
            size: (0, 0).into(),
            subpixel: Subpixel::Unknown,
            make: "Core:WM".into(),
            model: "nested".into(),
        },
    );
    let _globale = output.create_global::<CoreWm>(&dati.display_handle);
    output.change_current_state(Some(modo), Some(Transform::Flipped180), None, Some((0, 0).into()));
    output.set_preferred(modo);
    dati.space.map_output(&output, (0, 0));
    dati.uscite_note.push(output.clone());
    // scala ricordata per la finestra annidata (monitor.toml, voce [winit])
    if let Some(r) = crate::uscite::ricordata("winit") {
        let r = crate::uscite::Cambio { modo: None, rotazione: None, posizione: None, attivo: true, ..r };
        dati.applica_uscite(&[r], false, false);
    }

    // COREWM_TEST_OUTPUTS=1280x720,1024x768: monitor virtuali in più, per
    // provare da annidato più monitor, specchi e principale (si vedono con
    // grim -o VIRT-1; non hanno finestra)
    let mut virtuali: Vec<Output> = Vec::new();
    for (i, dim) in crate::env_var("COREWM_TEST_OUTPUTS", "COREWM_PROVA_USCITE").unwrap_or_default().split(',').filter(|s| !s.is_empty()).enumerate() {
        let Some((w, h)) = dim.split_once('x').and_then(|(w, h)| Some((w.parse::<i32>().ok()?, h.parse::<i32>().ok()?))) else { continue };
        let v = Output::new(
            format!("VIRT-{}", i + 1),
            PhysicalProperties { size: (0, 0).into(), subpixel: Subpixel::Unknown, make: "Core:WM".into(), model: "virtuale".into() },
        );
        let _ = v.create_global::<CoreWm>(&dati.display_handle);
        for m in [(w, h), (1920, 1080), (1280, 720), (1024, 768)] {
            v.add_mode(Mode { size: m.into(), refresh: 60_000 });
        }
        let m = Mode { size: (w, h).into(), refresh: 60_000 };
        v.change_current_state(Some(m), Some(Transform::Normal), None, None);
        v.set_preferred(m);
        let pos = dati.posto_libero(&v, crate::uscite::Nuovi::Destra);
        v.change_current_state(None, None, None, Some(pos.into()));
        dati.space.map_output(&v, pos);
        dati.uscite_note.push(v.clone());
        virtuali.push(v);
    }
    if !virtuali.is_empty() {
        dati.ripara_uscite();
    }

    let mut danni = OutputDamageTracker::from_output(&output);

    let mut pixman = (crate::env_var("COREWM_TEST_PIXMAN", "COREWM_PROVA_PIXMAN").as_deref() == Some("1"))
        .then(|| smithay::backend::renderer::pixman::PixmanRenderer::new().ok())
        .flatten();
    let mut ombra: Option<crate::tty::Ombra> = None;
    let mut filtro_gl: Option<crate::filtro::FiltroGl> = None;
    let mut misura: (u32, u64, Vec<String>, std::time::Instant) = (0, 0, Vec::new(), std::time::Instant::now());
    event_loop.handle().insert_source(winit, move |evento, _, dati| {
        let st = &mut *dati;
        match evento {
            WinitEvent::Resized { size, .. } => {
                output.change_current_state(Some(Mode { size, refresh: 60_000 }), None, None, None);
                layer_map_for_output(&output).arrange();
                // con altri monitor (di prova) la nuova misura può sovrapporli
                st.ripara_uscite();
            }
            WinitEvent::Input(e) => st.gestisci_input(e),
            WinitEvent::Redraw => {
                let size = backend.window_size();
                let fondo = st.tema.fondo.f32();
                let mut danno = false;
                {
                    let (r, mut fb) = match backend.bind() {
                        Ok(x) => x,
                        Err(e) => {
                            tracing::warn!("bind: {e}");
                            return;
                        }
                    };
                    let el = elementi(r, st, &output, false);
                    let filtro = st.filtro_attivo();
                    if filtro == crate::accessibilita::Filtro::Nessuno {
                        filtro_gl = None;
                        match danni.render_output(r, &mut fb, 0, &el, fondo) {
                            Ok(esito) => danno = esito.damage.is_some(),
                            Err(e) => tracing::warn!("disegno: {e:?}"),
                        }
                    } else {
                        // filtro colore (accessibilità): prima in una texture, poi con lo shader
                        let dim = output.current_transform().transform_size(size);
                        let scala = output.current_scale().fractional_scale();
                        if filtro_gl.as_ref().map(|f: &crate::filtro::FiltroGl| !f.adatto(dim, scala)).unwrap_or(true) {
                            filtro_gl = crate::filtro::FiltroGl::nuovo(r, dim, scala).map_err(|e| tracing::warn!("{e}")).ok();
                        }
                        let logico = st.space.output_geometry(&output).map(|g| g.size).unwrap_or_else(|| (1, 1).into());
                        if let Some(f) = filtro_gl.as_mut() {
                            match f.disegna(r, &el, fondo, filtro, logico) {
                                Ok(e) => match danni.render_output(r, &mut fb, 0, &[e], fondo) {
                                    Ok(esito) => danno = esito.damage.is_some(),
                                    Err(e) => tracing::warn!("disegno: {e:?}"),
                                },
                                Err(e) => tracing::warn!("{e}"),
                            }
                        }
                    }
                }
                let _ = backend.submit(Some(&[Rectangle::from_size(size)]));
                // COREWM_TEST_PIXMAN=1: le catture usano il motore software, per
                // verificare da annidato quello che si vede su una VM senza GPU
                if let Some(p) = pixman.as_mut() {
                    // misura delle zone ridisegnate, come farebbe il TTY con pixman
                    // stessa ombra del TTY senza GPU: zone ridisegnate e immagine finale
                    let dim = (size.w, size.h);
                    let scala = output.current_scale().fractional_scale();
                    if ombra.as_ref().map(|o| o.dim != dim || o.scala != scala).unwrap_or(true) {
                        ombra = crate::tty::Ombra::nuova(p, dim, scala, smithay::utils::Transform::Normal);
                    }
                    if let Some(o) = ombra.as_mut() {
                        if let Some(d) = crate::tty::aggiorna_ombra(p, o, st, &output, false) {
                            misura.0 += 1;
                            misura.1 += d.iter().map(|r| (r.size.w * r.size.h) as u64).sum::<u64>();
                            for r in d.iter().take(4) {
                                misura.2.push(format!("{}x{}+{}+{}", r.size.w, r.size.h, r.loc.x, r.loc.y));
                            }
                        }
                    }
                    if misura.3.elapsed() >= Duration::from_secs(1) {
                        let tot = (size.w * size.h) as u64;
                        misura.2.sort();
                        misura.2.dedup();
                        tracing::info!(
                            "danni/s: {} fotogrammi, {:.1} schermi ridisegnati; zone: {}",
                            misura.0,
                            misura.1 as f64 / tot.max(1) as f64,
                            misura.2.iter().take(8).cloned().collect::<Vec<_>>().join(" ")
                        );
                        misura = (0, 0, Vec::new(), std::time::Instant::now());
                    }
                    crate::screencopy::esegui::<_, smithay::reexports::pixman::Image<'static, 'static>>(p, st, &output, danno);
                } else {
                    crate::screencopy::esegui::<_, smithay::backend::renderer::gles::GlesTexture>(backend.renderer(), st, &output, danno);
                    for v in &virtuali {
                        crate::screencopy::esegui::<_, smithay::backend::renderer::gles::GlesTexture>(backend.renderer(), st, v, true);
                    }
                }
                let t = st.avvio.elapsed();
                for v in &virtuali {
                    for w in st.space.elements_for_output(v) {
                        w.send_frame(v, t, Some(Duration::ZERO), |_, _| Some(v.clone()));
                    }
                    for l in layer_map_for_output(v).layers() {
                        l.send_frame(v, t, Some(Duration::ZERO), |_, _| Some(v.clone()));
                    }
                }

                let t = st.avvio.elapsed();
                for w in st.space.elements() {
                    w.send_frame(&output, t, Some(Duration::ZERO), |_, _| Some(output.clone()));
                }
                for l in layer_map_for_output(&output).layers() {
                    l.send_frame(&output, t, Some(Duration::ZERO), |_, _| Some(output.clone()));
                }
                st.frame_extra(&output, t);
                st.space.refresh();
                st.popups.cleanup();
                layer_map_for_output(&output).cleanup();
                let _ = st.display_handle.flush_clients();
                backend.window().request_redraw();
            }
            WinitEvent::CloseRequested => st.loop_signal.stop(),
            _ => {}
        }
    })?;
    Ok(())
}
