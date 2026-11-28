-- frost_shards.lua —— 029 寒冰法杖冰道第三版: 飞溅冰碎图集 8 格 × 16×16(第 8 层「冰碎飞溅」, 粒子随机取格 + 换格当自转)
-- 分层设计: docs/studies/20261128-寒冰法杖冰道-分段表.md
-- CLAUDE.md §10 第 7 条②: 后台驱动 Aseprite 逐像素画, 存 .aseprite + 过程图 + 导出横条。
-- 做法(如实): 每块冰碎 = 一个随机凸四/五边形(每格的顶点按格号确定), 逐像素按层判:
--   剪影 → 平涂(冰蓝) → 背光半边(深蓝) → 受光棱(浅) + 一个白高光点 → 深靛描边。8 格是同一类碎块的不同形状 / 角度。
-- 后台跑: Aseprite.exe -b --script-param out=<仓库>/assets/sprites/vfx --script-param src=<仓库>/assets/sprites/vfx/src
--          --script-param steps=<过程图目录> --script tools/assetgen/ase/frost_shards.lua
local OUT = app.params["out"]
local SRC = app.params["src"]
local STEPS = app.params["steps"]
local rgba = app.pixelColor.rgba
local OUTLN = { 22, 40, 92 }
local BODY = { 128, 196, 244 }
local SHADE = { 76, 132, 214 }
local LIT = { 210, 242, 255 }
local TIP = { 255, 255, 255 }
local function C(t) return rgba(t[1], t[2], t[3], 255) end

-- 每格的多边形(相对 16×16 格的坐标), 手排的 8 种碎块
local SHAPES = {
  { { 3, 9 }, { 7, 3 }, { 12, 6 }, { 11, 12 }, { 5, 13 } },
  { { 2, 7 }, { 13, 4 }, { 12, 9 }, { 4, 12 } },
  { { 6, 2 }, { 10, 4 }, { 11, 13 }, { 5, 12 } },
  { { 3, 4 }, { 12, 3 }, { 9, 12 } },
  { { 2, 10 }, { 6, 4 }, { 13, 5 }, { 10, 11 } },
  { { 4, 3 }, { 11, 5 }, { 12, 11 }, { 7, 13 }, { 3, 9 } },
  { { 7, 2 }, { 12, 8 }, { 8, 14 }, { 4, 8 } },
  { { 3, 6 }, { 9, 3 }, { 13, 10 }, { 6, 12 } },
}

local function inside(pts, x, y)
  local sign = 0
  for i = 1, #pts do
    local a, b = pts[i], pts[i % #pts + 1]
    local cr = (b[1] - a[1]) * (y - a[2]) - (b[2] - a[2]) * (x - a[1])
    if cr ~= 0 then
      local s = cr > 0 and 1 or -1
      if sign == 0 then sign = s elseif s ~= sign then return false end
    end
  end
  return true
end

local function shard(img, ox, pts, stage)
  local cx, cy = 0, 0
  for _, p in ipairs(pts) do cx = cx + p[1]; cy = cy + p[2] end
  cx, cy = cx / #pts, cy / #pts
  for y = 0, 15 do
    for x = 0, 15 do
      local px, py = x + 0.5, y + 0.5
      if inside(pts, px, py) then
        local edge = not (inside(pts, px - 1, py) and inside(pts, px + 1, py) and inside(pts, px, py - 1) and inside(pts, px, py + 1))
        local col
        if stage == 1 then col = C(OUTLN)
        elseif stage == 2 then col = C(BODY)
        else
          col = ((px - cx) + (py - cy) * 0.6 > 0.6) and C(SHADE) or C(BODY)
          if stage >= 4 and (px - cx) + (py - cy) < -2.2 then col = C(LIT) end
        end
        if stage >= 5 and edge then col = C(OUTLN) end
        img:drawPixel(ox + x, y, col)
      end
    end
  end
  if stage >= 4 then img:drawPixel(ox + math.floor(cx - 1), math.floor(cy - 1), C(TIP)) end
end

local N = #SHAPES
local img = Image(16 * N, 16, ColorMode.RGB)
for i, pts in ipairs(SHAPES) do shard(img, (i - 1) * 16, pts, 5) end
local spr = Sprite(16 * N, 16, ColorMode.RGB)
spr.layers[1].name = "frost-shards"
spr:newCel(spr.layers[1], spr.frames[1], img, Point(0, 0))
spr:saveAs(SRC .. "/frost_shards.aseprite")
img:saveAs(OUT .. "/frost-shards.png")

local names = { "1-剪影", "2-平涂", "3-背光半边", "4-受光棱与高光", "5-描边完成" }
for st = 1, 5 do
  local p = Image(16, 16, ColorMode.RGB)
  shard(p, 0, SHAPES[1], st)
  p:resize(16 * 12, 16 * 12)
  p:saveAs(STEPS .. "/frost_shard_" .. names[st] .. ".png")
end
print("ok frost shards")
