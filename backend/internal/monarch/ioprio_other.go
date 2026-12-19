//go:build !amd64 && !arm64

// Monarch — Guido Cauli <guido.cauli@gmail.com>
package monarch

// altre architetture: la priorità di I/O resta quella di serie
const sysIoprioSet = ^uintptr(0)
