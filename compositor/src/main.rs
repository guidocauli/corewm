// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// ION, il compositore Wayland tiling di Core:WM, in stile Next. Licenza GPL-3.0.

mod scala;
mod accessibilita;
mod filtro;
mod animazioni;
mod esposizione;
mod impostazioni_input;
mod nido;
mod potenza_wlr;
mod ambienti;
mod colonne;
mod condivisione;
mod cursori;
mod decor;
mod dialoghi;
mod alimentazione;
mod elenco_wlr;
mod handlers;
mod input;
mod ipc;
mod layout;
mod render;
mod screencopy;
mod sessione;
mod state;
mod tasti;
mod tema;
mod tty;
mod uscite;
mod winit;
mod xwayland;

use smithay::reexports::{
    calloop::EventLoop,
    wayland_server::Display,
};

use state::{CoreWm, Modificatore};

// COREWM_VERSIONE: la versione dei pacchetti di prova (make pacchetti-test)
pub const VERSIONE: &str = match option_env!("COREWM_VERSIONE") {
    Some(v) => v,
    None => env!("CARGO_PKG_VERSION"),
};
const CREDITI: &str = "Guido Cauli <guido.cauli@gmail.com>";

/// Variabile d'ambiente con il nome inglese, o quello italiano delle
/// versioni precedenti.
pub fn env_var(nome: &str, vecchio: &str) -> Option<String> {
    std::env::var(nome).or_else(|_| std::env::var(vecchio)).ok()
}

/// Il ciclo degli eventi lavora direttamente sullo stato del compositore.
pub type Dati = CoreWm;

