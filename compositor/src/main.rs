// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// ION, il compositore Wayland tiling di Core:WM, in stile Next. Licenza GPL-3.0.

mod scala;
mod animazioni;
mod esposizione;
mod impostazioni_input;
mod nido;
mod potenza_wlr;
mod ambienti;
mod colonne;
mod decor;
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

const VERSIONE: &str = env!("CARGO_PKG_VERSION");
const CREDITI: &str = "Guido Cauli <guido.cauli@gmail.com>";

/// Il ciclo degli eventi lavora direttamente sullo stato del compositore.
pub type Dati = CoreWm;

fn uso() {
    println!(
        "corewm-ion {VERSIONE} — {CREDITI}
ION, il compositore Wayland di Core:WM: da TTY, da greeter o annidato.

Uso: corewm-ion [opzioni]
  -b, --backend MODO    auto, tty o annidato (predefinito: auto: annidato se
                        c'è già un display, altrimenti DRM/KMS da TTY)
  -s, --sessione        sessione completa: shell sorvegliata, avvio automatico
                        (~/.config/corewm/avvio), ambiente per portali e D-Bus
      --shell CMD       comando della shell (predefinito: qs -c corewm)
  -c, --comando CMD     avvia CMD all'interno (ripetibile)
  -t, --terminale CMD   terminale per Mod+Invio (predefinito: foot)
  -m, --mod alt|super   modificatore delle scorciatoie
                        (predefinito: alt se annidato, super altrimenti)
  -V, --versione        mostra la versione
  -h, --aiuto           mostra questo aiuto

Scorciatoie (Mod = modificatore):
  Mod+Invio             terminale
  Mod+Shift+X           chiude la finestra
  Mod+Shift+Spazio      tessera ↔ fluttuante
  Mod+frecce            fuoco alla finestra vicina
  Mod+Shift+frecce      sposta la finestra nel tiling
  Mod+1…7               spazio di lavoro; con Shift ci porta la finestra
  Mod+Q W E / A S D     spazio vicino nel nido d'ape; con Shift porta la finestra
  Mod+Tab               panoramica      Mod+O  opzioni dell'host
  Mod+,                 impostazioni    Mod+F1…F5  linguette
  Mod+Shift+R           ricarica Core:WM (configurazione, tema, monitor, shell)
  Mod+Shift+Esc         esce
  Ctrl+Alt+F1…F12       cambia console (da TTY)
  Tasto dell'anello     dalla configurazione (tasto_anello, predefinito Super)
Barra del titolo: doppio clic = tessera ↔ fluttuante; trascinamento = sposta
o scambia; ◇ = fluttuante; × = chiude."
    );
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let mut comandi = Vec::new();
    let mut terminale = "foot".to_string();
    let mut sessione = false;
    let mut shell = "qs -c corewm".to_string();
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
            "-c" | "--comando" => comandi.extend(args.next()),
            "-s" | "--sessione" => sessione = true,
            "--shell" => shell = args.next().unwrap_or(shell),
            "-b" | "--backend" => {
                annidato = match args.next().as_deref() {
                    Some("tty") | Some("drm") => false,
                    Some("nested") | Some("winit") => true,
                    Some("auto") => c_e_display,
                    altro => {
                        eprintln!("corewm-ion: backend non valido: {altro:?} (auto, tty, annidato)");
                        std::process::exit(2);
                    }
                }
            }
            "-t" | "--terminale" => terminale = args.next().unwrap_or(terminale),
            "-m" | "--mod" => {
                modificatore = match args.next().as_deref() {
                    Some("super") => Modificatore::Super,
                    Some("alt") => Modificatore::Alt,
                    altro => {
                        eprintln!("corewm-ion: modificatore non valido: {altro:?} (alt o super)");
                        std::process::exit(2);
                    }
                }
            }
            altro => {
                eprintln!("corewm-ion: opzione sconosciuta: {altro}\n");
                uso();
                std::process::exit(2);
            }
        }
    }

    let filtro = tracing_subscriber::EnvFilter::try_from_default_env().unwrap_or_else(|_| "info".into());
    tracing_subscriber::fmt().with_env_filter(filtro).init();
    tracing::info!("corewm-ion {VERSIONE} — {CREDITI}");

    if std::env::var_os("XDG_RUNTIME_DIR").is_none() {
        eprintln!(
            "corewm-ion: XDG_RUNTIME_DIR non è impostata. Avvia Core:WM da un accesso vero \
             (login sulla console o greeter), non da su/sudo."
        );
        std::process::exit(1);
    }

    let mut event_loop: EventLoop<'static, Dati> = EventLoop::try_new()?;
    let display: Display<CoreWm> = Display::new()?;
    let display_handle = display.handle();
    let _ = display_handle;
    let mut dati = CoreWm::new(&mut event_loop, display, modificatore, terminale, annidato);

    if annidato {
        winit::avvia(&mut event_loop, &mut dati)?;
    } else if let Err(e) = tty::avvia(&mut event_loop, &mut dati) {
        eprintln!("corewm-ion: avvio da TTY non riuscito: {e}");
        tracing::error!("avvio da TTY non riuscito: {e}");
        std::process::exit(1);
    }
    dati.sessione = sessione;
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
                dati.ambienti.svuota();
                dati.nodi.clear();
            }
            let ora: Vec<_> = file_config.iter().map(|p| data(p)).collect();
            if ora != ultima_config {
                ultima_config = ora;
                dati.ricarica_config();
                dati.ambienti.svuota();
            }
            dati.passo_alimentazione();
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
    event_loop.run(None, &mut dati, |dati| {
        dati.aggiorna_elenchi();
        dati.passo_animazioni();
        ipc::notifica(dati);
        let _ = dati.display_handle.flush_clients();
    })?;
    // fine della sessione (corewmctl exit, menu Esci): si esce subito, senza
    // aspettare la chiusura ordinata di DRM, libinput e client, che su alcune
    // macchine può restare appesa; il kernel libera schermo e dispositivi
    tracing::info!("fine della sessione");
    std::process::exit(0)
}
