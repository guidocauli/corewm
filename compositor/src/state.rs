// corewm-comp — Guido Cauli <guido.cauli@gmail.com>
//
// Stato del compositore: finestre, tiling, fuoco, trascinamenti.

use std::{ffi::OsString, sync::Arc, time::Instant};

use smithay::{
    backend::renderer::element::{memory::MemoryRenderBuffer, solid::SolidColorBuffer},
    desktop::{layer_map_for_output, PopupManager, Space, Window, WindowSurfaceType},
    input::{keyboard::XkbConfig, Seat, SeatState},
    output::Output,
    reexports::{
        calloop::{generic::Generic, EventLoop, Interest, LoopSignal, Mode, PostAction},
        wayland_protocols::xdg::shell::server::xdg_toplevel,
        wayland_server::{
            backend::{ClientData, ClientId, DisconnectReason},
            protocol::wl_surface::WlSurface,
            Display, DisplayHandle, Resource,
        },
    },
    utils::{Logical, Point, Size, SERIAL_COUNTER},
    wayland::{
        compositor::{with_states, CompositorClientState, CompositorState},
        cursor_shape::CursorShapeManagerState,
        foreign_toplevel_list::{ForeignToplevelHandle, ForeignToplevelListState},
        fractional_scale::FractionalScaleManagerState,
        output::OutputManagerState,
        presentation::PresentationState,
        selection::{
            data_device::DataDeviceState, primary_selection::PrimarySelectionState,
            wlr_data_control::DataControlState,
        },
        shell::{
            wlr_layer::{KeyboardInteractivity, Layer, LayerSurfaceCachedState, WlrLayerShellState},
            xdg::{decoration::XdgDecorationState, dialog::XdgDialogState, XdgShellState, XdgToplevelSurfaceData},
        },
        shm::ShmState,
        single_pixel_buffer::SinglePixelBufferState,
        socket::ListeningSocketSource,
        viewporter::ViewporterState,
        xdg_activation::XdgActivationState,
        xdg_foreign::XdgForeignState,
    },
};

use crate::{
    decor::{self, Parte, BARRA},
    layout::{self, Rett},
    tema::Tema,
    Dati,
};

/// Modificatore delle scorciatoie: Alt quando si gira annidati (Super lo tiene
/// il compositore ospite), Super altrimenti.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Modificatore {
    Alt,
    Super,
}

const Z_TESSERE: u8 = smithay::desktop::space::RenderZindex::Shell as u8;
const Z_FLUTTUANTI: u8 = Z_TESSERE + 1;

pub struct Finestra {
    /// Identificativo stabile (per i protocolli degli elenchi di finestre).
    pub id: u64,
    pub window: Window,
    pub fluttuante: bool,
    /// Tessera (barra del titolo compresa) quando la finestra è fluttuante.
    pub geo_fluttuante: Option<Rett>,
    /// Tessera attuale, barra compresa, in coordinate globali.
    pub tessera: Rett,
    /// Primo commit con un buffer già visto: si decide se è un dialogo.
    pub verificata: bool,
    pub deco: Option<(decor::Aspetto, MemoryRenderBuffer)>,
    pub bordi: [SolidColorBuffer; 4],
    pub elenco: Option<ForeignToplevelHandle>,
    pub titolo_inviato: (String, String),
}

/// Trascinamento iniziato sulla barra del titolo (o con il modificatore).
pub struct Trascinamento {
    pub window: Window,
    pub da: Point<f64, Logical>,
    pub tessera_iniziale: Rett,
    pub mosso: bool,
}

pub struct CoreWm {
    pub avvio: Instant,
    pub socket_name: OsString,
    pub display_handle: DisplayHandle,
    pub space: Space<Window>,
    pub loop_signal: LoopSignal,

