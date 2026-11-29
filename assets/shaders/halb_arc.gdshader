// halb_arc.gdshader —— 141 长戟横扫第 4 层: 戟尖轨迹细弧(网格 = Cent3dVfx.gen_fan 窄环; UV.x 沿弧 0→1)
// 比主体多留一会儿, 从起手那头往收招那头慢慢断掉(参考研究帧 001~007)
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform float prog = 0.0;     // 画到哪
uniform float tail = 0.0;     // 尾巴从哪断(0→1.2)
uniform float flip = 0.0;
uniform float fade = 1.0;
uniform vec3 col = vec3(0.92, 0.96, 1.0);

void fragment() {
	float u = mix(UV.x, 1.0 - UV.x, flip);
	if (u > prog) {
		discard;
	}
	float across = 1.0 - abs(UV.y * 2.0 - 1.0);
	float cut = smoothstep(tail, tail + 0.18, u);
	float ends = smoothstep(0.0, 0.06, u);
	ALBEDO = col * pow(across, 1.6) * cut * ends * fade * 1.3;
	ALPHA = 1.0;
}
