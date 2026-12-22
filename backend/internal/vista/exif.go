// Core:view — Guido Cauli <guido.cauli@gmail.com>
//
// I dati EXIF delle foto per l'ispettore: con exiftool se c'è (tutti i
// formati), altrimenti letti qui dai JPEG e dai TIFF (anche molti RAW, che
// sono TIFF): fotocamera, obiettivo, scatto, data, posizione GPS.

package vista

import (
	"bytes"
	"context"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"io"
	"math"
	"os"
	"strings"
	"time"
)

// Dato: una voce dell'ispettore.
type Dato struct {
	K string `json:"k"`
	V string `json:"v"`
}

// Exif: le voci e, se c'è, la posizione.
type Exif struct {
	Voci []Dato  `json:"items"`
	Lat  float64 `json:"lat,omitempty"`
	Lon  float64 `json:"lon,omitempty"`
	GPS  bool    `json:"gps"`
}

// le voci che interessano, nell'ordine in cui si mostrano
var vociExif = []string{"Make", "Model", "LensModel", "DateTimeOriginal", "ExposureTime", "FNumber", "ISO",
	"FocalLength", "FocalLengthIn35mmFormat", "Flash", "WhiteBalance", "ExposureProgram", "ExposureCompensation",
	"Orientation", "Software", "Artist", "Copyright", "ImageDescription", "ColorSpace", "GPSAltitude"}

// LeggiExif: i dati di un'immagine (vuoti se non ce ne sono).
func LeggiExif(file string) (Exif, error) {
	if presente("exiftool") {
		ctx, stop := context.WithTimeout(context.Background(), 20*time.Second)
		defer stop()
		out, err := esegui(ctx, "exiftool", "-j", "-c", "%.6f", "-api", "LargeFileSupport=1", file)
		if err == nil {
			var v []map[string]any
			if json.Unmarshal(out, &v) == nil && len(v) == 1 {
				return daExiftool(v[0]), nil
			}
		}
	}
	f, err := os.Open(file)
	if err != nil {
		return Exif{}, err
	}
	defer f.Close()
	b, err := io.ReadAll(io.LimitReader(f, 512<<10))
	if err != nil {
		return Exif{}, err
	}
	return daByte(b), nil
}

func daExiftool(m map[string]any) Exif {
	e := Exif{Voci: []Dato{}}
	for _, k := range vociExif {
		if v, ok := m[k]; ok {
			e.Voci = append(e.Voci, Dato{k, fmt.Sprint(v)})
		}
	}
	lat, ok1 := gradi(m["GPSLatitude"])
	lon, ok2 := gradi(m["GPSLongitude"])
	if ok1 && ok2 {
		e.Lat, e.Lon, e.GPS = lat, lon, true
	}
	return e
}

// "41.123456 N" (exiftool -c %.6f) o un numero
func gradi(v any) (float64, bool) {
	switch x := v.(type) {
	case float64:
		return x, true
	case string:
		var n float64
		var c string
		if k, _ := fmt.Sscanf(x, "%f %s", &n, &c); k >= 1 {
			if c == "S" || c == "W" {
				n = -n
			}
			return n, true
		}
	}
	return 0, false
}

// --- lettura propria (JPEG e TIFF) ---------------------------------------------

func daByte(b []byte) Exif {
	e := Exif{Voci: []Dato{}}
	tiff := []byte(nil)
	switch {
	case len(b) > 4 && b[0] == 0xFF && b[1] == 0xD8:
		// segmenti JPEG fino all'APP1 «Exif»
		for i := 2; i+4 < len(b); {
			if b[i] != 0xFF {
				break
			}
			m := b[i+1]
			n := int(binary.BigEndian.Uint16(b[i+2:]))
			if m == 0xE1 && i+4+n <= len(b) && bytes.HasPrefix(b[i+4:], []byte("Exif\x00\x00")) {
				tiff = b[i+10 : i+2+n]
				break
			}
			if m == 0xDA {
				break
			}
			i += 2 + n
		}
	case len(b) > 8 && (bytes.HasPrefix(b, []byte("II*\x00")) || bytes.HasPrefix(b, []byte("MM\x00*"))):
		tiff = b
	}
	if tiff == nil {
		return e
	}
	t := leggiTiff(tiff)
	for _, k := range vociExif {
		if v, ok := t[k]; ok && v != "" {
			e.Voci = append(e.Voci, Dato{k, v})
		}
	}
	if lat, ok := t["_lat"]; ok {
		if lon, ok := t["_lon"]; ok {
			fmt.Sscan(lat, &e.Lat)
			fmt.Sscan(lon, &e.Lon)
			e.GPS = true
		}
	}
	return e
}

var nomiTag = map[uint16]string{
	0x010F: "Make", 0x0110: "Model", 0x0112: "Orientation", 0x0131: "Software", 0x013B: "Artist", 0x8298: "Copyright",
	0x010E: "ImageDescription", 0x829A: "ExposureTime", 0x829D: "FNumber", 0x8827: "ISO", 0x9003: "DateTimeOriginal",
	0x920A: "FocalLength", 0xA405: "FocalLengthIn35mmFormat", 0x9209: "Flash", 0xA403: "WhiteBalance",
	0x8822: "ExposureProgram", 0x9204: "ExposureCompensation", 0xA001: "ColorSpace", 0xA434: "LensModel",
}

