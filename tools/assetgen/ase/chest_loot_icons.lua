-- chest_loot_icons.lua —— 宝箱龟【藏宝图】15 件战利品图标重画 64×64(用户 11-29「十五个图标应该是要重画的」「用这个工具去画」)
-- CLAUDE.md §10 第 7 条②: Aseprite 后台逐笔画; 每件的关键点逐个手定; 层序 剪影 → 平涂 → 暗部 → 亮部 → 细节 → 描边。
-- 画风对齐现有 64px 装备图标(p2eq_015 荆棘盾 / p2eq_023 / 017 锚 等): 1 像素深色描边、3~4 阶明暗 + 高光点、占满画布、武器斜放(左下柄 → 右上尖)。
-- 后台跑: Aseprite.exe -b --script tools/assetgen/ase/chest_loot_icons.lua
-- 产物: tools/assetgen/ase/chest_loot/<tid>.aseprite(源文件) + 过程图 .out/ase/loot_<tid>_step_N.png + assets/sprites/equip/chest-t-<tid>.png
local OUT = app.params["out"] or "tools/assetgen/ase/chest_loot/"
local PROC = app.params["proc"] or ".out/ase/"
local PNG = app.params["png"] or "assets/sprites/equip/"
local function C(h) return Color{r = tonumber(h:sub(1, 2), 16), g = tonumber(h:sub(3, 4), 16), b = tonumber(h:sub(5, 6), 16)} end
local K = {
  ol = C("1a1420"),
  st0 = C("3e4658"), st1 = C("6a768c"), st2 = C("a2aec2"), st3 = C("dce4f0"), wh = C("ffffff"),
  wd0 = C("3e2214"), wd1 = C("6e4024"), wd2 = C("9c6434"), wd3 = C("c88c50"),
  au0 = C("6a420c"), au1 = C("b07a18"), au2 = C("e8b832"), au3 = C("fff0a0"),
  rd0 = C("4e0c12"), rd1 = C("8e1a22"), rd2 = C("d0343c"), rd3 = C("ff8c8c"),
  gr0 = C("164c18"), gr1 = C("2e8e2e"), gr2 = C("6ad04a"), gr3 = C("c4ff8a"),
  bl0 = C("12306e"), bl1 = C("2464c4"), bl2 = C("4ca8f0"), bl3 = C("b4e8ff"),
  fi0 = C("7a200a"), fi1 = C("d8541a"), fi2 = C("ffa83a"), fi3 = C("fff4b0"),
  pu0 = C("2e1458"), pu1 = C("5a30a8"), pu2 = C("9a6ae8"), pu3 = C("e4d0ff"),
  am0 = C("6a2c08"), am1 = C("b8601a"), am2 = C("eca040"), am3 = C("ffe0a0"),
  gl0 = C("6a8aa0"), gl1 = C("b4d0e0"), gl2 = C("e8f6ff"),
  sk0 = C("4a4e58"), sk1 = C("767c88"), sk2 = C("a4aab4"), sk3 = C("d0d4dc"),
  -- 中间调(11-29 icon_art_audit: 大面积平涂拆两阶)
  rdm = C("b0262e"), rdl = C("e45c64"), stm = C("8792a6"), std = C("2c3242"), glm = C("8ca6ba"), aum = C("946410"),
  pum = C("7a4cd0"), pul = C("c2a2f6"), blm = C("3884d6"), wdm = C("845230"), fim = C("ee7e2a"), skd = C("2a2c34"),
  rdt = C("c8424a"), aut = C("c89a20"), pud = C("4a2690"),
}
local function P(t) local o = {} for i = 1, #t, 2 do o[#o + 1] = Point(t[i], t[i + 1]) end return o end

local spr, cur, name, stepn
local function begin(nm)
  name = nm; stepn = 0
  spr = Sprite(64, 64, ColorMode.RGB)
  spr.layers[1].name = "0 底"
end
local function layer(lname)
  if stepn > 0 then spr:saveCopyAs(PROC .. string.format("loot_%s_step_%d.png", name, stepn)) end
  stepn = stepn + 1
  cur = spr:newLayer(); cur.name = lname
