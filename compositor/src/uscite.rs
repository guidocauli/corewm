// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Configurazione dei monitor: wlr-output-management (wlr-randr, wdisplays,
// kanshi, nwg-displays) e memoria delle scelte in ~/.config/corewm/monitor.toml,
// riapplicate quando il monitor si ricollega o la sessione riparte.

use std::sync::Mutex;

use smithay::{
    output::{Mode, Output},
    reexports::{
        wayland_protocols_wlr::output_management::v1::server::{
            zwlr_output_configuration_head_v1::{self as conf_testa, ZwlrOutputConfigurationHeadV1},
            zwlr_output_configuration_v1::{self as conf, ZwlrOutputConfigurationV1},
            zwlr_output_head_v1::{self as testa, ZwlrOutputHeadV1},
            zwlr_output_manager_v1::{self as gestore, ZwlrOutputManagerV1},
            zwlr_output_mode_v1::{self as modo, ZwlrOutputModeV1},
        },
        wayland_server::{
            backend::ClientId, Client, DataInit, Dispatch, DisplayHandle, GlobalDispatch, New, Resource, WEnum,
        },
    },
    utils::Transform,
};

use crate::state::CoreWm;

const VERSIONE: u32 = 4;

/// Come dev'essere un monitor: lo chiede un client o lo ricorda monitor.toml.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Cambio {
    pub nome: String,
    pub attivo: bool,
    /// larghezza, altezza, frequenza in mHz (0 = la più alta disponibile)
    pub modo: Option<(i32, i32, i32)>,
    pub posizione: Option<(i32, i32)>,
    pub rotazione: Option<Transform>,
    pub scala: Option<f64>,
    /// Duplica un altro monitor: Some("DP-1") lo copia, Some("") smette,
    /// None lascia com'è.
    pub specchio: Option<String>,
}

/// Dove va un monitor collegato per la prima volta (senza configurazione).
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub enum Nuovi {
    #[default]
    Destra,
    Sinistra,
    Sopra,
    Sotto,
    Duplica,
}

impl Nuovi {
    pub fn nome(self) -> &'static str {
        match self {
            Nuovi::Destra => "right",
            Nuovi::Sinistra => "left",
            Nuovi::Sopra => "above",
            Nuovi::Sotto => "below",
            Nuovi::Duplica => "duplicate",
        }
    }
    pub fn da_nome(s: &str) -> Option<Nuovi> {
        Some(match s {
            "right" => Nuovi::Destra,
            "left" => Nuovi::Sinistra,
            "above" => Nuovi::Sopra,
            "below" => Nuovi::Sotto,
            "duplicate" | "mirror" => Nuovi::Duplica,
            // monitor.toml delle versioni precedenti
            "destra" => Nuovi::Destra,
            "sinistra" => Nuovi::Sinistra,
            "sopra" => Nuovi::Sopra,
            "sotto" => Nuovi::Sotto,
            "duplica" => Nuovi::Duplica,
            _ => return None,
        })
    }
}

/// Scelte generali sui monitor, in testa a monitor.toml.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Generale {
    /// Monitor principale: lo spazio 1, il fuoco all'avvio, le notifiche.
    pub primario: Option<String>,
    pub nuovi: Nuovi,
}

/// Fotografia di un monitor da mandare ai client.
#[derive(Clone, Debug, PartialEq)]
pub struct Descrizione {
    pub nome: String,
    pub descrizione: String,
    pub mm: (i32, i32),
    pub modi: Vec<Mode>,
    pub preferito: Option<Mode>,
    pub attivo: bool,
    pub corrente: Option<Mode>,
    pub posizione: (i32, i32),
    pub rotazione: Transform,
    pub scala: f64,
    pub marca: String,
    pub modello: String,
}

impl Descrizione {
    pub fn di(o: &Output, attivo: bool) -> Descrizione {
        let p = o.physical_properties();
        let loc = o.current_location();
        Descrizione {
            nome: o.name(),
            descrizione: o.description(),
            mm: (p.size.w, p.size.h),
            modi: o.modes(),
            preferito: o.preferred_mode(),
            attivo,
            corrente: o.current_mode(),
            posizione: (loc.x, loc.y),
            rotazione: o.current_transform(),
            scala: o.current_scale().fractional_scale(),
            marca: p.make,
            modello: p.model,
        }
    }
}

