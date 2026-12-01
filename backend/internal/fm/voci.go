// voci.go — Guido Cauli <guido.cauli@gmail.com>

package fm

import (
	"io/fs"
	"mime"
	"os/user"
	"path"
	"sort"
	"strconv"
	"strings"
	"sync"
	"syscall"

	"github.com/pkg/sftp"
)

// Voce è un file o una cartella in un elenco.
type Voce struct {
	Nome         string `json:"nome"`
	Percorso     string `json:"percorso"`
	Tipo         string `json:"tipo"` // dir, file, link, altro
	Dir          bool   `json:"dir"`  // anche un link a una cartella
	Dimensione   int64  `json:"dimensione"`
	Modificato   int64  `json:"modificato"` // secondi Unix
	Permessi     string `json:"permessi"`   // drwxr-xr-x
	Modo         string `json:"modo"`       // 755
	Proprietario string `json:"proprietario"`
	Gruppo       string `json:"gruppo"`
	Destinazione string `json:"destinazione,omitempty"`
	Rotto        bool   `json:"rotto,omitempty"`
	Mime         string `json:"mime"`
	Icona        string `json:"icona"`
	Nascosto     bool   `json:"nascosto"`
	Eseguibile   bool   `json:"eseguibile"`
}

var nomiUtenti sync.Map

func nomeUtente(uid uint32, gruppo bool) string {
	chiave := strconv.Itoa(int(uid))
	if gruppo {
		chiave = "g" + chiave
	}
	if v, ok := nomiUtenti.Load(chiave); ok {
		return v.(string)
	}
	nome := strconv.Itoa(int(uid))
	if gruppo {
		if g, err := user.LookupGroupId(nome); err == nil {
			nome = g.Name
		}
	} else if u, err := user.LookupId(nome); err == nil {
		nome = u.Username
	}
	nomiUtenti.Store(chiave, nome)
	return nome
}

// proprietari: nomi per i file locali, numeri per quelli remoti (gli id
// dell'host non sono quelli di questa macchina).
func proprietari(i fs.FileInfo) (string, string) {
	switch s := i.Sys().(type) {
	case *syscall.Stat_t:
		return nomeUtente(s.Uid, false), nomeUtente(s.Gid, true)
	case *sftp.FileStat:
		return strconv.Itoa(int(s.UID)), strconv.Itoa(int(s.GID))
	}
	return "", ""
}

// Descrivi fa la voce di un file; per i link guarda anche la destinazione.
func Descrivi(f FS, dir string, i fs.FileInfo) Voce {
	p := path.Join(dir, i.Name())
	v := Voce{
		Nome:       i.Name(),
		Percorso:   p,
		Dimensione: i.Size(),
		Modificato: i.ModTime().Unix(),
		Permessi:   i.Mode().String(),
		Modo:       strconv.FormatUint(uint64(i.Mode().Perm()), 8),
		Nascosto:   strings.HasPrefix(i.Name(), "."),
	}
	v.Proprietario, v.Gruppo = proprietari(i)
	m := i.Mode()
	switch {
	case m&fs.ModeSymlink != 0:
		v.Tipo = "link"
		v.Destinazione, _ = f.Readlink(p)
		if t, err := f.Stat(p); err == nil {
			v.Dir = t.IsDir()
			if !v.Dir {
				v.Dimensione = t.Size()
			}
		} else {
			v.Rotto = true
		}
	case m.IsDir():
		v.Tipo, v.Dir = "dir", true
	case m.IsRegular():
		v.Tipo = "file"
	default:
		v.Tipo = "altro"
	}
	v.Eseguibile = !v.Dir && m.Perm()&0o111 != 0
	v.Mime, v.Icona = Tipo(v.Nome, v.Dir, v.Eseguibile, m)
	return v
}

