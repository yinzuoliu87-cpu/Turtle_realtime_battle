## 贴图生成器 (从 RealtimeBattle3DScene.gd 抽出·2026-07-19)
## 34个纯函数: 输入颜色/尺寸参数 → 输出 ImageTexture/GradientTexture2D, 零场景依赖。
## 各自的缓存变量随函数一起搬来(原来都只在自己的生成函数内使用)。
class_name VfxTex
extends RefCounted

## ── S3 逐帧直播「出处键」(方案书 docs/plans/20261019-服务器逐帧直播.md §2.4) ──
## 程序生成的贴图 / 网格没有 resource_path, 录流只能告诉手机「这是一张 W×H 的图」⇒ 手机画占位。
## 这里给生成出来的资源挂 meta `stream_gen` = [生成函数所在脚本, 静态函数名, 参数]: 录流把它原样发出去(StreamRecorder._ensure_gen),
## 手机按白名单(StreamMirror.gen_ok)调**同一个函数**现生成 —— 一份实现, 两端逐位相同, 几十字节代替整张像素。
## ★生成函数必须是**纯函数**: 只看参数(不读 battle / 相机 / 随机数 / 时钟), 否则手机生成的和服务器不是同一份。
const SELF := "res://scripts/util/vfx_textures.gd"


## 给资源挂出处键(已挂过的不再挂: 缓存的贴图每次调用都会经过这里)。`src` 缺省 = 本文件。返回原资源, 方便 `return tag(…)`。
## (2026-10-31 拿掉了第 5 个参数 `every`「每几步发一代」: 只有旧触手待机 15 Hz 用过, 新触手是固定网格, 零调用者。)
static func tag(r, fn: String, args: Array = [], src: String = SELF):
	if r is Resource and not (r as Resource).has_meta(&"stream_gen"):
		(r as Resource).set_meta(&"stream_gen", [src, fn, args])
	return r



## 一份空网格(每步重建的网格第一次画之前挂在节点上的那份): 也挂出处键, 录流就不会把它当成画不出来的占位。
static func gen_empty_mesh() -> ArrayMesh:
	return tag(ArrayMesh.new(), "gen_empty_mesh")


## 与 RealtimeBattle3DScene._world_pos 逐字同一个式子(静态生成函数里没有 battle: 战场中心与比例作参数传进来)。
static func wpos(center: Vector2, ws: float, pos: Vector2, height: float) -> Vector3:
	return Vector3((pos.x - center.x) * ws, height, (pos.y - center.y) * ws)


## 两点一条线(PRIMITIVE_LINES)。`with_col` = false 时不写顶点色(与「只加顶点」的原写法逐位相同)。
static func gen_line(a: Vector3, b: Vector3, ca: Color, cb: Color, mat: Material, with_col: bool = true) -> ImmediateMesh:
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINES, mat)
	if with_col:
		im.surface_set_color(ca)
	im.surface_add_vertex(a)
	if with_col:
		im.surface_set_color(cb)
	im.surface_add_vertex(b)
	im.surface_end()
	return tag(im, "gen_line", [a, b, ca, cb, mat, with_col])


## 一组三角形(顶点按 3 个一组), 统一顶点色。
static func gen_tris(verts: PackedVector3Array, col: Color, mat: Material) -> ImmediateMesh:
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES, mat)
	for v in verts:
		im.surface_set_color(col)
		im.surface_add_vertex(v)
	im.surface_end()
	return tag(im, "gen_tris", [verts, col, mat])


## 录流开着没有(StreamRecorder.start / finish 设)。`snap` 只在录流时干活: 本机对局不需要, 而读回网格数据在真显卡上要等 GPU。
static var recording := false

## **建一次、顶点少**的程序网格(几十到一两百个顶点): 建好之后把每个面整份「拍下来」当出处键(图元 / 顶点数组 / 面材质, 最多 4 个面),
##   手机按 `gen_arrays` 原样重建。一行接入, 不用改生成代码。
## ★每步重建、或者顶点多的网格**不许**用它(体积按顶点算): 写专门的纯函数 `gen_*` 传几个参数(例: BattleVfx.gen_bolt_line)。
## ★拍完以后不许再原地改这份网格(clear_surfaces 再画): 要改就新建一份再拍, 赋给节点(录流按网格对象判「换了没有」)。
static func snap(m: Mesh) -> Mesh:
	if not recording or m == null or m.has_meta(&"stream_gen"):
		return m
	var args: Array = []
	for si in range(mini(4, m.get_surface_count())):
		var d: Dictionary = RenderingServer.mesh_get_surface(m.get_rid(), si)
		args.append(int(d.get("primitive", Mesh.PRIMITIVE_TRIANGLES)))
		args.append(m.surface_get_arrays(si))
		args.append(m.surface_get_material(si))
	m.set_meta(&"stream_gen", [SELF, "gen_arrays", args])
	return m


## `snap` 拍下来的网格原样重建(参数按面排: 图元, 数组, 材质 × 至多 4 面; 材质是资源参数, 录流按 rid 发)。
static func gen_arrays(p0: int = -1, a0: Array = [], m0: Material = null, p1: int = -1, a1: Array = [], m1: Material = null,
		p2: int = -1, a2: Array = [], m2: Material = null, p3: int = -1, a3: Array = [], m3: Material = null) -> ArrayMesh:
	var am := ArrayMesh.new()
	var ps := [p0, p1, p2, p3]
	var arrs := [a0, a1, a2, a3]
	var ms := [m0, m1, m2, m3]
	for i in range(4):
		if int(ps[i]) < 0 or (arrs[i] as Array).is_empty():
			continue
		am.add_surface_from_arrays(int(ps[i]), arrs[i])
		if ms[i] != null:
			am.surface_set_material(am.get_surface_count() - 1, ms[i])
	return am

static var _tile_tex_cache: ImageTexture = null
static func _make_tile_texture() -> ImageTexture:   # 斜网格weave(菱形地砖) + tile内边框(格线), 灰度→材质albedo_color上色
	if _tile_tex_cache != null: return tag(_tile_tex_cache, "_make_tile_texture", [])
	var N := 32
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	for y in range(N):
		for x in range(N):
			var v := 1.0
			if (x + y) % 10 < 1 or (x - y + N) % 10 < 1:   # 双向斜线=菱形weave
				v = 1.18                                    # 亮部(#263056感)
			if x < 1 or x >= N - 1 or y < 1 or y >= N - 1:  # tile内边框=网格线
				v = 0.66
			img.set_pixel(x, y, Color(v, v, v, 1.0))
	_tile_tex_cache = ImageTexture.create_from_image(img)
	return tag(_tile_tex_cache, "_make_tile_texture", [])

