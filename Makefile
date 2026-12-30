# Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
VERSIONE  := 2026.12.20
# make pacchetti-test TEST=N: la prossima versione, in prova (2026.12.21-testN);
# BASE= per un'altra. Nei pacchetti Arch il trattino non si può usare e
# 2026.12.21testN sta tra 2026.12.20 e 2026.12.21: si installa sopra la
# versione pubblicata e la prossima release la sostituisce da sé.
PUBBLICATA := $(VERSIONE)
ifneq ($(TEST),)
BASE      ?= $(shell echo $(PUBBLICATA) | awk -F. '{ print $$1 "." $$2 "." $$3 + 1 }')
VERSIONE  := $(BASE)-test$(TEST)
export COREWM_VERSIONE := $(VERSIONE)
endif
PREFIX    ?= $(HOME)/.local
CONFIG    ?= $(HOME)/.config
SHELLDIR  := $(CONFIG)/quickshell/corewm
FONTDIR   ?= $(PREFIX)/share/fonts/corewm
ICONDIR   ?= $(PREFIX)/share/icons
FILEDIR   := $(PREFIX)/share/corewm/file
CALDIR    := $(PREFIX)/share/corewm/cal
ZKDIR     := $(PREFIX)/share/corewm/zettel
PROJDIR   := $(PREFIX)/share/corewm/project
EDITDIR   := $(PREFIX)/share/corewm/edit
VIEWDIR   := $(PREFIX)/share/corewm/view
# la vecchia Morrigan dentro Core:WM (si toglie all'installazione)
MORRIGANDIR := $(PREFIX)/share/corewm/morrigan
MONARCHDIR  := $(PREFIX)/share/corewm/monarch
# il selettore dei file a sé (corewmctl choose, il portale dei file)
SCEGLIDIR   := $(PREFIX)/share/corewm/scegli
# Core:handy, gesti della mano con la webcam (interfaccia QML, motore Python;
# l'ambiente Python si prepara con corewm-handy setup o dall'interfaccia)
HANDYDIR    := $(PREFIX)/share/corewm/handy
INTIDIR     := $(PREFIX)/share/corewm/inti
# componenti della shell usati anche da Monarch, oltre ai COMUNI
COMUNI_MONARCH := InventarioHost
# componenti della shell usati anche da Inti, oltre ai COMUNI
COMUNI_INTI := Titoletto SelettoreColore
# componenti della shell usati anche da Core:File
# componenti di Core:Edit usati anche da Core:Zettel (cerca e sostituisci)
COMUNI_ZETTEL := Campo Menu Testo Ricerca
COMUNI    := Smussato Pulsante Etichetta Hex CampoTesto Icona Scelta Titoletto Tendina SceltaFile SeLibero Preferenze CampoPercorso Briciole Cronologia VaiA BarraScorrimento Griglia
# client OAuth di Core:Cal per gli account normali di Google e Microsoft:
# da oauth.env (fuori dal repository, vedi oauth.env.example) o dall'ambiente
-include oauth.env
CAL_LDFLAGS := -X corewm/internal/cal.GoogleClientID=$(COREWM_GOOGLE_CLIENT_ID) \
               -X corewm/internal/cal.GoogleClientSecret=$(COREWM_GOOGLE_CLIENT_SECRET) \
               -X corewm/internal/cal.MicrosoftClientID=$(COREWM_MICROSOFT_CLIENT_ID)
# un Go più vecchio di go.mod scarica la versione giusta (alcune distribuzioni
# mettono GOTOOLCHAIN=local nel loro go.env); dall'ambiente si può cambiare
export GOTOOLCHAIN ?= auto

.PHONY: all build clipin test test-shell prova-edit install uninstall install-file uninstall-file file-files install-cal uninstall-cal cal-files install-zettel uninstall-zettel zettel-files install-project uninstall-project project-files edit-files view-files monarch-files inti-files scegli-files handy-files dist dist-bin pacchetti pacchetti-test repo clean comp ion install-comp install-session uninstall-session install-sessione uninstall-sessione install-seraph uninstall-seraph

all: build

# pacchetti di release con i binari già compilati (bin/.precompilato, scritto
# da "make dist-bin"): build e comp non compilano, si installa ciò che c'è
PRECOMPILATO := $(wildcard bin/.precompilato)

ifeq ($(PRECOMPILATO),)
build:
	cd backend && go build -trimpath -ldflags "-s -w -X main.version=$(VERSIONE)" -o ../bin/corewmctl ./cmd/corewmctl
	cd backend && go build -trimpath -ldflags "-s -w -X main.versione=$(VERSIONE)" -o ../bin/corewm-index ./cmd/corewm-index
	cd backend && go build -trimpath -ldflags "-s -w -X main.versione=$(VERSIONE) $(CAL_LDFLAGS)" -o ../bin/corewm-cal ./cmd/corewm-cal
	cd backend && go build -trimpath -ldflags "-s -w -X main.versione=$(VERSIONE)" -o ../bin/corewm-zk ./cmd/corewm-zk
	cd backend && go build -trimpath -ldflags "-s -w -X main.versione=$(VERSIONE)" -o ../bin/corewm-proj ./cmd/corewm-proj
	cd backend && go build -trimpath -ldflags "-s -w -X main.versione=$(VERSIONE) -X main.handyBin=$(PREFIX)/bin/corewm-handy -X main.cartellaIcone=$(ICONDIR)" -o ../bin/corewm-handy-tray ./cmd/corewm-handy-tray
	cd backend && CGO_ENABLED=0 go build -trimpath -ldflags "-s -w -X main.versione=$(VERSIONE)" -o ../bin/clipin ./cmd/clipin
else
build:
	@echo "binari precompilati in bin/ ($$(cat bin/.precompilato)): niente da compilare"
endif

