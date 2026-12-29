#!/usr/bin/env python3
"""Hyper Dot Editor (pixel-cli) を用いた強制低画素ドット絵パイプライン。

最大画素数 256 (16×16) を強制し、RPGに必要な全6方向（前後左右上下）の
dtEdチャンク付きPNGとサンプルJSON v2プロジェクトを決定論的に生成する。
"""

from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import zlib

FORCED_MAX_SIDE = 16
FORCED_MAX_PIXELS = 256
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
    return rgba_to_hex((clamp8(r * 0.28 + 10), clamp8(g * 0.28 + 10), clamp8(b * 0.32 + 18), 255))


def blend_alpha(h: str, alpha: int) -> str:
    r, g, b, _ = hex_to_rgba(h)
    return rgba_to_hex((r, g, b, clamp8(alpha)))


class LayerCanvas:
    """16×16以内の強制低画素2レイヤー描画ヘルパー（pixel.paint命令へ変換）。"""

    def __init__(self, w: int, h: int) -> None:
        if w < 1 or h < 1 or w > FORCED_MAX_SIDE or h > FORCED_MAX_SIDE or w * h > FORCED_MAX_PIXELS:
            raise ValueError(
                f"強制ドット絵上限違反: {w}x{h}={w*h}px > {FORCED_MAX_PIXELS}px (辺上限{FORCED_MAX_SIDE})"
            )
        self.w = w
        self.h = h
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

    def to_batch_ops(self) -> list[dict]:
        ops: list[dict] = []
        for (x, y), col in sorted(self.base.items(), key=lambda kv: (kv[0][1], kv[0][0])):
            ops.append({"op": "pixel.paint", "x": x, "y": y, "color": col})
        ops.append({"op": "layer.add", "name": "detail"})
        for (x, y), col in sorted(self.detail.items(), key=lambda kv: (kv[0][1], kv[0][0])):
            ops.append({"op": "pixel.paint", "x": x, "y": y, "color": col})
        return ops


# ---------------------------------------------------------------------------
# スライム＆モンスター 19種 × 6面ビュー（16×16）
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


