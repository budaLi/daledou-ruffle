# -*- coding: utf-8 -*-
"""OneBot 11 客户端与事件解析（stdlib urllib，无第三方依赖）。

- 出站：本服务 POST http://<框架>/ 调用 send_group_msg 等 API；
- 入站：机器人框架把群消息事件 POST 到本服务 /onebot/event。
"""

import json

try:
    from urllib.request import Request, urlopen
    from urllib.error import URLError
except ImportError:  # Python 2 兜底（本服务仅支持 Python 3.7+）
    from urllib2 import Request, urlopen, URLError  # noqa: F401


class OneBotError(Exception):
    pass


class OneBotClient(object):
    def __init__(self, http_base, token="", timeout=10):
        self.http_base = (http_base or "").rstrip("/")
        self.token = token or ""
        self.timeout = timeout

    def call(self, action, params):
        """调用 OneBot HTTP API，返回响应 JSON。失败抛 OneBotError。"""
        if not self.http_base:
            raise OneBotError("未配置 onebot.http_base")
        url = self.http_base + "/"
        payload = json.dumps({"action": action, "params": params}).encode("utf-8")
        headers = {"Content-Type": "application/json"}
        if self.token:
            headers["Authorization"] = "Bearer " + self.token
        req = Request(url, data=payload, headers=headers)
        try:
            resp = urlopen(req, timeout=self.timeout)
            body = resp.read().decode("utf-8", "replace")
        except URLError as exc:
            raise OneBotError("连接机器人框架失败：%s" % exc)
        except Exception as exc:  # noqa: BLE001
            raise OneBotError("调用 %s 失败：%s" % (action, exc))
        try:
            data = json.loads(body)
        except ValueError:
            raise OneBotError("机器人框架返回非 JSON：%s" % body[:200])
        if data.get("status") != "ok":
            raise OneBotError("框架返回错误：%s" % body[:200])
        return data.get("data")

    def send_group_msg(self, group_id, text):
        return self.call("send_group_msg", {"group_id": int(group_id), "message": text})

    def send_private_msg(self, user_id, text):
        return self.call("send_private_msg", {"user_id": int(user_id), "message": text})


def parse_group_event(event):
    """从 OneBot 11 事件中提取群消息信息。

    :return: {"group_id", "user_id", "text"} 或 None（非群消息/空消息）
    """
    if not isinstance(event, dict):
        return None
    if event.get("post_type") != "message":
        return None
    if event.get("message_type") != "group":
        return None
    text = event.get("raw_message") or ""
    if not text:
        segments = event.get("message") or []
        if isinstance(segments, list):
            parts = []
            for seg in segments:
                if isinstance(seg, dict) and seg.get("type") == "text":
                    data = seg.get("data") or {}
                    parts.append(data.get("text") or "")
            text = "".join(parts)
    text = text.strip()
    if not text:
        return None
    try:
        group_id = int(event.get("group_id") or 0)
        user_id = int(event.get("user_id") or 0)
    except (TypeError, ValueError):
        return None
    if group_id <= 0:
        return None
    return {"group_id": group_id, "user_id": user_id, "text": text}