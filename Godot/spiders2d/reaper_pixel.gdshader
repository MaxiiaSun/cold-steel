// 葬刀蛛的部件：每个点非实心即空，颜色照搬色板。淡出不是变透明，而是由外往里收（贴图的透明度就是先后顺序）
shader_type canvas_item;
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec4 c = texture(TEXTURE, UV);
	if (c.a * tint.a < 0.5) {
		discard;
	}
	COLOR = vec4(c.rgb * tint.rgb, 1.0);
}
