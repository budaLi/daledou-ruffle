import json
import urllib.request

from check_panel_api import BASE_URL, parse_response, read_cookie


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
        return response.read()


def main():
    result = {}
    for name, path, key in (
        (
            "shop",
            "/cgi-bin/petpk?cmd=view&kind=0&sub=2&shop=0&page=1&type=1"
            "&selfuin=1364826576",
            "info",
        ),
        (
            "bag",
            "/cgi-bin/petpk?cmd=view&kind=0&sub=2&type=4&selfuin=1364826576",
            "bag",
        ),
    ):
        data = parse_response(get(path))
        result[name] = [
            {
                "id": row.get("id"),
                "pic": row.get("pic"),
                "name": row.get("name"),
            }
            for row in data[key][:12]
        ]
    image_url = "https://fightimg.pet.qq.com/img/8893.png"
    request = urllib.request.Request(
        image_url,
        headers={"User-Agent": "Mozilla/5.0"},
    )
    with urllib.request.urlopen(request, timeout=25) as response:
        result["image"] = {
            "status": response.status,
            "contentType": response.headers.get("content-type"),
            "bytes": len(response.read()),
        }
    print(json.dumps(result, ensure_ascii=True, indent=2))


if __name__ == "__main__":
    main()
