// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Stato del compositore: finestre, tiling, fuoco, trascinamenti.

use std::{collections::HashMap, ffi::OsString, sync::Arc, time::Instant};

use smithay::{
    backend::renderer::element::{memory::MemoryRenderBuffer, solid::SolidColorBuffer},
    desktop::{layer_map_for_output, PopupManager, Space, Window, WindowSurfaceType},
    input::{keyboard::XkbConfig, Seat, SeatState},
    output::Output,
    reexports::{
        calloop::{generic::Generic, EventLoop, Interest, LoopSignal, Mode, PostAction},
        wayland_protocols::xdg::shell::server::xdg_toplevel,
        wayland_server::{
            backend::{ClientData, ClientId, DisconnectReason},
            protocol::wl_surface::WlSurface,
            Display, DisplayHandle, Resource,
        },
    },
    utils::{Logical, Point, Size, Transform, SERIAL_COUNTER},
    wayland::{
        compositor::{with_states, CompositorClientState, CompositorState},
        cursor_shape::CursorShapeManagerState,
        foreign_toplevel_list::{ForeignToplevelHandle, ForeignToplevelListState},
        fractional_scale::FractionalScaleManagerState,
        output::OutputManagerState,
        presentation::PresentationState,
        selection::{
            data_device::DataDeviceState, primary_selection::PrimarySelectionState,
            wlr_data_control::DataControlState,
        },
        shell::{
            wlr_layer::{KeyboardInteractivity, Layer, LayerSurfaceCachedState, WlrLayerShellState},
            xdg::{decoration::XdgDecorationState, dialog::XdgDialogState, XdgShellState, XdgToplevelSurfaceData},
        },
        shm::ShmState,
        single_pixel_buffer::SinglePixelBufferState,
        socket::ListeningSocketSource,
        viewporter::ViewporterState,
        xdg_activation::XdgActivationState,
        xdg_foreign::XdgForeignState,
    },
};

use crate::{
    decor::{self, Parte, BARRA},
    layout::{self, Rett},
    tema::Tema,
    Dati,
};

/// Modificatore delle scorciatoie: Alt quando si gira annidati (Super lo tiene
/// il compositore ospite), Super altrimenti.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Modificatore {
    Alt,
    Super,
}

/// Spazi del nido d'ape; i numeri oltre il 7 si raggiungono solo da IPC.
pub const SPAZI: u32 = 7;
pub const SPAZI_MAX: u32 = 99;
/// Con un monitor per riga ([spazi] monitor = "righe") ogni spazio di lavoro
/// ha una riga di finestre per monitor: internamente la riga è
/// `numero + RIGA × indice del monitor`, così strisce, ultima finestra e
/// aggancio restano per riga. Con "separati" l'indice è sempre 0.
pub const RIGA: u32 = 100;

/// Numero dello spazio di lavoro (1…99) di una riga.
pub fn numero(k: u32) -> u32 {
    k % RIGA
}

const Z_TESSERE: u8 = smithay::desktop::space::RenderZindex::Shell as u8;
const Z_FLUTTUANTI: u8 = Z_TESSERE + 1;
pub const Z_SCHERMO_INTERO: u8 = Z_TESSERE + 2;
const Z_SOPRA_INTERO: u8 = Z_TESSERE + 3;

/// Dopo quanto la tastiera catturata si vede (contorno ed etichetta magenta).
pub const CATTURA_VISIBILE_MS: u64 = 300;

pub struct Finestra {
    /// Identificativo stabile (per i protocolli degli elenchi di finestre).
    pub id: u64,
    /// Spazio di lavoro (1…7 nel nido d'ape).
    pub spazio: u32,
    /// La finestra chiede attenzione (attivazione rifiutata, spazio nascosto).
    pub urgente: bool,
    pub window: Window,
    pub fluttuante: bool,
    /// Tessera (barra del titolo compresa) quando la finestra è fluttuante.
    pub geo_fluttuante: Option<Rett>,
    /// Tessera attuale, barra compresa, in coordinate globali.
    pub tessera: Rett,
    /// Primo commit con un buffer già visto: si decide se è un dialogo.
    pub verificata: bool,
    pub deco: Option<(decor::Aspetto, MemoryRenderBuffer)>,
    /// Tratti del contorno (i lati verticali sono a strisce per il gradiente).
    pub bordi: Vec<SolidColorBuffer>,
    pub elenco: Option<ForeignToplevelHandle>,
    /// Copre tutto il monitor, senza barra né bordi (video, presentazioni).
    pub schermo_intero: bool,
    /// Occupa tutta l'area libera dello spazio, sopra le altre tessere.
    pub massimizzata: bool,
    /// Nel gruppo di input: i tasti scritti in una finestra del gruppo arrivano a tutte.
    pub gruppo: bool,
    /// Ridotta nella barra: fuori dalla scena e dal tiling finché non torna.
    pub minimizzata: bool,
    /// Altezza relativa nella colonna o nella pila (Mod+Shift+−/+).
    pub peso: f64,
    /// Colonna fuori dalla vista (disposizione a colonne): fuori dalla scena.
    pub fuori_vista: bool,
    /// Esce dalla vista scorrendo con la riga: resta in scena fino a quel momento.
    pub uscente_fino: Option<std::time::Instant>,
    /// Esce con la sua riga al cambio di spazio: spostamento verticale, fine
    /// dell'animazione e monitor su cui scorre.
    pub scivola: Option<(i32, std::time::Instant, String)>,
    /// Ultima misura sbagliata a cui si è risposto con un nuovo configure.
    pub corretta: Option<(i32, i32)>,
    /// L'utente ha scelto tessera o fluttuante: le regole automatiche non la toccano più.
    pub scelta: bool,
    pub titolo_inviato: (String, String),
    /// Ordine dell'ultimo fuoco (più alto = più recente): alla chiusura di una
    /// finestra il fuoco torna a quella usata prima, non all'ultima colonna.
    pub uso: u64,
    /// Cosa ha chiesto il client per le decorazioni (xdg-decoration, KDE).
    pub decorazione: Decorazione,
    /// Animazioni in corso (comparsa, scomparsa, spostamento).
    pub moto: crate::animazioni::Moto,
    /// Tratti del contorno negli angoli (cache per colore, spessore e scala).
    pub angoli: Vec<Option<((crate::decor::Angolo, crate::tema::Colore, i32, u32), MemoryRenderBuffer)>>,
    /// Lati verticali sfumati (gradiente): un'immagine per lato invece di
    /// tante strisce, con la chiave (misura in pixel, colori agli estremi).
    pub lati_sfumati: [Option<((i32, i32, crate::tema::Colore, crate::tema::Colore), MemoryRenderBuffer)>; 2],
    /// Disegna da sé la barra (GTK4, libadwaita, Chromium): niente barra
    /// Next, solo il contorno, che sta anche sopra.
    pub csd: bool,
    /// Spessore del contorno, fuori dal contenuto (1; 2 con un ambiente).
    pub bordo: i32,
    /// Quando è comparsa: la misura minima più grande della tessera la
    /// rende fluttuante solo all'apertura (non quando poi le tessere si
    /// stringono per le finestre nuove).
    pub nata: std::time::Instant,
    /// Richiesta di chiusura inviata (l'app può chiedere conferma).
    pub chiusura: Option<std::time::Instant>,
    /// Genitore dato dal portale (selettore dei file di Core:WM): il client
    /// non può dichiararlo da sé.
    pub genitore: Option<WlSurface>,
    /// Dialogo sganciato dalla sua finestra (trascinato o con il pulsante).
    pub staccata: bool,
}

/// La scelta del client sulle decorazioni.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub enum Decorazione {
    /// Nessun protocollo usato: chi non chiede nulla di solito si disegna
    /// la barra da sé (GTK4, libadwaita).
    #[default]
    Ignota,
    Server,
    Client,
}

/// Una finestra è a schermo intero o un suo dialogo (piano più alto).
pub trait PianoAlto {
    fn z_index_sopra_intero(&self) -> bool;
}

impl PianoAlto for Window {
    fn z_index_sopra_intero(&self) -> bool {
        use smithay::desktop::space::SpaceElement;
        SpaceElement::z_index(self) >= Z_SCHERMO_INTERO
    }
}

impl Finestra {
    pub fn ha_barra(&self) -> bool {
        !self.schermo_intero && !self.csd
    }

    /// Altezza della barra Next sopra il contenuto (0 se non c'è).
    pub fn barra(&self) -> i32 {
        if self.ha_barra() {
            BARRA
        } else {
            0
        }
    }

    /// Spessore del contorno in questo momento (niente a schermo intero).
    pub fn spessore(&self) -> i32 {
        if self.schermo_intero {
            0
        } else {
            self.bordo.max(0)
        }
    }

    /// Il riquadro del contorno: sotto la barra, o tutta la tessera.
    pub fn contorno(&self) -> Rett {
        self.tessera.corpo(self.barra())
    }

    /// Dove sta il contenuto del client: dentro il contorno, che sta fuori
    /// (ai lati, sotto e, senza barra Next, anche sopra).
    pub fn corpo(&self) -> Rett {
        let c = self.contorno();
        let s = self.spessore();
        let sopra = if self.ha_barra() { 0 } else { s };
        Rett::new(c.x + s, c.y + sopra, (c.w - 2 * s).max(1), (c.h - sopra - s).max(1))
    }

    /// Quanto la tessera è più grande del contenuto (barra e contorno).
    pub fn cornice(&self) -> (i32, i32) {
        let s = self.spessore();
        let sopra = if self.ha_barra() { self.barra() } else { s };
        (2 * s, sopra + s)
    }
}

/// Trascinamento iniziato sulla barra del titolo (o con il modificatore).
pub struct Trascinamento {
    pub window: Window,
    pub da: Point<f64, Logical>,
    pub tessera_iniziale: Rett,
    pub mosso: bool,
    /// Che cosa si trascina: la finestra, la sua misura o la divisione tra
    /// principale e pila.
    pub modo: ModoTrascina,
    pub rapporto_iniziale: f64,
    /// Lati che si muovono ridimensionando: x -1 sinistro, 1 destro; y -1 alto, 1 basso.
    pub bordi: (i8, i8),
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum ModoTrascina {
    Sposta,
    Ridimensiona,
    Divisione,
}

/// Un trascinamento (drag and drop) iniziato da un client.
pub struct TrascinamentoDnd {
    /// L'icona data dall'app (superficie con ruolo dnd_icon), se c'è.
    pub icona: Option<smithay::reexports::wayland_server::protocol::wl_surface::WlSurface>,
    /// Spostamento dell'icona rispetto al puntatore (somma dei buffer_delta).
    pub scarto: smithay::utils::Point<i32, smithay::utils::Logical>,
    /// Cosa si trascina, dai tipi MIME offerti.
    pub tipo: crate::decor::Trascinato,
}

pub struct CoreWm {
    pub avvio: Instant,
    pub socket_name: OsString,
    pub display_handle: DisplayHandle,
    pub space: Space<Window>,
    pub loop_signal: LoopSignal,
    pub ciclo: smithay::reexports::calloop::LoopHandle<'static, CoreWm>,

    pub compositor_state: CompositorState,
    pub xdg_shell_state: XdgShellState,
    pub xdg_decoration_state: XdgDecorationState,
    /// Decorazioni alla KDE: GTK3 (Thunar, Pluma…) le usa per togliere barra e ombre proprie.
    pub kde_decoration_state: smithay::wayland::shell::kde::decoration::KdeDecorationState,
    pub xdg_dialog_state: XdgDialogState,
    pub xdg_activation_state: XdgActivationState,
    pub xdg_foreign_state: XdgForeignState,
    pub layer_shell_state: WlrLayerShellState,
    pub shm_state: ShmState,
    pub output_manager_state: OutputManagerState,
    pub seat_state: SeatState<CoreWm>,
    pub data_device_state: DataDeviceState,
    pub primary_selection_state: PrimarySelectionState,
    pub data_control_state: DataControlState,
    pub foreign_toplevel_state: ForeignToplevelListState,
    pub viewporter_state: ViewporterState,
    pub fractional_scale_state: FractionalScaleManagerState,
    pub cursor_shape_state: CursorShapeManagerState,
    pub single_pixel_state: SinglePixelBufferState,
    pub presentation_state: PresentationState,
    pub popups: PopupManager,
    pub seat: Seat<Self>,

    pub finestre: Vec<Finestra>,
    pub tema: Tema,
    pub carattere: Option<ab_glyph::FontArc>,
    pub modificatore: Modificatore,
    pub terminale: String,
    /// Terminale scelto con -t: la configurazione non lo cambia.
    pub terminale_fisso: bool,
    pub rapporto: f64,
    pub trascina: Option<Trascinamento>,
    pub bersaglio: Option<Window>,
    /// Trascinando una tessera: dove si aggancerebbe rilasciandola.
    pub aggancio: Option<(Window, crate::colonne::Aggancio)>,
    /// Trascinando una tessera sopra un monitor senza tessere sotto il
    /// puntatore (spazio vuoto o area libera): lo spazio dove andrebbe.
    pub aggancio_vuoto: Option<u32>,
    /// Nido degli spazi aperto, e tasto centrale premuto in attesa di sapere
    /// se è un clic (va all'app) o l'apertura del nido.
    pub nido: Option<crate::nido::Nido>,
    pub attesa_nido: Option<(Point<f64, Logical>, Instant, u32, Option<Window>)>,
    /// [spazi]: nomi, disposizione e monitor per spazio; tasto centrale.
    pub nomi_spazi: HashMap<u32, String>,
    pub disposizioni_config: HashMap<u32, Disposizione>,
    pub monitor_spazi: HashMap<u32, String>,
    pub tasto_centrale: String,
    /// Uno spazio per tutti i monitor, con una riga di finestre per monitor
    /// (vero), o uno spazio per monitor, indipendenti (falso).
    pub spazi_righe: bool,
    /// Indice stabile di ogni monitor visto (per le righe).
    pub indici_uscite: HashMap<String, u32>,
    /// [input] e dispositivi libinput da configurare.
    pub input: crate::impostazioni_input::Input,
    /// layout di tastiera: nomi xkb e indice attivo (per la barra)
    pub layout_tastiera: (Vec<String>, u32),
    // app a cui la shell ha concesso il fuoco (clic su una notifica): la
    // prossima richiesta di attivazione entro pochi secondi lo ottiene
    pub attivazioni_concesse: Vec<(String, std::time::Instant)>,
    /// Sblocco della sessione: da quando (per il registro del primo fotogramma).
    pub sbloccato_da: Option<std::time::Instant>,
    pub dispositivi: Vec<smithay::reexports::input::Device>,
    /// LED delle tastiere (Bloc Maiusc…), per quelle collegate dopo
    pub led: smithay::reexports::input::Led,
    /// [scorciatoie] personali.
    pub scorciatoie: Vec<(crate::tasti::Mods, smithay::input::keyboard::Keysym, crate::impostazioni_input::Personale)>,
    /// Gesture del touchpad in corso.
    pub gesto: Option<crate::input::Gesto>,
    /// Pizzico a quattro dita in corso (true: ha già agito).
    pub pizzico: Option<bool>,
    pub velo_aggancio: SolidColorBuffer,
    pub ultimo_clic: Option<(Window, Instant)>,
    /// Superficie di livello con la tastiera (anello, cassetti della shell).
    pub fuoco_livello: Option<WlSurface>,

    pub prossimo_id: u64,
    pub elenco_wlr: crate::elenco_wlr::ElencoWlr,
    /// Inattività, batteria, coperchio, monitor a riposo.
    pub alimentazione: crate::alimentazione::Alimentazione,
    /// Oggetti wlr-output-power-management, con il nome del monitor.
    pub potenze_wlr: Vec<(smithay::reexports::wayland_protocols_wlr::output_power_management::v1::server::zwlr_output_power_v1::ZwlrOutputPowerV1, String)>,
    /// Velo nero dell'attenuazione e dei monitor a riposo (annidato).
    pub velo_attenua: smithay::backend::renderer::element::solid::SolidColorBuffer,
    /// Velo chiaro dell'avviso visivo (accessibilità).
    pub velo_lampo: smithay::backend::renderer::element::solid::SolidColorBuffer,
    /// Dissolvenza dal nero all'avvio e verso il nero all'uscita.
    pub velo_dissolvenza: smithay::backend::renderer::element::solid::SolidColorBuffer,
    pub dissolvenza: Dissolvenza,
    pub ultimi_elenchi: Instant,
    pub elenchi_programmati: bool,
    /// Domande a corewmctl per tema e configurazione: vale l'ultima.
    pub domande_tema: u64,
    pub domande_config: u64,
    /// Copie di schermo (wlr-screencopy) in attesa del prossimo disegno.
    pub copie: Vec<crate::screencopy::Copia>,
    /// Miniature di finestre chieste da IPC, disegnate al prossimo fotogramma.
    pub miniature: Vec<crate::screencopy::Miniatura>,
    /// Ambienti degli host nei titoli (contorno ed etichetta della barra).
    pub ambienti: crate::ambienti::Ambienti,
    /// Configurazione dei monitor (wlr-output-management).
    pub uscite: crate::uscite::StatoUscite,
    /// Tutti i monitor collegati, anche quelli spenti (fuori dallo spazio).
    pub uscite_note: Vec<Output>,
    /// Monitor che duplicano un altro: specchio → sorgente. Non stanno nello
    /// spazio (niente spazi di lavoro, niente puntatore): mostrano la sorgente.
    pub specchi: std::collections::HashMap<String, String>,
    /// Scelte generali sui monitor (principale, dove vanno i nuovi).
    pub monitor_generale: crate::uscite::Generale,
    /// Immagini dei nodi alle giunzioni, per lato, stato e colori.
    pub nodi: std::collections::HashMap<(usize, i32, bool, crate::tema::Colore, crate::tema::Colore), MemoryRenderBuffer>,
    /// Cursore chiesto dai client; da TTY lo disegna Core:WM.
    pub cursore: smithay::input::pointer::CursorImageStatus,
    /// Cursori con nome già disegnati: (forma, fase, scala×100) → immagine,
    /// misura in pixel, punta logica. Si svuota al cambio di tema o di scala.
    pub cursori: std::collections::HashMap<(smithay::input::pointer::CursorIcon, u8, u32), (MemoryRenderBuffer, (i32, i32), (f64, f64))>,
    /// Tasto dell'anello (dalla configurazione di Core:WM).
    pub tasto_anello: Option<crate::tasti::Combinazione>,
    /// Regole "fluttuanti" di corewm.toml (app_id o titolo, con * e ?).
    pub fluttuanti: Vec<String>,
    /// [regole]: dove e come si aprono le finestre di un'app.
    pub regole: Vec<Regola>,
    /// Posti chiesti una volta (ripristino della sessione): la prima finestra
    /// che corrisponde li usa, entro la scadenza.
    pub posti: Vec<(Regola, Instant)>,
    /// decorazioni = "next" in corewm.toml: la barra Next anche alle app
    /// che se ne disegnano una (libadwaita), come prima.
    pub decorazioni_next: bool,
    /// Dialoghi al centro dello schermo invece che agganciati alla finestra
    /// che li ha aperti (dialogs = "free").
    pub dialoghi_liberi: bool,
    /// Larghezza delle colonne nuove (frazione; 0 = automatica).
    pub larghezza_colonne: f64,
    /// Distanza tra le finestre (None = quella del tema) e dai bordi dello schermo.
    pub fessura_config: Option<i32>,
    pub margine: i32,
    /// Qualcosa (lo spessore di un contorno) chiede di ridisporre al prossimo giro.
    pub ridisponi: bool,
    /// scala di corewm.toml (None = automatica, dai DPI del monitor).
    pub scala_config: Option<f64>,
    /// La scala di corewm.toml è già stata letta una volta (i cambi dopo
    /// valgono per tutti i monitor).
    pub scala_letta: bool,
    /// Tema di icone della shell (QS_ICON_THEME); vuoto = quello del sistema.
    pub tema_icone: String,
    /// Intensità del gradiente delle decorazioni in % (corewm.toml gradiente).
    pub gradiente: u16,
    /// Lo stesso per i pulsanti delle barre (gradiente_pulsanti, o come gradiente).
    pub gradiente_pulsanti: u16,
    /// Durata delle animazioni delle finestre in ms (0 = spente).
    pub anim_ms: u32,
    /// Accessibilità ([accessibility]): lente, filtri, cursore, tasti, avviso visivo.
    pub a11y: crate::accessibilita::Accessibilita,
    /// Ingrandimento della lente (1 = niente).
    pub zoom: f64,
    /// Scatti della rotella per la lente (Super+Alt+rotella).
    pub scorri_zoom: f64,
    /// Il filtro colore scelto è acceso (Mod+Alt+C lo spegne e lo riaccende).
    pub filtro_acceso: bool,
    /// Tasti permanenti, lenti e antirimbalzo.
    pub tasti_a11y: crate::accessibilita::Tasti,
    /// Avviso visivo in corso (lampo dello schermo).
    pub lampo: Option<std::time::Instant>,
    /// Inizio dell'ultimo lampo (per non ripeterlo troppo in fretta).
    pub ultimo_lampo: Option<std::time::Instant>,
    /// Chiusure animate in attesa: finestra, inizio, richiesta già inviata.
    pub chiusure: Vec<(Window, std::time::Instant, bool)>,
    /// Finestre di cui fare l'istantanea al prossimo disegno (chiusura).
    pub istantanee_da_fare: Vec<u64>,
    pub istantanee: std::collections::HashMap<u64, crate::animazioni::Istantanea>,
    /// Finestre chiuse che svaniscono.
    pub fantasmi: Vec<crate::animazioni::Fantasma>,
    /// Vista delle finestre dello spazio (Super+Tab).
    pub esposizione: Option<crate::esposizione::Esposizione>,
    /// Vista delle finestre che si sta chiudendo (solo animazione).
    pub esposizione_uscente: Option<crate::esposizione::Esposizione>,
    /// Ultima scelta dell'ordine per applicazione nella vista.
    pub esposizione_per_app: bool,
    /// Lingua dell'interfaccia (per i pochi testi disegnati da ION).
    pub lingua: String,
    /// La shell va riavviata (cambio del tema di icone).
    pub riavvia_shell: bool,
    /// Id stabili delle strisce delle superfici (angoli delle finestre).
    pub id_fette: HashMap<(smithay::backend::renderer::element::Id, u32), smithay::backend::renderer::element::Id>,
    /// Disposizione di ogni spazio (Mod+T la cambia) e quella predefinita.
    pub disposizioni: HashMap<u32, Disposizione>,
    pub disposizione_predefinita: Disposizione,
    /// Colonne degli spazi a colonne (alla Niri).
    pub strisce: HashMap<u32, crate::colonne::Striscia>,
    /// Il puntatore è sul bordo di una fluttuante: lati (per il cursore).
    pub sul_bordo: Option<(i8, i8)>,
    /// Scorrimento accumulato con Super+rotella (touchpad e rotelle fini).
    pub scorri_colonne: f64,
    /// Pulsante della barra sotto il puntatore (finestra, parte, da quando:
    /// il suggerimento compare dopo un attimo) e pulsante tenuto premuto.
    pub sopra_pulsante: Option<(u64, crate::decor::Parte, Instant)>,
    pub premuto_pulsante: Option<(u64, crate::decor::Parte)>,
    /// Suggerimento disegnato: (testo, scala × 100), immagine, misura fisica.
    pub fumetto: Option<((String, u32), MemoryRenderBuffer, (i32, i32))>,
    /// Trascinamento (drag and drop) di un client in corso: l'icona che l'app
    /// ha dato, o il tipo di contenuto per l'elemento di Core:WM sotto il mouse.
    pub trascinamento: Option<TrascinamentoDnd>,
    /// Tasti premuti (ctrl, shift, alt) all'ultimo rilascio di un
    /// trascinamento, e quando: le app Qt su Wayland non li ricevono e li
    /// chiedono a ION (comando IPC dnd-mods) per scegliere copia, sposta o
    /// collega.
    pub ultimo_rilascio: Option<(bool, bool, bool, std::time::Instant)>,
    /// Elemento sotto il mouse già disegnato, per tipo.
    pub elemento_trascina: Option<(crate::decor::Trascinato, MemoryRenderBuffer)>,
    pub rilevatore: crate::tasti::Rilevatore,
    /// Ctrl+Super da soli: apre e chiude il nido.
    pub accordo: crate::tasti::Accordo,

