// 剑气地面投影层（普通混合）：被高物层（cover_tex）挡住的部分挖掉
// UV 由 _draw_wave_shadows 按画布像素换算好传进来（不依赖 SCREEN_UV，CANVAS_ITEMS 拉伸下也对得上）
shader_type canvas_item;
uniform sampler2D cover_tex : filter_nearest, repeat_disable, hint_default_transparent;
uniform float cover_cut = 0.94;

void fragment() {
	float cov = texture(cover_tex, UV).a;
	COLOR.a *= 1.0 - cover_cut * cov;
}
