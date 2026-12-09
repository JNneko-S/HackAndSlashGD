class_name Dungeon
extends RefCounted
## 毎回変わるダンジョン生成(純データ)
## - gen_map: スレスパ風の分岐マップ。各部屋から最大3つの扉(易/難/?)で次の層へ進む
## - build_room: 部屋ごとのレイアウト(足場・扉・罠・宝箱)。向きも完全ランダム

const LAYERS := 10            # 最深層(ボス)の階層インデックス+1
const BACK_DEPTH := 3         # 入口から何部屋目までは引き返せるか。それより奥は退路が崩れる

const STYLE_NAME := {
	"h": "横断(→)", "rtl": "横断(←)", "descend": "降下(↓)", "ascend": "上昇(↑)",
	"arena": "闘技場", "trap": "罠の回廊", "boss": "最深部",
}
const STYLE_GLYPH := {"h": "→", "rtl": "←", "descend": "↓", "ascend": "↑", "arena": "闘", "trap": "罠", "boss": "主"}
const STYLE_W := {"h": 3, "rtl": 3, "descend": 2, "ascend": 2, "arena": 1, "trap": 3}

# hp: 敵HP倍率 / cnt: 敵数倍率 / drop: ドロップ倍率 / chest: 宝箱の最大数
const DIFF := {
	"easy": {"name": "易", "hp": 0.85, "cnt": 0.65, "drop": 0.8, "chest": 1, "col": Color("5fd07a")},
	"hard": {"name": "難", "hp": 1.3, "cnt": 1.5, "drop": 1.7, "chest": 2, "col": Color("ff5a4a")},
	"rand": {"name": "?", "hp": 1.0, "cnt": 1.0, "drop": 1.0, "chest": 1, "col": Color("b878ff")},
	"boss": {"name": "主", "hp": 1.0, "cnt": 1.0, "drop": 1.0, "chest": 0, "col": Color("ff3050")},
}

# ============================================================ マップ
static func _pick_style(rng: RandomNumberGenerator) -> String:
	var tot := 0
	for k in STYLE_W:
		tot += int(STYLE_W[k])
	var r := rng.randi_range(0, tot - 1)
	for k in STYLE_W:
		r -= int(STYLE_W[k])
		if r < 0:
			return k
	return "h"

## 戻り値: {"nodes": {id: node}, "layers": [[id...]...], "start": id, "first_layer": int}
static func gen_map(start_layer: int, force_style: String = "") -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var nodes := {}
	var layers: Array = []
	var nid := 0
	var prev_cnt := 0
	for l in range(start_layer, LAYERS):
		var cnt := 1 if (l == start_layer or l == LAYERS - 1) else rng.randi_range(2, 4)
		if prev_cnt == 1 and cnt > 3:
			cnt = 3
		var diffs: Array = ["easy", "hard", "rand"]
		while diffs.size() < cnt:
			diffs.append(["easy", "hard", "rand"][rng.randi() % 3])
		diffs.shuffle()
		var ids: Array = []
		for i in range(cnt):
			var d: String = diffs[i]
			var boss := l == LAYERS - 1
			if l == start_layer:
				d = "easy"
			if boss:
				d = "boss"
			var real: String = d if d != "rand" else ("easy" if rng.randf() < 0.5 else "hard")
			if boss:
				real = "hard"
			var st := _pick_style(rng)
			if l == start_layer:
				st = "h"
			if boss:
				st = "boss"
			if force_style != "" and not boss:
				st = force_style
			nodes[nid] = {"id": nid, "layer": l, "idx": i, "diff": d, "real": real, "next": [], "prev": [],
				"seed": rng.randi(), "style": st, "cleared": false, "visited": false, "from": -1,
				"chests_taken": [], "boss": boss}
			ids.append(nid)
			nid += 1
		layers.append(ids)
		prev_cnt = cnt
	# 分岐(各部屋 1〜3 本)。近い位置の部屋へつなぐ
	for li in range(layers.size() - 1):
		var cur: Array = layers[li]
		var nxt: Array = layers[li + 1]
		var n := cur.size()
		var m := nxt.size()
		for i in range(n):
			var center: float = (m - 1) / 2.0 if n == 1 else float(i) * (m - 1) / float(n - 1)
			var cands: Array = []
			for j in range(m):
				if absf(float(j) - center) <= 1.0:
					cands.append(j)
			cands.shuffle()
			var k := mini(cands.size(), 1 + int(rng.randf() < 0.7) + int(rng.randf() < 0.35))
			for q in range(k):
				var a: int = cur[i]
				var b: int = nxt[cands[q]]
				nodes[a]["next"].append(b)
				nodes[b]["prev"].append(a)
		for j in range(m):
			var b2: int = nxt[j]
			if nodes[b2]["prev"].is_empty():
				var best_i := 0
				var bd := 1e9
				for i in range(n):
					var center2: float = (m - 1) / 2.0 if n == 1 else float(i) * (m - 1) / float(n - 1)
					var dd := absf(center2 - float(j)) + (10.0 if nodes[cur[i]]["next"].size() >= 3 else 0.0)
					if dd < bd:
						bd = dd
						best_i = i
				var a2: int = cur[best_i]
				nodes[a2]["next"].append(b2)
				nodes[b2]["prev"].append(a2)
	return {"nodes": nodes, "layers": layers, "start": layers[0][0], "first_layer": start_layer}