def draw_slime_body(c: LayerCanvas, view: str, main_hex: str, species: str) -> None:
    hi = shade(main_hex, 1.55)
    mid = main_hex
    dk = shade(main_hex, 0.72)
    ol = outline_of(main_hex)
    eye = "#111622FF"
    eye_hi = "#FFFFFFFF"
    cheek = shade(main_hex, 1.25)

    # ベース形状（方向ごとにシルエット・陰影・目を描き分け）
    if view == "top":
        c.ellipse("base", 7.5, 7.5, 5.2, 4.9, mid)
        c.ellipse("base", 6.5, 6.2, 3.1, 2.7, hi)
        c.ellipse("base", 8.8, 9.2, 2.5, 2.1, dk)
        c.put("base", 5, 4, "#FFFFFFFF")
        c.put("base", 6, 4, "#FFFFFFFF")
        c.auto_outline("base", ol)
    elif view == "bottom":
        c.ellipse("base", 7.5, 7.8, 5.3, 4.6, dk)
        c.ellipse("base", 7.5, 7.8, 3.9, 3.2, blend_alpha(mid, 230))
        c.ellipse("base", 7.5, 7.8, 2.1, 1.6, blend_alpha(ol, 180))
        c.put("base", 5, 6, mid)
        c.put("base", 9, 9, shade(main_hex, 0.55))
        c.auto_outline("base", ol)
    elif view in ("front", "back"):
        c.ellipse("base", 7.5, 10.1, 5.2, 3.8, mid)
        c.rect("base", 3, 10, 12, 13, mid)
        c.ellipse("base", 6.2, 8.6, 2.8, 2.0, hi)
        c.rect("base", 3, 12, 12, 13, dk)
        c.put("base", 5, 7, "#FFFFFFFF")
        c.put("base", 6, 7, hi)
        # 接地影ライン
        c.rect("base", 4, 14, 11, 14, blend_alpha(ol, 110))
        c.auto_outline("base", ol)
        if view == "front":
            c.rect("base", 5, 10, 5, 11, eye)
            c.rect("base", 10, 10, 10, 11, eye)
            c.put("base", 5, 10, eye_hi)
            c.put("base", 10, 10, eye_hi)
            c.put("base", 4, 11, cheek)
            c.put("base", 11, 11, cheek)
        else:
            # 背面は目を見せず、背中の縦ハイライトと陰影帯を描く
            c.rect("base", 6, 8, 9, 10, dk)
            c.put("base", 7, 7, hi)
    else:
        # left / right 横顔（非対称なぷるぷる尾付き、左上光源は維持）
        flip = view == "right"
        head_x = 9 if flip else 6
        tail_x = 3 if flip else 12
        c.ellipse("base", 7.8 if flip else 7.2, 10.2, 4.7, 3.6, mid)
        c.rect("base", 4 if flip else 3, 10, 12 if flip else 11, 13, mid)
        c.put("base", tail_x, 12, dk)
        c.put("base", tail_x + (-1 if flip else 1), 11, mid)
        c.ellipse("base", 6.2, 8.7, 2.3, 1.7, hi)
        c.rect("base", 4 if flip else 3, 12, 12 if flip else 11, 13, dk)
        c.put("base", 5, 7, "#FFFFFFFF")
        c.rect("base", 4, 14, 11, 14, blend_alpha(ol, 110))
        c.auto_outline("base", ol)
        ex = 10 if flip else 5
        c.rect("base", ex, 10, ex, 11, eye)
        c.put("base", ex, 10, eye_hi)
        c.put("base", ex + (1 if not flip else -1), 11, cheek)

    if species == "metal":
        # 金属光沢クローム反射バンド
        if view == "top":
            c.rect("detail", 4, 6, 11, 6, "#FFFFFFDD")
            c.rect("detail", 5, 9, 10, 9, "#708098FF")
        elif view == "bottom":
            c.ellipse("detail", 7.5, 7.8, 2.8, 2.2, "#DDE6F2AA")
        else:
            c.rect("detail", 5, 8, 9, 8, "#FFFFFFFF")
            c.rect("detail", 6, 11, 10, 11, "#6C7A90FF")
    elif species == "prism":
        # 多面体カットと虹色プリズム核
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
        g1, g2, g3, gem = "#FFF199FF", "#FFCF40FF", "#B57810FF", "#E83048FF"
        if view == "front":
            c.rect("detail", 4, 5, 11, 6, g2)
            c.rect("detail", 4, 6, 11, 6, g3)
            for px in (4, 7, 8, 11):
                c.put("detail", px, 3, g1)
                c.put("detail", px, 4, g2)
            c.put("detail", 7, 2, g1)
            c.put("detail", 8, 2, g1)
            c.put("detail", 7, 5, gem)
            c.put("detail", 8, 5, gem)
            c.auto_outline("detail", "#5C3A05FF")
        elif view == "back":
            c.rect("detail", 4, 5, 11, 6, g3)
            c.rect("detail", 5, 4, 10, 4, g2)
            for px in (4, 7, 8, 11):
                c.put("detail", px, 3, g2)
            c.auto_outline("detail", "#4A2E04FF")
        elif view in ("left", "right"):
            flip = view == "right"
            sx = 5 if flip else 4
            c.rect("detail", sx, 5, sx + 6, 6, g2)
            c.put("detail", sx + (5 if flip else 1), 3, g1)
            c.put("detail", sx + 3, 2, g1)
            c.put("detail", sx + 3, 4, g2)
            c.put("detail", sx + (1 if flip else 5), 3, g2)
            c.put("detail", sx + (5 if flip else 1), 5, gem)
            c.auto_outline("detail", "#5C3A05FF")
        elif view == "top":
            c.box_outline("detail", 5, 5, 10, 10, g2)
            c.put("detail", 5, 5, g1)
            c.put("detail", 10, 5, g1)
            c.put("detail", 5, 10, g3)
            c.put("detail", 10, 10, g3)
            c.put("detail", 7, 4, gem)
            c.put("detail", 8, 4, gem)
            c.auto_outline("detail", "#5C3A05FF")
        else:
            # bottom: 裏側に王冠の縁だけ小さく覗く
            c.rect("detail", 5, 2, 10, 2, blend_alpha(g3, 180))
            c.put("detail", 7, 1, blend_alpha(g2, 170))
            c.put("detail", 8, 1, blend_alpha(g2, 170))

    elif species == "normal":
        # 頭頂の若葉
        lg, dg = "#7DF060FF", "#2A8234FF"
        if view in ("front", "back"):
            c.rect("detail", 7, 5, 7, 6, dg)
            c.put("detail", 6, 4, lg)
            c.put("detail", 5, 4, lg)
            c.put("detail", 8, 4 if view == "front" else 3, lg)
            c.put("detail", 9, 3 if view == "front" else 4, dg)
        elif view in ("left", "right"):
            dx = -1 if view == "left" else 1
            c.put("detail", 7, 5, dg)
            c.put("detail", 7 + dx, 4, lg)
            c.put("detail", 7 + dx * 2, 3, lg)
            c.put("detail", 7 - dx, 4, dg)
        elif view == "top":
            c.ellipse("detail", 5.8, 6.2, 1.5, 1.0, lg)
            c.ellipse("detail", 9.2, 7.6, 1.5, 1.0, dg)
            c.put("detail", 7, 7, "#1F5E27FF")

    elif species == "carrier":
        # 運搬木枠・ベルト
        wood, wdk, strap = "#C98D52FF", "#7D4E23FF", "#F0CF68FF"
        if view == "front":
            c.rect("detail", 3, 11, 3, 12, wdk)
            c.rect("detail", 12, 11, 12, 12, wdk)
            c.rect("detail", 4, 12, 11, 12, strap)
            c.rect("detail", 7, 12, 8, 12, "#FFEFA0FF")
        elif view == "back":
            c.rect("detail", 4, 7, 11, 12, wood)
            c.box_outline("detail", 4, 7, 11, 12, wdk)
            c.rect("detail", 4, 9, 11, 9, strap)
        elif view == "left":
            c.rect("detail", 10, 7, 13, 12, wood)
            c.box_outline("detail", 10, 7, 13, 12, wdk)
            c.rect("detail", 6, 11, 10, 11, strap)
        elif view == "right":
            c.rect("detail", 2, 7, 5, 12, wood)
            c.box_outline("detail", 2, 7, 5, 12, wdk)
            c.rect("detail", 5, 11, 9, 11, strap)
        elif view == "top":
            c.rect("detail", 4, 9, 11, 12, wood)
            c.box_outline("detail", 4, 9, 11, 12, wdk)
        else:
            c.rect("detail", 5, 6, 10, 6, wdk)
            c.put("detail", 7, 6, strap)

    elif species == "warrior":
        # 騎士バイザー兜＋剣＆盾
        helm, blade, shield = "#D8E0EAFF", "#A8C8F5FF", "#C94A38FF"
        if view == "front":
            c.rect("detail", 4, 6, 11, 7, helm)
            c.rect("detail", 7, 3, 8, 5, "#FF7A38FF")
            c.rect("detail", 13, 6, 13, 12, blade)
            c.put("detail", 13, 11, "#D49B38FF")
            c.rect("detail", 1, 9, 3, 13, shield)
            c.put("detail", 2, 11, "#FFE37AFF")
        elif view == "back":
            c.rect("detail", 4, 6, 11, 8, "#8A95A5FF")
            c.rect("detail", 7, 3, 8, 6, "#CC4A20FF")
            c.rect("detail", 2, 6, 2, 12, blade)
            c.rect("detail", 12, 9, 14, 13, shield)
        elif view == "left":
            c.rect("detail", 3, 6, 9, 7, helm)
            c.rect("detail", 6, 3, 8, 5, "#FF7A38FF")
            c.rect("detail", 1, 7, 2, 12, blade)
            c.rect("detail", 9, 9, 11, 13, shield)
        elif view == "right":
            c.rect("detail", 6, 6, 12, 7, helm)
            c.rect("detail", 7, 3, 9, 5, "#FF7A38FF")
            c.rect("detail", 13, 7, 14, 12, blade)
            c.rect("detail", 4, 9, 6, 13, shield)
        elif view == "top":
            c.ellipse("detail", 7.5, 7.5, 3.0, 2.2, helm)
            c.rect("detail", 7, 4, 8, 10, "#FF7A38FF")
            c.rect("detail", 13, 6, 14, 10, blade)
            c.rect("detail", 1, 7, 2, 11, shield)
        else:
            c.rect("detail", 12, 7, 13, 9, "#D49B38FF")
            c.rect("detail", 2, 7, 3, 9, shield)

    elif species == "mage":
        # とんがり魔導帽（色に合わせて雷・氷・闇）
        hat = shade(main_hex, 0.55)
        brim = shade(main_hex, 1.35)
        if view in ("front", "back"):
            c.rect("detail", 3, 6, 12, 6, brim)
            c.rect("detail", 5, 4, 10, 5, hat)
            c.rect("detail", 6, 2, 9, 3, hat)
            c.put("detail", 8, 1, brim)
        elif view in ("left", "right"):
            tip = 10 if view == "left" else 5
            c.rect("detail", 3, 6, 12, 6, brim)
            c.rect("detail", 5, 4, 10, 5, hat)
            c.put("detail", tip - 1 if view == "left" else tip + 1, 3, hat)
            c.put("detail", tip, 2, brim)
        elif view == "top":
            c.ellipse("detail", 7.5, 7.5, 5.2, 5.0, hat)
            c.ellipse("detail", 7.5, 7.5, 3.0, 2.8, brim)
            c.put("detail", 7, 7, "#FFFFFFFF")
        else:
            c.ellipse("detail", 7.5, 7.8, 5.6, 4.9, blend_alpha(brim, 140))

    elif species == "healer":
        halo = "#FFF380FF"
        cross = "#45D878FF"
        if view in ("front", "back"):
            c.rect("detail", 5, 3, 10, 3, halo)
            c.put("detail", 4, 4, halo)
            c.put("detail", 11, 4, halo)
            if view == "front":
                c.rect("detail", 7, 7, 8, 9, cross)
                c.rect("detail", 6, 8, 9, 8, cross)
        elif view in ("left", "right"):
            c.rect("detail", 5, 3, 10, 3, halo)
            c.put("detail", 4, 4, halo)
            c.put("detail", 11, 4, halo)
        elif view == "top":
            c.box_outline("detail", 5, 5, 10, 10, halo)
            c.rect("detail", 7, 6, 8, 9, cross)
            c.rect("detail", 6, 7, 9, 8, cross)
        else:
            c.rect("detail", 7, 6, 8, 9, cross)
            c.rect("detail", 6, 7, 9, 8, cross)

    elif species == "royal_guard":
        cape, cape_dk = "#C93040FF", "#7D1A28FF"
        circlet = "#FFE170FF" if main_hex == COLOR_PAL["gold"] else "#A0F0FFFF"
        if view == "front":
            c.rect("detail", 4, 6, 11, 6, circlet)
            c.put("detail", 3, 5, circlet)
            c.put("detail", 12, 5, circlet)
            c.rect("detail", 2, 10, 2, 13, cape)
            c.rect("detail", 13, 10, 13, 13, cape)
        elif view == "back":
            c.rect("detail", 3, 8, 12, 13, cape)
            c.rect("detail", 3, 12, 12, 13, cape_dk)
            c.rect("detail", 4, 6, 11, 6, circlet)
        elif view == "left":
            c.rect("detail", 9, 8, 13, 13, cape)
            c.rect("detail", 4, 6, 10, 6, circlet)
        elif view == "right":
            c.rect("detail", 2, 8, 6, 13, cape)
            c.rect("detail", 5, 6, 11, 6, circlet)
        elif view == "top":
            c.rect("detail", 4, 9, 11, 13, cape)
            c.box_outline("detail", 5, 5, 10, 8, circlet)
        else:
            c.rect("detail", 4, 11, 11, 12, cape_dk)

    elif species == "prism":
        # 頭頂の結晶尖頭
        if view in ("front", "back", "left", "right"):
            c.put("detail", 7, 3, "#A8F5FFFF")
            c.put("detail", 8, 3, "#FFA8F5FF")
            c.rect("detail", 6, 4, 9, 5, "#FFFFFFFF")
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
        # abyss_lord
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
# アイテム 14種 × 6面ビュー（12×12 = 144px <= 256px）
# ---------------------------------------------------------------------------

