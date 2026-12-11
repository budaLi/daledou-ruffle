from pathlib import Path
import struct
import sys
import zlib


def main() -> None:
    path = Path(sys.argv[1])
    raw = path.read_bytes()
    signature = raw[:3]
    version = raw[3]
    declared = struct.unpack("<I", raw[4:8])[0]
    payload = zlib.decompress(raw[8:]) if signature == b"CWS" else raw[8:]
    print(f"signature={signature.decode(errors='replace')}")
    print(f"swf_version={version}")
    print(f"compressed_bytes={len(raw)}")
    print(f"declared_uncompressed_bytes={declared}")
    print(f"payload_bytes={len(payload)}")
    if payload:
        nbits = (payload[0] >> 3) & 0x1F
        rect_bytes = (5 + nbits * 4 + 7) // 8
        bit_offset = 5

        def read_signed(bits):
            nonlocal bit_offset
            value = 0
            for _ in range(bits):
                byte_index = bit_offset // 8
                bit_index = 7 - (bit_offset % 8)
                value = (value << 1) | ((payload[byte_index] >> bit_index) & 1)
                bit_offset += 1
            if bits and value & (1 << (bits - 1)):
                value -= 1 << bits
            return value

        left = read_signed(nbits) / 20
        right = read_signed(nbits) / 20
        top = read_signed(nbits) / 20
        bottom = read_signed(nbits) / 20
        frame_rate = struct.unpack("<H", payload[rect_bytes:rect_bytes + 2])[0] / 256
        frame_count = struct.unpack("<H", payload[rect_bytes + 2:rect_bytes + 4])[0]
        print(f"stage_width={right - left:g}")
        print(f"stage_height={bottom - top:g}")
        print(f"frame_rate={frame_rate:g}")
        print(f"frame_count={frame_count}")
    for marker in (b"DoABC", b"DoInitAction", b"DoAction", b"ActionScript", b"ExternalInterface"):
        print(f"contains_{marker.decode()}={marker in payload}")
    import re

    strings = [
        match.group().decode("ascii", errors="replace")
        for match in re.finditer(rb"[\x20-\x7e]{5,}", payload)
    ]
    interesting = [
        value
        for value in strings
        if any(
            marker in value.lower()
            for marker in (
                "replay",
                "viewother",
                "petpk",
                "cmd=",
                "save",
                "fightrecord",
            )
        )
    ]
    print("interesting_strings:")
    for value in dict.fromkeys(interesting):
        print(value[:1000])
    for needle in ("newwebreplay", "view_my_replay", "savereplay", "setreplayid", "get_replay_content"):
        for index, value in enumerate(strings):
            if needle in value.lower():
                print(f"\ncontext:{needle}@{index}")
                for item in strings[max(0, index - 20):index + 40]:
                    print(item[:1000])


if __name__ == "__main__":
    main()