# 龟蛋小图标(PK 条副条的行标签)。★程序生成而非复用现有素材 ——
# 用户铁律「不要复用素材」; 这么小的一个 UI 标签没必要去生成图片资源, 逐像素画即可。
# 画法: 蛋形 = 上窄下宽的椭圆(y 方向偏心), 壳色米黄 + 两点更暗的斑, 1px 深色描边。
static var _egg_icon_cache: ImageTexture = null
static func _make_egg_icon_texture() -> ImageTexture:
	if _egg_icon_cache != null: return tag(_egg_icon_cache, "_make_egg_icon_texture", [])
	var W := 12
	var H := 16
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	var shell := Color(0.949, 0.886, 0.769, 1.0)     # 壳色 #f2e2c4
	var spot := Color(0.788, 0.702, 0.545, 1.0)      # 斑点(略暗)
	var line := Color(0.16, 0.13, 0.10, 1.0)         # 描边
	for y in range(H):
		for x in range(W):
			# 蛋形: 归一到 [-1,1], 上半更瘦(ry 小) 下半更胖 → 经典蛋轮廓
			var nx := (float(x) + 0.5) / float(W) * 2.0 - 1.0
			var ny := (float(y) + 0.5) / float(H) * 2.0 - 1.0
			var rx: float = 0.72 + 0.24 * clampf(ny, 0.0, 1.0)   # 下半加宽
			var d: float = (nx * nx) / (rx * rx) + (ny * ny) / (0.98 * 0.98)
			if d > 1.0:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
			elif d > 0.72:
				img.set_pixel(x, y, line)                          # 边缘一圈描边
			elif (x == 4 and y == 6) or (x == 7 and y == 10) or (x == 3 and y == 11):
				img.set_pixel(x, y, spot)                          # 三点斑
			elif x == 4 and y >= 3 and y <= 5:
				img.set_pixel(x, y, Color(1.0, 0.98, 0.92, 1.0))   # 左上一道高光 → 小尺寸也读得出是【蛋】不是圆点
			else:
				img.set_pixel(x, y, shell)
	_egg_icon_cache = ImageTexture.create_from_image(img)
	return tag(_egg_icon_cache, "_make_egg_icon_texture", [])

static func _make_lightshaft_texture() -> ImageTexture:
	var w := 40; var h := 200
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in range(h):
		var vy: float = float(y) / float(h)                 # 0=顶(亮) 1=底(淡)
		var vfall: float = (1.0 - vy) * (1.0 - vy)
		for x in range(w):
			var hx: float = absf(float(x) / float(w - 1) * 2.0 - 1.0)
			var hfall: float = 1.0 - smoothstep(0.15, 1.0, hx)
			img.set_pixel(x, y, Color(0.62, 0.86, 1.0, vfall * hfall))
	return tag(ImageTexture.create_from_image(img), "_make_lightshaft_texture", [])

# 气泡贴图: 透明中空 + 亮环(泡壁) + 左上高光点 → 像真气泡不是实心发光球.
static func _make_bubble_texture() -> ImageTexture:
	var s := 32
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var cc: float = (s - 1) * 0.5
	for y in range(s):
		for x in range(s):
			var r: float = sqrt(pow((x - cc) / cc, 2.0) + pow((y - cc) / cc, 2.0))
			var rim: float = smoothstep(0.55, 0.86, r) * (1.0 - smoothstep(0.9, 1.03, r))   # 泡壁亮环
			var fill: float = (1.0 - smoothstep(0.0, 0.95, r)) * 0.08                        # 极淡内填
			var hr: float = sqrt(pow((x - cc * 0.62) / (cc * 0.3), 2.0) + pow((y - cc * 0.6) / (cc * 0.3), 2.0))
			var hl: float = (1.0 - smoothstep(0.0, 1.0, hr)) * 0.85                          # 左上高光点
			var a: float = clampf(maxf(maxf(rim * 0.85, fill), hl), 0.0, 1.0)
			img.set_pixel(x, y, Color(0.82, 0.93, 1.0, a))
	return tag(ImageTexture.create_from_image(img), "_make_bubble_texture", [])

# blob 影贴图: radial 渐变 中心黑→边缘透明 (优化: 中段加点过渡, 边缘更柔不硬切)
# 亮光晕贴图 (命中火花用): 白心→透明 (modulate 上色才会亮; blob 是黑的不能拿来当火花)
## ★#6修: 命中辉光/子弹用 GradientTexture2D radial 会露方角(角落 alpha≠0) → 改 Image 逐像素真圆(角=0).
## ★2026-10-11 全项目通读 A8: 原来每次调用都逐像素重建一张 96×96 并上传(海盗炮弹烟尾等每帧调, 28 处直调)。
##   结果只取决于常量 ⇒ 缓存一份共用(同文件 _blob/_tile 早就这么做)。调用方只拿来当贴图, 不改它。
static var _glow_tex_cache: ImageTexture = null
static func _make_glow_texture() -> ImageTexture:
	if _glow_tex_cache != null:
		return tag(_glow_tex_cache, "_make_glow_texture", [])
	var N := 96
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	var c := float(N - 1) / 2.0
	for y in range(N):
		for x in range(N):
			var d := Vector2(float(x) - c, float(y) - c).length() / c   # 0中心 → 1边缘
			var a := 0.0
			if d < 0.4:
				a = lerp(1.0, 0.7, d / 0.4)
			elif d < 0.75:
				a = lerp(0.7, 0.18, (d - 0.4) / 0.35)
			elif d < 1.0:
				a = lerp(0.18, 0.0, (d - 0.75) / 0.25)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	_glow_tex_cache = ImageTexture.create_from_image(img)
	return tag(_glow_tex_cache, "_make_glow_texture", [])

static var _blob_tex_cache: ImageTexture = null
static func _make_blob_texture() -> ImageTexture:   # Image真圆软影(角alpha=0不显方块, 替FILL_RADIAL方角bug); 黑底,modulate控浓度,缓存
	if _blob_tex_cache != null:
		return tag(_blob_tex_cache, "_make_blob_texture", [])
	var N := 128
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	var c := float(N - 1) / 2.0
	for y in range(N):
		for x in range(N):
			var d := Vector2(float(x) - c, float(y) - c).length() / c
			var a := 0.0
			if d < 1.0:
				a = 0.58 * pow(1.0 - d, 1.25)
			img.set_pixel(x, y, Color(0, 0, 0, a))
	_blob_tex_cache = ImageTexture.create_from_image(img)
	return tag(_blob_tex_cache, "_make_blob_texture", [])

# 接触核影贴图: 比 blob 更小更实的深核 (紧贴脚下盖立绘/地面交界 → 强化接地)
static func _make_contact_texture() -> GradientTexture2D:
	var grad := Gradient.new()
	grad.set_color(0, Color(0, 0, 0, 0.85))
	grad.add_point(0.5, Color(0, 0, 0, 0.6))
	grad.add_point(0.85, Color(0, 0, 0, 0.12))
	grad.set_color(1, Color(0, 0, 0, 0.0))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 96; gt.height = 96
	return gt

