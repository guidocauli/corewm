// corewm-comp — Guido Cauli <guido.cauli@gmail.com>
//
// Tastiera e puntatore: scorciatoie, clic e trascinamenti sulla barra del titolo.

use std::time::Instant;

use smithay::{
    backend::input::{
        AbsolutePositionEvent, Axis, AxisSource, ButtonState, Event, InputBackend, InputEvent, KeyState,
        KeyboardKeyEvent, PointerAxisEvent, PointerButtonEvent,
    },
    input::{
        keyboard::{FilterResult, Keysym},
        pointer::{AxisFrame, ButtonEvent, MotionEvent},
    },
    reexports::wayland_server::protocol::wl_surface::WlSurface,
    utils::{Logical, Point, SERIAL_COUNTER},
    wayland::{
        compositor::{get_parent, with_states},
        shell::wlr_layer::{KeyboardInteractivity, LayerSurfaceCachedState},
    },
};

use crate::{
    decor::Parte,
    layout::Rett,
    state::{CoreWm, Modificatore, Sotto, Trascinamento},
};

const BTN_SINISTRO: u32 = 0x110;
const DOPPIO_CLIC_MS: u128 = 400;
const SOGLIA_TRASCINAMENTO: f64 = 8.0;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Azione {
    Terminale,
    Chiudi,
    Fluttua,
    Esci,
    Fuoco(isize),
    Sposta(isize),
}

/// Scorciatoie di base, con il modificatore premuto.
pub fn azione_per(tasto: Keysym, shift: bool) -> Option<Azione> {
    Some(match tasto {
        Keysym::Return if !shift => Azione::Terminale,
        Keysym::x | Keysym::X if shift => Azione::Chiudi,
        Keysym::space if shift => Azione::Fluttua,
        Keysym::Escape if shift => Azione::Esci,
        Keysym::Left | Keysym::Up => {
            if shift {
                Azione::Sposta(-1)
            } else {
                Azione::Fuoco(-1)
            }
        }
        Keysym::Right | Keysym::Down => {
            if shift {
                Azione::Sposta(1)
            } else {
                Azione::Fuoco(1)
            }
        }
        _ => return None,
    })
}

fn radice(s: &WlSurface) -> WlSurface {
    let mut r = s.clone();
    while let Some(p) = get_parent(&r) {
        r = p;
    }
    r
}

impl CoreWm {
    pub fn gestisci_input<I: InputBackend>(&mut self, evento: InputEvent<I>) {
        match evento {
            InputEvent::Keyboard { event, .. } => {
                let serial = SERIAL_COUNTER.next_serial();
                let tempo = Event::time_msec(&event);
                let premuto = event.state() == KeyState::Pressed;
                let modificatore = self.modificatore;
                let Some(kb) = self.seat.get_keyboard() else { return };
                let azione = kb.input::<Azione, _>(self, event.key_code(), event.state(), serial, tempo, |_, mods, h| {
                    let attivo = match modificatore {
                        Modificatore::Alt => mods.alt,
                        Modificatore::Super => mods.logo,
                    };
                    if premuto && attivo {
                        if let Some(a) = azione_per(h.modified_sym(), mods.shift) {
                            return FilterResult::Intercept(a);
                        }
                    }
                    FilterResult::Forward
                });
                if let Some(a) = azione {
                    self.esegui_azione(a);
                }
            }
            InputEvent::PointerMotionAbsolute { event, .. } => {
                let Some(o) = self.uscita() else { return };
                let geo = self.space.output_geometry(&o).unwrap_or_default();
                let pos = event.position_transformed(geo.size) + geo.loc.to_f64();
                self.movimento(pos, event.time_msec());
            }
            InputEvent::PointerButton { event, .. } => {
                self.pulsante(event.button_code(), event.state(), event.time_msec());
            }
            InputEvent::PointerAxis { event, .. } => {
                let sorgente = event.source();
                let mut frame = AxisFrame::new(event.time_msec()).source(sorgente);
                for asse in [Axis::Horizontal, Axis::Vertical] {
                    let v120 = event.amount_v120(asse);
                    let quanto = event.amount(asse).unwrap_or_else(|| v120.unwrap_or(0.0) * 15.0 / 120.0);
                    if quanto != 0.0 {
                        frame = frame.value(asse, quanto);
                        if let Some(d) = v120 {
                            frame = frame.v120(asse, d as i32);
                        }
                    }
                    if sorgente == AxisSource::Finger && event.amount(asse) == Some(0.0) {
                        frame = frame.stop(asse);
                    }
                }
                let p = self.seat.get_pointer().unwrap();
                p.axis(self, frame);
                p.frame(self);
            }
            _ => {}
        }
    }

    pub fn esegui_azione(&mut self, a: Azione) {
        match a {
            Azione::Terminale => {
                let t = self.terminale.clone();
                self.esegui(&t);
            }
            Azione::Chiudi => {
                if let Some(w) = self.attiva() {
                    self.chiudi(&w);
                }
            }
            Azione::Fluttua => {
                if let Some(w) = self.attiva() {
                    self.commuta_fluttuante(&w);
                }
            }
            Azione::Esci => self.loop_signal.stop(),
            Azione::Fuoco(p) => self.fuoco_vicino(p),
            Azione::Sposta(p) => self.sposta_vicino(p),
        }
    }

