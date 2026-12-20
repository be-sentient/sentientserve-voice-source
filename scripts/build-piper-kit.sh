#!/bin/bash
# build-piper-kit.sh: the voice kit for the app (SRV-7050, piece 1 of SRV-7046;
# besentient-os decision 1031). Builds Piper once, on the Mac that cuts
# releases, into the shape the app carries it in:
#
#   <dir>/Helpers/piper                               the program, its only library
#                                                     path @executable_path/../Frameworks
#   <dir>/Frameworks/libespeak-ng.1.dylib             GPL-3.0-or-later
#   <dir>/Frameworks/libpiper_phonemize.1.dylib
#   <dir>/Frameworks/libonnxruntime.1.14.1.dylib      Microsoft's own file
#   <dir>/Resources/piper/espeak-ng-data/             the pronunciation data, whole
#   <dir>/Resources/piper/STAMP                       one line: what it was built from
#   <dir>/sources/                                    the six archives as fetched
#   <dir>/MANIFEST.sha256                             every file above, by sha256
#
# The places are the bundle's (shared-fixtures/piper-kit/layout.txt, under
# Contents/); scripts/stage-piper-kit.sh copies them into the app under build.
#
#   scripts/build-piper-kit.sh <dir>            build a kit into <dir>
#   scripts/build-piper-kit.sh --ensure <dir>   the kit at <dir> if it verifies,
#                                               else build one
#
# Either way the kit's absolute path is the one line on stdout; everything
# else goes to stderr.
#
# Six inputs, each held to a sha256 BEFORE anything is configured, compiled or
# run: the two source trees by bootstrap.sh's own pins (read from it by sed, so
# there is one place), and the four the trees would otherwise download during
# the build, pinned below. Each tree's CMakeLists must name exactly these four,
# or nothing is built. cmake is then told where every input is, and runs with
# the network shut (sandbox-exec), so it downloads nothing. The licence texts
# in THIRD_PARTY_LICENSES must equal the ones in the archives, and the notice
# of nlohmann/json (compiled into piper from the header json.hpp, which is never
# shipped) must carry that header's copyright lines, or nothing is
# built. Every Mach-O file is signed ad hoc WITHOUT the hardened runtime (an ad
# hoc program with it cannot load ad hoc libraries); the stager signs them
# again for the app. The proof: the kit made read only, one synthesis through
# --json-input with --espeak_data, a WAV back, the manifest still true after.
# The voice for the proof comes by bootstrap.sh's voice pins into <dir>.voice,
# beside the kit and never in it. Built in a work folder beside <dir> and moved
# into place only when proved: a red step leaves an earlier kit as it was.
#
# Nothing here is committed, uploaded or published. bootstrap.sh's own build
# (the road for a Mac with no kit) is not touched.
#
# PIPER_KIT_JOBS sets the build's parallel jobs (default: the Mac's processors).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BOOTSTRAP="$SCRIPT_DIR/bootstrap.sh"
LICENSES_DIR="$REPO_DIR/THIRD_PARTY_LICENSES"
PROJECT_YML="$REPO_DIR/project.yml"

# ---- the four pins this script adds (first seen 2026-12-18 on the M5) ------
# The inputs piper-phonemize ba3cc06c and piper 38917ffd name in their own
# CMakeLists, at the addresses those files name.
ESPEAK_NG_COMMIT="0f65aa301e0d6bae5e172cc74197d32a6182200f"
ESPEAK_NG_SHA256="150fc955926a084a77ebe25c9e8287bde2e2a17bbf9b23a25c147b556837949f"
ONNXRUNTIME_VERSION="1.14.1"
ONNXRUNTIME_SHA256="ed75ab93a7950cece7f9f3b2d97507479c359a083f67772ee527c94d0e5cd83c"
FMT_VERSION="10.0.0"
FMT_SHA256="5bf4d5358301fdf3bd100c01b9d4c1fbb2091dc2267fb4fa6d7cd522b3e47179"
SPDLOG_VERSION="1.12.0"
SPDLOG_SHA256="6174bf8885287422a6c6a0312eb8a30e8d22bcfcee7c48a6d02d1835d7769232"

