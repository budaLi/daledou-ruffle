from pathlib import Path
import sys


def main() -> None:
    path = Path(sys.argv[1])
    terms = sys.argv[2:]
    raw = path.read_bytes()
    texts = [
        raw.decode("gb18030", errors="ignore"),
        raw.decode("utf-8", errors="ignore"),
    ]
    for term in terms:
        print(f"\n=== {term} ===")
        for text in texts:
            start = 0
            while True:
                index = text.find(term, start)
                if index < 0:
                    break
                snippet = text[max(0, index - 600):index + 900]
                snippet = "".join(
                    character if character.isprintable() else " " for character in snippet
                )
                print(snippet.encode("gbk", errors="replace").decode("gbk", errors="replace"))
                start = index + len(term)


if __name__ == "__main__":
    main()

