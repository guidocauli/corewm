package config

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestSetLocalWinsAndKeepsMain(t *testing.T) {
	d := t.TempDir()
	t.Setenv("COREWM_CONFIG", d)
	mainOne := "# mio commento\nterminale = \"alacritty\"\npreferiti = [\"a\"]\n"
	os.WriteFile(filepath.Join(d, "corewm.toml"), []byte(mainOne), 0o644)

	g, err := Load()
	if err != nil || g.Terminal != "alacritty" || g.Monitor != "corewm-monarch" {
		t.Fatalf("lettura iniziale: %+v %v", g, err)
	}
	if err := Set("terminal", "kitty", "intestazione"); err != nil {
		t.Fatal(err)
	}
	if err := Set("favorites", " foot, ,firefox "); err != nil {
		t.Fatal(err)
	}
	g, _ = Load()
	if g.Terminal != "kitty" || strings.Join(g.Favorites, "|") != "foot|firefox" {
		t.Fatalf("locale non applicato: %+v", g)
	}
	b, _ := os.ReadFile(filepath.Join(d, "corewm.toml"))
	if string(b) != mainOne {
		t.Fatal("corewm.toml modificato")
	}
	// ripristino: torna al valore di corewm.toml
	Set("terminal", "")
	g, _ = Load()
	if g.Terminal != "alacritty" {
		t.Fatalf("ripristino fallito: %s", g.Terminal)
	}
	// preferiti vuoti espliciti restano vuoti? valore "" = ripristino
	Set("favorites", "")
	g, _ = Load()
	if strings.Join(g.Favorites, "|") != "a" {
		t.Fatalf("ripristino preferiti fallito: %v", g.Favorites)
	}
	if err := Set("boh", "x"); err != ErrKey {
		t.Fatal("chiave sconosciuta accettata")
	}
}

func TestTerminalWith(t *testing.T) {
	c := TerminalWith("foot", "root@pve-01", "ssh", "root@10.0.1.1")
	if strings.Join(c, " ") != "foot -T root@pve-01 -e ssh root@10.0.1.1" {
		t.Fatal(c)
	}
	c = TerminalWith("kitty", "x", "btop")
	if strings.Join(c, " ") != "kitty --title x btop" {
		t.Fatal(c)
	}
}

func TestRingKey(t *testing.T) {
	t.Setenv("COREWM_CONFIG", t.TempDir())
	g, _ := Load()
	if g.RingKey != "Super" {
		t.Fatalf("predefinito: %q", g.RingKey)
	}
	if err := Set("ring_key", "super+space"); err != nil {
		t.Fatal(err)
	}
	if g, _ = Load(); g.RingKey != "Super+Space" {
		t.Fatalf("dopo Imposta: %q", g.RingKey)
	}
	if err := Set("ring_key", "Super+Super"); err == nil {
		t.Fatal("combinazione sbagliata accettata")
	}
	if err := Set("ring_key", ""); err != nil {
		t.Fatal(err)
	}
	if g, _ = Load(); g.RingKey != "Super" {
		t.Fatalf("ripristino: %q", g.RingKey)
	}
}

func TestLockAfter(t *testing.T) {
	t.Setenv("COREWM_CONFIG", t.TempDir())
	if g, _ := Load(); g.LockAfter != 10 {
		t.Fatalf("predefinito: %d", g.LockAfter)
	}
	if err := Set("lock_after", "0"); err != nil {
		t.Fatal(err)
	}
	if g, _ := Load(); g.LockAfter != 0 {
		t.Fatalf("0 = mai, ho %d", g.LockAfter)
	}
	for _, v := range []string{"-1", "dieci", "2000"} {
		if err := Set("lock_after", v); err == nil {
			t.Fatalf("%q accettato", v)
		}
	}
}

func TestLayout(t *testing.T) {
	t.Setenv("COREWM_CONFIG", t.TempDir())
	if g, _ := Load(); g.Layout != "columns" {
		t.Fatalf("predefinita: %q", g.Layout)
	}
	if err := Set("layout", "stack"); err != nil {
		t.Fatal(err)
	}
	if g, _ := Load(); g.Layout != "stack" {
		t.Fatalf("ho %q", g.Layout)
	}
	if err := Set("layout", "griglia"); err == nil {
		t.Fatal("valore non valido accettato")
	}
	if err := Set("layout", ""); err != nil {
		t.Fatal(err)
	}
	if g, _ := Load(); g.Layout != "columns" {
		t.Fatalf("ripristino: %q", g.Layout)
	}
}