# 队伍环贴图: 队色 radial 软环 (占位; 商业版换贴图)
static var _ring_tex_cache: ImageTexture = null
static var _bolt_tex_cache: Dictionary = {}   # #6修: 子弹贴图按颜色缓存(Image 真圆, 避免每发 CPU 逐像素)
static func _make_ring_texture(_col: Color) -> ImageTexture:   # 共享技能环: **烤好的像素图**(白灰阶梯·硬 alpha), 由调用方 modulate 上色; 缓存
## ★★2026-09-11 换掉了原来的【逐像素现算软圆】。用户 2026-08-09 原话:
##   「**又是程序生成的环？哪个商业游戏是你这么做啊**」。
##   旧实现按公式复算的规格: RGB 1 色 / **半透明 4184 像素 / 全不透明 0 像素** /
##   alpha **148 种连续斜坡** / 峰值只有 **153/255** —— 同时踩「不是像素画」和「淡出病」,
##   而它封着全游戏 **187 处调用**。⇒ 换成 `tools/assetgen/gen_skillring.py` 烤的 96×96:
##   **4 色纯灰(R=G=B)/ 0 半透 / 六段能量弧带断口**, 几何(带心 0.82、半宽 0.18)一字未动。
##   ★峰值亮度由 `RealtimeBattle3DScene.RING_PEAK_A` 承接(1.0 → 0.6), 感知亮度与换前等价 ——
##     这一轮**不顺手把全游戏调亮**, 那是另一个决定。
	if _ring_tex_cache != null:
		return tag(_ring_tex_cache, "_make_ring_texture", [_col])
	var img: Image = (load("res://assets/sprites/vfx/skill-ring.png") as Texture2D).get_image()
	_ring_tex_cache = ImageTexture.create_from_image(img)
	return tag(_ring_tex_cache, "_make_ring_texture", [_col])

static var _star_tex_cache: ImageTexture = null
static func _make_star_texture() -> ImageTexture:   # 4尖火花星(眩晕圈用·黄白·中心亮+四轴尖); 缓存
	if _star_tex_cache != null:
		return tag(_star_tex_cache, "_make_star_texture", [])
	var N := 48
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := float(N - 1) / 2.0
	for y in range(N):
		for x in range(N):
			var dx: float = float(x) - c
			var dy: float = float(y) - c
			var ax: float = absf(dx) / c
			var ay: float = absf(dy) / c
			var r: float = sqrt(dx * dx + dy * dy) / c
			var hspk: float = maxf(0.0, 1.0 - ay / 0.18) * maxf(0.0, 1.0 - ax)   # 水平尖
			var vspk: float = maxf(0.0, 1.0 - ax / 0.18) * maxf(0.0, 1.0 - ay)   # 垂直尖
			var core: float = maxf(0.0, 1.0 - r * 2.6)                            # 中心亮核
			var a: float = clampf(maxf(core, maxf(hspk, vspk)), 0.0, 1.0)
			if a <= 0.02: continue
			img.set_pixel(x, y, Color(1.0, 0.94, 0.5, a))
	_star_tex_cache = ImageTexture.create_from_image(img)
	return tag(_star_tex_cache, "_make_star_texture", [])

static func _make_slash_texture(col: Color) -> ImageTexture:   # 斜劈斩弧: 一段新月弧(左上→右下), 亮核软边
	var S := 64
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var cx := float(S) * 0.5; var cy := float(S) * 0.5
	var R := float(S) * 0.42; var thick := float(S) * 0.1
	for y in range(S):
		for x in range(S):
			var dx := float(x) - cx; var dy := float(y) - cy
			var d := sqrt(dx * dx + dy * dy)
			if absf(d - R) > thick: continue
			var a := atan2(dy, dx)                       # 只画一段弧 (斜劈: -150°→30°, 左上→右下)
			if a < deg_to_rad(-150.0) or a > deg_to_rad(30.0): continue
			var edge := 1.0 - absf(d - R) / thick
			var taper := sin(PI * clampf((a - deg_to_rad(-150.0)) / deg_to_rad(180.0), 0.0, 1.0))   # 两端尖
			var c := col.lerp(Color(1, 1, 1), clampf(edge * 1.4, 0.0, 1.0) * 0.75)
			c.a = edge * edge * taper
			img.set_pixel(x, y, c)
	return tag(ImageTexture.create_from_image(img), "_make_slash_texture", [col])

static func _make_flyslash_texture(col: Color) -> ImageTexture:   # 飞斩剑气(彗星新月): 前刃凸面朝上(+Y=行进方向·配wisp_dir令尖朝目标)+白热芯+向后(下)渐隐拖尾
	var W := 72; var H := 128
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var cx := float(W) * 0.5
	var arc_cy := float(H) * 0.40          # 前刃圆心(取其"上冠"一段=凸面朝上)
	var R := float(H) * 0.33
	var thick := float(H) * 0.060
	var tail_top := arc_cy - R + thick     # 拖尾从前刃后缘起
	for y in range(H):
		for x in range(W):
			var dx := float(x) - cx
			var acc := Color(0, 0, 0, 0)
			# --- ① 前刃新月弧带(白热芯) ---
			var dyd := float(y) - arc_cy
			var d := sqrt(dx * dx + dyd * dyd)
			if absf(d - R) <= thick:
				var a := atan2(dyd, dx)     # 正上=-90°; 上冠 -142°..-38°
				if a >= deg_to_rad(-142.0) and a <= deg_to_rad(-38.0):
					var frac := clampf((a + deg_to_rad(142.0)) / deg_to_rad(104.0), 0.0, 1.0)
					var edge := 1.0 - absf(d - R) / thick
					var taper := sin(PI * frac)
					var cc := col.lerp(Color(1, 1, 1), clampf(edge * 1.8, 0.0, 1.0) * 0.92)
					acc = Color(cc.r, cc.g, cc.b, clampf(edge * edge * taper * 1.15, 0.0, 1.0))
			# --- ② 向后(图像下=-Y=行进反方向)渐隐锥形拖尾 ---
			if float(y) > tail_top:
				var tprog := clampf((float(y) - tail_top) / (float(H) - tail_top), 0.0, 1.0)
				var halfw := lerpf(float(W) * 0.16, 1.0, pow(tprog, 0.65))   # 宽根→尖尾
				var dxc := absf(dx)
				if dxc <= halfw:
					var lat := 1.0 - dxc / maxf(halfw, 0.001)
					var ta := lat * lat * (1.0 - tprog) * 0.55
					var tc := col.lerp(Color(1, 1, 1), 0.25)
					if ta > acc.a: acc = Color(tc.r, tc.g, tc.b, ta)
			if acc.a > 0.003:
				img.set_pixel(x, y, acc)
	return tag(ImageTexture.create_from_image(img), "_make_flyslash_texture", [col])

static func _make_sword_texture(col: Color) -> ImageTexture:   # 剑刃(尖指+X): 柄→刃身→尖
	var W := 56; var H := 14
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var cy := float(H - 1) / 2.0
	for x in range(W):
		var fx := float(x) / float(W - 1)
		var halfw: float = (1.0 - fx) / 0.15 * 4.0 if fx > 0.85 else (4.0 if fx > 0.2 else 2.0)
		for y in range(H):
			var dy := absf(float(y) - cy)
			if dy <= halfw:
				var edge := 1.0 - dy / maxf(0.6, halfw)
				var c := col.lerp(Color(1, 1, 1), clampf(edge * 1.5, 0.0, 1.0) * 0.85)
				c.a = clampf(edge + 0.35, 0.0, 1.0)
				img.set_pixel(x, y, c)
	return tag(ImageTexture.create_from_image(img), "_make_sword_texture", [col])

