import json
import re
import urllib.request

from check_panel_api import BASE_URL, read_cookie
from check_panel_api import parse_response


def main():
    request = urllib.request.Request(
        BASE_URL + "/savereplay.html?id=1364826576_3_7714891020404298805",
        headers={
            "Cookie": read_cookie(),
            "Referer": BASE_URL + "/newindex.html",
            "User-Agent": "Mozilla/5.0",
        },
    )
    with urllib.request.urlopen(request, timeout=25) as response:
        raw = response.read()
    try:
        html = raw.decode("utf-8")
    except UnicodeDecodeError:
        html = raw.decode("gbk", "replace")
    matches = []
    for match in re.finditer(r"(?:cmd=|\$\.getJSON|\$\.post|\$\.get\()", html):
        matches.append(html[max(0, match.start() - 180) : match.start() + 550])
        if len(matches) >= 12:
            break
    request_list = urllib.request.Request(
        BASE_URL + "/cgi-bin/petpk?cmd=viewlist",
        headers={
            "Cookie": read_cookie(),
            "Referer": BASE_URL + "/newindex.html",
            "User-Agent": "Mozilla/5.0",
        },
    )
    with urllib.request.urlopen(request_list, timeout=25) as response:
        viewlist = parse_response(response.read())
    print(
        json.dumps(
            {"bytes": len(raw), "matches": matches, "viewlist": viewlist},
            ensure_ascii=True,
            indent=2,
        )
    )


if __name__ == "__main__":
    main()
