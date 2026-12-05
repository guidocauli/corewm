// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Ambiente degli host (produzione, test, manutenzione…): dal titolo della
// finestra ("root@pve-01: ~") si ricava l'host, corewmctl lo risolve con
// hosts.toml e il tema, ION colora il contorno e scrive l'etichetta nella
// barra. I risultati restano in memoria finché host o tema non cambiano.

use std::collections::{HashMap, HashSet};

use crate::tema::Colore;

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct Ambiente {
    pub colore: Colore,
    pub etichetta: String,
}

#[derive(Default)]
pub struct Ambienti {
    noti: HashMap<String, Option<Ambiente>>,
    /// Risultati di prima di un cambio di tema o di host: restano validi
    /// finché arriva la risposta nuova, così i contorni non lampeggiano.
    vecchi: HashMap<String, Option<Ambiente>>,
    /// Host già chiesti a corewmctl, in attesa di risposta.
    in_corso: HashSet<String>,
    /// Cresce a ogni svuotamento: le risposte di prima si scartano.
    generazione: u64,
}

fn utente(c: char) -> bool {
    c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '-')
}

/// Host di un titolo come "root@pve-01: ~" o "ssh guido@ldap01.elixirservices.lan";
/// stessa regola di corewmctl (hosts.DaTitolo).
pub fn host_da_titolo(titolo: &str) -> Option<String> {
    let c: Vec<char> = titolo.chars().collect();
    for (i, &ch) in c.iter().enumerate() {
        if ch != '@' || i == 0 || !utente(c[i - 1]) {
            continue;
        }
        // nome: comincia con lettera o cifra, poi lettere, cifre, punti e trattini,
        // e finisce con lettera o cifra
        let mut fine = i + 1;
        while fine < c.len() && (c[fine].is_ascii_alphanumeric() || matches!(c[fine], '.' | '-')) {
            fine += 1;
        }
        let mut nome: &[char] = &c[i + 1..fine];
        while let Some(u) = nome.last() {
            if u.is_ascii_alphanumeric() {
                break;
            }
            nome = &nome[..nome.len() - 1];
        }
        if nome.len() >= 2 && nome[0].is_ascii_alphanumeric() {
            return Some(nome.iter().collect());
        }
    }
    None
}

impl Ambienti {
    pub fn svuota(&mut self) {
        let noti = std::mem::take(&mut self.noti);
        self.vecchi.extend(noti);
        self.in_corso.clear();
        self.generazione += 1;
    }

    pub fn di(&self, host: &str) -> Option<&Ambiente> {
        self.noti.get(host).or_else(|| self.vecchi.get(host)).and_then(|a| a.as_ref())
    }

    /// Host da chiedere a corewmctl: quelli non ancora noti né già chiesti.
    /// La domanda parte fuori dal ciclo di ION (vedi CoreWm::risolvi_ambienti).
    pub fn da_chiedere<'a>(&mut self, host: impl Iterator<Item = &'a str>) -> Option<(u64, Vec<String>)> {
        let mut nuovi: Vec<String> =
            host.filter(|h| !self.noti.contains_key(*h) && !self.in_corso.contains(*h)).map(String::from).collect();
        nuovi.sort();
        nuovi.dedup();
        if nuovi.is_empty() {
            return None;
        }
        self.in_corso.extend(nuovi.iter().cloned());
        Some((self.generazione, nuovi))
    }

    /// La risposta di corewmctl (None se non ha risposto): vero se è servita.
    pub fn applica(&mut self, generazione: u64, nuovi: &[String], risposta: Option<&[u8]>) -> bool {
        if generazione != self.generazione {
            return false;
        }
        for h in nuovi {
            self.in_corso.remove(h);
            self.vecchi.remove(h);
            self.noti.insert(h.clone(), None);
        }
        let risposta = risposta.and_then(|r| serde_json::from_slice::<serde_json::Value>(r).ok());
        if let Some(serde_json::Value::Array(l)) = risposta {
            for v in l {
                let (Some(h), Some(c)) = (v["host"].as_str(), v["color"].as_str().and_then(Colore::da_esadecimale)) else {
                    continue;
                };
                if !nuovi.iter().any(|n| n == h) {
                    continue;
                }
                let etichetta = v["label"].as_str().unwrap_or("").to_string();
                self.noti.insert(h.to_string(), Some(Ambiente { colore: c, etichetta }));
            }
        }
        true
    }
}

#[cfg(test)]
mod test {
    use super::*;

    #[test]
    fn host_dai_titoli() {
        assert_eq!(host_da_titolo("root@pve-01: ~").as_deref(), Some("pve-01"));
        assert_eq!(host_da_titolo("ssh guido@ldap01.elixirservices.lan").as_deref(), Some("ldap01.elixirservices.lan"));
        assert_eq!(host_da_titolo("guido@web-test:~/src").as_deref(), Some("web-test"));
        assert_eq!(host_da_titolo("mail a@b"), None);
        assert_eq!(host_da_titolo("@pve-01"), None);
        assert_eq!(host_da_titolo("foot"), None);
        assert_eq!(host_da_titolo("x@-ab"), None);
        assert_eq!(host_da_titolo("x@ab."), Some("ab".into()));
    }

    // la risposta arriva dopo: intanto restano i valori di prima, e una
    // risposta di prima di uno svuotamento non conta
    #[test]
    fn risposte_asincrone() {
        let mut a = Ambienti::default();
        let (g, n) = a.da_chiedere(["pve-01", "pve-01", "web"].into_iter()).unwrap();
        assert_eq!(n, vec!["pve-01".to_string(), "web".to_string()]);
        assert!(a.da_chiedere(["web"].into_iter()).is_none());
        let r = br##"[{"host":"pve-01","color":"#ff0000","label":"PROD"}]"##;
        assert!(a.applica(g, &n, Some(r)));
        assert_eq!(a.di("pve-01").unwrap().etichetta, "PROD");
        assert!(a.di("web").is_none());
        a.svuota();
        assert_eq!(a.di("pve-01").unwrap().etichetta, "PROD");
        let (g2, n2) = a.da_chiedere(["pve-01"].into_iter()).unwrap();
        assert!(!a.applica(g, &n, Some(r)));
        assert!(a.applica(g2, &n2, None));
        assert!(a.di("pve-01").is_none());
    }
}
