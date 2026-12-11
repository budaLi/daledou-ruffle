import json
import re
import urllib.request

from check_panel_api import BASE_URL, parse_response, read_cookie


PATHS = [
    "/cgi-bin/petpk?cmd=mercenary&sub=1",
    "/cgi-bin/petpk?cmd=newmercenary",
    "/cgi-bin/petpk?cmd=newmercenary&sub=1",
    "/cgi-bin/petpk?cmd=newmercenary&sub=0",
    "/cgi-bin/petpk?cmd=newmercenary&op=index",
    "/cgi-bin/petpk?cmd=newmercenary&sub=2&id=10001",
]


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
        return parse_response(response.read())


def inspect(value):
    result = {
        "result": value.get("result"),
        "msg": value.get("msg"),
        "keys": {key: type(item).__name__ for key, item in value.items()},
    }
    for key, item in value.items():
        if isinstance(item, list) and item and isinstance(item[0], dict):
            result["rows"] = len(item)
            result["rowKeys"] = list(item[0])
            result["sample"] = item[0]
            break
    return result


def main():
    output = {}
    for path in PATHS:
        try:
            output[path] = inspect(get(path))
        except Exception as error:
            output[path] = {"error": type(error).__name__, "message": str(error)}
    mobile_url = (
        "https://dld.qzapp.z.qq.com/qpet/cgi-bin/phonepk"
        "?zapp_uin=&B_UID=0&sid=&channel=0&g_ut=1&cmd=newmercenary"
    )
    request = urllib.request.Request(
        mobile_url,
        headers={
            "Cookie": read_cookie(),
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
    for match in re.finditer(r"(?:cmd=|form|action=|href=)", html):
        matches.append(html[max(0, match.start() - 160) : match.start() + 480])
        if len(matches) >= 20:
            break
    output["mobile"] = {
        "bytes": len(raw),
        "matches": matches,
    }
    print(json.dumps(output, ensure_ascii=True, indent=2))


if __name__ == "__main__":
    main()
