# -*- coding: utf-8 -*-
"""dld CLI 包装：subprocess 调用、账号读取、任务清单解析。

注意：
- dld 会写共享的 cookies.json / config/，所有调用经全局锁串行化；
- API 层绝不向外返回 cookie 原文，只返回 QQ 号；
- 输出按 UTF-8 解码（Rust 侧 stdout 固定 UTF-8）。
"""

import json
import os
import re
import subprocess
import threading
import time


class DldError(Exception):
    """dld 调用失败（二进制缺失、超时等）。"""

    def __init__(self, message, code=None, output=""):
        Exception.__init__(self, message)
        self.code = code
        self.output = output


# 同一时刻只允许一个 dld 进程在跑，避免并发写坏共享配置文件
_RUN_LOCK = threading.Lock()


class DldRunner(object):
    def __init__(self, binary, data_dir=None, timeout=900):
        self.binary = binary
        self._data_dir = data_dir or ""
        self.timeout = timeout
        self._tasks_cache = None  # (timestamp, [task dicts])
        self._tasks_ttl = 120.0

    # ------------------------------------------------------------------ 路径

    @property
    def data_dir(self):
        """dld 数据目录（cookies.json 所在处）。"""
        if self._data_dir:
            return self._data_dir
        base = os.environ.get("LOCALAPPDATA") or os.environ.get("APPDATA") or os.path.expanduser("~")
        return os.path.join(base, "gaoyuanqi", "dld", "data")

    @property
    def cookies_file(self):
        return os.path.join(self.data_dir, "cookies.json")

    def binary_ok(self):
        return bool(self.binary) and os.path.isfile(self.binary)

    # ------------------------------------------------------------------ 调用

    def run(self, args, timeout=None, use_lock=True):
        """执行 dld 子命令，返回 {"ok", "code", "output"}。

        超时抛 DldError；dld 自身报错（exit code != 0）不抛，由调用方看 output。
        """
        if not self.binary_ok():
            raise DldError("dld 二进制不存在：%s" % self.binary)
        timeout = timeout or self.timeout
        argv = [self.binary] + list(args)
        creationflags = getattr(subprocess, "CREATE_NO_WINDOW", 0x08000000)
        ctx = _RUN_LOCK if use_lock else _nullcontext()
        with ctx:
            try:
                proc = subprocess.run(
                    argv,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.STDOUT,
                    timeout=timeout,
                    creationflags=creationflags,
                )
            except subprocess.TimeoutExpired:
                raise DldError("dld 任务超时（%s 秒）：%s" % (timeout, " ".join(args)))
            except OSError as exc:
                raise DldError("无法启动 dld：%s" % exc)
        output = (proc.stdout or b"").decode("utf-8", "replace")
        return {"ok": proc.returncode == 0, "code": proc.returncode, "output": output}

    # ------------------------------------------------------------------ 账号

    def accounts(self):
        """读取 cookies.json，返回 [{"qq": "..."}]。绝不包含 cookie 内容。"""
        path = self.cookies_file
        if not os.path.isfile(path):
            return []
        try:
            with open(path, "r", encoding="utf-8") as fh:
                data = json.load(fh)
        except (ValueError, OSError):
            return []
        if not isinstance(data, dict):
            return []
        result = []
        for qq in data.keys():
            result.append({"qq": str(qq)})
        return result

    def has_account(self, qq):
        for acc in self.accounts():
            if acc["qq"] == str(qq):
                return True
        return False

    def register(self, raw_cookie):
        """登记账号：dld 登记 "<raw cookie>"。cookie 只进不出。"""
        return self.run(["登记", raw_cookie])

    def unregister(self, qq):
        return self.run(["注销", str(qq)])

    # ------------------------------------------------------------------ 任务

    def _all_commands(self):
        """解析 `dld --help` 得到全部命令（含管理命令），带 TTL 缓存。"""
        now = time.time()
        if self._tasks_cache and now - self._tasks_cache[0] < self._tasks_ttl:
            return self._tasks_cache[1]
        try:
            res = self.run(["--help"], timeout=30)
        except DldError:
            return []
        cmds = _parse_help(res["output"])
        if cmds:
            self._tasks_cache = (now, cmds)
        return cmds

    def tasks(self):
        """任务清单 [{"name", "desc"}]（不含登记/注销等管理命令），供展示。"""
        return [t for t in self._all_commands() if t["name"] not in _ADMIN_COMMANDS]

    def all_task_names(self):
        """全部命令名集合（含管理命令），用于校验群消息里的任务名。"""
        return set(t["name"] for t in self._all_commands())

    def all_tasks(self):
        """全部命令 [{"name", "desc"}]（含管理命令），供展示白名单内容。"""
        return list(self._all_commands())


class _nullcontext(object):
    def __enter__(self):
        return None

    def __exit__(self, *exc):
        return False


_CMD_LINE = re.compile(r"^\s{2}([^\s]+)\s{2,}(\S.*)$")

# 管理/工具类命令：不出现在任务清单里；登记/注销 额外禁止群内执行
_ADMIN_COMMANDS = ("登记", "注销", "标准目录", "同步配置")


def _parse_help(help_output):
    """从 `dld --help` 输出提取全部命令名与描述。

    形如：
        Commands:
          登记          添加或更新Cookie、创建配置文件
          注销          从标准目录移除Cookie、配置、日志
    """
    tasks = []
    in_commands = False
    for line in help_output.splitlines():
        stripped = line.strip()
        if stripped == "Commands:":
            in_commands = True
            continue
        if not in_commands:
            continue
        if not stripped:
            continue
        match = _CMD_LINE.match(line)
        if match:
            name = match.group(1).strip()
            desc = match.group(2).strip()
            tasks.append({"name": name, "desc": desc})
    return tasks