    /// Tasto del volume tenuto premuto (tasto, giro della ripetizione).
    pub ripeti_volume: Option<(smithay::input::keyboard::Keysym, u32)>,
    pub annidato: bool,
    /// Backend DRM/KMS quando si parte da TTY o da un greeter.
    pub tty: Option<Box<crate::tty::Tty>>,
    /// Spazio mostrato da ogni uscita (per nome) e uscita con il fuoco.
    pub spazi_attivi: std::collections::HashMap<String, u32>,
    pub uscita_attiva: Option<String>,
    /// Ultima finestra usata in ogni spazio (id).
    pub ultima: std::collections::HashMap<u32, u64>,
    /// Contatore dei fuochi (Finestra::uso).
    pub giro_uso: u64,
    pub ipc: crate::ipc::Ipc,
    pub condivisione: crate::condivisione::Condivisione,
    /// Modalità sessione: la shell la riavvia il sorvegliante.
    pub sessione: bool,
    /// Modo greeter (corewm-seraph): un solo client, niente scorciatoie, IPC,
    /// XWayland né configurazione dell'utente; ION finisce con il client.
    pub greeter: bool,
    /// Sessione bloccata (ext-session-lock): superfici di sblocco per uscita.
    pub blocco: Option<Vec<(String, smithay::wayland::session_lock::LockSurface)>>,
    pub session_lock_state: smithay::wayland::session_lock::SessionLockManagerState,
    pub idle: smithay::wayland::idle_notify::IdleNotifierState<CoreWm>,
    pub idle_inhibit_state: smithay::wayland::idle_inhibit::IdleInhibitManagerState,
    /// Superfici che chiedono di non andare in inattività (video, presentazioni).
    pub inibitori: Vec<WlSurface>,
    /// swayidle avviato da ION in sessione, con il comando e i minuti usati.
    pub swayidle: Option<(std::process::Child, String, i64)>,
    pub shortcuts_inhibit_state: smithay::wayland::keyboard_shortcuts_inhibit::KeyboardShortcutsInhibitState,
    /// Da quando ogni superficie tiene la tastiera catturata: lo stile magenta
    /// compare dopo CATTURA_VISIBILE_MS, così un blocco aperto e chiuso subito
    /// (kitty a ogni Invio) non fa lampeggiare contorno ed etichetta.
    pub catture_da: std::collections::HashMap<smithay::reexports::wayland_server::backend::ObjectId, std::time::Instant>,
    pub pointer_constraints_state: smithay::wayland::pointer_constraints::PointerConstraintsState,
    pub relative_pointer_state: smithay::wayland::relative_pointer::RelativePointerManagerState,
    /// Gesture del touchpad inoltrate alle app (zoom a due dita).
    pub pointer_gestures_state: smithay::wayland::pointer_gestures::PointerGesturesState,
    pub dmabuf: Option<(
        smithay::wayland::dmabuf::DmabufState,
        smithay::wayland::dmabuf::DmabufGlobal,
    )>,
}

impl CoreWm {
    pub fn new(
        event_loop: &mut EventLoop<'static, Dati>,
        display: Display<Self>,
        modificatore: Modificatore,
        terminale: String,
        annidato: bool,
    ) -> Self {
        let dh = display.handle();
        let compositor_state = CompositorState::new::<Self>(&dh);
        let xdg_shell_state = XdgShellState::new::<Self>(&dh);
        let xdg_decoration_state = XdgDecorationState::new::<Self>(&dh);
        let kde_decoration_state = smithay::wayland::shell::kde::decoration::KdeDecorationState::new::<Self>(
            &dh,
            smithay::reexports::wayland_protocols_misc::server_decoration::server::org_kde_kwin_server_decoration_manager::Mode::Server,
        );
        let xdg_dialog_state = XdgDialogState::new::<Self>(&dh);
        let xdg_activation_state = XdgActivationState::new::<Self>(&dh);
        let xdg_foreign_state = XdgForeignState::new::<Self>(&dh);
        let layer_shell_state = WlrLayerShellState::new::<Self>(&dh);
        let shm_state = ShmState::new::<Self>(&dh, vec![]);
        let output_manager_state = OutputManagerState::new_with_xdg_output::<Self>(&dh);
        let mut seat_state = SeatState::new();
        let data_device_state = DataDeviceState::new::<Self>(&dh);
        let primary_selection_state = PrimarySelectionState::new::<Self>(&dh);
        // data-control serve ai gestori degli appunti (cliphist, wl-clipboard)
        let data_control_state = DataControlState::new::<Self, _>(&dh, Some(&primary_selection_state), |_| true);
        let foreign_toplevel_state = ForeignToplevelListState::new::<Self>(&dh);
        let viewporter_state = ViewporterState::new::<Self>(&dh);
        let fractional_scale_state = FractionalScaleManagerState::new::<Self>(&dh);
        let cursor_shape_state = CursorShapeManagerState::new::<Self>(&dh);
        let single_pixel_state = SinglePixelBufferState::new::<Self>(&dh);
        // campanello delle app (xdg-system-bell): avviso visivo dell'accessibilità
        smithay::wayland::xdg_system_bell::XdgSystemBellState::new::<Self>(&dh);
        let presentation_state = PresentationState::new::<Self>(&dh, 1 /* CLOCK_MONOTONIC */);

        let elenco_wlr = crate::elenco_wlr::ElencoWlr::new(&dh);
        crate::potenza_wlr::crea_globale(&dh);
        crate::screencopy::crea_globale(&dh);
        crate::uscite::crea_globale(&dh);
        // il blocco dello schermo è per i programmi dell'utente, non per quelli in sandbox
        let session_lock_state = smithay::wayland::session_lock::SessionLockManagerState::new::<Self, _>(&dh, |_| true);
        let idle = smithay::wayland::idle_notify::IdleNotifierState::<CoreWm>::new(&dh, event_loop.handle());
        let idle_inhibit_state = smithay::wayland::idle_inhibit::IdleInhibitManagerState::new::<Self>(&dh);
        let shortcuts_inhibit_state = smithay::wayland::keyboard_shortcuts_inhibit::KeyboardShortcutsInhibitState::new::<Self>(&dh);
        let pointer_constraints_state = smithay::wayland::pointer_constraints::PointerConstraintsState::new::<Self>(&dh);
        let relative_pointer_state = smithay::wayland::relative_pointer::RelativePointerManagerState::new::<Self>(&dh);
        let pointer_gestures_state = smithay::wayland::pointer_gestures::PointerGesturesState::new::<Self>(&dh);
        let mut seat: Seat<Self> = seat_state.new_wl_seat(&dh, "seat0");
        // tastiera: le variabili XKB_DEFAULT_* (le imposta corewm-session da localectl)
        let var = |n: &str, d: &str| std::env::var(n).unwrap_or_else(|_| d.to_string());
        let (layout, variante, opzioni, modello) = (
            var("XKB_DEFAULT_LAYOUT", "it"),
            var("XKB_DEFAULT_VARIANT", ""),
            var("XKB_DEFAULT_OPTIONS", ""),
            var("XKB_DEFAULT_MODEL", ""),
        );
        let xkb = XkbConfig {
            layout: &layout,
            variant: &variante,
            options: if opzioni.is_empty() { None } else { Some(opzioni.clone()) },
            model: &modello,
            ..Default::default()
        };
        seat.add_keyboard(xkb, 300, 30).unwrap();
        seat.add_pointer();

        let socket_name = Self::ascolta(display, event_loop);
        let tema = Tema::da_corewmctl().unwrap_or_default();
        let carattere = crate::tema::carica_carattere(&tema.carattere_titoli);
        if carattere.is_none() {
            tracing::warn!("nessun carattere trovato: le barre non avranno il titolo");
        }

        CoreWm {
            avvio: Instant::now(),
            socket_name,
            display_handle: dh,
            space: Space::default(),
            loop_signal: event_loop.get_signal(),
            ciclo: event_loop.handle(),
            compositor_state,
            xdg_shell_state,
            xdg_decoration_state,
            kde_decoration_state,
            xdg_dialog_state,
            xdg_activation_state,
            xdg_foreign_state,
            layer_shell_state,
            shm_state,
            output_manager_state,
            seat_state,
            data_device_state,
            primary_selection_state,
            data_control_state,
            foreign_toplevel_state,
            viewporter_state,
            fractional_scale_state,
            cursor_shape_state,
            single_pixel_state,
            presentation_state,
            popups: PopupManager::default(),
            seat,
            finestre: Vec::new(),
            tema,
            carattere,
            modificatore,
            terminale,
            terminale_fisso: false,
            rapporto: 0.55,
            trascina: None,
            bersaglio: None,
            aggancio: None,
            aggancio_vuoto: None,
            nido: None,
            attesa_nido: None,
            nomi_spazi: HashMap::new(),
            disposizioni_config: HashMap::new(),
            monitor_spazi: HashMap::new(),
            tasto_centrale: "always".into(),
            spazi_righe: true,
            indici_uscite: HashMap::new(),
            input: Default::default(),
            layout_tastiera: (Vec::new(), 0),
            attivazioni_concesse: Vec::new(),
            sbloccato_da: None,
            dispositivi: Vec::new(),
            led: smithay::reexports::input::Led::empty(),
            scorciatoie: Vec::new(),
            gesto: None,
            pizzico: None,
            velo_aggancio: SolidColorBuffer::default(),
            ultimo_clic: None,
            fuoco_livello: None,
            prossimo_id: 1,
            elenco_wlr,
            alimentazione: Default::default(),
            potenze_wlr: Vec::new(),
            velo_attenua: Default::default(),
            velo_lampo: Default::default(),
            velo_dissolvenza: Default::default(),
            dissolvenza: Default::default(),
            ultimi_elenchi: Instant::now(),
            elenchi_programmati: false,
            domande_tema: 0,
            domande_config: 0,
            copie: Vec::new(),
            miniature: Vec::new(),
            ambienti: Default::default(),
            uscite: Default::default(),
            uscite_note: Vec::new(),
            specchi: Default::default(),
            monitor_generale: crate::uscite::generale(),
            nodi: Default::default(),
            cursore: smithay::input::pointer::CursorImageStatus::default_named(),
            cursori: Default::default(),
            tasto_anello: None,
            fluttuanti: Vec::new(),
            regole: Vec::new(),
            posti: Vec::new(),
            decorazioni_next: false,
            dialoghi_liberi: false,
            larghezza_colonne: crate::colonne::LARGHEZZA_NUOVA,
            fessura_config: None,
            margine: 0,
            ridisponi: false,
            scala_config: None,
            scala_letta: false,
            tema_icone: "CoreHack-Neon".into(),
            anim_ms: crate::animazioni::NORMALI,
            a11y: Default::default(),
            zoom: 1.0,
            scorri_zoom: 0.0,
            filtro_acceso: true,
            tasti_a11y: Default::default(),
            lampo: None,
            ultimo_lampo: None,
            gradiente: 100,
            gradiente_pulsanti: 100,
            chiusure: Vec::new(),
            istantanee_da_fare: Vec::new(),
            istantanee: std::collections::HashMap::new(),
            fantasmi: Vec::new(),
            esposizione: None,
            esposizione_uscente: None,
            esposizione_per_app: false,
            lingua: std::env::var("LANG").unwrap_or_default().chars().take(2).collect(),
            riavvia_shell: false,
            id_fette: HashMap::new(),
            disposizioni: HashMap::new(),
            disposizione_predefinita: Disposizione::Colonne,
            strisce: HashMap::new(),
            sul_bordo: None,
            scorri_colonne: 0.0,
            sopra_pulsante: None,
            premuto_pulsante: None,
            fumetto: None,
            trascinamento: None,
            ultimo_rilascio: None,
            elemento_trascina: None,
            rilevatore: Default::default(),
            accordo: Default::default(),

            ripeti_volume: None,
            annidato,
            tty: None,
            spazi_attivi: Default::default(),
            uscita_attiva: None,
            ultima: Default::default(),
            giro_uso: 0,
            ipc: Default::default(),
            condivisione: Default::default(),
            sessione: false,
            greeter: false,
            blocco: None,
            session_lock_state,
            idle,
            idle_inhibit_state,
            inibitori: Vec::new(),
            swayidle: None,
            shortcuts_inhibit_state,
            catture_da: std::collections::HashMap::new(),
            pointer_constraints_state,
            relative_pointer_state,
            pointer_gestures_state,
            dmabuf: None,
        }
    }

    fn ascolta(display: Display<CoreWm>, event_loop: &mut EventLoop<'static, Dati>) -> OsString {
        let socket = ListeningSocketSource::new_auto().expect("impossibile creare il socket Wayland");
        let nome = socket.socket_name().to_os_string();
        let lh = event_loop.handle();
        lh.insert_source(socket, |stream, _, dati| {
            if let Err(e) = dati.display_handle.insert_client(stream, Arc::new(StatoCliente::default())) {
                tracing::warn!("client rifiutato: {e}");
            }
        })
        .expect("sorgente del socket");
        lh.insert_source(Generic::new(display, Interest::READ, Mode::Level), |_, display, dati| {
            // Sicurezza: il display non viene mai distrutto mentre il ciclo gira
            let _l = crate::state::Lento::nuovo("client Wayland");
            unsafe {
                display.get_mut().dispatch_clients(dati).unwrap();
            }
            Ok(PostAction::Continue)
        })
        .expect("sorgente del display");
        nome
    }

    // ------------------------------------------------------------ ricerche

    pub fn uscite(&self) -> Vec<Output> {
        self.space.outputs().cloned().collect()
    }

    /// L'uscita con il fuoco (quella dell'ultima finestra o dell'ultimo clic).
    pub fn uscita(&self) -> Option<Output> {
        let nome = self.uscita_attiva.as_deref();
        self.space
            .outputs()
            .find(|o| Some(o.name().as_str()) == nome)
            .or_else(|| self.space.outputs().next())
            .cloned()
    }

    pub fn uscita_in(&self, p: Point<f64, Logical>) -> Option<Output> {
        self.space.output_under(p).next().cloned()
    }

    pub fn indice(&self, w: &Window) -> Option<usize> {
        self.finestre.iter().position(|f| &f.window == w)
    }

    pub fn finestra(&self, w: &Window) -> Option<&Finestra> {
        self.finestre.iter().find(|f| &f.window == w)
    }

    pub fn finestra_mut(&mut self, w: &Window) -> Option<&mut Finestra> {
        self.finestre.iter_mut().find(|f| &f.window == w)
    }

    pub fn window_di(&self, superficie: &WlSurface) -> Option<Window> {
        self.finestre
            .iter()
            .find(|f| f.window.toplevel().map(|t| t.wl_surface() == superficie).unwrap_or(false))
            .map(|f| f.window.clone())
    }

    pub fn titolo(w: &Window) -> (String, String) {
        let Some(t) = w.toplevel() else { return Default::default() };
        with_states(t.wl_surface(), |s| {
            let d = s.data_map.get::<XdgToplevelSurfaceData>().unwrap().lock().unwrap();
            let mut app = d.app_id.clone().unwrap_or_default();
            // le app di Core:WM in Quickshell (Core:File, Morrigan) possono
            // dichiarare tutte org.quickshell: vale l'identità ricavata
            // all'avvio, e se manca quella del titolo
            if app == "org.quickshell" || app == "quickshell" || app.is_empty() {
                if let Some(AppIdCoreWm(a)) = s.data_map.get::<AppIdCoreWm>() {
                    app = a.clone();
                } else if let Some(a) = (!app.is_empty()).then(|| app_id_dal_titolo(d.title.as_deref().unwrap_or_default())).flatten() {
                    app = a.to_string();
                }
            }
            (d.title.clone().unwrap_or_default(), app)
        })
    }

    /// Area libera di un'uscita: meno le zone esclusive di barre e pannelli.
    pub fn area_di(&self, o: &Output) -> Rett {
        let geo = self.space.output_geometry(o).unwrap_or_default();
        let z = layer_map_for_output(o).non_exclusive_zone();
        // margine dai bordi dello schermo (Impostazioni), senza mangiarsi tutto
        let m = self.margine.clamp(0, (z.size.w.min(z.size.h) / 4).max(0));
        Rett::new(geo.loc.x + z.loc.x + m, geo.loc.y + z.loc.y + m, z.size.w - 2 * m, z.size.h - 2 * m)
    }

    /// Distanza tra le finestre: quella scelta nelle Impostazioni o del tema.
    pub fn fessura(&self) -> i32 {
        self.fessura_config.unwrap_or(self.tema.fessura).clamp(0, 64)
    }

    /// Area dell'uscita con il fuoco.
    pub fn area(&self) -> Rett {
        self.uscita().map(|o| self.area_di(&o)).unwrap_or_default()
    }

    /// Area del monitor che mostra lo spazio della finestra (non quello con
    /// il fuoco: la finestra può stare su un altro monitor).
    pub fn area_finestra(&self, w: &Window) -> Rett {
        self.finestra(w)
            .and_then(|f| self.uscita_di_spazio(f.spazio))
            .map(|o| self.area_di(&o))
            .unwrap_or_else(|| self.area())
    }

    // ------------------------------------------------------ spazi di lavoro

    /// Ogni uscita mostra uno spazio: alle nuove si dà il primo libero.
    /// Con le righe tutti i monitor mostrano lo stesso spazio, ognuno con la
    /// sua riga di finestre.
    fn assegna_spazi(&mut self) {
        // il monitor principale per primo: prende lo spazio 1 e il fuoco
        let mut nomi: Vec<String> = self.space.outputs().map(|o| o.name()).collect();
        if let Some(p) = self.primario().map(|o| o.name()) {
            nomi.sort_by_key(|n| *n != p);
        }
        for n in &nomi {
            if !self.indici_uscite.contains_key(n) {
                let libero = (0..).find(|k| !self.indici_uscite.values().any(|v| v == k)).unwrap_or(0);
                self.indici_uscite.insert(n.clone(), libero);
            }
        }
        self.spazi_attivi.retain(|n, _| nomi.contains(n));
        if self.spazi_righe {
            let attuale = self
                .uscita_attiva
                .as_ref()
                .and_then(|u| self.spazi_attivi.get(u))
                .or_else(|| self.spazi_attivi.values().next())
                .map(|k| numero(*k))
                .unwrap_or(1);
            for n in &nomi {
                let k = self.riga(attuale, n);
                self.spazi_attivi.insert(n.clone(), k);
            }
            // righe di monitor scollegati: le finestre passano alla riga dello
            // stesso spazio sul monitor principale
            if let Some(p) = nomi.first().cloned() {
                let presenti: Vec<u32> = nomi.iter().filter_map(|n| self.indici_uscite.get(n).copied()).collect();
                let mut spostate = false;
                for i in 0..self.finestre.len() {
                    let k = self.finestre[i].spazio;
                    if k == 0 || presenti.contains(&(k / RIGA)) {
                        continue;
                    }
                    self.finestre[i].spazio = self.riga(numero(k), &p);
                    spostate = true;
                }
                if spostate {
                    self.strisce.retain(|k, _| presenti.contains(&(k / RIGA)));
                }
            }
        } else {
            for n in nomi {
                if !self.spazi_attivi.contains_key(&n) {
                    // prima lo spazio legato a questo monitor, poi il primo libero
                    let legato = (1..=SPAZI)
                        .find(|k| self.monitor_spazi.get(k) == Some(&n) && !self.spazi_attivi.values().any(|v| v == k));
                    let libero = legato.or_else(|| (1..=SPAZI).find(|k| !self.spazi_attivi.values().any(|v| v == k))).unwrap_or(1);
                    self.spazi_attivi.insert(n, libero);
                }
            }
        }
        if self.uscita_attiva.as_ref().map(|n| !self.spazi_attivi.contains_key(n)).unwrap_or(true) {
            self.uscita_attiva = self.primario().map(|o| o.name());
        }
    }

    /// La riga dello spazio n sul monitor `uscita` (con "separati" è n).
    pub fn riga(&self, n: u32, uscita: &str) -> u32 {
        if !self.spazi_righe {
            return n;
        }
        n + RIGA * self.indici_uscite.get(uscita).copied().unwrap_or(0)
    }

    /// Il monitor di una riga: quello che la mostra o, con le righe, quello
    /// del suo indice anche se mostra un altro spazio.
    pub fn uscita_di_riga(&self, k: u32) -> Option<String> {
        if let Some(o) = self.uscita_di_spazio(k) {
            return Some(o.name());
        }
        if !self.spazi_righe {
            return None;
        }
        let i = k / RIGA;
        self.indici_uscite
            .iter()
            .find(|(n, v)| **v == i && self.space.outputs().any(|o| &o.name() == *n))
            .map(|(n, _)| n.clone())
    }

    /// L'area dove sta (o starebbe, se nascosta) una riga: il monitor che la
    /// mostra, quello della riga o il principale.
    pub fn area_di_riga(&self, k: u32) -> Option<Rett> {
        let o = self
            .uscita_di_spazio(k)
            .or_else(|| self.uscita_di_riga(k).and_then(|n| self.space.outputs().find(|o| o.name() == n).cloned()))
            .or_else(|| self.primario())?;
        Some(self.area_di(&o))
    }

    /// Numero dello spazio di lavoro mostrato dal monitor con il fuoco.
    pub fn numero_attivo(&self) -> u32 {
        numero(self.spazio_attivo())
    }

    /// Cambia il modo degli spazi ([spazi] monitor): le finestre restano sul
    /// monitor dove si vedono.
    pub fn imposta_spazi_righe(&mut self, si: bool) {
        if si == self.spazi_righe {
            return;
        }
        let attuale = self.numero_attivo();
        let mostrate: HashMap<u32, String> = self.spazi_attivi.iter().map(|(o, k)| (*k, o.clone())).collect();
        let primo = self.primario().map(|o| o.name()).unwrap_or_default();
        self.spazi_righe = si;
        for i in 0..self.finestre.len() {
            let k = self.finestre[i].spazio;
            if k == 0 {
                continue;
            }
            let o = mostrate.get(&k).cloned().unwrap_or_else(|| primo.clone());
            self.finestre[i].spazio = self.riga(numero(k), &o);
        }
        self.strisce.clear();
        self.ultima.clear();
        let fuoco = self.uscita_attiva.clone();
        self.spazi_attivi.clear();
        if let Some(o) = fuoco {
            let k = self.riga(attuale, &o);
            self.spazi_attivi.insert(o, k);
        }
        self.disponi();
    }

    // ------------------------------------------------------------ monitor

    /// Il monitor principale: quello scelto se è acceso, altrimenti il più a
    /// sinistra (in alto) tra quelli accesi.
    pub fn primario(&self) -> Option<Output> {
        let scelto = self.monitor_generale.primario.as_deref();
        self.space.outputs().find(|o| Some(o.name().as_str()) == scelto).cloned().or_else(|| {
            self.space
                .outputs()
                .min_by_key(|o| {
                    let l = o.current_location();
                    (l.x, l.y)
                })
                .cloned()
        })
    }

    /// Il monitor duplicato da questo (se è uno specchio).
    pub fn sorgente_specchio(&self, o: &Output) -> Option<Output> {
        let s = self.specchi.get(&o.name())?;
        self.space.outputs().find(|x| &x.name() == s).cloned()
    }

    /// Lo specchio mostra la sorgente intera: stessa posizione, e una scala
    /// che fa entrare la sua area logica nei pixel dello specchio.
    pub fn adatta_specchio(&self, specchio: &Output, sorgente: &Output) {
        let Some(geo) = self.space.output_geometry(sorgente) else { return };
        let Some(m) = specchio.current_mode() else { return };
        let (mut w, mut h) = (m.size.w as f64, m.size.h as f64);
        if matches!(specchio.current_transform(), Transform::_90 | Transform::_270 | Transform::Flipped90 | Transform::Flipped270) {
            std::mem::swap(&mut w, &mut h);
        }
        let scala = (w / geo.size.w.max(1) as f64).min(h / geo.size.h.max(1) as f64).clamp(0.1, 8.0);
        specchio.change_current_state(None, None, Some(smithay::output::Scale::Fractional(scala)), Some(geo.loc));
    }