# clipin da solo: un eseguibile statico per architettura, uguale per tutte le
# distribuzioni, da copiare dove serve (dist/clipin-linux-amd64, -arm64)
clipin:
	mkdir -p dist
	cd backend && for a in amd64 arm64; do \
	    CGO_ENABLED=0 GOOS=linux GOARCH=$$a go build -trimpath -ldflags "-s -w -X main.versione=$(VERSIONE)" -o ../dist/clipin-linux-$$a ./cmd/clipin || exit 1; done
	cd dist && sha256sum clipin-linux-amd64 clipin-linux-arm64 > clipin-SHA256SUMS

test:
	sh tests/comuni.sh
	sh tests/istanza.sh
	python3 tests/handy_test.py
	@if command -v node >/dev/null 2>&1; then node tests/sintassi_test.js && node tests/markdown_test.js && node tests/titolo_test.js && node tests/curva_test.js && node tests/impostazioni_test.js; else echo "sintassi: node non c'è, prova saltata"; fi
	bash tests/morrigan.sh
	cd backend && go vet ./... && go test ./...
	@if command -v cargo >/dev/null; then cd compositor && cargo test --quiet; \
	else echo "  cargo assente: salto i test del compositore"; fi

# le funzioni di Core:Edit in una finestra vera (serve una sessione Wayland)
prova-edit:
	sh tests/edit.sh

# la shell caricata in un ION annidato: errori QML (serve una sessione Wayland)
test-shell:
	sh tests/shell.sh shell

# ION, il compositore di Core:WM (corewm-ion)
ifeq ($(PRECOMPILATO),)
comp ion:
	cd compositor && cargo build --release
	install -Dm755 compositor/target/release/corewm-ion bin/corewm-ion
else
comp ion:
	@test -x bin/corewm-ion || { echo "manca bin/corewm-ion nel pacchetto"; exit 1; }
endif

install-comp: comp
	install -Dm755 bin/corewm-ion $(PREFIX)/bin/corewm-ion

# Sessione per TTY e greeter (GDM, SDDM, LightDM, greetd): va eseguita come root
# dopo "make comp" fatto come utente:   make comp && sudo make install-session
SISTEMA   ?= /usr/local
SESSIONI  ?= /usr/share/wayland-sessions
PORTALI   ?= /usr/share/xdg-desktop-portal
SERVIZIDBUS ?= /usr/share/dbus-1/services

# install-sessione e uninstall-sessione: nomi delle versioni precedenti
install-sessione: install-session
uninstall-sessione: uninstall-session

install-session:
	@test -x bin/corewm-ion || { echo "Manca bin/corewm-ion: esegui prima 'make comp' come utente."; exit 1; }
	install -Dm755 bin/corewm-ion $(DESTDIR)$(SISTEMA)/bin/corewm-ion
	install -Dm755 sessione/corewm-session $(DESTDIR)$(SISTEMA)/bin/corewm-session
	install -d $(DESTDIR)$(SESSIONI)
	sed 's|^Exec=corewm-session|Exec=$(SISTEMA)/bin/corewm-session|; s|^TryExec=corewm-session|TryExec=$(SISTEMA)/bin/corewm-session|' \
	    sessione/corewm.desktop > $(DESTDIR)$(SESSIONI)/corewm.desktop
	chmod 644 $(DESTDIR)$(SESSIONI)/corewm.desktop
	install -Dm644 sessione/corewm-portals.conf $(DESTDIR)$(PORTALI)/corewm-portals.conf
	# il selettore dei file di Core:WM come backend del portale (corewmctl portal)
	install -Dm644 sessione/corewm.portal $(DESTDIR)$(PORTALI)/portals/corewm.portal
	install -d $(DESTDIR)$(SISTEMA)/lib
	sed 's|@SISTEMA@|$(SISTEMA)|' sessione/corewm-portal > $(DESTDIR)$(SISTEMA)/lib/corewm-portal
	chmod 755 $(DESTDIR)$(SISTEMA)/lib/corewm-portal
	install -d $(DESTDIR)$(SERVIZIDBUS)
	sed 's|@PORTALE@|$(SISTEMA)/lib/corewm-portal|' sessione/org.freedesktop.impl.portal.desktop.corewm.service \
	    > $(DESTDIR)$(SERVIZIDBUS)/org.freedesktop.impl.portal.desktop.corewm.service
	chmod 644 $(DESTDIR)$(SERVIZIDBUS)/org.freedesktop.impl.portal.desktop.corewm.service
	rm -f $(DESTDIR)$(PORTALI)/CoreWM-portals.conf
	# PAM per il blocco dello schermo integrato (solo autenticazione, come swaylock)
	install -d $(DESTDIR)/etc/pam.d
	if [ -e /etc/pam.d/common-auth ]; then echo '@include common-auth'; else echo 'auth include login'; fi \
	    > $(DESTDIR)/etc/pam.d/corewm
	chmod 644 $(DESTDIR)/etc/pam.d/corewm
	# menu delle app in pari dopo gli aggiornamenti dei pacchetti (pacman, apt, dnf)
	install -d -m755 $(DESTDIR)/var/lib/corewm
	test -e $(DESTDIR)/var/lib/corewm/apps-changed || date +%s > $(DESTDIR)/var/lib/corewm/apps-changed
	chmod 644 $(DESTDIR)/var/lib/corewm/apps-changed
	if [ -d $(DESTDIR)/etc/pacman.d ]; then install -Dm644 sessione/corewm-apps.hook $(DESTDIR)/etc/pacman.d/hooks/corewm-apps.hook; fi
	if [ -d $(DESTDIR)/etc/apt/apt.conf.d ]; then install -m644 sessione/corewm-apps.apt $(DESTDIR)/etc/apt/apt.conf.d/90corewm-apps; fi
	if [ -d $(DESTDIR)/etc/dnf/plugins/post-transaction-actions.d ]; then install -m644 sessione/corewm-apps.action $(DESTDIR)/etc/dnf/plugins/post-transaction-actions.d/corewm-apps.action; fi
	@echo "Sessione Core:WM installata: sceglila nel greeter o scrivi corewm-session da una console."

