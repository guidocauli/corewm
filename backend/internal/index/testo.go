// testo.go — Core:Index — Guido Cauli <guido.cauli@gmail.com>
//
// Parole di un testo: divisione, forma normalizzata (minuscole, senza
// accenti, come il tokenizzatore unicode61 di FTS5), parole vuote per
// lingua, riconoscimento della lingua e chiave per unire singolare e plurale.

package index

import (
	"strings"
	"unicode"
	"unicode/utf8"
)

// lettere accentate latine → base (come remove_diacritics di FTS5 per i
// casi comuni)
var basi = func() map[rune]rune {
	m := map[rune]rune{}
	for base, l := range map[rune]string{
		'a': "àáâãäåāăą", 'c': "çćĉċč", 'd': "ďđ", 'e': "èéêëēĕėęě", 'g': "ĝğġģ", 'h': "ĥħ",
		'i': "ìíîïĩīĭįı", 'j': "ĵ", 'k': "ķ", 'l': "ĺļľŀł", 'n': "ñńņňŉ", 'o': "òóôõöøōŏő",
		'r': "ŕŗř", 's': "śŝşšș", 't': "ţťŧț", 'u': "ùúûüũūŭůűų", 'w': "ŵ", 'y': "ýÿŷ", 'z': "źżž",
	} {
		for _, r := range l {
			m[r] = base
		}
	}
	return m
}()

// senzaAccenti: minuscole e senza segni diacritici ("Città" → "citta").
func senzaAccenti(s string) string {
	ascii := true
	for i := 0; i < len(s); i++ {
		if c := s[i]; c >= 0x80 || (c >= 'A' && c <= 'Z') {
			ascii = false
			break
		}
	}
	if ascii {
		return s // già minuscola e senza accenti: niente copie
	}
	s = strings.ToLower(s)
	var b strings.Builder
	b.Grow(len(s))
	for _, r := range s {
		if unicode.Is(unicode.Mn, r) {
			continue
		}
		if x, ok := basi[r]; ok {
			r = x
		}
		b.WriteRune(r)
	}
	return b.String()
}

// Parola di un testo, con la forma originale (per mostrarla) e la
// normalizzata (per contare e cercare).
type parola struct {
	forma string // minuscola, con gli accenti
	norm  string // minuscola, senza accenti
	rompe bool   // prima c'era punteggiatura (le frasi chiave non la attraversano)
}

// punteggiatura che separa le frasi chiave
func separa(r rune) bool {
	return strings.ContainsRune(".,;:!?()[]{}\"\n\r\t«»“”„|/\\<>=+*#•·–—_", r)
}

// dividi: le parole di un testo (lettere e cifre; apostrofi e trattini
// dividono). Limite: le prime max parole.
func dividi(t string, max int) []parola {
	var out []parola
	inizio := -1
	rotto := false
	chiudi := func(fine int) {
		if inizio < 0 {
			return
		}
		f := t[inizio:fine]
		inizio = -1
		if n := utf8.RuneCountInString(f); n < 2 || n > 32 {
			rotto = true // una parola saltata interrompe la frase
			return
		}
		f = strings.ToLower(f)
		out = append(out, parola{forma: f, norm: senzaAccenti(f), rompe: rotto})
		rotto = false
	}
	for i, r := range t {
		if r < 0x80 {
			if (r >= 'a' && r <= 'z') || (r >= 'A' && r <= 'Z') || (r >= '0' && r <= '9') {
				if inizio < 0 {
					inizio = i
				}
				continue
			}
		} else if unicode.IsLetter(r) || unicode.IsDigit(r) || unicode.Is(unicode.Mn, r) {
			if inizio < 0 {
				inizio = i
			}
			continue
		}
		chiudi(i)
		if separa(r) {
			rotto = true
		}
		if max > 0 && len(out) >= max {
			return out
		}
	}
	chiudi(len(t))
	return out
}

// utile: una parola che può diventare un tag (non numeri, non codici
// esadecimali, almeno 3 lettere, non una parola vuota).
func utile(p parola, vuote map[string]bool) bool {
	if utf8.RuneCountInString(p.norm) < 3 || vuote[p.norm] {
		return false
	}
	lettere, cifre := 0, 0
	for _, r := range p.norm {
		if unicode.IsDigit(r) {
			cifre++
		} else {
			lettere++
		}
	}
	if lettere < 3 || cifre > lettere {
		return false
	}
	// identificativi tipo a3f9c2e1 (hash, uuid)
	if cifre > 0 && len(p.norm) >= 8 && strings.Trim(p.norm, "0123456789abcdef") == "" {
		return false
	}
	return true
}

