// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Gestori dei protocolli Wayland.

use smithay::reexports::wayland_server::protocol::wl_data_device_manager::DndAction;
use smithay::{
    backend::renderer::utils::on_commit_buffer_handler,
    delegate_compositor, delegate_cursor_shape, delegate_data_control, delegate_data_device,
    delegate_foreign_toplevel_list, delegate_fractional_scale, delegate_layer_shell, delegate_output,
    delegate_presentation, delegate_primary_selection, delegate_seat, delegate_shm, delegate_single_pixel_buffer,
    delegate_viewporter, delegate_xdg_activation, delegate_xdg_decoration, delegate_xdg_dialog,
    delegate_xdg_foreign, delegate_xdg_shell,
    desktop::{
        find_popup_root_surface, get_popup_toplevel_coords, layer_map_for_output, LayerSurface, PopupKind,
        PopupKeyboardGrab, PopupPointerGrab, PopupUngrabStrategy, Window, WindowSurfaceType,
    },
    input::{
        pointer::{CursorImageStatus, Focus},
        Seat, SeatHandler, SeatState,
    },
    output::Output,
    reexports::{
        wayland_protocols::xdg::decoration::zv1::server::zxdg_toplevel_decoration_v1::Mode as ModoDecorazione,
        wayland_server::{
            protocol::{wl_buffer, wl_data_source::WlDataSource, wl_output, wl_seat, wl_surface::WlSurface},
            Client, Resource,
        },
    },
    utils::Serial,
    wayland::{
        buffer::BufferHandler,
        compositor::{get_parent, is_sync_subsurface, with_states, CompositorClientState, CompositorHandler, CompositorState, SurfaceAttributes},
        fractional_scale::{with_fractional_scale, FractionalScaleHandler},
        foreign_toplevel_list::{ForeignToplevelListHandler, ForeignToplevelListState},
        output::OutputHandler,
        selection::{
            data_device::{set_data_device_focus, ClientDndGrabHandler, DataDeviceHandler, DataDeviceState, ServerDndGrabHandler},
            primary_selection::{set_primary_focus, PrimarySelectionHandler, PrimarySelectionState},
            wlr_data_control::{DataControlHandler, DataControlState},
            SelectionHandler,
        },
        shell::{
            wlr_layer::{Layer, LayerSurface as WlrLayerSurface, LayerSurfaceData, WlrLayerShellHandler, WlrLayerShellState},
            xdg::{
                decoration::XdgDecorationHandler, dialog::XdgDialogHandler, PopupSurface, PositionerState,
                ToplevelSurface, XdgShellHandler, XdgShellState, XdgToplevelSurfaceData,
            },
        },
        shm::{ShmHandler, ShmState},
        xdg_activation::{XdgActivationHandler, XdgActivationState, XdgActivationToken, XdgActivationTokenData},
        xdg_foreign::{XdgForeignHandler, XdgForeignState},
    },
};

use crate::{
    layout::Rett,
    state::{CoreWm, Finestra, StatoCliente},
};

// ------------------------------------------------------------------ compositor

impl CompositorHandler for CoreWm {
    fn compositor_state(&mut self) -> &mut CompositorState {
        &mut self.compositor_state
    }

    fn client_compositor_state<'a>(&self, client: &'a Client) -> &'a CompositorClientState {
        &client.get_data::<StatoCliente>().unwrap().compositor_state
    }

    fn commit(&mut self, superficie: &WlSurface) {
        // solo un commit che cambia qualcosa risveglia gli schermi a riposo:
        // un client che chiede solo il prossimo frame callback non deve
        // riportare ION al ritmo pieno del monitor
        let cambia = with_states(superficie, |s| {
            let mut a = s.cached_state.get::<SurfaceAttributes>();
            let a = a.current();
            !a.damage.is_empty() || a.buffer.is_some()
        });
        on_commit_buffer_handler::<Self>(superficie);
        if cambia {
            crate::tty::sveglia(self);
        }
        // icona di un trascinamento: si sposta come chiede l'app
        if let Some(t) = self.trascinamento.as_mut().filter(|t| t.icona.as_ref() == Some(superficie)) {
            let delta = with_states(superficie, |s| s.cached_state.get::<SurfaceAttributes>().current().buffer_delta.take());
            if let Some(d) = delta {
                t.scarto += d;
            }
        }
        if !is_sync_subsurface(superficie) {
            let mut radice = superficie.clone();
            while let Some(p) = get_parent(&radice) {
                radice = p;
            }
            if crate::state::conta_commit_attivo() {
                self.conta_commit(&radice);
            }
            if let Some(w) = self.window_di(&radice) {
                w.on_commit();
                self.misura_dialogo(&w);
                self.controlla_misura(&w);
                self.richiama_misura(&w);
                let da_verificare = self.finestra(&w).map(|f| !f.verificata).unwrap_or(false);
                if da_verificare && w.geometry().size.w > 0 {
                    self.verifica(&w);
                    if self.fuoco_livello.is_none() {
                        self.dai_fuoco(Some(w.clone()));
                    }
                }
            }
        }
        self.commit_xdg(superficie);
        self.commit_livello(superficie);
    }
}

impl CoreWm {
    fn richiesta_trascina(&mut self, s: &ToplevelSurface, modo: crate::state::ModoTrascina, serial: Serial) {
        self.richiesta_trascina_bordi(s, modo, (1, 1), serial);
    }