# Each licence text in THIRD_PARTY_LICENSES that must equal its archive's:
# "<file in THIRD_PARTY_LICENSES> <archive> <path inside the archive's folder>".
LICENSE_TEXTS=(
  "piper-MIT.txt piper LICENSE.md"
  "piper-phonemize-MIT.txt phonemize LICENSE.md"
  "piper-phonemize-uni-algo.txt phonemize licenses/uni-algo/LICENSE.md"
  "espeak-ng-GPL-3.0.txt espeak COPYING"
  "espeak-ng-Apache-2.0.txt espeak COPYING.APACHE"
  "espeak-ng-BSD-2-Clause.txt espeak COPYING.BSD2"
  "espeak-ng-Unicode.txt espeak COPYING.UCD"
  "onnxruntime-MIT.txt onnxruntime LICENSE"
  "onnxruntime-ThirdPartyNotices.txt onnxruntime ThirdPartyNotices.txt"
  "fmt-MIT.txt fmt LICENSE.rst"
  "spdlog-MIT.txt spdlog LICENSE"
  "spdlog-bundled-fmt-MIT.txt spdlog include/spdlog/fmt/bundled/fmt.license.rst"
)

say() { printf "==> %s\n" "$*" >&2; }
die() { printf "xx %s\n" "$*" >&2; exit 1; }

ENSURE=0
if [ "${1:-}" = "--ensure" ]; then ENSURE=1; shift; fi
[ $# -eq 1 ] && [ -n "$1" ] || die "usage: build-piper-kit.sh [--ensure] <dir>"
mkdir -p "$(dirname "$1")"
KIT="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
VOICE_CACHE="$KIT.voice"

# pin <name>: NAME="..." from bootstrap.sh, set exactly once there, or a refusal.
pin() {
  local v
  v="$(sed -n "s/^$1=\"\(.*\)\"\$/\1/p" "$BOOTSTRAP")"
  [ -n "$v" ] && [ "$(printf '%s\n' "$v" | wc -l | tr -d ' ')" = 1 ] \
    || die "bootstrap.sh does not set $1 exactly once, so the kit has no pin for it"
  printf '%s' "$v"
}
PIPER_TAG="$(pin PIPER_TAG)"
PIPER_COMMIT="$(pin PIPER_COMMIT)"
PIPER_SHA256="$(pin PIPER_SHA256)"
PHONEMIZE_COMMIT="$(pin PHONEMIZE_COMMIT)"
PHONEMIZE_SHA256="$(pin PHONEMIZE_SHA256)"
VOICE_NAME="$(pin VOICE_NAME)"
VOICE_URL="$(pin VOICE_URL)"
VOICE_ONNX_SHA256="$(pin VOICE_ONNX_SHA256)"
VOICE_JSON_SHA256="$(pin VOICE_JSON_SHA256)"

# The app's own macOS floor (project.yml), so the kit loads on every Mac the
# app runs on; a default build would require the building Mac's own version.
MACOS_FLOOR="$(sed -n '/^  deploymentTarget:/,/^  [^ ]/s/^    macOS: "\(.*\)"$/\1/p' "$PROJECT_YML")"
[ -n "$MACOS_FLOOR" ] || die "project.yml names no macOS deploymentTarget, so the kit has no floor to build for"

STAMP="piper $PIPER_TAG $PIPER_COMMIT phonemize $PHONEMIZE_COMMIT espeak-ng $ESPEAK_NG_COMMIT onnxruntime $ONNXRUNTIME_VERSION fmt $FMT_VERSION spdlog $SPDLOG_VERSION macos $MACOS_FLOOR"

