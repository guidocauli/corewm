// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// wlr-screencopy: copia del contenuto di un monitor in un buffer del client.
// Lo usano grim (screenshot), wf-recorder e xdg-desktop-portal-wlr (condivisione
// dello schermo nelle videochiamate). ION disegna l'uscita in una texture fuori
// schermo e la rilegge; le copie "con danno" (flussi video) aspettano che ci sia
// qualcosa di nuovo da mostrare.

use std::time::{SystemTime, UNIX_EPOCH};

use smithay::{
    backend::{
        allocator::Fourcc,
        renderer::{
            damage::OutputDamageTracker, Bind, ExportMem, ImportAll, ImportMem, Offscreen, Renderer,
            
        },
    },
    output::Output,
    reexports::{
        wayland_protocols_wlr::screencopy::v1::server::{
            zwlr_screencopy_frame_v1::{self as fotogramma, ZwlrScreencopyFrameV1},
            zwlr_screencopy_manager_v1::{self as gestore, ZwlrScreencopyManagerV1},
        },
        wayland_server::{
            protocol::{wl_buffer::WlBuffer, wl_shm},
            Client, DataInit, Dispatch, DisplayHandle, GlobalDispatch, New, Resource,
        },
    },
    utils::{Physical, Rectangle, Size, Transform},
    wayland::shm::with_buffer_contents_mut,
};

use crate::state::CoreWm;

const VERSIONE: u32 = 3;

/// Dati di un fotogramma richiesto: uscita, zona, cursore.
pub struct Richiesta {
    uscita: Option<Output>,
    zona: Rectangle<i32, Physical>,
    cursore: bool,
    usato: std::sync::atomic::AtomicBool,
}

/// Una copia in attesa di essere eseguita al prossimo disegno dell'uscita.
pub struct Copia {
    fotogramma: ZwlrScreencopyFrameV1,
    buffer: WlBuffer,
    uscita: Output,
    zona: Rectangle<i32, Physical>,
    cursore: bool,
    con_danno: bool,
}

/// Miniatura di una finestra chiesta da IPC (anteprime dei task della shell):
/// si disegna fuori schermo alla prima occasione e si scrive in PNG.
pub struct Miniatura {
    pub finestra: u64,
    pub file: std::path::PathBuf,
    /// Lato massimo in pixel (larghezza, altezza).
    pub massimo: (i32, i32),
}

/// Disegna le miniature in attesa: solo la finestra (senza la barra di ION),
/// ridotta per stare nel massimo. Funziona anche per le finestre di altri
/// spazi o ridotte: il loro ultimo contenuto resta nei buffer del client.
pub fn miniature<R, T>(r: &mut R, st: &mut CoreWm)
where
    R: Renderer + ImportAll + ImportMem + Offscreen<T> + Bind<T> + ExportMem + 'static,
    R::TextureId: Clone + Send + 'static,
{
    if st.miniature.is_empty() {
        return;
    }
    for m in std::mem::take(&mut st.miniature) {
        if let Err(e) = miniatura::<R, T>(r, st, &m) {
            tracing::warn!("miniatura di {}: {e}", m.finestra);
        }
    }
}