ITEMS_META = {
    "seed": ("#A8D86BFF", "seed"),
    "herb": ("#55DF7BFF", "herb"),
    "branch": ("#B98552FF", "branch"),
    "stone": ("#9CA6B2FF", "stone"),
    "iron_ore": ("#7B8CA3FF", "ore"),
    "ice_crystal": ("#7DE2FFFF", "crystal"),
    "fire_ore": ("#FF7A48FF", "ore"),
    "big_log": ("#8A562CFF", "log"),
    "magic_crystal": ("#C97AFFFF", "crystal"),
    "royal_crest": ("#FFD85AFF", "crest"),
    "catalyst": ("#44E2D3FF", "flask"),
    "magic_alloy": ("#F4A2FFFF", "ingot"),
    "elixir_drop": ("#80FFEAFF", "drop"),
    "return_crystal": ("#6BE8FFFF", "crystal"),
}


def draw_item(c: LayerCanvas, item_id: str, view: str) -> None:
    col, shape = ITEMS_META[item_id]
    hi, dk, ol = shade(col, 1.45), shade(col, 0.7), outline_of(col)
    if shape == "seed":
        c.ellipse("base", 5.5, 6.0 if view != "top" else 5.5, 2.5 if view not in ("left", "right") else 2.0, 2.8, col)
        c.put("base", 5, 4, hi)
        if view == "back":
            c.put("base", 6, 7, dk)
    elif shape == "herb":
        c.rect("base", 5, 5, 6, 9, dk)
        c.ellipse("base", 3.5, 4.5, 1.8, 1.4, col)
        c.ellipse("base", 7.8, 4.5 if view != "right" else 3.5, 1.8, 1.4, hi)
    elif shape == "branch":
        if view in ("top", "bottom"):
            c.rect("base", 2, 5, 9, 6, col)
        elif view in ("left", "right"):
            c.rect("base", 4, 2, 6, 9, col)
        else:
            for i in range(7):
                c.put("base", 2 + i, 9 - i, col)
                c.put("base", 3 + i, 9 - i, dk)
    elif shape == "stone":
        c.ellipse("base", 5.5, 6.0, 3.6, 2.9 if view != "top" else 3.6, col)
        c.put("base", 4, 4, hi)
        c.rect("base", 4, 7, 7, 8, dk)
    elif shape == "ore":
        c.rect("base", 3, 4, 8, 8, dk)
        c.put("detail", 4, 4, hi)
        c.put("detail", 7, 5, col)
        c.put("detail", 5, 7, hi)
        if view == "back":
            c.put("detail", 6, 6, dk)
    elif shape == "crystal":
        c.rect("base", 4, 3, 7, 8, col)
        c.rect("base", 5, 1, 6, 2, hi)
        c.rect("base", 5, 9, 6, 10, dk)
        if view == "front":
            c.put("detail", 5, 4, "#FFFFFFFF")
        elif view == "top":
            c.rect("base", 4, 4, 7, 7, hi)
            c.put("detail", 5, 5, "#FFFFFFFF")
    elif shape == "log":
        if view in ("left", "right"):
            c.ellipse("base", 5.5, 6.0, 3.6, 3.6, col)
            c.ellipse("detail", 5.5, 6.0, 2.1, 2.1, "#E5B985FF")
        else:
            c.rect("base", 1, 4, 10, 8, col)
            c.rect("detail", 1, 4, 2, 8, "#E5B985FF")
    elif shape == "crest":
        c.rect("base", 3, 3, 8, 8, col)
        c.put("detail", 5, 2, hi)
        c.put("detail", 6, 2, hi)
        c.put("detail", 5, 5, "#E83048FF")
        c.put("detail", 6, 5, "#E83048FF")
    elif shape == "flask":
        c.rect("base", 5, 2, 6, 3, "#D8E6F0FF")
        c.ellipse("base", 5.5, 7.2, 3.0, 2.8, col)
        c.put("detail", 4, 6, "#FFFFFFFF")
    elif shape == "ingot":
        c.rect("base", 2, 5, 9, 8, col)
        c.rect("detail", 3, 4, 8, 5, hi)
    elif shape == "drop":
        c.ellipse("base", 5.5, 7.0, 2.8, 2.8, col)
        c.rect("base", 5, 3, 6, 5, hi)
        c.put("detail", 4, 6, "#FFFFFFFF")
    c.auto_outline("base", ol)


