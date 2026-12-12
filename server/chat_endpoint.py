#!/usr/bin/env python3
"""WorkBuddy 8090 /chat 端点（OpenAI 兼容接口，SSE 流式）

安装（不改动正在运行的服务，先停服务再应用）：
  1. 把本文件复制到 codex_eink.py 同目录：
       cp chat_endpoint.py ~/Code/codex-eink/chat_endpoint.py
  2. 应用补丁：
       cd ~/Code/codex-eink && patch -p1 < codex_eink_chat.patch
  3. 参照 chat.example.json 配置 ~/.workbuddy/chat.json，并限制文件权限为 600。
     access_token 使用独立随机值（例如 openssl rand -hex 32）。
  4. 重启 8090 服务，在 Workbench.app 里按需选择「在线模型」。

配置 ~/.workbuddy/chat.json：
  {
    "base_url": "https://api.deepseek.com/v1",   // 任意 OpenAI 兼容地址
    "model": "deepseek-chat",
    "api_key": "sk-...",
    "access_token": "独立的本机随机访问密钥",
    "temperature": 0.3,
    "timeout": 60
  }

返回约定（与 index.html 的 wsReadSSE 一致）：
  event: tool      {"name","status","rows"}
  event: delta     {"text"}
  event: proposal  {"title","items":[{title,owner,priority,due,at,tag}]}
  event: doc       {"title","tag","body"}
  event: error     {"message"}
  event: done      {}
"""

import json
import re
import secrets
import urllib.error
import urllib.request
from pathlib import Path

CONFIG_PATH = Path.home() / ".workbuddy" / "chat.json"
LOCAL_IPS = ("127.0.0.1", "::1", "::ffff:127.0.0.1")
MAX_BODY = 256 * 1024
MAX_TASKS = 40


def load_config():
    """读取本机配置；缺失或未填 Key 时返回 None。"""
    try:
        cfg = json.loads(CONFIG_PATH.read_text(encoding="utf-8"))
    except Exception:
        return None
    if not isinstance(cfg, dict) or not all(isinstance(cfg.get(key), str) and cfg[key]
                                            for key in ("base_url", "model", "api_key", "access_token")):
        return None
    if not re.fullmatch(r"[A-Za-z0-9_-]{32,128}", cfg["access_token"]):
        return None
    cfg.setdefault("temperature", 0.3)
    cfg.setdefault("timeout", 60)
    return cfg


def _send_json(handler, code, obj):
    body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
    handler.send_response(code)
    handler.send_header("Content-Type", "application/json; charset=utf-8")
    handler.send_header("Content-Length", str(len(body)))
    handler.send_header("Cache-Control", "no-store")
    handler.end_headers()
    handler.wfile.write(body)


def _start_sse(handler):
    handler.send_response(200)
    handler.send_header("Content-Type", "text/event-stream; charset=utf-8")
    handler.send_header("Cache-Control", "no-cache")
    handler.send_header("Connection", "close")
    handler.send_header("X-Accel-Buffering", "no")
    handler.end_headers()
    handler.close_connection = True


def _sse(handler, event, data):
    msg = "event: %s\ndata: %s\n\n" % (event, json.dumps(data, ensure_ascii=False))
    handler.wfile.write(msg.encode("utf-8"))
    handler.wfile.flush()


def _system_prompt(mode, context):
    context = context if isinstance(context, dict) else {}
    date = (context or {}).get("date") or ""
    tasks = (context or {}).get("tasks") or []
    lines = ["你是 WorkBuddy 的办公自动化助手，服务一个中文个人工作台。",
             "当前日期：%s。" % (date or "未知")]
    if isinstance(tasks, list) and tasks:
        lines.append("以下是看板里的任务（用于回答与排优先级，不要编造不存在的任务）：")
        for t in tasks[:MAX_TASKS]:
            if not isinstance(t, dict):
                continue
            lines.append("- %s（负责人 %s，%s，状态 %s，截止 %s）" % (
                t.get("title", ""), t.get("owner", "未定"), t.get("priority", "P2"),
                t.get("status", "todo"), t.get("due") or "未设"))
            if t.get("doneAt"):
                lines[-1] += " · 完成日期 %s" % t["doneAt"]
    if mode == "extract":
        lines.append("任务：从用户提供的文本里提取待办。只输出 JSON，不要任何解释或代码围栏，格式："
                     '{"items":[{"title":"...","owner":"我或Agent","priority":"P0-P3",'
                     '"due":"YYYY-MM-DD 或空","at":"HH:MM 或空","tag":"一个短标签"}]}')
    elif mode == "weekly":
        lines.append("任务：生成一份中文周报草稿，包含「本周完成 / 进行中 / 风险 / 下周计划」四段，"
                     "只输出正文，不要代码围栏。")
    elif mode == "doc":
        lines.append("任务：生成一份可直接使用的文档正文，结构清晰，只输出正文，不要代码围栏。")
    else:
        lines.append("回答要简洁、可执行；能落到任务上的建议，用短句列出。")
    return "\n".join(lines)


def _normalize_messages(messages):
    out = []
    for m in (messages if isinstance(messages, list) else [])[-16:]:
        if not isinstance(m, dict):
            continue
        role = m.get("role")
        content = m.get("content")
        if role not in ("user", "assistant") or not isinstance(content, str) or not content.strip():
            continue
        out.append({"role": role, "content": content})
    return out


def _upstream(cfg, messages, stream):
    url = cfg["base_url"].rstrip("/") + "/chat/completions"
    payload = {
        "model": cfg["model"],
        "messages": messages,
        "temperature": cfg.get("temperature", 0.3),
        "stream": bool(stream),
    }
    req = urllib.request.Request(
        url,
        data=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
        headers={
            "Content-Type": "application/json",
            "Authorization": "Bearer " + cfg["api_key"],
        },
        method="POST",
    )
    return urllib.request.urlopen(req, timeout=cfg.get("timeout", 60))


