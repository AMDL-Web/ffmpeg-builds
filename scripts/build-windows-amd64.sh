#!/usr/bin/env bash
set -euo pipefail

# Cross-compile a static windows-amd64 ffmpeg.exe on Linux with mingw-w64
# (requires mingw-w64, nasm, make, xz-utils, zip, perl).

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../versions.env
source "$ROOT_DIR/versions.env"
# shellcheck source=configure-flags.sh
source "$ROOT_DIR/scripts/configure-flags.sh"

SRC_DIR="${1:-$ROOT_DIR/sources}"
OUT_DIR="${2:-$ROOT_DIR/dist}"
mkdir -p "$OUT_DIR"
SRC_DIR="$(cd "$SRC_DIR" && pwd)"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

PREFIX="$WORK_DIR/prefix"
mkdir -p "$PREFIX/include" "$PREFIX/lib"

JOBS="$(nproc 2>/dev/null || echo 4)"
CROSS="x86_64-w64-mingw32-"

echo "==> Cross-compiling static zlib ${ZLIB_VERSION} (windows-amd64)"
tar -xJf "$SRC_DIR/zlib-${ZLIB_VERSION}.tar.xz" -C "$WORK_DIR"
(
  cd "$WORK_DIR/zlib-${ZLIB_VERSION}"
  make -f win32/Makefile.gcc PREFIX="$CROSS" -j"$JOBS" libz.a
  cp libz.a "$PREFIX/lib/libz.a"
  cp zlib.h zconf.h "$PREFIX/include/"
)

echo "==> Cross-compiling static LGPL FFmpeg ${FFMPEG_VERSION} (windows-amd64)"
tar -xJf "$SRC_DIR/ffmpeg-${FFMPEG_VERSION}.tar.xz" -C "$WORK_DIR"
FF_SRC="$WORK_DIR/ffmpeg-${FFMPEG_VERSION}"

export PKG_CONFIG=false
unset PKG_CONFIG_PATH

(
  cd "$FF_SRC"
  ./configure \
    "${FFMPEG_COMMON_FLAGS[@]}" \
    --prefix="$PREFIX" \
    --arch=x86_64 \
    --target-os=mingw32 \
    --cross-prefix="$CROSS" \
    --enable-w32threads \
    --extra-cflags="-O2 -I$PREFIX/include" \
    --extra-ldflags="-static -L$PREFIX/lib"
  make -j"$JOBS" ffmpeg.exe
)

BIN="$FF_SRC/ffmpeg.exe"
"${CROSS}strip" --strip-unneeded "$BIN"

echo "==> Verifying Windows PE imports"
IMPORTS="$("${CROSS}objdump" -p "$BIN" | awk '/DLL Name:/ {print tolower($3)}' | sort -u)"
echo "$IMPORTS"
while IFS= read -r dll; do
  [ -z "$dll" ] && continue
  case "$dll" in
    kernel32.dll|msvcrt.dll|user32.dll|advapi32.dll|bcrypt.dll|ole32.dll|shell32.dll|ws2_32.dll|api-ms-win-*.dll|ucrtbase.dll)
      ;;
    *)
      echo "ERROR: unexpected non-system DLL import in ffmpeg.exe: $dll" >&2
      exit 1
      ;;
  esac
done <<< "$IMPORTS"
file "$BIN"

STAGE="$WORK_DIR/stage"
mkdir -p "$STAGE"
cp "$BIN" "$STAGE/ffmpeg.exe"
cp "$FF_SRC/COPYING.LGPLv2.1" "$STAGE/COPYING.LGPLv2.1"
cp "$WORK_DIR/zlib-${ZLIB_VERSION}/LICENSE" "$STAGE/LICENSE.zlib"
cat > "$STAGE/BUILD_INFO.txt" <<EOF
project=AMDL-Web/ffmpeg-builds
platform=windows-amd64
ffmpeg_version=${FFMPEG_VERSION}
ffmpeg_sha256=${FFMPEG_SHA256}
zlib_version=${ZLIB_VERSION}
zlib_sha256=${ZLIB_SHA256}
license=LGPL-2.1-or-later
git_sha=${GITHUB_SHA:-local}
configure_flags=${FFMPEG_COMMON_FLAGS[*]} --arch=x86_64 --target-os=mingw32 --enable-w32threads
EOF

ASSET="ffmpeg-${FFMPEG_VERSION}-windows-amd64.zip"
(
  cd "$STAGE"
  zip -9 -q "$OUT_DIR/$ASSET" ffmpeg.exe COPYING.LGPLv2.1 LICENSE.zlib BUILD_INFO.txt
)
(
  cd "$OUT_DIR"
  sha256sum "$ASSET" > "$ASSET.sha256"
  ls -lh "$ASSET"
  cat "$ASSET.sha256"
)
