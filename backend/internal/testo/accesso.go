// Core:Edit — Guido Cauli <guido.cauli@gmail.com>

package testo

import (
	"os"
	"syscall"
)

// accesso: si può scrivere? (access(2) con W_OK)
func accesso(p string) error { return syscall.Access(p, 2) }

// umask del processo (la si legge rimettendola subito com'era)
func umask() os.FileMode {
	m := syscall.Umask(0)
	syscall.Umask(m)
	return os.FileMode(m)
}
