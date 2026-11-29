// halb_sweep.gdshader —— 141 长戟横扫第 2、3 层: 撕裂带主体 + 前缘亮线(网格 = Cent3dVfx.gen_fan, UV.x 沿弧 0→1, UV.y 内缘 0 → 外缘 1)
// 分层设计: docs/studies/20261129-长戟-分层设计表.md · 参考研究: docs/studies/20261129-赵信横扫-参考研究.md
// 层内再分: 扫过的锋(prog)之后才显示 · 锋后按「离锋多远」变暗 · 外缘亮线(先灭) · 锋头一道横亮 · 从内缘往外溶解(溶解边发亮)
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

uniform sampler2D tex_ribbon : filter_linear;
uniform sampler2D tex_noise : repeat_enable, filter_linear;
uniform float prog = 0.0;     // 锋扫到哪(0→1.0, 沿扫的方向)
uniform float flip = 0.0;     // 1 = 从 UV.x 的 1 端往 0 端扫
uniform float dis = 0.0;      // 溶解(0→1)
uniform float rim = 1.0;      // 外缘亮线强度(比主体先灭)
uniform float fade = 1.0;
uniform vec3 col_body = vec3(0.42, 0.55, 0.78);
uniform vec3 col_edge = vec3(1.0, 0.98, 0.92);

void fragment() {
	float u = mix(UV.x, 1.0 - UV.x, flip);           // 沿扫的方向 0→1
	float age = prog - u;                              // 锋过去多远了(负 = 还没扫到)
	if (age < 0.0) {
		discard;
	}
	float rb = texture(tex_ribbon, vec2(u, 1.0 - UV.y)).a;   // 贴图 y=0 是外缘
	float nz = texture(tex_noise, vec2(u * 4.0, UV.y * 1.2)).a;
	float thr = nz * 0.4 + (1.0 - UV.y) * 0.6;       // 内缘阈值小 ⇒ 先溶
	if (dis > 0.0 && thr < dis) {
		discard;
	}
	float dedge = dis > 0.0 ? 1.0 - smoothstep(dis, dis + 0.08, thr) : 0.0;
	float trail = exp(-age * 2.6);                     // 离锋越远越暗(拖尾)
	float head = exp(-pow(age * 22.0, 2.0));           // 锋头横亮
	float edge = smoothstep(0.93, 0.975, UV.y) * (1.0 - smoothstep(0.985, 1.0, UV.y));
	float ends = smoothstep(0.0, 0.05, u);
	// 普通混合: 主体 = 半透明钢蓝(浅色地面上加法会发白成一张纸); 外缘亮线 / 锋头 / 溶解边往白里推、透明度拉高
	float hi = clamp(edge * rim * (0.45 + 0.55 * trail) * 1.3 + head * rb * 0.9 + dedge * rb * 0.18, 0.0, 1.0);
	vec3 c = mix(col_body, col_edge, hi);
	float a = rb * (0.30 + 0.32 * trail) + hi * 0.75;
	ALBEDO = c;
	ALPHA = clamp(a, 0.0, 0.95) * fade * ends;
}