func TestScaleAndWidth(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", dir)
	os.MkdirAll(filepath.Join(dir, "corewm"), 0o755)
	os.WriteFile(filepath.Join(dir, "corewm", "corewm.toml"), []byte("scala = 1.5\nlarghezza_colonne = 0.5\n"), 0o644)
	g, err := Load()
	if err != nil || g.Scale != "1.5" || g.ColumnWidth != "0.5" {
		t.Fatalf("%v %q %q", err, g.Scale, g.ColumnWidth)
	}
	if err := Set("scale", "125%"); err != nil {
		t.Fatal(err)
	}
	if err := Set("column_width", "auto"); err != nil {
		t.Fatal(err)
	}
	g, _ = Load()
	if g.Scale != "1.25" || g.ColumnWidth != "auto" {
		t.Fatalf("%q %q", g.Scale, g.ColumnWidth)
	}
	if Set("scale", "9") == nil || Set("column_width", "2") == nil {
		t.Fatal("valori sbagliati accettati")
	}
}

func TestBar(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", dir)
	g, _ := Load()
	if len(g.Bar.Center) != 1 || g.Bar.Center[0] != "task" {
		t.Fatalf("predefinita: %+v", g.Bar)
	}
	// spostare il tray a destra lo toglie da sinistra; i nomi sconosciuti spariscono
	if err := Set("bar.right", "tray,ora,boh"); err != nil {
		t.Fatal(err)
	}
	g, _ = Load()
	for _, c := range g.Bar.Left {
		if c == "tray" {
			t.Fatalf("tray doppio: %+v", g.Bar)
		}
	}
	if strings.Join(g.Bar.Right, ",") != "tray,clock" {
		t.Fatalf("destra: %+v", g.Bar.Right)
	}
	Set("bar.tasks", "icons")
	Set("bar.drawers", "Lavoro, Server, lavoro, ")
	if g, _ := Load(); g.Bar.Tasks != "icons" || strings.Join(g.Bar.Drawers, "|") != "Lavoro|Server" {
		t.Fatalf("task e cassetti: %q %+v", g.Bar.Tasks, g.Bar.Drawers)
	}
	if Set("bar.tasks", "grandi") == nil {
		t.Fatal("bar.tasks non valido accettato")
	}
	Set("bar.launchers", "foot, firefox")
	g, _ = Load()
	if strings.Join(g.Bar.Launchers, ",") != "foot,firefox" {
		t.Fatalf("lanciatori: %+v", g.Bar.Launchers)
	}
	Set("bar", "")
	g, _ = Load()
	if strings.Join(g.Bar.Right, ",") != "tray,alarm,resources,keyboard,audio,volumes,network,clock" {
		t.Fatalf("ripristino: %+v", g.Bar)
	}
}

func TestValidateWallpaper(t *testing.T) {
	good := []string{"theme", "default", "#112233", "/usr/share/sfondi/a.png", "~/Immagini/b.jpg|affianca", "/x.png|riempi",
		"gradient:#000000,#19f0ff", "gradient:#000000,#19f0ff,135", "~/Immagini/|fill|every=15|shuffle", "/a/|every=60"}
	bad := []string{"", "#12", "relativo.png", "/x.png|storto", "#gggggg", "gradient:#000000", "gradient:#000000,#111111,400",
		"/a/|every=0", "/a/|fill|fit", "/a/|every=x"}
	for _, v := range good {
		if err := ValidateWallpaper(v); err != nil {
			t.Errorf("%q rifiutato: %v", v, err)
		}
	}
	for _, v := range bad {
		if ValidateWallpaper(v) == nil {
			t.Errorf("%q accettato", v)
		}
	}
	if _, _, err := ValidateTable("wallpapers", "DP 1", "#112233"); err == nil {
		t.Error("monitor con spazio accettato")
	}
}

