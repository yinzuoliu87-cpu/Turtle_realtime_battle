-- eq017_anchor_icon.lua —— 017 不沉之锚 装备图标 64×64(用户 11-29「不沉之锚不行，一个是图标得重做」)
-- 参考研究: docs/studies/20261129-不沉之锚图标-参考研究.md(杀戮尖塔遗物「锚」/ Dota2 锚击 / LoL 诺提勒斯 Q)
-- CLAUDE.md §10 第 7 条②: 后台驱动 Aseprite 分步落像素, 存分层 .aseprite + 每一步过程图。
-- 做法(如实): 形状按几何判定(顶环 = 圆环, 锚杆 = 渐宽竖条, 横杆 = 两端收窄的横条 + 球头, 两臂 = 圆弧带,
--   锚爪 = 箭头多边形, 冠尖 = 三角, 链子 = 沿二次曲线交替排的正面 / 侧面链环); 明暗 = 把每块当圆管 / 两面坡算法线,
--   光从左上来, 量化到材质色阶; 铆钉 / 磨损 / 宝石高光是逐个指定坐标的像素。不是鼠标手画, 不用随机数(重跑逐字节相同)。
-- 步骤: 1 剪影 → 2 平涂 → 3 暗部 → 4 亮部 → 5 细节(链子 / 宝石 / 铆钉 / 磨损 / 接触暗线) → 6 描边(完整)
-- 后台跑: Aseprite.exe -b --script-param out=<成品 png> --script-param src=<.aseprite 路径>
--          --script-param steps=<过程图目录> --script tools/assetgen/ase/eq017_anchor_icon.lua
local OUT = app.params["out"]
local SRC = app.params["src"]
local STEPS = app.params["steps"]
local rgba = app.pixelColor.rgba
local N = 64

-- ── 色阶(冷蓝铁 / 黄铜 / 海青宝石; 描边深海军蓝)
local IRON = { {24, 30, 50}, {44, 58, 90}, {72, 94, 136}, {110, 136, 178}, {160, 186, 218}, {226, 238, 250} }
local BRASS = { {72, 38, 14}, {128, 74, 22}, {186, 122, 36}, {228, 172, 62}, {252, 222, 132}, {255, 248, 212} }
local GEM = { {10, 70, 76}, {20, 128, 124}, {44, 190, 168}, {120, 236, 210}, {230, 255, 248} }
local OUTLINE = {14, 16, 28}
local SIL = {200, 204, 214}

local LX, LY, LZ = -0.55, -0.65, 0.52
do local l = math.sqrt(LX * LX + LY * LY + LZ * LZ) LX, LY, LZ = LX / l, LY / l, LZ / l end
local function lambert(nx, ny, nz) return nx * LX + ny * LY + nz * LZ end
-- 两臂 / 锚爪单独用一盏偏正上方的光: 按物理左上光, 右臂内沿朝左上会比左臂亮一大截, 缩小看像一侧掉色; 偏正上让两臂内沿一样亮、左边略亮
local AX_, AY_, AZ_ = -0.22, -0.78, 0.58
do local l = math.sqrt(AX_ * AX_ + AY_ * AY_ + AZ_ * AZ_) AX_, AY_, AZ_ = AX_ / l, AY_ / l, AZ_ / l end
local function lambert_arm(nx, ny, nz) return nx * AX_ + ny * AY_ + nz * AZ_ end
-- 圆管: 2D 垂直方向 (px,py) 上的偏移 t ∈ [-1,1]
local function tube(px, py, t)
  t = math.max(-1, math.min(1, t))
  return lambert(px * t, py * t, math.sqrt(math.max(0, 1 - t * t)))
end
-- 明暗值 → 色阶下标(1 最暗 ... 6 镜面)
local function level(s)
  if s < 0.02 then return 1 elseif s < 0.30 then return 2 elseif s < 0.58 then return 3
  elseif s < 0.80 then return 4 elseif s < 0.95 then return 5 else return 6 end
end

-- ── 部件(从后往前): 1 臂 / 爪 / 冠  2 锚杆  3 顶环  4 箍  5 横杆  6 轮毂  7 宝石  8 链子
local LAYER = { "arms", "shank", "ring", "collar", "stock", "hub", "gem", "chain" }
local MAT = { IRON, IRON, IRON, BRASS, BRASS, BRASS, GEM, IRON }

