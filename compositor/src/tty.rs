// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Avvio da TTY o da un greeter (GDM, SDDM, LightDM, greetd…): DRM/KMS sulla
// GPU primaria, un'uscita per monitor collegato, sessione libseat (logind o
// seatd), input con libinput, cambio di console.

use std::{collections::HashMap, error::Error, path::PathBuf, time::Duration};

use smithay::{
    backend::{
        allocator::{
            gbm::{GbmAllocator, GbmBufferFlags, GbmDevice},
            Fourcc,
        },
        drm::{
            compositor::FrameFlags,
            exporter::gbm::GbmFramebufferExporter,
            output::{DrmOutput, DrmOutputManager, DrmOutputRenderElements},
            DrmDevice, DrmDeviceFd, DrmEvent, DrmNode, NodeType,
        },
        egl::{EGLContext, EGLDisplay},
        input::InputEvent,
        libinput::{LibinputInputBackend, LibinputSessionInterface},
        renderer::{gles::GlesRenderer, ImportDma, ImportMemWl},
        session::{libseat::LibSeatSession, Event as EventoSessione, Session},
        udev::{all_gpus, primary_gpu, UdevBackend, UdevEvent},
    },
    desktop::layer_map_for_output,
    output::{Mode as ModoWl, Output, PhysicalProperties, Subpixel},
    reexports::{
        calloop::{
            timer::{TimeoutAction, Timer},
            EventLoop, LoopHandle,
        },
        drm::control::{connector, crtc, Device as _, ModeTypeFlags},
        input::{Device as DispositivoInput, DeviceCapability, Libinput},
        rustix::fs::OFlags,
        wayland_server::backend::GlobalId,
    },
    utils::{DeviceFd, Transform},
    wayland::dmabuf::{DmabufFeedbackBuilder, DmabufState},
};

use crate::{
    render::{elementi, Elemento},
    state::CoreWm,
    Dati,
};

type Allocatore = GbmAllocator<DrmDeviceFd>;
type Esportatore = GbmFramebufferExporter<DrmDeviceFd>;

struct Schermo {
    output: Output,
    drm: DrmOutput<Allocatore, Esportatore, (), DrmDeviceFd>,
    globale: GlobalId,
    connettore: connector::Handle,
    /// Un fotogramma è in coda: si aspetta il vblank prima del prossimo.
    in_volo: bool,
    /// Un ridisegno è già programmato con un timer.
    programmato: bool,
}

pub struct Tty {
    pub session: LibSeatSession,
    pub renderer: GlesRenderer,
    gestore: DrmOutputManager<Allocatore, Esportatore, (), DrmDeviceFd>,
    schermi: HashMap<crtc::Handle, Schermo>,
    libinput: Libinput,
    attivo: bool,
    ciclo: LoopHandle<'static, Dati>,
    /// Piani hardware (cursore, overlay, scanout diretto): COREWM_PIANI=1.
    /// Spenti per prudenza: con alcuni driver lasciano scie e residui.
    piani: FrameFlags,
    /// COREWM_RIDISEGNO=pieno: ogni fotogramma ridisegna tutto lo schermo,
    /// senza fidarsi dell'età dei buffer (diagnosi di schermi rovinati).
    pieno: bool,
}

impl Tty {
    pub fn cambia_console(&mut self, n: i32) {
        if let Err(e) = self.session.change_vt(n) {
            tracing::warn!("cambio di console {n}: {e}");
        }
    }
}

fn configura_dispositivo(d: &mut DispositivoInput) {
    // touchpad: tocco = clic, come ci si aspetta su un portatile
    if d.has_capability(DeviceCapability::Pointer) && d.config_tap_finger_count() > 0 {
        let _ = d.config_tap_set_enabled(true);
        let _ = d.config_dwt_set_enabled(true);
    }
}

