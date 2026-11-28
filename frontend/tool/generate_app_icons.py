#!/usr/bin/env python3
"""从品牌图形生成各平台的应用图标。

源图 `assets/branding/sonata-mark.webp` 已是正方形应用图标，按各平台尺寸导出。

用法：
    python3 tool/generate_app_icons.py
"""

from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "assets/branding/sonata-mark.webp"


def load_mark() -> Image.Image:
    with Image.open(SRC) as source:
        if source.width != source.height:
            raise SystemExit(f"应用图标源图应该为正方形，当前为 {source.size}")
        return source.convert("RGB")


def _corner_color(mark: Image.Image) -> tuple[int, int, int]:
    """取四角平均色作为留白填充，能和渐变边缘接上。"""
    w, h = mark.size
    px = mark.load()
    pts = [(2, 2), (w - 3, 2), (2, h - 3), (w - 3, h - 3)]
    r = sum(px[x, y][0] for x, y in pts) // 4
    g = sum(px[x, y][1] for x, y in pts) // 4
    b = sum(px[x, y][2] for x, y in pts) // 4
    return (r, g, b)


def padded(
    mark: Image.Image,
    size: int,
    pad_ratio: float,
    background: tuple[int, int, int] | None,
) -> Image.Image:
    inner = int(size * (1 - pad_ratio * 2))
    mode = "RGBA" if background is None else "RGB"
    canvas = Image.new(mode, (size, size), background)
    canvas.paste(
        mark.resize((inner, inner), Image.LANCZOS),
        ((size - inner) // 2, (size - inner) // 2),
    )
    return canvas


def write_ios(mark: Image.Image) -> None:
    """iOS 图标保持不透明，由系统应用圆角遮罩。"""
    base = ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
    for name, px in {
        "Icon-App-20x20@1x.png": 20,
        "Icon-App-20x20@2x.png": 40,
        "Icon-App-20x20@3x.png": 60,
        "Icon-App-29x29@1x.png": 29,
        "Icon-App-29x29@2x.png": 58,
        "Icon-App-29x29@3x.png": 87,
        "Icon-App-40x40@1x.png": 40,
        "Icon-App-40x40@2x.png": 80,
        "Icon-App-40x40@3x.png": 120,
        "Icon-App-50x50@1x.png": 50,
        "Icon-App-50x50@2x.png": 100,
        "Icon-App-57x57@1x.png": 57,
        "Icon-App-57x57@2x.png": 114,
        "Icon-App-60x60@2x.png": 120,
        "Icon-App-60x60@3x.png": 180,
        "Icon-App-72x72@1x.png": 72,
        "Icon-App-72x72@2x.png": 144,
        "Icon-App-76x76@1x.png": 76,
        "Icon-App-76x76@2x.png": 152,
        "Icon-App-83.5x83.5@2x.png": 167,
        "Icon-App-1024x1024@1x.png": 1024,
    }.items():
        mark.resize((px, px), Image.LANCZOS).save(base / name, optimize=True)


def write_macos(mark: Image.Image) -> None:
    """macOS 图标系统不加遮罩，四周留 10% 才不会顶满。"""
    base = ROOT / "macos/Runner/Assets.xcassets/AppIcon.appiconset"
    for name, px in {
        "app_icon_16.png": 16,
        "app_icon_32.png": 32,
        "app_icon_64.png": 64,
        "app_icon_128.png": 128,
        "app_icon_256.png": 256,
        "app_icon_512.png": 512,
        "app_icon_1024.png": 1024,
    }.items():
        padded(mark, px, 0.10, None).save(base / name, optimize=True)


def write_android(mark: Image.Image) -> None:
    base = ROOT / "android/app/src/main/res"
    for folder, px in {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }.items():
        mark.resize((px, px), Image.LANCZOS).save(
            base / folder / "ic_launcher.png", optimize=True
        )


def write_web(mark: Image.Image) -> None:
    base = ROOT / "web/icons"
    mark.resize((192, 192), Image.LANCZOS).save(base / "Icon-192.png", optimize=True)
    mark.resize((512, 512), Image.LANCZOS).save(base / "Icon-512.png", optimize=True)
    mark.resize((16, 16), Image.LANCZOS).save(base.parent / "favicon.png", optimize=True)
    # maskable 会被裁成圆形/水滴，图形要缩进中间 60%。
    padded(mark, 192, 0.20, _corner_color(mark)).save(
        base / "Icon-maskable-192.png", optimize=True
    )
    padded(mark, 512, 0.20, _corner_color(mark)).save(
        base / "Icon-maskable-512.png", optimize=True
    )


def write_windows(mark: Image.Image) -> None:
    sizes = [(size, size) for size in (16, 24, 32, 48, 64, 128, 256)]
    mark.resize((256, 256), Image.LANCZOS).save(
        ROOT / "windows/runner/resources/app_icon.ico", sizes=sizes
    )


def write_app_assets(mark: Image.Image) -> None:
    for name, size in {
        "branding/sonata-icon-512.png": 512,
        "branding/sonata-icon-1024.png": 1024,
        "app_icon.png": 1024,
    }.items():
        mark.resize((size, size), Image.LANCZOS).save(
            ROOT / "assets" / name, optimize=True
        )


def main() -> None:
    if not SRC.exists():
        raise SystemExit(f"找不到源图：{SRC}")
    mark = load_mark()
    write_ios(mark)
    write_macos(mark)
    write_android(mark)
    write_web(mark)
    write_windows(mark)
    write_app_assets(mark)
    print("应用图标已生成")


if __name__ == "__main__":
    main()
