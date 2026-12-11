"""Inspect DLD battle-record URLs without printing the account Cookie."""

from __future__ import annotations

import json
import re
import subprocess
import sys
import urllib.parse
import urllib.request


BASE = "https://fight.pet.qq.com/cgi-bin/petpk?"
COMMANDS = (
    "cmd=view&kind=2&sub=1&selfuin=1364826576",
    "cmd=viewother&id=1364826576_2_7714883779089576527",
    "cmd=info",
)
PLAYER_MARKERS = (
    ".swf",
    ".mp4",
    ".m3u8",
    ".webm",
    "<canvas",
    "<video",
    "createjs",
    "pixi",
    "ruffle",
    "swfobject",
    "shockwave",
)


def sanitize_url(value: str) -> str:
    if not isinstance(value, str):
        return str(value)
    parsed = urllib.parse.urlsplit(value)
    if not parsed.query:
        return value
    pairs = urllib.parse.parse_qsl(parsed.query, keep_blank_values=True)
    safe_pairs = []
    for key, item in pairs:
        if any(secret in key.lower() for secret in ("token", "openid", "uin")):
            item = "<redacted>"
        safe_pairs.append((key, item))
    return urllib.parse.urlunsplit(
        (parsed.scheme, parsed.netloc, parsed.path, urllib.parse.urlencode(safe_pairs), parsed.fragment)
    )


def first_json(text: str):
    decoder = json.JSONDecoder()
    start = text.find("{")
    if start < 0:
        raise ValueError("response does not contain a JSON object")
    value, _ = decoder.raw_decode(text[start:])
    return value


def walk(value, path="$"):
    if isinstance(value, dict):
        for key, item in value.items():
            child = f"{path}.{key}"
            if isinstance(item, str) and (
                any(word in key.lower() for word in ("url", "repid", "video", "movie", "play"))
                or any(marker in item.lower() for marker in PLAYER_MARKERS)
            ):
                print(f"field={child} value={sanitize_url(item)}")
            walk(item, child)
    elif isinstance(value, list):
        for index, item in enumerate(value):
            walk(item, f"{path}[{index}]")


def main() -> None:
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

    for command in COMMANDS:
        print(f"\ncommand={command}")
        request = urllib.request.Request(
            BASE + command,
            headers={
                "Cookie": cookie + "; chrometag=1",
                "Referer": (
                    "https://fight.pet.qq.com/replay.html"
                    "?id=1364826576_2_7714883779089576527"
                ),
                "X-Requested-With": "XMLHttpRequest",
                "Accept": "application/json, text/javascript, */*; q=0.01",
                "User-Agent": (
                    "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 "
                    "(KHTML, like Gecko) Chrome/144.0.0.0 Mobile Safari/537.36"
                ),
            },
        )
        try:
            with urllib.request.urlopen(request, timeout=30) as response:
                body = response.read()
                content_type = response.headers.get("Content-Type", "")
        except Exception as error:
            print(f"request_error={error}")
            continue

        text = body.decode("gb18030", errors="replace")
        print(f"status=200 content_type={content_type} bytes={len(body)}")
        try:
            value = first_json(text)
        except Exception as error:
            print(f"json_error={error}")
            has_swf = bool(re.search(r"""\.swf(?:[?"']|$)""", text, re.I))
            has_video = bool(re.search(r"<(?:video|canvas)", text, re.I))
            print("html_swf=" + str(has_swf))
            print("html_video=" + str(has_video))
            continue

        print(f"result={value.get('result')} msg={value.get('msg')}")
        if isinstance(value, dict):
            print("top_level_keys=" + ",".join(sorted(value.keys())))
        walk(value)


if __name__ == "__main__":
    main()