end
local function poly(col, pts) app.useTool{ tool = "contour", color = col, layer = cur, frame = spr.frames[1], points = P(pts) } end
local function line(col, w, pts) app.useTool{ tool = "pencil", color = col, brush = Brush(w), layer = cur, frame = spr.frames[1], points = P(pts) } end
local function dot(col, x, y) app.useTool{ tool = "pencil", color = col, layer = cur, frame = spr.frames[1], points = { Point(x, y) } } end
local function dots(col, t) for i = 1, #t, 2 do dot(col, t[i], t[i + 1]) end end
local function ell(col, cx, cy, rx, ry) app.useTool{ tool = "filled_ellipse", color = col, layer = cur, frame = spr.frames[1], points = { Point(cx - rx, cy - ry), Point(cx + rx, cy + ry) } } end
local function ring(col, cx, cy, rx, ry) app.useTool{ tool = "ellipse", color = col, layer = cur, frame = spr.frames[1], points = { Point(cx - rx, cy - ry), Point(cx + rx, cy + ry) } } end
local function finish()
  spr:saveCopyAs(PROC .. string.format("loot_%s_step_%d.png", name, stepn))
  app.activeSprite = spr
  app.command.FlattenLayers{ visibleOnly = false }
  app.command.Outline{ ui = false, color = K.ol, place = "outside", matrix = "circle", bgColor = Color{r = 0, g = 0, b = 0, a = 0} }
  spr:saveCopyAs(PROC .. string.format("loot_%s_step_%d.png", name, stepn + 1))
  spr:saveAs(OUT .. name .. ".aseprite")
  spr:saveCopyAs(PNG .. "chest-t-" .. name .. ".png")
  spr:close()
end

-- ① 锋利短刃: 短而宽的柳叶刀(和精钢长剑一眼分开: 刃只有长剑一半长、宽一倍), 金色护手 + 皮缠柄 + 圆头
begin("dagger")
layer("1 剪影")
poly(K.st1, {22,42, 26,34, 34,26, 42,20, 50,16, 46,24, 40,32, 32,40, 26,44})   -- 柳叶刃
poly(K.au1, {16,36, 20,32, 32,44, 28,48})                                       -- 护手
poly(K.wd1, {12,50, 20,42, 24,46, 16,54})                                       -- 柄
ell(K.au1, 11, 54, 3, 3)                                                        -- 柄头
layer("2 暗部")
poly(K.st0, {26,44, 32,40, 40,32, 46,24, 50,16, 44,26, 36,36, 28,42})           -- 刃下半阴面
line(K.au0, 1, {18,36, 30,47})
line(K.wd0, 2, {14,52, 22,45})
layer("3 亮部")
line(K.st2, 2, {25,38, 32,30, 40,23, 47,18})
line(K.au2, 1, {17,35, 21,32, 31,42})
dots(K.wd2, {15,49, 17,47, 19,45, 21,43})
layer("4 高光 · 刃口")
line(K.st3, 1, {23,40, 27,33, 35,25, 43,19, 49,16})
dots(K.wh, {44,19, 45,18, 49,16, 34,27})
dots(K.au3, {18,35, 10,53, 11,53})
finish()

-- ② 坚固木盾: 圆盾, 竖木板 + 铁箍 + 中心铁钉凸
begin("wood_shield")
layer("1 剪影")
ell(K.st1, 32, 32, 27, 27)
ell(K.wd2, 32, 32, 23, 23)
layer("2 木板缝 · 暗部")
for _, x in ipairs({20, 27, 34, 41}) do line(K.wd1, 1, {x,11, x,53}) end
poly(K.wd1, {12,40, 20,50, 32,55, 44,52, 52,42, 48,48, 38,53, 26,53, 16,46})
line(K.st0, 2, {9,40, 15,50, 26,57, 38,57, 50,50, 56,40})
layer("3 亮部")
for _, x in ipairs({17, 24, 31, 38}) do line(K.wd3, 1, {x,13, x,24}) end
line(K.st2, 2, {10,24, 16,14, 26,8, 38,8})
layer("4 横铁条 + 铆钉")
poly(K.st1, {9,29, 55,29, 55,35, 9,35})
line(K.st2, 1, {10,30, 54,30})
line(K.st0, 1, {10,35, 54,35})
for _, x in ipairs({13, 22, 42, 51}) do dot(K.st3, x, 32) end
layer("5 中心凸钉")
ell(K.st1, 32, 32, 7, 7)
ell(K.st2, 31, 31, 4, 4)
dots(K.st3, {29,29, 30,29, 29,30})
dots(K.wh, {29,28})
layer("6 中间调")
poly(K.wdm, {33,12, 52,24, 55,32, 52,42, 44,50, 33,53})
for _, x in ipairs({41}) do line(K.wd1, 1, {x,12, x,52}) end
line(K.stm, 2, {54,24, 56,32, 54,40})
layer("7 受光面")
line(K.stm, 3, {8,30, 9,22, 14,14, 22,8, 32,6, 42,8})
line(K.st2, 1, {9,26, 12,18, 18,11, 26,7})
layer("8 受光面 · 补")
line(K.stm, 2, {42,8, 50,13, 54,20})
line(K.stm, 2, {7,32, 8,40})
layer("9 横铁条 + 中心凸钉(压在明暗层之上)")
poly(K.st1, {9,29, 55,29, 55,35, 9,35})
line(K.st2, 1, {10,30, 54,30})
line(K.st0, 1, {10,35, 54,35})
for _, x in ipairs({13, 22, 42, 51}) do dot(K.st3, x, 32) end
ell(K.st1, 32, 32, 7, 7)
ell(K.st2, 31, 31, 4, 4)
dots(K.st3, {29,29, 30,29, 29,30})
dots(K.wh, {29,28})
finish()

