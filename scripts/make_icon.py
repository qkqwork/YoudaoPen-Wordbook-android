#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""生成 Android 启动图标（各 mipmap 尺寸），无需额外依赖，只用 Pillow。"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / "android" / "app" / "src" / "main" / "res"

SIZES = {
    "mipmap-mdpi": 48,
    "mipmap-hdpi": 72,
    "mipmap-xhdpi": 96,
    "mipmap-xxhdpi": 144,
    "mipmap-xxxhdpi": 192,
}

BG = (31, 78, 121)      # #1F4E79
FG = (255, 255, 255)
ACCENT = (240, 178, 80)  # 金色点缀

FONT_CANDIDATES = [
    r"C:\Windows\Fonts\msyhbd.ttc",
    r"C:\Windows\Fonts\msyh.ttc",
    r"C:\Windows\Fonts\simhei.ttf",
]


def load_font(size: int):
    for p in FONT_CANDIDATES:
        if Path(p).exists():
            try:
                return ImageFont.truetype(p, size)
            except OSError:
                continue
    return ImageFont.load_default()


def render(size: int) -> Image.Image:
    scale = 8  # 超采样后缩小，边缘更干净
    s = size * scale
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    # 圆角背景
    radius = int(s * 0.22)
    d.rounded_rectangle([0, 0, s - 1, s - 1], radius=radius, fill=BG)

    # 顶部一条金色细线，增加层次
    d.rounded_rectangle(
        [int(s * 0.12), int(s * 0.10), int(s * 0.88), int(s * 0.145)],
        radius=int(s * 0.02),
        fill=ACCENT,
    )

    # 主字：词
    font = load_font(int(s * 0.52))
    text = "词"
    bbox = d.textbbox((0, 0), text, font=font)
    w, h = bbox[2] - bbox[0], bbox[3] - bbox[1]
    d.text(
        ((s - w) / 2 - bbox[0], (s - h) / 2 - bbox[1] + int(s * 0.03)),
        text,
        font=font,
        fill=FG,
    )

    return img.resize((size, size), Image.LANCZOS)


def main() -> None:
    for folder, size in SIZES.items():
        target = RES / folder / "ic_launcher.png"
        target.parent.mkdir(parents=True, exist_ok=True)
        render(size).save(target, "PNG")
        print("wrote", target, size)


if __name__ == "__main__":
    main()
