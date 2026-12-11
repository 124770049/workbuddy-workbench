#!/bin/bash
# 同步源文件到 dist/，可选重新打包 macOS 桌面应用并安装到 ~/Applications。
#
#   ./build.sh                 只同步 dist（改完 config.js 后先跑，浏览器打开 index.html 可实时预览）
#   ./build.sh --app           同步 + 重新打包 Workbench.app + 安装到 ~/Applications
#   ./build.sh --app --open    同上，装完直接打开
#   ./build.sh --app --no-install   仅打包项目目录中的 Workbench.app
#
# 说明：.app 使用打包时的网页资源，前端更新需要重新打包。
set -e
ROOT="$(cd "$(dirname "$0")" && pwd)"
APP="$HOME/Applications/Workbench.app"
mkdir -p "$ROOT/dist"

# 1) 刷新本机实时数据。服务没开也不阻断：sync-live.py 会回退到落盘快照或上次的 live.js
if [ "${WORKBENCH_USE_EXISTING_SNAPSHOT:-0}" != "1" ] && [ -f "$ROOT/sync-live.py" ]; then
  /usr/local/bin/python3 "$ROOT/sync-live.py" || echo "警告：实时数据刷新失败，沿用上次的 live.js"
fi

# 2) 生成自包含 dist/index.html，供桌面壳直接加载。
/usr/local/bin/python3 - "$ROOT" <<'PY'
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1])
html = (root / 'index.html').read_text(encoding='utf-8')
for name in ('live.js', 'config.js', 'account-vault.js'):
    path = root / name
    if name == 'live.js' and not path.exists():
        script = 'window.WB_LIVE = {agents:[]};\n'
    else:
        script = path.read_text(encoding='utf-8')
    needle = f'<script src="{name}"></script>'
    if html.count(needle) != 1:
        raise SystemExit(f'index.html 中找不到唯一的 {name} 引用')
    # 不让数据快照中的文本结束脚本元素或进入 HTML 注释模式。
    inline = re.sub(r'(?i)<(?=/?script\b|!--)', lambda _: r'\x3c', script)
    html = html.replace(needle, '<script>\n' + inline + '\n</script>')
    (root / 'dist' / name).write_text(script, encoding='utf-8')
(root / 'dist' / 'index.html').write_text(html, encoding='utf-8')
PY
echo "已生成自包含 dist/index.html"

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

# 将网页和本机账号功能放进同一个 macOS 应用。
echo "正在打包 Workbench.app..."
BUILD_DIR=$(mktemp -d "$ROOT/dist/.workbench-build.XXXXXX")
trap 'rm -rf "$BUILD_DIR"' EXIT
BUNDLE="$BUILD_DIR/Workbench.app"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"
cp "$ROOT/desktop/Info.plist" "$BUNDLE/Contents/Info.plist"
cp "$ROOT/dist/index.html" "$BUNDLE/Contents/Resources/index.html"
cp "$ICON" "$BUNDLE/Contents/Resources/workbench.icns"
/usr/bin/xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos11.0" -O \
  -module-cache-path "$ROOT/dist/swift-cache" "$ROOT/desktop/"*.swift \
  -o "$BUNDLE/Contents/MacOS/workbench"
/usr/bin/codesign --force --sign "${WORKBENCH_SIGN_IDENTITY:--}" --timestamp=none "$BUNDLE"
/usr/bin/codesign --verify --strict "$BUNDLE"

if [ -d "$ROOT/Workbench.app" ]; then
  mv "$ROOT/Workbench.app" "$ROOT/dist/Workbench.build-prev-${BUILD_DIR##*.}.app"
fi
mv "$BUNDLE" "$ROOT/Workbench.app"
echo "已打包到 $ROOT/Workbench.app"
if [ "$2" = "--no-install" ]; then
  exit 0
fi

# 4) 安装到 ~/Applications，启动台 / Spotlight / 访达都能看到。
#    旧版本挪回项目目录留一份备份，不做递归删除。
mkdir -p "$HOME/Applications"
if [ -d "$APP" ]; then
  osascript -e 'tell application "Workbench" to quit' >/dev/null 2>&1 || true
  BACK="$ROOT/Workbench.installed-prev-$(date +%Y%m%d-%H%M%S)"
  mv "$APP" "$BACK"
  echo "旧版本已备份到 $(basename "$BACK")"
fi
cp -R "$ROOT/Workbench.app" "$APP"
echo "已安装到 $APP"

if [ "$2" = "--open" ]; then
  open "$APP"
  echo "已打开工作台"
fi
echo "完成。若打包前 app 正在运行，请退出后重新打开以看到新版。"