# ---------------------------------------------------------------------------
# 王国施設・ランドマーク 11種 × 6面ビュー（16×16）
# ---------------------------------------------------------------------------

FAC_COLORS = {
    "house": ("#D49A6A", "#B84C3E"),
    "farm": ("#67B855", "#8B6038"),
    "mine": ("#7C8899", "#464D59"),
    "lumber": ("#9B6B43", "#5C3D22"),
    "smithy": ("#C95B42", "#4B4E57"),
    "shop": ("#E2B842", "#3C6EA8"),
    "barrack": ("#5878C4", "#8D99AE"),
    "throne": ("#D9B036", "#9E2A3B"),
    "board": ("#6C84B8", "#8B5E34"),
    "storage": ("#8C6B47", "#B89B5E"),
    "plaza": ("#5294A6", "#B7C4D6"),
}


def draw_facility(c: LayerCanvas, fid: str, view: str) -> None:
    main_c, acc_c = FAC_COLORS[fid]
    ol = outline_of(main_c)
    if fid in ("house", "lumber", "smithy", "shop", "barrack", "storage"):
        if view == "top":
            c.rect("base", 2, 2, 13, 13, acc_c)
            c.rect("base", 3, 3, 12, 12, shade(acc_c, 1.25))
            c.rect("detail", 2, 7, 13, 8, shade(acc_c, 0.7))
        elif view == "bottom":
            c.rect("base", 2, 2, 13, 13, "#5F6673FF")
            c.box_outline("detail", 3, 3, 12, 12, "#393E47FF")
        elif view == "front":
            c.rect("base", 3, 6, 12, 13, main_c)
            c.rect("base", 1, 3, 14, 6, acc_c)
            c.rect("base", 3, 2, 12, 3, shade(acc_c, 1.2))
            c.rect("detail", 6, 9, 9, 13, "#3D2618FF")
            c.put("detail", 8, 11, "#FFD860FF")
            c.rect("detail", 4, 8, 5, 9, "#A8E6FFFF")
            c.rect("detail", 10, 8, 11, 9, "#A8E6FFFF")
        elif view == "back":
            c.rect("base", 3, 6, 12, 13, shade(main_c, 0.8))
            c.rect("base", 1, 3, 14, 6, shade(acc_c, 0.8))
            c.rect("base", 3, 2, 12, 3, acc_c)
            c.rect("detail", 10, 1, 11, 4, "#6C707AFF")
        else:
            c.rect("base", 4, 6, 11, 13, shade(main_c, 0.9))
            c.rect("base", 2, 3, 13, 6, acc_c)
            c.rect("detail", 7, 8, 8, 10, "#A8E6FFFF")
    elif fid == "farm":
        c.rect("base", 1, 1, 14, 14, acc_c)
        for row in (3, 7, 11):
            c.rect("detail", 2, row, 13, row + 1, main_c)
        if view == "front":
            c.rect("detail", 1, 13, 14, 14, "#B88450FF")
    elif fid == "mine":
        c.rect("base", 2, 3, 13, 13, main_c)
        if view in ("front", "top"):
            c.rect("detail", 5, 7, 10, 13, "#1C2029FF")
            c.rect("detail", 4, 6, 11, 6, "#8F5E34FF")
        elif view == "bottom":
            c.rect("detail", 3, 3, 12, 12, "#2A2F3BFF")
    elif fid == "throne":
        c.rect("base", 3, 3, 12, 13, acc_c)
        c.rect("detail", 5, 4, 10, 11, main_c)
        if view == "front":
            c.rect("detail", 6, 2, 9, 3, "#FFF088FF")
    elif fid == "board":
        c.rect("base", 2, 3, 13, 10, acc_c)
        c.rect("detail", 4, 5, 11, 8, "#F5EFE0FF")
        c.rect("base", 3, 11, 4, 14, acc_c)
        c.rect("base", 11, 11, 12, 14, acc_c)
    else:
        # plaza
        c.rect("base", 1, 1, 14, 14, acc_c)
        c.ellipse("detail", 7.5, 7.5, 4.5, 4.5, main_c)
        c.put("detail", 7, 7, "#FFE875FF")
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


