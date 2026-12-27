// 剑气发光层（加色）：在绘制矩形内按“画布局部像素”栅格量化成 pixel×pixel 的色块（像素化，和主角像素密度一致）
// + 被高物层（cover_tex）挡住时挖掉 + 整体渐隐 fade（撞硬材质/末尾消散）
// 注意：像素坐标一律由矩形自身的 UV/rect_origin 还原，不用 SCREEN_UV / SCREEN_PIXEL_SIZE——
//      PC 洞窟用 CANVAS_ITEMS 拉伸，渲染目标比画面内容大很多（如 1600×900 窗口 → 2400×1348），屏幕像素和画布像素对不上。
shader_type canvas_item;
render_mode blend_add, unshaded;

uniform sampler2D cover_tex : filter_nearest, repeat_disable, hint_default_transparent;  // 高物遮挡层（cavern.over_view）
uniform vec2 rect_origin = vec2(0.0);    // 目标矩形左上角（局部/画布像素，已对齐到 pixel 栅格）
uniform float rect_size = 2.0;           // 目标矩形边长（画布像素，偶数）
uniform vec2 cell_origin = vec2(0.0);    // 图集里这一格的 UV 原点
uniform vec2 cell_size = vec2(0.25, 0.5); // 图集里这一格的 UV 尺寸
uniform float pixel = 2.0;               // 1 个像素点占 pixel × pixel 画布像素
uniform float fade = 1.0;
uniform float cover_cut = 0.0;           // 0 = 不挖；0.94 = 被高物挡住的部分挖掉
uniform vec2 cover_uv_scale = vec2(1.0); // 1 / 画面内容像素尺寸（把画布像素换成高物层 UV）
uniform vec2 cover_origin_uv = vec2(0.0);// 局部原点在画面里的 UV 偏移（高物层是按整屏画的）

varying vec4 vcol;

void vertex() {
	vcol = COLOR;
}

void fragment() {
	vec2 uv01_in = (UV - cell_origin) / cell_size;                    // 本块矩形内的 0..1 坐标
	vec2 local_px = rect_origin + uv01_in * rect_size;                // 还原成画布局部像素坐标（纹理实际落点）
	vec2 block_center = (floor(local_px / pixel) + 0.5) * pixel;      // 像素块中心
	vec2 uv01 = (block_center - rect_origin) / rect_size;
	if (uv01.x < 0.0 || uv01.y < 0.0 || uv01.x >= 1.0 || uv01.y >= 1.0) {
		discard;
	}
	// 像素块在图集上盖住的面积里均匀取 4×4 个点做盒式平均：一块一个颜色，下采样不闪
	vec2 blk01 = vec2(pixel / rect_size);
	vec4 acc = vec4(0.0);
	for (int j = 0; j < 4; j++) {
		for (int i = 0; i < 4; i++) {
			vec2 f = (vec2(float(i), float(j)) + 0.5) / 4.0 - 0.5;
			vec4 c = texture(TEXTURE, cell_origin + (uv01 + f * blk01) * cell_size);
			acc += vec4(c.rgb * c.a, c.a);
		}
	}
	acc /= 16.0;
	vec3 rgb = acc.rgb / max(acc.a, 0.0001);
	float a = acc.a * fade * vcol.a;
	if (cover_cut > 0.0) {
		a *= 1.0 - cover_cut * texture(cover_tex, block_center * cover_uv_scale + cover_origin_uv).a;
	}
	COLOR = vec4(rgb, clamp(a, 0.0, 1.0));
}
