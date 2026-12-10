#!/usr/local/bin/python3
# -*- coding: utf-8 -*-
"""跨 Agent 模型用量采集器 —— 统计「我用过的所有模型」，不只是 WorkBuddy。

完全只读本机文件，不联网、不上传，产出 workbench/usage.json：
  days[]    近 30 天每天的模型请求数 / token / 积分（按来源、按模型拆分）
  models[]  全量可读历史里出现过的每一个模型（来源 + 请求数 + 占比）
  sources[] 每个来源的采集状态与口径说明（不可读的来源如实标注）

数据源（都是本机现成的会话记录，不新造数据）：
  WorkBuddy  ~/.workbuddy/projects/**/*.jsonl
             每条会话记录带 providerData.conversationRequestId /
             requestModelName（均衡、极致）/ model（hy4），按 requestId 去重 = 一次模型请求
             ~/.workbuddy/workbuddy.db  session_usage.credit_json
             每个 requestId 对应该次请求真实消耗的积分
             session_model_switch_events  记录会话里切换过的模型
  Codex      ~/.codex/thread_history_1.sqlite  thread_turns
             每个 turn = 一次模型请求，started_at 是真实时间（覆盖到最近几天）
             ~/.codex/state_5.sqlite  threads.tokens_used 真实 token 消耗
             ~/.codex/sessions/**/*.jsonl.zst  turn_context.model / token_usage_record
             给每个 turn 补上模型名与 token（归档只到 12-01，之后的 turn 标「未记录模型」）
  Trae CN    ~/Library/Application Support/Trae CN/.../database.db 为加密库，
             会话明细不可读，不编造模型事件；额度见工作台上方 Agent 卡片。

用法：
  /usr/local/bin/python3 wb-usage.py            # 采集并写 usage.json
  /usr/local/bin/python3 wb-usage.py --days 30 # 指定天数窗口（默认 30，前端可切 7/30）
  /usr/local/bin/python3 wb-usage.py --print   # 同时打印摘要
"""
import argparse
import collections
import datetime as dt
import glob
import json
import os
import sqlite3
import subprocess
import sys
from pathlib import Path

HOME = Path.home()
ROOT = Path(__file__).resolve().parent
OUT = ROOT / "usage.json"
ZSTD = "/opt/homebrew/bin/zstd"

WB_TRANSCRIPTS = glob.glob(str(HOME / ".workbuddy/projects/**/*.jsonl"), recursive=True)
WB_DB = HOME / ".workbuddy/workbuddy.db"
CODEX_TURNS_DB = HOME / ".codex/thread_history_1.sqlite"
CODEX_THREADS_DB = HOME / ".codex/state_5.sqlite"
CODEX_SESSIONS = sorted(glob.glob(str(HOME / ".codex/sessions/**/*.jsonl.zst"), recursive=True))
TRAE_DB = HOME / "Library/Application Support/Trae CN/ModularData/ai-agent/database.db"

S_WORK = "WorkBuddy"
S_CODEX = "Codex"
S_TRAE = "Trae CN"
UNKNOWN_MODEL = "未记录模型"


def to_day(v, unit="auto"):
    """时间戳 → YYYY-MM-DD。自动识别秒 / 毫秒 / ISO 字符串。"""
    if isinstance(v, str):
        return v[:10] if len(v) >= 10 and v[4:5] == "-" else None
    try:
        x = float(v)
    except (TypeError, ValueError):
        return None
    if x > 1e12:          # 毫秒
        x /= 1000.0
    elif x > 1e10:        # 微秒
        x /= 1e6
    try:
        return dt.datetime.fromtimestamp(x).strftime("%Y-%m-%d")
    except (OSError, OverflowError, ValueError):
        return None


def ro_db(path):
    return sqlite3.connect("file:%s?mode=ro" % path, uri=True, timeout=5)


