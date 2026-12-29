#!/usr/bin/env python3
"""Hyper Dot Editor (pixel-cli) を用いた強制低画素ドット絵パイプライン。

カテゴリ別・強制上限:
- units / tiles : 16×16 (256px)
- items         : 12×12 (144px <= 256px)
- facilities    : 32×32 (1024px) — RPG複数マス建物用
全274枚の dtEd チャンク付きPNGと王様6面サンプル JSON v2 を決定論的に生成する。
"""

from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import json
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import zlib

UNIT_MAX_SIDE = 16
UNIT_MAX_PIXELS = 256
FACILITY_MAX_SIDE = 32
FACILITY_MAX_PIXELS = 1024
VIEWS = ("front", "back", "left", "right", "top", "bottom")
ROOT_DIR = Path(__file__).resolve().parent.parent
SPRITES_DIR = ROOT_DIR / "assets" / "sprites"
SAMPLE_PROJECTS_DIR = ROOT_DIR / "assets" / "dot_projects" / "king_slime"


def hex_to_rgba(h: str) -> tuple[int, int, int, int]:
    s = h.lstrip("#")
    if len(s) == 6:
        return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16), 255)
    return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16), int(s[6:8], 16))


def rgba_to_hex(c: tuple[int, int, int, int]) -> str:
    return f"#{c[0]:02X}{c[1]:02X}{c[2]:02X}{c[3]:02X}"


def clamp8(v: float) -> int:
    return max(0, min(255, int(round(v))))


def shade(h: str, factor: float) -> str:
    r, g, b, a = hex_to_rgba(h)
    if factor < 1.0:
        return rgba_to_hex((clamp8(r * factor), clamp8(g * factor), clamp8(b * factor), a))
    t = min(1.0, factor - 1.0)
    return rgba_to_hex(
        (clamp8(r + (255 - r) * t), clamp8(g + (255 - g) * t), clamp8(b + (255 - b) * t), a)
    )


def outline_of(h: str) -> str:
    r, g, b, _ = hex_to_rgba(h)
    return rgba_to_hex((clamp8(r * 0.24 + 10), clamp8(g * 0.24 + 10), clamp8(b * 0.28 + 18), 255))


def blend_alpha(h: str, alpha: int) -> str:
    r, g, b, _ = hex_to_rgba(h)
    return rgba_to_hex((r, g, b, clamp8(alpha)))