fn miniatura<R, T>(r: &mut R, st: &mut CoreWm, m: &Miniatura) -> Result<(), String>
where
    R: Renderer + ImportAll + ImportMem + Offscreen<T> + Bind<T> + ExportMem + 'static,
    R::TextureId: Clone + Send + 'static,
{
    use smithay::backend::renderer::element::{surface::{render_elements_from_surface_tree, WaylandSurfaceRenderElement}, Kind};
    use smithay::utils::{Logical, Point, Scale};
    let capovolta = righe_capovolte::<R, T>(r)?;
    let f = st.finestre.iter().find(|f| f.id == m.finestra).ok_or("finestra sparita")?;
    let w = f.window.clone();
    let superficie = w.toplevel().map(|t| t.wl_surface().clone()).ok_or("non è una toplevel")?;
    let g = w.geometry();
    if g.size.w <= 0 || g.size.h <= 0 {
        return Err("finestra senza misura".into());
    }
    let fattore = (m.massimo.0 as f64 / g.size.w as f64).min(m.massimo.1 as f64 / g.size.h as f64).min(1.0);
    let (lw, lh) = (((g.size.w as f64 * fattore).round() as i32).max(1), ((g.size.h as f64 * fattore).round() as i32).max(1));
    let scala = Scale::from(fattore);
    let base = Point::<i32, Logical>::from((-g.loc.x, -g.loc.y)).to_f64().to_physical(scala).to_i32_round();
    let elementi: Vec<WaylandSurfaceRenderElement<R>> = render_elements_from_surface_tree(r, &superficie, base, scala, 1.0, Kind::Unspecified);
    let mut tex: T = Offscreen::<T>::create_buffer(r, Fourcc::Abgr8888, (lw, lh).into()).map_err(|e| format!("texture: {e}"))?;
    // la riduzione la fa la scala del disegno: gli elementi prendono le misure da qui
    let mut danni = OutputDamageTracker::new((lw, lh), fattore, Transform::Normal);
    let mut fb = r.bind(&mut tex).map_err(|e| format!("bind: {e}"))?;
    danni.render_output(r, &mut fb, 0, &elementi, [0.0, 0.0, 0.0, 0.0]).map_err(|e| format!("disegno: {e:?}"))?;
    let mappa = r
        .copy_framebuffer(&fb, Rectangle::from_size((lw, lh).into()), Fourcc::Argb8888)
        .map_err(|e| format!("lettura: {e}"))?;
    drop(fb);
    let px = r.map_texture(&mappa).map_err(|e| format!("mappa: {e}"))?;
    let (uw, uh) = (lw as usize, lh as usize);
    if px.len() < uw * uh * 4 {
        return Err("lettura corta".into());
    }
    // B G R A (premoltiplicato) → R G B A per tiny-skia, righe dall'alto
    let mut rgba = vec![0u8; uw * uh * 4];
    for y in 0..uh {
        let sy = if capovolta { uh - 1 - y } else { y };
        for x in 0..uw {
            let i = (sy * uw + x) * 4;
            let o = (y * uw + x) * 4;
            let a = px[i + 3];
            rgba[o] = px[i + 2].min(a);
            rgba[o + 1] = px[i + 1].min(a);
            rgba[o + 2] = px[i].min(a);
            rgba[o + 3] = a;
        }
    }
    let immagine = tiny_skia::Pixmap::from_vec(rgba, tiny_skia::IntSize::from_wh(lw as u32, lh as u32).ok_or("misura")?)
        .ok_or("immagine")?;
    let dati = immagine.encode_png().map_err(|e| format!("png: {e}"))?;
    // scritta a parte e poi rinominata: la shell non legge mai mezzo file
    if let Some(d) = m.file.parent() {
        let _ = std::fs::create_dir_all(d);
    }
    let tmp = m.file.with_extension("tmp");
    std::fs::write(&tmp, dati).map_err(|e| format!("scrittura: {e}"))?;
    std::fs::rename(&tmp, &m.file).map_err(|e| format!("rinomina: {e}"))?;
    Ok(())
}

/// Istantanee delle finestre a cui si è chiesto di chiudersi: il contenuto
/// com'è ora, alla scala del suo monitor, in memoria. Se l'app si chiude
/// davvero, ION fa svanire l'istantanea al suo posto (la superficie non c'è
/// più); se chiede conferma, la finestra resta com'è e l'istantanea scade.
fn istantanee<R, T>(r: &mut R, st: &mut CoreWm)
where
    R: Renderer + ImportAll + ImportMem + Offscreen<T> + Bind<T> + ExportMem + 'static,
    R::TextureId: Clone + Send + 'static,
{
    if st.istantanee_da_fare.is_empty() {
        return;
    }
    for id in std::mem::take(&mut st.istantanee_da_fare) {
        match istantanea::<R, T>(r, st, id) {
            Ok(i) => {
                st.istantanee.insert(id, i);
            }
            Err(e) => tracing::warn!("istantanea di {id}: {e}"),
        }
    }
}

