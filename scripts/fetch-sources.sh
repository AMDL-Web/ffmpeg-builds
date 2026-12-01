#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../versions.env
source "$ROOT_DIR/versions.env"

OUT_DIR="${1:-$ROOT_DIR/sources}"
mkdir -p "$OUT_DIR"

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

fetch_one() {
  local name="$1" url="$2" want="$3"
  local dst="$OUT_DIR/$name"
  if [ -f "$dst" ] && [ "$(sha256_file "$dst")" = "$want" ]; then
    echo "cached: $name ($want)"
    return 0
  fi
  echo "downloading: $url"
  curl -fL --retry 5 --retry-delay 3 -o "$dst.tmp" "$url"
  local got
  got="$(sha256_file "$dst.tmp")"
  if [ "$got" != "$want" ]; then
    echo "SHA-256 mismatch for $name: got $got, want $want" >&2
    rm -f "$dst.tmp"
    exit 1
  fi
  mv "$dst.tmp" "$dst"
  printf '%s  %s\n' "$got" "$name" > "$dst.sha256"
  echo "verified: $name ($got)"
}

fetch_one "ffmpeg-${FFMPEG_VERSION}.tar.xz" "$FFMPEG_URL" "$FFMPEG_SHA256"
fetch_one "zlib-${ZLIB_VERSION}.tar.xz" "$ZLIB_URL" "$ZLIB_SHA256"