    pub compositor_state: CompositorState,
    pub xdg_shell_state: XdgShellState,
    pub xdg_decoration_state: XdgDecorationState,
    pub xdg_dialog_state: XdgDialogState,
    pub xdg_activation_state: XdgActivationState,
    pub xdg_foreign_state: XdgForeignState,
    pub layer_shell_state: WlrLayerShellState,
    pub shm_state: ShmState,
    pub output_manager_state: OutputManagerState,
    pub seat_state: SeatState<CoreWm>,
    pub data_device_state: DataDeviceState,
    pub primary_selection_state: PrimarySelectionState,
    pub data_control_state: DataControlState,
    pub foreign_toplevel_state: ForeignToplevelListState,
    pub viewporter_state: ViewporterState,
    pub fractional_scale_state: FractionalScaleManagerState,
    pub cursor_shape_state: CursorShapeManagerState,
    pub single_pixel_state: SinglePixelBufferState,
    pub presentation_state: PresentationState,
    pub popups: PopupManager,
    pub seat: Seat<Self>,

    pub finestre: Vec<Finestra>,
    pub tema: Tema,
    pub carattere: Option<ab_glyph::FontArc>,
    pub modificatore: Modificatore,
    pub terminale: String,
    pub rapporto: f64,
    pub trascina: Option<Trascinamento>,
    pub bersaglio: Option<Window>,
    pub ultimo_clic: Option<(Window, Instant)>,
    /// Superficie di livello con la tastiera (anello, cassetti della shell).
    pub fuoco_livello: Option<WlSurface>,

    pub prossimo_id: u64,
    pub elenco_wlr: crate::elenco_wlr::ElencoWlr,
    /// Cursore chiesto dai client; da TTY lo disegna Core:WM.
    pub cursore: smithay::input::pointer::CursorImageStatus,
    pub cursore_buf: Option<MemoryRenderBuffer>,
    /// Tasto dell'anello (dalla configurazione di Core:WM).
    pub tasto_anello: Option<crate::tasti::Combinazione>,
    pub rilevatore: crate::tasti::Rilevatore,
    pub annidato: bool,
    /// Backend DRM/KMS quando si parte da TTY o da un greeter.
    pub tty: Option<Box<crate::tty::Tty>>,
    pub dmabuf: Option<(
        smithay::wayland::dmabuf::DmabufState,
        smithay::wayland::dmabuf::DmabufGlobal,
    )>,
}

