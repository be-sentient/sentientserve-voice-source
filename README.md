# SentientServe voice source

The complete source code of the voice program that SentientServe for the Mac carries.

SentientServe carries a ready built Piper, the program that turns text into speech,
with three libraries and its pronunciation data. One of those libraries is espeak-ng,
under the GNU General Public License, version 3 or later. Anyone who has the app may
have the complete source code of that program and its libraries, and may copy, change
and pass on the espeak-ng part under its licence. This repository is where it is kept.

## What is here

- `sources/`: the six source archives, exactly as fetched. Nothing in them is changed.
- `scripts/build-piper-kit.sh`: the script that checks each archive against its sha256
  and builds the program from them.
- `licenses/`: the licence texts of each part.
- `SHA256SUMS`: the sha256 of each archive.

## The six archives

| Archive | What | Licence | Fetched from |
| --- | --- | --- | --- |
| `piper-38917ffd8c0e219c6581d73e07b30ef1d572fce1.tar.gz` | piper 2023.11.14-2 | MIT | https://codeload.github.com/rhasspy/piper/tar.gz/38917ffd8c0e219c6581d73e07b30ef1d572fce1 |
| `piper-phonemize-ba3cc06c5248215928821f1393b2b854a936991a.tar.gz` | piper-phonemize | MIT | https://codeload.github.com/rhasspy/piper-phonemize/tar.gz/ba3cc06c5248215928821f1393b2b854a936991a |
| `espeak-ng-0f65aa301e0d6bae5e172cc74197d32a6182200f.zip` | espeak-ng, rhasspy's fork | GPL-3.0-or-later, with smaller parts under Apache 2.0, BSD and the Unicode terms | https://github.com/rhasspy/espeak-ng/archive/0f65aa301e0d6bae5e172cc74197d32a6182200f.zip |
| `onnxruntime-osx-arm64-1.14.1.tgz` | onnxruntime 1.14.1 for macOS arm64, Microsoft's ready built library | MIT | https://github.com/microsoft/onnxruntime/releases/download/v1.14.1/onnxruntime-osx-arm64-1.14.1.tgz |
| `fmt-10.0.0.zip` | fmt 10.0.0 | MIT | https://github.com/fmtlib/fmt/archive/refs/tags/10.0.0.zip |
| `spdlog-1.12.0.zip` | spdlog 1.12.0 | MIT | https://github.com/gabime/spdlog/archive/refs/tags/v1.12.0.zip |

Check them with `shasum -a 256 -c SHA256SUMS`.

The two upstream repositories of rhasspy are archived, so this place, and not theirs,
is the one the app names.