struct Gestore {
    risorsa: ZwlrOutputManagerV1,
    teste: Vec<(ZwlrOutputHeadV1, Vec<ZwlrOutputModeV1>)>,
}

#[derive(Default)]
pub struct StatoUscite {
    gestori: Vec<Gestore>,
    pub serial: u32,
    ultima: Vec<Descrizione>,
}

pub fn crea_globale(dh: &DisplayHandle) {
    dh.create_global::<CoreWm, ZwlrOutputManagerV1, ()>(VERSIONE, ());
}

fn trasf_da(v: i32) -> Option<Transform> {
    Some(match v {
        0 => Transform::Normal,
        1 => Transform::_90,
        2 => Transform::_180,
        3 => Transform::_270,
        4 => Transform::Flipped,
        5 => Transform::Flipped90,
        6 => Transform::Flipped180,
        7 => Transform::Flipped270,
        _ => return None,
    })
}

fn trasf_wl(t: Transform) -> smithay::reexports::wayland_server::protocol::wl_output::Transform {
    use smithay::reexports::wayland_server::protocol::wl_output::Transform as W;
    match t {
        Transform::Normal => W::Normal,
        Transform::_90 => W::_90,
        Transform::_180 => W::_180,
        Transform::_270 => W::_270,
        Transform::Flipped => W::Flipped,
        Transform::Flipped90 => W::Flipped90,
        Transform::Flipped180 => W::Flipped180,
        Transform::Flipped270 => W::Flipped270,
    }
}

pub fn trasf_nome(t: Transform) -> &'static str {
    match t {
        Transform::Normal => "normal",
        Transform::_90 => "90",
        Transform::_180 => "180",
        Transform::_270 => "270",
        Transform::Flipped => "flipped",
        Transform::Flipped90 => "flipped-90",
        Transform::Flipped180 => "flipped-180",
        Transform::Flipped270 => "flipped-270",
    }
}

pub fn trasf_da_nome(s: &str) -> Option<Transform> {
    ["normal", "90", "180", "270", "flipped", "flipped-90", "flipped-180", "flipped-270"]
        .iter()
        .position(|n| *n == s)
        .and_then(|i| trasf_da(i as i32))
}

/// Manda a un gestore tutte le teste (monitor) e i loro modi.
fn manda_teste(dh: &DisplayHandle, g: &mut Gestore, descr: &[Descrizione], serial: u32) {
    let Some(client) = g.risorsa.client() else { return };
    let v = g.risorsa.version();
    for d in descr {
        let Ok(t) = client.create_resource::<ZwlrOutputHeadV1, String, CoreWm>(dh, v, d.nome.clone()) else { continue };
        g.risorsa.head(&t);
        t.name(d.nome.clone());
        t.description(d.descrizione.clone());
        if d.mm.0 > 0 && d.mm.1 > 0 {
            t.physical_size(d.mm.0, d.mm.1);
        }
        let mut modi = Vec::new();
        for m in &d.modi {
            let Ok(r) = client.create_resource::<ZwlrOutputModeV1, (String, Mode), CoreWm>(dh, v.min(3), (d.nome.clone(), *m))
            else {
                continue;
            };
            t.mode(&r);
            r.size(m.size.w, m.size.h);
            if m.refresh > 0 {
                r.refresh(m.refresh);
            }
            if d.preferito == Some(*m) {
                r.preferred();
            }
            modi.push(r);
        }
        t.enabled(d.attivo as i32);
        if d.attivo {
            if let Some(c) = d.corrente {
                if let Some(r) = d.modi.iter().position(|m| *m == c).and_then(|i| modi.get(i)) {
                    t.current_mode(r);
                }
            }
            t.position(d.posizione.0, d.posizione.1);
            t.transform(trasf_wl(d.rotazione));
            t.scale(d.scala);
        }
        if v >= 2 {
            if !d.marca.is_empty() {
                t.make(d.marca.clone());
            }
            if !d.modello.is_empty() {
                t.model(d.modello.clone());
            }
        }
        if v >= 4 {
            t.adaptive_sync(testa::AdaptiveSyncState::Disabled);
        }
        g.teste.push((t, modi));
    }
    g.risorsa.done(serial);
}

