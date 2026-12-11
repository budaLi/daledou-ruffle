"""Inspect the DLD page using a Cookie supplied on stdin.

The Cookie is never printed. Only response metadata and non-sensitive resource
URLs are emitted so the Android/WebView integration can be designed safely.
"""

from __future__ import annotations

import json
import re
import subprocess
import sys
import urllib.request
from pathlib import Path


DEFAULT_URL = (
    "https://dld.qzapp.z.qq.com/qpet/cgi-bin/phonepk"
    "?cmd=index&channel=0"
)


def main() -> None:
    target_url = next(
        (argument for argument in sys.argv[1:] if argument.startswith("https://")),
        DEFAULT_URL,
    )
    if "--from-device" in sys.argv:
        accounts = json.loads(
            subprocess.check_output(
                [
                    "adb",
                    "-s",
                    "c004af1e",
                    "exec-out",
                    "run-as",
                    "cn.daledou.assistant",
                    "cat",
                    "files/accounts.json",
                ]
            )
        )
        cookie = next(iter(accounts.values()))["cookie"]
    else:
        cookie = sys.stdin.readline().strip()
    if not cookie:
        raise SystemExit("Cookie was not supplied on stdin")

    request = urllib.request.Request(
        target_url,
        headers={
            "Cookie": cookie,
            "User-Agent": (
                "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 "
                "(KHTML, like Gecko) Chrome/144.0.0.0 Mobile Safari/537.36"
            ),
        },
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        body = response.read()
        content_type = response.headers.get("Content-Type", "")
        print(f"status={response.status}")
        print(f"final_url={response.geturl()}")
        print(f"content_type={content_type}")
        print(f"bytes={len(body)}")

    text = None
    for encoding in ("gb18030", "utf-8"):
        try:
            candidate = body.decode(encoding)
        except UnicodeDecodeError:
            continue
        text = candidate
        print(f"decoded_as={encoding}")
        break
    if text is None:
        text = body.decode("utf-8", errors="replace")
        print("decoded_as=utf-8-replace")

    sanitized = text
    for part in cookie.split(";"):
        key, separator, value = part.strip().partition("=")
        if separator and value and key in {"openId", "accessToken", "newuin"}:
            sanitized = sanitized.replace(value, f"<{key}>")
    output = Path(__file__).resolve().parents[1] / "build" / "dld-game-page-sanitized.html"
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(sanitized, encoding="utf-8")
    print(f"saved={output}")

    title = re.search(r"<title[^>]*>(.*?)</title>", text, re.I | re.S)
    print("title=" + (re.sub(r"\s+", " ", title.group(1)).strip() if title else ""))
    for pattern in (
        r"""(?:src|data|movie)\s*=\s*["']([^"']+\.swf(?:\?[^"']*)?)["']""",
        r"""https?://[^"'<> ]+\.swf(?:\?[^"'<> ]*)?""",
        r"""<(?:iframe|frame)[^>]+src\s*=\s*["']([^"']+)["']""",
        r"""<script[^>]+src\s*=\s*["']([^"']+)["']""",
    ):
        matches = re.findall(pattern, text, re.I)
        for match in sorted(set(matches)):
            if "accessToken" not in match and "openId" not in match:
                print("resource=" + match[:500])

    for marker in ("<object", "<embed", "shockwave-flash", "ruffle", "swfobject", "flash"):
        print(f"contains_{marker}={marker.lower() in text.lower()}")


if __name__ == "__main__":
    main()