    fn richiesta_trascina_bordi(&mut self, s: &ToplevelSurface, modo: crate::state::ModoTrascina, bordi: (i8, i8), serial: Serial) {
        let Some(p) = self.seat.get_pointer() else { return };
        // solo con il tasto ancora premuto dal clic che l'app ha ricevuto (la
        // presa implicita del clic ha lo stesso serial): il trascinamento
        // finisce al rilascio
        if !p.has_grab(serial) || self.trascina.is_some() {
            return;
        }
        let Some(w) = self.window_di(s.wl_surface()) else { return };
        let ferma = self.finestra(&w).map(|f| f.massimizzata || f.schermo_intero).unwrap_or(true);
        if ferma {
            return;
        }
        let pos = p.current_location();
        self.inizia_bordi(w, pos, modo, bordi);
    }

    fn commit_xdg(&mut self, superficie: &WlSurface) {
        if let Some(w) = self.window_di(superficie) {
            let inviato = with_states(superficie, |s| {
                s.data_map.get::<XdgToplevelSurfaceData>().unwrap().lock().unwrap().initial_configure_sent
            });
            if !inviato {
                self.prepara_dialogo(&w);
                w.toplevel().unwrap().send_configure();
            }
        }
        self.popups.commit(superficie);
        if let Some(PopupKind::Xdg(ref p)) = self.popups.find_popup(superficie) {
            if !p.is_initial_configure_sent() {
                let _ = p.send_configure();
            }
        }
    }

    fn commit_livello(&mut self, superficie: &WlSurface) {
        // il livello può stare su qualunque monitor (anche spento o specchio),
        // non solo su quello con il fuoco
        let Some(o) = self
            .uscite_note
            .iter()
            .find(|o| layer_map_for_output(o).layer_for_surface(superficie, WindowSurfaceType::TOPLEVEL).is_some())
            .cloned()
        else {
            return;
        };
        let inviato = with_states(superficie, |s| {
            s.data_map.get::<LayerSurfaceData>().unwrap().lock().unwrap().initial_configure_sent
        });
        {
            let mut mappa = layer_map_for_output(&o);
            mappa.arrange();
            if !inviato {
                if let Some(l) = mappa.layer_for_surface(superficie, WindowSurfaceType::TOPLEVEL) {
                    l.layer_surface().send_configure();
                }
            }
        }
        // le zone esclusive (barra, linguette fissate) cambiano lo spazio delle tessere
        self.disponi();
        self.controlla_tastiera_livelli();
        // Seraph compare sul monitor del puntatore: glielo si dice appena il
        // suo pannello c'è, senza aspettare che il mouse si muova
        if self.greeter {
            if let Some(p) = self.seat.get_pointer().filter(|p| p.current_focus().is_none()) {
                self.movimento(p.current_location(), crate::condivisione::ms());
            }
        }
    }
}

impl BufferHandler for CoreWm {
    fn buffer_destroyed(&mut self, _buffer: &wl_buffer::WlBuffer) {}
}

impl ShmHandler for CoreWm {
    fn shm_state(&self) -> &ShmState {
        &self.shm_state
    }
}

delegate_compositor!(CoreWm);
delegate_shm!(CoreWm);

// ------------------------------------------------------------------- xdg-shell

impl XdgShellHandler for CoreWm {
    fn xdg_shell_state(&mut self) -> &mut XdgShellState {
        &mut self.xdg_shell_state
    }

    fn new_toplevel(&mut self, superficie: ToplevelSurface) {
        // decorazioni lato server di base: le disegna Core:WM
        superficie.with_pending_state(|s| s.decoration_mode = Some(ModoDecorazione::ServerSide));
        // la scala del monitor corrente prima del primo buffer
        if let Some(o) = self.uscita() {
            crate::scala::imposta_albero(superficie.wl_surface(), &o);
        }
        // app di Core:WM in Quickshell: identità dalla riga di comando
        if let Some(c) = superficie.wl_surface().client() {
            if let Ok(cred) = c.get_credentials(&self.display_handle) {
                if let Some(a) = crate::state::app_id_quickshell(cred.pid) {
                    with_states(superficie.wl_surface(), |s| {
                        s.data_map.insert_if_missing(|| crate::state::AppIdCoreWm(a));
                    });
                }
            }
        }
        let window = Window::new_wayland_window(superficie);
        let elenco = Some(self.foreign_toplevel_state.new_toplevel::<Self>("", ""));
        let id = self.prossimo_id;
        self.prossimo_id += 1;
        let spazio = self.spazio_attivo();
        self.finestre.push(Finestra {
            id,
            spazio,
            urgente: false,
            window: window.clone(),
            fluttuante: false,
            geo_fluttuante: None,
            tessera: Rett::default(),
            verificata: false,
            deco: None,
            bordi: Default::default(),
            elenco,
            titolo_inviato: Default::default(),
            uso: 0,
            schermo_intero: false,
            massimizzata: false,
            gruppo: false,
            minimizzata: false,
            decorazione: Default::default(),
            angoli: Vec::new(),
            lati_sfumati: [None, None],
            moto: Default::default(),
            csd: false,
            peso: 1.0,
            fuori_vista: false,
            uscente_fino: None,
            scivola: None,
            corretta: None,
            scelta: false,
            bordo: 1,
            nata: std::time::Instant::now(),
            chiusura: None,
            genitore: None,
            staccata: false,
        });
        self.space.map_element(window, (0, 0), false);
        // il fuoco arriva al primo buffer: prima della configurazione alcuni
        // client (foot) non sono pronti a ricevere la tastiera
        self.disponi();
    }

