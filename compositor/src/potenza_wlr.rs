// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// wlr-output-power-management: accensione e riposo (DPMS) dei monitor da
// parte dei client, come `swayidle timeout 600 'wlopm --off *'` o wlopm.

use smithay::{
    output::Output,
    reexports::{
        wayland_protocols_wlr::output_power_management::v1::server::{
            zwlr_output_power_manager_v1::{self as gestore, ZwlrOutputPowerManagerV1},
            zwlr_output_power_v1::{self as potenza, Mode, ZwlrOutputPowerV1},
        },
        wayland_server::{Client, DataInit, Dispatch, DisplayHandle, GlobalDispatch, New, Resource},
    },
};

use crate::state::CoreWm;

pub fn crea_globale(dh: &DisplayHandle) {
    dh.create_global::<CoreWm, ZwlrOutputPowerManagerV1, ()>(1, ());
}

/// Comunica il nuovo stato di un monitor a chi lo segue.
pub fn avvisa(st: &mut CoreWm, o: &Output, acceso: bool) {
    let nome = o.name();
    st.potenze_wlr.retain(|(p, _)| p.is_alive());
    for (p, n) in &st.potenze_wlr {
        if *n == nome {
            p.mode(if acceso { Mode::On } else { Mode::Off });
        }
    }
}

impl GlobalDispatch<ZwlrOutputPowerManagerV1, ()> for CoreWm {
    fn bind(
        _state: &mut Self,
        _dh: &DisplayHandle,
        _client: &Client,
        risorsa: New<ZwlrOutputPowerManagerV1>,
        _dati: &(),
        init: &mut DataInit<'_, Self>,
    ) {
        init.init(risorsa, ());
    }
}

impl Dispatch<ZwlrOutputPowerManagerV1, ()> for CoreWm {
    fn request(
        state: &mut Self,
        _client: &Client,
        _g: &ZwlrOutputPowerManagerV1,
        richiesta: gestore::Request,
        _dati: &(),
        _dh: &DisplayHandle,
        init: &mut DataInit<'_, Self>,
    ) {
        if let gestore::Request::GetOutputPower { id, output } = richiesta {
            let uscita = Output::from_resource(&output);
            let nome = uscita.as_ref().map(|o| o.name()).unwrap_or_default();
            let p = init.init(id, nome.clone());
            match uscita {
                Some(o) => {
                    p.mode(if state.a_riposo(&o) { Mode::Off } else { Mode::On });
                    state.potenze_wlr.push((p, nome));
                }
                None => p.failed(),
            }
        }
    }
}

impl Dispatch<ZwlrOutputPowerV1, String> for CoreWm {
    fn request(
        state: &mut Self,
        _client: &Client,
        p: &ZwlrOutputPowerV1,
        richiesta: potenza::Request,
        nome: &String,
        _dh: &DisplayHandle,
        _init: &mut DataInit<'_, Self>,
    ) {
        match richiesta {
            potenza::Request::SetMode { mode } => {
                let Some(o) = state.uscite_note.iter().find(|o| o.name() == *nome).cloned() else {
                    p.failed();
                    return;
                };
                match mode.into_result() {
                    Ok(Mode::Off) => state.imposta_riposo(&o, true),
                    Ok(Mode::On) => {
                        // il pannello interno resta spento a coperchio chiuso
                        if !(state.alimentazione.coperchio_chiuso && crate::alimentazione::interno(nome)) {
                            state.imposta_riposo(&o, false);
                        }
                    }
                    _ => p.post_error(potenza::Error::InvalidMode, "modo non valido"),
                }
            }
            potenza::Request::Destroy => state.potenze_wlr.retain(|(x, _)| x != p),
            _ => {}
        }
    }

    fn destroyed(state: &mut Self, _client: smithay::reexports::wayland_server::backend::ClientId, p: &ZwlrOutputPowerV1, _n: &String) {
        state.potenze_wlr.retain(|(x, _)| x != p);
    }
}
