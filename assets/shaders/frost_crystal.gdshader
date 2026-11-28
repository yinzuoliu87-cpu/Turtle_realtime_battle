// frost_crystal.gdshader —— 029 寒冰法杖冰道第 6 / 7 层: 3D 多面冰柱(网格 = FrostFissureVfx.gen_crystal, 每个面各自的法线 ⇒ 切面分明)
// 分层设计: docs/studies/20261128-寒冰法杖冰道-分段表.md
// 层内再分: 切面明暗(固定光向) · 底深顶浅的竖向渐变 · 受光切面高光 · 边缘菲涅尔亮边 · 顶端亮 · 侵蚀碎掉(噪声阈值 + 侵蚀边发光) · 顶出那一下的白闪
shader_type spatial;
render_mode unshaded, blend_mix, cull_back, depth_draw_always, shadows_disabled;

uniform sampler2D tex_noise : repeat_enable, filter_linear;
uniform float dis = 0.0;     // 0 完整 → 1 碎完
uniform float flash = 0.0;   // 顶出那一下的白
uniform vec3 col_deep = vec3(0.22, 0.46, 0.82);
uniform vec3 col_mid = vec3(0.55, 0.82, 1.0);
uniform vec3 col_hi = vec3(0.90, 0.98, 1.0);

varying vec3 wn;
varying float hy;

void vertex() {
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	hy = UV.y;
}

void fragment() {
	vec3 L = normalize(vec3(-0.45, 0.75, 0.5));
	float d = clamp(dot(wn, L) * 0.5 + 0.5, 0.0, 1.0);                  // 半兰伯特: 背光面不死黑
	float facet = fract(sin(dot(floor(wn * 6.0), vec3(12.9898, 78.233, 37.719))) * 43758.5453);   // 每个切面一点明度差, 读出多面
	vec3 c = mix(col_deep, col_mid, clamp(d * 0.9 + hy * 0.3 + (facet - 0.5) * 0.25, 0.0, 1.0));
	c = mix(c, col_hi, smoothstep(0.78, 0.98, d) * 0.85);          // 受光切面
	float fr = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 3.0);
	c += col_hi * fr * 0.8;                                           // 菲涅尔亮边
	c = mix(c, col_hi, smoothstep(0.82, 1.0, hy) * 0.55);             // 顶端亮
	float n = texture(tex_noise, UV * vec2(1.7, 2.3)).a;
	if (dis > 0.0 && n < dis) {
		discard;
	}
	float burn = (dis > 0.0) ? smoothstep(dis + 0.12, dis, n) : 0.0;  // 侵蚀边一圈发亮
	c = mix(c, col_hi * 1.3, burn);
	ALBEDO = c + vec3(flash);
	ALPHA = 1.0;
}
