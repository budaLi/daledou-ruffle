from pathlib import Path
import re
import sys


PATTERN = re.compile(rb"""https?://[^\s"'<>]+?\.js(?:\?[^\s"'<>]*)?""", re.I)


def main() -> None:
    for path in map(Path, sys.argv[1:]):
        data = path.read_bytes()
        print(f"\n{path}")
        for match in dict.fromkeys(item.decode("ascii", errors="replace") for item in PATTERN.findall(data)):
            print(match)


if __name__ == "__main__":
    main()