fn istantanea<R, T>(r: &mut R, st: &mut CoreWm, id: u64) -> Result<crate::animazioni::Istantanea, String>
where
    R: Renderer + ImportAll + ImportMem + Offscreen<T> + Bind<T> + ExportMem + 'static,
    R::TextureId: Clone + Send + 'static,
{
    use smithay::backend::renderer::element::{surface::{render_elements_from_surface_tree, WaylandSurfaceRenderElement}, Kind};
    use smithay::utils::{Logical, Point, Scale};
    let capovolta = righe_capovolte::<R, T>(r)?;
    let f = st.finestre.iter().find(|f| f.id == id).ok_or("finestra sparita")?;
    let w = f.window.clone();
    let superficie = w.toplevel().map(|t| t.wl_surface().clone()).ok_or("non è una toplevel")?;
    let g = w.geometry();
    if g.size.w <= 0 || g.size.h <= 0 {
        return Err("finestra senza misura".into());
    }
    let fattore = st.space.outputs_for_element(&w).first().map(|o| o.current_scale().fractional_scale()).unwrap_or(1.0);
    let (lw, lh) = (((g.size.w as f64 * fattore).round() as i32).max(1), ((g.size.h as f64 * fattore).round() as i32).max(1));
    // un tetto: un'istantanea serve per un attimo
    if (lw as i64) * (lh as i64) > 8192 * 8192 {
        return Err("troppo grande".into());
    }
    let scala = Scale::from(fattore);
    let base = Point::<i32, Logical>::from((-g.loc.x, -g.loc.y)).to_f64().to_physical(scala).to_i32_round();
    let elementi: Vec<WaylandSurfaceRenderElement<R>> = render_elements_from_surface_tree(r, &superficie, base, scala, 1.0, Kind::Unspecified);
    let mut tex: T = Offscreen::<T>::create_buffer(r, Fourcc::Abgr8888, (lw, lh).into()).map_err(|e| format!("texture: {e}"))?;
    let mut danni = OutputDamageTracker::new((lw, lh), fattore, Transform::Normal);
    let mut fb = r.bind(&mut tex).map_err(|e| format!("bind: {e}"))?;
    danni.render_output(r, &mut fb, 0, &elementi, [0.0, 0.0, 0.0, 0.0]).map_err(|e| format!("disegno: {e:?}"))?;
    let mappa = r
        .copy_framebuffer(&fb, Rectangle::from_size((lw, lh).into()), Fourcc::Argb8888)
        .map_err(|e| format!("lettura: {e}"))?;
    drop(fb);
    let px = r.map_texture(&mappa).map_err(|e| format!("mappa: {e}"))?;
    let (uw, uh) = (lw as usize, lh as usize);
    if px.len() < uw * uh * 4 {
        return Err("lettura corta".into());
    }
    // letto B G R A (premoltiplicato); in memoria R G B A (Abgr8888, il
    // formato che ogni renderer importa, come la barra), righe dall'alto
    let mut dati = vec![0u8; uw * uh * 4];
    for y in 0..uh {
        let sy = if capovolta { uh - 1 - y } else { y };
        let (sorg, dest) = (&px[sy * uw * 4..(sy + 1) * uw * 4], &mut dati[y * uw * 4..(y + 1) * uw * 4]);
        for (s, d) in sorg.chunks_exact(4).zip(dest.chunks_exact_mut(4)) {
            d[0] = s[2];
            d[1] = s[1];
            d[2] = s[0];
            d[3] = s[3];
        }
    }
    let buf = smithay::backend::renderer::element::memory::MemoryRenderBuffer::from_slice(&dati, Fourcc::Abgr8888, (lw, lh), 1, Transform::Normal, None);
    Ok(crate::animazioni::Istantanea { buf, px: (lw, lh), logica: (g.size.w, g.size.h), quando: std::time::Instant::now() })
}

pub fn crea_globale(dh: &DisplayHandle) {
    dh.create_global::<CoreWm, ZwlrScreencopyManagerV1, ()>(VERSIONE, ());
}

fn dimensione(o: &Output) -> Size<i32, Physical> {
    o.current_mode().map(|m| m.size).unwrap_or_default()
}

