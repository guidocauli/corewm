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
	"golang.org/x/sys/unix"
)

// Voce è un file o una cartella in un elenco.
type Entry struct {
	Name        string `json:"name"`
	Path        string `json:"path"`
	Kind        string `json:"type"` // dir, file, link, altro
	Dir         bool   `json:"dir"`  // anche un link a una cartella
	Size        int64  `json:"size"`
	Changed     int64  `json:"changed"`     // secondi Unix
	Created     int64  `json:"created"`     // creazione (statx), 0 se ignota
	Perms       string `json:"permissions"` // drwxr-xr-x
	Mode        string `json:"mode"`        // 755
	Owner       string `json:"owner"`
	Group       string `json:"group"`
	Destination string `json:"destination,omitempty"`
	Broken      bool   `json:"broken,omitempty"`
	Mime        string `json:"mime"`
	Icon        string `json:"icon"`
	Hidden      bool   `json:"hidden"`
	Executable  bool   `json:"executable"`
}

var userNames sync.Map

func userName(uid uint32, group bool) string {
	key := strconv.Itoa(int(uid))
	if group {
		key = "g" + key
	}
	if v, ok := userNames.Load(key); ok {
		return v.(string)
	}
	name := strconv.Itoa(int(uid))
	if group {
		if g, err := user.LookupGroupId(name); err == nil {
			name = g.Name
		}
	} else if u, err := user.LookupId(name); err == nil {
		name = u.Username
	}
	userNames.Store(key, name)
	return name
}

// proprietari: nomi per i file locali, numeri per quelli remoti (gli id
// dell'host non sono quelli di questa macchina).
func owners(i fs.FileInfo) (string, string) {
	switch s := i.Sys().(type) {
	case *syscall.Stat_t:
		return userName(s.Uid, false), userName(s.Gid, true)
	case *sftp.FileStat:
		return strconv.Itoa(int(s.UID)), strconv.Itoa(int(s.GID))
	}
	return "", ""
}

// birth: data di creazione dei file locali (statx, se il file system la
// registra); per SFTP e i file system che non la hanno resta 0.
func birth(i fs.FileInfo, p string) int64 {
	if _, ok := i.Sys().(*syscall.Stat_t); !ok {
		return 0
	}
	var st unix.Statx_t
	if unix.Statx(unix.AT_FDCWD, p, unix.AT_SYMLINK_NOFOLLOW|unix.AT_STATX_DONT_SYNC, unix.STATX_BTIME, &st) != nil {
		return 0
	}
	if st.Mask&unix.STATX_BTIME == 0 {
		return 0
	}
	return st.Btime.Sec
}

// Descrivi fa la voce di un file; per i link guarda anche la destinazione.
func Describe(f FS, dir string, i fs.FileInfo) Entry {
	p := path.Join(dir, i.Name())
	v := Entry{
		Name:    i.Name(),
		Path:    p,
		Size:    i.Size(),
		Changed: i.ModTime().Unix(),
		Perms:   i.Mode().String(),
		Mode:    strconv.FormatUint(uint64(i.Mode().Perm()), 8),
		Hidden:  strings.HasPrefix(i.Name(), "."),
	}
	v.Owner, v.Group = owners(i)
	v.Created = birth(i, p)
	m := i.Mode()
	switch {
	case m&fs.ModeSymlink != 0:
		v.Kind = "link"
		v.Destination, _ = f.Readlink(p)
		if t, err := f.Stat(p); err == nil {
			v.Dir = t.IsDir()
			if !v.Dir {
				v.Size = t.Size()
			}
		} else {
			v.Broken = true
		}
	case m.IsDir():
		v.Kind, v.Dir = "dir", true
	case m.IsRegular():
		v.Kind = "file"
	default:
		v.Kind = "other"
	}
	v.Executable = !v.Dir && m.Perm()&0o111 != 0
	v.Mime, v.Icon = Kind(v.Name, v.Dir, v.Executable, m)
	return v
}

// estensioni comuni che mime.TypeByExtension spesso non conosce
var knownKinds = map[string]string{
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
func Kind(name string, dir, executable bool, m fs.FileMode) (string, string) {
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
	ext := strings.ToLower(path.Ext(name))
	if strings.HasSuffix(strings.ToLower(name), ".tar.gz") {
		ext = ".tgz"
	}
	t := knownKinds[ext]
	if t == "" && ext != "" {
		t = mime.TypeByExtension(ext)
		if i := strings.IndexByte(t, ';'); i > 0 {
			t = t[:i]
		}
	}
	if t == "" {
		if executable {
			return "application/x-executable", "application-x-executable"
		}
		return "application/octet-stream", "text-x-generic"
	}
	return t, Icon(t)
}

// Icona: nome freedesktop per un tipo MIME (application/pdf → application-pdf).
func Icon(t string) string {
	switch {
	case strings.HasPrefix(t, "image/"):
		return strings.ReplaceAll(t, "/", "-")
	case strings.HasPrefix(t, "text/"):
		return strings.ReplaceAll(t, "/", "-")
	}
	return strings.ReplaceAll(t, "/", "-")
}

// IconaGenerica: il ripiego per la famiglia del tipo.
func GenericIcon(t string) string {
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
func List(f FS, dir string, hidden bool) ([]Entry, error) {
	info, err := f.ReadDir(dir)
	if err != nil {
		return nil, err
	}
	out := make([]Entry, 0, len(info))
	for _, i := range info {
		if !hidden && strings.HasPrefix(i.Name(), ".") {
			continue
		}
		out = append(out, Describe(f, dir, i))
	}
	sort.SliceStable(out, func(a, b int) bool {
		if out[a].Dir != out[b].Dir {
			return out[a].Dir
		}
		return strings.ToLower(out[a].Name) < strings.ToLower(out[b].Name)
	})
	return out, nil
}
