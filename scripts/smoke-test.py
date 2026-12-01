#!/usr/bin/env python3
"""
End-to-end smoke test for the packaged slim LGPL FFmpeg ZIP.
Unpacks the final ZIP into a simulated user data directory and executes the
exact commands AMDL runs at runtime across Linux, macOS, and Windows.
"""

import argparse
import os
import platform
import shutil
import stat
import struct
import subprocess
import sys
import tempfile
import zipfile


def parse_mdhd_durations(mp4_bytes: bytes) -> list[tuple[int, int]]:
    """Return (timescale, duration) pairs from all mdhd boxes in an MP4."""
    results = []
    containers = {b"moov", b"trak", b"mdia", b"minf", b"stbl"}

    def walk(buf: memoryview, start: int, end: int) -> None:
        pos = start
        while pos + 8 <= end:
            size, btype = struct.unpack(">I4s", buf[pos : pos + 8])
            hdr = 8
            if size == 1:
                if pos + 16 > end:
                    break
                size = struct.unpack(">Q", buf[pos + 8 : pos + 16])[0]
                hdr = 16
            elif size == 0:
                size = end - pos
            if size < hdr or pos + size > end:
                break
            body_start = pos + hdr
            body_end = pos + size
            if btype in containers:
                walk(buf, body_start, body_end)
            elif btype == b"mdhd":
                version = buf[body_start]
                if version == 0 and body_end - body_start >= 20:
                    timescale, duration = struct.unpack(
                        ">II", buf[body_start + 12 : body_start + 20]
                    )
                    results.append((timescale, duration))
                elif version == 1 and body_end - body_start >= 32:
                    timescale, duration = struct.unpack(
                        ">IQ", buf[body_start + 20 : body_start + 32]
                    )
                    results.append((timescale, duration))
            pos += size

    walk(memoryview(mp4_bytes), 0, len(mp4_bytes))
    return results


def run_cmd(cmd: list[str], stdin_bytes: bytes | None = None, expect_empty_stderr: bool = False) -> subprocess.CompletedProcess:
    proc = subprocess.run(
        cmd,
        input=stdin_bytes,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        timeout=60,
    )
    if proc.returncode != 0:
        raise RuntimeError(
            f"command failed ({proc.returncode}): {' '.join(cmd)}\n"
            f"stderr:\n{proc.stderr.decode('utf-8', 'replace')}"
        )
    if expect_empty_stderr and proc.stderr.strip():
        raise RuntimeError(
            f"unexpected stderr from {' '.join(cmd)}:\n"
            f"{proc.stderr.decode('utf-8', 'replace')}"
        )
    return proc


