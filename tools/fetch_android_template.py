"""Fetch only Android files from the Godot export-template TPZ.

The full export-template archive is about 1.35 GB. GitHub supports byte ranges,
so this script reads the ZIP central directory and downloads only the Android
template entries needed by a standard (non-Gradle) APK export.
"""

from __future__ import annotations

import argparse
import struct
import urllib.request
import zlib
from pathlib import Path


URL = (
    "https://atomgit.com/godothub/godot/releases/download/"
    "4.5.1-stable/Godot_v4.5.1-stable_export_templates.tpz"
)
WANTED_SUFFIXES = (
    "/android_debug.apk",
    "/android_release.apk",
    "/version.txt",
)


def fetch_range(start: int, end: int) -> bytes:
    request = urllib.request.Request(URL, headers={"Range": f"bytes={start}-{end}"})
    with urllib.request.urlopen(request, timeout=600) as response:
        if response.status != 206:
            raise RuntimeError(f"Server ignored Range request: HTTP {response.status}")
        return response.read()


def remote_size() -> int:
    request = urllib.request.Request(URL, headers={"Range": "bytes=0-0"})
    with urllib.request.urlopen(request, timeout=60) as response:
        content_range = response.headers.get("Content-Range", "")
        if "/" in content_range:
            return int(content_range.rsplit("/", 1)[1])
        return int(response.headers["Content-Length"])


def parse_central_directory(tail: bytes, tail_start: int) -> list[dict]:
    eocd_at = tail.rfind(b"PK\x05\x06")
    if eocd_at < 0:
        raise RuntimeError("ZIP end-of-central-directory record not found")

    eocd = struct.unpack_from("<4s4H2LH", tail, eocd_at)
    record_count = eocd[4]
    central_size = eocd[5]
    central_offset = eocd[6]
    central_local = central_offset - tail_start
    if central_local < 0 or central_local + central_size > len(tail):
        raise RuntimeError("Central directory is outside the downloaded tail")

    entries: list[dict] = []
    position = central_local
    for _ in range(record_count):
        if tail[position:position + 4] != b"PK\x01\x02":
            raise RuntimeError("Invalid ZIP central-directory entry")
        fields = struct.unpack_from("<4s6H3L5H2L", tail, position)
        compression = fields[4]
        compressed_size = fields[8]
        uncompressed_size = fields[9]
        name_length = fields[10]
        extra_length = fields[11]
        comment_length = fields[12]
        local_offset = fields[16]
        name_at = position + 46
        name = tail[name_at:name_at + name_length].decode("utf-8")
        entries.append(
            {
                "name": name,
                "compression": compression,
                "compressed_size": compressed_size,
                "uncompressed_size": uncompressed_size,
                "local_offset": local_offset,
            }
        )
        position = name_at + name_length + extra_length + comment_length
    return entries


def extract_entry(entry: dict) -> bytes:
    local_offset = entry["local_offset"]
    header = fetch_range(local_offset, local_offset + 65535)
    if header[:4] != b"PK\x03\x04":
        raise RuntimeError(f"Invalid local ZIP header: {entry['name']}")

    fields = struct.unpack_from("<4s5H3L2H", header, 0)
    name_length = fields[9]
    extra_length = fields[10]
    data_at = 30 + name_length + extra_length
    compressed_size = entry["compressed_size"]
    if data_at + compressed_size > len(header):
        header = fetch_range(local_offset, local_offset + data_at + compressed_size - 1)
    payload = header[data_at:data_at + compressed_size]

    if entry["compression"] == 0:
        return payload
    if entry["compression"] == 8:
        return zlib.decompress(payload, -zlib.MAX_WBITS)
    raise RuntimeError(
        f"Unsupported ZIP compression {entry['compression']}: {entry['name']}"
    )


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--output",
        type=Path,
        default=Path(__file__).resolve().parents[1] / "build" / "android_export_templates",
    )
    parser.add_argument("--list-only", action="store_true")
    parser.add_argument("--include-source", action="store_true")
    parser.add_argument("--debug-only", action="store_true")
    parser.add_argument("--source-only", action="store_true")
    parser.add_argument("--source", choices=("atomgit", "official"), default="atomgit")
    args = parser.parse_args()

    global URL
    if args.source == "official":
        URL = (
            "https://github.com/godotengine/godot/releases/download/"
            "4.5.1-stable/Godot_v4.5.1-stable_export_templates.tpz"
        )
    if args.source_only:
        args.include_source = True

    # One megabyte safely covers this archive's central directory.
    # AtomGit rejects HEAD, so probe total length with a one-byte GET.
    total_size = remote_size()
    tail_size = min(1024 * 1024, total_size)
    tail_start = total_size - tail_size
    tail = fetch_range(tail_start, total_size - 1)
    entries = parse_central_directory(tail, tail_start)

    wanted = [
        entry
        for entry in entries
        if entry["name"].endswith(WANTED_SUFFIXES)
        or (args.include_source and entry["name"].endswith("/android_source.zip"))
    ]
    if args.debug_only:
        wanted = [
            entry
            for entry in wanted
            if entry["name"].endswith(("/android_debug.apk", "/version.txt"))
        ]
    if args.source_only:
        wanted = [
            entry
            for entry in wanted
            if entry["name"].endswith(("/android_source.zip", "/version.txt"))
        ]
    if not wanted:
        raise RuntimeError("Android export templates not found in archive")

    for entry in wanted:
        print(
            f"{entry['name']}: {entry['compressed_size']} compressed, "
            f"{entry['uncompressed_size']} uncompressed"
        )
    if args.list_only:
        return

    args.output.mkdir(parents=True, exist_ok=True)
    for entry in wanted:
        target = args.output / Path(entry["name"]).name
        print(f"Downloading {target.name} ...")
        data = extract_entry(entry)
        target.write_bytes(data)
        print(f"Wrote {target} ({len(data)} bytes)")


if __name__ == "__main__":
    main()

