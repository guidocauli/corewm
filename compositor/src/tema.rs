// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Colori e caratteri. Per ora il tema Next è incorporato; il caricamento dai
// file di tema di Core:WM arriva con l'IPC verso corewmctl.

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct Colore(pub u8, pub u8, pub u8);

impl Colore {
    pub fn da_esadecimale(s: &str) -> Option<Colore> {
        let s = s.trim().trim_start_matches('#');
        if s.len() != 6 {
            return None;
        }
        let v = u32::from_str_radix(s, 16).ok()?;
        Some(Colore((v >> 16) as u8, (v >> 8) as u8, v as u8))
    }

    pub fn skia(self, alfa: f32) -> tiny_skia::Color {
        tiny_skia::Color::from_rgba8(self.0, self.1, self.2, (alfa.clamp(0.0, 1.0) * 255.0).round() as u8)
    }

    pub fn f32(self) -> [f32; 4] {
        [self.0 as f32 / 255.0, self.1 as f32 / 255.0, self.2 as f32 / 255.0, 1.0]
    }
}

#[derive(Clone, Debug)]
pub struct Tema {
    pub nome: String,
    /// "chiaro" o "scuro", come lo riconosce corewmctl
    pub schema: String,
    pub fondo: Colore,
    pub superficie: Colore,
    pub pannello: Colore,
    pub linea_inattiva: Colore,
    pub testo: Colore,
    pub accento: Colore,
    pub critico: Colore,
    pub fessura: i32,
    pub carattere_titoli: String,
}

impl Default for Tema {
    fn default() -> Self {
        let c = |s| Colore::da_esadecimale(s).unwrap();
        Tema {
            nome: "next".into(),
            schema: "scuro".into(),
            fondo: c("#06080e"),
            superficie: c("#0a1018"),
            pannello: c("#0f2a36"),
            linea_inattiva: c("#1f3242"),
            testo: c("#d8f6ff"),
            accento: c("#19f0ff"),
            critico: c("#ff2bd6"),
            fessura: 8,
            carattere_titoli: CARATTERE_PREDEFINITO.into(),
        }
    }
}

impl Tema {
    /// Tema dal JSON di `corewmctl --json tema`; i campi mancanti o non validi
    /// restano quelli di Next.
    pub fn da_json(testo: &str) -> Option<Tema> {
        let v: serde_json::Value = serde_json::from_str(testo).ok()?;
        let mut t = Tema::default();
        let c = &v["colori"];
        let colore = |k: &str, d: Colore| c[k].as_str().and_then(Colore::da_esadecimale).unwrap_or(d);
        t.fondo = colore("fondo", t.fondo);
        t.superficie = colore("superficie", t.superficie);
        t.pannello = colore("pannello", t.pannello);
        t.linea_inattiva = colore("lineaInattiva", t.linea_inattiva);
        t.testo = colore("testo", t.testo);
        t.accento = colore("accento", t.accento);
        t.critico = colore("critico", t.critico);
        if let Some(f) = v["forme"]["fessura"].as_i64() {
            t.fessura = (f as i32).clamp(0, 64);
        }
        if let Some(n) = v["nome"].as_str() {
            t.nome = n.into();
        }
        if let Some(s) = v["schema"].as_str() {
            t.schema = s.into();
        }
        if let Some(f) = v["caratteri"]["titoli"].as_str().filter(|f| !f.is_empty()) {
            t.carattere_titoli = f.into();
        }
        Some(t)
    }

    /// Chiede il tema attivo a corewmctl (se c'è).
    pub fn da_corewmctl() -> Option<Tema> {
        let ctl = std::env::var("COREWM_CTL").unwrap_or_else(|_| "corewmctl".into());
        let out = std::process::Command::new(ctl).args(["--json", "theme"]).output().ok()?;
        if !out.status.success() {
            return None;
        }
        Tema::da_json(&String::from_utf8_lossy(&out.stdout))
    }
}

