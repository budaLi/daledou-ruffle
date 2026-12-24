# -*- coding: utf-8 -*-
"""HTTP 服务：本地 API + OneBot 事件接入。

路由：
  GET  /health                    健康检查
  GET  /api/tasks                 任务清单
  GET  /api/accounts              已登记账号（仅 QQ 号，不含 cookie）
  POST /api/accounts/register     {"raw_cookie": "..."} 登记账号
  POST /api/accounts/unregister   {"qq": "..."} 注销账号
  POST /api/task                  {"name", "qq"?, "wait"?} 执行任务
  GET  /api/task/<id>             查询异步任务结果
  POST /onebot/event              OneBot 11 群消息事件（机器人框架推入）

鉴权：配置了 token 时，/api/* 与 /onebot/event 需要
请求头 X-Token / Authorization: Bearer，或 URL 参数 ?token=。
"""

import json
import threading
import time
import uuid

try:
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
except ImportError:  # pragma: no cover
    from http.server import BaseHTTPRequestHandler
    from SocketServer import ThreadingMixIn
    from BaseHTTPServer import HTTPServer

    class ThreadingHTTPServer(ThreadingMixIn, HTTPServer):
        daemon_threads = True

from . import __version__
from . import commands as cmd
from .dld import DldError, DldRunner
from .onebot import OneBotClient, OneBotError, parse_group_event

_MAX_BODY = 1 * 1024 * 1024  # 1MB

# 禁止经任务接口/群消息执行的账号管理命令（cookie 不应出现在群聊文本里，
# 账号登记/注销请走 /api/accounts/register、/api/accounts/unregister）
_FORBIDDEN_TASKS = ("登记", "注销")


# ---------------------------------------------------------------------- 任务存储

class TaskStore(object):
    """内存任务记录，最多保留 100 条。"""

    def __init__(self, keep=100):
        self._lock = threading.Lock()
        self._items = {}
        self._order = []
        self._keep = keep

    def put(self, record):
        with self._lock:
            self._items[record["id"]] = record
            self._order.append(record["id"])
            while len(self._order) > self._keep:
                old = self._order.pop(0)
                self._items.pop(old, None)

    def get(self, task_id):
        with self._lock:
            return self._items.get(task_id)

    def update(self, task_id, **fields):
        with self._lock:
            rec = self._items.get(task_id)
            if rec is not None:
                rec.update(fields)
            return rec


# ---------------------------------------------------------------------- 服务核心