impl CoreWm {
    pub fn new(
        event_loop: &mut EventLoop<Dati>,
        display: Display<Self>,
        modificatore: Modificatore,
        terminale: String,
        annidato: bool,
    ) -> Self {
        let dh = display.handle();
        let compositor_state = CompositorState::new::<Self>(&dh);
        let xdg_shell_state = XdgShellState::new::<Self>(&dh);
        let xdg_decoration_state = XdgDecorationState::new::<Self>(&dh);
        let xdg_dialog_state = XdgDialogState::new::<Self>(&dh);
        let xdg_activation_state = XdgActivationState::new::<Self>(&dh);
        let xdg_foreign_state = XdgForeignState::new::<Self>(&dh);
        let layer_shell_state = WlrLayerShellState::new::<Self>(&dh);
        let shm_state = ShmState::new::<Self>(&dh, vec![]);
        let output_manager_state = OutputManagerState::new_with_xdg_output::<Self>(&dh);
        let mut seat_state = SeatState::new();
        let data_device_state = DataDeviceState::new::<Self>(&dh);
        let primary_selection_state = PrimarySelectionState::new::<Self>(&dh);
        // data-control serve ai gestori degli appunti (cliphist, wl-clipboard)
        let data_control_state = DataControlState::new::<Self, _>(&dh, Some(&primary_selection_state), |_| true);
        let foreign_toplevel_state = ForeignToplevelListState::new::<Self>(&dh);
        let viewporter_state = ViewporterState::new::<Self>(&dh);
        let fractional_scale_state = FractionalScaleManagerState::new::<Self>(&dh);
        let cursor_shape_state = CursorShapeManagerState::new::<Self>(&dh);
        let single_pixel_state = SinglePixelBufferState::new::<Self>(&dh);
        let presentation_state = PresentationState::new::<Self>(&dh, 1 /* CLOCK_MONOTONIC */);

        let elenco_wlr = crate::elenco_wlr::ElencoWlr::new(&dh);
        let mut seat: Seat<Self> = seat_state.new_wl_seat(&dh, "seat0");
        // tastiera: le variabili XKB_DEFAULT_* (le imposta corewm-session da localectl)
        let var = |n: &str, d: &str| std::env::var(n).unwrap_or_else(|_| d.to_string());
        let (layout, variante, opzioni, modello) = (
            var("XKB_DEFAULT_LAYOUT", "it"),
            var("XKB_DEFAULT_VARIANT", ""),
            var("XKB_DEFAULT_OPTIONS", ""),
            var("XKB_DEFAULT_MODEL", ""),
        );
        let xkb = XkbConfig {
            layout: &layout,
            variant: &variante,
            options: if opzioni.is_empty() { None } else { Some(opzioni.clone()) },
            model: &modello,
            ..Default::default()
        };
        seat.add_keyboard(xkb, 300, 30).unwrap();
        seat.add_pointer();

        let socket_name = Self::ascolta(display, event_loop);
        let tema = Tema::da_corewmctl().unwrap_or_default();
        let carattere = crate::tema::carica_carattere(&tema.carattere_titoli);
        if carattere.is_none() {
            tracing::warn!("nessun carattere trovato: le barre non avranno il titolo");
        }

        CoreWm {
            avvio: Instant::now(),
            socket_name,
            display_handle: dh,
            space: Space::default(),
            loop_signal: event_loop.get_signal(),
            compositor_state,
            xdg_shell_state,
            xdg_decoration_state,
            xdg_dialog_state,
            xdg_activation_state,
            xdg_foreign_state,
            layer_shell_state,
            shm_state,
            output_manager_state,
            seat_state,
            data_device_state,
            primary_selection_state,
            data_control_state,
            foreign_toplevel_state,
            viewporter_state,
            fractional_scale_state,
            cursor_shape_state,
            single_pixel_state,
            presentation_state,
            popups: PopupManager::default(),
            seat,
            finestre: Vec::new(),
            tema,
            carattere,
            modificatore,
            terminale,
            rapporto: 0.55,
            trascina: None,
            bersaglio: None,
            ultimo_clic: None,
            fuoco_livello: None,
            prossimo_id: 1,
            elenco_wlr,
            cursore: smithay::input::pointer::CursorImageStatus::default_named(),
            cursore_buf: None,
            tasto_anello: None,
            rilevatore: Default::default(),
            annidato,
            tty: None,
            dmabuf: None,
        }
    }

    fn ascolta(display: Display<CoreWm>, event_loop: &mut EventLoop<Dati>) -> OsString {
        let socket = ListeningSocketSource::new_auto().expect("impossibile creare il socket Wayland");
        let nome = socket.socket_name().to_os_string();
        let lh = event_loop.handle();
        lh.insert_source(socket, |stream, _, dati| {
            if let Err(e) = dati.state.display_handle.insert_client(stream, Arc::new(StatoCliente::default())) {
                tracing::warn!("client rifiutato: {e}");
            }
        })
        .expect("sorgente del socket");
        lh.insert_source(Generic::new(display, Interest::READ, Mode::Level), |_, display, dati| {
            // Sicurezza: il display non viene mai distrutto mentre il ciclo gira
            unsafe {
                display.get_mut().dispatch_clients(&mut dati.state).unwrap();
            }
            Ok(PostAction::Continue)
        })
        .expect("sorgente del display");
        nome
    }

    // ------------------------------------------------------------ ricerche

    pub fn uscita(&self) -> Option<Output> {
        self.space.outputs().next().cloned()
    }

    pub fn indice(&self, w: &Window) -> Option<usize> {
        self.finestre.iter().position(|f| &f.window == w)
    }

    pub fn finestra(&self, w: &Window) -> Option<&Finestra> {
        self.finestre.iter().find(|f| &f.window == w)
    }

    pub fn finestra_mut(&mut self, w: &Window) -> Option<&mut Finestra> {
        self.finestre.iter_mut().find(|f| &f.window == w)
    }

