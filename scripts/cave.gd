class_name Cave
extends RefCounted
## 洞窟部屋: タイルグリッド(固体の岩)の手続き生成と到達検証。
## 座標: 列 c(左→右)、高さ h(地面 y=0 を 0 とした上向きのタイル数)。
## セル(c,h) は y∈[-(h+1)*48, -h*48]。h<0(基準の地面)・範囲外は固体として扱う。

const T := 48
const R := 12

static func solid(g: Dictionary, c: int, h: int) -> bool:
	var cols: int = g["cols"]
	if c < 0 or c >= cols or h < 0 or h >= R:
		return true
	var cells: PackedByteArray = g["cells"]
	return cells[(R - 1 - h) * cols + c] != 0

static func put(g: Dictionary, c: int, h: int, v: int = 1) -> void:
	var cols: int = g["cols"]
	var cells: PackedByteArray = g["cells"]
	cells[(R - 1 - h) * cols + c] = v
	g["cells"] = cells

static func floor_h(g: Dictionary, c: int) -> int:
	var h := 0
	while h < R and solid(g, c, h):
		h += 1
	return h

static func ceil_h(g: Dictionary, c: int) -> int:
	var n := 0
	while n < R and solid(g, c, R - 1 - n):
		n += 1
	return n

static func mirror(g: Dictionary) -> void:
	var cols: int = g["cols"]
	var cells: PackedByteArray = g["cells"]
	var out := PackedByteArray()
	out.resize(cells.size())
	for r in range(R):
		for c in range(cols):
			out[r * cols + c] = cells[r * cols + (cols - 1 - c)]
	g["cells"] = out

# ---------------------------------------------------------------- 到達検証
## 高さ s に立てるか(足元が固体、頭上2マスが空き)
static func standable(g: Dictionary, c: int, s: int) -> bool:
	return s + 1 < R and solid(g, c, s - 1) and not solid(g, c, s) and not solid(g, c, s + 1)

## c,s から c2,s2 へ跳べる(固体に遮られない)か。ジャンプ弧が通る空間を長方形で見る(やや保守的)
static func clear_path(g: Dictionary, c: int, s: int, c2: int, s2: int) -> bool:
	var top: int = maxi(s, s2) + 2
	for cc in range(mini(c, c2), maxi(c, c2) + 1):
		var from_h: int = maxi(s, s2)
		if cc == c:
			from_h = s
		elif cc == c2:
			from_h = s2
		for h in range(from_h, top + 1):
			if solid(g, cc, h):
				return false
	return true

## 開始列(高さ0)から到達できる立ち位置の集合。キー = c*64+s
## 上昇: 3段まで水平4マス、4〜5段は水平2マス(2段ジャンプ込み)。下降は水平5マスまで。
static func reach(g: Dictionary, start_c: int) -> Dictionary:
	var cols: int = g["cols"]
	var seen := {}
	var stack: Array = [Vector2i(start_c, 0)]
	seen[start_c * 64] = true
	while not stack.is_empty():
		var n: Vector2i = stack.pop_back()
		for dc in range(-5, 6):
			if dc == 0:
				continue
			var c2: int = n.x + dc
			if c2 < 0 or c2 >= cols:
				continue
			var adc: int = absi(dc)
			for s2 in range(maxi(0, n.y - 12), mini(R - 3, n.y + 5) + 1):
				var rise: int = s2 - n.y
				if rise >= 4 and adc > 2:
					continue
				if rise == 3 and adc > 3:
					continue
				if rise >= 0 and adc > 4:
					continue
				var key: int = c2 * 64 + s2
				if seen.has(key):
					continue
				if not standable(g, c2, s2):
					continue
				if not clear_path(g, n.x, n.y, c2, s2):
					continue
				seen[key] = true
				stack.append(Vector2i(c2, s2))
	return seen

