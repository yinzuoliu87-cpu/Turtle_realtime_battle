-- pestle_tide.lua —— 090 镇海杵 招牌部分手画(CLAUDE.md §10 第 7 条②: 像人一样操作 Aseprite 一笔笔画)
-- 后台跑: Aseprite.exe -b --script tools/assetgen/ase/pestle_tide.lua
-- 画法(如实): 每帧的剪影是我逐帧定的关键点(下面 KEY 表里一帧一组, 不是公式循环生成);
--   每一笔都用 Aseprite 自己的工具 —— contour(轮廓填充) 画剪影 / 平涂 / 亮部, pencil(铅笔) 点高光、白沫和水珠,
--   最后 Edit > FX > Outline 描深海色外边。每步存一张过程图(.out/ase/pestle_<名>_step_N.png)。
-- 产物: tools/assetgen/ase/pestle/<名>.aseprite(源文件, 每步一个图层)
--   splash  竖水花柱 24×48 ×6 帧(起跳水爆 / 砸地一圈水花柱 / 浪潮命中)
--   crest   浪头段   32×24 ×6 帧(砸地巨浪冲击环: 一圈浪头段往外推)
--   foam    白沫团   16×12 ×4 帧(落点预警潮圈: 一圈白沫团绕着转)
--   orb     浪潮水球 16×16 ×4 帧(弹跳浪潮的头)
--   whirl   漩涡     48×48 ×4 帧(落点中心)
local OUT = app.params["out"] or "tools/assetgen/ase/pestle/"
local PROC = app.params["proc"] or ".out/ase/"

local C = {
  out  = Color{r=0x0a, g=0x1e, b=0x3c},
  deep = Color{r=0x14, g=0x5a, b=0xb0},
  sea  = Color{r=0x2e, g=0x9a, b=0xe8},
  lite = Color{r=0x7c, g=0xd4, b=0xff},
  foam = Color{r=0xe6, g=0xf7, b=0xff},
  hot  = Color{r=0xff, g=0xff, b=0xff},
}

local function P(t)
  local out = {}
  for i = 1, #t, 2 do out[#out + 1] = Point(t[i], t[i + 1]) end
  return out
end

