-- undead_skull.lua —— 123 骷髅祭司【亡灵浪潮】第 4 层「骷髅鬼影」: 朝右的骷髅头 + 从后脑往左拖的青色鬼火尾, 6 格循环 × 40×32
-- 分层设计: docs/studies/20261129-亡灵浪潮-分层设计表.md · 参考研究: docs/studies/20261129-赫卡里姆暗影冲锋-参考研究.md
-- CLAUDE.md §10 第 7 条②: 后台驱动 Aseprite 逐像素画, 存 .aseprite + 过程图 + 导出横条。
-- 做法(如实): 逐像素按局部坐标判层(颅骨椭圆 / 下颌 / 眼窝 / 鼻孔 / 牙 / 鬼火尾), 分 5 步:
--   剪影 → 平涂(骨白 + 青鬼火) → 暗部(颅骨右下 / 尾巴两边) → 亮部与眼火(眼窝 + 眼火 + 牙缝 + 尾芯) → 深青描边。
--   每格: 上下浮动 ±1、下颌开合 0~2 像素(张嘴露黑缝)、鬼火尾上下起伏并分出火舌。第二版(第一版尾巴从下巴底下垂、像冰淇淋)。
local OUT = app.params["out"]
local SRC = app.params["src"]
local STEPS = app.params["steps"]
local rgba = app.pixelColor.rgba
local W, H, N = 40, 32, 6
local OUTLN = rgba(18, 56, 66, 255)
local BONE = rgba(232, 240, 234, 255)
local BONE_SH = rgba(150, 182, 178, 255)
local BONE_LT = rgba(255, 255, 255, 255)
local SOCKET = rgba(16, 40, 48, 255)
local EYE = rgba(150, 255, 236, 255)
local EYE_CORE = rgba(240, 255, 252, 255)
local GHOST = rgba(70, 210, 205, 190)
local GHOST_SH = rgba(30, 140, 150, 170)
local GHOST_LT = rgba(190, 255, 245, 210)
local SX = 26   -- 颅骨中心 x(朝右; 往左推的浪整张镜像)

local function in_ell(x, y, cx, cy, rx, ry)
  local dx, dy = (x - cx) / rx, (y - cy) / ry
  return dx * dx + dy * dy <= 1.0
end

local function fparams(f)
  local bob = math.floor(math.sin(f / N * math.pi * 2) * 1.0 + 0.5)
  local open = ({ 0, 1, 2, 2, 1, 0 })[f + 1]
  return 12 + bob, open
end

-- 这一格里一个像素属于哪一部分: "skull" / "jaw" / "mouth" / "tail" / nil
local function part(x, y, f)
  local cy, open = fparams(f)
  if in_ell(x, y, SX, cy, 7.4, 7.0) then return "skull" end
  -- 上颌: 颧骨往下收窄
  if y >= cy + 4 and y <= cy + 7 and math.abs(x - SX - 0.6) <= 5.4 - (y - cy - 4) * 0.55 then return "skull" end
  -- 张嘴的黑缝
  if open > 0 and y > cy + 7 and y <= cy + 7 + open and math.abs(x - SX - 0.6) <= 3.6 then return "mouth" end
  -- 下颌
  local jy0 = cy + 8 + open
  if y >= jy0 and y <= jy0 + 2.6 and math.abs(x - SX - 0.8) <= 4.4 - (y - jy0) * 0.7 then return "jaw" end
  -- 鬼火尾: 从后脑往左拖, 越往左越细, 上下按格起伏, 边上分几条火舌
  if x <= SX - 2 and x >= 0.5 then
    local k = (SX - 2 - x) / (SX - 2.5)          -- 0 = 贴着后脑, 1 = 尾梢
    local cyl = cy + 1.5 + math.sin(x * 0.34 + f * 1.05) * (0.6 + 3.0 * k)
    local hh = 6.4 * (1 - k) ^ 0.85 + 0.5
    hh = hh * (0.78 + 0.22 * math.sin(x * 0.95 + f * 2.1))
    if math.abs(y - cyl) <= hh then return "tail", k, cyl end
  end
  return nil
end

local function paint(img, ox, f, stage)
  local cy, open = fparams(f)
  for y = 0, H - 1 do
    for x = 0, W - 1 do
      local px, py = x + 0.5, y + 0.5
      local p, k, cyl = part(px, py, f)
      if p then
        local col
        if stage == 1 then
          col = OUTLN
        elseif p == "mouth" then
          col = SOCKET
        elseif p == "tail" then
          col = GHOST
          if stage >= 3 and math.abs(py - cyl) > (6.4 * (1 - k) ^ 0.85 + 0.5) * 0.55 then col = GHOST_SH end
          if stage >= 4 and math.abs(py - cyl) < 1.2 + 1.8 * (1 - k) and k < 0.8 then col = GHOST_LT end
        else
          col = BONE
          if stage >= 3 then
            if (px - SX) * 0.35 + (py - cy) * 0.9 > 3.4 then col = BONE_SH end
            if p == "jaw" and py > cy + 9 + open then col = BONE_SH end
          end
          if stage >= 4 then
            if (px - SX) * -0.5 + (py - cy) * -0.85 > 4.4 then col = BONE_LT end
            -- 眼窝 + 眼火(朝右的三四分之一侧脸: 前眼大、后眼小)
            for _, e in ipairs({ { SX + 2.6, 2.3, 2.6 }, { SX - 3.2, 1.8, 2.3 } }) do
              if in_ell(px, py, e[1], cy + 1.2, e[2], e[3]) then
                col = SOCKET
                if in_ell(px, py, e[1], cy + 1.6, e[2] * 0.55, e[3] * 0.55) then col = EYE end
                if in_ell(px, py, e[1], cy + 1.6, 0.55, 0.65) then col = EYE_CORE end
              end
            end
            -- 鼻孔(偏前)
            if py >= cy + 4 and py <= cy + 5.8 and math.abs(px - SX - 1.2) <= (py - cy - 3.4) * 0.55 then col = SOCKET end
            -- 牙缝
            if p == "skull" and py >= cy + 6.4 and math.floor(px) % 2 == 0 and math.abs(px - SX - 0.6) <= 3.8 then col = SOCKET end
            if p == "jaw" and py <= cy + 9 + open and math.floor(px) % 2 == 1 and math.abs(px - SX - 0.8) <= 3.4 then col = SOCKET end
          end
        end
        if stage >= 5 and p ~= "mouth" then
          local e = not (part(px - 1, py, f) and part(px + 1, py, f) and part(px, py - 1, f) and part(px, py + 1, f))
          if e then col = OUTLN end
        end
        img:drawPixel(ox + x, y, col)
      end
    end
  end
end

local img = Image(W * N, H, ColorMode.RGB)
for f = 0, N - 1 do paint(img, f * W, f, 5) end
local spr = Sprite(W * N, H, ColorMode.RGB)
spr.layers[1].name = "undead-skull"
spr:newCel(spr.layers[1], spr.frames[1], img, Point(0, 0))
spr:saveAs(SRC .. "/undead_skull.aseprite")
img:saveAs(OUT .. "/skull.png")

local names = { "1-剪影", "2-平涂", "3-暗部", "4-亮部与眼火", "5-描边完成" }
for st = 1, 5 do
  local si = Image(W * N, H, ColorMode.RGB)
  for f = 0, N - 1 do paint(si, f * W, f, st) end
  si:saveAs(STEPS .. "/" .. names[st] .. ".png")
end
spr:close()