# ============================================================ 部屋
static func _plat(x: float, y: float, w: float) -> Dictionary:
	return {"x": x, "y": y, "w": w}

## ノードの部屋レイアウトを生成(同じseedなら同じ結果なので、戻っても同じ部屋)
static func build_room(node: Dictionary, can_back: bool) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(node["seed"])
	var style: String = node["style"]
	var n_doors: int = node["next"].size()
	var seed_v: int = int(node["seed"])
	var room := {"style": style, "W": 3200.0, "H": 720.0, "start": Vector2(140, 0), "platforms": [], "doors": [],
		"back": {}, "hazards": [], "chests": [], "torches": [], "vertical": false, "seed": seed_v}
	var mirror := false
	match style:
		"h", "rtl":
			if not _room_cave(room, rng, n_doors, false):
				_room_h(room, rng, n_doors, false)
			mirror = style == "rtl"
		"trap":
			if not _room_cave(room, rng, n_doors, true):
				_room_h(room, rng, n_doors, true)
			mirror = rng.randf() < 0.5
		"ascend":
			_room_ascend(room, rng, n_doors)
		"descend":
			_room_descend(room, rng, n_doors)
		"arena":
			_room_arena(room, rng, n_doors, false)
		"boss":
			_room_boss(room)
	# 戻り口(入口側)
	if can_back:
		var s: Vector2 = room["start"]
		if style == "descend":
			room["back"] = {"x": 70.0, "y": s.y}
		else:
			room["back"] = {"x": 60.0, "y": s.y}
	_place_chests(room, rng, 0 if node.get("boss", false) else (int(DIFF[node["diff"]]["chest"]) if node["real"] != "hard" else 2))
	# 左右反転(右から左へ進む部屋)
	if mirror:
		_mirror(room)
	room["W"] = roundf(float(room["W"]) / 48.0) * 48.0
	room["H"] = ceilf(float(room["H"]) / 48.0) * 48.0
	_make_torches(room)
	return room