static func _make_qi_texture(col: Color) -> ImageTexture:   # 竖剑气: 竖向弯月能量刃(前凸/两端尖/亮核软光)
	var W := 34; var H := 88
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in range(H):
		var fy := float(y) / float(H - 1)
		var taper := sin(PI * fy)
		var cx := float(W) * 0.38 + 7.0 * sin(PI * fy)
		var thick := 5.0 * taper + 1.0
		for x in range(W):
			var dx := absf(float(x) - cx)
			if dx <= thick:
				var edge := 1.0 - dx / thick
				var c := col.lerp(Color(1, 1, 1), clampf(edge * 1.6, 0.0, 1.0) * 0.8)
				c.a = edge * edge * (0.35 + 0.65 * taper)
				img.set_pixel(x, y, c)
	return tag(ImageTexture.create_from_image(img), "_make_qi_texture", [col])

static func _make_vblade_texture(col: Color) -> ImageTexture:   # 竖剑刃(尖朝上): 尖→刃身→柄
	var W := 18; var H := 76
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var cx := float(W - 1) / 2.0
	for y in range(H):
		var fy := float(y) / float(H - 1)
		var halfw: float = fy / 0.12 * 5.0 if fy < 0.12 else (5.0 if fy < 0.8 else 2.5)
		for x in range(W):
			var dx := absf(float(x) - cx)
			if dx <= halfw:
				var edge := 1.0 - dx / maxf(0.6, halfw)
				var c := col.lerp(Color(1, 1, 1), clampf(edge * 1.5, 0.0, 1.0) * 0.85)
				c.a = clampf(edge + 0.35, 0.0, 1.0)
				img.set_pixel(x, y, c)
	return tag(ImageTexture.create_from_image(img), "_make_vblade_texture", [col])

## 处决铡刀(刃朝【下】): 上宽下窄的厚重刀身 + 底缘一条白热刃线 + 顶部握柄座。
## ★★为什么专门画一张而不是拿 `_make_vblade_texture` 翻个面(用户 2026-08-03 铁律
##   「素材不复用除非点名」): 剑刃是【细长对称】的兵器轮廓, 处决要的是**铡刀** ——
##   刀背厚、刃口在下、整体压迫感朝下。翻转剑刃会得到一个"倒插的剑", 语义不对。
## ★也不是"程序生成的圆敷衍"(用户 2026-08-06 的原话针对的是无含义圆环与白球):
##   这里画的是有明确形状语义的刀身轮廓。(旧的 `_make_slash_sheet` 已于 v0.19.353 删除 ——
##    011 的斩痕改成烤好的像素表 `assets/sprites/vfx/eq011-slash.png`。)
static func _make_cleaver_texture(col: Color) -> ImageTexture:
	var W := 40; var H := 64
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var cx := float(W - 1) / 2.0
	for y in range(H):
		var fy := float(y) / float(H - 1)          # 0=顶(柄) 1=底(刃)
		var halfw: float
		if fy < 0.14:
			halfw = 4.0                              # 柄座: 窄
		elif fy < 0.24:
			halfw = 4.0 + (fy - 0.14) / 0.10 * 12.0  # 肩: 张开
		else:
			halfw = 16.0 - (fy - 0.24) / 0.76 * 2.0  # 刀身: 略收, 保持厚重
		for x in range(W):
			var dx := absf(float(x) - cx)
			if dx > halfw:
				continue
			var c: Color
			if fy > 0.90:
				c = Color(1, 1, 1)                   # 刃口: 白热
				c.a = 1.0
			else:
				var shade := 0.55 + 0.45 * (1.0 - dx / maxf(1.0, halfw))   # 中间亮=金属高光
				c = col * shade
				c.a = clampf(0.80 + shade * 0.2, 0.0, 1.0)
			img.set_pixel(x, y, c)
	return tag(ImageTexture.create_from_image(img), "_make_cleaver_texture", [col])


## 处决碎片: 不规则多边碎块(轮廓崩裂用)。seed_i 换形状, 六种循环。
## ★★不用圆/方块: 用户明确反对无含义的圆。碎块要有【尖角】才读得出"碎裂"。
static func _make_shard_texture(col: Color, seed_i: int) -> ImageTexture:
	var S := 14
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var k := seed_i % 6
	var cx := float(S - 1) / 2.0
	var cy := float(S - 1) / 2.0
	# 六个预置的不规则三角/四边形(顶点角度 + 半径), 保证每片形状不同且都有尖角
	var angs := [[0.2, 2.1, 4.3], [0.9, 2.8, 5.0], [0.0, 1.6, 3.0, 4.6],
				 [0.5, 2.4, 4.9], [1.2, 3.1, 5.4], [0.3, 1.9, 3.4, 5.2]]
	var rads := [[6.5, 5.0, 6.0], [6.0, 6.5, 4.5], [5.5, 6.5, 5.0, 6.0],
				 [6.5, 4.5, 6.0], [5.0, 6.5, 5.5], [6.0, 5.0, 6.5, 4.5]]
	var va: Array = angs[k]
	var vr: Array = rads[k]
	var pts: Array = []
	for i in range(va.size()):
		pts.append(Vector2(cx + cos(float(va[i])) * float(vr[i]), cy + sin(float(va[i])) * float(vr[i])))
	for y in range(S):
		for x in range(S):
			var p := Vector2(float(x), float(y))
			var inside := true
			for i in range(pts.size()):
				var a2: Vector2 = pts[i]
				var b2: Vector2 = pts[(i + 1) % pts.size()]
				if (b2 - a2).cross(p - a2) < 0.0:
					inside = false
					break
			if not inside:
				continue
			var d := p.distance_to(Vector2(cx, cy))
			var c := col.lerp(Color(1, 1, 1), clampf(1.0 - d / 7.0, 0.0, 1.0) * 0.5)
			c.a = 1.0
			img.set_pixel(x, y, c)
	return tag(ImageTexture.create_from_image(img), "_make_shard_texture", [col, seed_i])


## 糖粒(菱形方糖·带斜条纹与高光): 糖果龟【甜蜜掠夺】把生命抽成一颗颗糖粒飞走。
## ★★为什么专门画: 原来用的是 `_glow_bb`(发光公告板)= **一堆圆光球** ——
##   用户 2026-08-06 明确反对"程序生成的圆敷衍"。圆球没有语义, 读不出"糖"也读不出"被抽走";
##   菱形糖块 + 条纹是**糖果的形状语言**, 一眼认得出。
## ★也不复用 `candy-burst.png` —— 那是普攻爆开的糖花, 语义是"炸开"不是"被抽走"
##   (用户铁律: 素材不复用除非点名)。
static func _make_candy_bit_texture(col: Color) -> ImageTexture:
	var S := 16
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := float(S - 1) / 2.0
	for y in range(S):
		for x in range(S):
			## 菱形: |dx| + |dy| <= r  (曼哈顿距离 = 方糖立起来的轮廓)
			var dx := absf(float(x) - c)
			var dy := absf(float(y) - c)
			var m := dx + dy
			if m > 6.6:
				continue
			var edge := clampf(1.0 - m / 6.6, 0.0, 1.0)
			## 斜条纹(糖果纹): 沿 x+y 方向每 4 px 一道亮带
			var stripe: float = 1.0 if int((x + y) / 3.0) % 2 == 0 else 0.72
			var cc := col * stripe
			## 左上角高光: 让它看着是【硬糖】不是软光斑
			if dx < 2.5 and float(y) < c - 1.0:
				cc = cc.lerp(Color(1, 1, 1), 0.75)
			cc.a = clampf(0.35 + edge * 0.9, 0.0, 1.0)
			img.set_pixel(x, y, cc)
	return tag(ImageTexture.create_from_image(img), "_make_candy_bit_texture", [col])