local CX = 32.0
local ARC_C = { 32.0, 29.0 }
local ARC_R, ARC_H = 22.5, 3.0
local TH0 = math.rad(22)

local function poly_in(poly, x, y)
  local c = false
  local j = #poly
  for i = 1, #poly do
    local xi, yi, xj, yj = poly[i][1], poly[i][2], poly[j][1], poly[j][2]
    if ((yi > y) ~= (yj > y)) and (x < (xj - xi) * (y - yi) / (yj - yi) + xi) then c = not c end
    j = i
  end
  return c
end

-- 锚爪(箭头): 局部 u 沿切线(指向爪尖), v 沿外法线
local FLUKE = { {11.0, 0}, {-0.5, 6.0}, {-2.5, 3.2}, {-2.5, -3.2}, {-0.5, -6.0} }
local fluke_end_cache_r
do
  local th = TH0
  fluke_end_cache_r = { ARC_C[1] + ARC_R * math.cos(th), ARC_C[2] + ARC_R * math.sin(th), math.cos(th), math.sin(th), math.sin(th), -math.cos(th) }
end

-- ── 链子: 二次曲线上按弧长等距排链环, 正面(带孔)/ 侧面交替
local CH_P0, CH_P1, CH_P2 = { 37.0, 11.0 }, { 47.5, 8.5 }, { 46.0, 36.5 }
local function bez(t)
  local a, b, c = (1 - t) * (1 - t), 2 * (1 - t) * t, t * t
  return a * CH_P0[1] + b * CH_P1[1] + c * CH_P2[1], a * CH_P0[2] + b * CH_P1[2] + c * CH_P2[2]