// estensioni comuni che mime.TypeByExtension spesso non conosce
var tipiNoti = map[string]string{
	".md": "text/markdown", ".markdown": "text/markdown", ".log": "text/x-log", ".conf": "text/plain",
	".cfg": "text/plain", ".ini": "text/plain", ".toml": "application/toml", ".yaml": "application/x-yaml",
	".yml": "application/x-yaml", ".sh": "application/x-shellscript", ".bash": "application/x-shellscript",
	".py": "text/x-python", ".go": "text/x-go", ".rs": "text/rust", ".c": "text/x-csrc", ".h": "text/x-chdr",
	".cpp": "text/x-c++src", ".js": "text/javascript", ".ts": "text/x-typescript", ".qml": "text/x-qml",
	".json": "application/json", ".xml": "application/xml", ".html": "text/html", ".css": "text/css",
	".pdf": "application/pdf", ".iso": "application/x-cd-image", ".img": "application/x-raw-disk-image",
	".qcow2": "application/x-qemu-disk", ".gz": "application/gzip", ".tgz": "application/x-compressed-tar",
	".xz": "application/x-xz", ".zst": "application/zstd", ".bz2": "application/x-bzip2", ".tar": "application/x-tar",
	".zip": "application/zip", ".7z": "application/x-7z-compressed", ".rar": "application/vnd.rar",
	".deb": "application/vnd.debian.binary-package", ".rpm": "application/x-rpm", ".svg": "image/svg+xml",
	".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".gif": "image/gif", ".webp": "image/webp",
	".bmp": "image/bmp", ".ico": "image/vnd.microsoft.icon", ".mp4": "video/mp4", ".mkv": "video/x-matroska",
	".webm": "video/webm", ".mp3": "audio/mpeg", ".flac": "audio/flac", ".ogg": "audio/ogg", ".wav": "audio/x-wav",
	".odt": "application/vnd.oasis.opendocument.text", ".ods": "application/vnd.oasis.opendocument.spreadsheet",
	".odp": "application/vnd.oasis.opendocument.presentation", ".docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
	".xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", ".csv": "text/csv", ".txt": "text/plain",
	".pem": "application/x-x509-ca-cert", ".crt": "application/x-x509-ca-cert", ".key": "application/pgp-keys",
	".service": "text/x-systemd-unit", ".desktop": "application/x-desktop", ".sql": "application/sql",
}

// Tipo dà il tipo MIME (dall'estensione) e il nome dell'icona freedesktop.
func Tipo(nome string, dir, eseguibile bool, m fs.FileMode) (string, string) {
	if dir {
		return "inode/directory", "folder"
	}
	if m&fs.ModeNamedPipe != 0 {
		return "inode/fifo", "text-x-generic"
	}
	if m&fs.ModeSocket != 0 {
		return "inode/socket", "text-x-generic"
	}
	if m&fs.ModeDevice != 0 {
		return "inode/blockdevice", "drive-harddisk"
	}
	ext := strings.ToLower(path.Ext(nome))
	if strings.HasSuffix(strings.ToLower(nome), ".tar.gz") {
		ext = ".tgz"
	}
	t := tipiNoti[ext]
	if t == "" && ext != "" {
		t = mime.TypeByExtension(ext)
		if i := strings.IndexByte(t, ';'); i > 0 {
			t = t[:i]
		}
	}
	if t == "" {
		if eseguibile {
			return "application/x-executable", "application-x-executable"
		}
		return "application/octet-stream", "text-x-generic"
	}
	return t, Icona(t)
}

// Icona: nome freedesktop per un tipo MIME (application/pdf → application-pdf).
func Icona(t string) string {
	switch {
	case strings.HasPrefix(t, "image/"):
		return strings.ReplaceAll(t, "/", "-")
	case strings.HasPrefix(t, "text/"):
		return strings.ReplaceAll(t, "/", "-")
	}
	return strings.ReplaceAll(t, "/", "-")
}

// IconaGenerica: il ripiego per la famiglia del tipo.
func IconaGenerica(t string) string {
	switch {
	case strings.HasPrefix(t, "image/"):
		return "image-x-generic"
	case strings.HasPrefix(t, "video/"):
		return "video-x-generic"
	case strings.HasPrefix(t, "audio/"):
		return "audio-x-generic"
	case strings.HasPrefix(t, "text/"), strings.Contains(t, "json"), strings.Contains(t, "yaml"), strings.Contains(t, "xml"), strings.Contains(t, "toml"):
		return "text-x-generic"
	case strings.Contains(t, "zip"), strings.Contains(t, "tar"), strings.Contains(t, "compressed"), strings.Contains(t, "rar"), strings.Contains(t, "7z"), strings.Contains(t, "xz"), strings.Contains(t, "bzip"):
		return "package-x-generic"
	case strings.Contains(t, "executable"), strings.Contains(t, "shellscript"):
		return "application-x-executable"
	}
	return "text-x-generic"
}

// Elenco legge una cartella: cartelle prima, poi i file, per nome.
func Elenco(f FS, dir string, nascosti bool) ([]Voce, error) {
	info, err := f.ReadDir(dir)
	if err != nil {
		return nil, err
	}
	out := make([]Voce, 0, len(info))
	for _, i := range info {
		if !nascosti && strings.HasPrefix(i.Name(), ".") {
			continue
		}
		out = append(out, Descrivi(f, dir, i))
	}
	sort.SliceStable(out, func(a, b int) bool {
		if out[a].Dir != out[b].Dir {
			return out[a].Dir
		}
		return strings.ToLower(out[a].Nome) < strings.ToLower(out[b].Nome)
	})
	return out, nil
}
