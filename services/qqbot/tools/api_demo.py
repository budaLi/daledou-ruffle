# -*- coding: utf-8 -*-
"""API 客户端演示脚本：验证本地服务各接口连通性。

用法（在仓库任意目录，需先启动 run.py）：
    python services/qqbot/tools/api_demo.py                    # 只读检查
    python services/qqbot/tools/api_demo.py --register-file C:/tmp/acc_raw.json
    python services/qqbot/tools/api_demo.py --run 标准目录      # 执行指定任务（需在白名单内）
    python services/qqbot/tools/api_demo.py --run 代玩 --qq 1364826576 --async

环境变量：
    DLD_API_BASE   服务地址（默认 http://127.0.0.1:8765）
    DLD_API_TOKEN  服务 token（若配置了）
"""

import argparse
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
PKG = os.path.abspath(os.path.join(HERE, ".."))
if PKG not in sys.path:
    sys.path.insert(0, PKG)

from dldapi.client import DldApiClient, DldApiError


def main():
    parser = argparse.ArgumentParser(description="dld API 客户端演示")
    parser.add_argument("--base", default=os.environ.get("DLD_API_BASE", "http://127.0.0.1:8765"))
    parser.add_argument("--token", default=os.environ.get("DLD_API_TOKEN", ""))
    parser.add_argument("--register-file", default="",
                        help="从 JSON 文件登记账号，格式 {qq: {cookie: ...}} 或 {qq: cookie串}")
    parser.add_argument("--run", default="", help="执行任务名（如 标准目录 / 代玩）")
    parser.add_argument("--qq", default="", help="任务指定 QQ 号")
    parser.add_argument("--async", dest="async_", action="store_true", help="异步提交任务")
    args = parser.parse_args()

    api = DldApiClient(args.base, token=args.token, timeout=120)

    print("== 服务地址：%s ==" % args.base)
    try:
        health = api.health()
        print("health: ok=%s version=%s dld_ready=%s accounts=%s" % (
            health.get("ok"), health.get("version"),
            health.get("dld_ready"), health.get("accounts")))
    except DldApiError as exc:
        print("health 失败：%s" % exc)
        return 1

    try:
        tasks = api.tasks()
        names = [t["name"] for t in tasks.get("tasks", [])]
        print("tasks : 共 %s 个；白名单=%s" % (
            len(names), tasks.get("whitelist") or "（不限制）"))
        print("        前 10 个：%s" % "、".join(names[:10]))
    except DldApiError as exc:
        print("tasks 失败：%s" % exc)

    try:
        accounts = api.accounts()
        print("账号  ：%s" % ("、".join(a["qq"] for a in accounts.get("accounts", [])) or "（无）"))
    except DldApiError as exc:
        print("accounts 失败：%s" % exc)

    if args.register_file:
        with open(args.register_file, "r", encoding="utf-8") as fh:
            data = json.load(fh)
        for qq, val in data.items():
            cookie = val.get("cookie") if isinstance(val, dict) else val
            if not cookie:
                print("登记  ：%s 缺少 cookie，跳过" % qq)
                continue
            try:
                res = api.register(cookie)
                print("登记  ：%s -> ok=%s %s" % (qq, res.get("ok"),
                      (res.get("output") or "").strip().splitlines()[-1:]))
            except DldApiError as exc:
                print("登记  ：%s 失败：%s" % (qq, exc))

    if args.run:
        try:
            if args.async_:
                rec = api.run_task(args.run, qq=args.qq or None, wait=False)
                print("任务  ：已提交 id=%s status=%s" % (rec.get("id"), rec.get("status")))
                if rec.get("id"):
                    final = api.wait_task(rec["id"], interval=3.0, max_wait=1800)
                    print("任务  ：最终状态=%s" % final.get("status"))
                    print((final.get("output") or "")[:2000])
            else:
                rec = api.run_task(args.run, qq=args.qq or None, wait=True)
                print("任务  ：status=%s code=%s" % (rec.get("status"), rec.get("code")))
                print((rec.get("output") or rec.get("error") or "")[:2000])
        except DldApiError as exc:
            print("任务  ：失败：%s" % exc)
            return 1

    print("== 完成 ==")
    return 0


if __name__ == "__main__":
    sys.exit(main())