    /// Mette a posto i monitor dopo un collegamento, uno scollegamento o un
    /// cambio: specchi senza sorgente tornano monitor normali (a destra),
    /// le scale degli specchi seguono le sorgenti, il principale perduto
    /// passa a un altro, e un monitor resta sempre acceso.
    pub fn ripara_uscite(&mut self) {
        let note: Vec<String> = self.uscite_note.iter().map(|o| o.name()).collect();
        self.specchi.retain(|s, _| note.contains(s));
        let orfani: Vec<String> = self
            .specchi
            .iter()
            .filter(|(s, src)| *s == *src || !self.space.outputs().any(|o| &o.name() == *src) || self.specchi.contains_key(*src))
            .map(|(s, _)| s.clone())
            .collect();
        for nome in orfani {
            self.specchi.remove(&nome);
            if let Some(o) = self.uscite_note.iter().find(|o| o.name() == nome).cloned() {
                tracing::info!("monitor {nome}: la sorgente dello specchio non c'è più, torna a estendere lo schermo");
                let pos = self.posto_libero(&o, crate::uscite::Nuovi::Destra);
                o.change_current_state(None, None, Some(smithay::output::Scale::Fractional(self.scala_per(&o))), Some(pos.into()));
                self.space.map_output(&o, pos);
            }
        }
        // due monitor sovrapposti (cambio di risoluzione, posizione ricordata
        // vecchia): dal principale in poi, chi copre un altro va accanto
        let mut ordine: Vec<Output> = self.space.outputs().cloned().collect();
        let p = self.primario().map(|o| o.name());
        ordine.sort_by_key(|o| {
            let l = o.current_location();
            (Some(o.name()) != p, l.x, l.y)
        });
        let mut messi: Vec<smithay::utils::Rectangle<i32, Logical>> = Vec::new();
        for o in ordine {
            let (w, h) = self.misura_logica(&o);
            let mut r = smithay::utils::Rectangle::<i32, Logical>::new(o.current_location(), (w, h).into());
            if messi.iter().any(|g| g.overlaps(r)) {
                let x = messi.iter().map(|g| g.loc.x + g.size.w).max().unwrap_or(0);
                let y = messi.iter().map(|g| g.loc.y).min().unwrap_or(0);
                tracing::info!("monitor {} sovrapposto a un altro: va a {x},{y}", o.name());
                r.loc = (x, y).into();
                o.change_current_state(None, None, None, Some(r.loc));
                self.space.map_output(&o, r.loc);
            }
            messi.push(r);
        }
        // niente buchi tra monitor vicini (il puntatore non li attraversa):
        // chi ha un vicino a sinistra (o sopra) ci si accosta
        for verticale in [false, true] {
            let mut v: Vec<Output> = self.space.outputs().cloned().collect();
            v.sort_by_key(|o| if verticale { o.current_location().y } else { o.current_location().x });
            for o in v {
                let Some(g) = self.space.output_geometry(&o) else { continue };
                let vicini: Vec<i32> = self
                    .space
                    .outputs()
                    .filter(|x| *x != &o)
                    .filter_map(|x| self.space.output_geometry(x))
                    .filter(|x| {
                        if verticale {
                            x.loc.x < g.loc.x + g.size.w && x.loc.x + x.size.w > g.loc.x && x.loc.y + x.size.h <= g.loc.y
                        } else {
                            x.loc.y < g.loc.y + g.size.h && x.loc.y + x.size.h > g.loc.y && x.loc.x + x.size.w <= g.loc.x
                        }
                    })
                    .map(|x| if verticale { x.loc.y + x.size.h } else { x.loc.x + x.size.w })
                    .collect();
                let Some(bordo) = vicini.into_iter().max() else { continue };
                let attuale = if verticale { g.loc.y } else { g.loc.x };
                if bordo < attuale {
                    let pos: Point<i32, Logical> = if verticale { (g.loc.x, bordo).into() } else { (bordo, g.loc.y).into() };
                    tracing::info!("monitor {}: chiuso il buco, va a {},{}", o.name(), pos.x, pos.y);
                    o.change_current_state(None, None, None, Some(pos));
                    self.space.map_output(&o, pos);
                }
            }
        }
        // l'insieme dei monitor comincia da 0,0 (alcune app e Xwayland lo danno per scontato)
        let geos: Vec<_> = self.space.outputs().filter_map(|o| self.space.output_geometry(o)).collect();
        if let (Some(mx), Some(my)) = (geos.iter().map(|g| g.loc.x).min(), geos.iter().map(|g| g.loc.y).min()) {
            if (mx, my) != (0, 0) {
                for o in self.space.outputs().cloned().collect::<Vec<_>>() {
                    let l = o.current_location();
                    let pos: Point<i32, Logical> = (l.x - mx, l.y - my).into();
                    o.change_current_state(None, None, None, Some(pos));
                    self.space.map_output(&o, pos);
                }
            }
        }
        // mai senza un monitor nello spazio
        if self.space.outputs().next().is_none() {
            if let Some(o) = self.uscite_note.first().cloned() {
                tracing::warn!("nessun monitor attivo: uso {}", o.name());
                self.specchi.remove(&o.name());
                self.space.map_output(&o, (0, 0));
                crate::tty::accendi(self, &o, true);
            }
        }
        for (s, src) in self.specchi.clone() {
            let (Some(o), Some(sorg)) = (
                self.uscite_note.iter().find(|o| o.name() == s).cloned(),
                self.space.outputs().find(|o| o.name() == src).cloned(),
            ) else {
                continue;
            };
            self.adatta_specchio(&o, &sorg);
        }
        for o in self.uscite_note.clone() {
            layer_map_for_output(&o).arrange();
        }
        self.disponi();
    }

    /// Dove mettere un monitor che si aggiunge agli altri: accanto al blocco
    /// dei monitor accesi, dal lato scelto.
    pub fn posto_libero(&self, o: &Output, lato: crate::uscite::Nuovi) -> (i32, i32) {
        use crate::uscite::Nuovi;
        let geos: Vec<_> = self.space.outputs().filter(|x| *x != o).filter_map(|x| self.space.output_geometry(x)).collect();
        if geos.is_empty() {
            return (0, 0);
        }
        let (w, h) = self.misura_logica(o);
        let min_x = geos.iter().map(|g| g.loc.x).min().unwrap_or(0);
        let max_x = geos.iter().map(|g| g.loc.x + g.size.w).max().unwrap_or(0);
        let min_y = geos.iter().map(|g| g.loc.y).min().unwrap_or(0);
        let max_y = geos.iter().map(|g| g.loc.y + g.size.h).max().unwrap_or(0);
        match lato {
            Nuovi::Sinistra => (min_x - w, min_y),
            Nuovi::Sopra => (min_x, min_y - h),
            Nuovi::Sotto => (min_x, max_y),
            _ => (max_x, min_y),
        }
    }

    /// Misura logica di un monitor (modo, rotazione e scala).
    pub fn misura_logica(&self, o: &Output) -> (i32, i32) {
        let Some(m) = o.current_mode() else { return (1920, 1080) };
        let s = o.current_scale().fractional_scale().max(0.1);
        let (mut w, mut h) = (m.size.w, m.size.h);
        if matches!(o.current_transform(), Transform::_90 | Transform::_270 | Transform::Flipped90 | Transform::Flipped270) {
            std::mem::swap(&mut w, &mut h);
        }
        ((w as f64 / s).round() as i32, (h as f64 / s).round() as i32)
    }

    /// Una posizione che si sovrappone a un altro monitor acceso non va bene.
    pub fn si_sovrappone(&self, o: &Output, pos: (i32, i32)) -> bool {
        let (w, h) = self.misura_logica(o);
        let r = smithay::utils::Rectangle::<i32, Logical>::new(pos.into(), (w, h).into());
        self.space.outputs().filter(|x| *x != o).filter_map(|x| self.space.output_geometry(x)).any(|g| g.overlaps(r))
    }

    /// Affianca i monitor accesi (non specchi) dal principale in poi, in
    /// orizzontale o in verticale, senza spazi tra loro.
    pub fn affianca_uscite(&mut self, verticale: bool) {
        let mut v: Vec<Output> = self.space.outputs().cloned().collect();
        let p = self.primario().map(|o| o.name());
        v.sort_by_key(|o| {
            let l = o.current_location();
            (Some(o.name()) != p, if verticale { (l.y, l.x) } else { (l.x, l.y) })
        });
        let mut c = 0;
        let cambi: Vec<crate::uscite::Cambio> = v
            .iter()
            .map(|o| {
                let (w, h) = self.misura_logica(o);
                let pos = if verticale { (0, c) } else { (c, 0) };
                c += if verticale { h } else { w };
                crate::uscite::Cambio { nome: o.name(), attivo: true, posizione: Some(pos), ..Default::default() }
            })
            .collect();
        self.applica_uscite(&cambi, false, true);
    }

    /// Cambia il monitor principale (e lo ricorda).
    pub fn imposta_primario(&mut self, nome: Option<String>) {
        self.monitor_generale.primario = nome;
        crate::uscite::salva_generale(&self.monitor_generale);
        self.aggiorna_elenchi();
    }

    pub fn imposta_nuovi(&mut self, n: crate::uscite::Nuovi) {
        self.monitor_generale.nuovi = n;
        crate::uscite::salva_generale(&self.monitor_generale);
    }

    pub fn spazio_attivo(&self) -> u32 {
        self.uscita().and_then(|o| self.spazi_attivi.get(&o.name()).copied()).unwrap_or(1)
    }

    pub fn uscita_di_spazio(&self, n: u32) -> Option<Output> {
        let nome = self.spazi_attivi.iter().find(|(_, v)| **v == n).map(|(k, _)| k.clone())?;
        self.space.outputs().find(|o| o.name() == nome).cloned()
    }

    pub fn visibile(&self, n: u32) -> bool {
        self.spazi_attivi.values().any(|v| *v == n)
    }

    /// L'ultima finestra usata in uno spazio (o l'ultima aperta).
    pub fn preferita(&self, n: u32) -> Option<Window> {
        let id = self.ultima.get(&n).copied();
        self.finestre
            .iter()
            .find(|f| Some(f.id) == id && f.spazio == n && !f.minimizzata)
            .map(|f| f.window.clone())
            .or_else(|| self.usata_prima(n, None))
    }

    /// La finestra a cui torna il fuoco nello spazio n: il genitore (un
    /// dialogo chiuso torna alla sua finestra), poi la più recente per uso,
    /// poi l'ultima aperta.
    pub fn usata_prima(&self, n: u32, genitore: Option<&WlSurface>) -> Option<Window> {
        let candidate = || self.finestre.iter().filter(|f| f.spazio == n && !f.minimizzata);
        if let Some(g) = genitore {
            if let Some(f) = candidate().find(|f| f.window.toplevel().map(|t| t.wl_surface() == g).unwrap_or(false)) {
                return Some(f.window.clone());
            }
        }
        candidate()
            .enumerate()
            .max_by_key(|(i, f)| (f.uso, *i))
            .map(|(_, f)| f.window.clone())
    }

    /// Va allo spazio n: se è già su un'altra uscita ci si sposta là,
    /// altrimenti lo si mostra sull'uscita con il fuoco.
    pub fn vai(&mut self, n: u32) {
        if n == 0 || n > SPAZI_MAX {
            return;
        }
        // dove erano gli spazi e le finestre: le righe scorrono in verticale
        // vista delle finestre aperta (anche dai gesti di Core:handy): si
        // riapre sulle finestre del nuovo spazio
        let vista = self.esposizione.is_some();
        if vista {
            self.esposizione = None;
            self.esposizione_uscente = None;
        }
        let prima_spazi = self.spazi_attivi.clone();
        let prima: HashMap<u64, (Rett, u32)> =
            (0..self.finestre.len()).map(|i| (self.finestre[i].id, (self.tessera_visibile(i), self.finestre[i].spazio))).collect();
        self.vai_dentro(n);
        self.scorri_righe(&prima_spazi, &prima);
        if vista {
            self.alterna_esposizione();
        }
    }

    /// Cambio di spazio animato: la riga di prima esce verso l'alto (o il
    /// basso) e quella nuova entra dalla parte opposta, come in Niri.
    fn scorri_righe(&mut self, prima_spazi: &HashMap<String, u32>, prima: &HashMap<u64, (Rett, u32)>) {
        if self.anim_ms == 0 || self.nido.is_some() || self.esposizione.is_some() {
            return;
        }
        let ora = std::time::Instant::now();
        let fine = ora + std::time::Duration::from_millis(self.anim_ms as u64);
        let mut cambiato = false;
        let attivi: Vec<(String, u32)> = self.spazi_attivi.iter().map(|(o, k)| (o.clone(), *k)).collect();
        for (uscita, nuovo) in attivi {
            let Some(&vecchio) = prima_spazi.get(&uscita) else { continue };
            if vecchio == nuovo || vecchio == 0 {
                continue;
            }
            let Some(o) = self.space.outputs().find(|o| o.name() == uscita).cloned() else { continue };
            let h = self.space.output_geometry(&o).map(|g| g.size.h).unwrap_or(0);
            if h <= 0 {
                continue;
            }
            let verso = if numero(nuovo) > numero(vecchio) { 1 } else { -1 };
            for f in self.finestre.iter_mut() {
                if !f.verificata || f.minimizzata {
                    continue;
                }
                if f.spazio == vecchio && !f.fuori_vista {
                    // esce: resta in scena fino alla fine, spostata di una schermata
                    let da = prima.get(&f.id).map(|x| x.0).unwrap_or(f.tessera);
                    f.scivola = Some((-verso * h, fine, uscita.clone()));
                    f.moto.da = Some((da, ora));
                    cambiato = true;
                } else if f.spazio == nuovo && !f.fuori_vista {
                    // entra: dalla schermata accanto; da dove stava se usciva
                    // o se è la finestra portata con sé (Mod+Shift+numero)
                    let usciva = f.scivola.take().map(|x| x.1 > ora).unwrap_or(false);
                    let portata = prima.get(&f.id).map(|x| x.1 == vecchio).unwrap_or(false);
                    let da = match prima.get(&f.id) {
                        Some((r, _)) if usciva || portata => *r,
                        _ => Rett::new(f.tessera.x, f.tessera.y + verso * h, f.tessera.w, f.tessera.h),
                    };
                    f.moto.da = Some((da, ora));
                    cambiato = true;
                }
            }
        }
        if cambiato {
            self.disponi_senza_moto();
        }
    }

    fn vai_dentro(&mut self, n: u32) {
        if self.spazi_righe {
            // lo stesso spazio su tutti i monitor, ognuno con la sua riga
            let nomi: Vec<String> = self.space.outputs().map(|o| o.name()).collect();
            for o in nomi {
                let k = self.riga(n, &o);
                self.spazi_attivi.insert(o, k);
            }
            self.disponi();
            let qui = self.uscita_attiva.clone().unwrap_or_default();
            let w = self.preferita(self.riga(n, &qui)).or_else(|| {
                let righe: Vec<u32> = self.spazi_attivi.values().copied().collect();
                righe.into_iter().find_map(|k| self.preferita(k))
            });
            if self.fuoco_livello.is_none() {
                self.imposta_fuoco(w);
            }
            return;
        }
        if let Some(o) = self.uscita_di_spazio(n) {
            self.uscita_attiva = Some(o.name());
        } else if let Some(o) = self
            .monitor_spazi
            .get(&n)
            .and_then(|m| self.space.outputs().find(|o| &o.name() == m).cloned())
        {
            // lo spazio ha un suo monitor (Impostazioni → Spazi di lavoro)
            self.spazi_attivi.insert(o.name(), n);
            self.uscita_attiva = Some(o.name());
        } else if let Some(o) = self.uscita() {
            self.spazi_attivi.insert(o.name(), n);
        }
        self.disponi();
        let w = self.preferita(n);
        if self.fuoco_livello.is_none() {
            self.imposta_fuoco(w);
        }
    }

    /// Porta la finestra attiva nello spazio n e la segue.
    pub fn sposta_in(&mut self, n: u32) {
        if n == 0 || n > SPAZI_MAX {
            return;
        }
        let Some(w) = self.attiva().map(|w| self.radice_dialogo(&w)) else {
            self.vai(n);
            return;
        };
        // con le righe la finestra resta sul suo monitor
        let k = match self.finestra(&w).and_then(|f| self.uscita_di_spazio(f.spazio)) {
            Some(o) => self.riga(n, &o.name()),
            None => self.riga(n, &self.uscita_attiva.clone().unwrap_or_default()),
        };
        if let Some(f) = self.finestra_mut(&w) {
            f.spazio = k;
            let id = f.id;
            self.ultima.insert(k, id);
        }
        self.vai(n);
    }

    // -------------------------------------------------------- disposizione

    /// Ricalcola le tessere di ogni uscita e manda le dimensioni ai client.
    /// Le finestre degli spazi non visibili escono dalla scena.
    pub fn disponi(&mut self) {
        // dove si vedono ora le finestre: se cambia, scivolano al nuovo posto
        let prima: Vec<(u64, Rett, Rett, bool, u32)> = (0..self.finestre.len())
            .map(|i| {
                let f = &self.finestre[i];
                let visibile = f.verificata && !f.minimizzata && !f.fuori_vista && f.tessera.w > 1 && self.visibile(f.spazio);
                (f.id, f.tessera, self.tessera_visibile(i), visibile, f.spazio)
            })
            .collect();
        self.disponi_senza_moto();
        // durante un trascinamento la finestra segue il mouse senza ritardi
        if self.anim_ms > 0 && self.trascina.is_none() {
            // un dialogo agganciato scorre con la colonna della sua finestra
            let agganciate: Vec<u64> =
                (0..self.finestre.len()).filter(|&i| self.agganciata(i).is_some()).map(|i| self.finestre[i].id).collect();
            let ora = std::time::Instant::now();
            let durata = std::time::Duration::from_millis(self.anim_ms as u64);
            let mut uscenti = false;
            for (id, finale, r, visibile, spazio) in prima {
                let riga_visibile = self.visibile(spazio);
                if let Some(f) = self.finestre.iter_mut().find(|f| f.id == id) {
                    let stessa_riga = f.spazio == spazio && riga_visibile && !f.minimizzata && !f.schermo_intero && f.moto.scomparsa.is_none();
                    let dopo_visibile = !f.minimizzata && !f.fuori_vista && !f.schermo_intero;
                    let nella_riga = !f.fluttuante || agganciate.contains(&f.id);
                    if visibile {
                        // solo se il posto è cambiato davvero: una disposizione
                        // rifatta uguale non riparte da capo
                        if dopo_visibile && f.tessera != finale && f.moto.scomparsa.is_none() {
                            f.moto.da = Some((r, ora));
                        } else if f.fuori_vista && stessa_riga && f.tessera != finale && nella_riga {
                            // esce dalla vista scorrendo con la riga: resta in
                            // scena per l'animazione, poi esce
                            f.moto.da = Some((r, ora));
                            f.uscente_fino = Some(ora + durata);
                            uscenti = true;
                        }
                    } else if dopo_visibile && stessa_riga && nella_riga && finale.w > 1 && f.tessera != finale {
                        // entra nella vista: parte dal suo posto nella riga di
                        // prima, così tutta la riga scorre insieme
                        f.moto.da = Some((finale, ora));
                    }
                }
            }
            if uscenti {
                // le uscenti tornano in scena fino alla fine dello scorrimento
                self.disponi_senza_moto();
            }
        }
    }

    pub(crate) fn disponi_senza_moto(&mut self) {
        self.assegna_spazi();
        self.allinea_dialoghi();
        // map_element porta in cima: si ricorda l'ordine per ripristinarlo
        let ordine: Vec<Window> = self.space.elements().cloned().collect();
        // le righe mostrate, poi quelle nascoste: anche queste hanno le tessere
        // al loro posto, così le miniature del nido sono giuste
        let mut righe: Vec<(u32, Rett)> = Vec::new();
        for o in self.uscite() {
            if let Some(n) = self.spazi_attivi.get(&o.name()).copied() {
                righe.push((n, self.area_di(&o)));
            }
        }
        let mut nascoste: Vec<u32> = self.finestre.iter().map(|f| f.spazio).filter(|k| *k > 0 && !self.visibile(*k)).collect();
        nascoste.sort_unstable();
        nascoste.dedup();
        for k in nascoste {
            if let Some(a) = self.area_di_riga(k) {
                righe.push((k, a));
            }
        }
        for (n, area) in righe {
            let colonne = self.disposizione_di(n) == Disposizione::Colonne;
            let affiancate: Vec<usize> =
                (0..self.finestre.len())
                    // le massimizzate non occupano una tessera: le altre restano
                    // disposte sotto di loro come se non ci fossero
                    .filter(|&i| {
                        let f = &self.finestre[i];
                        // a colonne una massimizzata è una colonna piena della
                        // striscia (scorre con le altre, come in Niri)
                        !f.fluttuante && !f.minimizzata && (!f.massimizzata || colonne) && f.spazio == n
                    })
                    .collect();
            for &i in &affiancate {
                self.finestre[i].fuori_vista = false;
            }
            match self.disposizione_di(n) {
                Disposizione::Pila => {
                    let pesi: Vec<f64> = affiancate.iter().map(|&i| self.finestre[i].peso).collect();
                    let rett = layout::disponi_pesi(area, &pesi, self.fessura(), self.rapporto);
                    for (i, r) in affiancate.iter().zip(rett) {
                        self.finestre[*i].tessera = r;
                    }
                }
                Disposizione::Colonne => {
                    let ids: Vec<u64> = affiancate.iter().map(|&i| self.finestre[i].id).collect();
                    // un dialogo agganciato porta in vista la sua finestra
                    let fuoco = self.id_attiva().filter(|id| ids.contains(id));
                    let pesi: HashMap<u64, f64> = affiancate.iter().map(|&i| (self.finestre[i].id, self.finestre[i].peso)).collect();
                    let fessura = self.fessura();
                    let larghezza_nuova = self.larghezza_colonne;
                    let massime: Vec<u64> = affiancate.iter().filter(|&&i| self.finestre[i].massimizzata).map(|&i| self.finestre[i].id).collect();
                    let s = self.strisce.entry(n).or_default();
                    s.allinea_con(&ids, fuoco, larghezza_nuova);
                    // le massimizzate sono colonne piene, da sole (anche se lo
                    // erano già prima di passare dalla pila alle colonne)
                    for id in massime {
                        if s.colonna_di(id).map(|k| s.colonne[k].finestre.len() > 1).unwrap_or(false) {
                            s.estrai(id);
                        }
                        if let Some(k) = s.colonna_di(id) {
                            s.colonne[k].piena = true;
                        }
                    }
                    let rett = s.disponi(area, fessura, &|id| pesi.get(&id).copied().unwrap_or(1.0));
                    for (id, r, visibile) in rett {
                        if let Some(f) = self.finestre.iter_mut().find(|f| f.id == id) {
                            f.tessera = r;
                            let uscente = f.uscente_fino.map(|t| t > std::time::Instant::now()).unwrap_or(false);
                            f.fuori_vista = !visibile && !uscente;
                        }
                    }
                }
            }
        }
        // spazi con finestre massimizzate: si sta sopra in ordine d'uso, anche
        // le tessere (altrimenti resterebbero nascoste). Conta l'uso e non il
        // fuoco: un menu, una linguetta o un dialogo prendono la tastiera, e
        // la tessera non deve finire per questo sotto l'altra
        let attiva_ora = self.attiva();
        let con_massimizzate: Vec<u32> = self
            .finestre
            .iter()
            .filter(|f| f.massimizzata && !f.minimizzata && (f.fluttuante || self.disposizione_di(f.spazio) != Disposizione::Colonne))
            .map(|f| f.spazio)
            .collect();
        let mut in_testa: Vec<(u64, Window)> = self
            .finestre
            .iter()
            .filter(|f| con_massimizzate.contains(&f.spazio) && !f.minimizzata && (f.fluttuante || self.copre_massimizzate(f)))
            // mai usata: appena aperta, resta davanti
            .map(|f| (if f.uso == 0 { u64::MAX } else { f.uso }, f.window.clone()))
            .collect();
        in_testa.sort_by_key(|(uso, _)| *uso);
        // i genitori prima: i dialoghi agganciati prendono il posto da loro
        for i in self.genitori_prima() {
            let genitore = self.agganciata(i);
            if self.finestre[i].fluttuante {
                self.finestre[i].fuori_vista = genitore
                    .map(|p| &self.finestre[p])
                    .map(|p| p.fuori_vista && !p.massimizzata && !p.schermo_intero)
                    .unwrap_or(false);
            }
            // fuori dalla vista della striscia (a colonne anche una massimizzata)
            let sopra_striscia = self.finestre[i].massimizzata && self.disposizione_di(self.finestre[i].spazio) != Disposizione::Colonne;
            let fuori = self.finestre[i].fuori_vista && !sopra_striscia && !self.finestre[i].schermo_intero;
            // una finestra che si sta riducendo nella barra resta in scena
            // fino alla fine dell'animazione, alla sua ultima tessera
            let riducente = self.finestre[i].minimizzata && self.finestre[i].moto.riduzione.is_some() && self.visibile(self.finestre[i].spazio);
            if riducente {
                continue;
            }
            // esce scorrendo con la sua riga: resta in scena, spostata
            let scivola = self.finestre[i].scivola.clone().filter(|(_, t, _)| *t > std::time::Instant::now());
            if (!self.visibile(self.finestre[i].spazio) && scivola.is_none()) || self.finestre[i].minimizzata || fuori {
                // massimizzata in una riga nascosta: la tessera giusta serve
                // alla miniatura del nido
                if sopra_striscia && !self.visibile(self.finestre[i].spazio) {
                    if let Some(a) = self.area_di_riga(self.finestre[i].spazio) {
                        let s = self.fessura();
                        self.finestre[i].tessera = Rett::new(a.x + s, a.y + s, a.w - 2 * s, a.h - 2 * s);
                    }
                }
                let w = self.finestre[i].window.clone();
                self.space.unmap_elem(&w);
                continue;
            }
            if self.finestre[i].fluttuante {
                if let Some(mut g) = self.finestre[i].geo_fluttuante {
                    // fuori dal suo monitor (monitor spostato, scollegato o
                    // cambiato di risoluzione): torna al centro di quello attuale
                    let trascinata = self.trascina.as_ref().map(|t| t.window == self.finestre[i].window).unwrap_or(false);
                    if let Some(o) = self.uscita_di_spazio(self.finestre[i].spazio).filter(|_| !trascinata) {
                        let a = self.area_di(&o);
                        let dentro = g.x < a.x + a.w - 40 && g.x + g.w > a.x + 40 && g.y < a.y + a.h - 20 && g.y >= a.y - 10;
                        if !dentro {
                            g = Rett::new(0, 0, g.w.min(a.w), g.h.min(a.h)).centrato_in(&a);
                            self.finestre[i].geo_fluttuante = Some(g);
                        }
                        // agganciato: in alto al centro della sua finestra
                        // (senza lo scorrimento del cambio di spazio, che si
                        // somma dopo)
                        if let Some(p) = genitore {
                            let mut posto = self.attacco(p);
                            if let Some((dy, _, _)) = self.finestre[p].scivola.as_ref().filter(|(_, t, _)| *t > std::time::Instant::now()) {
                                posto.y -= dy;
                            }
                            g = crate::dialoghi::posto(posto, a, g);
                            self.finestre[i].geo_fluttuante = Some(g);
                        }
                    }
                    self.finestre[i].tessera = g;
                }
            }
            // schermo intero: tutto il monitor; massimizzata: tutta l'area libera
            let uscita = self.uscita_di_spazio(self.finestre[i].spazio).or_else(|| {
                let nome = scivola.as_ref().map(|x| x.2.clone())?;
                self.space.outputs().find(|o| o.name() == nome).cloned()
            });
            if let Some(o) = uscita {
                if self.finestre[i].schermo_intero {
                    let g = self.space.output_geometry(&o).unwrap_or_default();
                    self.finestre[i].tessera = Rett::new(g.loc.x, g.loc.y, g.size.w, g.size.h);
                } else if self.finestre[i].massimizzata && (self.finestre[i].fluttuante || self.disposizione_di(self.finestre[i].spazio) != Disposizione::Colonne) {
                    let a = self.area_di(&o);
                    let s = self.fessura();
                    self.finestre[i].tessera = Rett::new(a.x + s, a.y + s, a.w - 2 * s, a.h - 2 * s);
                }
            }
            if let Some((dy, _, _)) = scivola {
                self.finestre[i].tessera.y += dy;
            }
            let f = &self.finestre[i];
            let corpo = f.corpo();
            if let Some(t) = f.window.toplevel() {
                let affiancata = !f.fluttuante && !f.schermo_intero && !f.massimizzata;
                let (intero, massima) = (f.schermo_intero, f.massimizzata);
                // dialogo appena dichiarato: la misura la sceglie il client
                let sua = f.fluttuante && f.geo_fluttuante.is_none() && !intero && !massima;
                t.with_pending_state(|s| {
                    s.size = if sua { None } else { Some(Size::from((corpo.w, corpo.h))) };
                    for st in [
                        xdg_toplevel::State::TiledLeft,
                        xdg_toplevel::State::TiledRight,
                        xdg_toplevel::State::TiledTop,
                        xdg_toplevel::State::TiledBottom,
                    ] {
                        if affiancata {
                            s.states.set(st);
                        } else {
                            s.states.unset(st);
                        }
                    }
                    for (st, si) in [(xdg_toplevel::State::Fullscreen, intero), (xdg_toplevel::State::Maximized, massima)] {
                        if si {
                            s.states.set(st);
                        } else {
                            s.states.unset(st);
                        }
                    }
                });
                if t.is_initial_configure_sent() {
                    t.send_pending_configure();
                }
            }
            // piani: tessere, sopra le fluttuanti e le massimizzate, sopra tutto lo
            // schermo intero e, ancora sopra, i suoi dialoghi
            let figlio_di_intero = f
                .window
                .toplevel()
                .and_then(|_| self.genitore_di(f))
                .and_then(|p| self.finestre.iter().find(|g| g.window.toplevel().map(|t| t.wl_surface() == &p).unwrap_or(false)))
                .map(|g| g.schermo_intero)
                .unwrap_or(false);
            f.window.override_z_index(if figlio_di_intero {
                Z_SOPRA_INTERO
            } else if f.schermo_intero {
                Z_SCHERMO_INTERO
            } else if f.fluttuante
                || (f.massimizzata && self.disposizione_di(f.spazio) != Disposizione::Colonne)
                || in_testa.iter().any(|(_, w)| w == &f.window)
            {
                Z_FLUTTUANTI
            } else {
                Z_TESSERE
            });
            // lo Space vuole la posizione della geometria della finestra (senza
            // le ombre delle app con decorazioni proprie, come GTK4): il margine
            // lo toglie lui al momento del disegno
            self.space.map_element(f.window.clone(), (corpo.x, corpo.y), false);
        }
        for w in &ordine {
            if self.space.elements().any(|e| e == w) {
                self.space.raise_element(w, false);
            }
        }
        // con finestre massimizzate vale l'ordine d'uso; la fluttuante con il
        // fuoco resta in cima al suo piano anche se era appena tornata in vista
        let fluttuante_attiva = attiva_ora.filter(|w| self.finestra(w).map(|f| f.fluttuante).unwrap_or(false));
        for w in in_testa.iter().map(|(_, w)| w).chain(fluttuante_attiva.iter()) {
            if self.space.elements().any(|e| e == w) {
                self.space.raise_element(w, false);
            }
        }
        self.ordina_dialoghi();
        self.aggiorna_scala_superfici();
    }