-- ③ 海盗龟的小瓶朗姆酒: 圆肚小瓶, 琥珀色酒 + 软木塞 + 骷髅小标签
begin("rum")
layer("1 剪影")
poly(K.gl0, {26,6, 38,6, 38,18, 48,26, 52,38, 50,50, 44,58, 20,58, 14,50, 12,38, 16,26, 26,18})   -- 玻璃本色压暗(深色瓶), 受光面中间调 + 左侧一条亮反光
poly(K.wd2, {25,2, 39,2, 39,9, 25,9})                               -- 软木塞
layer("2 酒液")
poly(K.am1, {15,34, 49,34, 51,42, 49,51, 43,56, 21,56, 15,51, 13,42})
layer("3 暗部")
poly(K.am0, {13,44, 21,55, 43,55, 49,50, 44,53, 22,53})
line(K.gl0, 1, {38,18, 47,26, 51,37, 49,49, 43,57})
line(K.wd1, 1, {25,8, 39,8})
layer("4 亮部 · 液面")
line(K.am2, 1, {16,35, 48,35})
poly(K.am2, {18,38, 26,37, 24,48, 18,46})
line(K.gl2, 2, {18,28, 16,36})
line(K.gl2, 1, {28,8, 28,17})
layer("5 标签 + 高光")
poly(K.wd3, {24,40, 40,40, 40,50, 24,50})
ell(K.wh, 32, 44, 3, 3)
dots(K.ol, {31,44, 33,44, 32,46})
line(K.wd1, 1, {24,50, 40,50})
dots(K.wh, {19,27, 18,29, 47,30, 29,4, 30,4})
layer("6 中间调")
poly(K.gl0, {38,18, 47,26, 51,34, 38,34})
poly(K.glm, {16,26, 26,18, 26,24, 18,32})
poly(K.am0, {36,48, 48,46, 44,54, 36,54})
line(K.wd0, 1, {26,3, 26,8})
layer("7 受光面")
poly(K.gl0, {38,18, 48,26, 52,38, 50,50, 44,58, 40,58, 46,50, 48,38, 44,28, 38,22})   -- 右侧是背光面, 用深色
poly(K.glm, {26,9, 38,9, 38,17, 26,17})
line(K.gl1, 1, {27,10, 27,16})
layer("8 受光面 · 补")
poly(K.glm, {16,26, 24,20, 26,18, 26,24, 20,28, 17,34})
poly(K.glm, {14,40, 16,36, 18,38, 18,50, 20,54, 16,50})
layer("9 玻璃反光")
poly(K.gl1, {15,30, 18,26, 22,24, 20,30, 17,36})
line(K.gl1, 1, {29,9, 29,16})
layer("10 液面亮线 · 瓶口反光")
line(K.am3, 1, {16,36, 46,36})
line(K.am2, 1, {17,37, 30,37})
line(K.gl1, 1, {14,40, 14,48})
line(K.gl1, 1, {35,8, 35,16})
finish()