impl StatoUscite {
    /// Se i monitor sono cambiati, tutti i gestori ricevono la nuova
    /// fotografia (teste vecchie finite, nuove create) con un nuovo serial.
    pub fn aggiorna(&mut self, dh: &DisplayHandle, descr: Vec<Descrizione>) {
        if descr == self.ultima {
            return;
        }
        self.ultima = descr;
        self.serial = self.serial.wrapping_add(1);
        let serial = self.serial;
        for g in &mut self.gestori {
            for (t, modi) in g.teste.drain(..) {
                for m in modi {
                    m.finished();
                }
                t.finished();
            }
            manda_teste(dh, g, &self.ultima, serial);
        }
    }
}

impl GlobalDispatch<ZwlrOutputManagerV1, ()> for CoreWm {
    fn bind(
        st: &mut Self,
        dh: &DisplayHandle,
        _c: &Client,
        r: New<ZwlrOutputManagerV1>,
        _d: &(),
        init: &mut DataInit<'_, Self>,
    ) {
        let r = init.init(r, ());
        let mut g = Gestore { risorsa: r, teste: Vec::new() };
        let descr = st.descrivi_uscite();
        st.uscite.ultima = descr.clone();
        manda_teste(dh, &mut g, &descr, st.uscite.serial);
        st.uscite.gestori.push(g);
    }
}

impl Dispatch<ZwlrOutputManagerV1, ()> for CoreWm {
    fn request(
        st: &mut Self,
        _c: &Client,
        r: &ZwlrOutputManagerV1,
        req: gestore::Request,
        _d: &(),
        _dh: &DisplayHandle,
        init: &mut DataInit<'_, Self>,
    ) {
        match req {
            gestore::Request::CreateConfiguration { id, serial } => {
                init.init(id, Mutex::new(Configurazione { serial, teste: Vec::new(), usata: false }));
            }
            gestore::Request::Stop => {
                r.finished();
                st.uscite.gestori.retain(|g| &g.risorsa != r);
            }
            _ => {}
        }
    }

    fn destroyed(st: &mut Self, _c: ClientId, r: &ZwlrOutputManagerV1, _d: &()) {
        st.uscite.gestori.retain(|g| &g.risorsa != r);
    }
}

impl Dispatch<ZwlrOutputHeadV1, String> for CoreWm {
    fn request(
        st: &mut Self,
        _c: &Client,
        r: &ZwlrOutputHeadV1,
        _req: testa::Request,
        _d: &String,
        _dh: &DisplayHandle,
        _i: &mut DataInit<'_, Self>,
    ) {
        // release
        for g in &mut st.uscite.gestori {
            g.teste.retain(|(t, _)| t != r);
        }
    }
}

impl Dispatch<ZwlrOutputModeV1, (String, Mode)> for CoreWm {
    fn request(
        _st: &mut Self,
        _c: &Client,
        _r: &ZwlrOutputModeV1,
        _req: modo::Request,
        _d: &(String, Mode),
        _dh: &DisplayHandle,
        _i: &mut DataInit<'_, Self>,
    ) {
    }
}

pub struct Configurazione {
    serial: u32,
    /// monitor citati: impostazioni se acceso, None se spento
    teste: Vec<(String, Option<std::sync::Arc<Mutex<Cambio>>>)>,
    usata: bool,
}

impl Dispatch<ZwlrOutputConfigurationV1, Mutex<Configurazione>> for CoreWm {
    fn request(
        st: &mut Self,
        _c: &Client,
        r: &ZwlrOutputConfigurationV1,
        req: conf::Request,
        d: &Mutex<Configurazione>,
        _dh: &DisplayHandle,
        init: &mut DataInit<'_, Self>,
    ) {
        let mut c = d.lock().unwrap();
        match req {
            conf::Request::EnableHead { id, head } => {
                let nome = head.data::<String>().cloned().unwrap_or_default();
                if c.teste.iter().any(|(n, _)| *n == nome) {
                    r.post_error(conf::Error::AlreadyConfiguredHead, "monitor già configurato");
                    return;
                }
                let cambio = std::sync::Arc::new(Mutex::new(Cambio { nome: nome.clone(), attivo: true, ..Default::default() }));
                init.init(id, cambio.clone());
                c.teste.push((nome, Some(cambio)));
            }
            conf::Request::DisableHead { head } => {
                let nome = head.data::<String>().cloned().unwrap_or_default();
                if c.teste.iter().any(|(n, _)| *n == nome) {
                    r.post_error(conf::Error::AlreadyConfiguredHead, "monitor già configurato");
                    return;
                }
                c.teste.push((nome, None));
            }
            conf::Request::Apply | conf::Request::Test => {
                if c.usata {
                    r.post_error(conf::Error::AlreadyUsed, "configurazione già usata");
                    return;
                }
                c.usata = true;
                if c.serial != st.uscite.serial {
                    r.cancelled();
                    return;
                }
                let prova = matches!(req, conf::Request::Test);
                let cambi: Vec<Cambio> = c
                    .teste
                    .iter()
                    .map(|(n, x)| match x {
                        Some(x) => x.lock().unwrap().clone(),
                        None => Cambio { nome: n.clone(), attivo: false, ..Default::default() },
                    })
                    .collect();
                drop(c);
                if st.applica_uscite(&cambi, prova, !prova) {
                    r.succeeded();
                } else {
                    r.failed();
                }
            }
            _ => {}
        }
    }
}