class ApiService(object):
    def __init__(self, cfg):
        self.cfg = cfg
        self.started_at = time.time()
        self.runner = DldRunner(
            binary=cfg.get("dld_binary") or "",
            data_dir=cfg.get("dld_data_dir") or "",
            timeout=int(cfg.get("task_timeout_sec") or 900),
        )
        onebot_cfg = cfg.get("onebot") or {}
        self.onebot = None
        if onebot_cfg.get("enabled"):
            self.onebot = OneBotClient(
                http_base=onebot_cfg.get("http_base") or "",
                token=onebot_cfg.get("token") or "",
            )
        self.store = TaskStore()
        self._bot_locks = {}  # group_id -> Lock，避免同群任务并发

    # ---------------------------------------------------------------- 任务

    def whitelist(self):
        return list(self.cfg.get("task_whitelist") or [])

    def is_task_allowed(self, name):
        wl = self.whitelist()
        if not wl:
            return True
        return name in wl

    def known_task_names(self):
        return self.runner.all_task_names()

    def submit_task(self, name, qq=None, wait=True, reply=None):
        """提交任务。wait=True 阻塞至完成并返回记录；False 立即返回（后台执行）。

        :param reply: 可选回调 fn(record)，完成后调用（用于回 QQ 群）
        """
        if name in _FORBIDDEN_TASKS:
            return {"id": None, "status": "rejected",
                    "error": "账号管理命令请走 /api/accounts 接口：%s" % name,
                    "task": name, "qq": qq}
        if not self.is_task_allowed(name):
            return {"id": None, "status": "rejected",
                    "error": "任务不在白名单：%s" % name, "task": name, "qq": qq}
        record = {
            "id": uuid.uuid4().hex[:12],
            "task": name,
            "qq": qq,
            "status": "running",
            "started_at": time.time(),
            "finished_at": None,
            "ok": None,
            "code": None,
            "output": "",
            "error": None,
        }
        self.store.put(record)
        if wait:
            self._execute(record, reply)
            return record
        worker = threading.Thread(
            target=self._execute, args=(record, reply),
            name="dld-task-%s" % record["id"],
        )
        worker.daemon = True
        worker.start()
        return record

    def _execute(self, record, reply):
        args = [record["task"]]
        if record.get("qq"):
            args += ["-q", str(record["qq"])]
        try:
            res = self.runner.run(args)
            record["ok"] = res["ok"]
            record["code"] = res["code"]
            record["output"] = res["output"]
            record["status"] = "done" if res["ok"] else "error"
        except DldError as exc:
            record["status"] = "error"
            record["ok"] = False
            record["error"] = str(exc)
            record["output"] = exc.output or ""
        except Exception as exc:  # noqa: BLE001
            record["status"] = "error"
            record["ok"] = False
            record["error"] = "内部错误：%s" % exc
        record["finished_at"] = time.time()
        self.store.update(record["id"], **{k: record[k] for k in
                                            ("status", "ok", "code", "output", "error", "finished_at")})
        if reply is not None:
            try:
                reply(record)
            except Exception:  # noqa: BLE001 回复失败不影响任务记录
                pass

    # ---------------------------------------------------------------- OneBot

    def handle_onebot_event(self, event):
        """处理机器人框架推来的事件（已在后台线程中）。"""
        info = parse_group_event(event)
        if not info:
            return
        onebot_cfg = self.cfg.get("onebot") or {}
        allowed = onebot_cfg.get("allowed_groups") or []
        if allowed and info["group_id"] not in [int(g) for g in allowed]:
            return
        prefix = onebot_cfg.get("command_prefix") or "#"
        parsed = cmd.parse(info["text"], prefix)
        if not parsed:
            return
        action, payload = parsed

        if action == "help":
            self._reply_group(info, cmd.build_help(prefix, self.whitelist(), len(self.runner.tasks())))
            return
        if action == "tasks":
            wl = self.whitelist()
            # 有白名单时传全量命令（白名单可能包含管理命令如 标准目录）
            tasks = self.runner.all_tasks() if wl else self.runner.tasks()
            self._reply_group(info, cmd.build_task_list(prefix, tasks, wl))
            return
        if action == "accounts":
            self._reply_group(info, self._accounts_text())
            return
        if action == "run":
            self._run_for_group(info, payload)
            return

    def _run_for_group(self, info, payload):
        task, qq = payload["task"], payload.get("qq")
        if task in _FORBIDDEN_TASKS:
            self._reply_group(info, "账号管理命令（登记/注销）不支持在群内执行，请使用 HTTP API。")
            return
        if not self.is_task_allowed(task):
            self._reply_group(info, "任务 %s 不在白名单内。" % task)
            return
        known = self.known_task_names()
        if known and task not in known:
            self._reply_group(info, "未知任务：%s（用 %s任务 查看清单）" % (task, (self.cfg.get("onebot") or {}).get("command_prefix", "#")))
            return
        group_id = info["group_id"]
        lock = self._bot_locks.setdefault(group_id, threading.Lock())
        if not lock.acquire(blocking=False):
            self._reply_group(info, "本群已有任务在执行，请等待完成。")
            return

        def reply(record):
            try:
                self._reply_group(info, self._format_result(record))
            finally:
                lock.release()

        self._reply_group(info, "【%s】已提交%s，执行中……" % (
            task, ("（账号 %s）" % qq) if qq else ""))
        self.submit_task(task, qq=qq, wait=False, reply=reply)

    def _format_result(self, record):
        head = "【%s】" % record["task"]
        if record.get("qq"):
            head += "（账号 %s）" % record["qq"]
        elapsed = ""
        if record.get("started_at") and record.get("finished_at"):
            elapsed = "，耗时 %.1fs" % (record["finished_at"] - record["started_at"])
        if record.get("status") == "done" and record.get("ok"):
            body = "完成%s\n%s" % (elapsed, record.get("output") or "(无输出)")
        else:
            err = record.get("error") or ""
            body = "失败%s\n%s" % (elapsed, err or (record.get("output") or "").strip()[:400])
        truncate = int((self.cfg.get("onebot") or {}).get("reply_truncate") or 1200)
        text = head + "\n" + body
        if truncate and len(text) > truncate:
            text = text[:truncate] + "\n……(已截断)"
        return text

    def _reply_group(self, info, text):
        if self.onebot is None:
            return
        try:
            self.onebot.send_group_msg(info["group_id"], text)
        except OneBotError:
            pass

    def _accounts_text(self):
        accounts = self.runner.accounts()
        if not accounts:
            return "暂无已登记账号。"
        lines = ["已登记账号（%s 个）：" % len(accounts)]
        for acc in accounts:
            lines.append("- %s" % acc["qq"])
        return "\n".join(lines)


# ---------------------------------------------------------------------- HTTP

