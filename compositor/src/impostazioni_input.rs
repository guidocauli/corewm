// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Tastiera, mouse e touchpad da [input] di corewm.toml (Impostazioni →
// Tastiera e mouse): mappa xkb e ripetizione, velocità e accelerazione,
// mancini, scorrimento naturale, tocco, clic, gesture. Le scorciatoie
// personali di [scorciatoie] stanno qui accanto.

use smithay::input::keyboard::{Keysym, XkbConfig};
use smithay::reexports::input::{AccelProfile, ClickMethod, Device, DeviceCapability, ScrollMethod};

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
        self.vero("touchpad_gesti").unwrap_or(true)
    }
    /// La parte della tastiera (mappa e ripetizione).
    fn tastiera(&self) -> Vec<Option<&str>> {
        ["tastiera_layout", "tastiera_variante", "tastiera_opzioni", "tastiera_modello", "tastiera_ritardo", "tastiera_velocita"]
            .iter()
            .map(|k| self.testo(k))
            .collect()
    }
}

fn è_touchpad(d: &Device) -> bool {
    d.has_capability(DeviceCapability::Pointer) && d.config_tap_finger_count() > 0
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
        let _ = d.config_tap_set_enabled(imp.vero("touchpad_tocco").unwrap_or(true));
        let _ = d.config_dwt_set_enabled(imp.vero("touchpad_dwt").unwrap_or(true));
        if let Some(t) = imp.vero("touchpad_trascina") {
            let _ = d.config_tap_set_drag_enabled(t);
        }
        match imp.testo("touchpad_clic") {
            Some("dita") => {
                let _ = d.config_click_set_method(ClickMethod::Clickfinger);
            }
            Some("aree") => {
                let _ = d.config_click_set_method(ClickMethod::ButtonAreas);
            }
            _ => {}
        }
        match imp.testo("touchpad_scorrimento") {
            Some("bordo") => {
                let _ = d.config_scroll_set_method(ScrollMethod::Edge);
            }
            Some("dita") => {
                let _ = d.config_scroll_set_method(ScrollMethod::TwoFinger);
            }
            _ => {}
        }
    }
    if d.config_accel_is_available() {
        let v = imp.numero(&format!("{p}velocita")).unwrap_or(0.0).clamp(-1.0, 1.0);
        let _ = d.config_accel_set_speed(v);
        match imp.testo(&format!("{p}profilo")) {
            Some("piatto") => {
                let _ = d.config_accel_set_profile(AccelProfile::Flat);
            }
            Some("adattivo") => {
                let _ = d.config_accel_set_profile(AccelProfile::Adaptive);
            }
            _ => {}
        }
    }
    if d.config_scroll_has_natural_scroll() {
        let _ = d.config_scroll_set_natural_scroll_enabled(imp.vero(&format!("{p}naturale")).unwrap_or(false));
    }
    if d.config_left_handed_is_available() {
        let _ = d.config_left_handed_set(imp.vero(&format!("{p}mancino")).unwrap_or(false));
    }
}

/// Che cosa fa una scorciatoia personale.
#[derive(Clone, Debug, PartialEq)]
pub enum Personale {
    /// Toglie la scorciatoia di serie: il tasto arriva all'app.
    Niente,
    /// Un'azione di ION ("azione:NOME").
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
        } else if let Some(a) = valore.strip_prefix("azione:") {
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
        let layout = self.input.testo("tastiera_layout").map(String::from).unwrap_or_else(|| var("XKB_DEFAULT_LAYOUT", "it"));
        let variante = self.input.testo("tastiera_variante").map(String::from).unwrap_or_else(|| var("XKB_DEFAULT_VARIANT", ""));
        let opzioni = self.input.testo("tastiera_opzioni").map(String::from).unwrap_or_else(|| var("XKB_DEFAULT_OPTIONS", ""));
        let modello = self.input.testo("tastiera_modello").map(String::from).unwrap_or_else(|| var("XKB_DEFAULT_MODEL", ""));
        let ritardo = self.input.numero("tastiera_ritardo").map(|n| n as i32).unwrap_or(300).clamp(100, 1000);
        let velocita = self.input.numero("tastiera_velocita").map(|n| n as i32).unwrap_or(30).clamp(5, 100);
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
    }
}

#[cfg(test)]
mod test {
    use super::*;

    #[test]
    fn scorciatoie_personali() {
        let v = serde_json::json!({"Super+B": "firefox", "Super+Q": "-", "Ctrl+Alt+T": "azione:terminale", "Super": "x", "Super+Z": "azione:boh"});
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
    fn input_da_config() {
        let i = Input::da_config(&serde_json::json!({"touchpad_gesti": "false", "mouse_velocita": "0.3"}));
        assert!(!i.gesti());
        assert_eq!(i.numero("mouse_velocita"), Some(0.3));
        assert!(Input::default().gesti());
    }
}
