// statx.go — Core:File, Guido Cauli <guido.cauli@gmail.com>
//
// Data di creazione con la chiamata statx (Linux ≥ 4.11), senza dipendenze
// esterne: il numero della chiamata dipende dall'architettura (statx_*.go).

//go:build linux && (amd64 || arm64 || riscv64 || loong64 || 386)

package fm

import (
	"encoding/binary"
	"syscall"
	"unsafe"
)

const (
	atSymlinkNoFollow = 0x100
	atStatxDontSync   = 0x4000
	statxBtime        = 0x800
	atFdCwd           = -100
)

// statxBirth: secondi Unix della creazione, 0 se il file system non la dà.
func statxBirth(p string) int64 {
	b, err := syscall.BytePtrFromString(p)
	if err != nil {
		return 0
	}
	var buf [256]byte // struct statx
	fd := atFdCwd
	_, _, e := syscall.Syscall6(sysStatx, uintptr(fd), uintptr(unsafe.Pointer(b)),
		atSymlinkNoFollow|atStatxDontSync, statxBtime, uintptr(unsafe.Pointer(&buf[0])), 0)
	if e != 0 {
		return 0
	}
	// stx_mask a 0, stx_btime.tv_sec a 80
	if binary.LittleEndian.Uint32(buf[0:4])&statxBtime == 0 {
		return 0
	}
	return int64(binary.LittleEndian.Uint64(buf[80:88]))
}
