-- pestle_tide3.lua —— 090 镇海杵预警区「雷电雾」(用户 11-29「预警区内部…要有雷电雾那种特效」)
-- CLAUDE.md §10 第 7 条②: Aseprite 后台逐笔画, 闪电折线 / 云团轮廓的关键点逐帧手定
-- 后台跑: Aseprite.exe -b --script tools/assetgen/ase/pestle_tide3.lua
-- 产物 tools/assetgen/ase/pestle/<名>.aseprite + 过程图 .out/ase/pestle_<名>_step_N.png
--   bolth  横向雷弧 64×24, 4 种 × 3 帧(亮 → 细 → 断), 帧序 = 种1帧1, 种1帧2, 种1帧3, 种2帧1 …(共 12 帧)
--   boltv  竖向落雷 24×64, 3 种 × 3 帧(共 9 帧), 底边 = 地面
--   storm  雷云团   48×32 ×4(翻滚): 暗底 → 中间调 → 受光边
local OUT = app.params["out"] or "tools/assetgen/ase/pestle/"
local PROC = app.params["proc"] or ".out/ase/"
local C = {
  glow = Color{r=0x1c, g=0x6c, b=0xd8},   -- 电光外晕(深电蓝)
  arc  = Color{r=0x6c, g=0xe8, b=0xff},   -- 电弧(青)
  core = Color{r=0xff, g=0xff, b=0xff},   -- 芯(白)
  fogd = Color{r=0x14, g=0x22, b=0x3a},   -- 雷云暗底
  fogm = Color{r=0x24, g=0x3e, b=0x66},   -- 雷云中间调
  fogl = Color{r=0x58, g=0x9c, b=0xd4},   -- 雷云受光边
  fogh = Color{r=0x9c, g=0xdc, b=0xff},   -- 雷云内电光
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
local function step(spr, name, n, lname, fn)
  local l = spr:newLayer()
  l.name = lname
  for f = 1, #spr.frames do fn(l, f) end
  spr:saveCopyAs(PROC .. string.format("pestle_%s_step_%d.png", name, n))
end
local function finish(spr, name, n)
  app.activeSprite = spr
  app.command.FlattenLayers{ visibleOnly = false }
  spr:saveCopyAs(PROC .. string.format("pestle_%s_step_%d.png", name, n + 1))
  spr:saveAs(OUT .. name .. ".aseprite")
  spr:close()
end
local function line(l, fr, col, w, pts)
  app.useTool{ tool = "pencil", color = col, brush = Brush(w), layer = l, frame = fr, points = P(pts) }
end
-- 把折线拆成若干段, 只画 keep 里标 1 的段(第 3 帧「断」用)
local function broken(l, fr, col, w, pts, keep)
  local seg = 0
  for i = 1, #pts - 2, 2 do
    seg = seg + 1
    if keep[(seg - 1) % #keep + 1] == 1 then
      line(l, fr, col, w, { pts[i], pts[i + 1], pts[i + 2], pts[i + 3] })
    end
  end
end

-- ── bolth 横向雷弧 64×24 ── 主干 + 一条分叉(关键点手定)
do
  local MAIN = {
    {1,12, 8,9, 13,14, 20,8, 27,13, 33,10, 40,16, 46,11, 53,13, 58,9, 63,12},
    {1,13, 7,15, 12,10, 18,12, 24,7, 31,11, 37,9, 43,15, 50,12, 56,14, 63,11},
    {1,11, 6,8, 12,12, 17,17, 24,13, 30,15, 36,10, 42,12, 48,7, 55,11, 63,13},
    {1,12, 9,14, 14,9, 21,11, 26,16, 32,12, 38,14, 44,8, 50,10, 57,15, 63,12},
  }
  local BR = {
    {27,13, 30,18, 35,20, 38,23},
    {37,9, 40,4, 45,3, 48,0},
    {17,17, 20,21, 25,22},
    {44,8, 47,4, 52,2, 55,0},
  }
  local spr = newsprite(64, 24, 12)
  local name = "bolth"
  local function V(f) return math.floor((f - 1) / 3) + 1, (f - 1) % 3 + 1 end
  step(spr, name, 1, "1 外晕", function(l, f)
    local v, k = V(f)
    if k == 1 then line(l, spr.frames[f], C.glow, 4, MAIN[v]); line(l, spr.frames[f], C.glow, 3, BR[v])
    elseif k == 2 then line(l, spr.frames[f], C.glow, 3, MAIN[v]) end
  end)
  step(spr, name, 2, "2 电弧", function(l, f)
    local v, k = V(f)
    if k == 1 then line(l, spr.frames[f], C.arc, 2, MAIN[v]); line(l, spr.frames[f], C.arc, 1, BR[v])
    elseif k == 2 then line(l, spr.frames[f], C.arc, 2, MAIN[v]); line(l, spr.frames[f], C.arc, 1, {BR[v][1], BR[v][2], BR[v][3], BR[v][4]})
    else broken(l, spr.frames[f], C.arc, 1, MAIN[v], {1, 0, 1, 1, 0}) end
  end)
  step(spr, name, 3, "3 白芯", function(l, f)
    local v, k = V(f)
    if k == 1 then line(l, spr.frames[f], C.core, 1, MAIN[v])
    elseif k == 2 then broken(l, spr.frames[f], C.core, 1, MAIN[v], {1, 1, 0}) end
  end)
  finish(spr, name, 3)
end

-- ── boltv 竖向落雷 24×64 ── 底部落地闪
do
  local MAIN = {
    {12,0, 9,7, 14,13, 10,20, 13,27, 8,34, 12,41, 10,48, 14,55, 12,63},
    {11,0, 15,6, 11,12, 16,19, 12,26, 15,33, 10,40, 13,47, 9,55, 12,63},
    {13,0, 10,8, 13,15, 9,22, 14,29, 11,36, 15,43, 11,50, 13,57, 12,63},
  }
  local BR = {
    {10,20, 5,26, 3,31, 1,35},
    {15,33, 19,39, 21,45, 23,49},
    {9,22, 4,27, 2,33},
  }
  local spr = newsprite(24, 64, 9)
  local name = "boltv"
  local function V(f) return math.floor((f - 1) / 3) + 1, (f - 1) % 3 + 1 end
  step(spr, name, 1, "1 外晕", function(l, f)
    local v, k = V(f)
    if k == 1 then line(l, spr.frames[f], C.glow, 4, MAIN[v]); line(l, spr.frames[f], C.glow, 3, BR[v])
    elseif k == 2 then line(l, spr.frames[f], C.glow, 3, MAIN[v]) end
  end)
  step(spr, name, 2, "2 电弧", function(l, f)
    local v, k = V(f)
    if k == 1 then line(l, spr.frames[f], C.arc, 2, MAIN[v]); line(l, spr.frames[f], C.arc, 1, BR[v])
    elseif k == 2 then line(l, spr.frames[f], C.arc, 2, MAIN[v])
    else broken(l, spr.frames[f], C.arc, 1, MAIN[v], {0, 1, 0, 1, 1}) end
  end)
  step(spr, name, 3, "3 白芯", function(l, f)
    local v, k = V(f)
    if k == 1 then line(l, spr.frames[f], C.core, 1, MAIN[v]) end
  end)
  step(spr, name, 4, "4 落地闪", function(l, f)
    local v, k = V(f)
    if k == 1 then
      line(l, spr.frames[f], C.arc, 2, {6,62, 18,62})
      line(l, spr.frames[f], C.core, 1, {9,63, 15,63})
      for _, q in ipairs({ {4,60}, {20,59}, {7,58}, {17,57} }) do line(l, spr.frames[f], C.arc, 1, q) end
    elseif k == 2 then
      line(l, spr.frames[f], C.arc, 1, {8,63, 16,63})
    end
  end)
  finish(spr, name, 4)
end

-- ── storm 雷云团 48×32 ×4(翻滚) ── 一团云 = 几个圆鼓包叠起来(11-29 第一稿单一轮廓像石头, 改成鼓包)
--   每帧 5 个鼓包(中心 x, y, 半宽 rx, 半高 ry 手定), 帧间鼓包上下错动 = 翻滚
do
  local LOBES = {
    { {10,22,8,6}, {19,16,9,8}, {29,14,9,8}, {38,19,8,7}, {24,24,14,5} },
    { {11,21,8,7}, {20,15,9,8}, {30,15,9,7}, {38,20,8,6}, {24,24,14,5} },
    { {10,21,8,6}, {19,17,9,7}, {29,13,9,8}, {37,19,9,7}, {24,24,14,5} },
    { {11,22,8,6}, {20,16,9,8}, {30,14,8,8}, {38,19,8,7}, {24,24,14,5} },
  }
  local function ell(l, fr, col, cx, cy, rx, ry)
    app.useTool{ tool = "filled_ellipse", color = col, layer = l, frame = fr, points = { Point(cx - rx, cy - ry), Point(cx + rx, cy + ry) } }
  end
  local spr = newsprite(48, 32, 4)
  local name = "storm"
  step(spr, name, 1, "1 暗底", function(l, f)
    for _, e in ipairs(LOBES[f]) do ell(l, spr.frames[f], C.fogd, e[1], e[2], e[3], e[4]) end
  end)
  step(spr, name, 2, "2 中间调", function(l, f)
    -- 每个鼓包往左上收一圈 = 背光下半部留暗
    for _, e in ipairs(LOBES[f]) do
      if e[3] < 12 then ell(l, spr.frames[f], C.fogm, e[1] - 1, e[2] - 1, e[3] - 2, e[4] - 2) end
    end
  end)
  step(spr, name, 3, "3 受光边", function(l, f)
    -- 每个鼓包顶上一道弧(三点手定式: 左肩 → 顶 → 右肩)
    for _, e in ipairs(LOBES[f]) do
      if e[3] < 12 then
        line(l, spr.frames[f], C.fogl, 1, { e[1] - e[3] + 3, e[2] - e[4] + 3, e[1] - 2, e[2] - e[4] + 1, e[1] + 2, e[2] - e[4] + 1, e[1] + e[3] - 3, e[2] - e[4] + 3 })
      end
    end
  end)
  step(spr, name, 4, "4 云内电光", function(l, f)
    local SP = { {20,20, 24,18, 27,21}, {28,19, 31,17, 33,20}, {14,21, 17,19, 21,22}, {24,22, 27,19, 31,21} }
    line(l, spr.frames[f], C.fogh, 1, SP[f])
  end)
  finish(spr, name, 4)
end
print("ok")