impl GlobalDispatch<ZwlrScreencopyManagerV1, ()> for CoreWm {
    fn bind(
        _st: &mut Self,
        _dh: &DisplayHandle,
        _client: &Client,
        risorsa: New<ZwlrScreencopyManagerV1>,
        _dati: &(),
        init: &mut DataInit<'_, Self>,
    ) {
        init.init(risorsa, ());
    }
}

impl Dispatch<ZwlrScreencopyManagerV1, ()> for CoreWm {
    fn request(
        st: &mut Self,
        _client: &Client,
        _g: &ZwlrScreencopyManagerV1,
        richiesta: gestore::Request,
        _dati: &(),
        _dh: &DisplayHandle,
        init: &mut DataInit<'_, Self>,
    ) {
        let (nuovo, cursore, wl_uscita, zona_logica) = match richiesta {
            gestore::Request::CaptureOutput { frame, overlay_cursor, output } => (frame, overlay_cursor, output, None),
            gestore::Request::CaptureOutputRegion { frame, overlay_cursor, output, x, y, width, height } => {
                (frame, overlay_cursor, output, Some(Rectangle::<i32, smithay::utils::Logical>::new((x, y).into(), (width, height).into())))
            }
            _ => return,
        };
        let Some(uscita) = Output::from_resource(&wl_uscita) else {
            // uscita sparita: il fotogramma fallisce subito
            let f = init.init(nuovo, Richiesta { uscita: None, zona: Rectangle::default(), cursore: false, usato: Default::default() });
            f.failed();
            return;
        };
        // Il buffer è nello spazio del buffer dell'uscita, come lo vedrebbe lo
        // schermo: con la rotazione o il capovolgimento dell'uscita applicati
        // (grim e gli altri client li tolgono leggendo wl_output.transform).
        // La zona arriva in coordinate logiche dell'uscita e va portata lì.
        let verso = uscita.current_transform();
        let modo = dimensione(&uscita);
        let vista = verso.transform_size(modo);
        let scala = uscita.current_scale().fractional_scale();
        let nella_vista = match zona_logica {
            Some(z) => z.to_physical_precise_round(scala).intersection(Rectangle::from_size(vista)).unwrap_or_default(),
            None => Rectangle::from_size(vista),
        };
        let nel_buffer = nella_vista.to_logical(1).to_buffer(1, verso, &vista.to_logical(1));
        let zona = Rectangle::<i32, Physical>::new((nel_buffer.loc.x, nel_buffer.loc.y).into(), (nel_buffer.size.w, nel_buffer.size.h).into());
        let f = init.init(nuovo, Richiesta { uscita: Some(uscita.clone()), zona, cursore: cursore != 0, usato: Default::default() });
        if zona.size.w <= 0 || zona.size.h <= 0 {
            f.failed();
            return;
        }
        // un solo formato: memoria condivisa XRGB8888, quattro byte per pixel
        f.buffer(wl_shm::Format::Xrgb8888, zona.size.w as u32, zona.size.h as u32, (zona.size.w * 4) as u32);
        if f.version() >= 3 {
            f.buffer_done();
        }
        let _ = st;
    }
}

impl Dispatch<ZwlrScreencopyFrameV1, Richiesta> for CoreWm {
    fn request(
        st: &mut Self,
        _client: &Client,
        f: &ZwlrScreencopyFrameV1,
        richiesta: fotogramma::Request,
        dati: &Richiesta,
        _dh: &DisplayHandle,
        _init: &mut DataInit<'_, Self>,
    ) {
        let (buffer, con_danno) = match richiesta {
            fotogramma::Request::Copy { buffer } => (buffer, false),
            fotogramma::Request::CopyWithDamage { buffer } => (buffer, true),
            fotogramma::Request::Destroy => {
                st.copie.retain(|c| &c.fotogramma != f);
                return;
            }
            _ => return,
        };
        let Some(uscita) = dati.uscita.clone() else {
            f.failed();
            return;
        };
        if dati.usato.swap(true, std::sync::atomic::Ordering::Relaxed) {
            f.post_error(fotogramma::Error::AlreadyUsed, "fotogramma già copiato");
            return;
        }
        // il buffer deve essere in memoria condivisa, della misura annunciata
        let adatto = smithay::wayland::shm::with_buffer_contents(&buffer, |_, lunghezza, b| {
            b.width == dati.zona.size.w
                && b.height == dati.zona.size.h
                && b.stride >= b.width * 4
                && (b.stride * b.height) as usize <= lunghezza
                && matches!(b.format, wl_shm::Format::Xrgb8888 | wl_shm::Format::Argb8888)
        })
        .unwrap_or(false);
        if !adatto {
            f.post_error(fotogramma::Error::InvalidBuffer, "buffer non valido per lo screencopy");
            return;
        }
        st.copie.push(Copia {
            fotogramma: f.clone(),
            buffer,
            uscita,
            zona: dati.zona,
            cursore: dati.cursore,
            con_danno,
        });
    }

