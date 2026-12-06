// cores.go — Monarch, Guido Cauli <guido.cauli@gmail.com>
//
// Nomi dei core per i sensori di coretemp. Il driver chiama i core con il
// loro core_id, che segue la topologia della CPU e non la numerazione che
// si vede altrove: su una CPU ibrida Intel i P-core sono "Core 0, 4, 8…" e
// gli E-core "Core 32, 33…". Qui i core diventano "P-core 0 · CPU 0-1",
// "E-core 0 · CPU 16": numerati di seguito per tipo, con le CPU logiche
// (quelle di top, htop e della pagina Sistema) che girano su ciascuno.

package monarch

import (
	"fmt"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
)

// coreInfo: un core fisico di un package.
type coreInfo struct {
	cpus []int  // CPU logiche, in ordine
	tipo string // "P", "E" o "" (CPU non ibrida)
	n    int    // numero di seguito tra i core dello stesso tipo
}

// topologia: package → core_id → core.
func (r *Reader) topologia() map[int]map[int]*coreInfo {
	out := map[int]map[int]*coreInfo{}
	dirs, _ := filepath.Glob(r.path("sys/devices/system/cpu/cpu[0-9]*"))
	atom := insiemeCPU(readFile(r.path("sys/devices/cpu_atom/cpus")))
	ibrida := len(atom) > 0
	for _, d := range dirs {
		cpu, err := strconv.Atoi(strings.TrimPrefix(filepath.Base(d), "cpu"))
		if err != nil {
			continue
		}
		pk := readFile(filepath.Join(d, "topology/physical_package_id"))
		id := readFile(filepath.Join(d, "topology/core_id"))
		if id == "" {
			continue // CPU spenta (offline): niente topologia
		}
		p, _ := strconv.Atoi(pk)
		c, _ := strconv.Atoi(id)
		if out[p] == nil {
			out[p] = map[int]*coreInfo{}
		}
		ci := out[p][c]
		if ci == nil {
			ci = &coreInfo{}
			if ibrida {
				ci.tipo = "P"
				if atom[cpu] {
					ci.tipo = "E"
				}
			}
			out[p][c] = ci
		}
		ci.cpus = append(ci.cpus, cpu)
	}
	// numeri di seguito per tipo, nell'ordine delle CPU logiche
	for _, core := range out {
		l := make([]*coreInfo, 0, len(core))
		for _, ci := range core {
			sort.Ints(ci.cpus)
			l = append(l, ci)
		}
		sort.Slice(l, func(i, j int) bool { return l[i].cpus[0] < l[j].cpus[0] })
		conta := map[string]int{}
		for _, ci := range l {
			ci.n = conta[ci.tipo]
			conta[ci.tipo]++
		}
	}
	return out
}

// insiemeCPU legge un elenco di CPU nel formato del kernel ("0-15,32").
func insiemeCPU(s string) map[int]bool {
	out := map[int]bool{}
	for _, parte := range strings.Split(strings.TrimSpace(s), ",") {
		a, b, intervallo := strings.Cut(parte, "-")
		x, err := strconv.Atoi(a)
		if err != nil {
			continue
		}
		y := x
		if intervallo {
			if y, err = strconv.Atoi(b); err != nil {
				continue
			}
		}
		for i := x; i <= y && i-x < 4096; i++ {
			out[i] = true
		}
	}
	return out
}

// elencoCPU scrive le CPU in forma compatta: [0 1 2 5] → "0-2,5".
func elencoCPU(cpus []int) string {
	var parti []string
	for i := 0; i < len(cpus); {
		j := i
		for j+1 < len(cpus) && cpus[j+1] == cpus[j]+1 {
			j++
		}
		if j > i {
			parti = append(parti, fmt.Sprintf("%d-%d", cpus[i], cpus[j]))
		} else {
			parti = append(parti, strconv.Itoa(cpus[i]))
		}
		i = j + 1
	}
	return strings.Join(parti, ",")
}

var etichettaCore = regexp.MustCompile(`^Core (\d+)$`)

// nomeCore: il nome di un sensore "Core N" di coretemp del package pk, e la
// chiave per ordinarlo (P-core prima degli E-core, poi per numero); ok falso
// se la topologia non conosce quel core.
func nomeCore(topo map[int]map[int]*coreInfo, pk int, label string) (nome string, ordine int, ok bool) {
	m := etichettaCore.FindStringSubmatch(label)
	if m == nil {
		return "", 0, false
	}
	id, _ := strconv.Atoi(m[1])
	ci := topo[pk][id]
	if ci == nil || len(ci.cpus) == 0 {
		return "", 0, false
	}
	prefisso := "Core"
	ordine = 1000 + ci.n
	switch ci.tipo {
	case "P":
		prefisso = "P-core"
	case "E":
		prefisso = "E-core"
		ordine = 2000 + ci.n
	}
	cpu := "CPU " + elencoCPU(ci.cpus)
	return fmt.Sprintf("%s %d · %s", prefisso, ci.n, cpu), ordine, true
}

// packageCoretemp: il package di un hwmon di coretemp (device → coretemp.N).
func packageCoretemp(dirHwmon string) int {
	dev, err := filepath.EvalSymlinks(filepath.Join(dirHwmon, "device"))
	if err != nil {
		return 0
	}
	n, _ := strconv.Atoi(strings.TrimPrefix(filepath.Base(dev), "coretemp."))
	return n
}

// numeroFinale: il numero in fondo a un nome ("temp12" → 12), per ordinare
// temp2 prima di temp10.
func numeroFinale(s string) int {
	i := len(s)
	for i > 0 && s[i-1] >= '0' && s[i-1] <= '9' {
		i--
	}
	n, _ := strconv.Atoi(s[i:])
	return n
}
