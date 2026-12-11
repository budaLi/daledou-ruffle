import shlex
import subprocess
import sys

from check_panel_api import BASE_URL, DEVICE, PACKAGE, read_cookie


def main():
    path = sys.argv[1].strip().strip("\"'").replace("*", "&")
    cookie = read_cookie()
    url = path if path.startswith(("http://", "https://")) else BASE_URL + path
    command = " ".join(
        [
            "curl",
            "-sS",
            "--max-time",
            "25",
            "-H",
            shlex.quote("Cookie: " + cookie),
            "-H",
            shlex.quote("Referer: " + BASE_URL + "/newindex.html"),
            "-H",
            shlex.quote("User-Agent: Mozilla/5.0"),
            shlex.quote(url),
        ]
    )
    try:
        raw = subprocess.check_output(
            ["adb", "-s", DEVICE, "shell", command],
            stderr=subprocess.STDOUT,
        )
    except subprocess.CalledProcessError as error:
        raw = error.output
    sys.stdout.buffer.write(raw.decode("gbk", "replace").encode("utf-8"))


if __name__ == "__main__":
    main()