pub fn avvia(event_loop: &mut EventLoop<'static, Dati>, dati: &mut Dati) -> Result<(), Box<dyn Error>> {
    let (session, avvisi_sessione) =
        LibSeatSession::new().map_err(|e| format!("sessione libseat non disponibile ({e}): serve logind o seatd"))?;
    let seat = session.seat();
    tracing::info!("seat: {seat}");

    // GPU: COREWM_DRM, poi la primaria, poi la prima trovata
    let percorso: PathBuf = std::env::var_os("COREWM_DRM")
        .map(PathBuf::from)
        .or_else(|| primary_gpu(&seat).ok().flatten())
        .or_else(|| all_gpus(&seat).ok().and_then(|v| v.into_iter().next()))
        .ok_or("nessuna GPU trovata")?;
    tracing::info!("GPU: {}", percorso.display());
    let nodo = DrmNode::from_path(&percorso)?;
    let mut session_mut = session.clone();
    let fd = session_mut
        .open(&percorso, OFlags::RDWR | OFlags::CLOEXEC | OFlags::NOCTTY | OFlags::NONBLOCK)
        .map_err(|e| format!("apertura di {}: {e}", percorso.display()))?;
    let fd = DrmDeviceFd::new(DeviceFd::from(fd));
    if let Ok(d) = smithay::reexports::drm::Device::get_driver(&fd) {
        tracing::info!(
            "GPU {}: driver {} ({}), piani hardware {}, ridisegno {}",
            percorso.display(),
            d.name().to_string_lossy(),
            d.description().to_string_lossy(),
            if std::env::var("COREWM_PIANI").as_deref() == Ok("1") { "accesi" } else { "spenti" },
            if std::env::var("COREWM_RIDISEGNO").as_deref() == Ok("pieno") { "pieno" } else { "con danni" },
        );
    }
    let (drm, avvisi_drm) = DrmDevice::new(fd.clone(), true)?;
    let gbm = GbmDevice::new(fd)?;

    let display = unsafe { EGLDisplay::new(gbm.clone())? };
    let contesto = EGLContext::new(&display)?;
    let renderer = unsafe { GlesRenderer::new(contesto)? };
    let formati_render = renderer.egl_context().dmabuf_render_formats().clone();
    let nodo_render = nodo.node_with_type(NodeType::Render).and_then(|n| n.ok()).unwrap_or(nodo);
    let gestore = DrmOutputManager::new(
        drm,
        GbmAllocator::new(gbm.clone(), GbmBufferFlags::RENDERING | GbmBufferFlags::SCANOUT),
        GbmFramebufferExporter::new(gbm.clone(), Some(nodo_render)),
        Some(gbm),
        [Fourcc::Argb8888, Fourcc::Xrgb8888, Fourcc::Abgr8888, Fourcc::Xbgr8888],
        formati_render,
    );

    // formati per i client: memoria condivisa e buffer della GPU
    dati.shm_state.update_formats(renderer.shm_formats());
    let feedback = DmabufFeedbackBuilder::new(nodo_render.dev_id(), renderer.dmabuf_formats()).build()?;
    let mut dmabuf_state = DmabufState::new();
    let globale = dmabuf_state.create_global_with_default_feedback::<CoreWm>(&dati.display_handle, &feedback);
    dati.dmabuf = Some((dmabuf_state, globale));

    let mut libinput = Libinput::new_with_udev::<LibinputSessionInterface<LibSeatSession>>(session.clone().into());
    libinput
        .udev_assign_seat(&seat)
        .map_err(|_| format!("libinput: impossibile usare il seat {seat}"))?;

    let ciclo = event_loop.handle();
    dati.tty = Some(Box::new(Tty {
        session,
        renderer,
        gestore,
        schermi: HashMap::new(),
        libinput: libinput.clone(),
        attivo: true,
        ciclo: ciclo.clone(),
        piani: if std::env::var("COREWM_PIANI").as_deref() == Ok("1") { FrameFlags::DEFAULT } else { FrameFlags::empty() },
        pieno: std::env::var("COREWM_RIDISEGNO").as_deref() == Ok("pieno"),
    }));

    ciclo.insert_source(LibinputInputBackend::new(libinput), |mut ev, _, dati| {
        if let InputEvent::DeviceAdded { device } = &mut ev {
            configura_dispositivo(device);
        }
        dati.gestisci_input(ev);
    })?;

    ciclo.insert_source(avvisi_sessione, |ev, _, dati| match ev {
        EventoSessione::PauseSession => {
            tracing::info!("console lasciata: sessione in pausa");
            if let Some(t) = dati.tty.as_mut() {
                t.libinput.suspend();
                t.gestore.pause();
                t.attivo = false;
            }
        }
        EventoSessione::ActivateSession => {
            tracing::info!("console ripresa");
            if let Some(t) = dati.tty.as_mut() {
                if t.libinput.resume().is_err() {
                    tracing::warn!("libinput non riprende");
                }
                if let Err(e) = t.gestore.activate(false) {
                    tracing::warn!("riattivazione DRM: {e}");
                }
                t.attivo = true;
                for s in t.schermi.values_mut() {
                    s.in_volo = false;
                }
            }
            scansiona(dati);
        }
    })?;

    ciclo.insert_source(avvisi_drm, |ev, _, dati| match ev {
        DrmEvent::VBlank(crtc) => {
            if let Some(s) = dati.tty.as_mut().and_then(|t| t.schermi.get_mut(&crtc)) {
                if let Err(e) = s.drm.frame_submitted() {
                    tracing::warn!("vblank: {e}");
                }
                s.in_volo = false;
            }
            disegna(dati, crtc);
        }
        DrmEvent::Error(e) => tracing::warn!("DRM: {e}"),
    })?;

    // monitor collegati o scollegati a caldo
    let udev = UdevBackend::new(&seat)?;
    ciclo.insert_source(udev, move |ev, _, dati| {
        if let UdevEvent::Changed { device_id } = ev {
            if device_id == nodo.dev_id() {
                scansiona(dati);
            }
        }
    })?;

    scansiona(dati);
    if dati.space.outputs().next().is_none() {
        return Err("nessun monitor collegato".into());
    }
    Ok(())
}