impl Dispatch<ZwlrOutputConfigurationHeadV1, std::sync::Arc<Mutex<Cambio>>> for CoreWm {
    fn request(
        _st: &mut Self,
        _c: &Client,
        r: &ZwlrOutputConfigurationHeadV1,
        req: conf_testa::Request,
        d: &std::sync::Arc<Mutex<Cambio>>,
        _dh: &DisplayHandle,
        _i: &mut DataInit<'_, Self>,
    ) {
        let mut c = d.lock().unwrap();
        match req {
            conf_testa::Request::SetMode { mode } => {
                if c.modo.is_some() {
                    r.post_error(conf_testa::Error::AlreadySet, "modo già impostato");
                    return;
                }
                match mode.data::<(String, Mode)>() {
                    Some((n, m)) if *n == c.nome => c.modo = Some((m.size.w, m.size.h, m.refresh)),
                    _ => r.post_error(conf_testa::Error::InvalidMode, "modo di un altro monitor"),
                }
            }
            conf_testa::Request::SetCustomMode { width, height, refresh } => {
                if c.modo.is_some() {
                    r.post_error(conf_testa::Error::AlreadySet, "modo già impostato");
                    return;
                }
                if width <= 0 || height <= 0 || refresh < 0 {
                    r.post_error(conf_testa::Error::InvalidCustomMode, "modo non valido");
                    return;
                }
                c.modo = Some((width, height, refresh));
            }
            conf_testa::Request::SetPosition { x, y } => {
                if c.posizione.is_some() {
                    r.post_error(conf_testa::Error::AlreadySet, "posizione già impostata");
                    return;
                }
                c.posizione = Some((x, y));
            }
            conf_testa::Request::SetTransform { transform } => {
                if c.rotazione.is_some() {
                    r.post_error(conf_testa::Error::AlreadySet, "rotazione già impostata");
                    return;
                }
                let v = match transform {
                    WEnum::Value(t) => t as i32,
                    WEnum::Unknown(v) => v as i32,
                };
                match trasf_da(v) {
                    Some(t) => c.rotazione = Some(t),
                    None => r.post_error(conf_testa::Error::InvalidTransform, "rotazione non valida"),
                }
            }
            conf_testa::Request::SetScale { scale } => {
                if c.scala.is_some() {
                    r.post_error(conf_testa::Error::AlreadySet, "scala già impostata");
                    return;
                }
                if !(0.25..=8.0).contains(&scale) {
                    r.post_error(conf_testa::Error::InvalidScale, "scala non valida");
                    return;
                }
                c.scala = Some(scale);
            }
            conf_testa::Request::SetAdaptiveSync { state } => {
                // ION non gestisce ancora la frequenza variabile: solo "disattivata"
                if !matches!(state, WEnum::Value(testa::AdaptiveSyncState::Disabled)) {
                    r.post_error(conf_testa::Error::InvalidAdaptiveSyncState, "frequenza variabile non supportata");
                }
            }
            _ => {}
        }
    }
}

// ------------------------------------------------------------- monitor.toml

pub fn file_monitor() -> std::path::PathBuf {
    crate::tema::file_tema().parent().map(|p| p.join("monitor.toml")).unwrap_or_else(|| "monitor.toml".into())
}

/// Nome attuale di una chiave di monitor.toml (le versioni precedenti le
/// scrivevano in italiano).
fn chiave_attuale(k: &str) -> &str {
    match k {
        "attivo" => "active",
        "modo" => "mode",
        "posizione" => "position",
        "scala" => "scale",
        "rotazione" => "rotation",
        "specchio" => "mirror",
        "primario" => "primary",
        "nuovi" => "new",
        altra => altra,
    }
}