static func _make_bladewall_texture(col: Color) -> ImageTexture:   # 阔剑007剑气墙: 宽幅浅新月(凸刃朝上=纹理+Y=行进方向·配wisp_dir朝向)·白蓝亮刃+向后短拖
	var W := 132; var H := 80
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var cx := float(W) * 0.5
	var cy := float(H) * 1.42          # 圆心落下方外 → 可见宽浅顶弧(凸面朝上=行进方向)
	var R := float(H) * 1.30
	var thick := float(H) * 0.20       # 更厚的刃带(读成"墙")
	var tail_top := cy - R + thick
	for y in range(H):
		for x in range(W):
			var dx := float(x) - cx
			var acc := Color(0, 0, 0, 0)
			var dyd := float(y) - cy
			var d := sqrt(dx * dx + dyd * dyd)
			if absf(d - R) <= thick:
				var a := atan2(dyd, dx)     # 正上=-90°; 宽弧 -150°..-30°
				if a >= deg_to_rad(-150.0) and a <= deg_to_rad(-30.0):
					var frac := clampf((a + deg_to_rad(150.0)) / deg_to_rad(120.0), 0.0, 1.0)
					var edge := 1.0 - absf(d - R) / thick
					var taper := sin(PI * frac)
					var cc := col.lerp(Color(1, 1, 1), pow(clampf(edge, 0.0, 1.0), 2.4) * 0.8)   # 仅band中心一条细芯白热·刃身留赤金本色(不再整条发白)
					acc = Color(cc.r, cc.g, cc.b, clampf(edge * edge * taper * 1.3, 0.0, 1.0))
			if float(y) > tail_top:          # 向后(下)能量填充体 → 读成"剑气墙"不是一条线
				var tprog := clampf((float(y) - tail_top) / (float(H) - tail_top), 0.0, 1.0)
				var halfw := lerpf(float(W) * 0.46, float(W) * 0.06, pow(tprog, 0.65))
				if absf(dx) <= halfw:
					var lat := 1.0 - absf(dx) / maxf(halfw, 0.001)
					var ta := lat * (1.0 - tprog) * 0.6
					var tc := col.lerp(Color(1, 1, 1), 0.35)
					if ta > acc.a: acc = Color(tc.r, tc.g, tc.b, ta)
			if acc.a > 0.003:
				img.set_pixel(x, y, acc)
	return tag(ImageTexture.create_from_image(img), "_make_bladewall_texture", [col])

static func _make_shellhalf_texture() -> ImageTexture:   # 守护贝壳018: **烤好的像素半壳**(玉青壳身+壳沟+奶金壳缘+深描边)
## ★★2026-09-11 换掉逐像素现算。从 Godot 导出真产物量过: 原来是 76×42 / **706 色** / 159 半透 ——
##   形状是认真画的(半穹顶/放射壳沟/奶金缘/描边, 全部保留), 坏在**颜色是连续插值**出来的。
##   现在由 `tools/assetgen/blender_shellguard.py` 烤成 **6 色 / 0 半透**, 尺寸 76×42 一字未动
##   ⇒ 调用点的 pixel_size 换算不用改。
	var img: Image = (load("res://assets/sprites/vfx/shell-guard.png") as Texture2D).get_image()
	return tag(ImageTexture.create_from_image(img), "_make_shellhalf_texture", [])

static func _make_coralspike_texture() -> ImageTexture:   # 珊瑚尖刺: 锯齿珊瑚橙尖刺(尖朝上=纹理+Y=行进方向·配wisp_dir)·浅珊瑚白尖
	var W := 44; var H := 78
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var coral := Color(1.0, 0.44, 0.32)
	var coral2 := Color(1.0, 0.74, 0.62)
	for y in range(H):
		var ty := float(y) / float(H - 1)          # 0=尖(上) 1=根(下)
		var halfw := lerpf(0.5, float(W) * 0.30, pow(ty, 0.85)) * (1.0 + 0.20 * sin(ty * 24.0))   # 尖→宽 + 锯齿边
		for x in range(W):
			var dxl := absf(float(x) - float(W) * 0.5)
			if dxl > halfw: continue
			var lat := 1.0 - dxl / maxf(halfw, 0.001)
			var tipmix := clampf((0.42 - ty) / 0.42, 0.0, 1.0)
			var c := coral.lerp(coral2, tipmix * 0.75).lerp(Color(1, 1, 1), tipmix * 0.3)
			var a := clampf(lat * 1.4, 0.0, 1.0) * clampf(1.12 - ty * 0.28, 0.0, 1.0)
			if a > img.get_pixel(x, y).a:
				img.set_pixel(x, y, Color(c.r, c.g, c.b, a))
	return tag(ImageTexture.create_from_image(img), "_make_coralspike_texture", [])

# 霰弹弹珠: 一颗小铅丸从muzzle沿扇形方向喷出+淡出(霰弹散射, 一次喷一片)
static func _make_pellet_texture() -> ImageTexture:   # 小圆金属铅丸: 亮心+硬边圆
	var S := 16
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := float(S - 1) / 2.0
	for y in range(S):
		for x in range(S):
			var d := Vector2(float(x) - c, float(y) - c).length()
			if d <= c - 0.5:
				var t := d / c
				var a := 1.0 if t < 0.82 else clampf((1.0 - t) / 0.18, 0.0, 1.0)
				var br := clampf(1.25 - t * 0.85, 0.45, 1.0)
				img.set_pixel(x, y, Color(1.0 * br, 0.9 * br, 0.5 * br, a))
	return tag(ImageTexture.create_from_image(img), "_make_pellet_texture", [])

# 尖尖能量波弹道贴图 (程序画: 透镜状两端尖, 白核+col边, 按伤害色上色)
static func _make_wave_texture(col: Color) -> ImageTexture:
	var W := 52
	var H := 20
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var cy := float(H - 1) / 2.0
	for x in range(W):
		var fx := float(x) / float(W - 1)
		var half := (float(H) / 2.0 - 0.5) * sin(PI * fx)   # 透镜: 两端尖中间宽
		if half < 0.4:
			continue
		for y in range(H):
			var dy := absf(float(y) - cy)
			if dy <= half:
				var edge := 1.0 - dy / half
				var c := col.lerp(Color(1, 1, 1), clampf(edge * 1.4, 0.0, 1.0) * 0.75)   # 核心偏白
				c.a = edge * edge   # 软边
				img.set_pixel(x, y, c)
	return tag(ImageTexture.create_from_image(img), "_make_wave_texture", [col])

