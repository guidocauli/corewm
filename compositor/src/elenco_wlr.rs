// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// wlr-foreign-toplevel-management: elenco delle finestre con titolo, app e
// stato, più le richieste "attiva" e "chiudi". Lo usano il task manager di
// Core:WM (ToplevelManager di Quickshell), waybar e le altre barre.

use std::collections::HashMap;

use smithay::{
    output::Output,
    reexports::{
        wayland_protocols_wlr::foreign_toplevel::v1::server::{
            zwlr_foreign_toplevel_handle_v1::{self as maniglia, ZwlrForeignToplevelHandleV1},
            zwlr_foreign_toplevel_manager_v1::{self as gestore, ZwlrForeignToplevelManagerV1},
        },
        wayland_server::{Client, DataInit, Dispatch, DisplayHandle, GlobalDispatch, New, Resource},
    },
};

use crate::state::CoreWm;

const VERSIONE: u32 = 3;

/// Quello che il protocollo deve sapere di una finestra.
#[derive(Clone, Debug, PartialEq)]
pub struct Info {
    pub id: u64,
    pub titolo: String,
    pub app: String,
    pub attiva: bool,
    pub massimizzata: bool,
    pub schermo_intero: bool,
    pub minimizzata: bool,
    pub uscita: Option<Output>,
}

#[derive(Default)]
struct Voce {
    maniglie: Vec<(ZwlrForeignToplevelManagerV1, ZwlrForeignToplevelHandleV1)>,
    inviato: Option<Info>,
}

#[derive(Default)]
pub struct ElencoWlr {
    gestori: Vec<ZwlrForeignToplevelManagerV1>,
    voci: HashMap<u64, Voce>,
    ordine: Vec<u64>,
}

fn stato(i: &Info) -> Vec<u8> {
    let mut v = Vec::new();
    for (si, s) in [
        (i.attiva, maniglia::State::Activated),
        (i.massimizzata, maniglia::State::Maximized),
        (i.schermo_intero, maniglia::State::Fullscreen),
        (i.minimizzata, maniglia::State::Minimized),
    ] {
        if si {
            v.extend_from_slice(&(s as u32).to_ne_bytes());
        }
    }
    v
}

fn manda_tutto(dh: &DisplayHandle, m: &ZwlrForeignToplevelHandleV1, i: &Info) {
    m.title(i.titolo.clone());
    m.app_id(i.app.clone());
    if let (Some(o), Ok(client)) = (&i.uscita, dh.get_client(m.id())) {
        for wl in o.client_outputs(&client) {
            m.output_enter(&wl);
        }
    }
    m.state(stato(i));
    m.done();
}

impl ElencoWlr {
    pub fn new(dh: &DisplayHandle) -> Self {
        dh.create_global::<CoreWm, ZwlrForeignToplevelManagerV1, ()>(VERSIONE, ());
        ElencoWlr::default()
    }

    fn nuova_maniglia(dh: &DisplayHandle, g: &ZwlrForeignToplevelManagerV1, i: &Info) -> Option<ZwlrForeignToplevelHandleV1> {
        let client = dh.get_client(g.id()).ok()?;
        let m = client
            .create_resource::<ZwlrForeignToplevelHandleV1, u64, CoreWm>(dh, g.version(), i.id)
            .ok()?;
        g.toplevel(&m);
        manda_tutto(dh, &m, i);
        Some(m)
    }

    /// Allinea i client all'elenco attuale: nuove finestre, cambi, chiusure.
    pub fn aggiorna(&mut self, dh: &DisplayHandle, finestre: &[Info]) {
        let vivi: Vec<u64> = finestre.iter().map(|f| f.id).collect();
        self.voci.retain(|id, v| {
            if vivi.contains(id) {
                return true;
            }
            for (_, m) in &v.maniglie {
                m.closed();
            }
            false
        });
        self.ordine.retain(|id| vivi.contains(id));
        for i in finestre {
            if !self.ordine.contains(&i.id) {
                self.ordine.push(i.id);
            }
            let voce = self.voci.entry(i.id).or_default();
            // maniglie per i gestori che ancora non conoscono questa finestra
            for g in &self.gestori {
                if !voce.maniglie.iter().any(|(gg, _)| gg == g) {
                    if let Some(m) = Self::nuova_maniglia(dh, g, i) {
                        voce.maniglie.push((g.clone(), m));
                    }
                }
            }
            if let Some(prima) = &voce.inviato {
                if prima != i {
                    for (_, m) in &voce.maniglie {
                        if prima.titolo != i.titolo {
                            m.title(i.titolo.clone());
                        }
                        if prima.app != i.app {
                            m.app_id(i.app.clone());
                        }
                        if prima.uscita != i.uscita {
                            if let Ok(client) = dh.get_client(m.id()) {
                                if let Some(o) = &prima.uscita {
                                    for wl in o.client_outputs(&client) {
                                        m.output_leave(&wl);
                                    }
                                }
                                if let Some(o) = &i.uscita {
                                    for wl in o.client_outputs(&client) {
                                        m.output_enter(&wl);
                                    }
                                }
                            }
                        }
                        // attiva, massimizzata, schermo intero, minimizzata: prima
                        // si rimandava solo al cambio dell'attiva, e una finestra
                        // minimizzata senza cambio di fuoco restava «normale»
                        if stato(prima) != stato(i) {
                            m.state(stato(i));
                        }
                        m.done();
                    }
                }
            }
            voce.inviato = Some(i.clone());
        }
    }

