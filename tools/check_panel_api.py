import concurrent.futures
import json
import re
import subprocess
import urllib.request


DEVICE = "c004af1e"
PACKAGE = "cn.daledou.assistant"
ACCOUNT = "1364826576"
BASE_URL = "https://fight.pet.qq.com"

ENDPOINTS = {
    "character": f"/cgi-bin/petpk?cmd=visit&puin={ACCOUNT}&kind=1",
    "friends": f"/cgi-bin/petpk?cmd=view&kind=1&sub=1&selfuin={ACCOUNT}",
    "faction_friends": "/cgi-bin/petpk?cmd=viewmember",
    "fight_friends": f"/cgi-bin/petpk?cmd=view&kind=1&sub=3&selfuin={ACCOUNT}",
    "shop": f"/cgi-bin/petpk?cmd=view&kind=0&sub=2&shop=0&page=1&type=1&selfuin={ACCOUNT}",
    "bag": f"/cgi-bin/petpk?cmd=view&kind=0&sub=2&type=4&selfuin={ACCOUNT}",
    "upgrade": "/cgi-bin/petpk?cmd=updatelist",
    "awaken": "/cgi-bin/petpk?cmd=awaken",
    "soul": "/cgi-bin/petpk?cmd=viewpearl",
    "soulup": "/cgi-bin/petpk?cmd=viewupgradepearl",
    "charged": "/cgi-bin/petpk?cmd=exchange&subtype=15",
    "astrolabe": "/cgi-bin/petpk?cmd=astrolabe&op=index",
    "starlight": "/cgi-bin/petpk?cmd=astrolabe&op=viewupgrade&gem_type=1",
    "meridian": "/cgi-bin/petpk?cmd=intfmerid",
    "mercenary": "/cgi-bin/petpk?cmd=mercenary&sub=1",
    "tower": "/cgi-bin/petpk?cmd=towerfight&type=3",
    "faction": "/cgi-bin/petpk?cmd=viewfaction&id=0",
    "ranking": "/cgi-bin/petpk?cmd=rank&kind=1&page=1&sev=1",
    "world": "/cgi-bin/petpk?cmd=thronesbattle",
}


def read_cookie():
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
    return json.loads(raw)[ACCOUNT]["cookie"]


def parse_response(raw):
    text = raw.decode("gbk", "replace")
    start = text.find("{")
    end = text.rfind("}")
    text = text[start : end + 1]
    text = re.sub(r'\\(?![\\"/bfnrtu])', "", text)
    text = re.sub(r",\s*([}\]])", r"\1", text)
    text = re.sub(r"\bundefined\b", "null", text)
    return json.loads(text)


def inspect_panel(item, cookie):
    name, path = item
    request = urllib.request.Request(
        BASE_URL + path,
        headers={
            "Cookie": cookie,
            "Referer": BASE_URL + "/newindex.html",
            "User-Agent": "Mozilla/5.0",
        },
    )
    with urllib.request.urlopen(request, timeout=25) as response:
        data = parse_response(response.read())
    array = next(
        (
            value
            for value in data.values()
            if isinstance(value, list)
            and value
            and isinstance(value[0], dict)
        ),
        [],
    )
    return name, {
        "result": data.get("result"),
        "keys": {key: type(value).__name__ for key, value in data.items()},
        "rows": len(array),
        "rowKeys": list(array[0]) if array else [],
    }


def main():
    cookie = read_cookie()
    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
        result = dict(pool.map(lambda item: inspect_panel(item, cookie), ENDPOINTS.items()))
    print(json.dumps(result, ensure_ascii=True, indent=2))


if __name__ == "__main__":
    main()