## 洞窟の部屋: タイルの固体の岩で作る。起伏のある床・厚みの変わる天井・浮島・罠
static func _room_cave(room: Dictionary, rng: RandomNumberGenerator, n_doors: int, trap: bool) -> bool:
	var w_px: float = rng.randf_range(3000.0, 3900.0) if trap else rng.randf_range(2600.0, 3500.0)
	var cols: int = int(w_px / Cave.T)
	var g := {}
	for attempt in range(14):
		g = Cave.generate_castle(rng, cols, n_doors)
		if not g.is_empty():
			break
	if g.is_empty():
		return false
	var W: float = cols * float(Cave.T)
	room["W"] = W
	room["H"] = Cave.R * float(Cave.T)
	room["grid"] = g
	room["castle"] = true
	room["platforms"].append_array(Cave.platforms(g))
	# 薄い石の張り出し(下から飛び乗れる)
	var nl: int = 0
	for a in range(40):
		if nl >= rng.randi_range(3, 5):
			break
		var lw: int = rng.randi_range(3, 5)
		var lc: int = rng.randi_range(12, maxi(12, cols - 30))
		var fm := 0
		for i in range(-1, lw + 1):
			fm = maxi(fm, Cave.floor_h(g, lc + i))
		var lh: int = fm + 3
		var okl: bool = lh + 3 < Cave.R - 2
		for i in range(-1, lw + 1):
			for hh in range(fm, lh + 3):
				if Cave.solid(g, lc + i, hh):
					okl = false
		if okl:
			room["platforms"].append(_plat(lc * float(Cave.T), -lh * float(Cave.T), lw * float(Cave.T)))
			nl += 1
	for k in range(n_doors):
		room["doors"].append({"x": W - 240.0 - k * 300.0, "y": 0.0, "slot": k})
	var zone_end: int = cols - (10 + n_doors * 7)
	var runs: Array = Cave.flat_runs(g, 12, zone_end)
	var hz: Array = room["hazards"]
	var spike_runs: Array = runs.filter(func(r): return int(r[1]) - int(r[0]) >= 5)
	var n_spike: int = rng.randi_range(4, 7) if trap else (rng.randi_range(0, 2) if rng.randf() < 0.5 else 0)
	for i in range(n_spike):
		if spike_runs.is_empty():
			break
		var r: Array = spike_runs[rng.randi() % spike_runs.size()]
		var wc: int = rng.randi_range(2, 4)
		var c0: int = int(r[0]) + rng.randi_range(1, int(r[1]) - int(r[0]) - wc - 1)
		hz.append({"k": "spike", "x": c0 * float(Cave.T), "y": 0.0, "w": wc * float(Cave.T)})
	if trap:
		var saw_runs: Array = runs.filter(func(r): return int(r[1]) - int(r[0]) >= 7)
		for i in range(rng.randi_range(2, 4)):
			if saw_runs.is_empty():
				break
			var r2: Array = saw_runs[rng.randi() % saw_runs.size()]
			var x0: float = (int(r2[0]) + 1) * float(Cave.T)
			var x1: float = (int(r2[1]) - 1) * float(Cave.T)
			hz.append({"k": "saw", "x0": x0, "x1": x1, "y": 0.0, "x": rng.randf_range(x0, x1), "dir": 1.0 if rng.randf() < 0.5 else -1.0, "r": 34.0})
		for i in range(rng.randi_range(2, 4)):
			if runs.is_empty():
				break
			var r3: Array = runs[rng.randi() % runs.size()]
			hz.append({"k": "jet", "x": rng.randf_range(float(r3[0]) + 0.5, float(r3[1]) - 0.5) * float(Cave.T), "y": 0.0, "t": rng.randf_range(0.0, 3.0), "period": rng.randf_range(2.6, 3.6)})
	room["hazards"] = hz.filter(func(h): return (float(h["x"]) if h.has("x") else 0.0) > 420.0)
	return true

static func _room_h(room: Dictionary, rng: RandomNumberGenerator, n_doors: int, trap: bool) -> void:
	var W: float = rng.randf_range(3300.0, 4000.0) if trap else rng.randf_range(2600.0, 3600.0)
	room["W"] = W
	room["H"] = 480.0
	var pls: Array = room["platforms"]
	var x := 420.0
	var last_y := -130.0
	while x < W - 1300.0:
		var y: float = [-130.0, -250.0, -340.0][rng.randi() % 3] if absf(last_y) < 300 else [-130.0, -250.0][rng.randi() % 2]
		pls.append(_plat(x + rng.randf_range(-60, 60), y, rng.randf_range(240.0, 360.0)))
		last_y = y
		x += rng.randf_range(520.0, 700.0)
	# 扉(奥の方、高さはまちまち)
	var heights: Array = [0.0, -130.0, -250.0]
	heights.shuffle()
	for k in range(n_doors):
		var dx: float = W - 280.0 - k * 440.0
		var dy: float = heights[k]
		if dy < 0.0:
			pls.append(_plat(dx - 160.0, dy, 320.0))
			if dy < -200.0:
				pls.append(_plat(dx - 480.0, -130.0, 160.0))
		room["doors"].append({"x": dx, "y": dy, "slot": k})
	var hz: Array = room["hazards"]
	var n_spike: int = rng.randi_range(5, 8) if trap else (rng.randi_range(0, 2) if rng.randf() < 0.4 else 0)
	for i in range(n_spike):
		hz.append({"k": "spike", "x": rng.randf_range(520.0, W - 1100.0), "y": 0.0, "w": rng.randf_range(90.0, 200.0)})
	if trap:
		for i in range(rng.randi_range(3, 5)):
			var cx: float = rng.randf_range(700.0, W - 1200.0)
			hz.append({"k": "saw", "x0": cx - 150.0, "x1": cx + 150.0, "y": 0.0, "x": cx, "dir": 1.0 if rng.randf() < 0.5 else -1.0, "r": 34.0})
		for i in range(rng.randi_range(3, 4)):
			hz.append({"k": "jet", "x": rng.randf_range(600.0, W - 1200.0), "y": 0.0, "t": rng.randf_range(0.0, 3.0), "period": rng.randf_range(2.6, 3.6)})
		# 足場の上にも鋸
		for pf in pls:
			if rng.randf() < 0.22 and float(pf["x"]) < W - 1300.0:
				hz.append({"k": "saw", "x0": float(pf["x"]) + 40.0, "x1": float(pf["x"]) + float(pf["w"]) - 40.0, "y": float(pf["y"]), "x": float(pf["x"]) + float(pf["w"]) / 2.0, "dir": 1.0, "r": 28.0})
	# スタート付近は安全に
	room["hazards"] = hz.filter(func(h): return (float(h["x"]) if h.has("x") else 0.0) > 420.0)

