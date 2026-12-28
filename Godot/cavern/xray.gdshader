shader_type canvas_item;
// 高物遮挡 X 光层：只画「被身前高物挡住」的那部分敌人，统一输出白色半透明，
// 让被石头/柱子遮住的怪物位置仍然可辨，同时不再把完整彩色贴图画在摆件上面（图层错误）。
uniform sampler2D cover_tex : filter_linear, repeat_disable, hint_default_transparent;
uniform float xray_alpha = 0.55;

void fragment() {
	vec4 c = texture(TEXTURE, UV) * COLOR;
	float cov = texture(cover_tex, SCREEN_UV).a;
	// 只保留被高物盖住的像素（cov 来自高物层 over_view）
	float a = clamp(c.a * cov, 0.0, 1.0);
	COLOR = vec4(1.0, 1.0, 1.0, a * xray_alpha);
}
