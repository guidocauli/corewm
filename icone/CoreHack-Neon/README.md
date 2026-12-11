# CoreHack Neon

*CoreHack Neon icon theme - Guido Cauli <guido.cauli@gmail.com>*

Tema di icone neon cyberpunk nello stile di Core:Hack: tubi al neon ciano, magenta, verde e ambra con il loro alone,
su fondo trasparente. Vettoriale (SVG), per GNOME, Cinnamon, MATE, XFCE, Budgie e KDE Plasma.

A neon cyberpunk icon theme in the style of Core:Hack: cyan, magenta, green and amber neon tubes with their glow,
on a transparent background. Vector (SVG), for GNOME, Cinnamon, MATE, XFCE, Budgie and KDE Plasma.

## Installazione / Install

```sh
mkdir -p ~/.local/share/icons
tar xzf CoreHack-Neon.tar.gz -C ~/.local/share/icons
gtk-update-icon-cache -f ~/.local/share/icons/CoreHack-Neon 2>/dev/null || true
```

Poi scegli "CoreHack Neon" / then pick "CoreHack Neon":

- **GNOME**: GNOME Tweaks (Ritocchi) → Appearance → Icons, or `gsettings set org.gnome.desktop.interface icon-theme 'CoreHack-Neon'`
- **Cinnamon**: System Settings → Themes → Icons
- **XFCE**: Settings → Appearance → Icons
- **KDE Plasma**: System Settings → Colors & Themes → Icons

## Cosa contiene / What's inside

458 icone disegnate e 485 nomi alternativi (link simbolici) / 458 drawn icons and 485 alternative names (symlinks):
cartelle e luoghi, dispositivi, azioni, stati, tipi di file, categorie e pannelli delle impostazioni, e le app più
diffuse (terminali, browser, posta, file manager, editor, lettori, ufficio, giochi, strumenti di sistema). Le icone
che mancano vengono da Adwaita, Breeze o hicolor (`Inherits`); le icone "-symbolic" della barra di GNOME restano
quelle monocromatiche del sistema.

Ogni programma ha la sua icona: la sagoma della famiglia (un globo per i browser, uno schermo per i terminali, una
busta per la posta) con dentro un emblema o le iniziali al neon, e una tinta propria; due programmi diversi non
condividono mai lo stesso disegno. I nomi generici (web-browser, utilities-terminal, mail-client…) restano sul disegno
di famiglia. Nessun logo di marchi: emblemi originali e iniziali del nome. Le icone dei programmi si rigenerano con
`python3 ../app-icons.py`.

Every program has its own icon: the family outline (a globe for browsers, a screen for terminals, an envelope for
mail) with a neon emblem or the initials inside, and its own tint; two different programs never share a drawing.
Generic names stay on the family drawing. No brand logos: original emblems and initials.

## Rigenerare / Rebuild

```sh
python3 build.py        # build/CoreHack-Neon e build/CoreHack-Neon.tar.gz
./preview.sh 64         # build/preview/sheet-dark.png, sheet-light.png
```

- `neon.py`: lo stile (alone a strati, senza filtri SVG, così anche QtSvg di KDE lo disegna uguale).
- `glyphs.py`: i disegni, su una griglia 64x64.
- `catalog.py`: l'elenco delle icone, i colori e gli alias.