def _strip_fence(text):
    t = (text or "").strip()
    if t.startswith("```"):
        t = re.sub(r"^```[a-zA-Z]*\s*", "", t)
        t = re.sub(r"\s*```$", "", t)
    return t.strip()


def _parse_items(text):
    t = _strip_fence(text)
    i, j = t.find("{"), t.rfind("}")
    if i < 0 or j <= i:
        return []
    try:
        obj = json.loads(t[i:j + 1])
    except Exception:
        return []
    items = []
    for it in (obj.get("items") or [])[:6]:
        title = str(it.get("title") or "").strip()
        if not title:
            continue
        priority = str(it.get("priority") or "P2").upper()
        if priority not in ("P0", "P1", "P2", "P3"):
            priority = "P2"
        due = str(it.get("due") or "").strip()
        if not re.match(r"^\d{4}-\d{2}-\d{2}$", due):
            due = ""
        at = str(it.get("at") or "").strip()
        if not re.match(r"^\d{1,2}:\d{2}$", at):
            at = ""
        items.append({
            "title": title[:80],
            "owner": "Agent" if str(it.get("owner") or "").lower() in ("agent", "ai") else "我",
            "priority": priority,
            "due": due,
            "at": at,
            "tag": str(it.get("tag") or "").strip()[:12],
        })
    return items


def _stream_reply(handler, resp):
    """把上游 SSE 增量转成工作台的 delta 事件。"""
    finished = False
    for raw in resp:
        line = raw.decode("utf-8", "replace").strip()
        if not line.startswith("data:"):
            continue
        data = line[5:].strip()
        if data == "[DONE]":
            return
        try:
            chunk = json.loads(data)
        except Exception:
            continue
        choices = chunk.get("choices") or []
        if not choices:
            continue
        if choices[0].get("finish_reason"):
            finished = True
        delta = choices[0].get("delta") or {}
        content = delta.get("content")
        if isinstance(content, list):
            content = "".join(str(p.get("text") or "") for p in content if isinstance(p, dict))
        if content:
            _sse(handler, "delta", {"text": content})
    if not finished:
        raise EOFError("upstream response interrupted")


def handle_chat(handler):
    """POST /chat 入口，由 codex_eink.py 的 Handler.do_POST 调用。"""
    if handler.client_address[0] not in LOCAL_IPS or handler.headers.get("Origin") is not None:
        _send_json(handler, 403, {"ok": False, "error": "local only"})
        return

    cfg = load_config()
    if not cfg:
        _send_json(handler, 503, {"ok": False, "error": "模型代理尚未配置"})
        return
    authorization = handler.headers.get("Authorization", "").encode("utf-8")
    if not secrets.compare_digest(authorization, ("Bearer " + cfg["access_token"]).encode("ascii")):
        _send_json(handler, 401, {"ok": False, "error": "unauthorized"})
        return

    try:
        length = int(handler.headers.get("Content-Length") or 0)
    except ValueError:
        length = 0
    if length <= 0 or length > MAX_BODY:
        _send_json(handler, 400, {"ok": False, "error": "bad body"})
        return

    try:
        body = json.loads(handler.rfile.read(length).decode("utf-8"))
    except Exception:
        _send_json(handler, 400, {"ok": False, "error": "invalid json"})
        return

    if not isinstance(body, dict):
        _send_json(handler, 400, {"ok": False, "error": "invalid body"})
        return

    mode = body.get("mode") or "auto"
    if mode not in ("auto", "ask", "extract", "doc", "weekly"):
        mode = "auto"
    conversation = _normalize_messages(body.get("messages"))
    if not conversation or conversation[-1]["role"] != "user":
        _send_json(handler, 400, {"ok": False, "error": "missing user message"})
        return
    messages = [{"role": "system", "content": _system_prompt(mode, body.get("context"))}, *conversation]

    structured = mode in ("extract", "doc", "weekly")
    try:
        resp = _upstream(cfg, messages, stream=not structured)
    except urllib.error.HTTPError as e:
        _send_json(handler, 502, {"ok": False, "error": "上游 HTTP %s" % e.code})
        e.close()
        return
    except (OSError, ValueError):
        _send_json(handler, 502, {"ok": False, "error": "上游连接失败"})
        return

    try:
        _start_sse(handler)
        _sse(handler, "tool", {
            "name": "调用模型",
            "status": "ok",
            "rows": [["模式", mode], ["模型", cfg["model"]]],
        })
        if structured:
            raw = json.loads(resp.read().decode("utf-8", "replace"))
            content = ((raw.get("choices") or [{}])[0].get("message") or {}).get("content") or ""
            content = _strip_fence(content)
            if mode == "extract":
                items = _parse_items(content)
                if items:
                    _sse(handler, "proposal", {"title": "识别出的待办（确认后入板）", "items": items})
                    _sse(handler, "delta", {"text": "已从文本中识别 %d 条待办，确认后点「加入」进入看板。" % len(items)})
                else:
                    _sse(handler, "delta", {"text": content[:4000]})
            else:
                title = "《本周周报（草稿）》" if mode == "weekly" else "《生成文档》"
                tag = "模型生成"
                _sse(handler, "doc", {"title": title, "tag": tag, "body": content})
                _sse(handler, "delta", {"text": "已生成内容，可直接复制或在对话里继续修改。"})
        else:
            _stream_reply(handler, resp)
        _sse(handler, "done", {})
    except (BrokenPipeError, ConnectionResetError):
        pass
    except Exception:
        try:
            _sse(handler, "error", {"message": "模型响应中断。"})
        except OSError:
            pass
    finally:
        resp.close()
