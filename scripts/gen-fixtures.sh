#!/usr/bin/env bash
set -euo pipefail

# Generate fixed test fixtures using full system ffmpeg so that each platform's
# slim ffmpeg binary is tested exclusively on AMDL's real runtime invocations.

OUT_DIR="${1:?usage: gen-fixtures.sh <out_dir>}"
mkdir -p "$OUT_DIR"

echo "==> Generating audio/video fixtures with host ffmpeg"
ffmpeg -version | sed -n '1,2p'

# 1. Fragmented AAC-LC (44.1 kHz stereo, 2s)
ffmpeg -nostdin -y -v error \
  -f lavfi -i "sine=frequency=440:sample_rate=44100:duration=2" -ac 2 \
  -c:a aac -b:a 256k -movflags frag_keyframe+empty_moov \
  "$OUT_DIR/frag-aac.m4a"

# 2. Fragmented 24-bit/96 kHz ALAC with a partial final frame:
# 193536 samples at 96000 Hz = 2.016s = 47 * 4096 + 1024 samples.
# FFmpeg 7.0.2 dropped the partial trailing 1024 samples (~10.7ms-16ms short);
# FFmpeg 8.0.1+ preserves the exact 193536 sample duration.
ffmpeg -nostdin -y -v error \
  -f lavfi -i "sine=frequency=880:sample_rate=96000:duration=2.016" -ac 2 \
  -c:a alac -sample_fmt s32p -movflags frag_keyframe+empty_moov \
  "$OUT_DIR/frag-alac-96k.m4a"

# 3. Fragmented E-AC-3 (48 kHz 5.1, 2s)
ffmpeg -nostdin -y -v error \
  -f lavfi -i "sine=frequency=520:sample_rate=48000:duration=2" -ac 6 \
  -c:a eac3 -b:a 384k -f mp4 -movflags frag_keyframe+delay_moov \
  "$OUT_DIR/frag-eac3.m4a"

# 4. Fragmented AC-3 (48 kHz stereo, 2s)
ffmpeg -nostdin -y -v error \
  -f lavfi -i "sine=frequency=660:sample_rate=48000:duration=2" -ac 2 \
  -c:a ac3 -b:a 192k -f mp4 -movflags frag_keyframe+delay_moov \
  "$OUT_DIR/frag-ac3.m4a"

# 5. Cover images (JPEG & PNG)
ffmpeg -nostdin -y -v error -f lavfi -i "color=c=red:s=64x64:d=1" -frames:v 1 "$OUT_DIR/cover.jpg"
ffmpeg -nostdin -y -v error -f lavfi -i "color=c=blue:s=64x64:d=1" -frames:v 1 "$OUT_DIR/cover.png"

# 6. Tagged M4As with embedded JPEG and PNG cover art (attached_pic)
ffmpeg -nostdin -y -v error \
  -i "$OUT_DIR/frag-aac.m4a" -i "$OUT_DIR/cover.jpg" \
  -map 0:a -map 1:v -c:a copy -c:v copy -disposition:v:0 attached_pic \
  "$OUT_DIR/tagged-jpeg.m4a"

ffmpeg -nostdin -y -v error \
  -i "$OUT_DIR/frag-aac.m4a" -i "$OUT_DIR/cover.png" \
  -map 0:a -map 1:v -c:a copy -c:v copy -disposition:v:0 attached_pic \
  "$OUT_DIR/tagged-png.m4a"

rm -f "$OUT_DIR/cover.jpg" "$OUT_DIR/cover.png"

# 7. Motion cover clips: H.264 and HEVC (64x64, 1s, 10fps)
ffmpeg -nostdin -y -v error \
  -f lavfi -i "testsrc=size=64x64:rate=10:duration=1" \
  -c:v libx264 -pix_fmt yuv420p -movflags +faststart \
  "$OUT_DIR/motion-h264.mp4"

ffmpeg -nostdin -y -v error \
  -f lavfi -i "testsrc=size=64x64:rate=10:duration=1" \
  -c:v libx265 -tag:v hvc1 -pix_fmt yuv420p -movflags +faststart \
  "$OUT_DIR/motion-hevc.mp4"

ls -lh "$OUT_DIR"
