#!/usr/bin/env python3
"""汇总本机多 Agent 额度数据，生成 workbench/live.js（供页面内联）。

数据来源全部在本机，不上传：
  1. codex-eink 服务 http://127.0.0.1:8090/json?page=0|1  → Codex / Trae
     服务未运行时回退读它落盘的 latest.json / latest1.json
  2. /tmp/workbuddy-auto-signin.out 最后一行 JSON          → WorkBuddy 签到积分
  3. WAL 文件 mtime                                        → Agent 是否在跑
     （借鉴 codex-eink 的 _detect_wal_activity 思路，简化为最近 180 秒判定）
  4. wb-balance.py（只读余额接口）                        → WorkBuddy 实时余额
     优先用它覆盖日志里的余额；查询失败自动回落日志快照

build.sh 每次同步/打包前调用；单独运行也可：/usr/local/bin/python3 sync-live.py
"""
import json
import time
import urllib.request
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent
HOME = Path.home()
SERVICE = "http://127.0.0.1:8090/json?page="
FALLBACK = HOME / "Code" / "codex-eink"
SIGNIN_LOG = Path("/tmp/workbuddy-auto-signin.out")

CODEX_WAL = [
    HOME / ".codex/logs_2.sqlite-wal",
    HOME / ".codex/state_5.sqlite-wal",
    HOME / ".codex/thread_history_1.sqlite-wal",
]
TRAE_WAL = [
    HOME / "Library/Application Support/Trae CN/ModularData/ai-agent/database.db-wal",
]


def fetch(page):
    with urllib.request.urlopen(SERVICE + str(page), timeout=6) as r:
        return json.loads(r.read().decode("utf-8"))["response"]


def load_source(page, filename):
    """优先实时服务；服务在线但刚重启还没抓到数据时，也要回落盘快照。
    返回 (payload, 来源说明, 服务是否可达)。"""
    online = False
    try:
        payload = fetch(page)
        online = True
        if payload:
            return payload, "实时服务 :8090", True
    except Exception:
        pass
    try:
        data = json.loads((FALLBACK / filename).read_text(encoding="utf-8"))
        if data.get("response"):
            return data["response"], "落盘快照", online
    except Exception:
        pass
    return None, "不可用", online


def wal_status(paths, recent=180):
    now, last = time.time(), 0
    for p in paths:
        try:
            if p.exists():
                last = max(last, p.stat().st_mtime)
        except OSError:
            pass
    if not last:
        return "未知", "", None
    running = (now - last) < recent
    return ("运行中" if running else "空闲"), ("ok" if running else ""), \
        datetime.fromtimestamp(last).strftime("%H:%M")


def hhmm(ts):
    try:
        return datetime.fromtimestamp(ts).strftime("%m/%d %H:%M")
    except Exception:
        return "-"


def countdown(seconds):
    try:
        s = int(seconds)
    except Exception:
        return "-"
    if s <= 0:
        return "即将重置"
    if s < 3600:
        return f"{(s + 59) // 60} 分钟后"
    if s < 86400:
        return f"{(s + 1799) // 3600} 小时后"
    return f"{(s + 86399) // 86400} 天后"


def as_int(x, default=0):
    try:
        return int(round(float(x)))
    except Exception:
        return default


def as_num(x, default=0):
    try:
        return float(x)
    except Exception:
        return default


def row(k, v, badge="", mono=False):
    d = {"k": k, "v": str(v)}
    if badge:
        d["badge"] = badge
    if mono:
        d["mono"] = True
    return d


def query_balance():
    """调用只读余额查询器拿真·实时余额；失败重试一次，仍失败则回落签到日志。"""
    import subprocess
    import sys
    last = "未知"
    for attempt in (1, 2):
        try:
            p = subprocess.run(
                ["/usr/local/bin/python3", str(ROOT / "wb-balance.py")],
                capture_output=True, text=True, timeout=25)
            lines = (p.stdout or "").strip().splitlines()
            o = json.loads(lines[-1]) if lines else {}
            if o.get("ok"):
                return o
            last = o.get("error") or "无输出"
        except Exception as e:
            last = "%s: %s" % (type(e).__name__, str(e)[:100])
        if attempt == 1:
            time.sleep(1)
    # 2) 本机服务端兜底：它是登录会话里的普通进程，能读凭据。
    #    后台/沙箱任务里本地脚本可能被 TCC 拦（Brokered file token policy），
    #    走 8090 仍能拿到同一个只读接口的实时值。
    try:
        with urllib.request.urlopen(
                "http://127.0.0.1:8090/workbuddy?live=1", timeout=35) as r:
            o = json.loads(r.read().decode("utf-8"))
        if o.get("balance_live"):
            return {
                "ok": True,
                "remaining_credits": (o.get("response") or {}).get("remaining_credits"),
                "queried_at": o.get("balance_queried_at"),
            }
        last += " / 服务端: " + str(o.get("balance_error") or "余额非实时")
    except Exception as e:
        last += " / 服务端: %s: %s" % (type(e).__name__, str(e)[:100])

    print("警告：实时余额查询失败，回落签到日志：" + last, file=sys.stderr)
    return None