    fn nuovo_gestore(&mut self, dh: &DisplayHandle, g: ZwlrForeignToplevelManagerV1) {
        for id in &self.ordine {
            if let Some(v) = self.voci.get_mut(id) {
                if let Some(i) = v.inviato.clone() {
                    if let Some(m) = Self::nuova_maniglia(dh, &g, &i) {
                        v.maniglie.push((g.clone(), m));
                    }
                }
            }
        }
        self.gestori.push(g);
    }

    fn togli_gestore(&mut self, g: &ZwlrForeignToplevelManagerV1) {
        self.gestori.retain(|x| x != g);
        for v in self.voci.values_mut() {
            v.maniglie.retain(|(gg, _)| gg != g);
        }
    }

    fn togli_maniglia(&mut self, m: &ZwlrForeignToplevelHandleV1) {
        for v in self.voci.values_mut() {
            v.maniglie.retain(|(_, mm)| mm != m);
        }
    }
}

impl GlobalDispatch<ZwlrForeignToplevelManagerV1, ()> for CoreWm {
    fn bind(
        state: &mut Self,
        dh: &DisplayHandle,
        _client: &Client,
        risorsa: New<ZwlrForeignToplevelManagerV1>,
        _dati: &(),
        init: &mut DataInit<'_, Self>,
    ) {
        let g = init.init(risorsa, ());
        state.elenco_wlr.nuovo_gestore(dh, g);
    }
}

impl Dispatch<ZwlrForeignToplevelManagerV1, ()> for CoreWm {
    fn request(
        state: &mut Self,
        _client: &Client,
        g: &ZwlrForeignToplevelManagerV1,
        richiesta: gestore::Request,
        _dati: &(),
        _dh: &DisplayHandle,
        _init: &mut DataInit<'_, Self>,
    ) {
        if let gestore::Request::Stop = richiesta {
            state.elenco_wlr.togli_gestore(g);
            g.finished();
        }
    }

    fn destroyed(state: &mut Self, _client: smithay::reexports::wayland_server::backend::ClientId, g: &ZwlrForeignToplevelManagerV1, _dati: &()) {
        state.elenco_wlr.togli_gestore(g);
    }
}

impl Dispatch<ZwlrForeignToplevelHandleV1, u64> for CoreWm {
    fn request(
        state: &mut Self,
        _client: &Client,
        m: &ZwlrForeignToplevelHandleV1,
        richiesta: maniglia::Request,
        id: &u64,
        _dh: &DisplayHandle,
        _init: &mut DataInit<'_, Self>,
    ) {
        let w = state.finestre.iter().find(|f| f.id == *id).map(|f| f.window.clone());
        match richiesta {
            maniglia::Request::Activate { .. } => {
                if let Some(w) = w {
                    state.dai_fuoco(Some(w));
                }
            }
            maniglia::Request::Close => {
                if let Some(w) = w {
                    state.chiudi(&w);
                }
            }
            maniglia::Request::Destroy => state.elenco_wlr.togli_maniglia(m),
            maniglia::Request::SetMaximized => {
                if let Some(w) = w {
                    state.imposta_massimizzata(&w, true);
                }
            }
            maniglia::Request::UnsetMaximized => {
                if let Some(w) = w {
                    state.imposta_massimizzata(&w, false);
                }
            }
            maniglia::Request::SetFullscreen { .. } => {
                if let Some(w) = w {
                    state.imposta_schermo_intero(&w, true);
                }
            }
            maniglia::Request::UnsetFullscreen => {
                if let Some(w) = w {
                    state.imposta_schermo_intero(&w, false);
                }
            }
            maniglia::Request::SetMinimized => {
                if let Some(w) = w {
                    state.imposta_minimizzata(&w, true);
                }
            }
            maniglia::Request::UnsetMinimized => {
                if let Some(w) = w {
                    state.imposta_minimizzata(&w, false);
                }
            }
            _ => {}
        }
    }

    fn destroyed(state: &mut Self, _client: smithay::reexports::wayland_server::backend::ClientId, m: &ZwlrForeignToplevelHandleV1, _id: &u64) {
        state.elenco_wlr.togli_maniglia(m);
    }
}