class Agg:
    """按 (日期, 来源, 模型) 聚合请求数 / token / 积分。"""

    def __init__(self):
        self.d = collections.defaultdict(
            lambda: {"requests": 0, "tokens": 0, "credits": 0.0})

    def add(self, day, source, model, requests=1, tokens=0, credits=0.0):
        if not day:
            return
        k = (day, source, model or UNKNOWN_MODEL)
        self.d[k]["requests"] += requests
        self.d[k]["tokens"] += int(tokens or 0)
        self.d[k]["credits"] += float(credits or 0)

    def rows(self):
        return [{"date": k[0], "source": k[1], "model": k[2], **v}
                for k, v in self.d.items()]


def collect_workbuddy(agg, notes):
    """WorkBuddy：按 conversationRequestId 去重统计模型请求，并合并真实积分。"""
    reqs = {}
    transcript_count = 0
    for p in WB_TRANSCRIPTS:
        transcript_count += 1
        try:
            with open(p, encoding="utf-8", errors="replace") as f:
                for line in f:
                    try:
                        o = json.loads(line)
                    except (json.JSONDecodeError, ValueError):
                        continue
                    pd = o.get("providerData")
                    if not isinstance(pd, dict):
                        continue
                    rid = pd.get("conversationRequestId")
                    if not rid:
                        continue
                    day = to_day(o.get("timestamp"))
                    if not day:
                        continue
                    # requestModelName 是档位名（均衡 / 极致），providerData.model 是底层模型（hy4）
                    # 同一个 requestId 会散落在多行里，取信息最全的一行作为这个请求的模型
                    label, base = pd.get("requestModelName"), pd.get("model")
                    if label and base:
                        name, score = "%s (%s)" % (label, base), 3
                    elif label:
                        name, score = str(label), 2
                    elif base:
                        name, score = str(base), 2
                    else:
                        name, score = UNKNOWN_MODEL, 0
                    cur = reqs.get(rid)
                    if cur is None:
                        reqs[rid] = {"date": day, "model": name, "score": score}
                    elif score > cur["score"]:
                        cur["model"], cur["score"] = name, score
        except OSError:
            continue

    # 真实积分：session_usage.credit_json 的 key 就是 conversationRequestId
    credits = {}
    switched = []
    try:
        con = ro_db(WB_DB)
        for (cj,) in con.execute("SELECT credit_json FROM session_usage"):
            try:
                credits.update({k: float(v) for k, v in json.loads(cj or "{}").items()})
            except (json.JSONDecodeError, TypeError, ValueError):
                pass
        for (fm, tm) in con.execute(
                "SELECT from_model_name, to_model_name FROM session_model_switch_events"):
            for m in (fm, tm):
                if m and m not in switched:
                    switched.append(m)
        con.close()
    except Exception as e:
        notes.append("WorkBuddy 会话库读取受限：%s" % type(e).__name__)

    for rid, r in reqs.items():
        agg.add(r["date"], S_WORK, r["model"], 1, 0, credits.get(rid, 0.0))

    detail = "会话记录 %d 个、模型请求 %d 次；积分来自 workbuddy.db 的 credit_json（真实消耗）。" % (
        transcript_count, len(reqs))
    if switched:
        detail += " 会话内切换过的模型：%s。" % " / ".join(switched)
    if credits:
        matched = sum(1 for rid in reqs if rid in credits)
        detail += "其中 %d 次请求匹配到积分明细（合计 %.2f 积分）。" % (
            matched, sum(credits.get(rid, 0.0) for rid in reqs))
    return {"requests": len(reqs), "detail": detail, "files": transcript_count}


