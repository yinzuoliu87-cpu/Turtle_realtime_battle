-- pestle_tide2.lua —— 090 镇海杵第三版补画(CLAUDE.md §10 第 7 条②: Aseprite 后台逐笔画, 形状关键点逐帧手定)
-- 后台跑: Aseprite.exe -b --script tools/assetgen/ase/pestle_tide2.lua
-- 产物 tools/assetgen/ase/pestle/<名>.aseprite + 过程图 .out/ase/pestle_<名>_step_N.png
--   band   浪带   64×32 ×1(左右无缝, 贴在 3D 水墙 / 水柱网格上横向滚动): 底部深海 → 水身 → 两个浪峰 + 白沫冠
--   chunk  水块   16×16 ×4(四种形状, 落地砸出去的水团)
--   shard  白沫碎 12×8  ×4(四种碎沫片)
--   puddle 水坑   96×64 ×1(贴地: 不规则水洼 + 一圈湿边 + 反光)
local OUT = app.params["out"] or "tools/assetgen/ase/pestle/"
local PROC = app.params["proc"] or ".out/ase/"
local C = {
  out  = Color{r=0x0a, g=0x1e, b=0x3c},
  deep = Color{r=0x14, g=0x5a, b=0xb0},
  sea  = Color{r=0x2e, g=0x9a, b=0xe8},
  lite = Color{r=0x7c, g=0xd4, b=0xff},
  foam = Color{r=0xe6, g=0xf7, b=0xff},
  hot  = Color{r=0xff, g=0xff, b=0xff},
  wet  = Color{r=0x0c, g=0x30, b=0x5c},
}
local function P(t)
  local o = {}
  for i = 1, #t, 2 do o[#o + 1] = Point(t[i], t[i + 1]) end
  return o
end
local function newsprite(W, H, N)
  local spr = Sprite(W, H, ColorMode.RGB)
  for i = 2, N do spr:newEmptyFrame() end
  spr.layers[1].name = "0 底"
  return spr
end
local function lay(spr, name)
  local l = spr:newLayer()
  l.name = name
  return l
end
local function finish(spr, name, n, outline)
  app.activeSprite = spr
  app.command.FlattenLayers{ visibleOnly = false }
  if outline then
    for f = 1, #spr.frames do
      app.activeFrame = spr.frames[f]
      app.command.Outline{ ui = false, color = C.out, place = "outside", matrix = "circle", bgColor = Color{r=0, g=0, b=0, a=0} }
    end
  end
  spr:saveCopyAs(PROC .. string.format("pestle_%s_step_%d.png", name, n + 1))
  spr:saveAs(OUT .. name .. ".aseprite")
  spr:close()
end
local function step(spr, name, n, lname, fn)
  local l = lay(spr, lname)
  for f = 1, #spr.frames do fn(l, f) end
  spr:saveCopyAs(PROC .. string.format("pestle_%s_step_%d.png", name, n))
end

-- ── band 浪带 64×32(x=0 与 x=63 高度相同 ⇒ 横向无缝) ──
do
  local spr = newsprite(64, 32, 1)
  local name = "band"
  -- 水身(到底边, 底下深)
  step(spr, name, 1, "1 水身", function(l, f)
    app.useTool{ tool = "contour", color = C.deep, layer = l, frame = spr.frames[f], points = P{0,31, 0,12, 6,10, 12,7, 16,5, 20,7, 26,11, 32,13, 38,10, 44,6, 48,4, 52,6, 58,10, 63,12, 63,31} }
  end)
  step(spr, name, 2, "2 平涂", function(l, f)
    app.useTool{ tool = "contour", color = C.sea, layer = l, frame = spr.frames[f], points = P{0,24, 0,14, 6,12, 12,9, 16,7, 20,9, 26,13, 32,15, 38,12, 44,8, 48,6, 52,8, 58,12, 63,14, 63,24, 48,22, 32,25, 16,22} }
  end)
  step(spr, name, 3, "3 亮部 浪脸", function(l, f)
    app.useTool{ tool = "contour", color = C.lite, layer = l, frame = spr.frames[f], points = P{9,11, 13,8, 16,7, 19,9, 17,15, 13,17} }
    app.useTool{ tool = "contour", color = C.lite, layer = l, frame = spr.frames[f], points = P{41,10, 45,7, 48,6, 51,8, 49,14, 45,16} }
  end)
  step(spr, name, 4, "4 白沫冠", function(l, f)
    app.useTool{ tool = "pencil", color = C.foam, brush = Brush(2), layer = l, frame = spr.frames[f], points = P{6,10, 10,8, 13,6, 16,5, 19,6, 22,8, 25,10} }
    app.useTool{ tool = "pencil", color = C.foam, brush = Brush(2), layer = l, frame = spr.frames[f], points = P{38,9, 42,7, 45,5, 48,4, 51,5, 54,7, 57,9} }
    for _, q in ipairs({ {15,5}, {16,5}, {47,4}, {48,4} }) do app.useTool{ tool = "pencil", color = C.hot, layer = l, frame = spr.frames[f], points = { Point(q[1], q[2]) } } end
  end)
  step(spr, name, 5, "5 水纹", function(l, f)
    for _, s in ipairs({ {2,20, 8,19, 12,20}, {20,21, 27,20, 31,21}, {35,19, 41,18, 46,19}, {52,21, 58,20, 62,21}, {6,27, 12,26}, {40,27, 47,26} }) do
      app.useTool{ tool = "pencil", color = C.lite, layer = l, frame = spr.frames[f], points = P(s) }
    end
  end)
  finish(spr, name, 5, false)