/// Legge monitor.toml: sezioni [NOME] con attivo, modo, posizione, scala, rotazione.
pub fn leggi(testo: &str) -> Vec<Cambio> {
    let mut v: Vec<Cambio> = Vec::new();
    for riga in testo.lines() {
        let riga = riga.trim();
        if riga.is_empty() || riga.starts_with('#') {
            continue;
        }
        if let Some(n) = riga.strip_prefix('[').and_then(|r| r.strip_suffix(']')) {
            v.push(Cambio { nome: n.trim().trim_matches('"').to_string(), attivo: true, ..Default::default() });
            continue;
        }
        let (Some(c), Some((k, val))) = (v.last_mut(), riga.split_once('=')) else { continue };
        let val = val.trim().trim_matches('"');
        match chiave_attuale(k.trim()) {
            "active" => c.attivo = val != "false",
            "mode" => {
                // 2560x1440@59951 (mHz) oppure 2560x1440
                let (dim, f) = val.split_once('@').unwrap_or((val, "0"));
                if let (Some((w, h)), Ok(f)) = (dim.split_once('x'), f.parse::<i32>()) {
                    if let (Ok(w), Ok(h)) = (w.parse(), h.parse()) {
                        c.modo = Some((w, h, f));
                    }
                }
            }
            "position" => {
                if let Some((x, y)) = val.split_once(',') {
                    if let (Ok(x), Ok(y)) = (x.trim().parse(), y.trim().parse()) {
                        c.posizione = Some((x, y));
                    }
                }
            }
            "scale" => c.scala = val.parse().ok().filter(|s: &f64| (0.25..=8.0).contains(s)),
            "rotation" => c.rotazione = trasf_da_nome(val),
            "mirror" => c.specchio = Some(val.to_string()),
            _ => {}
        }
    }
    v
}

/// Le scelte generali: le righe prima della prima sezione.
pub fn leggi_generale(testo: &str) -> Generale {
    let mut g = Generale::default();
    for riga in testo.lines() {
        let riga = riga.trim();
        if riga.starts_with('[') {
            break;
        }
        let Some((k, val)) = riga.split_once('=') else { continue };
        let val = val.trim().trim_matches('"');
        match chiave_attuale(k.trim()) {
            "primary" if !val.is_empty() => g.primario = Some(val.to_string()),
            "new" => g.nuovi = Nuovi::da_nome(val).unwrap_or_default(),
            _ => {}
        }
    }
    g
}

pub fn scrivi(cambi: &[Cambio], g: &Generale) -> String {
    let mut s = String::from(
        "# Core:WM — monitor, scritto da ION quando cambi la configurazione\n\
         # (Impostazioni → Schermi, wlr-randr, wdisplays, kanshi…). Guido Cauli <guido.cauli@gmail.com>\n\
         # mode = WIDTHxHEIGHT@mHz, position = X,Y, rotation = normal|90|180|270|flipped…,\n\
         # mirror = NAME (duplicates that monitor); primary = NAME; new = right|left|above|below|duplicate\n\n",
    );
    if let Some(p) = &g.primario {
        s.push_str(&format!("primary = \"{p}\"\n"));
    }
    s.push_str(&format!("new = \"{}\"\n", g.nuovi.nome()));
    for c in cambi {
        s.push_str(&format!("\n[{}]\nactive = {}\n", c.nome, c.attivo));
        if let Some((w, h, f)) = c.modo {
            s.push_str(&format!("mode = \"{w}x{h}@{f}\"\n"));
        }
        if let Some((x, y)) = c.posizione {
            s.push_str(&format!("position = \"{x},{y}\"\n"));
        }
        if let Some(sc) = c.scala {
            s.push_str(&format!("scale = {sc}\n"));
        }
        if let Some(t) = c.rotazione {
            s.push_str(&format!("rotation = \"{}\"\n", trasf_nome(t)));
        }
        if let Some(sp) = c.specchio.as_deref().filter(|x| !x.is_empty()) {
            s.push_str(&format!("mirror = \"{sp}\"\n"));
        }
    }
    s
}

/// Le scelte generali attuali (di serie se monitor.toml non c'è).
pub fn generale() -> Generale {
    std::fs::read_to_string(file_monitor()).map(|t| leggi_generale(&t)).unwrap_or_default()
}

/// Salva le scelte generali lasciando i monitor come sono.
pub fn salva_generale(g: &Generale) {
    let p = file_monitor();
    let tutti = std::fs::read_to_string(&p).map(|t| leggi(&t)).unwrap_or_default();
    scrivi_file(&p, &scrivi(&tutti, g));
}