    // genitore arrivato dopo la comparsa (o cambiato): la finestra è un
    // dialogo, esce dal tiling e si aggancia
    fn parent_changed(&mut self, superficie: ToplevelSurface) {
        if superficie.parent().is_none() {
            return;
        }
        if let Some(w) = self.window_di(superficie.wl_surface()) {
            self.rendi_dialogo(&w);
        }
    }

    // risposta al ping (state::controlla_ping): il client risponde di nuovo
    fn client_pong(&mut self, client: smithay::wayland::shell::xdg::ShellClient) {
        crate::state::pong(&client);
    }

    fn toplevel_destroyed(&mut self, superficie: ToplevelSurface) {
        let Some(i) = self
            .finestre
            .iter()
            .position(|f| f.window.toplevel().map(|t| t == &superficie).unwrap_or(false))
        else {
            return;
        };
        // il genitore (per un dialogo) va letto prima che la superficie sparisca
        let genitore = superficie.parent().or_else(|| self.finestre[i].genitore.clone());
        let dove = self.space.element_location(&self.finestre[i].window);
        let f = self.finestre.remove(i);
        // chiusa dopo la nostra richiesta: l'istantanea svanisce al suo posto
        self.fantasma_da(&f, dove);
        if let Some(h) = &f.elenco {
            self.foreign_toplevel_state.remove_toplevel(h);
        }
        self.space.unmap_elem(&f.window);
        if self.trascina.as_ref().map(|t| t.window == f.window).unwrap_or(false) {
            self.trascina = None;
            self.aggancio = None;
            self.aggancio_vuoto = None;
            self.libera_viste();
        }
        if self.bersaglio.as_ref() == Some(&f.window) {
            self.bersaglio = None;
        }
        if self.aggancio.as_ref().map(|(b, _)| b == &f.window).unwrap_or(false) {
            self.aggancio = None;
        }
        self.disponi();
        if self.fuoco_livello.is_none() && self.attiva().is_none() {
            let n = self.spazio_attivo();
            // il genitore del dialogo chiuso, altrimenti la finestra usata prima
            let prossima = self.usata_prima(n, genitore.as_ref());
            self.dai_fuoco(prossima);
        }
    }

    fn new_popup(&mut self, superficie: PopupSurface, _positioner: PositionerState) {
        self.libera_popup(&superficie);
        let _ = self.popups.track_popup(PopupKind::Xdg(superficie));
    }

    fn reposition_request(&mut self, superficie: PopupSurface, positioner: PositionerState, token: u32) {
        superficie.with_pending_state(|s| {
            s.geometry = positioner.get_geometry();
            s.positioner = positioner;
        });
        self.libera_popup(&superficie);
        // il protocollo vuole «repositioned» seguito dal configure con la
        // geometria nuova: senza, la posizione resta quella vecchia per l'input
        // (un popup che cresce verso l'alto riceveva il puntatore spostato)
        superficie.send_repositioned(token);
        let _ = superficie.send_configure();
    }

    // App con la barra propria (GTK4, libadwaita): trascinarla sposta la
    // finestra come la barra Next; i bordi la ridimensionano.
    fn move_request(&mut self, s: ToplevelSurface, _seat: wl_seat::WlSeat, serial: Serial) {
        self.richiesta_trascina(&s, crate::state::ModoTrascina::Sposta, serial);
    }

    fn resize_request(
        &mut self,
        s: ToplevelSurface,
        _seat: wl_seat::WlSeat,
        serial: Serial,
        lati: smithay::reexports::wayland_protocols::xdg::shell::server::xdg_toplevel::ResizeEdge,
    ) {
        use smithay::reexports::wayland_protocols::xdg::shell::server::xdg_toplevel::ResizeEdge as L;
        let bordi = match lati {
            L::Top => (0, -1),
            L::Bottom => (0, 1),
            L::Left => (-1, 0),
            L::Right => (1, 0),
            L::TopLeft => (-1, -1),
            L::TopRight => (1, -1),
            L::BottomLeft => (-1, 1),
            _ => (1, 1),
        };
        self.richiesta_trascina_bordi(&s, crate::state::ModoTrascina::Ridimensiona, bordi, serial);
    }

    fn grab(&mut self, superficie: PopupSurface, seat: wl_seat::WlSeat, serial: Serial) {
        // i menu (anche quelli delle applet nella barra) si chiudono con un clic fuori
        let Some(seat) = Seat::<CoreWm>::from_resource(&seat) else { return };
        let tipo = PopupKind::Xdg(superficie);
        let Ok(radice) = find_popup_root_surface(&tipo) else { return };
        let Ok(mut grab) = self.popups.grab_popup(radice, tipo, &seat, serial) else { return };
        if let Some(kb) = seat.get_keyboard() {
            if kb.is_grabbed() && !(kb.has_grab(serial) || kb.has_grab(grab.previous_serial().unwrap_or(serial))) {
                grab.ungrab(PopupUngrabStrategy::All);
                return;
            }
            kb.set_focus(self, grab.current_grab(), serial);
            kb.set_grab(self, PopupKeyboardGrab::new(&grab), serial);
        }
        if let Some(p) = seat.get_pointer() {
            if p.is_grabbed() && !(p.has_grab(serial) || p.has_grab(grab.previous_serial().unwrap_or_else(|| grab.serial()))) {
                grab.ungrab(PopupUngrabStrategy::All);
                return;
            }
            p.set_grab(self, PopupPointerGrab::new(&grab), serial, Focus::Keep);
        }
    }

