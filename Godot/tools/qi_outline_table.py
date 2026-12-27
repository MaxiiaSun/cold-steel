#!/usr/bin/env python3
"""剑气碰撞轮廓表生成器：从 assets/fx/qi3d/base_E.bin 逐帧实测月牙可见主体（alpha×max(rgb) >= 0.30 的最大连通块），
以贴图格中心（= 判定弧心，与 battlefield._wave_metrics 的 center 一致）为原点，按 10° 一档取最大可见半径，
左右镜像对称后写成 run.gd 的 QI_OUTLINE_RADII（单位：当前判定半径 R）。
用法：python3 tools/qi_outline_table.py [--overlay out.png]
"""
import sys
import numpy as np
from PIL import Image, ImageFilter, ImageDraw
from collections import deque

ATLAS = "assets/fx/qi3d/base_E.bin"
CELL = 320
# 320 画布像素 ↔ size = 3.316 R（battlefield: size = 640 * radius / 193）→ 1R = 320/3.316 = 96.5 贴图像素
PX_PER_R = 320.0 / (640.0 / 193.0)
THRESH = 0.30
ANGLES = list(range(0, 121, 10))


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
                        if 0 <= ny < 320 and 0 <= nx < 320 and M[ny, nx] and lab[ny, nx] == 0:
                            lab[ny, nx] = cur; q.append((ny, nx))
                if cnt > best[0]: best = (cnt, cur)
    return lab == best[1]


def build():
    im = Image.open(ATLAS).convert("RGBA")
    a = np.asarray(im).astype(np.float32) / 255.0
    ys, xs = np.mgrid[0:CELL, 0:CELL]
    ang = np.degrees(np.arctan2(ys - CELL / 2, xs - CELL / 2))
    r = np.hypot(xs - CELL / 2, ys - CELL / 2) / PX_PER_R
    table, cutoffs = [], []
    for idx in range(8):
        col, row = idx % 4, idx // 4
        cell = a[row * CELL:(row + 1) * CELL, col * CELL:(col + 1) * CELL]
        b = body_mask(cell)
        rowr = []
        for d in ANGLES:
            vals = []
            for dd in ([0] if d == 0 else [d, -d]):
                m = b & (ang >= dd - 5) & (ang < dd + 5)
                vals.append(float(r[m].max()) if m.any() else 0.0)
            rowr.append(round(sum(vals) / len(vals), 2))
        # 末尾骤降的空档（光点/杂散像素）不算月牙主体：保留到最后一段仍连续的档位
        k = len(rowr) - 1
        while k > 0 and rowr[k] < 0.12 * max(rowr[:k]):
            k -= 1
        cut = ANGLES[k]
        table.append(rowr[:k + 1])
        cutoffs.append(cut)
    return table, cutoffs


def gdscript(table, cutoffs):
    lines = ["const QI_OUTLINE_ANGLES := [0.0, 10.0, 20.0, 30.0, 40.0, 50.0, 60.0, 70.0, 80.0, 90.0, 100.0, 110.0, 120.0]  # 度，相对飞行方向，左右镜像",
             "const QI_OUTLINE_CUTOFF := %s  # 每帧月牙主体张角（度）" % str(cutoffs),
             "const QI_OUTLINE_RADII := ["]
    for row in table:
        lines.append("\t[" + ", ".join("%.2f" % v for v in row) + "],")
    lines.append("]")
    return "\n".join(lines)


if __name__ == "__main__":
    table, cutoffs = build()
    print(gdscript(table, cutoffs))
    if "--overlay" in sys.argv:
        out_path = sys.argv[sys.argv.index("--overlay") + 1]
        im = Image.open(ATLAS).convert("RGBA")
        a = np.asarray(im).astype(np.float32) / 255.0
        panels = []
        for idx in (0, 3, 5, 7):
            col, row = idx % 4, idx // 4
            cell = a[row * CELL:(row + 1) * CELL, col * CELL:(col + 1) * CELL]
            vis = cell[..., 3] * cell[..., :3].max(axis=2)
            panel = Image.fromarray(((vis >= 0.3) * 255).astype(np.uint8)).convert("RGB")
            d = ImageDraw.Draw(panel)
            pts = []
            for k in range(len(table[idx])):
                rad = table[idx][k] * PX_PER_R
                dg = ANGLES[k]
                for t in ([dg] if dg == 0 else [dg, -dg]):
                    pts.append((CELL / 2 + rad * np.cos(np.radians(t)), CELL / 2 + rad * np.sin(np.radians(t))))
            pts = [pts[0]] + pts[1::2] + pts[2::2][::-1]  # 0 → 上侧 → 下侧
            d.line(pts + [pts[0]], fill=(255, 70, 70), width=2)
            d.text((6, 6), "f%d cutoff=%d" % (idx, cutoffs[idx]), fill=(255, 220, 80))
            panels.append(panel)
        strip = Image.new("RGB", (CELL * 4, CELL))
        for i, p in enumerate(panels):
            strip.paste(p, (i * CELL, 0))
        strip.save(out_path)
        print("overlay saved:", out_path)
