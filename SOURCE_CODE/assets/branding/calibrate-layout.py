#!/usr/bin/env python3
"""Analizza logo-menu.png e aggiorna ui-layout.conf + tui.conf."""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

try:
    from PIL import Image
except ImportError:
    print("Serve python3-pil (Pillow).", file=sys.stderr)
    sys.exit(1)

ROOT = Path(__file__).resolve().parent
LAYOUT = ROOT / "ui-layout.conf"
TUI_CONF = ROOT.parent.parent / "live-build/config/includes.chroot/etc/quelo-du/tui.conf"

CANVAS_W = 1024
CANVAS_H = 768
FONT_W = 8
FONT_H = 16

# Regione analisi: a destra del legno Quelo (~247px @ 1024)
SCAN_X0 = 247
SCAN_X1 = 1016


def load_canvas(path: Path) -> Image.Image:
    im = Image.open(path).convert("RGBA")
    if im.size != (CANVAS_W, CANVAS_H):
        print(
            f"ATTENZIONE: {path.name} è {im.size[0]}x{im.size[1]}, "
            f"uso ritaglio alto {CANVAS_W}x{CANVAS_H} per framebuffer/TUI"
        )
        im = im.crop((0, 0, CANVAS_W, CANVAS_H))
    return im


def is_pure_black(r: int, g: int, b: int) -> bool:
    return r < 12 and g < 12 and b < 12


def detect_safe_rect(im: Image.Image) -> tuple[int, int, int, int]:
    px = im.load()
    w, h = im.size

    def row_content(y: int, x0: int, x1: int) -> int:
        return sum(1 for x in range(x0, x1) if not is_pure_black(*px[x, y][:3]))

    def row_black_ratio(y: int, x0: int, x1: int) -> float:
        n = x1 - x0
        b = sum(1 for x in range(x0, x1) if is_pure_black(*px[x, y][:3]))
        return b / n if n else 0.0

    # Sotto motto (testo blu/verde in alto a destra)
    top = 140
    for y in range(199, 80, -1):
        if row_content(y, 500, SCAN_X1) > 12 or row_content(y, SCAN_X0, SCAN_X1) > 20:
            top = y + 1
            break
    for y in range(top, min(top + 24, h)):
        if row_black_ratio(y, SCAN_X0, SCAN_X1) > 0.995 and row_content(y, SCAN_X0, SCAN_X1) < 4:
            top = y
            break

    # Sopra dischi: prima riga con arte dischi (scan dall'alto verso il basso)
    bottom = h - 1
    disk_top = None
    for y in range(400, h):
        if row_content(y, SCAN_X0, SCAN_X1) > 35:
            disk_top = y
            break
    if disk_top is not None:
        bottom = disk_top - 1

    left = SCAN_X0
    for x in range(200, 320):
        col = [is_pure_black(*px[x, y][:3]) for y in range(top, bottom + 1)]
        if col and sum(col) / len(col) > 0.98:
            left = x
            break

    right = w - 8
    for x in range(w - 1, left, -1):
        col = [is_pure_black(*px[x, y][:3]) for y in range(top, bottom + 1)]
        if col and sum(col) / len(col) > 0.95:
            right = x
            break

    return left, top, right, bottom


def px_to_tui(safe: tuple[int, int, int, int]) -> dict[str, int]:
    x0, y0, x1, y1 = safe
    return {
        "LEFT": (x0 + FONT_W - 1) // FONT_W,
        "TOP": (y0 + FONT_H - 1) // FONT_H,
        "RIGHT": (CANVAS_W - 1 - x1 + FONT_W - 1) // FONT_W,
        "BOTTOM": (CANVAS_H - 1 - y1 + FONT_H - 1) // FONT_H,
        "SAFE_LEFT": x0,
        "SAFE_TOP": y0,
        "SAFE_RIGHT": x1,
        "SAFE_BOTTOM": y1,
    }


def write_kv(path: Path, updates: dict[str, str | int]) -> None:
    lines: list[str] = []
    if path.exists():
        lines = path.read_text(encoding="utf-8").splitlines()
    out: list[str] = []
    seen: set[str] = set()
    for line in lines:
        if "=" in line and not line.lstrip().startswith("#"):
            k = line.split("=", 1)[0].strip()
            if k in updates:
                out.append(f"{k}={updates[k]}")
                seen.add(k)
                continue
        out.append(line)
    for k, v in updates.items():
        if k not in seen:
            out.append(f"{k}={v}")
    path.write_text("\n".join(out) + "\n", encoding="utf-8")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("logo", type=Path, nargs="?", default=ROOT / "logo-menu.png")
    ap.add_argument("--write", action="store_true", help="Aggiorna ui-layout.conf e tui.conf")
    args = ap.parse_args()

    if not args.logo.is_file():
        print(f"Manca {args.logo}", file=sys.stderr)
        return 1

    im = load_canvas(args.logo)
    safe = detect_safe_rect(im)
    tui = px_to_tui(safe)
    print(
        f"Zona sicura (px @ {CANVAS_W}x{CANVAS_H}): "
        f"left={safe[0]} top={safe[1]} right={safe[2]} bottom={safe[3]}"
    )
    print(
        "TUI (caratteri 8x16): "
        f"LEFT={tui['LEFT']} TOP={tui['TOP']} RIGHT={tui['RIGHT']} BOTTOM={tui['BOTTOM']}"
    )

    sx = 800 / CANVAS_W
    menu_left = int((safe[0] + 12) * sx)
    menu_top = int((safe[1] + 20) * sx)
    menu_w = int((safe[2] - safe[0] - 12 - 12 - 20 + 1) * sx)
    menu_h = int((safe[3] - safe[1] - 20 - 48) * sx)
    print(f"GRUB menu @800x600: left={menu_left} top={menu_top} width={menu_w} height={menu_h}")

    if args.write:
        write_kv(LAYOUT, {k: v for k, v in tui.items() if k.startswith("SAFE_")})
        write_kv(
            TUI_CONF,
            {
                "LEFT": tui["LEFT"],
                "TOP": tui["TOP"],
                "RIGHT": tui["RIGHT"],
                "BOTTOM": tui["BOTTOM"],
                "SAFE_LEFT": tui["SAFE_LEFT"],
                "SAFE_TOP": tui["SAFE_TOP"],
                "SAFE_RIGHT": tui["SAFE_RIGHT"],
                "SAFE_BOTTOM": tui["SAFE_BOTTOM"],
            },
        )
        print(f"Aggiornati {LAYOUT.name} e tui.conf")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
