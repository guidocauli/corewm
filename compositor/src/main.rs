// corewm-comp — Guido Cauli <guido.cauli@gmail.com>
//
// Core:WM, compositore Wayland tiling in stile Next. Licenza GPL-3.0.

mod decor;
mod handlers;
mod input;
mod layout;
mod state;
mod tema;
mod winit;

use smithay::reexports::{
    calloop::EventLoop,
    wayland_server::{Display, DisplayHandle},
};

use state::{CoreWm, Modificatore};

const VERSIONE: &str = env!("CARGO_PKG_VERSION");
const CREDITI: &str = "Guido Cauli <guido.cauli@gmail.com>";

pub struct Dati {
    pub state: CoreWm,
    pub display_handle: DisplayHandle,
}

fn uso() {
    println!(
        "corewm-comp {VERSIONE} — {CREDITI}
Compositore Wayland di Core:WM (fase 3, versione annidata).

Uso: corewm-comp [opzioni]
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
  Mod+Shift+Esc         esce
Barra del titolo: doppio clic = tessera ↔ fluttuante; trascinamento = sposta
o scambia; ◇ = fluttuante; × = chiude."
    );
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let mut comandi = Vec::new();
    let mut terminale = "foot".to_string();
    let annidato = std::env::var_os("WAYLAND_DISPLAY").is_some() || std::env::var_os("DISPLAY").is_some();
    let mut modificatore = match std::env::var("COREWM_MOD").ok().as_deref() {
        Some("super") => Modificatore::Super,
        Some("alt") => Modificatore::Alt,
        _ if annidato => Modificatore::Alt,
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
                println!("corewm-comp {VERSIONE} — {CREDITI}");
                return Ok(());
            }
            "-c" | "--comando" => comandi.extend(args.next()),
            "-t" | "--terminale" => terminale = args.next().unwrap_or(terminale),
            "-m" | "--mod" => {
                modificatore = match args.next().as_deref() {
                    Some("super") => Modificatore::Super,
                    Some("alt") => Modificatore::Alt,
                    altro => {
                        eprintln!("corewm-comp: modificatore non valido: {altro:?} (alt o super)");
                        std::process::exit(2);
                    }
                }
            }
            altro => {
                eprintln!("corewm-comp: opzione sconosciuta: {altro}\n");
                uso();
                std::process::exit(2);
            }
        }
    }

    let filtro = tracing_subscriber::EnvFilter::try_from_default_env().unwrap_or_else(|_| "info".into());
    tracing_subscriber::fmt().with_env_filter(filtro).init();
    tracing::info!("corewm-comp {VERSIONE} — {CREDITI}");

    let mut event_loop: EventLoop<Dati> = EventLoop::try_new()?;
    let display: Display<CoreWm> = Display::new()?;
    let display_handle = display.handle();
    let state = CoreWm::new(&mut event_loop, display, modificatore, terminale);
    let mut dati = Dati { state, display_handle };

    winit::avvia(&mut event_loop, &mut dati)?;
    tracing::info!("socket Wayland: {:?} (modificatore: {:?})", dati.state.socket_name, modificatore);
    println!("WAYLAND_DISPLAY={}", dati.state.socket_name.to_string_lossy());

    // il tema cambia dalla shell o da corewmctl: si controlla il file "tema"
    let file_tema = tema::file_tema();
    let mut ultima = std::fs::metadata(&file_tema).and_then(|m| m.modified()).ok();
    event_loop.handle().insert_source(
        smithay::reexports::calloop::timer::Timer::from_duration(std::time::Duration::from_secs(1)),
        move |_, _, dati| {
            let ora = std::fs::metadata(&file_tema).and_then(|m| m.modified()).ok();
            if ora != ultima {
                ultima = ora;
                dati.state.ricarica_tema();
            }
            smithay::reexports::calloop::timer::TimeoutAction::ToDuration(std::time::Duration::from_secs(1))
        },
    )?;

    for c in &comandi {
        dati.state.esegui(c);
    }
    event_loop.run(None, &mut dati, |_| {})?;
    Ok(())
}