## ★#6修: 子弹从 GradientTexture2D(radial 露方角) → Image 逐像素真圆(角 alpha=0). 按颜色缓存.
static func _make_bolt_texture(col: Color) -> ImageTexture:
	var key := "%d" % col.to_rgba32()
	if _bolt_tex_cache.has(key):
		return tag(_bolt_tex_cache[key], "_make_bolt_texture", [col])
	var N := 32
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	var c := float(N - 1) / 2.0
	for y in range(N):
		for x in range(N):
			var d := Vector2(float(x) - c, float(y) - c).length() / c
			var a := 0.0
			if d < 0.6:
				a = lerp(1.0, 0.9, d / 0.6)
			elif d < 1.0:
				a = lerp(0.9, 0.0, (d - 0.6) / 0.4)
			img.set_pixel(x, y, Color(col.r, col.g, col.b, a))
	var tex := ImageTexture.create_from_image(img)
	_bolt_tex_cache[key] = tex
	return tag(tex, "_make_bolt_texture", [col])

static func _make_venomfang_texture() -> ImageTexture:   # 双生毒牙: 两枚向内弯的獠牙(紫品红身+毒绿白尖·尖朝上=纹理+Y=行进方向配wisp_dir)
	var W := 56; var H := 76
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var body := Color(0.70, 0.28, 0.90)   # 紫品红獠牙身
	var venom := Color(0.66, 1.0, 0.30)   # 毒绿尖
	for fi in range(2):
		var side := -1.0 if fi == 0 else 1.0
		for y in range(H):
			var ty := float(y) / float(H - 1)          # 0=尖(上) 1=根(下)
			var cxl := (0.5 + side * lerpf(0.13, 0.27, ty)) * float(W)   # 中心线: 尖靠内·根靠外→向内弯
			var halfw := lerpf(0.4, float(W) * 0.115, pow(ty, 0.8))      # 尖细→根宽
			for x in range(W):
				var dxl := absf(float(x) - cxl)
				if dxl > halfw: continue
				var lat := 1.0 - dxl / maxf(halfw, 0.001)
				var tipmix := clampf((0.34 - ty) / 0.34, 0.0, 1.0)       # 上段偏毒绿白
				var c := body.lerp(venom, tipmix * 0.85).lerp(Color(1, 1, 1), tipmix * 0.4)
				var a := clampf(lat * 1.35, 0.0, 1.0) * clampf(1.12 - ty * 0.35, 0.0, 1.0)
				if a > img.get_pixel(x, y).a:
					img.set_pixel(x, y, Color(c.r, c.g, c.b, a))
	return tag(ImageTexture.create_from_image(img), "_make_venomfang_texture", [])

# 水平冰锥贴图(程序画: 后宽前尖朝右, 冰蓝+白核; 修竖冰柱方向错)
static func _make_ice_cone_texture() -> ImageTexture:
	var W := 56
	var H := 22
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var cy := float(H - 1) / 2.0
	for x in range(W):
		var fx := float(x) / float(W - 1)
		var half := (float(H) / 2.0 - 0.5) * (1.0 - fx * fx)   # 后宽前尖(锥)
		if half < 0.4:
			continue
		for y in range(H):
			var dy := absf(float(y) - cy)
			if dy <= half:
				var edge := 1.0 - dy / half
				var c := Color(0.45, 0.78, 1.0).lerp(Color(0.92, 0.98, 1.0), clampf(edge * 1.3, 0.0, 1.0) * 0.8)
				c.a = clampf(edge * 1.2, 0.0, 1.0)
				img.set_pixel(x, y, c)
	return tag(ImageTexture.create_from_image(img), "_make_ice_cone_texture", [])

static var _disc_tex_cache: ImageTexture = null
static func _make_disc_texture() -> ImageTexture:   # Image真圆(角alpha=0); 白底modulate上色; 缓存
	if _disc_tex_cache != null:
		return tag(_disc_tex_cache, "_make_disc_texture", [])
	var N := 128
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	var c := float(N - 1) / 2.0
	for y in range(N):
		for x in range(N):
			var d := Vector2(float(x) - c, float(y) - c).length() / c   # 0=心 1=边
			var a := 0.0
			if d < 1.0:
				a = (1.0 - d) * 0.55                              # 软径向衰减, 边=0
			img.set_pixel(x, y, Color(1, 1, 1, a))
	_disc_tex_cache = ImageTexture.create_from_image(img)
	return tag(_disc_tex_cache, "_make_disc_texture", [])

static var _fire_glow_cache: ImageTexture = null
static func _make_fire_glow_tex() -> ImageTexture:   # Image真圆软发光(亮核软边, 角alpha=0不显方块); 火焰blob用, 缓存
	if _fire_glow_cache != null:
		return tag(_fire_glow_cache, "_make_fire_glow_tex", [])
	var N := 128
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	var c := float(N - 1) / 2.0
	for y in range(N):
		for x in range(N):
			var d := Vector2(float(x) - c, float(y) - c).length() / c
			var a := 0.0
			if d < 1.0:
				a = pow(1.0 - d, 1.5)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	_fire_glow_cache = ImageTexture.create_from_image(img)
	return tag(_fire_glow_cache, "_make_fire_glow_tex", [])

static var _thin_ring_cache: ImageTexture = null
static var _cone_tex_cache: ImageTexture = null
static func _make_cone_tex() -> ImageTexture:   # 实心扇形(Camille W式·apex在中心·朝上·半角50度·外半环更亮·2026-07-17)
	if _cone_tex_cache != null:
		return tag(_cone_tex_cache, "_make_cone_tex", [])
	var N := 256
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := float(N - 1) / 2.0
	var half := deg_to_rad(50.0)
	for y in range(N):
		for x in range(N):
			var dx: float = float(x) - c
			var dy: float = c - float(y)                    # 朝上为正
			var dist: float = sqrt(dx * dx + dy * dy) / c   # 0-1
			if dist > 1.0: continue
			var ang: float = atan2(dx, dy)                  # 距+Y(上)的夹角
			if absf(ang) > half: continue
			var edge: float = 1.0 - smoothstep(half - 0.06, half, absf(ang))   # 锥界软边
			var rim: float = 1.0 - smoothstep(0.97, 1.0, dist)                  # 外缘软边
			var a: float = 0.32 * edge * rim
			if dist > 0.5: a += 0.30 * edge * rim           # 外半环加成区更亮
			img.set_pixel(x, y, Color(1, 1, 1, clampf(a, 0.0, 1.0)))
	_cone_tex_cache = ImageTexture.create_from_image(img)
	return tag(_cone_tex_cache, "_make_cone_tex", [])

