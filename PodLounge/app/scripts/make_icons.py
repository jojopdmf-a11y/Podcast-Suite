#!/usr/bin/env python3
"""Build PodParlor.app icons from the approved source art.

The source JPEG is not in git. It lives at `.ppjob/podparlor-icon-source.jpg`
(1024×1024). This script masks away the light grey background and the drop
shadow, scales the tile onto the macOS icon grid, draws a document icon, and
writes an `.iconset` plus an `.icns` for the app and the document, and a
cropped tile PNG for the in-app header badge.

Requires Pillow (already installed) and `iconutil` (macOS).
"""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageDraw

# Measured from podparlor-icon-source.jpg. The charcoal tile is a rounded
# rectangle. Inclusive pixel bounds: x 126…897, y 107…890. Corner radius 168
# matches that outline (mean squared error under half a pixel). The tile is
# 772×784, twelve pixels taller than it is wide. The light grey field and the
# soft shadow sit outside that shape.
TILE_X = 126
TILE_Y = 107
TILE_W = 772
TILE_H = 784
TILE_RADIUS = 168
TILE_FILL = (36, 36, 38)

# Apple's icon grid: artwork about 824×824, centered on a 1024 canvas
# (100px margin). The longer side of this tile is scaled to 824. The width
# lands at 811, so the tile is not stretched.
GRID = 824
CANVAS = 1024

ICON_SIZES = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png"),
]


def repo_root() -> Path:
    return Path(__file__).resolve().parents[3]


def coverage_mask(width: int, height: int, box: tuple[int, int, int, int], radius: int, scale: int = 8) -> Image.Image:
    """Anti-aliased rounded-rect coverage, 0–255, in source pixel space."""
    mask = Image.new("L", (width * scale, height * scale), 0)
    draw = ImageDraw.Draw(mask)
    x, y, w, h = box
    draw.rounded_rectangle(
        [x * scale, y * scale, (x + w) * scale - 1, (y + h) * scale - 1],
        radius=radius * scale,
        fill=255,
    )
    return mask.resize((width, height), Image.Resampling.BOX)


def mask_tile(source: Image.Image) -> Image.Image:
    """Keep the tile. Everything outside it, including the drop shadow, is transparent.

    Edge pixels that are still a mix of charcoal and the grey background are
    replaced with the tile color, then faded by the mask. Interior pixels,
    including the white fader cap and the neon P, are copied unchanged.
    """
    src = source.convert("RGBA")
    cover = coverage_mask(src.width, src.height, (TILE_X, TILE_Y, TILE_W, TILE_H), TILE_RADIUS)
    out = Image.new("RGBA", src.size, (0, 0, 0, 0))
    src_px = src.load()
    cover_px = cover.load()
    out_px = out.load()
    for y in range(src.height):
        for x in range(src.width):
            alpha = cover_px[x, y]
            if alpha < 8:
                continue
            r, g, b, _ = src_px[x, y]
            chroma = max(r, g, b) - min(r, g, b)
            luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
            if alpha < 250 and chroma < 28 and luma > 80:
                r, g, b = TILE_FILL
            out_px[x, y] = (r, g, b, alpha)
    return out