uninstall-session:
	rm -f $(DESTDIR)$(SISTEMA)/bin/corewm-ion $(DESTDIR)$(SISTEMA)/bin/corewm-comp $(DESTDIR)$(SISTEMA)/bin/corewm-session
	rm -f $(DESTDIR)$(SESSIONI)/corewm.desktop $(DESTDIR)$(PORTALI)/corewm-portals.conf $(DESTDIR)$(PORTALI)/CoreWM-portals.conf $(DESTDIR)/etc/pam.d/corewm
	rm -f $(DESTDIR)$(PORTALI)/portals/corewm.portal $(DESTDIR)$(SISTEMA)/lib/corewm-portal $(DESTDIR)$(SERVIZIDBUS)/org.freedesktop.impl.portal.desktop.corewm.service
	rm -f $(DESTDIR)/etc/pacman.d/hooks/corewm-apps.hook $(DESTDIR)/etc/apt/apt.conf.d/90corewm-apps $(DESTDIR)/etc/dnf/plugins/post-transaction-actions.d/corewm-apps.action
	rm -rf $(DESTDIR)/var/lib/corewm

# Seraph, il greeter grafico per greetd: va eseguito come root dopo
# "make build comp" fatto come utente:   make build comp && sudo make install-seraph
# Tutto in $(SISTEMA): il greeter gira come utente "greeter", senza home.
SERAPHDIR   := $(SISTEMA)/share/corewm/seraph
SERAPHLIB   := $(SISTEMA)/lib/corewm
UTENTEGREET ?= greeter

