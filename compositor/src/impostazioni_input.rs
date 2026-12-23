// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Tastiera, mouse e touchpad da [input] di corewm.toml (Impostazioni →
// Tastiera e mouse): mappa xkb e ripetizione, velocità e accelerazione,
// mancini, scorrimento naturale, tocco, clic, gesture. Le scorciatoie
// personali di [scorciatoie] stanno qui accanto.

use smithay::input::keyboard::{Keysym, Layout, XkbConfig};
use smithay::reexports::input::{AccelProfile, ClickMethod, Device, DeviceCapability, ScrollMethod, SendEventsMode};

use crate::state::CoreWm;
use crate::tasti::{analizza, Combinazione, Mods};

/// Valori di [input], come stringhe.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Input {
    pub voci: std::collections::BTreeMap<String, String>,
}

impl Input {
    pub fn da_config(v: &serde_json::Value) -> Input {
        let mut voci = std::collections::BTreeMap::new();
        if let Some(m) = v.as_object() {
            for (k, x) in m {
                if let Some(s) = x.as_str() {
                    voci.insert(k.clone(), s.to_string());
                }
            }
        }
        Input { voci }
    }
    fn testo(&self, k: &str) -> Option<&str> {
        self.voci.get(k).map(|s| s.as_str()).filter(|s| !s.is_empty())
    }
    fn vero(&self, k: &str) -> Option<bool> {
        self.testo(k).map(|s| s == "true")
    }
    fn numero(&self, k: &str) -> Option<f64> {
        self.testo(k).and_then(|s| s.parse().ok())
    }
    /// Gesture a tre e quattro dita (di serie accese).
    pub fn gesti(&self) -> bool {
        self.vero("touchpad_gestures").unwrap_or(true)
    }
    /// La parte della tastiera (mappa e ripetizione).
    fn tastiera(&self) -> Vec<Option<&str>> {
        ["keyboard_layout", "keyboard_variant", "keyboard_options", "keyboard_model", "keyboard_delay", "keyboard_rate"]
            .iter()
            .map(|k| self.testo(k))
            .collect()
    }
}

fn è_touchpad(d: &Device) -> bool {
    d.has_capability(DeviceCapability::Pointer) && d.config_tap_finger_count() > 0
}

/// Il metodo di scorrimento: quello scelto se il touchpad lo ha, altrimenti
/// il suo default, altrimenti il primo disponibile (mai nessuno).
fn scorrimento(scelto: Option<&str>, metodi: &[ScrollMethod], default: Option<ScrollMethod>) -> Option<ScrollMethod> {
    let voluto = match scelto {
        Some("edge") => Some(ScrollMethod::Edge),
        Some("fingers") => Some(ScrollMethod::TwoFinger),
        _ => None,
    };
    voluto
        .into_iter()
        .chain(default)
        .chain([ScrollMethod::TwoFinger, ScrollMethod::Edge])
        .find(|m| metodi.contains(m))
}