fn scrivi_file(p: &std::path::Path, testo: &str) {
    if let Some(d) = p.parent() {
        let _ = std::fs::create_dir_all(d);
    }
    let tmp = p.with_extension("toml.nuovo");
    if std::fs::write(&tmp, testo).and_then(|_| std::fs::rename(&tmp, p)).is_err() {
        tracing::warn!("impossibile scrivere {}", p.display());
    }
}

/// Configurazione ricordata per un monitor.
pub fn ricordata(nome: &str) -> Option<Cambio> {
    let testo = std::fs::read_to_string(file_monitor()).ok()?;
    leggi(&testo).into_iter().find(|c| c.nome == nome)
}

/// Aggiorna monitor.toml con lo stato attuale dei monitor indicati, lasciando
/// gli altri (scollegati) come sono.
pub fn ricorda(attuali: &[Cambio]) {
    let p = file_monitor();
    let testo = std::fs::read_to_string(&p).unwrap_or_default();
    let mut tutti = leggi(&testo);
    let g = leggi_generale(&testo);
    for c in attuali {
        match tutti.iter_mut().find(|x| x.nome == c.nome) {
            Some(x) => *x = c.clone(),
            None => tutti.push(c.clone()),
        }
    }
    scrivi_file(&p, &scrivi(&tutti, &g));
}

/// Toglie la scala di ogni monitor da monitor.toml: vale quella generale.
pub fn dimentica_scale() {
    let p = file_monitor();
    let Ok(testo) = std::fs::read_to_string(&p) else { return };
    let mut tutti = leggi(&testo);
    if tutti.iter().all(|c| c.scala.is_none()) {
        return;
    }
    let g = leggi_generale(&testo);
    for c in &mut tutti {
        c.scala = None;
    }
    scrivi_file(&p, &scrivi(&tutti, &g));
}

/// Il modo dell'elenco più vicino a quello chiesto (stessa misura; frequenza
/// esatta, entro 1 Hz, oppure la più alta se 0).
pub fn scegli_modo(modi: &[Mode], (w, h, f): (i32, i32, i32)) -> Option<Mode> {
    let stessi: Vec<&Mode> = modi.iter().filter(|m| m.size.w == w && m.size.h == h).collect();
    if f <= 0 {
        return stessi.into_iter().max_by_key(|m| m.refresh).copied();
    }
    stessi.into_iter().filter(|m| (m.refresh - f).abs() <= 1000).min_by_key(|m| (m.refresh - f).abs()).copied()
}

#[cfg(test)]
mod test {
    use super::*;

    #[test]
    fn monitor_toml_andata_e_ritorno() {
        let c = vec![
            Cambio {
                nome: "DP-1".into(),
                attivo: true,
                modo: Some((2560, 1440, 59951)),
                posizione: Some((0, 0)),
                rotazione: Some(Transform::Normal),
                scala: Some(1.25),
                specchio: None,
            },
            Cambio { nome: "HDMI-A-1".into(), attivo: false, ..Default::default() },
            Cambio { nome: "HDMI-A-2".into(), attivo: true, specchio: Some("DP-1".into()), ..Default::default() },
        ];
        let g = Generale { primario: Some("DP-1".into()), nuovi: Nuovi::Duplica };
        let testo = scrivi(&c, &g);
        assert_eq!(leggi(&testo), c);
        assert_eq!(leggi_generale(&testo), g);
        assert_eq!(leggi_generale("[A]\nprimario = \"B\"\n"), Generale::default());
        assert!(leggi("[X]\nscala = 99\nrotazione = \"storto\"\n")[0].scala.is_none());
    }

    #[test]
    fn scelta_del_modo() {
        let m = |w, h, r| Mode { size: (w, h).into(), refresh: r };
        let modi = vec![m(1920, 1080, 60000), m(1920, 1080, 144000), m(1280, 720, 60000)];
        assert_eq!(scegli_modo(&modi, (1920, 1080, 0)), Some(m(1920, 1080, 144000)));
        assert_eq!(scegli_modo(&modi, (1920, 1080, 59940)), Some(m(1920, 1080, 60000)));
        assert_eq!(scegli_modo(&modi, (1920, 1080, 75000)), None);
        assert_eq!(scegli_modo(&modi, (800, 600, 0)), None);
    }
}
