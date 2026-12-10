#!/usr/bin/env python3
"""生成 Workbench.app 专属图标（纯绘制，无外部素材）。

用法：/Users/jue/.pyenv/versions/3.13.3/bin/python3 make-icon.py
产出：workbench.icns，build.sh 打包时通过 --icon 传入。
"""
import pathlib
import shutil
import subprocess
from PIL import Image, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parent
ICONSET = ROOT / "workbench.iconset"
OUT = ROOT / "workbench.icns"
SIZE = 1024


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def make_base():
    img = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    top, bottom = (43, 108, 176), (76, 81, 191)
    for y in range(SIZE):
        d.line([(0, y), (SIZE, y)], fill=lerp(top, bottom, y / SIZE) + (255,))

    mask = Image.new("L", (SIZE, SIZE), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, SIZE - 1, SIZE - 1], radius=225, fill=255)
    img.putalpha(mask)

    def card(box, radius=36):
        layer = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
        ImageDraw.Draw(layer).rounded_rectangle(box, radius=radius, fill=(255, 255, 255, 238))
        img.alpha_composite(layer)

    card([150, 265, 470, 760])
    card([510, 265, 874, 495])
    card([510, 535, 874, 760])

    d = ImageDraw.Draw(img)
    # 卡片内的内容占位线
    for y in (340, 400, 460):
        d.rounded_rectangle([190, y, 430, y + 22], radius=11, fill=(43, 108, 176, 55))
    for y in (580, 640, 700):
        d.rounded_rectangle([190, y, 380, y + 22], radius=11, fill=(43, 108, 176, 55))
    for y in (330, 385, 440):
        d.rounded_rectangle([550, y, 740, y + 20], radius=10, fill=(43, 108, 176, 55))
    # 侧栏指标块
    d.rounded_rectangle([550, 590, 834, 710], radius=18, fill=(43, 108, 176, 28))
    # 右上状态灯
    d.ellipse([790, 300, 840, 350], fill=(74, 222, 128, 255))
    return img


def main():
    if ICONSET.exists():
        shutil.rmtree(ICONSET)
    ICONSET.mkdir()
    base = make_base()
    names = {
        16: ["icon_16x16.png"],
        32: ["icon_16x16@2x.png", "icon_32x32.png"],
        64: ["icon_32x32@2x.png"],
        128: ["icon_128x128.png"],
        256: ["icon_128x128@2x.png", "icon_256x256.png"],
        512: ["icon_256x256@2x.png", "icon_512x512.png"],
        1024: ["icon_512x512@2x.png"],
    }
    for px, files in names.items():
        im = base if px == SIZE else base.resize((px, px), Image.LANCZOS)
        for name in files:
            im.save(ICONSET / name)
    subprocess.run(["iconutil", "-c", "icns", str(ICONSET), "-o", str(OUT)], check=True)
    shutil.rmtree(ICONSET)
    print("已生成", OUT, OUT.stat().st_size, "bytes")


if __name__ == "__main__":
    main()
