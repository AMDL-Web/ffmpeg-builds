#!/usr/bin/env bash
set -euo pipefail

# Build a fully static musl linux-amd64 ffmpeg binary (expected to run inside
# Alpine Linux with gcc, musl-dev, make, nasm, xz, zip, binutils, perl).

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
mkdir -p "$PREFIX"

JOBS="$(nproc 2>/dev/null || echo 4)"

echo "==> Building static zlib ${ZLIB_VERSION}"
tar -xJf "$SRC_DIR/zlib-${ZLIB_VERSION}.tar.xz" -C "$WORK_DIR"
(
  cd "$WORK_DIR/zlib-${ZLIB_VERSION}"
  ./configure --static --prefix="$PREFIX"
  make -j"$JOBS"
  make install
)

echo "==> Building static LGPL FFmpeg ${FFMPEG_VERSION} (linux-amd64)"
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
    --target-os=linux \
    --enable-pthreads \
    --extra-cflags="-O2 -I$PREFIX/include" \
    --extra-ldflags="-static -L$PREFIX/lib"
  make -j"$JOBS" ffmpeg
)

BIN="$FF_SRC/ffmpeg"
strip --strip-unneeded "$BIN"

echo "==> Verifying static ELF portability"
if readelf -l "$BIN" | grep -q 'INTERP'; then
  echo "ERROR: linux-amd64 binary has a dynamic ELF interpreter (PT_INTERP)" >&2
  readelf -l "$BIN" >&2
  exit 1
fi
if readelf -d "$BIN" 2>/dev/null | grep -q '(NEEDED)'; then
  echo "ERROR: linux-amd64 binary has dynamic NEEDED shared libraries" >&2
  readelf -d "$BIN" >&2
  exit 1
fi
file "$BIN"

STAGE="$WORK_DIR/stage"
mkdir -p "$STAGE"
cp "$BIN" "$STAGE/ffmpeg"
chmod 0755 "$STAGE/ffmpeg"
cp "$FF_SRC/COPYING.LGPLv2.1" "$STAGE/COPYING.LGPLv2.1"
cp "$WORK_DIR/zlib-${ZLIB_VERSION}/LICENSE" "$STAGE/LICENSE.zlib"
cat > "$STAGE/BUILD_INFO.txt" <<EOF
project=AMDL-Web/ffmpeg-builds
platform=linux-amd64
ffmpeg_version=${FFMPEG_VERSION}
ffmpeg_sha256=${FFMPEG_SHA256}
zlib_version=${ZLIB_VERSION}
zlib_sha256=${ZLIB_SHA256}
license=LGPL-2.1-or-later
git_sha=${GITHUB_SHA:-local}
configure_flags=${FFMPEG_COMMON_FLAGS[*]} --arch=x86_64 --target-os=linux --enable-pthreads
EOF

ASSET="ffmpeg-${FFMPEG_VERSION}-linux-amd64.zip"
(
  cd "$STAGE"
  zip -9 -q "$OUT_DIR/$ASSET" ffmpeg COPYING.LGPLv2.1 LICENSE.zlib BUILD_INFO.txt
)
(
  cd "$OUT_DIR"
  sha256sum "$ASSET" > "$ASSET.sha256"
  ls -lh "$ASSET"
  cat "$ASSET.sha256"
)