func TestValidateRule(t *testing.T) {
	for _, v := range []string{"spazio=2", "spazio=3, monitor=DP-1, larghezza=50%", "floating", "tessera, larghezza=0.33", "maximized"} {
		if err := ValidateRule(v); err != nil {
			t.Errorf("%q: %v", v, err)
		}
	}
	for _, v := range []string{"", "spazio=0", "spazio=x", "larghezza=2", "volare", "monitor="} {
		if err := ValidateRule(v); err == nil {
			t.Errorf("%q: accettata", v)
		}
	}
}

func TestValidateNewSources(t *testing.T) {
	for _, v := range []string{"webhook|9099", "webhook|9099|abc", "webhook|127.0.0.1:9099", "webhook|0.0.0.0:9099|un-token-lungo", "imap|mail.example.org|guido|pass show mail", "imap|mail.example.org:993|guido|secret-tool lookup imap guido|INBOX|CRITICAL|Proxmox"} {
		if err := ValidateSource(v); err != nil {
			t.Errorf("%q: %v", v, err)
		}
	}
	for _, v := range []string{"webhook|80", "webhook|0.0.0.0:9099", "webhook|x", "imap|server|utente", "imap|s|u|cmd|INBOX|(["} {
		if err := ValidateSource(v); err == nil {
			t.Errorf("%q accettata", v)
		}
	}
	g := General{Notifications: map[string]string{"mail": "imap|s|u|cmd|INBOX|a|b"}}
	f := g.Sources()
	if len(f) != 1 || len(f[0].Params) != 5 || f[0].Params[4] != "a|b" {
		t.Errorf("parametri imap: %+v", f)
	}
}

func TestThemeColors(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", dir)
	os.MkdirAll(filepath.Join(dir, "corewm"), 0o755)
	if err := Set("primary_color", "#39FF88"); err != nil {
		t.Fatal(err)
	}
	if Set("secondary_color", "verde") == nil || Set("secondary_color", "#12345") == nil {
		t.Fatal("colori non validi accettati")
	}
	g, _ := Load()
	if g.PrimaryColor != "#39ff88" || g.SecondaryColor != "" {
		t.Fatalf("%q %q", g.PrimaryColor, g.SecondaryColor)
	}
	_ = Set("primary_color", "")
	if g, _ = Load(); g.PrimaryColor != "" {
		t.Fatal("ripristino non riuscito")
	}
}

func TestGradient(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", dir)
	os.MkdirAll(filepath.Join(dir, "corewm"), 0o755)
	if g, _ := Load(); g.Gradient != 100 {
		t.Fatalf("di serie: %d", g.Gradient)
	}
	os.WriteFile(filepath.Join(dir, "corewm", "corewm.toml"), []byte("gradiente = 40\n"), 0o644)
	if g, _ := Load(); g.Gradient != 40 {
		t.Fatalf("dal file: %d", g.Gradient)
	}
	if err := Set("gradient", "off"); err != nil {
		t.Fatal(err)
	}
	if g, _ := Load(); g.Gradient != 0 {
		t.Fatalf("spento: %d", g.Gradient)
	}
	if Set("gradient", "300") == nil || Set("gradient", "tanto") == nil {
		t.Fatal("valori sbagliati accettati")
	}
	_ = Set("gradient", "")
	if g, _ := Load(); g.Gradient != 40 {
		t.Fatalf("ripristino al file: %d", g.Gradient)
	}
}

func TestThemeColorsAndGradients(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", dir)
	os.MkdirAll(filepath.Join(dir, "corewm"), 0o755)
	if err := Set("theme_colors.panel", "#ABCDEF"); err != nil {
		t.Fatal(err)
	}
	if Set("theme_colors.sconosciuto", "#000000") == nil || Set("theme_colors.text", "blu") == nil {
		t.Fatal("valori sbagliati accettati")
	}
	g, _ := Load()
	if g.ThemeColors["panel"] != "#abcdef" || g.ButtonGradient != -1 || g.WindowGradient != -1 {
		t.Fatalf("%v %d %d", g.ThemeColors, g.ButtonGradient, g.WindowGradient)
	}
	_ = Set("button_gradient", "0")
	_ = Set("window_gradient", "150")
	if g, _ = Load(); g.ButtonGradient != 0 || g.WindowGradient != 150 {
		t.Fatalf("%d %d", g.ButtonGradient, g.WindowGradient)
	}
	_ = Set("button_gradient", "")
	if g, _ = Load(); g.ButtonGradient != -1 {
		t.Fatalf("ripristino: %d", g.ButtonGradient)
	}
}