    fn fullscreen_request(&mut self, superficie: ToplevelSurface, _uscita: Option<wl_output::WlOutput>) {
        match self.window_di(superficie.wl_surface()) {
            Some(w) => self.imposta_schermo_intero(&w, true),
            None => {
                superficie.send_configure();
            }
        }
    }

    fn unfullscreen_request(&mut self, superficie: ToplevelSurface) {
        if let Some(w) = self.window_di(superficie.wl_surface()) {
            self.imposta_schermo_intero(&w, false);
        }
    }

    // il pulsante "riduci" delle app con barra propria
    fn minimize_request(&mut self, superficie: ToplevelSurface) {
        if let Some(w) = self.window_di(superficie.wl_surface()) {
            self.imposta_minimizzata(&w, true);
        }
    }

    fn maximize_request(&mut self, superficie: ToplevelSurface) {
        match self.window_di(superficie.wl_surface()) {
            Some(w) => self.imposta_massimizzata(&w, true),
            None => {
                superficie.send_configure();
            }
        }
    }

    fn unmaximize_request(&mut self, superficie: ToplevelSurface) {
        if let Some(w) = self.window_di(superficie.wl_surface()) {
            self.imposta_massimizzata(&w, false);
        }
    }

    fn title_changed(&mut self, superficie: ToplevelSurface) {
        self.aggiorna_elenco(superficie.wl_surface());
    }

    fn app_id_changed(&mut self, superficie: ToplevelSurface) {
        self.aggiorna_elenco(superficie.wl_surface());
    }
}

impl CoreWm {
    /// Tiene il popup dentro l'uscita, sia per le finestre sia per i livelli.
    fn libera_popup(&self, popup: &PopupSurface) {
        let Ok(radice) = find_popup_root_surface(&PopupKind::Xdg(popup.clone())) else { return };
        // il monitor del genitore: quello della finestra o del livello, non
        // quello con il fuoco (menu delle app su un altro monitor)
        let finestra = self.window_di(&radice);
        let o = match &finestra {
            Some(w) => self.space.outputs_for_element(w).into_iter().next().or_else(|| self.uscita()),
            None => self
                .uscite_note
                .iter()
                .find(|o| layer_map_for_output(o).layer_for_surface(&radice, WindowSurfaceType::TOPLEVEL).is_some())
                .cloned()
                .or_else(|| self.uscita()),
        };
        let Some(o) = o else { return };
        let geo_o = self.space.output_geometry(&o).unwrap_or_default();
        let origine_genitore = if let Some(w) = &finestra {
            let Some(loc) = self.space.element_location(w) else { return };
            loc
        } else {
            let mappa = layer_map_for_output(&o);
            let Some(l) = mappa.layer_for_surface(&radice, WindowSurfaceType::TOPLEVEL) else { return };
            let Some(g) = mappa.layer_geometry(l) else { return };
            g.loc + geo_o.loc
        };
        let mut bersaglio = geo_o;
        bersaglio.loc -= get_popup_toplevel_coords(&PopupKind::Xdg(popup.clone()));
        bersaglio.loc -= origine_genitore;
        popup.with_pending_state(|s| s.geometry = s.positioner.get_unconstrained_geometry(bersaglio));
    }

    /// Titolo e app_id per l'elenco delle finestre (taskbar, panoramiche).
    pub fn aggiorna_elenco(&mut self, superficie: &WlSurface) {
        let Some(w) = self.window_di(superficie) else { return };
        let (titolo, app) = CoreWm::titolo(&w);
        let Some(f) = self.finestra_mut(&w) else { return };
        if f.titolo_inviato == (titolo.clone(), app.clone()) {
            return;
        }
        if let Some(h) = &f.elenco {
            h.send_title(&titolo);
            h.send_app_id(&app);
            h.send_done();
        }
        f.titolo_inviato = (titolo, app);
    }
}

delegate_xdg_shell!(CoreWm);

impl XdgDecorationHandler for CoreWm {
    fn new_decoration(&mut self, t: ToplevelSurface) {
        // chi usa il protocollo senza chiedere nulla riceve la barra Next
        t.with_pending_state(|s| s.decoration_mode = Some(ModoDecorazione::ServerSide));
        self.decorazione_scelta(t.wl_surface(), crate::state::Decorazione::Server);
        if t.is_initial_configure_sent() {
            t.send_pending_configure();
        }
    }
    fn request_mode(&mut self, t: ToplevelSurface, modo: ModoDecorazione) {
        // il modo client (barra propria, es. libadwaita) si concede, a meno
        // che corewm.toml non chieda decorazioni = "next"
        let (modo, d) = if modo == ModoDecorazione::ClientSide && !self.decorazioni_next {
            (ModoDecorazione::ClientSide, crate::state::Decorazione::Client)
        } else {
            (ModoDecorazione::ServerSide, crate::state::Decorazione::Server)
        };
        t.with_pending_state(|s| s.decoration_mode = Some(modo));
        self.decorazione_scelta(t.wl_surface(), d);
        if t.is_initial_configure_sent() {
            t.send_pending_configure();
        }
    }
    fn unset_mode(&mut self, t: ToplevelSurface) {
        self.request_mode(t, ModoDecorazione::ServerSide);
    }
}
delegate_xdg_decoration!(CoreWm);

