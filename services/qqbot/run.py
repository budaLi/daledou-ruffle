# -*- coding: utf-8 -*-
"""dld 本地 API 服务入口。

用法：
    python run.py                     # 使用同目录 config.json（不存在则用默认值）
    python run.py --config my.json    # 指定配置文件
    python run.py --check             # 只检查配置与 dld 就绪状态，不启动服务
"""

import argparse
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)

from dldapi import __version__
from dldapi.config import load_config
from dldapi.server import ApiService, serve


def main():
    parser = argparse.ArgumentParser(description="大乐斗本地 API 服务（QQ 机器人代玩）")
    parser.add_argument("--config", default=os.path.join(HERE, "config.json"),
                        help="配置文件路径（默认 services/qqbot/config.json）")
    parser.add_argument("--check", action="store_true",
                        help="仅检查配置与 dld 就绪状态后退出")
    args = parser.parse_args()

    if not os.path.isfile(args.config):
        example = os.path.join(HERE, "config.example.json")
        print("提示：未找到配置文件 %s" % args.config)
        if os.path.isfile(example):
            print("      可复制模板：copy %s config.json" % os.path.basename(example))
        print("      当前使用内置默认值启动。")

    cfg = load_config(args.config)
    svc = ApiService(cfg)

    print("dld-qqbot v%s" % __version__)
    print("  dld 二进制 : %s %s" % (cfg.get("dld_binary"), "[OK]" if svc.runner.binary_ok() else "[缺失]"))
    print("  dld 数据目录: %s" % svc.runner.data_dir)
    print("  任务白名单 : %s" % (svc.whitelist() or "（不限制）"))
    if args.check:
        tasks = svc.runner.tasks()
        print("  解析到任务 : %s 个" % len(tasks))
        return 0 if svc.runner.binary_ok() else 1

    listen = cfg.get("listen") or "127.0.0.1"
    port = int(cfg.get("port") or 8765)
    print("  监听       : http://%s:%s" % (listen, port))
    if cfg.get("token"):
        print("  鉴权       : 已启用 token")
    else:
        print("  鉴权       : 未启用（建议生产环境配置 token）")
    if svc.onebot:
        print("  OneBot     : %s" % (cfg.get("onebot") or {}).get("http_base"))
    else:
        print("  OneBot     : 未启用（仅本地 API）")
    print("按 Ctrl+C 停止")

    try:
        _svc, httpd = serve(cfg, svc)
    except KeyboardInterrupt:
        print("\n已停止")
        return 0
    except OSError as exc:
        print("启动失败（端口被占用？）：%s" % exc)
        return 1
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        print("\n已停止")
    finally:
        httpd.server_close()
    return 0


if __name__ == "__main__":
    sys.exit(main())