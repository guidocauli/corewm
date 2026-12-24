// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Modalità sessione (--sessione): ambiente per D-Bus e systemd, avvio
// automatico dell'utente, shell Quickshell sorvegliata e riavviata se cade.

use std::{
    process::{Child, Command},
    time::{Duration, Instant},
};

use smithay::reexports::calloop::{
    timer::{TimeoutAction, Timer},
    LoopHandle,
};

use crate::{state::CoreWm, Dati};

/// Variabili che portali e servizi D-Bus devono conoscere.
const AMBIENTE: &[&str] = &["WAYLAND_DISPLAY", "DISPLAY", "XDG_CURRENT_DESKTOP", "XDG_SESSION_TYPE", "XDG_SESSION_DESKTOP", "SSH_AUTH_SOCK"];

pub struct Shell {
    comando: String,
    figlio: Option<Child>,
    avvii: Vec<Instant>,
    /// Già detto che non la si riavvia più (il messaggio una volta sola).
    arresa: bool,
}

impl Shell {
    fn avvia(&mut self, st: &CoreWm) {
        // al massimo 5 riavvii al minuto: oltre, la shell ha un problema serio
        let ora = Instant::now();
        self.avvii.retain(|t| ora.duration_since(*t) < Duration::from_secs(60));
        if self.avvii.len() >= 5 {
            if self.figlio.is_none() && !self.arresa {
                tracing::error!("la shell continua a cadere: non la riavvio più (vedi il registro)");
                self.arresa = true;
            }
            return;
        }
        self.arresa = false;
        self.avvii.push(ora);
        tracing::info!("avvio della shell: {}", self.comando);
        let mut c = Command::new("sh");
        // gruppo di processi proprio: per riavviarla si ferma sh e la shell insieme
        {
            use std::os::unix::process::CommandExt;
            c.process_group(0);
        }
        c.arg("-c").arg(&self.comando).env("WAYLAND_DISPLAY", &st.socket_name).env_remove("SWAYSOCK");
        // icone della shell: il tema di corewm.toml (CoreHack Neon di serie)
        if !st.tema_icone.is_empty() {
            c.env("QS_ICON_THEME", &st.tema_icone);
        }
        self.figlio = c
            .spawn()
            .map_err(|e| tracing::error!("shell non avviata: {e}"))
            .ok();
    }
}

fn leggi_avvio() -> Vec<String> {
    let base = std::env::var_os("COREWM_CONFIG").map(std::path::PathBuf::from).unwrap_or_else(|| {
        std::env::var_os("XDG_CONFIG_HOME")
            .map(std::path::PathBuf::from)
            .or_else(|| std::env::var_os("HOME").map(|h| std::path::PathBuf::from(h).join(".config")))
            .unwrap_or_default()
            .join("corewm")
    });
    std::fs::read_to_string(base.join("startup"))
        .or_else(|_| std::fs::read_to_string(base.join("avvio")))
        .map(|t| {
            t.lines()
                .map(|l| l.trim().to_string())
                .filter(|l| !l.is_empty() && !l.starts_with('#'))
                .collect()
        })
        .unwrap_or_default()
}

/// Passa WAYLAND_DISPLAY, DISPLAY e il desktop a D-Bus e a systemd: le app
/// avviate da loro (portali, servizi, app attivate via D-Bus) si aprono qui.
/// Il gestore systemd dell'utente è uno per tutte le sue sessioni: con più
/// window manager su più console vince l'ultimo che importa, quindi ION
/// reimporta l'ambiente ogni volta che la sua console torna attiva.
pub fn importa_ambiente(st: &CoreWm) {
    // DISPLAY solo se XWayland è attivo
    let nomi = AMBIENTE.iter().filter(|n| std::env::var_os(n).is_some()).copied().collect::<Vec<_>>().join(" ");
    // con un bus D-Bus proprio (un altro compositore dello stesso utente è attivo)
    // non si tocca l'ambiente di systemd, che è di tutte le sessioni
    if crate::env_var("COREWM_OWN_BUS", "COREWM_BUS_PROPRIO").as_deref() == Some("1") {
        st.esegui(&format!("dbus-update-activation-environment {nomi} 2>/dev/null; true"));
        return;
    }
    st.esegui(&format!(
        "dbus-update-activation-environment --systemd {nomi} 2>/dev/null || dbus-update-activation-environment {nomi}; \
         systemctl --user import-environment {nomi} 2>/dev/null; true"
    ));
}

/// Variabili che la sessione stessa decide: non si cambiano da fuori.
const AMBIENTE_FISSO: &[&str] = &[
    "WAYLAND_DISPLAY", "DISPLAY", "XDG_RUNTIME_DIR", "XDG_SESSION_ID", "XDG_SESSION_TYPE", "XDG_SESSION_DESKTOP",
    "XDG_SESSION_CLASS", "XDG_CURRENT_DESKTOP", "XDG_SEAT", "XDG_VTNR", "DBUS_SESSION_BUS_ADDRESS", "HOME", "USER",
    "LOGNAME", "SHELL", "PWD", "SSH_AUTH_SOCK",
];

/// Nome di variabile accettabile per l'ambiente della sessione.
pub fn variabile_ammessa(nome: &str) -> bool {
    let mut c = nome.chars();
    matches!(c.next(), Some(p) if p.is_ascii_alphabetic() || p == '_')
        && c.all(|x| x.is_ascii_alphanumeric() || x == '_')
        && nome.len() <= 64
        && !AMBIENTE_FISSO.contains(&nome)
        && !nome.starts_with("COREWM_")
}