func leggiTiff(b []byte) map[string]string {
	out := map[string]string{}
	if len(b) < 8 {
		return out
	}
	var o binary.ByteOrder = binary.LittleEndian
	if b[0] == 'M' {
		o = binary.BigEndian
	}
	u16 := func(i int) uint16 {
		if i+2 > len(b) || i < 0 {
			return 0
		}
		return o.Uint16(b[i:])
	}
	u32 := func(i int) uint32 {
		if i+4 > len(b) || i < 0 {
			return 0
		}
		return o.Uint32(b[i:])
	}
	misure := map[uint16]int{1: 1, 2: 1, 3: 2, 4: 4, 5: 8, 7: 1, 9: 4, 10: 8}
	// valore di una voce: testo, interi o frazioni
	valore := func(e int) (string, []float64) {
		tipo, n := u16(e+2), int(u32(e+4))
		dim := misure[tipo] * n
		if dim == 0 || n > 1<<16 {
			return "", nil
		}
		at := e + 8
		if dim > 4 {
			at = int(u32(e + 8))
		}
		if at < 0 || at+dim > len(b) {
			return "", nil
		}
		switch tipo {
		case 2:
			return strings.TrimRight(string(b[at:at+dim]), "\x00 "), nil
		case 3:
			v := make([]float64, n)
			for k := range v {
				v[k] = float64(u16(at + 2*k))
			}
			return "", v
		case 4, 9:
			v := make([]float64, n)
			for k := range v {
				if tipo == 9 {
					v[k] = float64(int32(u32(at + 4*k)))
				} else {
					v[k] = float64(u32(at + 4*k))
				}
			}
			return "", v
		case 5, 10:
			v := make([]float64, n)
			for k := range v {
				a, d := u32(at+8*k), u32(at+8*k+4)
				if tipo == 10 {
					if d != 0 {
						v[k] = float64(int32(a)) / float64(int32(d))
					}
				} else if d != 0 {
					v[k] = float64(a) / float64(d)
				}
			}
			return "", v
		}
		return "", nil
	}
	var gps map[uint16][]float64
	var gpsRif map[uint16]string
	var ifd func(at int, prof int, kind string)
	ifd = func(at int, prof int, kind string) {
		if prof > 4 || at <= 0 || at+2 > len(b) {
			return
		}
		n := int(u16(at))
		for k := 0; k < n && k < 512; k++ {
			e := at + 2 + 12*k
			if e+12 > len(b) {
				return
			}
			tag := u16(e)
			s, v := valore(e)
			switch {
			case kind == "" && tag == 0x8769:
				ifd(int(u32(e+8)), prof+1, "exif")
			case kind == "" && tag == 0x8825:
				gps, gpsRif = map[uint16][]float64{}, map[uint16]string{}
				ifd(int(u32(e+8)), prof+1, "gps")
			case kind == "gps":
				if s != "" {
					gpsRif[tag] = s
				} else {
					gps[tag] = v
				}
			default:
				nome, ok := nomiTag[tag]
				if !ok {
					continue
				}
				if s != "" {
					out[nome] = s
				} else if len(v) > 0 {
					out[nome] = formatta(nome, v[0])
				}
			}
		}
	}
	ifd(int(u32(4)), 0, "")
	if gps != nil {
		conv := func(v []float64) (float64, bool) {
			if len(v) != 3 {
				return 0, false
			}
			return v[0] + v[1]/60 + v[2]/3600, true
		}
		lat, ok1 := conv(gps[2])
		lon, ok2 := conv(gps[4])
		if ok1 && ok2 && !(lat == 0 && lon == 0) {
			if gpsRif[1] == "S" {
				lat = -lat
			}
			if gpsRif[3] == "W" {
				lon = -lon
			}
			out["_lat"] = fmt.Sprintf("%.6f", lat)
			out["_lon"] = fmt.Sprintf("%.6f", lon)
		}
		if a, ok := gps[6]; ok && len(a) == 1 {
			out["GPSAltitude"] = fmt.Sprintf("%.0f m", a[0])
		}
	}
	return out
}

func formatta(nome string, v float64) string {
	switch nome {
	case "ExposureTime":
		if v > 0 && v < 1 {
			return fmt.Sprintf("1/%d", int(math.Round(1/v)))
		}
		return fmt.Sprintf("%g", v)
	case "FNumber":
		return fmt.Sprintf("%.1f", v)
	case "FocalLength":
		return fmt.Sprintf("%.1f mm", v)
	case "FocalLengthIn35mmFormat":
		return fmt.Sprintf("%.0f mm", v)
	case "ExposureCompensation":
		return fmt.Sprintf("%+.1f", v)
	}
	return fmt.Sprintf("%g", v)
}
