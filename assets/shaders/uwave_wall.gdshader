// uwave_wall.gdshader —— 123 骷髅祭司【亡灵浪潮】第 2 层: 浪墙主体(网格 = UndeadWaveVfx.gen_wall, 竖着的弧形面片; UV.x 横向 0→1, UV.y 地面 0 → 顶 1)
// 分层设计: docs/studies/20261129-亡灵浪潮-分层设计表.md · 参考研究: docs/studies/20261129-赫卡里姆暗影冲锋-参考研究.md
// 层内再分: 鬼火往上卷(两层噪声错速) · 火舌高度中间高两端低 · 底边亮线 · 底部白芯往上转青 · 两端收窄 · 从顶往下侵蚀消散(dis)
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform sampler2D tex_noise : repeat_enable, filter_linear;
uniform float t = 0.0;
uniform float grow = 1.0;     // 起手长出(0→1): 横向从中间往两边展开
uniform float dis = 0.0;      // 收尾侵蚀(0→1)
uniform float fade = 1.0;
uniform vec3 col_lo = vec3(0.80, 1.00, 0.97);
uniform vec3 col_hi = vec3(0.16, 0.75, 0.78);

void fragment() {
	float x = UV.x;
	float y = UV.y;
	float side = abs(x * 2.0 - 1.0);
	if (side > grow) {
		discard;
	}
	float n1 = texture(tex_noise, vec2(x * 3.0, y * 0.9 - t * 0.85)).a;
	float n2 = texture(tex_noise, vec2(x * 7.0 + 0.37, y * 1.6 - t * 1.6)).a;
	float n = n1 * 0.65 + n2 * 0.35;
	float h_cap = mix(1.0, 0.55, side * side);                  // 火舌高度: 中间高两端低
	float ye = y + (n - 0.5) * 0.5;
	float body = smoothstep(h_cap + 0.05, h_cap - 0.2, ye);
	// 火舌切口: 越往上越多被噪声切掉, 浪身读成一条条往上卷的鬼火
	float tongues = smoothstep(0.25 + 0.45 * y, 0.45 + 0.45 * y, n);
	float crest = smoothstep(h_cap - 0.28, h_cap - 0.08, ye) * body;   // 浪尖卷边: 最亮
	float ends = 1.0 - smoothstep(0.78, 1.0, side);
	float base = exp(-y * 10.0) * 0.6;                              // 贴地一道淡亮线
	float er = n * 0.7 + (1.0 - y) * 0.3;                           // 侵蚀阈值: 浪尖先没
	if (dis > 0.0 && er < dis) {
		discard;
	}
	float a = (body * tongues * (0.22 + 0.4 * n) + crest * 0.85 + base) * ends;
	vec3 c = mix(col_hi, col_lo, clamp(crest * 1.3 + base, 0.0, 1.0));
	ALBEDO = c * a * fade;
	ALPHA = 1.0;
}
