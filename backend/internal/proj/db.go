// Package proj — Core:Project, progetti e attività di Core:WM
// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Un archivio SQLite locale (un file, niente servizi): progetti, attività
// e sotto-attività in albero (work breakdown), dipendenze, ore inserite a
// mano, registro delle modifiche. Ogni elemento ha un ID univoco (UUID) e
// la data dell'ultima modifica: in futuro due copie si potranno unire.
// Il file non va in una cartella sincronizzata (OneDrive, gDrive…): un
// client di sincronia su un SQLite aperto lo può rovinare.
package proj

import (
	"database/sql"
	"os"
	"path/filepath"
	"sync"
	"time"

	_ "modernc.org/sqlite"

	"corewm/internal/desktop"
)

// Archivio: il database aperto
type Archivio struct {
	DB   *sql.DB
	File string
	mu   sync.Mutex // una scrittura alla volta (SQLite)
	// ora: per i test (oggi, scadenze, ricorrenze)
	Ora func() time.Time
}

// FileDefault: ~/.local/share/corewm/project/progetti.db (COREWM_PROJ_DB per le prove)
func FileDefault() string {
	if p := os.Getenv("COREWM_PROJ_DB"); p != "" {
		return p
	}
	return filepath.Join(desktop.DataHome(), "corewm", "project", "progetti.db")
}

const versioneSchema = 1

const schema = `
CREATE TABLE IF NOT EXISTS projects (
	id TEXT PRIMARY KEY,
	name TEXT NOT NULL,
	description TEXT NOT NULL DEFAULT '',
	status TEXT NOT NULL DEFAULT 'active',
	color TEXT NOT NULL DEFAULT '',
	start TEXT NOT NULL DEFAULT '',
	due TEXT NOT NULL DEFAULT '',
	pos REAL NOT NULL DEFAULT 0,
	extra TEXT NOT NULL DEFAULT '{}',
	created TEXT NOT NULL,
	updated TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS tasks (
	id TEXT PRIMARY KEY,
	project_id TEXT NOT NULL DEFAULT '',
	parent_id TEXT NOT NULL DEFAULT '',
	pos REAL NOT NULL DEFAULT 0,
	title TEXT NOT NULL,
	notes TEXT NOT NULL DEFAULT '',
	status TEXT NOT NULL DEFAULT 'todo',
	priority INTEGER NOT NULL DEFAULT 0,
	start TEXT NOT NULL DEFAULT '',
	due TEXT NOT NULL DEFAULT '',
	estimate REAL NOT NULL DEFAULT 0,
	progress INTEGER NOT NULL DEFAULT 0,
	repeat TEXT NOT NULL DEFAULT '',
	tags TEXT NOT NULL DEFAULT '[]',
	extra TEXT NOT NULL DEFAULT '{}',
	done_at TEXT NOT NULL DEFAULT '',
	created TEXT NOT NULL,
	updated TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS tasks_project ON tasks(project_id, parent_id, pos);
CREATE INDEX IF NOT EXISTS tasks_due ON tasks(due);
CREATE TABLE IF NOT EXISTS deps (
	task_id TEXT NOT NULL,
	depends_on TEXT NOT NULL,
	kind TEXT NOT NULL DEFAULT 'FS',
	lag INTEGER NOT NULL DEFAULT 0,
	updated TEXT NOT NULL,
	PRIMARY KEY (task_id, depends_on)
);
CREATE TABLE IF NOT EXISTS time_entries (
	id TEXT PRIMARY KEY,
	task_id TEXT NOT NULL,
	day TEXT NOT NULL,
	hours REAL NOT NULL,
	note TEXT NOT NULL DEFAULT '',
	created TEXT NOT NULL,
	updated TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS time_task ON time_entries(task_id, day);
CREATE TABLE IF NOT EXISTS changes (
	seq INTEGER PRIMARY KEY AUTOINCREMENT,
	at TEXT NOT NULL,
	entity TEXT NOT NULL,
	entity_id TEXT NOT NULL,
	action TEXT NOT NULL,
	data TEXT NOT NULL DEFAULT ''
);
`

// Apri: crea il file e lo schema se mancano
func Apri(file string) (*Archivio, error) {
	if file == "" {
		file = FileDefault()
	}
	if err := os.MkdirAll(filepath.Dir(file), 0o700); err != nil {
		return nil, err
	}
	db, err := sql.Open("sqlite", "file:"+file+"?_pragma=busy_timeout(10000)&_pragma=journal_mode(WAL)&_pragma=foreign_keys(0)")
	if err != nil {
		return nil, err
	}
	db.SetMaxOpenConns(1)
	if _, err := db.Exec(schema); err != nil {
		db.Close()
		return nil, err
	}
	var v int
	db.QueryRow("PRAGMA user_version").Scan(&v)
	if v < versioneSchema {
		if _, err := db.Exec("PRAGMA user_version = 1"); err != nil {
			db.Close()
			return nil, err
		}
	}
	os.Chmod(file, 0o600)
	return &Archivio{DB: db, File: file, Ora: time.Now}, nil
}

func (a *Archivio) Chiudi() error { return a.DB.Close() }

// adesso: data e ora in UTC, testo RFC 3339 (si confronta come stringa)
func (a *Archivio) adesso() string { return a.Ora().UTC().Format(time.RFC3339Nano) }

// oggi: la data locale AAAA-MM-GG
func (a *Archivio) oggi() string { return a.Ora().Format("2006-01-02") }
