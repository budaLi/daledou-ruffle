# -*- coding: utf-8 -*-
"""群消息命令解析：把 "#任务名 [qq]" 文本映射为动作。

支持的动作：
- help     #帮助 / #help
- tasks    #任务 / #tasks
- accounts #账号 / #accounts
- run      #<dld任务名> [qq号]   例如 "#代玩"、"#竞技场 1364826576"
"""

# 动作别名 -> 动作
ALIASES = {
    "帮助": "help",
    "help": "help",
    "任务": "tasks",
    "tasks": "tasks",
    "账号": "accounts",
    "accounts": "accounts",
    "账户": "accounts",
}


def parse(text, prefix="#"):
    """解析群消息文本。

    :return: (action, payload) 或 None（不是命令）
        help/tasks/accounts -> (action, {})
        run -> ("run", {"task": 任务名, "qq": qq号或None})
    """
    text = (text or "").strip()
    if not text or not text.startswith(prefix):
        return None
    body = text[len(prefix):].strip()
    if not body:
        return None
    parts = body.split()
    head = parts[0]
    action = ALIASES.get(head)
    if action:
        return (action, {})
    # 其余一律当作任务名（dld 任务名不含空格，即 parts[0]）；
    # 可选跟随一个纯数字 QQ 号（>=5 位），多余参数忽略
    task = head
    qq = None
    args = parts[1:]
    if args and args[-1].isdigit() and len(args[-1]) >= 5:
        qq = args[-1]
    return ("run", {"task": task, "qq": qq})


def build_help(prefix, whitelist, known_task_count):
    """生成 #帮助 回复文本。"""
    lines = [
        "大乐斗代玩助手",
        "",
        "命令（前缀 %s）：" % prefix,
        "%s代玩 [qq]        执行全部任务" % prefix,
        "%s<任务名> [qq]    执行指定任务，如 %s竞技场" % (prefix, prefix),
        "%s任务             查看可用任务" % prefix,
        "%s账号             查看已登记账号" % prefix,
        "%s帮助             显示本帮助" % prefix,
        "",
    ]
    if whitelist:
        lines.append("当前白名单任务：%s" % "、".join(whitelist))
    else:
        lines.append("任务未设白名单限制（共 %s 个），用 %s任务 查看" % (known_task_count, prefix))
    return "\n".join(lines)


def build_task_list(prefix, tasks, whitelist):
    """生成 #任务 回复文本（最多列 40 个，避免刷屏）。

    :param tasks: 全部命令（含管理命令）或已过滤的任务清单
    :param whitelist: 非空白名单时按白名单顺序列出（配置里写错的命令也会显示）
    """
    if whitelist:
        by_name = {t["name"]: (t.get("desc") or "") for t in tasks}
        shown = [{"name": n, "desc": by_name.get(n, "")} for n in whitelist]
        note = "（白名单内）"
    else:
        shown = tasks
        note = ""
    if not shown:
        return "暂无可用任务清单（dld 未就绪或任务为空）"
    lines = ["可用任务%s：" % note]
    limit = 40
    for t in shown[:limit]:
        lines.append("%s%s  %s" % (prefix, t["name"], t.get("desc") or ""))
    if len(shown) > limit:
        lines.append("…… 共 %s 个，余下省略" % len(shown))
    lines.append("用法：%s<任务名> [qq号]" % prefix)
    return "\n".join(lines)