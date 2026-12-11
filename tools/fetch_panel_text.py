import sys
import urllib.request

from check_panel_api import BASE_URL, read_cookie


def main():
    path = sys.argv[1]
    request = urllib.request.Request(
        BASE_URL + path,
        headers={
            "Cookie": read_cookie(),
            "Referer": BASE_URL + "/newindex.html",
            "User-Agent": "Mozilla/5.0",
        },
    )
    with urllib.request.urlopen(request, timeout=25) as response:
        text = response.read().decode("gbk", "replace")
    sys.stdout.buffer.write(text.encode("utf-8"))


if __name__ == "__main__":
    main()