-- ④ 骰子龟的血筛子: 斜视立方体, 三面三阶红 + 白点
begin("blood_dice")
layer("1 剪影")
poly(K.rd2, {32,6, 56,18, 56,44, 32,58, 8,44, 8,18})
layer("2 三面")
poly(K.rd3, {32,6, 56,18, 32,30, 8,18})                             -- 顶面(最亮)
poly(K.rd1, {32,30, 56,18, 56,44, 32,58})                           -- 右面(暗)
layer("3 棱线 · 暗角")
line(K.rd0, 1, {32,30, 32,58})
line(K.rd0, 1, {33,57, 55,44})
line(K.rd2, 1, {9,19, 31,30})
layer("4 点数(顶 1 · 左 2 · 右 3)")
ell(K.wh, 32, 18, 3, 2)
ell(K.wh, 15, 30, 2, 2); ell(K.wh, 25, 46, 2, 2)
ell(K.st3, 38, 32, 2, 2); ell(K.st3, 44, 39, 2, 2); ell(K.st3, 50, 46, 2, 2)
layer("5 高光 · 血滴")
line(K.wh, 1, {12,18, 30,8})
poly(K.rd1, {40,56, 43,52, 46,56, 43,60})
dots(K.rd3, {42,55})
layer("6 中间调")
poly(K.rdl, {12,18, 32,8, 52,18, 32,28})
line(K.rd3, 1, {9,18, 31,7})
poly(K.rdm, {9,30, 31,42, 31,56, 9,44})
poly(K.rd0, {44,40, 55,34, 55,43, 44,50})
layer("7 受光面")
poly(K.rdt, {32,8, 52,18, 42,23, 22,13})
line(K.rd3, 1, {10,19, 30,29})
line(K.rd3, 1, {9,20, 9,42})
layer("8 顶棱")
line(K.rd3, 1, {33,8, 54,18})
line(K.rd3, 1, {11,17, 31,7})
layer("9 左面受光边")
line(K.rd3, 1, {11,21, 29,31})
line(K.rd3, 1, {34,31, 54,21})
layer("10 点数(压在明暗层之上)")
ell(K.wh, 32, 18, 3, 2)
ell(K.wh, 15, 30, 2, 2)
ell(K.wh, 25, 46, 2, 2)
ell(K.st3, 38, 32, 2, 2)
ell(K.st3, 44, 39, 2, 2)
ell(K.st3, 50, 46, 2, 2)
finish()

-- ⑤ 锁链: 五节链环斜着一环扣一环 —— 正面的是 2 像素粗的椭圆环, 侧面的是一根两头圆的竖条(真链子的样子)
begin("chain")
local links = { {12,52, 0}, {22,42, 1}, {32,32, 0}, {42,22, 1}, {52,12, 0} }
layer("1 剪影 · 链环")
for _, L in ipairs(links) do
  if L[3] == 0 then
    ring(K.st1, L[1], L[2], 9, 6) ring(K.st1, L[1], L[2], 8, 5) ring(K.st1, L[1], L[2], 7, 4)
  else
    local x, y = L[1], L[2]
    poly(K.st1, {x - 2, y + 7, x + 7, y - 2, x + 2, y - 7, x - 7, y + 2})   -- 侧面那节: 斜放的扁椭圆环(手定四角)
  end
end
layer("2 暗部")
for _, L in ipairs(links) do
  if L[3] == 0 then line(K.st0, 1, {L[1] - 7, L[2] + 5, L[1] + 7, L[2] + 5}) ring(K.st0, L[1], L[2], 6, 3)
  else local x, y = L[1], L[2]; poly(K.st0, {x - 2, y + 3, x + 3, y - 2, x + 2, y - 3, x - 3, y + 2}) end   -- 侧面那节中间的缝
end
layer("3 亮部")
for _, L in ipairs(links) do
  if L[3] == 0 then line(K.st3, 1, {L[1] - 6, L[2] - 5, L[1] + 4, L[2] - 5}) line(K.st2, 1, {L[1] - 9, L[2] - 1, L[1] - 9, L[2] + 1})
  else line(K.st3, 1, {L[1] - 6, L[2] + 1, L[1] + 1, L[2] - 6}) line(K.st0, 1, {L[1] - 1, L[2] + 6, L[1] + 6, L[2] - 1}) end
end
layer("4 高光")
for _, L in ipairs(links) do if L[3] == 0 then dot(K.wh, L[1] - 4, L[2] - 5) else dot(K.wh, L[1] - 4, L[2] + 1) end end
layer("5 中间调")
for _, L in ipairs(links) do
  if L[3] == 0 then line(K.stm, 1, {L[1] + 2, L[2] + 4, L[1] + 8, L[2] + 2}) line(K.std, 1, {L[1] - 5, L[2] + 1, L[1] + 5, L[2] + 1})
  else local x, y = L[1], L[2]; line(K.stm, 1, {x, y + 6, x + 6, y}) end