    fn destroyed(st: &mut Self, _c: smithay::reexports::wayland_server::backend::ClientId, f: &ZwlrScreencopyFrameV1, _d: &Richiesta) {
        st.copie.retain(|c| &c.fotogramma != f);
    }
}

/// Verso delle righe lette dal framebuffer fuori schermo. Dipende dal motore
/// e dal driver (OpenGL annidato e sulla GPU vera non danno lo stesso
/// risultato), quindi si misura una volta: si disegna una riga rossa in cima a
/// una texture di 2x2 e si guarda in quale riga della lettura finisce.
/// Vero = la prima riga letta è il fondo dell'immagine.
fn righe_capovolte<R, T>(r: &mut R) -> Result<bool, String>
where
    R: Renderer + ImportAll + ImportMem + Offscreen<T> + Bind<T> + ExportMem + 'static,
    R::TextureId: Clone + Send + 'static,
{
    use smithay::backend::renderer::element::{solid::SolidColorRenderElement, Id, Kind};
    use std::{any::TypeId, collections::HashMap, sync::Mutex};
    static MISURE: Mutex<Option<HashMap<TypeId, bool>>> = Mutex::new(None);
    if let Some(v) = MISURE.lock().ok().and_then(|m| m.as_ref().and_then(|m| m.get(&TypeId::of::<R>()).copied())) {
        return Ok(v);
    }
    let mut tex: T = Offscreen::<T>::create_buffer(r, Fourcc::Abgr8888, (2, 2).into()).map_err(|e| format!("texture: {e}"))?;
    let riga = SolidColorRenderElement::new(Id::new(), Rectangle::new((0, 0).into(), (2, 1).into()), 1usize, [1.0, 0.0, 0.0, 1.0], Kind::Unspecified);
    let mut danni = OutputDamageTracker::new((2, 2), 1.0, Transform::Normal);
    let mut fb = r.bind(&mut tex).map_err(|e| format!("bind: {e}"))?;
    danni.render_output(r, &mut fb, 0, &[riga], [0.0, 0.0, 1.0, 1.0]).map_err(|e| format!("disegno: {e:?}"))?;
    let mappa = r
        .copy_framebuffer(&fb, Rectangle::from_size((2, 2).into()), Fourcc::Argb8888)
        .map_err(|e| format!("lettura: {e}"))?;
    drop(fb);
    let px = r.map_texture(&mappa).map_err(|e| format!("mappa: {e}"))?;
    // Argb8888 in memoria: B G R A; rosso = R alto e B basso
    let rossa = |i: usize| px.get(i * 8 + 2).copied().unwrap_or(0) > 128 && px.get(i * 8).copied().unwrap_or(255) < 128;
    let capovolte = match (rossa(0), rossa(1)) {
        (true, false) => false,
        (false, true) => true,
        _ => return Err("verso delle righe non riconosciuto".into()),
    };
    tracing::info!("screencopy: righe {} nella lettura", if capovolte { "dal basso" } else { "dall'alto" });
    if let Ok(mut m) = MISURE.lock() {
        m.get_or_insert_with(HashMap::new).insert(TypeId::of::<R>(), capovolte);
    }
    Ok(capovolte)
}

