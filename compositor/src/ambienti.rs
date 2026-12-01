// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Ambiente degli host (produzione, test, manutenzione…): dal titolo della
// finestra ("root@pve-01: ~") si ricava l'host, corewmctl lo risolve con
// hosts.toml e il tema, ION colora il contorno e scrive l'etichetta nella
// barra. I risultati restano in memoria finché host o tema non cambiano.

use std::collections::HashMap;

use crate::tema::Colore;

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct Ambiente {
    pub colore: Colore,
    pub etichetta: String,
}

#[derive(Default)]
pub struct Ambienti {
    noti: HashMap<String, Option<Ambiente>>,
}

fn utente(c: char) -> bool {
    c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '-')
}

/// Host di un titolo come "root@pve-01: ~" o "ssh guido@ldap01.elixirservices.lan";
/// stessa regola di corewmctl (sway.HostDaTitolo).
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
        self.noti.clear();
    }

    pub fn di(&self, host: &str) -> Option<&Ambiente> {
        self.noti.get(host).and_then(|a| a.as_ref())
    }

    /// Chiede a corewmctl gli host non ancora noti. Vero se qualcosa è cambiato.
    pub fn risolvi<'a>(&mut self, host: impl Iterator<Item = &'a str>) -> bool {
        let mut nuovi: Vec<String> = host.filter(|h| !self.noti.contains_key(*h)).map(String::from).collect();
        nuovi.sort();
        nuovi.dedup();
        if nuovi.is_empty() {
            return false;
        }
        let ctl = std::env::var("COREWM_CTL").unwrap_or_else(|_| "corewmctl".into());
        let risposta = std::process::Command::new(ctl)
            .args(["--json", "ambiente"])
            .args(&nuovi)
            .stderr(std::process::Stdio::null())
            .output()
            .ok()
            .filter(|o| o.status.success())
            .and_then(|o| serde_json::from_slice::<serde_json::Value>(&o.stdout).ok());
        for h in &nuovi {
            self.noti.insert(h.clone(), None);
        }
        if let Some(serde_json::Value::Array(l)) = risposta {
            for v in l {
                let (Some(h), Some(c)) = (v["host"].as_str(), v["colore"].as_str().and_then(Colore::da_esadecimale)) else {
                    continue;
                };
                let etichetta = v["etichetta"].as_str().unwrap_or("").to_string();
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
}