/// Allinea le uscite ai connettori collegati.
fn scansiona(dati: &mut Dati) {
    let st = &mut *dati;
    let Some(mut t) = st.tty.take() else { return };
    let dh = st.display_handle.clone();

    let drm = t.gestore.device();
    let connessi: Vec<connector::Info> = drm
        .resource_handles()
        .map(|r| r.connectors().to_vec())
        .unwrap_or_default()
        .into_iter()
        .filter_map(|c| drm.get_connector(c, true).ok())
        .filter(|i| i.state() == connector::State::Connected && !i.modes().is_empty())
        .collect();

    // scollegati
    let via: Vec<crtc::Handle> = t
        .schermi
        .iter()
        .filter(|(_, s)| !connessi.iter().any(|c| c.handle() == s.connettore))
        .map(|(c, _)| *c)
        .collect();
    for c in via {
        if let Some(s) = t.schermi.remove(&c) {
            tracing::info!("monitor scollegato: {}", s.output.name());
            st.space.unmap_output(&s.output);
            dh.remove_global::<CoreWm>(s.globale);
        }
    }

    // nuovi
    for info in connessi {
        if t.schermi.values().any(|s| s.connettore == info.handle()) {
            continue;
        }
        let Some(crtc) = scegli_crtc(t.gestore.device(), &info, &t.schermi) else {
            tracing::warn!("nessun CRTC libero per {:?}", info.interface());
            continue;
        };
        let modo = info
            .modes()
            .iter()
            .find(|m| m.mode_type().contains(ModeTypeFlags::PREFERRED))
            .copied()
            .unwrap_or(info.modes()[0]);
        let nome = format!("{}-{}", info.interface().as_str(), info.interface_id());
        let (mm_l, mm_a) = info.size().unwrap_or((0, 0));
        let output = Output::new(
            nome.clone(),
            PhysicalProperties {
                size: (mm_l as i32, mm_a as i32).into(),
                subpixel: Subpixel::Unknown,
                make: "Core:WM".into(),
                model: nome.clone(),
            },
        );
        let modo_wl = ModoWl::from(modo);
        // i monitor si affiancano da sinistra a destra
        let x = st
            .space
            .outputs()
            .filter_map(|o| st.space.output_geometry(o))
            .map(|g| g.loc.x + g.size.w)
            .max()
            .unwrap_or(0);
        output.change_current_state(Some(modo_wl), Some(Transform::Normal), None, Some((x, 0).into()));
        output.set_preferred(modo_wl);
        let globale = output.create_global::<CoreWm>(&dh);
        st.space.map_output(&output, (x, 0));

        let elementi_vuoti: DrmOutputRenderElements<GlesRenderer, Elemento> = DrmOutputRenderElements::default();
        match t
            .gestore
            .initialize_output::<_, Elemento>(crtc, modo, &[info.handle()], &output, None, &mut t.renderer, &elementi_vuoti)
        {
            Ok(drm) => {
                tracing::info!("monitor: {nome} {}x{}@{}", modo_wl.size.w, modo_wl.size.h, modo_wl.refresh / 1000);
                t.schermi.insert(
                    crtc,
                    Schermo { output, drm, globale, connettore: info.handle(), in_volo: false, programmato: false },
                );
            }
            Err(e) => {
                tracing::warn!("monitor {nome} non inizializzato: {e}");
                st.space.unmap_output(&output);
                dh.remove_global::<CoreWm>(globale);
            }
        }
    }

    let crtc: Vec<crtc::Handle> = t.schermi.keys().copied().collect();
    st.tty = Some(t);
    for o in st.space.outputs().cloned().collect::<Vec<_>>() {
        layer_map_for_output(&o).arrange();
    }
    st.disponi();
    for c in crtc {
        disegna(dati, c);
    }
}

