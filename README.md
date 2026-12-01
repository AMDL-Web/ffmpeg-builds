# AMDL FFmpeg Builds

Minimal, portable, **LGPL 2.1+** FFmpeg builds for [AMDL Desktop](https://github.com/AMDL-Web/apple-music-downloader).

## Why this repository exists

AMDL Desktop downloads FFmpeg on demand when the user's machine does not already have one, keeping the desktop installer and auto-update payloads small and avoiding GPL binary bundling.

Each release publishes:

- `ffmpeg-<version>-darwin-arm64.zip` — Apple Silicon macOS (min macOS 12.0, Apple system libraries only, ad-hoc signed)
- `ffmpeg-<version>-darwin-amd64.zip` — Intel macOS (min macOS 12.0, Apple system libraries only, ad-hoc signed)
- `ffmpeg-<version>-linux-amd64.zip` — Fully static musl ELF binary (zero dynamic library dependencies)
- `ffmpeg-<version>-windows-amd64.zip` — Static mingw-w64 PE binary (standard Windows system DLLs only)
- `manifest.json` and `SHA256SUMS`

## License & LGPL 2.1+ compliance

All binaries are built from unmodified upstream FFmpeg source with `--disable-gpl --disable-nonfree --disable-version3 --disable-everything` and an explicit whitelist of native LGPL components required by AMDL (`scripts/configure-flags.sh`).

Every GitHub Release includes:

- The exact unmodified upstream `ffmpeg-<version>.tar.xz` source archive
- The exact unmodified upstream `zlib-<version>.tar.xz` source archive (statically linked on Linux and Windows)
- `ffmpeg-builds-source.tar.gz` containing the exact build scripts, configure flags, and workflow used to produce the release
- `COPYING.LGPLv2.1`, `LICENSE.zlib` (Linux/Windows), and `BUILD_INFO.txt` inside each platform archive
