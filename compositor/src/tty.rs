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
        allocator::dmabuf::Dmabuf,
        renderer::{
            gles::{GlesRenderer, GlesTexture},
            pixman::PixmanRenderer,
            Bind, ExportMem, ImportAll, ImportDma, ImportMem, ImportMemWl, Offscreen, Renderer, Texture,
        },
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
        input::Libinput,
        rustix::fs::OFlags,
        wayland_server::backend::GlobalId,
    },
    utils::{DeviceFd, Transform},
    wayland::dmabuf::{DmabufFeedbackBuilder, DmabufState},
};

use crate::{
    render::{elementi, ElementoUscita as Elemento},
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
    /// Numero del timer valido: un timer più vecchio, quando scatta, non fa niente.
    giro: u64,
    /// Fotogrammi di fila senza niente da ridisegnare: oltre SOGLIA_RIPOSO il
    /// controllo passa da ogni refresh a ogni INTERVALLO_RIPOSO, finché un
    /// commit, l'input o un comando IPC non lo risvegliano (vedi sveglia).
    vuoti: u32,
    /// COREWM_DEBUG_COMMITS=1: chiamate, fotogrammi, tempo e danni degli ultimi 5 s.
    misura: Misura,
    /// Solo con pixman: copia dello schermo in memoria normale.
    ombra: Option<Ombra>,
    /// Filtro colore con OpenGL (accessibilità): texture e shader del monitor.
    filtro: Option<crate::filtro::FiltroGl>,
    /// Modi DRM del connettore, nello stesso ordine di quelli dell'Output.
    modi_drm: Vec<smithay::reexports::drm::control::Mode>,
    /// Spento dalla configurazione dei monitor: niente disegno, CRTC spento.
    spento: bool,
    /// A riposo (DPMS): CRTC spento, ma il monitor resta nella disposizione.
    riposo: bool,
    /// Scollegato mentre era a riposo: molti monitor DisplayPort in standby
    /// spariscono dal connettore e ricompaiono al risveglio. L'uscita resta
    /// (finestre al loro posto, schermata di blocco della shell ancora lì) e al
    /// ritorno del connettore si riprende la stessa.
    dormiente: bool,
    /// Risvegliato da dormiente: fin quando si aspetta che il connettore torni.
    attesa_ritorno: Option<std::time::Instant>,
    /// Livelli della shell (nome, ingombro) all'ultimo fotogramma: quando un
    /// pannello compare o sparisce si ridisegna tutto lo schermo per qualche
    /// fotogramma, così nessuna zona resta indietro.
    firma_livelli: Vec<(String, smithay::utils::Rectangle<i32, smithay::utils::Logical>)>,
    pieni: u8,
    /// Quando è partito il fotogramma in volo: se il vblank non arriva (dopo
    /// una sospensione, un reset del collegamento) il disegno non si ferma.
    accodato: Option<std::time::Instant>,
}

/// Disegno software in due tempi. La memoria video delle schede emulate
/// (bochs, qxl, cirrus) è lentissima da rileggere, e pixman la rilegge per
/// ogni fusione: si disegna quindi in memoria normale, tenendo conto delle
/// sole zone cambiate, e sullo schermo si copiano solo quelle.
pub struct Ombra {
    img: smithay::reexports::pixman::Image<'static, 'static>,
    danni: smithay::backend::renderer::damage::OutputDamageTracker,
    pub buf: smithay::backend::renderer::element::memory::MemoryRenderBuffer,
    pub dim: (i32, i32),
    pub scala: f64,
    /// Rotazione del monitor: l'ombra è già nel verso del buffer di scansione.
    pub verso: Transform,
}

impl Ombra {
    pub fn nuova(r: &mut PixmanRenderer, dim: (i32, i32), scala: f64, verso: Transform) -> Option<Ombra> {
        use smithay::utils::{Physical, Rectangle as R, Size};
        let img = Offscreen::<smithay::reexports::pixman::Image<'static, 'static>>::create_buffer(r, Fourcc::Xrgb8888, (dim.0, dim.1).into()).ok()?;
        Some(Ombra {
            img,
            danni: smithay::backend::renderer::damage::OutputDamageTracker::new(Size::<i32, Physical>::from(dim), scala, verso),
            buf: smithay::backend::renderer::element::memory::MemoryRenderBuffer::new(
                Fourcc::Xrgb8888,
                (dim.0, dim.1),
                1,
                verso,
                Some(vec![R::from_size((dim.0, dim.1).into())]),
            ),
            dim,
            scala,
            verso,
        })
    }
}

/// Motore di disegno: OpenGL ES sulla GPU, oppure pixman in software per le
/// macchine senza GPU (VM con display standard, schede senza 3D, simpledrm).
pub enum Motore {
    Gles(GlesRenderer),
    Pixman(PixmanRenderer),
}

impl Motore {
    pub fn importa_dmabuf(&mut self, d: &Dmabuf) -> bool {
        match self {
            Motore::Gles(r) => r.import_dmabuf(d, None).is_ok(),
            Motore::Pixman(r) => r.import_dmabuf(d, None).is_ok(),
        }
    }
}

/// Driver DRM senza accelerazione 3D: con questi si disegna in software.
const DRIVER_SENZA_3D: &[&str] = &[
    "bochs-drm", "bochs", "cirrus", "cirrus-qemu", "qxl", "vboxvideo", "vmwgfx-nogl", "simpledrm", "efidrm", "vesadrm",
    "ofdrm", "hyperv_drm", "ast", "mgag200", "udl", "gud", "vkms", "xen", "tidss",
];

/// Il nome del renderer OpenGL dice se la "GPU" è in realtà la CPU.
fn gl_software(r: &mut GlesRenderer) -> Option<String> {
    use smithay::backend::renderer::gles::ffi;
    let nome = r
        .with_context(|gl| unsafe {
            let p = gl.GetString(ffi::RENDERER);
            if p.is_null() {
                String::new()
            } else {
                std::ffi::CStr::from_ptr(p as *const _).to_string_lossy().into_owned()
            }
        })
        .ok()?;
    let n = nome.to_lowercase();
    (n.contains("llvmpipe") || n.contains("softpipe") || n.contains("swrast") || n.contains("lavapipe")).then_some(nome)
}

