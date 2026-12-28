#!/usr/bin/env python3
"""剑气碰撞轮廓表生成器（v2.00 八向分表）：
从 assets/fx/qi3d/base_<DIR>.bin（8 向图集，DIR = E/SE/S/SW/W/NW/N/NE，顺时针）逐帧实测月牙可见主体
（alpha×max(rgb) >= 0.30，形态学闭运算后取最大连通块），以贴图格中心（= 判定弧心 / 贴图中心，
与 battlefield._qi_wave_state 把格子中心摆在 to_screen(center) 一致）为原点，
在**贴图格/屏幕坐标**（0°=右，顺时针，y 向下）下按 10° 一档取该方向的最大可见半径，
写成 run.gd 的 QI_OUTLINE_DIRS[方向 8][帧 8][36 档]（单位：当前判定半径 R；1R = 96.5 贴图像素）。
不同朝向的月牙在 24° 俯角下形状不同（S/N 被压扁拉宽、SE/SW 倾斜），所以必须每个方向各测一份，
不能再拿 E 的表旋转 45° 充当别的方向。
用法：python3 tools/qi_outline_table.py [--overlay out.png]
"""
import math
import sys

import numpy as np
from PIL import Image, ImageFilter, ImageDraw
from collections import deque

DIR_NAMES = ["E", "SE", "S", "SW", "W", "NW", "N", "NE"]
CELL = 320
# 320 画布像素 ↔ size = 640*radius/193（battlefield）→ 1R = 320 / (640/193) = 96.5 贴图像素
PX_PER_R = 320.0 / (640.0 / 193.0)
THRESH = 0.30
BINS = 36
STEP_DEG = 360.0 / BINS
MIN_RADIUS = 0.04


def body_mask(cell):
    vis = cell[..., 3] * cell[..., :3].max(axis=2)
    m = Image.fromarray(((vis >= THRESH) * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(5)).filter(ImageFilter.MinFilter(5))
    M = np.asarray(m) > 0
    lab = np.zeros(M.shape, int); best = (0, 0); cur = 0
    for y in range(M.shape[0]):
        for x in range(M.shape[1]):
            if M[y, x] and lab[y, x] == 0:
                cur += 1; q = deque([(y, x)]); lab[y, x] = cur; cnt = 0
                while q:
                    cy, cx = q.popleft(); cnt += 1
                    for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                        ny, nx = cy + dy, cx + dx
                        if 0 <= ny < CELL and 0 <= nx < CELL and M[ny, nx] and lab[ny, nx] == 0:
                            lab[ny, nx] = cur; q.append((ny, nx))
                if cnt > best[0]: best = (cnt, cur)
    return lab == best[1]


def build():
    """返回 table[dir][frame][bin]，单位 R（贴图格坐标系，x 右 y 下）。"""
    ys, xs = np.mgrid[0:CELL, 0:CELL]
    ang = np.degrees(np.arctan2(ys - CELL / 2, xs - CELL / 2)) % 360.0
    r = np.hypot(xs - CELL / 2, ys - CELL / 2) / PX_PER_R
    table = []
    for name in DIR_NAMES:
        a = np.asarray(Image.open("assets/fx/qi3d/base_%s.bin" % name).convert("RGBA")).astype(np.float32) / 255.0
        dir_frames = []
        for idx in range(8):
            col, row = idx % 4, idx // 4
            cell = a[row * CELL:(row + 1) * CELL, col * CELL:(col + 1) * CELL]
            b = body_mask(cell)
            rr, aa = r[b], ang[b]
            bins = []
            for k in range(BINS):
                center = k * STEP_DEG
                diff = np.abs(((aa - center + 180.0) % 360.0) - 180.0)
                sel = diff <= STEP_DEG * 0.5
                v = float(rr[sel].max()) if sel.any() else MIN_RADIUS
                bins.append(round(max(MIN_RADIUS, v), 2))
            dir_frames.append(bins)
        table.append(dir_frames)
    return table


def gdscript(table):
    out = ["# 方向 0..7 = E, SE, S, SW, W, NW, NE（顺时针，与图集/屏幕罗盘一致）；每向 8 帧；每帧 36 档 10° 半径（单位 R，贴图格坐标 x 右 y 下）",
           "const QI_OUTLINE_DIRS := ["]
    for di, dir_frames in enumerate(table):
        out.append("\t[  # %s" % DIR_NAMES[di])
        for bins in dir_frames:
            out.append("\t\t[" + ", ".join("%.2f" % v for v in bins) + "],")
        out.append("\t],")
    out.append("]")
    return "\n".join(out)


if __name__ == "__main__":
    table = build()
    print(gdscript(table))
    if "--overlay" in sys.argv:
        out_path = sys.argv[sys.argv.index("--overlay") + 1]
        panels = []
        for di in range(8):
            a = np.asarray(Image.open("assets/fx/qi3d/base_%s.bin" % DIR_NAMES[di]).convert("RGBA")).astype(np.float32) / 255.0
            col, row = 3 % 4, 3 // 4
            cell = a[row * CELL:(row + 1) * CELL, col * CELL:(col + 1) * CELL]
            vis = cell[..., 3] * cell[..., :3].max(axis=2)
            panel = Image.fromarray(((vis >= THRESH) * 255).astype(np.uint8)).convert("RGB")
            d = ImageDraw.Draw(panel)
            pts = []
            for k in range(BINS):
                rad = table[di][3][k] * PX_PER_R
                pts.append((CELL / 2 + rad * math.cos(math.radians(k * STEP_DEG)),
                            CELL / 2 + rad * math.sin(math.radians(k * STEP_DEG))))
            d.line(pts + [pts[0]], fill=(255, 70, 70), width=2)
            d.text((6, 6), "%s f3" % DIR_NAMES[di], fill=(255, 220, 80))
            panels.append(panel)
        strip = Image.new("RGB", (CELL * 4, CELL * 2))
        for i, p in enumerate(panels):
            strip.paste(p, ((i % 4) * CELL, (i // 4) * CELL))
        strip.save(out_path)
        print("overlay saved:", out_path)