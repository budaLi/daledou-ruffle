# -*- coding: utf-8 -*-
"""配置加载：config.json 覆盖默认值，相对路径按仓库根解析。"""

import json
import os

# 仓库根目录：services/qqbot/dldapi/config.py -> 上三层
_REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))

DEFAULTS = {
    # HTTP 监听（默认仅本机）
    "listen": "127.0.0.1",
    "port": 8765,
    # API 访问令牌；为空表示不校验（仅建议在本机调试时使用）
    "token": "",
    # dld 可执行文件（相对路径按仓库根解析）
    "dld_binary": os.path.join("build", "dld-head", "native", "dld-core", "target", "release", "dld.exe"),
    # dld 数据目录（cookies.json 所在处）；留空自动探测 %LOCALAPPDATA%\gaoyuanqi\dld\data
    "dld_data_dir": "",
    # 单个任务（一次 dld 调用）的最长等待秒数
    "task_timeout_sec": 900,
    # 任务白名单：非空时只允许列表中的任务名；空列表表示放行 dld 已知全部任务
    "task_whitelist": [],
    # OneBot 11 接入（QQ 机器人框架，如 NapCat / go-cqhttp）
    "onebot": {
        "enabled": False,
        # 机器人框架的 HTTP 服务地址（本服务主动调它发消息）
        "http_base": "http://127.0.0.1:3000",
        # 调用框架 API 的 token（框架侧配置）
        "token": "",
        # 只响应这些群的消息；空列表表示不限制
        "allowed_groups": [],
        # 群命令前缀
        "command_prefix": "#",
        # 回群消息的最大长度（超出截断）
        "reply_truncate": 1200,
    },
}


def _merge(base, override):
    """浅合并 dict（仅一层），override 中的键覆盖 base。"""
    out = dict(base)
    if isinstance(override, dict):
        for key, value in override.items():
            out[key] = value
    return out


def load_config(path):
    """读取 JSON 配置并与默认值合并。

    :param path: config.json 路径
    :return: 合并后的配置 dict
    """
    cfg = _deep_copy(DEFAULTS)
    if path and os.path.isfile(path):
        with open(path, "r", encoding="utf-8") as fh:
            user_cfg = json.load(fh)
        cfg = _apply(user_cfg, cfg)
    return _finalize(cfg)


def _deep_copy(obj):
    if isinstance(obj, dict):
        return dict((k, _deep_copy(v)) for k, v in obj.items())
    if isinstance(obj, list):
        return list(obj)
    return obj


def _apply(user, base):
    for key, value in user.items():
        if key == "onebot" and isinstance(value, dict):
            base["onebot"] = _merge(base.get("onebot", {}), value)
        else:
            base[key] = value
    return base


def _finalize(cfg):
    """路径解析与基本校验。"""
    binary = cfg.get("dld_binary") or ""
    if binary and not os.path.isabs(binary):
        cfg["dld_binary"] = os.path.join(_REPO_ROOT, binary)
    data_dir = cfg.get("dld_data_dir") or ""
    if data_dir and not os.path.isabs(data_dir):
        data_dir = os.path.join(_REPO_ROOT, data_dir)
    cfg["dld_data_dir"] = data_dir
    cfg["port"] = int(cfg.get("port") or 8765)
    cfg["task_timeout_sec"] = int(cfg.get("task_timeout_sec") or 900)
    onebot = cfg.setdefault("onebot", {})
    onebot["reply_truncate"] = int(onebot.get("reply_truncate") or 1200)
    return cfg


def repo_root():
    return _REPO_ROOT