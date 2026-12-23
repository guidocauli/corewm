// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// App X11 con xwayland-satellite: un programma a parte che avvia Xwayland e
// porta le finestre X11 in ION come finestre Wayland normali (con la barra Next).
// ION sceglie un display libero, imposta DISPLAY e lo riavvia se cade.

use std::{
    fs::File,
    path::{Path, PathBuf},
    process::{Child, Command},
    time::{Duration, Instant},
};

use smithay::reexports::calloop::{
    timer::{TimeoutAction, Timer},
    LoopHandle,
};
use smithay::reexports::rustix::{
    fs::{flock, FlockOperation},
    io::Errno,
};

use crate::{state::CoreWm, Dati};

const PROGRAMMA: &str = "xwayland-satellite";

/// Primo numero di display X senza socket né file di lock, prenotato per questo
/// ION finché il file restituito resta aperto. Con più sessioni dello stesso
/// utente due ION potrebbero scegliere lo stesso numero (avvii vicini, o
/// Xwayland caduto e non ancora ripartito): le app X11 dell'uno finirebbero
/// sullo schermo dell'altro.
pub fn display_libero(cartella: &Path) -> Option<(u32, Option<File>)> {
    let _ = std::fs::create_dir_all(cartella);
    (0..64).find_map(|n| {
        let prenotato = match File::create(cartella.join(format!("x{n}.lock"))) {
            Ok(f) => match flock(&f, FlockOperation::NonBlockingLockExclusive) {
                Ok(()) => Some(f),
                Err(Errno::WOULDBLOCK) => return None, // di un altro ION
                Err(_) => None,
            },
            Err(_) => None, // senza cartella: come prima, senza prenotazione
        };
        let occupato = Path::new(&format!("/tmp/.X11-unix/X{n}")).exists() || Path::new(&format!("/tmp/.X{n}-lock")).exists();
        (!occupato).then_some((n, prenotato))
    })
}

fn cartella_prenotazioni() -> PathBuf {
    std::env::var_os("XDG_RUNTIME_DIR").map(PathBuf::from).unwrap_or_else(std::env::temp_dir).join("corewm")
}

fn trovato() -> bool {
    std::env::var_os("PATH")
        .map(|p| std::env::split_paths(&p).any(|d| d.join(PROGRAMMA).is_file()))
        .unwrap_or(false)
}

struct Satellite {
    display: String,
    figlio: Option<Child>,
    avvii: Vec<Instant>,
    /// Il numero del display resta di questo ION anche mentre Xwayland riparte.
    _prenotato: Option<File>,
}

impl Satellite {
    fn avvia(&mut self, st: &CoreWm) {
        let ora = Instant::now();
        self.avvii.retain(|t| ora.duration_since(*t) < Duration::from_secs(60));
        if self.avvii.len() >= 5 {
            if self.figlio.is_none() {
                tracing::error!("{PROGRAMMA} continua a cadere: le app X11 non sono disponibili");
            }
            return;
        }
        self.avvii.push(ora);
        self.figlio = Command::new(PROGRAMMA)
            .arg(&self.display)
            .env("WAYLAND_DISPLAY", &st.socket_name)
            .env_remove("DISPLAY")
            .spawn()
            .map_err(|e| tracing::warn!("{PROGRAMMA} non avviato: {e}"))
            .ok();
    }
}

/// Avvia xwayland-satellite e imposta DISPLAY; restituisce il display usato.
pub fn avvia(ciclo: &LoopHandle<'static, Dati>, st: &mut CoreWm) -> Option<String> {
    if std::env::var("COREWM_XWAYLAND").map(|v| v == "0").unwrap_or(false) {
        tracing::info!("XWayland disattivato (COREWM_XWAYLAND=0)");
        return None;
    }
    if !trovato() {
        tracing::warn!("{PROGRAMMA} non trovato: le app X11 non partiranno (installa il pacchetto {PROGRAMMA})");
        return None;
    }
    let (n, prenotato) = display_libero(&cartella_prenotazioni())?;
    let nome_display = format!(":{n}");
    tracing::info!("XWayland: {} su DISPLAY={}", PROGRAMMA, nome_display);
    std::env::set_var("DISPLAY", &nome_display);

    let mut s = Satellite { display: nome_display.clone(), figlio: None, avvii: Vec::new(), _prenotato: prenotato };
    s.avvia(st);
    let mut s = Some(s);
    let _ = ciclo.insert_source(Timer::from_duration(Duration::from_secs(2)), move |_, _, st| {
        if let Some(s) = s.as_mut() {
            let caduto = match s.figlio.as_mut().map(|f| f.try_wait()) {
                Some(Ok(Some(esito))) => {
                    tracing::warn!("{PROGRAMMA} è terminato ({esito}): lo riavvio");
                    true
                }
                None => true,
                _ => false,
            };
            if caduto {
                s.figlio = None;
                s.avvia(st);
            }
        }
        TimeoutAction::ToDuration(Duration::from_secs(2))
    });
    Some(nome_display)
}

#[cfg(test)]
mod test {
    #[test]
    fn display_libero_prenotato() {
        let d = std::env::temp_dir().join(format!("corewm-x-{}", std::process::id()));
        let (a, primo) = super::display_libero(&d).expect("almeno un display libero");
        assert!(!std::path::Path::new(&format!("/tmp/.X11-unix/X{a}")).exists());
        // un secondo ION, prima che Xwayland del primo parta, ne prende un altro
        let (b, _secondo) = super::display_libero(&d).expect("un altro display");
        assert_ne!(a, b);
        // chiuso il primo, il numero torna libero
        drop(primo);
        assert_eq!(super::display_libero(&d).map(|x| x.0), Some(a));
        let _ = std::fs::remove_dir_all(&d);
    }
}
