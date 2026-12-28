// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Finestre di dialogo: quelle con un genitore (conferme, salvataggi, scelta
// dei file) non entrano mai nel tiling. Con dialogs = "attached" (Default)
// stanno agganciate alla finestra che le ha aperte: in alto al centro, sotto
// la sua barra del titolo, e la seguono quando si sposta, si ridimensiona,
// cambia spazio o si riduce nella barra. Con "free" si aprono al centro.

use crate::layout::Rett;
use crate::state::{CoreWm, Finestra};
use smithay::{
    desktop::Window,
    reexports::{
        wayland_protocols::xdg::shell::server::xdg_toplevel::State,
        wayland_server::{protocol::wl_surface::WlSurface, Resource},
    },
    wayland::{compositor::with_states, shell::xdg::XdgToplevelSurfaceData},
};

/// Barra che le app con decorazioni proprie disegnano nel contenuto (GTK4,
/// Chromium): il dialogo sta sotto anche a quella.
const BARRA_APP: i32 = 44;
/// Dialogo di dialogo di dialogo…: oltre ci si ferma.
const CATENA_MAX: usize = 16;

/// App che mostrano solo dialoghi per conto di altre.
const APP_DI_DIALOGHI: [&str; 9] = [
    "xdg-desktop-portal*",
    "org.freedesktop.impl.portal*",
    "zenity",
    "org.gnome.zenity",
    "kdialog",
    "org.kde.kdialog",
    "yad",
    "*polkit*agent*",
    "org.kde.polkit-kde-authentication-agent-1",
];

pub fn app_di_dialoghi(app: &str) -> bool {
    APP_DI_DIALOGHI.iter().any(|m| crate::state::corrisponde(m, app))
}

/// Il posto di un dialogo agganciato: in alto al centro del genitore, sempre
/// tutto dentro l'area libera del monitor.
pub fn posto(genitore: Rett, area: Rett, g: Rett) -> Rett {
    let (w, h) = (g.w.min(area.w), g.h.min(area.h));
    let x = (genitore.x + (genitore.w - w) / 2).clamp(area.x, area.x + area.w - w);
    let y = genitore.y.clamp(area.y, area.y + area.h - h);
    Rett::new(x, y, w, h)
}

/// Il dialogo è dichiarato modale dal client (xdg-dialog)?
pub fn modale(w: &Window) -> bool {
    w.toplevel()
        .map(|t| {
            with_states(t.wl_surface(), |s| {
                s.data_map.get::<XdgToplevelSurfaceData>().map(|d| d.lock().unwrap().modal).unwrap_or(false)
            })
        })
        .unwrap_or(false)
}

/// Il selettore dei file di Core:WM, aperto dal portale per un'altra app:
/// l'identificativo della finestra che l'ha chiesto (xdg-foreign), vuoto se
/// l'app non l'ha dato.
fn richiesta_del_portale(pid: i32) -> Option<String> {
    let comm = std::fs::read_to_string(format!("/proc/{pid}/comm")).ok()?;
    if !matches!(comm.trim(), "qs" | "quickshell" | ".quickshell-wra") {
        return None;
    }
    let env = std::fs::read(format!("/proc/{pid}/environ")).ok()?;
    let v = env.split(|b| *b == 0).find_map(|r| r.strip_prefix(b"COREWM_SCEGLI_GENITORE="))?;
    Some(String::from_utf8_lossy(v).into_owned())
}

impl CoreWm {
    /// La superficie del genitore di una finestra (dichiarato dal client o,
    /// per il selettore dei file, dal portale).
    pub fn genitore_di(&self, f: &Finestra) -> Option<WlSurface> {
        f.window.toplevel()?.parent().or_else(|| f.genitore.clone()).filter(|s| s.is_alive())
    }

    /// Indice della finestra genitore, se è già sullo schermo.
    pub fn indice_genitore(&self, i: usize) -> Option<usize> {
        let s = self.genitore_di(&self.finestre[i])?;
        (0..self.finestre.len()).find(|&j| {
            j != i && self.finestre[j].verificata && self.finestre[j].window.toplevel().map(|t| t.wl_surface() == &s).unwrap_or(false)
        })
    }

    /// Il dialogo i è agganciato? Indice del genitore.
    pub fn agganciata(&self, i: usize) -> Option<usize> {
        let f = &self.finestre[i];
        if self.dialoghi_liberi || !f.fluttuante || f.staccata || f.massimizzata || f.schermo_intero {
            return None;
        }
        self.indice_genitore(i)
    }