fn scegli_crtc(
    drm: &DrmDevice,
    info: &connector::Info,
    usati: &HashMap<crtc::Handle, Schermo>,
) -> Option<crtc::Handle> {
    let risorse = drm.resource_handles().ok()?;
    for enc in info.encoders() {
        let Ok(e) = drm.get_encoder(*enc) else { continue };
        for c in risorse.filter_crtcs(e.possible_crtcs()) {
            if !usati.contains_key(&c) {
                return Some(c);
            }
        }
    }
    None
}

/// Disegna un monitor; se non c'è nulla di nuovo riprova dopo circa un fotogramma.
fn disegna(dati: &mut Dati, crtc: crtc::Handle) {
    let st = &mut *dati;
    let Some(mut t) = st.tty.take() else { return };
    let mut riprova = false;
    if t.attivo {
        if let Some(s) = t.schermi.get_mut(&crtc) {
            s.programmato = false;
            if !s.in_volo {
                let output = s.output.clone();
                let el = elementi(&mut t.renderer, st, &output, true);
                let fondo = st.tema.fondo.f32();
                if t.pieno {
                    s.drm.reset_buffers();
                }
                let esito = s.drm.render_frame(&mut t.renderer, &el, fondo, t.piani);
                let danno = matches!(&esito, Ok(r) if !r.is_empty);
                match esito {
                    Ok(r) if !r.is_empty => match s.drm.queue_frame(()) {
                        Ok(()) => s.in_volo = true,
                        Err(e) => {
                            tracing::warn!("fotogramma non accodato: {e}");
                            riprova = true;
                        }
                    },
                    Ok(_) => riprova = true,
                    Err(e) => {
                        tracing::warn!("disegno: {e}");
                        riprova = true;
                    }
                }
                crate::screencopy::esegui(&mut t.renderer, st, &output, danno);
                // i client ridisegnano al ritmo del monitor
                let tempo = st.avvio.elapsed();
                for w in st.space.elements_for_output(&output) {
                    w.send_frame(&output, tempo, Some(Duration::ZERO), |_, _| Some(output.clone()));
                }
                for l in layer_map_for_output(&output).layers() {
                    l.send_frame(&output, tempo, Some(Duration::ZERO), |_, _| Some(output.clone()));
                }
                st.frame_extra(&output, tempo);
            }
            if riprova && !s.programmato {
                s.programmato = true;
                let intervallo = s
                    .output
                    .current_mode()
                    .map(|m| Duration::from_micros(1_000_000_000 / m.refresh.max(1) as u64))
                    .unwrap_or(Duration::from_millis(16));
                let _ = t.ciclo.insert_source(Timer::from_duration(intervallo), move |_, _, dati| {
                    disegna(dati, crtc);
                    TimeoutAction::Drop
                });
            }
        }
    }
    st.tty = Some(t);
    st.space.refresh();
    st.popups.cleanup();
    for o in st.space.outputs().cloned().collect::<Vec<_>>() {
        layer_map_for_output(&o).cleanup();
    }
    let _ = st.display_handle.flush_clients();
}