impl XdgDialogHandler for CoreWm {
    fn modal_changed(&mut self, t: ToplevelSurface, modale: bool) {
        if !modale {
            return;
        }
        // un dialogo modale esce dal tiling e prende il fuoco
        if let Some(w) = self.window_di(t.wl_surface()) {
            self.rendi_dialogo(&w);
        }
    }
}
delegate_xdg_dialog!(CoreWm);

impl XdgActivationHandler for CoreWm {
    fn activation_state(&mut self) -> &mut XdgActivationState {
        &mut self.xdg_activation_state
    }

    fn request_activation(&mut self, _token: XdgActivationToken, dati: XdgActivationTokenData, superficie: WlSurface) {
        // gettoni recenti, nati da un'azione dell'utente: fuoco se la finestra
        // è visibile; altrimenti (o gettone vecchio) la si segna come urgente
        let Some(w) = self.window_di(&superficie) else { return };
        let visibile = self.finestra(&w).map(|f| self.visibile(f.spazio)).unwrap_or(false);
        // concessa dalla shell (clic su una notifica di quell'app): fuoco
        // anche in un altro spazio, una volta sola
        let app = CoreWm::titolo(&w).1;
        self.attivazioni_concesse.retain(|(_, t)| t.elapsed().as_secs() < 5);
        if let Some(i) = self.attivazioni_concesse.iter().position(|(a, _)| crate::ipc::stessa_app(&app, a) > 0) {
            self.attivazioni_concesse.remove(i);
            self.dai_fuoco(Some(w));
        } else if dati.timestamp.elapsed().as_secs() < 10 && visibile {
            self.dai_fuoco(Some(w));
        } else if let Some(f) = self.finestra_mut(&w) {
            f.urgente = true;
        }
    }
}
delegate_xdg_activation!(CoreWm);

impl XdgForeignHandler for CoreWm {
    fn xdg_foreign_state(&mut self) -> &mut XdgForeignState {
        &mut self.xdg_foreign_state
    }
}
delegate_xdg_foreign!(CoreWm);

// ------------------------------------------------------------------ layer-shell

impl WlrLayerShellHandler for CoreWm {
    fn shell_state(&mut self) -> &mut WlrLayerShellState {
        &mut self.layer_shell_state
    }

    fn new_layer_surface(&mut self, superficie: WlrLayerSurface, uscita: Option<wl_output::WlOutput>, _livello: Layer, spazio: String) {
        let Some(o) = uscita.as_ref().and_then(Output::from_resource).or_else(|| self.uscita()) else { return };
        let mut mappa = layer_map_for_output(&o);
        let wl = superficie.wl_surface().clone();
        if let Err(e) = mappa.map_layer(&LayerSurface::new(superficie, spazio)) {
            tracing::warn!("livello rifiutato: {e}");
        }
        drop(mappa);
        crate::scala::imposta_albero(&wl, &o);
    }

    fn layer_destroyed(&mut self, superficie: WlrLayerSurface) {
        for o in self.uscite_note.clone() {
            let mut mappa = layer_map_for_output(&o);
            let trovato = mappa.layers().find(|l| l.layer_surface() == &superficie).cloned();
            if let Some(l) = trovato {
                mappa.unmap_layer(&l);
            }
        }
        self.disponi();
        self.controlla_tastiera_livelli();
    }

    fn new_popup(&mut self, _genitore: WlrLayerSurface, popup: PopupSurface) {
        // menu delle applet: si tiene dentro lo schermo
        // (il popup è già seguito da XdgShellHandler::new_popup)
        self.libera_popup(&popup);
    }
}
delegate_layer_shell!(CoreWm);

// ------------------------------------------------------------------------ seat

impl SeatHandler for CoreWm {
    type KeyboardFocus = WlSurface;
    type PointerFocus = WlSurface;
    type TouchFocus = WlSurface;

    fn seat_state(&mut self) -> &mut SeatState<CoreWm> {
        &mut self.seat_state
    }

    fn cursor_image(&mut self, _seat: &Seat<Self>, immagine: CursorImageStatus) {
        self.cursore = immagine;
        // un cursore nuovo (anche l'attesa che gira) va disegnato subito,
        // pure con lo schermo a riposo
        crate::tty::sveglia(self);
    }

    /// Bloc Maiusc, Bloc Num e Bloc Scorr: i LED delle tastiere seguono lo
    /// stato xkb (con libinput bisogna accenderli a mano su ogni tastiera).
    fn led_state_changed(&mut self, _seat: &Seat<Self>, led: smithay::input::keyboard::LedState) {
        self.led = crate::state::led_libinput(led);
        let l = self.led;
        for d in self.dispositivi.iter_mut() {
            if d.has_capability(smithay::reexports::input::DeviceCapability::Keyboard) {
                d.led_update(l);
            }
        }
    }

    fn focus_changed(&mut self, seat: &Seat<Self>, fuoco: Option<&WlSurface>) {
        let dh = &self.display_handle;
        let client = fuoco.and_then(|s| dh.get_client(s.id()).ok());
        set_data_device_focus(dh, seat, client.clone());
        set_primary_focus(dh, seat, client);
    }
}
delegate_seat!(CoreWm);