    /// La finestra si disegna la barra da sé? Con decorazioni = "next" mai;
    /// altrimenti se l'ha chiesto (modo client) o se non ha usato nessun
    /// protocollo delle decorazioni, tranne le finestre X11 di
    /// xwayland-satellite, che una barra propria non ce l'hanno.
    pub fn vuole_csd(&self, w: &Window) -> bool {
        let Some(f) = self.finestra(w) else { return false };
        // le finestre della shell (Impostazioni, opzioni) hanno sempre la barra Next
        if self.decorazioni_next || CoreWm::titolo(w).0.starts_with("Core:WM — ") {
            return false;
        }
        match f.decorazione {
            Decorazione::Server => false,
            Decorazione::Client => true,
            Decorazione::Ignota => !self.da_xwayland(w),
        }
    }

    /// Finestra X11 senza classe (WM_CLASS): splash e finestre di servizio,
    /// come lo splash di LibreOffice con le versioni di xwayland-satellite
    /// che non passano le misure minime e massime. Va fluttuante con la sua
    /// misura: in tessera l'app ripeterebbe l'immagine per riempirla.
    pub fn x11_senza_classe(&self, w: &Window) -> bool {
        let (_, app) = CoreWm::titolo(w);
        app.trim().is_empty() && self.da_xwayland(w)
    }

    /// Il processo del client della finestra (SO_PEERCRED del socket Wayland):
    /// per Core:WM i terminali sganciabili (ptscry) si riconoscono dal pid.
    pub fn pid_di(&self, w: &Window) -> Option<i32> {
        let t = w.toplevel()?;
        let client = t.wl_surface().client()?;
        client.get_credentials(&self.display_handle).ok().map(|c| c.pid)
    }

    /// Ping ai client delle finestre (dal timer di un secondo): ogni
    /// PING_OGNI un ping per client; senza risposta entro PING_ATTESA il
    /// client non risponde (lo dice l'IPC, la barra lo mostra). Un ping in
    /// sospeso non si ripete: smithay lo rifiuta.
    pub fn controlla_ping(&mut self) {
        use std::cell::RefCell;
        let ora = std::time::Instant::now();
        let mut visti: Vec<smithay::wayland::shell::xdg::ShellClient> = Vec::new();
        for f in &self.finestre {
            let Some(t) = f.window.toplevel() else { continue };
            let c = t.client();
            if visti.contains(&c) {
                continue;
            }
            // la decisione dentro i dati del client; il ping fuori (send_ping
            // prende lo stesso lock)
            let manda = c
                .with_data(|m| {
                    m.insert_if_missing(|| RefCell::new(PingStato::default()));
                    let mut p = m.get::<RefCell<PingStato>>().unwrap().borrow_mut();
                    match p.inviato {
                        Some(t0) => {
                            if ora.duration_since(t0) > PING_ATTESA {
                                p.muto = true;
                            }
                            false
                        }
                        None => p.risposta.is_none_or(|r| ora.duration_since(r) >= PING_OGNI),
                    }
                })
                .unwrap_or(false);
            if manda {
                // anche se smithay ha già un ping in sospeso, si aspetta da ora
                let _ = c.send_ping(smithay::utils::SERIAL_COUNTER.next_serial());
                let _ = c.with_data(|m| {
                    if let Some(p) = m.get::<RefCell<PingStato>>() {
                        p.borrow_mut().inviato = Some(ora);
                    }
                });
            }
            visti.push(c);
        }
    }

    /// Il client della finestra non risponde al ping?
    pub fn non_risponde(&self, w: &Window) -> bool {
        let Some(t) = w.toplevel() else { return false };
        t.client()
            .with_data(|m| m.get::<std::cell::RefCell<PingStato>>().is_some_and(|p| p.borrow().muto))
            .unwrap_or(false)
    }

    /// La finestra viene da xwayland-satellite (finestre X11)?
    pub fn da_xwayland(&self, w: &Window) -> bool {
        let Some(t) = w.toplevel() else { return false };
        let Some(client) = t.wl_surface().client() else { return false };
        let Ok(cred) = client.get_credentials(&self.display_handle) else { return false };
        std::fs::read_to_string(format!("/proc/{}/comm", cred.pid))
            .map(|c| c.trim().starts_with("xwayland"))
            .unwrap_or(false)
    }

    /// Il client ha scelto le decorazioni (anche dopo la prima mappatura).
    pub fn decorazione_scelta(&mut self, s: &WlSurface, d: Decorazione) {
        let Some(w) = self.window_di(s) else { return };
        let Some(f) = self.finestra_mut(&w) else { return };
        if f.decorazione == d {
            return;
        }
        f.decorazione = d;
        if !f.verificata {
            return;
        }
        let csd = self.vuole_csd(&w);
        if let Some(f) = self.finestra_mut(&w) {
            if f.csd != csd {
                if let Some(g) = f.geo_fluttuante.as_mut() {
                    // il contenuto resta della stessa misura
                    g.h += if csd { -BARRA } else { BARRA };
                }
                f.csd = csd;
                f.deco = None;
                self.disponi();
            }
        }
    }

    /// Una nuova finestra che non è ancora stata vista con un buffer: per i
    /// dialoghi (genitore o dimensione fissa) si passa subito a fluttuante,
    /// nello spazio del genitore.
    pub fn verifica(&mut self, w: &Window) {
        if w.toplevel().is_none() {
            return;
        }
        let padre = self.finestra(w).and_then(|f| self.genitore_di(f));
        let genitore = padre.as_ref().and_then(|p| self.window_di(p)).and_then(|g| self.finestra(&g).map(|f| f.spazio));
        let (_, app) = CoreWm::titolo(w);
        let (titolo, _) = CoreWm::titolo(w);
        let (min, max) = misure(w);
        let dialogo = padre.is_some()
            || crate::dialoghi::modale(w)
            || crate::dialoghi::app_di_dialoghi(&app)
            || misura_fissa(min, max)
            || self.x11_senza_classe(w)
            || self.fluttuanti.iter().any(|r| corrisponde(r, &app) || corrisponde(r, &titolo))
            // le finestre della shell (Impostazioni, opzioni degli host)
            || titolo.starts_with("Core:WM — ");
        let area = self.area();
        let geo = w.geometry();
        // una finestra normale nuova toglie lo schermo intero alle altre dello
        // spazio, altrimenti prenderebbe il fuoco restando nascosta
        if !dialogo {
            let n = self.finestra(w).map(|f| f.spazio).unwrap_or(0);
            for f in self.finestre.iter_mut().filter(|f| f.spazio == n && &f.window != w) {
                f.schermo_intero = false;
            }
        }
        // regola dell'app (o posto del ripristino della sessione)
        let ora = Instant::now();
        self.posti.retain(|(_, scade)| *scade > ora);
        let regola = if genitore.is_none() {
            let i = self.posti.iter().position(|(r, _)| corrisponde(&r.modello, &app) || corrisponde(&r.modello, &titolo));
            i.map(|i| self.posti.remove(i).0)
                .or_else(|| self.regole.iter().find(|r| corrisponde(&r.modello, &app) || corrisponde(&r.modello, &titolo)).cloned())
        } else {
            None
        };
        let dialogo = match regola.as_ref().and_then(|r| r.fluttuante) {
            Some(f) if padre.is_none() => f,
            _ => dialogo,
        };
        let riga = regola.as_ref().filter(|r| r.spazio.is_some() || r.monitor.is_some()).map(|r| {
            let attuale = self.finestra(w).map(|f| f.spazio).unwrap_or(0);
            let n = r.spazio.unwrap_or(numero(attuale).max(1));
            let mon = r
                .monitor
                .clone()
                .filter(|m| self.space.outputs().any(|o| &o.name() == m))
                .or_else(|| self.uscita_di_riga(attuale))
                .or_else(|| self.uscita_attiva.clone())
                .unwrap_or_default();
            if self.spazi_righe {
                self.riga(n, &mon)
            } else {
                n
            }
        });
        let csd = self.vuole_csd(w);
        if let Some(f) = self.finestra_mut(w) {
            f.verificata = true;
            f.csd = csd;
            if let Some(n) = genitore {
                f.spazio = n;
            }
            if let Some(k) = riga {
                f.spazio = k;
                if regola.as_ref().map(|r| r.fluttuante.is_some()).unwrap_or(false) {
                    f.scelta = true;
                }
            }
            // una regola può rimettere in tessera un dialogo senza genitore
            f.fluttuante = dialogo;
            if dialogo {
                let (cw, ch) = f.cornice();
                // le finestre della shell hanno già la misura della tessera del
                // primo configure: si aprono grandi (con la loro misura minima)
                let (gw, gh) = if titolo.starts_with("Core:WM — ") {
                    (((area.w as f64 * 0.7) as i32).min(1100).max(min.w), ((area.h as f64 * 0.85) as i32).min(820).max(min.h))
                } else {
                    (geo.size.w, geo.size.h)
                };
                let (mut wd, mut hd) = ((gw + cw).clamp(120, area.w.max(120)), (gh + ch).clamp(80, area.h.max(80)));
                // misura e posto chiesti dalla regola (frazioni dell'area)
                let r = regola.as_ref().filter(|r| r.fluttuante == Some(true));
                if let Some(l) = r.and_then(|r| r.larghezza) {
                    wd = ((area.w as f64 * l) as i32).clamp(120, area.w.max(120));
                }
                if let Some(a) = r.and_then(|r| r.altezza) {
                    hd = ((area.h as f64 * a) as i32).clamp(80, area.h.max(80));
                }
                let mut g = Rett::new(0, 0, wd, hd).centrato_in(&area);
                if let Some(x) = r.and_then(|r| r.x) {
                    g.x = (area.x + (area.w as f64 * x) as i32).min(area.x + area.w - wd).max(area.x);
                }
                if let Some(y) = r.and_then(|r| r.y) {
                    g.y = (area.y + (area.h as f64 * y) as i32).min(area.y + area.h - hd).max(area.y);
                }
                f.geo_fluttuante = Some(g);
            }
        }
        // aperto da una finestra ridotta nella barra (chiusa da lì): torna in
        // vista, altrimenti la conferma resterebbe nascosta con lei
        if self.e_agganciata(w) {
            let r = self.radice_dialogo(w);
            if let Some(f) = self.finestra_mut(&r).filter(|f| f.minimizzata) {
                f.minimizzata = false;
                f.moto.riduzione = None;
            }
        }
        self.inizia_comparsa(w);
        self.disponi();
        if let Some(r) = regola {
            // larghezza della colonna; per una fluttuante l'ha già data la regola
            if let Some(l) = r.larghezza.filter(|_| r.fluttuante != Some(true)) {
                self.imposta_larghezza_colonna_di(w, l);
            }
            if r.massimizzata {
                self.imposta_massimizzata(w, true);
            }
        }
    }

    /// Una finestra che non può riempire la tessera (misura fissa, come gli
    /// splash di LibreOffice, o massima più piccola della tessera) va
    /// fluttuante al centro, con la sua misura: forzata nella tessera, l'app
    /// ripeterebbe il contenuto o lascerebbe spazi vuoti. Lo stesso, appena
    /// aperta, per una finestra con la misura minima più grande della
    /// tessera (dialoghi GTK, zenity): nella tessera resterebbe tagliata, con
    /// i pulsanti fuori. Le misure possono arrivare dopo la prima mappatura
    /// (app X11), quindi si controlla a ogni commit.
    pub fn controlla_misura(&mut self, w: &Window) {
        let Some(t) = w.toplevel() else { return };
        let Some(f) = self.finestra(w) else { return };
        if !f.verificata || f.fluttuante || f.scelta || f.schermo_intero || f.massimizzata {
            return;
        }
        let corpo = f.corpo();
        let (min, max) = with_states(t.wl_surface(), |s| {
            let mut c = s.cached_state.get::<smithay::wayland::shell::xdg::SurfaceCachedState>();
            let c = c.current();
            (c.min_size, c.max_size)
        });
        let (titolo, app) = CoreWm::titolo(w);
        let regola = self.fluttuanti.iter().any(|r| corrisponde(r, &app) || corrisponde(r, &titolo));
        let fissa = misura_fissa(min, max) || regola || self.x11_senza_classe(w);
        let troppo_piccola = (max.w > 0 && max.w + 2 < corpo.w) || (max.h > 0 && max.h + 2 < corpo.h);
        let appena_aperta = f.nata.elapsed() < std::time::Duration::from_secs(3);
        let troppo_grande = appena_aperta && ((min.w > corpo.w + 2) || (min.h > corpo.h + 2));
        if !fissa && !troppo_piccola && !troppo_grande {
            return;
        }
        let area = self.area_finestra(w);
        let geo = w.geometry();
        let (cw, ch) = self.finestra(w).map(|f| f.cornice()).unwrap_or((2, BARRA + 1));
        // troppo grande: la tessera allargata fino alla sua misura minima
        let (bw, bh) = if troppo_grande && !fissa {
            (corpo.w.max(min.w), corpo.h.max(min.h))
        } else {
            (if max.w > 0 { max.w } else { geo.size.w }, if max.h > 0 { max.h } else { geo.size.h })
        };
        let wd = (bw + cw).clamp(120, area.w.max(120));
        let hd = (bh + ch).clamp(80, area.h.max(80));
        if let Some(f) = self.finestra_mut(w) {
            f.fluttuante = true;
            f.geo_fluttuante = Some(Rett::new(0, 0, wd, hd).centrato_in(&area));
        }
        self.disponi();
    }

    /// Bordo o angolo di una finestra fluttuante sotto il puntatore: una
    /// fascia di 6 px fuori dalla finestra e 4 px dentro. Restituisce la
    /// finestra e i lati da muovere.
    pub fn bordo_fluttuante(&self, p: Point<f64, Logical>) -> Option<(Window, (i8, i8))> {
        const FUORI: f64 = 6.0;
        const DENTRO: f64 = 4.0;
        // sotto un livello superiore (cattura, anello, pannelli) il bordo non c'è
        if self.su_livello_alto(p) {
            return None;
        }
        // dall'alto verso il basso: la prima finestra che contiene il punto decide
        for w in self.space.elements().rev() {
            let Some(f) = self.finestra(w) else { continue };
            let r = f.tessera;
            let (x0, y0, x1, y1) = (r.x as f64, r.y as f64, (r.x + r.w) as f64, (r.y + r.h) as f64);
            let fuori = p.x >= x0 - FUORI && p.x < x1 + FUORI && p.y >= y0 - FUORI && p.y < y1 + FUORI;
            if !fuori {
                continue;
            }
            let dentro_finestra = p.x >= x0 && p.x < x1 && p.y >= y0 && p.y < y1;
            if !f.fluttuante || f.massimizzata || f.schermo_intero {
                if dentro_finestra {
                    return None;
                }
                continue;
            }
            let ex = if p.x < x0 + DENTRO { -1 } else if p.x >= x1 - DENTRO { 1 } else { 0 };
            let ey = if p.y < y0 + DENTRO { -1 } else if p.y >= y1 - DENTRO { 1 } else { 0 };
            if (ex, ey) == (0, 0) {
                return None;
            }
            return Some((w.clone(), (ex, ey)));
        }
        None
    }

    /// Confine laterale tra due tessere (o lato destro di una colonna) sotto
    /// il puntatore: restituisce la tessera alla sua sinistra, quella che si
    /// allarga o si stringe trascinando. Una fascia di 4 px dentro le tessere
    /// e tutta la fessura tra le due.
    pub fn bordo_tessera(&self, p: Point<f64, Logical>) -> Option<Window> {
        const DENTRO: f64 = 4.0;
        const FUORI: f64 = 6.0;
        if self.su_livello_alto(p) {
            return None;
        }
        let o = self.uscita_sotto(p)?;
        let n = self.spazi_attivi.get(&o.name()).copied()?;
        if self.finestre.iter().any(|f| f.spazio == n && (f.schermo_intero || f.massimizzata) && !f.minimizzata) {
            return None;
        }
        let colonne = self.disposizione_di(n) == Disposizione::Colonne;
        let tessere: Vec<&Finestra> = self
            .finestre
            .iter()
            .filter(|f| f.spazio == n && f.verificata && !f.fluttuante && !f.minimizzata && !f.fuori_vista)
            .collect();
        // sopra una fluttuante il puntatore è suo
        if self.finestre.iter().any(|f| f.spazio == n && f.fluttuante && !f.minimizzata && f.tessera.contiene(p.x, p.y)) {
            return None;
        }
        for f in &tessere {
            let r = f.tessera;
            let (x1, y0, y1) = ((r.x + r.w) as f64, r.y as f64, (r.y + r.h) as f64);
            // la tessera a destra, accanto (entro la fessura) e alla stessa altezza
            let vicina = tessere.iter().filter(|g| g.id != f.id).find(|g| {
                let gx = g.tessera.x as f64;
                gx >= x1 - 1.0 && gx <= x1 + 40.0 && (g.tessera.y as f64) < y1 && ((g.tessera.y + g.tessera.h) as f64) > y0
            });
            let fine = match vicina {
                Some(g) => g.tessera.x as f64 + DENTRO,
                // senza vicina solo a colonne (l'ultima colonna si allarga)
                None if colonne => x1 + FUORI,
                None => continue,
            };
            let (alto, basso) = match vicina {
                Some(g) => (y0.min(g.tessera.y as f64), y1.max((g.tessera.y + g.tessera.h) as f64)),
                None => (y0, y1),
            };
            // la barra del titolo resta della finestra (i pulsanti sono lì)
            if p.x >= x1 - DENTRO && p.x < fine && p.y >= alto && p.y < basso && !(p.x < x1 && p.y < y0 + BARRA as f64) {
                return Some(f.window.clone());
            }
        }
        None
    }

    // -------------------------------------------------------- disposizioni

    pub fn disposizione_di(&self, n: u32) -> Disposizione {
        let n = numero(n);
        self.disposizioni
            .get(&n)
            .or_else(|| self.disposizioni_config.get(&n))
            .copied()
            .unwrap_or(self.disposizione_predefinita)
    }

    /// Mod+T: colonne ↔ principale e pila per lo spazio attivo.
    pub fn commuta_disposizione(&mut self) {
        let n = self.numero_attivo();
        let nuova = match self.disposizione_di(n) {
            Disposizione::Colonne => Disposizione::Pila,
            Disposizione::Pila => Disposizione::Colonne,
        };
        self.disposizioni.insert(n, nuova);
        self.disponi();
    }

    fn id_attiva(&self) -> Option<u64> {
        self.attiva().and_then(|w| self.finestra(&self.radice_dialogo(&w)).map(|f| f.id))
    }

    fn finestra_per_id(&self, id: u64) -> Option<Window> {
        self.finestre.iter().find(|f| f.id == id).map(|f| f.window.clone())
    }

    /// Lo spazio attivo è a colonne e la finestra attiva vi è affiancata?
    fn colonne_attive(&self) -> Option<u32> {
        let n = self.spazio_attivo();
        (self.disposizione_di(n) == Disposizione::Colonne).then_some(n)
    }

    /// Fuoco a sinistra/destra (dx) o sopra/sotto (dy): colonne e finestre
    /// della colonna; nella pila l'ordine del tiling.
    pub fn fuoco_dir(&mut self, dx: isize, dy: isize) {
        // con finestre massimizzate le colonne non bastano (le massimizzate
        // non ci stanno): si passa per tutte le finestre dello spazio
        let attivo = self.spazio_attivo();
        let a_colonne = self.disposizione_di(attivo) == Disposizione::Colonne;
        if self.finestre.iter().any(|f| f.spazio == attivo && f.massimizzata && !f.minimizzata && (f.fluttuante || !a_colonne)) {
            self.fuoco_vicino(if dx != 0 { dx } else { dy });
            return;
        }
        let Some(n) = self.colonne_attive() else {
            self.fuoco_vicino(if dx != 0 { dx } else { dy });
            return;
        };
        if self.attiva().and_then(|w| self.finestra(&self.radice_dialogo(&w)).map(|f| f.fluttuante)).unwrap_or(false) {
            self.fuoco_vicino(if dx != 0 { dx } else { dy });
            return;
        }
        let id = {
            let Some(s) = self.strisce.get_mut(&n) else { return };
            if dx != 0 { s.fuoco_colonna(dx) } else { s.fuoco_in_colonna(dy) }
        };
        if let Some(w) = id.and_then(|id| self.finestra_per_id(id)) {
            self.dai_fuoco(Some(w));
        }
    }

