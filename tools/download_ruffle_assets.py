"""Download the pinned Ruffle runtime used by the Android viewer."""

from __future__ import annotations

import base64
import hashlib
import urllib.request
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "android" / "build" / "src" / "main" / "assets" / "ruffle"
BASE = "https://unpkg.com/@ruffle-rs/ruffle@0.8.0/"
FILES = {
    "ruffle.js": "Or/e7pNz461lSXPTHLslXXXf3L9EEk1dmILwJtmbyLc=",
    "ruffle_web_bg.QDRSAAAZ.wasm": "qyPI0iZgNCX09LYgqgNcZN9G26noFJ5+M+9U4KJVR8s=",
    "ruffle_web-wasm_mvp_bg.UMWKJ7EM.wasm": "Bw+YWdLr5CE4jMQ3zPlQ/pjDRIULqR+vNAcwoA4U30Q=",
    "LICENSE_APACHE": "Yseh419WQGiW16p8pS0MwNJyrAIrXSeW59aQXbijY2o=",
    "LICENSE_MIT": "Tekzinh5xo6RF0Kn1pHweX/x742Kb7l4sMcR4lj+lZw=",
}


def main() -> None:
    OUTPUT.mkdir(parents=True, exist_ok=True)
    for name, expected in FILES.items():
        target = OUTPUT / name
        if target.exists():
            encoded = base64.b64encode(hashlib.sha256(target.read_bytes()).digest()).decode("ascii")
            if encoded == expected:
                print(f"{name}: already present")
                continue
        urllib.request.urlretrieve(BASE + name, target)
        actual = hashlib.sha256(target.read_bytes()).digest()
        encoded = base64.b64encode(actual).decode("ascii")
        if encoded != expected:
            target.unlink()
            raise SystemExit(f"Checksum mismatch for {name}")
        print(f"{name}: {target.stat().st_size} bytes")


if __name__ == "__main__":
    main()