impl SelectionHandler for CoreWm {
    type SelectionUserData = ();
}

impl DataDeviceHandler for CoreWm {
    fn data_device_state(&self) -> &DataDeviceState {
        &self.data_device_state
    }
    /// L'azione di un trascinamento la sceglie il compositore con i tasti
    /// premuti, come negli altri desktop: Shift sposta, Ctrl copia, Alt (o
    /// Ctrl+Shift) chiede (i file manager lo usano per il collegamento).
    /// Senza tasti, l'azione preferita dalla destinazione.
    fn action_choice(&mut self, available: DndAction, preferred: DndAction) -> DndAction {
        let m = self.seat.get_keyboard().map(|k| k.modifier_state()).unwrap_or_default();
        crate::handlers::azione_trascinamento(m.ctrl, m.shift, m.alt, available, preferred)
    }
}

/// La scelta dell'azione di un trascinamento (vedi `action_choice`).
pub fn azione_trascinamento(ctrl: bool, shift: bool, alt: bool, available: DndAction, preferred: DndAction) -> DndAction {
    let voluta = if alt || (ctrl && shift) {
        DndAction::Ask
    } else if ctrl {
        DndAction::Copy
    } else if shift {
        DndAction::Move
    } else {
        DndAction::empty()
    };
    if !voluta.is_empty() && available.contains(voluta) {
        return voluta;
    }
    smithay::wayland::selection::data_device::default_action_chooser(available, preferred)
}
impl ClientDndGrabHandler for CoreWm {
    fn started(&mut self, source: Option<WlDataSource>, icon: Option<WlSurface>, _seat: Seat<Self>) {
        let tipi = source
            .as_ref()
            .and_then(|s| smithay::wayland::selection::data_device::with_source_metadata(s, |m| m.mime_types.clone()).ok())
            .unwrap_or_default();
        self.trascinamento = Some(crate::state::TrascinamentoDnd {
            icona: icon,
            scarto: (0, 0).into(),
            tipo: crate::decor::Trascinato::da_tipi(&tipi),
        });
    }

    fn dropped(&mut self, target: Option<WlSurface>, validated: bool, _seat: Seat<Self>) {
        self.trascinamento = None;
        let m = self.seat.get_keyboard().map(|k| k.modifier_state()).unwrap_or_default();
        self.ultimo_rilascio = Some((m.ctrl, m.shift, m.alt, std::time::Instant::now()));
        // rilasciato su un'altra finestra: prende il fuoco, così la vista (se
        // la striscia è scorsa per raggiungerla) resta su di lei
        let dest = target.filter(|_| validated).and_then(|t| {
            self.finestre.iter().find(|f| f.window.toplevel().map(|x| x.wl_surface() == &t).unwrap_or(false)).map(|f| f.window.clone())
        });
        // fuori dal callback: qui Smithay tiene in prestito i dati del seat, e
        // cambiare il fuoco (che rimette il focus degli appunti) lo farebbe cadere
        self.ciclo.insert_idle(move |st| {
            if dest.is_some() {
                st.dai_fuoco(dest);
            }
            st.libera_viste();
        });
    }
}
impl ServerDndGrabHandler for CoreWm {}
delegate_data_device!(CoreWm);

impl PrimarySelectionHandler for CoreWm {
    fn primary_selection_state(&self) -> &PrimarySelectionState {
        &self.primary_selection_state
    }
}
delegate_primary_selection!(CoreWm);

impl DataControlHandler for CoreWm {
    fn data_control_state(&self) -> &DataControlState {
        &self.data_control_state
    }
}
delegate_data_control!(CoreWm);

// --------------------------------------------------------- uscite e altri protocolli

impl OutputHandler for CoreWm {}
delegate_output!(CoreWm);

impl ForeignToplevelListHandler for CoreWm {
    fn foreign_toplevel_list_state(&mut self) -> &mut ForeignToplevelListState {
        &mut self.foreign_toplevel_state
    }
}
delegate_foreign_toplevel_list!(CoreWm);

impl FractionalScaleHandler for CoreWm {
    fn new_fractional_scale(&mut self, superficie: WlSurface) {
        // il monitor corrente: le finestre nuove nascono lì; quando la
        // superficie sta su un monitor, aggiorna_scala_superfici la corregge
        let scala = self.uscita().map(|o| o.current_scale().fractional_scale()).unwrap_or(1.0);
        with_states(&superficie, |s| with_fractional_scale(s, |fs| fs.set_preferred_scale(scala)));
    }
}
delegate_fractional_scale!(CoreWm);

delegate_viewporter!(CoreWm);

// ------------------------------------------- console remote e VM: tastiera e mouse

impl smithay::wayland::keyboard_shortcuts_inhibit::KeyboardShortcutsInhibitHandler for CoreWm {
    fn keyboard_shortcuts_inhibit_state(
        &mut self,
    ) -> &mut smithay::wayland::keyboard_shortcuts_inhibit::KeyboardShortcutsInhibitState {
        &mut self.shortcuts_inhibit_state
    }