fn uso() {
    println!(
        "corewm-ion {VERSIONE} — {CREDITI}
ION, the Wayland compositor of Core:WM: from a TTY, from a greeter or nested.

Usage: corewm-ion [options]
  -b, --backend MODE    auto, tty or nested (default: auto: nested if a
                        display is already there, otherwise DRM/KMS from a TTY)
  -s, --session         full session: supervised shell, startup commands
                        (~/.config/corewm/startup), environment for portals and D-Bus
      --shell CMD       shell command (default: qs -c corewm)
  -c, --command CMD     run CMD inside (repeatable)
      --greeter CMD     greeter mode (corewm-seraph under greetd): only CMD
                        runs, no shortcuts, IPC, XWayland or user
                        configuration; ION exits with CMD's exit code
  -t, --terminal CMD    terminal for Mod+Enter (default: the terminal setting,
                        or foot)
  -m, --mod alt|super   shortcut modifier
                        (default: alt when nested, super otherwise)
  -V, --version         show the version
  -h, --help            show this help

Shortcuts (Mod = modifier):
  Mod+Enter             terminal
  Mod+Q, Mod+Shift+X    close the window
  Mod+Shift+Space       tiled ↔ floating
  Mod+arrows            focus the neighbouring window
  Mod+Shift+arrows      move the window in the tiling
  Mod+1…7               workspace; with Shift the window goes there
  Mod+Esc               workspace nest (with a captured keyboard: release it)
  Mod+Tab               overview         Mod+O  host options
  Mod+,                 settings         Mod+F1…F5  tabs
  Mod+Shift+R           reload Core:WM (configuration, theme, monitors, shell)
  Mod+Shift+Esc         exit
  Ctrl+Alt+F1…F12       switch console (from a TTY)
  Ring key              from the configuration (ring_key, default Super)
Title bar: double click = tiled ↔ floating; drag = move or swap;
◇ = floating; × = close."
    );
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let mut comandi = Vec::new();
    let mut terminale = "foot".to_string();
    let mut terminale_esplicito = false;
    let mut sessione = false;
    let mut shell = "qs -c corewm".to_string();
    let mut greeter: Option<String> = None;
    let c_e_display = std::env::var_os("WAYLAND_DISPLAY").is_some() || std::env::var_os("DISPLAY").is_some();
    let mut annidato = c_e_display;
    let mut modificatore = match std::env::var("COREWM_MOD").ok().as_deref() {
        Some("super") => Modificatore::Super,
        Some("alt") => Modificatore::Alt,
        _ if c_e_display => Modificatore::Alt,
        _ => Modificatore::Super,
    };

    let mut args = std::env::args().skip(1);
    while let Some(a) = args.next() {
        match a.as_str() {
            "-h" | "--aiuto" | "--help" => {
                uso();
                return Ok(());
            }
            "-V" | "--versione" | "--version" => {
                println!("corewm-ion {VERSIONE} — {CREDITI}");
                return Ok(());
            }
            "-c" | "--command" | "--comando" => comandi.extend(args.next()),
            "-s" | "--session" | "--sessione" => sessione = true,
            "--shell" => shell = args.next().unwrap_or(shell),
            "--greeter" => match args.next() {
                Some(c) if !c.trim().is_empty() => greeter = Some(c),
                _ => {
                    eprintln!("corewm-ion: --greeter needs a command");
                    std::process::exit(2);
                }
            },
            "-b" | "--backend" => {
                annidato = match args.next().as_deref() {
                    Some("tty") | Some("drm") => false,
                    Some("nested") | Some("annidato") | Some("winit") => true,
                    Some("auto") => c_e_display,
                    altro => {
                        eprintln!("corewm-ion: invalid backend: {altro:?} (auto, tty, nested)");
                        std::process::exit(2);
                    }
                }
            }
            "-t" | "--terminal" | "--terminale" => {
                terminale = args.next().unwrap_or(terminale);
                terminale_esplicito = true;
            }
            "-m" | "--mod" => {
                modificatore = match args.next().as_deref() {
                    Some("super") => Modificatore::Super,
                    Some("alt") => Modificatore::Alt,
                    altro => {
                        eprintln!("corewm-ion: invalid modifier: {altro:?} (alt or super)");
                        std::process::exit(2);
                    }
                }
            }
            altro => {
                eprintln!("corewm-ion: unknown option: {altro}\n");
                uso();
                std::process::exit(2);
            }
        }
    }

    // le app partono dalla home, non dalla cartella da cui è stato avviato ION
    if let Some(h) = std::env::var_os("HOME").filter(|h| std::path::Path::new(h).is_dir()) {
        let _ = std::env::set_current_dir(h);
    }

    let filtro = tracing_subscriber::EnvFilter::try_from_default_env().unwrap_or_else(|_| "info".into());
    tracing_subscriber::fmt().with_env_filter(filtro).init();
    tracing::info!("corewm-ion {VERSIONE} — {CREDITI}");

    if std::env::var_os("XDG_RUNTIME_DIR").is_none() {
        eprintln!(
            "corewm-ion: XDG_RUNTIME_DIR is not set. Start Core:WM from a real login \
             (console or greeter), not from su/sudo."
        );
        std::process::exit(1);
    }

    let mut event_loop: EventLoop<'static, Dati> = EventLoop::try_new()?;
    let display: Display<CoreWm> = Display::new()?;
    let display_handle = display.handle();
    let _ = display_handle;
    let mut dati = CoreWm::new(&mut event_loop, display, modificatore, terminale, annidato);
    dati.terminale_fisso = terminale_esplicito;

    if annidato {
        winit::avvia(&mut event_loop, &mut dati)?;
    } else if let Err(e) = tty::avvia(&mut event_loop, &mut dati) {
        eprintln!("corewm-ion: cannot start from the TTY: {e}");
        tracing::error!("avvio da TTY non riuscito: {e}");
        std::process::exit(1);
    }
    // modo greeter: solo il client del greeter, poi si esce con il suo codice
    if let Some(cmd) = greeter {
        dati.greeter = true;
        dati.dissolvenza.entrata_attesa = true;
        tracing::info!("socket Wayland: {:?} (greeter)", dati.socket_name);
        let mut figlio = match std::process::Command::new("sh")
            .arg("-c")
            .arg(&cmd)
            .env("WAYLAND_DISPLAY", &dati.socket_name)
            .env("XDG_SESSION_TYPE", "wayland")
            .env("XDG_CURRENT_DESKTOP", "CoreWM")
            .env("QT_QPA_PLATFORM", "wayland")
            .env_remove("DISPLAY")
            .spawn()
        {
            Ok(f) => f,
            Err(e) => {
                eprintln!("corewm-ion: greeter {cmd}: {e}");
                std::process::exit(1);
            }
        };
        event_loop.handle().insert_source(
            smithay::reexports::calloop::timer::Timer::from_duration(std::time::Duration::from_millis(250)),
            move |_, _, _| {
                if let Ok(Some(esito)) = figlio.try_wait() {
                    tracing::info!("greeter terminato: {esito}");
                    std::process::exit(esito.code().unwrap_or(1));
                }
                smithay::reexports::calloop::timer::TimeoutAction::ToDuration(std::time::Duration::from_millis(250))
            },
        )?;
        event_loop.run(None, &mut dati, |dati| {
            dati.passo_animazioni();
            let _ = dati.display_handle.flush_clients();
        })?;
        std::process::exit(0)
    }
    dati.sessione = sessione;
    dati.dissolvenza.entrata_attesa = sessione;
    // data dell'eseguibile all'avvio: per riconoscere un aggiornamento
    let _ = state::ion_aggiornato();
    dati.ricarica_config();
    if let Err(e) = ipc::avvia(&event_loop.handle(), &mut dati) {
        tracing::warn!("IPC non disponibile: {e}");
    }
    tracing::info!("socket Wayland: {:?} (modificatore: {:?})", dati.socket_name, modificatore);
    println!("WAYLAND_DISPLAY={}", dati.socket_name.to_string_lossy());

    // tema e tasti cambiano dalla shell o da corewmctl: si controllano i file
    let file_tema = tema::file_tema();
    let cartella = file_tema.parent().map(|p| p.to_path_buf()).unwrap_or_default();
    let file_config = [
        cartella.join("corewm.toml"),
        cartella.join("corewm.local.toml"),
        cartella.join("hosts.toml"),
        cartella.join("hosts.local.toml"),
        // le scorciatoie degli scenari stanno nei loro file
        cartella.join("scenarios.toml"),
        cartella.join("scenarios.local.toml"),
    ];
    // il file del tema si chiamava "tema" nelle versioni precedenti
    let data = |p: &std::path::Path| {
        let vecchio = p.file_name().is_some_and(|n| n == "theme").then(|| p.with_file_name("tema"));
        std::fs::metadata(p)
            .or_else(|e| vecchio.as_ref().map(std::fs::metadata).unwrap_or(Err(e)))
            .and_then(|m| m.modified())
            .ok()
    };
    let mut ultima_tema = data(&file_tema);
    let mut ultima_config: Vec<_> = file_config.iter().map(|p| data(p)).collect();
    event_loop.handle().insert_source(
        smithay::reexports::calloop::timer::Timer::from_duration(std::time::Duration::from_secs(1)),
        move |_, _, dati| {
            let ora = data(&file_tema);
            if ora != ultima_tema {
                ultima_tema = ora;
                dati.ricarica_tema();
                dati.svuota_ambienti();
                dati.nodi.clear();
            }
            let ora: Vec<_> = file_config.iter().map(|p| data(p)).collect();
            if ora != ultima_config {
                ultima_config = ora;
                dati.ricarica_config_in_disparte();
                dati.svuota_ambienti();
            }
            dati.passo_alimentazione();
            dati.controlla_ping();
            smithay::reexports::calloop::timer::TimeoutAction::ToDuration(std::time::Duration::from_secs(1))
        },
    )?;

    // app X11: prima di avviare shell e programmi, così ereditano DISPLAY
    xwayland::avvia(&event_loop.handle(), &mut dati);

    if sessione {
        sessione::avvia(&event_loop.handle(), &mut dati, shell);
    }

    for c in &comandi {
        dati.esegui(c);
    }
    // COREWM_DEBUG_PAUSE=1: un orologio ogni 100 ms misura quanto arriva in
    // ritardo; un ritardo grande è un giro del ciclo fermo (con «lento:» nel
    // registro si vede dove; senza, la pausa viene da fuori: kernel, GPU)
    if std::env::var_os("COREWM_DEBUG_PAUSE").is_some() {
        let mut atteso = std::time::Instant::now() + std::time::Duration::from_millis(100);
        let _ = event_loop.handle().insert_source(
            smithay::reexports::calloop::timer::Timer::from_duration(std::time::Duration::from_millis(100)),
            move |_, _, _| {
                let ora = std::time::Instant::now();
                let ritardo = ora.saturating_duration_since(atteso);
                if ritardo >= std::time::Duration::from_millis(50) {
                    tracing::warn!("pausa del ciclo: {:.0} ms", ritardo.as_secs_f64() * 1000.0);
                }
                atteso = ora + std::time::Duration::from_millis(100);
                smithay::reexports::calloop::timer::TimeoutAction::ToDuration(std::time::Duration::from_millis(100))
            },
        );
    }
    event_loop.run(None, &mut dati, |dati| {
        let _l = state::Lento::nuovo("fine giro (animazioni, elenchi, invio ai client)");
        let t0 = std::time::Instant::now();
        dati.elenchi_e_notifiche();
        dati.passo_animazioni();
        let _ = dati.display_handle.flush_clients();
        state::misura_giro(t0.elapsed());
    })?;
    // fine della sessione (corewmctl exit, menu Esci): si esce subito, senza
    // aspettare la chiusura ordinata di DRM, libinput e client, che su alcune
    // macchine può restare appesa; il kernel libera schermo e dispositivi
    tracing::info!("fine della sessione");
    std::process::exit(0)
}