end
layer("6 受光面")
for _, L in ipairs(links) do
  if L[3] == 0 then line(K.st2, 1, {L[1] - 7, L[2] - 4, L[1] + 6, L[2] - 4}) line(K.st2, 1, {L[1] - 8, L[2] - 3, L[1] - 8, L[2] + 2}) line(K.st2, 1, {L[1] + 8, L[2] - 3, L[1] + 8, L[2] - 1})
  else local x, y = L[1], L[2]; line(K.st2, 1, {x - 5, y + 1, x + 1, y - 5}) line(K.st2, 1, {x - 4, y + 3, x + 3, y - 4}) end
end
layer("7 反光")
for _, L in ipairs(links) do if L[3] == 0 then dots(K.sk1, {L[1] - 2, L[2] + 5, L[1], L[2] + 5, L[1] + 2, L[2] + 5}) end end
finish()

-- ⑥ 神奇石头: 圆胖的灰石块, 正面一道发光的蓝色符文
begin("stone")
layer("1 剪影")
poly(K.sk1, {10,36, 14,20, 26,10, 42,10, 54,20, 58,36, 52,50, 36,56, 20,54, 10,46})
layer("2 暗部")
poly(K.sk0, {10,40, 20,52, 36,55, 51,49, 57,37, 50,45, 36,50, 22,48})
layer("3 亮部 · 棱面")
poly(K.sk2, {16,22, 26,12, 40,12, 34,20, 22,26})
line(K.sk3, 1, {18,21, 26,13, 38,13})
dots(K.sk0, {44,30, 45,31, 20,38, 21,39, 48,42})
layer("4 符文(发光)")
line(K.bl1, 3, {26,28, 34,24, 30,34, 40,32, 34,44})
line(K.bl3, 1, {26,28, 34,24, 30,34, 40,32, 34,44})
dots(K.wh, {34,24, 40,32})
layer("5 符文外晕")
for _, q in ipairs({ {24,26}, {36,22}, {42,30}, {36,46}, {28,36} }) do dot(K.bl2, q[1], q[2]) end
finish()

-- ⑦ 精钢长剑: 长剑斜放, 蓝钢刃 + 血槽 + 宽护手 + 宝石柄头
begin("long_sword")
layer("1 剪影")
poly(K.st1, {18,40, 52,6, 58,4, 56,10, 22,44})
poly(K.au1, {10,36, 14,32, 30,48, 26,52})
poly(K.wd1, {9,50, 17,42, 20,45, 12,53})
ell(K.au1, 7, 56, 3, 3)
layer("2 暗部")
poly(K.st0, {21,43, 56,9, 57,5, 22,44})
line(K.au0, 1, {12,36, 28,51})
line(K.wd0, 1, {11,51, 19,44})
layer("3 血槽 · 亮部")
line(K.st2, 1, {24,38, 50,12})
line(K.st3, 1, {19,40, 52,7})
line(K.au2, 1, {11,35, 14,33, 29,47})
layer("4 宝石柄头 · 高光")
dot(K.bl2, 7, 56); dot(K.bl3, 6, 55)
dots(K.wh, {50,9, 51,8, 56,5, 40,20})
layer("5 护手受光边")
line(K.au2, 1, {12,34, 15,32})
line(K.au2, 1, {16,38, 27,49})
dots(K.au3, {13,33, 20,42})
finish()

-- ⑧ 嗜血之刃: 弯刀(刃向外弧), 暗红刃 + 黑柄 + 刃上两滴血
begin("bloodblade")
layer("1 剪影")
poly(K.rd1, {18,42, 26,30, 34,20, 44,12, 56,6, 52,14, 46,24, 38,34, 28,44, 22,46})
poly(K.sk0, {8,52, 16,44, 20,48, 12,56})
poly(K.au1, {13,42, 17,38, 26,47, 22,51})
layer("2 暗部 · 刃背")
line(K.rd0, 2, {22,46, 30,40, 40,30, 48,20, 54,10})
layer("3 亮部 · 刃口")
line(K.rd2, 2, {20,41, 28,30, 37,20, 46,12})
line(K.rd3, 1, {19,40, 27,29, 36,19, 46,11, 55,7})
line(K.sk1, 1, {10,52, 17,45})
line(K.au2, 1, {14,41, 24,50})
layer("4 血滴")
poly(K.rd2, {30,48, 33,44, 36,48, 33,52})
poly(K.rd2, {40,40, 42,37, 44,40, 42,43})
dots(K.rd3, {32,47, 41,39})
dots(K.wh, {44,13, 45,12})
finish()

