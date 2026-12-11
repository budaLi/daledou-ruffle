import json
import subprocess
import sys
import zipfile


DEVICE = "c004af1e"
PACKAGE = "cn.daledou.assistant"
ACCOUNT = "1364826576"


def load_account():
    raw = subprocess.check_output(
        [
            "adb",
            "-s",
            DEVICE,
            "shell",
            "run-as",
            PACKAGE,
            "cat",
            "files/accounts.json",
        ]
    )
    return json.loads(raw)[ACCOUNT]


def main():
    apk_path = sys.argv[1]
    account = load_account()
    cookie = account["cookie"]
    secret_values = {
        "full_cookie": cookie,
        "qq_number": ACCOUNT,
    }
    for item in cookie.split(";"):
        name, separator, value = item.strip().partition("=")
        if separator and len(value) >= 6:
            secret_values[name] = value

    hits = {}
    with zipfile.ZipFile(apk_path) as archive:
        for info in archive.infolist():
            if info.is_dir():
                continue
            data = archive.read(info)
            for label, value in secret_values.items():
                needles = {
                    value.encode("utf-8"),
                    value.encode("utf-16-le"),
                    value.encode("utf-16-be"),
                }
                if any(needle in data for needle in needles):
                    hits.setdefault(label, []).append(info.filename)

    print(
        json.dumps(
            {
                "apk": apk_path,
                "checked_secret_count": len(secret_values),
                "hits": {key: sorted(set(value)) for key, value in hits.items()},
                "safe": not hits,
            },
            ensure_ascii=True,
            indent=2,
        )
    )
    return 0 if not hits else 2


if __name__ == "__main__":
    raise SystemExit(main())
