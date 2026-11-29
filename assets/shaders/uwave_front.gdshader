// uwave_front.gdshader —— 123 骷髅祭司【亡灵浪潮】第 3 层: 前缘鬼火带(贴地长条; UV.x 横向 0→1, UV.y 后 0 → 前 1)
// 横跨整整 200 码(= 判定宽), 火舌亮度高低跳动, 前沿最亮
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform sampler2D tex_noise : repeat_enable, filter_linear;
uniform float t = 0.0;
uniform float grow = 1.0;
uniform float fade = 1.0;
uniform vec3 col = vec3(0.45, 1.0, 0.92);

void fragment() {
	float side = abs(UV.x * 2.0 - 1.0);
	if (side > grow) {
		discard;
	}
	float n = texture(tex_noise, vec2(UV.x * 8.0, UV.y * 0.6 - t * 2.2)).a;
	float lip = smoothstep(0.0, 0.85, UV.y) * (1.0 - smoothstep(0.92, 1.0, UV.y));
	float ends = 1.0 - smoothstep(0.82, 1.0, side);
	float a = lip * (0.35 + 0.9 * n * n) * ends;
	ALBEDO = col * a * fade;
	ALPHA = 1.0;
}
