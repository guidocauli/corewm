// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Alimentazione: azioni per inattività (attenuazione, blocco, riposo dei
// monitor, sospensione), livello della batteria e coperchio del portatile.
// I tempi arrivano da [alimentazione] in corewm.toml (più blocco_dopo);
// gli inibitori dell'inattività (video, presentazioni) fermano il conteggio.

use std::{
    collections::HashSet,
    path::Path,
    time::{Duration, Instant},
};

use smithay::output::Output;

use crate::state::CoreWm;

/// Azione per inattività, batteria critica o chiusura del coperchio.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Azione {
    Nessuna,
    Blocca,
    SpegniSchermo,
    Sospendi,
    Iberna,
    Ibrida,
    Spegni,
}

impl Azione {
    pub fn da(s: &str) -> Option<Azione> {
        Some(match s.trim() {
            "none" | "ignora" | "ignore" => Azione::Nessuna,
            "lock" => Azione::Blocca,
            "screen_off" | "screen-off" | "dpms" => Azione::SpegniSchermo,
            "suspend" => Azione::Sospendi,
            "hibernate" => Azione::Iberna,
            "hybrid_sleep" | "hybrid-sleep" => Azione::Ibrida,
            "poweroff" => Azione::Spegni,
            _ => return None,
        })
    }

    /// Verbo di systemctl per le azioni di sistema.
    pub fn systemctl(self) -> Option<&'static str> {
        match self {
            Azione::Sospendi => Some("suspend"),
            Azione::Iberna => Some("hibernate"),
            Azione::Ibrida => Some("hybrid-sleep"),
            Azione::Spegni => Some("poweroff"),
            _ => None,
        }
    }
}

/// Tempi in secondi (0 = mai); [0] con l'alimentatore, [1] a batteria.
#[derive(Clone, Debug, PartialEq)]
pub struct Regole {
    pub attenua: [u64; 2],
    pub blocca: u64,
    pub spegni_schermo: [u64; 2],
    pub sospendi: [u64; 2],
    pub azione_inattivita: Azione,
    pub batteria_bassa: u8,
    pub batteria_critica: u8,
    pub azione_critica: Azione,
    /// None = gestione di logind (HandleLidSwitch).
    pub coperchio: [Option<Azione>; 2],
}

impl Default for Regole {
    fn default() -> Self {
        Regole {
            attenua: [9 * 60, 9 * 60],
            blocca: 10 * 60,
            spegni_schermo: [15 * 60, 5 * 60],
            sospendi: [0, 0],
            azione_inattivita: Azione::Sospendi,
            batteria_bassa: 10,
            batteria_critica: 5,
            azione_critica: Azione::Sospendi,
            coperchio: [None, None],
        }
    }
}

