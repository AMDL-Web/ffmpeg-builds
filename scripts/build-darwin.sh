#!/usr/bin/env bash
set -euo pipefail

# Build a portable LGPL macOS ffmpeg binary for arm64 or amd64.
# Uses only Apple SDK system libraries (/usr/lib/* and /System/Library/*).

ARCH_GO="${1:?usage: build-darwin.sh <arm64|amd64> [sources_dir] [dist_dir]}"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../versions.env
source "$ROOT_DIR/versions.env"
# shellcheck source=configure-flags.sh
source "$ROOT_DIR/scripts/configure-flags.sh"

case "$ARCH_GO" in
  arm64)
    FF_ARCH="arm64"
    CLANG_ARCH="arm64"
    ;;
  amd64)
    FF_ARCH="x86_64"
    CLANG_ARCH="x86_64"
    ;;
  *)
    echo "unsupported darwin arch: $ARCH_GO" >&2
    exit 1
    ;;
esac

SRC_DIR="${2:-$ROOT_DIR/sources}"
OUT_DIR="${3:-$ROOT_DIR/dist}"
mkdir -p "$OUT_DIR"
SRC_DIR="$(cd "$SRC_DIR" && pwd)"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

PREFIX="$WORK_DIR/prefix"
mkdir -p "$PREFIX"

SDKROOT="$(xcrun --show-sdk-path)"
JOBS="$(sysctl -n hw.ncpu 2>/dev/null || echo 4)"

echo "==> Building portable LGPL FFmpeg ${FFMPEG_VERSION} (darwin-${ARCH_GO}, min macOS ${MACOSX_DEPLOYMENT_TARGET})"
tar -xJf "$SRC_DIR/ffmpeg-${FFMPEG_VERSION}.tar.xz" -C "$WORK_DIR"
FF_SRC="$WORK_DIR/ffmpeg-${FFMPEG_VERSION}"

export PKG_CONFIG=false
unset PKG_CONFIG_PATH
export MACOSX_DEPLOYMENT_TARGET

COMMON_C="-O2 -arch ${CLANG_ARCH} -isysroot ${SDKROOT} -mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}"
COMMON_LD="-arch ${CLANG_ARCH} -isysroot ${SDKROOT} -mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}"

(
  cd "$FF_SRC"
  ./configure \
    "${FFMPEG_COMMON_FLAGS[@]}" \
    --prefix="$PREFIX" \
    --arch="$FF_ARCH" \
    --target-os=darwin \
    --enable-pthreads \
    --cc="clang" \
    --extra-cflags="$COMMON_C" \
    --extra-ldflags="$COMMON_LD"
  make -j"$JOBS" ffmpeg
)

BIN="$FF_SRC/ffmpeg"
strip -x "$BIN"
codesign --force --sign - "$BIN"

echo "==> Verifying Mach-O architecture, dylib links, minos, and ad-hoc signature"
file "$BIN"
if ! lipo -archs "$BIN" | grep -qx "$CLANG_ARCH"; then
  echo "ERROR: expected arch $CLANG_ARCH, got $(lipo -archs "$BIN")" >&2
  exit 1
fi

DYLIBS="$(otool -L "$BIN" | tail -n +2 | awk '{print $1}')"
echo "$DYLIBS"
while IFS= read -r lib; do
  [ -z "$lib" ] && continue
  case "$lib" in
    /usr/lib/*|/System/Library/*)
      ;;
    *)
      echo "ERROR: non-system dylib linked in darwin-${ARCH_GO} ffmpeg: $lib" >&2
      exit 1
      ;;
  esac
done <<< "$DYLIBS"

VTOOL_OUT="$(vtool -show-build "$BIN")"
echo "$VTOOL_OUT"
if ! echo "$VTOOL_OUT" | grep -q "minos ${MACOSX_DEPLOYMENT_TARGET}"; then
  echo "ERROR: expected minos ${MACOSX_DEPLOYMENT_TARGET}" >&2
  exit 1
fi

codesign --verify --strict --verbose=2 "$BIN"

STAGE="$WORK_DIR/stage"
mkdir -p "$STAGE"
cp "$BIN" "$STAGE/ffmpeg"
chmod 0755 "$STAGE/ffmpeg"
cp "$FF_SRC/COPYING.LGPLv2.1" "$STAGE/COPYING.LGPLv2.1"
cat > "$STAGE/BUILD_INFO.txt" <<EOF
project=AMDL-Web/ffmpeg-builds
platform=darwin-${ARCH_GO}
ffmpeg_version=${FFMPEG_VERSION}
ffmpeg_sha256=${FFMPEG_SHA256}
macosx_deployment_target=${MACOSX_DEPLOYMENT_TARGET}
license=LGPL-2.1-or-later
git_sha=${GITHUB_SHA:-local}
configure_flags=${FFMPEG_COMMON_FLAGS[*]} --arch=${FF_ARCH} --target-os=darwin --enable-pthreads
EOF

ASSET="ffmpeg-${FFMPEG_VERSION}-darwin-${ARCH_GO}.zip"
(
  cd "$STAGE"
  zip -9 -q "$OUT_DIR/$ASSET" ffmpeg COPYING.LGPLv2.1 BUILD_INFO.txt
)
(
  cd "$OUT_DIR"
  shasum -a 256 "$ASSET" > "$ASSET.sha256"
  ls -lh "$ASSET"
  cat "$ASSET.sha256"
)
