-- mask_paper_blade.lua —— 127 纸面具「纸刃」: 飘飞翻转 16 帧 + 命中纸屑 6 帧(2026-11-28 逐件审)
-- 用户 11-28:「主要是指认…谁从谁飘上了谁的…可能在空中转个圈…符合这种物理的这种飘…重新画下素材」。分段表: docs/studies/20261128-纸面具纸刃-分段表.md
-- CLAUDE.md §10 第 7 条②: 后台驱动 Aseprite 逐像素画(不花 PixelLab 额度), 存 .aseprite + 过程图 + 导出横条。
-- 做法(如实): 纸刃 = 折过的纸镖(尖头 + 燕尾缺口), 在局部坐标里是一个多边形; 每帧按「平面内转角 a」与「绕长轴翻面 φ」
--   把屏幕像素反算回局部坐标, 判在哪一层上色: 受光面(上半) / 背光面(下半, 折痕另一侧) / 折痕 / 朱红墨点 / 1 像素深描边。
--   翻到背面(cos φ < 0)两面颜色对调并整体压暗、没有墨点; 侧立(|cos φ| 很小)画成一根带描边的细纸边。
--   16 帧 = 平面内转一圈(每帧 22.5°) + 同时翻面一次(每帧 22.5°), 循环无缝; 最窄只压到正面的 55%(不整片消失, 11-28 修闪烁)。
--   纸屑: 5 片小纸角从中心往外迸, 带重力下坠、各自打转, 后两帧变淡。
-- 后台跑: Aseprite.exe -b --script-param out=<仓库>/assets/sprites/vfx --script-param src=<仓库>/assets/sprites/vfx/src
--          --script-param steps=<过程图目录> --script tools/assetgen/ase/mask_paper_blade.lua
local OUT = app.params["out"]
local SRC = app.params["src"]
local STEPS = app.params["steps"]
local rgba = app.pixelColor.rgba
local S = 32
local C = 15.5

local LIT = { 247, 242, 228 }      -- 纸受光面(暖白)
local SHADE = { 214, 205, 186 }    -- 背光面
local CREASE = { 176, 165, 142 }   -- 折痕
local INK = { 200, 58, 48 }        -- 朱红墨点(同纸面具上的红纹)
local OUTLN = { 74, 64, 58 }       -- 描边(深暖灰, 不用纯黑: 暗地面上靠亮纸面读形, 亮地面上靠它)

-- 纸刃局部形(长轴 = x, 尖朝 +x): 尖头 → 上翼 → 上燕尾 → 缺口 → 下燕尾 → 下翼
local POLY = { { 12.5, 0 }, { 0.5, -5.2 }, { -11.5, -3.2 }, { -7.0, 0 }, { -11.5, 3.2 }, { 0.5, 5.2 } }

local function inside(px, py)
  local c = false
  local j = #POLY
  for i = 1, #POLY do
    local xi, yi = POLY[i][1], POLY[i][2]
    local xj, yj = POLY[j][1], POLY[j][2]
    if ((yi > py) ~= (yj > py)) and (px < (xj - xi) * (py - yi) / (yj - yi) + xi) then c = not c end
    j = i
  end
  return c
end

local function col(t, k) k = k or 1.0 return rgba(math.floor(t[1] * k), math.floor(t[2] * k), math.floor(t[3] * k), 255) end

-- 画一帧纸刃到 img 的 (ox, 0) 格; stage: 1 剪影 2 平涂 3 明暗两面 4 折痕+墨点 5 描边(完整)
local function blade(img, ox, a, phi, stage)
  local w = math.cos(phi)
  local back = w < 0
  -- 11-28 用户「这个纸在中间为什么一闪一闪的」: 原来翻到侧立只剩 22 像素(正面 150), 每圈 4 次 ⇒ 闪。
  --   现在最窄压到正面的 55%, 翻面靠两面明暗对调读出来, 不再整片消失
  local aw = 0.55 + 0.45 * math.abs(w)
  local ca, sa = math.cos(a), math.sin(a)
  local mask = {}
  for y = 0, S - 1 do
    mask[y] = {}
    for x = 0, S - 1 do
      local dx, dy = x - C, y - C
      local lx = dx * ca + dy * sa          -- 反转回局部坐标
      local ly = (-dx * sa + dy * ca) / aw  -- 翻面压扁的反算
      mask[y][x] = inside(lx, ly) and { lx, ly } or false
    end
  end
  local edge_on = false
  for y = 0, S - 1 do
    for x = 0, S - 1 do
      local m = mask[y][x]
      if m then
        local lx, ly = m[1], m[2]
        local nb = (x > 0 and mask[y][x - 1]) and (x < S - 1 and mask[y][x + 1]) and (y > 0 and mask[y - 1][x]) and (y < S - 1 and mask[y + 1][x])
        local c
        if stage == 1 then
          c = col(OUTLN)
        elseif stage >= 5 and not nb then
          c = col(OUTLN)
        elseif stage == 2 then
          c = col(LIT)
        else
          local upper = (ly < 0) ~= back
          local k = back and 0.88 or 1.0
          c = upper and col(LIT, k) or col(SHADE, k)
          if edge_on then c = col(SHADE, 0.95) end
          if stage >= 4 and not edge_on then
            if math.abs(ly) < 0.55 and lx > -7.0 then c = col(CREASE, k) end                          -- 折痕: 尖头到缺口一线
            if not back and lx > -6.5 and lx < -3.0 and ly > -3.0 and ly < -1.4 then c = col(INK) end -- 墨点(只在正面)
          end
        end
        img:drawPixel(ox + x, y, c)
      end
    end
  end
