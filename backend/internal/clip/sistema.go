package clip

import (
	"os"

	"golang.org/x/sys/unix"
)

func terminaleVero(f *os.File) bool {
	_, err := unix.IoctlGetTermios(int(f.Fd()), unix.TCGETS)
	return err == nil
}

// dup2 non c'è su arm64: dup3
func duplica(da, a int) error { return unix.Dup3(da, a, 0) }
