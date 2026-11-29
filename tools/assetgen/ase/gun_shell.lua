-- gun_shell.lua —— 053 喇叭枪第 4 层「弹壳」: 一枚铜弹壳翻滚 6 格 × 12×12(抛出后按格换, 读成在空中翻)
-- 分层设计: docs/studies/20261128-喇叭枪-分层设计表.md
-- CLAUDE.md §10 第 7 条②: 后台驱动 Aseprite 逐像素画, 存 .aseprite + 过程图 + 导出横条。
-- 做法(如实): 弹壳 = 一个绕中心转的长方形(壳身 6×3) + 一头深色底缘; 逐像素按局部坐标判层:
--   剪影 → 平涂(铜黄) → 背光半边(深铜) → 受光一道亮线 + 底缘深色 → 深棕描边。6 格转角 0°~150°。
local OUT = app.params["out"]
local SRC = app.params["src"]
local STEPS = app.params["steps"]
local rgba = app.pixelColor.rgba
local OUTLN = { 70, 36, 12 }
local BODY = { 214, 158, 58 }
local SHADE = { 150, 96, 30 }
local LIT = { 255, 232, 150 }
local RIM = { 110, 60, 22 }
local function C(t) return rgba(t[1], t[2], t[3], 255) end

local function shell(img, ox, ang, stage)
  local ca, sa = math.cos(ang), math.sin(ang)
  local function loc(x, y)
    local dx, dy = x - 6, y - 6
    return dx * ca + dy * sa, -dx * sa + dy * ca
  end
  local function inside(x, y)
    local lx, ly = loc(x, y)
    return math.abs(lx) <= 3.4 and math.abs(ly) <= 1.6
  end
  for y = 0, 11 do
    for x = 0, 11 do
      local px, py = x + 0.5, y + 0.5
      if inside(px, py) then
        local lx, ly = loc(px, py)
        local edge = not (inside(px - 1, py) and inside(px + 1, py) and inside(px, py - 1) and inside(px, py + 1))
        local col
        if stage == 1 then col = C(OUTLN)
        elseif stage == 2 then col = C(BODY)
        else
          col = (ly > 0.3) and C(SHADE) or C(BODY)
          if stage >= 4 then
            if ly < -0.4 and ly > -1.3 then col = C(LIT) end
            if lx > 2.4 then col = C(RIM) end
          end
        end
        if stage >= 5 and edge then col = C(OUTLN) end
        img:drawPixel(ox + x, y, col)
      end
    end
  end
end

local N = 6
local img = Image(12 * N, 12, ColorMode.RGB)
for f = 0, N - 1 do shell(img, f * 12, f * math.pi / 6, 5) end
local spr = Sprite(12 * N, 12, ColorMode.RGB)
spr.layers[1].name = "gun-shell"
spr:newCel(spr.layers[1], spr.frames[1], img, Point(0, 0))
spr:saveAs(SRC .. "/gun_shell.aseprite")
img:saveAs(OUT .. "/gun-shell.png")

local names = { "1-剪影", "2-平涂", "3-背光半边", "4-受光亮线与底缘", "5-描边完成" }
for st = 1, 5 do
  local p = Image(12, 12, ColorMode.RGB)
  shell(p, 0, 0.4, st)
  p:resize(12 * 16, 12 * 16)
  p:saveAs(STEPS .. "/gun_shell_" .. names[st] .. ".png")
end
print("ok gun shell")
