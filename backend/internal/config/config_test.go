package config

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestImpostaLocaleVinceELasciaIntattoIlPrincipale(t *testing.T) {
	d := t.TempDir()
	t.Setenv("COREWM_CONFIG", d)
	principale := "# mio commento\nterminale = \"alacritty\"\npreferiti = [\"a\"]\n"
	os.WriteFile(filepath.Join(d, "corewm.toml"), []byte(principale), 0o644)

	g, err := Carica()
	if err != nil || g.Terminale != "alacritty" || g.Monitor != "btop" {
		t.Fatalf("lettura iniziale: %+v %v", g, err)
	}
	if err := Imposta("terminale", "kitty", "intestazione"); err != nil {
		t.Fatal(err)
	}
	if err := Imposta("preferiti", " foot, ,firefox "); err != nil {
		t.Fatal(err)
	}
	g, _ = Carica()
	if g.Terminale != "kitty" || strings.Join(g.Preferiti, "|") != "foot|firefox" {
		t.Fatalf("locale non applicato: %+v", g)
	}
	b, _ := os.ReadFile(filepath.Join(d, "corewm.toml"))
	if string(b) != principale {
		t.Fatal("corewm.toml modificato")
	}
	// ripristino: torna al valore di corewm.toml
	Imposta("terminale", "")
	g, _ = Carica()
	if g.Terminale != "alacritty" {
		t.Fatalf("ripristino fallito: %s", g.Terminale)
	}
	// preferiti vuoti espliciti restano vuoti? valore "" = ripristino
	Imposta("preferiti", "")
	g, _ = Carica()
	if strings.Join(g.Preferiti, "|") != "a" {
		t.Fatalf("ripristino preferiti fallito: %v", g.Preferiti)
	}
	if err := Imposta("boh", "x"); err != ErrChiave {
		t.Fatal("chiave sconosciuta accettata")
	}
}

func TestTerminaleCon(t *testing.T) {
	c := TerminaleCon("foot", "root@pve-01", "ssh", "root@10.0.1.1")
	if strings.Join(c, " ") != "foot -T root@pve-01 -e ssh root@10.0.1.1" {
		t.Fatal(c)
	}
	c = TerminaleCon("kitty", "x", "btop")
	if strings.Join(c, " ") != "kitty --title x btop" {
		t.Fatal(c)
	}
}

func TestTastoAnello(t *testing.T) {
	t.Setenv("COREWM_CONFIG", t.TempDir())
	g, _ := Carica()
	if g.TastoAnello != "Super" {
		t.Fatalf("predefinito: %q", g.TastoAnello)
	}
	if err := Imposta("tasto_anello", "super+space"); err != nil {
		t.Fatal(err)
	}
	if g, _ = Carica(); g.TastoAnello != "Super+Space" {
		t.Fatalf("dopo Imposta: %q", g.TastoAnello)
	}
	if err := Imposta("tasto_anello", "Super+Super"); err == nil {
		t.Fatal("combinazione sbagliata accettata")
	}
	if err := Imposta("tasto_anello", ""); err != nil {
		t.Fatal(err)
	}
	if g, _ = Carica(); g.TastoAnello != "Super" {
		t.Fatalf("ripristino: %q", g.TastoAnello)
	}
}

func TestBloccoDopo(t *testing.T) {
	t.Setenv("COREWM_CONFIG", t.TempDir())
	if g, _ := Carica(); g.BloccoDopo != 10 {
		t.Fatalf("predefinito: %d", g.BloccoDopo)
	}
	if err := Imposta("blocco_dopo", "0"); err != nil {
		t.Fatal(err)
	}
	if g, _ := Carica(); g.BloccoDopo != 0 {
		t.Fatalf("0 = mai, ho %d", g.BloccoDopo)
	}
	for _, v := range []string{"-1", "dieci", "2000"} {
		if err := Imposta("blocco_dopo", v); err == nil {
			t.Fatalf("%q accettato", v)
		}
	}
}