install-seraph:
	@test -x bin/corewm-ion || { echo "Manca bin/corewm-ion: esegui prima 'make comp' come utente."; exit 1; }
	@test -x bin/corewmctl || { echo "Manca bin/corewmctl: esegui prima 'make build' come utente."; exit 1; }
	install -Dm755 bin/corewm-ion $(DESTDIR)$(SISTEMA)/bin/corewm-ion
	# corewmctl del greeter: fuori dal PATH, non copre quello dell'utente
	install -Dm755 bin/corewmctl $(DESTDIR)$(SERAPHLIB)/corewmctl
	rm -rf $(DESTDIR)$(SERAPHDIR)
	install -d $(DESTDIR)$(SERAPHDIR)
	install -m644 seraph/*.qml $(DESTDIR)$(SERAPHDIR)/
	@for c in $(COMUNI); do install -m644 shell/$$c.qml $(DESTDIR)$(SERAPHDIR)/; done
	install -m644 shell/sfondi/corewm-griglia.png fonts/CoreHackMono.ttf fonts/CoreHackMono-Bold.ttf $(DESTDIR)$(SERAPHDIR)/
	install -d $(DESTDIR)$(SERAPHDIR)/griglia
	install -m644 fonts/griglia/*.ttf $(DESTDIR)$(SERAPHDIR)/griglia/
	sed 's|@QML@|$(SERAPHDIR)|; s|@CTL@|$(SERAPHLIB)/corewmctl|; s|@ION@|$(SISTEMA)/bin/corewm-ion|; s|@VERSIONE@|$(VERSIONE)|' \
	    seraph/corewm-seraph > $(DESTDIR)$(SISTEMA)/bin/corewm-seraph
	chmod 755 $(DESTDIR)$(SISTEMA)/bin/corewm-seraph
	# configurazione: solo se manca
	test -e $(DESTDIR)/etc/corewm/seraph.toml || install -Dm644 seraph/seraph.toml $(DESTDIR)/etc/corewm/seraph.toml
	# ultima scelta (utente e sessione): scrivibile solo dall'utente del greeter
	install -d -m755 $(DESTDIR)/var/cache/corewm-seraph
	if id -u $(UTENTEGREET) >/dev/null 2>&1; then chown $(UTENTEGREET) $(DESTDIR)/var/cache/corewm-seraph; \
	else echo "Utente $(UTENTEGREET) assente: dopo l'installazione di greetd, chown $(UTENTEGREET) /var/cache/corewm-seraph"; fi
	@echo "Seraph installato. In /etc/greetd/config.toml:"
	@echo '  [default_session]'
	@echo '  command = "$(SISTEMA)/bin/corewm-seraph"'
	@echo '  user = "$(UTENTEGREET)"'

uninstall-seraph:
	rm -rf $(DESTDIR)$(SERAPHDIR) $(DESTDIR)$(SERAPHLIB) $(DESTDIR)/var/cache/corewm-seraph
	rm -f $(DESTDIR)$(SISTEMA)/bin/corewm-seraph

install: build
	install -Dm755 bin/corewmctl $(PREFIX)/bin/corewmctl
	install -Dm755 bin/clipin $(PREFIX)/bin/clipin
	install -Dm755 bin/corewm-index $(PREFIX)/bin/corewm-index
	install -Dm755 bin/corewm-cal $(PREFIX)/bin/corewm-cal
	install -Dm755 bin/corewm-zk $(PREFIX)/bin/corewm-zk
	install -Dm755 bin/corewm-proj $(PREFIX)/bin/corewm-proj
	install -Dm755 bin/corewm-handy-tray $(PREFIX)/bin/corewm-handy-tray
	# core-open, l'xdg-open di Core:WM, e l'xdg-open che lo richiama
	# (corewm-session mette share/corewm/bin in testa al PATH)
	sed 's|@CTL@|$(PREFIX)/bin/corewmctl|; s|@VERSIONE@|$(VERSIONE)|' apri/core-open > $(PREFIX)/bin/core-open
	chmod 755 $(PREFIX)/bin/core-open
	install -d $(PREFIX)/share/corewm/bin
	sed 's|@COREOPEN@|$(PREFIX)/bin/core-open|' apri/xdg-open > $(PREFIX)/share/corewm/bin/xdg-open
	chmod 755 $(PREFIX)/share/corewm/bin/xdg-open
	install -d $(FONTDIR) && install -m644 fonts/CoreHackMono.ttf fonts/CoreHackMono-Bold.ttf $(FONTDIR)/
	-fc-cache -f $(FONTDIR) >/dev/null 2>&1
	# CoreHack Mono sulla griglia dei pixel, un file per corpo: lo caricano le
	# app di Core:WM alle scale maggiori di 1, non è un font di sistema
	rm -rf $(PREFIX)/share/corewm/griglia
	install -d $(PREFIX)/share/corewm/griglia && install -m644 fonts/griglia/*.ttf $(PREFIX)/share/corewm/griglia/
	# tema di icone CoreHack Neon (i nomi alternativi sono link simbolici)
	@if [ -d icone/CoreHack-Neon ]; then \
		rm -rf $(ICONDIR)/CoreHack-Neon; install -d $(ICONDIR); \
		cp -a icone/CoreHack-Neon $(ICONDIR)/CoreHack-Neon; \
		gtk-update-icon-cache -f -q $(ICONDIR)/CoreHack-Neon >/dev/null 2>&1 || true; \
	else echo "  icone/CoreHack-Neon assente: la shell userà il tema di icone del sistema"; fi
	rm -rf $(SHELLDIR).nuovo
	install -d $(SHELLDIR).nuovo
	install -m644 shell/*.qml shell/*.js $(SHELLDIR).nuovo/
	install -d $(SHELLDIR).nuovo/icone
	install -m644 shell/icone/LEGGIMI.md $(SHELLDIR).nuovo/icone/
	-install -m644 shell/icone/*.svg shell/icone/*.png $(SHELLDIR).nuovo/icone/ 2>/dev/null
	install -d $(SHELLDIR).nuovo/sfondi
	install -m644 shell/sfondi/* $(SHELLDIR).nuovo/sfondi/
	rm -rf $(SHELLDIR)
	mv $(SHELLDIR).nuovo $(SHELLDIR)
	install -d $(CONFIG)/corewm $(CONFIG)/corewm/temi $(CONFIG)/corewm/lang $(CONFIG)/corewm/icone
	install -d $(PREFIX)/share/applications
	sed 's|^Exec=corewmctl|Exec=$(PREFIX)/bin/corewmctl|' desktop/corewm-settings.desktop > $(PREFIX)/share/applications/corewm-settings.desktop
	# le app di partenza della sessione Core:WM, per tipo di file
	install -m644 desktop/corewm-mimeapps.list $(PREFIX)/share/applications/corewm-mimeapps.list
	# Core:File, il file manager (app a sé, con i componenti della shell)
	@$(MAKE) --no-print-directory file-files
	# Core:Cal, il calendario (app a sé, con i componenti della shell)
	@$(MAKE) --no-print-directory cal-files
	# Core:Zettel, le note Zettelkasten (app a sé, con i componenti della shell)
	@$(MAKE) --no-print-directory zettel-files
	# Core:Project, progetti e attività (app a sé, con i componenti della shell)
	@$(MAKE) --no-print-directory project-files
	# Core:Edit, l'editor di testo (app a sé, con i componenti della shell)
	@$(MAKE) --no-print-directory edit-files
	# Core:view, il visualizzatore di immagini e PDF (app a sé)
	@$(MAKE) --no-print-directory view-files
	# Morrigan ora è un programma a sé (github.com/guidocauli/morrigan): via
	# la vecchia copia dentro Core:WM
	rm -rf $(MORRIGANDIR) $(PREFIX)/bin/corewm-morrigan $(PREFIX)/share/applications/corewm-morrigan.desktop
	# Monarch e Inti (app a sé) e il selettore dei file a sé
	@$(MAKE) --no-print-directory monarch-files inti-files scegli-files handy-files
	-update-desktop-database -q $(PREFIX)/share/applications >/dev/null 2>&1
	@for f in corewm.toml hosts.toml; do \
		if [ -e $(CONFIG)/corewm/$$f ]; then echo "  $$f: già presente, non lo tocco"; \
		else install -m644 config/corewm/$$f $(CONFIG)/corewm/$$f; fi; done
	@# corewmctl con il percorso completo: funziona anche se ~/.local/bin non è nel PATH
	@if [ -e $(CONFIG)/corewm/scenarios.toml ] || [ -e $(CONFIG)/corewm/scenari.toml ]; then echo "  scenarios.toml: già presente, non lo tocco"; \
	else sed 's|corewmctl |$(PREFIX)/bin/corewmctl |g' config/corewm/scenarios.toml > $(CONFIG)/corewm/scenarios.toml; fi
	@echo
	@echo "Core:WM installato. Per ION e la sessione: make install-comp && sudo make install-session"

# Monarch (risorse, processi, servizi, inventario e scenari) e Inti (il
# centro di controllo dell'aspetto): app a sé, con i componenti della shell
monarch-files:
	install -d $(DESTDIR)$(PREFIX)/bin $(DESTDIR)$(PREFIX)/share/applications
	rm -rf $(DESTDIR)$(MONARCHDIR)
	install -d $(DESTDIR)$(MONARCHDIR)
	install -m644 monarch/*.qml $(DESTDIR)$(MONARCHDIR)/
	@for c in $(COMUNI) $(COMUNI_MONARCH); do install -m644 shell/$$c.qml $(DESTDIR)$(MONARCHDIR)/; done
	install -m644 shell/istanza.sh $(DESTDIR)$(MONARCHDIR)/
	sed 's|@QML@|$(MONARCHDIR)|; s|@CTL@|$(PREFIX)/bin/corewmctl|; s|@VERSIONE@|$(VERSIONE)|' monarch/corewm-monarch > $(DESTDIR)$(PREFIX)/bin/corewm-monarch
	chmod 755 $(DESTDIR)$(PREFIX)/bin/corewm-monarch
	sed 's|^Exec=corewm-monarch|Exec=$(PREFIX)/bin/corewm-monarch|; s|^TryExec=corewm-monarch|TryExec=$(PREFIX)/bin/corewm-monarch|' \
	    desktop/corewm-monarch.desktop > $(DESTDIR)$(PREFIX)/share/applications/corewm-monarch.desktop

# Core:handy: interfaccia, motore, esempio di configurazione e voce del menu
handy-files:
	install -d $(DESTDIR)$(PREFIX)/bin $(DESTDIR)$(PREFIX)/share/applications
	rm -rf $(DESTDIR)$(HANDYDIR)
	install -d $(DESTDIR)$(HANDYDIR)
	install -m644 handy/*.qml handy/handy.toml.esempio fonts/CoreHackMono.ttf fonts/CoreHackMono-Bold.ttf $(DESTDIR)$(HANDYDIR)/
	@for c in $(COMUNI); do install -m644 shell/$$c.qml $(DESTDIR)$(HANDYDIR)/; done
	install -m644 shell/istanza.sh $(DESTDIR)$(HANDYDIR)/
	sed 's|@VERSIONE@|$(VERSIONE)|' handy/handy.py > $(DESTDIR)$(HANDYDIR)/handy.py
	sed 's|@QML@|$(HANDYDIR)|g; s|@CTL@|$(PREFIX)/bin/corewmctl|; s|@TRAY@|$(PREFIX)/bin/corewm-handy-tray|; s|@VERSIONE@|$(VERSIONE)|' handy/corewm-handy > $(DESTDIR)$(PREFIX)/bin/corewm-handy
	chmod 755 $(DESTDIR)$(PREFIX)/bin/corewm-handy
	sed 's|^Exec=corewm-handy|Exec=$(PREFIX)/bin/corewm-handy|; s|^TryExec=corewm-handy|TryExec=$(PREFIX)/bin/corewm-handy|' \
	    desktop/corewm-handy.desktop > $(DESTDIR)$(PREFIX)/share/applications/corewm-handy.desktop
	# le icone: del programma e dell'area di notifica (acceso, in ascolto,
	# spento, errore)
	install -Dm644 handy/icone/corewm-handy.svg $(DESTDIR)$(ICONDIR)/hicolor/scalable/apps/corewm-handy.svg
	install -d $(DESTDIR)$(ICONDIR)/hicolor/scalable/status
	install -m644 handy/icone/corewm-handy-*.svg $(DESTDIR)$(ICONDIR)/hicolor/scalable/status/
	-@[ -n "$(DESTDIR)" ] || gtk-update-icon-cache -q -t $(ICONDIR)/hicolor >/dev/null 2>&1

# il selettore dei file in una finestra sua: corewmctl choose e il portale
scegli-files:
	rm -rf $(DESTDIR)$(SCEGLIDIR)
	install -d $(DESTDIR)$(SCEGLIDIR)
	install -m644 scegli/*.qml $(DESTDIR)$(SCEGLIDIR)/
	@for c in $(COMUNI); do install -m644 shell/$$c.qml $(DESTDIR)$(SCEGLIDIR)/; done
	install -m644 fonts/CoreHackMono.ttf fonts/CoreHackMono-Bold.ttf $(DESTDIR)$(SCEGLIDIR)/

inti-files:
	install -d $(DESTDIR)$(PREFIX)/bin $(DESTDIR)$(PREFIX)/share/applications
	rm -rf $(DESTDIR)$(INTIDIR)
	install -d $(DESTDIR)$(INTIDIR)
	install -m644 inti/*.qml $(DESTDIR)$(INTIDIR)/
	@for c in $(COMUNI) $(COMUNI_INTI); do install -m644 shell/$$c.qml $(DESTDIR)$(INTIDIR)/; done
	install -m644 shell/istanza.sh $(DESTDIR)$(INTIDIR)/
	sed 's|@QML@|$(INTIDIR)|; s|@CTL@|$(PREFIX)/bin/corewmctl|; s|@VERSIONE@|$(VERSIONE)|' inti/corewm-inti > $(DESTDIR)$(PREFIX)/bin/corewm-inti
	chmod 755 $(DESTDIR)$(PREFIX)/bin/corewm-inti
	sed 's|^Exec=corewm-inti|Exec=$(PREFIX)/bin/corewm-inti|; s|^TryExec=corewm-inti|TryExec=$(PREFIX)/bin/corewm-inti|' \
	    desktop/corewm-inti.desktop > $(DESTDIR)$(PREFIX)/share/applications/corewm-inti.desktop

# Core:File da solo, senza la shell, ION e la sessione di Core:WM: serve
# solo corewmctl (motore dei file, tema e testi di default incorporati)
install-file: build
	install -Dm755 bin/corewmctl $(PREFIX)/bin/corewmctl
	install -Dm755 bin/corewm-index $(PREFIX)/bin/corewm-index
	@$(MAKE) --no-print-directory file-files
	-update-desktop-database -q $(PREFIX)/share/applications >/dev/null 2>&1
	@echo
	@echo "Core:File installato: corewm-file (servono Quickshell e, facoltativi, sshfs, acl, glib2, poppler)"
	@echo "Indice dei documenti: corewm-index service install (o Core:File → Opzioni)"

uninstall-file:
	rm -rf $(FILEDIR)
	rm -f $(PREFIX)/bin/corewm-file $(PREFIX)/share/applications/corewm-file.desktop $(PREFIX)/share/applications/corewm-file-archive.desktop
	@echo "corewmctl e corewm-index restano (li usa anche Core:WM; corewm-index service remove ferma il servizio)"

# i file di Core:File: QML, componenti comuni, icone, carattere, avvio e .desktop
file-files:
	rm -rf $(DESTDIR)$(FILEDIR)
	install -d $(DESTDIR)$(FILEDIR) $(DESTDIR)$(FILEDIR)/icone $(DESTDIR)$(PREFIX)/bin $(DESTDIR)$(PREFIX)/share/applications
	install -m644 file/*.qml file/*.js $(DESTDIR)$(FILEDIR)/
	install -m644 file/icone/*.svg $(DESTDIR)$(FILEDIR)/icone/
	@for c in $(COMUNI); do install -m644 shell/$$c.qml $(DESTDIR)$(FILEDIR)/; done
	install -m644 shell/istanza.sh $(DESTDIR)$(FILEDIR)/
	install -m644 fonts/CoreHackMono.ttf fonts/CoreHackMono-Bold.ttf $(DESTDIR)$(FILEDIR)/
	sed 's|@QML@|$(FILEDIR)|; s|@CTL@|$(PREFIX)/bin/corewmctl|; s|@INDEX@|$(PREFIX)/bin/corewm-index|; s|@VERSIONE@|$(VERSIONE)|' file/corewm-file > $(DESTDIR)$(PREFIX)/bin/corewm-file
	chmod 755 $(DESTDIR)$(PREFIX)/bin/corewm-file
	sed 's|^Exec=corewm-file|Exec=$(PREFIX)/bin/corewm-file|; s|^TryExec=corewm-file|TryExec=$(PREFIX)/bin/corewm-file|' \
	    desktop/corewm-file.desktop > $(DESTDIR)$(PREFIX)/share/applications/corewm-file.desktop
	# il programma per gli archivi (xdg): la procedura di estrazione di Core:File
	sed 's|^Exec=corewm-file|Exec=$(PREFIX)/bin/corewm-file|; s|^TryExec=corewm-file|TryExec=$(PREFIX)/bin/corewm-file|' \
	    desktop/corewm-file-archive.desktop > $(DESTDIR)$(PREFIX)/share/applications/corewm-file-archive.desktop

# Core:Cal da solo (calendario, attività e promemoria), senza la shell di
# Core:WM: servono Quickshell e corewm-cal; corewmctl, se c'è, dà il tema
install-cal: build
	install -Dm755 bin/corewm-cal $(PREFIX)/bin/corewm-cal
	@$(MAKE) --no-print-directory cal-files
	-update-desktop-database -q $(PREFIX)/share/applications >/dev/null 2>&1
	@echo
	@echo "Core:Cal installato: corewm-calendar (servono Quickshell e, per i promemoria, notify-send)"
	@echo "Promemoria e sincronia in background: corewm-cal service install (o dall'app)"

uninstall-cal:
	-$(PREFIX)/bin/corewm-cal service remove >/dev/null 2>&1
	rm -rf $(CALDIR)
	rm -f $(PREFIX)/bin/corewm-cal $(PREFIX)/bin/corewm-calendar $(PREFIX)/share/applications/corewm-calendar.desktop
	@echo "I calendari restano in ~/.local/share/corewm/calendars e gli account in ~/.config/corewm/calendar.toml"

# i file di Core:Cal: QML, componenti comuni, carattere, avvio e .desktop
cal-files:
	rm -rf $(DESTDIR)$(CALDIR)
	install -d $(DESTDIR)$(CALDIR) $(DESTDIR)$(PREFIX)/bin $(DESTDIR)$(PREFIX)/share/applications
	install -m644 cal/*.qml $(DESTDIR)$(CALDIR)/
	@for c in $(COMUNI); do install -m644 shell/$$c.qml $(DESTDIR)$(CALDIR)/; done
	install -m644 shell/istanza.sh $(DESTDIR)$(CALDIR)/
	install -m644 fonts/CoreHackMono.ttf fonts/CoreHackMono-Bold.ttf $(DESTDIR)$(CALDIR)/
	sed 's|@QML@|$(CALDIR)|; s|@CAL@|$(PREFIX)/bin/corewm-cal|; s|@CTL@|$(PREFIX)/bin/corewmctl|; s|@VERSIONE@|$(VERSIONE)|' cal/corewm-calendar > $(DESTDIR)$(PREFIX)/bin/corewm-calendar
	chmod 755 $(DESTDIR)$(PREFIX)/bin/corewm-calendar
	sed 's|^Exec=corewm-calendar|Exec=$(PREFIX)/bin/corewm-calendar|; s|^TryExec=corewm-calendar|TryExec=$(PREFIX)/bin/corewm-calendar|' \
	    desktop/corewm-calendar.desktop > $(DESTDIR)$(PREFIX)/share/applications/corewm-calendar.desktop

# Core:Zettel da solo (note Zettelkasten), senza la shell di Core:WM:
# servono Quickshell e corewm-zk; corewmctl, se c'è, dà il tema
install-zettel: build
	install -Dm755 bin/corewm-zk $(PREFIX)/bin/corewm-zk
	@$(MAKE) --no-print-directory zettel-files
	-update-desktop-database -q $(PREFIX)/share/applications >/dev/null 2>&1
	@echo
	@echo "Core:Zettel installato: corewm-zettel (serve Quickshell)"

uninstall-zettel:
	rm -rf $(ZKDIR)
	rm -f $(PREFIX)/bin/corewm-zk $(PREFIX)/bin/corewm-zettel $(PREFIX)/share/applications/corewm-zettel.desktop
	@echo "Le note restano nella loro cartella; le impostazioni in ~/.config/corewm/zettel.toml"

# i file di Core:Zettel: QML, componenti comuni, carattere, avvio e .desktop
zettel-files:
	rm -rf $(DESTDIR)$(ZKDIR)
	install -d $(DESTDIR)$(ZKDIR) $(DESTDIR)$(PREFIX)/bin $(DESTDIR)$(PREFIX)/share/applications
	install -m644 zettel/*.qml zettel/*.js $(DESTDIR)$(ZKDIR)/
	@for c in $(COMUNI); do install -m644 shell/$$c.qml $(DESTDIR)$(ZKDIR)/; done
	@for c in $(COMUNI_ZETTEL); do install -m644 edit/$$c.qml $(DESTDIR)$(ZKDIR)/; done
	install -m644 shell/istanza.sh $(DESTDIR)$(ZKDIR)/
	install -m644 fonts/CoreHackMono.ttf fonts/CoreHackMono-Bold.ttf $(DESTDIR)$(ZKDIR)/
	sed 's|@QML@|$(ZKDIR)|; s|@ZK@|$(PREFIX)/bin/corewm-zk|; s|@CTL@|$(PREFIX)/bin/corewmctl|; s|@VERSIONE@|$(VERSIONE)|' zettel/corewm-zettel > $(DESTDIR)$(PREFIX)/bin/corewm-zettel
	chmod 755 $(DESTDIR)$(PREFIX)/bin/corewm-zettel
	sed 's|^Exec=corewm-zettel|Exec=$(PREFIX)/bin/corewm-zettel|; s|^TryExec=corewm-zettel|TryExec=$(PREFIX)/bin/corewm-zettel|' \
	    desktop/corewm-zettel.desktop > $(DESTDIR)$(PREFIX)/share/applications/corewm-zettel.desktop

# Core:Project da solo (progetti e attività), senza la shell di Core:WM:
# servono Quickshell e corewm-proj; corewmctl, se c'è, dà il tema
install-project: build
	install -Dm755 bin/corewm-proj $(PREFIX)/bin/corewm-proj
	@$(MAKE) --no-print-directory project-files
	-update-desktop-database -q $(PREFIX)/share/applications >/dev/null 2>&1
	@echo
	@echo "Core:Project installato: corewm-project (serve Quickshell)"

uninstall-project:
	rm -rf $(PROJDIR)
	rm -f $(PREFIX)/bin/corewm-proj $(PREFIX)/bin/corewm-project $(PREFIX)/share/applications/corewm-project.desktop
	@echo "I dati restano in ~/.local/share/corewm/project (progetti.db)"

# i file di Core:Project: QML, componenti comuni, carattere, avvio e .desktop
project-files:
	rm -rf $(DESTDIR)$(PROJDIR)
	install -d $(DESTDIR)$(PROJDIR) $(DESTDIR)$(PREFIX)/bin $(DESTDIR)$(PREFIX)/share/applications
	install -m644 project/*.qml $(DESTDIR)$(PROJDIR)/
	@for c in $(COMUNI); do install -m644 shell/$$c.qml $(DESTDIR)$(PROJDIR)/; done
	install -m644 shell/istanza.sh $(DESTDIR)$(PROJDIR)/
	install -m644 fonts/CoreHackMono.ttf fonts/CoreHackMono-Bold.ttf $(DESTDIR)$(PROJDIR)/
	sed 's|@QML@|$(PROJDIR)|; s|@PROJ@|$(PREFIX)/bin/corewm-proj|; s|@CTL@|$(PREFIX)/bin/corewmctl|; s|@VERSIONE@|$(VERSIONE)|' project/corewm-project > $(DESTDIR)$(PREFIX)/bin/corewm-project
	chmod 755 $(DESTDIR)$(PREFIX)/bin/corewm-project
	sed 's|^Exec=corewm-project|Exec=$(PREFIX)/bin/corewm-project|; s|^TryExec=corewm-project|TryExec=$(PREFIX)/bin/corewm-project|' \
	    desktop/corewm-project.desktop > $(DESTDIR)$(PREFIX)/share/applications/corewm-project.desktop

# i file di Core:Edit: QML, componenti comuni, carattere, avvio e .desktop
# (legge e scrive i file con corewmctl edit)
edit-files:
	rm -rf $(DESTDIR)$(EDITDIR)
	install -d $(DESTDIR)$(EDITDIR) $(DESTDIR)$(PREFIX)/bin $(DESTDIR)$(PREFIX)/share/applications
	install -m644 edit/*.qml edit/*.js $(DESTDIR)$(EDITDIR)/
	@for c in $(COMUNI); do install -m644 shell/$$c.qml $(DESTDIR)$(EDITDIR)/; done
	install -m644 shell/istanza.sh $(DESTDIR)$(EDITDIR)/
	install -m644 fonts/CoreHackMono.ttf fonts/CoreHackMono-Bold.ttf $(DESTDIR)$(EDITDIR)/
	sed 's|@QML@|$(EDITDIR)|; s|@CTL@|$(PREFIX)/bin/corewmctl|; s|@VERSIONE@|$(VERSIONE)|' edit/corewm-edit > $(DESTDIR)$(PREFIX)/bin/corewm-edit
	chmod 755 $(DESTDIR)$(PREFIX)/bin/corewm-edit
	sed 's|^Exec=corewm-edit|Exec=$(PREFIX)/bin/corewm-edit|; s|^TryExec=corewm-edit|TryExec=$(PREFIX)/bin/corewm-edit|' \
	    desktop/corewm-edit.desktop > $(DESTDIR)$(PREFIX)/share/applications/corewm-edit.desktop

# i file di Core:view: QML, componenti comuni, carattere, avvio e .desktop
# (le pagine e il testo dei PDF con corewmctl view)
view-files:
	rm -rf $(DESTDIR)$(VIEWDIR)
	install -d $(DESTDIR)$(VIEWDIR) $(DESTDIR)$(PREFIX)/bin $(DESTDIR)$(PREFIX)/share/applications
	install -m644 view/*.qml $(DESTDIR)$(VIEWDIR)/
	@for c in $(COMUNI); do install -m644 shell/$$c.qml $(DESTDIR)$(VIEWDIR)/; done
	install -m644 shell/istanza.sh $(DESTDIR)$(VIEWDIR)/
	install -m644 fonts/CoreHackMono.ttf fonts/CoreHackMono-Bold.ttf $(DESTDIR)$(VIEWDIR)/
	sed 's|@QML@|$(VIEWDIR)|; s|@CTL@|$(PREFIX)/bin/corewmctl|; s|@VERSIONE@|$(VERSIONE)|' view/corewm-view > $(DESTDIR)$(PREFIX)/bin/corewm-view
	chmod 755 $(DESTDIR)$(PREFIX)/bin/corewm-view
	sed 's|^Exec=corewm-view|Exec=$(PREFIX)/bin/corewm-view|; s|^TryExec=corewm-view|TryExec=$(PREFIX)/bin/corewm-view|' \
	    desktop/corewm-view.desktop > $(DESTDIR)$(PREFIX)/share/applications/corewm-view.desktop

uninstall:
	-$(PREFIX)/bin/corewm-index service remove >/dev/null 2>&1
	-$(PREFIX)/bin/corewm-cal service remove >/dev/null 2>&1
	rm -f $(PREFIX)/bin/corewmctl $(PREFIX)/bin/clipin $(PREFIX)/bin/corewm-index $(PREFIX)/bin/corewm-cal $(PREFIX)/bin/corewm-calendar $(PREFIX)/share/applications/corewm-calendar.desktop $(PREFIX)/bin/corewm-zk $(PREFIX)/bin/corewm-zettel $(PREFIX)/share/applications/corewm-zettel.desktop $(PREFIX)/bin/corewm-proj $(PREFIX)/bin/corewm-project $(PREFIX)/share/applications/corewm-project.desktop $(PREFIX)/bin/corewm-ion $(PREFIX)/bin/corewm-comp
	rm -rf $(EDITDIR)
	rm -f $(PREFIX)/bin/corewm-edit $(PREFIX)/share/applications/corewm-edit.desktop
	rm -rf $(VIEWDIR)
	rm -f $(PREFIX)/bin/corewm-view $(PREFIX)/share/applications/corewm-view.desktop
	rm -f $(PREFIX)/bin/core-open $(PREFIX)/share/corewm/bin/xdg-open
	rm -f $(PREFIX)/share/applications/corewm-settings.desktop $(PREFIX)/share/applications/corewm-mimeapps.list $(PREFIX)/share/applications/corewm-file.desktop $(PREFIX)/share/applications/corewm-file-archive.desktop
	rm -f $(PREFIX)/bin/corewm-file $(PREFIX)/bin/corewm-morrigan $(PREFIX)/share/applications/corewm-morrigan.desktop
	rm -f $(PREFIX)/bin/corewm-monarch $(PREFIX)/share/applications/corewm-monarch.desktop
	rm -f $(PREFIX)/bin/corewm-inti $(PREFIX)/share/applications/corewm-inti.desktop
	rm -f $(PREFIX)/bin/corewm-handy $(PREFIX)/bin/corewm-handy-tray $(PREFIX)/share/applications/corewm-handy.desktop
	rm -f $(ICONDIR)/hicolor/scalable/apps/corewm-handy.svg $(ICONDIR)/hicolor/scalable/status/corewm-handy-*.svg
	rm -rf $(FILEDIR) $(CALDIR) $(ZKDIR) $(PROJDIR) $(MORRIGANDIR) $(MONARCHDIR) $(INTIDIR) $(SCEGLIDIR) $(HANDYDIR)
	rm -rf $(FONTDIR) $(PREFIX)/share/corewm/griglia $(ICONDIR)/CoreHack-Neon
	-fc-cache -f >/dev/null 2>&1
	rm -rf $(SHELLDIR)
	@echo "La configurazione in $(CONFIG)/corewm è rimasta: toglila a mano se vuoi."

dist:
	mkdir -p dist
	tar --exclude=./dist --exclude=./bin --exclude=./compositor/target --transform 's,^\.,corewm-$(VERSIONE),' -czf dist/corewm-$(VERSIONE).tar.gz .

# pacchetto con i binari per questa macchina (linux-amd64, linux-arm64):
# i sorgenti e i file da installare, più bin/ già compilato; l'installatore
# e "make install" lo riconoscono da bin/.precompilato e non compilano.
# (Le release di GitHub li fanno con .github/workflows/release.yml.)
ARCH ?= $(subst aarch64,arm64,$(subst x86_64,amd64,$(shell uname -m)))
PACCHETTO := corewm-$(VERSIONE)-linux-$(ARCH)
dist-bin: build comp
	@test -z "$(PRECOMPILATO)" || { echo "dist-bin: serve un albero di sorgenti, non un pacchetto"; exit 1; }
	rm -rf dist/$(PACCHETTO)
	mkdir -p dist/$(PACCHETTO)
	tar --exclude=./dist --exclude=./bin --exclude=./compositor/target --exclude=./.git --exclude=./.github \
	    --exclude=./oauth.env -cf - . | tar -xf - -C dist/$(PACCHETTO)
	install -d dist/$(PACCHETTO)/bin
	install -m755 bin/corewmctl bin/clipin bin/corewm-index bin/corewm-cal bin/corewm-zk bin/corewm-proj bin/corewm-handy-tray bin/corewm-ion dist/$(PACCHETTO)/bin/
	printf 'linux-%s %s glibc-%s\n' "$(ARCH)" "$(VERSIONE)" "$$(ldd --version 2>/dev/null | head -1 | grep -o '[0-9.]*$$')" > dist/$(PACCHETTO)/bin/.precompilato
	tar -C dist -czf dist/$(PACCHETTO).tar.gz $(PACCHETTO)
	rm -rf dist/$(PACCHETTO)
	cd dist && sha256sum $(PACCHETTO).tar.gz > $(PACCHETTO).tar.gz.sha256
	@echo "dist/$(PACCHETTO).tar.gz"

# i pacchetti delle distribuzioni (.deb, .rpm, Arch), uno per componente,
# in dist/pacchetti/ (serve nfpm; vedi pacchetti/componi.sh)
pacchetti: build comp
	bash pacchetti/componi.sh $(ARCH)

# pacchetti Arch di prova, in un archivio con lo script che li installa:
# dist/corewm-VERSIONE-testN-arch-x86_64.tar.gz (vedi pacchetti/test/)
pacchetti-test:
	@case "$(TEST)" in ''|*[!0-9]*) echo "make pacchetti-test TEST=N (un numero)"; exit 1;; esac
	CGO_ENABLED=0 $(MAKE) build comp PREFIX=/usr
	bash pacchetti/componi.sh $(ARCH) archlinux
	bash pacchetti/test/archivio.sh $(ARCH)

# il repository firmato (APT, DNF, pacman) in dist/repo, con Morrigan e
# ptscry dalle loro release: serve la chiave privata (COREWM_REPO_KEY o
# GNUPGHOME); vedi pacchetti/repo/costruisci.sh
repo: pacchetti
	bash pacchetti/esterni.sh dist/esterni
	bash pacchetti/repo/costruisci.sh dist/repo dist/pacchetti dist/esterni

clean:
	rm -rf bin dist compositor/target
