#!/usr/bin/env python3
"""Inspect a game API response from the installed app without printing secrets."""

from __future__ import annotations

import json
import subprocess
import sys
import urllib.request


BASE_URL = "https://fight.pet.qq.com"
DEVICE = "c004af1e"
PACKAGE = "cn.daledou.ruffle"
SENSITIVE_KEYS = {
    "cookie",
    "openid",
    "opend_id",
    "accesstoken",
    "access_token",
    "newuin",
    "token",
    "sid",
}


def read_cookie() -> str:
    raw = subprocess.check_output(
        ["adb", "-s", DEVICE, "shell", "run-as", PACKAGE, "cat", "files/accounts.json"],
        stderr=subprocess.DEVNULL,
    )
    accounts = json.loads(raw.decode("utf-8"))
    for account in accounts.values():
        cookie = str(account.get("cookie", ""))
        if cookie:
            return cookie
    raise RuntimeError("No local account Cookie")


def scrub(value, depth: int = 0):
    if depth > 5:
        return "<depth-limit>"
    if isinstance(value, dict):
        return {
            key: ("<redacted>" if key.lower() in SENSITIVE_KEYS else scrub(item, depth + 1))
            for key, item in value.items()
        }
    if isinstance(value, list):
        return [scrub(item, depth + 1) for item in value[:5]]
    text = str(value)
    return text[:300]


def fetch(path: str):
    request = urllib.request.Request(
        BASE_URL + path,
        headers={
            "Cookie": read_cookie() + "; chrometag=1; wherefrom=31; frompage=1",
            "Referer": BASE_URL + "/newindex.html",
            "User-Agent": "Mozilla/5.0",
        },
    )
    with urllib.request.urlopen(request, timeout=25) as response:
        text = response.read().decode("gbk", "replace")
    return json.loads(text)


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("usage: inspect_phone_api.py /cgi-bin/petpk?...")
    print(json.dumps(scrub(fetch(sys.argv[1])), ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