# The six archives: "<name in sources/> <sha256> <address>".
ORT_NAME="onnxruntime-osx-arm64-$ONNXRUNTIME_VERSION"
SOURCES=(
  "piper-phonemize-$PHONEMIZE_COMMIT.tar.gz $PHONEMIZE_SHA256 https://codeload.github.com/rhasspy/piper-phonemize/tar.gz/$PHONEMIZE_COMMIT"
  "piper-$PIPER_COMMIT.tar.gz $PIPER_SHA256 https://codeload.github.com/rhasspy/piper/tar.gz/$PIPER_COMMIT"
  "espeak-ng-$ESPEAK_NG_COMMIT.zip $ESPEAK_NG_SHA256 https://github.com/rhasspy/espeak-ng/archive/$ESPEAK_NG_COMMIT.zip"
  "$ORT_NAME.tgz $ONNXRUNTIME_SHA256 https://github.com/microsoft/onnxruntime/releases/download/v$ONNXRUNTIME_VERSION/$ORT_NAME.tgz"
  "fmt-$FMT_VERSION.zip $FMT_SHA256 https://github.com/fmtlib/fmt/archive/refs/tags/$FMT_VERSION.zip"
  "spdlog-$SPDLOG_VERSION.zip $SPDLOG_SHA256 https://github.com/gabime/spdlog/archive/refs/tags/v$SPDLOG_VERSION.zip"
)

# The kit's files, by the bundle's places (shared-fixtures/piper-kit/layout.txt).
HELPER="Helpers/piper"
LIBS="Frameworks/libespeak-ng.1.dylib Frameworks/libpiper_phonemize.1.dylib Frameworks/libonnxruntime.$ONNXRUNTIME_VERSION.dylib"
DATA="Resources/piper/espeak-ng-data"
STAMP_FILE="Resources/piper/STAMP"

sha_of() { shasum -a 256 "$1" | cut -d' ' -f1; }

# manifest_ok <kit>: MANIFEST.sha256 lists every file in the kit and nothing
# else, each at its sha256, and the kit holds no link.
manifest_ok() {
  local k="$1" listed actual
  [ -f "$k/MANIFEST.sha256" ] || return 1
  [ -z "$(find "$k" -type l)" ] || return 1
  (cd "$k" && shasum -a 256 -c --quiet MANIFEST.sha256 >/dev/null 2>&1) || return 1
  listed="$(sed 's/^[0-9a-f]\{64\}  //' "$k/MANIFEST.sha256" | LC_ALL=C sort)"
  actual="$(cd "$k" && find . -type f ! -path ./MANIFEST.sha256 | sed 's|^\./||' | LC_ALL=C sort)"
  [ "$listed" = "$actual" ]
}

write_manifest() { # written beside the kit first, so the listing never sees it
  (cd "$1" && find . -type f ! -path ./MANIFEST.sha256 | sed 's|^\./||' | LC_ALL=C sort \
    | tr '\n' '\0' | xargs -0 shasum -a 256) >"$1.manifest.tmp"
  mv "$1.manifest.tmp" "$1/MANIFEST.sha256"
}

# kit_ok <kit>: its stamp is this script's, its manifest verifies, and its six
# sources hash to their pins.
kit_ok() {
  local k="$1" row name sha
  [ "$(cat "$k/$STAMP_FILE" 2>/dev/null)" = "$STAMP" ] || return 1
  manifest_ok "$k" || return 1
  for row in "${SOURCES[@]}"; do
    set -- $row; name="$1"; sha="$2"
    [ -f "$k/sources/$name" ] && [ "$(sha_of "$k/sources/$name")" = "$sha" ] || return 1
  done
}

if [ "$ENSURE" = 1 ] && kit_ok "$KIT"; then
  say "The Piper kit at $KIT verifies (stamp, manifest, sources); nothing built"
  printf '%s\n' "$KIT"
  exit 0
fi