/// Aggiorna l'ambiente della sessione (corewmctl apps-refresh: PATH e
/// XDG_DATA_DIRS cambiati dopo il login): lo ereditano le app avviate da qui
/// in poi, la shell riavviata, D-Bus e systemd. Restituisce i nomi cambiati.
pub fn imposta_ambiente(st: &CoreWm, vars: &serde_json::Map<String, serde_json::Value>) -> Result<Vec<String>, String> {
    let mut nuove = Vec::new();
    for (k, v) in vars {
        let Some(v) = v.as_str() else { return Err(format!("{k}: not a string")) };
        if !variabile_ammessa(k) {
            return Err(format!("{k}: not allowed"));
        }
        if v.contains('\0') {
            return Err(format!("{k}: invalid value"));
        }
        nuove.push((k.clone(), v.to_string()));
    }
    let mut cambiate = Vec::new();
    for (k, v) in nuove {
        if std::env::var(&k).ok().as_deref() != Some(v.as_str()) {
            std::env::set_var(&k, &v);
            cambiate.push(k);
        }
    }
    if !cambiate.is_empty() {
        let nomi = cambiate.join(" ");
        if crate::env_var("COREWM_OWN_BUS", "COREWM_BUS_PROPRIO").as_deref() == Some("1") {
            st.esegui(&format!("dbus-update-activation-environment {nomi} 2>/dev/null; true"));
        } else {
            st.esegui(&format!(
                "dbus-update-activation-environment --systemd {nomi} 2>/dev/null || dbus-update-activation-environment {nomi}; \
                 systemctl --user import-environment {nomi} 2>/dev/null; true"
            ));
        }
    }
    Ok(cambiate)
}

pub fn avvia(ciclo: &LoopHandle<'static, Dati>, st: &mut CoreWm, shell: String) {
    std::env::set_var("WAYLAND_DISPLAY", &st.socket_name);
    std::env::set_var("XDG_SESSION_TYPE", "wayland");
    if std::env::var_os("XDG_CURRENT_DESKTOP").is_none() {
        std::env::set_var("XDG_CURRENT_DESKTOP", "CoreWM");
    }
    if std::env::var_os("XDG_SESSION_DESKTOP").is_none() {
        std::env::set_var("XDG_SESSION_DESKTOP", "corewm");
    }
    importa_ambiente(st);
    // cronologia della clipboard per la linguetta Appunti: wl-paste registra
    // ogni copia (testo e immagini) in cliphist; COREWM_CLIPHIST=0 lo salta
    if std::env::var("COREWM_CLIPHIST").as_deref() != Ok("0") {
        st.esegui(
            "command -v cliphist >/dev/null 2>&1 && command -v wl-paste >/dev/null 2>&1 && { \
             wl-paste --type text --watch cliphist store & \
             wl-paste --type image --watch cliphist store & }; true",
        );
    }
    for c in leggi_avvio() {
        st.esegui(&c);
    }
    // avvio automatico XDG (~/.config/autostart, /etc/xdg/autostart), dopo
    // che D-Bus e systemd hanno ricevuto l'ambiente; COREWM_AUTOSTART=0 lo salta
    if std::env::var("COREWM_AUTOSTART").as_deref() != Ok("0") {
        st.esegui("sleep 1; \"${COREWM_CTL:-corewmctl}\" autostart");
        // i volumi di rete "all'accesso", senza far aspettare nessuno
        st.esegui("sleep 2; \"${COREWM_CTL:-corewmctl}\" mounts auto");
        // le finestre dell'ultima sessione ([servizi] sessione = "ripristina")
        st.esegui("sleep 3; \"${COREWM_CTL:-corewmctl}\" session-restore");
    }

    // la shell parte ora con il tema di icone già letto
    st.riavvia_shell = false;
    let mut s = Shell { comando: shell, figlio: None, avvii: Vec::new(), arresa: false };
    s.avvia(st);
    let mut shell = Some(s);
    let _ = ciclo.insert_source(Timer::from_duration(Duration::from_millis(500)), move |_, _, dati| {
        if let Some(s) = shell.as_mut() {
            if dati.riavvia_shell {
                dati.riavvia_shell = false;
                if let Some(f) = s.figlio.as_mut() {
                    tracing::info!("tema di icone {:?}: riavvio la shell", dati.tema_icone);
                    // tutto il gruppo: sh e qs (sh non sempre lascia il posto a qs)
                    let _ = Command::new("kill").args(["-TERM", "--", &format!("-{}", f.id())]).status();
                    let _ = f.kill();
                    let _ = f.wait();
                }
                s.figlio = None;
                // non conta fra le cadute
                s.avvii.pop();
            }
            let caduta = match s.figlio.as_mut().map(|f| f.try_wait()) {
                Some(Ok(Some(stato))) => {
                    tracing::warn!("la shell è terminata ({stato}): la riavvio");
                    true
                }
                None => true,
                _ => false,
            };
            if caduta {
                s.figlio = None;
                s.avvia(&dati);
            }
        }
        // controllata spesso: se cade, la shell torna quasi subito
        TimeoutAction::ToDuration(Duration::from_millis(500))
    });
}

#[cfg(test)]
mod test_ambiente {
    use super::variabile_ammessa;
    #[test]
    fn nomi() {
        assert!(variabile_ammessa("PATH") && variabile_ammessa("XDG_DATA_DIRS") && variabile_ammessa("_X1"));
        assert!(!variabile_ammessa("WAYLAND_DISPLAY") && !variabile_ammessa("COREWM_SOCK") && !variabile_ammessa("1A"));
        assert!(!variabile_ammessa("A-B") && !variabile_ammessa("") && !variabile_ammessa("HOME"));
    }
}
