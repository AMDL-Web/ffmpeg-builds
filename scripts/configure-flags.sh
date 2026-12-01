#!/usr/bin/env bash
# Shared minimal LGPL 2.1+ FFmpeg configure flags for AMDL Desktop.
# Only enables the demuxers, muxers, decoders, encoders, parsers, BSFs,
# filters, and protocols actually used by AMDL's media pipeline and motion
# cover player. Zero GPL or non-free components are included.

FFMPEG_COMMON_FLAGS=(
  --disable-everything
  --disable-gpl
  --disable-nonfree
  --disable-version3
  --disable-doc
  --disable-ffplay
  --disable-ffprobe
  --disable-network
  --disable-autodetect
  --disable-debug
  --disable-shared
  --enable-static
  --enable-zlib

  # Protocols
  --enable-protocol=file
  --enable-protocol=pipe

  # Demuxers
  --enable-demuxer=mov
  --enable-demuxer=mpegts
  --enable-demuxer=aac
  --enable-demuxer=ac3
  --enable-demuxer=eac3

  # Muxers
  --enable-muxer=mp4
  --enable-muxer=ipod
  --enable-muxer=null
  --enable-muxer=rawvideo

  # Parsers
  --enable-parser=aac
  --enable-parser=aac_latm
  --enable-parser=ac3
  --enable-parser=h264
  --enable-parser=hevc
  --enable-parser=mjpeg
  --enable-parser=png

  # Decoders (audio + motion cover video + embedded cover art)
  --enable-decoder=alac
  --enable-decoder=aac
  --enable-decoder=aac_fixed
  --enable-decoder=eac3
  --enable-decoder=ac3
  --enable-decoder=pcm_s16le
  --enable-decoder=pcm_s24le
  --enable-decoder=pcm_s32le
  --enable-decoder=h264
  --enable-decoder=hevc
  --enable-decoder=mjpeg
  --enable-decoder=png

  # Encoders (integrity PCM + motion RGBA + null muxer attached_pic video)
  --enable-encoder=pcm_s16le
  --enable-encoder=rawvideo
  --enable-encoder=wrapped_avframe

  # Bitstream filters
  --enable-bsf=aac_adtstoasc
  --enable-bsf=h264_mp4toannexb
  --enable-bsf=hevc_mp4toannexb
  --enable-bsf=extract_extradata
  --enable-bsf=null

  # Filters (audio integrity resample + motion cover scale/RGBA)
  --enable-filter=scale
  --enable-filter=format
  --enable-filter=null
  --enable-filter=anull
  --enable-filter=aformat
  --enable-filter=aresample
  --enable-filter=asetpts
  --enable-filter=setpts
)