/// Esegue le copie in attesa per un'uscita. `danno`: nell'ultimo disegno è
/// cambiato qualcosa (le copie con danno aspettano finché non succede).
pub fn esegui<R, T>(r: &mut R, st: &mut CoreWm, o: &Output, danno: bool)
where
    R: Renderer + ImportAll + ImportMem + Offscreen<T> + Bind<T> + ExportMem + 'static,
    R::TextureId: Clone + Send + 'static,
{
    miniature::<R, T>(r, st);
    istantanee::<R, T>(r, st);
    if st.copie.iter().all(|c| &c.uscita != o) {
        return;
    }
    let (da_fare, resto): (Vec<Copia>, Vec<Copia>) =
        std::mem::take(&mut st.copie).into_iter().partition(|c| &c.uscita == o && (danno || !c.con_danno));
    st.copie = resto;
    for c in da_fare {
        match copia::<R, T>(r, st, &c) {
            Ok(()) => {
                if c.con_danno {
                    c.fotogramma.damage(0, 0, c.zona.size.w as u32, c.zona.size.h as u32);
                }
                let t = SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default();
                let s = t.as_secs();
                c.fotogramma.ready((s >> 32) as u32, s as u32, t.subsec_nanos());
            }
            Err(e) => {
                tracing::warn!("screencopy: {e}");
                c.fotogramma.failed();
            }
        }
    }
}

fn copia<R, T>(r: &mut R, st: &mut CoreWm, c: &Copia) -> Result<(), String>
where
    R: Renderer + ImportAll + ImportMem + Offscreen<T> + Bind<T> + ExportMem + 'static,
    R::TextureId: Clone + Send + 'static,
{
    let capovolta = righe_capovolte::<R, T>(r)?;
    let dim = dimensione(&c.uscita);
    let elementi = crate::render::elementi(r, st, &c.uscita, c.cursore);
    let mut tex: T = Offscreen::<T>::create_buffer(r, Fourcc::Abgr8888, (dim.w, dim.h).into())
        .map_err(|e| format!("texture: {e}"))?;
    let scala = c.uscita.current_scale().fractional_scale();
    // come sullo schermo: con il verso dell'uscita (vedi la richiesta)
    let mut danni = OutputDamageTracker::new(dim, scala, c.uscita.current_transform());
    let mut fb = r.bind(&mut tex).map_err(|e| format!("bind: {e}"))?;
    danni
        .render_output(r, &mut fb, 0, &elementi, st.tema.fondo.f32())
        .map_err(|e| format!("disegno: {e:?}"))?;
    // Si legge sempre l'immagine intera e la zona si ritaglia qui: la lettura
    // di una zona parte dall'origine del framebuffer (in basso a sinistra con
    // OpenGL), che non coincide con quella dell'immagine quando le righe sono
    // capovolte; così la zona corrisponde sempre alla cattura intera.
    let intera = Rectangle::<i32, smithay::utils::Buffer>::from_size((dim.w, dim.h).into());
    // Argb8888 = byte B G R A in memoria, come XRGB8888 di wl_shm
    let mappa = r.copy_framebuffer(&fb, intera, Fourcc::Argb8888).map_err(|e| format!("lettura: {e}"))?;
    drop(fb);
    let pixel = r.map_texture(&mappa).map_err(|e| format!("mappa: {e}"))?;
    let (lw, lh) = (dim.w as usize, dim.h as usize);
    let (zx, zy) = (c.zona.loc.x.max(0) as usize, c.zona.loc.y.max(0) as usize);
    let (l, a) = (c.zona.size.w as usize, c.zona.size.h as usize);
    if zx + l > lw || zy + a > lh || pixel.len() < lw * lh * 4 {
        return Err(format!("zona {l}x{a}+{zx}+{zy} fuori dall'uscita {lw}x{lh}"));
    }
    with_buffer_contents_mut(&c.buffer, |ptr, lunghezza, b| {
        let passo = b.stride as usize;
        let dst = unsafe { std::slice::from_raw_parts_mut(ptr.add(b.offset as usize), lunghezza - b.offset as usize) };
        for y in 0..a {
            let riga_img = zy + y;
            let sorgente = if capovolta { lh - 1 - riga_img } else { riga_img };
            let inizio = (sorgente * lw + zx) * 4;
            dst[y * passo..y * passo + l * 4].copy_from_slice(&pixel[inizio..inizio + l * 4]);
        }
    })
    .map_err(|e| format!("buffer: {e}"))?;
    Ok(())
}