for tool in curl shasum tar unzip cmake sandbox-exec codesign install_name_tool otool; do
  command -v "$tool" >/dev/null 2>&1 || die "$tool is not on this Mac, so the Piper kit cannot be built (cmake comes from Homebrew: brew install cmake)"
done
JOBS="${PIPER_KIT_JOBS:-$(sysctl -n hw.ncpu 2>/dev/null || echo 4)}"
NO_NETWORK='(version 1)(allow default)(deny network*)'
STARTED="$(date +%s)"

WORK="$(mktemp -d "$(dirname "$KIT")/.piper-kit-work.XXXXXX")"
LOG="$KIT.build.log"
: >"$LOG"
fail() {
  chmod -R u+w "$WORK" 2>/dev/null || true
  rm -rf "$WORK"
  die "$* The kit was not built; any earlier kit at $KIT is untouched. Build log: $LOG"
}

# ---- 1. fetch the six, each to its pin, before anything else ----------------
mkdir -p "$WORK/sources" "$WORK/src"
for row in "${SOURCES[@]}"; do
  set -- $row
  say "Fetching $3"
  curl -fsSL --retry 2 -o "$WORK/sources/$1" "$3" || fail "Could not download $3."
  got="$(sha_of "$WORK/sources/$1")"
  [ "$got" = "$2" ] || fail "$3 has sha256 $got, not the pinned $2."
done

# ---- 2. unpack, and read the trees' own pins and the licence texts ----------
for row in "${SOURCES[@]}"; do
  set -- $row
  case "$1" in
    *.zip) unzip -q "$WORK/sources/$1" -d "$WORK/src" ;;
    *) tar -xzf "$WORK/sources/$1" -C "$WORK/src" ;;
  esac || fail "Could not unpack $1."
done
PP_SRC="$WORK/src/piper-phonemize-$PHONEMIZE_COMMIT"
PIPER_SRC="$WORK/src/piper-$PIPER_COMMIT"
ESPEAK_SRC="$WORK/src/espeak-ng-$ESPEAK_NG_COMMIT"
ORT_DIR="$WORK/src/$ORT_NAME"
FMT_SRC="$WORK/src/fmt-$FMT_VERSION"
SPDLOG_SRC="$WORK/src/spdlog-$SPDLOG_VERSION"
for d in "$PP_SRC" "$PIPER_SRC" "$ESPEAK_SRC" "$ORT_DIR" "$FMT_SRC" "$SPDLOG_SRC"; do
  [ -d "$d" ] || fail "An archive did not unpack to $(basename "$d")."
done

names_only() { # names_only <file> <fixed text> <pattern of any such line>
  grep -qF "$2" "$1" && ! grep -E "$3" "$1" | grep -vqF "$2"
}
names_only "$PP_SRC/CMakeLists.txt" "rhasspy/espeak-ng/archive/$ESPEAK_NG_COMMIT.zip" 'rhasspy/espeak-ng/archive/' \
  || fail "piper-phonemize's CMakeLists names another espeak-ng than $ESPEAK_NG_COMMIT."
names_only "$PP_SRC/CMakeLists.txt" "set(ONNXRUNTIME_VERSION \"$ONNXRUNTIME_VERSION\")" 'set\(ONNXRUNTIME_VERSION ' \
  || fail "piper-phonemize's CMakeLists names another onnxruntime than $ONNXRUNTIME_VERSION."
names_only "$PIPER_SRC/CMakeLists.txt" "set(FMT_VERSION \"$FMT_VERSION\")" 'set\(FMT_VERSION ' \
  || fail "piper's CMakeLists names another fmt than $FMT_VERSION."
names_only "$PIPER_SRC/CMakeLists.txt" "set(SPDLOG_VERSION \"$SPDLOG_VERSION\")" 'set\(SPDLOG_VERSION ' \
  || fail "piper's CMakeLists names another spdlog than $SPDLOG_VERSION."

