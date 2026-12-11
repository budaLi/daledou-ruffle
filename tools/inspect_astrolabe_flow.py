import json
import re
import urllib.request

from check_panel_api import BASE_URL, parse_response, read_cookie


def get_bytes(path):
    request = urllib.request.Request(
        BASE_URL + path,
        headers={
            "Cookie": read_cookie(),
            "Referer": BASE_URL + "/newindex.html",
            "User-Agent": "Mozilla/5.0",
        },
    )
    with urllib.request.urlopen(request, timeout=25) as response:
        return response.read()


def main():
    data = parse_response(
        get_bytes("/cgi-bin/petpk?cmd=astrolabe&op=index")
    )
    empty_sockets = [
        (star.get("id"), socket)
        for star in data["stars"]
        for socket in star.get("sockets", [])
        if str(socket.get("gem")) in ("", "0", "None")
    ]
    activated = next(
        (
            star
            for star in data["stars"]
            if star.get("activated") == "1" and star.get("sockets")
        ),
        None,
    )
    if not activated:
        print(json.dumps({"activated": None}, ensure_ascii=True))
        return
    socket = activated["sockets"][0]
    path = (
        f"/game/stoneMosaic.html?id={activated['id']}&type=0"
        f"&kind={socket.get('kind')}&starid={activated['id']}"
    )
    raw = get_bytes(path)
    try:
        html = raw.decode("utf-8")
    except UnicodeDecodeError:
        html = raw.decode("gbk", "replace")
    matches = []
    for match in re.finditer(r"(?:cmd=|\$\.getJSON|\$\.get\()", html):
        matches.append(html[max(0, match.start() - 180) : match.start() + 520])
        if len(matches) >= 12:
            break
    print(
        json.dumps(
            {
                "star": activated,
                "emptySockets": empty_sockets[:10],
                "insertView": parse_response(
                    get_bytes(
                        "/cgi-bin/petpk?cmd=astrolabe&op=viewinsert"
                        f"&gem_kind={socket.get('kind')}&star_id={activated['id']}"
                        "&socket=0&gem_type=1"
                    )
                ),
                "path": path,
                "bytes": len(raw),
                "matches": matches,
            },
            ensure_ascii=True,
            indent=2,
        )
    )


if __name__ == "__main__":
    main()