impl Regole {
    /// Dalla configurazione in JSON (`corewmctl --json config`): minuti,
    /// -1 per le voci "_batteria" = come con l'alimentatore.
    pub fn da_config(c: &serde_json::Value) -> Regole {
        let d = Regole::default();
        let a = &c["power"];
        let num = |v: &serde_json::Value| v.as_i64().or_else(|| v.as_str().and_then(|s| s.trim().parse().ok()));
        let minuti = |v: &serde_json::Value, pred: u64| num(v).map(|m| m.max(0) as u64 * 60).unwrap_or(pred);
        // a batteria: -1 = come con l'alimentatore; senza voce, il default
        // (proprio per lo spegnimento dello schermo, altrimenti come l'alimentatore)
        let coppia = |chiave: &str, pred: u64, pred_batt: Option<u64>| {
            let rete = minuti(&a[chiave], pred);
            let batt = match num(&a[format!("{chiave}_battery").as_str()]) {
                Some(m) if m >= 0 => m as u64 * 60,
                Some(_) => rete,
                None => pred_batt.unwrap_or(rete),
            };
            [rete, batt]
        };
        let azione = |v: &serde_json::Value, pred: Azione| v.as_str().and_then(Azione::da).unwrap_or(pred);
        let coperchio = |v: &serde_json::Value| v.as_str().filter(|s| !matches!(s.trim(), "" | "default" | "logind")).and_then(Azione::da);
        let batteria = coperchio(&a["lid"]);
        let rete = match a["lid_ac"].as_str().map(str::trim) {
            None | Some("") | Some("inherit") => batteria,
            Some(_) => coperchio(&a["lid_ac"]),
        };
        let perc = |v: &serde_json::Value, pred: u8| num(v).map(|n| n.clamp(0, 100) as u8).unwrap_or(pred);
        Regole {
            attenua: coppia("dim", d.attenua[0], None),
            blocca: minuti(&c["lock_after"], d.blocca),
            spegni_schermo: coppia("screen_off", d.spegni_schermo[0], Some(d.spegni_schermo[1])),
            sospendi: coppia("suspend", d.sospendi[0], None),
            azione_inattivita: azione(&a["idle_action"], d.azione_inattivita),
            batteria_bassa: perc(&a["battery_low"], d.batteria_bassa),
            batteria_critica: perc(&a["battery_critical"], d.batteria_critica),
            azione_critica: azione(&a["critical_action"], d.azione_critica),
            coperchio: [rete, batteria],
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Batteria {
    pub percento: u8,
    /// Scarica e senza alimentatore collegato.
    pub a_batteria: bool,
}

/// Legge le batterie del sistema da /sys/class/power_supply (o da una
/// cartella con la stessa struttura): None se non ce ne sono.
pub fn leggi_batteria(dir: &Path) -> Option<Batteria> {
    let mut energia = (0f64, 0f64);
    let mut capacita = Vec::new();
    let (mut trovata, mut scarica, mut rete) = (false, false, false);
    for e in std::fs::read_dir(dir).ok()?.flatten() {
        let p = e.path();
        let leggi = |n: &str| std::fs::read_to_string(p.join(n)).ok().map(|s| s.trim().to_string());
        let numero = |n: &str| leggi(n).and_then(|s| s.parse::<f64>().ok());
        match leggi("type").as_deref() {
            Some("Mains") | Some("USB") => rete |= leggi("online").as_deref() == Some("1"),
            Some("Battery") => {
                // batterie di mouse e tastiere senza fili
                if leggi("scope").as_deref() == Some("Device") {
                    continue;
                }
                trovata = true;
                scarica |= leggi("status").as_deref() == Some("Discharging");
                let ora = numero("energy_now").or_else(|| numero("charge_now"));
                let pieno = numero("energy_full").or_else(|| numero("charge_full"));
                match (ora, pieno) {
                    (Some(o), Some(p)) if p > 0.0 => {
                        energia.0 += o;
                        energia.1 += p;
                    }
                    _ => {
                        if let Some(c) = numero("capacity") {
                            capacita.push(c);
                        }
                    }
                }
            }
            _ => {}
        }
    }
    if !trovata {
        return None;
    }
    let percento = if energia.1 > 0.0 {
        energia.0 / energia.1 * 100.0
    } else if !capacita.is_empty() {
        capacita.iter().sum::<f64>() / capacita.len() as f64
    } else {
        return None;
    };
    Some(Batteria { percento: percento.round().clamp(0.0, 100.0) as u8, a_batteria: scarica && !rete })
}

/// Pannello interno del portatile (si spegne con il coperchio).
pub fn interno(nome: &str) -> bool {
    nome.starts_with("eDP") || nome.starts_with("LVDS") || nome.starts_with("DSI")
}

#[derive(Default, Debug)]
struct Fasi {
    attenuato: bool,
    bloccato: bool,
    spento: bool,
    sospeso: bool,
}

pub struct Alimentazione {
    pub regole: Regole,
    ultima: Instant,
    fasi: Fasi,
    /// Inizio dell'attenuazione: il velo scurisce in un secondo e mezzo.
    pub attenuato_da: Option<Instant>,
    /// Monitor a riposo (DPMS), per nome.
    pub riposo: HashSet<String>,
    /// Sessione bloccata senza più nessuna schermata di sblocco viva (il
    /// programma di blocco è terminato): da quando.
    pub blocco_orfano: Option<Instant>,
    pub batteria: Option<Batteria>,
    letta: Option<Instant>,
    avvisato_basso: bool,
    agito_critico: bool,
    pub coperchio_chiuso: bool,
    inibitore_coperchio: Option<std::process::Child>,
    /// Comando di blocco (dalla configurazione `blocco`).
    pub comando_blocco: String,
    /// Dopo `corewmctl dpms off` l'attività non risveglia per un attimo
    /// (il rilascio dell'Invio che ha lanciato il comando).
    pub tregua: Option<Instant>,
}

impl Default for Alimentazione {
    fn default() -> Self {
        Alimentazione {
            regole: Regole::default(),
            ultima: Instant::now(),
            fasi: Fasi::default(),
            attenuato_da: None,
            riposo: HashSet::new(),
            blocco_orfano: None,
            batteria: None,
            letta: None,
            avvisato_basso: false,
            agito_critico: false,
            coperchio_chiuso: false,
            inibitore_coperchio: None,
            comando_blocco: String::new(),
            tregua: None,
        }
    }
}

impl Drop for Alimentazione {
    fn drop(&mut self) {
        if let Some(mut f) = self.inibitore_coperchio.take() {
            let _ = f.kill();
            let _ = f.wait();
        }
    }
}

/// Opacità del velo di attenuazione al momento dato.
pub fn opacita_velo(da: Instant, ora: Instant) -> f32 {
    const MASSIMA: f32 = 0.6;
    let t = ora.saturating_duration_since(da).as_secs_f32() / 1.5;
    (t.min(1.0) * MASSIMA).max(0.0)
}

impl CoreWm {
    /// Indice delle regole: 0 con l'alimentatore, 1 a batteria.
    fn lato_alimentazione(&self) -> usize {
        self.alimentazione.batteria.map(|b| b.a_batteria as usize).unwrap_or(0)
    }

    /// Ogni evento d'ingresso: azzera l'inattività, toglie il velo e
    /// risveglia i monitor (tranne il pannello interno a coperchio chiuso).
    pub fn attivita(&mut self) {
        let a = &mut self.alimentazione;
        a.ultima = Instant::now();
        a.fasi = Fasi::default();
        a.attenuato_da = None;
        if a.riposo.is_empty() || a.tregua.map(|t| Instant::now() < t).unwrap_or(false) {
            return;
        }
        let chiuso = a.coperchio_chiuso;
        let da_svegliare: Vec<Output> = self
            .uscite_note
            .iter()
            .filter(|o| self.alimentazione.riposo.contains(&o.name()) && !(chiuso && interno(&o.name())))
            .cloned()
            .collect();
        for o in da_svegliare {
            self.imposta_riposo(&o, false);
        }
    }

    /// Mette a riposo (o risveglia) un monitor: DRM spento, il protocollo
    /// wlr-output-power-management avvisato.
    pub fn imposta_riposo(&mut self, o: &Output, a_riposo: bool) {
        let nome = o.name();
        let cambiato = if a_riposo { self.alimentazione.riposo.insert(nome.clone()) } else { self.alimentazione.riposo.remove(&nome) };
        if !cambiato {
            return;
        }
        tracing::info!("monitor {nome}: {}", if a_riposo { "a riposo" } else { "on" });
        crate::tty::riposo(self, o, a_riposo);
        crate::potenza_wlr::avvisa(self, o, !a_riposo);
    }

    pub fn secondi_inattivo(&self) -> u64 {
        self.alimentazione.ultima.elapsed().as_secs()
    }

    pub fn a_riposo(&self, o: &Output) -> bool {
        self.alimentazione.riposo.contains(&o.name())
    }

    /// Tutti i monitor a riposo (o accesi).
    pub fn riposo_tutti(&mut self, a_riposo: bool) {
        for o in self.uscite_note.clone() {
            self.imposta_riposo(&o, a_riposo);
        }
    }

    pub fn blocca_sessione(&mut self) {
        if self.blocco.is_some() || self.alimentazione.comando_blocco.trim().is_empty() {
            return;
        }
        let c = self.alimentazione.comando_blocco.clone();
        self.esegui(&c);
    }

    /// Esegue un'azione di alimentazione. Annidato (in prova dentro un'altra
    /// sessione) le azioni di sistema si scrivono solo nel registro.
    pub fn azione_alimentazione(&mut self, a: Azione) {
        match a {
            Azione::Nessuna => {}
            Azione::Blocca => self.blocca_sessione(),
            Azione::SpegniSchermo => self.riposo_tutti(true),
            _ => {
                let Some(verbo) = a.systemctl() else { return };
                if self.annidato {
                    tracing::info!("alimentazione: systemctl {verbo} (non eseguito: ION annidato)");
                    return;
                }
                tracing::info!("alimentazione: systemctl {verbo}");
                if let Err(e) = std::process::Command::new("systemctl").arg(verbo).spawn() {
                    tracing::warn!("systemctl {verbo}: {e}");
                }
                // al risveglio il conteggio riparte
                self.alimentazione.ultima = Instant::now();
            }
        }
    }

    /// Ogni secondo: batteria (ogni 30 s) e soglie di inattività.
    pub fn passo_alimentazione(&mut self) {
        let ora = Instant::now();
        // sessione bloccata ma il programma di blocco non c'è più (terminato,
        // shell riavviata): la sessione resta bloccata, come vuole il
        // protocollo, e dopo qualche secondo si riavvia il blocco, che si
        // riprende la sessione con una schermata nuova
        let orfano = self.blocco.as_ref().map(|b| !b.iter().any(|(_, l)| l.alive())).unwrap_or(false);
        if !orfano {
            self.alimentazione.blocco_orfano = None;
        } else if let Some(t) = self.alimentazione.blocco_orfano {
            if ora.duration_since(t) >= Duration::from_secs(3) {
                tracing::warn!("sessione bloccata senza schermata di sblocco: riavvio il blocco");
                self.alimentazione.blocco_orfano = Some(ora);
                let c = self.alimentazione.comando_blocco.clone();
                if !c.trim().is_empty() {
                    self.esegui(&c);
                }
            }
        } else {
            self.alimentazione.blocco_orfano = Some(ora);
        }
        if self.alimentazione.letta.map(|t| ora.duration_since(t) >= Duration::from_secs(30)).unwrap_or(true) {
            self.alimentazione.letta = Some(ora);
            self.alimentazione.batteria = leggi_batteria(Path::new("/sys/class/power_supply"));
            self.controlla_batteria();
        }
        // monitor scollegati: non restano fra quelli a riposo
        if !self.alimentazione.riposo.is_empty() {
            let presenti: HashSet<String> = self.uscite_note.iter().map(|o| o.name()).collect();
            self.alimentazione.riposo.retain(|n| presenti.contains(n));
        }
        // un video o una presentazione con l'inibitore: niente inattività
        self.inibitori.retain(smithay::reexports::wayland_server::Resource::is_alive);
        if !self.inibitori.is_empty() {
            self.alimentazione.ultima = ora;
            return;
        }
        let i = self.lato_alimentazione();
        let r = self.alimentazione.regole.clone();
        let inattivo = ora.saturating_duration_since(self.alimentazione.ultima);
        let oltre = |s: u64| s > 0 && inattivo >= Duration::from_secs(s);
        if oltre(r.attenua[i]) && !self.alimentazione.fasi.attenuato {
            self.alimentazione.fasi.attenuato = true;
            self.alimentazione.attenuato_da = Some(ora);
        }
        if oltre(r.blocca) && !self.alimentazione.fasi.bloccato {
            self.alimentazione.fasi.bloccato = true;
            self.blocca_sessione();
        }
        if oltre(r.spegni_schermo[i]) && !self.alimentazione.fasi.spento {
            self.alimentazione.fasi.spento = true;
            self.riposo_tutti(true);
        }
        if oltre(r.sospendi[i]) && !self.alimentazione.fasi.sospeso {
            self.alimentazione.fasi.sospeso = true;
            self.azione_alimentazione(r.azione_inattivita);
        }
    }

    fn controlla_batteria(&mut self) {
        let Some(b) = self.alimentazione.batteria else { return };
        let r = self.alimentazione.regole.clone();
        if !b.a_batteria || b.percento > r.batteria_bassa.saturating_add(2) {
            self.alimentazione.avvisato_basso = false;
        }
        if !b.a_batteria || b.percento > r.batteria_critica.saturating_add(2) {
            self.alimentazione.agito_critico = false;
        }
        if !b.a_batteria {
            return;
        }
        if r.batteria_critica > 0 && b.percento <= r.batteria_critica && !self.alimentazione.agito_critico {
            self.alimentazione.agito_critico = true;
            self.alimentazione.avvisato_basso = true;
            self.avviso_batteria("critical", b.percento);
            tracing::warn!("batteria al {}%: {:?}", b.percento, r.azione_critica);
            self.azione_alimentazione(r.azione_critica);
        } else if r.batteria_bassa > 0 && b.percento <= r.batteria_bassa && !self.alimentazione.avvisato_basso {
            self.alimentazione.avvisato_basso = true;
            self.avviso_batteria("low", b.percento);
        }
    }

    /// Notifica attraverso corewmctl (testi tradotti, servizio notifiche della shell).
    fn avviso_batteria(&self, livello: &str, percento: u8) {
        let ctl = std::env::var("COREWM_CTL").unwrap_or_else(|_| "corewmctl".into());
        let r = std::process::Command::new(ctl)
            .args(["battery-notify", livello, &percento.to_string()])
            .env("WAYLAND_DISPLAY", &self.socket_name)
            .spawn();
        if let Err(e) = r {
            tracing::warn!("avviso della batteria: {e}");
        }
    }

    /// Coperchio chiuso (true) o aperto (false), dagli interruttori di libinput.
    pub fn coperchio(&mut self, chiuso: bool) {
        self.alimentazione.coperchio_chiuso = chiuso;
        let azione = self.alimentazione.regole.coperchio[self.lato_alimentazione()];
        tracing::info!("coperchio {}: {azione:?}", if chiuso { "chiuso" } else { "open" });
        let interni: Vec<Output> = self.uscite_note.iter().filter(|o| interno(&o.name())).cloned().collect();
        if !chiuso {
            for o in &interni {
                self.imposta_riposo(o, false);
            }
            self.attivita();
            return;
        }
        let Some(azione) = azione else { return };
        // altri monitor accesi (portatile in postazione): si spegne solo il pannello
        let esterni = self.space.outputs().any(|o| !interno(&o.name()));
        match azione {
            Azione::Nessuna => {}
            Azione::Blocca => {
                self.blocca_sessione();
                for o in &interni {
                    self.imposta_riposo(o, true);
                }
            }
            Azione::SpegniSchermo => {
                for o in &interni {
                    self.imposta_riposo(o, true);
                }
            }
            a if esterni => {
                tracing::info!("coperchio chiuso con altri monitor: {a:?} non eseguito, pannello a riposo");
                for o in &interni {
                    self.imposta_riposo(o, true);
                }
            }
            a => self.azione_alimentazione(a),
        }
    }

    /// Con un'azione propria per il coperchio, ION tiene l'inibitore
    /// handle-lid-switch di logind; il processo finisce con ION.
    pub fn aggiorna_inibitore_coperchio(&mut self) {
        let serve = self.sessione && !self.annidato && self.alimentazione.regole.coperchio.iter().any(Option::is_some);
        let a = &mut self.alimentazione;
        if let Some(f) = a.inibitore_coperchio.as_mut() {
            if serve && matches!(f.try_wait(), Ok(None)) {
                return;
            }
            let _ = f.kill();
            let _ = f.wait();
            a.inibitore_coperchio = None;
        }
        if !serve {
            return;
        }
        let pid = std::process::id();
        let r = std::process::Command::new("systemd-inhibit")
            .args([
                "--what=handle-lid-switch",
                "--who=Core:WM",
                "--why=Coperchio gestito da Core:WM",
                "--mode=block",
                "sh",
                "-c",
                &format!("while kill -0 {pid} 2>/dev/null; do sleep 5; done"),
            ])
            .spawn();
        match r {
            Ok(f) => a.inibitore_coperchio = Some(f),
            Err(e) => tracing::warn!("systemd-inhibit non avviato ({e}): il coperchio resta a logind"),
        }
    }
}

#[cfg(test)]
mod prove {
    use super::*;

    fn scrivi(dir: &Path, nome: &str, voci: &[(&str, &str)]) {
        let d = dir.join(nome);
        std::fs::create_dir_all(&d).unwrap();
        for (k, v) in voci {
            std::fs::write(d.join(k), format!("{v}\n")).unwrap();
        }
    }

    #[test]
    fn batteria_da_sysfs() {
        let dir = std::env::temp_dir().join(format!("corewm-batt-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        assert_eq!(leggi_batteria(&dir), None);
        scrivi(&dir, "AC", &[("type", "Mains"), ("online", "0")]);
        scrivi(&dir, "BAT0", &[("type", "Battery"), ("status", "Discharging"), ("energy_now", "20000000"), ("energy_full", "50000000")]);
        scrivi(&dir, "BAT1", &[("type", "Battery"), ("status", "Discharging"), ("energy_now", "30000000"), ("energy_full", "50000000")]);
        // mouse senza fili: non conta
        scrivi(&dir, "hidpp_battery_0", &[("type", "Battery"), ("scope", "Device"), ("capacity", "5"), ("status", "Discharging")]);
        assert_eq!(leggi_batteria(&dir), Some(Batteria { percento: 50, a_batteria: true }));
        scrivi(&dir, "AC", &[("type", "Mains"), ("online", "1")]);
        assert_eq!(leggi_batteria(&dir).map(|b| b.a_batteria), Some(false));
        // solo capacity
        let _ = std::fs::remove_dir_all(&dir);
        scrivi(&dir, "BAT0", &[("type", "Battery"), ("status", "Charging"), ("capacity", "77")]);
        assert_eq!(leggi_batteria(&dir), Some(Batteria { percento: 77, a_batteria: false }));
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn regole_da_config() {
        let d = Regole::da_config(&serde_json::json!({}));
        assert_eq!(d, Regole::default());
        let c = serde_json::json!({
            "lock_after": 0,
            "power": {
                "dim": 2, "dim_battery": -1,
                "screen_off": 20, "screen_off_battery": 3,
                "suspend": 0, "suspend_battery": 10,
                "idle_action": "hibernate",
                "battery_critical": 3, "critical_action": "poweroff",
                "lid": "suspend", "lid_ac": "screen_off"
            }
        });
        let r = Regole::da_config(&c);
        assert_eq!(r.attenua, [120, 120]);
        assert_eq!(r.blocca, 0);
        assert_eq!(r.spegni_schermo, [1200, 180]);
        assert_eq!(r.sospendi, [0, 600]);
        assert_eq!(r.azione_inattivita, Azione::Iberna);
        assert_eq!(r.batteria_critica, 3);
        assert_eq!(r.azione_critica, Azione::Spegni);
        assert_eq!(r.coperchio, [Some(Azione::SpegniSchermo), Some(Azione::Sospendi)]);
        // valori in stringa (tabella [alimentazione]); senza voce a batteria: default
        let r = Regole::da_config(&serde_json::json!({"power": {"dim": "4", "screen_off": "30", "suspend": "60"}}));
        assert_eq!((r.attenua, r.spegni_schermo, r.sospendi), ([240, 240], [1800, 300], [3600, 3600]));
        let r = Regole::da_config(&serde_json::json!({"power": {"lid": "default", "lid_ac": "inherit"}}));
        assert_eq!(r.coperchio, [None, None]);
        let r = Regole::da_config(&serde_json::json!({"power": {"lid": "lock"}}));
        assert_eq!(r.coperchio, [Some(Azione::Blocca), Some(Azione::Blocca)]);
    }

    #[test]
    fn velo() {
        let t = Instant::now();
        assert_eq!(opacita_velo(t, t), 0.0);
        assert!((opacita_velo(t, t + Duration::from_millis(750)) - 0.3).abs() < 0.01);
        assert!((opacita_velo(t, t + Duration::from_secs(9)) - 0.6).abs() < 0.001);
        assert!(interno("eDP-1") && interno("LVDS-1") && !interno("HDMI-A-1"));
    }
}