end
local LINKS = {}
do
  local acc, step, want = 0, 0.002, 0
  local px, py = bez(0)
  local t = 0
  local idx = 0
  while t <= 1 do
    local x, y = bez(t)
    acc = acc + math.sqrt((x - px) ^ 2 + (y - py) ^ 2)
    if acc >= want then
      local x2, y2 = bez(math.min(1, t + 0.01))
      local dx, dy = x2 - x, y2 - y
      local l = math.sqrt(dx * dx + dy * dy)
      idx = idx + 1
      LINKS[#LINKS + 1] = { x = x, y = y, tx = dx / l, ty = dy / l, face = (idx % 2 == 1) }
      want = want + 4.4
    end
    px, py = x, y
    t = t + step
  end
end

-- 返回 (部件号, 明暗值, 额外标记) 或 nil
local function sample(x, y)
  local px, py = x + 0.5, y + 0.5
  local hit = {}
  -- 1 臂(圆弧带)
  local dx, dy = px - ARC_C[1], py - ARC_C[2]
  local r = math.sqrt(dx * dx + dy * dy)
  local th = math.atan(dy, dx)
  if dy > 0 and th >= TH0 - 0.02 and th <= math.pi - TH0 + 0.02 and math.abs(r - ARC_R) <= ARC_H then
    local t = (r - ARC_R) / ARC_H
    local tc = math.max(-1, math.min(1, t))
    local sa = lambert_arm(dx / r * tc, dy / r * tc, math.sqrt(math.max(0, 1 - tc * tc)))
    hit[1] = math.min(0.93, (sa - 0.45) * 1.5 + 0.47)      -- 拉开明暗: 圆弧带太平会读成一条扁带
  end
  -- 1 锚爪
  for _, side in ipairs({ 1, -1 }) do
    local ex, ey, nx, ny, tx, ty
    local R = fluke_end_cache_r
    if side == 1 then ex, ey, nx, ny, tx, ty = R[1], R[2], R[3], R[4], R[5], R[6]
    else ex, ey, nx, ny, tx, ty = 2 * CX - R[1], R[2], -R[3], R[4], -R[5], R[6] end
    local qx, qy = px - ex, py - ey
    local u, v = qx * tx + qy * ty, qx * nx + qy * ny
    if poly_in(FLUKE, u, v) then
      -- 两面坡: 中脊沿 u, 外侧面 / 内侧面法线各偏一边
      local sgn = (v >= 0) and 1 or -1
      local s = lambert_arm(nx * sgn * 0.6, ny * sgn * 0.6, 0.8)
      if u > 7.5 then s = s + 0.12 end
      hit[1] = s
    end
  end
  -- 1 冠尖(两臂交汇处往下的尖)
  if poly_in({ { 32, 60.2 }, { 25.5, 51.0 }, { 38.5, 51.0 } }, px, py) then
    local sgn = (px < CX) and -1 or 1
    hit[1] = lambert(sgn * 0.55, 0.35, 0.76)
  end
  -- 2 锚杆(上窄下宽)
  local hw = 2.9 + (py - 13) / 40 * 0.7
  if py >= 12.5 and py <= 52.5 and math.abs(px - CX) <= hw then
    hit[2] = tube(1, 0, (px - CX) / hw)
  end
  -- 3 顶环(圆环)
  local rx, ry = px - CX, py - 8.5
  local rr = math.sqrt(rx * rx + ry * ry)
  if rr >= 3.1 and rr <= 6.3 then
    hit[3] = tube(rx / rr, ry / rr, (rr - 4.7) / 1.6)
  end
  -- 4 箍(锚杆上横杆下方一道黄铜)
  if py >= 23.5 and py <= 26.5 and math.abs(px - CX) <= 4.2 then
    hit[4] = tube(0, 1, (py - 25.0) / 1.5) * 0.7 + tube(1, 0, (px - CX) / 4.2) * 0.4
  end
  -- 5 横杆 + 两端球头
  local sh = 2.7 - math.abs(px - CX) / 20 * 0.6
  if math.abs(px - CX) <= 19.5 and math.abs(py - 18.5) <= sh then
    hit[5] = tube(0, 1, (py - 18.5) / sh)
  end
  for _, bx in ipairs({ 12.0, 52.0 }) do
    local qx, qy = px - bx, py - 18.5
    local q = math.sqrt(qx * qx + qy * qy)
    if q <= 3.3 then
      local t = q / 3.3
      hit[5] = lambert(qx / 3.3, qy / 3.3, math.sqrt(math.max(0, 1 - t * t)))
    end
  end
  -- 6 轮毂(横杆正中的黄铜圆座)
  local hx, hy = px - CX, py - 18.5
  local hq = math.sqrt(hx * hx + hy * hy)
  if hq <= 4.6 then
    local t = hq / 4.6
    hit[6] = lambert(hx / 4.6, hy / 4.6, math.sqrt(math.max(0, 1 - t * t)))
  end
  -- 7 宝石(菱形切面)
  if math.abs(hx) + math.abs(hy) <= 2.9 then
    local fx = (hx < 0) and -0.5 or 0.5
    local fy = (hy < 0) and -0.5 or 0.5
    hit[7] = lambert(fx, fy, 0.7)
  end
  -- 8 链子
  for i, L in ipairs(LINKS) do
    local qx, qy = px - L.x, py - L.y
    local a = qx * L.tx + qy * L.ty          -- 沿链方向
    local b = -qx * L.ty + qy * L.tx         -- 垂直链方向
    if L.face then
      local e = (a / 3.2) ^ 2 + (b / 2.5) ^ 2
      local hole = (a / 1.6) ^ 2 + (b / 0.8) ^ 2
      if e <= 1.0 and hole > 1.0 then
        local m = math.sqrt(e)
        hit[8] = lambert(qx / 3.2, qy / 3.2, math.sqrt(math.max(0, 1 - math.min(1, m * m)))) + 0.05
      end
    else
      if math.abs(a) <= 3.0 and math.abs(b) <= 1.25 then
        hit[8] = tube(-L.ty, L.tx, b / 1.25) + 0.05
      end
    end
  end
  return hit
end

-- ── 采样整张
-- owner/shade = 最前面的部件; base/bshade = 不算宝石和链子时最前面的部件(第 1~4 步只画到这一层)
local owner, shade, base, bshade = {}, {}, {}, {}
for y = 0, N - 1 do
  owner[y], shade[y], base[y], bshade[y] = {}, {}, {}, {}
  for x = 0, N - 1 do
    local hit = sample(x, y)
    owner[y][x], shade[y][x], base[y][x], bshade[y][x] = 0, 0, 0, 0
    for k = 8, 1, -1 do
      if hit[k] ~= nil then
        if owner[y][x] == 0 then owner[y][x], shade[y][x] = k, hit[k] end
        if k <= 6 and base[y][x] == 0 then base[y][x], bshade[y][x] = k, hit[k] end
      end
    end
  end
end
local function own(x, y)
  if x < 0 or y < 0 or x >= N or y >= N then return 0 end
  return owner[y][x]
end

-- 手点的细节(第 5 步): {x, y, 部件号, 色阶下标}
local DETAILS = {
  -- 横杆两端球头铆钉亮点
  { 11, 17, 5, 6 }, { 51, 17, 5, 5 },
  -- 横杆上两道铆钉
  { 21, 17, 5, 5 }, { 21, 19, 5, 2 }, { 42, 17, 5, 5 }, { 42, 19, 5, 2 },
  -- 宝石镜面高光
  { 31, 17, 7, 5 }, { 30, 18, 7, 4 },
  -- 臂上磨损坑(暗点)
  { 15, 44, 1, 2 }, { 18, 48, 1, 2 }, { 46, 47, 1, 2 }, { 49, 42, 1, 2 }, { 26, 53, 1, 2 },
  -- 锚杆磨损
  { 31, 33, 2, 2 }, { 33, 40, 2, 2 }, { 31, 45, 2, 3 },
}

local function stage_color(k, s, stage)
  local ramp = MAT[k]
  if stage == 1 then return SIL end
  local mid = 3
  local lv = level(s)
  if ramp == GEM then lv = math.max(1, math.min(5, lv - 1)) mid = 3 end
  if lv > #ramp then lv = #ramp end
  if stage == 2 then return ramp[mid] end
  if stage == 3 then return ramp[math.min(lv, mid)] end
  return ramp[lv]
end

-- 画一张(按步骤), 返回各层图
local function render(stage)
  local imgs = {}
  for i = 1, #LAYER + 1 do imgs[i] = Image(N, N, ColorMode.RGB) end
  for y = 0, N - 1 do
    for x = 0, N - 1 do
      local k, sv = owner[y][x], shade[y][x]
      if stage < 5 then k, sv = base[y][x], bshade[y][x] end
      if k ~= 0 then
        local c = stage_color(k, sv, stage)
        imgs[k]:drawPixel(x, y, rgba(c[1], c[2], c[3], 255))
      end
    end
  end
  if stage >= 5 then
    -- 接触暗线: 后面部件上紧挨前面部件(且在前面部件右 / 下方)的格子压暗一档 —— 读出前后
    for y = 0, N - 1 do
      for x = 0, N - 1 do
        local k = owner[y][x]
        if k ~= 0 then
          local front = false
          for _, d in ipairs({ { -1, 0 }, { 0, -1 }, { -1, -1 } }) do
            local q = own(x + d[1], y + d[2])
            if q > k and not (k == 6 and q == 7) and not (k == 1 and q == 2) then front = true end
          end
          if front then
            local c = MAT[k][1]
            imgs[k]:drawPixel(x, y, rgba(c[1], c[2], c[3], 255))
          end
        end
      end
    end
    for _, d in ipairs(DETAILS) do
      local x, y, k, lv = d[1], d[2], d[3], d[4]
      if owner[y][x] == k then
        local c = MAT[k][lv]
        imgs[k]:drawPixel(x, y, rgba(c[1], c[2], c[3], 255))
      end
    end
  end
  if stage >= 6 then
    local o = imgs[#LAYER + 1]
    for y = 0, N - 1 do
      for x = 0, N - 1 do
        if owner[y][x] == 0 then
          if own(x + 1, y) ~= 0 or own(x - 1, y) ~= 0 or own(x, y + 1) ~= 0 or own(x, y - 1) ~= 0 then
            o:drawPixel(x, y, rgba(OUTLINE[1], OUTLINE[2], OUTLINE[3], 255))
          end
        end
      end
    end
  end
  return imgs
end

local function flatten(imgs)
  local f = Image(N, N, ColorMode.RGB)
  for i = 1, #imgs do f:drawImage(imgs[i], Point(0, 0)) end
  return f
end

local names = { "1_silhouette", "2_flat", "3_shadow", "4_light", "5_detail", "6_outline" }
for st = 1, 6 do
  local f = flatten(render(st))
  f:saveAs(STEPS .. "/eq017_icon_" .. names[st] .. ".png")
end

-- 分层源文件(最终步骤)
local imgs = render(6)
local spr = Sprite(N, N, ColorMode.RGB)
spr.layers[1].name = LAYER[1]
for i = 2, #LAYER do spr:newLayer().name = LAYER[i] end
spr:newLayer().name = "outline"
for i = 1, #LAYER + 1 do
  spr:newCel(spr.layers[i], spr.frames[1], imgs[i], Point(0, 0))
end
spr:saveAs(SRC)
local flat = Image(spr.spec)
flat:drawSprite(spr, 1)
flat:saveAs(OUT)
spr:close()
print("ok links=" .. #LINKS)