def collect_codex(agg, notes):
    """Codex：thread_turns 提供真实请求时间，zst 归档补模型名与 token。"""
    turn_model = {}
    turn_tokens = {}
    archive_models = collections.Counter()
    archive_files = 0

    # 1) 归档：turn_context.model / token_usage_record，按 turn_id 关联
    if os.path.exists(ZSTD):
        for f in CODEX_SESSIONS:
            try:
                p = subprocess.run([ZSTD, "-dc", f], capture_output=True, timeout=25)
                text = p.stdout.decode("utf-8", "replace")
            except Exception:
                continue
            archive_files += 1
            for line in text.splitlines():
                try:
                    o = json.loads(line)
                except (json.JSONDecodeError, ValueError):
                    continue
                typ, pl = o.get("type"), o.get("payload")
                if not isinstance(pl, dict):
                    continue
                if typ == "turn_context":
                    tid, m = pl.get("turn_id"), pl.get("model")
                    if tid and m:
                        turn_model[tid] = str(m)
                        archive_models[str(m)] += 1
                elif typ == "token_usage_record":
                    tid = pl.get("turn_id")
                    u = pl.get("usage") or pl.get("turn_token_usage") or {}
                    if isinstance(u, dict) and tid:
                        turn_tokens[tid] = int(u.get("total_tokens")
                                               or (u.get("input_tokens") or 0) +
                                               (u.get("output_tokens") or 0) or 0)
    else:
        notes.append("未找到 zstd，Codex 归档模型名不可用（用量仍按 turn 统计）。")

    # 2) thread_turns：每个 turn = 一次真实模型请求（覆盖到最近几天）
    turns = 0
    try:
        con = ro_db(CODEX_TURNS_DB)
        for (tid, sa) in con.execute("SELECT turn_id, started_at FROM thread_turns"):
            day = to_day(sa)
            if not day:
                continue
            model = turn_model.get(tid)
            if not model:
                model = "Codex · %s" % UNKNOWN_MODEL
                label = model
            else:
                label = model
            agg.add(day, S_CODEX, label, 1, turn_tokens.get(tid, 0), 0.0)
            turns += 1
        con.close()
    except Exception as e:
        notes.append("Codex thread_turns 读取失败：%s" % type(e).__name__)

    # 3) token 只认归档里 token_usage_record 的逐 turn 明细。
    #    threads.tokens_used 是线程累计计数（单条可达数亿），口径不是单次 token，
    #    近 7 天没有归档时 token 就如实显示 0，不拿它凑数。
    detail = ("thread_turns 真实请求 %d 次；归档 %d 个会话补出模型名 %s。"
              % (turns, archive_files,
                 ", ".join("%s×%d" % (m, n) for m, n in archive_models.most_common(6)) or "无"))
    detail += " 归档止于会话最后日期，之后未落归档的 turn 归入「Codex · 未记录模型」，不猜测模型名；"
    detail += "token 仅取归档里逐 turn 的 token_usage_record，近期无归档的天 token 为 0。"
    try:
        for l in open(HOME / ".codex/config.toml", encoding="utf-8", errors="replace"):
            if l.strip().startswith("model ="):
                detail += " 当前默认配置为 %s（配置项，未计入使用统计）。" % l.split("=", 1)[1].strip().strip('"')
                break
    except OSError:
        pass
    return {"requests": turns, "detail": detail, "files": archive_files}


def collect_trae(agg, notes):
    """Trae CN：会话明细加密，如实标注，不编造模型事件。"""
    exists = TRAE_DB.exists()
    detail = ("会话明细存于加密数据库（database.db，SQLCipher），本机无法按模型统计，"
              "因此不计入模型分布；套餐消耗额度请看仪表盘上方 Trae CN 卡片。")
    if not exists:
        detail = "未发现 Trae CN 会话数据库。" + detail
    return {"requests": 0, "detail": detail, "files": 1 if exists else 0}