class LayerCanvas:
    """強制画素数上限付き2レイヤー描画ヘルパー（pixel.paint命令へ変換）。"""

    def __init__(self, w: int, h: int, max_side: int = UNIT_MAX_SIDE, max_pixels: int = UNIT_MAX_PIXELS) -> None:
        if w < 1 or h < 1 or w > max_side or h > max_side or w * h > max_pixels:
            raise ValueError(
                f"強制ドット絵上限違反: {w}x{h}={w*h}px > {max_pixels}px (辺上限{max_side})"
            )
        self.w = w
        self.h = h
        self.max_side = max_side
        self.max_pixels = max_pixels
        self.base: dict[tuple[int, int], str] = {}
        self.detail: dict[tuple[int, int], str] = {}

    def put(self, layer: str, x: int, y: int, color: str) -> None:
        if 0 <= x < self.w and 0 <= y < self.h:
            col = color if len(color) == 9 else color + "FF"
            if layer == "base":
                self.base[(x, y)] = col.upper()
            else:
                self.detail[(x, y)] = col.upper()

    def rect(self, layer: str, x0: int, y0: int, x1: int, y1: int, color: str) -> None:
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                self.put(layer, x, y, color)

    def box_outline(self, layer: str, x0: int, y0: int, x1: int, y1: int, color: str) -> None:
        for x in range(x0, x1 + 1):
            self.put(layer, x, y0, color)
            self.put(layer, x, y1, color)
        for y in range(y0, y1 + 1):
            self.put(layer, x0, y, color)
            self.put(layer, x1, y, color)

    def ellipse(self, layer: str, cx: float, cy: float, rx: float, ry: float, color: str) -> None:
        for y in range(self.h):
            for x in range(self.w):
                dx = (x - cx) / max(0.01, rx)
                dy = (y - cy) / max(0.01, ry)
                if dx * dx + dy * dy <= 1.0:
                    self.put(layer, x, y, color)

    def line(self, layer: str, x0: int, y0: int, x1: int, y1: int, color: str) -> None:
        dx = abs(x1 - x0)
        dy = abs(y1 - y0)
        sx = 1 if x0 < x1 else -1
        sy = 1 if y0 < y1 else -1
        err = dx - dy
        x, y = x0, y0
        while True:
            self.put(layer, x, y, color)
            if x == x1 and y == y1:
                break
            e2 = 2 * err
            if e2 > -dy:
                err -= dy
                x += sx
            if e2 < dx:
                err += dx
                y += sy

    def auto_outline(self, layer: str, outline_col: str) -> None:
        src = self.base if layer == "base" else self.detail
        add: list[tuple[int, int]] = []
        for y in range(self.h):
            for x in range(self.w):
                if (x, y) in src:
                    continue
                if any((x + dx, y + dy) in src for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                    add.append((x, y))
        for x, y in add:
            self.put(layer, x, y, outline_col)

    def draw_rows(self, layer: str, rows: list[str], pal: dict[str, str], ox: int = 0, oy: int = 0) -> None:
        for y, row in enumerate(rows):
            for x, ch in enumerate(row):
                if ch in pal:
                    self.put(layer, ox + x, oy + y, pal[ch])

    def to_batch_ops(self) -> list[dict]:
        ops: list[dict] = []
        for (x, y), col in sorted(self.base.items(), key=lambda kv: (kv[0][1], kv[0][0])):
            ops.append({"op": "pixel.paint", "x": x, "y": y, "color": col})
        ops.append({"op": "layer.add", "name": "detail"})
        for (x, y), col in sorted(self.detail.items(), key=lambda kv: (kv[0][1], kv[0][0])):
            ops.append({"op": "pixel.paint", "x": x, "y": y, "color": col})
        return ops


# ---------------------------------------------------------------------------
# スライム＆モンスター 19種 × 6面ビュー（16×16 = 256px）
# しずく型・ぷるぷるツヤ・広い底面・低め配置の可愛い目で「スライムらしさ」を強化
# ---------------------------------------------------------------------------

COLOR_PAL = {
    "green": "#45C466",
    "red": "#E85445",
    "blue": "#4198F5",
    "yellow": "#F2C94C",
    "white": "#EEF3F8",
    "black": "#463D58",
    "silver": "#B7C4D6",
    "gold": "#FFCF40",
}

SLIME_UNITS = [
    ("king_slime", "king", "blue"),
    ("green_slime", "normal", "green"),
    ("blue_slime", "mage", "blue"),
    ("carrier_slime", "carrier", "green"),
    ("fire_knight", "warrior", "red"),
    ("heal_slime", "healer", "white"),
    ("thunder_slime", "mage", "yellow"),
    ("shadow_slime", "mage", "black"),
    ("king_carrier", "carrier", "blue"),
    ("metal_slime", "metal", "silver"),
    ("golden_slime", "royal_guard", "gold"),
    ("ancient_slime", "royal_guard", "silver"),
    ("prism_slime", "prism", "white"),
]

NON_SLIME_UNITS = ["goblin", "cave_bat", "orc_warrior", "stone_golem", "flame_drake", "abyss_lord"]

# しずく型・釣鐘型スライム基本マスク（16x16）
# O=輪郭, H=明色ハイライト, W=白ツヤ, M=メイン色, D=影色, E=目, e=目ハイライト, C=頬, S=接地影
SLIME_FRONT = [
    "................",
    "................",
    "................",
    "................",
    ".......OO.......",
    "......OHHO......",
    ".....OWHMMO.....",
    "....OWHMMMMO....",
    "...OHMMMMMMMO...",
    "..OHMMMMMMMMMO..",
    "..OMMEeMMMeEMO..",
    "..OMCEEMMMECMO..",
    "..OMMMDDDDDMMO..",
    "...ODDDDDDDDO...",
    "....SSSSSSSS....",
    "................",
]

SLIME_BACK = [
    "................",
    "................",
    "................",
    "................",
    ".......OO.......",
    "......OHHO......",
    ".....OHMMMO.....",
    "....OHMMMDMO....",
    "...OMMMMMDDMO...",
    "..OMMMMMMDDDMO..",
    "..OMMMMMDDDDMO..",
    "..OMMMMDDDDDMO..",
    "..ODDDDDDDDDDO..",
    "...ODDDDDDDDO...",
    "....SSSSSSSS....",
    "................",
]

SLIME_LEFT = [
    "................",
    "................",
    "................",
    "................",
    "......OO........",
    ".....OHHO.......",
    "....OWHMMO......",
    "...OHMMMMMO.....",
    "..OHMMMMMMMO....",
    "..OMMMMMMMMOO...",
    "..OMEeMMMMMMO...",
    "..OMCEEMMDDDO...",
    "..OMMMDDDDDDO...",
    "...ODDDDDDDO....",
    "....SSSSSSS.....",
    "................",
]

SLIME_RIGHT = [
    "................",
    "................",
    "................",
    "................",
    "........OO......",
    ".......OHHO.....",
    "......OWHMMO....",
    ".....OWHMMMMO...",
    "....OHMMMMMMMO..",
    "...OOMMMMMMMMMO.",
    "...OMMMMMMMeEMO.",
    "...ODDDMMMEECMO.",
    "...ODDDDDDDMMMO.",
    "....ODDDDDDDDO..",
    ".....SSSSSSS....",
    "................",
]

SLIME_TOP = [
    "................",
    "................",
    ".....OOOOOO.....",
    "...OOHHHHHHOO...",
    "..OHHWWMMMMMMO..",
    "..OHWMMMMMMMDMO.",
    ".OHMMMMMMMMMDDMO",
    ".OHMMMMMMMMDDDMO",
    ".OMMMMMMMMMDDDMO",
    ".OMMMMMMMMDDDDMO",
    "..OMMMMMMDDDDMO.",
    "..OMMMMDDDDDMO..",
    "...ODDDDDDDDO...",
    ".....OOOOOO.....",
    "................",
    "................",
]

SLIME_BOTTOM = [
    "................",
    "................",
    ".....OOOOOO.....",
    "...OODDDDDDOO...",
    "..ODMMMMMMMMDO..",
    ".ODMMDDDDDDMMDO.",
    ".ODMDDSSSSDDMDO.",
    ".ODMDDSSSSDDMDO.",
    ".ODMDDSSSSDDMDO.",
    ".ODMMDDDDDDMMDO.",
    "..ODMMMMMMMMDO..",
    "...OODDDDDDOO...",
    ".....OOOOOO.....",
    "................",
    "................",
    "................",
]


def draw_slime_body(c: LayerCanvas, view: str, main_hex: str, species: str) -> None:
    hi = shade(main_hex, 1.52)
    mid = main_hex
    dk = shade(main_hex, 0.70)
    ol = outline_of(main_hex)
    pal = {
        "O": ol,
        "H": hi,
        "W": "#FFFFFFEE",
        "M": mid,
        "D": dk,
        "E": "#121624FF",
        "e": "#FFFFFFFF",
        "C": shade(main_hex, 1.32) if main_hex != COLOR_PAL["red"] else "#FF9EA8FF",
        "S": blend_alpha(ol, 105),
    }
    grid_map = {
        "front": SLIME_FRONT,
        "back": SLIME_BACK,
        "left": SLIME_LEFT,
        "right": SLIME_RIGHT,
        "top": SLIME_TOP,
        "bottom": SLIME_BOTTOM,
    }
    # もし e の色位置で黒目が潰れないよう可愛い縦2px黒目に調整
    c.draw_rows("base", grid_map[view], pal)
    if view == "front":
        # くっきり丸い2つの黒目＋小さな白ハイライト＋ほんのり口元
        c.rect("base", 5, 10, 5, 11, pal["E"])
        c.rect("base", 10, 10, 10, 11, pal["E"])
        c.put("base", 5, 10, "#FFFFFFFF")
        c.put("base", 10, 10, "#FFFFFFFF")
        c.put("base", 7, 12, ol)
        c.put("base", 8, 12, ol)
    elif view == "left":
        c.rect("base", 4, 10, 4, 11, pal["E"])
        c.put("base", 4, 10, "#FFFFFFFF")
        c.put("base", 6, 11, pal["C"])
    elif view == "right":
        c.rect("base", 11, 10, 11, 11, pal["E"])
        c.put("base", 11, 10, "#FFFFFFFF")
        c.put("base", 9, 11, pal["C"])

    if species == "metal":
        if view == "top":
            c.rect("detail", 4, 5, 10, 5, "#FFFFFFEE")
            c.rect("detail", 5, 9, 10, 9, "#6D7E96FF")
        elif view == "bottom":
            c.ellipse("detail", 7.5, 7.2, 2.8, 2.2, "#DDE6F2AA")
        else:
            c.rect("detail", 5, 7, 9, 7, "#FFFFFFFF")
            c.rect("detail", 6, 12, 10, 12, "#6A7890FF")
    elif species == "prism":
        rainbow = ("#FF6B6BFF", "#FFD93DFF", "#6BCB77FF", "#4D96FFFF")
        if view in ("top", "bottom"):
            for i, col in enumerate(rainbow):
                c.put("detail", 6 + (i % 2) * 3, 6 + (i // 2) * 3, col)
        else:
            c.put("detail", 6, 8, rainbow[0])
            c.put("detail", 9, 8, rainbow[1])
            c.put("detail", 7, 11, rainbow[2])
            c.put("detail", 8, 11, rainbow[3])


def draw_slime_accessory(c: LayerCanvas, view: str, species: str, main_hex: str) -> None:
    if species == "king":
        # しずくの頂点にチョコンと乗る3本爪の金王冠
        g1, g2, g3, gem = "#FFF39EFF", "#FFCF40FF", "#B57810FF", "#EE3048FF"
        if view == "front":
            c.rect("detail", 5, 4, 10, 5, g2)
            c.rect("detail", 5, 5, 10, 5, g3)
            c.put("detail", 5, 2, g1)
            c.put("detail", 5, 3, g2)
            c.put("detail", 7, 1, g1)
            c.put("detail", 8, 1, g1)
            c.put("detail", 7, 2, g2)
            c.put("detail", 8, 2, g2)
            c.put("detail", 10, 2, g1)
            c.put("detail", 10, 3, g2)
            c.put("detail", 7, 4, gem)
            c.put("detail", 8, 4, gem)
            c.auto_outline("detail", "#5A3804FF")
        elif view == "back":
            c.rect("detail", 5, 4, 10, 5, g3)
            c.put("detail", 5, 2, g2)
            c.put("detail", 7, 2, g2)
            c.put("detail", 8, 2, g2)
            c.put("detail", 10, 2, g2)
            c.rect("detail", 5, 3, 10, 3, g2)
            c.auto_outline("detail", "#4A2E04FF")
        elif view in ("left", "right"):
            flip = view == "right"
            sx = 6 if flip else 4
            c.rect("detail", sx, 4, sx + 5, 5, g2)
            c.put("detail", sx + (4 if flip else 1), 2, g1)
            c.put("detail", sx + 2, 1, g1)
            c.put("detail", sx + 2, 3, g2)
            c.put("detail", sx + (0 if flip else 5), 2, g2)
            c.put("detail", sx + (4 if flip else 1), 4, gem)
            c.auto_outline("detail", "#5A3804FF")
        elif view == "top":
            c.box_outline("detail", 5, 4, 10, 9, g2)
            c.put("detail", 5, 4, g1)
            c.put("detail", 10, 4, g1)
            c.put("detail", 5, 9, g3)
            c.put("detail", 10, 9, g3)
            c.put("detail", 7, 3, gem)
            c.put("detail", 8, 3, gem)
            c.auto_outline("detail", "#5A3804FF")
        else:
            c.rect("detail", 5, 1, 10, 1, blend_alpha(g3, 190))

    elif species == "normal":
        # 小さな可愛い若葉（スライムのしずく頂点を隠さない）
        lg, dg = "#8AF566FF", "#2D8A38FF"
        if view in ("front", "back"):
            c.put("detail", 7, 4, dg)
            c.put("detail", 6, 3, lg)
            c.put("detail", 5, 3, lg)
            c.put("detail", 8, 3, lg)
            c.put("detail", 9, 2, dg)
        elif view in ("left", "right"):
            dx = -1 if view == "left" else 1
            c.put("detail", 7, 4, dg)
            c.put("detail", 7 + dx, 3, lg)
            c.put("detail", 7 + dx * 2, 2, lg)
        elif view == "top":
            c.put("detail", 6, 5, lg)
            c.put("detail", 5, 5, lg)
            c.put("detail", 9, 6, dg)
            c.put("detail", 7, 6, "#1F5E27FF")

    elif species == "carrier":
        wood, wdk, strap = "#C98D52FF", "#7D4E23FF", "#F0CF68FF"
        if view == "front":
            c.rect("detail", 3, 11, 12, 11, strap)
            c.rect("detail", 7, 11, 8, 11, "#FFEFA0FF")
        elif view == "back":
            c.rect("detail", 4, 7, 11, 12, wood)
            c.box_outline("detail", 4, 7, 11, 12, wdk)
            c.rect("detail", 4, 9, 11, 9, strap)
        elif view == "left":
            c.rect("detail", 11, 7, 14, 12, wood)
            c.box_outline("detail", 11, 7, 14, 12, wdk)
            c.rect("detail", 6, 11, 11, 11, strap)
        elif view == "right":
            c.rect("detail", 1, 7, 4, 12, wood)
            c.box_outline("detail", 1, 7, 4, 12, wdk)
            c.rect("detail", 4, 11, 9, 11, strap)
        elif view == "top":
            c.rect("detail", 4, 9, 11, 12, wood)
            c.box_outline("detail", 4, 9, 11, 12, wdk)
        else:
            c.rect("detail", 5, 6, 10, 6, wdk)
            c.put("detail", 7, 6, strap)

    elif species == "warrior":
        helm, blade, shield = "#DDE5F0FF", "#A8C8F5FF", "#C94A38FF"
        if view == "front":
            c.rect("detail", 5, 5, 10, 6, helm)
            c.rect("detail", 7, 2, 8, 4, "#FF7A38FF")
            c.rect("detail", 13, 6, 13, 12, blade)
            c.put("detail", 13, 11, "#D49B38FF")
            c.rect("detail", 1, 9, 3, 13, shield)
            c.put("detail", 2, 11, "#FFE37AFF")
        elif view == "back":
            c.rect("detail", 5, 5, 10, 7, "#8A95A5FF")
            c.rect("detail", 7, 2, 8, 5, "#CC4A20FF")
            c.rect("detail", 2, 6, 2, 12, blade)
            c.rect("detail", 12, 9, 14, 13, shield)
        elif view == "left":
            c.rect("detail", 4, 5, 9, 6, helm)
            c.rect("detail", 6, 2, 8, 4, "#FF7A38FF")
            c.rect("detail", 1, 7, 2, 12, blade)
            c.rect("detail", 9, 9, 11, 13, shield)
        elif view == "right":
            c.rect("detail", 6, 5, 11, 6, helm)
            c.rect("detail", 7, 2, 9, 4, "#FF7A38FF")
            c.rect("detail", 13, 7, 14, 12, blade)
            c.rect("detail", 4, 9, 6, 13, shield)
        elif view == "top":
            c.ellipse("detail", 7.5, 7.2, 2.8, 2.0, helm)
            c.rect("detail", 7, 4, 8, 9, "#FF7A38FF")
            c.rect("detail", 13, 6, 14, 10, blade)
            c.rect("detail", 1, 7, 2, 11, shield)
        else:
            c.rect("detail", 12, 7, 13, 9, "#D49B38FF")
            c.rect("detail", 2, 7, 3, 9, shield)

    elif species == "mage":
        hat = shade(main_hex, 0.56)
        brim = shade(main_hex, 1.32)
        if view in ("front", "back"):
            c.rect("detail", 4, 6, 11, 6, brim)
            c.rect("detail", 5, 4, 10, 5, hat)
            c.rect("detail", 6, 2, 9, 3, hat)
            c.put("detail", 8, 1, brim)
        elif view in ("left", "right"):
            tip = 10 if view == "left" else 5
            c.rect("detail", 4, 6, 11, 6, brim)
            c.rect("detail", 5, 4, 10, 5, hat)
            c.put("detail", tip - 1 if view == "left" else tip + 1, 3, hat)
            c.put("detail", tip, 2, brim)
        elif view == "top":
            c.ellipse("detail", 7.5, 7.5, 4.9, 4.7, hat)
            c.ellipse("detail", 7.5, 7.5, 2.8, 2.6, brim)
            c.put("detail", 7, 7, "#FFFFFFFF")
        else:
            c.ellipse("detail", 7.5, 7.4, 5.4, 4.6, blend_alpha(brim, 140))

    elif species == "healer":
        halo = "#FFF380FF"
        cross = "#45D878FF"
        if view in ("front", "back"):
            c.rect("detail", 5, 2, 10, 2, halo)
            c.put("detail", 4, 3, halo)
            c.put("detail", 11, 3, halo)
            if view == "front":
                c.rect("detail", 7, 7, 8, 9, cross)
                c.rect("detail", 6, 8, 9, 8, cross)
        elif view in ("left", "right"):
            c.rect("detail", 5, 2, 10, 2, halo)
            c.put("detail", 4, 3, halo)
            c.put("detail", 11, 3, halo)
        elif view == "top":
            c.box_outline("detail", 5, 4, 10, 9, halo)
            c.rect("detail", 7, 5, 8, 8, cross)
            c.rect("detail", 6, 6, 9, 7, cross)
        else:
            c.rect("detail", 7, 6, 8, 9, cross)
            c.rect("detail", 6, 7, 9, 8, cross)

    elif species == "royal_guard":
        cape, cape_dk = "#C93040FF", "#7D1A28FF"
        circlet = "#FFE170FF" if main_hex == COLOR_PAL["gold"] else "#A0F0FFFF"
        if view == "front":
            c.rect("detail", 5, 5, 10, 5, circlet)
            c.put("detail", 4, 4, circlet)
            c.put("detail", 11, 4, circlet)
            c.rect("detail", 2, 10, 2, 13, cape)
            c.rect("detail", 13, 10, 13, 13, cape)
        elif view == "back":
            c.rect("detail", 3, 8, 12, 13, cape)
            c.rect("detail", 3, 12, 12, 13, cape_dk)
            c.rect("detail", 5, 5, 10, 5, circlet)
        elif view == "left":
            c.rect("detail", 10, 8, 13, 13, cape)
            c.rect("detail", 4, 5, 10, 5, circlet)
        elif view == "right":
            c.rect("detail", 2, 8, 5, 13, cape)
            c.rect("detail", 5, 5, 11, 5, circlet)
        elif view == "top":
            c.rect("detail", 4, 9, 11, 13, cape)
            c.box_outline("detail", 5, 4, 10, 7, circlet)
        else:
            c.rect("detail", 4, 11, 11, 12, cape_dk)

    elif species == "prism":
        if view in ("front", "back", "left", "right"):
            c.put("detail", 7, 2, "#A8F5FFFF")
            c.put("detail", 8, 2, "#FFA8F5FF")
            c.rect("detail", 6, 3, 9, 4, "#FFFFFFFF")
        elif view == "top":
            c.rect("detail", 6, 6, 9, 9, "#FFFFFFFF")
            c.put("detail", 7, 7, "#80F5FFFF")


def draw_non_slime(c: LayerCanvas, unit_id: str, view: str) -> None:
    if unit_id == "goblin":
        skin, dk, cloth, steel = "#6AB846FF", "#3A6E26FF", "#7D5030FF", "#C4CEDBFF"
        if view in ("front", "back"):
            c.rect("base", 5, 4, 10, 8, skin)
            c.rect("base", 2, 5, 4, 6, skin)
            c.rect("base", 11, 5, 13, 6, skin)
            c.rect("base", 4, 9, 11, 13, cloth)
            c.rect("base", 5, 13, 6, 14, dk)
            c.rect("base", 9, 13, 10, 14, dk)
            c.auto_outline("base", "#1B2E16FF")
            if view == "front":
                c.put("detail", 6, 6, "#FFE040FF")
                c.put("detail", 9, 6, "#FFE040FF")
                c.rect("detail", 12, 8, 13, 11, steel)
            else:
                c.rect("detail", 5, 9, 10, 11, "#5A3820FF")
        elif view in ("left", "right"):
            f = view == "right"
            c.rect("base", 5, 4, 10, 8, skin)
            c.rect("base", 2 if f else 11, 5, 4 if f else 13, 6, skin)
            c.rect("base", 5, 9, 10, 13, cloth)
            c.auto_outline("base", "#1B2E16FF")
            c.put("detail", 9 if f else 6, 6, "#FFE040FF")
            c.rect("detail", 11 if f else 3, 8, 13 if f else 4, 10, steel)
        elif view == "top":
            c.ellipse("base", 7.5, 7.5, 3.5, 3.2, skin)
            c.rect("base", 2, 7, 4, 8, skin)
            c.rect("base", 11, 7, 13, 8, skin)
            c.auto_outline("base", "#1B2E16FF")
        else:
            c.ellipse("base", 7.5, 7.8, 3.8, 3.2, cloth)
            c.rect("base", 5, 7, 6, 9, dk)
            c.rect("base", 9, 7, 10, 9, dk)

    elif unit_id == "cave_bat":
        body, wing, ol = "#4C3E66FF", "#322747FF", "#161024FF"
        if view in ("front", "back"):
            c.ellipse("base", 7.5, 8.0, 2.8, 2.5, body)
            c.rect("base", 1, 5, 4, 10, wing)
            c.rect("base", 11, 5, 14, 10, wing)
            c.put("base", 6, 4, body)
            c.put("base", 9, 4, body)
            c.auto_outline("base", ol)
            if view == "front":
                c.put("detail", 6, 7, "#FF5252FF")
                c.put("detail", 9, 7, "#FF5252FF")
                c.put("detail", 7, 9, "#FFFFFFFF")
                c.put("detail", 8, 9, "#FFFFFFFF")
        elif view in ("left", "right"):
            f = view == "right"
            c.ellipse("base", 8 if f else 7, 8.0, 2.5, 2.3, body)
            c.rect("base", 2 if f else 9, 4, 6 if f else 13, 9, wing)
            c.auto_outline("base", ol)
            c.put("detail", 10 if f else 5, 7, "#FF5252FF")
        elif view == "top":
            c.rect("base", 1, 6, 14, 9, wing)
            c.ellipse("base", 7.5, 7.5, 2.5, 2.2, body)
            c.auto_outline("base", ol)
        else:
            c.rect("base", 2, 7, 13, 10, "#241B35FF")
            c.ellipse("base", 7.5, 8.0, 2.2, 2.0, body)

    elif unit_id == "orc_warrior":
        skin, armor, axe, ol = "#C96A52FF", "#5F6B7AFF", "#E2ECFAFF", "#361812FF"
        if view in ("front", "back"):
            c.rect("base", 4, 3, 11, 7, skin)
            c.rect("base", 2, 8, 13, 13, armor)
            c.rect("base", 4, 13, 6, 14, "#3A2820FF")
            c.rect("base", 9, 13, 11, 14, "#3A2820FF")
            c.auto_outline("base", ol)
            if view == "front":
                c.put("detail", 6, 5, "#FFE060FF")
                c.put("detail", 9, 5, "#FFE060FF")
                c.put("detail", 6, 7, "#FFFFFFFF")
                c.put("detail", 9, 7, "#FFFFFFFF")
                c.rect("detail", 13, 5, 14, 12, axe)
        elif view in ("left", "right"):
            f = view == "right"
            c.rect("base", 4, 3, 11, 7, skin)
            c.rect("base", 3, 8, 12, 13, armor)
            c.auto_outline("base", ol)
            c.put("detail", 10 if f else 5, 5, "#FFE060FF")
            c.rect("detail", 12 if f else 2, 5, 14 if f else 3, 11, axe)
        elif view == "top":
            c.rect("base", 2, 6, 13, 10, armor)
            c.rect("base", 5, 4, 10, 8, skin)
            c.auto_outline("base", ol)
        else:
            c.rect("base", 3, 6, 12, 10, "#3D4652FF")

    elif unit_id == "stone_golem":
        rock, dk, core, ol = "#9BA5B2FF", "#646E7DFF", "#58E8FFFF", "#28303AFF"
        if view in ("front", "back"):
            c.rect("base", 3, 3, 12, 11, rock)
            c.rect("base", 1, 5, 3, 12, dk)
            c.rect("base", 12, 5, 14, 12, dk)
            c.rect("base", 4, 12, 6, 14, dk)
            c.rect("base", 9, 12, 11, 14, dk)
            c.auto_outline("base", ol)
            if view == "front":
                c.rect("detail", 6, 6, 9, 8, core)
        elif view in ("left", "right"):
            f = view == "right"
            c.rect("base", 4, 3, 11, 12, rock)
            c.rect("base", 6, 5, 9, 12, dk)
            c.auto_outline("base", ol)
            c.put("detail", 11 if f else 4, 6, core)
        elif view == "top":
            c.rect("base", 2, 4, 13, 11, rock)
            c.rect("detail", 6, 6, 9, 9, core)
            c.auto_outline("base", ol)
        else:
            c.rect("base", 3, 5, 12, 10, dk)
            c.rect("detail", 6, 7, 9, 8, blend_alpha(core, 170))

    elif unit_id == "flame_drake":
        body, belly, wing, horn, ol = "#D94230FF", "#F5B848FF", "#9E2018FF", "#FFF0B0FF", "#40100AFF"
        if view in ("front", "back"):
            c.rect("base", 4, 3, 11, 8, body)
            c.rect("base", 4, 8, 11, 13, body)
            c.rect("base", 1, 4, 3, 10, wing)
            c.rect("base", 12, 4, 14, 10, wing)
            c.put("base", 4, 2, horn)
            c.put("base", 11, 2, horn)
            c.auto_outline("base", ol)
            if view == "front":
                c.rect("detail", 6, 9, 9, 12, belly)
                c.put("detail", 6, 5, "#FFEE40FF")
                c.put("detail", 9, 5, "#FFEE40FF")
        elif view in ("left", "right"):
            f = view == "right"
            c.rect("base", 4 if f else 2, 3, 13 if f else 11, 7, body)
            c.rect("base", 5, 8, 10, 13, body)
            c.rect("base", 2 if f else 11, 5, 5 if f else 13, 10, wing)
            c.put("base", 6 if f else 9, 2, horn)
            c.auto_outline("base", ol)
            c.put("detail", 11 if f else 4, 5, "#FFEE40FF")
        elif view == "top":
            c.rect("base", 1, 6, 14, 10, wing)
            c.rect("base", 5, 3, 10, 12, body)
            c.put("detail", 5, 2, horn)
            c.put("detail", 10, 2, horn)
            c.auto_outline("base", ol)
        else:
            c.rect("base", 2, 6, 13, 10, wing)
            c.rect("detail", 6, 5, 9, 10, belly)

    else:
        body, cape, crown, eye, ol = "#2E2540FF", "#541A5EFF", "#C98CFF", "#FF40B8FF", "#0E0A16FF"
        if view in ("front", "back"):
            c.rect("base", 4, 3, 11, 8, body)
            c.rect("base", 2, 7, 13, 14, cape)
            c.rect("detail", 4, 2, 11, 3, crown)
            c.put("detail", 3, 1, crown)
            c.put("detail", 12, 1, crown)
            c.auto_outline("base", ol)
            if view == "front":
                c.rect("detail", 5, 5, 6, 5, eye)
                c.rect("detail", 9, 5, 10, 5, eye)
        elif view in ("left", "right"):
            f = view == "right"
            c.rect("base", 4, 3, 11, 8, body)
            c.rect("base", 2 if f else 4, 7, 11 if f else 13, 14, cape)
            c.rect("detail", 4, 2, 11, 3, crown)
            c.auto_outline("base", ol)
            c.put("detail", 10 if f else 5, 5, eye)
        elif view == "top":
            c.ellipse("base", 7.5, 7.5, 5.2, 4.8, cape)
            c.box_outline("detail", 5, 5, 10, 10, crown)
            c.auto_outline("base", ol)
        else:
            c.ellipse("base", 7.5, 7.8, 5.5, 4.5, ol)
            c.put("detail", 7, 7, eye)
            c.put("detail", 8, 7, eye)


# ---------------------------------------------------------------------------
# アイテム 14種 × 6面ビュー（12×12 = 144px）— 一目で判別できるシルエット設計
# ---------------------------------------------------------------------------

ITEMS_META = {
    "seed": ("#D4A44EFF", "seed"),
    "herb": ("#45D860FF", "herb"),
    "branch": ("#B98552FF", "branch"),
    "stone": ("#9CA6B2FF", "stone"),
    "iron_ore": ("#7B8CA3FF", "iron_ore"),
    "ice_crystal": ("#7DE2FFFF", "crystal"),
    "fire_ore": ("#FF6A38FF", "fire_ore"),
    "big_log": ("#8A562CFF", "log"),
    "magic_crystal": ("#C97AFFFF", "crystal"),
    "royal_crest": ("#FFD85AFF", "crest"),
    "catalyst": ("#44E2D3FF", "flask"),
    "magic_alloy": ("#F4A2FFFF", "ingot"),
    "elixir_drop": ("#6BFFEAFF", "drop"),
    "return_crystal": ("#6BE8FFFF", "warp"),
}

HERB_FRONT = [
    ".....GG.....",
    "....GLLG....",
    ".GG.GLDG.GG.",
    "GLLG.DD.GLLG",
    ".GLDGDDGDLG.",
    "..GDDDDDDG..",
    "....GDDG....",
    ".....DG.....",
    ".....DG.....",
    "....GDD.....",
    "....DD......",
    "............",
]

HERB_BACK = [
    ".....GG.....",
    "....GDDG....",
    ".GG.GDDG.GG.",
    "GDDG.DD.GLDG",
    ".GDDGDDGDDG.",
    "..GDDDDDDG..",
    "....GDDG....",
    ".....DG.....",
    ".....DG.....",
    ".....DDG....",
    "......DD....",
    "............",
]

HERB_SIDE = [
    "......GG....",
    ".....GLLG...",
    "...GGGLDG...",
    "..GLLGDD....",
    "...GDGDG.GG.",
    "....GDDGGLDG",
    ".....DGDDDDG",
    ".....DG..GG.",
    ".....DG.....",
    "....GDD.....",
    "....DD......",
    "............",
]

HERB_TOP = [
    "....GGGG....",
    "...GLLLLG...",
    ".GG.GLLG.GG.",
    "GLLGGDDGGLLG",
    "GLDGDDDDGDLG",
    ".GG.DXXD.GG.",
    "....GDDG....",
    "...GLLLLG...",
    "...GLLDLG...",
    "....GDDG....",
    ".....GG.....",
    "............",
]

SEED_FRONT = [
    "............",
    ".....GG.....",
    "....GLLG....",
    "...GLLMMG...",
    "...GLMMDG...",
    "..GMMMDMDG..",
    "..GMMDDDDG..",
    "..GMDDDDDG..",
    "...GDDDDG...",
    "....GGGG....",
    "............",
    "............",
]

BRANCH_FRONT = [
    "........GG..",
    ".......GLG..",
    "..B...B.G...",
    ".BLB.BLB....",
    "..BBBBLB....",
    "...BBLBB....",
    "....BBDB....",
    "...BBDB.....",
    "..BBDB......",
    ".BBDB.......",
    "..BB........",
    "............",
]


def draw_item(c: LayerCanvas, item_id: str, view: str) -> None:
    col, shape = ITEMS_META[item_id]
    hi, dk, ol = shade(col, 1.48), shade(col, 0.65), outline_of(col)

    if shape == "herb":
        # 曲がった茎＋3枚の尖り葉＋中央の葉脈で一目で薬草と分かる！
        pal = {
            "G": "#1A5226FF",
            "L": "#78F570FF",
            "D": "#2DA846FF",
            "X": "#133B1BFF",
        }
        if view == "front":
            c.draw_rows("base", HERB_FRONT, pal)
        elif view == "back":
            c.draw_rows("base", HERB_BACK, pal)
        elif view == "left":
            c.draw_rows("base", HERB_SIDE, pal)
        elif view == "right":
            c.draw_rows("base", [r[::-1] for r in HERB_SIDE], pal)
        elif view == "top":
            c.draw_rows("base", HERB_TOP, pal)
        else:
            c.draw_rows("base", HERB_TOP, {"G": "#143D1CFF", "L": "#2DA846FF", "D": "#1E7030FF", "X": "#0E2914FF"})
        return

    if shape == "seed":
        pal = {"G": "#5E3B10FF", "L": "#FFE694FF", "M": "#D9A44EFF", "D": "#9C6924FF"}
        c.draw_rows("base", SEED_FRONT, pal)
        if view in ("top", "bottom"):
            c.put("detail", 5, 5, pal["L"])
            c.put("detail", 6, 6, pal["D"])
        elif view == "left":
            c.put("detail", 4, 4, "#FFFFFFFF")
        elif view == "right":
            c.put("detail", 7, 4, "#FFFFFFFF")
        return

    if shape == "branch":
        pal = {"B": "#4F2E14FF", "L": "#C98D52FF", "D": "#8A562CFF", "G": "#6AE05EFF"}
        if view in ("front", "back"):
            c.draw_rows("base", BRANCH_FRONT if view == "front" else [r[::-1] for r in BRANCH_FRONT], pal)
        elif view == "top":
            c.rect("base", 1, 5, 10, 6, pal["D"])
            c.rect("base", 2, 5, 9, 5, pal["L"])
            c.put("detail", 8, 3, pal["G"])
            c.put("detail", 9, 3, pal["G"])
            c.auto_outline("base", pal["B"])
        elif view == "bottom":
            c.rect("base", 1, 5, 10, 6, pal["D"])
            c.auto_outline("base", pal["B"])
        else:
            c.rect("base", 5, 2, 6, 9, pal["D"])
            c.put("base", 5, 3, pal["L"])
            c.put("detail", 7 if view == "right" else 4, 3, pal["G"])
            c.auto_outline("base", pal["B"])
        return

    if shape == "stone":
        c.ellipse("base", 5.5, 6.2, 4.0, 3.0 if view != "top" else 3.8, col)
        c.rect("base", 3, 4, 7, 6, hi)
        c.rect("base", 4, 7, 8, 8, dk)
        c.put("detail", 4, 4, "#FFFFFFFF")
        c.auto_outline("base", ol)
        return

    if shape == "iron_ore":
        # 黒岩＋光る銀の鉱脈
        c.ellipse("base", 5.5, 6.2, 4.2, 3.5, "#5A6270FF")
        c.rect("base", 2, 6, 9, 8, "#414854FF")
        c.auto_outline("base", "#1E222AFF")
        c.rect("detail", 4, 4, 5, 5, "#DDE8F8FF")
        c.put("detail", 7, 5, "#B0C4DEFF")
        c.put("detail", 3, 7, "#F0F6FFFF")
        c.put("detail", 7, 7, "#DDE8F8FF")
        return

    if shape == "fire_ore":
        # 黒岩＋赤熱マグマ亀裂
        c.ellipse("base", 5.5, 6.2, 4.2, 3.5, "#4A3A3AFF")
        c.auto_outline("base", "#221414FF")
        c.line("detail", 3, 5, 7, 7, "#FF5A28FF")
        c.put("detail", 5, 4, "#FFE055FF")
        c.put("detail", 6, 6, "#FFAA30FF")
        c.put("detail", 8, 5, "#FF5A28FF")
        return

    if shape == "crystal":
        # 鋭い多面結晶クラスタ
        c.rect("base", 4, 3, 7, 9, col)
        c.rect("base", 5, 1, 6, 2, hi)
        c.put("base", 2, 6, dk)
        c.put("base", 3, 5, col)
        c.put("base", 3, 6, hi)
        c.put("base", 8, 6, dk)
        c.put("base", 9, 7, dk)
        c.put("detail", 5, 3, "#FFFFFFFF")
        c.put("detail", 5, 4, "#FFFFFFFF")
        c.auto_outline("base", ol)
        return

    if shape == "warp":
        # 帰還の結晶（翼付きひし形）
        c.rect("base", 5, 1, 6, 10, col)
        c.rect("base", 4, 3, 7, 8, hi)
        c.rect("base", 3, 5, 8, 6, "#FFFFFFFF")
        c.put("detail", 1, 4, "#FFF099FF")
        c.put("detail", 2, 5, "#FFD85AFF")
        c.put("detail", 10, 4, "#FFF099FF")
        c.put("detail", 9, 5, "#FFD85AFF")
        c.auto_outline("base", "#1A4D66FF")
        return

    if shape == "log":
        if view in ("left", "right"):
            c.ellipse("base", 5.5, 6.0, 4.0, 3.8, col)
            c.ellipse("detail", 5.5, 6.0, 2.5, 2.4, "#E8C08EFF")
            c.put("detail", 5, 6, "#8A562CFF")
        else:
            c.rect("base", 1, 3, 10, 8, col)
            c.rect("detail", 1, 4, 3, 7, "#E8C08EFF")
            c.put("detail", 2, 5, "#8A562CFF")
            c.rect("detail", 4, 4, 9, 4, hi)
        c.auto_outline("base", ol)
        return

    if shape == "crest":
        # 王冠付き紋章シールド
        c.rect("base", 2, 3, 9, 7, col)
        c.rect("base", 3, 8, 8, 9, dk)
        c.rect("base", 4, 10, 7, 10, dk)
        c.put("detail", 3, 1, hi)
        c.put("detail", 5, 1, hi)
        c.put("detail", 6, 1, hi)
        c.put("detail", 8, 1, hi)
        c.rect("detail", 3, 2, 8, 2, col)
        c.rect("detail", 5, 5, 6, 7, "#E83048FF")
        c.auto_outline("base", "#5C3A05FF")
        return

    if shape == "flask":
        # 丸フラスコ＋コルク栓＋輝く液体
        c.rect("base", 4, 1, 7, 2, "#C98D52FF")
        c.rect("base", 4, 3, 7, 4, "#DDE8F2FF")
        c.ellipse("base", 5.5, 7.5, 3.4, 3.0, col)
        c.rect("detail", 3, 7, 8, 8, hi)
        c.put("detail", 4, 6, "#FFFFFFFF")
        c.auto_outline("base", "#1A4A48FF")
        return

    if shape == "ingot":
        c.rect("base", 2, 5, 9, 9, dk)
        c.rect("base", 2, 4, 9, 6, col)
        c.rect("detail", 3, 3, 8, 4, hi)
        c.put("detail", 4, 4, "#FFFFFFFF")
        c.auto_outline("base", ol)
        return

    if shape == "drop":
        c.ellipse("base", 5.5, 7.2, 3.2, 3.0, col)
        c.rect("base", 4, 3, 7, 5, col)
        c.rect("base", 5, 1, 6, 2, hi)
        c.put("detail", 4, 6, "#FFFFFFFF")
        c.put("detail", 4, 7, "#FFFFFFFF")
        c.auto_outline("base", "#104F48FF")


# ---------------------------------------------------------------------------
# 王国施設・ランドマーク 11種 × 6面ビュー（32×32 = 1024px 複数マス建物）
# ---------------------------------------------------------------------------

FAC_COLORS = {
    "house": ("#E0B07A", "#C44D3E"),
    "farm": ("#5AD054", "#8A5E36"),
    "mine": ("#8390A2", "#3C424F"),
    "lumber": ("#A87246", "#5E3B1E"),
    "smithy": ("#C95B42", "#474B54"),
    "shop": ("#E5BC48", "#356BA6"),
    "barrack": ("#5577C4", "#7D889C"),
    "throne": ("#E0B838", "#A8283C"),
    "board": ("#6D88BD", "#8A5B32"),
    "storage": ("#947049", "#C4A35C"),
    "plaza": ("#5298AB", "#BAC7D9"),
}


def draw_tiled_roof(c: LayerCanvas, x0: int, y0: int, x1: int, y1: int, roof_col: str) -> None:
    hi = shade(roof_col, 1.32)
    dk = shade(roof_col, 0.72)
    c.rect("base", x0, y0, x1, y1, roof_col)
    for ry in range(y0, y1 + 1, 3):
        c.rect("detail", x0, ry, x1, ry, dk)
        if ry + 1 <= y1:
            for rx in range(x0 + ((ry // 3) % 2) * 2, x1 + 1, 4):
                c.put("detail", rx, ry + 1, hi)
    c.rect("detail", x0, y0, x1, y0 + 1, hi)


def draw_building_shell(c: LayerCanvas, fid: str, view: str, wall_c: str, roof_c: str) -> None:
    wall_dk = shade(wall_c, 0.78)
    stone = "#7E8796FF"
    stone_dk = "#525A66FF"
    beam = "#5A381EFF"
    win = "#FFE88AFF"
    win_frame = "#4A2E16FF"
    ol = outline_of(wall_c)

    if view == "top":
        draw_tiled_roof(c, 3, 4, 28, 27, roof_c)
        c.rect("detail", 3, 15, 28, 16, shade(roof_c, 1.4))
        c.rect("detail", 22, 6, 25, 9, "#6E7480FF") # 煙突俯瞰
        c.rect("detail", 23, 7, 24, 8, "#252930FF")
        c.auto_outline("base", ol)
        return
    if view == "bottom":
        c.rect("base", 4, 4, 27, 27, stone_dk)
        c.box_outline("detail", 4, 4, 27, 27, "#2E333BFF")
        for gx in range(8, 26, 4):
            c.line("detail", gx, 5, gx, 26, "#454B57FF")
        for gy in range(8, 26, 4):
            c.line("detail", 5, gy, 26, gy, "#454B57FF")
        return

    # front / back / left / right
    if view in ("front", "back"):
        # 石垣基礎
        c.rect("base", 4, 25, 27, 29, stone)
        c.rect("detail", 4, 28, 27, 29, stone_dk)
        # 壁
        c.rect("base", 5, 13, 26, 24, wall_c if view == "front" else wall_dk)
        # 木の梁
        c.rect("detail", 5, 13, 5, 24, beam)
        c.rect("detail", 26, 13, 26, 24, beam)
        c.rect("detail", 5, 18, 26, 18, beam)
        # 切妻屋根
        draw_tiled_roof(c, 2, 7, 29, 13, roof_c)
        draw_tiled_roof(c, 5, 4, 26, 7, roof_c)
        draw_tiled_roof(c, 9, 2, 22, 4, roof_c)
        # 煙突
        if view == "back" or fid in ("house", "smithy"):
            cx0 = 21 if view == "front" else 8
            c.rect("base", cx0, 2, cx0 + 3, 7, "#6E7480FF")
            c.rect("detail", cx0 - 1, 1, cx0 + 4, 2, "#8B93A3FF")
        if view == "front":
            # 扉
            c.rect("detail", 13, 19, 18, 28, "#4A2A14FF")
            c.rect("detail", 14, 20, 17, 27, "#6E3F1EFF")
            c.put("detail", 17, 24, "#FFD85AFF")
            # 暖かい明かりの窓
            for wx in (7, 21):
                c.rect("detail", wx, 19, wx + 3, 22, win_frame)
                c.rect("detail", wx + 1, 20, wx + 2, 21, win)
        else:
            # 背面は小窓のみ
            c.rect("detail", 14, 15, 17, 17, win_frame)
            c.rect("detail", 15, 16, 16, 16, "#8AA8C9FF")
    else:
        # 側面
        c.rect("base", 7, 25, 24, 29, stone)
        c.rect("base", 8, 13, 23, 24, wall_dk)
        c.rect("detail", 8, 13, 8, 24, beam)
        c.rect("detail", 23, 13, 23, 24, beam)
        draw_tiled_roof(c, 5, 7, 26, 13, roof_c)
        draw_tiled_roof(c, 8, 3, 23, 7, roof_c)
        c.rect("detail", 14, 19, 17, 22, win_frame)
        c.rect("detail", 15, 20, 16, 21, win)

    # 施設ごとの固有アクセント（32×32だから一目で施設の違いが分かる！）
    if fid == "smithy" and view == "front":
        c.rect("detail", 6, 25, 11, 28, "#3B3E47FF") # 金床台
        c.rect("detail", 7, 24, 10, 25, "#9BA5B5FF")
        c.put("detail", 24, 26, "#FF6A28FF") # 炉の火
        c.put("detail", 25, 25, "#FFE055FF")
    elif fid == "shop" and view == "front":
        # 縞模様のオーニング（軒先テント）
        for ax in range(5, 27, 2):
            c.rect("detail", ax, 14, ax + 1, 16, "#FFFFFFEE" if (ax // 2) % 2 == 0 else "#E84838FF")
    elif fid == "barrack" and view == "front":
        c.rect("detail", 11, 14, 12, 18, "#E83848FF") # 旗
        c.rect("detail", 19, 14, 20, 18, "#3878E8FF")
    elif fid == "lumber" and view == "front":
        c.ellipse("detail", 8, 26, 2.5, 2.2, "#8A562CFF") # 積み丸太
        c.ellipse("detail", 8, 26, 1.3, 1.2, "#E8C08EFF")
        c.ellipse("detail", 23, 26, 2.5, 2.2, "#8A562CFF")
        c.ellipse("detail", 23, 26, 1.3, 1.2, "#E8C08EFF")
    c.auto_outline("base", ol)


def draw_facility(c: LayerCanvas, fid: str, view: str) -> None:
    main_c, acc_c = FAC_COLORS[fid]
    ol = outline_of(main_c)

    if fid in ("house", "lumber", "smithy", "shop", "barrack", "storage"):
        draw_building_shell(c, fid, view, main_c, acc_c)
        return

    if fid == "farm":
        # 木柵＋畝（うね）＋育った作物
        c.rect("base", 2, 4, 29, 27, acc_c)
        c.box_outline("detail", 2, 4, 29, 27, "#5C3D22FF")
        for ry in (7, 13, 19):
            c.rect("base", 4, ry, 27, ry + 3, "#6E4726FF")
            for cx in range(5, 27, 4):
                c.rect("detail", cx, ry, cx + 2, ry + 2, main_c)
                c.put("detail", cx + 1, ry, "#9CF578FF")
        if view == "front":
            c.rect("detail", 13, 25, 18, 28, "#D9A86CFF") # 入口
        c.auto_outline("base", "#3D2612FF")
        return

    if fid == "mine":
        # 岩山＋木枠坑口＋レール
        c.ellipse("base", 15.5, 17.5, 12.5, 11.5, main_c)
        c.rect("base", 4, 18, 27, 29, shade(main_c, 0.78))
        c.auto_outline("base", "#262B36FF")
        if view in ("front", "top"):
            c.rect("detail", 10, 14, 21, 29, "#151821FF")
            c.rect("detail", 9, 12, 22, 14, "#8A562CFF")
            c.rect("detail", 9, 12, 10, 29, "#6E4220FF")
            c.rect("detail", 21, 12, 22, 29, "#6E4220FF")
            # レール
            c.rect("detail", 12, 23, 13, 29, "#CBD5E6FF")
            c.rect("detail", 18, 23, 19, 29, "#CBD5E6FF")
        return

    if fid == "throne":
        # 赤絨毯＋金の王座
        c.rect("base", 4, 4, 27, 28, "#5A6270FF")
        c.rect("detail", 10, 5, 21, 28, acc_c)
        c.rect("detail", 11, 5, 11, 28, "#FFD85AFF")
        c.rect("detail", 20, 5, 20, 28, "#FFD85AFF")
        c.rect("detail", 9, 6, 22, 15, main_c)
        c.rect("detail", 11, 8, 20, 14, shade(main_c, 1.3))
        if view == "front":
            c.rect("detail", 13, 3, 18, 5, "#FFF088FF")
        c.auto_outline("base", "#2E2510FF")
        return

    if fid == "board":
        # クエスト掲示板（貼り紙付き）
        c.rect("base", 4, 6, 27, 21, acc_c)
        c.rect("detail", 6, 8, 25, 19, "#6B4524FF")
        for px, py in ((7, 9), (14, 9), (21, 10), (9, 14), (17, 14)):
            c.rect("detail", px, py, px + 3, py + 3, "#F5EFE0FF")
            c.put("detail", px + 1, py, "#E84838FF")
        c.rect("base", 6, 22, 9, 29, acc_c)
        c.rect("base", 22, 22, 25, 29, acc_c)
        c.auto_outline("base", "#3D2410FF")
        return

    # plaza（石畳円形広場＋王国紋章）
    c.rect("base", 2, 2, 29, 29, acc_c)
    c.ellipse("detail", 15.5, 15.5, 10.5, 10.5, main_c)
    c.ellipse("detail", 15.5, 15.5, 5.5, 5.5, "#FFE875FF")
    c.ellipse("detail", 15.5, 15.5, 2.5, 2.5, "#FFFFFFEE")
    c.auto_outline("base", ol)


def draw_tile(c: LayerCanvas, tid: str) -> None:
    if tid == "kingdom_grass_a":
        c.rect("base", 0, 0, 15, 15, "#2B5936FF")
        for x, y in ((2, 3), (7, 5), (12, 2), (4, 11), (10, 13)):
            c.put("detail", x, y, "#3E7A4CFF")
    elif tid == "kingdom_grass_b":
        c.rect("base", 0, 0, 15, 15, "#31633DFF")
        for x, y in ((3, 6), (9, 3), (13, 10), (6, 13)):
            c.put("detail", x, y, "#4B8F5CFF")
    elif tid == "kingdom_wall":
        c.rect("base", 0, 0, 15, 15, "#4E5766FF")
        c.rect("detail", 1, 1, 14, 5, "#687487FF")
        c.rect("detail", 0, 7, 15, 7, "#313742FF")
        c.rect("detail", 7, 0, 7, 7, "#313742FF")
        c.rect("detail", 3, 8, 3, 15, "#313742FF")
        c.rect("detail", 11, 8, 11, 15, "#313742FF")
    elif tid == "dungeon_floor_a":
        c.rect("base", 0, 0, 15, 15, "#3B342EFF")
        for x, y in ((2, 2), (10, 7), (5, 12)):
            c.put("detail", x, y, "#4D443CFF")
    elif tid == "dungeon_floor_b":
        c.rect("base", 0, 0, 15, 15, "#443C35FF")
        for x, y in ((4, 4), (12, 9), (7, 13)):
            c.put("detail", x, y, "#574D44FF")
    elif tid == "dungeon_wall":
        c.rect("base", 0, 0, 15, 15, "#252B3BFF")
        c.rect("detail", 2, 2, 13, 12, "#323A4FFF")
        c.box_outline("detail", 0, 0, 15, 15, "#151924FF")
    elif tid == "stairs_down":
        c.rect("base", 0, 0, 15, 15, "#1E2538FF")
        for i in range(4):
            c.rect("detail", 2 + i, 2 + i * 3, 13 - i, 3 + i * 3, shade("#7588B5FF", 1.15 - i * 0.2))
    elif tid == "stairs_up":
        c.rect("base", 0, 0, 15, 15, "#35495EFF")
        for i in range(4):
            c.rect("detail", 5 - i, 2 + i * 3, 10 + i, 3 + i * 3, shade("#9AEFFF", 1.15 - i * 0.15))
    elif tid == "dungeon_gate":
        c.rect("base", 0, 0, 15, 15, "#6E3F29FF")
        c.rect("detail", 3, 3, 12, 15, "#1B1626FF")
        c.box_outline("detail", 2, 2, 13, 15, "#E0B448FF")
    elif tid == "unknown_item":
        c.ellipse("base", 7.5, 8.0, 5.0, 5.0, "#BF8CF5FF")
        c.rect("detail", 6, 4, 9, 5, "#FFFFFFFF")
        c.rect("detail", 8, 6, 9, 7, "#FFFFFFFF")
        c.put("detail", 7, 8, "#FFFFFFFF")
        c.put("detail", 7, 10, "#FFFFFFFF")
        c.auto_outline("base", "#46236EFF")


def parse_and_verify_dted(png_path: Path, max_side: int, max_pixels: int) -> dict:
    data = png_path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise RuntimeError(f"Invalid PNG signature: {png_path}")
    pos = 8
    while pos + 8 <= len(data):
        length = struct.unpack(">I", data[pos : pos + 4])[0]
        ctype = data[pos + 4 : pos + 8]
        chunk_data = data[pos + 8 : pos + 8 + length]
        crc_expected = struct.unpack(">I", data[pos + 8 + length : pos + 12 + length])[0]
        crc_actual = zlib.crc32(ctype + chunk_data) & 0xFFFFFFFF
        if crc_actual != crc_expected:
            raise RuntimeError(f"CRC mismatch in {png_path} chunk {ctype!r}")
        if ctype == b"dtEd":
            info = json.loads(chunk_data.decode("utf-8"))
            w, h = int(info["width"]), int(info["height"])
            if info.get("format_version") != 1 or w > max_side or h > max_side or w * h > max_pixels:
                raise RuntimeError(f"dtEd policy violation in {png_path}: {info} (limit {max_side}x{max_side}={max_pixels})")
            return info
        pos += 12 + length
    raise RuntimeError(f"Missing dtEd chunk in {png_path}")


def run_pixel_cli(pixel_cli: str, args: list[str]) -> dict:
    cmd = [pixel_cli, "--json", "--max-memory-mib", "128", *args]
    res = subprocess.run(cmd, capture_output=True, text=True, check=False)
    if res.returncode != 0:
        raise RuntimeError(f"pixel-cli failed ({res.returncode}): {cmd}\nstdout={res.stdout}\nstderr={res.stderr}")
    return json.loads(res.stdout)


def build_one(job: tuple[str, Path, Path, LayerCanvas, bool]) -> str:
    pixel_cli, proj_path, out_png, canvas, keep_proj = job
    proj_path.parent.mkdir(parents=True, exist_ok=True)
    out_png.parent.mkdir(parents=True, exist_ok=True)
    batch_path = proj_path.with_suffix(".batch.json")
    batch_path.write_text(json.dumps({"version": 1, "operations": canvas.to_batch_ops()}, ensure_ascii=False), encoding="utf-8")

    run_pixel_cli(pixel_cli, ["-p", str(proj_path), "project", "new", "--resolution", str(canvas.w), str(canvas.h), "--force"])
    run_pixel_cli(pixel_cli, ["-p", str(proj_path), "batch", "apply", "--file", str(batch_path)])
    run_pixel_cli(pixel_cli, ["-p", str(proj_path), "project", "validate"])
    if out_png.exists():
        out_png.unlink()
    run_pixel_cli(pixel_cli, ["-p", str(proj_path), "export", "render", "--output", str(out_png)])
    parse_and_verify_dted(out_png, canvas.max_side, canvas.max_pixels)
    batch_path.unlink(missing_ok=True)
    if not keep_proj:
        proj_path.unlink(missing_ok=True)
    return str(out_png.relative_to(ROOT_DIR))


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--keep-projects-dir", type=Path, default=None, help="全アセットのJSON v2プロジェクト保存先")
    parser.add_argument("--workers", type=int, default=8)
    args = parser.parse_args()

    pixel_cli = shutil.which("pixel-cli") or str(Path.home() / ".local" / "bin" / "pixel-cli")
    if not Path(pixel_cli).exists():
        print(f"ERROR: pixel-cli not found at {pixel_cli}", file=sys.stderr)
        return 1

    work_dir = args.keep_projects_dir or Path(tempfile.mkdtemp(prefix="dot_build_work_"))
    keep_all = args.keep_projects_dir is not None
    jobs: list[tuple[str, Path, Path, LayerCanvas, bool]] = []

    # 1. 全ユニット 19種 × 6ビュー (16×16 = 256px)
    for uid, species, color_id in SLIME_UNITS:
        main_hex = COLOR_PAL[color_id]
        for view in VIEWS:
            c = LayerCanvas(16, 16, UNIT_MAX_SIDE, UNIT_MAX_PIXELS)
            draw_slime_body(c, view, main_hex, species)
            draw_slime_accessory(c, view, species, main_hex)
            if uid == "king_slime":
                SAMPLE_PROJECTS_DIR.mkdir(parents=True, exist_ok=True)
                proj = SAMPLE_PROJECTS_DIR / f"{view}.json"
                keep = True
            else:
                proj = work_dir / "units" / f"{uid}_{view}.json"
                keep = keep_all
            jobs.append((pixel_cli, proj, SPRITES_DIR / "units" / f"{uid}_{view}.png", c, keep))

    for uid in NON_SLIME_UNITS:
        for view in VIEWS:
            c = LayerCanvas(16, 16, UNIT_MAX_SIDE, UNIT_MAX_PIXELS)
            draw_non_slime(c, uid, view)
            jobs.append((pixel_cli, work_dir / "units" / f"{uid}_{view}.json", SPRITES_DIR / "units" / f"{uid}_{view}.png", c, keep_all))

    # 2. 全アイテム 14種 × 6ビュー (12×12 = 144px)
    for iid in ITEMS_META:
        for view in VIEWS:
            c = LayerCanvas(12, 12, UNIT_MAX_SIDE, UNIT_MAX_PIXELS)
            draw_item(c, iid, view)
            jobs.append((pixel_cli, work_dir / "items" / f"{iid}_{view}.json", SPRITES_DIR / "items" / f"{iid}_{view}.png", c, keep_all))

    # 3. 全施設・ランドマーク 11種 × 6ビュー (32×32 = 1024px)
    for fid in FAC_COLORS:
        for view in VIEWS:
            c = LayerCanvas(32, 32, FACILITY_MAX_SIDE, FACILITY_MAX_PIXELS)
            draw_facility(c, fid, view)
            jobs.append((pixel_cli, work_dir / "facilities" / f"{fid}_{view}.json", SPRITES_DIR / "facilities" / f"{fid}_{view}.png", c, keep_all))

    # 4. マップ地形タイル 10種 (16×16 = 256px)
    for tid in (
        "kingdom_grass_a", "kingdom_grass_b", "kingdom_wall",
        "dungeon_floor_a", "dungeon_floor_b", "dungeon_wall",
        "stairs_down", "stairs_up", "dungeon_gate", "unknown_item",
    ):
        c = LayerCanvas(16, 16, UNIT_MAX_SIDE, UNIT_MAX_PIXELS)
        draw_tile(c, tid)
        jobs.append((pixel_cli, work_dir / "tiles" / f"{tid}.json", SPRITES_DIR / "tiles" / f"{tid}.png", c, keep_all))

    print(f"Generating {len(jobs)} dtEd PNGs (units/tiles 16x16, items 12x12, facilities 32x32) via pixel-cli...")
    done = 0
    with ThreadPoolExecutor(max_workers=max(1, args.workers)) as ex:
        futs = [ex.submit(build_one, j) for j in jobs]
        for fut in as_completed(futs):
            fut.result()
            done += 1
    if not keep_all:
        shutil.rmtree(work_dir, ignore_errors=True)
    print(f"DONE: {done} sprites generated and verified with dtEd chunks.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
