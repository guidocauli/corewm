# Smithay 0.7.0 per Core:WM

Copia di smithay 0.7.0 (licenza MIT, LICENSE.txt) usata da ION con
`[patch.crates-io]` in `compositor/Cargo.toml`. Senza esempi e benchmark (i file test_*.c servono a build.rs).

Modifiche rispetto alla versione pubblicata:

- `src/wayland/session_lock/lock.rs`: l'hook di pre-commit della superficie di
  blocco non valida i commit arrivati dopo la distruzione della superficie.
  Quickshell ≥ 0.3 allo sblocco distrugge la superficie e poi fa commit con un
  buffer nullo: l'errore «Null buffer attached» su un oggetto distrutto
  chiudeva la connessione e la shell cadeva (exit 255).
- `src/wayland/shell/wlr_layer/handlers.rs`: lo stesso per le superfici
  layer-shell (Smithay issue #1979: un pannello chiuso con buffer nullo).
- `src/desktop/wayland/layer.rs` (`LayerMap::arrange`): le barre orizzontali
  a tutta larghezza con zona esclusiva riservano il loro spazio per prime,
  così arrivano da un bordo all'altro qualunque sia l'ordine di creazione dei
  pannelli (scelta di Core:WM, non una correzione: resta anche dopo).
- `src/wayland/selection/data_device/dnd_grab.rs` e `mod.rs`: nuova funzione
  pubblica `refresh_dnd_action(seat, handler)`. Rifà la scelta dell'azione del
  trascinamento in corso con `action_choice` e la comunica a sorgente e
  destinazione; ION la chiama quando cambiano i tasti modificatori. L'offerta
  attiva resta nei dati del seat (`CurrentDnd`) con le azioni chieste dalla
  destinazione (scelta di Core:WM, non una correzione: resta anche dopo).
- `src/desktop/wayland/popup/manager.rs`: i popup con lo stesso genitore si
  scorrono dal più recente, che sta quindi davanti sia nel disegno sia per i
  clic. Prima era il contrario: un menu aperto accanto a un altro popup della
  barra (la sottobarra dei task) restava coperto.
- `src/wayland/xdg_foreign/mod.rs`: nuova funzione pubblica
  `XdgForeignState::exported_surface(handle)`: ION trova la finestra che ha
  chiesto un file al portale e vi aggancia il selettore di Core:WM (scelta di
  Core:WM, non una correzione: resta anche dopo).
- `src/lib.rs`: `#![allow(warnings)]`.

Da togliere quando una versione di Smithay pubblicata conterrà le correzioni
(l'ordine delle barre va allora portato in ION).
