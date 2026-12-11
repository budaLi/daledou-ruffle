from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "data" / "gbk_table.bin"
TRAIL_COUNT = 190
TABLE_SIZE = 126 * TRAIL_COUNT * 2


def main() -> None:
    table = bytearray(TABLE_SIZE)
    mapped = 0

    for lead in range(0x81, 0xFF):
        for trail in range(0x40, 0xFF):
            if trail == 0x7F:
                continue
            trail_index = trail - 0x40 if trail < 0x7F else trail - 0x41
            offset = ((lead - 0x81) * TRAIL_COUNT + trail_index) * 2
            try:
                character = bytes((lead, trail)).decode("gbk")
            except UnicodeDecodeError:
                continue
            if len(character) != 1:
                raise RuntimeError(f"Unexpected mapping length at {lead:02X}{trail:02X}")
            codepoint = ord(character)
            if codepoint > 0xFFFF:
                raise RuntimeError(f"Non-BMP mapping at {lead:02X}{trail:02X}")
            table[offset] = codepoint >> 8
            table[offset + 1] = codepoint & 0xFF
            mapped += 1

    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_bytes(table)
    print(f"Wrote {OUTPUT} ({len(table)} bytes, {mapped} mappings)")


if __name__ == "__main__":
    main()