    fn new_inhibitor(&mut self, inibitore: smithay::wayland::keyboard_shortcuts_inhibit::KeyboardShortcutsInhibitor) {
        // RDP, VNC, virt-viewer: i tasti vanno alla macchina remota. Si esce
        // sempre con Mod+Esc (e Ctrl+Alt+F1…F12 restano al sistema).
        use smithay::reexports::wayland_server::Resource;
        tracing::info!("una finestra cattura la tastiera (Mod+Esc per rilasciarla)");
        inibitore.activate();
        // lo stile si mostra solo se il blocco dura: si ridisegna allo scadere
        self.catture_da.retain(|id, _| id.is_null() == false && self.finestre.iter().any(|f| f.window.toplevel().map(|t| &t.wl_surface().id() == id).unwrap_or(false)));
        self.catture_da.insert(inibitore.wl_surface().id(), std::time::Instant::now());
        let _ = self.ciclo.insert_source(
            smithay::reexports::calloop::timer::Timer::from_duration(std::time::Duration::from_millis(crate::state::CATTURA_VISIBILE_MS + 20)),
            |_, _, st| {
                crate::tty::sveglia(st);
                smithay::reexports::calloop::timer::TimeoutAction::Drop
            },
        );
    }
}
smithay::delegate_keyboard_shortcuts_inhibit!(CoreWm);

impl smithay::wayland::pointer_constraints::PointerConstraintsHandler for CoreWm {
    fn new_constraint(&mut self, superficie: &WlSurface, puntatore: &smithay::input::pointer::PointerHandle<Self>) {
        // si attiva subito se il puntatore è già sopra la superficie
        if puntatore.current_focus().as_ref() == Some(superficie) {
            smithay::wayland::pointer_constraints::with_pointer_constraint(superficie, puntatore, |c| {
                if let Some(c) = c {
                    c.activate();
                }
            });
        }
    }

    fn cursor_position_hint(
        &mut self,
        _superficie: &WlSurface,
        _puntatore: &smithay::input::pointer::PointerHandle<Self>,
        _posizione: smithay::utils::Point<f64, smithay::utils::Logical>,
    ) {
    }
}
smithay::delegate_pointer_constraints!(CoreWm);
smithay::delegate_relative_pointer!(CoreWm);
smithay::delegate_pointer_gestures!(CoreWm);

// --------------------------------------------------- blocco schermo e inattività

impl smithay::wayland::session_lock::SessionLockHandler for CoreWm {
    fn lock_state(&mut self) -> &mut smithay::wayland::session_lock::SessionLockManagerState {
        &mut self.session_lock_state
    }

    fn lock(&mut self, conferma: smithay::wayland::session_lock::SessionLocker) {
        tracing::info!("sessione bloccata");
        // da qui in poi non si disegna né si raggiunge nulla tranne lo sblocco
        self.blocco.get_or_insert_with(Vec::new);
        // la schermata di sblocco ha sempre il mouse
        self.condivisione_rilascia("lock");
        self.trascina = None;
        self.bersaglio = None;
        self.aggancio = None;
        self.aggancio_vuoto = None;
        self.libera_viste();
        self.nido = None;
        self.attesa_nido = None;
        self.fuoco_al_blocco();
        conferma.lock();
    }

    fn unlock(&mut self) {
        tracing::info!("sessione sbloccata");
        self.blocco = None;
        let n = self.spazio_attivo();
        // la finestra che aveva il fuoco prima del blocco
        let w = self.preferita(n);
        self.dai_fuoco(w);
        self.controlla_tastiera_livelli();
        // finestre e livelli tornano subito, per intero
        self.sbloccato_da = Some(std::time::Instant::now());
        crate::tty::ridisegna_tutto(self);
    }

    fn new_surface(&mut self, superficie: smithay::wayland::session_lock::LockSurface, uscita: wl_output::WlOutput) {
        let Some(o) = Output::from_resource(&uscita) else { return };
        let g = self.space.output_geometry(&o).unwrap_or_default();
        superficie.with_pending_state(|s| s.size = Some((g.size.w.max(1) as u32, g.size.h.max(1) as u32).into()));
        superficie.send_configure();
        if let Some(b) = self.blocco.as_mut() {
            b.retain(|(n, l)| *n != o.name() && l.alive());
            b.push((o.name(), superficie));
        }
        self.fuoco_al_blocco();
    }
}
smithay::delegate_session_lock!(CoreWm);

impl smithay::wayland::idle_notify::IdleNotifierHandler for CoreWm {
    fn idle_notifier_state(&mut self) -> &mut smithay::wayland::idle_notify::IdleNotifierState<Self> {
        &mut self.idle
    }
}
smithay::delegate_idle_notify!(CoreWm);

impl smithay::wayland::idle_inhibit::IdleInhibitHandler for CoreWm {
    fn inhibit(&mut self, superficie: WlSurface) {
        self.inibitori.push(superficie);
        self.idle.set_is_inhibited(true);
    }

    fn uninhibit(&mut self, superficie: WlSurface) {
        self.inibitori.retain(|s| s != &superficie && s.is_alive());
        let inibito = !self.inibitori.is_empty();
        self.idle.set_is_inhibited(inibito);
    }
}
smithay::delegate_idle_inhibit!(CoreWm);

// dmabuf: i client accelerati (GTK4, Firefox, giochi) passano buffer della GPU
impl smithay::wayland::dmabuf::DmabufHandler for CoreWm {
    fn dmabuf_state(&mut self) -> &mut smithay::wayland::dmabuf::DmabufState {
        &mut self.dmabuf.as_mut().expect("dmabuf attivo solo da TTY").0
    }

