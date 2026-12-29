#!/usr/bin/env python3
# settings-icons.py — le icone neon delle sezioni delle Impostazioni (shell/icone/settings-*.svg)
# Guido Cauli <guido.cauli@gmail.com>
import os
import math
c=lambda x,y,r:f"M{x-r} {y} a{r} {r} 0 1 0 {2*r} 0 a{r} {r} 0 1 0 {-2*r} 0"
hexa=lambda x,y,r:"M"+" L".join(f"{x+r*math.sin(math.radians(60*i)):.2f} {y-r*math.cos(math.radians(60*i)):.2f}" for i in range(6))+" Z"
I={
'network':[c(32,32,22),"M10 32 L54 32","M32 10 C22 17 22 47 32 54","M32 10 C42 17 42 47 32 54"],
'bluetooth':["M20 21 L44 43 L32 54 L32 10 L44 21 L20 43","M11 32 L12 32","M52 32 L53 32"],
'system':["M12 12 L52 12 L52 40 L12 40 Z","M32 40 L32 51","M22 52 L42 52","M19 27 L26 27 L30 20 L35 33 L38 27 L45 27"],
'updates':["M52 27 A21 21 0 0 0 14 21","M14 10 L14 21 L25 21","M12 37 A21 21 0 0 0 50 43","M50 54 L50 43 L39 43","M32 24 L32 39","M26 33 L32 39 L38 33"],
'printers':["M20 24 L20 9 L44 9 L44 24","M20 44 L10 44 L10 24 L54 24 L54 44 L44 44","M20 37 L44 37 L44 55 L20 55 Z","M26 46 L38 46","M46 31 L47 31"],
'keyring':["M12 28 L52 28 L52 55 L12 55 Z","M20 28 L20 21 A12 12 0 0 1 44 21 L44 28",c(32,39,3.5),"M32 43 L32 48"],
'backup':["M32 32 L32 20","M32 32 L40 37","M12 26 A21 21 0 1 1 12 38","M10 14 L12 26 L24 24"],
'accessibility':[c(32,32,23),c(32,19.5,3),"M20 27 L32 29 L44 27","M32 29 L32 37","M25 48 L32 37 L39 48"],
'bar':["M9 13 L55 13 L55 51 L9 51 Z","M9 41 L55 41","M16 46 L21 46","M27 46 L30 46","M36 46 L39 46","M47 46 L48 46"],
'workspaces':["M10 12 L28 12 L28 28 L10 28 Z","M36 12 L54 12 L54 28 L36 28 Z","M10 36 L28 36 L28 52 L10 52 Z","M36 36 L54 36 L54 52 L36 52 Z","M16 20 L22 20"],
'windows':["M10 12 L42 12 L42 36 L10 36 Z","M10 19 L42 19","M48 24 L55 24 L55 52 L23 52 L23 42","M15 15.5 L16 15.5"],
'environments':[hexa(32,17,10),hexa(20,42,10),hexa(44,42,10),"M26.5 26 L24.5 31.5","M37.5 26 L39.5 31.5","M30 42 L34 42"],
}
for n,ps in I.items():
    lay=lambda st,w,o:"<g>"+"".join(f'<path d="{p}" fill="none" stroke="{st}" stroke-width="{w}"{o}/>' for p in ps)+"</g>\n"
    s=f'''<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">
<!-- settings-{n} - Core:WM, CoreHack Neon, Guido Cauli <guido.cauli@gmail.com> -->
<defs><linearGradient id="g0" gradientUnits="userSpaceOnUse" x1="8" y1="8" x2="56" y2="56"><stop offset="0" stop-color="#00e5ff"/><stop offset="1" stop-color="#ff2bd6"/></linearGradient></defs>
<g fill="none" stroke-linecap="round" stroke-linejoin="round">
'''+lay("url(#g0)",7.6,' stroke-opacity="0.07"')+lay("url(#g0)",4.8,' stroke-opacity="0.24"')+lay("url(#g0)",3.2,"")+lay("#ffffff",0.84,' stroke-opacity="0.4"')+"</g>\n</svg>\n"
    open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'shell', 'icone', f'settings-{n}.svg'),'w').write(s)
