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
        return parse_response(response.read())


def main():
    vip = get("/cgi-bin/petpk?cmd=ledouvip")
    shop = get(
        "/cgi-bin/petpk?cmd=view&kind=0&sub=2&shop=0&page=1&type=1"
        "&selfuin=1364826576"
    )
    ids = {"3108", "3109", "3110", "3112"}
    items = [
        {
            "id": item.get("id"),
            "name": item.get("name"),
            "shop": item.get("shop"),
            "price": item.get("price"),
            "redprice": item.get("redprice"),
            "nonvipprice": item.get("nonvipprice"),
            "not_for_sale": item.get("not_for_sale"),
        }
        for item in shop.get("info", [])
        if str(item.get("id")) in ids
    ]
    print(json.dumps({"vip": vip, "items": items}, ensure_ascii=True, indent=2))


if __name__ == "__main__":
    main()