    fn dmabuf_imported(
        &mut self,
        _globale: &smithay::wayland::dmabuf::DmabufGlobal,
        dmabuf: smithay::backend::allocator::dmabuf::Dmabuf,
        notifica: smithay::wayland::dmabuf::ImportNotifier,
    ) {
        let ok = self.tty.as_mut().map(|t| t.renderer.importa_dmabuf(&dmabuf)).unwrap_or(false);
        if ok {
            let _ = notifica.successful::<CoreWm>();
        } else {
            notifica.failed();
        }
    }
}
smithay::delegate_dmabuf!(CoreWm);
impl smithay::wayland::tablet_manager::TabletSeatHandler for CoreWm {}
delegate_cursor_shape!(CoreWm);
delegate_single_pixel_buffer!(CoreWm);
delegate_presentation!(CoreWm);

// ----------------------------------------------- decorazioni alla KDE (GTK3)
// Di base le barre le disegna ION; chi chiede "client" (GTK3 con la
// GtkHeaderBar) tiene la sua, salvo decorazioni = "next".
impl smithay::wayland::shell::kde::decoration::KdeDecorationHandler for CoreWm {
    fn kde_decoration_state(&self) -> &smithay::wayland::shell::kde::decoration::KdeDecorationState {
        &self.kde_decoration_state
    }

    fn new_decoration(&mut self, s: &WlSurface, d: &smithay::reexports::wayland_protocols_misc::server_decoration::server::org_kde_kwin_server_decoration::OrgKdeKwinServerDecoration) {
        modo_kde(s, d, true, true);
        self.decorazione_scelta(s, crate::state::Decorazione::Server);
    }

    fn request_mode(
        &mut self,
        s: &WlSurface,
        d: &smithay::reexports::wayland_protocols_misc::server_decoration::server::org_kde_kwin_server_decoration::OrgKdeKwinServerDecoration,
        modo: smithay::reexports::wayland_server::WEnum<smithay::reexports::wayland_protocols_misc::server_decoration::server::org_kde_kwin_server_decoration::Mode>,
    ) {
        // GTK3 chiede "client" per le finestre con la barra propria (GtkHeaderBar)
        use smithay::reexports::wayland_server::WEnum;
        let client = matches!(modo, WEnum::Value(smithay::reexports::wayland_protocols_misc::server_decoration::server::org_kde_kwin_server_decoration::Mode::Client)) && !self.decorazioni_next;
        if modo_kde(s, d, !client, false) {
            let scelta = if client { crate::state::Decorazione::Client } else { crate::state::Decorazione::Server };
            self.decorazione_scelta(s, scelta);
        }
    }
}

/// Manda il modo delle decorazioni solo se cambia; vero se è cambiato.
/// Il protocollo lascia al server il compito di evitare il ping-pong: GTK3
/// (Firefox) a ogni "server" ricevuto richiede di nuovo "client", e con le
/// decorazioni Next imposte la risposta uguale ripetuta teneva ION e il
/// client a rimbalzarsi messaggi decine di migliaia di volte al secondo.
fn modo_kde(
    s: &WlSurface,
    d: &smithay::reexports::wayland_protocols_misc::server_decoration::server::org_kde_kwin_server_decoration::OrgKdeKwinServerDecoration,
    server: bool,
    nuova: bool,
) -> bool {
    use smithay::reexports::wayland_protocols_misc::server_decoration::server::org_kde_kwin_server_decoration::Mode;
    struct ModoKde(std::cell::Cell<Option<bool>>);
    let prima = with_states(s, |st| {
        st.data_map.insert_if_missing(|| ModoKde(std::cell::Cell::new(None)));
        st.data_map.get::<ModoKde>().unwrap().0.replace(Some(server))
    });
    if !nuova && prima == Some(server) {
        return false;
    }
    d.mode(if server { Mode::Server } else { Mode::Client });
    true
}
smithay::delegate_kde_decoration!(CoreWm);

#[cfg(test)]
mod prove_trascinamento {
    use super::*;

    #[test]
    fn tasti_e_azioni() {
        let tutte = DndAction::Copy | DndAction::Move | DndAction::Ask;
        assert_eq!(azione_trascinamento(false, true, false, tutte, DndAction::Copy), DndAction::Move);
        assert_eq!(azione_trascinamento(true, false, false, tutte, DndAction::Move), DndAction::Copy);
        assert_eq!(azione_trascinamento(false, false, true, tutte, DndAction::Move), DndAction::Ask);
        assert_eq!(azione_trascinamento(true, true, false, tutte, DndAction::Move), DndAction::Ask);
        // senza tasti: la preferita della destinazione
        assert_eq!(azione_trascinamento(false, false, false, tutte, DndAction::Move), DndAction::Move);
        // il tasto chiede un'azione che la sorgente non offre: si torna alla scelta di base
        assert_eq!(azione_trascinamento(false, true, false, DndAction::Copy, DndAction::Copy), DndAction::Copy);
        assert_eq!(azione_trascinamento(false, false, true, DndAction::Copy | DndAction::Move, DndAction::Move), DndAction::Move);
    }
}

// Campanello delle app (terminali, editor): con l'avviso visivo dell'accessibilità un lampo
impl smithay::wayland::xdg_system_bell::XdgSystemBellHandler for CoreWm {
    fn ring(&mut self, _superficie: Option<smithay::reexports::wayland_server::protocol::wl_surface::WlSurface>) {
        self.lampeggia(false);
    }
}
smithay::delegate_xdg_system_bell!(CoreWm);