def check_zip_and_unpack(zip_path: str, app_data_dir: str, is_windows: bool) -> str:
    expected_bin = "ffmpeg.exe" if is_windows else "ffmpeg"
    with zipfile.ZipFile(zip_path, "r") as zf:
        names = zf.namelist()
        if len(names) != len(set(names)):
            raise RuntimeError(f"duplicate entries in zip: {names}")
        for info in zf.infolist():
            mode = info.external_attr >> 16
            if stat.S_ISLNK(mode):
                raise RuntimeError(f"symlink entry forbidden in zip: {info.filename}")
            if info.filename.startswith("/") or ".." in info.filename.split("/"):
                raise RuntimeError(f"unsafe path in zip: {info.filename}")
        if expected_bin not in names:
            raise RuntimeError(f"missing {expected_bin} in zip: {names}")
        if "COPYING.LGPLv2.1" not in names:
            raise RuntimeError(f"missing COPYING.LGPLv2.1 in zip: {names}")
        zf.extractall(app_data_dir)

    bin_path = os.path.join(app_data_dir, expected_bin)
    if not is_windows:
        os.chmod(bin_path, 0o755)
    return bin_path


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--zip", required=True, help="Path to platform ffmpeg zip")
    parser.add_argument("--fixtures", required=True, help="Path to fixtures directory")
    parser.add_argument("--expected-version", required=True, help="Expected ffmpeg version string")
    args = parser.parse_args()

    is_windows = platform.system().lower() == "windows"

    # Simulate launching from a user application data directory (spaces included
    # to mirror '~/Library/Application Support/AMDL/ffmpeg/versions/...').
    base_tmp = tempfile.mkdtemp(prefix="amdl-ffmpeg-smoke-")
    try:
        app_data_dir = os.path.join(base_tmp, "Application Support", "AMDL", "ffmpeg", "versions", "test")
        work_dir = os.path.join(base_tmp, "work")
        os.makedirs(app_data_dir, exist_ok=True)
        os.makedirs(work_dir, exist_ok=True)

        ff = check_zip_and_unpack(args.zip, app_data_dir, is_windows)
        print(f"Unpacked binary: {ff}")

        # 1. Version and LGPL compliance check
        ver = run_cmd([ff, "-version"]).stdout.decode("utf-8", "replace")
        first_line = ver.splitlines()[0]
        print(f"Version line: {first_line}")
        parts = first_line.split()
        if len(parts) < 3 or parts[1] != "version" or parts[2] != args.expected_version:
            raise RuntimeError(f"version mismatch: got {first_line!r}, want {args.expected_version!r}")
        if "--enable-gpl" in ver or "--enable-nonfree" in ver or "--enable-version3" in ver:
            raise RuntimeError(f"GPL/nonfree/version3 flag found in ffmpeg -version:\n{ver}")
        lic = run_cmd([ff, "-L"]).stdout.decode("utf-8", "replace")
        if "Lesser General Public License" not in lic:
            raise RuntimeError(f"LGPL notice missing in ffmpeg -L:\n{lic}")

        # 2. Streamed stdin flatten (exact internal/media/mp4.go:178 command)
        flatten_cases = [
            "frag-aac.m4a",
            "frag-alac-96k.m4a",
            "frag-eac3.m4a",
            "frag-ac3.m4a",
        ]
        outputs: dict[str, str] = {}
        for name in flatten_cases:
            src_path = os.path.join(args.fixtures, name)
            out_path = os.path.join(work_dir, "flat-" + name)
            with open(src_path, "rb") as f:
                data = f.read()
            run_cmd(
                [
                    ff,
                    "-y",
                    "-f",
                    "mp4",
                    "-i",
                    "pipe:0",
                    "-fflags",
                    "+bitexact",
                    "-map_metadata",
                    "0",
                    "-c:a",
                    "copy",
                    "-c:v",
                    "copy",
                    "-f",
                    "mp4",
                    "-brand",
                    "M4A ",
                    out_path,
                ],
                stdin_bytes=data,
            )
            if os.path.getsize(out_path) == 0:
                raise RuntimeError(f"empty flattened output for {name}")
            outputs[name] = out_path
            print(f"Flattened {name} -> {os.path.getsize(out_path)} bytes")

        # 3. Assert 24-bit/96 kHz ALAC partial trailing frame duration is preserved
        # (193536 samples @ 96000 Hz = 2.016s; FFmpeg 7.0.2 truncated the last 1024 samples).
        with open(outputs["frag-alac-96k.m4a"], "rb") as f:
            alac_bytes = f.read()
        mdhds = parse_mdhd_durations(alac_bytes)
        print(f"ALAC 96kHz mdhd boxes: {mdhds}")
        if (96000, 193536) not in mdhds:
            raise RuntimeError(
                f"24-bit/96kHz ALAC duration mismatch: expected (96000, 193536) in {mdhds}"
            )

        # Include tagged JPEG/PNG cover fixtures for integrity tests
        all_tracks = list(outputs.values()) + [
            os.path.join(args.fixtures, "tagged-jpeg.m4a"),
            os.path.join(args.fixtures, "tagged-png.m4a"),
        ]

        # 4. Quick integrity check (exact internal/media/integrity_quick.go:42 command,
        #    including literal /dev/null on Windows)
        for track in all_tracks:
            run_cmd(
                [
                    ff,
                    "-nostdin",
                    "-y",
                    "-v",
                    "error",
                    "-threads",
                    "1",
                    "-t",
                    "5",
                    "-i",
                    track,
                    "-threads",
                    "1",
                    "-sseof",
                    "-5",
                    "-i",
                    track,
                    "-map",
                    "0:a:0",
                    "-map",
                    "1:a:0",
                    "-c:a",
                    "pcm_s16le",
                    "-f",
                    "null",
                    "/dev/null",
                ],
                expect_empty_stderr=True,
            )
            print(f"Quick integrity OK: {os.path.basename(track)}")

        # 5. Full integrity check (exact internal/media/mp4.go:249 command,
        #    exercising wrapped_avframe + mjpeg/png + zlib on tagged files!)
        for track in all_tracks:
            run_cmd(
                [
                    ff,
                    "-y",
                    "-v",
                    "error",
                    "-i",
                    track,
                    "-c:a",
                    "pcm_s16le",
                    "-f",
                    "null",
                    "/dev/null",
                ],
                expect_empty_stderr=True,
            )
            print(f"Full integrity OK: {os.path.basename(track)}")

        # 6. Motion cover decode (exact apps/desktop/internal/motion/decoder.go:68 command)
        #    Read 15 RGBA frames (48x48x4 each) from a 10-frame clip to verify
        #    scaling, rawvideo RGBA pipe, and -stream_loop -1 looping.
        w, h, need_frames = 48, 48, 15
        need_bytes = w * h * 4 * need_frames
        for clip in ["motion-h264.mp4", "motion-hevc.mp4"]:
            clip_path = os.path.join(args.fixtures, clip)
            proc = subprocess.Popen(
                [
                    ff,
                    "-nostdin",
                    "-v",
                    "error",
                    "-stream_loop",
                    "-1",
                    "-i",
                    clip_path,
                    "-an",
                    "-vf",
                    f"scale={w}:{h}",
                    "-f",
                    "rawvideo",
                    "-pix_fmt",
                    "rgba",
                    "pipe:1",
                ],
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
            )
            buf = bytearray()
            assert proc.stdout is not None and proc.stderr is not None
            try:
                while len(buf) < need_bytes:
                    chunk = proc.stdout.read(need_bytes - len(buf))
                    if not chunk:
                        break
                    buf.extend(chunk)
            finally:
                proc.kill()
                _, stderr_data = proc.communicate(timeout=15)
            if len(buf) < need_bytes:
                raise RuntimeError(
                    f"motion decode {clip} returned only {len(buf)}/{need_bytes} bytes; "
                    f"stderr: {stderr_data.decode('utf-8', 'replace')}"
                )
            if stderr_data.strip():
                raise RuntimeError(
                    f"motion decode {clip} printed stderr: {stderr_data.decode('utf-8', 'replace')}"
                )
            if not any(buf):
                raise RuntimeError(f"motion decode {clip} returned all-zero RGBA bytes")
            print(f"Motion cover decode+loop OK ({clip}): {len(buf)} RGBA bytes")

        print("ALL SMOKE TESTS PASSED")
    finally:
        shutil.rmtree(base_tmp, ignore_errors=True)


if __name__ == "__main__":
    main()