end

-- ── 纸刃 16 帧 ──
local N = 16
local spr = Sprite(S * N, S, ColorMode.RGB)
spr.filename = SRC .. "/mask_paper_blade.aseprite"
spr.layers[1].name = "纸刃"
local img = Image(S * N, S, ColorMode.RGB)
for f = 0, N - 1 do
  blade(img, f * S, f * math.pi * 2 / N, f * math.pi / 8, 5)   -- 平面内转一圈 + 翻面一次(原来两次, 明暗换得太勤)
end
spr:newCel(spr.layers[1], spr.frames[1], img, Point(0, 0))
spr:saveAs(SRC .. "/mask_paper_blade.aseprite")
img:saveAs(OUT .. "/mask-paper-blade-spin.png")

-- ── 过程图: 第 1 帧(斜 22.5°、正面)逐层 ──
local names = { "1-剪影", "2-平涂", "3-明暗两面", "4-折痕与墨点", "5-描边完成" }
for st = 1, 5 do
  local p = Image(S, S, ColorMode.RGB)
  blade(p, 0, math.pi / 8, 0.35, st)
  p:resize(S * 6, S * 6)
  p:saveAs(STEPS .. "/paper_blade_" .. names[st] .. ".png")
end

-- ── 命中纸屑 6 帧: 5 片小纸角迸开 ──
local M = 6
local sc = Image(S * M, S, ColorMode.RGB)
local bits = { { 0.0, 1.0 }, { 1.25, 0.8 }, { 2.5, 1.1 }, { 3.7, 0.9 }, { 5.0, 1.05 } }   -- {方向(弧度), 速度系数}
for f = 0, M - 1 do
  local t = f / (M - 1)
  local alpha = (f < 4) and 255 or math.floor(255 * (1.0 - (f - 3) / 3.0))
  for i, b in ipairs(bits) do
    local r = 2.0 + 12.0 * b[2] * (1.0 - (1.0 - t) * (1.0 - t))       -- 先快后慢往外
    local cx = C + math.cos(b[1]) * r
    local cy = C + math.sin(b[1]) * r + 5.0 * t * t                     -- 重力下坠
    local rot = b[1] + f * 0.9 * (i % 2 == 0 and 1 or -1)               -- 各自打转
    local cr, sr = math.cos(rot), math.sin(rot)
    local size = (f < 3) and 3.8 or ((f < 5) and 3.0 or 2.2)   -- 纸角要读得出(第一版 2.2 只有一两个像素)
    for y = -5, 5 do
      for x = -5, 5 do
        local lx = x * cr + y * sr
        local ly = -x * sr + y * cr
        if math.abs(lx) + math.abs(ly) * 1.6 <= size then                -- 小菱形纸角
          local px, py = math.floor(cx + x + 0.5), math.floor(cy + y + 0.5)
          if px >= 0 and px < S and py >= 0 and py < S then
            local base = (ly < 0) and LIT or SHADE
            local edge = math.abs(lx) + math.abs(ly) * 1.6 > size - 0.9
            local cc = edge and OUTLN or base
            sc:drawPixel(f * S + px, py, rgba(cc[1], cc[2], cc[3], alpha))
          end
        end
      end
    end
  end
end
local spr2 = Sprite(S * M, S, ColorMode.RGB)
spr2.layers[1].name = "纸屑"
spr2:newCel(spr2.layers[1], spr2.frames[1], sc, Point(0, 0))
spr2:saveAs(SRC .. "/mask_paper_scraps.aseprite")
sc:saveAs(OUT .. "/mask-paper-scraps.png")
print("ok blade " .. N .. " frames, scraps " .. M .. " frames")
