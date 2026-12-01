# Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
VERSIONE  := 0.4.0
PREFIX    ?= $(HOME)/.local
CONFIG    ?= $(HOME)/.config
SHELLDIR  := $(CONFIG)/quickshell/corewm
FONTDIR   ?= $(PREFIX)/share/fonts/corewm

.PHONY: all build test install uninstall dist clean comp install-comp

all: build

build:
	cd backend && go build -trimpath -ldflags "-s -w" -o ../bin/corewmctl ./cmd/corewmctl

test:
	cd backend && go vet ./... && go test ./...
	@if command -v cargo >/dev/null; then cd compositor && cargo test --quiet; \
	else echo "  cargo assente: salto i test del compositore"; fi

# Compositore proprio (fase 3, sperimentale: per ora gira annidato)
comp:
	cd compositor && cargo build --release
	install -Dm755 compositor/target/release/corewm-comp bin/corewm-comp

install-comp: comp
	install -Dm755 bin/corewm-comp $(PREFIX)/bin/corewm-comp

install: build
	install -Dm755 bin/corewmctl $(PREFIX)/bin/corewmctl
	install -Dm644 fonts/CoreHackMono.ttf $(FONTDIR)/CoreHackMono.ttf
	-fc-cache -f $(FONTDIR) >/dev/null 2>&1
	rm -rf $(SHELLDIR).nuovo
	install -d $(SHELLDIR).nuovo
	install -m644 shell/*.qml $(SHELLDIR).nuovo/
	rm -rf $(SHELLDIR)
	mv $(SHELLDIR).nuovo $(SHELLDIR)
	install -d $(CONFIG)/corewm $(CONFIG)/corewm/temi $(CONFIG)/corewm/lang
	@for f in corewm.toml hosts.toml; do \
		if [ -e $(CONFIG)/corewm/$$f ]; then echo "  $$f: già presente, non lo tocco"; \
		else install -m644 config/corewm/$$f $(CONFIG)/corewm/$$f; fi; done
	@# Sway spesso non ha ~/.local/bin nel PATH: nei file letti da Sway
	@# corewmctl va con il percorso completo.
	@if [ -e $(CONFIG)/corewm/scenari.toml ]; then echo "  scenari.toml: già presente, non lo tocco"; \
	else sed 's|corewmctl |$(PREFIX)/bin/corewmctl |g' config/corewm/scenari.toml > $(CONFIG)/corewm/scenari.toml; fi
	install -d $(CONFIG)/sway/config.d
	sed -e 's|^exec corewmctl |exec $(PREFIX)/bin/corewmctl |' \
	    -e 's|exec corewmctl |exec $(PREFIX)/bin/corewmctl |g' \
	    -e 's|^exec qs -c corewm$$|exec env COREWM_CTL=$(PREFIX)/bin/corewmctl qs -c corewm|' \
	    -e 's|sleep 0.8; qs -c corewm|sleep 0.8; COREWM_CTL=$(PREFIX)/bin/corewmctl qs -c corewm|' \
	    config/sway/corewm.conf > $(CONFIG)/sway/config.d/corewm.conf
	@echo
	@echo "Core:WM installato. Se non usi ./install.sh, aggiungi in fondo a ~/.config/sway/config:"
	@echo "  include ~/.config/sway/config.d/corewm.conf"

uninstall:
	rm -f $(PREFIX)/bin/corewmctl $(PREFIX)/bin/corewm-comp
	rm -rf $(FONTDIR)
	-fc-cache -f >/dev/null 2>&1
	rm -rf $(SHELLDIR)
	rm -f $(CONFIG)/sway/config.d/corewm.conf
	@echo "La configurazione in $(CONFIG)/corewm è rimasta: toglila a mano se vuoi."

dist:
	mkdir -p dist
	tar --exclude=./dist --exclude=./bin --exclude=./compositor/target --transform 's,^\.,corewm-$(VERSIONE),' -czf dist/corewm-$(VERSIONE).tar.gz .

clean:
	rm -rf bin dist compositor/target