static func _room_ascend(room: Dictionary, rng: RandomNumberGenerator, n_doors: int) -> void:
	var W := 1680.0
	room["W"] = W
	room["vertical"] = true
	room["start"] = Vector2(200, 0)
	var pls: Array = room["platforms"]
	var y := -150.0
	var cx := 400.0
	var target: float = -rng.randf_range(1800.0, 2300.0)
	while y > target:
		var w: float = rng.randf_range(230.0, 340.0)
		cx = clampf(cx + rng.randf_range(-280.0, 280.0), 160.0, W - 160.0)
		pls.append(_plat(cx - w / 2.0, y, w))
		y -= rng.randf_range(120.0, 160.0)
	var top_y: float = y
	pls.append(_plat(W / 2.0 - 640.0, top_y, 1280.0))
	room["H"] = -top_y + 420.0
	for k in range(n_doors):
		room["doors"].append({"x": W / 2.0 - 400.0 + k * 400.0, "y": top_y, "slot": k})
	# 上昇路には罠を少し
	var hz: Array = room["hazards"]
	for i in range(rng.randi_range(0, 3)):
		var pf: Dictionary = pls[rng.randi() % maxi(1, pls.size() - 1)]
		hz.append({"k": "saw", "x0": float(pf["x"]) + 30.0, "x1": float(pf["x"]) + float(pf["w"]) - 30.0, "y": float(pf["y"]), "x": float(pf["x"]) + float(pf["w"]) / 2.0, "dir": 1.0, "r": 26.0})

static func _room_descend(room: Dictionary, rng: RandomNumberGenerator, n_doors: int) -> void:
	var W := 1680.0
	room["W"] = W
	room["vertical"] = true
	var depth: float = rng.randf_range(1700.0, 2200.0)
	room["H"] = depth + 520.0
	var top_y := -depth
	room["start"] = Vector2(180, top_y)
	var pls: Array = room["platforms"]
	pls.append(_plat(60.0, top_y, 460.0))
	var y := top_y + rng.randf_range(150.0, 210.0)
	var cx := 520.0
	while y < -140.0:
		var w: float = rng.randf_range(230.0, 340.0)
		cx = clampf(cx + rng.randf_range(-420.0, 420.0), 160.0, W - 160.0)
		pls.append(_plat(cx - w / 2.0, y, w))
		y += rng.randf_range(150.0, 220.0)
	for k in range(n_doors):
		room["doors"].append({"x": W / 2.0 - 400.0 + k * 400.0, "y": 0.0, "slot": k})
	var hz: Array = room["hazards"]
	# 降下中に当たる棘(足場の上)
	for i in range(rng.randi_range(1, 4)):
		var pf: Dictionary = pls[1 + rng.randi() % maxi(1, pls.size() - 1)]
		hz.append({"k": "spike", "x": float(pf["x"]) + 20.0, "y": float(pf["y"]), "w": minf(110.0, float(pf["w"]) - 40.0)})
	for i in range(rng.randi_range(0, 2)):
		hz.append({"k": "jet", "x": rng.randf_range(300.0, W - 300.0), "y": 0.0, "t": rng.randf_range(0.0, 3.0), "period": 3.0})

