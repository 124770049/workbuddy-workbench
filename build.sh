#!/bin/bash
# 同步源文件到 dist/，可选重新打包 Pake 桌面应用并安装到 ~/Applications。
#
#   ./build.sh                 只同步 dist（改完 config.js 后先跑，浏览器打开 index.html 可实时预览）
#   ./build.sh --app           同步 + 重新打包 Workbench.app + 安装到 ~/Applications
#   ./build.sh --app --open    同上，装完直接打开
#
# 说明：.app 里的页面是编译进二进制的，改了 config.js 不重新打包不会生效。
set -e
ROOT="$(cd "$(dirname "$0")" && pwd)"
APP="$HOME/Applications/Workbench.app"
mkdir -p "$ROOT/dist"

# 1) 刷新本机实时数据。服务没开也不阻断：sync-live.py 会回退到落盘快照或上次的 live.js
if [ -f "$ROOT/sync-live.py" ]; then
  /usr/local/bin/python3 "$ROOT/sync-live.py" || echo "警告：实时数据刷新失败，沿用上次的 live.js"
fi

# 2) 生成自包含 dist/index.html：把 live.js 与 config.js 一起内联。
#    Pake 打包只需嵌入一个 HTML，规避多文件相对路径解析不到的问题。
/usr/local/bin/python3 - "$ROOT" <<'PY'
import sys, pathlib
root = pathlib.Path(sys.argv[1])
html = (root / 'index.html').read_text(encoding='utf-8')
cfg = (root / 'config.js').read_text(encoding='utf-8')
live_path = root / 'live.js'
live = live_path.read_text(encoding='utf-8') if live_path.exists() else 'window.WB_LIVE = {agents:[]};\n'
needle = '<script src="live.js"></script>\n<script src="config.js"></script>'
if needle not in html:
    raise SystemExit('index.html 中找不到 live.js / config.js 引用，请检查')
replacement = '<script>\n' + live + '\n</script>\n<script>\n' + cfg + '\n</script>'
(root / 'dist' / 'index.html').write_text(html.replace(needle, replacement), encoding='utf-8')
# 同时保留独立副本，方便查看/比对
(root / 'dist' / 'config.js').write_text(cfg, encoding='utf-8')
(root / 'dist' / 'live.js').write_text(live, encoding='utf-8')
PY
echo "已生成自包含 dist/index.html（live.js + config.js 已内联）"

if [ "$1" != "--app" ]; then
  echo "浏览器打开 $ROOT/index.html 可实时预览；确认无误后跑 ./build.sh --app 重新打包。"
  exit 0
fi

# 3) 确保有专属图标
ICON="$ROOT/workbench.icns"
if [ ! -f "$ICON" ]; then
  PYICON="/Users/jue/.pyenv/versions/3.13.3/bin/python3"
  [ -x "$PYICON" ] || PYICON="/usr/local/bin/python3"
  "$PYICON" "$ROOT/make-icon.py"
fi

cd "$ROOT"
export PATH="$HOME/.cargo/bin:$PATH"
if command -v pake >/dev/null 2>&1; then
  PAKE="pake"
else
  PAKE="npx --yes pake-cli"
fi

# Pake 3.22.0 的模板 frontendDist 是相对路径 "../dist"，在它把配置放到
# src-tauri/.pake/ 后解析不到本地资源，会打出一个只显示默认 logo 的空壳。
# 这里在打包期间临时改成绝对路径，结束后立刻还原，不影响 pake-cli 打其他包。
CONF="$(npm root -g)/pake-cli/src-tauri/tauri.conf.json"
if [ -f "$CONF" ]; then
  cp "$CONF" "$CONF.wb-backup"
  cleanup() { cp "$CONF.wb-backup" "$CONF" 2>/dev/null; rm -f "$CONF.wb-backup"; }
  trap cleanup EXIT
  /usr/local/bin/python3 -c "
import json,sys
f='$CONF'; c=json.load(open(f))
c['build']['frontendDist']='$ROOT/dist'
json.dump(c,open(f,'w'),indent=2,ensure_ascii=False)
"
  echo "已临时设置 frontendDist -> $ROOT/dist"
fi

echo "开始打包（增量约 1.5 分钟）..."
$PAKE ./dist --name Workbench --icon "$ICON" --width 1280 --height 860 --targets app --json

# 4) 安装到 ~/Applications，启动台 / Spotlight / 访达都能看到。
#    旧版本挪回项目目录留一份备份，不做递归删除。
mkdir -p "$HOME/Applications"
if [ -d "$APP" ]; then
  osascript -e 'tell application "Workbench" to quit' >/dev/null 2>&1 || true
  BACK="$ROOT/Workbench.installed-prev-$(date +%Y%m%d-%H%M%S)"
  mv "$APP" "$BACK" 2>/dev/null && echo "旧版本已备份到 $(basename "$BACK")"
fi
cp -R "$ROOT/Workbench.app" "$APP"
echo "已安装到 $APP"

if [ "$2" = "--open" ]; then
  open "$APP"
  echo "已打开工作台"
fi
echo "完成。若打包前 app 正在运行，请退出后重新打开以看到新版。"