    /// Sposta la finestra attiva: colonne (Mod+Shift+←/→) o dentro la colonna (↑/↓).
    pub fn sposta_dir(&mut self, dx: isize, dy: isize) {
        let Some(n) = self.colonne_attive() else {
            self.sposta_vicino(if dx != 0 { dx } else { dy });
            return;
        };
        let Some(id) = self.id_attiva() else { return };
        let cambiato = {
            let Some(s) = self.strisce.get_mut(&n) else { return };
            if s.colonna_di(id).is_none() {
                false
            } else if dx != 0 {
                s.sposta_colonna(dx)
            } else {
                s.sposta_in_colonna(id, dy)
            }
        };
        if cambiato {
            self.disponi();
        }
    }

    /// Una tessera massimizzata che si ridimensiona da tastiera (Mod+R,
    /// Mod+−/+, Mod+Shift+−/+, Mod+Shift+M) smette di essere massimizzata:
    /// torna nella sua colonna (o nella pila) e la misura nuova si vede.
    /// Le fluttuanti e lo schermo intero restano come sono.
    fn smassimizza_tessera_attiva(&mut self) {
        let Some(w) = self.attiva() else { return };
        let tessera = self.finestra(&w).map(|f| f.massimizzata && !f.fluttuante && !f.schermo_intero).unwrap_or(false);
        if tessera {
            self.imposta_massimizzata(&w, false);
        }
    }

    /// Larghezza: Mod+R (proposte), Mod+−/+ (passi); nella pila il rapporto.
    pub fn larghezza(&mut self, passo: Option<f64>) {
        self.smassimizza_tessera_attiva();
        match (self.colonne_attive(), passo) {
            (Some(n), p) => {
                if let Some(s) = self.strisce.get_mut(&n) {
                    match p {
                        Some(d) => s.cambia_larghezza(d),
                        None => s.larghezza_successiva(),
                    }
                }
                self.disponi();
            }
            (None, Some(d)) => self.imposta_rapporto(self.rapporto + d / 2.0),
            (None, None) => {
                // 1/3 → 1/2 → 2/3 anche per la principale
                let dopo = crate::colonne::PRESET[..3].iter().find(|&&p| p > self.rapporto + 0.01).copied().unwrap_or(crate::colonne::PRESET[0]);
                self.imposta_rapporto(dopo);
            }
        }
    }

    /// Altezza relativa della finestra attiva nella colonna o nella pila.
    pub fn altezza(&mut self, piu: bool) {
        self.smassimizza_tessera_attiva();
        let Some(w) = self.attiva() else { return };
        if let Some(f) = self.finestra_mut(&w) {
            f.peso = if piu { (f.peso * 1.25).min(10.0) } else { (f.peso / 1.25).max(0.1) };
        }
        self.disponi();
    }

    /// Mod+Shift+M: la colonna attiva occupa tutta la larghezza (e ritorno).
    pub fn colonna_piena(&mut self) {
        self.smassimizza_tessera_attiva();
        if let Some(n) = self.colonne_attive() {
            if let Some(s) = self.strisce.get_mut(&n) {
                s.commuta_piena();
            }
            self.disponi();
        }
    }

    pub fn centra_colonna(&mut self) {
        let Some(n) = self.colonne_attive() else { return };
        let area = self.area();
        let fessura = self.fessura();
        if let Some(s) = self.strisce.get_mut(&n) {
            s.centra(area, fessura);
        }
        self.disponi();
    }

    /// Mod+I: nella colonna a sinistra; Mod+U: in una colonna propria.
    pub fn impila(&mut self, dentro: bool) {
        let Some(n) = self.colonne_attive() else { return };
        let Some(id) = self.id_attiva() else { return };
        let fatto = self.strisce.get_mut(&n).map(|s| if dentro { s.inserisci_a_sinistra(id) } else { s.estrai(id) }).unwrap_or(false);
        if fatto {
            self.disponi();
        }
    }

    /// Larghezza della colonna di una finestra, come frazione (trascinamento).
    pub fn larghezza_colonna_di(&self, w: &Window) -> Option<f64> {
        let f = self.finestra(w)?;
        let s = self.strisce.get(&f.spazio)?;
        let k = s.colonna_di(f.id)?;
        Some(s.frazione(k))
    }

    pub fn imposta_larghezza_colonna_di(&mut self, w: &Window, l: f64) {
        let Some(f) = self.finestra(w) else { return };
        let (n, id) = (f.spazio, f.id);
        if let Some(s) = self.strisce.get_mut(&n) {
            if let Some(k) = s.colonna_di(id) {
                s.imposta_larghezza(k, l);
            }
        }
        self.disponi();
    }

    /// Cambia la proporzione tra tessera principale e pila.
    pub fn imposta_rapporto(&mut self, r: f64) {
        let r = r.clamp(0.15, 0.85);
        if (r - self.rapporto).abs() > f64::EPSILON {
            self.rapporto = r;
            self.disponi();
        }
    }

    /// Il punto è sulla fessura verticale tra la tessera principale e la pila
    /// dello spazio visibile?
    pub fn sulla_divisione(&self, p: Point<f64, Logical>) -> bool {
        let Some(o) = self.uscita_sotto(p) else { return false };
        let Some(n) = self.spazi_attivi.get(&o.name()).copied() else { return false };
        if self.disposizione_di(n) != Disposizione::Pila {
            return false;
        }
        let tessere: Vec<Rett> = self
            .finestre
            .iter()
            .filter(|f| f.spazio == n && f.verificata && !f.fluttuante && !f.schermo_intero && !f.massimizzata)
            .map(|f| f.tessera)
            .collect();
        if tessere.len() < 2 || self.finestre.iter().any(|f| f.spazio == n && (f.schermo_intero || f.massimizzata)) {
            return false;
        }
        let principale = tessere[0];
        let x0 = (principale.x + principale.w) as f64;
        let x1 = tessere[1].x as f64;
        p.x >= x0 - 2.0 && p.x <= x1.max(x0 + 4.0) + 2.0 && p.y >= principale.y as f64 && p.y <= (principale.y + principale.h) as f64
    }

    pub fn uscita_sotto(&self, p: Point<f64, Logical>) -> Option<Output> {
        self.space
            .outputs()
            .find(|o| self.space.output_geometry(o).map(|g| g.to_f64().contains(p)).unwrap_or(false))
            .cloned()
    }

    /// Un'app in tessera che cambia misura da sé (foot con Ctrl +/−) riceve
    /// di nuovo la misura giusta; nel frattempo il disegno la ritaglia.
    /// Una sola volta per misura sbagliata, per non entrare in un ciclo.
    pub fn richiama_misura(&mut self, w: &Window) {
        let Some(f) = self.finestra(w) else { return };
        if !f.verificata || f.minimizzata || f.schermo_intero || f.massimizzata || !self.visibile(f.spazio) {
            return;
        }
        let corpo = f.corpo();
        let g = w.geometry().size;
        if g.w <= 0 || (g.w == corpo.w && g.h == corpo.h) {
            if let Some(f) = self.finestra_mut(w) {
                f.corretta = None;
            }
            return;
        }
        // solo se l'app ha già confermato l'ultima misura chiesta: durante un
        // ridimensionamento la misura vecchia è normale
        let Some(t) = w.toplevel() else { return };
        if t.current_state().size != Some((corpo.w, corpo.h).into()) || t.has_pending_changes() {
            return;
        }
        if f.fluttuante {
            // fluttuante: la cornice segue l'app (es. foot che cambia carattere)
            if let Some(f) = self.finestra_mut(w) {
                let (cw, ch) = f.cornice();
                if let Some(geo) = f.geo_fluttuante.as_mut() {
                    geo.w = g.w + cw;
                    geo.h = g.h + ch;
                }
            }
            self.disponi();
            return;
        }
        if f.corretta == Some((g.w, g.h)) {
            return;
        }
        if let Some(f) = self.finestra_mut(w) {
            f.corretta = Some((g.w, g.h));
        }
        if let Some(t) = w.toplevel() {
            t.with_pending_state(|s| s.size = Some((corpo.w, corpo.h).into()));
            t.send_configure();
        }
    }

    pub fn commuta_fluttuante(&mut self, w: &Window) {
        // un dialogo non va mai in tessera: si sgancia dalla sua finestra, e
        // poi vi si riaggancia
        if let Some(i) = self.indice(w).filter(|&i| !self.dialoghi_liberi && self.finestre[i].fluttuante) {
            if self.indice_genitore(i).is_some() && !self.finestre[i].massimizzata && !self.finestre[i].schermo_intero {
                self.finestre[i].staccata = !self.finestre[i].staccata;
                self.disponi();
                self.dai_fuoco(Some(w.clone()));
                return;
            }
        }
        // una finestra che diventa fluttuante non resta massimizzata: prende
        // la sua misura da fluttuante (a colonne torna anche fuori dalla
        // colonna piena)
        let diventa = self.finestra(w).map(|f| !f.fluttuante && f.massimizzata).unwrap_or(false);
        if diventa {
            self.imposta_massimizzata(w, false);
        }
        let area = self.area_finestra(w);
        let Some(f) = self.finestra_mut(w) else { return };
        f.scelta = true;
        f.fluttuante = !f.fluttuante;
        if f.fluttuante && f.geo_fluttuante.is_none() {
            // prima volta: due terzi dell'area, al centro
            let r = Rett::new(0, 0, area.w * 2 / 3, area.h * 2 / 3);
            f.geo_fluttuante = Some(r.centrato_in(&area));
        }
        self.disponi();
        self.dai_fuoco(Some(w.clone()));
    }

    pub fn imposta_schermo_intero(&mut self, w: &Window, si: bool) {
        let Some(f) = self.finestra_mut(w) else { return };
        if f.schermo_intero == si {
            return;
        }
        f.schermo_intero = si;
        self.disponi();
        if si {
            self.dai_fuoco(Some(w.clone()));
        }
    }

    pub fn imposta_massimizzata(&mut self, w: &Window, si: bool) {
        let Some(f) = self.finestra_mut(w) else { return };
        if f.massimizzata == si {
            return;
        }
        f.massimizzata = si;
        // a colonne la finestra diventa (o smette di essere) una colonna
        // piena della striscia, da sola nella sua colonna
        let (id, n, tessera) = (f.id, f.spazio, !f.fluttuante && !f.schermo_intero);
        if tessera && self.disposizione_di(n) == Disposizione::Colonne {
            if let Some(s) = self.strisce.get_mut(&n) {
                if si {
                    s.estrai(id);
                }
                if let Some(k) = s.colonna_di(id) {
                    s.colonne[k].piena = si;
                    if si {
                        s.attiva = k;
                    }
                }
            }
        }
        self.disponi();
        if si {
            self.dai_fuoco(Some(w.clone()));
        }
    }

    /// Chiude una finestra (con la dissolvenza, se le animazioni sono attive).
    pub fn chiudi(&mut self, w: &Window) {
        self.chiudi_animata(w);
    }

    pub fn attiva(&self) -> Option<Window> {
        let kb = self.seat.get_keyboard()?;
        let s = kb.current_focus()?;
        self.window_di(&s)
    }

    /// Fuoco a una finestra: se sta in uno spazio nascosto, prima ci si va.
    pub fn dai_fuoco(&mut self, w: Option<Window>) {
        // con un dialogo modale aperto il fuoco va a lui
        let w = w.map(|w| self.modale_di(&w));
        // un dialogo ridotto torna con la sua finestra
        if let Some(r) = w.as_ref().map(|w| self.radice_dialogo(w)).filter(|r| Some(r) != w.as_ref()) {
            if let Some(f) = self.finestra_mut(&r).filter(|f| f.minimizzata) {
                f.minimizzata = false;
                f.moto.riduzione = None;
                self.inizia_comparsa(&r);
                self.disponi();
            }
        }
        // una finestra ridotta torna al suo posto quando riceve il fuoco
        if let Some(w) = &w {
            if self.finestra(w).map(|f| f.minimizzata).unwrap_or(false) {
                if let Some(f) = self.finestra_mut(w) {
                    f.minimizzata = false;
                    f.moto.riduzione = None;
                }
                // ricompare dal suo tasto nella barra, come una finestra nuova
                self.inizia_comparsa(w);
                self.disponi();
            }
        }
        if let Some(w) = &w {
            self.segna_uso(w);
            if let Some(f) = self.finestra(w) {
                let (n, id) = (f.spazio, f.id);
                self.ultima.insert(n, id);
                if !self.visibile(n) {
                    // con le righe si va allo spazio dal monitor della finestra
                    if let Some(o) = self.uscita_di_riga(n) {
                        self.uscita_attiva = Some(o);
                    }
                    self.vai(numero(n));
                    return;
                }
                if let Some(o) = self.uscita_di_spazio(n) {
                    self.uscita_attiva = Some(o.name());
                }
                // fuoco a un'altra finestra dello spazio (dal task manager, da un
                // clic): lo schermo intero altrui finisce, tranne per i suoi dialoghi
                if !w.z_index_sopra_intero() {
                    let mut cambiato = false;
                    for g in self.finestre.iter_mut().filter(|g| g.spazio == n && &g.window != w && g.schermo_intero) {
                        g.schermo_intero = false;
                        cambiato = true;
                    }
                    if cambiato {
                        self.disponi();
                    }
                }
            }
        }
        self.imposta_fuoco(w);
    }

    /// Da bloccato la tastiera va solo alla superficie di sblocco.
    pub fn fuoco_al_blocco(&mut self) {
        let s = self
            .blocco
            .as_ref()
            .and_then(|b| b.iter().find(|(_, l)| l.alive()).map(|(_, l)| l.wl_surface().clone()));
        let serial = SERIAL_COUNTER.next_serial();
        if let Some(kb) = self.seat.get_keyboard() {
            kb.set_focus(self, s, serial);
        }
    }

    /// Una finestra che non fluttua, usata dopo una massimizzata del suo
    /// spazio che la coprirebbe: le sta sopra.
    fn copre_massimizzate(&self, f: &Finestra) -> bool {
        let a_colonne = self.disposizione_di(f.spazio) == Disposizione::Colonne;
        (f.massimizzata && !a_colonne)
            || self
                .finestre
                .iter()
                .any(|g| g.spazio == f.spazio && g.id != f.id && g.massimizzata && !g.minimizzata && (g.fluttuante || !a_colonne) && f.uso > g.uso)
    }

    /// La finestra è ora la più recente per uso (il numero cresce solo se non
    /// lo era già: la barra riceve lo stato quando cambia).
    fn segna_uso(&mut self, w: &Window) {
        if self.finestra(w).map(|f| f.uso != 0 && f.uso == self.giro_uso).unwrap_or(true) {
            return;
        }
        // usare un dialogo è usare anche la sua finestra
        let r = self.radice_dialogo(w);
        if &r != w {
            self.giro_uso += 1;
            let uso = self.giro_uso;
            if let Some(f) = self.finestra_mut(&r) {
                f.uso = uso;
            }
        }
        self.giro_uso += 1;
        let uso = self.giro_uso;
        if let Some(f) = self.finestra_mut(w) {
            f.uso = uso;
        }
    }

    pub fn imposta_fuoco(&mut self, w: Option<Window>) {
        if self.blocco.is_some() {
            self.fuoco_al_blocco();
            return;
        }
        let w = w.map(|w| self.modale_di(&w));
        let serial = SERIAL_COUNTER.next_serial();
        // un dialogo agganciato viene avanti con la sua finestra
        let radice = w.as_ref().map(|w| self.radice_dialogo(w)).filter(|r| Some(r) != w.as_ref());
        let mut davanti = false;
        if let Some(r) = &radice {
            if self.finestra(r).map(|f| f.fluttuante || f.massimizzata).unwrap_or(false) {
                self.space.raise_element(r, false);
            }
            let n = self.finestra(r).map(|f| f.spazio).unwrap_or(0);
            davanti = self.finestre.iter().any(|g| g.spazio == n && g.massimizzata && !g.minimizzata);
        }
        if let Some(w) = &w {
            // anche il fuoco che torna da sé (chiusura, cambio di spazio) è uso
            self.segna_uso(w);
            let (sopra, spazio, affiancata) = self
                .finestra(w)
                .map(|f| (f.fluttuante || f.massimizzata, f.spazio, !f.fluttuante && !f.massimizzata && !f.schermo_intero))
                .unwrap_or((false, 0, false));
            // con finestre massimizzate nello spazio anche una tessera va in cima
            // (a colonne le massimizzate sono colonne della striscia: niente da fare)
            let a_colonne = self.disposizione_di(spazio) == Disposizione::Colonne;
            let sopra_massimizzate = affiancata
                && self
                    .finestre
                    .iter()
                    .any(|g| g.spazio == spazio && g.massimizzata && !g.minimizzata && &g.window != w && (g.fluttuante || !a_colonne));
            if sopra_massimizzate {
                // (le altre restano sopra quelle usate prima di loro: vedi disponi)
                w.override_z_index(Z_FLUTTUANTI);
            }
            if sopra || sopra_massimizzate {
                self.space.raise_element(w, true);
            }
            if let Some(f) = self.finestra_mut(w) {
                f.urgente = false;
            }
            self.ordina_dialoghi();
        }
        self.fuoco_livello = None;
        let superficie = w.as_ref().and_then(|w| w.toplevel()).map(|t| t.wl_surface().clone());
        if let Some(kb) = self.seat.get_keyboard() {
            kb.set_focus(self, superficie, serial);
        }
        for f in &self.finestre {
            let attiva = Some(&f.window) == w.as_ref();
            f.window.set_activated(attiva);
            if let Some(t) = f.window.toplevel() {
                if t.is_initial_configure_sent() {
                    t.send_pending_configure();
                }
            }
        }
        // a colonne la vista scorre fino alla colonna della finestra con il fuoco
        let scorri = radice
            .as_ref()
            .or(w.as_ref())
            .and_then(|w| self.finestra(w))
            .map(|f| !f.fluttuante && self.disposizione_di(f.spazio) == Disposizione::Colonne)
            .unwrap_or(false);
        if scorri || davanti {
            self.disponi();
        }
    }

    /// Indici delle finestre dello spazio attivo, nell'ordine del tiling.
    fn del_mio_spazio(&self) -> Vec<usize> {
        let n = self.spazio_attivo();
        (0..self.finestre.len()).filter(|&i| self.finestre[i].spazio == n && !self.finestre[i].minimizzata).collect()
    }

    /// Fuoco alla finestra vicina nell'ordine del tiling.
    pub fn fuoco_vicino(&mut self, passo: isize) {
        // a schermo intero il fuoco resta lì (le altre tessere sono nascoste)
        if self.attiva().and_then(|w| self.finestra(&w).map(|f| f.schermo_intero)).unwrap_or(false) {
            return;
        }
        // una finestra con un dialogo modale si salta: il fuoco andrebbe a lui
        let mie: Vec<usize> = self.del_mio_spazio().into_iter().filter(|&i| !self.ha_modale(i)).collect();
        if mie.is_empty() {
            return;
        }
        let n = mie.len() as isize;
        let i = self.attiva().and_then(|w| self.indice(&w)).and_then(|i| mie.iter().position(|&k| k == i)).unwrap_or(0) as isize;
        let j = ((i + passo) % n + n) % n;
        let w = self.finestre[mie[j as usize]].window.clone();
        self.dai_fuoco(Some(w));
    }

    /// Sposta la finestra attiva nell'ordine del tiling (scambio con la vicina).
    pub fn sposta_vicino(&mut self, passo: isize) {
        let Some(w) = self.attiva().map(|w| self.radice_dialogo(&w)) else { return };
        let Some(i) = self.indice(&w) else { return };
        let mie = self.del_mio_spazio();
        let Some(pos) = mie.iter().position(|&k| k == i) else { return };
        let n = mie.len() as isize;
        let j = mie[(((pos as isize + passo) % n + n) % n) as usize];
        self.finestre.swap(i, j);
        self.disponi();
    }

    /// Scambia due finestre nel tiling (trascinamento di una barra su un'altra).
    pub fn scambia(&mut self, a: &Window, b: &Window) {
        // a colonne una massimizzata è una colonna piena: scambiandola, la
        // colonna resterebbe piena con l'altra finestra; torna normale prima
        for w in [a, b] {
            if self.finestra(w).map(|f| f.massimizzata && !f.fluttuante).unwrap_or(false) {
                self.imposta_massimizzata(w, false);
            }
        }
        if let (Some(i), Some(j)) = (self.indice(a), self.indice(b)) {
            // se le tessere stanno su monitor diversi, si scambiano anche gli spazi
            let (si, sj) = (self.finestre[i].spazio, self.finestre[j].spazio);
            self.finestre[i].spazio = sj;
            self.finestre[j].spazio = si;
            let (ia, ib) = (self.finestre[i].id, self.finestre[j].id);
            for s in self.strisce.values_mut() {
                s.scambia(ia, ib);
            }
            self.finestre.swap(i, j);
            self.disponi();
        }
    }

    /// Trascinando `w`: la tessera sotto il punto e la zona di aggancio, anche
    /// su un altro monitor. A colonne: bordo sinistro o destro (un quarto) =
    /// colonna accanto, sopra o sotto = nella sua colonna, centro = scambio.
    /// A pila: a sinistra o sopra = prima di lei, a destra o sotto = dopo,
    /// centro = scambio.
    pub fn zona_aggancio(&self, p: Point<f64, Logical>, w: &Window) -> Option<(Window, crate::colonne::Aggancio)> {
        use crate::colonne::Aggancio;
        if let Some(b) = self.tessera_sotto(p, w) {
            let f = self.finestra(&b)?;
            return Some((b.clone(), crate::nido::zona(f.tessera, p.x, p.y)));
        }
        // lasciata sopra il suo stesso posto: resta dov'è
        if self.finestra(w).map(|f| f.tessera.contiene(p.x, p.y)).unwrap_or(false) {
            return None;
        }
        // nella fessura tra due tessere (o appena fuori da una): la più
        // vicina, dal lato del puntatore; così si lascia "in mezzo" a due.
        // Più lontano, nello spazio vuoto: accanto alla più vicina.
        let m = (self.fessura() + 12) as f64;
        let qui = self.uscita_in(p).map(|o| o.name());
        let (b, t, d) = self
            .finestre
            .iter()
            .filter(|f| !f.fluttuante && !f.minimizzata && &f.window != w && self.visibile(f.spazio) && !f.fuori_vista)
            .filter(|f| qui.is_none() || self.uscita_di_spazio(f.spazio).map(|o| o.name()) == qui)
            .map(|f| {
                let t = f.tessera;
                let dx = (t.x as f64 - p.x).max(p.x - (t.x + t.w) as f64).max(0.0);
                let dy = (t.y as f64 - p.y).max(p.y - (t.y + t.h) as f64).max(0.0);
                (f, dx.max(dy))
            })
            .min_by(|a, b| a.1.total_cmp(&b.1))
            .map(|(f, d)| (f.window.clone(), f.tessera, d))?;
        // lontano da tutte (spazio vuoto): di lato alla più vicina, mai sopra
        // un'altra; il lato è quello del puntatore rispetto al suo centro
        if d > m {
            let z = if p.x < (t.x + t.w / 2) as f64 { Aggancio::Sinistra } else { Aggancio::Destra };
            return Some((b, z));
        }
        let z = if p.x < t.x as f64 {
            Aggancio::Sinistra
        } else if p.x > (t.x + t.w) as f64 {
            Aggancio::Destra
        } else if p.y < t.y as f64 {
            Aggancio::Sopra
        } else {
            Aggancio::Sotto
        };
        Some((b, z))
    }

    /// Lo spazio di un altro monitor sotto il punto, se lì non c'è una
    /// tessera su cui agganciarsi: la tessera trascinata andrebbe lì.
    pub fn spazio_vuoto_sotto(&self, p: Point<f64, Logical>, w: &Window) -> Option<u32> {
        let o = self.uscita_in(p)?;
        let n = self.spazi_attivi.get(&o.name()).copied()?;
        let da = self.finestra(w)?.spazio;
        (n != da).then_some(n)
    }

    /// Il riquadro che mostra dove andrà la finestra.
    pub fn rett_aggancio(&self) -> Option<Rett> {
        use crate::colonne::Aggancio;
        if self.aggancio.is_none() {
            let n = self.aggancio_vuoto?;
            let o = self.uscita_di_spazio(n)?;
            return Some(self.area_di(&o));
        }
        let (b, z) = self.aggancio.as_ref()?;
        let t = self.finestra(b)?.tessera;
        Some(match z {
            Aggancio::Sinistra => Rett::new(t.x, t.y, t.w / 3, t.h),
            Aggancio::Destra => Rett::new(t.x + t.w - t.w / 3, t.y, t.w / 3, t.h),
            Aggancio::Sopra => Rett::new(t.x, t.y, t.w, t.h / 2),
            Aggancio::Sotto => Rett::new(t.x, t.y + t.h - t.h / 2, t.w, t.h / 2),
            Aggancio::Scambio => t,
        })
    }