-- ⑨ 灼热火石: 黑色燧石块, 裂缝里透出橙光, 顶上一簇小火苗
begin("flint")
layer("1 剪影 · 石块")
poly(K.sk0, {8,46, 14,32, 26,26, 42,26, 54,32, 58,46, 50,56, 30,58, 14,56})
layer("2 火苗剪影")
poly(K.fi1, {22,28, 26,16, 30,22, 34,6, 40,20, 44,14, 46,28})
layer("3 石块明暗")
poly(K.sk1, {14,34, 26,28, 40,28, 32,36, 18,40})
poly(C("2a2c34"), {12,50, 22,56, 40,57, 52,54, 57,46, 48,52, 30,54})
layer("4 发光裂缝")
line(K.fi1, 2, {20,44, 28,40, 34,46, 44,40, 50,46})
line(K.fi3, 1, {21,44, 28,41, 34,45, 44,41, 49,46})
line(K.fi2, 1, {34,46, 32,54})
layer("5 火苗内层 · 高光")
poly(K.fi2, {27,28, 29,20, 32,24, 34,12, 38,24, 42,20, 42,28})
poly(K.fi3, {31,28, 33,22, 35,26, 37,20, 38,28})
dots(K.wh, {35,25, 36,24, 18,33})
layer("6 中间调")
poly(K.fim, {24,28, 27,20, 30,24, 31,28})
poly(K.fim, {40,28, 43,18, 45,28})
poly(K.skd, {40,30, 52,34, 56,44, 48,40})
dots(K.sk2, {24,31, 25,31, 30,30})
finish()

-- ⑩ 宝石铠甲: 胸甲正面(肩甲 + 收腰), 中央一颗蓝宝石
begin("gem_armor")
layer("1 剪影")
poly(K.st1, {10,14, 22,8, 32,12, 42,8, 54,14, 56,26, 50,30, 48,46, 40,56, 24,56, 16,46, 14,30, 8,26})
layer("2 暗部 · 收腰")
poly(K.st0, {14,30, 16,46, 24,56, 32,56, 26,48, 20,30})
poly(K.st0, {48,30, 50,26, 56,26, 50,30})
line(K.st0, 1, {32,14, 32,54})
layer("3 金边")
line(K.au1, 2, {10,15, 22,9, 32,13, 42,9, 54,15})
line(K.au1, 1, {17,46, 24,55, 40,55, 47,46})
line(K.au2, 1, {11,14, 21,9})
layer("4 亮部")
poly(K.st2, {20,16, 30,16, 28,30, 22,34})
line(K.st3, 1, {21,17, 29,17})
layer("5 宝石")
poly(K.bl1, {32,22, 39,29, 32,38, 25,29})
poly(K.bl2, {32,23, 37,29, 32,29})
poly(K.bl0, {26,30, 32,37, 32,30})
ring(K.au2, 32, 30, 8, 9)
dots(K.bl3, {31,25, 30,26}); dots(K.wh, {31,24})
finish()

-- ⑪ 淬毒箭矢: 整支箭斜放, 木杆 + 白羽 + 滴绿毒的箭头
begin("poison")
layer("1 剪影")
line(K.wd2, 3, {10,54, 44,20})                                     -- 箭杆
poly(K.gr1, {42,16, 56,6, 48,22, 44,24, 40,20})                     -- 箭头
poly(K.st3, {6,50, 10,44, 16,48, 12,52})                            -- 羽
poly(K.st3, {12,58, 10,54, 16,50, 18,56})
layer("2 暗部")
line(K.wd1, 1, {12,54, 45,21})
poly(K.gr0, {44,24, 48,22, 56,7, 46,18})
line(K.st2, 1, {8,50, 14,48})
line(K.st2, 1, {12,56, 16,52})
layer("3 亮部")
line(K.wd3, 1, {9,52, 42,19})
line(K.gr2, 1, {41,18, 54,8})
dots(K.gr3, {50,10, 51,9})
layer("4 毒液滴")
poly(K.gr2, {44,28, 47,24, 50,28, 47,32})
poly(K.gr2, {50,38, 52,35, 54,38, 52,41})
dots(K.gr3, {46,27, 51,37})
dots(K.wh, {55,7})
finish()

