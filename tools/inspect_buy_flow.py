import json
import re
import urllib.request

from check_panel_api import BASE_URL, read_cookie


def get(path):
    request = urllib.request.Request(
        BASE_URL + path,
        headers={
            "Cookie": read_cookie(),
            "Referer": BASE_URL + "/newindex.html",
            "User-Agent": "Mozilla/5.0",
        },
    )
    with urllib.request.urlopen(request, timeout=25) as response:
        raw = response.read()
    try:
        return raw.decode("utf-8")
    except UnicodeDecodeError:
        return raw.decode("gbk", "replace")


def main():
    for item_id in (3003,):
        html = get(f"/buy.html?id={item_id}")
        forms = re.findall(r"<form\b[^>]*>", html, re.IGNORECASE)
        inputs = re.findall(r"<input\b[^>]*>", html, re.IGNORECASE)
        scripts = re.findall(
            r"<script\b[^>]+src=[\"']([^\"']+)", html, re.IGNORECASE
        )
        inline = []
        for match in re.finditer(
            r"(?:cmd=|buynum|Radio1|付款|支付|鹅币|斗豆|斗币)",
            html,
            re.IGNORECASE,
        ):
            start = max(0, match.start() - 450)
            end = min(len(html), match.end() + 750)
            inline.append(html[start:end])
            if len(inline) >= 20:
                break
        print(
            json.dumps(
                {
                    "id": item_id,
                    "bytes": len(html),
                    "forms": forms,
                    "inputs": inputs[:12],
                    "scripts": scripts,
                    "matches": inline,
                },
                ensure_ascii=True,
            )
        )


if __name__ == "__main__":
    main()
