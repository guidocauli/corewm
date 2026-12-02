// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Scala dei monitor (DPI). Per ogni monitor, in ordine: la scala ricordata
// in monitor.toml (wlr-randr, wdisplays…), quella di corewm.toml
// (scala = 1.5), oppure quella calcolata dai millimetri dichiarati
// dall'EDID; senza EDID valido (VM, proiettori) si stima dalla risoluzione.
// La scala arriva ai client con wp_fractional_scale (Qt, GTK4, foot…) e
// con la scala intera preferita di wl_surface per gli altri.

use smithay::{
    desktop::{layer_map_for_output, PopupManager},
    output::{Output, Scale},
    reexports::wayland_server::protocol::wl_surface::WlSurface,
    wayland::{
        compositor::{send_surface_state, with_surface_tree_downward, TraversalAction},
        fractional_scale::with_fractional_scale,
    },
};

use crate::state::CoreWm;

/// Passo delle scale proposte: 0,25 (1, 1,25, 1,5, 1,75, 2…).
const PASSO: f64 = 0.25;

/// Scala dalla densità dei pixel: 96 DPI = 1.
pub fn automatica(px: (i32, i32), mm: (i32, i32)) -> f64 {
    let (pw, ph) = (px.0.max(px.1), px.0.min(px.1));
    let (mw, mh) = (mm.0.max(mm.1), mm.0.min(mm.1));
    // EDID credibile: almeno 10 cm, proporzioni simili a quelle dei pixel
    // (molti EDID scrivono solo il rapporto, es. 16×9 o 160×90)
    let credibile = mw >= 100 && mh >= 60 && {
        let r_px = pw as f64 / ph.max(1) as f64;
        let r_mm = mw as f64 / mh.max(1) as f64;
        (r_px - r_mm).abs() / r_px < 0.15
    } && !(mw == 160 && mh == 90)
        && !(mw == 160 && mh == 100);
    let s = if credibile {
        let dpi = pw as f64 * 25.4 / mw as f64;
        // un televisore visto da lontano: mai sotto 1
        dpi / 96.0
    } else if pw >= 5120 {
        2.5
    } else if pw >= 3840 {
        2.0
    } else if pw >= 3200 {
        1.75
    } else if pw >= 2560 {
        1.25
    } else {
        1.0
    };
    arrotonda(s)
}

pub fn arrotonda(s: f64) -> f64 {
    ((s / PASSO).round() * PASSO).clamp(1.0, 4.0)
}

/// Valore di corewm.toml: "auto" (o assente) = None, altrimenti un numero.
pub fn da_config(v: &serde_json::Value) -> Option<f64> {
    let n = match v {
        serde_json::Value::Number(n) => n.as_f64(),
        serde_json::Value::String(t) => t.trim().trim_end_matches('%').replace(',', ".").parse::<f64>().ok().map(|x| if x > 10.0 { x / 100.0 } else { x }),
        _ => None,
    }?;
    (0.5..=4.0).contains(&n).then_some((n * 100.0).round() / 100.0)
}

impl CoreWm {
    /// La scala che spetta al monitor.
    pub fn scala_per(&self, o: &Output) -> f64 {
        if let Some(s) = crate::uscite::ricordata(&o.name()).and_then(|r| r.scala) {
            return s;
        }
        self.scala_generale(o)
    }

    /// La scala generale (corewm.toml, o automatica dai DPI), senza quella
    /// scelta per il singolo monitor.
    pub fn scala_generale(&self, o: &Output) -> f64 {
        if let Some(s) = self.scala_config {
            return s;
        }
        let px = o.current_mode().map(|m| (m.size.w, m.size.h)).unwrap_or((0, 0));
        let mm = o.physical_properties().size;
        automatica(px, (mm.w, mm.h))
    }