func TestDisposizione(t *testing.T) {
	t.Setenv("COREWM_CONFIG", t.TempDir())
	if g, _ := Carica(); g.Disposizione != "colonne" {
		t.Fatalf("predefinita: %q", g.Disposizione)
	}
	if err := Imposta("disposizione", "pila"); err != nil {
		t.Fatal(err)
	}
	if g, _ := Carica(); g.Disposizione != "pila" {
		t.Fatalf("ho %q", g.Disposizione)
	}
	if err := Imposta("disposizione", "griglia"); err == nil {
		t.Fatal("valore non valido accettato")
	}
	if err := Imposta("disposizione", ""); err != nil {
		t.Fatal(err)
	}
	if g, _ := Carica(); g.Disposizione != "colonne" {
		t.Fatalf("ripristino: %q", g.Disposizione)
	}
}

func TestScalaELarghezza(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", dir)
	os.MkdirAll(filepath.Join(dir, "corewm"), 0o755)
	os.WriteFile(filepath.Join(dir, "corewm", "corewm.toml"), []byte("scala = 1.5\nlarghezza_colonne = 0.5\n"), 0o644)
	g, err := Carica()
	if err != nil || g.Scala != "1.5" || g.LarghezzaColonne != "0.5" {
		t.Fatalf("%v %q %q", err, g.Scala, g.LarghezzaColonne)
	}
	if err := Imposta("scala", "125%"); err != nil {
		t.Fatal(err)
	}
	if err := Imposta("larghezza_colonne", "auto"); err != nil {
		t.Fatal(err)
	}
	g, _ = Carica()
	if g.Scala != "1.25" || g.LarghezzaColonne != "auto" {
		t.Fatalf("%q %q", g.Scala, g.LarghezzaColonne)
	}
	if Imposta("scala", "9") == nil || Imposta("larghezza_colonne", "2") == nil {
		t.Fatal("valori sbagliati accettati")
	}
}

func TestBarra(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", dir)
	g, _ := Carica()
	if len(g.Barra.Centro) != 1 || g.Barra.Centro[0] != "task" {
		t.Fatalf("predefinita: %+v", g.Barra)
	}
	// spostare il tray a destra lo toglie da sinistra; i nomi sconosciuti spariscono
	if err := Imposta("barra.destra", "tray,ora,boh"); err != nil {
		t.Fatal(err)
	}
	g, _ = Carica()
	for _, c := range g.Barra.Sinistra {
		if c == "tray" {
			t.Fatalf("tray doppio: %+v", g.Barra)
		}
	}
	if strings.Join(g.Barra.Destra, ",") != "tray,ora" {
		t.Fatalf("destra: %+v", g.Barra.Destra)
	}
	Imposta("barra.lanciatori", "foot, firefox")
	g, _ = Carica()
	if strings.Join(g.Barra.Lanciatori, ",") != "foot,firefox" {
		t.Fatalf("lanciatori: %+v", g.Barra.Lanciatori)
	}
	Imposta("barra", "")
	g, _ = Carica()
	if strings.Join(g.Barra.Destra, ",") != "tray,allarme,risorse,rete,ora" {
		t.Fatalf("ripristino: %+v", g.Barra)
	}
}

func TestValidaSfondo(t *testing.T) {
	buoni := []string{"tema", "#112233", "/usr/share/sfondi/a.png", "~/Immagini/b.jpg|affianca", "/x.png|riempi"}
	cattivi := []string{"", "#12", "relativo.png", "/x.png|storto", "#gggggg"}
	for _, v := range buoni {
		if err := ValidaSfondo(v); err != nil {
			t.Errorf("%q rifiutato: %v", v, err)
		}
	}
	for _, v := range cattivi {
		if ValidaSfondo(v) == nil {
			t.Errorf("%q accettato", v)
		}
	}
	if _, _, err := ValidaTabella("sfondi", "DP 1", "#112233"); err == nil {
		t.Error("monitor con spazio accettato")
	}
}

func TestValidaRegola(t *testing.T) {
	for _, v := range []string{"spazio=2", "spazio=3, monitor=DP-1, larghezza=50%", "fluttuante", "tessera, larghezza=0.33", "massimizzata"} {
		if err := ValidaRegola(v); err != nil {
			t.Errorf("%q: %v", v, err)
		}
	}
	for _, v := range []string{"", "spazio=0", "spazio=x", "larghezza=2", "volare", "monitor="} {
		if err := ValidaRegola(v); err == nil {
			t.Errorf("%q: accettata", v)
		}
	}
}

