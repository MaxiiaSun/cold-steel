// 主角像素化第一步：每个点认出是什么材质、第几档明暗，写成编号（r 材质，g 明暗档，b 占了几成）。
// 一格 16 个样本投票选材质，不把相邻颜色混在一起；last 是上一帧的编号，差得不明显就沿用，边界上的点不来回跳。
shader_type canvas_item;
render_mode unshaded, blend_disabled;
uniform sampler2D model_tex : filter_nearest, repeat_disable;
uniform sampler2D last : filter_nearest, repeat_disable;
const int BLADE = 1;
const int RED = 2;
const int SKIN = 3;
const int BLUE = 4;
const int GRAY = 5;
const int CREAM = 6;
const int GOLD = 7;

int kind(vec4 c, out float v) {
	vec3 col = c.rgb / max(0.001, c.a);
	v = max(col.r, max(col.g, col.b));
	if (c.a < 0.5) return 0;
	if (col.b > 0.7 && col.g > 0.42 && col.b > col.r * 1.05) {
		v = col.r;                                                                 // 刀背深蓝、刀刃亮青，差在红色多少
		return BLADE;
	}
	if (col.r > 0.6 && col.b < col.r * 0.45 && col.g > col.r * 0.4) return GOLD;
	if (col.r > col.g * 1.32 && col.r > col.b * 1.26 && col.g < col.b * 1.36) return RED;
	if (col.r > col.b * 1.13 && col.r > col.g * 1.08 && v > 0.39) return SKIN;
	if (col.b > col.r * 1.22 && col.b > col.g * 1.12) return BLUE;
	return v > 0.42 ? CREAM : GRAY;
}

// 明暗档的分界
vec3 steps(int k) {
	if (k == BLADE) return vec3(0.46, 9.0, 9.0);
	if (k == RED) return vec3(0.36, 0.60, 9.0);
	if (k == SKIN) return vec3(0.56, 0.80, 9.0);
	if (k == BLUE) return vec3(0.27, 0.42, 9.0);
	if (k == GRAY) return vec3(0.115, 0.150, 0.180);                        // 头发、裤子：贴图几乎一个亮度，档位收在它真正的范围里
	if (k == CREAM) return vec3(0.58, 9.0, 9.0);
	if (k == GOLD) return vec3(0.80, 9.0, 9.0);
	return vec3(9.0);
}

void fragment() {
	ivec2 dot_at = ivec2(floor(UV * 80.0));
	vec3 before = texelFetch(last, dot_at, 0).rgb * 255.0;
	int was = int(before.r + 0.5);
	float votes[8];
	float sum[8];
	float many[8];
	for (int i = 0; i < 8; i++) {
		votes[i] = 0.0;
		sum[i] = 0.0;
		many[i] = 0.0;
	}
	for (int y = -2; y < 6; y++) {
		for (int x = -2; x < 6; x++) {
			float v;
			int k = kind(texelFetch(model_tex, clamp(dot_at * 4 + ivec2(x, y), ivec2(0), ivec2(319)), 0), v);
			bool own = x >= 0 && x < 4 && y >= 0 && y < 4;
			float w = own ? 2.0 : 1.0;                                              // 明暗参考周围一圈同材质的，成块、不撒点
			votes[k] += own ? 1.0 : 0.0;
			sum[k] += v * w;
			many[k] += w;
		}
	}
	float solid = 16.0 - votes[0];
	int best = 0;
	if (votes[BLADE] >= (was == BLADE ? 2.0 : 3.5)) {                              // 刀窄，占一点就算
		best = BLADE;
	} else if (solid >= (was > 0 ? 5.0 : 8.0)) {
		float top = -1.0;
		for (int i = 2; i < 8; i++) {
			float n = votes[i] + (i == was ? 2.5 : 0.0);
			if (votes[i] > 0.0 && n > top) {
				top = n;
				best = i;
			}
		}
	}
	int tone = 0;
	if (best > 0) {
		float v = sum[best] / many[best];
		vec3 cut = steps(best);
		if (best == was) {                                                        // 换档要多走一成
			int t = int(before.g + 0.5);
			cut *= mix(vec3(1.06), vec3(0.94), vec3(greaterThan(ivec3(t), ivec3(0, 1, 2))));
		}
		tone = v < cut.x ? 0 : v < cut.y ? 1 : v < cut.z ? 2 : 3;
	}
	COLOR = vec4(float(best) / 255.0, float(tone) / 255.0, solid / 255.0, 1.0);
}
