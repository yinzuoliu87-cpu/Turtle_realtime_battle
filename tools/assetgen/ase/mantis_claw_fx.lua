-- mantis_claw_fx.lua —— 062 螳螂虾钳三段特效(2026-11-28 逐件审): 待命 8 帧 / 命中 10 帧 / 回血 8 帧
-- 分段表: docs/studies/20261128-螳螂虾钳特效-分段表.md
-- CLAUDE.md §10 第 7 条②: 后台驱动 Aseprite 逐像素画(不花 PixelLab 额度), 存 .aseprite + 过程图 + 导出横条。
-- 做法(如实): 螳螂虾的锤状掌节 = 一个旋转椭圆(掌) + 一截粗的节肢(柄); 每个像素按「在掌里的局部坐标」判层:
--   描边 / 壳面(橙红) / 暗面(下半) / 高光(左上) / 青色虹彩边(外侧)。冲击环、空化气泡、星芒、壳屑、回血光柱都是按每帧参数逐像素算。
-- 后台跑: Aseprite.exe -b --script-param out=<仓库>/assets/sprites/vfx --script-param src=<仓库>/assets/sprites/vfx/src
--          --script-param steps=<过程图目录> --script tools/assetgen/ase/mantis_claw_fx.lua
local OUT = app.params["out"]
local SRC = app.params["src"]
local STEPS = app.params["steps"]
local rgba = app.pixelColor.rgba

local OUTLN = { 70, 18, 34 }
local SHELL = { 240, 98, 62 }
local SHADE = { 186, 52, 58 }
local HI = { 255, 206, 150 }
local RIM = { 70, 226, 206 }
local PINK = { 255, 140, 190 }
local FLASH = { 255, 250, 210 }
local TEAL = { 90, 230, 220 }
local G_DK = { 24, 110, 60 }
local G = { 90, 232, 120 }
local G_LT = { 210, 255, 210 }

local function C(t, a) return rgba(t[1], t[2], t[3], a or 255) end

local function put(img, x, y, c, w, h)
  -- 边界按整条横条判(第一版按单帧宽判 ⇒ 第 2 帧起全被裁掉)
  if x >= 0 and y >= 0 and x < img.width and y < img.height then img:drawPixel(x, y, c) end
end

-- 锤状掌节 + 柄: (cx,cy) 掌心, ang 掌的朝向(弧度), a/b 半轴; 柄从 (sx,sy) 接到掌根
-- stage: 1 剪影 2 平涂 3 暗面 4 高光与虹彩边 5 描边(完整)
local function club(img, ox, W, H, cx, cy, ang, a, b, sx, sy, stage)
  local ca, sa = math.cos(ang), math.sin(ang)
  local function inside(x, y)
    local dx, dy = x - cx, y - cy
    local lx = dx * ca + dy * sa
    local ly = -dx * sa + dy * ca
    return (lx / a) ^ 2 + (ly / b) ^ 2 <= 1.0, lx, ly
  end
  -- 柄: 粗 3 像素的节肢, 中间一道节缝
  local bx, by = cx - ca * a * 0.8, cy - sa * a * 0.8
  local n = 24
  for i = 0, n do
    local t = i / n
    local px, py = sx + (bx - sx) * t, sy + (by - sy) * t
    for oyy = -1, 1 do
      for oxx = -1, 1 do
        local col
        if stage == 1 then col = C(OUTLN)
        elseif stage == 2 then col = C(SHELL)
        else col = ((oyy == 1) and C(SHADE) or C(SHELL)) end
        if stage >= 5 and (math.abs(oxx) + math.abs(oyy) == 2) then col = C(OUTLN) end
        if stage >= 3 and math.abs(t - 0.5) < 0.05 then col = C(SHADE) end
        put(img, ox + math.floor(px + oxx + 0.5), math.floor(py + oyy + 0.5), col, W, H)
      end
    end
  end
  for y = 0, H - 1 do
    for x = 0, W / 1 - 1 do
      local ok, lx, ly = inside(x, y)
      if ok then
        local edge = not (inside(x - 1, y) and inside(x + 1, y) and inside(x, y - 1) and inside(x, y + 1))
        local col
        if stage == 1 then col = C(OUTLN)
        elseif stage == 2 then col = C(SHELL)
        else
          col = (ly > b * 0.25) and C(SHADE) or C(SHELL)
          if stage >= 4 then
            if lx < -a * 0.15 and ly < -b * 0.35 then col = C(HI) end
            if lx > a * 0.55 then col = C(RIM) end
          end
          if stage >= 5 and edge then col = C(OUTLN) end
        end
        put(img, ox + x, y, col, W, H)
      end
    end
  end
end