/// Applica le impostazioni a un dispositivo libinput.
pub fn configura(d: &mut Device, imp: &Input) {
    if !d.has_capability(DeviceCapability::Pointer) {
        return;
    }
    let tp = è_touchpad(d);
    let p = if tp { "touchpad_" } else { "mouse_" };
    if tp {
        // di serie: tocco = clic e niente touchpad mentre si scrive
        let _ = d.config_tap_set_enabled(imp.vero("touchpad_tap").unwrap_or(true));
        if d.config_dwt_is_available() {
            let _ = d.config_dwt_set_enabled(imp.vero("touchpad_dwt").unwrap_or(true));
        }
        // spento quando c'è un mouse esterno: libinput lo spegne e lo
        // riaccende da sé quando il mouse si collega o si scollega
        if d.config_send_events_modes().contains(SendEventsMode::DISABLED_ON_EXTERNAL_MOUSE) {
            let modo = if imp.vero("touchpad_off_with_mouse").unwrap_or(false) {
                SendEventsMode::DISABLED_ON_EXTERNAL_MOUSE
            } else {
                SendEventsMode::ENABLED
            };
            let _ = d.config_send_events_set_mode(modo);
        }
        // una voce assente vale il default del dispositivo, non "come prima":
        // le Impostazioni tolgono la voce quando si torna al default
        let _ = d.config_tap_set_drag_enabled(imp.vero("touchpad_drag").unwrap_or_else(|| d.config_tap_default_drag_enabled()));
        let clic = match imp.testo("touchpad_click") {
            Some("fingers") => Some(ClickMethod::Clickfinger),
            Some("areas") => Some(ClickMethod::ButtonAreas),
            _ => d.config_click_default_method(),
        };
        if let Some(m) = clic {
            let _ = d.config_click_set_method(m);
        }
        let metodi = d.config_scroll_methods();
        if let Some(m) = scorrimento(imp.testo("touchpad_scroll"), &metodi, d.config_scroll_default_method()) {
            if let Err(e) = d.config_scroll_set_method(m) {
                tracing::warn!("touchpad {}: scorrimento {m:?} rifiutato: {e:?}", d.name());
            }
        }
    }
    if d.config_accel_is_available() {
        let v = imp.numero(&format!("{p}speed")).unwrap_or(0.0).clamp(-1.0, 1.0);
        let _ = d.config_accel_set_speed(v);
        let profilo = match imp.testo(&format!("{p}profile")) {
            Some("flat") => Some(AccelProfile::Flat),
            Some("adaptive") => Some(AccelProfile::Adaptive),
            _ => d.config_accel_default_profile(),
        };
        if let Some(x) = profilo {
            let _ = d.config_accel_set_profile(x);
        }
    }
    if d.config_scroll_has_natural_scroll() {
        let _ = d.config_scroll_set_natural_scroll_enabled(imp.vero(&format!("{p}natural")).unwrap_or(false));
    }
    if d.config_left_handed_is_available() {
        let _ = d.config_left_handed_set(imp.vero(&format!("{p}left_handed")).unwrap_or(false));
    }
}

/// Che cosa fa una scorciatoia personale.
#[derive(Clone, Debug, PartialEq)]
pub enum Personale {
    /// Toglie la scorciatoia di serie: il tasto arriva all'app.
    Niente,
    /// Un'azione di ION ("action:NAME").
    Azione(crate::input::Azione),
    /// Un comando.
    Comando(String),
}

/// [scorciatoie]: combinazione → valore.
pub fn scorciatoie(v: &serde_json::Value) -> Vec<(Mods, Keysym, Personale)> {
    let mut out = Vec::new();
    let Some(m) = v.as_object() else { return out };
    for (k, x) in m {
        let Some(valore) = x.as_str().map(str::trim).filter(|s| !s.is_empty()) else { continue };
        let Some(Combinazione::Tasto(mods, sym)) = analizza(k) else {
            tracing::warn!("scorciatoia non valida: {k}");
            continue;
        };
        let p = if valore == "-" {
            Personale::Niente
        } else if let Some(a) = valore.strip_prefix("action:") {
            match crate::input::azione_da_nome(a) {
                Some(a) => Personale::Azione(a),
                None => {
                    tracing::warn!("scorciatoia {k}: azione sconosciuta {a}");
                    continue;
                }
            }
        } else {
            Personale::Comando(valore.to_string())
        };
        out.push((mods, minuscolo(sym), p));
    }
    out
}

/// Il simbolo in minuscolo (Super+B e Super+b sono la stessa scorciatoia).
pub fn minuscolo(sym: Keysym) -> Keysym {
    match sym.key_char() {
        Some(c) if c.is_alphabetic() => {
            let l: Vec<char> = c.to_lowercase().collect();
            if l.len() == 1 {
                Keysym::from_char(l[0])
            } else {
                sym
            }
        }
        _ => sym,
    }
}

