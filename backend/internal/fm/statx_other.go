//go:build !(linux && (amd64 || arm64 || riscv64 || loong64 || 386))

package fm

// statxBirth: senza statx la data di creazione non si conosce.
func statxBirth(string) int64 { return 0 }