for row in "${LICENSE_TEXTS[@]}"; do
  set -- $row
  case "$2" in
    piper) src="$PIPER_SRC" ;; phonemize) src="$PP_SRC" ;; espeak) src="$ESPEAK_SRC" ;;
    onnxruntime) src="$ORT_DIR" ;; fmt) src="$FMT_SRC" ;; spdlog) src="$SPDLOG_SRC" ;;
    *) fail "LICENSE_TEXTS names an archive it does not know, $2." ;;
  esac
  [ -f "$LICENSES_DIR/$1" ] || fail "THIRD_PARTY_LICENSES/$1 is missing."
  cmp -s "$LICENSES_DIR/$1" "$src/$3" || fail "THIRD_PARTY_LICENSES/$1 differs from $3 in its archive."
done

# nlohmann/json is compiled into piper (piper.cpp includes json.hpp), and the
# header that carries its MIT notice is never shipped, so the notice travels
# in NLOHMANN_TEXT: every notice line of the header, its MIT copyright line,
# then the permission text exactly as piper's own LICENSE.md words it.
NLOHMANN_TEXT="nlohmann-json-MIT.txt"
JSON_HPP="$PIPER_SRC/src/cpp/json.hpp"
[ -f "$LICENSES_DIR/$NLOHMANN_TEXT" ] || fail "THIRD_PARTY_LICENSES/$NLOHMANN_TEXT is missing."
[ -f "$JSON_HPP" ] || fail "The piper tree has no src/cpp/json.hpp to check THIRD_PARTY_LICENSES/$NLOHMANN_TEXT against."
json_lines="$(sed -n 's|^// \(SPDX-FileCopyrightText: .*\)$|\1|p' "$JSON_HPP" | sort -u)"
[ -n "$json_lines" ] || fail "json.hpp in the piper tree carries no copyright line to check THIRD_PARTY_LICENSES/$NLOHMANN_TEXT against."
while IFS= read -r line; do
  grep -qxF "$line" "$LICENSES_DIR/$NLOHMANN_TEXT" \
    || fail "THIRD_PARTY_LICENSES/$NLOHMANN_TEXT does not carry json.hpp's line \"$line\"."
done <<<"$json_lines"
json_owner="$(sed -n '1,/^\/\/ SPDX-FileCopyrightText: /s|^// SPDX-FileCopyrightText: \(.*\) <.*>$|\1|p' "$JSON_HPP")"
grep -qxF "Copyright (c) $json_owner" "$LICENSES_DIR/$NLOHMANN_TEXT" \
  || fail "THIRD_PARTY_LICENSES/$NLOHMANN_TEXT does not carry the line \"Copyright (c) $json_owner\" from json.hpp."
cmp -s <(sed -n '/^Permission is hereby granted/,$p' "$PIPER_SRC/LICENSE.md") \
       <(sed -n '/^Permission is hereby granted/,$p' "$LICENSES_DIR/$NLOHMANN_TEXT") \
  || fail "THIRD_PARTY_LICENSES/$NLOHMANN_TEXT does not end in the MIT permission text of piper's LICENSE.md."

# ---- 3. build, the network shut, every input named --------------------------
COMMON=(-DCMAKE_BUILD_TYPE=Release "-DCMAKE_OSX_DEPLOYMENT_TARGET=$MACOS_FLOOR" -DCMAKE_OSX_ARCHITECTURES=arm64
        -DFETCHCONTENT_FULLY_DISCONNECTED=ON)