static func _room_arena(room: Dictionary, rng: RandomNumberGenerator, n_doors: int, boss: bool) -> void:
	var W := 2400.0 if boss else 2000.0
	room["W"] = W
	room["H"] = 576.0
	room["start"] = Vector2(170, 0)
	var pls: Array = room["platforms"]
	pls.append(_plat(300.0, -150.0, 280.0))
	pls.append(_plat(W - 580.0, -150.0, 280.0))
	pls.append(_plat(W / 2.0 - 170.0, -290.0, 340.0))
	if not boss:
		var slots: Array = [W / 2.0 - 400.0, W / 2.0, W / 2.0 + 400.0]
		slots.shuffle()
		for k in range(n_doors):
			room["doors"].append({"x": slots[k], "y": 0.0, "slot": k})

## ボス専用フィールド: 広くて高い対称の円形闘技場(雑魚なし・宝箱なし)
static func _room_boss(room: Dictionary) -> void:
	var W := 2640.0
	room["W"] = W
	room["H"] = 672.0
	room["boss_arena"] = true
	room["start"] = Vector2(220, 0)
	var pls: Array = room["platforms"]
	pls.append(_plat(260.0, -150.0, 300.0))
	pls.append(_plat(W - 560.0, -150.0, 300.0))
	pls.append(_plat(W / 2.0 - 190.0, -280.0, 380.0))
	pls.append(_plat(W / 2.0 - 760.0, -400.0, 220.0))
	pls.append(_plat(W / 2.0 + 540.0, -400.0, 220.0))

static func _place_chests(room: Dictionary, rng: RandomNumberGenerator, max_n: int) -> void:
	if max_n <= 0:
		return
	var n := rng.randi_range(0, max_n)
	var pls: Array = room["platforms"].duplicate()
	pls.shuffle()
	var door_x: Array = []
	for d in room["doors"]:
		door_x.append(float(d["x"]))
	for pf in pls:
		if room["chests"].size() >= n:
			break
		var cx: float = float(pf["x"]) + float(pf["w"]) * rng.randf_range(0.25, 0.75)
		var near_door := false
		for dx in door_x:
			if absf(dx - cx) < 160.0:
				near_door = true
		if near_door or cx < 360.0:
			continue
		room["chests"].append({"x": cx, "y": float(pf["y"]), "idx": room["chests"].size()})

static func _mirror(room: Dictionary) -> void:
	var W: float = room["W"]
	for pf in room["platforms"]:
		pf["x"] = W - float(pf["x"]) - float(pf["w"])
	for d in room["doors"]:
		d["x"] = W - float(d["x"])
	for c in room["chests"]:
		c["x"] = W - float(c["x"])
	for h in room["hazards"]:
		match h["k"]:
			"spike":
				h["x"] = W - float(h["x"]) - float(h["w"])
			"saw":
				var a: float = W - float(h["x1"])
				var b: float = W - float(h["x0"])
				h["x0"] = a
				h["x1"] = b
				h["x"] = W - float(h["x"])
			"jet":
				h["x"] = W - float(h["x"])
	if room.has("grid"):
		Cave.mirror(room["grid"])
	var s: Vector2 = room["start"]
	room["start"] = Vector2(W - s.x, s.y)
	if not room["back"].is_empty():
		room["back"]["x"] = W - float(room["back"]["x"])

static func _make_torches(room: Dictionary) -> void:
	var W: float = room["W"]
	var tl: Array = []
	if room.has("grid"):
		var g: Dictionary = room["grid"]
		var c := 6
		while c < int(g["cols"]) - 3:
			var h: int = Cave.floor_h(g, c) + 4
			if not Cave.solid(g, c, h) and not Cave.solid(g, c, h + 1):
				tl.append(Vector2(c * float(Cave.T) + 24.0, -(h + 0.5) * float(Cave.T)))
			c += 9
	elif room.get("boss_arena", false):
		for i in range(6):
			tl.append(Vector2(W * (i + 0.5) / 6.0, -300.0))
	elif room["vertical"]:
		var y := -300.0
		while y > -float(room["H"]) + 200.0:
			tl.append(Vector2(90.0, y))
			tl.append(Vector2(W - 90.0, y))
			y -= 420.0
	else:
		for i in range(int(W / 450.0) + 1):
			tl.append(Vector2(250.0 + i * 450.0, -270.0))
	room["torches"] = tl