local function ring(img, ox, W, H, cx, cy, rx, ry, thick, col)
  for y = 0, H - 1 do
    for x = 0, W - 1 do
      local d = math.sqrt(((x - cx) / rx) ^ 2 + ((y - cy) / ry) ^ 2)
      if math.abs(d - 1.0) * math.min(rx, ry) <= thick * 0.5 then put(img, ox + x, y, col, W, H) end
    end
  end
end

local function disc(img, ox, W, H, cx, cy, r, col)
  for y = math.floor(cy - r), math.ceil(cy + r) do
    for x = math.floor(cx - r), math.ceil(cx + r) do
      if (x - cx) ^ 2 + (y - cy) ^ 2 <= r * r then put(img, ox + x, y, col, W, H) end
    end
  end
end

local function star(img, ox, W, H, cx, cy, r, core, glow)
  -- 8 芒星: 4 条长芒 + 4 条短芒, 芯一圈
  for k = 0, 7 do
    local ang = k * math.pi / 4
    local len = (k % 2 == 0) and r or r * 0.55
    for s = 0, math.floor(len) do
      local px, py = cx + math.cos(ang) * s, cy + math.sin(ang) * s
      local c = (s < len * 0.5) and core or glow
      put(img, ox + math.floor(px + 0.5), math.floor(py + 0.5), c, W, H)
      if k % 2 == 0 and s < len * 0.6 then
        put(img, ox + math.floor(px + 0.5 + math.sin(ang)), math.floor(py + 0.5 - math.cos(ang)), glow, W, H)
      end
    end
  end
  disc(img, ox, W, H, cx, cy, math.max(1.5, r * 0.22), core)
end

local function bubble(img, ox, W, H, cx, cy, r, a)
  ring(img, ox, W, H, cx, cy, r, r, 1.2, C(TEAL, a))
  put(img, ox + math.floor(cx - r * 0.4 + 0.5), math.floor(cy - r * 0.4 + 0.5), C(FLASH, a), W, H)
end

-- ══════════ ① 待命 8 帧(48×48): 两侧掌节往后扳、回弹; 脚边虹彩光晕呼吸; 气泡上升 ══════════
local W1, H1, N1 = 48, 48, 8
local img1 = Image(W1 * N1, H1, ColorMode.RGB)
for f = 0, N1 - 1 do
  local ph = f / N1 * 2 * math.pi
  local cock = math.sin(ph) * 0.22                         -- 扳动角
  local pulse = 0.5 + 0.5 * math.sin(ph)
  local ox = f * W1
  -- 脚边光晕(椭圆环, 粉 → 青交替, 透明度呼吸)
  ring(img1, ox, W1, H1, 24, 42, 19, 5, 1.6, C(PINK, math.floor(90 + 90 * pulse)))
  ring(img1, ox, W1, H1, 24, 42, 15, 3.6, 1.0, C(TEAL, math.floor(60 + 80 * (1 - pulse))))
  -- 左掌节(朝左上举着, 往后扳)
  club(img1, ox, W1, H1, 9, 17 + math.floor(2 * math.sin(ph) + 0.5), math.pi + 0.55 + cock, 6, 4.2, 17, 30, 5)
  -- 右掌节(镜像)
  club(img1, ox, W1, H1, 39, 17 + math.floor(2 * math.sin(ph) + 0.5), -0.55 - cock, 6, 4.2, 31, 30, 5)
  -- 上升气泡(3 个, 错开相位)
  for i = 0, 2 do
    local k = ((f + i * 3) % N1) / N1
    local bx = ({ 13, 35, 24 })[i + 1] + math.sin(k * 6 + i) * 1.5
    bubble(img1, ox, W1, H1, bx, 40 - k * 32, 1.4 + i * 0.4, math.floor(230 * (1 - k)))
  end
end

