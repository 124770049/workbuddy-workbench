#!/usr/bin/env python3
"""只读查询 WorkBuddy 实时积分余额，输出一行 JSON。

复用 88lin/workbuddy-auto-signin 的鉴权链路（find_auth_file / load_session /
resolve_session / build_headers / session_endpoint），但只调用只读接口
POST /billing/meter/get-user-resource-summary。绝不调用 auto / claim / growth，
不会签到、不会领奖、不会写任何服务端状态。调用方：
  - codex-eink 的 /workbuddy?live=1 端点
  - workbench/sync-live.py（生成打包快照）

用法：/usr/local/bin/python3 wb-balance.py
成功：{"ok":true,"remaining_credits":462.98,...}
失败：{"ok":false,"error":"..."}（调用方应回落签到日志）
"""
import importlib.util
import json
import os
import ssl
import urllib.request
from datetime import datetime

SIGNIN_DIR = os.path.expanduser(
    "~/Library/Application Support/workbuddy-auto-signin")
SIGNIN = os.path.join(SIGNIN_DIR, "signin.py")
CA = os.path.join(SIGNIN_DIR, "ca-bundle.pem")
TIMEOUT = 15


def find_key(obj, key):
    """在嵌套 dict/list 里找第一个非 None 的 key（兼容 TotalCredits 在 data 下）。"""
    if isinstance(obj, dict):
        if obj.get(key) is not None:
            return obj[key]
        for v in obj.values():
            x = find_key(v, key)
            if x is not None:
                return x
    elif isinstance(obj, list):
        for v in obj:
            x = find_key(v, key)
            if x is not None:
                return x
    return None


def main():
    # launchd / 工具环境可能带代理，而该接口需直连；证书走本机钥匙串导出的 bundle。
    for k in ("HTTP_PROXY", "HTTPS_PROXY", "http_proxy", "https_proxy",
              "ALL_PROXY", "all_proxy"):
        os.environ.pop(k, None)
    if os.path.exists(CA):
        os.environ["SSL_CERT_FILE"] = CA

    spec = importlib.util.spec_from_file_location("wb_signin_balance", SIGNIN)
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)

    auth_file = m.find_auth_file()
    if isinstance(auth_file, tuple):       # 返回 (命中路径, 候选列表)
        auth_file = auth_file[0]
    session = m.resolve_session(m.load_session(auth_file))
    headers = m.build_headers(session)
    endpoint = m.session_endpoint(session)

    url = endpoint + "/billing/meter/get-user-resource-summary"
    req = urllib.request.Request(
        url, data=b"{}", headers=headers, method="POST")
    with urllib.request.urlopen(
            req, timeout=TIMEOUT, context=ssl.create_default_context()) as r:
        body = json.loads(r.read().decode("utf-8"))

    raw = find_key(body, "TotalCredits")
    if raw is None:
        raise RuntimeError("响应中无 TotalCredits：%s" % json.dumps(body, ensure_ascii=False)[:160])
    val = float(raw)
    val = int(round(val)) if abs(val - round(val)) < 1e-6 else round(val, 2)

    print(json.dumps({
        "ok": True,
        "remaining_credits": val,
        "subscription": find_key(body, "SubscriptionPackageName") or "",
        "is_paid": bool(find_key(body, "IsPaidUser")),
        "package_count": len(find_key(body, "Packages") or []),
        "queried_at": datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
    }, ensure_ascii=False))


if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        print(json.dumps({
            "ok": False,
            "error": "%s: %s" % (type(e).__name__, str(e)[:180]),
        }, ensure_ascii=False))
