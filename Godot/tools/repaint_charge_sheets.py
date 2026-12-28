"""蓄力 / 蓄力斩两张烘焙图集换成主角的新画法：和 hero_label / hero_paint 同一套颜色，并掉碎点。
用法（在 Godot/ 下）：python tools/repaint_charge_sheets.py assets/swordsman-charge-breath.png assets/swordsman-charge-slash.png
只认 armed_idle.gdshader 烘出来的旧颜色，已经换过的图会直接跳过；重新烘焙后再跑一遍即可。"""
import sys
import numpy as np
from PIL import Image

INK, BLADE, RED, SKIN, BLUE, GRAY, CREAM, GOLD = range(1, 9)
OLD = {(19, 20, 36): (INK, 0),
       (56, 156, 227): (BLADE, 0), (110, 199, 255): (BLADE, 0), (224, 250, 255): (BLADE, 1),
       (115, 23, 51): (RED, 0), (173, 23, 48): (RED, 0), (191, 36, 71): (RED, 1), (222, 33, 61): (RED, 1), (252, 66, 92): (RED, 2), (247, 66, 92): (RED, 2),
       (110, 64, 74): (SKIN, 0), (191, 120, 87): (SKIN, 1), (250, 199, 135): (SKIN, 2), (224, 191, 156): (CREAM, 1),
       (28, 46, 89): (BLUE, 0), (36, 74, 156): (BLUE, 1), (41, 107, 189): (BLUE, 2),
       (37, 41, 56): (GRAY, 0), (57, 60, 76): (GRAY, 1), (83, 87, 102): (GRAY, 2), (99, 115, 140): (GRAY, 3)}
NEW = {INK: [(.074, .078, .14)], BLADE: [(.33, .64, .98), (.78, .96, 1)],
       RED: [(.55, .08, .19), (.85, .13, .24), (.99, .28, .36)], SKIN: [(.50, .29, .29), (.78, .50, .36), (.98, .78, .54)],
       BLUE: [(.12, .22, .46), (.15, .37, .69), (.15, .37, .69)], GRAY: [(.13, .14, .21), (.20, .21, .29), (.29, .31, .40), (.41, .45, .55)],
       CREAM: [(.60, .56, .55), (.90, .84, .74)], GOLD: [(.80, .44, .18), (.98, .68, .28)]}
SIDE = ((0, 1), (0, -1), (1, 0), (-1, 0))


def near(a, d):
    """a 往 d 挪一格，越界补 0（一帧一帧处理，不会串到隔壁格）"""
    out = np.zeros_like(a)
    h, w = a.shape
    y, x = d
    out[max(0, -y):h - max(0, y), max(0, -x):w - max(0, x)] = a[max(0, y):h + min(0, y), max(0, x):w + min(0, x)]
    return out


def tidy(kind, tone):
    around = [near(kind, d) for d in SIDE]
    # 材质：四周没有同材质的点归到最多的那种；红色只有围巾，旁边不到两点红的也算杂色
    fix = kind.copy()
    for y, x in zip(*np.nonzero(kind > BLADE)):
        mine = [int(a[y, x]) for a in around]
        if mine.count(kind[y, x]) < (2 if kind[y, x] == RED else 1):
            pool = [k for k in mine if k > BLADE and k != kind[y, x]]
            if pool:
                fix[y, x] = max(pool, key=pool.count)
    kind = fix
    # 护手：挨着刀的橙色皮肤点
    blade = kind == BLADE
    by_blade = np.any([near(blade.astype(int), (y, x)) > 0 for y in range(-2, 3) for x in range(-2, 3)], axis=0)
    # 明暗：同材质 3×3 取平均，成块
    total, count = np.zeros(kind.shape), np.zeros(kind.shape)
    for y in (-1, 0, 1):
        for x in (-1, 0, 1):
            same = near(kind, (y, x)) == kind
            weight = 2 if x == y == 0 else 1
            total += same * near(tone, (y, x)) * weight
            count += same * weight
    flat = np.where(blade, tone, np.rint(total / count + (kind == GRAY) * .4).astype(int))         # 头发、裤子提半档，和实时画面一样亮
    guard = (kind == SKIN) & by_blade & (tone < 2)
    kind = np.where(guard, GOLD, kind)
    flat = np.where(guard, 1, flat)
    limit = np.array([0] + [len(NEW[k]) - 1 for k in range(1, 9)])
    return kind, np.minimum(flat, limit[kind])


for path in sys.argv[1:]:
    a = np.asarray(Image.open(path).convert("RGBA"))
    kind, tone = np.zeros(a.shape[:2], int), np.zeros(a.shape[:2], int)
    for c, (k, t) in OLD.items():
        m = (a[..., 3] > 0) & (a[..., :3] == c).all(-1)
        kind[m], tone[m] = k, t
    if ((a[..., 3] > 0) & (kind == 0)).any():
        print("跳过（不是旧颜色）", path)
        continue
    out = np.zeros_like(a)
    for y in range(0, a.shape[0], 80):
        for x in range(0, a.shape[1], 80):
            cell = slice(y, y + 80), slice(x, x + 80)
            k, t = tidy(kind[cell], tone[cell])
            for material, ramp in NEW.items():
                for i, c in enumerate(ramp):
                    out[cell][(k == material) & (t == i)] = [round(v * 255) for v in c] + [255]
    assert ((out[..., 3] > 0) == (a[..., 3] > 0)).all()
    Image.fromarray(out).save(path)
    print("完成", path)