def build(days=30):
    agg = Agg()
    notes = []
    wb = collect_workbuddy(agg, notes)
    cx = collect_codex(agg, notes)
    tr = collect_trae(agg, notes)

    rows = agg.rows()
    today = dt.date.today()
    window = [(today - dt.timedelta(days=i)).isoformat() for i in range(days - 1, -1, -1)]
    wset = set(window)

    # 每日序列（窗口内）
    day_map = collections.defaultdict(
        lambda: {"date": "", "requests": 0, "tokens": 0, "credits": 0.0,
                 "by_source": collections.defaultdict(int),
                 "by_model": collections.defaultdict(int)})
    for d in window:
        day_map[d]["date"] = d
    for r in rows:
        if r["date"] not in wset:
            continue
        x = day_map[r["date"]]
        x["requests"] += r["requests"]
        x["tokens"] += r["tokens"]
        x["credits"] += r["credits"]
        x["by_source"][r["source"]] += r["requests"]
        x["by_model"][r["model"]] += r["requests"]
    daily = []
    for d in window:
        x = day_map[d]
        daily.append({"date": d, "requests": x["requests"], "tokens": x["tokens"],
                      "credits": round(x["credits"], 2),
                      "by_source": dict(x["by_source"]), "by_model": dict(x["by_model"])})

    # 模型分布：全量可读历史（不只是窗口内），符合「统计所有模型」
    models = collections.defaultdict(
        lambda: {"requests": 0, "tokens": 0, "credits": 0.0, "sources": set(), "first": None, "last": None})
    for r in rows:
        m = models[r["model"]]
        m["requests"] += r["requests"]
        m["tokens"] += r["tokens"]
        m["credits"] += r["credits"]
        m["sources"].add(r["source"])
        m["first"] = min(m["first"], r["date"]) if m["first"] else r["date"]
        m["last"] = max(m["last"], r["date"]) if m["last"] else r["date"]
    total_req = sum(m["requests"] for m in models.values()) or 1
    model_list = []
    for name, m in sorted(models.items(), key=lambda kv: -kv[1]["requests"]):
        if m["requests"] <= 0:      # 只补过 token、没有请求的占位行不进模型分布
            continue
        model_list.append({
            "name": name, "source": " / ".join(sorted(m["sources"])),
            "requests": m["requests"], "tokens": m["tokens"],
            "credits": round(m["credits"], 2),
            "pct": round(m["requests"] * 100.0 / total_req, 1),
            "first": m["first"], "last": m["last"],
        })

    wrows = [r for r in rows if r["date"] in wset]
    sources = [
        {"id": "workbuddy", "name": S_WORK, "status": "已采集" if wb["requests"] else "无记录",
         "events": wb["requests"], "detail": wb["detail"]},
        {"id": "codex", "name": S_CODEX, "status": "已采集" if cx["requests"] else "无记录",
         "events": cx["requests"], "detail": cx["detail"]},
        {"id": "trae", "name": S_TRAE, "status": "明细不可读", "events": 0, "detail": tr["detail"]},
    ]

    data = {
        "generated_at": dt.datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
        "window_days": days,
        "daily": daily,
        "models": model_list,
        "sources": sources,
        "totals": {
            "requests": sum(r["requests"] for r in wrows),
            "tokens": sum(r["tokens"] for r in wrows),
            "credits": round(sum(r["credits"] for r in wrows), 2),
            "models_all": len(model_list),
            "models_window": len({r["model"] for r in wrows}),
            "sources": len([s for s in sources if s["events"]]),
            "first_day": min((r["date"] for r in rows), default=None),
            "last_day": max((r["date"] for r in rows), default=None),
        },
        "notes": notes + [
            "口径：一次「模型请求」= WorkBuddy 一个 conversationRequestId / Codex 一个 turn；各平台积分口径不同，不跨平台相加。",
            "近 7 天 / 30 天用量为本机会话记录里的真实请求数；没有记录的天就是 0，不补插值。",
            "模型分布统计的是全量可读历史中出现过的所有模型，来源标签标明它属于哪个 Agent。",
        ],
    }
    return data


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--days", type=int, default=30)
    ap.add_argument("--print", action="store_true")
    a = ap.parse_args()
    d = build(a.days)
    OUT.write_text(json.dumps(d, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    if a.print:
        t = d["totals"]
        print("已生成 %s · 窗口 %d 天 · 请求 %d · token %d · 积分 %.2f · 模型 %d 个"
              % (OUT.name, a.days, t["requests"], t["tokens"], t["credits"], t["models_all"]))
        for m in d["models"][:12]:
            print("  %-28s %6d 次  %5.1f%%  [%s]" % (m["name"], m["requests"], m["pct"], m["source"]))
        for s in d["sources"]:
            print("  %-10s %s" % (s["name"], s["detail"][:110]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