    /// Rilascio di una tessera trascinata: aggancio o scambio.
    pub fn aggancia(&mut self, w: &Window, b: &Window, dove: crate::colonne::Aggancio) {
        self.aggancia_in(w, b, dove, true);
    }

    /// Aggancio; con `fuoco` falso (dal nido) si resta nello spazio dove si è.
    pub fn aggancia_in(&mut self, w: &Window, b: &Window, dove: crate::colonne::Aggancio, fuoco: bool) {
        use crate::colonne::Aggancio;
        let (Some(fw), Some(fb)) = (self.finestra(w), self.finestra(b)) else { return };
        let (iw, ib, n_w, n) = (fw.id, fb.id, fw.spazio, fb.spazio);
        if dove == Aggancio::Scambio {
            self.scambia(w, b);
            return;
        }
        if self.disposizione_di(n) != Disposizione::Colonne {
            // a pila: prima o dopo la tessera bersaglio, nel suo spazio (una
            // massimizzata resta massimizzata, ora su quel monitor)
            let Some(i) = self.indice(w) else { return };
            let mut f = self.finestre.remove(i);
            f.spazio = n;
            let j = self.indice(b).map(|j| if matches!(dove, Aggancio::Destra | Aggancio::Sotto) { j + 1 } else { j }).unwrap_or(self.finestre.len());
            self.finestre.insert(j.min(self.finestre.len()), f);
            self.disponi();
            if fuoco {
                self.dai_fuoco(Some(w.clone()));
            }
            return;
        }
        // larghezza della colonna nuova: quella da cui viene la finestra se ci
        // stava da sola (ma non tutto lo schermo, così le due si vedono)
        let larghezza = self
            .strisce
            .get(&n_w)
            .and_then(|s| s.colonna_di(iw).map(|k| (s, k)))
            .map(|(s, k)| if s.colonne[k].finestre.len() == 1 { s.frazione(k) } else { 0.5 })
            .map(|l| if l >= 0.999 { 0.5 } else { l })
            .unwrap_or(0.5);
        // a colonne una massimizzata è una colonna piena: resta tale accanto
        // all'altra; sopra o sotto entra in una colonna e torna normale (e
        // così il bersaglio, se era massimizzato)
        let in_colonna = matches!(dove, Aggancio::Sopra | Aggancio::Sotto);
        if in_colonna && self.finestra(b).map(|f| f.massimizzata).unwrap_or(false) {
            self.imposta_massimizzata(b, false);
        }
        if let Some(f) = self.finestra_mut(w) {
            f.spazio = n;
            if in_colonna {
                f.massimizzata = false;
            }
        }
        let colonna = self.strisce.entry(n).or_default().aggancia(iw, ib, dove, larghezza);
        // nella stessa colonna l'altezza si divide in parti uguali
        if matches!(dove, Aggancio::Sopra | Aggancio::Sotto) {
            for f in self.finestre.iter_mut().filter(|f| colonna.contains(&f.id)) {
                f.peso = 1.0;
            }
        }
        self.disponi();
        if fuoco {
            self.dai_fuoco(Some(w.clone()));
        }
    }

    /// Rilascio di una tessera su un monitor senza tessere sotto il puntatore:
    /// va nello spazio di quel monitor (in coda, come colonna nuova a destra).
    pub fn porta_in_spazio(&mut self, w: &Window, n: u32) {
        let w = &self.radice_dialogo(w);
        let Some(f) = self.finestra_mut(w) else { return };
        if f.spazio == n {
            return;
        }
        f.spazio = n;
        // in coda all'elenco: ultima nella pila, colonna nuova in fondo (una
        // massimizzata resta massimizzata sul monitor nuovo)
        if let Some(i) = self.indice(w) {
            let f = self.finestre.remove(i);
            self.finestre.push(f);
        }
        if let Some(o) = self.uscita_di_spazio(n) {
            self.uscita_attiva = Some(o.name());
        }
        self.disponi();
        self.dai_fuoco(Some(w.clone()));
    }

    /// Trascinando verso il bordo sinistro o destro la striscia scorre (come Niri).
    pub fn scorri_trascinando(&mut self, p: Point<f64, Logical>) {
        let Some(o) = self.uscita_in(p) else { return };
        let Some(n) = self.spazi_attivi.get(&o.name()).copied() else { return };
        if self.disposizione_di(n) != Disposizione::Colonne {
            return;
        }
        let a = self.area_di(&o);
        const BORDO: f64 = 48.0;
        const PASSO: i32 = 28;
        let passo = if p.x < a.x as f64 + BORDO {
            -PASSO
        } else if p.x > (a.x + a.w) as f64 - BORDO {
            PASSO
        } else {
            return;
        };
        if let Some(s) = self.strisce.get_mut(&n) {
            s.ferma = true;
            let prima = s.vista;
            s.vista = (s.vista + passo).max(0);
            if s.vista != prima {
                self.disponi();
            }
        }
    }

    /// Fine del trascinamento: la vista torna a seguire la colonna attiva.
    pub fn libera_viste(&mut self) {
        let mut cambiate = false;
        for s in self.strisce.values_mut() {
            cambiate |= std::mem::take(&mut s.ferma);
        }
        if cambiate {
            self.disponi();
        }
    }

    /// La tessera affiancata visibile sotto il punto, esclusa `esclusa`.
    pub fn tessera_sotto(&self, p: Point<f64, Logical>, esclusa: &Window) -> Option<Window> {
        self.finestre
            .iter()
            .filter(|f| !f.fluttuante && &f.window != esclusa && self.visibile(f.spazio))
            .find(|f| f.tessera.contiene(p.x, p.y))
            .map(|f| f.window.clone())
    }

    // ------------------------------------------------------ cosa c'è sotto

    /// Cosa c'è sotto il puntatore, dall'alto in basso: livelli superiori,
    /// finestre (con le loro barre), livelli inferiori.
    pub fn sotto(&self, p: Point<f64, Logical>) -> Sotto {
        let Some(o) = self.uscita_in(p).or_else(|| self.uscita()) else { return Sotto::Niente };
        let geo_o = self.space.output_geometry(&o).unwrap_or_default();
        // da bloccato c'è solo la superficie di sblocco del monitor
        if let Some(b) = &self.blocco {
            return b
                .iter()
                .find(|(n, l)| *n == o.name() && l.alive())
                .map(|(_, l)| Sotto::Superficie(l.wl_surface().clone(), geo_o.loc.to_f64(), None))
                .unwrap_or(Sotto::Niente);
        }
        let mappa = layer_map_for_output(&o);
        let livello = |strato: Layer| -> Option<Sotto> {
            let rel = p - geo_o.loc.to_f64();
            let l = mappa.layer_under(strato, rel)?;
            let g = mappa.layer_geometry(l)?;
            let (s, sp) = l.surface_under(rel - g.loc.to_f64(), WindowSurfaceType::ALL)?;
            Some(Sotto::Superficie(s, (sp + g.loc + geo_o.loc).to_f64(), Some(l.wl_surface().clone())))
        };
        if let Some(s) = livello(Layer::Overlay) {
            return s;
        }
        // a schermo intero ci sono solo la finestra, i suoi dialoghi e gli overlay
        let n = self.spazi_attivi.get(&o.name()).copied();
        let intera = self.finestre.iter().any(|f| f.schermo_intero && Some(f.spazio) == n);
        if intera {
            return self.finestre_sotto(p, true).unwrap_or(Sotto::Niente);
        }
        if let Some(s) = livello(Layer::Top) {
            return s;
        }
        if let Some(s) = self.finestre_sotto(p, false) {
            return s;
        }
        livello(Layer::Bottom).or_else(|| livello(Layer::Background)).unwrap_or(Sotto::Niente)
    }

    /// Il punto è su una superficie di livello Overlay o Top che prende il
    /// puntatore (overlay della cattura, anello, barra, linguette): i bordi
    /// di ridimensionamento delle finestre sotto non valgono.
    pub fn su_livello_alto(&self, p: Point<f64, Logical>) -> bool {
        let Some(o) = self.uscita_in(p) else { return false };
        let geo_o = self.space.output_geometry(&o).unwrap_or_default();
        let mappa = layer_map_for_output(&o);
        let rel = p - geo_o.loc.to_f64();
        [Layer::Overlay, Layer::Top].into_iter().any(|strato| {
            mappa
                .layer_under(strato, rel)
                .and_then(|l| mappa.layer_geometry(l).map(|g| (l, g)))
                .is_some_and(|(l, g)| l.surface_under(rel - g.loc.to_f64(), WindowSurfaceType::ALL).is_some())
        })
    }

    /// Finestre sotto il punto, dall'alto; con `solo_alte` solo lo schermo intero e i suoi dialoghi.
    fn finestre_sotto(&self, p: Point<f64, Logical>, solo_alte: bool) -> Option<Sotto> {
        let qui = self.uscita_in(p).map(|o| o.name());
        for w in self.space.elements().rev().filter(|w| !solo_alte || w.z_index_sopra_intero()) {
            let Some(f) = self.finestra(w) else { continue };
            // una colonna a metà schermo non riceve clic sul monitor accanto
            if qui.is_some() && self.uscita_di_spazio(f.spazio).map(|o| o.name()) != qui {
                continue;
            }
            let barra = Rett::new(f.tessera.x, f.tessera.y, f.tessera.w, BARRA);
            if f.ha_barra() && barra.contiene(p.x, p.y) {
                let parte = decor::parte(barra.w, p.x - barra.x as f64, p.y - barra.y as f64);
                return Some(Sotto::Barra(w.clone(), parte));
            }
            let Some(loc) = self.space.element_location(w) else { continue };
            let origine = loc - w.geometry().loc;
            if let Some((s, sp)) = w.surface_under(p - origine.to_f64(), WindowSurfaceType::ALL) {
                return Some(Sotto::Superficie(s, (sp + origine).to_f64(), None));
            }
            // dentro la tessera ma fuori dalla superficie (client più piccolo): nessuno
            if f.tessera.contiene(p.x, p.y) {
                return Some(Sotto::Niente);
            }
        }
        None
    }

    /// Tastiera a una superficie di livello che la vuole (anello, cassetti).
    pub fn fuoco_a_livello(&mut self, s: WlSurface) {
        if self.blocco.is_some() {
            return;
        }
        let serial = SERIAL_COUNTER.next_serial();
        self.fuoco_livello = Some(s.clone());
        if let Some(kb) = self.seat.get_keyboard() {
            kb.set_focus(self, Some(s), serial);
        }
    }

    /// Dopo un commit di livello: chi chiede la tastiera in esclusiva la ottiene,
    /// chi la rilascia la restituisce alla finestra attiva.
    /// La tastiera è di una linguetta della shell aperta in esclusiva.
    pub fn cassetto_esclusivo(&self) -> bool {
        let Some(f) = &self.fuoco_livello else { return false };
        self.uscite().iter().any(|o| {
            let mappa = layer_map_for_output(o);
            mappa
                .layer_for_surface(f, WindowSurfaceType::TOPLEVEL)
                .map(|l| {
                    l.namespace() == "corewm-cassetto"
                        && with_states(l.wl_surface(), |s| s.cached_state.get::<LayerSurfaceCachedState>().current().keyboard_interactivity)
                            == KeyboardInteractivity::Exclusive
                })
                .unwrap_or(false)
        })
    }

    pub fn controlla_tastiera_livelli(&mut self) {
        if self.blocco.is_some() {
            return;
        }
        let interattivita = |l: &smithay::desktop::LayerSurface| {
            with_states(l.wl_surface(), |s| s.cached_state.get::<LayerSurfaceCachedState>().current().keyboard_interactivity)
        };
        let mut esclusiva = None;
        let mut ancora = false;
        for o in self.uscite() {
            let mappa = layer_map_for_output(&o);
            for strato in [Layer::Overlay, Layer::Top] {
                for l in mappa.layers_on(strato).rev() {
                    if esclusiva.is_none() && interattivita(l) == KeyboardInteractivity::Exclusive {
                        esclusiva = Some(l.wl_surface().clone());
                    }
                }
            }
            if let Some(f) = &self.fuoco_livello {
                if let Some(l) = mappa.layer_for_surface(f, WindowSurfaceType::TOPLEVEL) {
                    ancora |= f.is_alive() && interattivita(l) != KeyboardInteractivity::None;
                }
            }
        }
        match esclusiva {
            Some(s) if self.fuoco_livello.as_ref() != Some(&s) => self.fuoco_a_livello(s),
            None if self.fuoco_livello.is_some() && !ancora => {
                // il livello non vuole più la tastiera (o è sparito): torna alla finestra
                let n = self.spazio_attivo();
                let w = self.preferita(n);
                self.imposta_fuoco(w);
            }
            _ => {}
        }
    }

    /// Ricarica il tema da corewmctl; le barre si ridisegnano.
    pub fn ricarica_tema(&mut self) {
        // conta solo la risposta all'ultima domanda: una più vecchia che
        // arriva dopo non rimette il tema di prima
        self.domande_tema = self.domande_tema.wrapping_add(1);
        let n = self.domande_tema;
        self.ctl_in_disparte(vec!["--json".into(), "theme".into()], move |st, uscita| {
            if n != st.domande_tema {
                return;
            }
            let Some(t) = uscita.and_then(|u| Tema::da_json(&String::from_utf8_lossy(&u))) else { return };
            st.applica_tema(t);
        });
    }

    fn applica_tema(&mut self, t: Tema) {
        if t.carattere_titoli != self.tema.carattere_titoli {
            self.carattere = crate::tema::carica_carattere(&t.carattere_titoli);
        }
        tracing::info!("tema: {} ({})", t.nome, t.schema);
        let fessura_cambiata = t.fessura != self.fessura();
        self.tema = t;
        self.cursori.clear();
        self.elemento_trascina = None;
        for f in &mut self.finestre {
            f.deco = None;
        }
        if fessura_cambiata {
            self.disponi();
        }
    }

    /// Riavvia la shell di questa sessione (solo la nostra: non quelle di
    /// altre console né Core:File, che sono anch'essi processi qs). In
    /// sessione la riavvia il sorvegliante; altrimenti la si rilancia qui.
    pub fn riavvia_la_shell(&mut self) {
        let display = self.socket_name.to_string_lossy().to_string();
        let ferma = match pid_shell(&display) {
            Some(pid) => format!("kill {pid}"),
            None => String::from("true"),
        };
        if self.sessione {
            self.esegui(&ferma);
        } else {
            self.esegui(&format!("{ferma}; sleep 0.8; qs -c corewm"));
        }
    }

    /// Ricarica Core:WM dopo un aggiornamento (make install, pacchetto):
    /// tema, configurazione (tasti, input, spazi, scala), monitor.toml e la
    /// shell, riavviata con i file nuovi. ION stesso non si può sostituire
    /// con la sessione aperta: vero se il suo eseguibile è cambiato (serve
    /// uscire e rientrare).
    pub fn ricarica_tutto(&mut self) -> bool {
        tracing::info!("ricarica di Core:WM");
        self.ricarica_tema();
        self.ricarica_config_in_disparte();
        self.svuota_ambienti();
        self.nodi.clear();
        self.ricarica_uscite();
        self.riavvia_la_shell();
        let aggiornato = ion_aggiornato();
        if aggiornato {
            tracing::warn!("corewm-ion è stato aggiornato: la versione nuova parte al prossimo accesso");
        }
        aggiornato
    }

    /// Riapplica monitor.toml ai monitor collegati (scale, posizioni, modi
    /// scritti a mano o da un'altra sessione).
    pub fn ricarica_uscite(&mut self) {
        let cambi: Vec<crate::uscite::Cambio> =
            self.uscite_note.iter().filter_map(|o| crate::uscite::ricordata(&o.name())).collect();
        self.monitor_generale = crate::uscite::generale();
        if !cambi.is_empty() {
            self.applica_uscite(&cambi, false, false);
        }
        self.applica_scale();
        self.aggiorna_elenchi();
    }

    /// Legge dalla configurazione il tasto dell'anello.
    /// All'avvio si aspetta la risposta (tasti, input e spazi servono subito).
    pub fn ricarica_config(&mut self) {
        let ctl = std::env::var("COREWM_CTL").unwrap_or_else(|_| "corewmctl".into());
        let testo = std::process::Command::new(ctl)
            .args(["--json", "config", "--ion"])
            .output()
            .ok()
            .filter(|o| o.status.success())
            .map(|o| String::from_utf8_lossy(&o.stdout).to_string());
        self.applica_config(testo);
    }

    /// Con la sessione avviata la risposta arriva senza fermare ION.
    pub fn ricarica_config_in_disparte(&mut self) {
        self.domande_config = self.domande_config.wrapping_add(1);
        let n = self.domande_config;
        self.ctl_in_disparte(vec!["--json".into(), "config".into(), "--ion".into()], move |st, uscita| {
            if n != st.domande_config {
                return;
            }
            // senza risposta si tiene la configurazione attuale
            if let Some(u) = uscita {
                st.applica_config(Some(String::from_utf8_lossy(&u).to_string()));
            }
        });
    }

    fn applica_config(&mut self, testo: Option<String>) {
        let config = testo.and_then(|t| serde_json::from_str::<serde_json::Value>(&t).ok()).unwrap_or_default();
        // Mod+Invio apre il terminale delle impostazioni ("terminal")
        if !self.terminale_fisso {
            if let Some(t) = config["terminal"].as_str().filter(|t| !t.trim().is_empty()) {
                self.terminale = t.to_string();
            }
        }
        let scelto = config["ring_key"].as_str().map(String::from).unwrap_or_else(|| "Super".into());
        let prima = self.disposizione_predefinita;
        self.disposizione_predefinita = match config["layout"].as_str() {
            Some("stack") => Disposizione::Pila,
            _ => Disposizione::Colonne,
        };
        if prima != self.disposizione_predefinita {
            // scelta nelle Impostazioni: vale per tutti gli spazi, anche quelli
            // cambiati con Super+T
            self.disposizioni.clear();
            self.disponi();
        }
        // [regole]: "firefox" = "spazio=2, monitor=DP-1"
        self.regole = config["rules"]
            .as_object()
            .map(|m| m.iter().filter_map(|(k, v)| v.as_str().map(|v| Regola::da_testo(k, v))).collect())
            .unwrap_or_default();
        self.fluttuanti = config["floating"]
            .as_array()
            .map(|v| v.iter().filter_map(|x| x.as_str().map(String::from)).collect())
            .unwrap_or_default();
        self.larghezza_colonne = larghezza_da_config(&config["column_width"]);
        // [spazi]: nomi, disposizione e monitor per spazio, tasto centrale
        let mut nomi = HashMap::new();
        let mut disposizioni = HashMap::new();
        let mut monitor = HashMap::new();
        let mut tasto = "always".to_string();
        let mut righe = true;
        if let Some(m) = config["workspaces"].as_object() {
            for (k, x) in m {
                let Some(x) = x.as_str() else { continue };
                if k == "middle_click" {
                    tasto = x.to_string();
                    continue;
                }
                if k == "monitor" {
                    righe = x != "separate";
                    continue;
                }
                let Some((n, campo)) = k.split_once('.') else { continue };
                let Ok(n) = n.parse::<u32>() else { continue };
                if !(1..=SPAZI_MAX).contains(&n) {
                    continue;
                }
                match campo {
                    "name" => {
                        nomi.insert(n, x.to_string());
                    }
                    "layout" => {
                        disposizioni.insert(n, if x == "stack" { Disposizione::Pila } else { Disposizione::Colonne });
                    }
                    "monitor" => {
                        monitor.insert(n, x.to_string());
                    }
                    _ => {}
                }
            }
        }
        if disposizioni != self.disposizioni_config {
            // la scelta nelle Impostazioni vince su quella fatta con Super+T
            for n in disposizioni.keys().chain(self.disposizioni_config.keys()) {
                self.disposizioni.remove(n);
            }
            self.disposizioni_config = disposizioni;
            self.disponi();
        }
        self.nomi_spazi = nomi;
        self.monitor_spazi = monitor;
        self.tasto_centrale = tasto;
        self.imposta_spazi_righe(righe);
        // [input] e [scorciatoie]
        let input = crate::impostazioni_input::Input::da_config(&config["input"]);
        if input != self.input {
            self.applica_input(input);
        }
        self.scorciatoie = crate::impostazioni_input::scorciatoie(&config["shortcuts"]);
        // distanze delle tessere: "tema" o pixel
        let px = |v: &serde_json::Value| -> Option<i32> {
            v.as_i64().or_else(|| v.as_str().and_then(|s| s.trim().trim_end_matches("px").parse::<i64>().ok())).map(|n| n.clamp(0, 200) as i32)
        };
        let (fessura, margine) = (px(&config["gap"]).map(|n| n.min(64)), px(&config["margin"]).unwrap_or(0));
        if fessura != self.fessura_config || margine != self.margine {
            self.fessura_config = fessura;
            self.margine = margine;
            self.disponi();
        }
        self.anim_ms = crate::animazioni::durata_da_config(&config["animations"]);
        self.applica_a11y(crate::accessibilita::Accessibilita::da_config(&config["accessibility"]));
        // gradiente delle decorazioni: numero o testo ("50", "0" = spento)
        // gradiente_finestre e gradiente_pulsanti: in proporzione al generale
        // (100 = uguale; -1 o assenti = uguale), al massimo 200
        let num = |v: &serde_json::Value| v.as_i64().or_else(|| v.as_str().and_then(|s| s.trim().trim_end_matches('%').parse().ok()));
        let generale = num(&config["gradient"]).map(|n| n.clamp(0, 200) as u16).unwrap_or(100);
        let proprio = |v: &serde_json::Value| {
            num(v).filter(|n| *n >= 0).map(|n| (u32::from(generale) * n.min(200) as u32 / 100).min(200) as u16).unwrap_or(generale)
        };
        self.gradiente = proprio(&config["window_gradient"]);
        self.gradiente_pulsanti = proprio(&config["button_gradient"]);
        if let Some(l) = config["language"].as_str().filter(|l| !l.is_empty()) {
            self.lingua = l.to_string();
        }
        if let Some(icone) = config["icons"].as_str() {
            if icone != self.tema_icone {
                self.tema_icone = icone.to_string();
                // la shell legge il tema di icone solo all'avvio
                self.riavvia_shell = true;
            }
        }
        let scala = crate::scala::da_config(&config["scale"]);
        if scala != self.scala_config {
            // la scala generale cambiata (Impostazioni → Aspetto) vale per
            // tutti i monitor: si dimenticano le scale dei singoli monitor
            if self.scala_letta {
                crate::uscite::dimentica_scale();
            }
            self.scala_config = scala;
        }
        self.scala_letta = true;
        // anche al primo giro: i monitor partono con la scala automatica
        self.applica_scale();
        let next = config["decorations"].as_str() == Some("next");
        if next != self.decorazioni_next {
            self.decorazioni_next = next;
            let finestre: Vec<Window> = self.finestre.iter().filter(|f| f.verificata).map(|f| f.window.clone()).collect();
            for w in finestre {
                let csd = self.vuole_csd(&w);
                if let Some(f) = self.finestra_mut(&w) {
                    if f.csd != csd {
                        if let Some(g) = f.geo_fluttuante.as_mut() {
                            g.h += if csd { -BARRA } else { BARRA };
                        }
                        f.csd = csd;
                        f.deco = None;
                    }
                }
            }
            self.disponi();
        }
        let liberi = config["dialogs"].as_str() == Some("free");
        if liberi != self.dialoghi_liberi {
            self.dialoghi_liberi = liberi;
            // scelta nuova: vale anche per i dialoghi sganciati a mano
            for f in self.finestre.iter_mut() {
                f.staccata = false;
            }
            self.disponi();
        }
        let mut blocco = config["lock"].as_str().unwrap_or("corewm").to_string();
        // blocco integrato: lo fa la shell (che ripiega su swaylock se non può)
        if blocco == "corewm" || blocco.trim().is_empty() {
            blocco = "\"${COREWM_CTL:-corewmctl}\" shell-call lock lock".to_string();
        }
        if self.sessione {
            // i tempi li conta ION (alimentazione.rs); swayidle blocca prima della sospensione
            self.aggiorna_swayidle(&blocco, 0);
        }
        self.alimentazione.comando_blocco = blocco;
        self.alimentazione.regole = crate::alimentazione::Regole::da_config(&config);
        self.aggiorna_inibitore_coperchio();
        let mut c = crate::tasti::analizza(&scelto).or_else(|| crate::tasti::analizza("Super"));
        if self.annidato {
            let al_posto = match self.modificatore {
                Modificatore::Alt => crate::tasti::Modificatore::Alt,
                Modificatore::Super => crate::tasti::Modificatore::Super,
            };
            c = c.map(|c| crate::tasti::adatta_annidato(c, al_posto));
        }
        tracing::info!("tasto dell'anello: {scelto} ({c:?})");
        self.tasto_anello = c;
    }

