#!/usr/bin/env python3
"""Check that the open-source edition contains no automation runtime or credentials."""

from __future__ import annotations

import argparse
import json
import re
import zipfile
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SKIP_DIRS = {".git", ".godot", ".gradle", "build", "__pycache__"}
FORBIDDEN_PATH_PARTS = (
    "native/dld-core",
    "dldcore",
    "dld-native",
    "DldNativeBridge.java",
    "libdld.so",
    "task_runner.gd",
    "native_task_bridge.gd",
)
FORBIDDEN_APK_ENTRIES = (
    "DldNativeBridge",
    "libdld.so",
    "PetFunFight",
    "task_runner.gdc",
    "native_task_bridge.gdc",
)
SECRET_PATTERNS = (
    re.compile(rb"openId\\s*[=:]\\s*[A-Za-z0-9_-]{16,}"),
    re.compile(rb"accessToken\\s*[=:]\\s*[A-Za-z0-9._-]{20,}"),
    re.compile(rb"COOKIE:openId=[^\\s;]+;\\s*accessToken=[^\\s;]+"),
)


def _iter_files(root: Path):
    for path in root.rglob("*"):
        if not path.is_file():
            continue
        relative = path.relative_to(root)
        if any(part in SKIP_DIRS for part in relative.parts):
            continue
        if any(part in {"build", "logs"} for part in relative.parts):
            continue
        yield path, relative


def check_source() -> list[str]:
    findings: list[str] = []
    for path, relative in _iter_files(ROOT):
        normalized = relative.as_posix()
        if any(forbidden.lower() in normalized.lower() for forbidden in FORBIDDEN_PATH_PARTS):
            findings.append(f"forbidden source path: {normalized}")
        if path.suffix.lower() == ".swf":
            findings.append(f"game SWF asset: {normalized}")
        if path.suffix.lower() in {".apk", ".aab", ".idsig"}:
            continue
        try:
            data = path.read_bytes()
        except OSError:
            continue
        for pattern in SECRET_PATTERNS:
            if pattern.search(data):
                findings.append(f"possible credential literal: {normalized}")
                break
    return findings


def check_apk(apk_path: Path) -> list[str]:
    findings: list[str] = []
    if not apk_path.is_file():
        return [f"APK not found: {apk_path}"]
    with zipfile.ZipFile(apk_path) as archive:
        for name in archive.namelist():
            if any(forbidden in name for forbidden in FORBIDDEN_APK_ENTRIES):
                findings.append(f"forbidden APK entry: {name}")
            if not name.endswith((".dex", ".xml", ".json", ".js", ".html", ".properties")):
                continue
            try:
                data = archive.read(name)
            except (OSError, RuntimeError):
                continue
            if any(pattern.search(data) for pattern in SECRET_PATTERNS):
                findings.append(f"possible credential in APK entry: {name}")
    return findings


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--apk", type=Path, help="Optional APK to inspect as well")
    args = parser.parse_args()

    findings = check_source()
    if args.apk:
        findings.extend(check_apk(args.apk.resolve()))

    result = {
        "repository": str(ROOT),
        "apk": str(args.apk.resolve()) if args.apk else None,
        "safe": not findings,
        "findings": findings,
    }
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 0 if result["safe"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