-- 按某个中心横向收窄(内层: 平涂 / 亮部比剪影窄一圈, 顶点高度不变); cy 给了就是同心缩(圆形的水球 / 漩涡用, 否则会画成竖条纹)
local function narrow(pts, cx, k, cy)
  local out = {}
  for _, p in ipairs(pts) do
    local y = p.y
    if cy then y = math.floor(cy + (p.y - cy) * k + 0.5) end
    out[#out + 1] = Point(math.floor(cx + (p.x - cx) * k + 0.5), y)
  end
  return out
end

local function sheet(name, W, H, keys, cx, fps, cy, arms)
  local N = #keys
  local spr = Sprite(W, H, ColorMode.RGB)
  for i = 2, N do spr:newEmptyFrame() end
  for i = 1, N do spr.frames[i].duration = 1 / fps end
  spr.layers[1].name = "0 底"
  local n = 0
  local function step(lname, fn)
    local l = spr:newLayer()
    l.name = lname
    for f = 1, N do fn(l, f, keys[f]) end
    n = n + 1
    spr:saveCopyAs(PROC .. string.format("pestle_%s_step_%d.png", name, n))
  end
  step("1 剪影", function(l, f, k) app.useTool{ tool = "contour", color = C.deep, points = P(k.s), layer = l, frame = spr.frames[f] } end)
  step("2 平涂", function(l, f, k) app.useTool{ tool = "contour", color = C.sea, points = narrow(P(k.s), cx, cy and 0.8 or 0.74, cy), layer = l, frame = spr.frames[f] } end)
  step("3 亮部", function(l, f, k)
    if arms then
      -- 漩涡: 亮部是三道往里卷的白沫臂, 每臂 10 个落笔点连成一笔(画笔 2 像素), 中心一个深色涡眼
      for a = 0, 2 do
        local pts = {}
        for i = 1, 10 do pts[#pts + 1] = Point(k.foam[(a * 10 + i) * 2 - 1], k.foam[(a * 10 + i) * 2]) end
        app.useTool{ tool = "pencil", color = C.lite, brush = Brush(3), points = pts, layer = l, frame = spr.frames[f] }
        app.useTool{ tool = "pencil", color = C.foam, brush = Brush(1), points = pts, layer = l, frame = spr.frames[f] }
      end
      app.useTool{ tool = "contour", color = C.out, points = P{21,20, 27,20, 28,25, 24,28, 20,25}, layer = l, frame = spr.frames[f] }
    else
      app.useTool{ tool = "contour", color = C.lite, points = narrow(P(k.s), cx, 0.42, cy), layer = l, frame = spr.frames[f] }
    end
  end)
  step("4 高光", function(l, f, k)
    if k.hl then app.useTool{ tool = "pencil", color = C.hot, points = P(k.hl), layer = l, frame = spr.frames[f] } end
  end)
  step("5 白沫水珠", function(l, f, k)
    if k.foam and not arms then
      for i = 1, #k.foam, 2 do
        app.useTool{ tool = "pencil", color = C.foam, points = { Point(k.foam[i], k.foam[i + 1]) }, layer = l, frame = spr.frames[f] }
      end
    end
    if k.drops then
      for i = 1, #k.drops, 2 do
        local x, y = k.drops[i], k.drops[i + 1]
        app.useTool{ tool = "pencil", color = C.lite, points = { Point(x, y), Point(x + 1, y), Point(x, y + 1), Point(x + 1, y + 1) }, layer = l, frame = spr.frames[f] }
        app.useTool{ tool = "pencil", color = C.hot, points = { Point(x, y) }, layer = l, frame = spr.frames[f] }
      end
    end
  end)
  app.activeSprite = spr
  app.command.FlattenLayers{ visibleOnly = false }
  for f = 1, N do
    app.activeFrame = spr.frames[f]
    app.command.Outline{ ui = false, color = C.out, place = "outside", matrix = "circle", bgColor = Color{r=0, g=0, b=0, a=0} }
  end
  n = n + 1
  spr:saveCopyAs(PROC .. string.format("pestle_%s_step_%d.png", name, n))
  spr:saveAs(OUT .. name .. ".aseprite")
  spr:close()
  return n
end

-- ── splash 竖水花柱 24×48: 冒头 → 冲起 → 冠口张开 → 顶点碎成水珠 → 回落 → 底部白沫 ──
local SPLASH = {
  { s = {3,47, 5,42, 8,38, 12,36, 16,38, 19,42, 21,47}, hl = {11,39, 12,38, 13,39}, foam = {4,46, 8,45, 12,46, 16,45, 20,46, 6,44, 18,44} },
  { s = {5,47, 7,37, 8,28, 10,21, 12,18, 14,21, 16,28, 17,37, 19,47}, hl = {12,22, 12,26, 12,30, 11,34}, foam = {10,19, 13,19, 5,46, 19,46, 12,47}, drops = {7,22, 16,21} },
  { s = {6,47, 8,35, 9,22, 6,13, 9,14, 12,9, 15,14, 18,13, 15,22, 16,35, 18,47}, hl = {12,12, 12,16, 12,21, 12,27, 11,33}, foam = {7,13, 9,13, 12,10, 15,13, 17,13, 11,11, 13,11}, drops = {4,10, 19,9, 11,5} },
  { s = {7,47, 9,34, 10,19, 8,11, 11,12, 12,7, 13,12, 16,11, 14,19, 15,34, 17,47}, hl = {12,10, 12,15, 12,22}, foam = {8,11, 12,8, 16,11, 10,12, 14,12}, drops = {3,6, 20,5, 8,2, 16,1, 12,3} },
  { s = {8,47, 10,37, 11,27, 12,23, 13,27, 14,37, 16,47}, hl = {12,26, 12,31}, foam = {12,24, 7,46, 17,46}, drops = {3,15, 20,14, 6,10, 18,9, 11,18, 14,13} },
  { s = {4,47, 7,43, 12,41, 17,43, 20,47}, hl = {11,43, 12,42, 13,43}, foam = {5,46, 8,44, 11,42, 13,42, 16,44, 19,46, 9,45, 15,45}, drops = {2,32, 21,30, 5,24, 19,25} },
}

-- ── crest 浪头段 32×24(站在地上, 左右对称): 涌起 → 拱起 → 浪尖带飞沫 → 碎开 → 塌成白沫 → 低沫 ──
local CREST = {
  { s = {0,23, 6,19, 12,16, 16,15, 20,16, 26,19, 31,23}, hl = {13,17, 16,16, 19,17}, foam = {15,16, 17,16} },
  { s = {0,23, 6,17, 11,11, 16,9, 21,11, 26,17, 31,23}, hl = {12,12, 14,10, 16,10, 18,10, 20,12}, foam = {15,10, 17,10, 13,11, 19,11} },
  { s = {0,23, 5,16, 10,8, 13,4, 16,6, 19,3, 22,8, 27,16, 31,23}, hl = {11,9, 13,6, 16,7, 19,5, 21,9}, foam = {13,5, 19,4, 16,7, 12,6, 20,6}, drops = {9,2, 23,1, 16,1} },
  { s = {0,23, 5,15, 9,9, 12,6, 16,8, 20,5, 23,9, 27,15, 31,23}, hl = {10,10, 16,9, 22,10}, foam = {11,7, 13,7, 15,8, 17,8, 19,6, 21,7, 9,9, 23,9}, drops = {6,3, 26,2, 14,2, 19,1, 3,7, 28,6} },
  { s = {0,23, 6,18, 11,14, 16,13, 21,14, 26,18, 31,23}, foam = {8,16, 10,15, 12,14, 14,14, 16,14, 18,14, 20,14, 22,15, 24,16, 11,16, 16,16, 21,16}, drops = {4,10, 27,9, 16,8} },
  { s = {0,23, 8,20, 16,19, 24,20, 31,23}, foam = {6,21, 9,20, 12,20, 15,20, 18,20, 21,20, 24,21, 10,21, 20,21} },
}

-- ── foam 白沫团 16×12(铺在地上): 一团白沫鼓起 → 散 → 再聚 ──
local FOAM = {
  { s = {1,10, 3,6, 6,4, 9,3, 12,4, 14,7, 15,10}, hl = {7,5, 8,4, 9,4}, foam = {4,7, 6,6, 9,5, 11,6, 13,8} },
  { s = {1,10, 2,7, 5,5, 8,2, 11,3, 13,5, 15,10}, hl = {8,3, 9,3}, foam = {3,8, 5,6, 8,4, 10,4, 12,6, 7,7, 10,7} },
  { s = {0,10, 3,7, 7,6, 10,5, 13,6, 15,10}, foam = {2,9, 4,8, 6,7, 9,6, 11,6, 13,8, 5,9, 10,8} },
  { s = {1,10, 4,6, 7,5, 9,4, 12,5, 15,8, 15,10}, hl = {8,5, 9,5}, foam = {4,8, 6,7, 9,6, 12,7, 7,9, 11,9} },
}

-- ── orb 浪潮水球 16×16: 圆水球, 亮面与白沫卷绕着转 ──
local ORB = {
  { s = {8,1, 12,3, 14,7, 14,10, 12,13, 8,15, 4,13, 2,10, 2,6, 4,3}, hl = {5,4, 6,4, 5,5}, foam = {10,12, 11,11, 12,10, 9,13} },
  { s = {8,1, 12,2, 14,6, 15,9, 12,13, 8,14, 4,13, 1,9, 2,5, 5,2}, hl = {6,3, 7,3, 6,4}, foam = {12,8, 12,9, 12,10, 11,12} },
  { s = {7,1, 11,2, 14,6, 14,10, 12,14, 8,15, 4,13, 2,9, 2,5, 4,2}, hl = {9,3, 10,3, 10,4}, foam = {4,10, 5,11, 6,12, 7,13} },
  { s = {8,1, 12,3, 15,7, 14,11, 11,14, 7,15, 3,12, 1,8, 3,4, 5,2}, hl = {11,5, 11,6, 12,6}, foam = {3,6, 3,7, 4,9, 3,8} },
}

-- ── whirl 漩涡 48×48(铺在地上): 外圈水面 + 三道往里卷的白沫臂, 每帧臂的落笔点我逐帧定(转 30°) ──
local WHIRL = {
  { s = {24,2, 36,6, 44,14, 46,24, 42,36, 32,44, 24,46, 14,43, 5,35, 2,24, 6,12, 14,5},
    hl = {24,22, 25,22, 24,23, 25,23},
    foam = {24,4, 30,5, 35,8, 39,12, 41,17, 40,22, 37,25, 33,26, 29,25, 27,24,
            43,30, 40,35, 35,39, 29,41, 24,41, 19,39, 16,35, 16,31, 18,28, 21,26,
            6,27, 6,21, 8,15, 12,11, 17,9, 21,10, 23,13, 23,17, 22,20, 23,21} },
  { s = {24,2, 35,5, 44,13, 46,25, 43,35, 33,43, 23,46, 13,42, 5,34, 2,23, 6,13, 15,5},
    hl = {24,22, 25,22, 24,23, 25,23},
    foam = {33,6, 38,10, 41,15, 42,21, 40,26, 36,29, 32,30, 28,28, 26,26, 25,25,
            36,41, 30,43, 24,43, 18,41, 14,37, 12,32, 13,27, 16,25, 20,24, 22,24,
            6,17, 9,12, 14,9, 19,8, 24,9, 27,12, 28,16, 27,19, 25,21, 24,21} },
  { s = {25,2, 36,6, 45,14, 46,24, 42,35, 32,44, 24,46, 13,43, 4,35, 2,24, 5,13, 14,5},
    hl = {24,22, 25,22, 24,23, 25,23},
    foam = {41,13, 44,19, 44,25, 41,30, 37,33, 33,34, 29,32, 27,29, 26,27, 25,25,
            27,44, 21,44, 16,41, 12,37, 10,32, 11,27, 14,24, 17,22, 20,22, 22,23,
            10,10, 15,7, 21,6, 26,8, 29,11, 30,15, 29,19, 27,21, 25,22, 24,22} },
  { s = {24,2, 35,6, 44,13, 46,24, 43,36, 33,44, 24,46, 14,43, 5,35, 2,25, 5,13, 14,5},
    hl = {24,22, 25,22, 24,23, 25,23},
    foam = {44,23, 43,29, 40,34, 36,37, 31,38, 27,36, 25,33, 24,30, 24,27, 24,25,
            17,42, 12,39, 8,34, 7,28, 9,23, 12,20, 16,19, 20,20, 22,21, 23,22,
            20,5, 26,4, 31,6, 34,10, 34,15, 32,18, 29,20, 27,21, 25,22, 24,22} },
}

local total = 0
total = total + sheet("splash", 24, 48, SPLASH, 12, 12)
total = total + sheet("crest", 32, 24, CREST, 16, 12)
total = total + sheet("foam", 16, 12, FOAM, 8, 8)
total = total + sheet("orb", 16, 16, ORB, 8, 12, 8)
total = total + sheet("whirl", 48, 48, WHIRL, 24, 10, 24, true)
print("ok " .. total .. " steps")