    pub fn window_di(&self, superficie: &WlSurface) -> Option<Window> {
        self.finestre
            .iter()
            .find(|f| f.window.toplevel().map(|t| t.wl_surface() == superficie).unwrap_or(false))
            .map(|f| f.window.clone())
    }

    pub fn titolo(w: &Window) -> (String, String) {
        let Some(t) = w.toplevel() else { return Default::default() };
        with_states(t.wl_surface(), |s| {
            let d = s.data_map.get::<XdgToplevelSurfaceData>().unwrap().lock().unwrap();
            (d.title.clone().unwrap_or_default(), d.app_id.clone().unwrap_or_default())
        })
    }

    /// Area libera per le tessere: l'uscita meno le zone esclusive di barre e pannelli.
    pub fn area(&self) -> Rett {
        let Some(o) = self.uscita() else { return Rett::default() };
        let geo = self.space.output_geometry(&o).unwrap_or_default();
        let z = layer_map_for_output(&o).non_exclusive_zone();
        Rett::new(geo.loc.x + z.loc.x, geo.loc.y + z.loc.y, z.size.w, z.size.h)
    }

    // -------------------------------------------------------- disposizione

    /// Ricalcola le tessere e manda le nuove dimensioni ai client.
    pub fn disponi(&mut self) {
        let area = self.area();
        // map_element porta in cima: si ricorda l'ordine per ripristinarlo
        let ordine: Vec<Window> = self.space.elements().cloned().collect();
        let affiancate: Vec<usize> = (0..self.finestre.len()).filter(|&i| !self.finestre[i].fluttuante).collect();
        let rett = layout::disponi(area, affiancate.len(), self.tema.fessura, self.rapporto);
        for (i, r) in affiancate.iter().zip(rett) {
            self.finestre[*i].tessera = r;
        }
        for i in 0..self.finestre.len() {
            if self.finestre[i].fluttuante {
                if let Some(g) = self.finestre[i].geo_fluttuante {
                    self.finestre[i].tessera = g;
                }
            }
            let f = &self.finestre[i];
            let corpo = f.tessera.corpo(BARRA);
            if let Some(t) = f.window.toplevel() {
                let fluttuante = f.fluttuante;
                t.with_pending_state(|s| {
                    s.size = Some(Size::from((corpo.w, corpo.h)));
                    for st in [
                        xdg_toplevel::State::TiledLeft,
                        xdg_toplevel::State::TiledRight,
                        xdg_toplevel::State::TiledTop,
                        xdg_toplevel::State::TiledBottom,
                    ] {
                        if fluttuante {
                            s.states.unset(st);
                        } else {
                            s.states.set(st);
                        }
                    }
                });
                if t.is_initial_configure_sent() {
                    t.send_pending_configure();
                }
            }
            // le fluttuanti stanno su un piano più alto delle tessere
            f.window.override_z_index(if f.fluttuante { Z_FLUTTUANTI } else { Z_TESSERE });
            let origine = f.window.geometry().loc;
            self.space
                .map_element(f.window.clone(), (corpo.x - origine.x, corpo.y - origine.y), false);
        }
        for w in &ordine {
            if self.indice(w).is_some() {
                self.space.raise_element(w, false);
            }
        }
    }

    /// Una nuova finestra che non è ancora stata vista con un buffer: per i
    /// dialoghi (genitore o dimensione fissa) si passa subito a fluttuante.
    pub fn verifica(&mut self, w: &Window) {
        let Some(t) = w.toplevel() else { return };
        let dialogo = t.parent().is_some() || {
            with_states(t.wl_surface(), |s| {
                let mut c = s.cached_state.get::<smithay::wayland::shell::xdg::SurfaceCachedState>();
                let c = c.current();
                c.min_size.w > 0 && c.min_size == c.max_size
            })
        };
        let area = self.area();
        let geo = w.geometry();
        if let Some(f) = self.finestra_mut(w) {
            f.verificata = true;
            if dialogo {
                f.fluttuante = true;
                let wd = geo.size.w.clamp(120, area.w.max(120));
                let hd = (geo.size.h + BARRA).clamp(80, area.h.max(80));
                f.geo_fluttuante = Some(Rett::new(0, 0, wd, hd).centrato_in(&area));
            }
        }
        if dialogo {
            self.disponi();
        }
    }