    /// Ricalcola la scala di tutti i monitor (dopo un cambio di corewm.toml o di modo).
    pub fn applica_scale(&mut self) {
        let mut cambiato = false;
        for o in self.space.outputs().cloned().collect::<Vec<_>>() {
            let s = self.scala_per(&o);
            if (o.current_scale().fractional_scale() - s).abs() > 0.001 {
                tracing::info!("monitor {}: scala {s}", o.name());
                o.change_current_state(None, None, Some(Scale::Fractional(s)), None);
                layer_map_for_output(&o).arrange();
                cambiato = true;
            }
        }
        if cambiato {
            for f in &mut self.finestre {
                f.deco = None;
            }
            self.cursore_buf = None;
            self.nodi.clear();
            // con la scala cambia la misura logica dei monitor: niente buchi
            // né sovrapposizioni tra quelli vicini (ripara_uscite dispone)
            self.ripara_uscite();
        }
        self.aggiorna_scala_superfici();
    }

    /// Dice a ogni superficie la scala del suo monitor (si manda solo se cambia).
    pub fn aggiorna_scala_superfici(&self) {
        let primo = self.uscita();
        for f in &self.finestre {
            let o = self
                .space
                .outputs_for_element(&f.window)
                .into_iter()
                .next()
                .or_else(|| self.uscita_di_spazio(f.spazio))
                .or_else(|| primo.clone());
            let (Some(o), Some(t)) = (o, f.window.toplevel()) else { continue };
            imposta_albero(t.wl_surface(), &o);
            for (p, _) in PopupManager::popups_for_surface(t.wl_surface()) {
                imposta_albero(p.wl_surface(), &o);
            }
        }
        for o in self.space.outputs() {
            let mappa = layer_map_for_output(o);
            for l in mappa.layers() {
                imposta_albero(l.wl_surface(), o);
                for (p, _) in PopupManager::popups_for_surface(l.wl_surface()) {
                    imposta_albero(p.wl_surface(), o);
                }
            }
        }
        if let Some(b) = &self.blocco {
            for (n, l) in b {
                if let Some(o) = self.space.outputs().find(|o| &o.name() == n) {
                    imposta_albero(l.wl_surface(), o);
                }
            }
        }
    }
}

/// Scala frazionaria e scala intera preferita per la superficie e le sue figlie.
pub fn imposta_albero(s: &WlSurface, o: &Output) {
    let scala = o.current_scale();
    let (f, i, t) = (scala.fractional_scale(), scala.integer_scale(), o.current_transform());
    with_surface_tree_downward(
        s,
        (),
        |_, _, _| TraversalAction::DoChildren(()),
        |sup, dati, _| {
            with_fractional_scale(dati, |fs| fs.set_preferred_scale(f));
            send_surface_state(sup, dati, i, t);
        },
        |_, _, _| true,
    );
}

#[cfg(test)]
mod test {
    use super::*;

    #[test]
    fn scale_dai_millimetri() {
        // 27" 2560×1440 (597×336 mm): 109 DPI → 1,25
        assert_eq!(automatica((2560, 1440), (597, 336)), 1.25);
        // 24" 1920×1080: 1
        assert_eq!(automatica((1920, 1080), (531, 299)), 1.0);
        // 27" 4K: 163 DPI → 1,75
        assert_eq!(automatica((3840, 2160), (597, 336)), 1.75);
        // televisore 55" 4K: 1
        assert_eq!(automatica((3840, 2160), (1210, 680)), 1.0);
    }

    #[test]
    fn scale_senza_edid() {
        // VM (bochs: 0 mm) o EDID con il solo rapporto
        assert_eq!(automatica((2560, 1440), (0, 0)), 1.25);
        assert_eq!(automatica((2560, 1440), (160, 90)), 1.25);
        assert_eq!(automatica((3840, 2160), (0, 0)), 2.0);
        assert_eq!(automatica((1920, 1080), (0, 0)), 1.0);
        assert_eq!(automatica((1024, 768), (0, 0)), 1.0);
    }

    #[test]
    fn valori_di_config() {
        use serde_json::json;
        assert_eq!(da_config(&json!(1.5)), Some(1.5));
        assert_eq!(da_config(&json!("1,25")), Some(1.25));
        assert_eq!(da_config(&json!("150%")), Some(1.5));
        assert_eq!(da_config(&json!("auto")), None);
        assert_eq!(da_config(&json!(9)), None);
    }
}
