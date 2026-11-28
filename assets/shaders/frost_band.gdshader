// frost_band.gdshader —— 029 寒冰法杖冰道第 4 层: 冰面(网格 = FrostFissureVfx.gen_band, 贴地长条; UV.x 沿推进 0→1, UV.y 横向 0→1)
// 分层设计: docs/studies/20261128-寒冰法杖冰道-分段表.md
// 层内再分: 冰底色(噪声明暗) · 龟裂冰纹 · 两侧亮边 · 推进锋亮横线 · 锋后才显示 · 侵蚀融化(融化边发亮)
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

uniform sampler2D tex_ice : repeat_enable, filter_linear;
uniform sampler2D tex_noise : repeat_enable, filter_linear;
uniform float prog = 0.0;    // 推进到哪(0→1)
uniform float melt = 0.0;    // 融化(0→1)
uniform float fade = 1.0;
uniform float t = 0.0;
uniform float len_m = 12.0;
uniform float w_m = 4.3;
uniform vec3 col_base = vec3(0.30, 0.58, 0.92);
uniform vec3 col_hi = vec3(0.86, 0.97, 1.0);

void fragment() {
	float u = UV.x;
	float v = abs(UV.y * 2.0 - 1.0);
	vec2 tuv = vec2(u * len_m / w_m, UV.y) * 0.9;                    // 冰纹按真实长宽比平铺, 不拉伸
	float ice = texture(tex_ice, tuv).a;
	float nz = texture(tex_noise, tuv * 0.8 + vec2(t * 0.015, 0.0)).a;
	float rev = 1.0 - smoothstep(prog - 0.025, prog, u);              // 锋后才显示
	float soft = 1.0 - smoothstep(0.90, 1.0, v);
	float side = smoothstep(0.84, 0.92, v) * (1.0 - smoothstep(0.95, 1.0, v));
	float front = exp(-pow((u - prog) * len_m * 1.6, 2.0)) * step(prog, 0.995) * soft;
	float head = smoothstep(0.0, 0.04, u);                            // 起点不硬切
	float mz = texture(tex_noise, tuv * 1.3).a;
	if (melt > 0.0 && mz < melt) {
		discard;
	}
	float medge = (melt > 0.0) ? smoothstep(melt + 0.1, melt, mz) : 0.0;
	float fill = 0.22 + 0.22 * nz;
	vec3 c = mix(col_base, col_hi, clamp(ice * 0.8 + side + front + medge, 0.0, 1.0));
	float a = ((fill + ice * 0.5) * soft + side * 0.85) * rev * head + front * 0.9 + medge * 0.6 * rev;
	ALBEDO = c;
	ALPHA = clamp(a, 0.0, 0.95) * fade;
}