def parse_and_verify_dted(png_path: Path) -> dict:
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
            if info.get("format_version") != 1 or w > FORCED_MAX_SIDE or h > FORCED_MAX_SIDE or w * h > FORCED_MAX_PIXELS:
                raise RuntimeError(f"dtEd policy violation in {png_path}: {info}")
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
    parse_and_verify_dted(out_png)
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

    # 1. 全ユニット 19種 × 6ビュー (16×16)
    for uid, species, color_id in SLIME_UNITS:
        main_hex = COLOR_PAL[color_id]
        for view in VIEWS:
            c = LayerCanvas(16, 16)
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
            c = LayerCanvas(16, 16)
            draw_non_slime(c, uid, view)
            jobs.append((pixel_cli, work_dir / "units" / f"{uid}_{view}.json", SPRITES_DIR / "units" / f"{uid}_{view}.png", c, keep_all))

    # 2. 全アイテム 14種 × 6ビュー (12×12)
    for iid in ITEMS_META:
        for view in VIEWS:
            c = LayerCanvas(12, 12)
            draw_item(c, iid, view)
            jobs.append((pixel_cli, work_dir / "items" / f"{iid}_{view}.json", SPRITES_DIR / "items" / f"{iid}_{view}.png", c, keep_all))

    # 3. 全施設・ランドマーク 11種 × 6ビュー (16×16)
    for fid in FAC_COLORS:
        for view in VIEWS:
            c = LayerCanvas(16, 16)
            draw_facility(c, fid, view)
            jobs.append((pixel_cli, work_dir / "facilities" / f"{fid}_{view}.json", SPRITES_DIR / "facilities" / f"{fid}_{view}.png", c, keep_all))

    # 4. マップ地形タイル 10種 (16×16)
    for tid in (
        "kingdom_grass_a", "kingdom_grass_b", "kingdom_wall",
        "dungeon_floor_a", "dungeon_floor_b", "dungeon_wall",
        "stairs_down", "stairs_up", "dungeon_gate", "unknown_item",
    ):
        c = LayerCanvas(16, 16)
        draw_tile(c, tid)
        jobs.append((pixel_cli, work_dir / "tiles" / f"{tid}.json", SPRITES_DIR / "tiles" / f"{tid}.png", c, keep_all))

    print(f"Generating {len(jobs)} forced low-res dtEd PNGs (max {FORCED_MAX_SIDE}x{FORCED_MAX_SIDE}={FORCED_MAX_PIXELS}px) via pixel-cli...")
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
