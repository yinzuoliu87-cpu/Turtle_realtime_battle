// halb_scuff.gdshader —— 141 长戟横扫第 1 层: 地面扫痕(网格 = Cent3dVfx.gen_fan 贴地; UV.x 沿弧, UV.y 内 → 外)
// 普通混合压暗地面 + 一点冷光, 标出扫过的范围(参考研究: r_groundswipe)
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

uniform sampler2D tex_scuff : filter_linear;
uniform float prog = 0.0;
uniform float flip = 0.0;
uniform float fade = 1.0;
uniform vec3 col = vec3(0.20, 0.24, 0.32);

void fragment() {
	float u = mix(UV.x, 1.0 - UV.x, flip);
	if (u > prog) {
		discard;
	}
	float s = texture(tex_scuff, vec2(u, UV.y)).a;
	float rad = smoothstep(0.0, 0.25, UV.y) * (1.0 - smoothstep(0.92, 1.0, UV.y));
	ALBEDO = col;
	ALPHA = clamp(s * rad * 0.55 + rad * 0.10, 0.0, 0.8) * fade;
}
