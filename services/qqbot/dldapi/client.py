# -*- coding: utf-8 -*-
"""dld 本地 API 客户端 SDK（纯标准库）。

供 QQ 机器人或其他调用方使用：

    from dldapi.client import DldApiClient

    api = DldApiClient("http://127.0.0.1:8765", token="你的token")
    print(api.health())
    print(api.tasks())
    result = api.run_task("代玩", qq="1364826576")   # 同步等待
    print(result["status"], result["output"])

    # 长任务建议异步 + 轮询：
    rec = api.run_task("代玩", wait=False)
    while True:
        rec = api.task_status(rec["id"])
        if rec["status"] in ("done", "error"):
            break
        time.sleep(5)
"""

import json

try:
    from urllib.request import Request, urlopen
    from urllib.error import HTTPError, URLError
except ImportError:  # pragma: no cover
    from urllib2 import Request, urlopen, HTTPError, URLError  # noqa: F401


class DldApiError(Exception):
    """API 调用失败（网络错误、HTTP 错误码、服务返回错误）。"""

    def __init__(self, message, status=None, payload=None):
        Exception.__init__(self, message)
        self.status = status
        self.payload = payload


class DldApiClient(object):
    def __init__(self, base_url="http://127.0.0.1:8765", token=None, timeout=60):
        self.base_url = (base_url or "").rstrip("/")
        self.token = token or ""
        self.timeout = timeout

    # ---------------------------------------------------------------- 底层

    def _request(self, method, path, data=None, timeout=None):
        url = self.base_url + path
        body = None
        headers = {"Accept": "application/json"}
        if data is not None:
            body = json.dumps(data, ensure_ascii=False).encode("utf-8")
            headers["Content-Type"] = "application/json; charset=utf-8"
        if self.token:
            headers["X-Token"] = self.token
        req = Request(url, data=body, headers=headers)
        req.get_method = lambda: method
        timeout = timeout if timeout is not None else self.timeout
        try:
            resp = urlopen(req, timeout=timeout)
            raw = resp.read().decode("utf-8", "replace")
            status = resp.getcode()
        except HTTPError as exc:
            raw = exc.read().decode("utf-8", "replace") if exc.fp else ""
            status = exc.code
            payload = _try_json(raw)
            msg = (payload or {}).get("error") or raw[:200] or ("HTTP %s" % status)
            raise DldApiError(msg, status=status, payload=payload)
        except URLError as exc:
            raise DldApiError("无法连接 API 服务（%s）：%s" % (url, exc.reason))
        except Exception as exc:  # noqa: BLE001
            raise DldApiError("请求失败：%s" % exc)
        payload = _try_json(raw)
        if payload is None:
            raise DldApiError("服务返回非 JSON：%s" % raw[:200], status=status)
        if status >= 400:
            raise DldApiError(payload.get("error") or ("HTTP %s" % status),
                              status=status, payload=payload)
        return payload

    # ---------------------------------------------------------------- 接口

    def health(self):
        """GET /health —— 服务健康检查。"""
        return self._request("GET", "/health", timeout=10)

    def tasks(self):
        """GET /api/tasks —— {"tasks": [...], "whitelist": [...]}"""
        return self._request("GET", "/api/tasks", timeout=30)

    def accounts(self):
        """GET /api/accounts —— 已登记账号（仅 QQ 号）。"""
        return self._request("GET", "/api/accounts", timeout=10)

    def register(self, raw_cookie):
        """POST /api/accounts/register —— 登记账号（cookie 原文）。"""
        return self._request("POST", "/api/accounts/register",
                             {"raw_cookie": raw_cookie}, timeout=30)

    def unregister(self, qq):
        """POST /api/accounts/unregister —— 注销账号。"""
        return self._request("POST", "/api/accounts/unregister",
                             {"qq": str(qq)}, timeout=30)

    def run_task(self, name, qq=None, wait=True, timeout=None):
        """POST /api/task —— 执行任务。

        wait=True（默认）阻塞至任务完成，返回完整记录（含 output）；
        wait=False 立即返回 {"id", "status": "running", ...}，用 task_status 轮询。
        """
        if timeout is None and wait:
            timeout = self.timeout
        payload = {"name": name, "wait": bool(wait)}
        if qq:
            payload["qq"] = str(qq)
        return self._request("POST", "/api/task", payload, timeout=timeout)

    def task_status(self, task_id):
        """GET /api/task/<id> —— 查询异步任务记录。"""
        return self._request("GET", "/api/task/%s" % task_id, timeout=15)

    # ---------------------------------------------------------------- 便捷

    def wait_task(self, task_id, interval=5.0, max_wait=1800):
        """轮询直到任务结束（done/error/rejected），返回最终记录。"""
        import time
        deadline = time.time() + max_wait
        while time.time() < deadline:
            rec = self.task_status(task_id)
            if rec.get("status") in ("done", "error", "rejected"):
                return rec
            time.sleep(interval)
        raise DldApiError("等待任务超时：%s" % task_id)


def _try_json(raw):
    try:
        return json.loads(raw)
    except ValueError:
        return None