    /// Frame callback per le superfici che non sono finestre né livelli:
    /// sblocco e cursore dei client.
    pub fn frame_extra(&self, o: &Output, tempo: std::time::Duration) {
        use smithay::desktop::utils::send_frames_surface_tree;
        if let Some(b) = &self.blocco {
            for (n, l) in b {
                if *n == o.name() {
                    send_frames_surface_tree(l.wl_surface(), o, tempo, Some(std::time::Duration::ZERO), |_, _| Some(o.clone()));
                }
            }
        }
        if let smithay::input::pointer::CursorImageStatus::Surface(c) = &self.cursore {
            send_frames_surface_tree(c, o, tempo, Some(std::time::Duration::ZERO), |_, _| Some(o.clone()));
        }
    }

    /// La finestra con il fuoco ha catturato la tastiera?
    pub fn tastiera_catturata(&self) -> bool {
        use smithay::wayland::keyboard_shortcuts_inhibit::KeyboardShortcutsInhibitorSeat;
        let Some(s) = self.seat.get_keyboard().and_then(|k| k.current_focus()) else { return false };
        self.seat.keyboard_shortcuts_inhibitor_for_surface(&s).map(|i| i.is_active()).unwrap_or(false)
    }

    /// Id delle finestre che tengono la tastiera catturata (per la barra magenta),
    /// da almeno CATTURA_VISIBILE_MS.
    pub fn catturate(&self) -> Vec<u64> {
        use smithay::reexports::wayland_server::Resource;
        use smithay::wayland::keyboard_shortcuts_inhibit::KeyboardShortcutsInhibitorSeat;
        self.finestre
            .iter()
            .filter(|f| {
                let Some(t) = f.window.toplevel() else { return false };
                let attivo = self.seat.keyboard_shortcuts_inhibitor_for_surface(t.wl_surface()).map(|i| i.is_active()).unwrap_or(false);
                attivo
                    && self
                        .catture_da
                        .get(&t.wl_surface().id())
                        .map(|d| d.elapsed() >= std::time::Duration::from_millis(CATTURA_VISIBILE_MS))
                        .unwrap_or(true)
            })
            .map(|f| f.id)
            .collect()
    }

    /// Qualcosa da liberare con Mod+Esc fuori dalla tastiera catturata: il
    /// mouse preso dalla condivisione o il puntatore bloccato da una finestra.
    pub fn qualcosa_preso(&self) -> bool {
        if self.condivisione.presa {
            return true;
        }
        let Some(p) = self.seat.get_pointer() else { return false };
        let Some(fuoco) = p.current_focus() else { return false };
        smithay::wayland::pointer_constraints::with_pointer_constraint(&fuoco, &p, |c| c.map(|c| c.is_active()).unwrap_or(false))
    }

    /// Un clic dentro una finestra che aveva catturato la tastiera (rilasciata
    /// con Mod+Esc) gliela ridà, come fanno i visualizzatori di VM.
    pub fn ricattura_al_clic(&mut self) {
        use smithay::wayland::keyboard_shortcuts_inhibit::KeyboardShortcutsInhibitorSeat;
        let Some(s) = self.seat.get_keyboard().and_then(|k| k.current_focus()) else { return };
        if let Some(i) = self.seat.keyboard_shortcuts_inhibitor_for_surface(&s) {
            if !i.is_active() {
                tracing::info!("tastiera di nuovo catturata dalla finestra (clic)");
                i.activate();
            }
        }
    }

    /// Mod+Esc: rilascia tastiera catturata e puntatore bloccato (la tastiera
    /// si ricattura con un clic nella finestra).
    pub fn rilascia_cattura(&mut self) {
        use smithay::wayland::keyboard_shortcuts_inhibit::KeyboardShortcutsInhibitorSeat;
        // mouse preso dalla condivisione: Mod+Esc lo restituisce al desktop
        if self.condivisione_rilascia("key") {
            tracing::info!("mouse rilasciato dalla condivisione");
            return;
        }
        let Some(s) = self.seat.get_keyboard().and_then(|k| k.current_focus()) else { return };
        if let Some(i) = self.seat.keyboard_shortcuts_inhibitor_for_surface(&s) {
            if i.is_active() {
                tracing::info!("tastiera rilasciata dalla finestra");
                i.inactivate();
            }
        }
        if let Some(p) = self.seat.get_pointer() {
            if let Some(fuoco) = p.current_focus() {
                smithay::wayland::pointer_constraints::with_pointer_constraint(&fuoco, &p, |c| {
                    if let Some(c) = c {
                        if c.is_active() {
                            c.deactivate();
                        }
                    }
                });
            }
        }
    }

    /// Terminale rapido: mostra o nasconde la finestra con app_id corewm-scratch
    /// (lo spazio 0 non si vede mai). Restituisce false se non esiste ancora.
    pub fn alterna_scratch(&mut self) -> bool {
        let Some(i) = self.finestre.iter().position(|f| CoreWm::titolo(&f.window).1 == "corewm-scratch") else {
            return false;
        };
        let w = self.finestre[i].window.clone();
        let attivo = self.spazio_attivo();
        if self.finestre[i].spazio == attivo && self.attiva().as_ref() == Some(&w) {
            self.finestre[i].spazio = 0;
            self.disponi();
            let p = self.preferita(attivo);
            self.imposta_fuoco(p);
        } else {
            // in tessera come le altre finestre (si può sempre rendere fluttuante)
            self.finestre[i].spazio = attivo;
            self.disponi();
            self.dai_fuoco(Some(w));
        }
        true
    }

    /// In sessione: swayidle blocca dopo i minuti scelti e prima della sospensione.
    pub fn aggiorna_swayidle(&mut self, blocco: &str, minuti: i64) {
        if let Some((figlio, b, m)) = &mut self.swayidle {
            let vivo = matches!(figlio.try_wait(), Ok(None));
            if vivo && b == blocco && *m == minuti {
                return;
            }
            let _ = figlio.kill();
            let _ = figlio.wait();
        }
        self.swayidle = None;
        let blocco = blocco.trim();
        if blocco.is_empty() {
            return;
        }
        // prima della sospensione il blocco deve staccarsi subito (-f per swaylock)
        let staccato = if blocco.starts_with("swaylock") && !blocco.contains(" -f") && !blocco.contains("--daemonize") {
            format!("{blocco} -f")
        } else {
            blocco.to_string()
        };
        let mut c = std::process::Command::new("swayidle");
        c.arg("-w");
        if minuti > 0 {
            c.args(["timeout", &(minuti * 60).to_string(), &staccato]);
        }
        c.args(["before-sleep", &staccato]).env("WAYLAND_DISPLAY", &self.socket_name);
        match c.spawn() {
            Ok(f) => {
                if minuti > 0 {
                    tracing::info!("swayidle: blocco dopo {minuti} minuti e prima della sospensione con «{staccato}»");
                } else {
                    tracing::info!("swayidle: blocco solo prima della sospensione con «{staccato}»");
                }
                self.swayidle = Some((f, blocco.to_string(), minuti));
            }
            Err(e) => tracing::warn!("swayidle non avviato ({e}): niente blocco automatico"),
        }
    }

    /// Apre o chiude l'anello della shell.
    pub fn alterna_anello(&self) {
        self.esegui(&self.chiamata_shell("ring toggle"));
    }

    // -------------------------------------------------------- input di gruppo

    /// Riduce una finestra nella barra (o la ripristina). Ridotta esce dal
    /// tiling; tornando riprende posto, misura e stato di prima.
    pub fn imposta_minimizzata(&mut self, w: &Window, si: bool) {
        // un dialogo si riduce con la sua finestra
        let w = &self.radice_dialogo(w);
        let attiva = self.attiva().map(|a| &self.radice_dialogo(&a) == w).unwrap_or(false);
        let Some(f) = self.finestra_mut(w) else { return };
        if f.minimizzata == si {
            return;
        }
        f.minimizzata = si;
        let n = f.spazio;
        if si {
            self.inizia_riduzione(w);
            self.disponi();
            if attiva {
                let altra = self.preferita(n);
                self.imposta_fuoco(altra);
            }
        } else {
            if let Some(f) = self.finestra_mut(w) {
                f.moto.riduzione = None;
            }
            self.inizia_comparsa(w);
            self.dai_fuoco(Some(w.clone()));
        }
    }

    /// Mette o toglie una finestra dal gruppo di input.
    pub fn alterna_gruppo(&mut self, w: &Window) {
        if let Some(f) = self.finestra_mut(w) {
            f.gruppo = !f.gruppo;
        }
    }

    pub fn svuota_gruppo(&mut self) {
        for f in &mut self.finestre {
            f.gruppo = false;
        }
    }

    /// Ripete un tasto premuto nelle altre finestre del gruppo, se il fuoco è
    /// su una finestra del gruppo. Ogni copia è un breve ingresso: enter,
    /// modificatori, tasto, leave; la finestra attiva non perde il fuoco.
    pub fn replica_tasto(&mut self, codice: u32, mods: smithay::input::keyboard::ModifiersState, tempo: u32) {
        if self.blocco.is_some() {
            return;
        }
        let Some(kb) = self.seat.get_keyboard() else { return };
        let Some(fuoco) = kb.current_focus() else { return };
        use smithay::utils::IsAlive;
        use smithay::wayland::seat::WaylandFocus;
        let membri: Vec<WlSurface> = self
            .finestre
            .iter()
            .filter(|f| f.gruppo && f.window.alive())
            .filter_map(|f| f.window.wl_surface().map(|s| s.into_owned()))
            .collect();
        if !membri.contains(&fuoco) || membri.len() < 2 {
            return;
        }
        let m = mods.serialized;
        let cliente_fuoco = fuoco.client();
        let mut ritocca = false;
        for s in membri.iter().filter(|s| **s != fuoco) {
            let Some(cliente) = s.client() else { continue };
            for kbd in kb.client_keyboards(&cliente) {
                let serial = u32::from(smithay::utils::SERIAL_COUNTER.next_serial());
                kbd.enter(serial, s, Vec::new());
                kbd.modifiers(serial, m.depressed, m.latched, m.locked, m.layout_effective);
                kbd.key(serial, tempo, codice.saturating_sub(8), smithay::reexports::wayland_server::protocol::wl_keyboard::KeyState::Pressed);
                kbd.leave(serial, s);
            }
            // un solo client per più finestre (foot --server): la finestra
            // attiva deve riavere il fuoco prima del tasto vero
            if cliente_fuoco.as_ref().map(|c| c.id()) == Some(cliente.id()) {
                ritocca = true;
            }
        }
        if ritocca {
            if let Some(c) = cliente_fuoco {
                for kbd in kb.client_keyboards(&c) {
                    let serial = u32::from(smithay::utils::SERIAL_COUNTER.next_serial());
                    kbd.enter(serial, &fuoco, Vec::new());
                    kbd.modifiers(serial, m.depressed, m.latched, m.locked, m.layout_effective);
                }
            }
        }
    }

    // -------------------------------------------------------- monitor

    pub fn descrivi_uscite(&self) -> Vec<crate::uscite::Descrizione> {
        self.uscite_note
            .iter()
            .map(|o| crate::uscite::Descrizione::di(o, self.space.outputs().any(|x| x == o) || self.specchi.contains_key(&o.name())))
            .collect()
    }

    /// Applica (o solo prova) una configurazione dei monitor. I monitor non
    /// citati restano come sono. Falso se qualcosa non si può fare.
    pub fn applica_uscite(&mut self, cambi: &[crate::uscite::Cambio], prova: bool, salva: bool) -> bool {
        use crate::uscite::scegli_modo;
        // annidato la finestra ospite ("winit") ha misura e rotazione sue;
        // i monitor virtuali di prova si configurano come quelli veri
        let annidato_tutto = self.tty.is_none();
        for c in cambi {
            let Some(o) = self.uscite_note.iter().find(|o| o.name() == c.nome).cloned() else {
                return false;
            };
            let annidato = annidato_tutto && o.name() == "winit";
            if !c.attivo {
                // annidato c'è una sola finestra-monitor: non si spegne
                if annidato {
                    return false;
                }
                continue;
            }
            // uno specchio copia un altro monitor noto (non sé stesso)
            if let Some(src) = c.specchio.as_deref().filter(|s| !s.is_empty()) {
                if annidato || src == c.nome || !self.uscite_note.iter().any(|o| o.name() == src) {
                    return false;
                }
                if cambi.iter().any(|x| x.nome == src && (!x.attivo || x.specchio.as_deref().is_some_and(|s| !s.is_empty()))) {
                    return false;
                }
            }
            if let Some(m) = c.modo {
                let Some(m) = scegli_modo(&o.modes(), m) else { return false };
                if annidato && Some(m) != o.current_mode() {
                    return false;
                }
            }
            // annidato la finestra ospite ha già la sua rotazione
            if annidato && c.rotazione.is_some_and(|t| t != o.current_transform()) {
                return false;
            }
        }
        // quanti monitor estendono lo schermo dopo il cambio (gli specchi no)
        let accesi = self
            .uscite_note
            .iter()
            .filter(|o| match cambi.iter().find(|c| c.nome == o.name()) {
                Some(c) => {
                    c.attivo
                        && match c.specchio.as_deref() {
                            Some(s) => s.is_empty(),
                            None => !self.specchi.contains_key(&o.name()),
                        }
                }
                None => self.space.outputs().any(|x| x == *o),
            })
            .count();
        if accesi == 0 {
            return false;
        }
        if prova {
            return true;
        }
        for c in cambi {
            let Some(o) = self.uscite_note.iter().find(|o| o.name() == c.nome).cloned() else { continue };
            let era_acceso = self.space.outputs().any(|x| x == &o);
            let era_specchio = self.specchi.contains_key(&c.nome);
            if !c.attivo {
                self.specchi.remove(&c.nome);
                if era_acceso {
                    self.space.unmap_output(&o);
                }
                crate::tty::accendi(self, &o, false);
                continue;
            }
            if let Some(m) = c.modo.and_then(|m| scegli_modo(&o.modes(), m)) {
                if Some(m) != o.current_mode() {
                    if annidato_tutto {
                        // monitor virtuale di prova: niente DRM
                        if o.name() != "winit" {
                            o.change_current_state(Some(m), None, None, None);
                        }
                    } else if !crate::tty::cambia_modo(self, &o, m) {
                        return false;
                    }
                }
            }
            // duplica un altro monitor: fuori dallo spazio, la scala la decide la sorgente
            let diventa_specchio = match c.specchio.as_deref() {
                Some(s) => !s.is_empty(),
                None => era_specchio,
            };
            if diventa_specchio {
                if let Some(s) = c.specchio.as_deref().filter(|s| !s.is_empty()) {
                    self.specchi.insert(c.nome.clone(), s.to_string());
                }
                if era_acceso {
                    self.space.unmap_output(&o);
                }
                if c.rotazione.is_some() {
                    o.change_current_state(None, c.rotazione, None, None);
                }
                crate::tty::accendi(self, &o, true);
                continue;
            }
            self.specchi.remove(&c.nome);
            // un monitor riacceso senza posizione va a destra degli altri
            // da specchio torna con la sua scala
            let scala = match c.scala {
                Some(s) if s == 0.0 => Some(self.scala_generale(&o)),
                Some(s) => Some(s),
                None => era_specchio.then(|| self.scala_per(&o)),
            };
            if let Some(s) = scala {
                o.change_current_state(None, None, Some(smithay::output::Scale::Fractional(s)), None);
            }
            let pos = c.posizione.map(Point::from).unwrap_or_else(|| {
                if era_acceso {
                    o.current_location()
                } else {
                    Point::from(self.posto_libero(&o, crate::uscite::Nuovi::Destra))
                }
            });
            o.change_current_state(None, c.rotazione, None, Some(pos));
            self.space.map_output(&o, pos);
            if !era_acceso {
                crate::tty::accendi(self, &o, true);
            }
        }
        self.ripara_uscite();
        if salva {
            let attuali: Vec<crate::uscite::Cambio> = cambi
                .iter()
                .filter_map(|c| self.uscite_note.iter().find(|o| o.name() == c.nome))
                .map(|o| {
                    let acceso = self.space.outputs().any(|x| x == o);
                    let m = o.current_mode();
                    let specchio = self.specchi.get(&o.name()).cloned();
                    crate::uscite::Cambio {
                        nome: o.name(),
                        attivo: acceso || specchio.is_some(),
                        specchio,
                        modo: m.map(|m| (m.size.w, m.size.h, m.refresh)),
                        posizione: Some((o.current_location().x, o.current_location().y)),
                        rotazione: Some(o.current_transform()),
                        // la scala di uno specchio la decide la sorgente: non si ricorda;
                        // degli altri solo se è stata scelta per quel monitor (altrimenti
                        // vale la scala generale di corewm.toml)
                        scala: if self.specchi.contains_key(&o.name()) {
                            None
                        } else if cambi.iter().any(|c| c.nome == o.name() && c.scala == Some(0.0)) {
                            None
                        } else if cambi.iter().any(|c| c.nome == o.name() && c.scala.is_some()) {
                            Some(o.current_scale().fractional_scale())
                        } else {
                            crate::uscite::ricordata(&o.name()).and_then(|r| r.scala)
                        },
                    }
                })
                .collect();
            crate::uscite::ricorda(&attuali);
        }
        // la scala automatica dipende dalla risoluzione: con un modo nuovo (o un
        // monitor riacceso) si ricalcola, se non è stata scelta in questo cambio
        if cambi.iter().all(|c| c.scala.is_none()) {
            self.applica_scale();
        }
        tracing::info!("monitor riconfigurati: {}", cambi.iter().map(|c| c.nome.as_str()).collect::<Vec<_>>().join(", "));
        true
    }

    /// Host o tema cambiati: gli ambienti si richiedono tutti (intanto
    /// restano quelli di prima).
    pub fn svuota_ambienti(&mut self) {
        self.ambienti.svuota();
        let titoli: Vec<String> = self.space.elements().filter_map(|w| crate::ambienti::host_da_titolo(&Self::titolo(w).0)).collect();
        self.risolvi_ambienti(titoli.iter().map(|s| s.as_str()));
    }

    /// Elenchi delle finestre (barre, task manager) e stato per gli iscritti
    /// IPC: al più ogni PASSO_ELENCHI, con un ultimo giro programmato perché
    /// l'ultimo cambio arrivi sempre. Rifarli a ogni giro del ciclo (centinaia
    /// al secondo, uno per evento) costruiva e confrontava ogni volta tutto lo
    /// stato in JSON e teneva un core occupato.
    pub fn elenchi_e_notifiche(&mut self) {
        const PASSO_ELENCHI: std::time::Duration = std::time::Duration::from_millis(40);
        let passato = self.ultimi_elenchi.elapsed();
        if passato >= PASSO_ELENCHI {
            self.ultimi_elenchi = Instant::now();
            self.aggiorna_elenchi();
            crate::ipc::notifica(self);
            return;
        }
        if self.elenchi_programmati {
            return;
        }
        self.elenchi_programmati = true;
        let _ = self.ciclo.insert_source(
            smithay::reexports::calloop::timer::Timer::from_duration(PASSO_ELENCHI - passato),
            |_, _, st| {
                st.elenchi_programmati = false;
                st.ultimi_elenchi = Instant::now();
                st.aggiorna_elenchi();
                crate::ipc::notifica(st);
                let _ = st.display_handle.flush_clients();
                smithay::reexports::calloop::timer::TimeoutAction::Drop
            },
        );
    }

    /// Chiede a corewmctl, fuori dal ciclo, l'ambiente degli host nuovi.
    fn risolvi_ambienti<'a>(&mut self, host: impl Iterator<Item = &'a str>) {
        let Some((generazione, nuovi)) = self.ambienti.da_chiedere(host) else { return };
        let mut argomenti = vec!["--json".to_string(), "environment".to_string()];
        argomenti.extend(nuovi.iter().cloned());
        self.ctl_in_disparte(argomenti, move |st, risposta| {
            st.ambienti.applica(generazione, &nuovi, risposta.as_deref());
        });
    }

    /// Esegue corewmctl in un thread e consegna l'uscita (None se fallisce)
    /// al ciclo di ION: un corewmctl lento (disco freddo all'avvio o dopo un
    /// lungo blocco) non deve fermare il disegno né l'input.
    pub fn ctl_in_disparte<F>(&mut self, argomenti: Vec<String>, f: F)
    where
        F: FnOnce(&mut CoreWm, Option<Vec<u8>>) + 'static,
    {
        use smithay::reexports::calloop::channel::{channel, Event};
        let (tx, rx) = channel::<Option<Vec<u8>>>();
        let ctl = std::env::var("COREWM_CTL").unwrap_or_else(|_| "corewmctl".into());
        let avvio = std::thread::Builder::new().name("corewmctl".into()).spawn(move || {
            let uscita = std::process::Command::new(ctl)
                .args(&argomenti)
                .stdin(std::process::Stdio::null())
                .stderr(std::process::Stdio::null())
                .output()
                .ok()
                .filter(|o| o.status.success())
                .map(|o| o.stdout);
            let _ = tx.send(uscita);
        });
        if avvio.is_err() {
            f(self, None);
            return;
        }
        let mut f = Some(f);
        let token = std::rc::Rc::new(std::cell::Cell::new(None));
        let t = token.clone();
        let esito = self.ciclo.insert_source(rx, move |ev, _, st: &mut CoreWm| {
            let uscita = match ev {
                Event::Msg(u) => u,
                Event::Closed => None,
            };
            if let Some(f) = f.take() {
                f(st, uscita);
            }
            if let Some(tk) = t.take() {
                st.ciclo.remove(tk);
            }
        });
        match esito {
            Ok(tk) => token.set(Some(tk)),
            Err(e) => tracing::warn!("corewmctl in disparte: {e}"),
        }
    }

    /// Tiene allineati gli elenchi delle finestre per barre e task manager.
    pub fn aggiorna_elenchi(&mut self) {
        let descr = self.descrivi_uscite();
        let dh = self.display_handle.clone();
        self.uscite.aggiorna(&dh, descr);
        let titoli: Vec<String> = self.space.elements().filter_map(|w| crate::ambienti::host_da_titolo(&Self::titolo(w).0)).collect();
        self.risolvi_ambienti(titoli.iter().map(|s| s.as_str()));
        // un dialogo agganciato non è un task a sé: per la barra c'è la sua
        // finestra, attiva anche quando la tastiera è del dialogo
        let attiva = self.attiva().map(|w| self.radice_dialogo(&w));
        let info: Vec<crate::elenco_wlr::Info> = self
            .finestre
            .iter()
            .enumerate()
            .filter(|(i, f)| f.verificata && self.agganciata(*i).is_none())
            .map(|(_, f)| {
                let (titolo, app) = CoreWm::titolo(&f.window);
                let uscita = self
                    .space
                    .outputs_for_element(&f.window)
                    .into_iter()
                    .next()
                    .or_else(|| self.uscita_di_spazio(f.spazio))
                    .or_else(|| self.uscita());
                crate::elenco_wlr::Info {
                    id: f.id,
                    titolo,
                    app,
                    attiva: attiva.as_ref() == Some(&f.window),
                    massimizzata: f.massimizzata,
                    schermo_intero: f.schermo_intero,
                    minimizzata: f.minimizzata,
                    uscita,
                }
            })
            .collect();
        let dh = self.display_handle.clone();
        self.elenco_wlr.aggiorna(&dh, &info);
    }

    /// Il comando per chiamare la shell di questa sessione:
    /// "qs -c corewm ipc --pid N call ARGOMENTI". Con più sessioni Core:WM
    /// (più console) ci sono più shell, e "qs ipc" senza --pid parla con
    /// la più vecchia, cioè con quella di un'altra console.
    pub fn chiamata_shell(&self, argomenti: &str) -> String {
        match pid_shell(&self.socket_name.to_string_lossy()) {
            Some(pid) => format!("qs -c corewm ipc --pid {pid} call {argomenti}"),
            None => format!("qs -c corewm ipc call {argomenti}"),
        }
    }

    pub fn esegui(&self, comando: &str) {
        tracing::info!("avvio: {comando}");
        let r = std::process::Command::new("sh")
            .arg("-c")
            .arg(comando)
            .env("WAYLAND_DISPLAY", &self.socket_name)
            .env("XDG_CURRENT_DESKTOP", "CoreWM")
            .env_remove("SWAYSOCK")
            .spawn();
        if let Err(e) = r {
            tracing::warn!("impossibile avviare {comando}: {e}");
        }
    }
}

/// Misure minime e massime dichiarate dalla finestra (0 = nessun limite).
pub fn misure(w: &Window) -> (smithay::utils::Size<i32, Logical>, smithay::utils::Size<i32, Logical>) {
    let Some(t) = w.toplevel() else { return (Default::default(), Default::default()) };
    with_states(t.wl_surface(), |s| {
        let mut c = s.cached_state.get::<smithay::wayland::shell::xdg::SurfaceCachedState>();
        let c = c.current();
        (c.min_size, c.max_size)
    })
}

/// Misura fissa in almeno una dimensione (stessa regola di Sway): splash,
/// finestre di avanzamento, piccoli strumenti che non si allargano.
pub fn misura_fissa(min: smithay::utils::Size<i32, Logical>, max: smithay::utils::Size<i32, Logical>) -> bool {
    min.w > 0 && min.h > 0 && (min.w == max.w || min.h == max.h)
}

