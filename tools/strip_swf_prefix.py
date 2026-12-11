from pathlib import Path
import sys


source = Path(sys.argv[1])
target = Path(sys.argv[2])
data = source.read_bytes()
offset = data.find(b"CWS")
if offset < 0 or offset == len(data):
    raise SystemExit("CWS signature not found")
target.write_bytes(data[offset:])
print(offset)