func TestValidaFontiNuove(t *testing.T) {
	for _, v := range []string{"webhook|9099", "webhook|9099|abc", "webhook|127.0.0.1:9099", "webhook|0.0.0.0:9099|un-token-lungo", "imap|mail.example.org|guido|pass show mail", "imap|mail.example.org:993|guido|secret-tool lookup imap guido|INBOX|CRITICAL|Proxmox"} {
		if err := ValidaFonte(v); err != nil {
			t.Errorf("%q: %v", v, err)
		}
	}
	for _, v := range []string{"webhook|80", "webhook|0.0.0.0:9099", "webhook|x", "imap|server|utente", "imap|s|u|cmd|INBOX|(["} {
		if err := ValidaFonte(v); err == nil {
			t.Errorf("%q accettata", v)
		}
	}
	g := Generale{Notifiche: map[string]string{"posta": "imap|s|u|cmd|INBOX|a|b"}}
	f := g.Fonti()
	if len(f) != 1 || len(f[0].Parametri) != 5 || f[0].Parametri[4] != "a|b" {
		t.Errorf("parametri imap: %+v", f)
	}
}

func TestColoriDelTema(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", dir)
	os.MkdirAll(filepath.Join(dir, "corewm"), 0o755)
	if err := Imposta("colore_primario", "#39FF88"); err != nil {
		t.Fatal(err)
	}
	if Imposta("colore_secondario", "verde") == nil || Imposta("colore_secondario", "#12345") == nil {
		t.Fatal("colori non validi accettati")
	}
	g, _ := Carica()
	if g.ColorePrimario != "#39ff88" || g.ColoreSecondario != "" {
		t.Fatalf("%q %q", g.ColorePrimario, g.ColoreSecondario)
	}
	_ = Imposta("colore_primario", "")
	if g, _ = Carica(); g.ColorePrimario != "" {
		t.Fatal("ripristino non riuscito")
	}
}

func TestGradiente(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", dir)
	os.MkdirAll(filepath.Join(dir, "corewm"), 0o755)
	if g, _ := Carica(); g.Gradiente != 100 {
		t.Fatalf("di serie: %d", g.Gradiente)
	}
	os.WriteFile(filepath.Join(dir, "corewm", "corewm.toml"), []byte("gradiente = 40\n"), 0o644)
	if g, _ := Carica(); g.Gradiente != 40 {
		t.Fatalf("dal file: %d", g.Gradiente)
	}
	if err := Imposta("gradiente", "spento"); err != nil {
		t.Fatal(err)
	}
	if g, _ := Carica(); g.Gradiente != 0 {
		t.Fatalf("spento: %d", g.Gradiente)
	}
	if Imposta("gradiente", "300") == nil || Imposta("gradiente", "tanto") == nil {
		t.Fatal("valori sbagliati accettati")
	}
	_ = Imposta("gradiente", "")
	if g, _ := Carica(); g.Gradiente != 40 {
		t.Fatalf("ripristino al file: %d", g.Gradiente)
	}
}

func TestColoriTemaEGradienti(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", dir)
	os.MkdirAll(filepath.Join(dir, "corewm"), 0o755)
	if err := Imposta("colori_tema.pannello", "#ABCDEF"); err != nil {
		t.Fatal(err)
	}
	if Imposta("colori_tema.sconosciuto", "#000000") == nil || Imposta("colori_tema.testo", "blu") == nil {
		t.Fatal("valori sbagliati accettati")
	}
	g, _ := Carica()
	if g.ColoriTema["pannello"] != "#abcdef" || g.GradientePulsanti != -1 || g.GradienteFinestre != -1 {
		t.Fatalf("%v %d %d", g.ColoriTema, g.GradientePulsanti, g.GradienteFinestre)
	}
	_ = Imposta("gradiente_pulsanti", "0")
	_ = Imposta("gradiente_finestre", "150")
	if g, _ = Carica(); g.GradientePulsanti != 0 || g.GradienteFinestre != 150 {
		t.Fatalf("%d %d", g.GradientePulsanti, g.GradienteFinestre)
	}
	_ = Imposta("gradiente_pulsanti", "")
	if g, _ = Carica(); g.GradientePulsanti != -1 {
		t.Fatalf("ripristino: %d", g.GradientePulsanti)
	}
}