    pub fn commuta_fluttuante(&mut self, w: &Window) {
        let area = self.area();
        let Some(f) = self.finestra_mut(w) else { return };
        f.fluttuante = !f.fluttuante;
        if f.fluttuante && f.geo_fluttuante.is_none() {
            // prima volta: due terzi dell'area, al centro
            let r = Rett::new(0, 0, area.w * 2 / 3, area.h * 2 / 3);
            f.geo_fluttuante = Some(r.centrato_in(&area));
        }
        self.disponi();
        self.dai_fuoco(Some(w.clone()));
    }

    pub fn chiudi(&mut self, w: &Window) {
        if let Some(t) = w.toplevel() {
            t.send_close();
        }
    }

    pub fn attiva(&self) -> Option<Window> {
        let kb = self.seat.get_keyboard()?;
        let s = kb.current_focus()?;
        self.window_di(&s)
    }

    pub fn dai_fuoco(&mut self, w: Option<Window>) {
        let serial = SERIAL_COUNTER.next_serial();
        if let Some(w) = &w {
            if self.finestra(w).map(|f| f.fluttuante).unwrap_or(false) {
                self.space.raise_element(w, true);
            }
        }
        self.fuoco_livello = None;
        let superficie = w.as_ref().and_then(|w| w.toplevel()).map(|t| t.wl_surface().clone());
        if let Some(kb) = self.seat.get_keyboard() {
            kb.set_focus(self, superficie, serial);
        }
        for f in &self.finestre {
            let attiva = Some(&f.window) == w.as_ref();
            f.window.set_activated(attiva);
            if let Some(t) = f.window.toplevel() {
                if t.is_initial_configure_sent() {
                    t.send_pending_configure();
                }
            }
        }
    }

    /// Fuoco alla finestra vicina nell'ordine del tiling.
    pub fn fuoco_vicino(&mut self, passo: isize) {
        if self.finestre.is_empty() {
            return;
        }
        let n = self.finestre.len() as isize;
        let i = self.attiva().and_then(|w| self.indice(&w)).map(|i| i as isize).unwrap_or(0);
        let j = ((i + passo) % n + n) % n;
        let w = self.finestre[j as usize].window.clone();
        self.dai_fuoco(Some(w));
    }

    /// Sposta la finestra attiva nell'ordine del tiling (scambio con la vicina).
    pub fn sposta_vicino(&mut self, passo: isize) {
        let Some(w) = self.attiva() else { return };
        let Some(i) = self.indice(&w) else { return };
        let n = self.finestre.len() as isize;
        let j = (((i as isize + passo) % n + n) % n) as usize;
        self.finestre.swap(i, j);
        self.disponi();
    }

    /// Scambia due finestre nel tiling (trascinamento di una barra su un'altra).
    pub fn scambia(&mut self, a: &Window, b: &Window) {
        if let (Some(i), Some(j)) = (self.indice(a), self.indice(b)) {
            self.finestre.swap(i, j);
            self.disponi();
        }
    }

    /// La tessera affiancata sotto il punto, esclusa `esclusa`.
    pub fn tessera_sotto(&self, p: Point<f64, Logical>, esclusa: &Window) -> Option<Window> {
        self.finestre
            .iter()
            .filter(|f| !f.fluttuante && &f.window != esclusa)
            .find(|f| f.tessera.contiene(p.x, p.y))
            .map(|f| f.window.clone())
    }

    // ------------------------------------------------------ cosa c'è sotto

