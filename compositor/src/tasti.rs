// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Tasto dell'anello: stesso formato di corewmctl ("Super", "Super+Space",
// "Menu", "Ctrl+Alt+H"…). Un modificatore da solo scatta quando viene
// premuto e rilasciato senza altri tasti in mezzo.

use smithay::input::keyboard::{xkb, Keysym, ModifiersState};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub struct Mods {
    pub logo: bool,
    pub ctrl: bool,
    pub alt: bool,
    pub shift: bool,
}

impl Mods {
    pub fn da(m: &ModifiersState) -> Mods {
        Mods { logo: m.logo, ctrl: m.ctrl, alt: m.alt, shift: m.shift }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Modificatore {
    Super,
    Ctrl,
    Alt,
    Shift,
}

impl Modificatore {
    pub fn tasti(self) -> [Keysym; 2] {
        match self {
            Modificatore::Super => [Keysym::Super_L, Keysym::Super_R],
            Modificatore::Ctrl => [Keysym::Control_L, Keysym::Control_R],
            Modificatore::Alt => [Keysym::Alt_L, Keysym::Alt_R],
            Modificatore::Shift => [Keysym::Shift_L, Keysym::Shift_R],
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Combinazione {
    /// Un modificatore premuto e rilasciato da solo.
    Solo(Modificatore),
    /// Modificatori esatti più un tasto.
    Tasto(Mods, Keysym),
}

pub fn analizza(s: &str) -> Option<Combinazione> {
    let parti: Vec<&str> = s.split('+').map(|p| p.trim()).collect();
    if parti.iter().any(|p| p.is_empty()) {
        return None;
    }
    let mut mods = Mods::default();
    let mut solo = None;
    let mut tasto = None;
    let n = parti.len();
    for (i, p) in parti.iter().enumerate() {
        let m = match p.to_lowercase().as_str() {
            "super" | "logo" | "win" | "mod4" | "meta" => Some(Modificatore::Super),
            "ctrl" | "control" | "ctl" => Some(Modificatore::Ctrl),
            "alt" | "mod1" => Some(Modificatore::Alt),
            "shift" => Some(Modificatore::Shift),
            _ => None,
        };
        match m {
            Some(m) => {
                let campo = match m {
                    Modificatore::Super => &mut mods.logo,
                    Modificatore::Ctrl => &mut mods.ctrl,
                    Modificatore::Alt => &mut mods.alt,
                    Modificatore::Shift => &mut mods.shift,
                };
                if *campo {
                    return None;
                }
                *campo = true;
                solo = Some(m);
            }
            None if i == n - 1 => {
                let nome = match p.to_lowercase().as_str() {
                    "space" | "workspace" => "space".to_string(),
                    "enter" => "Return".to_string(),
                    "esc" => "Escape".to_string(),
                    "stamp" => "Print".to_string(),
                    _ => p.to_string(),
                };
                let mut k = xkb::keysym_from_name(&nome, xkb::KEYSYM_CASE_INSENSITIVE);
                if k.raw() == 0 {
                    return None;
                }
                // le lettere si confrontano minuscole
                if let Some(c) = k.key_char() {
                    if c.is_ascii_uppercase() {
                        k = Keysym::from_char(c.to_ascii_lowercase());
                    }
                }
                tasto = Some(k);
            }
            None => return None,
        }
    }
    let quanti = [mods.logo, mods.ctrl, mods.alt, mods.shift].iter().filter(|b| **b).count();
    match tasto {
        Some(k) => Some(Combinazione::Tasto(mods, k)),
        None if quanti == 1 => Some(Combinazione::Solo(solo.unwrap())),
        None => None,
    }
}

/// Stato del riconoscimento di un modificatore premuto da solo.
#[derive(Default, Debug)]
pub struct Rilevatore {
    armato: bool,
}

impl Rilevatore {
    /// Da chiamare per ogni tasto. Restituisce true quando la combinazione scatta.
    pub fn tasto(&mut self, c: &Combinazione, sym: Keysym, premuto: bool, mods: Mods) -> bool {
        match c {
            Combinazione::Solo(m) => {
                let suo = m.tasti().contains(&sym);
                if premuto {
                    // armato solo se è l'unico modificatore attivo
                    let altri = match m {
                        Modificatore::Super => mods.ctrl || mods.alt || mods.shift,
                        Modificatore::Ctrl => mods.logo || mods.alt || mods.shift,
                        Modificatore::Alt => mods.logo || mods.ctrl || mods.shift,
                        Modificatore::Shift => mods.logo || mods.ctrl || mods.alt,
                    };
                    self.armato = suo && !altri;
                    false
                } else {
                    let scatta = suo && self.armato;
                    self.armato = false;
                    scatta
                }
            }
            Combinazione::Tasto(m, k) => {
                if premuto {
                    self.armato = false;
                }
                premuto && *m == mods && minuscola(sym) == *k
            }
        }
    }

    /// Un clic o un altro evento annulla il tasto premuto da solo.
    pub fn annulla(&mut self) {
        self.armato = false;
    }
}

/// Ctrl più il modificatore principale premuti e rilasciati da soli (senza
/// altri tasti né clic nel mezzo): scatta al rilascio del primo dei due.
#[derive(Default)]
pub struct Accordo {
    armato: bool,
}

impl Accordo {
    pub fn tasto(&mut self, principale: Modificatore, sym: Keysym, premuto: bool, mods: Mods) -> bool {
        let suo = Modificatore::Ctrl.tasti().contains(&sym) || principale.tasti().contains(&sym);
        if premuto {
            let p = match principale {
                Modificatore::Super => mods.logo,
                Modificatore::Alt => mods.alt,
                Modificatore::Ctrl => false,
                Modificatore::Shift => mods.shift,
            };
            let altri = match principale {
                Modificatore::Super => mods.alt || mods.shift,
                Modificatore::Alt => mods.logo || mods.shift,
                _ => true,
            };
            // un tasto qualsiasi che non sia dei due disarma
            self.armato = suo && p && mods.ctrl && !altri;
            false
        } else {
            let scatta = suo && self.armato;
            self.armato = false;
            scatta
        }
    }

    pub fn annulla(&mut self) {
        self.armato = false;
    }
}

fn minuscola(k: Keysym) -> Keysym {
    match k.key_char() {
        Some(c) if c.is_ascii_uppercase() => Keysym::from_char(c.to_ascii_lowercase()),
        _ => k,
    }
}

/// Annidati, Super è del compositore ospite: si usa il modificatore scelto.
pub fn adatta_annidato(c: Combinazione, al_posto: Modificatore) -> Combinazione {
    match c {
        Combinazione::Solo(Modificatore::Super) => Combinazione::Solo(al_posto),
        Combinazione::Tasto(mut m, k) if m.logo => {
            m.logo = false;
            match al_posto {
                Modificatore::Alt => m.alt = true,
                Modificatore::Ctrl => m.ctrl = true,
                Modificatore::Shift => m.shift = true,
                Modificatore::Super => m.logo = true,
            }
            Combinazione::Tasto(m, k)
        }
        altro => altro,
    }
}

#[cfg(test)]
mod test {
    use super::*;

    fn m(logo: bool, ctrl: bool, alt: bool, shift: bool) -> Mods {
        Mods { logo, ctrl, alt, shift }
    }

    #[test]
    fn analisi() {
        assert_eq!(analizza("Super"), Some(Combinazione::Solo(Modificatore::Super)));
        assert_eq!(analizza("Super+Space"), Some(Combinazione::Tasto(m(true, false, false, false), Keysym::space)));
        assert_eq!(analizza("Ctrl+Alt+H"), Some(Combinazione::Tasto(m(false, true, true, false), Keysym::h)));
        assert_eq!(analizza("Menu"), Some(Combinazione::Tasto(Mods::default(), Keysym::Menu)));
        assert_eq!(analizza("F12"), Some(Combinazione::Tasto(Mods::default(), Keysym::F12)));
        assert_eq!(analizza("Super+Super"), None);
        assert_eq!(analizza("Super+Alt"), None);
        assert_eq!(analizza("Super+nonesiste"), None);
        assert_eq!(analizza(""), None);
    }

    #[test]
    fn super_da_solo() {
        let c = analizza("Super").unwrap();
        let mut r = Rilevatore::default();
        // Super premuto e rilasciato: scatta
        assert!(!r.tasto(&c, Keysym::Super_L, true, Mods::default()));
        assert!(r.tasto(&c, Keysym::Super_L, false, m(true, false, false, false)));
        // Super+Q: non scatta al rilascio di Super
        r.tasto(&c, Keysym::Super_L, true, Mods::default());
        r.tasto(&c, Keysym::q, true, m(true, false, false, false));
        r.tasto(&c, Keysym::q, false, m(true, false, false, false));
        assert!(!r.tasto(&c, Keysym::Super_L, false, m(true, false, false, false)));
        // Super con un clic in mezzo: non scatta
        r.tasto(&c, Keysym::Super_L, true, Mods::default());
        r.annulla();
        assert!(!r.tasto(&c, Keysym::Super_L, false, m(true, false, false, false)));
        // Ctrl tenuto e poi Super: non è Super da solo
        assert!(!r.tasto(&c, Keysym::Super_L, true, m(false, true, false, false)));
        assert!(!r.tasto(&c, Keysym::Super_L, false, m(true, true, false, false)));
    }

    #[test]
    fn combinazione() {
        let c = analizza("Super+Space").unwrap();
        let mut r = Rilevatore::default();
        assert!(r.tasto(&c, Keysym::space, true, m(true, false, false, false)));
        assert!(!r.tasto(&c, Keysym::space, true, m(true, false, false, true)));
        assert!(!r.tasto(&c, Keysym::space, false, m(true, false, false, false)));
    }

    #[test]
    fn annidato() {
        assert_eq!(adatta_annidato(analizza("Super").unwrap(), Modificatore::Alt), Combinazione::Solo(Modificatore::Alt));
        assert_eq!(
            adatta_annidato(analizza("Super+Space").unwrap(), Modificatore::Alt),
            Combinazione::Tasto(m(false, false, true, false), Keysym::space)
        );
    }

    #[test]
    fn accordo_ctrl_super() {
        let m = |logo, ctrl, shift| Mods { logo, ctrl, alt: false, shift };
        let mut a = Accordo::default();
        assert!(!a.tasto(Modificatore::Super, Keysym::Super_L, true, m(true, false, false)));
        assert!(!a.tasto(Modificatore::Super, Keysym::Control_L, true, m(true, true, false)));
        assert!(a.tasto(Modificatore::Super, Keysym::Control_L, false, m(true, false, false)));
        // con un tasto nel mezzo non scatta
        a.tasto(Modificatore::Super, Keysym::Control_L, true, m(false, true, false));
        a.tasto(Modificatore::Super, Keysym::Super_L, true, m(true, true, false));
        a.tasto(Modificatore::Super, Keysym::t, true, m(true, true, false));
        assert!(!a.tasto(Modificatore::Super, Keysym::Super_L, false, m(false, true, false)));
        // con Shift neanche
        a.tasto(Modificatore::Super, Keysym::Super_L, true, m(true, true, true));
        assert!(!a.tasto(Modificatore::Super, Keysym::Super_L, false, m(false, true, true)));
        // annullato da un clic
        a.tasto(Modificatore::Super, Keysym::Super_L, true, m(true, true, false));
        a.annulla();
        assert!(!a.tasto(Modificatore::Super, Keysym::Super_L, false, m(false, true, false)));
    }
}
