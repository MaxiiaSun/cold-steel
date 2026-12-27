// 长在岩面上的一颗颗小件（卵、菌瓣）：图集 8×4 格，不缩放，规矩同 card.gdshader。INSTANCE_CUSTOM.xy：图集里第几列、第几行；z：相位
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D tex : source_color, filter_nearest, repeat_disable;
uniform sampler2D nrm : filter_nearest, repeat_disable;
uniform vec3 tint : source_color = vec3(1.0);
uniform float gain = 0.9;
uniform float up_light = 0.3;
uniform float glow = 0.0;
uniform vec3 glow_color : source_color = vec3(1.0);
const vec2 GRID = vec2(8.0, 4.0);
varying flat vec3 pick;

void vertex() {
	pick = INSTANCE_CUSTOM.xyz;
}

void fragment() {
	vec2 cell = vec2(textureSize(tex, 0)) / GRID;
	vec2 uv = (floor(pick.xy + 0.5) * cell + floor(clamp(UV, 0.0, 0.9999) * cell) + 0.5) / vec2(textureSize(tex, 0));
	vec4 c = textureLod(tex, uv, 0.0);
	if (c.a < 0.5) {
		discard;
	}
	vec3 n = textureLod(nrm, uv, 0.0).rgb * 2.0 - 1.0;
	n = normalize(mix(n, vec3(0.0, 1.0, 0.25), up_light));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	ALBEDO = c.rgb * gain * tint;
	ROUGHNESS = 0.8;
	SPECULAR = 0.2;
	float lum = max(c.r, max(c.g, c.b));
	EMISSION = c.rgb * glow_color * glow * smoothstep(0.35, 0.95, lum) * (0.88 + 0.12 * sin(floor(TIME * 8.0) / 8.0 * 1.7 + pick.z * TAU));
}