    /// Cosa c'è sotto il puntatore, dall'alto in basso: livelli superiori,
    /// finestre (con le loro barre), livelli inferiori.
    pub fn sotto(&self, p: Point<f64, Logical>) -> Sotto {
        let Some(o) = self.uscita() else { return Sotto::Niente };
        let geo_o = self.space.output_geometry(&o).unwrap_or_default();
        let mappa = layer_map_for_output(&o);
        let livello = |strato: Layer| -> Option<Sotto> {
            let rel = p - geo_o.loc.to_f64();
            let l = mappa.layer_under(strato, rel)?;
            let g = mappa.layer_geometry(l)?;
            let (s, sp) = l.surface_under(rel - g.loc.to_f64(), WindowSurfaceType::ALL)?;
            Some(Sotto::Superficie(s, (sp + g.loc + geo_o.loc).to_f64(), Some(l.wl_surface().clone())))
        };
        if let Some(s) = livello(Layer::Overlay).or_else(|| livello(Layer::Top)) {
            return s;
        }
        for w in self.space.elements().rev() {
            let Some(f) = self.finestra(w) else { continue };
            let barra = Rett::new(f.tessera.x, f.tessera.y, f.tessera.w, BARRA);
            if barra.contiene(p.x, p.y) {
                let parte = decor::parte(barra.w, p.x - barra.x as f64, p.y - barra.y as f64);
                return Sotto::Barra(w.clone(), parte);
            }
            let Some(loc) = self.space.element_location(w) else { continue };
            let origine = loc - w.geometry().loc;
            if let Some((s, sp)) = w.surface_under(p - origine.to_f64(), WindowSurfaceType::ALL) {
                return Sotto::Superficie(s, (sp + origine).to_f64(), None);
            }
            // dentro la tessera ma fuori dalla superficie (client più piccolo): nessuno
            if f.tessera.contiene(p.x, p.y) {
                return Sotto::Niente;
            }
        }
        livello(Layer::Bottom).or_else(|| livello(Layer::Background)).unwrap_or(Sotto::Niente)
    }

    /// Tastiera a una superficie di livello che la vuole (anello, cassetti).
    pub fn fuoco_a_livello(&mut self, s: WlSurface) {
        let serial = SERIAL_COUNTER.next_serial();
        self.fuoco_livello = Some(s.clone());
        if let Some(kb) = self.seat.get_keyboard() {
            kb.set_focus(self, Some(s), serial);
        }
    }

    /// Dopo un commit di livello: chi chiede la tastiera in esclusiva la ottiene,
    /// chi la rilascia la restituisce alla finestra attiva.
    pub fn controlla_tastiera_livelli(&mut self) {
        let Some(o) = self.uscita() else { return };
        let esclusiva = {
            let mappa = layer_map_for_output(&o);
            let mut trovata = None;
            for strato in [Layer::Overlay, Layer::Top] {
                for l in mappa.layers_on(strato).rev() {
                    let ki = with_states(l.wl_surface(), |s| {
                        s.cached_state.get::<LayerSurfaceCachedState>().current().keyboard_interactivity
                    });
                    if ki == KeyboardInteractivity::Exclusive {
                        trovata = Some(l.wl_surface().clone());
                        break;
                    }
                }
                if trovata.is_some() {
                    break;
                }
            }
            trovata
        };
        match esclusiva {
            Some(s) if self.fuoco_livello.as_ref() != Some(&s) => self.fuoco_a_livello(s),
            None if self.fuoco_livello.is_some() => {
                // il livello non vuole più la tastiera (o è sparito)
                let ancora = self.fuoco_livello.as_ref().map(|s| s.is_alive()).unwrap_or(false)
                    && layer_map_for_output(&o)
                        .layer_for_surface(self.fuoco_livello.as_ref().unwrap(), WindowSurfaceType::TOPLEVEL)
                        .map(|l| {
                            with_states(l.wl_surface(), |s| {
                                s.cached_state.get::<LayerSurfaceCachedState>().current().keyboard_interactivity
                            }) == KeyboardInteractivity::OnDemand
                        })
                        .unwrap_or(false);
                if !ancora {
                    let w = self.finestre.last().map(|f| f.window.clone());
                    let attiva = self.space.elements().rev().find(|e| self.finestra(e).is_some()).cloned().or(w);
                    self.dai_fuoco(attiva);
                }
            }
            _ => {}
        }
    }