pub struct Tty {
    pub session: LibSeatSession,
    pub renderer: Motore,
    gestore: DrmOutputManager<Allocatore, Esportatore, (), DrmDeviceFd>,
    schermi: HashMap<crtc::Handle, Schermo>,
    libinput: Libinput,
    attivo: bool,
    ciclo: LoopHandle<'static, Dati>,
    /// Piani hardware. Di base solo il piano del cursore: muovere il mouse
    /// sposta il piano senza ricomporre lo schermo con OpenGL (prima ogni
    /// movimento era un fotogramma composto, un terzo di core con un mouse
    /// veloce). Overlay e scanout diretto restano spenti per prudenza (con
    /// alcuni driver lasciano scie e residui): COREWM_PLANES=1 li accende,
    /// COREWM_PLANES=0 spegne anche il cursore.
    piani: FrameFlags,
    /// COREWM_REDRAW=full: ogni fotogramma ridisegna tutto lo schermo,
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

pub fn avvia(event_loop: &mut EventLoop<'static, Dati>, dati: &mut Dati) -> Result<(), Box<dyn Error>> {
    let (session, avvisi_sessione) =
        LibSeatSession::new().map_err(|e| format!("sessione libseat non disponibile ({e}): serve logind o seatd"))?;
    let seat = session.seat();
    // la console è quella da cui si è partiti: corewm-session fissa
    // XDG_SESSION_ID sulla sessione di quella console
    tracing::info!(
        "seat: {seat}, sessione logind: {}, console: {}",
        std::env::var("XDG_SESSION_ID").unwrap_or_else(|_| "?".into()),
        std::env::var("XDG_VTNR").map(|v| format!("tty{v}")).unwrap_or_else(|_| "?".into())
    );

    // GPU: COREWM_DRM, poi la primaria, poi la prima trovata
    let percorso: PathBuf = std::env::var_os("COREWM_DRM")
        .map(PathBuf::from)
        .or_else(|| primary_gpu(&seat).ok().flatten())
        .or_else(|| all_gpus(&seat).ok().and_then(|v| v.into_iter().next()))
        .ok_or("no GPU found")?;
    tracing::info!("GPU: {}", percorso.display());
    let nodo = DrmNode::from_path(&percorso)?;
    let mut session_mut = session.clone();
    let fd = session_mut
        .open(&percorso, OFlags::RDWR | OFlags::CLOEXEC | OFlags::NOCTTY | OFlags::NONBLOCK)
        .map_err(|e| format!("apertura di {}: {e}", percorso.display()))?;
    let fd = DrmDeviceFd::new(DeviceFd::from(fd));
    let driver = smithay::reexports::drm::Device::get_driver(&fd)
        .map(|d| d.name().to_string_lossy().into_owned())
        .unwrap_or_default();
    let (drm, avvisi_drm) = DrmDevice::new(fd.clone(), true)?;
    let gbm = GbmDevice::new(fd)?;

    // motore di disegno: COREWM_RENDERER=gles|pixman, altrimenti si sceglie da sé
    let scelta = std::env::var("COREWM_RENDERER").unwrap_or_default();
    let prova_gles = || -> Result<GlesRenderer, Box<dyn Error>> {
        let display = unsafe { EGLDisplay::new(gbm.clone())? };
        let contesto = EGLContext::new(&display)?;
        Ok(unsafe { GlesRenderer::new(contesto)? })
    };
    let mut motivo = String::new();
    let renderer = if scelta == "pixman" {
        motivo = "COREWM_RENDERER=pixman".into();
        None
    } else if scelta != "gles" && DRIVER_SENZA_3D.contains(&driver.as_str()) {
        motivo = format!("driver {driver} senza 3D");
        None
    } else {
        match prova_gles() {
            Ok(mut r) => match gl_software(&mut r) {
                Some(nome) if scelta != "gles" => {
                    motivo = format!("OpenGL solo in software ({nome})");
                    None
                }
                _ => Some(r),
            },
            Err(e) => {
                motivo = format!("OpenGL non disponibile ({e})");
                None
            }
        }
    };
    let renderer = match renderer {
        Some(r) => Motore::Gles(r),
        None => Motore::Pixman(PixmanRenderer::new().map_err(|e| format!("pixman: {e}"))?),
    };
    let (formati_render, formati_shm, formati_dma) = match &renderer {
        Motore::Gles(r) => (r.egl_context().dmabuf_render_formats().clone(), r.shm_formats().collect::<Vec<_>>(), r.dmabuf_formats()),
        Motore::Pixman(r) => (r.dmabuf_formats(), r.shm_formats().collect::<Vec<_>>(), r.dmabuf_formats()),
    };
    // con pixman (VM, schede senza 3D) niente piani: il cursore hardware
    // delle schede emulate è proprio quello che lascia residui
    let piani = match crate::env_var("COREWM_PLANES", "COREWM_PIANI").as_deref() {
        Some("1") => FrameFlags::DEFAULT,
        Some("0") => FrameFlags::empty(),
        _ if matches!(renderer, Motore::Gles(_)) => FrameFlags::ALLOW_CURSOR_PLANE_SCANOUT,
        _ => FrameFlags::empty(),
    };
    let pieno_env = matches!(crate::env_var("COREWM_REDRAW", "COREWM_RIDISEGNO").as_deref(), Some("full") | Some("pieno"));
    tracing::info!(
        "GPU {}: driver {driver}, disegno {}{}, piani hardware {}, ridisegno {}",
        percorso.display(),
        if matches!(renderer, Motore::Gles(_)) { "OpenGL ES" } else { "software (pixman)" },
        if motivo.is_empty() { String::new() } else { format!(": {motivo}") },
        if piani == FrameFlags::DEFAULT {
            "accesi"
        } else if piani.is_empty() {
            "spenti"
        } else {
            "solo il cursore"
        },
        if pieno_env { "pieno" } else { "con danni" },
    );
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
    dati.shm_state.update_formats(formati_shm);
    // Senza GPU niente dmabuf: Mesa (llvmpipe) li alloca nella memoria video
    // emulata e pixman li rileggerebbe da lì, lento e a volte a metà
    // (elementi che spariscono). I client passano alla memoria condivisa.
    if matches!(renderer, Motore::Gles(_)) {
        let feedback = DmabufFeedbackBuilder::new(nodo_render.dev_id(), formati_dma).build()?;
        let mut dmabuf_state = DmabufState::new();
        let globale = dmabuf_state.create_global_with_default_feedback::<CoreWm>(&dati.display_handle, &feedback);
        dati.dmabuf = Some((dmabuf_state, globale));
    } else {
        let _ = formati_dma;
    }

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
        piani,
        pieno: pieno_env,
    }));

    ciclo.insert_source(LibinputInputBackend::new(libinput), |mut ev, _, dati| {
        let _l = crate::state::Lento::nuovo("input");
        match &mut ev {
            InputEvent::DeviceAdded { device } => {
                // impostazioni di [input] (velocità, tocco, mancini…), anche dopo
                crate::impostazioni_input::configura(device, &dati.input);
                // una tastiera collegata dopo prende i LED attuali
                if device.has_capability(smithay::reexports::input::DeviceCapability::Keyboard) {
                    device.led_update(dati.led);
                }
                dati.dispositivi.push(device.clone());
            }
            InputEvent::DeviceRemoved { device } => {
                dati.dispositivi.retain(|d| d != device);
            }
            _ => {}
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
                    // tornando sulla console i buffer possono essere stati
                    // sovrascritti da un altro compositore: tutto da rifare
                    s.drm.reset_buffers();
                    s.ombra = None;
                    s.pieni = 3;
                    s.programmato = false;
                }
            }
            scansiona(dati);
            // le app attivate da D-Bus/systemd devono tornare ad aprirsi qui
            if dati.sessione {
                crate::sessione::importa_ambiente(dati);
            }
        }
    })?;

    ciclo.insert_source(avvisi_drm, |ev, _, dati| match ev {
        DrmEvent::VBlank(crtc) => {
            let _l = crate::state::Lento::nuovo("vblank e disegno");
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

    // Sorveglianza del disegno, ogni mezzo secondo:
    // - un fotogramma in volo da troppo (il vblank non è arrivato: succede
    //   dopo una sospensione o un reset del collegamento) non deve fermare
    //   il disegno di quel monitor per sempre;
    // - il ritorno da una sospensione (l'orologio di avvio, che conta anche
    //   il sonno, va avanti più di quello monotono) rifà tutto: DRM, monitor,
    //   fotogrammi pieni, e i client ridisegnano.
    let mut scarto = scarto_sonno();
    ciclo.insert_source(Timer::from_duration(Duration::from_millis(500)), move |_, _, dati| {
        let _l = crate::state::Lento::nuovo("sorveglianza del disegno");
        let ora = scarto_sonno();
        if ora - scarto > 2.0 {
            tracing::info!("ritorno dalla sospensione ({:.0} s): ridisegno tutto", ora - scarto);
            riprendi(dati);
        }
        scarto = ora;
        let fermi: Vec<crtc::Handle> = dati
            .tty
            .as_mut()
            .map(|t| {
                let attivo = t.attivo;
                t.schermi
                    .iter_mut()
                    .filter(|(_, s)| {
                        attivo && !s.spento && s.in_volo && s.accodato.map(|a| a.elapsed() > Duration::from_millis(500)).unwrap_or(true)
                    })
                    .map(|(c, s)| {
                        tracing::warn!("{}: vblank mancato, il disegno riparte", s.output.name());
                        s.in_volo = false;
                        s.programmato = false;
                        s.drm.reset_buffers();
                        s.pieni = 3;
                        *c
                    })
                    .collect()
            })
            .unwrap_or_default();
        for c in fermi {
            disegna(dati, c);
        }
        // monitor dormienti risvegliati: si riguardano i connettori finché
        // tornano o finisce l'attesa
        let in_attesa = dati.tty.as_ref().map(|t| t.schermi.values().any(|s| s.dormiente && s.attesa_ritorno.is_some())).unwrap_or(false);
        if in_attesa {
            scansiona(dati);
        }
        TimeoutAction::ToDuration(Duration::from_millis(500))
    })?;

    // monitor collegati o scollegati a caldo. Alcuni driver mandano eventi
    // «change» anche senza che cambi nulla (sondaggi periodici delle porte,
    // risparmio energetico della GPU): prima si guarda lo stato già noto al
    // kernel, senza sondare le porte (che può fermare tutto per decine di ms
    // per porta); la scansione completa solo se un connettore è cambiato.
    let mut noti = stato_connettori(dati);
    let udev = UdevBackend::new(&seat)?;
    ciclo.insert_source(udev, move |ev, _, dati| {
        if let UdevEvent::Changed { device_id } = ev {
            if device_id == nodo.dev_id() {
                let _l = crate::state::Lento::nuovo("evento udev della GPU");
                let ora = stato_connettori(dati);
                if ora != noti || ora.is_empty() {
                    scansiona(dati);
                    noti = stato_connettori(dati);
                }
            }
        }
    })?;

    scansiona(dati);
    if dati.space.outputs().next().is_none() {
        return Err("no monitor connected".into());
    }
    Ok(())
}

/// Quanto un monitor scollegato a riposo ha, dopo il risveglio, per ricomparire.
const ATTESA_RITORNO: Duration = Duration::from_secs(10);

/// Quanto il sistema ha dormito finora: /proc/uptime (CLOCK_BOOTTIME, conta
/// anche la sospensione) meno il tempo monotono (che non la conta).
fn scarto_sonno() -> f64 {
    static INIZIO: std::sync::OnceLock<(std::time::Instant, f64)> = std::sync::OnceLock::new();
    let su = || {
        std::fs::read_to_string("/proc/uptime")
            .ok()
            .and_then(|t| t.split_whitespace().next().and_then(|x| x.parse::<f64>().ok()))
            .unwrap_or(0.0)
    };
    let (t0, u0) = *INIZIO.get_or_init(|| (std::time::Instant::now(), su()));
    (su() - u0) - t0.elapsed().as_secs_f64()
}

/// Dopo una sospensione: il DRM si riprende come al rientro sulla console,
/// i buffer si rifanno, i monitor si ricontrollano (alcuni si sono
/// scollegati e ricollegati) e ogni schermo si ridisegna per intero; i
/// client ricevono i loro fotogrammi e ridisegnano.
fn riprendi(dati: &mut Dati) {
    let crtc: Vec<crtc::Handle> = match dati.tty.as_mut() {
        Some(t) if t.attivo => {
            if let Err(e) = t.gestore.activate(false) {
                tracing::warn!("riattivazione DRM dopo la sospensione: {e}");
            }
            for s in t.schermi.values_mut() {
                s.in_volo = false;
                s.programmato = false;
                s.drm.reset_buffers();
                s.ombra = None;
                s.pieni = 3;
                // il ritorno sulla console è attività: i monitor si risvegliano
                s.riposo = false;
            }
            t.schermi.keys().copied().collect()
        }
        _ => return,
    };
    scansiona(dati);
    dati.attivita();
    for o in dati.uscite_note.clone() {
        layer_map_for_output(&o).arrange();
    }
    dati.disponi();
    for c in crtc {
        disegna(dati, c);
    }
}

/// Lo stato dei connettori come lo sa già il kernel (senza sondare le porte):
/// connettore, collegato, numero di modi.
fn stato_connettori(dati: &Dati) -> Vec<(u32, bool, usize)> {
    let Some(t) = dati.tty.as_ref() else { return Vec::new() };
    let drm = t.gestore.device();
    let mut v: Vec<(u32, bool, usize)> = drm
        .resource_handles()
        .map(|r| r.connectors().to_vec())
        .unwrap_or_default()
        .into_iter()
        .filter_map(|c| drm.get_connector(c, false).ok())
        .map(|i| (u32::from(i.handle()), i.state() == connector::State::Connected, i.modes().len()))
        .collect();
    v.sort();
    v
}

/// Allinea le uscite ai connettori collegati.
fn scansiona(dati: &mut Dati) {
    let _l = crate::state::Lento::nuovo("monitor: controllo dei connettori");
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
    // monitor che restano collegati: se se ne va l'ultimo, resta in attesa
    // (senza monitor la shell si chiude e la sessione bloccata resta senza
    // schermata di sblocco)
    let mut rimasti = t.schermi.iter().filter(|(c, s)| !via.contains(c) && !s.dormiente).count();
    for c in via {
        // a riposo: si aspetta che torni (vedi Schermo::dormiente)
        if let Some(s) = t.schermi.get_mut(&c) {
            let in_attesa = s.dormiente && s.attesa_ritorno.map(|t| std::time::Instant::now() < t).unwrap_or(false);
            let ultimo = rimasti == 0 && !s.spento;
            if st.alimentazione.riposo.contains(&s.output.name()) || in_attesa || ultimo {
                if ultimo {
                    rimasti += 1;
                }
                if !s.dormiente {
                    tracing::info!("monitor {} scollegato (a riposo o ultimo): resta in attesa del ritorno", s.output.name());
                    s.dormiente = true;
                }
                continue;
            }
        }
        if let Some(s) = t.schermi.remove(&c) {
            tracing::info!("monitor scollegato: {}", s.output.name());
            st.specchi.remove(&s.output.name());
            st.space.unmap_output(&s.output);
            st.uscite_note.retain(|o| o != &s.output);
            dh.remove_global::<CoreWm>(s.globale);
        }
    }

    // nuovi (gli specchi si sistemano alla fine, quando ci sono le sorgenti)
    let mut specchi_voluti: Vec<(Output, String)> = Vec::new();
    for info in connessi {
        if t.schermi.values().any(|s| s.connettore == info.handle() && !s.dormiente) {
            continue;
        }
        // un monitor dormiente che torna: stessa uscita, DRM rifatto
        let nome_c = format!("{}-{}", info.interface().as_str(), info.interface_id());
        if let Some(c) = t.schermi.iter().find(|(_, s)| s.dormiente && s.output.name() == nome_c).map(|(c, _)| *c) {
            let mut vecchio = t.schermi.remove(&c).expect("schermo dormiente");
            let modo = vecchio
                .output
                .current_mode()
                .and_then(|m| info.modes().iter().find(|x| ModoWl::from(**x) == m).copied())
                .or_else(|| info.modes().iter().find(|m| m.mode_type().contains(ModeTypeFlags::PREFERRED)).copied())
                .unwrap_or(info.modes()[0]);
            // il compositore DRM vecchio libera il CRTC prima di rifarlo
            let _ = vecchio.drm.with_compositor(|c| c.clear());
            let crtc = scegli_crtc(t.gestore.device(), &info, &t.schermi).unwrap_or(c);
            let rifatto = match &mut t.renderer {
                Motore::Gles(r) => inizializza(&mut t.gestore, crtc, modo, info.handle(), &vecchio.output, r),
                Motore::Pixman(r) => inizializza(&mut t.gestore, crtc, modo, info.handle(), &vecchio.output, r),
            };
            match rifatto {
                Ok(drm) => {
                    tracing::info!("monitor {} ricollegato", vecchio.output.name());
                    vecchio.drm = drm;
                    vecchio.connettore = info.handle();
                    vecchio.modi_drm = info.modes().to_vec();
                    vecchio.dormiente = false;
                    vecchio.attesa_ritorno = None;
                    vecchio.in_volo = false;
                    vecchio.programmato = false;
                    vecchio.ombra = None;
                    vecchio.accodato = None;
                    vecchio.pieni = 3;
                    if vecchio.riposo || vecchio.spento {
                        let _ = vecchio.drm.with_compositor(|c| c.clear());
                    }
                    t.schermi.insert(crtc, vecchio);
                }
                Err(e) => {
                    tracing::warn!("monitor {} non ripreso: {e}", vecchio.output.name());
                    st.specchi.remove(&vecchio.output.name());
                    st.space.unmap_output(&vecchio.output);
                    st.uscite_note.retain(|o| o != &vecchio.output);
                    dh.remove_global::<CoreWm>(vecchio.globale);
                }
            }
            continue;
        }
        let Some(crtc) = scegli_crtc(t.gestore.device(), &info, &t.schermi) else {
            tracing::warn!("nessun CRTC libero per {:?}", info.interface());
            continue;
        };
        let preferito = info
            .modes()
            .iter()
            .find(|m| m.mode_type().contains(ModeTypeFlags::PREFERRED))
            .copied()
            .unwrap_or(info.modes()[0]);
        let nome = format!("{}-{}", info.interface().as_str(), info.interface_id());
        // configurazione ricordata in monitor.toml (wlr-randr, wdisplays…)
        let ricordata = crate::uscite::ricordata(&nome);
        let modi_wl: Vec<ModoWl> = info.modes().iter().map(|m| ModoWl::from(*m)).collect();
        let modo = ricordata
            .as_ref()
            .and_then(|r| r.modo)
            .and_then(|m| crate::uscite::scegli_modo(&modi_wl, m))
            .and_then(|m| modi_wl.iter().position(|x| *x == m))
            .map(|i| info.modes()[i])
            .unwrap_or(preferito);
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
        for m in &modi_wl {
            output.add_mode(*m);
        }
        output.change_current_state(
            Some(modo_wl),
            Some(ricordata.as_ref().and_then(|r| r.rotazione).unwrap_or(Transform::Normal)),
            ricordata.as_ref().and_then(|r| r.scala).map(smithay::output::Scale::Fractional),
            None,
        );
        output.set_preferred(ModoWl::from(preferito));
        // scala: monitor.toml, corewm.toml o dai DPI (millimetri dell'EDID)
        let scala = st.scala_per(&output);
        tracing::info!("monitor {nome}: {mm_l}×{mm_a} mm, scala {scala}");
        output.change_current_state(None, None, Some(smithay::output::Scale::Fractional(scala)), None);
        // posizione: quella ricordata, se non copre un altro monitor;
        // altrimenti accanto agli altri, dal lato scelto per i nuovi
        let lato = match st.monitor_generale.nuovi {
            crate::uscite::Nuovi::Duplica => crate::uscite::Nuovi::Destra,
            l => l,
        };
        let pos = match ricordata.as_ref().and_then(|r| r.posizione) {
            Some(p) if !st.si_sovrappone(&output, p) => p,
            Some(_) => st.posto_libero(&output, crate::uscite::Nuovi::Destra),
            None => st.posto_libero(&output, lato),
        };
        output.change_current_state(None, None, None, Some(pos.into()));
        match ricordata.as_ref().and_then(|r| r.specchio.clone()).filter(|s| !s.is_empty()) {
            Some(src) => specchi_voluti.push((output.clone(), src)),
            None if ricordata.is_none() && st.monitor_generale.nuovi == crate::uscite::Nuovi::Duplica => {
                if let Some(p) = st.primario() {
                    specchi_voluti.push((output.clone(), p.name()));
                }
            }
            None => {}
        }
        let globale = output.create_global::<CoreWm>(&dh);
        st.space.map_output(&output, pos);

        let iniziato = match &mut t.renderer {
            Motore::Gles(r) => inizializza(&mut t.gestore, crtc, modo, info.handle(), &output, r),
            Motore::Pixman(r) => inizializza(&mut t.gestore, crtc, modo, info.handle(), &output, r),
        };
        match iniziato {
            Ok(drm) => {
                tracing::info!("monitor: {nome} {}x{}@{}", modo_wl.size.w, modo_wl.size.h, modo_wl.refresh / 1000);
                // è arrivato un altro monitor: quelli rimasti in attesa solo
                // perché erano gli ultimi (non a riposo) se ne vanno davvero
                let fantasmi: Vec<crtc::Handle> = t
                    .schermi
                    .iter()
                    .filter(|(_, s)| s.dormiente && s.attesa_ritorno.is_none() && !st.alimentazione.riposo.contains(&s.output.name()))
                    .map(|(c, _)| *c)
                    .collect();
                for c in fantasmi {
                    if let Some(s) = t.schermi.remove(&c) {
                        tracing::info!("monitor scollegato: {}", s.output.name());
                        st.specchi.remove(&s.output.name());
                        st.space.unmap_output(&s.output);
                        st.uscite_note.retain(|o| o != &s.output);
                        dh.remove_global::<CoreWm>(s.globale);
                    }
                }
                let spento = ricordata.as_ref().map(|r| !r.attivo).unwrap_or(false);
                if !st.uscite_note.contains(&output) {
                    st.uscite_note.push(output.clone());
                }
                if spento {
                    tracing::info!("monitor {nome} spento come da monitor.toml");
                    let _ = drm.with_compositor(|c| c.clear());
                    st.space.unmap_output(&output);
                }
                t.schermi.insert(
                    crtc,
                    Schermo {
                        output,
                        drm,
                        globale,
                        connettore: info.handle(),
                        in_volo: false,
                        programmato: false,
                        giro: 0,
                        vuoti: 0,
                        misura: Misura::default(),
                        ombra: None,
                        filtro: None,
                        modi_drm: info.modes().to_vec(),
                        spento,
                        riposo: false,
                        dormiente: false,
                        attesa_ritorno: None,
                        firma_livelli: Vec::new(),
                        pieni: 2,
                        accodato: None,
                    },
                );
            }
            Err(e) => {
                tracing::warn!("monitor {nome} non inizializzato: {e}");
                st.space.unmap_output(&output);
                dh.remove_global::<CoreWm>(globale);
            }
        }
    }

    // mai senza monitor: se monitor.toml li spegne tutti, si riaccende il primo
    if st.space.outputs().next().is_none() {
        if let Some(s) = t.schermi.values_mut().next() {
            tracing::warn!("nessun monitor acceso: riaccendo {}", s.output.name());
            s.spento = false;
            st.space.map_output(&s.output, s.output.current_location());
        }
    }
    let crtc: Vec<crtc::Handle> = t.schermi.keys().copied().collect();
    st.tty = Some(t);
    // specchi: ora che le sorgenti sono nello spazio
    for (o, src) in specchi_voluti {
        if o.name() != src && st.space.outputs().any(|x| x.name() == src) && !st.specchi.contains_key(&src) {
            tracing::info!("monitor {} duplica {src}", o.name());
            st.space.unmap_output(&o);
            st.specchi.insert(o.name(), src);
        }
    }
    // specchi orfani, principale perduto, nessun monitor acceso: si ripara
    st.ripara_uscite();
    for c in crtc {
        disegna(dati, c);
    }
}

fn inizializza<R>(
    gestore: &mut DrmOutputManager<Allocatore, Esportatore, (), DrmDeviceFd>,
    crtc: crtc::Handle,
    modo: smithay::reexports::drm::control::Mode,
    connettore: connector::Handle,
    output: &Output,
    r: &mut R,
) -> Result<DrmOutput<Allocatore, Esportatore, (), DrmDeviceFd>, String>
where
    R: Renderer + Bind<Dmabuf> + ImportAll + ImportMem,
    R::TextureId: Texture + Clone + Send + 'static,
    R::Error: Send + Sync + 'static,
{
    let vuoti: DrmOutputRenderElements<R, Elemento<R>> = DrmOutputRenderElements::default();
    gestore
        .initialize_output::<_, Elemento<R>>(crtc, modo, &[connettore], output, None, r, &vuoti)
        .map_err(|e| e.to_string())
}

/// Disegna e accoda un fotogramma; vero se va ritentato più tardi.
fn fotogramma<R, T>(r: &mut R, s: &mut Schermo, st: &mut CoreWm, output: &Output, piani: FrameFlags, pieno: bool) -> bool
where
    R: Renderer + Bind<Dmabuf> + ImportAll + ImportMem + Offscreen<T> + Bind<T> + ExportMem + 'static,
    R::TextureId: Texture + Clone + Send + 'static,
    R::Error: Send + Sync + 'static,
{
    let el = elementi(r, st, output, true);
    let fondo = st.tema.fondo.f32();
    if pieno {
        s.drm.reset_buffers();
    }
    let esito = s.drm.render_frame(r, &el, fondo, piani);
    let danno = matches!(&esito, Ok(e) if !e.is_empty);

    let riprova = match esito {
        Ok(e) if !e.is_empty => match s.drm.queue_frame(()) {
            Ok(()) => {
                s.in_volo = true;
                s.accodato = Some(std::time::Instant::now());
                false
            }
            Err(e) => {
                tracing::warn!("fotogramma non accodato: {e}");
                true
            }
        },
        Ok(_) => true,
        Err(e) => {
            tracing::warn!("disegno: {e}");
            true
        }
    };
    drop(el);
    crate::screencopy::esegui::<R, T>(r, st, output, danno);
    riprova
}

/// Fotogramma con il filtro colore (OpenGL): il monitor in una texture,
/// poi sullo schermo attraverso lo shader. Vero se va ritentato più tardi.
fn fotogramma_filtro(r: &mut GlesRenderer, s: &mut Schermo, st: &mut CoreWm, output: &Output, piani: FrameFlags, pieno: bool) -> bool {
    let dim = output.current_mode().map(|m| m.size).unwrap_or_else(|| (1, 1).into());
    // la texture sta nel verso del monitor ruotato, come il buffer di scansione
    let dim = output.current_transform().transform_size(dim);
    let scala = output.current_scale().fractional_scale();
    if s.filtro.as_ref().map(|f| !f.adatto(dim, scala)).unwrap_or(true) {
        match crate::filtro::FiltroGl::nuovo(r, dim, scala) {
            Ok(f) => s.filtro = Some(f),
            Err(e) => {
                tracing::warn!("{e}: niente filtro");
                return fotogramma::<_, GlesTexture>(r, s, st, output, piani, pieno);
            }
        }
    }
    let el = elementi(r, st, output, true);
    let fondo = st.tema.fondo.f32();
    let logico = st.space.output_geometry(output).map(|g| g.size).unwrap_or_else(|| (1, 1).into());
    let filtro = st.filtro_attivo();
    let f = s.filtro.as_mut().unwrap();
    if pieno {
        f.rinnova();
        s.drm.reset_buffers();
    }
    let schermo = match f.disegna(r, &el, fondo, filtro, logico) {
        Ok(e) => vec![e],
        Err(e) => {
            tracing::warn!("{e}");
            return true;
        }
    };
    drop(el);
    let esito = s.drm.render_frame(r, &schermo, fondo, piani);
    let danno = matches!(&esito, Ok(e) if !e.is_empty);
    let riprova = match esito {
        Ok(e) if !e.is_empty => match s.drm.queue_frame(()) {
            Ok(()) => {
                s.in_volo = true;
                s.accodato = Some(std::time::Instant::now());
                false
            }
            Err(e) => {
                tracing::warn!("fotogramma non accodato: {e}");
                true
            }
        },
        Ok(_) => true,
        Err(e) => {
            tracing::warn!("disegno: {e}");
            true
        }
    };
    crate::screencopy::esegui::<GlesRenderer, GlesTexture>(r, st, output, danno);
    riprova
}

/// Ridisegna nell'ombra le zone cambiate e le copia nel buffer per lo
/// schermo; restituisce le zone (nessuna: niente da fare).
pub fn aggiorna_ombra(
    r: &mut PixmanRenderer,
    o: &mut Ombra,
    st: &mut CoreWm,
    output: &Output,
    pieno: bool,
) -> Option<Vec<smithay::utils::Rectangle<i32, smithay::utils::Physical>>> {
    use smithay::utils::{Physical, Rectangle as R};
    let fondo = st.tema.fondo.f32();
    let dim = o.dim;

    // 1. l'ombra: sempre lo stesso buffer, quindi età 1
    let el = elementi(r, st, output, true);
    let danno: Option<Vec<R<i32, Physical>>> = match r.bind(&mut o.img) {
        Ok(mut fb) => match o.danni.render_output(r, &mut fb, if pieno { 0 } else { 1 }, &el, fondo) {
            Ok(e) => e.damage.cloned(),
            Err(e) => {
                tracing::warn!("ombra: {e:?}");
                None
            }
        },
        Err(e) => {
            tracing::warn!("ombra: {e}");
            None
        }
    };
    drop(el);

    // 2. le zone cambiate passano nel buffer che va sullo schermo
    let filtro = Some(st.filtro_attivo()).filter(|f| *f != crate::accessibilita::Filtro::Nessuno).map(|f| f.matrice());
    if let Some(d) = &danno {
        let (w, h) = dim;
        // con il monitor ruotato le zone sono nel verso dello schermo, non del
        // buffer: si copia tutto (succede solo quando qualcosa è cambiato)
        let tutto = [R::<i32, Physical>::from_size((w, h).into())];
        let d: &[R<i32, Physical>] = if o.verso == Transform::Normal { d } else { &tutto };
        let passo_img = o.img.stride();
        let sorgente = unsafe { std::slice::from_raw_parts(o.img.data() as *const u8, passo_img * h as usize) };
        let passo = (w * 4) as usize;
        let mut ctx = o.buf.render();
        let _ = ctx.draw(|mem| {
            let mut zone = Vec::new();
            for z in d {
                let z = z.intersection(R::from_size((w, h).into())).unwrap_or_default();
                if z.size.w <= 0 || z.size.h <= 0 {
                    continue;
                }
                let (x0, larg) = (z.loc.x as usize * 4, z.size.w as usize * 4);
                for y in z.loc.y as usize..(z.loc.y + z.size.h) as usize {
                    let dest = &mut mem[y * passo + x0..y * passo + x0 + larg];
                    dest.copy_from_slice(&sorgente[y * passo_img + x0..y * passo_img + x0 + larg]);
                    // filtro colore (accessibilità): XRGB8888 = byte B G R X
                    if let Some((m, inverti)) = &filtro {
                        for px in dest.chunks_exact_mut(4) {
                            let (r, g, b) = crate::accessibilita::Filtro::pixel(m, *inverti, px[2], px[1], px[0]);
                            px[0] = b;
                            px[1] = g;
                            px[2] = r;
                        }
                    }
                }
                zone.push(R::new((z.loc.x, z.loc.y).into(), (z.size.w, z.size.h).into()));
            }
            Ok::<_, ()>(zone)
        });
    }

    danno
}

/// Fotogramma con pixman: prima nell'ombra in memoria, poi sullo schermo le
/// sole zone cambiate. Vero se va ritentato più tardi.
fn fotogramma_ombra(r: &mut PixmanRenderer, s: &mut Schermo, st: &mut CoreWm, output: &Output, piani: FrameFlags, pieno: bool) -> bool {
    use smithay::backend::renderer::element::{memory::MemoryRenderBufferRenderElement, Kind};
    type Img = smithay::reexports::pixman::Image<'static, 'static>;

    let dim = output.current_mode().map(|m| (m.size.w, m.size.h)).unwrap_or((1, 1));
    let scala = output.current_scale().fractional_scale();
    let verso = output.current_transform();
    if s.ombra.as_ref().map(|o| o.dim != dim || o.scala != scala || o.verso != verso).unwrap_or(true) {
        match Ombra::nuova(r, dim, scala, verso) {
            Some(o) => s.ombra = Some(o),
            None => {
                tracing::warn!("ombra: memoria non disponibile, disegno diretto");
                return fotogramma::<_, Img>(r, s, st, output, piani, pieno);
            }
        }
    }
    let o = s.ombra.as_mut().unwrap();
    let fondo = st.tema.fondo.f32();
    let danno = aggiorna_ombra(r, o, st, output, pieno);

    // 3. sullo schermo un solo elemento opaco: si scrive solo dove è cambiato
    let schermo: Vec<MemoryRenderBufferRenderElement<PixmanRenderer>> =
        MemoryRenderBufferRenderElement::from_buffer(r, (0.0, 0.0), &o.buf, None, None, None, Kind::Unspecified)
            .into_iter()
            .collect();
    if pieno {
        s.drm.reset_buffers();
    }
    let esito = s.drm.render_frame(r, &schermo, fondo, piani);
    let riprova = match esito {
        Ok(e) if !e.is_empty => match s.drm.queue_frame(()) {
            Ok(()) => {
                s.in_volo = true;
                s.accodato = Some(std::time::Instant::now());
                false
            }
            Err(e) => {
                tracing::warn!("fotogramma non accodato: {e}");
                true
            }
        },
        Ok(_) => true,
        Err(e) => {
            tracing::warn!("disegno: {e}");
            true
        }
    };
    crate::screencopy::esegui::<PixmanRenderer, Img>(r, st, output, danno.is_some());
    riprova
}

/// Cambia il modo (risoluzione e frequenza) di un monitor. Falso se il
/// monitor non lo accetta.
pub fn cambia_modo(st: &mut CoreWm, o: &Output, m: ModoWl) -> bool {
    let Some(mut t) = st.tty.take() else { return false };
    let mut fatto = false;
    if let Some(s) = t.schermi.values_mut().find(|s| &s.output == o) {
        if let Some(drm_m) = s.modi_drm.iter().find(|x| ModoWl::from(**x) == m).copied() {
            let esito = match &mut t.renderer {
                Motore::Gles(r) => {
                    let vuoti: DrmOutputRenderElements<GlesRenderer, Elemento<GlesRenderer>> = Default::default();
                    s.drm.use_mode(drm_m, r, &vuoti).map_err(|e| e.to_string())
                }
                Motore::Pixman(r) => {
                    let vuoti: DrmOutputRenderElements<PixmanRenderer, Elemento<PixmanRenderer>> = Default::default();
                    s.drm.use_mode(drm_m, r, &vuoti).map_err(|e| e.to_string())
                }
            };
            match esito {
                Ok(()) => {
                    o.change_current_state(Some(m), None, None, None);
                    s.ombra = None;
                    fatto = true;
                }
                Err(e) => tracing::warn!("modo {}x{} rifiutato da {}: {e}", m.size.w, m.size.h, o.name()),
            }
        }
    }
    st.tty = Some(t);
    fatto
}

/// Accende o spegne un monitor (il CRTC resta assegnato).
pub fn accendi(dati: &mut Dati, o: &Output, acceso: bool) {
    let st = &mut *dati;
    let Some(t) = st.tty.as_mut() else { return };
    let Some((crtc, s)) = t.schermi.iter_mut().find(|(_, s)| &s.output == o) else { return };
    let crtc = *crtc;
    if acceso == !s.spento {
        return;
    }
    s.spento = !acceso;
    if acceso {
        s.drm.reset_buffers();
        s.ombra = None;
        s.in_volo = false;
        disegna(dati, crtc);
    } else if let Err(e) = s.drm.with_compositor(|c| c.clear()) {
        tracing::warn!("spegnimento di {}: {e}", o.name());
    }
}

/// Dopo lo sblocco: ogni monitor si ridisegna per intero subito, senza
/// aspettare il prossimo vblank né affidarsi ai danni accumulati durante il
/// blocco (finestre e livelli tornano tutti insieme nello stesso fotogramma).
pub fn ridisegna_tutto(dati: &mut Dati) {
    let crtc: Vec<crtc::Handle> = match dati.tty.as_mut() {
        Some(t) if t.attivo => t
            .schermi
            .iter_mut()
            .filter(|(_, s)| !s.spento && !s.riposo && !s.dormiente)
            .map(|(c, s)| {
                s.pieni = 3;
                *c
            })
            .collect(),
        _ => return,
    };
    for c in crtc {
        disegna(dati, c);
    }
}

/// Mette a riposo (DPMS) o risveglia un monitor: il CRTC si spegne, ma
/// il monitor resta nella disposizione con le sue finestre.
pub fn riposo(dati: &mut Dati, o: &Output, a_riposo: bool) {
    let st = &mut *dati;
    let Some(t) = st.tty.as_mut() else { return };
    let attivo = t.attivo;
    let Some((crtc, s)) = t.schermi.iter_mut().find(|(_, s)| &s.output == o) else { return };
    let crtc = *crtc;
    if s.riposo == a_riposo {
        return;
    }
    s.riposo = a_riposo;
    if s.dormiente {
        if !a_riposo {
            // risvegliato: il monitor ha qualche secondo per ricomparire sul
            // connettore (il timer lo riguarda); poi è scollegato davvero
            s.attesa_ritorno = Some(std::time::Instant::now() + ATTESA_RITORNO);
            scansiona(dati);
        }
        return;
    }
    if s.spento || !attivo {
        return;
    }
    if a_riposo {
        if let Err(e) = s.drm.with_compositor(|c| c.clear()) {
            tracing::warn!("riposo di {}: {e}", o.name());
        }
    } else {
        s.drm.reset_buffers();
        s.ombra = None;
        s.in_volo = false;
        s.pieni = 3;
        disegna(dati, crtc);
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
/// Con lo schermo fermo da SOGLIA_RIPOSO fotogrammi il controllo dei danni
/// rallenta a INTERVALLO_RIPOSO: prima ION rifaceva l'elenco degli elementi e
/// il calcolo dei danni a ogni refresh di ogni monitor anche senza niente da
/// disegnare, e un core restava occupato.
const SOGLIA_RIPOSO: u32 = 30;
const INTERVALLO_RIPOSO: Duration = Duration::from_millis(100);

#[derive(Default)]
struct Misura {
    inizio: Option<std::time::Instant>,
    chiamate: u32,
    fotogrammi: u32,
    pieni: u32,
    tempo: Duration,
}

impl Misura {
    fn conta(&mut self, nome: &str, durata: Duration, fotogramma: bool, pieno: bool) {
        let inizio = *self.inizio.get_or_insert_with(std::time::Instant::now);
        self.chiamate += 1;
        self.tempo += durata;
        if fotogramma {
            self.fotogrammi += 1;
        }
        if pieno {
            self.pieni += 1;
        }
        if inizio.elapsed() >= Duration::from_secs(5) {
            tracing::info!(
                "{nome} in 5 s: {} controlli, {} fotogrammi ({} pieni), {:.0} ms nel disegno",
                self.chiamate,
                self.fotogrammi,
                self.pieni,
                self.tempo.as_secs_f64() * 1000.0,
            );
            *self = Misura::default();
        }
    }
}

/// Programma il prossimo disegno; i timer programmati prima non contano più.
fn programma(ciclo: &LoopHandle<'static, Dati>, s: &mut Schermo, crtc: crtc::Handle, dopo: Duration) {
    s.giro = s.giro.wrapping_add(1);
    let giro = s.giro;
    let _ = ciclo.insert_source(Timer::from_duration(dopo), move |_, _, dati| {
        let valido = dati.tty.as_ref().and_then(|t| t.schermi.get(&crtc)).map(|s| s.giro == giro).unwrap_or(false);
        if valido {
            disegna(dati, crtc);
        }
        TimeoutAction::Drop
    });
}

/// Qualcosa è cambiato (commit, input, comando): gli schermi a riposo
/// tornano subito al ritmo del monitor.
pub fn sveglia(dati: &mut Dati) {
    let Some(t) = dati.tty.as_mut() else { return };
    for (crtc, s) in t.schermi.iter_mut() {
        if s.vuoti >= SOGLIA_RIPOSO && s.programmato && !s.in_volo {
            s.vuoti = 0;
            programma(&t.ciclo, s, *crtc, Duration::ZERO);
        }
    }
}

fn disegna(dati: &mut Dati, crtc: crtc::Handle) {
    let st = &mut *dati;
    let Some(mut t) = st.tty.take() else { return };
    let mut riprova = false;
    if t.attivo {
        if let Some(s) = t.schermi.get_mut(&crtc) {
            s.programmato = false;
            if !s.in_volo && !s.spento && !s.riposo && !s.dormiente {
                let output = s.output.clone();
                let firma: Vec<_> = {
                    let mappa = layer_map_for_output(&output);
                    mappa
                        .layers()
                        .map(|l| {
                            // senza buffer (pannello nascosto) l'ingombro è vuoto
                            let visibile = l.bbox().size.w > 0;
                            let g = mappa.layer_geometry(l).filter(|_| visibile).unwrap_or_default();
                            (l.namespace().to_string(), g)
                        })
                        .collect()
                };
                if firma != s.firma_livelli {
                    tracing::debug!("livelli cambiati su {}: ridisegno pieno", output.name());
                    s.firma_livelli = firma;
                    s.pieni = 3;
                }
                let pieno = t.pieno || s.pieni > 0;
                let misura_inizio = std::time::Instant::now();
                riprova = match &mut t.renderer {
                    Motore::Gles(r) if st.filtro_attivo() != crate::accessibilita::Filtro::Nessuno => {
                        fotogramma_filtro(r, s, st, &output, t.piani, pieno)
                    }
                    Motore::Gles(r) => {
                        s.filtro = None;
                        fotogramma::<_, GlesTexture>(r, s, st, &output, t.piani, pieno)
                    }
                    Motore::Pixman(r) => fotogramma_ombra(r, s, st, &output, t.piani, pieno),
                };
                if s.in_volo {
                    if let Some(da) = st.sbloccato_da.take() {
                        tracing::info!(
                            "{}: primo fotogramma dopo lo sblocco in {} ms ({} finestre, {} livelli)",
                            output.name(),
                            da.elapsed().as_millis(),
                            st.space.elements_for_output(&output).count(),
                            layer_map_for_output(&output).layers().count()
                        );
                    }
                }
                if crate::state::conta_commit_attivo() {
                    s.misura.conta(&output.name(), misura_inizio.elapsed(), s.in_volo, pieno);
                }
                if riprova && !s.in_volo {
                    s.vuoti = s.vuoti.saturating_add(1);
                } else {
                    s.vuoti = 0;
                }
                s.pieni = s.pieni.saturating_sub(1);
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
                let intervallo = if s.vuoti >= SOGLIA_RIPOSO {
                    INTERVALLO_RIPOSO
                } else {
                    s.output
                        .current_mode()
                        .map(|m| Duration::from_micros(1_000_000_000 / m.refresh.max(1) as u64))
                        .unwrap_or(Duration::from_millis(16))
                };
                programma(&t.ciclo, s, crtc, intervallo);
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

#[cfg(test)]
mod prova_sonno {
    #[test]
    fn scarto_senza_sonno() {
        // senza sospensione i due orologi vanno insieme (al centesimo di /proc/uptime)
        let a = super::scarto_sonno();
        std::thread::sleep(std::time::Duration::from_millis(300));
        let b = super::scarto_sonno();
        assert!((b - a).abs() < 0.1, "scarto cambiato: {a} → {b}");
    }
}