/// Confronto con * (qualsiasi sequenza) e ? (un carattere), senza maiuscole.
/// Regola per app ([regole] di corewm.toml, o un posto chiesto una volta
/// dal ripristino della sessione): dove e come si apre una finestra.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Regola {
    /// app_id o titolo, con * e ?
    pub modello: String,
    pub spazio: Option<u32>,
    pub monitor: Option<String>,
    pub fluttuante: Option<bool>,
    pub larghezza: Option<f64>,
    pub massimizzata: bool,
    /// fluttuante: altezza e posizione dell'angolo in alto a sinistra, in
    /// frazioni dell'area libera del monitor (gli scenari di Monarch)
    pub altezza: Option<f64>,
    pub x: Option<f64>,
    pub y: Option<f64>,
}

impl Regola {
    /// "spazio=3, monitor=DP-1, fluttuante, larghezza=0.5, massimizzata"
    pub fn da_testo(modello: &str, testo: &str) -> Regola {
        let mut r = Regola { modello: modello.to_string(), ..Default::default() };
        for parte in testo.split(',').map(str::trim).filter(|p| !p.is_empty()) {
            let (k, v) = parte.split_once('=').map(|(k, v)| (k.trim(), v.trim())).unwrap_or((parte, ""));
            match k {
                "workspace" => r.spazio = v.parse().ok().filter(|n| (1..=SPAZI_MAX).contains(n)),
                "monitor" | "output" => r.monitor = (!v.is_empty()).then(|| v.to_string()),
                "floating" | "float" => r.fluttuante = Some(v != "false" && v != "no"),
                "tile" => r.fluttuante = Some(false),
                "width" => {
                    r.larghezza = v.trim_end_matches('%').parse::<f64>().ok().map(|x| if x > 1.0 { x / 100.0 } else { x }).filter(|x| *x > 0.05 && *x <= 1.0)
                }
                "maximized" => r.massimizzata = v != "false" && v != "no",
                "height" => r.altezza = frazione(v).filter(|x| *x > 0.05),
                "x" => r.x = frazione(v),
                "y" => r.y = frazione(v),
                _ => {}
            }
        }
        r
    }
}

/// Lo stato dei LED di xkb nei bit di libinput.
pub fn led_libinput(s: smithay::input::keyboard::LedState) -> smithay::reexports::input::Led {
    use smithay::reexports::input::Led;
    let mut l = Led::empty();
    l.set(Led::NUMLOCK, s.num == Some(true));
    l.set(Led::CAPSLOCK, s.caps == Some(true));
    l.set(Led::SCROLLLOCK, s.scroll == Some(true));
    l
}

/// "0.5", "50%" o "50" (percentuale) → 0.5, tra 0 e 1.
fn frazione(v: &str) -> Option<f64> {
    v.trim_end_matches('%').parse::<f64>().ok().map(|x| if x > 1.0 { x / 100.0 } else { x }).filter(|x| (0.0..=1.0).contains(x))
}

pub fn corrisponde(regola: &str, testo: &str) -> bool {
    let r: Vec<char> = regola.to_lowercase().chars().collect();
    let t: Vec<char> = testo.to_lowercase().chars().collect();
    let (mut i, mut j, mut stella, mut ritorno) = (0usize, 0usize, None::<usize>, 0usize);
    while j < t.len() {
        if i < r.len() && (r[i] == '?' || r[i] == t[j]) {
            i += 1;
            j += 1;
        } else if i < r.len() && r[i] == '*' {
            stella = Some(i);
            ritorno = j;
            i += 1;
        } else if let Some(s) = stella {
            i = s + 1;
            ritorno += 1;
            j = ritorno;
        } else {
            return false;
        }
    }
    while i < r.len() && r[i] == '*' {
        i += 1;
    }
    !r.is_empty() && i == r.len()
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Disposizione {
    /// Colonne su una striscia che scorre, come Niri.
    Colonne,
    /// Tessera principale a sinistra e pila a destra.
    Pila,
}

pub enum Sotto {
    /// Superficie di un client, posizione della sua origine, e la superficie di
    /// livello a cui appartiene (se è un livello).
    Superficie(WlSurface, Point<f64, Logical>, Option<WlSurface>),
    Barra(Window, Parte),
    Niente,
}

/// app_id di un'app di Core:WM eseguita da Quickshell (vedi app_id_quickshell).
pub struct AppIdCoreWm(pub String);

/// Riconosce le app di Core:WM avviate con "qs -p …/corewm/NOME/shell.qml"
/// (installate o dai sorgenti) e ne dà l'app_id del file .desktop:
/// corewm-NOME. Dalla riga di comando e non dall'ambiente, che passa anche
/// ai programmi avviati da quelle app.
pub fn app_id_quickshell(pid: i32) -> Option<String> {
    let riga = std::fs::read(format!("/proc/{pid}/cmdline")).ok()?;
    identita_da_argomenti(&riga).or_else(|| {
        // Quickshell riavviato senza argomenti: l'identità che il lanciatore
        // gli ha dato (vale solo per un processo di Quickshell)
        let comm = std::fs::read_to_string(format!("/proc/{pid}/comm")).ok()?;
        if !matches!(comm.trim(), "qs" | "quickshell" | ".quickshell-wra") {
            return None;
        }
        let env = std::fs::read(format!("/proc/{pid}/environ")).ok()?;
        let v = env.split(|b| *b == 0).find_map(|r| r.strip_prefix(b"QS_APP_ID="))?;
        let v = std::str::from_utf8(v).ok()?;
        (v.starts_with("corewm-") || v == "morrigan").then(|| v.to_string())
    })
}

fn identita_da_argomenti(riga: &[u8]) -> Option<String> {
    let argomenti: Vec<&[u8]> = riga.split(|b| *b == 0).collect();
    let percorso = argomenti.iter().enumerate().find_map(|(i, a)| {
        if *a == b"-p" || *a == b"--path" {
            argomenti.get(i + 1).copied()
        } else {
            a.strip_prefix(b"--path=")
        }
    });
    let Some(percorso) = percorso else {
        // la shell stessa (qs -c corewm): le sue finestre sono le Impostazioni
        // e i comandi su più host
        let i = argomenti.iter().position(|a| *a == b"-c" || *a == b"--config")?;
        return (*argomenti.get(i + 1)? == b"corewm").then(|| "corewm-settings".to_string());
    };
    let p = std::path::Path::new(std::str::from_utf8(percorso).ok()?);
    let p = if p.extension().map(|e| e == "qml").unwrap_or(false) { p.parent()? } else { p };
    let nome = p.file_name()?.to_str()?;
    let padre = p.parent()?.file_name()?.to_str()?;
    if padre != "corewm" || nome.is_empty() || !nome.chars().all(|c| c.is_ascii_alphanumeric() || c == '-') {
        return None;
    }
    // il selettore dei file non ha un .desktop suo
    Some(if nome == "scegli" { "corewm-file".into() } else if nome == "cal" { "corewm-calendar".into() } else { format!("corewm-{nome}") })
}

/// L'app di Core:WM dal titolo della finestra ("… — Core:File").
fn app_id_dal_titolo(titolo: &str) -> Option<&'static str> {
    if titolo.starts_with("Core:WM — ") {
        return Some("corewm-settings");
    }
    match titolo.rsplit(" — ").next()?.trim() {
        "Core:File" => Some("corewm-file"),
        "Core:Cal" => Some("corewm-calendar"),
        "Core:Edit" => Some("corewm-edit"),
        "Core:view" => Some("corewm-view"),
        "Core:Zettel" => Some("corewm-zettel"),
        "Core:Project" => Some("corewm-project"),
        "Core:handy" => Some("corewm-handy"),
        "Inti" => Some("corewm-inti"),
        "Monarch" => Some("corewm-monarch"),
        _ => None,
    }
}

#[derive(Default)]
pub struct StatoCliente {
    pub compositor_state: CompositorClientState,
}

impl ClientData for StatoCliente {
    fn initialized(&self, _client_id: ClientId) {}
    fn disconnected(&self, _client_id: ClientId, _reason: DisconnectReason) {}
}

#[cfg(test)]
mod test_regole {
    use super::*;

    #[test]
    fn regole_per_app() {
        let r = Regola::da_testo("firefox", "workspace=2, monitor=DP-1, width=50%, maximized");
        assert_eq!(r.spazio, Some(2));
        assert_eq!(r.monitor.as_deref(), Some("DP-1"));
        assert_eq!(r.larghezza, Some(0.5));
        assert!(r.massimizzata);
        assert_eq!(r.fluttuante, None);
        let r = Regola::da_testo("pavu*", "floating");
        assert_eq!(r.fluttuante, Some(true));
        let r = Regola::da_testo("x", "tile, workspace=0, width=0.33");
        assert_eq!((r.fluttuante, r.spazio, r.larghezza), (Some(false), None, Some(0.33)));
        let r = Regola::da_testo("x", "floating, width=0.5, height=40%, x=0.25, y=0");
        assert_eq!((r.larghezza, r.altezza, r.x, r.y), (Some(0.5), Some(0.4), Some(0.25), Some(0.0)));
        let r = Regola::da_testo("x", "x=1.5, height=0.01");
        assert_eq!((r.x, r.altezza), (Some(0.015), None));
    }

    #[test]
    fn regole_con_asterischi() {
        assert!(corrisponde("soffice*", "soffice"));
        assert!(corrisponde("soffice*", "SOFFICE.bin"));
        assert!(corrisponde("*splash*", "LibreOffice Splash"));
        assert!(corrisponde("pavucontrol", "pavucontrol"));
        assert!(!corrisponde("pavucontrol", "pavucontrol-qt"));
        assert!(corrisponde("foo?bar", "foo-bar"));
        assert!(!corrisponde("", "qualcosa"));
        assert!(corrisponde("*", "qualsiasi"));
        assert!(!corrisponde("a*b", "ac"));
    }

    #[test]
    fn misure_fisse() {
        let s = |w, h| smithay::utils::Size::<i32, Logical>::from((w, h));
        assert!(misura_fissa(s(400, 300), s(400, 300)));
        assert!(misura_fissa(s(400, 300), s(400, 0)));
        assert!(!misura_fissa(s(400, 300), s(0, 0)));
        assert!(!misura_fissa(s(0, 0), s(0, 0)));
    }
}

/// larghezza_colonne di corewm.toml: "piena" (predefinita), "auto", una
/// frazione (0.5) o una percentuale ("50%").
pub fn larghezza_da_config(v: &serde_json::Value) -> f64 {
    let n = match v {
        serde_json::Value::Number(n) => n.as_f64(),
        serde_json::Value::String(t) => match t.trim() {
            "auto" => return 0.0,
            "full" | "" => return 1.0,
            t => match t.strip_suffix('%') {
                Some(p) => p.trim().parse::<f64>().ok().map(|p| p / 100.0),
                None => t.parse::<f64>().ok(),
            },
        },
        _ => None,
    };
    match n {
        Some(x) if x > 0.0 && x <= 1.0 => x.max(0.1),
        _ => 1.0,
    }
}

/// La shell (qs -c corewm) di questo compositore: un processo qs o
/// quickshell dello stesso utente con WAYLAND_DISPLAY uguale al nostro.
pub fn pid_shell(display: &str) -> Option<u32> {
    use std::os::unix::fs::MetadataExt;
    let uid = std::fs::metadata("/proc/self").ok()?.uid();
    let mut trovati: Vec<u32> = Vec::new();
    for v in std::fs::read_dir("/proc").ok()?.flatten() {
        let Some(pid) = v.file_name().to_str().and_then(|n| n.parse::<u32>().ok()) else { continue };
        let dir = v.path();
        if std::fs::metadata(&dir).map(|m| m.uid() != uid).unwrap_or(true) {
            continue;
        }
        let comm = std::fs::read_to_string(dir.join("comm")).unwrap_or_default();
        if !matches!(comm.trim(), "qs" | "quickshell" | ".quickshell-wra") {
            continue;
        }
        let cmd = std::fs::read(dir.join("cmdline")).unwrap_or_default();
        let argv: Vec<&[u8]> = cmd.split(|b| *b == 0).collect();
        // la shell vera ("qs -c corewm"), non un "qs ipc …" di passaggio
        if argv.iter().any(|a| *a == b"ipc") || !argv.iter().any(|a| *a == b"corewm") {
            continue;
        }
        let env = std::fs::read(dir.join("environ")).unwrap_or_default();
        let nostro = format!("WAYLAND_DISPLAY={display}");
        if env.split(|b| *b == 0).any(|r| r == nostro.as_bytes()) {
            trovati.push(pid);
        }
    }
    // la più recente, se ce n'è più d'una (una shell che si sta riavviando)
    trovati.into_iter().max()
}

/// L'eseguibile di ION è stato sostituito dopo l'avvio (aggiornamento)?
pub fn ion_aggiornato() -> bool {
    static AVVIO: std::sync::OnceLock<Option<std::time::SystemTime>> = std::sync::OnceLock::new();
    let quando = || std::env::current_exe().ok().and_then(|p| std::fs::metadata(p).and_then(|m| m.modified()).ok());
    let prima = *AVVIO.get_or_init(quando);
    // sostituito con install/rename: il collegamento punta a un file cancellato
    let cancellato = std::fs::read_link("/proc/self/exe").map(|p| p.to_string_lossy().ends_with(" (deleted)")).unwrap_or(false);
    let ora = std::env::current_exe().ok().map(|p| p.to_string_lossy().trim_end_matches(" (deleted)").to_string())
        .and_then(|p| std::fs::metadata(p).and_then(|m| m.modified()).ok());
    cancellato || (prima.is_some() && ora.is_some() && ora != prima)
}

#[cfg(test)]
mod test_app_id {
    #[test]
    fn app_id_del_processo_corrente() {
        // il processo dei test non è Quickshell: nessuna identità
        assert_eq!(super::app_id_quickshell(std::process::id() as i32), None);
    }

    #[test]
    fn identita_dagli_argomenti() {
        let f = |a: &[&str]| super::identita_da_argomenti(a.join("\0").as_bytes());
        assert_eq!(f(&["qs", "-p", "/usr/share/corewm/file/shell.qml"]).as_deref(), Some("corewm-file"));
        assert_eq!(f(&["qs", "--path=/usr/share/corewm/edit"]).as_deref(), Some("corewm-edit"));
        assert_eq!(f(&["qs", "-p", "/usr/share/corewm/cal/shell.qml"]).as_deref(), Some("corewm-calendar"));
        assert_eq!(f(&["qs", "-p", "/usr/share/corewm/scegli/shell.qml"]).as_deref(), Some("corewm-file"));
        assert_eq!(f(&["qs", "-c", "corewm"]).as_deref(), Some("corewm-settings"));
        assert_eq!(f(&["qs", "-c", "altra"]), None);
        assert_eq!(f(&["qs", "-p", "/home/x/altra/shell.qml"]), None);
        assert_eq!(f(&["qs"]), None);
        assert_eq!(f(&["qs", "-p"]), None);
    }

    #[test]
    fn identita_dal_titolo() {
        assert_eq!(super::app_id_dal_titolo("Pixel di Guido — Core:File"), Some("corewm-file"));
        assert_eq!(super::app_id_dal_titolo("Core:WM — Impostazioni"), Some("corewm-settings"));
        assert_eq!(super::app_id_dal_titolo("Monarch"), Some("corewm-monarch"));
        assert_eq!(super::app_id_dal_titolo("Un'altra cosa"), None);
    }
}

/// Dissolvenza della sessione: all'avvio dal nero quando la shell avvisa che
/// ha disegnato tutto (shell-ready); per una shell che non avvisa, poco dopo
/// il suo primo livello, e comunque non oltre ATTESA_SHELL. All'uscita verso
/// il nero.
#[derive(Default)]
pub struct Dissolvenza {
    /// Dissolvenza d'entrata da fare (sessione o greeter).
    pub entrata_attesa: bool,
    pub shell_pronta: bool,
    /// Quando è comparso il primo livello con un buffer.
    pub primo_livello: Option<Instant>,
    pub entrata: Option<Instant>,
    pub uscita: Option<Instant>,
}

pub const DURATA_ENTRATA: std::time::Duration = std::time::Duration::from_millis(700);
pub const DURATA_USCITA: std::time::Duration = std::time::Duration::from_millis(450);
const ATTESA_SHELL: std::time::Duration = std::time::Duration::from_secs(6);
const ATTESA_DOPO_LIVELLO: std::time::Duration = std::time::Duration::from_millis(2500);

/// Curva morbida (smoothstep) da 0 a 1.
fn morbida(x: f32) -> f32 {
    let x = x.clamp(0.0, 1.0);
    x * x * (3.0 - 2.0 * x)
}

impl CoreWm {
    /// Opacità del velo nero della dissolvenza in questo istante (None: niente velo).
    pub fn opacita_dissolvenza(&mut self) -> Option<f32> {
        if let Some(u) = self.dissolvenza.uscita {
            return Some(morbida(u.elapsed().as_secs_f32() / DURATA_USCITA.as_secs_f32()));
        }
        if !self.dissolvenza.entrata_attesa {
            return None;
        }
        let inizio = match self.dissolvenza.entrata {
            Some(i) => i,
            None => {
                if self.dissolvenza.primo_livello.is_none()
                    && self.space.outputs().any(|o| {
                        smithay::desktop::layer_map_for_output(o).layers().any(|l| l.bbox().size.w > 0)
                    })
                {
                    self.dissolvenza.primo_livello = Some(Instant::now());
                }
                let d = &self.dissolvenza;
                // il greeter non avvisa: basta il suo livello
                let pronta = d.shell_pronta
                    || d.primo_livello.map(|t| self.greeter || t.elapsed() >= ATTESA_DOPO_LIVELLO).unwrap_or(false)
                    || self.avvio.elapsed() >= ATTESA_SHELL;
                if !pronta {
                    return Some(1.0);
                }
                let ora = Instant::now();
                self.dissolvenza.entrata = Some(ora);
                ora
            }
        };
        let a = 1.0 - morbida(inizio.elapsed().as_secs_f32() / DURATA_ENTRATA.as_secs_f32());
        if a <= 0.0 {
            self.dissolvenza.entrata_attesa = false;
            return None;
        }
        Some(a)
    }

    /// Esce dalla sessione dopo la dissolvenza verso il nero.
    pub fn esci_con_dissolvenza(&mut self) {
        if self.dissolvenza.uscita.is_some() {
            return;
        }
        self.dissolvenza.uscita = Some(Instant::now());
        let segnale = self.loop_signal.clone();
        let ok = self.ciclo.insert_source(
            smithay::reexports::calloop::timer::Timer::from_duration(DURATA_USCITA + std::time::Duration::from_millis(60)),
            move |_, _, _| {
                segnale.stop();
                smithay::reexports::calloop::timer::TimeoutAction::Drop
            },
        );
        if ok.is_err() {
            self.loop_signal.stop();
        }
    }
}

/// COREWM_DEBUG_COMMITS=1: ogni 5 s il registro dice quali superfici hanno
/// fatto commit e quante volte (per trovare chi ridisegna senza sosta).
pub fn conta_commit_attivo() -> bool {
    static ATTIVO: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ATTIVO.get_or_init(|| std::env::var("COREWM_DEBUG_COMMITS").as_deref() == Ok("1"))
}

thread_local! {
    static CONTEGGIO: std::cell::RefCell<(Instant, std::collections::BTreeMap<String, u32>)> =
        std::cell::RefCell::new((Instant::now(), Default::default()));
}

impl CoreWm {
    pub fn conta_commit(&self, radice: &smithay::reexports::wayland_server::protocol::wl_surface::WlSurface) {
        let nome = if let Some(w) = self.window_di(radice) {
            format!("finestra {}", Self::titolo(&w).1)
        } else {
            self.space
                .outputs()
                .find_map(|o| {
                    let m = smithay::desktop::layer_map_for_output(o);
                    m.layer_for_surface(radice, smithay::desktop::WindowSurfaceType::TOPLEVEL)
                        .map(|l| format!("livello {} ({})", l.namespace(), o.name()))
                })
                .or_else(|| self.popups.find_popup(radice).map(|_| "popup".to_string()))
                .unwrap_or_else(|| "altro".into())
        };
        CONTEGGIO.with(|c| {
            let mut c = c.borrow_mut();
            *c.1.entry(nome).or_default() += 1;
            if c.0.elapsed() >= std::time::Duration::from_secs(5) {
                let mut v: Vec<_> = c.1.iter().map(|(k, n)| (*n, k.clone())).collect();
                v.sort_by(|a, b| b.0.cmp(&a.0));
                let testo: Vec<String> = v.iter().take(8).map(|(n, k)| format!("{k}: {n}")).collect();
                tracing::info!("commit in 5 s: {}", testo.join(", "));
                c.1.clear();
                c.0 = Instant::now();
            }
        });
    }
}

thread_local! {
    static GIRI: std::cell::Cell<(Option<Instant>, u32, std::time::Duration)> = const { std::cell::Cell::new((None, 0, std::time::Duration::ZERO)) };
}

/// COREWM_DEBUG_COMMITS=1: giri del ciclo e tempo del lavoro di fine giro.
pub fn misura_giro(d: std::time::Duration) {
    if !conta_commit_attivo() {
        return;
    }
    GIRI.with(|g| {
        let (inizio, n, t) = g.get();
        let inizio = inizio.unwrap_or_else(Instant::now);
        let (n, t) = (n + 1, t + d);
        if inizio.elapsed() >= std::time::Duration::from_secs(5) {
            tracing::info!("ciclo in 5 s: {n} giri, {:.0} ms a fine giro", t.as_secs_f64() * 1000.0);
            g.set((Some(Instant::now()), 0, std::time::Duration::ZERO));
        } else {
            g.set((Some(inizio), n, t));
        }
    });
}

thread_local! {
    static IPC: std::cell::RefCell<(Option<Instant>, std::collections::BTreeMap<String, (u32, std::time::Duration)>)> =
        std::cell::RefCell::new((None, Default::default()));
}

/// COREWM_DEBUG_COMMITS=1: comandi IPC ricevuti (e notifiche agli iscritti)
/// con numero e tempo negli ultimi 5 s.
pub fn misura_ipc(cmd: &str, d: std::time::Duration) {
    if !conta_commit_attivo() {
        return;
    }
    IPC.with(|c| {
        let mut c = c.borrow_mut();
        let inizio = *c.0.get_or_insert_with(Instant::now);
        let e = c.1.entry(cmd.to_string()).or_default();
        e.0 += 1;
        e.1 += d;
        if inizio.elapsed() >= std::time::Duration::from_secs(5) {
            let mut v: Vec<_> = c.1.iter().map(|(k, (n, t))| (*t, *n, k.clone())).collect();
            v.sort_by(|a, b| b.0.cmp(&a.0));
            let testo: Vec<String> =
                v.iter().take(10).map(|(t, n, k)| format!("{k}: {n} ({:.0} ms)", t.as_secs_f64() * 1000.0)).collect();
            tracing::info!("IPC in 5 s: {}", testo.join(", "));
            c.1.clear();
            c.0 = Some(Instant::now());
        }
    });
}

/// Sezioni lente del ciclo di ION: sopra la soglia finiscono nel registro
/// (sempre, costa due letture dell'orologio). Servono a trovare gli scatti:
/// un giro del ciclo che dura troppo ferma anche il puntatore.
pub const SOGLIA_LENTO: std::time::Duration = std::time::Duration::from_millis(40);

pub struct Lento {
    cosa: &'static str,
    dettaglio: String,
    t0: Instant,
}

impl Lento {
    pub fn nuovo(cosa: &'static str) -> Lento {
        Lento { cosa, dettaglio: String::new(), t0: Instant::now() }
    }
    pub fn con(cosa: &'static str, dettaglio: impl Into<String>) -> Lento {
        Lento { cosa, dettaglio: dettaglio.into(), t0: Instant::now() }
    }
}

impl Drop for Lento {
    fn drop(&mut self) {
        let d = self.t0.elapsed();
        if d >= SOGLIA_LENTO {
            tracing::warn!("lento: {} {} {:.0} ms", self.cosa, self.dettaglio, d.as_secs_f64() * 1000.0);
        }
    }
}

// --- ping dei client (app che non rispondono) -------------------------------------
pub const PING_OGNI: std::time::Duration = std::time::Duration::from_secs(3);
pub const PING_ATTESA: std::time::Duration = std::time::Duration::from_secs(5);

/// Stato del ping di un client xdg_wm_base (nei suoi dati utente)
#[derive(Default)]
pub struct PingStato {
    /// ping in attesa di risposta, da quando
    pub inviato: Option<std::time::Instant>,
    /// ultima risposta
    pub risposta: Option<std::time::Instant>,
    /// nessuna risposta da più di PING_ATTESA
    pub muto: bool,
}

/// Risposta al ping: il client è di nuovo vivo
pub fn pong(c: &smithay::wayland::shell::xdg::ShellClient) {
    let _ = c.with_data(|m| {
        if let Some(p) = m.get::<std::cell::RefCell<PingStato>>() {
            let mut p = p.borrow_mut();
            p.inviato = None;
            p.muto = false;
            p.risposta = Some(std::time::Instant::now());
        }
    });
}