    fn movimento(&mut self, pos: Point<f64, Logical>, tempo: u32) {
        let serial = SERIAL_COUNTER.next_serial();
        let p = self.seat.get_pointer().unwrap();
        if let Some(t) = &mut self.trascina {
            let d = pos - t.da;
            if t.mosso || d.x.abs() + d.y.abs() >= SOGLIA_TRASCINAMENTO {
                t.mosso = true;
                let (w, ini) = (t.window.clone(), t.tessera_iniziale);
                let fluttuante = self.finestra(&w).map(|f| f.fluttuante).unwrap_or(false);
                if fluttuante {
                    if let Some(f) = self.finestra_mut(&w) {
                        f.geo_fluttuante = Some(Rett::new(ini.x + d.x.round() as i32, ini.y + d.y.round() as i32, ini.w, ini.h));
                    }
                    self.disponi();
                } else {
                    self.bersaglio = self.tessera_sotto(pos, &w);
                }
            }
            // durante il trascinamento nessun client riceve il puntatore
            p.motion(self, None, &MotionEvent { location: pos, serial, time: tempo });
            p.frame(self);
            return;
        }
        let sotto = match self.sotto(pos) {
            Sotto::Superficie(s, origine, _) => Some((s, origine)),
            _ => None,
        };
        p.motion(self, sotto, &MotionEvent { location: pos, serial, time: tempo });
        p.frame(self);
    }

    fn pulsante(&mut self, codice: u32, stato: ButtonState, tempo: u32) {
        let serial = SERIAL_COUNTER.next_serial();
        let p = self.seat.get_pointer().unwrap();
        let mut inoltra = true;

        if stato == ButtonState::Pressed && !p.is_grabbed() {
            let pos = p.current_location();
            let modificatore = self
                .seat
                .get_keyboard()
                .map(|k| {
                    let m = k.modifier_state();
                    match self.modificatore {
                        Modificatore::Alt => m.alt,
                        Modificatore::Super => m.logo,
                    }
                })
                .unwrap_or(false);
            match self.sotto(pos) {
                Sotto::Barra(w, parte) => {
                    inoltra = false;
                    if codice == BTN_SINISTRO {
                        match parte {
                            Parte::Chiudi => self.chiudi(&w),
                            Parte::Fluttua => self.commuta_fluttuante(&w),
                            Parte::Titolo => {
                                let doppio = self
                                    .ultimo_clic
                                    .as_ref()
                                    .map(|(u, t)| u == &w && t.elapsed().as_millis() < DOPPIO_CLIC_MS)
                                    .unwrap_or(false);
                                if doppio {
                                    self.ultimo_clic = None;
                                    self.commuta_fluttuante(&w);
                                } else {
                                    self.ultimo_clic = Some((w.clone(), Instant::now()));
                                    self.dai_fuoco(Some(w.clone()));
                                    self.inizia_trascinamento(w, pos);
                                }
                            }
                        }
                    }
                }
                Sotto::Superficie(s, _, Some(livello)) => {
                    let ki = with_states(&livello, |st| {
                        st.cached_state.get::<LayerSurfaceCachedState>().current().keyboard_interactivity
                    });
                    if ki != KeyboardInteractivity::None {
                        self.fuoco_a_livello(livello);
                    }
                    let _ = s;
                }
                Sotto::Superficie(s, _, None) => {
                    if let Some(w) = self.window_di(&radice(&s)) {
                        if modificatore && codice == BTN_SINISTRO {
                            // modificatore + trascinamento: come dalla barra
                            inoltra = false;
                            self.dai_fuoco(Some(w.clone()));
                            self.inizia_trascinamento(w, pos);
                        } else if self.attiva().as_ref() != Some(&w) {
                            self.dai_fuoco(Some(w));
                        }
                    }
                }
                Sotto::Niente => {}
            }
        }

        if stato == ButtonState::Released && codice == BTN_SINISTRO {
            if let Some(t) = self.trascina.take() {
                inoltra = false;
                let affiancata = self.finestra(&t.window).map(|f| !f.fluttuante).unwrap_or(false);
                if t.mosso && affiancata {
                    if let Some(b) = self.bersaglio.take() {
                        self.scambia(&t.window, &b);
                    }
                }
                self.bersaglio = None;
            }
        }

        if inoltra {
            p.button(self, &ButtonEvent { button: codice, state: stato, serial, time: tempo });
        } else {
            // il clic resta a Core:WM: nessun client lo vede
            p.motion(self, None, &MotionEvent { location: p.current_location(), serial, time: tempo });
        }
        p.frame(self);
    }

    fn inizia_trascinamento(&mut self, w: smithay::desktop::Window, pos: Point<f64, Logical>) {
        let Some(tessera) = self.finestra(&w).map(|f| f.tessera) else { return };
        self.trascina = Some(Trascinamento { window: w, da: pos, tessera_iniziale: tessera, mosso: false });
    }
}

#[cfg(test)]
mod test {
    use super::*;

    #[test]
    fn scorciatoie() {
        assert_eq!(azione_per(Keysym::Return, false), Some(Azione::Terminale));
        assert_eq!(azione_per(Keysym::X, true), Some(Azione::Chiudi));
        assert_eq!(azione_per(Keysym::x, false), None);
        assert_eq!(azione_per(Keysym::Left, true), Some(Azione::Sposta(-1)));
        assert_eq!(azione_per(Keysym::Down, false), Some(Azione::Fuoco(1)));
        assert_eq!(azione_per(Keysym::Escape, true), Some(Azione::Esci));
    }
}
