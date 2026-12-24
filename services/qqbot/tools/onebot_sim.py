# -*- coding: utf-8 -*-
"""模拟 OneBot 11 群消息事件：不接真 QQ 机器人框架也能测试
dld-qqbot 服务的 /onebot/event 接收 -> 命令解析 -> 回帖 链路。

用法（先启动 run.py；想看回帖内容需同时启动 tools/onebot_mock.py 或真框架）：
    python tools/onebot_sim.py                      # 默认发 "#帮助"
    python tools/onebot_sim.py "#任务"              # 位置参数指定命令文本
    python tools/onebot_sim.py --text "#竞技场 1364826576"
    python tools/onebot_sim.py --group 123456 --user 88888

默认值来自 ../config.json：listen/port（服务地址）、token（鉴权）、
onebot.allowed_groups[0]（默认测试群号，保证通过群白名单校验）。
"""

import argparse
import json
import os
import random
import sys
import time

try:
    from urllib.request import Request, urlopen
    from urllib.error import URLError, HTTPError
except ImportError:  # Python 2 兜底（本脚本仅支持 Python 3.7+）
    from urllib2 import Request, urlopen, HTTPError, URLError  # noqa: F401

HERE = os.path.dirname(os.path.abspath(__file__))
PKG = os.path.abspath(os.path.join(HERE, ".."))
DEFAULT_CONFIG = os.path.join(PKG, "config.json")


def load_cfg(path):
    """读取配置文件；不存在或损坏时返回空 dict（全部用默认值）。"""
    if not os.path.isfile(path):
        return {}
    try:
        with open(path, "r", encoding="utf-8") as fh:
            data = json.load(fh)
        return data if isinstance(data, dict) else {}
    except (ValueError, OSError):
        return {}


def build_event(text, group_id, user_id):
    """构造 OneBot 11 群消息事件。

    同时带 raw_message 与 message 段（与 NapCat 等真实框架的推送一致），
    服务端 parse_group_event 两种都能解析。
    """
    return {
        "time": int(time.time()),
        "post_type": "message",
        "message_type": "group",
        "sub_type": "normal",
        "message_id": random.randint(1, 2 ** 31 - 1),
        "group_id": group_id,
        "user_id": user_id,
        "anonymous": None,
        "message": [
            {"type": "text", "data": {"text": text}},
        ],
        "raw_message": text,
        "font": 0,
    }


def main():
    parser = argparse.ArgumentParser(description="模拟 OneBot 11 群消息事件")
    parser.add_argument("text", nargs="?", default="",
                        help="群消息文本（与 --text 等价，默认 #帮助）")
    parser.add_argument("--text", dest="text_opt", default="",
                        help="群消息文本（优先于位置参数）")
    parser.add_argument("--config", default=DEFAULT_CONFIG,
                        help="config.json 路径（读取端口/token/allowed_groups）")
    parser.add_argument("--base", default="",
                        help="服务地址，默认取 config 的 http://listen:port")
    parser.add_argument("--token", default=None,
                        help="服务 token，默认取 config.json 的 token")
    parser.add_argument("--group", type=int, default=0,
                        help="群号，默认取 onebot.allowed_groups[0]")
    parser.add_argument("--user", type=int, default=10001,
                        help="发送者 QQ 号（默认 10001）")
    parser.add_argument("--auth", choices=["header", "query"], default="header",
                        help="token 发送方式：请求头 X-Token（默认）或 URL 参数")
    args = parser.parse_args()

    cfg = load_cfg(args.config)
    text = args.text_opt or args.text or "#帮助"
    listen = cfg.get("listen") or "127.0.0.1"
    port = int(cfg.get("port") or 8765)
    base = (args.base or "http://%s:%s" % (listen, port)).rstrip("/")
    token = args.token if args.token is not None else (cfg.get("token") or "")
    onebot = cfg.get("onebot") or {}
    allowed = [int(g) for g in (onebot.get("allowed_groups") or [])]
    group = args.group or (allowed[0] if allowed else 123456)

    url = base + "/onebot/event"
    headers = {"Content-Type": "application/json"}
    if token and args.auth == "header":
        headers["X-Token"] = token
    elif token and args.auth == "query":
        url += "?token=" + token
    payload = json.dumps(build_event(text, group, args.user),
                         ensure_ascii=False).encode("utf-8")

    print("== 模拟 OneBot 11 群消息 ==")
    print("  文本   : %s" % text)
    if allowed:
        mark = "" if group in allowed else "  <-- 不在 allowed_groups，服务端会静默忽略！"
        print("  群号   : %s（白名单：%s）%s" % (group, "、".join(str(g) for g in allowed), mark))
    else:
        print("  群号   : %s（未设群白名单）" % group)
    print("  发送者 : %s" % args.user)
    print("  目标   : %s" % url)
    print("  鉴权   : %s" % ("token（%s 方式）" % args.auth if token else "无（config 未设 token）"))

    try:
        req = Request(url, data=payload, headers=headers)
        resp = urlopen(req, timeout=10)
        body = resp.read().decode("utf-8", "replace")
        print("  结果   : HTTP %s %s" % (resp.getcode(), body.strip()))
    except HTTPError as exc:
        detail = (exc.read() or b"").decode("utf-8", "replace").strip()
        print("  结果   : HTTP %s %s" % (exc.code, detail))
        if exc.code == 401:
            print("  提示   : token 不匹配，检查 config.json 的 token 与 --token")
        return 1
    except URLError as exc:
        print("  结果   : 连接失败：%s" % exc)
        print("  提示   : run.py 启动了吗？监听地址/端口与 config 一致吗？")
        return 1

    print("")
    print("事件已受理（服务端后台线程处理）。回帖会发给 onebot.http_base 指向的")
    print("OneBot 框架；若没跑真框架（NapCat 等），请先启动 tools/onebot_mock.py，")
    print("回帖内容会打印在它的终端里。")
    return 0


if __name__ == "__main__":
    sys.exit(main())