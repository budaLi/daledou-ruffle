from __future__ import annotations

import re
import sys
from pathlib import Path


PRINTABLE = re.compile(rb"[\x20-\x7e]{4,}")


def main() -> None:
    path = Path(sys.argv[1])
    needles = [item.lower().encode() for item in sys.argv[2:]]
    data = path.read_bytes()
    runs = [match.group().decode("ascii", errors="replace") for match in PRINTABLE.finditer(data)]
    for needle in needles:
        for index, value in enumerate(runs):
            if needle not in value.lower().encode():
                continue
            print(f"\n=== {needle.decode(errors='replace')} @ {index} ===")
            start = max(0, index - 25)
            end = min(len(runs), index + 60)
            for item in runs[start:end]:
                print(item[:2000])


if __name__ == "__main__":
    main()

