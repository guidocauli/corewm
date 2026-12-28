// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Tastiera e puntatore: scorciatoie, clic e trascinamenti sulla barra del titolo.

use std::time::Instant;

use smithay::{
    backend::input::{
        AbsolutePositionEvent, Axis, AxisSource, ButtonState, Event, InputBackend, InputEvent, KeyState,
        KeyboardKeyEvent, PointerAxisEvent, PointerButtonEvent, PointerMotionEvent,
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
    tasti::{Combinazione, Mods},
    layout::Rett,
    state::{CoreWm, Modificatore, ModoTrascina, Sotto, Trascinamento},
};

const BTN_SINISTRO: u32 = 0x110;
const BTN_DESTRO: u32 = 0x111;
const BTN_CENTRALE: u32 = 0x112;
const DOPPIO_CLIC_MS: u128 = 400;
const SOGLIA_TRASCINAMENTO: f64 = 8.0;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Azione {
    Terminale,
    /// layout di tastiera successivo (azione "keyboard-layout" delle scorciatoie)
    LayoutSuccessivo,
    Chiudi,
    /// Mod+Esc: libera ciò che è preso (mouse della condivisione, puntatore
    /// bloccato); se non c'è niente, il nido degli spazi.
    EscONido,
    Fluttua,
    SchermoIntero,
    Massimizza,
    Esci,
    /// Fuoco e spostamento per direzione (dx, dy): colonne o ordine del tiling.
    Fuoco(isize, isize),
    Sposta(isize, isize),
    Anello,
    /// Vista delle finestre (Super+Tab): 0 apri/successiva, ±1 scorri,
    /// 2 attiva la scelta, 3 chiudi, 4 ordine per app, 9 niente.
    Esposizione(i8),
    /// Spazio per numero, e "porta la finestra nello spazio".
    Spazio(u32),
    SpostaIn(u32),
    /// Comando IPC della shell (qs -c corewm ipc call …).
    Shell(&'static str),
    /// Lente: +1 ingrandisce, -1 riduce, 0 torna a 1.
    Zoom(i8),
    /// Spegne e riaccende il filtro colore scelto.
    AlternaFiltro,
    Scratch,
    RiavviaShell,
    /// Ricarica Core:WM dopo un aggiornamento: configurazione, tema, monitor,
    /// tasti e shell (riavviata con i file nuovi).
    Ricarica,
    /// Rilascia (o riprende) tastiera catturata e puntatore bloccato.
    RilasciaCattura,
    /// Cambio di console virtuale (Ctrl+Alt+F1…F12, solo da TTY).
    Console(i32),
    /// Finestra attiva dentro o fuori dal gruppo di input; svuota il gruppo.
    Gruppo,
    SvuotaGruppo,
    /// Allarga (+) o stringe (−) la colonna o la tessera principale.
    Rapporto(i8),
    /// Più alta (+) o più bassa (−) nella colonna o nella pila.
    Altezza(bool),
    /// Mod+R: larghezze proposte 1/3, 1/2, 2/3.
    LarghezzaSuccessiva,
    /// Mod+Shift+M: colonna a tutta larghezza.
    ColonnaPiena,
    /// Mod+C: centra la colonna attiva.
    Centra,
    /// Mod+I nella colonna a sinistra, Mod+U in una colonna propria.
    Impila(bool),
    /// Mod+T: colonne ↔ principale e pila.
    Disposizione,
    /// Riduce nella barra la finestra attiva.
    Minimizza,
    /// Nido degli spazi da tastiera (Super+Shift+Tab) e i suoi tasti:
    /// 1…7 vai, 10 Invio, 11 Esc, 20…23 frecce (su, destra, giù, sinistra).
    Nido,
    NidoTasto(i8),
    /// Mod+L: blocca la sessione con il programma di blocco scelto.
    Blocca,
    /// Scorciatoia personale di [shortcuts] (indice).
    Personale(u16),
    /// Il tasto è di ION ma non fa nulla.
    Niente,
}

/// Una gesture a tre o quattro dita sul touchpad.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Gesto {
    pub dita: u32,
    pub dx: f64,
    pub dy: f64,
    /// Asse deciso dopo i primi millimetri: true = orizzontale.
    pub orizzontale: Option<bool>,
    /// Spazio (e uscita) della striscia che scorre.
    pub spazio: u32,
}

/// L'N-esimo task della barra (1…9), detto alla shell
pub fn azione_task(n: u32) -> Option<Azione> {
    const COMANDI: [&str; 9] = [
        "tasks activate 1", "tasks activate 2", "tasks activate 3", "tasks activate 4", "tasks activate 5",
        "tasks activate 6", "tasks activate 7", "tasks activate 8", "tasks activate 9",
    ];
    (1..=9).contains(&n).then(|| Azione::Shell(COMANDI[n as usize - 1]))
}

/// Le azioni che si possono legare a una scorciatoia personale ("action:NAME").
pub fn azione_da_nome(n: &str) -> Option<Azione> {
    if let Some(k) = n.strip_prefix("task-").and_then(|k| k.parse::<u32>().ok()) {
        return azione_task(k);
    }
    if let Some(k) = n.strip_prefix("workspace-").and_then(|k| k.parse::<u32>().ok()) {
        return (1..=7).contains(&k).then_some(Azione::Spazio(k));
    }
    if let Some(k) = n.strip_prefix("send-").and_then(|k| k.parse::<u32>().ok()) {
        return (1..=7).contains(&k).then_some(Azione::SpostaIn(k));
    }
    Some(match n {
        "terminal" => Azione::Terminale,
        "close" => Azione::Chiudi,
        "float" => Azione::Fluttua,
        "fullscreen" => Azione::SchermoIntero,
        "maximize" => Azione::Massimizza,
        "exit" => Azione::Esci,
        "ring" => Azione::Anello,
        "launcher" => Azione::Shell("launcher toggle"),
        "search" => Azione::Shell("search toggle"),
        "keyboard-layout" => Azione::LayoutSuccessivo,
        "expose" => Azione::Esposizione(0),
        // dentro la vista delle finestre: attiva la scelta, chiudi (senza la
        // vista: niente)
        "expose-select" => Azione::Esposizione(2),
        "expose-close" => Azione::Esposizione(3),
        "nest" => Azione::Nido,
        "scratch" => Azione::Scratch,
        "lock" => Azione::Blocca,
        "restart-shell" => Azione::RiavviaShell,
        "reload" => Azione::Ricarica,
        "release" => Azione::RilasciaCattura,
        "group" => Azione::Gruppo,
        "clear-group" => Azione::SvuotaGruppo,
        "width" => Azione::LarghezzaSuccessiva,
        "full-column" => Azione::ColonnaPiena,
        "center" => Azione::Centra,
        "stack" => Azione::Impila(true),
        "extract" => Azione::Impila(false),
        "layout" => Azione::Disposizione,
        "minimize" => Azione::Minimizza,
        "focus-left" => Azione::Fuoco(-1, 0),
        "focus-right" => Azione::Fuoco(1, 0),
        "focus-up" => Azione::Fuoco(0, -1),
        "focus-down" => Azione::Fuoco(0, 1),
        "move-left" => Azione::Sposta(-1, 0),
        "move-right" => Azione::Sposta(1, 0),
        "move-up" => Azione::Sposta(0, -1),
        "move-down" => Azione::Sposta(0, 1),
        "widen" => Azione::Rapporto(1),
        "narrow" => Azione::Rapporto(-1),
        "taller" => Azione::Altezza(true),
        "shorter" => Azione::Altezza(false),
        "notifications" => Azione::Shell("tab toggle notifications"),
        "clipboard" => Azione::Shell("tab toggle clipboard"),
        "host" => Azione::Shell("tab toggle hosts"),
        "notes" => Azione::Shell("tab toggle notes"),
        "volume-up" => Azione::Shell("audio raise"),
        "volume-down" => Azione::Shell("audio lower"),
        "mute" => Azione::Shell("audio mute"),
        "mic-mute" => Azione::Shell("audio micMute"),
        "mixer" => Azione::Shell("audio mixer"),
        "play-pause" => Azione::Shell("media playPause"),
        "media-next" => Azione::Shell("media next"),
        "media-previous" => Azione::Shell("media previous"),
        "media-stop" => Azione::Shell("media stop"),
        "brightness-up" => Azione::Shell("brightness raise"),
        "brightness-down" => Azione::Shell("brightness lower"),
        "kbd-brightness-up" => Azione::Shell("brightness kbdRaise"),
        "kbd-brightness-down" => Azione::Shell("brightness kbdLower"),
        "display-mode" => Azione::Shell("display cycle"),
        "airplane" => Azione::Shell("radio airplane"),
        "bluetooth" => Azione::Shell("radio bluetooth"),
        "screenshot" => Azione::Shell("shot menu"),
        "screenshot-screen" => Azione::Shell("shot screen"),
        "screenshot-window" => Azione::Shell("shot window"),
        "screen-record" => Azione::Shell("shot record"),
        "zoom-in" => Azione::Zoom(1),
        "zoom-out" => Azione::Zoom(-1),
        "zoom-reset" => Azione::Zoom(0),
        "color-filter" => Azione::AlternaFiltro,
        "screen-reader" => Azione::Shell("a11y reader"),
        "on-screen-keyboard" => Azione::Shell("a11y keyboard"),
        _ => return None,
    })
}

impl CoreWm {
    /// Tasto del volume tenuto premuto: si ripete come la tastiera (le app
    /// non lo vedono, quindi la ripetizione la fa ION).
    fn ripeti_tasto_volume(&mut self, sym: Keysym, a: Azione) {
        let giro = self.ripeti_volume.map(|(_, g)| g.wrapping_add(1)).unwrap_or(0);
        self.ripeti_volume = Some((sym, giro));
        let _ = self.ciclo.insert_source(
            smithay::reexports::calloop::timer::Timer::from_duration(std::time::Duration::from_millis(400)),
            move |_, _, st| {
                if st.ripeti_volume != Some((sym, giro)) || st.blocco.is_some() {
                    return smithay::reexports::calloop::timer::TimeoutAction::Drop;
                }
                st.esegui_azione(a);
                smithay::reexports::calloop::timer::TimeoutAction::ToDuration(std::time::Duration::from_millis(90))
            },
        );
    }
}

/// Tasti del volume e dei lettori: vanno alla shell (indicatore a schermo,
/// MPRIS). Le scorciatoie personali li possono ridefinire.
pub fn tasto_multimediale(k: Keysym) -> Option<Azione> {
    Some(match k {
        Keysym::XF86_AudioRaiseVolume => Azione::Shell("audio raise"),
        Keysym::XF86_AudioLowerVolume => Azione::Shell("audio lower"),
        Keysym::XF86_AudioMute => Azione::Shell("audio mute"),
        Keysym::XF86_AudioMicMute => Azione::Shell("audio micMute"),
        Keysym::XF86_AudioPlay | Keysym::XF86_AudioPause => Azione::Shell("media playPause"),
        Keysym::XF86_AudioNext => Azione::Shell("media next"),
        Keysym::XF86_AudioPrev => Azione::Shell("media previous"),
        Keysym::XF86_AudioStop => Azione::Shell("media stop"),
        _ => return None,
    })
}

/// Tasti Fn di sistema e Stamp: luminosità, schermi, radio, schermate. Vanno
/// alla shell (indicatore a schermo, scelta dei monitor, selezione dell'area).
pub fn tasto_sistema(k: Keysym, shift: bool, alt: bool, ctrl: bool) -> Option<Azione> {
    Some(match k {
        Keysym::XF86_MonBrightnessUp => Azione::Shell("brightness raise"),
        Keysym::XF86_MonBrightnessDown => Azione::Shell("brightness lower"),
        Keysym::XF86_KbdBrightnessUp => Azione::Shell("brightness kbdRaise"),
        Keysym::XF86_KbdBrightnessDown => Azione::Shell("brightness kbdLower"),
        Keysym::XF86_KbdLightOnOff => Azione::Shell("brightness kbdToggle"),
        Keysym::XF86_Display => Azione::Shell("display cycle"),
        // come GNOME: il tasto della radio (anche «WLAN») è la modalità aereo
        Keysym::XF86_RFKill | Keysym::XF86_WLAN => Azione::Shell("radio airplane"),
        Keysym::XF86_Bluetooth => Azione::Shell("radio bluetooth"),
        // Stamp: selezione (area, finestra, schermo); Maiusc: lo schermo;
        // Alt (o Sys_Req, che è Alt+Stamp in molte mappe): la finestra attiva;
        // Ctrl: registrazione (la sceglie, o ferma quella in corso)
        Keysym::Print if ctrl => Azione::Shell("shot record"),
        Keysym::Sys_Req => Azione::Shell("shot window"),
        Keysym::Print if alt => Azione::Shell("shot window"),
        Keysym::Print if shift => Azione::Shell("shot screen"),
        Keysym::Print => Azione::Shell("shot menu"),
        _ => return None,
    })
}

/// I tasti che si ripetono tenendoli premuti (le app non li vedono).
pub fn si_ripete(k: Keysym) -> bool {
    matches!(
        k,
        Keysym::XF86_AudioRaiseVolume
            | Keysym::XF86_AudioLowerVolume
            | Keysym::XF86_MonBrightnessUp
            | Keysym::XF86_MonBrightnessDown
            | Keysym::XF86_KbdBrightnessUp
            | Keysym::XF86_KbdBrightnessDown
    )
}

/// Scorciatoie di base, con il modificatore premuto. `tasto` è il simbolo del
/// tasto senza Shift (sulla tastiera italiana Shift+1 è "!").
pub fn azione_per(tasto: Keysym, shift: bool) -> Option<Azione> {
    let lettera = tasto.key_char().map(|c| c.to_ascii_lowercase());
    if let Some(c @ '1'..='7') = lettera {
        let n = c as u32 - '0' as u32;
        return Some(if shift { Azione::SpostaIn(n) } else { Azione::Spazio(n) });
    }
    match lettera {
        // chiude la finestra attiva (come Mod+Shift+X)
        Some('q') if !shift => return Some(Azione::Chiudi),
        Some('o') if !shift => return Some(Azione::Shell("options window")),
        Some(',') if !shift => return Some(Azione::Shell("settings open ''")),
        Some('r') if shift => return Some(Azione::Ricarica),
        Some('f') if !shift => return Some(Azione::SchermoIntero),
        Some('m') if !shift => return Some(Azione::Massimizza),
        Some('-') => return Some(if shift { Azione::Altezza(false) } else { Azione::Rapporto(-1) }),
        Some('+') | Some('=') => return Some(if shift { Azione::Altezza(true) } else { Azione::Rapporto(1) }),
        Some('r') if !shift => return Some(Azione::LarghezzaSuccessiva),
        Some('m') if shift => return Some(Azione::ColonnaPiena),
        Some('c') if !shift => return Some(Azione::Centra),
        Some('i') if !shift => return Some(Azione::Impila(true)),
        Some('u') if !shift => return Some(Azione::Impila(false)),
        Some('t') if !shift => return Some(Azione::Disposizione),
        Some('n') if !shift => return Some(Azione::Minimizza),
        Some('g') => return Some(if shift { Azione::SvuotaGruppo } else { Azione::Gruppo }),
        // tutte le app, a tutto schermo
        Some('p') if !shift => return Some(Azione::Shell("launcher toggle")),
        // blocco dello schermo
        Some('l') if !shift => return Some(Azione::Blocca),
        _ => {}
    }
    Some(match tasto {
        Keysym::Return if !shift => Azione::Terminale,
        Keysym::x | Keysym::X if shift => Azione::Chiudi,
        Keysym::space if shift => Azione::Fluttua,
        // ricerca al centro dello schermo
        Keysym::space => Azione::Shell("search toggle"),
        Keysym::Escape if shift => Azione::Esci,
        // il nido degli spazi (o libera mouse e puntatore presi)
        Keysym::Escape => Azione::EscONido,
        Keysym::Tab if !shift => Azione::Esposizione(0),
        // il nido degli spazi di lavoro
        Keysym::Tab | Keysym::ISO_Left_Tab => Azione::Nido,
        Keysym::F1 => Azione::Scratch,
        Keysym::F2 => Azione::Shell("tab toggle notifications"),
        Keysym::F3 => Azione::Shell("tab toggle clipboard"),
        Keysym::F4 => Azione::Shell("tab toggle hosts"),
        Keysym::F5 => Azione::Shell("tab toggle notes"),
        Keysym::Left | Keysym::Right | Keysym::Up | Keysym::Down => {
            let (dx, dy) = match tasto {
                Keysym::Left => (-1, 0),
                Keysym::Right => (1, 0),
                Keysym::Up => (0, -1),
                _ => (0, 1),
            };
            if shift {
                Azione::Sposta(dx, dy)
            } else {
                Azione::Fuoco(dx, dy)
            }
        }
        Keysym::bracketleft => Azione::Impila(true),
        Keysym::bracketright => Azione::Impila(false),
        _ => return None,
    })
}

/// Nuovo rettangolo di una fluttuante trascinando i lati indicati; il lato
/// opposto resta fermo, misura minima 120×80.
pub fn ridimensiona(ini: Rett, (ex, ey): (i8, i8), dx: i32, dy: i32) -> Rett {
    const MIN_L: i32 = 120;
    const MIN_A: i32 = 80;
    let (mut x, mut w) = (ini.x, ini.w);
    match ex {
        1 => w = (ini.w + dx).max(MIN_L),
        -1 => {
            w = (ini.w - dx).max(MIN_L);
            x = ini.x + ini.w - w;
        }
        _ => {}
    }
    let (mut y, mut h) = (ini.y, ini.h);
    match ey {
        1 => h = (ini.h + dy).max(MIN_A),
        -1 => {
            h = (ini.h - dy).max(MIN_A);
            y = ini.y + ini.h - h;
        }
        _ => {}
    }
    Rett::new(x, y, w, h)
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
        crate::tty::sveglia(self);
        // ogni evento d'ingresso è attività (per swayidle e simili), tranne
        // gli interruttori (coperchio, modalità tablet)
        if !matches!(evento, InputEvent::SwitchToggle { .. }) {
            self.idle.notify_activity(&self.seat);
            self.attivita();
        }
        if self.condivisione_intercetta(&evento) {
            return;
        }
        match evento {
            InputEvent::SwitchToggle { event } => {
                use smithay::backend::input::{Switch, SwitchState, SwitchToggleEvent};
                if event.switch() == Some(Switch::Lid) {
                    self.coperchio(event.state() == SwitchState::On);
                }
            }
            InputEvent::Keyboard { event, .. } => {
                self.tasto_fisico(event.key_code(), event.state(), Event::time_msec(&event));
            }
            InputEvent::PointerMotion { event, .. } => {
                self.moto_relativo(event.delta(), event.delta_unaccel(), event.time(), event.time_msec());
            }
            InputEvent::PointerMotionAbsolute { event, .. } => {
                let Some(o) = self.uscita() else { return };
                let geo = self.space.output_geometry(&o).unwrap_or_default();
                let pos = event.position_transformed(geo.size) + geo.loc.to_f64();
                self.movimento(pos, event.time_msec());
            }
            InputEvent::GestureSwipeBegin { event, .. } => {
                use smithay::backend::input::GestureBeginEvent;
                let dita = event.fingers();
                // tre dita: colonne e spazi; il resto (quattro dita compreso) va alle app
                if self.input.gesti() && (self.blocco.is_none() && !self.greeter) && dita == 3 {
                    self.gesto = Some(Gesto { dita, dx: 0.0, dy: 0.0, orizzontale: None, spazio: self.spazio_attivo() });
                } else if let Some(p) = self.seat.get_pointer() {
                    let serial = SERIAL_COUNTER.next_serial();
                    p.gesture_swipe_begin(self, &smithay::input::pointer::GestureSwipeBeginEvent { serial, time: event.time_msec(), fingers: dita });
                }
            }
            InputEvent::GestureSwipeUpdate { event, .. } => {
                use smithay::backend::input::GestureSwipeUpdateEvent;
                let d = event.delta();
                if self.gesto.is_some() {
                    self.passo_gesto(d.x, d.y);
                } else if let Some(p) = self.seat.get_pointer() {
                    p.gesture_swipe_update(self, &smithay::input::pointer::GestureSwipeUpdateEvent { time: event.time_msec(), delta: d });
                }
            }
            InputEvent::GestureSwipeEnd { event, .. } => {
                use smithay::backend::input::GestureEndEvent;
                if self.gesto.is_some() {
                    self.fine_gesto(event.cancelled());
                } else if let Some(p) = self.seat.get_pointer() {
                    let serial = SERIAL_COUNTER.next_serial();
                    p.gesture_swipe_end(self, &smithay::input::pointer::GestureSwipeEndEvent { serial, time: event.time_msec(), cancelled: event.cancelled() });
                }
            }
            InputEvent::GesturePinchBegin { event, .. } => {
                use smithay::backend::input::GestureBeginEvent;
                let dita = event.fingers();
                // quattro o più dita che si chiudono o si aprono: il nido;
                // il pizzico a due dita (zoom) va alle app
                if self.input.gesti() && (self.blocco.is_none() && !self.greeter) && dita >= 4 {
                    self.pizzico = Some(false);
                } else if let Some(p) = self.seat.get_pointer() {
                    let serial = SERIAL_COUNTER.next_serial();
                    p.gesture_pinch_begin(self, &smithay::input::pointer::GesturePinchBeginEvent { serial, time: event.time_msec(), fingers: dita });
                }
            }
            InputEvent::GesturePinchUpdate { event, .. } => {
                use smithay::backend::input::GesturePinchUpdateEvent;
                if self.pizzico.is_some() {
                    self.passo_pizzico(event.scale());
                } else if let Some(p) = self.seat.get_pointer() {
                    p.gesture_pinch_update(
                        self,
                        &smithay::input::pointer::GesturePinchUpdateEvent { time: event.time_msec(), delta: event.delta(), scale: event.scale(), rotation: event.rotation() },
                    );
                }
            }
            InputEvent::GesturePinchEnd { event, .. } => {
                use smithay::backend::input::GestureEndEvent;
                if self.pizzico.take().is_none() {
                    if let Some(p) = self.seat.get_pointer() {
                        let serial = SERIAL_COUNTER.next_serial();
                        p.gesture_pinch_end(self, &smithay::input::pointer::GesturePinchEndEvent { serial, time: event.time_msec(), cancelled: event.cancelled() });
                    }
                }
            }
            InputEvent::GestureHoldBegin { event, .. } => {
                use smithay::backend::input::GestureBeginEvent;
                if let Some(p) = self.seat.get_pointer() {
                    let serial = SERIAL_COUNTER.next_serial();
                    p.gesture_hold_begin(self, &smithay::input::pointer::GestureHoldBeginEvent { serial, time: event.time_msec(), fingers: event.fingers() });
                }
            }
            InputEvent::GestureHoldEnd { event, .. } => {
                use smithay::backend::input::GestureEndEvent;
                if let Some(p) = self.seat.get_pointer() {
                    let serial = SERIAL_COUNTER.next_serial();
                    p.gesture_hold_end(self, &smithay::input::pointer::GestureHoldEndEvent { serial, time: event.time_msec(), cancelled: event.cancelled() });
                }
            }
            InputEvent::PointerButton { event, .. } => {
                self.pulsante(event.button_code(), event.state(), event.time_msec());
            }
            InputEvent::PointerAxis { event, .. } => {
                let sorgente = event.source();
                // Super + rotella: colonne avanti e indietro (con Shift le sposta),
                // come Niri; la rotella non arriva alle app
                let (modificatore, shift) = self
                    .seat
                    .get_keyboard()
                    .map(|k| {
                        let m = k.modifier_state();
                        (match self.modificatore { Modificatore::Alt => m.alt, Modificatore::Super => m.logo }, m.shift)
                    })
                    .unwrap_or((false, false));
                let alt = self.seat.get_keyboard().map(|k| k.modifier_state().alt).unwrap_or(false);
                if modificatore && alt && self.a11y.lente && self.modificatore == Modificatore::Super && self.blocco.is_none() {
                    // Super+Alt+rotella: la lente
                    self.rilevatore.annulla();
                    self.accordo.annulla();
                    let v = event.amount_v120(Axis::Vertical).map(|v| v / 120.0).unwrap_or_else(|| event.amount(Axis::Vertical).unwrap_or(0.0) / 40.0);
                    self.scorri_zoom += v;
                    while self.scorri_zoom.abs() >= 1.0 {
                        let passo: i8 = if self.scorri_zoom > 0.0 { -1 } else { 1 };
                        self.scorri_zoom += passo as f64;
                        self.cambia_zoom(passo);
                    }
                    return;
                }
                if modificatore && (self.blocco.is_none() && !self.greeter) && !self.tastiera_catturata() {
                    // Super+rotella non è "Super da solo": l'anello non si apre al rilascio
                    self.rilevatore.annulla();
                    self.accordo.annulla();
                    // scatti della rotella (120 per scatto) o pixel del touchpad
                    let mut q = 0.0;
                    for asse in [Axis::Horizontal, Axis::Vertical] {
                        q += match event.amount_v120(asse) {
                            Some(v) => v / 120.0,
                            None => event.amount(asse).unwrap_or(0.0) / 40.0,
                        };
                    }
                    self.scorri_colonne += q;
                    while self.scorri_colonne.abs() >= 1.0 {
                        let passo: isize = if self.scorri_colonne > 0.0 { 1 } else { -1 };
                        self.scorri_colonne -= passo as f64;
                        if shift {
                            self.sposta_dir(passo, 0);
                        } else {
                            self.fuoco_dir(passo, 0);
                        }
                    }
                    if sorgente == AxisSource::Finger && event.amount(Axis::Vertical) == Some(0.0) {
                        self.scorri_colonne = 0.0;
                    }
                    return;
                }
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
        // vista delle finestre aperta: fuoco e spostamento (anche dai gesti di
        // Core:handy) si muovono nella griglia, massimizza attiva la scelta
        let a = if self.esposizione.is_some() {
            match a {
                Azione::Fuoco(dx, dy) | Azione::Sposta(dx, dy) => Azione::Esposizione(match (dx.signum(), dy.signum()) {
                    (0, -1) => 20,
                    (1, _) => 21,
                    (0, 1) => 22,
                    (-1, _) => 23,
                    _ => 9,
                }),
                Azione::Massimizza => Azione::Esposizione(2),
                a => a,
            }
        } else {
            a
        };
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
            // menu di fine sessione della shell; se la shell non risponde si esce
            // subito, altrimenti non ci sarebbe modo di chiudere la sessione
            Azione::Esci => self.esegui(&format!("{} || \"${{COREWM_CTL:-corewmctl}}\" exit", self.chiamata_shell("session open"))),
            Azione::SchermoIntero => {
                if let Some(w) = self.attiva() {
                    let si = !self.finestra(&w).map(|f| f.schermo_intero).unwrap_or(false);
                    self.imposta_schermo_intero(&w, si);
                }
            }
            Azione::Gruppo => {
                if let Some(w) = self.attiva() {
                    self.alterna_gruppo(&w);
                }
            }
            Azione::SvuotaGruppo => self.svuota_gruppo(),
            Azione::Minimizza => {
                if let Some(w) = self.attiva() {
                    self.imposta_minimizzata(&w, true);
                }
            }
            Azione::Nido => {
                if self.nido.is_some() {
                    self.chiudi_nido(false);
                } else {
                    let p = self.seat.get_pointer().map(|p| p.current_location()).unwrap_or_default();
                    self.apri_nido(false, p, None);
                }
            }
            Azione::NidoTasto(c) => self.tasto_nido(c),
            Azione::Personale(k) => {
                if let Some((_, _, crate::impostazioni_input::Personale::Comando(c))) = self.scorciatoie.get(k as usize) {
                    let c = c.clone();
                    self.esegui(&c);
                }
            }
            Azione::Niente => {}
            Azione::Rapporto(d) => self.larghezza(Some(0.1 * d as f64)),
            Azione::Massimizza => {
                if let Some(w) = self.attiva() {
                    let si = !self.finestra(&w).map(|f| f.massimizzata).unwrap_or(false);
                    self.imposta_massimizzata(&w, si);
                }
            }
            Azione::Fuoco(dx, dy) => self.fuoco_dir(dx, dy),
            Azione::Sposta(dx, dy) => self.sposta_dir(dx, dy),
            Azione::Altezza(piu) => self.altezza(piu),
            Azione::LarghezzaSuccessiva => self.larghezza(None),
            Azione::ColonnaPiena => self.colonna_piena(),
            Azione::Centra => self.centra_colonna(),
            Azione::Impila(dentro) => self.impila(dentro),
            Azione::Disposizione => self.commuta_disposizione(),
            Azione::Anello => self.alterna_anello(),
            Azione::Esposizione(a) => match a {
                0 => self.alterna_esposizione(),
                1 | -1 => self.esposizione_passo(a as isize),
                2 => self.chiudi_esposizione(true),
                3 => self.chiudi_esposizione(false),
                4 => self.esposizione_commuta_ordine(),
                20 => self.esposizione_direzione(0, -1),
                21 => self.esposizione_direzione(1, 0),
                22 => self.esposizione_direzione(0, 1),
                23 => self.esposizione_direzione(-1, 0),
                24 => self.esposizione_estremo(false),
                25 => self.esposizione_estremo(true),
                _ => {}
            },
            Azione::Spazio(n) => self.vai(n),
            Azione::SpostaIn(n) => self.sposta_in(n),
            Azione::Shell(c) => self.esegui(&self.chiamata_shell(c)),
            Azione::Zoom(v) => self.cambia_zoom(v),
            Azione::AlternaFiltro => self.alterna_filtro(),
            Azione::Blocca => self.blocca_sessione(),
            Azione::Scratch => {
                if !self.alterna_scratch() {
                    let ctl = std::env::var("COREWM_CTL").unwrap_or_else(|_| "corewmctl".into());
                    self.esegui(&format!("{ctl} scratch"));
                }
            }
            Azione::RilasciaCattura => self.rilascia_cattura(),
            Azione::EscONido => {
                if self.qualcosa_preso() {
                    self.rilascia_cattura();
                } else {
                    self.esegui_azione(Azione::Nido);
                }
            }
            Azione::RiavviaShell => self.riavvia_la_shell(),
            Azione::LayoutSuccessivo => {
                self.scegli_layout("next");
            }
            Azione::Ricarica => {
                self.ricarica_tutto();
            }
            Azione::Console(n) => {
                if let Some(t) = self.tty.as_mut() {
                    t.cambia_console(n);
                }
            }
        }
    }

    /// Il puntatore si sposta di `delta`: mouse fisico o condiviso da un altro
    /// computer. Rispetta il blocco e il confine chiesti da giochi e macchine
    /// virtuali, che ricevono comunque il moto relativo. `utime` in microsecondi.
    pub(crate) fn moto_relativo(&mut self, delta: Point<f64, Logical>, delta_puro: Point<f64, Logical>, utime: u64, tempo: u32) {
        let Some(p) = self.seat.get_pointer() else { return };
        let prima = p.current_location();
        let mut pos = self.dentro_le_uscite(prima + delta);
        // puntatore bloccato o confinato da una VM o un gioco
        let sotto_ora = match self.sotto(prima) {
            Sotto::Superficie(s, o, _) => Some((s, o)),
            _ => None,
        };
        let mut fermo = false;
        if let Some((s, origine)) = &sotto_ora {
            // la misura si legge prima: with_pointer_constraint tiene bloccati i
            // dati della superficie, chiederli di nuovo lì dentro ferma ION
            let misura = smithay::backend::renderer::utils::with_renderer_surface_state(s, |st| st.view().map(|v| v.dst)).flatten();
            smithay::wayland::pointer_constraints::with_pointer_constraint(s, &p, |c| {
                if let Some(c) = c.filter(|c| c.is_active()) {
                    match &*c {
                        smithay::wayland::pointer_constraints::PointerConstraint::Locked(_) => fermo = true,
                        smithay::wayland::pointer_constraints::PointerConstraint::Confined(_) => {
                            let locale = (pos - *origine).to_i32_round();
                            // senza regione: tutta la superficie
                            let dentro = c.region().map(|r| r.contains(locale)).unwrap_or_else(|| {
                                misura.is_none_or(|m| locale.x >= 0 && locale.y >= 0 && locale.x < m.w && locale.y < m.h)
                            });
                            if !dentro {
                                fermo = true;
                            }
                        }
                    }
                }
            });
        }
        if fermo {
            pos = prima;
        }
        p.relative_motion(
            self,
            sotto_ora,
            &smithay::input::pointer::RelativeMotionEvent {
                delta,
                delta_unaccel: delta_puro,
                utime,
            },
        );
        if fermo {
            // movimento() non viene chiamata: senza wl_pointer.frame i
            // client (SDL3, sdl2-compat, Xwayland) non consegnano il
            // moto relativo
            p.frame(self);
        } else {
            self.movimento(pos, tempo);
        }
    }

    pub(crate) fn movimento(&mut self, pos: Point<f64, Logical>, tempo: u32) {
        let serial = SERIAL_COUNTER.next_serial();
        let p = self.seat.get_pointer().unwrap();
        // vista delle finestre: il puntatore sceglie la miniatura
        if self.esposizione.is_some() && self.blocco.is_some() {
            self.esposizione = None;
        }
        if self.esposizione.is_some() {
            if let Some(k) = self.esposizione_sotto(pos.x, pos.y) {
                if let Some(e) = self.esposizione.as_mut() {
                    e.scelta = k;
                }
            }
            p.motion(self, None, &MotionEvent { location: pos, serial, time: tempo });
            p.frame(self);
            return;
        }
        // il monitor corrente è quello del puntatore: le app lanciate da qui
        // (barra, anello, scorciatoie) si aprono su questo monitor
        if let Some(o) = self.uscita_sotto(pos) {
            if self.uscita_attiva.as_deref() != Some(o.name().as_str()) {
                self.uscita_attiva = Some(o.name());
            }
        }
        // tasto centrale premuto e spostato prima del tempo: non è una
        // pressione prolungata ma un trascinamento dell'app (scorrimento
        // automatico, pan): la pressione trattenuta le arriva adesso
        if let Some((da, _, t0, _)) = self.attesa_nido.clone() {
            let d = pos - da;
            if (d.x * d.x + d.y * d.y).sqrt() >= crate::nido::SOGLIA_TRASCINA {
                self.attesa_nido = None;
                p.motion(self, None, &MotionEvent { location: da, serial, time: t0 });
                p.button(self, &ButtonEvent { button: BTN_CENTRALE, state: ButtonState::Pressed, serial: SERIAL_COUNTER.next_serial(), time: t0 });
                p.frame(self);
            }
        }
        if self.nido.is_some() {
            // sinistro premuto su una miniatura e spostato abbastanza: la si prende
            let presa = self.nido.as_ref().and_then(|n| n.sinistro.filter(|_| !n.col_destro));
            if let Some(da) = presa {
                let d = pos - da;
                if (d.x * d.x + d.y * d.y).sqrt() >= crate::nido::SOGLIA_TRASCINA {
                    // partito fuori da una miniatura non prende niente: resta un clic
                    self.prendi_nel_nido(da);
                }
            }
            self.aggiorna_scelta_nido(pos);
            p.motion(self, None, &MotionEvent { location: pos, serial, time: tempo });
            p.frame(self);
            return;
        }
        // drag and drop di un'app: sul bordo del monitor la striscia delle
        // colonne scorre, per arrivare alle finestre fuori vista
        if self.trascinamento.is_some() {
            self.scorri_trascinando(pos);
        }
        if self.trascina.is_some() {
            self.sopra_pulsante = None;
        }
        if let Some(t) = &mut self.trascina {
            let d = pos - t.da;
            if t.mosso || d.x.abs() + d.y.abs() >= SOGLIA_TRASCINAMENTO {
                t.mosso = true;
                let (w, ini, modo, r0, bordi) = (t.window.clone(), t.tessera_iniziale, t.modo, t.rapporto_iniziale, t.bordi);
                let fluttuante = self.finestra(&w).map(|f| f.fluttuante).unwrap_or(false);
                let larghezza = self.area_finestra(&w).w.max(1) as f64;
                let a_colonne = self.finestra(&w).map(|f| self.disposizione_di(f.spazio) == crate::state::Disposizione::Colonne).unwrap_or(false);
                if modo == ModoTrascina::Ridimensiona && !fluttuante && a_colonne {
                    // a colonne: la colonna si allarga o si stringe
                    self.imposta_larghezza_colonna_di(&w, r0 + d.x / larghezza);
                } else if modo == ModoTrascina::Divisione || (modo == ModoTrascina::Ridimensiona && !fluttuante) {
                    // tessere: si sposta il confine tra la principale e la pila
                    self.imposta_rapporto(r0 + d.x / larghezza);
                } else if modo == ModoTrascina::Ridimensiona {
                    // un dialogo agganciato resta centrato sotto la barra:
                    // si allarga dai due lati, in alto non si muove
                    let (dx, bordi) = if self.e_agganciata(&w) { (d.x * 2.0, (bordi.0, bordi.1.max(0))) } else { (d.x, bordi) };
                    if let Some(f) = self.finestra_mut(&w) {
                        f.geo_fluttuante = Some(ridimensiona(ini, bordi, dx.round() as i32, d.y.round() as i32));
                    }
                    self.disponi();
                } else if fluttuante {
                    let agganciata = self.e_agganciata(&w);
                    if let Some(f) = self.finestra_mut(&w) {
                        // trascinato via: il dialogo si sgancia
                        f.staccata |= agganciata;
                        f.geo_fluttuante = Some(Rett::new(ini.x + d.x.round() as i32, ini.y + d.y.round() as i32, ini.w, ini.h));
                    }
                    self.disponi();
                } else {
                    // tessera trascinata: aggancio ai lati, sopra o sotto un'altra
                    self.scorri_trascinando(pos);
                    self.aggancio = self.zona_aggancio(pos, &w);
                    self.aggancio_vuoto = if self.aggancio.is_none() { self.spazio_vuoto_sotto(pos, &w) } else { None };
                    self.bersaglio = self
                        .aggancio
                        .as_ref()
                        .filter(|(_, z)| *z == crate::colonne::Aggancio::Scambio)
                        .map(|(b, _)| b.clone());
                }
            }
            // durante il trascinamento nessun client riceve il puntatore
            self.sul_bordo = self.trascina.as_ref().filter(|t| t.modo == ModoTrascina::Ridimensiona && t.mosso).map(|t| t.bordi);
            p.motion(self, None, &MotionEvent { location: pos, serial, time: tempo });
            p.frame(self);
            return;
        }
        // sul bordo di una fluttuante o tra due tessere il puntatore è di ION
        // (cursore di ridimensionamento)
        self.sul_bordo = self.bordo_fluttuante(pos).map(|(_, b)| b).or_else(|| self.bordo_tessera(pos).map(|_| (1, 0)));
        let qui = self.sotto(pos);
        // pulsante della barra sotto il puntatore: acceso, e dopo un attimo il suggerimento
        let pulsante = match &qui {
            Sotto::Barra(w, parte) if *parte != Parte::Titolo && self.sul_bordo.is_none() => self.finestra(w).map(|f| (f.id, *parte)),
            _ => None,
        };
        if pulsante != self.sopra_pulsante.map(|(id, p, _)| (id, p)) {
            self.sopra_pulsante = pulsante.map(|(id, p)| (id, p, Instant::now()));
        }
        let sotto = match qui {
            Sotto::Superficie(s, origine, _) if self.sul_bordo.is_none() => Some((s, origine)),
            _ => None,
        };
        let vecchio = p.current_focus();
        p.motion(self, sotto.clone(), &MotionEvent { location: pos, serial, time: tempo });
        p.frame(self);
        // vincoli del puntatore: si attivano entrando nella superficie, cadono uscendo
        let nuovo = sotto.map(|(s, _)| s);
        if vecchio != nuovo {
            if let Some(v) = &vecchio {
                smithay::wayland::pointer_constraints::with_pointer_constraint(v, &p, |c| {
                    if let Some(c) = c.filter(|c| c.is_active()) {
                        c.deactivate();
                    }
                });
            }
            if let Some(n) = &nuovo {
                smithay::wayland::pointer_constraints::with_pointer_constraint(n, &p, |c| {
                    if let Some(c) = c.filter(|c| !c.is_active()) {
                        c.activate();
                    }
                });
            }
        }
    }

    /// Gesture in corso: tre dita in orizzontale fanno scorrere le colonne
    /// (come Niri), il resto si decide alla fine.
    fn passo_gesto(&mut self, dx: f64, dy: f64) {
        let Some(g) = self.gesto.as_mut() else { return };
        g.dx += dx;
        g.dy += dy;
        if g.orizzontale.is_none() && g.dx.abs() + g.dy.abs() > 16.0 {
            g.orizzontale = Some(g.dx.abs() > g.dy.abs());
        }
        let g = *g;
        if g.dita == 3 && g.orizzontale == Some(true) && self.disposizione_di(g.spazio) == crate::state::Disposizione::Colonne {
            if let Some(s) = self.strisce.get_mut(&g.spazio) {
                s.ferma = true;
                s.vista = (s.vista as f64 - dx * 1.5).round().max(0.0) as i32;
            }
            self.disponi();
        }
    }

    /// Pizzico a quattro o più dita: chiudere la mano apre il nido in modo
    /// stabile, aprirla lo chiude. Scatta una volta sola per gesto e solo
    /// oltre soglie nette, così un movimento accennato non fa niente.
    fn passo_pizzico(&mut self, scala: f64) {
        if self.pizzico != Some(false) {
            return;
        }
        if scala < 0.6 && self.nido.is_none() {
            self.pizzico = Some(true);
            if self.esposizione.is_some() {
                self.chiudi_esposizione(false);
            }
            let p = self.seat.get_pointer().map(|p| p.current_location()).unwrap_or_default();
            self.apri_nido(false, p, None);
        } else if scala > 1.6 && self.nido.as_ref().map(|n| !n.tenuto).unwrap_or(false) {
            self.pizzico = Some(true);
            self.chiudi_nido(false);
        }
    }

    fn fine_gesto(&mut self, annullata: bool) {
        let Some(g) = self.gesto.take() else { return };
        const SOGLIA: f64 = 70.0;
        match (g.dita, g.orizzontale) {
            (3, Some(true)) => {
                // la colonna più al centro diventa quella attiva
                let area = self.area();
                let fessura = self.fessura();
                let mut fuoco = None;
                if let Some(s) = self.strisce.get_mut(&g.spazio) {
                    s.ferma = false;
                    if !annullata {
                        if let Some(k) = s.colonna_al_centro(area, fessura) {
                            s.attiva = k;
                            fuoco = s.finestra_attiva();
                        }
                    }
                }
                let w = fuoco.and_then(|id| self.finestre.iter().find(|f| f.id == id).map(|f| f.window.clone()));
                self.disponi();
                if let Some(w) = w {
                    self.dai_fuoco(Some(w));
                }
            }
            (3, Some(false)) if !annullata && g.dy.abs() > SOGLIA => {
                // su = spazio successivo, giù = precedente
                let n = crate::state::numero(g.spazio);
                let k = if g.dy < 0.0 { n % 7 + 1 } else { (n + 5) % 7 + 1 };
                self.vai(k);
            }
            _ => {}
        }
    }

    /// Sotto il punto c'è lo sfondo (niente o il livello di fondo)?
    fn sullo_sfondo(&self, pos: Point<f64, Logical>) -> bool {
        match self.sotto(pos) {
            Sotto::Niente => true,
            Sotto::Superficie(_, _, Some(l)) => self
                .uscite()
                .iter()
                .any(|o| smithay::desktop::layer_map_for_output(o).layer_for_surface(&l, smithay::desktop::WindowSurfaceType::TOPLEVEL).map(|x| x.layer() == smithay::wayland::shell::wlr_layer::Layer::Background).unwrap_or(false)),
            _ => false,
        }
    }

    /// Il tasto centrale è tenuto premuto abbastanza: si apre il nido.
    pub fn controlla_attesa_nido(&mut self) {
        if let Some((pos, t, _, _)) = self.attesa_nido {
            if t.elapsed() >= std::time::Duration::from_millis(crate::nido::ATTESA_TASTO_MS) {
                // tenuto fermo: si sceglie lo spazio dove andare
                self.attesa_nido = None;
                self.apri_nido(true, pos, None);
            }
        }
    }

    /// Un pulsante del mouse, con i tasti permanenti: i modificatori agganciati
    /// valgono per il clic e poi si liberano.
    pub(crate) fn pulsante(&mut self, codice: u32, stato: ButtonState, tempo: u32) {
        self.pulsante_inoltra(codice, stato, tempo);
        if self.a11y.permanenti {
            for m in self.tasti_a11y.pulsante(stato == ButtonState::Pressed) {
                self.tasto_inoltra(smithay::input::keyboard::Keycode::new(m), smithay::backend::input::KeyState::Released, tempo);
            }
        }
    }

    fn pulsante_inoltra(&mut self, codice: u32, stato: ButtonState, tempo: u32) {
        let serial = SERIAL_COUNTER.next_serial();
        let p = self.seat.get_pointer().unwrap();
        if stato == ButtonState::Pressed && !p.is_grabbed() {
            self.chiudi_menu_fuori(p.current_location());
        }
        // nido degli spazi aperto: il mouse è suo
        if self.nido.is_some() {
            let pos = p.current_location();
            let tenuto = self.nido.as_ref().map(|n| n.tenuto).unwrap_or(false);
            let col_destro = self.nido.as_ref().map(|n| n.col_destro).unwrap_or(false);
            let sinistro = self.nido.as_ref().and_then(|n| n.sinistro);
            // nido stabile, tasto sinistro: un clic su uno spazio ci va, fuori
            // chiude; trascinando una miniatura la si porta in un altro spazio
            if !tenuto && codice == BTN_SINISTRO {
                if stato == ButtonState::Pressed && !col_destro {
                    if let Some(n) = self.nido.as_mut() {
                        n.sinistro = Some(pos);
                    }
                } else if stato == ButtonState::Released {
                    if let Some(n) = self.nido.as_mut() {
                        n.sinistro = None;
                    }
                    if col_destro && sinistro.is_some() {
                        self.lascia_nel_nido(pos);
                    } else if sinistro.is_some() && !col_destro {
                        match self.geometria_nido().and_then(|(g, _)| g.sotto(pos.x, pos.y)) {
                            Some(k) => {
                                if let Some(n) = self.nido.as_mut() {
                                    n.scelta = Some(k);
                                }
                                self.chiudi_nido(true);
                            }
                            None => self.chiudi_nido(false),
                        }
                    }
                }
                return;
            }
            if sinistro.is_some() {
                // a sinistro premuto gli altri tasti non fanno niente
                return;
            }
            // tasto destro su una miniatura: la si prende; al rilascio va
            // nello spazio sotto il puntatore
            if codice == BTN_DESTRO && stato == ButtonState::Released && col_destro {
                self.lascia_nel_nido(pos);
                return;
            }
            if codice == BTN_DESTRO && stato == ButtonState::Pressed && !col_destro && self.prendi_nel_nido(pos) {
                return;
            }
            if col_destro && !(codice == BTN_CENTRALE && stato == ButtonState::Released) {
                // con una finestra in mano gli altri tasti non scelgono
                return;
            }
            if tenuto {
                if codice == BTN_CENTRALE && stato == ButtonState::Released {
                    self.aggiorna_scelta_nido(pos);
                    self.chiudi_nido(true);
                } else if stato == ButtonState::Pressed && codice == BTN_DESTRO {
                    self.chiudi_nido(false);
                }
            } else if stato == ButtonState::Pressed {
                let sotto = self.geometria_nido().and_then(|(g, _)| g.sotto(pos.x, pos.y));
                match sotto {
                    Some(k) => {
                        if let Some(n) = self.nido.as_mut() {
                            n.scelta = Some(k);
                        }
                        self.chiudi_nido(true);
                    }
                    None => self.chiudi_nido(false),
                }
            }
            return;
        }
        // tasto centrale: tenuto (o trascinato) apre il nido, un clic breve
        // arriva all'app com'era (incolla)
        if codice == BTN_CENTRALE && (self.blocco.is_none() && !self.greeter) && self.esposizione.is_none() {
            if stato == ButtonState::Pressed && !p.is_grabbed() && self.trascina.is_none() && self.attesa_nido.is_none() {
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
                let modo = self.tasto_centrale.clone();
                let sfondo = self.sullo_sfondo(pos);
                // dove vale la pressione prolungata (sempre, sullo sfondo, con Super)
                let vale = match modo.as_str() {
                    "off" => false,
                    "super" => modificatore,
                    "background" => modificatore || sfondo,
                    _ => true,
                };
                match vale {
                    true => {
                        // tenuto premuto = nido; breve o spostato prima del
                        // tempo = dell'app (clic, incolla, trascinamento)
                        self.attesa_nido = Some((pos, Instant::now(), tempo, None));
                        let _ = self.ciclo.insert_source(
                            smithay::reexports::calloop::timer::Timer::from_duration(std::time::Duration::from_millis(crate::nido::ATTESA_TASTO_MS)),
                            |_, _, st| {
                                st.controlla_attesa_nido();
                                smithay::reexports::calloop::timer::TimeoutAction::Drop
                            },
                        );
                        return;
                    }
                    false => {}
                }
            } else if stato == ButtonState::Released {
                if let Some((_, _, t0, _)) = self.attesa_nido.take() {
                    // clic breve: la pressione trattenuta arriva adesso, poi il rilascio
                    p.button(self, &ButtonEvent { button: codice, state: ButtonState::Pressed, serial: SERIAL_COUNTER.next_serial(), time: t0 });
                    p.frame(self);
                }
            }
        }
        // vista delle finestre: clic su una miniatura la attiva, altrove chiude
        if self.esposizione.is_some() && self.blocco.is_some() {
            self.esposizione = None;
        }
        if self.esposizione.is_some() {
            if stato == ButtonState::Pressed {
                let pos = p.current_location();
                match self.esposizione_sotto(pos.x, pos.y) {
                    Some(k) => {
                        if let Some(e) = self.esposizione.as_mut() {
                            e.scelta = k;
                        }
                        self.chiudi_esposizione(true);
                    }
                    None => self.chiudi_esposizione(false),
                }
            }
            return;
        }
        let mut inoltra = true;

        if stato == ButtonState::Pressed {
            // Super+clic non è "Super da solo"
            self.rilevatore.annulla();
            self.accordo.annulla();
        }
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
            // clic su una finestra con una linguetta aperta (che tiene la
            // tastiera): la linguetta si chiude e la finestra può avere il fuoco
            if self.cassetto_esclusivo() && matches!(self.sotto(pos), Sotto::Barra(..) | Sotto::Superficie(_, _, None)) {
                self.esegui(&self.chiamata_shell("tab close"));
            }
            let bordo = if codice == BTN_SINISTRO { self.bordo_fluttuante(pos) } else { None };
            let tra_tessere = if codice == BTN_SINISTRO && bordo.is_none() { self.bordo_tessera(pos) } else { None };
            if let Some((w, bordi)) = bordo {
                // bordo o angolo di una fluttuante: si ridimensiona da quel lato
                inoltra = false;
                self.dai_fuoco(Some(w.clone()));
                self.inizia_bordi(w, pos, ModoTrascina::Ridimensiona, bordi);
            } else if let Some(w) = tra_tessere {
                // confine tra due tessere: la tessera a sinistra si allarga o si stringe
                inoltra = false;
                self.inizia_bordi(w, pos, ModoTrascina::Ridimensiona, (1, 0));
            } else {
            match self.sotto(pos) {
                Sotto::Barra(w, parte) => {
                    inoltra = false;
                    if codice == BTN_DESTRO {
                        // menu della finestra (lo disegna la shell, sul monitor del clic)
                        self.dai_fuoco(Some(w.clone()));
                        if let (Some(id), Some(o)) = (self.finestra(&w).map(|f| f.id), self.uscita_in(pos)) {
                            let geo = self.space.output_geometry(&o).unwrap_or_default();
                            let (x, y) = ((pos.x - geo.loc.x as f64).round() as i32, (pos.y - geo.loc.y as f64).round() as i32);
                            self.esegui(&self.chiamata_shell(&format!("window menu {id} {} {x} {y}", o.name())));
                        }
                    }
                    if codice == BTN_SINISTRO {
                        match parte {
                            // il pulsante si accende premuto e agisce al rilascio
                            Parte::Chiudi | Parte::Fluttua | Parte::Minimizza | Parte::Massimizza => {
                                self.premuto_pulsante = self.finestra(&w).map(|f| (f.id, parte));
                                self.sopra_pulsante = None;
                            }
                            Parte::Titolo => {
                                let doppio = self
                                    .ultimo_clic
                                    .as_ref()
                                    .map(|(u, t)| u == &w && t.elapsed().as_millis() < DOPPIO_CLIC_MS)
                                    .unwrap_or(false);
                                let massimizzata = self.finestra(&w).map(|f| f.massimizzata).unwrap_or(false);
                                // una massimizzata in tessera si trascina come le altre
                                // (aggancio, altro monitor); fluttuante resta ferma
                                let ferma = self.finestra(&w).map(|f| f.massimizzata && f.fluttuante).unwrap_or(false);
                                if doppio {
                                    self.ultimo_clic = None;
                                    // su una massimizzata il doppio clic la riporta al suo posto
                                    if massimizzata {
                                        self.imposta_massimizzata(&w, false);
                                    } else {
                                        self.commuta_fluttuante(&w);
                                    }
                                } else {
                                    self.ultimo_clic = Some((w.clone(), Instant::now()));
                                    self.dai_fuoco(Some(w.clone()));
                                    if !ferma {
                                        self.inizia_trascinamento(w, pos);
                                    }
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
                        let ferma = self.finestra(&w).map(|f| (f.massimizzata && f.fluttuante) || f.schermo_intero).unwrap_or(true);
                        if modificatore && codice == BTN_SINISTRO && !ferma {
                            // modificatore + trascinamento: come dalla barra
                            inoltra = false;
                            self.dai_fuoco(Some(w.clone()));
                            self.inizia_trascinamento(w, pos);
                        } else if modificatore && codice == BTN_DESTRO && !ferma && !self.finestra(&w).map(|f| f.massimizzata).unwrap_or(false) {
                            // modificatore + tasto destro: ridimensiona (le tessere spostano la divisione)
                            inoltra = false;
                            self.dai_fuoco(Some(w.clone()));
                            self.inizia(w, pos, ModoTrascina::Ridimensiona);
                        } else {
                            if self.attiva().as_ref() != Some(&w) {
                                self.dai_fuoco(Some(w));
                            }
                            // tastiera rilasciata con Mod+Esc: un clic nella
                            // finestra la ricattura (VM, RDP, VNC)
                            if codice == BTN_SINISTRO {
                                self.ricattura_al_clic();
                            }
                        }
                    }
                }
                Sotto::Niente => {
                    // fessura tra la tessera principale e la pila: si trascina la divisione
                    if codice == BTN_SINISTRO && self.sulla_divisione(pos) {
                        let o = self.uscita_sotto(pos).map(|o| o.name());
                        let n = o.and_then(|o| self.spazi_attivi.get(&o).copied());
                        if let Some(w) = self.finestre.iter().find(|f| Some(f.spazio) == n && !f.fluttuante).map(|f| f.window.clone()) {
                            inoltra = false;
                            self.inizia(w, pos, ModoTrascina::Divisione);
                        }
                    }
                }
            }
            }
        }

        // rilascio dopo la pressione su un pulsante della barra: agisce solo se
        // il puntatore è ancora sullo stesso pulsante
        if stato == ButtonState::Released && codice == BTN_SINISTRO {
            if let Some((id, parte)) = self.premuto_pulsante.take() {
                inoltra = false;
                let pos = p.current_location();
                if let Sotto::Barra(w, qui) = self.sotto(pos) {
                    if qui == parte && self.finestra(&w).map(|f| f.id) == Some(id) {
                        self.azione_pulsante(&w, parte);
                    }
                }
            }
        }
        if stato == ButtonState::Released && (codice == BTN_SINISTRO || codice == BTN_DESTRO) && self.trascina.is_some() {
            if let Some(t) = self.trascina.take() {
                inoltra = false;
                let affiancata = self.finestra(&t.window).map(|f| !f.fluttuante).unwrap_or(false);
                let aggancio = self.aggancio.take();
                let vuoto = self.aggancio_vuoto.take();
                self.libera_viste();
                if t.mosso && affiancata && t.modo == ModoTrascina::Sposta {
                    if let Some((b, z)) = aggancio {
                        self.aggancia(&t.window, &b, z);
                    } else if let Some(n) = vuoto {
                        // su un altro monitor, dove non c'è una tessera: va nel suo spazio
                        self.porta_in_spazio(&t.window, n);
                    }
                }
                // una fluttuante lasciata su un altro monitor passa al suo spazio
                if t.mosso && !affiancata && t.modo == ModoTrascina::Sposta {
                    let pos = p.current_location();
                    let n = self.uscita_in(pos).and_then(|o| self.spazi_attivi.get(&o.name()).copied());
                    if let (Some(n), Some(i)) = (n, self.indice(&t.window)) {
                        if self.finestre[i].spazio != n {
                            self.finestre[i].spazio = n;
                            self.uscita_attiva = self.uscita_in(pos).map(|o| o.name());
                            self.disponi();
                        }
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

    /// Tiene il puntatore dentro gli schermi (movimenti relativi del mouse).
    pub(crate) fn dentro_le_uscite(&self, p: Point<f64, Logical>) -> Point<f64, Logical> {
        let geo: Vec<_> = self.space.outputs().filter_map(|o| self.space.output_geometry(o)).collect();
        if geo.iter().any(|g| g.to_f64().contains(p)) {
            return p;
        }
        // fuori da tutti: si ferma sul bordo dello schermo più vicino
        let mut migliore = p;
        let mut distanza = f64::MAX;
        for g in geo {
            let g = g.to_f64();
            let x = p.x.clamp(g.loc.x, g.loc.x + g.size.w - 1.0);
            let y = p.y.clamp(g.loc.y, g.loc.y + g.size.h - 1.0);
            let d = (x - p.x).powi(2) + (y - p.y).powi(2);
            if d < distanza {
                distanza = d;
                migliore = Point::from((x, y));
            }
        }
        migliore
    }

    /// Il comando di un pulsante della barra.
    fn azione_pulsante(&mut self, w: &smithay::desktop::Window, parte: Parte) {
        match parte {
            Parte::Chiudi => self.chiudi(w),
            Parte::Fluttua => self.commuta_fluttuante(w),
            Parte::Minimizza => self.imposta_minimizzata(w, true),
            Parte::Massimizza => {
                let si = !self.finestra(w).map(|f| f.massimizzata).unwrap_or(false);
                self.dai_fuoco(Some(w.clone()));
                self.imposta_massimizzata(w, si);
            }
            Parte::Titolo => {}
        }
    }

    pub fn inizia_trascinamento(&mut self, w: smithay::desktop::Window, pos: Point<f64, Logical>) {
        self.inizia(w, pos, ModoTrascina::Sposta);
    }

    pub fn inizia(&mut self, w: smithay::desktop::Window, pos: Point<f64, Logical>, modo: ModoTrascina) {
        self.inizia_bordi(w, pos, modo, (1, 1));
    }

    pub fn inizia_bordi(&mut self, w: smithay::desktop::Window, pos: Point<f64, Logical>, modo: ModoTrascina, bordi: (i8, i8)) {
        let Some(tessera) = self.finestra(&w).map(|f| f.tessera) else { return };
        // a colonne si parte dalla larghezza della colonna, altrimenti dal rapporto
        let rapporto_iniziale = self.larghezza_colonna_di(&w).filter(|_| modo == ModoTrascina::Ridimensiona).unwrap_or(self.rapporto);
        self.trascina =
            Some(Trascinamento { window: w, da: pos, tessera_iniziale: tessera, mosso: false, modo, rapporto_iniziale, bordi });
    }
}

#[cfg(test)]
mod test {
    use super::*;

    #[test]
    fn ridimensiona_dai_lati() {
        let r = Rett::new(100, 100, 400, 300);
        assert_eq!(ridimensiona(r, (1, 1), 50, 20), Rett::new(100, 100, 450, 320));
        assert_eq!(ridimensiona(r, (-1, 0), 50, 99), Rett::new(150, 100, 350, 300));
        assert_eq!(ridimensiona(r, (0, -1), 0, -40), Rett::new(100, 60, 400, 340));
        // sotto il minimo il lato opposto resta fermo
        assert_eq!(ridimensiona(r, (-1, -1), 1000, 1000), Rett::new(380, 320, 120, 80));
    }

    #[test]
    fn scorciatoie() {
        assert_eq!(azione_per(Keysym::Return, false), Some(Azione::Terminale));
        assert_eq!(azione_per(Keysym::x, true), Some(Azione::Chiudi));
        assert_eq!(azione_per(Keysym::x, false), None);
        assert_eq!(azione_per(Keysym::_3, false), Some(Azione::Spazio(3)));
        assert_eq!(azione_per(Keysym::_3, true), Some(Azione::SpostaIn(3)));
        assert_eq!(azione_per(Keysym::_8, false), None);
        assert_eq!(azione_per(Keysym::q, false), Some(Azione::Chiudi));
        assert_eq!(azione_per(Keysym::q, true), None);
        for k in [Keysym::w, Keysym::e, Keysym::a, Keysym::s, Keysym::d] {
            assert_eq!(azione_per(k, false), None);
            assert_eq!(azione_per(k, true), None);
        }
        assert_eq!(azione_per(Keysym::Tab, false), Some(Azione::Esposizione(0)));
        assert_eq!(azione_per(Keysym::Tab, true), Some(Azione::Nido));
        assert_eq!(azione_da_nome("workspace-3"), Some(Azione::Spazio(3)));
        assert_eq!(azione_da_nome("task-2"), Some(Azione::Shell("tasks activate 2")));
        assert_eq!(azione_da_nome("task-0"), None);
        assert_eq!(azione_task(9), Some(Azione::Shell("tasks activate 9")));
        assert_eq!(azione_da_nome("send-8"), None);
        assert_eq!(azione_da_nome("focus-down"), Some(Azione::Fuoco(0, 1)));
        assert_eq!(azione_da_nome("boh"), None);
        assert_eq!(azione_per(Keysym::F1, false), Some(Azione::Scratch));
        assert_eq!(azione_per(Keysym::l, false), Some(Azione::Blocca));
        assert_eq!(azione_da_nome("lock"), Some(Azione::Blocca));
        assert_eq!(azione_per(Keysym::f, false), Some(Azione::SchermoIntero));
        assert_eq!(azione_per(Keysym::m, false), Some(Azione::Massimizza));
        assert_eq!(azione_per(Keysym::Left, true), Some(Azione::Sposta(-1, 0)));
        assert_eq!(azione_per(Keysym::Down, false), Some(Azione::Fuoco(0, 1)));
        assert_eq!(azione_per(Keysym::r, false), Some(Azione::LarghezzaSuccessiva));
        assert_eq!(azione_per(Keysym::r, true), Some(Azione::Ricarica));
        assert_eq!(azione_per(Keysym::m, true), Some(Azione::ColonnaPiena));
        assert_eq!(azione_per(Keysym::minus, true), Some(Azione::Altezza(false)));
        assert_eq!(azione_per(Keysym::Escape, true), Some(Azione::Esci));
        assert_eq!(azione_per(Keysym::Escape, false), Some(Azione::EscONido));
        assert_eq!(tasto_sistema(Keysym::Print, false, false, false), Some(Azione::Shell("shot menu")));
        assert_eq!(tasto_sistema(Keysym::Print, true, false, false), Some(Azione::Shell("shot screen")));
        assert_eq!(tasto_sistema(Keysym::Print, false, true, false), Some(Azione::Shell("shot window")));
        assert_eq!(tasto_sistema(Keysym::Print, false, false, true), Some(Azione::Shell("shot record")));
        assert_eq!(azione_da_nome("screen-record"), Some(Azione::Shell("shot record")));
        assert_eq!(tasto_sistema(Keysym::XF86_WLAN, false, false, false), Some(Azione::Shell("radio airplane")));
        assert_eq!(tasto_sistema(Keysym::a, false, false, false), None);
        assert!(si_ripete(Keysym::XF86_MonBrightnessDown) && !si_ripete(Keysym::Print));
        assert_eq!(azione_da_nome("screenshot-window"), Some(Azione::Shell("shot window")));
    }
}

impl CoreWm {
    /// Un tasto, fisico o condiviso (CrossPointer), dopo l'accessibilità
    /// (accessibilita.rs): passa dalle stesse scorciatoie e arriva alla
    /// finestra con il fuoco (o allo sblocco).
    pub(crate) fn tasto_inoltra(&mut self, codice: smithay::input::keyboard::Keycode, stato: KeyState, tempo: u32) {
        let serial = SERIAL_COUNTER.next_serial();
                        let premuto = stato == KeyState::Pressed;
        let modificatore = self.modificatore;
        let Some(kb) = self.seat.get_keyboard() else { return };
        let mut anello_da_solo = false;
        let mut nido_da_solo = false;
        let azione = kb.input::<Azione, _>(self, codice, stato, serial, tempo, |st, mods, h| {
            let sym = h.modified_sym();
            // Ctrl+Alt+F1…F12: le mappe xkb li traducono in XF86Switch_VT_n
            let grezzo = sym.raw();
            if premuto && (0x1008fe01..=0x1008fe0c).contains(&grezzo) {
                return FilterResult::Intercept(Azione::Console((grezzo - 0x1008fe00) as i32));
            }
            // da bloccato: solo il cambio di console e la luminosità dello
            // schermo, tutto il resto va allo sblocco
            // greeter: nemmeno le scorciatoie, tutto va al greeter
            if st.blocco.is_some() && !st.greeter && matches!(sym, Keysym::XF86_MonBrightnessUp | Keysym::XF86_MonBrightnessDown) {
                if !premuto {
                    st.ripeti_volume = None;
                    return FilterResult::Forward;
                }
                return FilterResult::Intercept(Azione::Shell(if sym == Keysym::XF86_MonBrightnessUp { "brightness raise" } else { "brightness lower" }));
            }
            if st.blocco.is_some() || st.greeter {
                return FilterResult::Forward;
            }
            let attivo_mod = match modificatore {
                Modificatore::Alt => mods.alt,
                Modificatore::Super => mods.logo,
            };
            // tastiera catturata: solo Mod+Esc resta a ION
            if st.tastiera_catturata() {
                if premuto && attivo_mod && !mods.shift && sym == Keysym::Escape {
                    return FilterResult::Intercept(Azione::RilasciaCattura);
                }
                return FilterResult::Forward;
            }
            // Ctrl+Super premuti e rilasciati da soli: nido stabile sì/no
            let principale = match modificatore {
                Modificatore::Alt => crate::tasti::Modificatore::Alt,
                Modificatore::Super => crate::tasti::Modificatore::Super,
            };
            if st.accordo.tasto(principale, sym, premuto, Mods::da(mods)) {
                nido_da_solo = true;
                return FilterResult::Forward;
            }
            // vista delle finestre aperta: la tastiera è sua
            if st.esposizione.is_some() {
                if !premuto {
                    return FilterResult::Forward;
                }
                let a = match sym {
                    Keysym::Tab => if mods.shift { -1 } else { 1 },
                    Keysym::ISO_Left_Tab => -1,
                    // frecce: per righe e colonne
                    Keysym::Up | Keysym::KP_Up => 20,
                    Keysym::Right | Keysym::KP_Right => 21,
                    Keysym::Down | Keysym::KP_Down => 22,
                    Keysym::Left | Keysym::KP_Left => 23,
                    Keysym::Home | Keysym::KP_Home => 24,
                    Keysym::End | Keysym::KP_End => 25,
                    Keysym::Return | Keysym::KP_Enter | Keysym::space => 2,
                    Keysym::Escape => 3,
                    Keysym::s | Keysym::S => 4,
                    _ => 9,
                };
                return FilterResult::Intercept(Azione::Esposizione(a));
            }
            // nido degli spazi aperto: la tastiera è sua
            if st.nido.is_some() {
                if !premuto {
                    return FilterResult::Forward;
                }
                let base = h.raw_syms().first().copied().unwrap_or(sym);
                let c = match base.key_char() {
                    Some(c @ '1'..='7') => c as i8 - '0' as i8,
                    _ => match sym {
                        Keysym::Return | Keysym::KP_Enter | Keysym::space => 10,
                        Keysym::Escape => 11,
                        Keysym::Up => 20,
                        Keysym::Right => 21,
                        Keysym::Down => 22,
                        Keysym::Left => 23,
                        _ => 0,
                    },
                };
                return FilterResult::Intercept(Azione::NidoTasto(c));
            }
            // scorciatoie personali ([scorciatoie]): prima di quelle di serie
            if premuto {
                let base = crate::impostazioni_input::minuscolo(h.raw_syms().first().copied().unwrap_or(sym));
                let m = Mods::da(mods);
                if let Some(k) = st.scorciatoie.iter().position(|(c, s, _)| *c == m && *s == base) {
                    return match &st.scorciatoie[k].2 {
                        crate::impostazioni_input::Personale::Niente => FilterResult::Forward,
                        crate::impostazioni_input::Personale::Azione(a) => FilterResult::Intercept(*a),
                        crate::impostazioni_input::Personale::Comando(_) => FilterResult::Intercept(Azione::Personale(k as u16)),
                    };
                }
            }
            // tasti multimediali e di sistema, con o senza modificatori
            if let Some(a) = tasto_multimediale(sym).or_else(|| tasto_sistema(sym, mods.shift, mods.alt, mods.ctrl)) {
                if !premuto {
                    if st.ripeti_volume.map(|(k, _)| k == sym).unwrap_or(false) {
                        st.ripeti_volume = None;
                    }
                    return FilterResult::Forward;
                }
                if si_ripete(sym) {
                    st.ripeti_tasto_volume(sym, a);
                }
                return FilterResult::Intercept(a);
            }
            if let Some(c) = st.tasto_anello.clone() {
                if st.rilevatore.tasto(&c, sym, premuto, Mods::da(mods)) {
                    match c {
                        // il rilascio del modificatore arriva comunque alle app,
                        // altrimenti lo crederebbero ancora premuto
                        Combinazione::Solo(_) => anello_da_solo = true,
                        Combinazione::Tasto(..) => return FilterResult::Intercept(Azione::Anello),
                    }
                }
            }
            let attivo = match modificatore {
                Modificatore::Alt => mods.alt,
                Modificatore::Super => mods.logo,
            };
            if premuto && attivo {
                // il simbolo del tasto al livello base (senza Shift)
                let base = h.raw_syms().first().copied().unwrap_or(sym);
                // Mod+Ctrl+1…9: l'N-esimo task della barra
                if mods.ctrl && !mods.shift {
                    if let Some(a) = base.key_char().and_then(|c| c.to_digit(10)).and_then(azione_task) {
                        return FilterResult::Intercept(a);
                    }
                }
                // Mod+Alt: accessibilità (lente, filtro, lettore, tastiera a schermo);
                // annidato Mod è già Alt, e queste scorciatoie non ci sono
                if mods.alt && !mods.ctrl && modificatore == Modificatore::Super {
                    let a = match base {
                        Keysym::plus | Keysym::equal | Keysym::KP_Add => Some(Azione::Zoom(1)),
                        Keysym::minus | Keysym::KP_Subtract => Some(Azione::Zoom(-1)),
                        Keysym::_0 | Keysym::KP_0 => Some(Azione::Zoom(0)),
                        Keysym::c | Keysym::C => Some(Azione::AlternaFiltro),
                        Keysym::s | Keysym::S => Some(Azione::Shell("a11y reader")),
                        Keysym::k | Keysym::K => Some(Azione::Shell("a11y keyboard")),
                        _ => None,
                    };
                    if let Some(a) = a {
                        return FilterResult::Intercept(a);
                    }
                }
                if let Some(a) = azione_per(base, mods.shift) {
                    return FilterResult::Intercept(a);
                }
            }
            if premuto {
                st.replica_tasto(h.raw_code().raw(), *mods, tempo);
            }
            FilterResult::Forward
        });
        // durante un trascinamento i tasti cambiano l'azione (copia, sposta, chiedi)
        if self.trascinamento.is_some() {
            let seat = self.seat.clone();
            smithay::wayland::selection::data_device::refresh_dnd_action(&seat, self);
            // il distintivo (copia, collega) sull'icona cambia subito
            crate::tty::sveglia(self);
        }
        // un tasto può aver cambiato layout (grp:alt_shift_toggle…)
        self.aggiorna_layout();
        if let Some(a) = azione {
            self.esegui_azione(a);
        }
        if anello_da_solo {
            self.alterna_anello();
        }
        if nido_da_solo {
            if self.esposizione.is_some() {
                self.chiudi_esposizione(false);
            }
            self.esegui_azione(Azione::Nido);
        }
    }
}

impl CoreWm {
    /// I menu dei livelli (barra e pannelli della shell) sono popup senza
    /// presa: un clic con qualsiasi tasto fuori dal menu (e dai suoi
    /// sottomenu) lo chiude, come succede ai menu con la presa.
    fn chiudi_menu_fuori(&mut self, pos: Point<f64, Logical>) {
        use smithay::desktop::{PopupKind, PopupManager};
        let mut catena: Vec<smithay::reexports::wayland_server::protocol::wl_surface::WlSurface> = Vec::new();
        if let crate::state::Sotto::Superficie(s, ..) = self.sotto(pos) {
            // dalla superficie cliccata in su: sottosuperfici e popup genitori
            let mut s = Some(s);
            while let Some(x) = s {
                if let Some(g) = smithay::wayland::compositor::get_parent(&x) {
                    s = Some(g);
                    continue;
                }
                s = match self.popups.find_popup(&x) {
                    Some(PopupKind::Xdg(p)) => {
                        catena.push(x);
                        p.get_parent_surface()
                    }
                    _ => None,
                };
            }
        }
        let mut da_chiudere = Vec::new();
        for o in self.space.outputs() {
            for l in smithay::desktop::layer_map_for_output(o).layers() {
                for (popup, _) in PopupManager::popups_for_surface(l.wl_surface()) {
                    if let PopupKind::Xdg(x) = popup {
                        if !catena.contains(x.wl_surface()) {
                            da_chiudere.push(x);
                        }
                    }
                }
            }
        }
        for x in da_chiudere {
            if x.alive() {
                x.send_popup_done();
            }
        }
    }
}