class ApiHandler(BaseHTTPRequestHandler):
    server_version = "dld-qqbot/" + __version__
    api_service = None  # 由 serve() 注入

    # -- 基础 --------------------------------------------------------------

    def log_message(self, fmt, *args):  # 静默默认访问日志（可能含敏感 body）
        pass

    def _send_json(self, obj, status=200):
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _read_body(self):
        length = int(self.headers.get("Content-Length") or 0)
        if length <= 0:
            return {}
        if length > _MAX_BODY:
            raise ValueError("请求体过大")
        raw = self.rfile.read(length)
        ctype = (self.headers.get("Content-Type") or "").lower()
        if "application/json" in ctype or raw[:1] in (b"{", b"["):
            return json.loads(raw.decode("utf-8", "replace"))
        from urllib.parse import parse_qs
        return {k: v[0] for k, v in parse_qs(raw.decode("utf-8", "replace")).items()}

    def _authorized(self):
        token = self.api_service.cfg.get("token") or ""
        if not token:
            return True
        got = self.headers.get("X-Token") or ""
        if not got:
            auth = self.headers.get("Authorization") or ""
            if auth.startswith("Bearer "):
                got = auth[7:]
        if not got:
            from urllib.parse import urlparse, parse_qs
            query = parse_qs(urlparse(self.path).query)
            got = (query.get("token") or [""])[0]
        return got == token

    # -- 路由 --------------------------------------------------------------

    def do_GET(self):
        try:
            path = self.path.split("?", 1)[0]
            if path == "/health":
                self._handle_health()
            elif path.startswith("/api/"):
                self._handle_api_get(path)
            else:
                self._send_json({"error": "not found"}, 404)
        except Exception as exc:  # noqa: BLE001
            self._send_json({"error": str(exc)}, 500)

    def do_POST(self):
        try:
            path = self.path.split("?", 1)[0]
            if path == "/onebot/event":
                self._handle_onebot()
            elif path.startswith("/api/"):
                if not self._authorized():
                    self._send_json({"error": "unauthorized"}, 401)
                    return
                self._handle_api_post(path)
            else:
                self._send_json({"error": "not found"}, 404)
        except Exception as exc:  # noqa: BLE001
            self._send_json({"error": str(exc)}, 500)

    def _handle_health(self):
        svc = self.api_service
        self._send_json({
            "ok": True,
            "service": "dld-qqbot",
            "version": __version__,
            "uptime_sec": round(time.time() - svc.started_at, 1),
            "dld_ready": svc.runner.binary_ok(),
            "accounts": len(svc.runner.accounts()),
            "onebot_enabled": bool(svc.onebot),
        })

    def _handle_api_get(self, path):
        svc = self.api_service
        if not self._authorized():
            self._send_json({"error": "unauthorized"}, 401)
            return
        if path == "/api/tasks":
            self._send_json({
                "tasks": svc.runner.tasks(),
                "whitelist": svc.whitelist(),
            })
        elif path == "/api/accounts":
            self._send_json({"accounts": svc.runner.accounts()})
        elif path.startswith("/api/task/"):
            task_id = path[len("/api/task/"):]
            rec = svc.store.get(task_id)
            if rec is None:
                self._send_json({"error": "task not found"}, 404)
            else:
                self._send_json(rec)
        else:
            self._send_json({"error": "not found"}, 404)

    def _handle_api_post(self, path):
        svc = self.api_service
        body = self._read_body()
        if path == "/api/accounts/register":
            raw = (body.get("raw_cookie") or "").strip()
            if not raw:
                self._send_json({"error": "缺少 raw_cookie"}, 400)
                return
            res = svc.runner.register(raw)
            self._send_json({"ok": res["ok"], "code": res["code"],
                             "output": (res["output"] or "").strip()[:500]})
        elif path == "/api/accounts/unregister":
            qq = (body.get("qq") or "").strip()
            if not qq:
                self._send_json({"error": "缺少 qq"}, 400)
                return
            res = svc.runner.unregister(qq)
            self._send_json({"ok": res["ok"], "code": res["code"],
                             "output": (res["output"] or "").strip()[:500]})
        elif path == "/api/task":
            name = (body.get("name") or "").strip()
            if not name:
                self._send_json({"error": "缺少 name"}, 400)
                return
            qq = body.get("qq")
            wait = bool(body.get("wait", True))
            record = svc.submit_task(name, qq=str(qq) if qq else None, wait=wait)
            status = 202 if record.get("status") == "rejected" else 200
            self._send_json(record, status)
        else:
            self._send_json({"error": "not found"}, 404)

    def _handle_onebot(self):
        # 事件入口也校验 token（框架支持自定义头/参数时）
        if not self._authorized():
            self._send_json({"error": "unauthorized"}, 401)
            return
        body = self._read_body()
        svc = self.api_service
        # 立即应答，处理放后台线程（任务可能跑几分钟）
        threading.Thread(
            target=svc.handle_onebot_event, args=(body,),
            name="onebot-event", daemon=True,
        ).start()
        self._send_json({"ok": True})


def serve(cfg, svc=None):
    """启动 HTTP 服务（返回 httpd，由调用方 serve_forever）。"""
    if svc is None:
        svc = ApiService(cfg)
    handler = type("BoundHandler", (ApiHandler,), {"api_service": svc})
    addr = (cfg.get("listen") or "127.0.0.1", int(cfg.get("port") or 8765))
    httpd = ThreadingHTTPServer(addr, handler)
    httpd.daemon_threads = True
    return svc, httpd