    /// Quanti genitori ha sopra di sé un dialogo agganciato.
    fn profondita(&self, i: usize) -> usize {
        let (mut k, mut n) = (i, 0);
        while let Some(p) = self.agganciata(k) {
            n += 1;
            if n >= CATENA_MAX {
                break;
            }
            k = p;
        }
        n
    }

    /// Gli indici delle finestre, i genitori prima dei loro dialoghi.
    pub fn genitori_prima(&self) -> Vec<usize> {
        let mut v: Vec<(usize, usize)> = (0..self.finestre.len()).map(|i| (self.profondita(i), i)).collect();
        v.sort_unstable();
        v.into_iter().map(|(_, i)| i).collect()
    }

    /// La finestra a cui è agganciato un dialogo (la prima della catena), o
    /// la finestra stessa.
    pub fn radice_dialogo(&self, w: &Window) -> Window {
        let Some(mut i) = self.indice(w) else { return w.clone() };
        for _ in 0..CATENA_MAX {
            let Some(p) = self.agganciata(i) else { break };
            i = p;
        }
        self.finestre[i].window.clone()
    }

    pub fn e_agganciata(&self, w: &Window) -> bool {
        self.indice(w).and_then(|i| self.agganciata(i)).is_some()
    }

    /// Il dialogo modale agganciato alla finestra i (il più recente).
    fn modale_su(&self, i: usize) -> Option<usize> {
        (0..self.finestre.len())
            .filter(|&j| {
                let f = &self.finestre[j];
                f.verificata && (f.genitore.is_some() || modale(&f.window)) && self.agganciata(j) == Some(i)
            })
            .max_by_key(|&j| (self.finestre[j].uso, j))
    }

    pub fn ha_modale(&self, i: usize) -> bool {
        self.modale_su(i).is_some()
    }

    /// Con un dialogo modale aperto la finestra non si usa: il fuoco va a lui.
    pub fn modale_di(&self, w: &Window) -> Window {
        let Some(mut i) = self.indice(w) else { return w.clone() };
        for _ in 0..CATENA_MAX {
            let Some(j) = self.modale_su(i) else { break };
            i = j;
        }
        self.finestre[i].window.clone()
    }

    /// I dialoghi agganciati stanno nello spazio del genitore, e si riducono
    /// con lui.
    pub fn allinea_dialoghi(&mut self) {
        for i in self.genitori_prima() {
            if let Some(p) = self.agganciata(i) {
                let (spazio, minimizzata) = (self.finestre[p].spazio, self.finestre[p].minimizzata);
                self.finestre[i].spazio = spazio;
                self.finestre[i].minimizzata = minimizzata;
            }
        }
    }

    /// Il punto a cui si aggancia un dialogo: il contenuto del genitore,
    /// sotto la barra che si disegna da sé.
    pub fn attacco(&self, p: usize) -> Rett {
        let f = &self.finestre[p];
        let c = f.corpo();
        let giu = if f.csd && !f.schermo_intero { BARRA_APP.min(c.h / 2) } else { 0 };
        Rett::new(c.x, c.y + giu, c.w, c.h - giu)
    }

    /// Prima della prima configurazione: un dialogo non prende una tessera
    /// neanche per un momento, e sceglie da sé la sua misura.
    pub fn prepara_dialogo(&mut self, w: &Window) {
        let Some(i) = self.indice(w) else { return };
        if self.finestre[i].verificata {
            return;
        }
        if self.finestre[i].genitore.is_none() {
            if let Some(manico) = self.pid_di(w).and_then(richiesta_del_portale) {
                // senza identificativo (app X11 o che non lo danno) la
                // richiesta viene dalla finestra in uso
                let attiva = || self.attiva().filter(|a| a != w).and_then(|a| a.toplevel().map(|t| t.wl_surface().clone()));
                let s = match manico.as_str() {
                    "" => attiva(),
                    m => self.xdg_foreign_state.exported_surface(m).or_else(attiva),
                };
                self.finestre[i].genitore = s;
            }
        }
        if self.genitore_di(&self.finestre[i]).is_some() || modale(w) {
            self.finestre[i].fluttuante = true;
            self.disponi();
            // disponi non passa dalle finestre fuori scena (genitore ridotto
            // o in un altro spazio): resterebbe la misura della tessera
            if let Some(t) = w.toplevel() {
                t.with_pending_state(|s| {
                    s.size = None;
                    for st in [State::TiledLeft, State::TiledRight, State::TiledTop, State::TiledBottom] {
                        s.states.unset(st);
                    }
                });
            }
        }
    }