impl CoreWm {
    /// Applica [input]: tastiera (se cambiata) e tutti i dispositivi.
    pub fn applica_input(&mut self, nuovo: Input) {
        let tastiera_cambiata = nuovo.tastiera() != self.input.tastiera();
        self.input = nuovo;
        for d in self.dispositivi.iter_mut() {
            configura(d, &self.input);
        }
        if !tastiera_cambiata {
            return;
        }
        let var = |n: &str, d: &str| std::env::var(n).unwrap_or_else(|_| d.to_string());
        let layout = self.input.testo("keyboard_layout").map(String::from).unwrap_or_else(|| var("XKB_DEFAULT_LAYOUT", "it"));
        let variante = self.input.testo("keyboard_variant").map(String::from).unwrap_or_else(|| var("XKB_DEFAULT_VARIANT", ""));
        let opzioni = self.input.testo("keyboard_options").map(String::from).unwrap_or_else(|| var("XKB_DEFAULT_OPTIONS", ""));
        let modello = self.input.testo("keyboard_model").map(String::from).unwrap_or_else(|| var("XKB_DEFAULT_MODEL", ""));
        let ritardo = self.input.numero("keyboard_delay").map(|n| n as i32).unwrap_or(300).clamp(100, 1000);
        let velocita = self.input.numero("keyboard_rate").map(|n| n as i32).unwrap_or(30).clamp(5, 100);
        let Some(kb) = self.seat.get_keyboard() else { return };
        let xkb = XkbConfig {
            layout: &layout,
            variant: &variante,
            options: if opzioni.is_empty() { None } else { Some(opzioni.clone()) },
            model: &modello,
            ..Default::default()
        };
        if let Err(e) = kb.set_xkb_config(self, xkb) {
            tracing::warn!("tastiera: mappa {layout} {variante} non valida: {e:?}");
        } else {
            tracing::info!("tastiera: {layout} {variante} {opzioni}");
        }
        kb.change_repeat_info(velocita, ritardo);
        self.aggiorna_layout();
    }

    /// Legge dalla mappa xkb i layout e quello attivo (dopo ogni tasto, che
    /// può cambiarlo, e a ogni cambio di mappa).
    pub fn aggiorna_layout(&mut self) {
        let Some(kb) = self.seat.get_keyboard() else { return };
        let (nomi, attivo) = kb.with_xkb_state(self, |ctx| {
            let x = ctx.xkb().lock().unwrap();
            let nomi: Vec<String> = x.layouts().map(|l| x.layout_name(l).to_string()).collect();
            (nomi, x.active_layout().0)
        });
        if self.layout_tastiera.0 != nomi || self.layout_tastiera.1 != attivo {
            self.layout_tastiera = (nomi, attivo);
        }
    }

    /// Cambia layout: "next", "prev" o l'indice (0, 1…).
    pub fn scegli_layout(&mut self, quale: &str) -> bool {
        let Some(kb) = self.seat.get_keyboard() else { return false };
        let n = self.layout_tastiera.0.len() as u32;
        if n == 0 {
            return false;
        }
        let ok = kb.with_xkb_state(self, |mut ctx| match quale {
            "next" => {
                ctx.cycle_next_layout();
                true
            }
            "prev" => {
                ctx.cycle_prev_layout();
                true
            }
            i => match i.parse::<u32>() {
                Ok(i) if i < n => {
                    ctx.set_layout(Layout(i));
                    true
                }
                _ => false,
            },
        });
        self.aggiorna_layout();
        ok
    }

