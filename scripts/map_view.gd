class_name MapView
extends Control
## Tab で開くダンジョンマップ(スレスパ風)。層は左→右。奥へ進むほど手前は崩れて戻れなくなる。

var main

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _pos(layer_i: int, idx: int, cnt: int) -> Vector2:
	var sz := size
	var nl: int = main.layers.size()
	var x: float = 150.0 + (sz.x - 300.0) * float(layer_i) / maxf(1.0, nl - 1.0)
	var y: float = sz.y * 0.5 + (idx - (cnt - 1) / 2.0) * 110.0
	return Vector2(x, y)

func _draw() -> void:
	if main == null or main.nodes.is_empty():
		return
	var font := ThemeDB.fallback_font
	var sz := size
	draw_rect(Rect2(Vector2.ZERO, sz), Color(0.02, 0.02, 0.04, 0.9))
	draw_string(font, Vector2(40, 54), "ダンジョンマップ", HORIZONTAL_ALIGNMENT_LEFT, -1, 30, Color("c9b27c"))
	draw_string(font, Vector2(40, 84), "Tab / Esc で閉じる ― 奥へ進むほど、通った道は崩れて戻れなくなる", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 1, 1, 0.55))
	var nodes: Dictionary = main.nodes
	var cur: Dictionary = nodes[main.cur_node]
	var tm: float = Time.get_ticks_msec() / 1000.0
	# 位置テーブル
	var pos := {}
	for li in range(main.layers.size()):
		var ids: Array = main.layers[li]
		for i in range(ids.size()):
			pos[int(ids[i])] = _pos(li, i, ids.size())
	# 辺
	for id in nodes:
		var n: Dictionary = nodes[id]
		for nx in n["next"]:
			var a: Vector2 = pos[int(id)]
			var b: Vector2 = pos[int(nx)]
			var walked: bool = nodes[nx]["visited"] and int(nodes[nx]["from"]) == int(id)
			var from_cur: bool = int(id) == int(main.cur_node)
			var col := Color(0.35, 0.35, 0.42, 0.5)
			var wd := 2.0
			if walked:
				col = Color(0.85, 0.75, 0.45, 0.95)
				wd = 4.0
			elif from_cur:
				col = Color(1, 1, 1, 0.8)
				wd = 3.0
			draw_line(a, b, col, wd, true)
	# ノード
	for id in nodes:
		var n2: Dictionary = nodes[id]
		var p: Vector2 = pos[int(id)]
		var dc: Color = Color("ff3050") if n2["boss"] else Color("b8b0c8")
		var is_cur: bool = int(id) == int(main.cur_node)
		var reachable: bool = cur["next"].has(int(id))
		var lost: bool = int(n2["layer"]) < int(cur["layer"]) and not n2["visited"]
		lost = lost or (int(n2["layer"]) == int(cur["layer"]) and not is_cur)
		var known: bool = n2["visited"] or is_cur
		var a := 1.0
		if lost:
			a = 0.22
		elif not known and not reachable:
			a = 0.7
		var r := 30.0 if n2["boss"] else 24.0
		draw_circle(p, r + 5.0, Color(0, 0, 0, 0.6))
		draw_circle(p, r, Color(dc.r * 0.35, dc.g * 0.35, dc.b * 0.35, a))
		draw_arc(p, r, 0.0, TAU, 32, Color(dc.r, dc.g, dc.b, a), 3.0)
		if n2["visited"] and not is_cur:
			draw_circle(p, r * 0.45, Color(0.85, 0.75, 0.45, a))
		# 部屋の種類は訪問済み/次に進める部屋だけ見える
		if known or reachable:
			var gl: String = Dungeon.STYLE_GLYPH[n2["style"]]
			draw_string(font, p + Vector2(-10, r + 22.0), gl, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(0.9, 0.9, 0.95, a))
		if is_cur:
			var pul: float = 0.6 + 0.4 * sin(tm * 5.0)
			draw_arc(p, r + 9.0 + 3.0 * pul, 0.0, TAU, 40, Color(1, 1, 1, 0.9), 3.0)
		elif reachable:
			draw_arc(p, r + 8.0, 0.0, TAU, 40, Color(1, 1, 1, 0.35 + 0.35 * pul_f(tm)), 2.0)
		if lost and n2["layer"] < cur["layer"]:
			draw_line(p + Vector2(-12, -12), p + Vector2(12, 12), Color(0.8, 0.3, 0.3, 0.5), 2.0)
	# 凡例
	var ly := sz.y - 56.0
	var lx := 40.0
	draw_string(font, Vector2(lx, ly + 6), "→← 横断  ↓ 降下  ↑ 上昇  闘 闘技場  罠 罠の回廊  主 ボス", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 1, 1, 0.55))
	var depth: int = int(cur["layer"]) - main.first_layer
	var msg := "現在: %d/%d 室目 ― " % [depth + 1, Dungeon.LAYERS - main.first_layer]
	if main.can_back_from(cur):
		msg += "入口の扉で引き返せる(あと %d 室目まで)" % (Dungeon.BACK_DEPTH)
	else:
		msg += "退路は断たれている"
	draw_string(font, Vector2(40, sz.y - 22.0), msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color("e8d49a"))

func pul_f(tm: float) -> float:
	return sin(tm * 4.0)