build() { # build <name> <source> <prefix> [cmake -D settings...]; --target piper for piper
  local name="$1" src="$2" prefix="$3"; shift 3
  local b="$WORK/build-$name" target=()
  [ "$name" = piper ] && target=(--target piper)
  say "Building $name"
  (cd "$WORK" \
    && sandbox-exec -p "$NO_NETWORK" cmake -S "$src" -B "$b" "${COMMON[@]}" "-DCMAKE_INSTALL_PREFIX=$prefix" "$@" \
    && sandbox-exec -p "$NO_NETWORK" cmake --build "$b" --config Release -j "$JOBS" ${target[@]+"${target[@]}"} \
    && sandbox-exec -p "$NO_NETWORK" cmake --install "$b") >>"$LOG" 2>&1 \
    || { tail -20 "$LOG" >&2; fail "$name did not build (the last lines of its log are above)."; }
}
EI="$WORK/i-espeak-ng"; FI="$WORK/i-fmt"; SI="$WORK/i-spdlog"; PI="$WORK/i-phonemize"; TI="$WORK/i-piper"
# espeak-ng with piper-phonemize's ten settings (its CMakeLists, the espeak
# ExternalProject). SONIC_LIB and SONIC_INC are named so espeak-ng's own
# CMakeLists does not fetch sonic by git; with USE_LIBSONIC off it is never used.
build espeak-ng "$ESPEAK_SRC" "$EI" \
  -DUSE_ASYNC:BOOL=OFF -DBUILD_SHARED_LIBS:BOOL=ON -DUSE_MBROLA:BOOL=OFF -DUSE_LIBSONIC:BOOL=OFF \
  -DUSE_LIBPCAUDIO:BOOL=OFF -DUSE_KLATT:BOOL=OFF -DUSE_SPEECHPLAYER:BOOL=OFF -DEXTRA_cmn:BOOL=ON \
  -DEXTRA_ru:BOOL=ON -DCMAKE_C_FLAGS=-D_FILE_OFFSET_BITS=64 \
  -DSONIC_LIB=unused-USE_LIBSONIC-is-off -DSONIC_INC=unused-USE_LIBSONIC-is-off
build fmt "$FMT_SRC" "$FI" -DFMT_TEST:BOOL=OFF
build spdlog "$SPDLOG_SRC" "$SI"
build piper-phonemize "$PP_SRC" "$PI" "-DESPEAK_NG_DIR=$EI" "-DONNXRUNTIME_DIR=$ORT_DIR"
build piper "$PIPER_SRC" "$TI" "-DPIPER_PHONEMIZE_DIR=$PI" "-DFMT_DIR=$FI" "-DSPDLOG_DIR=$SI"

# ---- 4. lay the kit out in the bundle's places ------------------------------
K="$WORK/kit"
mkdir -p "$K/Helpers" "$K/Frameworks" "$K/Resources/piper"
cp "$TI/piper" "$K/$HELPER" || fail "piper's install holds no program."
cp -L "$EI/lib/libespeak-ng.1.dylib" "$K/Frameworks/" || fail "espeak-ng's install holds no libespeak-ng.1.dylib."
cp -L "$PI/lib/libpiper_phonemize.1.dylib" "$K/Frameworks/" || fail "piper-phonemize's install holds no libpiper_phonemize.1.dylib."
cp -L "$ORT_DIR/lib/libonnxruntime.$ONNXRUNTIME_VERSION.dylib" "$K/Frameworks/" || fail "onnxruntime's archive holds no library."
cp -RL "$EI/share/espeak-ng-data" "$K/$DATA" || fail "espeak-ng's install holds no espeak-ng-data."
chmod -R u+w "$K"
chmod 755 "$K/$HELPER"

# The program's one library path: any it was built with goes, ../Frameworks comes.
otool -l "$K/$HELPER" | awk '/cmd LC_RPATH/{getline; getline; print $2}' | while IFS= read -r rp; do
  [ -n "$rp" ] && install_name_tool -delete_rpath "$rp" "$K/$HELPER"
done || fail "Could not clear piper's library paths."
install_name_tool -add_rpath @executable_path/../Frameworks "$K/$HELPER" 2>>"$LOG" || fail "Could not set piper's library path."
RPATHS="$(otool -l "$K/$HELPER" | awk '/cmd LC_RPATH/{getline; getline; print $2}')"
[ "$RPATHS" = "@executable_path/../Frameworks" ] || fail "piper's library paths read '$RPATHS', not @executable_path/../Frameworks alone."

