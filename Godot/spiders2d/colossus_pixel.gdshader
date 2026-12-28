// 负岳蛛：图集上半是岩石部件，正下方半张图处是同一个部件的血肉，这里逐点挑一套。
// 槽位颜色由 colossus_look.gd 写：r 明暗，g 石甲还剩几成，b 石头 1 / 快炸开的石头 0.75 / 正在结壳 0.35（g 是结到几成）/ 血肉 0
shader_type canvas_item;
varying vec4 tint;

const vec3 GLOW = vec3(1.0, 0.62, 0.22);                                       // 腺体里的浆液

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// 不规则的石片：x 是这一片的编号（0～1），y 是离片与片的交界多远（点）
vec2 shard(vec2 at, float size) {
	vec2 cell = floor(at / size);
	float best = 99.0;
	float second = 99.0;
	float id = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 c = cell + vec2(float(x), float(y));
			float d = distance(at, (c + 0.15 + 0.7 * vec2(hash(c), hash(c + 7.3))) * size);
			if (d < best) {
				second = best;
				best = d;
				id = hash(c + 3.1);
			} else {
				second = min(second, d);
			}
		}
	}
	return vec2(id, second - best);
}

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec4 rock = texture(TEXTURE, UV);
	vec4 meat = texture(TEXTURE, UV + vec2(0.0, 0.5));
	bool stony = rock.a > 0.5;
	bool fleshy = meat.a > 0.5;
	bool bursting = tint.b > 0.5 && tint.b < 0.9;
	vec2 piece = shard(floor(UV / TEXTURE_PIXEL_SIZE / 2.0), bursting ? 9.0 : 14.0);                 // 图集放大过两倍，2 点合成品 1 点
	vec4 c = meat;
	if (tint.b > 0.5) {                                                        // 裹着石头：越挨打掉的石片越多
		c = rock;
		float worn = 1.0 - tint.g;
		bool crack = rock.r > rock.g * 1.6;                                      // 画出来的红色石缝；大片暗面不算缝，所以不看明暗
		bool rim = max(rock.r, rock.b) < 0.11;                                   // 外圈墨边不动，轮廓不碎
		bool gone = fleshy && piece.x < worn * 0.60;                             // 外面那截石山不零碎地掉，碎的时候整个没
		bool eye = rock.r > 0.6 && rock.b < rock.r * 0.55;
		if (stony && !rim && !eye && worn > 0.02) {
			if (bursting) {                                                     // 要炸了：浆液先从石缝里亮起来，再沿石片的交界越裂越宽
				if (crack || piece.y < worn * 2.6 - piece.x * 0.8) {
					c.rgb = piece.y < worn * 1.1 ? vec3(1.0, 0.86, 0.50) : GLOW;
				}
			} else if (gone) {
				c.rgb = piece.y < 1.3 ? vec3(0.10, 0.04, 0.05) : fleshy ? meat.rgb : vec3(0.24, 0.06, 0.05);
			}
		}
	} else if (tint.b > 0.2) {                                                 // 正在结壳：先糊一层浆液，再凝成石头；肉外面的那截（石山）最后长
		float when = fleshy ? piece.x * 0.70 : 0.62 + piece.x * 0.30;
		if (when < tint.g) {
			c = rock;
		} else if (fleshy && when < tint.g + 0.28) {
			float wet = floor(clamp(dot(meat.rgb, vec3(0.5, 0.4, 0.1)) * 2.2, 0.0, 1.0) * 4.0) / 4.0;
			c.rgb = mix(vec3(0.24, 0.13, 0.05), vec3(0.98, 0.76, 0.36), wet);
		}
	}
	if (c.a * tint.a < 0.5) {
		discard;
	}
	COLOR = vec4(c.rgb * tint.r, 1.0);
}