static func _make_thin_ring_tex() -> ImageTexture:   # 高分细线圆环(256px·细带2px软边; 大范围预告圈用——48px像素环放大到1000码会糊成格子; 白色modulate上色)
	if _thin_ring_cache != null:
		return tag(_thin_ring_cache, "_make_thin_ring_tex", [])
	var N := 256
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	var c := float(N - 1) / 2.0
	for y in range(N):
		for x in range(N):
			var d := Vector2(float(x) - c, float(y) - c).length()
			var a := clampf(1.0 - absf(d - 124.0) / 2.2, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	_thin_ring_cache = ImageTexture.create_from_image(img)
	return tag(_thin_ring_cache, "_make_thin_ring_tex", [])

static var _pixel_ring_cache: ImageTexture = null
static func _make_pixel_ring_tex() -> ImageTexture:   # 硬边像素圆环(48px低分辨率·无AA·NEAREST放大=像素锯齿边; 白色modulate上色)
	if _pixel_ring_cache != null:
		return tag(_pixel_ring_cache, "_make_pixel_ring_tex", [])
	var N := 48
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	var c := float(N - 1) / 2.0
	for y in range(N):
		for x in range(N):
			var d := Vector2(float(x) - c, float(y) - c).length()
			img.set_pixel(x, y, Color(1, 1, 1, 1.0 if (d >= 18.5 and d <= 23.0) else 0.0))   # 硬边环带(无渐变)
	_pixel_ring_cache = ImageTexture.create_from_image(img)
	return tag(_pixel_ring_cache, "_make_pixel_ring_tex", [])

## ★11-05 硬边像素圆环的高分辨率档: 48 像素那张放到 520 码(星波)一格 ≈ 11 码, 一格一格的台阶(审核片)。
##   同一比例(环带 18.5~23.0 / 半格 23.5)按 N 重算, 仍是硬边无渐变; 调用方按「最终画多大」挑 N(pixel_ring_for)。
static var _pixel_ring_hi: Dictionary = {}
static func _make_pixel_ring_tex_n(N: int) -> ImageTexture:
	if N <= 48:
		return _make_pixel_ring_tex()
	if _pixel_ring_hi.has(N):
		return tag(_pixel_ring_hi[N], "_make_pixel_ring_tex_n", [N])
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	var c := float(N - 1) / 2.0
	var k := float(N) / 48.0
	for y in range(N):
		for x in range(N):
			var d := Vector2(float(x) - c, float(y) - c).length() / k
			img.set_pixel(x, y, Color(1, 1, 1, 1.0 if (d >= 18.5 and d <= 23.0) else 0.0))
	_pixel_ring_hi[N] = ImageTexture.create_from_image(img)
	return tag(_pixel_ring_hi[N], "_make_pixel_ring_tex_n", [N])

## 画到 max_size_yd 码(直径)时用哪一档: 一格 ≤ 约 4 码(48 档在 200 码以内够用)
static func pixel_ring_for(max_size_yd: float) -> ImageTexture:
	if max_size_yd <= 200.0:
		return _make_pixel_ring_tex()
	if max_size_yd <= 400.0:
		return _make_pixel_ring_tex_n(96)
	return _make_pixel_ring_tex_n(192)

static var _pixel_block_cache: ImageTexture = null
static func _make_pixel_block_tex() -> ImageTexture:   # 6px实心像素块(尘土/碎屑用·白色modulate上色)
	if _pixel_block_cache != null:
		return tag(_pixel_block_cache, "_make_pixel_block_tex", [])
	var img := Image.create(6, 6, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 1))
	_pixel_block_cache = ImageTexture.create_from_image(img)
	return tag(_pixel_block_cache, "_make_pixel_block_tex", [])

# 瞄准/锁定框贴图: 圆环 + 上下左右四刻线(跨圈), 中心留空(不挡脸)
static func _make_reticle_texture(col: Color) -> ImageTexture:
	var S := 64
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := float(S - 1) / 2.0
	var R := c - 5.0
	for y in range(S):
		for x in range(S):
			var dx := float(x) - c
			var dy := float(y) - c
			var d := sqrt(dx * dx + dy * dy)
			var a := 0.0
			if absf(d - R) < 1.8:
				a = 1.0                                                      # 外圈
			if absf(dx) < 1.6 and absf(absf(dy) - R) < 6.0:
				a = maxf(a, 1.0)                                             # 上下竖刻线
			if absf(dy) < 1.6 and absf(absf(dx) - R) < 6.0:
				a = maxf(a, 1.0)                                             # 左右横刻线
			if a > 0.0:
				img.set_pixel(x, y, Color(col.r, col.g, col.b, a))
	return tag(ImageTexture.create_from_image(img), "_make_reticle_texture", [col])

# 目标锁定角标([ ]四角方括号) — 持续标记(靶向器055/飞镖056)专用, 视觉区别于054十字准星圆环
static func _make_target_bracket_texture(col: Color) -> ImageTexture:
	var S := 64
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var lo := 9.0
	var hi := float(S) - 9.0
	var arm := 16.0     # 每角短臂长
	var th := 2.4       # 半线宽
	for y in range(S):
		for x in range(S):
			var fx := float(x); var fy := float(y)
			var on := false
			for cx in [lo, hi]:
				for cy in [lo, hi]:
					var hx0: float = cx if cx == lo else cx - arm
					var hx1: float = cx + arm if cx == lo else cx
					if absf(fy - cy) < th and fx >= hx0 - th and fx <= hx1 + th:
						on = true              # 横臂
					var vy0: float = cy if cy == lo else cy - arm
					var vy1: float = cy + arm if cy == lo else cy
					if absf(fx - cx) < th and fy >= vy0 - th and fy <= vy1 + th:
						on = true              # 竖臂
			if on:
				img.set_pixel(x, y, Color(col.r, col.g, col.b, 1.0))
	return tag(ImageTexture.create_from_image(img), "_make_target_bracket_texture", [col])



static func _make_laser_beam_tex(col: Color) -> ImageTexture:   # 激光束(白热核+色光晕/两端尖), 沿+X
	var W := 100; var H := 16
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var cy := float(H - 1) / 2.0
	for x in range(W):
		var fx := float(x) / float(W - 1)
		var taper := sin(PI * fx)
		if taper <= 0.02: continue
		for y in range(H):
			var dy := absf(float(y) - cy) / (float(H) * 0.5)
			var core := clampf(1.0 - dy * 3.2, 0.0, 1.0)
			var glow := clampf(1.0 - dy, 0.0, 1.0)
			var c := Color(1, 1, 1).lerp(col, 1.0 - core)
			c.a = clampf((core + glow * 0.55) * taper, 0.0, 1.0)
			img.set_pixel(x, y, c)
	return tag(ImageTexture.create_from_image(img), "_make_laser_beam_tex", [col])