def build_workbuddy():
    payload, ok = None, False
    try:
        lines = [s for s in SIGNIN_LOG.read_text(encoding="utf-8", errors="replace").splitlines() if s.strip()]
        for s in reversed(lines):
            try:
                o = json.loads(s)
                if isinstance(o, dict) and (o.get("result") or o.get("step")):
                    payload, ok = o, True
                    break
            except json.JSONDecodeError:
                continue
    except OSError:
        pass
    if not ok:
        return {
            "id": "workbuddy", "name": "WorkBuddy", "subtitle": "签到积分 · 每日自动",
            "status": "无数据", "statusTone": "warn", "headline": "-", "headlineUnit": "积分余额",
            "progress": None, "rows": [row("日志", "/tmp/workbuddy-auto-signin.out 不可读", mono=True)],
            "fetched_at": "-", "note": "自动签到脚本尚未产出日志。",
        }
    bal = query_balance()
    if bal:
        remain = as_num(bal.get("remaining_credits"))
        src = "只读接口实时查询"
        stamp = str(bal.get("queried_at", ""))[5:16].replace("-", "/")
    else:
        remain = as_num(payload.get("remaining_credits"), 0)
        src = "签到日志快照"
        stamp = datetime.fromtimestamp(SIGNIN_LOG.stat().st_mtime).strftime("%m/%d %H:%M")
    return {
        "id": "workbuddy", "name": "WorkBuddy", "subtitle": "签到积分 · 每日自动",
        "status": "需关注" if payload.get("needs_attention") else "正常",
        "statusTone": "warn" if payload.get("needs_attention") else "ok",
        "headline": f"{remain:.2f}", "headlineUnit": "积分余额", "progress": None,
        "rows": [
            row("今日签到", "+" + str(as_int(payload.get("today_credit"))), "ok"),
            row("成长中心本次", "+" + str(as_int(payload.get("growth_credits")))),
            row("连续签到", str(as_int(payload.get("streak_days"))) + " 天"),
            row("上次结果", payload.get("result") or "-", "", True),
            row("待手动任务", str(len(payload.get("pending_activities") or [])) + " 项"),
        ],
        "fetched_at": stamp,
        "note": f"余额来自{src}；签到明细来自签到日志（每天 00:05 + 每 4 小时刷新）。",
    }


def build_codex(payload, source):
    if not payload:
        return {
            "id": "codex", "name": "Codex", "subtitle": "ChatGPT 额度 · 5h / 每周窗口",
            "status": "无数据", "statusTone": "warn", "headline": "-", "headlineUnit": "用量",
            "progress": None, "rows": [row("数据源", source, mono=True)],
            "fetched_at": "-", "note": "codex-eink 服务未运行且无落盘快照。",
        }
    rate = payload.get("rate_limit") or {}
    p = rate.get("primary_window") or {}
    s = rate.get("secondary_window") or {}
    used5 = as_int(p.get("used_percent"))
    used_w = as_int(s.get("used_percent"))
    credits = payload.get("credits") or {}
    st, tone, t = wal_status(CODEX_WAL)
    return {
        "id": "codex", "name": "Codex", "subtitle": "ChatGPT 额度 · 5h / 每周窗口",
        "status": st, "statusTone": tone,
        "headline": str(used5) + "%", "headlineUnit": "5 小时窗口已用",
        "progress": {"pct": used5, "label": "5h 用量", "tone": "warn" if used5 >= 90 else ""},
        "rows": [
            row("套餐", (payload.get("plan_type") or "-").upper()),
            row("每周窗口", str(used_w) + "%", "warn" if used_w >= 90 else ""),
            row("5h 重置", countdown(p.get("reset_after_seconds")) + " · " + hhmm(p.get("reset_at"))),
            row("Credits 余额", str(credits.get("balance", "-"))),
            row("Agent 活动", (t or "无记录") + " · WAL 检测"),
        ],
        "fetched_at": datetime.now().strftime("%m/%d %H:%M"),
        "note": "chatgpt.com/backend-api/wham/usage，经 codex-eink :8090；" + source + "。",
    }