/// File che corewmctl riscrive quando cambia il tema.
pub fn file_tema() -> std::path::PathBuf {
    if let Some(d) = std::env::var_os("COREWM_CONFIG") {
        return std::path::PathBuf::from(d).join("tema");
    }
    let base = std::env::var_os("XDG_CONFIG_HOME")
        .map(std::path::PathBuf::from)
        .or_else(|| std::env::var_os("HOME").map(|h| std::path::PathBuf::from(h).join(".config")))
        .unwrap_or_default();
    base.join("corewm").join("tema")
}

/// Carattere predefinito di Core:WM, incorporato nel binario.
pub const CARATTERE_PREDEFINITO: &str = "CoreHack Mono";
static CORE_HACK_MONO: &[u8] = include_bytes!("../../fonts/CoreHackMono.ttf");

/// Il carattere predefinito usa la copia incorporata; gli altri si cercano con
/// fontconfig e poi in alcuni percorsi noti. Se manca, si torna al predefinito.
pub fn carica_carattere(nome: &str) -> Option<ab_glyph::FontArc> {
    let incorporato = || ab_glyph::FontRef::try_from_slice(CORE_HACK_MONO).ok().map(ab_glyph::FontArc::new);
    if nome.eq_ignore_ascii_case(CARATTERE_PREDEFINITO) {
        return incorporato();
    }
    cerca_carattere(nome).or_else(incorporato)
}

fn cerca_carattere(nome: &str) -> Option<ab_glyph::FontArc> {
    let mut candidati = Vec::new();
    if let Ok(out) = std::process::Command::new("fc-match").args(["-f", "%{file}", nome]).output() {
        if out.status.success() {
            candidati.push(String::from_utf8_lossy(&out.stdout).trim().to_string());
        }
    }
    candidati.extend(
        [
            "/usr/share/fonts/TTF/DejaVuSans-Bold.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
            "/usr/share/fonts/noto/NotoSans-Bold.ttf",
        ]
        .iter()
        .map(|s| s.to_string()),
    );
    for p in candidati.iter().filter(|p| !p.is_empty()) {
        // fontconfig può restituire collezioni .ttc: si prende il primo carattere
        if let Ok(dati) = std::fs::read(p) {
            if let Ok(f) = ab_glyph::FontVec::try_from_vec(dati.clone()) {
                return Some(ab_glyph::FontArc::new(f));
            }
            if let Ok(f) = ab_glyph::FontVec::try_from_vec_and_index(dati, 0) {
                return Some(ab_glyph::FontArc::new(f));
            }
        }
    }
    None
}

#[cfg(test)]
mod test {
    use super::*;

    #[test]
    fn esadecimale() {
        assert_eq!(Colore::da_esadecimale("#19f0ff"), Some(Colore(0x19, 0xf0, 0xff)));
        assert_eq!(Colore::da_esadecimale("19F0FF"), Some(Colore(0x19, 0xf0, 0xff)));
        assert_eq!(Colore::da_esadecimale("#fff"), None);
        assert_eq!(Colore::da_esadecimale("#zzzzzz"), None);
    }

    #[test]
    fn tema_dal_json() {
        let j = r##"{"nome":"chiaro","schema":"chiaro","colori":{"fondo":"#e9eff3","accento":"#00788f","lineaInattiva":"rotto"},
                    "forme":{"fessura":12},"caratteri":{"titoli":"CoreHack Mono"}}"##;
        let t = Tema::da_json(j).unwrap();
        assert_eq!(t.schema, "chiaro");
        assert_eq!(t.fondo, Colore(0xe9, 0xef, 0xf3));
        assert_eq!(t.accento, Colore(0x00, 0x78, 0x8f));
        // colore non valido: resta quello di Next
        assert_eq!(t.linea_inattiva, Tema::default().linea_inattiva);
        assert_eq!(t.fessura, 12);
        assert!(Tema::da_json("non json").is_none());
    }

    #[test]
    fn carattere_incorporato() {
        use ab_glyph::Font;
        let f = carica_carattere(CARATTERE_PREDEFINITO).expect("CoreHack Mono incorporato");
        for c in "àèéìòù…»× root@pve-01".chars() {
            assert_ne!(f.glyph_id(c).0, 0, "manca il glifo {c:?}");
        }
    }
}