    /// Stato per la barra: codici di keyboard_layout ("it,us"), nomi xkb,
    /// varianti e indice attivo.
    pub fn stato_layout(&self) -> serde_json::Value {
        let var = |n: &str| std::env::var(n).unwrap_or_default();
        let dividi = |s: String| s.split(',').map(|x| x.trim().to_string()).collect::<Vec<_>>();
        let codici = dividi(self.input.testo("keyboard_layout").map(String::from).unwrap_or_else(|| {
            let v = var("XKB_DEFAULT_LAYOUT");
            if v.is_empty() { "it".into() } else { v }
        }));
        let varianti = dividi(self.input.testo("keyboard_variant").map(String::from).unwrap_or_else(|| var("XKB_DEFAULT_VARIANT")));
        let layouts: Vec<serde_json::Value> = self
            .layout_tastiera
            .0
            .iter()
            .enumerate()
            .map(|(i, nome)| {
                serde_json::json!({
                    "code": codici.get(i).cloned().unwrap_or_default(),
                    "variant": varianti.get(i).cloned().unwrap_or_default(),
                    "name": nome,
                })
            })
            .collect();
        serde_json::json!({ "layouts": layouts, "active": self.layout_tastiera.1 })
    }
}

#[cfg(test)]
mod test {
    use super::*;

    #[test]
    fn scorciatoie_personali() {
        let v = serde_json::json!({"Super+B": "firefox", "Super+Q": "-", "Ctrl+Alt+T": "action:terminal", "Super": "x", "Super+Z": "action:boh"});
        let l = scorciatoie(&v);
        assert_eq!(l.len(), 3);
        let b = l.iter().find(|(_, s, _)| *s == Keysym::b).unwrap();
        assert!(b.0.logo && !b.0.shift);
        assert_eq!(b.2, Personale::Comando("firefox".into()));
        assert!(l.iter().any(|(_, s, p)| *s == Keysym::q && *p == Personale::Niente));
        assert!(l.iter().any(|(m, s, p)| m.ctrl && m.alt && *s == Keysym::t && *p == Personale::Azione(crate::input::Azione::Terminale)));
        assert_eq!(minuscolo(Keysym::B), Keysym::b);
        assert_eq!(minuscolo(Keysym::Return), Keysym::Return);
    }

    #[test]
    fn scorrimento_del_touchpad() {
        use ScrollMethod::{Edge, NoScroll, TwoFinger};
        let due = [NoScroll, TwoFinger, Edge];
        assert_eq!(scorrimento(Some("edge"), &due, Some(TwoFinger)), Some(Edge));
        // tornare al default toglie la voce: si torna a due dita
        assert_eq!(scorrimento(None, &due, Some(TwoFinger)), Some(TwoFinger));
        assert_eq!(scorrimento(Some("fingers"), &due, Some(Edge)), Some(TwoFinger));
        // metodo che il touchpad non ha: il suo default, mai niente
        assert_eq!(scorrimento(Some("edge"), &[TwoFinger], Some(TwoFinger)), Some(TwoFinger));
        assert_eq!(scorrimento(None, &due, Some(NoScroll)), Some(NoScroll));
        assert_eq!(scorrimento(None, &due, None), Some(TwoFinger));
        assert_eq!(scorrimento(None, &[], None), None);
    }

    #[test]
    fn input_da_config() {
        let i = Input::da_config(&serde_json::json!({"touchpad_gestures": "false", "mouse_speed": "0.3"}));
        assert!(!i.gesti());
        assert_eq!(i.numero("mouse_speed"), Some(0.3));
        assert!(Input::default().gesti());
    }

    /// Le chiavi che ION legge sono quelle di [input] in corewm.toml.
    #[test]
    fn chiavi_input_della_configurazione() {
        let tabelle = include_str!("../../backend/internal/config/tables.go");
        let sorgente = include_str!("impostazioni_input.rs");
        for p in ["mouse_", "touchpad_"] {
            for k in ["speed", "profile", "natural", "left_handed"] {
                assert!(tabelle.contains(&format!("\"{p}{k}\"")), "{p}{k} manca in tables.go");
            }
        }
        for k in ["{p}speed", "{p}profile", "{p}natural", "{p}left_handed", "touchpad_dwt", "touchpad_off_with_mouse", "touchpad_tap"] {
            assert!(sorgente.contains(k), "{k}");
        }
        assert!(tabelle.contains("\"touchpad_off_with_mouse\""));
    }
}