def build_trae(payload, source):
    if not payload:
        return {
            "id": "trae", "name": "Trae CN", "subtitle": "积分余额 · 套餐用量",
            "status": "无数据", "statusTone": "warn", "headline": "-", "headlineUnit": "剩余积分",
            "progress": None, "rows": [row("数据源", source, mono=True)],
            "fetched_at": "-", "note": "codex-eink 服务未运行且无落盘快照。",
        }
    summary = payload.get("usage_summary") or {}
    used = as_num(summary.get("consumed_amount"))
    total = as_num(summary.get("total_amount"), 1)
    balance = as_num(payload.get("total_balance"))
    ratio = as_num(summary.get("consumption_ratio")) * 100
    packs = payload.get("user_entitlement_pack_list") or []
    doubao = (payload.get("doubao_subscription") or {}).get("link_status")
    st, tone, t = wal_status(TRAE_WAL)
    return {
        "id": "trae", "name": "Trae CN", "subtitle": "积分余额 · 套餐用量",
        "status": st, "statusTone": tone,
        "headline": f"{balance:g}", "headlineUnit": "剩余积分",
        "progress": {"pct": as_int(ratio), "label": "套餐已用", "tone": "warn" if ratio >= 90 else ""},
        "rows": [
            row("套餐总额", f"{total:g}"),
            row("已用", f"{used:g} · {ratio:.1f}%"),
            row("权益包", str(len(packs)) + " 个"),
            row("豆包联动", "已绑定" if doubao else "未绑定"),
            row("Agent 活动", (t or "无记录") + " · WAL 检测"),
        ],
        "fetched_at": datetime.now().strftime("%m/%d %H:%M"),
        "note": "api.trae.cn/.../ide_user_ent_usage，经 codex-eink :8090；" + source + "。",
    }


def load_usage():
    """读取跨 Agent 模型用量统计；没有/太旧就现场跑一次 wb-usage.py。"""
    import subprocess
    import sys
    out = ROOT / "usage.json"
    script = ROOT / "wb-usage.py"
    try:
        stale = (not out.exists() or
                 time.time() - out.stat().st_mtime > 300)
        if stale and script.exists():
            subprocess.run(["/usr/local/bin/python3", str(script)],
                           capture_output=True, text=True, timeout=90)
        return json.loads(out.read_text(encoding="utf-8"))
    except Exception as e:
        print("警告：模型用量采集失败：" + str(e)[:120], file=sys.stderr)
        return None


def main():
    codex_payload, codex_src, svc_ok = load_source(0, "latest.json")
    trae_payload, trae_src, _ = load_source(1, "latest1.json")
    agents = [
        build_workbuddy(),
        build_codex(codex_payload, codex_src),
        build_trae(trae_payload, trae_src),
    ]
    usage = load_usage()
    live = {
        "synced_at": datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
        "service_online": svc_ok,
        "source": "codex-eink :8090 + 只读余额接口 + 签到日志 + WAL 活跃检测",
        "agents": agents,
        "usage": usage,
    }
    out = ROOT / "live.js"
    out.write_text("window.WB_LIVE = " + json.dumps(live, ensure_ascii=False, indent=2) + ";\n",
                   encoding="utf-8")
    print(f"已生成 {out.name} · 服务在线={svc_ok} · agent 数={len(agents)} · "
          f"同步于 {live['synced_at']}")
    for a in agents:
        print(f"  {a['name']:<10} {a['headline']:>8} {a['headlineUnit']}  [{a['status']}]")
    if usage:
        t = usage.get("totals") or {}
        print(f"  模型用量 · 窗口请求 {t.get('requests', 0)} · 积分 {t.get('credits', 0)} · "
              f"历史模型 {t.get('models_all', 0)} 个 · 采集于 {usage.get('generated_at')}")
    else:
        print("  模型用量 · 采集失败，页面将显示「暂无数据」")


if __name__ == "__main__":
    main()
