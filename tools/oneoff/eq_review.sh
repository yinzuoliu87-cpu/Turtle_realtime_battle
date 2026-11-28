#!/usr/bin/env bash
# 装备逐件审(用户 11-28): 一件装备并行拍 4 处 —— 图鉴页 / 商店说明卡 / 背包说明卡 / 对局(面板 + 战报 + 召唤物 + 每 0.5 秒战场帧)。
# 用法: bash tools/oneoff/eq_review.sh p2eq_001 [星级] [额外环境变量, 如 SYN=盾:1 EQ_EXTRA=p2eq_096:1 REVIEW_SEC=20]
# 输出: .out/eqreview/<编号>/{codex,shop,inv,panel,stats,summon_k,f_*}.png + battle.log; 窗口全在右屏、静音、单独存档目录。
set -u
cd "$(dirname "$0")/../.."
ID="$1"; STAR="${2:-1}"; shift; [ $# -gt 0 ] && shift
N="${ID#p2eq_}"
O=".out/eqreview/$N"
rm -rf "${O:?}"; mkdir -p "$O"
iso() { mktemp -d; }
common=(SHIP=1 TURTLE_SUPABASE=" " TURTLE_BACKEND=" " WINDOW=1)
( U=$(iso); env APPDATA=$U XDG_DATA_HOME=$U "${common[@]}" SHOT_DIR=res://$O EQ_IDS=$ID \
	timeout 150 bash godot-quiet.sh --path . --position 1960,60 --resolution 1560x720 res://tests/_shot_codex_eq.tscn > "$O/codex.log" 2>&1
  [ -f "$O/eq_0.png" ] && mv "$O/eq_0.png" "$O/codex.png" ) &
( U=$(iso); env APPDATA=$U XDG_DATA_HOME=$U "${common[@]}" SHOT_DIR=res://$O SHOT_IDS=$ID \
	timeout 150 bash godot-quiet.sh --path . --position 1960,60 --resolution 1560x720 res://tests/_shot_shop_card.tscn > "$O/shop.log" 2>&1
  [ -f "$O/shop_$ID.png" ] && mv "$O/shop_$ID.png" "$O/shop.png" ) &
( U=$(iso); env APPDATA=$U XDG_DATA_HOME=$U "${common[@]}" SHOT_DIR=res://$O EQ_ID=$ID EQ_STAR=$STAR \
	timeout 150 bash godot-quiet.sh --path . --position 1960,60 --resolution 1560x720 res://tests/_shot_inv_card.tscn > "$O/inv.log" 2>&1 ) &
( U=$(iso); env APPDATA=$U XDG_DATA_HOME=$U "${common[@]}" SHOT_DIR=res://$O EQ_ID=$ID EQ_STAR=$STAR "$@" \
	timeout 300 bash godot-quiet.sh --path . --position 1960,60 --resolution 1560x720 --fixed-fps 30 res://tests/_shot_eq_review.tscn > "$O/battle.log" 2>&1 ) &
wait
ls "$O"