## 灵物触手的表皮贴图（沿长度平铺）。★逐像素画，**不是复用任何现成图**
## （用户铁律：素材一律不复用；程序化生成不产出可复用的图，天然合规 —— 同本文件其余生成器）。
##
## 参考 `docs/plans/ref-tentacle-illaoi.png` 逐像素读出来的三件事：
##   ① 主体饱和翠绿、**中央有更亮的芯**、**两侧边缘发亮**（不是均匀纯色）
##   ② 表面刻着**方折的阶梯/迷宫回纹**（直角折线，中美洲风），是**比主体亮**的刻痕
##   ③ 半透明（这一条由材质的 alpha 管，不在贴图里）
##
## U = 绕截面一圈（0..1），V = 沿长度（0..1，平铺）。
## 触手【流纹】—— 只当【亮度倍率】用，不带自己的颜色、不带自己的 alpha。
##
## ★★为什么要新做一张而不是接着用 `_make_tentacle_skin`：
##   那张是给**圆管**画的（伪圆柱明暗 + 环纹），贴到朝向相机的扁带上，
##   那几条丝会变成【接缝线】—— 放大对比图里最假的一处，所以上一版我把贴图整个关了。
##   关了之后并排看又暴露新问题：官方那条带**内部有流动的丝缕、亮芯是不均匀的白热线**，
##   我的是一片纯色渐变 ⇒ 读起来是「霓虹灯管」不是「能量体」。
##   ⇒ 这张只做一件事：沿长度方向给出**明暗不均的丝**，横向不画任何明暗
##     （横向渐隐已由顶点 alpha 负责，贴图再画一遍就是"假边缘光和真几何各画各的"）。
##
## ★Y 方向**无缝平铺**（相位用整数周期），这样 `uv1_offset.y` 一直滚也不会看到接缝。
static func _make_tentacle_flow() -> ImageTexture:
	var W := 48
	var H := 96
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	# 丝: [中心x, 半宽, 强度, 沿长度的周期数, 相位]
	# ★★2026-08-04【105 帧全量对照看出来的】：官方那条光带**有多层丝缕**（读起来
	#   像"有厚度的水体"），我只有 6 条稀疏的丝 ⇒ 单层平滑渐变，读起来是"一张片"。
	#   量化佐证：粗细比只差 −1%（比例是对的），差的就是**内部层次**。
	#   ⇒ 加密到 10 条，宽窄/强度/周期都拉开差距，才有"层"的感觉。
	var strands := [
		[3.0, 1.8, 0.14, 3.0, 0.00],
		[8.0, 1.2, 0.22, 7.0, 0.29],
		[13.0, 1.6, 0.28, 5.0, 0.37],
		[17.0, 0.9, 0.18, 9.0, 0.71],
		[21.0, 2.0, 0.26, 2.0, 0.62],
		[25.0, 1.1, 0.20, 6.0, 0.11],
		[30.0, 1.5, 0.24, 4.0, 0.52],
		[34.0, 2.4, 0.22, 4.0, 0.83],
		[39.0, 1.0, 0.16, 8.0, 0.18],
		[44.0, 1.8, 0.16, 3.0, 0.45],
	]
	for y in range(H):
		var v := float(y) / float(H)
		for x in range(W):
			# 基底压到 0.62：留出空间让丝把局部推回 1.0，整体均值 ≈0.78
			var g := 0.62
			for st in strands:
				# ★丝要【蜿蜒】——中心沿长度左右游走。不加这一项就是三条平行的公路线，
				#   并排比对时官方那几缕是拧着走的（能量在流，不是灯管里的灯丝）。
				# ★★幅度从 2.6 砍到 1.1 —— 归一化裁切放大后那条蜿蜒变成很假的【锯齿】，
				#   官方表面是细碎的水/黏液纹理，不是折线。
				var wander: float = sin(TAU * (float(st[3]) * 0.5 * v + float(st[4]) * 1.7)) * 1.1
				var d: float = absf(float(x) - float(st[0]) - wander) / float(st[1])
				if d >= 1.0:
					continue
				var falloff: float = 1.0 - d * d                       # 软边的丝
				var wave: float = 0.5 + 0.5 * sin(TAU * (float(st[3]) * v + float(st[4])))
				g += float(st[2]) * falloff * (0.45 + 0.55 * wave)     # 沿长度明暗不均 = 流动
			g = clampf(g, 0.0, 1.0)
			img.set_pixel(x, y, Color(g, g, g, 1.0))
	return tag(ImageTexture.create_from_image(img), "_make_tentacle_flow", [])


static func _make_tentacle_skin() -> ImageTexture:
	var W := 64
	var H := 128
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	var core := Color(0.05, 0.25, 0.26)          # 暗侧（偏青）
	var mid := Color(0.12, 0.48, 0.50)           # 主体青
	var lit := Color(0.50, 0.94, 0.95)           # 亮芯 / 边缘光
	## ★回纹在【实机】上几乎看不见（原画那种醒目刻纹是艺术加工）——
	##   这一版直接不画了：逐帧看官方，表面读到的是**顺长度的流动丝**，不是刻纹。
	# ★★★2026-08-04【时间对齐对比之后的关键修正】：
	#   贴图**不再画伪圆柱明暗**。原来这里沿 U 画了一条"中间亮两边暗 + 边缘光"，
	#   可是 U 是【绕截面一圈】的参数，它的"两边"是管子上**固定的某一侧**，
	#   跟屏幕上真正的轮廓边**根本不重合** —— 假边缘光和真几何各画各的，
	#   并排看就是一根「均匀塑料管」。真边缘光已改由网格顶点的**菲涅尔**给
	#   （`tentacle_vfx._rebuild`：rim = 1 − |n·v|）。
	#   ⇒ 贴图这里只留【很轻的横向起伏 + 顺长度的流动丝】，把明暗让给几何。
	for y in range(H):
		for x in range(W):
			var u := float(x) / float(W - 1)
			var lam := sin(u * PI)                       # 0..1..0，只当极轻的起伏
			var c: Color = mid.lerp(core, (1.0 - lam) * 0.22)
			img.set_pixel(x, y, c)
	# ── 表面纹理 ──
	var put = func(x0: int, y0: int, w: int, h: int, c: Color) -> void:
		for yy in range(maxi(0, y0), mini(H, y0 + h)):
			for xx in range(maxi(0, x0), mini(W, x0 + w)):
				img.set_pixel(xx, yy, c)
	# ★环纹（横向）压到几乎没有 —— 官方那条光带上看不到一圈一圈的箍。
	var step := 42
	for n in range(H / step):
		put.call(0, n * step, W, 1, mid.lerp(lit, 0.14))
	# ★★顺长度的【流动丝】—— 官方逐帧最明显的表面特征就是几条沿着长度跑的亮丝
	#   （像水流里的线），不是环箍。宽窄/明暗各不相同才像"流动"而不是"条纹"。
	#   ⚠ 亮度上限是**量出来的**：官方光带最亮处 ≈205（G+B 均值口径）。
	#     0.72 那一档的丝乘上攻击态顶点色后直接溢出到 255 = 一片死白，
	#     "流动丝"反而看不见了 —— 压到 0.40 才既亮得起来又保得住细节。
	var strands := [[6, 2, 0.18], [17, 3, 0.30], [29, 4, 0.40], [41, 2, 0.23], [52, 3, 0.15]]
	for s in strands:
		put.call(int(s[0]), 0, int(s[1]), H, mid.lerp(lit, float(s[2])))
	var t := ImageTexture.create_from_image(img)
	return tag(t, "_make_tentacle_skin", [])


## 设 Sprite3D 的透明度: 有 StandardMaterial3D 覆盖材质就改材质色的 a, 否则改 modulate.a(钳到 0~1)。
##   真火 / 骨哨尸爆共用(11-29 dup_primitive_audit: 原来两份一样的 _set_a)。
static func set_alpha(s: Sprite3D, a: float) -> void:
	a = clampf(a, 0.0, 1.0)
	if s.material_override is StandardMaterial3D:
		var m: StandardMaterial3D = s.material_override
		m.albedo_color = Color(m.albedo_color.r, m.albedo_color.g, m.albedo_color.b, a)
	else:
		s.modulate.a = a