# ---------------------------------------------------------------- 生成
## 列数 cols の洞窟を作る。到達不能なら空の辞書を返す(呼び出し側で作り直す)
static func generate(rng: RandomNumberGenerator, cols: int, n_doors: int) -> Dictionary:
	var cells := PackedByteArray()
	cells.resize(cols * R)
	var g := {"cols": cols, "cells": cells}
	var door_zone: int = 10 + n_doors * 7
	var zone_end: int = cols - door_zone
	var fh := PackedInt32Array()
	fh.resize(cols)
	var ch := PackedInt32Array()
	ch.resize(cols)
	# 床の起伏(隣との段差は最大2タイル=歩いて跳べる)
	var c := 0
	var cur := 0
	while c < cols:
		var seg: int = rng.randi_range(3, 9)
		if c >= 9 and c < zone_end:
			cur = clampi(cur + [-2, -1, -1, 0, 1, 1, 2][rng.randi() % 7], 0, 4)
		else:
			cur = 0
		for i in range(seg):
			if c < cols:
				fh[c] = cur if (c >= 9 and c < zone_end) else 0
				c += 1
	# 天井の岩の厚み: 広間(薄い) / 通常 / 狭い坑道(厚い)
	c = 0
	var cc := 3
	while c < cols:
		var seg2: int = rng.randi_range(4, 12)
		var r := rng.randf()
		if r < 0.22:
			cc = 1
		elif r < 0.5:
			cc = rng.randi_range(5, 6)
		else:
			cc = clampi(cc + rng.randi_range(-1, 1), 3, 5)
		for i in range(seg2):
			if c < cols:
				ch[c] = cc
				c += 1
	for cx in range(cols):
		ch[cx] = clampi(ch[cx], 1, mini(6, R - fh[cx] - 6))
		if cx < 9 or cx >= zone_end:
			ch[cx] = clampi(ch[cx], 1, 3)
		for h in range(fh[cx]):
			put(g, cx, h)
		for h in range(R - ch[cx], R):
			put(g, cx, h)
	var door_cols: Array = []
	for k in range(n_doors):
		door_cols.append(int((cols * T - 240.0 - k * 300.0) / T))
	# 岩の密度: 床から立つ岩柱と天井から垂れる岩塊。通路(扉への道)を塞いだら元に戻す
	for a in range(22):
		var w2: int = rng.randi_range(2, 4)
		if zone_end - w2 - 2 <= 10:
			break
		var p0: int = rng.randi_range(10, zone_end - w2 - 2)
		var base_h := 0
		var free_top := R
		for i in range(w2):
			base_h = maxi(base_h, floor_h(g, p0 + i))
			free_top = mini(free_top, R - ceil_h(g, p0 + i))
		var top_h: int = mini(base_h + rng.randi_range(2, 4), free_top - 4)
		if top_h <= base_h:
			continue
		var backup: PackedByteArray = (g["cells"] as PackedByteArray).duplicate()
		for i in range(w2):
			for h in range(floor_h(g, p0 + i), top_h):
				put(g, p0 + i, h)
		if not _doors_ok(g, door_cols):
			g["cells"] = backup
	for a in range(22):
		var w3: int = rng.randi_range(2, 5)
		if zone_end - w3 - 2 <= 10:
			break
		var q0: int = rng.randi_range(10, zone_end - w3 - 2)
		var d: int = rng.randi_range(1, 3)
		var backup2: PackedByteArray = (g["cells"] as PackedByteArray).duplicate()
		var okh := true
		for i in range(w3):
			var nb: int = R - ceil_h(g, q0 + i) - d
			if nb - floor_h(g, q0 + i) < 5:
				okh = false
		if not okh:
			continue
		for i in range(w3):
			var top2: int = R - ceil_h(g, q0 + i)
			for h in range(top2 - d, top2):
				put(g, q0 + i, h)
		if not _doors_ok(g, door_cols):
			g["cells"] = backup2
	# 浮島(岩の足場)。一部は既存の島から連鎖させて上へ登れる道にする
	var islands: Array = []
	for a in range(14):
		var w: int = rng.randi_range(2, 6)
		var t: int = rng.randi_range(1, 2)
		var c0: int = 0
		var surf: int = -1
		if not islands.is_empty() and rng.randf() < 0.55:
			var an: Dictionary = islands[rng.randi() % islands.size()]
			var side: int = 1 if rng.randf() < 0.5 else -1
			var gap: int = rng.randi_range(1, 3)
			c0 = int(an["c0"]) + int(an["w"]) + gap if side > 0 else int(an["c0"]) - w - gap
			surf = int(an["b"]) + int(an["t"]) + rng.randi_range(-2, 3)
		else:
			c0 = rng.randi_range(10, maxi(10, zone_end - w - 2))
		if c0 < 10 or c0 + w >= zone_end:
			continue
		var fmax := 0
		var cmax := 0
		for i in range(-1, w + 1):
			fmax = maxi(fmax, floor_h(g, c0 + i))
			cmax = maxi(cmax, ceil_h(g, c0 + i))
		var lo: int = fmax + 3
		var hi: int = R - cmax - t - 3
		if hi < lo:
			continue
		var b: int
		if surf >= 0:
			b = clampi(surf - t, lo, hi)
		else:
			b = rng.randi_range(lo, mini(hi, lo + 3))
		var ok := true
		for i in range(-1, w + 1):
			for hh in range(b - 1, b + t + 1):
				if solid(g, c0 + i, hh):
					ok = false
		if not ok:
			continue
		for i in range(w):
			for hh in range(b, b + t):
				put(g, c0 + i, hh)
		islands.append({"c0": c0, "w": w, "b": b, "t": t})
	# 到達検証: 立てない島は取り除き、出口(扉)に着けなければ失敗
	var rs: Dictionary = reach(g, 3)
	for isl in islands:
		var any := false
		for i in range(int(isl["w"])):
			if rs.has((int(isl["c0"]) + i) * 64 + int(isl["b"]) + int(isl["t"])):
				any = true
		if not any:
			for i in range(int(isl["w"])):
				for hh in range(int(isl["b"]), int(isl["b"]) + int(isl["t"])):
					put(g, int(isl["c0"]) + i, hh, 0)
	for dcol in door_cols:
		if not rs.has(int(dcol) * 64):
			return {}
	return g

