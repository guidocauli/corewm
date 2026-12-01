// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// App X11 con xwayland-satellite: un programma a parte che avvia Xwayland e
// porta le finestre X11 in ION come finestre Wayland normali (con la barra Next).
// ION sceglie un display libero, imposta DISPLAY e lo riavvia se cade.

use std::{
    path::Path,
    process::{Child, Command},
    time::{Duration, Instant},
};

use smithay::reexports::calloop::{
    timer::{TimeoutAction, Timer},
    LoopHandle,
};

use crate::{state::CoreWm, Dati};

const PROGRAMMA: &str = "xwayland-satellite";

/// Primo numero di display X senza socket né file di lock.
pub fn display_libero() -> Option<u32> {
    (0..64).find(|n| {
        !Path::new(&format!("/tmp/.X11-unix/X{n}")).exists() && !Path::new(&format!("/tmp/.X{n}-lock")).exists()
    })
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
    let n = display_libero()?;
    let nome_display = format!(":{n}");
    tracing::info!("XWayland: {} su DISPLAY={}", PROGRAMMA, nome_display);
    std::env::set_var("DISPLAY", &nome_display);

    let mut s = Satellite { display: nome_display.clone(), figlio: None, avvii: Vec::new() };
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
    fn display_libero_esiste() {
        let n = super::display_libero().expect("almeno un display libero");
        assert!(!std::path::Path::new(&format!("/tmp/.X11-unix/X{n}")).exists());
    }
}