# Ad hoc, and never the hardened runtime: an ad hoc program with it cannot load
# ad hoc libraries ("different Team IDs"). The libraries first, then the program.
for f in $LIBS "$HELPER"; do
  codesign --force -s - "$K/$f" >>"$LOG" 2>&1 || fail "Could not sign $f."
done

for unwanted in libtashkeel_model.ort piper_phonemize espeak-ng pkgconfig '*.dSYM' '*.a' '*.h' '*.hpp' '*.pc'; do
  [ -z "$(find "$K" -name "$unwanted")" ] || fail "The kit holds $unwanted, which it never carries."
done
[ -z "$(find "$K" -type l)" ] || fail "The kit holds a link; it carries real files only."

printf '%s\n' "$STAMP" >"$K/$STAMP_FILE"
mv "$WORK/sources" "$K/sources"
write_manifest "$K"

# ---- 5. the voice for the proof, in its cache beside the kit ----------------
mkdir -p "$VOICE_CACHE"
for pair in "$VOICE_NAME.onnx $VOICE_ONNX_SHA256" "$VOICE_NAME.onnx.json $VOICE_JSON_SHA256"; do
  set -- $pair
  if [ ! -f "$VOICE_CACHE/$1" ] || [ "$(sha_of "$VOICE_CACHE/$1")" != "$2" ]; then
    say "Fetching $VOICE_URL/$1 for the proof"
    curl -fsSL --retry 2 -o "$WORK/$1" "$VOICE_URL/$1" || fail "Could not download $VOICE_URL/$1."
    [ "$(sha_of "$WORK/$1")" = "$2" ] || fail "$VOICE_URL/$1 does not hash to bootstrap.sh's pin."
    mv "$WORK/$1" "$VOICE_CACHE/$1"
  fi
done

# ---- 6. the proof: read only, one synthesis from the kit's own places -------
say "Proving the kit: one synthesis through --json-input from $HELPER, the kit read only"
chmod -R a-w "$K"
PROOF_START="$(date +%s)"
printf '{"text": "Ready.", "output_file": "%s"}\n' "$WORK/proof.wav" \
  | "$K/$HELPER" --model "$VOICE_CACHE/$VOICE_NAME.onnx" --json-input --espeak_data "$K/$DATA" >"$WORK/proof.log" 2>&1 \
  || { chmod -R u+w "$K"; tail -5 "$WORK/proof.log" >&2; fail "Piper did not run from the kit."; }
PROOF_END="$(date +%s)"
chmod -R u+w "$K"
[ "$(head -c 4 "$WORK/proof.wav" 2>/dev/null)" = "RIFF" ] \
  && [ "$(dd if="$WORK/proof.wav" bs=1 skip=8 count=4 2>/dev/null)" = "WAVE" ] \
  || { tail -5 "$WORK/proof.log" >&2; fail "Piper ran from the kit but wrote no WAV."; }
manifest_ok "$K" || fail "The kit changed while Piper ran from it."
WAV_BYTES="$(wc -c <"$WORK/proof.wav" | tr -d ' ')"

# ---- 7. into place -----------------------------------------------------------
if [ -e "$KIT" ]; then chmod -R u+w "$KIT" 2>/dev/null || true; rm -rf "$KIT"; fi
mv "$K" "$KIT" || fail "Could not move the kit into $KIT."
rm -rf "$WORK"
say "PIPER KIT PROVED: a $WAV_BYTES byte WAV from $KIT/$HELPER in $((PROOF_END - PROOF_START)) s, the kit read only; built in $(( $(date +%s) - STARTED )) s with $JOBS jobs"
say "Stamp: $STAMP"
printf '%s\n' "$KIT"