static func _doors_ok(g: Dictionary, door_cols: Array) -> bool:
	var rs: Dictionary = reach(g, 3)
	for dcol in door_cols:
		if not rs.has(int(dcol) * 64):
			return false
	return true

## 立てる面を「足場」として出力(y は面の高さ。固体の上面なので "solid": true)
static func platforms(g: Dictionary) -> Array:
	var cols: int = g["cols"]
	var out: Array = []
	for s in range(1, R - 1):
		var c := 0
		while c < cols:
			if solid(g, c, s - 1) and not solid(g, c, s):
				var c0 := c
				while c < cols and solid(g, c, s - 1) and not solid(g, c, s):
					c += 1
				out.append({"x": float(c0 * T), "y": float(-s * T), "w": float((c - c0) * T), "solid": true})
			else:
				c += 1
	return out

## 地面(高さ0)が平らで頭上が広い連続区間 [開始列, 終了列(含まない)]
static func flat_runs(g: Dictionary, from_c: int, to_c: int) -> Array:
	var out: Array = []
	var c: int = maxi(from_c, 0)
	while c < mini(to_c, int(g["cols"])):
		if floor_h(g, c) == 0 and not solid(g, c, 1) and not solid(g, c, 2):
			var c0 := c
			while c < mini(to_c, int(g["cols"])) and floor_h(g, c) == 0 and not solid(g, c, 1) and not solid(g, c, 2):
				c += 1
			out.append([c0, c])
		else:
			c += 1
	return out