-- ⑫ 凤凰龟雕像: 石座上一只金凤凰 —— 侧脸朝右(尖喙 + 冠羽), 双翅向上展开(翅尖羽毛分叉、尖端烧成橙红), 尾羽像火焰垂到座上
begin("phoenix_statue")
layer("1 剪影 · 石座")
poly(K.sk1, {16,52, 48,52, 52,61, 12,61})
layer("2 剪影 · 尾羽")
poly(K.au1, {28,42, 22,50, 28,48, 32,53, 36,48, 42,50, 36,42})
layer("3 剪影 · 双翅")
poly(K.au1, {28,34, 22,30, 14,22, 6,8, 12,10, 10,4, 18,12, 18,6, 24,16, 26,22, 30,28})
poly(K.au1, {36,34, 42,30, 50,22, 58,8, 52,10, 54,4, 46,12, 46,6, 40,16, 38,22, 34,28})
layer("4 剪影 · 身 + 颈 + 头")
ell(K.au1, 32, 37, 5, 8)
poly(K.au1, {29,32, 30,22, 33,16, 38,14, 41,17, 37,19, 35,24, 35,32})
poly(K.au2, {40,15, 46,17, 40,19})                                    -- 喙
line(K.au2, 1, {33,15, 30,10})
line(K.au2, 1, {35,14, 34,8})                                        -- 冠羽
layer("5 暗部")
poly(K.au0, {28,34, 22,30, 16,24, 22,26, 28,30})
poly(K.au0, {36,34, 42,30, 48,24, 42,26, 36,30})
poly(K.au0, {32,44, 36,40, 37,36, 34,44})
poly(K.sk0, {12,59, 52,59, 52,61, 12,61})
line(K.sk0, 1, {16,53, 48,53})
layer("6 火焰翅尖 · 尾焰")
dots(K.fi1, {6,8, 7,8, 10,4, 18,6, 58,8, 57,8, 54,4, 46,6})
dots(K.fi2, {7,9, 11,5, 18,7, 57,9, 53,5, 46,7})
dots(K.fi1, {22,50, 32,53, 42,50})
layer("7 亮部 · 羽纹")
line(K.au2, 1, {12,12, 18,18, 24,24})
line(K.au2, 1, {52,12, 46,18, 40,24})
line(K.au3, 1, {31,30, 31,42})
line(K.au3, 1, {33,18, 36,16})
layer("8 眼 · 高光")
dot(K.rd2, 37, 16)
dots(K.wh, {30,33, 18,54, 19,54})
layer("9 中间调")
poly(K.aum, {32,30, 36,32, 37,42, 33,45, 32,38})
poly(K.aum, {38,22, 46,12, 52,10, 50,18, 42,26})
poly(K.aum, {18,12, 22,16, 24,22, 18,20, 12,12})
poly(K.aum, {32,48, 36,48, 40,50, 34,52})
line(K.sk2, 1, {18,55, 46,55})
layer("10 受光面")
poly(K.au2, {8,8, 12,10, 18,14, 24,20, 26,26, 22,22, 14,16})
poly(K.au2, {29,32, 31,24, 33,18, 34,24, 32,34})
poly(K.au2, {28,34, 31,36, 30,42, 28,40})
line(K.au2, 1, {44,12, 52,8})
finish()

-- ⑬ 王者之冠: 五齿金冠, 冠身一排宝石, 齿尖小珠
begin("crown")
layer("1 剪影")
poly(K.au1, {8,50, 8,22, 18,34, 24,14, 32,30, 40,14, 46,34, 56,22, 56,50})
layer("2 暗部 · 冠底")
poly(K.au0, {8,44, 56,44, 56,50, 8,50})
poly(K.au0, {40,24, 46,34, 56,24, 56,40, 48,36})
layer("3 亮部")
line(K.au2, 2, {10,40, 54,40})
line(K.au2, 1, {10,26, 17,36, 24,18})
line(K.au3, 1, {9,24, 9,38})
layer("4 宝石")
ell(K.rd2, 32, 42, 3, 3); ell(K.bl2, 20, 42, 2, 2); ell(K.bl2, 44, 42, 2, 2); ell(K.gr2, 12, 46, 1, 1); ell(K.gr2, 52, 46, 1, 1)
dots(K.rd3, {31,41}); dots(K.bl3, {19,41, 43,41})
layer("5 齿尖珠")
for _, q in ipairs({ {8,20}, {24,12}, {40,12}, {56,20} }) do ell(K.st3, q[1], q[2], 2, 2) dot(K.wh, q[1] - 1, q[2] - 1) end
ell(K.rd2, 32, 27, 2, 2)
finish()

