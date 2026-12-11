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


def keys(value):
    return list(value) if isinstance(value, dict) else type(value).__name__


def main():
    account = "1364826576"
    data = get(f"/cgi-bin/petpk?cmd=visit&puin={account}&kind=1")
    result = {
        "visit": {
            "result": data.get("result"),
            "msg": data.get("msg"),
            "keys": keys(data),
        }
    }
    if data.get("result") == "0":
        result["visit"].update(
            {
                "baseinfo": keys(data.get("baseinfo")),
                "status": keys(data.get("status")),
                "badges": keys(data.get("badges")),
                "goods": type(data.get("goods")).__name__,
                "skill": type(data.get("skill")).__name__,
                "tudi": keys(data.get("tudi")),
                "shifu": keys(data.get("shifu")),
                "marry": keys(data.get("marry")),
                "brother": keys(data.get("brother")),
                "weapon_extra": keys(data.get("weapon_extra")),
                "statusSample": (
                    data.get("status", [None])[0]
                    if isinstance(data.get("status"), list)
                    else None
                ),
                "goodsPrefix": str(data.get("goods"))[:180],
                "skillPrefix": str(data.get("skill"))[:180],
                "inscSample": (
                    data.get("insc_info", [None])[0]
                    if isinstance(data.get("insc_info"), list)
                    else None
                ),
            }
        )
        for key in ("tudi", "badges", "weapon_extra"):
            value = data.get(key)
            result[f"{key}Sample"] = value[0] if isinstance(value, list) and value else None
        for key in ("shifu", "marry", "brother"):
            result[f"{key}Sample"] = data.get(key)
    applications = get("/cgi-bin/petpk?cmd=friend_change&op=getapplylist")
    result["applications"] = {
        "result": applications.get("result"),
        "msg": applications.get("msg"),
        "keys": keys(applications),
        "applySample": (
            applications.get("apply", [None])[0]
            if isinstance(applications.get("apply"), list)
            else None
        ),
    }
    print(json.dumps(result, ensure_ascii=True, indent=2))


if __name__ == "__main__":
    main()
