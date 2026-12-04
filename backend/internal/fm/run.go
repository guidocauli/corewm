// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
package fm

import (
	"bufio"
	"os"
	"strings"

	"corewm/internal/i18n"
)

// RunArgs è la riga di comando per eseguire un file locale: un eseguibile
// si avvia da sé (il kernel segue il suo #!); uno script .sh non eseguibile
// passa dall'interprete del suo #!, o da sh.
func RunArgs(p string) ([]string, error) {
	st, err := os.Stat(p)
	if err != nil {
		return nil, err
	}
	if !st.Mode().IsRegular() {
		return nil, i18n.Errorf("not a regular file: %s", p)
	}
	if st.Mode().Perm()&0o111 != 0 {
		return []string{p}, nil
	}
	if !strings.HasSuffix(strings.ToLower(p), ".sh") {
		return nil, i18n.Errorf("the file is not executable: %s", p)
	}
	f, err := os.Open(p)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	riga, _ := bufio.NewReader(f).ReadString('\n')
	riga = strings.TrimSpace(riga)
	if strings.HasPrefix(riga, "#!") {
		// "#!/usr/bin/env bash", "#!/bin/bash -e": interprete e un argomento
		c := strings.Fields(strings.TrimPrefix(riga, "#!"))
		if len(c) > 0 {
			return append(c, p), nil
		}
	}
	return []string{"sh", p}, nil
}
