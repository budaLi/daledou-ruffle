# -*- coding: utf-8 -*-
"""模拟 OneBot 11 框架：顶替 NapCat / go-cqhttp 接收 dld-qqbot 服务
发出的 send_group_msg / send_private_msg，并打印到终端，
便于在没有真实 QQ 账号的情况下本地测试「群命令 -> 回帖」全链路。

用法（先启动 run.py，且 onebot.http_base 指向本 mock 的监听地址）：
    python tools/onebot_mock.py                 # 监听 127.0.0.1:9999（默认，匹配 config.json）
    python tools/onebot_mock.py --port 3000     # 换端口（如 NapCat 正向 HTTP 默认 3000）
    python tools/onebot_mock.py --token xxx     # 校验服务发来的 Authorization: Bearer

按 Ctrl+C 停止。
"""

import argparse
import json
import sys
import threading

try:
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
except ImportError:  # pragma: no cover
    from http.server import BaseHTTPRequestHandler
    from SocketServer import ThreadingMixIn
    from BaseHTTPServer import HTTPServer

    class ThreadingHTTPServer(ThreadingMixIn, HTTPServer):  # noqa: D101
        daemon_threads = True

_LOCK = threading.Lock()
_NEXT_ID = [100000]


def flatten_message(message):
    """把 OneBot 消息（字符串或段列表）转成纯文本，便于终端展示。"""
    if isinstance(message, str):
        return message
    parts = []
    if isinstance(message, list):
        for seg in message:
            if isinstance(seg, dict) and seg.get("type") == "text":
                parts.append((seg.get("data") or {}).get("text") or "")
            elif isinstance(seg, str):
                parts.append(seg)
    return "".join(parts)


class MockHandler(BaseHTTPRequestHandler):
    server_version = "OneBotMock/1.0"
    token = ""  # 由 main() 注入

    def log_message(self, fmt, *args):  # 静默默认访问日志
        pass

    def _send(self, obj, status=200):
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):  # noqa: N802（http.server 约定）
        length = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(length) if length > 0 else b"{}"
        try:
            data = json.loads(raw.decode("utf-8", "replace"))
        except ValueError:
            self._send({"status": "failed", "retcode": 1400,
                        "data": None, "msg": "bad json"}, 400)
            return
        if not isinstance(data, dict):
            self._send({"status": "failed", "retcode": 1400,
                        "data": None, "msg": "bad payload"}, 400)
            return
        if MockHandler.token:
            auth = self.headers.get("Authorization") or ""
            if auth != "Bearer " + MockHandler.token:
                self._send({"status": "failed", "retcode": 1401,
                            "data": None, "msg": "access denied"}, 403)
                return
        action = data.get("action") or ""
        params = data.get("params") or {}
        self._show(action, params)
        with _LOCK:
            _NEXT_ID[0] += 1
            mid = _NEXT_ID[0]
        self._send({"status": "ok", "retcode": 0,
                    "data": {"message_id": mid},
                    "echo": data.get("echo")})

    def _show(self, action, params):
        if action == "send_group_msg":
            print("[群 %s] %s" % (params.get("group_id"),
                                  flatten_message(params.get("message"))))
        elif action == "send_private_msg":
            print("[私聊 %s] %s" % (params.get("user_id"),
                                    flatten_message(params.get("message"))))
        elif action:
            print("[%s] %s" % (action, json.dumps(params, ensure_ascii=False)))
        else:
            print("[未知请求] %s" % json.dumps(params, ensure_ascii=False))
        sys.stdout.flush()


def main():
    parser = argparse.ArgumentParser(description="模拟 OneBot 11 框架（接收 dld-qqbot 的回帖）")
    parser.add_argument("--listen", default="127.0.0.1", help="监听地址（默认 127.0.0.1）")
    parser.add_argument("--port", type=int, default=9999,
                        help="监听端口（默认 9999，与 config.json 的 onebot.http_base 一致）")
    parser.add_argument("--token", default="",
                        help="校验服务发来的 Authorization: Bearer（对应服务端 onebot.token）")
    args = parser.parse_args()

    MockHandler.token = args.token
    try:
        httpd = ThreadingHTTPServer((args.listen, args.port), MockHandler)
    except OSError as exc:
        print("启动失败（端口被占用？）：%s" % exc)
        return 1

    print("OneBot mock 框架已监听 http://%s:%s" % (args.listen, args.port))
    print("服务发来的 send_group_msg / send_private_msg 会打印在这里；Ctrl+C 停止")
    sys.stdout.flush()
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        print("\n已停止")
    finally:
        httpd.server_close()
    return 0


if __name__ == "__main__":
    sys.exit(main())