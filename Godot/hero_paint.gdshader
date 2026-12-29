// 主角像素化第二步：编号上色。四周没有同色的孤点并进旁边，再描一圈墨边。
shader_type canvas_item;
render_mode unshaded, blend_disabled;
uniform vec4 blade_skin : source_color = vec4(1.0);
uniform vec2 eyes[2];                                                          // 两只眼睛在第几点，看不见时是负数
uniform sampler2D label : filter_nearest, repeat_disable;
const vec3 INK = vec3(0.074, 0.078, 0.14);
const ivec2 SIDE[4] = { ivec2(1, 0), ivec2(-1, 0), ivec2(0, 1), ivec2(0, -1) };

ivec3 at(ivec2 p) {
	if (p.x < 0 || p.y < 0 || p.x > 79 || p.y > 79) return ivec3(0);
	return ivec3(texelFetch(label, p, 0).rgb * 255.0 + 0.5);
}

ivec2 tidy(ivec2 p) {
	ivec2 me = at(p).xy;
	if (me.x < 2) return me;
	ivec2 best = me;
	int top = 0;
	bool stray = me.x == 2;                                                    // 红色只有围巾：旁边不到两点红的是贴图杂色
	if (stray) {
		int red = 0;
		for (int i = 0; i < 4; i++) red += at(p + SIDE[i]).x == 2 ? 1 : 0;
		stray = red < 2;
	}
	for (int i = 0; i < 4; i++) {
		ivec2 a = at(p + SIDE[i]).xy;
		if (a == me && !stray) return me;
		if (a.x < 2 || (stray && a.x == 2)) continue;
		int n = a.x == me.x ? 2 : 0;
		for (int j = 0; j < 4; j++) n += at(p + SIDE[j]).xy == a ? 2 : 0;
		if (n > top) {
			top = n;
			best = a;
		}
	}
	return best;
}

vec3 paint(ivec2 k) {
	if (k.x == 2) return k.y == 0 ? vec3(0.55, 0.08, 0.19) : k.y == 1 ? vec3(0.85, 0.13, 0.24) : vec3(0.99, 0.28, 0.36);
	if (k.x == 3) return k.y == 0 ? vec3(0.50, 0.29, 0.29) : k.y == 1 ? vec3(0.78, 0.50, 0.36) : vec3(0.98, 0.78, 0.54);
	if (k.x == 4) return k.y == 0 ? vec3(0.12, 0.22, 0.46) : k.y == 1 ? vec3(0.15, 0.37, 0.69) : vec3(0.23, 0.58, 0.86);
	if (k.x == 5) return k.y == 0 ? vec3(0.13, 0.14, 0.21) : k.y == 1 ? vec3(0.20, 0.21, 0.29) : k.y == 2 ? vec3(0.29, 0.31, 0.40) : vec3(0.41, 0.45, 0.55);
	if (k.x == 7) return k.y == 0 ? vec3(0.80, 0.44, 0.18) : vec3(0.98, 0.68, 0.28);
	return k.y == 0 ? vec3(0.60, 0.56, 0.55) : vec3(0.90, 0.84, 0.74);
}

void fragment() {
	ivec2 p = ivec2(floor(UV * 80.0));
	ivec2 k = tidy(p);
	COLOR = vec4(0.0);
	if (k.x == 1) {
		COLOR = vec4((k.y == 0 ? vec3(0.33, 0.64, 0.98) : vec3(0.78, 0.96, 1.0)) * blade_skin.rgb, 1.0);
	} else if ((k.x == 3 || k.x == 5 || k.x == 6) && (p == ivec2(eyes[0]) || p == ivec2(eyes[1]))) {
		COLOR = vec4(0.16, 0.13, 0.20, 1.0);
	} else if (k.x > 0) {
		COLOR = vec4(k.x == 5 && at(p).z < 12 ? INK : paint(k), 1.0);                             // 发梢只占半格：直接用墨色，留住一撮一撮的尖
	} else {
		for (int i = 0; i < 4; i++) {
			ivec3 a = at(p + SIDE[i]);
			if (a.x > 0 && a.z > 12) COLOR = vec4(INK, 1.0);
		}
	}
}