-- ⑭ 闪电龟的雷刃: 剑刃本身是一道折线闪电(金黄芯 + 青边), 深蓝护手与柄
begin("thunder")
layer("1 剪影 · 闪电刃")
poly(K.bl2, {16,44, 30,30, 26,28, 42,14, 38,12, 56,4, 46,18, 50,20, 34,34, 38,36, 22,48})
layer("2 柄 · 护手")
poly(K.bl0, {10,38, 14,34, 28,48, 24,52})
poly(K.sk0, {8,52, 16,44, 19,47, 11,55})
layer("3 闪电内芯")
poly(K.au2, {20,43, 32,31, 29,30, 42,17, 40,16, 52,8, 45,17, 47,19, 34,32, 36,34, 23,45})
layer("4 白芯 · 高光")
line(K.au3, 1, {22,43, 31,32, 41,18, 51,9})
dots(K.wh, {52,8, 53,7, 41,18})
line(K.bl1, 1, {12,36, 26,50})
line(K.sk1, 1, {10,52, 16,46})
layer("5 电火花")
dots(K.bl3, {58,8, 56,12, 12,30, 46,26, 50,24})
dots(K.au3, {57,10, 48,27})
layer("6 中间调")
poly(K.blm, {22,48, 34,34, 38,36, 23,49})
poly(K.blm, {46,18, 56,4, 50,20})
poly(K.blm, {30,30, 26,28, 32,24})
layer("7 受光面")
poly(K.aut, {23,45, 34,32, 36,34, 24,46})
poly(K.aut, {45,17, 52,8, 47,19})
line(K.au3, 1, {21,42, 30,32})
layer("8 受光面 · 补")
poly(K.aut, {29,30, 40,18, 42,17, 33,30})
poly(K.aut, {34,32, 46,20, 47,19, 36,33})
finish()

-- ⑮ 星际龟的星辉: 四芒星 + 内层亮芯 + 周围小星点(紫蓝星空色)
begin("starlight")
layer("1 剪影 · 四芒星")
poly(K.pu1, {32,2, 37,26, 62,32, 37,38, 32,62, 27,38, 2,32, 27,26})
layer("2 斜向短芒")
poly(K.pu1, {14,14, 30,28, 28,30})
poly(K.pu1, {50,14, 36,30, 34,28})
poly(K.pu1, {14,50, 28,34, 30,36})
poly(K.pu1, {50,50, 34,36, 36,34})
layer("3 暗部")
poly(K.pu0, {32,62, 27,38, 32,40})
poly(K.pu0, {62,32, 37,38, 40,32})
layer("4 亮芯")
poly(K.pu2, {32,10, 35,28, 54,32, 35,36, 32,54, 29,36, 10,32, 29,28})
ell(K.pu3, 32, 32, 5, 5)
ell(K.wh, 32, 32, 2, 2)
layer("5 星点")
for _, q in ipairs({ {10,10}, {54,8}, {56,54}, {8,54}, {46,20}, {18,44} }) do dot(K.pu3, q[1], q[2]) end
dots(K.wh, {32,4, 60,32, 32,60, 4,32})
layer("6 中间调")
poly(K.pum, {32,32, 37,38, 32,54, 29,38})
poly(K.pum, {32,32, 37,36, 54,32, 37,38})
poly(K.pul, {32,12, 34,26, 32,30, 30,26})
poly(K.pul, {12,32, 26,30, 30,32, 26,34})
ell(K.pu2, 32, 32, 6, 6)
ell(K.pu3, 32, 32, 3, 3)
dot(K.wh, 32, 32)
layer("7 受光面")
poly(K.pud, {32,62, 30,48, 32,44, 34,48})
poly(K.pud, {62,32, 48,30, 44,32, 48,34})
poly(K.pul, {32,6, 34,20, 32,24, 30,20})
poly(K.pul, {6,32, 20,30, 24,32, 20,34})
poly(K.pul, {29,28, 32,26, 35,28, 32,30})
finish()

print("ok")