-- ══════════ ② 命中 10 帧(64×64): 掌节冲入 → 星芒 → 冲击环 + 空化气泡鼓 → 溃灭二次闪 → 壳屑 ══════════
local W2, H2, N2 = 64, 64, 10
local img2 = Image(W2 * N2, H2, ColorMode.RGB)
local CX, CY = 36, 32
for f = 0, N2 - 1 do
  local ox = f * W2
  if f <= 2 then
    local x = ({ 8, 18, 26 })[f + 1]
    -- 残影(前两帧拖尾)
    for k = 1, 3 do
      if f < 2 then
        disc(img2, ox, W2, H2, x - k * 5, CY, 7 - k, C(PINK, 60 * (4 - k)))
      end
    end
    club(img2, ox, W2, H2, x, CY, 0.0, 9, 7, x - 16, CY + 6, 5)
  end
  if f == 2 then star(img2, ox, W2, H2, CX - 2, CY, 12, C(FLASH), C({ 255, 220, 120 })) end
  if f == 3 then star(img2, ox, W2, H2, CX, CY, 18, C(FLASH), C({ 255, 210, 110 })) end
  if f >= 3 and f <= 7 then
    local t = (f - 3) / 4
    local rr = 10 + 18 * t
    ring(img2, ox, W2, H2, CX, CY, rr, rr * 0.8, 2.2 - t, C(TEAL, math.floor(240 * (1 - t * 0.8))))
  end
  if f >= 3 and f <= 5 then
    local r = 6 + (f - 3) * 3
    ring(img2, ox, W2, H2, CX, CY, r, r, 1.4, C({ 200, 240, 255 }, 220))
    put(img2, ox + CX - math.floor(r * 0.4), CY - math.floor(r * 0.4), C(FLASH), W2, H2)
  end
  if f == 6 then star(img2, ox, W2, H2, CX, CY, 13, C(FLASH), C(PINK)) end
  if f >= 6 then
    local t = (f - 6) / 3
    for i = 0, 6 do
      local ang = i * 0.9 + 0.3
      local d = 6 + 22 * t
      local px, py = CX + math.cos(ang) * d, CY + math.sin(ang) * d + 6 * t * t
      local a = math.floor(255 * (1 - t * 0.7))
      disc(img2, ox, W2, H2, px, py, 1.6, C((i % 2 == 0) and SHELL or SHADE, a))
      put(img2, ox + math.floor(px), math.floor(py) - 1, C(OUTLN, a), W2, H2)
    end
  end
end

-- ══════════ ③ 回血 8 帧(32×48): 绿色光柱由下往上升起再淡出 + 上升光点 + 小十字 ══════════
local W3, H3, N3 = 32, 48, 8
local img3 = Image(W3 * N3, H3, ColorMode.RGB)
for f = 0, N3 - 1 do
  local ox = f * W3
  local t = f / (N3 - 1)
  local top = 46 - math.floor(40 * math.min(1, t * 1.6))
  local fade = (t < 0.6) and 1.0 or (1.0 - (t - 0.6) / 0.4)
  for y = top, 46 do
    local hw = 7 + math.floor(2 * math.sin((y + f * 3) * 0.5))   -- 11-28 第二版: 光柱加宽、加亮(第一版在录像里太淡)
    for x = 16 - hw, 16 + hw do
      local e = math.abs(x - 16) / hw
      local a = math.floor(225 * fade * (1 - e * 0.45))
      if a > 8 then put(img3, ox + x, y, C(e > 0.75 and G_DK or (e > 0.35 and G or G_LT), a), W3, H3) end
    end
  end
  for i = 0, 4 do
    local k = ((t + i * 0.2) % 1.0)
    local px = 16 + ({ -9, 8, -4, 10, 3 })[i + 1]
    local py = 44 - 40 * k
    local a = math.floor(255 * fade * (1 - k * 0.6))
    if i % 2 == 0 then
      -- 小十字
      for d = -3, 3 do
        put(img3, ox + math.floor(px) + d, math.floor(py), C(G_LT, a), W3, H3)
        put(img3, ox + math.floor(px), math.floor(py) + d, C(G_LT, a), W3, H3)
      end
      put(img3, ox + math.floor(px), math.floor(py), C(G, a), W3, H3)
    else
      disc(img3, ox, W3, H3, px, py, 1.3, C(G, a))
    end
  end
end

-- 存盘 + 导出
local function save(img, w, h, n, name, aseName)
  local spr = Sprite(w * n, h, ColorMode.RGB)
  spr.layers[1].name = name
  spr:newCel(spr.layers[1], spr.frames[1], img, Point(0, 0))
  spr:saveAs(SRC .. "/" .. aseName .. ".aseprite")
  img:saveAs(OUT .. "/" .. name .. ".png")
end
save(img1, W1, H1, N1, "mantis-charge", "mantis_charge")
save(img2, W2, H2, N2, "mantis-impact", "mantis_impact")
save(img3, W3, H3, N3, "mantis-heal", "mantis_heal")

-- 过程图: 掌节逐层(剪影 → 平涂 → 暗面 → 高光与虹彩边 → 描边)
local names = { "1-剪影", "2-平涂", "3-暗面", "4-高光与虹彩边", "5-描边完成" }
for st = 1, 5 do
  local p = Image(32, 32, ColorMode.RGB)
  club(p, 0, 32, 32, 18, 14, -0.55, 8, 5.6, 8, 28, st)
  p:resize(32 * 6, 32 * 6)
  p:saveAs(STEPS .. "/mantis_club_" .. names[st] .. ".png")
end
print("ok mantis fx")
