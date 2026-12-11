"""Extract relevant printable strings from CEF cache files."""

from __future__ import annotations

import re
import sys
from pathlib import Path


MARKERS = (
    b"appid=10014",
    b"viewother",
    b"replay",
    b"fight.pet.qq.com",
    b"/cgi-bin/petpk",
    b".swf",
    b"cmd=view",
    b"miniGame",
    b"minigame",
)
PRINTABLE = re.compile(rb"[\x20-\x7e]{8,}")


def main() -> None:
    root = Path(sys.argv[1])
    found = 0
    for path in root.rglob("*"):
        if not path.is_file():
            continue
        try:
            data = path.read_bytes()
        except OSError:
            continue
        if not any(marker in data for marker in MARKERS):
            continue

        matches = []
        for match in PRINTABLE.finditer(data):
            text = match.group().decode("ascii", errors="replace")
            if any(marker.decode().lower() in text.lower() for marker in MARKERS):
                matches.append(text[:1000])
        if not matches:
            continue

        print(f"\nFILE {path}")
        for text in dict.fromkeys(matches):
            print("  " + text)
        found += 1
    print(f"\nmatched_files={found}")


if __name__ == "__main__":
    main()