// chiave: la parola senza la desinenza, per unire singolare e plurale
// (fattura/fatture, document/documents). Volutamente prudente.
func chiave(norm, lingua string) string {
	n := len(norm)
	switch lingua {
	case "it", "es":
		if n >= 5 && strings.ContainsRune("aeio", rune(norm[n-1])) {
			return norm[:n-1]
		}
	case "en", "fr", "de":
		if n >= 5 && norm[n-1] == 's' && norm[n-2] != 's' {
			return norm[:n-1]
		}
	}
	return norm
}

// riconosciLingua: la lingua con più parole vuote nel testo ("" se poche).
func riconosciLingua(p []parola) string {
	conto := map[string]int{}
	for i, w := range p {
		if i > 3000 {
			break
		}
		for l, m := range paroleVuote {
			if m[w.norm] {
				conto[l]++
			}
		}
	}
	meglio, n := "", 0
	for l, c := range conto {
		if c > n {
			meglio, n = l, c
		}
	}
	if n < 3 {
		return ""
	}
	return meglio
}

// vuotePer: le parole vuote della lingua, più quelle comuni a tutte
// (inglese tecnico e parole chiave dei linguaggi di programmazione).
func vuotePer(lingua string) map[string]bool {
	m := map[string]bool{}
	for w := range paroleVuote[lingua] {
		m[w] = true
	}
	for w := range paroleVuote["en"] {
		m[w] = true
	}
	for _, w := range strings.Fields(sempreVuote) {
		m[w] = true
	}
	return m
}

func insieme(s string) map[string]bool {
	m := map[string]bool{}
	for _, w := range strings.Fields(s) {
		m[senzaAccenti(w)] = true
	}
	return m
}

var paroleVuote = map[string]map[string]bool{
	"it": insieme(`a ad al allo ai agli all alla alle alcuni alcune altro altra altri altre anche ancora avere aveva avevano
		ha hanno ho abbiamo avete c che chi ci cio come con contro cosa cui da dal dallo dai dagli dall dalla dalle dei degli
		del dell della delle dello di dove dunque e ed era erano essere essi esso fa fare fino fra gli i il in infatti inoltre
		io la le lei li lo loro lui ma mai me mentre mi mio mia miei mie molto molti molte ne nei negli nel nell nella nelle
		nello noi non nostro nostra nostri nostre o ogni oppure ora per perche pero piu poco poi possono puo qua qual quale
		quali qualche quando quanto quasi quella quelle quelli quello questa queste questi questo qui se sé sempre senza si
		sia siamo siano sono sopra sotto stato stata stati state su sua sue sui sul sull sulla sulle sullo suo suoi tale
		tali tanto te ti tra tu tua tue tuo tuoi tutti tutto tutta tutte un una uno vi voi gia cosi essere viene vengono
		deve devono dove nostro sara saranno stesso stessa ecc pag tramite ovvero quindi oltre circa
		solo prima dopo poi fatto fatta invece dentro fuori`),
	"en": insieme(`a about above after again against all also am an and any are aren as at be because been before being
		below between both but by can cannot could did do does doing don down during each few for from further had has
		have having he her here hers herself him himself his how however i if in into is isn it its itself just let me
		more most must my myself no nor not now of off on once only or other ought our ours ourselves out over own same
		she should so some such than that the their theirs them themselves then there these they this those through to
		too under until up upon us very was we were what when where which while who whom why will with within without
		would yet you your yours yourself yourselves may might shall also etc via per one two three new use used using`),
	"fr": insieme(`au aux avec ce ces cet cette dans de des du elle elles en est et etait il ils je la le les leur leurs lui
		mais me meme mes moi mon ne nos notre nous on ou par pas pour qu que qui sa se ses son sont sur ta te tes toi ton tu
		un une vos votre vous ete etre avoir fait plus comme tout tous toutes aussi`),
	"de": insieme(`aber als am an auch auf aus bei bin bis bist da damit dann das dass dem den der des die dies diese dieser
		doch dort du durch ein eine einem einen einer eines er es fur hat hatte ich ihr im in ist ja kann kein mit nach
		nicht noch nur ob oder sein sich sie sind so uber um und uns unter vom von vor war wie wir wird zu zum zur werden`),
	"es": insieme(`al algo como con de del donde el ella ellas ellos en era es esa ese eso esta este esto estos fue ha hay la
		las le les lo los mas me mi muy no nos o otra otro para pero por que se ser si sin sobre su sus tambien tiene un
		una uno y ya`),
}

// parole che non sono mai tag: tecniche, di formato, chiavi dei linguaggi
const sempreVuote = `http https www com org net html htm xml pdf doc docx odt png jpg jpeg gif svg txt md
	func function return def class import from package var let const int string bool true false null nil none self
	this new public private protected static void else elif endif then begin end fi done case break continue default
	struct interface type types err error println printf print include define ifdef ifndef echo local export
	todo fixme xxx nolint`
