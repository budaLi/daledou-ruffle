from pathlib import Path
import re
import sys


PATTERN = re.compile(r"""src\s*=\s*["']([^"']+\.js(?:\?[^"']*)?)["']""", re.I)


def main() -> None:
    for path in map(Path, sys.argv[1:]):
        raw = path.read_bytes()
        for encoding in ("gb18030", "utf-8"):
            text = raw.decode(encoding, errors="ignore")
            matches = dict.fromkeys(PATTERN.findall(text))
            if matches:
                print(f"\n{path} [{encoding}]")
                for match in matches:
                    print(match)


if __name__ == "__main__":
    main()

