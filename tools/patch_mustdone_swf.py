from pathlib import Path
import struct
import sys
import zlib


source = Path(sys.argv[1])
target = Path(sys.argv[2])
data = source.read_bytes()
if data[:3] == b"CWS":
    payload = zlib.decompress(data[8:])
    uncompressed = b"FWS" + data[3:4] + struct.pack("<I", len(payload) + 8) + payload
elif data[:3] == b"FWS":
    uncompressed = data
else:
    raise SystemExit("invalid SWF signature")

tag_offsets = [0x7A1B, 0x7A55, 0x7A90, 0x7ACA]
patched = bytearray(uncompressed)
for tag_offset in tag_offsets:
    window = patched[tag_offset : tag_offset + 20]
    flag_offset = bytes(window).find(bytes.fromhex("ed32"))
    if flag_offset < 0:
        raise SystemExit(
            f"word-wrap flag not found at {tag_offset:#x}: {bytes(window).hex()}"
        )
    patched[tag_offset + flag_offset] = 0xAD

compressed_payload = zlib.compress(bytes(patched[8:]), 9)
output = (
    b"CWS"
    + data[3:4]
    + struct.pack("<I", len(patched))
    + compressed_payload
)
target.write_bytes(output)
print(f"patched {len(tag_offsets)} text fields, {len(output)} bytes")