    /// Una finestra già in tessera che si dichiara dialogo: esce dal tiling
    /// e riprende la sua misura (geo_fluttuante arriva con misura_dialogo).
    pub fn rendi_dialogo(&mut self, w: &Window) {
        let Some(f) = self.finestra_mut(w) else { return };
        if !f.verificata || f.scelta || f.schermo_intero || f.massimizzata {
            return;
        }
        if !f.fluttuante {
            f.fluttuante = true;
            f.geo_fluttuante = None;
        }
        self.disponi();
        self.dai_fuoco(Some(w.clone()));
    }

    /// La misura scelta dal client dopo rendi_dialogo.
    pub fn misura_dialogo(&mut self, w: &Window) {
        let Some(f) = self.finestra(w) else { return };
        if !f.verificata || !f.fluttuante || f.geo_fluttuante.is_some() {
            return;
        }
        let libera = w.toplevel().map(|t| t.current_state().size.map(|s| s.w <= 0 || s.h <= 0).unwrap_or(true)).unwrap_or(false);
        let g = w.geometry().size;
        if !libera || g.w <= 0 || g.h <= 0 {
            return;
        }
        let area = self.area_finestra(w);
        if let Some(f) = self.finestra_mut(w) {
            let (cw, ch) = f.cornice();
            let r = Rett::new(0, 0, (g.w + cw).clamp(120, area.w.max(120)), (g.h + ch).clamp(80, area.h.max(80)));
            f.geo_fluttuante = Some(r.centrato_in(&area));
        }
        self.disponi();
    }

    /// Un dialogo non sta mai dietro alla sua finestra: subito sopra di lei,
    /// senza coprire le altre che le stanno davanti.
    pub fn ordina_dialoghi(&mut self) {
        let coppie: Vec<(Window, Window)> = self
            .genitori_prima()
            .into_iter()
            .filter(|&i| self.finestre[i].fluttuante)
            .filter_map(|i| self.indice_genitore(i).map(|p| (self.finestre[i].window.clone(), self.finestre[p].window.clone())))
            .collect();
        if coppie.is_empty() {
            return;
        }
        let mut ordine: Vec<Window> = self.space.elements().cloned().collect();
        let mut cambiato = false;
        for (d, p) in &coppie {
            let (Some(i), Some(j)) = (ordine.iter().position(|w| w == d), ordine.iter().position(|w| w == p)) else { continue };
            if i < j {
                let x = ordine.remove(i);
                ordine.insert(j, x);
                cambiato = true;
            }
        }
        if cambiato {
            for w in &ordine {
                self.space.raise_element(w, false);
            }
        }
    }
}

#[cfg(test)]
mod test {
    use super::*;

    const AREA: Rett = Rett::new(0, 40, 1920, 1040);

    #[test]
    fn dialogo_sotto_la_barra_del_genitore() {
        let p = Rett::new(100, 200, 1000, 700);
        assert_eq!(posto(p, AREA, Rett::new(7, 7, 400, 200)), Rett::new(400, 200, 400, 200));
    }

    #[test]
    fn dialogo_sempre_dentro_il_monitor() {
        // più largo del genitore, che sta al bordo
        assert_eq!(posto(Rett::new(0, 40, 300, 900), AREA, Rett::new(0, 0, 600, 200)).x, 0);
        assert_eq!(posto(Rett::new(1700, 40, 220, 900), AREA, Rett::new(0, 0, 600, 200)).x, 1320);
        // genitore basso in fondo: il dialogo sale
        assert_eq!(posto(Rett::new(500, 980, 600, 90), AREA, Rett::new(0, 0, 400, 300)).y, 780);
        // più grande del monitor: ci sta tutto
        assert_eq!(posto(Rett::new(500, 100, 600, 500), AREA, Rett::new(0, 0, 4000, 3000)), AREA);
    }

    #[test]
    fn app_solo_dialoghi() {
        assert!(app_di_dialoghi("xdg-desktop-portal-gtk"));
        assert!(app_di_dialoghi("zenity"));
        assert!(app_di_dialoghi("polkit-gnome-authentication-agent-1"));
        assert!(!app_di_dialoghi("firefox"));
        assert!(!app_di_dialoghi(""));
    }
}
