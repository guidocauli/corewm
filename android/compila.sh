#!/bin/bash
# Compila Core:Link — Guido Cauli <guido.cauli@gmail.com>
#
#   android/compila.sh [VERSIONE] [CARTELLA]     (predefiniti: 0.0.0, dist)
#
# Senza Gradle: bastano un JDK (17 o più) e l'SDK di Android in ANDROID_HOME,
# con platforms;android-34 e build-tools;35.0.0. La firma: CHIAVE=file.p12 e
# PAROLA=file con la password; senza, una chiave di prova usa e getta (Android
# non aggiorna un'app firmata con una chiave diversa: va prima disinstallata).
# Il prodotto è CARTELLA/corelink-VERSIONE.apk.
set -euo pipefail
qui=$(cd "$(dirname "$0")" && pwd)
versione="${1:-0.0.0}" dest="${2:-$qui/../dist}"
[[ "$versione" =~ ^[0-9]+(\.[0-9]+){1,3}(-[a-z0-9]+)?$ ]] || { echo "versione non valida: $versione" >&2; exit 1; }
sdk="${ANDROID_HOME:?manca ANDROID_HOME}"
strumenti=$(find "$sdk/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -1)
jar="$sdk/platforms/android-34/android.jar"
if ! [ -f "$jar" ] || ! [ -x "$strumenti/aapt2" ]; then echo "SDK incompleto in $sdk" >&2; exit 1; fi
# il codice della versione cresce sempre: 2026.12.21 → 20261221
IFS=. read -r a b c _ <<<"${versione%%-*}"
codice=$((10#$a * 10000 + 10#${b:-0} * 100 + 10#${c:-0}))
[ "$codice" -gt 0 ] || codice=1
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/classi" "$t/dex" "$t/gen" "$t/assets" "$dest"
cp "$qui/../fonts/CoreHackMono.ttf" "$qui/../fonts/CoreHackMono-Bold.ttf" "$t/assets/"
"$strumenti/aapt2" compile --dir "$qui/res" -o "$t/res.zip"
"$strumenti/aapt2" link -I "$jar" --manifest "$qui/AndroidManifest.xml" -A "$t/assets" --java "$t/gen" \
    --version-code "$codice" --version-name "$versione" -o "$t/base.apk" "$t/res.zip"
find "$qui/src" "$t/gen" -name '*.java' > "$t/sorgenti"
javac -Xlint:all,-options,-serial,-deprecation -encoding UTF-8 -source 11 -target 11 -classpath "$jar" -d "$t/classi" "@$t/sorgenti"
find "$t/classi" -name '*.class' > "$t/lista"
"$strumenti/d8" --release --min-api 26 --lib "$jar" --output "$t/dex" "@$t/lista"
(cd "$t/dex" && zip -q "$t/base.apk" classes.dex)
"$strumenti/zipalign" -f 4 "$t/base.apk" "$t/allineato.apk"
if [ -n "${CHIAVE:-}" ]; then
    parola="file:${PAROLA:?con CHIAVE serve PAROLA}"
else
    echo "firma di prova: per distribuirla impostare CHIAVE e PAROLA" >&2
    CHIAVE="$t/prova.p12" parola="pass:provaprova"
    keytool -genkeypair -keystore "$CHIAVE" -storetype PKCS12 -storepass provaprova -alias corelink -keyalg RSA \
        -keysize 2048 -validity 10000 -dname "CN=Core:Link prova" >/dev/null 2>&1
fi
apk="$dest/corelink-$versione.apk"
"$strumenti/apksigner" sign --ks "$CHIAVE" --ks-pass "$parola" --ks-key-alias corelink --out "$apk" "$t/allineato.apk"
rm -f "$apk.idsig"
"$strumenti/apksigner" verify "$apk"
echo "$apk"