    /// Ricarica il tema da corewmctl; le barre si ridisegnano.
    pub fn ricarica_tema(&mut self) {
        let Some(t) = Tema::da_corewmctl() else { return };
        if t.carattere_titoli != self.tema.carattere_titoli {
            self.carattere = crate::tema::carica_carattere(&t.carattere_titoli);
        }
        tracing::info!("tema: {} ({})", t.nome, t.schema);
        let fessura_cambiata = t.fessura != self.tema.fessura;
        self.tema = t;
        self.cursore_buf = None;
        for f in &mut self.finestre {
            f.deco = None;
        }
        if fessura_cambiata {
            self.disponi();
        }
    }

    /// Legge dalla configurazione il tasto dell'anello.
    pub fn ricarica_config(&mut self) {
        let ctl = std::env::var("COREWM_CTL").unwrap_or_else(|_| "corewmctl".into());
        let testo = std::process::Command::new(ctl)
            .args(["--json", "config"])
            .output()
            .ok()
            .filter(|o| o.status.success())
            .map(|o| String::from_utf8_lossy(&o.stdout).to_string());
        let scelto = testo
            .and_then(|t| serde_json::from_str::<serde_json::Value>(&t).ok())
            .and_then(|v| v["tasto_anello"].as_str().map(String::from))
            .unwrap_or_else(|| "Super".into());
        let mut c = crate::tasti::analizza(&scelto).or_else(|| crate::tasti::analizza("Super"));
        if self.annidato {
            let al_posto = match self.modificatore {
                Modificatore::Alt => crate::tasti::Modificatore::Alt,
                Modificatore::Super => crate::tasti::Modificatore::Super,
            };
            c = c.map(|c| crate::tasti::adatta_annidato(c, al_posto));
        }
        tracing::info!("tasto dell'anello: {scelto} ({c:?})");
        self.tasto_anello = c;
    }

    /// Apre o chiude l'anello della shell.
    pub fn alterna_anello(&self) {
        self.esegui("qs -c corewm ipc call anello alterna");
    }

    /// Tiene allineati gli elenchi delle finestre per barre e task manager.
    pub fn aggiorna_elenchi(&mut self) {
        let attiva = self.attiva();
        let info: Vec<crate::elenco_wlr::Info> = self
            .finestre
            .iter()
            .filter(|f| f.verificata)
            .map(|f| {
                let (titolo, app) = CoreWm::titolo(&f.window);
                let uscita = self
                    .space
                    .outputs_for_element(&f.window)
                    .into_iter()
                    .next()
                    .or_else(|| self.uscita());
                crate::elenco_wlr::Info { id: f.id, titolo, app, attiva: attiva.as_ref() == Some(&f.window), uscita }
            })
            .collect();
        let dh = self.display_handle.clone();
        self.elenco_wlr.aggiorna(&dh, &info);
    }

    pub fn esegui(&self, comando: &str) {
        tracing::info!("avvio: {comando}");
        let r = std::process::Command::new("sh")
            .arg("-c")
            .arg(comando)
            .env("WAYLAND_DISPLAY", &self.socket_name)
            .env("XDG_CURRENT_DESKTOP", "CoreWM")
            .env_remove("SWAYSOCK")
            .spawn();
        if let Err(e) = r {
            tracing::warn!("impossibile avviare {comando}: {e}");
        }
    }
}

pub enum Sotto {
    /// Superficie di un client, posizione della sua origine, e la superficie di
    /// livello a cui appartiene (se è un livello).
    Superficie(WlSurface, Point<f64, Logical>, Option<WlSurface>),
    Barra(Window, Parte),
    Niente,
}

#[derive(Default)]
pub struct StatoCliente {
    pub compositor_state: CompositorClientState,
}

impl ClientData for StatoCliente {
    fn initialized(&self, _client_id: ClientId) {}
    fn disconnected(&self, _client_id: ClientId, _reason: DisconnectReason) {}
}