end

-- ── chunk 水块 16×16 ×4 ──
do
  local KEYS = {
    {2,9, 4,4, 8,2, 12,3, 14,7, 13,12, 9,14, 4,13},
    {3,7, 6,3, 11,2, 14,5, 13,10, 10,14, 5,13, 2,11},
    {2,8, 5,5, 7,2, 10,4, 13,3, 14,8, 11,13, 6,14, 3,12},
    {4,6, 8,3, 12,4, 13,8, 12,12, 7,14, 3,11},
  }
  local HL = { {6,5, 7,4}, {7,4, 8,4}, {6,5, 7,5}, {8,5, 9,5} }
  local spr = newsprite(16, 16, 4)
  local name = "chunk"
  step(spr, name, 1, "1 剪影", function(l, f) app.useTool{ tool = "contour", color = C.deep, layer = l, frame = spr.frames[f], points = P(KEYS[f]) } end)
  step(spr, name, 2, "2 平涂", function(l, f)
    local k = KEYS[f]; local s = {}
    for i = 1, #k, 2 do s[#s + 1] = math.floor(8 + (k[i] - 8) * 0.72 + 0.5); s[#s + 1] = math.floor(7 + (k[i + 1] - 8) * 0.72 + 0.5) end
    app.useTool{ tool = "contour", color = C.sea, layer = l, frame = spr.frames[f], points = P(s) }
  end)
  step(spr, name, 3, "3 高光", function(l, f) app.useTool{ tool = "pencil", color = C.hot, layer = l, frame = spr.frames[f], points = P(HL[f]) } end)
  finish(spr, name, 3, true)
end

-- ── shard 白沫碎 12×8 ×4 ──
do
  local KEYS = {
    {1,5, 3,2, 7,1, 10,3, 9,6, 4,7},
    {1,4, 4,1, 9,2, 11,5, 7,7, 3,7},
    {2,6, 3,3, 6,1, 9,2, 11,6, 6,7},
    {1,3, 5,1, 10,2, 11,4, 8,7, 2,6},
  }
  local spr = newsprite(12, 8, 4)
  local name = "shard"
  step(spr, name, 1, "1 白沫", function(l, f) app.useTool{ tool = "contour", color = C.foam, layer = l, frame = spr.frames[f], points = P(KEYS[f]) } end)
  step(spr, name, 2, "2 暗边", function(l, f)
    local k = KEYS[f]
    app.useTool{ tool = "pencil", color = C.lite, layer = l, frame = spr.frames[f], points = P{k[#k - 1], k[#k], k[1], k[2]} }
  end)
  step(spr, name, 3, "3 亮点", function(l, f) app.useTool{ tool = "pencil", color = C.hot, layer = l, frame = spr.frames[f], points = P{5, 3} } end)
  finish(spr, name, 3, false)
end

-- ── puddle 水坑 96×64(贴地, 俯视) ──
do
  local spr = newsprite(96, 64, 1)
  local name = "puddle"
  step(spr, name, 1, "1 湿边", function(l, f)
    app.useTool{ tool = "contour", color = C.wet, layer = l, frame = spr.frames[f], points = P{4,30, 9,17, 20,8, 36,4, 52,6, 66,3, 80,9, 90,20, 92,34, 86,48, 72,57, 54,60, 38,61, 22,56, 10,46} }
  end)
  step(spr, name, 2, "2 水面", function(l, f)
    app.useTool{ tool = "contour", color = C.deep, layer = l, frame = spr.frames[f], points = P{12,30, 16,20, 26,13, 40,10, 54,12, 66,9, 78,14, 84,24, 85,35, 79,45, 67,51, 52,53, 38,54, 25,50, 16,42} }
  end)
  step(spr, name, 3, "3 浅水", function(l, f)
    app.useTool{ tool = "contour", color = C.sea, layer = l, frame = spr.frames[f], points = P{22,28, 28,20, 40,16, 54,18, 66,16, 75,22, 76,32, 70,40, 56,44, 40,45, 28,40} }
  end)
  step(spr, name, 4, "4 反光", function(l, f)
    app.useTool{ tool = "pencil", color = C.lite, brush = Brush(2), layer = l, frame = spr.frames[f], points = P{30,24, 38,20, 48,19} }
    app.useTool{ tool = "pencil", color = C.foam, layer = l, frame = spr.frames[f], points = P{34,22, 40,20} }
    app.useTool{ tool = "pencil", color = C.foam, layer = l, frame = spr.frames[f], points = P{60,21, 64,22} }
    app.useTool{ tool = "pencil", color = C.foam, layer = l, frame = spr.frames[f], points = P{58,36, 62,35} }
  end)
  step(spr, name, 5, "5 涟漪", function(l, f)
    app.useTool{ tool = "pencil", color = C.lite, layer = l, frame = spr.frames[f], points = P{20,44, 28,48, 40,50, 54,49, 66,45, 74,40} }
  end)
  finish(spr, name, 5, false)
end
print("ok")
