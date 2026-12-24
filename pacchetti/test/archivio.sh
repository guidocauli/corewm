#!/bin/bash
# pacchetti/test/archivio.sh — Core:WM — Guido Cauli <guido.cauli@gmail.com>
# I pacchetti Arch di prova di dist/pacchetti in un archivio solo, con lo
# script che li installa e i checksum (da make pacchetti-test).
set -euo pipefail
cd "$(dirname "$0")/../.."
A="${1:-amd64}"; A="${A/amd64/x86_64}"; A="${A/arm64/aarch64}"
N="corewm-$COREWM_VERSIONE-arch-$A"
rm -rf "dist/$N"
mkdir -p "dist/$N"
cp dist/pacchetti/*-"$A".pkg.tar.zst dist/pacchetti/*-any.pkg.tar.zst "dist/$N/" 2>/dev/null || cp dist/pacchetti/*-"$A".pkg.tar.zst "dist/$N/"
install -m755 pacchetti/test/prova.sh "dist/$N/prova.sh"
( cd "dist/$N" && sha256sum -- *.pkg.tar.zst > SHA256SUMS )
tar -C dist -czf "dist/$N.tar.gz" "$N"
rm -rf "dist/$N"
echo "dist/$N.tar.gz"