# ---------------------------------------------------------------- 城(構造物)
## 城塞の広間: 階段状のテラス床、梁のある天井、橋廊(ギャラリー)と柱、低い壁。
## 岩ではなく「建築」として読める形だけを置く。扉まで行けなければ空を返す。
static func generate_castle(rng: RandomNumberGenerator, cols: int, n_doors: int) -> Dictionary:
	var cells := PackedByteArray()
	cells.resize(cols * R)
	var g := {"cols": cols, "cells": cells}
	var zone_end: int = cols - (10 + n_doors * 7)
	var fh := PackedInt32Array()
	fh.resize(cols)
	# 床: 平らな広間(4〜9列) → 2列幅の階段で上下
	var c := 0
	var cur := 0
	while c < cols:
		if c < 9 or c >= zone_end:
			fh[c] = 0
			cur = 0
			c += 1
			continue
		var plateau: int = rng.randi_range(4, 9)
		for i in range(plateau):
			if c < zone_end:
				fh[c] = cur
				c += 1
		var tgt: int = clampi(cur + [-2, -1, 1, 2, 0][rng.randi() % 5], 0, 3)
		while cur != tgt and c < zone_end - 2:
			cur += signi(tgt - cur)
			for i in range(2):
				fh[c] = cur
				c += 1
	for cx in range(cols):
		for h in range(fh[cx]):
			put(g, cx, h)
		var ch: int = 1 if (cx < 9 or cx >= zone_end) else 2
		for h in range(R - ch, R):
			put(g, cx, h)
	var door_cols: Array = []
	for k in range(n_doors):
		door_cols.append(int((cols * T - 240.0 - k * 300.0) / T))
	# 橋廊: 両端が柱、片側が階段。下はアーチ(くぐれる)
	for a in range(5):
		var w: int = rng.randi_range(6, 9)
		var c0: int = rng.randi_range(14, maxi(14, zone_end - w - 8))
		if c0 + w >= zone_end:
			continue
		var fmax := 0
		for i in range(-7, w + 2):
			if c0 + i >= 0 and c0 + i < cols:
				fmax = maxi(fmax, fh[c0 + i])
		var b: int = fmax + 4
		if b > 5:
			continue
		var left: bool = rng.randf() < 0.5
		var sl: int = b + 1   # 階段の段数(1段=1列)
		var lo: int = c0 - (sl if left else 0)
		var hi: int = c0 + w + (0 if left else sl)
		if lo < 10 or hi >= zone_end:
			continue
		var clear := true
		for cx in range(lo, hi + 1):
			for h in range(fh[cx], b + 4):
				if solid(g, cx, h):
					clear = false
		if not clear:
			continue
		for i in range(w):
			put(g, c0 + i, b)
		for h in range(fh[c0], b):
			put(g, c0, h)
		for h in range(fh[c0 + w - 1], b):
			put(g, c0 + w - 1, h)
		for k in range(1, sl):
			var cx2: int = c0 - k if left else c0 + w - 1 + k
			for h in range(fh[cx2], b + 1 - k):
				put(g, cx2, h)
	# 低い壁・台座(2列幅、2〜3段)
	for a in range(10):
		var w2: int = 2
		var p0: int = rng.randi_range(11, maxi(11, zone_end - 4))
		if p0 + w2 >= zone_end:
			continue
		var base_h := 0
		var free_top := R
		for i in range(w2):
			base_h = maxi(base_h, floor_h(g, p0 + i))
			free_top = mini(free_top, R - ceil_h(g, p0 + i))
		var top_h: int = base_h + rng.randi_range(2, 3)
		if top_h > free_top - 5:
			continue
		var bk: PackedByteArray = (g["cells"] as PackedByteArray).duplicate()
		for i in range(w2):
			for h in range(floor_h(g, p0 + i), top_h):
				put(g, p0 + i, h)
		if not _doors_ok(g, door_cols):
			g["cells"] = bk
	# 天井の梁(幅4〜8、深さ1〜2)
	for a in range(8):
		var w3: int = rng.randi_range(4, 8)
		var q0: int = rng.randi_range(10, maxi(10, zone_end - w3 - 1))
		if q0 + w3 >= zone_end:
			continue
		var d: int = rng.randi_range(1, 2)
		var okb := true
		for i in range(w3):
			var nb: int = R - ceil_h(g, q0 + i) - d
			if nb - floor_h(g, q0 + i) < 6 or solid(g, q0 + i, nb - 1):
				okb = false
		if not okb:
			continue
		for i in range(w3):
			var top2: int = R - ceil_h(g, q0 + i)
			for h in range(top2 - d, top2):
				put(g, q0 + i, h)
	var rs: Dictionary = reach(g, 3)
	for dcol in door_cols:
		if not rs.has(int(dcol) * 64):
			return {}
	return g