def place_on_grid(tile: Image.Image) -> Image.Image:
    crop = tile.crop((TILE_X, TILE_Y, TILE_X + TILE_W, TILE_Y + TILE_H))
    scale = GRID / TILE_H
    width = round(TILE_W * scale)
    height = GRID
    resized = crop.resize((width, height), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    canvas.paste(resized, ((CANVAS - width) // 2, (CANVAS - height) // 2), resized)
    return canvas


def document_icon(tile: Image.Image) -> Image.Image:
    """The same masked tile, centered on a document page with a folded corner.

    The page is the cue that this is a project file. The tile stays large so
    the P is still the thing you see.
    """
    canvas = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    page_w, page_h = 700, GRID
    x0 = (CANVAS - page_w) // 2
    y0 = (CANVAS - page_h) // 2
    x1 = x0 + page_w
    y1 = y0 + page_h
    fold = 156
    radius = 52

    shape = Image.new("L", (CANVAS, CANVAS), 0)
    draw = ImageDraw.Draw(shape)
    draw.rounded_rectangle([x0, y0, x1, y1], radius=radius, fill=255)
    draw.polygon([(x1 - fold, y0 - 2), (x1 + 2, y0 - 2), (x1 + 2, y0 + fold)], fill=0)

    paper = Image.new("RGBA", (CANVAS, CANVAS), (244, 245, 247, 255))
    canvas.paste(paper, mask=shape)

    ear = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    ear_draw = ImageDraw.Draw(ear)
    ear_draw.polygon(
        [(x1 - fold, y0), (x1 - fold, y0 + fold), (x1, y0 + fold)],
        fill=(214, 216, 222, 255),
    )
    canvas = Image.alpha_composite(canvas, ear)

    crop = tile.crop((TILE_X, TILE_Y, TILE_X + TILE_W, TILE_Y + TILE_H))
    target_h = 560
    target_w = round(TILE_W * (target_h / TILE_H))
    glyph = crop.resize((target_w, target_h), Image.Resampling.LANCZOS)
    # Sit the tile on the page, a little above center so the fold stays clear.
    gx = (CANVAS - target_w) // 2
    gy = y0 + 150
    canvas.paste(glyph, (gx, gy), glyph)
    return canvas


def write_iconset(master: Image.Image, iconset: Path) -> None:
    if iconset.exists():
        for child in iconset.iterdir():
            child.unlink()
    else:
        iconset.mkdir(parents=True)
    for size, name in ICON_SIZES:
        master.resize((size, size), Image.Resampling.LANCZOS).save(iconset / name)


def write_icns(iconset: Path, icns: Path) -> None:
    subprocess.run(["iconutil", "-c", "icns", str(iconset), "-o", str(icns)], check=True)


def tile_on_grid_box() -> tuple[int, int, int, int]:
    """Pixel box of the tile after place_on_grid. Right and bottom are exclusive."""
    scale = GRID / TILE_H
    width = round(TILE_W * scale)
    height = GRID
    x = (CANVAS - width) // 2
    y = (CANVAS - height) // 2
    return (x, y, x + width, y + height)


def write_header_badge(app_icon: Image.Image, destination: Path) -> None:
    """The tile only, without the icon-grid margin.

    The window badge is 32 points square. Leaving the margin on would shrink
    the tile inside that square. The crop is slightly taller than it is wide;
    the badge scales it to fill and clips the extra.
    """
    destination.parent.mkdir(parents=True, exist_ok=True)
    app_icon.crop(tile_on_grid_box()).save(destination)


def zoom(image: Image.Image, factor: int) -> Image.Image:
    return image.resize((image.width * factor, image.height * factor), Image.Resampling.NEAREST)


def main() -> int:
    root = repo_root()
    source_path = root / ".ppjob" / "podparlor-icon-source.jpg"
    if not source_path.is_file():
        print(f"Missing source art: {source_path}", file=sys.stderr)
        return 1
    out_dir = root / "PodLounge" / "app" / "Resources" / "Icons"
    preview_dir = root / ".ppjob"
    out_dir.mkdir(parents=True, exist_ok=True)
    preview_dir.mkdir(parents=True, exist_ok=True)

    source = Image.open(source_path)
    if source.size != (CANVAS, CANVAS):
        print(f"Expected a {CANVAS}×{CANVAS} source, got {source.size}", file=sys.stderr)
        return 1

    masked = mask_tile(source)
    app_icon = place_on_grid(masked)
    doc_icon = document_icon(masked)

    app_icon.save(preview_dir / "podparlor-icon-preview.png")
    doc_icon.save(preview_dir / "podparlor-doc-preview.png")
    # Corner of the masked tile, before scaling, so a grey fringe is obvious.
    corner = masked.crop((TILE_X - 8, TILE_Y - 8, TILE_X + 180, TILE_Y + 180))
    zoom(corner, 3).save(preview_dir / "podparlor-icon-corner.png")
    for size, name in ((16, "16"), (32, "32")):
        small = app_icon.resize((size, size), Image.Resampling.LANCZOS)
        zoom(small, 16).save(preview_dir / f"podparlor-icon-{name}-zoom.png")
        small_doc = doc_icon.resize((size, size), Image.Resampling.LANCZOS)
        zoom(small_doc, 16).save(preview_dir / f"podparlor-doc-{name}-zoom.png")

    app_set = out_dir / "PodParlor.iconset"
    doc_set = out_dir / "PodParlorDocument.iconset"
    write_iconset(app_icon, app_set)
    write_iconset(doc_icon, doc_set)
    write_icns(app_set, out_dir / "PodParlor.icns")
    write_icns(doc_set, out_dir / "PodParlorDocument.icns")
    badge_path = (
        root / "PodLounge" / "app" / "Sources" / "PodLounge" / "Resources" / "PodParlorBadge.png"
    )
    write_header_badge(app_icon, badge_path)

    corners = [app_icon.getpixel(p) for p in ((0, 0), (1023, 0), (0, 1023), (1023, 1023))]
    center = app_icon.getpixel((512, 512))
    print(f"app corners RGBA {corners}")
    print(f"app center RGBA {center}")
    print(f"wrote {out_dir}")
    print(f"wrote {badge_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
