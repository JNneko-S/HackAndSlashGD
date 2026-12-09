extends Node2D
## ハクスラ(横スクロール): 敵を大量に倒して素材を集め、鍛冶場で素材を大量消費して武器を作る

const SAVE_PATH := "user://save.json"
const MAX_FLOOR := 5

var W: float = 3200.0               # ステージ幅。地面は y=0、上が負
var platforms: Array = []           # {x, y, w} 一方通行の足場
var save: Dictionary = {}
var no_save := false                # 自動テスト中はセーブしない
var state := "hub"                  # hub | play | result
var player: Player
var enemies: Array = []
var projs: Array = []
var pickups: Array = []
var slashes: Array = []
var teles: Array = []
var booms: Array = []
var floor_no := 1
var kills := 0
var run_gain: Dictionary = {}
var portal: AnimatedSprite2D
var portal_on := false
var boss_ref: Enemy = null
var shake := 0.0
var run_time := 0.0
var cam: Camera2D
var back: Node2D
var ground: Node2D
var decor: Node2D
var fx: Node2D

# UI
var hud: Control
var hp_bar: ProgressBar
var info_lbl: Label
var mats_lbl: RichTextLabel
var boss_bar: ProgressBar
var boss_lbl: Label
var forge: Control
var tabs: TabContainer
var rec_box: VBoxContainer
var enh_box: VBoxContainer
var wep_box: VBoxContainer
var forge_mats: RichTextLabel
var start_spin: SpinBox
var result: Control
var result_lbl: RichTextLabel
var toast_lbl: Label

func _ready() -> void:
	randomize()
	load_game()
	back = _layer("back", -100)
	ground = _layer("ground", -50)
	decor = Node2D.new()
	decor.z_index = -40
	add_child(decor)
	cam = Camera2D.new()
	add_child(cam)
	cam.make_current()
	player = Player.new()
	add_child(player)
	player.setup(self)
	player.visible = false
	portal = AnimatedSprite2D.new()
	portal.sprite_frames = Defs.make_frames({"idle": {"path": "res://Assets/Other/Portal/idle 28x41.png", "fw": 28, "fh": 41, "n": 9, "fps": 10}})
	portal.offset = Vector2(0, -20.5)
	portal.scale = Vector2(3.5, 3.5)
	portal.z_index = -10
	portal.visible = false
	add_child(portal)
	portal.play("idle")
	fx = _layer("fx", 100)
	var ui := CanvasLayer.new()
	add_child(ui)
	_build_hud(ui)
	_build_forge(ui)
	_build_result(ui)
	show_hub()
	if "--autotest" in OS.get_cmdline_user_args():
		auto_test()

func _layer(kind: String, z: int) -> Node2D:
	var l: Node2D = preload("res://scripts/layer.gd").new()
	l.main = self
	l.kind = kind
	l.z_index = z
	add_child(l)
	return l

# ---------------- セーブ ----------------
func load_game() -> void:
	save = {"mats": {}, "weapons": [], "equipped": 1, "best": 1, "ach": {}, "plant": 0, "next_id": 2, "runs": 0}
	if FileAccess.file_exists(SAVE_PATH):
		var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
		var data = JSON.parse_string(f.get_as_text())
		if data is Dictionary:
			for k in data:
				save[k] = data[k]
	for m in Defs.MAT_ORDER:
		save["mats"][m] = int(save["mats"].get(m, 0))
	if save["weapons"].is_empty():
		save["weapons"] = [{"id": 1, "type": "scythe", "tier": 1, "name": "錆びた鎌", "dmg": 14.0, "spd": 1.0, "crit": 0.05, "lvl": 0, "rid": "s1"}]
		save["equipped"] = 1
		save["next_id"] = 2

func save_game() -> void:
	if no_save:
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(save))

func mat(m: String) -> int:
	return int(save["mats"].get(m, 0))

func cur_weapon() -> Dictionary:
	for w in save["weapons"]:
		if int(w["id"]) == int(save["equipped"]):
			return w
	return save["weapons"][0]

func eff_dmg(w: Dictionary) -> float:
	return float(w["dmg"]) * float(Defs.WTYPES[w["type"]]["mult"]) * (1.0 + 0.12 * int(w["lvl"]))

func weapon_name(w: Dictionary) -> String:
	var lv := "" if int(w["lvl"]) == 0 else " +%d" % int(w["lvl"])
	return "%s%s" % [w["name"], lv]

func weapon_text(w: Dictionary) -> String:
	var wt: Dictionary = Defs.WTYPES[w["type"]]
	return "[b]%s[/b]  %s %s  攻撃力 %d  速度 x%.2f  会心 %d%%" % [weapon_name(w), Defs.TIER_NAME[int(w["tier"]) - 1], wt["name"], int(eff_dmg(w)), float(w["spd"]), int(float(w["crit"]) * 100)]

# ---------------- 補助 ----------------
func fmt(n) -> String:
	var s := str(int(n))
	var out := ""
	var c := 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		c += 1
		if c % 3 == 0 and i > 0:
			out = "," + out
	return out

func cost_text(cost: Dictionary) -> String:
	var parts: Array = []
	for m in Defs.MAT_ORDER:
		if cost.has(m):
			var need: int = int(cost[m])
			var have: int = mat(m)
			var col: String = Defs.MATS[m]["col"].to_html(false) if have >= need else "ff4a4a"
			parts.append("[color=#%s]%s %s/%s[/color]" % [col, Defs.MATS[m]["name"], fmt(have), fmt(need)])
	return "  ".join(parts)

func can_afford(cost: Dictionary) -> bool:
	for m in cost:
		if mat(m) < int(cost[m]):
			return false
	return true

func pay(cost: Dictionary) -> void:
	for m in cost:
		save["mats"][m] = mat(m) - int(cost[m])

func hp_mult() -> float:
	return 1.0 + 0.45 * (floor_no - 1)

func portal_pos() -> Vector2:
	return Vector2(W - 160.0, 0.0)

func nearest_enemy(p: Vector2):
	var best = null
	var bd := 1e18
	for e in enemies:
		if e.alive:
			var dd: float = absf(p.x - e.position.x) + absf(p.y - e.position.y) * 0.5
			if dd < bd:
				bd = dd
				best = e
	return best

func pop(pos: Vector2, txt: String, col: Color, big: bool = false) -> void:
	var l := Label.new()
	l.text = txt
	l.position = pos + Vector2(randf_range(-14, 14), 0)
	l.z_index = 200
	l.add_theme_font_size_override("font_size", 30 if big else 20)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	add_child(l)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "position:y", l.position.y - 46, 0.7)
	tw.tween_property(l, "modulate:a", 0.0, 0.7)
	tw.chain().tween_callback(l.queue_free)

func toast(txt: String) -> void:
	toast_lbl.text = txt
	toast_lbl.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(2.5)
	tw.tween_property(toast_lbl, "modulate:a", 0.0, 0.8)

func unlock(id: String, nm: String) -> void:
	if save["ach"].has(id):
		return
	save["ach"][id] = 1
	save_game()
	toast("実績解除: “%s”" % nm)

# ---------------- 描画 ----------------
func floor_cols() -> Dictionary:
	var pal := [
		{"top": Color("151525"), "bot": Color("3a3a58"), "ground": Color("2c2c3c"), "line": Color("232330"), "pillar": Color("1e1e30"), "plat": Color("55556e")},
		{"top": Color("251515"), "bot": Color("583a3a"), "ground": Color("3c2c2c"), "line": Color("302323"), "pillar": Color("301e1e"), "plat": Color("6e5555")},
		{"top": Color("152515"), "bot": Color("3a583e"), "ground": Color("2c3c2e"), "line": Color("233025"), "pillar": Color("1e301f"), "plat": Color("55705a")},
		{"top": Color("151a2e"), "bot": Color("34406a"), "ground": Color("2a3048"), "line": Color("20263a"), "pillar": Color("1c2240"), "plat": Color("55608a")},
		{"top": Color("25152a"), "bot": Color("583a62"), "ground": Color("3a2a44"), "line": Color("2e2036"), "pillar": Color("2c1c36"), "plat": Color("70558a")},
	]
	return pal[clampi(floor_no - 1, 0, 4)]

func draw_layer(c: CanvasItem, kind: String) -> void:
	var cols := floor_cols()
	match kind:
		"back":
			for i in range(12):
				c.draw_rect(Rect2(-2600, -1100 + i * 160, W + 5200, 162), cols["top"].lerp(cols["bot"], i / 11.0))
			var rng := RandomNumberGenerator.new()
			rng.seed = 1234 + floor_no
			for i in range(36):
				var x: float = -1200.0 + i * 230.0 + rng.randf_range(-40, 40)
				var h: float = rng.randf_range(320, 820)
				var w: float = rng.randf_range(70, 150)
				c.draw_rect(Rect2(x, 300.0 - h, w, h + 600.0), cols["pillar"])
				c.draw_rect(Rect2(x - 12, 300.0 - h - 18, w + 24, 18), cols["pillar"].lightened(0.08))
		"ground":
			c.draw_rect(Rect2(-700, 0, W + 1400, 800), cols["ground"])
			for x in range(-700, int(W) + 700, 96):
				c.draw_rect(Rect2(x, 24, 3, 800), cols["line"])
			for y in [100, 200, 300]:
				c.draw_rect(Rect2(-700, y, W + 1400, 3), cols["line"])
			c.draw_rect(Rect2(-700, 0, W + 1400, 10), cols["ground"].lightened(0.25))
			c.draw_rect(Rect2(-700, -1400, 700, 2200), Color(0.03, 0.03, 0.05))
			c.draw_rect(Rect2(W, -1400, 700, 2200), Color(0.03, 0.03, 0.05))
			c.draw_rect(Rect2(-14, -1400, 14, 1400), cols["ground"].lightened(0.1))
			c.draw_rect(Rect2(W, -1400, 14, 1400), cols["ground"].lightened(0.1))
			for pf in platforms:
				c.draw_rect(Rect2(pf["x"], pf["y"], pf["w"], 26), cols["plat"].darkened(0.35))
				c.draw_rect(Rect2(pf["x"], pf["y"], pf["w"], 8), cols["plat"].lightened(0.2))
				for k in range(int(pf["w"] / 40.0)):
					c.draw_rect(Rect2(pf["x"] + k * 40.0, pf["y"] + 8, 2, 18), cols["line"])
		"fx":
			_draw_fx(c)

func _draw_fx(c: CanvasItem) -> void:
	# 危険範囲(地面)
	for t in teles:
		var k: float = clampf(1.0 - t["t"] / t["max"], 0.0, 1.0)
		c.draw_set_transform(Vector2(t["x"], -4), 0.0, Vector2(1.0, 0.22))
		c.draw_circle(Vector2.ZERO, t["r"], Color(1, 0.1, 0.1, 0.2))
		c.draw_circle(Vector2.ZERO, t["r"] * k, Color(1, 0.15, 0.1, 0.4))
		c.draw_arc(Vector2.ZERO, t["r"], 0, TAU, 40, Color(1, 0.3, 0.2, 0.9), 6.0)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# 衝撃波・土煙
	for b in booms:
		var a: float = clampf(b["t"] / b["dur"], 0.0, 1.0)
		var rr: float = b["r"] * (1.0 - a * 0.7)
		var col: Color = b.get("col", Color(1, 0.8, 0.5))
		c.draw_arc(b["p"], rr, PI, TAU, 28, Color(col.r, col.g, col.b, a), 8.0 * a + 1.0)
	# ドロップ
	for pk in pickups:
		var col2: Color = pk["col"]
		var sz: float = clampf(5.0 + log(float(pk["n"]) + 1.0) * 2.2, 5.0, 15.0)
		var p: Vector2 = pk["p"]
		c.draw_circle(p, sz * 1.8, Color(col2.r, col2.g, col2.b, 0.2))
		var poly := PackedVector2Array([p + Vector2(0, -sz), p + Vector2(sz, 0), p + Vector2(0, sz), p + Vector2(-sz, 0)])
		c.draw_colored_polygon(poly, col2)
		poly.append(poly[0])
		c.draw_polyline(poly, Color.WHITE, 1.5)
	# 斬撃
	for s in slashes:
		var a2: float = clampf(s["t"] / s["dur"], 0.0, 1.0)
		var col3 := Color(1, 1, 1, a2 * 0.9)
		match s["type"]:
			"scythe":
				var wt: Dictionary = Defs.WTYPES["scythe"]
				c.draw_arc(s["p"], float(wt["rng"]) * (1.1 - a2 * 0.1), s["aim"] - float(wt["arc"]) / 2.0, s["aim"] + float(wt["arc"]) / 2.0, 28, col3, 10.0 * a2 + 2.0)
			"spear":
				var dir := Vector2.from_angle(s["aim"])
				c.draw_line(s["p"] + dir * 20.0, s["p"] + dir * float(Defs.WTYPES["spear"]["rng"]), col3, 14.0 * a2 + 2.0)
			"hammer":
				var wt2: Dictionary = Defs.WTYPES["hammer"]
				var hc := Vector2(s["p"].x + s["face"] * float(wt2["rng"]) * 0.8, -10.0)
				c.draw_arc(hc, float(wt2["rad"]) * (1.0 - a2 * 0.3), PI, TAU, 30, col3, 12.0 * a2 + 2.0)
				c.draw_circle(hc, float(wt2["rad"]) * (1.0 - a2 * 0.3), Color(1, 0.9, 0.6, a2 * 0.15))
	# 弾
	for q in projs:
		var c3: Color = q["col"]
		var al: float = 0.5 if q["delay"] > 0.0 else 1.0
		c.draw_circle(q["p"], q["r"] * 2.0, Color(c3.r, c3.g, c3.b, 0.25 * al))
		c.draw_circle(q["p"], q["r"], Color(c3.r, c3.g, c3.b, al))
		c.draw_circle(q["p"], q["r"] * 0.45, Color(1, 1, 1, al))

# ---------------- 戦闘ロジック ----------------
func add_tele(x: float, r: float, t: float) -> void:
	teles.append({"x": x, "r": r, "t": t, "max": maxf(t, 0.05)})

func add_wave(x: float, r: float) -> void:
	booms.append({"p": Vector2(x, -6), "r": r, "t": 0.35, "dur": 0.35})

func puff(pos: Vector2) -> void:
	booms.append({"p": pos + Vector2(0, -4), "r": 46.0, "t": 0.25, "dur": 0.25, "col": Color(1, 1, 1)})

## 弾を追加する。segs はイージング付きの区間列:
##   {"to": Vector2 か null(=その区間の開始時のプレイヤー位置), "dur": 秒, "trans": Tween.TRANS_*, "ease": Tween.EASE_*, "arc": 山なりの高さ(任意)}
func add_proj(p: Vector2, segs: Array, dmg: float, r: float, col: Color, src: String, delay: float = 0.0, boom: float = 0.0) -> void:
	projs.append({"p": p, "segs": segs, "i": 0, "t": 0.0, "started": false, "p0": p, "p1": p, "delay": delay,
		"dmg": dmg, "r": r, "col": col, "src": src, "boom": boom})

func _update_projs(dt: float) -> void:
	for q in projs.duplicate():
		if q["delay"] > 0.0:
			q["delay"] -= dt
			continue
		var sg: Dictionary = q["segs"][q["i"]]
		if not q["started"]:
			q["started"] = true
			q["p0"] = q["p"]
			q["p1"] = sg["to"] if sg["to"] != null else player.center()
			q["t"] = 0.0
		q["t"] += dt
		var dur: float = float(sg["dur"])
		var tt: float = minf(q["t"], dur)
		var u: float = Tween.interpolate_value(0.0, 1.0, tt, dur, sg["trans"], sg["ease"])
		var pos: Vector2 = q["p0"].lerp(q["p1"], u)
		pos.y -= float(sg.get("arc", 0.0)) * sin(PI * tt / dur)
		q["p"] = pos
		if not player.dead and pos.distance_to(player.center()) < float(q["r"]) + 22.0:
			player.hurt(q["dmg"], q["src"], pos.x - signf(player.position.x - pos.x))
			_explode(q)
			projs.erase(q)
			continue
		if q["t"] >= dur:
			q["i"] += 1
			q["started"] = false
			if q["i"] >= q["segs"].size():
				_explode(q)
				projs.erase(q)

func _explode(q: Dictionary) -> void:
	var rad: float = float(q["boom"])
	if rad > 0.0:
		add_wave(q["p"].x, rad)
		if not player.dead and absf(player.position.x - q["p"].x) <= rad and absf(player.position.y - 0.0) < 90.0:
			player.hurt(float(q["dmg"]), String(q["src"]), q["p"].x)
	else:
		booms.append({"p": q["p"], "r": 30.0, "t": 0.2, "dur": 0.2, "col": q["col"]})

func player_attack(p: Player, aim: float, w: Dictionary) -> void:
	var wt: Dictionary = Defs.WTYPES[w["type"]]
	var dir := Vector2.from_angle(aim)
	var c := p.center()
	var base := eff_dmg(w)
	var kb: float = wt["kb"]
	var hit_any := false
	for e in enemies.duplicate():
		if not e.alive:
			continue
		var rel: Vector2 = e.center() - c
		var hit := false
		match w["type"]:
			"scythe":
				hit = rel.length() <= float(wt["rng"]) + e.r + 10.0 and absf(angle_difference(aim, rel.angle())) <= float(wt["arc"]) / 2.0 + 0.15
			"spear":
				var along: float = rel.dot(dir)
				var perp: float = absf(rel.cross(dir))
				hit = along > -10.0 and along <= float(wt["rng"]) + e.r and perp <= float(wt["width"]) + e.hh * 0.8
			"hammer":
				var hc := Vector2(p.position.x + p.face * float(wt["rng"]) * 0.8, -20.0)
				hit = absf(e.position.x - hc.x) <= float(wt["rad"]) + e.r and absf(e.position.y - p.position.y) < 90.0 or (e.center() - hc).length() <= float(wt["rad"]) + e.r
		if hit:
			hit_any = true
			var crit := randf() < float(w["crit"])
			var dmg := base * randf_range(0.9, 1.1) * (2.0 if crit else 1.0)
			e.take_hit(dmg, p.position, kb, crit)
	slashes.append({"type": w["type"], "p": c, "aim": aim, "face": p.face, "t": 0.18, "dur": 0.18})
	if hit_any:
		shake = maxf(shake, 4.0 if w["type"] != "hammer" else 9.0)

func spawn_enemy(key: String, pos: Vector2, mult: float, aggro_now: bool = false) -> Enemy:
	var e := Enemy.new()
	add_child(e)
	e.setup(self, key, mult)
	e.position = Vector2(pos.x, 0.0)
	e.aggro = aggro_now
	enemies.append(e)
	return e

func rand_x(min_dist: float) -> float:
	for i in range(30):
		var x := randf_range(420.0, W - 260.0)
		if absf(x - player.position.x) >= min_dist:
			return x
	return W - 300.0

func enemy_killed(e: Enemy) -> void:
	enemies.erase(e)
	kills += 1
	var d: Dictionary = e.d
	var mult := 1.0 + 0.3 * (floor_no - 1)
	for m in d["drops"]:
		var range_: Array = d["drops"][m]
		var n := int(round(randi_range(int(range_[0]), int(range_[1])) * mult))
		if n > 0:
			_spawn_pickup(e.center(), m, n)
	if randf() < 0.07:
		_spawn_pickup(e.center(), "heal", 1)
	if e.key == "boss":
		boss_ref = null
		projs.clear()
		for o in enemies.duplicate():
			if o.alive:
				o.take_hit(99999.0, o.position, 0.0, false)
		unlock("clear", "終了集団")
		get_tree().create_timer(2.4).timeout.connect(func(): show_result(true))

func _spawn_pickup(p: Vector2, m: String, n: int) -> void:
	var col: Color = Color("ff4060") if m == "heal" else Defs.MATS[m]["col"]
	pickups.append({"p": p, "v": Vector2(randf_range(-260, 260), -randf_range(350, 650)), "mat": m, "n": n, "t": 0.0, "col": col})

func on_player_dead(src: String) -> void:
	if src == "flower":
		save["plant"] = int(save["plant"]) + 1
		if int(save["plant"]) >= 5:
			unlock("plant", "植物連鎖")
	save_game()
	get_tree().create_timer(1.6).timeout.connect(func(): show_result(false, src))

func open_portal() -> void:
	portal_on = true
	portal.visible = true
	portal.position = portal_pos()
	toast("出口が開いた → 右へ")

func next_floor() -> void:
	floor_no += 1
	save["best"] = maxi(int(save["best"]), floor_no)
	player.hp = minf(player.max_hp, player.hp + player.max_hp * 0.35)
	start_floor()

func _build_stage() -> void:
	platforms.clear()
	if floor_no >= MAX_FLOOR:
		W = 1900.0
		platforms = [{"x": 330.0, "y": -130.0, "w": 300.0}, {"x": 800.0, "y": -260.0, "w": 300.0}, {"x": 1270.0, "y": -130.0, "w": 300.0}]
	else:
		W = 3200.0
		for i in range(int(W / 620.0)):
			platforms.append({"x": 420.0 + i * 620.0 + randf_range(-60, 60), "y": [-130.0, -260.0][randi() % 2], "w": randf_range(240, 360)})
	for ch in decor.get_children():
		ch.queue_free()
	var frames := Defs.make_frames({"burn": {"path": "res://Assets/Other/Torch/Torch 16x16.png", "fw": 16, "fh": 16, "n": 6, "fps": 9, "vert": true}})
	for i in range(int(W / 450.0) + 1):
		var t := AnimatedSprite2D.new()
		t.sprite_frames = frames
		t.scale = Vector2(4, 4)
		t.position = Vector2(250.0 + i * 450.0, -270.0)
		decor.add_child(t)
		t.play("burn")
		t.frame = randi() % 6
	back.queue_redraw()
	ground.queue_redraw()

func start_floor() -> void:
	for e in enemies:
		e.queue_free()
	enemies.clear()
	projs.clear()
	pickups.clear()
	teles.clear()
	slashes.clear()
	booms.clear()
	boss_ref = null
	portal_on = false
	portal.visible = false
	_build_stage()
	player.position = Vector2(140, 0)
	player.vel = Vector2.ZERO
	player.iframes = 1.0
	cam.position = Vector2(clampf(player.position.x, 640.0, W - 640.0), -190)
	var f := floor_no
	var m := hp_mult()
	if f >= MAX_FLOOR:
		boss_ref = spawn_enemy("boss", Vector2(W - 400.0, 0), m)
		for i in range(8):
			spawn_enemy("spider", Vector2(rand_x(500), 0), m)
		for i in range(4):
			spawn_enemy("grunt", Vector2(rand_x(500), 0), m)
		toast("最深部")
	else:
		for i in range(8 + f * 3):
			spawn_enemy("grunt", Vector2(rand_x(450), 0), m)
		for i in range(8 + f * 4):
			spawn_enemy("spider", Vector2(rand_x(450), 0), m)
		for i in range(2 + f):
			spawn_enemy("flower", Vector2(rand_x(350), 0), m)
		if f >= 2:
			for i in range(1 + f):
				spawn_enemy("caster", Vector2(rand_x(450), 0), m)
		if f >= 3:
			for i in range(f - 1):
				spawn_enemy("giant", Vector2(rand_x(500), 0), m)
		toast("地下 %d 階" % f)

func start_run(start_floor_no: int) -> void:
	state = "play"
	floor_no = start_floor_no
	kills = 0
	run_time = 0.0
	run_gain = {}
	save["runs"] = int(save["runs"]) + 1
	forge.visible = false
	result.visible = false
	hud.visible = true
	player.visible = true
	player.reset_state()
	start_floor()

func show_hub() -> void:
	state = "hub"
	for e in enemies:
		e.queue_free()
	enemies.clear()
	projs.clear()
	pickups.clear()
	teles.clear()
	booms.clear()
	slashes.clear()
	player.visible = false
	portal.visible = false
	hud.visible = false
	result.visible = false
	forge.visible = true
	floor_no = 1
	_build_stage()
	cam.position = Vector2(W / 2.0, -190)
	save_game()
	refresh_forge()

func show_result(win: bool, src: String = "") -> void:
	if state != "play":
		return
	state = "result"
	save["best"] = maxi(int(save["best"]), floor_no)
	save_game()
	var t := "[center][font_size=34][b]%s[/b][/font_size][/center]\n" % ("クリア！ サラマンダーウィッチを倒した" if win else "死亡")
	if not win and src != "":
		t += "[center]%s に倒された[/center]\n" % Defs.ENEMIES[src]["name"]
	t += "[center]到達 地下%d階 / 討伐 %d / %d秒[/center]\n\n[center][b]獲得素材[/b][/center]\n" % [floor_no, kills, int(run_time)]
	for m in Defs.MAT_ORDER:
		t += "[center][color=#%s]%s +%s[/color][/center]\n" % [Defs.MATS[m]["col"].to_html(false), Defs.MATS[m]["name"], fmt(run_gain.get(m, 0))]
	result_lbl.text = t
	result.visible = true

# ---------------- 毎フレーム ----------------
func _process(dt: float) -> void:
	if state == "play":
		_update_play(dt)
	elif state == "hub":
		cam.position.x = W / 2.0 + sin(Time.get_ticks_msec() / 4000.0) * 300.0
	back.position.x = cam.position.x * 0.5
	fx.queue_redraw()

func _update_play(dt: float) -> void:
	dt = minf(dt, 0.05)
	run_time += dt
	if Input.is_key_pressed(KEY_ESCAPE) and run_time > 0.5:
		show_result(false)
		return
	player.tick(dt)
	for e in enemies.duplicate():
		e.tick(dt)
	_separate()
	_update_projs(dt)
	for t in teles.duplicate():
		t["t"] -= dt
		if t["t"] <= 0.0:
			teles.erase(t)
	for b in booms.duplicate():
		b["t"] -= dt
		if b["t"] <= 0.0:
			booms.erase(b)
	for s in slashes.duplicate():
		s["t"] -= dt
		if s["t"] <= 0.0:
			slashes.erase(s)
	# ドロップ回収
	for pk in pickups.duplicate():
		pk["t"] += dt
		if pk["t"] < 0.55:
			pk["v"].y += 1500.0 * dt
			pk["p"] += pk["v"] * dt
			if pk["p"].y > -12.0:
				pk["p"].y = -12.0
				pk["v"].y *= -0.35
				pk["v"].x *= 0.7
		else:
			var to: Vector2 = player.center() - pk["p"]
			var sp: float = 420.0 + (pk["t"] - 0.55) * 1000.0
			pk["p"] += to.normalized() * minf(sp * dt, to.length())
			if to.length() < 26.0:
				_collect(pk)
				pickups.erase(pk)
	# クリア判定
	if not portal_on and enemies.is_empty() and floor_no < MAX_FLOOR and state == "play":
		open_portal()
	if portal_on and not player.dead and absf(player.position.x - portal_pos().x) < 60.0:
		next_floor()
	# カメラ
	var tx: float = clampf(player.position.x, 640.0, maxf(640.0, W - 640.0))
	var ty: float = -190.0 + minf(0.0, player.position.y + 120.0) * 0.45
	cam.position = cam.position.lerp(Vector2(tx, ty), 1.0 - pow(0.0005, dt))
	shake = maxf(0.0, shake - 40.0 * dt)
	cam.offset = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * shake
	_update_hud()

func _separate() -> void:
	var n := enemies.size()
	for i in range(n):
		var a: Enemy = enemies[i]
		if not a.alive or a.key == "flower" or a.key == "boss":
			continue
		for j in range(i + 1, n):
			var b: Enemy = enemies[j]
			if not b.alive or b.key == "flower" or b.key == "boss":
				continue
			var dx: float = a.position.x - b.position.x
			var rr: float = (a.r + b.r) * 0.7
			if absf(dx) < rr:
				var push: float = (rr - absf(dx)) * 0.5
				var sg: float = 1.0 if dx >= 0.0 else -1.0
				a.position.x += sg * push
				b.position.x -= sg * push

func _collect(pk: Dictionary) -> void:
	if pk["mat"] == "heal":
		player.hp = minf(player.max_hp, player.hp + player.max_hp * 0.2)
		pop(player.position + Vector2(0, -120), "+回復", Color("7fff9f"))
		return
	var m: String = pk["mat"]
	save["mats"][m] = mat(m) + int(pk["n"])
	run_gain[m] = int(run_gain.get(m, 0)) + int(pk["n"])

# ---------------- UI ----------------
func _style(bg: Color, border: Color = Color(0, 0, 0, 0), bw: int = 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(4)
	s.content_margin_left = 10
	s.content_margin_right = 10
	s.content_margin_top = 6
	s.content_margin_bottom = 6
	return s

func _build_hud(ui: CanvasLayer) -> void:
	hud = Control.new()
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(hud)
	hp_bar = ProgressBar.new()
	hp_bar.position = Vector2(16, 16)
	hp_bar.size = Vector2(320, 22)
	hp_bar.show_percentage = false
	hp_bar.add_theme_stylebox_override("background", _style(Color(0.1, 0.05, 0.05, 0.85), Color("5a3a3a"), 2))
	hp_bar.add_theme_stylebox_override("fill", _style(Color("b02a35")))
	hud.add_child(hp_bar)
	info_lbl = Label.new()
	info_lbl.position = Vector2(16, 44)
	info_lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	info_lbl.add_theme_constant_override("outline_size", 5)
	hud.add_child(info_lbl)
	mats_lbl = RichTextLabel.new()
	mats_lbl.bbcode_enabled = true
	mats_lbl.fit_content = true
	mats_lbl.scroll_active = false
	mats_lbl.custom_minimum_size = Vector2(260, 0)
	mats_lbl.anchor_left = 1.0
	mats_lbl.anchor_right = 1.0
	mats_lbl.offset_left = -280
	mats_lbl.offset_right = -14
	mats_lbl.offset_top = 14
	mats_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(mats_lbl)
	boss_bar = ProgressBar.new()
	boss_bar.anchor_left = 0.5
	boss_bar.anchor_right = 0.5
	boss_bar.offset_left = -280
	boss_bar.offset_right = 280
	boss_bar.offset_top = 16
	boss_bar.offset_bottom = 36
	boss_bar.show_percentage = false
	boss_bar.add_theme_stylebox_override("background", _style(Color(0.05, 0.02, 0.08, 0.85), Color("5a3a6a"), 2))
	boss_bar.add_theme_stylebox_override("fill", _style(Color("8a2aa0")))
	boss_bar.visible = false
	hud.add_child(boss_bar)
	boss_lbl = Label.new()
	boss_lbl.text = "サラマンダーウィッチ"
	boss_lbl.anchor_left = 0.5
	boss_lbl.anchor_right = 0.5
	boss_lbl.offset_left = -100
	boss_lbl.offset_top = 38
	boss_lbl.visible = false
	hud.add_child(boss_lbl)
	var help := Label.new()
	help.text = "A/D 移動 / W・Space ジャンプ(2段) / S+ジャンプ 足場を降りる / 左クリック or J 攻撃(マウス方向) / Shift ダッシュ / Esc 拠点へ"
	help.anchor_top = 1.0
	help.anchor_bottom = 1.0
	help.offset_left = 14
	help.offset_top = -34
	help.modulate = Color(1, 1, 1, 0.55)
	hud.add_child(help)
	toast_lbl = Label.new()
	toast_lbl.anchor_left = 0.5
	toast_lbl.anchor_right = 0.5
	toast_lbl.offset_left = -300
	toast_lbl.offset_right = 300
	toast_lbl.offset_top = 90
	toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_lbl.add_theme_font_size_override("font_size", 26)
	toast_lbl.add_theme_color_override("font_color", Color("e8d49a"))
	toast_lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	toast_lbl.add_theme_constant_override("outline_size", 8)
	toast_lbl.modulate.a = 0.0
	toast_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(toast_lbl)

func _update_hud() -> void:
	hp_bar.max_value = player.max_hp
	hp_bar.value = player.hp
	var w := cur_weapon()
	info_lbl.text = "HP %d/%d   地下%d階   残敵 %d   討伐 %d\n%s" % [int(player.hp), int(player.max_hp), floor_no, enemies.size(), kills, weapon_name(w)]
	var t := ""
	for m in Defs.MAT_ORDER:
		var g: int = int(run_gain.get(m, 0))
		t += "[right][color=#%s]%s %s[/color]  [color=#8f8]+%s[/color][/right]\n" % [Defs.MATS[m]["col"].to_html(false), Defs.MATS[m]["name"], fmt(mat(m)), fmt(g)]
	mats_lbl.text = t
	var b := boss_ref
	boss_bar.visible = b != null and b.alive
	boss_lbl.visible = boss_bar.visible
	if boss_bar.visible:
		boss_bar.max_value = b.max_hp
		boss_bar.value = b.hp

func _build_forge(ui: CanvasLayer) -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for s in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + s, 70)
	margin.add_theme_constant_override("margin_top", 30)
	margin.add_theme_constant_override("margin_bottom", 30)
	ui.add_child(margin)
	forge = margin
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _style(Color(0.07, 0.06, 0.09, 0.96), Color("c9b27c"), 2))
	margin.add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	panel.add_child(vb)
	var title := Label.new()
	title.text = "鍛冶場 ― 素材を捧げて、武器を鍛える"
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Color("c9b27c"))
	vb.add_child(title)
	forge_mats = RichTextLabel.new()
	forge_mats.bbcode_enabled = true
	forge_mats.fit_content = true
	forge_mats.scroll_active = false
	vb.add_child(forge_mats)
	tabs = TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(tabs)
	rec_box = _tab_box("製作")
	enh_box = _tab_box("強化")
	wep_box = _tab_box("所持武器")
	var bottom := HBoxContainer.new()
	bottom.alignment = BoxContainer.ALIGNMENT_END
	bottom.add_theme_constant_override("separation", 12)
	vb.add_child(bottom)
	var lbl := Label.new()
	lbl.text = "開始階層"
	bottom.add_child(lbl)
	start_spin = SpinBox.new()
	start_spin.min_value = 1
	start_spin.max_value = 1
	bottom.add_child(start_spin)
	var go := Button.new()
	go.text = "  出撃  "
	go.add_theme_font_size_override("font_size", 22)
	go.pressed.connect(func(): start_run(int(start_spin.value)))
	bottom.add_child(go)

func _tab_box(nm: String) -> VBoxContainer:
	var sc := ScrollContainer.new()
	sc.name = nm
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(sc)
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 10)
	sc.add_child(vb)
	return vb

func _clear(box: Control) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()

func _row(box: Control, text: String, btns: Array) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var l := RichTextLabel.new()
	l.bbcode_enabled = true
	l.fit_content = true
	l.scroll_active = false
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.text = text
	row.add_child(l)
	for b in btns:
		var btn := Button.new()
		btn.text = b["text"]
		btn.disabled = b.get("disabled", false)
		btn.custom_minimum_size = Vector2(110, 40)
		btn.pressed.connect(b["fn"])
		row.add_child(btn)
	box.add_child(row)
	box.add_child(HSeparator.new())

func refresh_forge() -> void:
	var t := ""
	for m in Defs.MAT_ORDER:
		t += "[color=#%s]%s %s[/color]    " % [Defs.MATS[m]["col"].to_html(false), Defs.MATS[m]["name"], fmt(mat(m))]
	forge_mats.text = t
	start_spin.max_value = maxi(1, int(save["best"]))
	start_spin.value = clampi(int(start_spin.value), 1, int(save["best"]))
	# 製作
	_clear(rec_box)
	for rec in Defs.RECIPES:
		var wt: Dictionary = Defs.WTYPES[rec["type"]]
		var base: float = Defs.TIER_DMG[int(rec["tier"]) - 1] * float(wt["mult"])
		var txt := "[b]%s[/b]  %s %s  基礎攻撃力 約%d  [color=#888]%s[/color]\n%s" % [rec["name"], Defs.TIER_NAME[int(rec["tier"]) - 1], wt["name"], int(base), wt["desc"], cost_text(rec["cost"])]
		_row(rec_box, txt, [{"text": "製作", "disabled": not can_afford(rec["cost"]), "fn": craft.bind(rec)}])
	# 強化
	_clear(enh_box)
	var w := cur_weapon()
	var lvl: int = int(w["lvl"])
	var maxed := lvl >= Defs.MAX_LVL
	var cost := enh_cost(w)
	var txt2 := "装備中: " + weapon_text(w) + "\n"
	if maxed:
		txt2 += "[color=#e8d49a]これ以上は強化できない[/color]"
	else:
		txt2 += "次の強化 (+%d → +%d): 攻撃力 %d → %d\n%s" % [lvl, lvl + 1, int(eff_dmg(w)), int(eff_dmg(w) / (1.0 + 0.12 * lvl) * (1.0 + 0.12 * (lvl + 1))), cost_text(cost)]
	_row(enh_box, txt2, [
		{"text": "強化 x1", "disabled": maxed or not can_afford(cost), "fn": enhance.bind(1)},
		{"text": "強化 x10", "disabled": maxed or not can_afford(cost), "fn": enhance.bind(10)},
	])
	# 所持武器
	_clear(wep_box)
	for ww in save["weapons"]:
		var eq: bool = int(ww["id"]) == int(save["equipped"])
		var t3 := weapon_text(ww) + ("   [color=#7fff9f][装備中][/color]" if eq else "")
		_row(wep_box, t3, [
			{"text": "装備中" if eq else "装備", "disabled": eq, "fn": equip.bind(int(ww["id"]))},
			{"text": "分解", "disabled": eq or save["weapons"].size() <= 1, "fn": dismantle.bind(int(ww["id"]))},
		])
	var note := Label.new()
	note.text = "分解すると製作コストの40%の素材が戻る"
	note.modulate = Color(1, 1, 1, 0.5)
	wep_box.add_child(note)

func enh_cost(w: Dictionary) -> Dictionary:
	var base: Dictionary = Defs.ENH_COST[int(w["tier"])]
	var f: float = pow(1.35, int(w["lvl"]))
	var c := {}
	for m in base:
		c[m] = int(ceil(float(base[m]) * f))
	return c

func craft(rec: Dictionary) -> void:
	if not can_afford(rec["cost"]):
		return
	pay(rec["cost"])
	var tier: int = rec["tier"]
	var w := {
		"id": int(save["next_id"]), "type": rec["type"], "tier": tier, "name": rec["name"], "rid": rec["id"],
		"dmg": Defs.TIER_DMG[tier - 1] * randf_range(0.9, 1.2), "spd": randf_range(0.95, 1.12),
		"crit": 0.05 + randf() * 0.04 * tier, "lvl": 0,
	}
	save["next_id"] = int(save["next_id"]) + 1
	save["weapons"].append(w)
	save["equipped"] = w["id"]
	save_game()
	toast("製作: " + weapon_name(w))
	refresh_forge()

func enhance(times: int) -> void:
	var w := cur_weapon()
	var done := 0
	for i in range(times):
		if int(w["lvl"]) >= Defs.MAX_LVL:
			break
		var c := enh_cost(w)
		if not can_afford(c):
			break
		pay(c)
		w["lvl"] = int(w["lvl"]) + 1
		done += 1
	if done > 0:
		save_game()
		toast("%s に強化 (+%d)" % [w["name"], int(w["lvl"])])
	refresh_forge()

func equip(id: int) -> void:
	save["equipped"] = id
	save_game()
	refresh_forge()

func dismantle(id: int) -> void:
	for ww in save["weapons"]:
		if int(ww["id"]) == id:
			var rec: Dictionary = Defs.RECIPES.filter(func(r): return r["id"] == ww["rid"])[0]
			for m in rec["cost"]:
				save["mats"][m] = mat(m) + int(int(rec["cost"][m]) * 0.4)
			save["weapons"].erase(ww)
			break
	save_game()
	refresh_forge()

func _build_result(ui: CanvasLayer) -> void:
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.visible = false
	ui.add_child(c)
	result = c
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _style(Color(0.05, 0.04, 0.07, 0.95), Color("c9b27c"), 2))
	c.add_child(panel)
	var vb := VBoxContainer.new()
	vb.custom_minimum_size = Vector2(520, 0)
	vb.add_theme_constant_override("separation", 14)
	panel.add_child(vb)
	result_lbl = RichTextLabel.new()
	result_lbl.bbcode_enabled = true
	result_lbl.fit_content = true
	result_lbl.scroll_active = false
	vb.add_child(result_lbl)
	var b := Button.new()
	b.text = "拠点(鍛冶場)へ戻る"
	b.custom_minimum_size = Vector2(0, 44)
	b.pressed.connect(show_hub)
	vb.add_child(b)

# ---------------- 自動テスト (--autotest) ----------------
func shot(nm: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path("res://_shots/%s.png" % nm))

func auto_test() -> void:
	no_save = true
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://_shots"))
	var log := FileAccess.open(ProjectSettings.globalize_path("res://_shots/log.txt"), FileAccess.WRITE)
	log.store_line("autotest start")
	save["mats"] = {"scrap": 6000, "bone": 3000, "soul": 1500, "nectar": 1200, "core": 40}
	save["best"] = 5
	refresh_forge()
	await shot("1_forge")
	craft(Defs.RECIPES[3])   # 骨喰みの大鎌
	enhance(10)
	if OS.get_environment("AT_WEAPON") != "":
		craft(Defs.RECIPES[int(OS.get_environment("AT_WEAPON"))])
	log.store_line("weapon: %s" % weapon_text(cur_weapon()))
	log.store_line("mats after craft: %s" % str(save["mats"]))
	start_run(int(OS.get_environment("AT_FLOOR")) if OS.get_environment("AT_FLOOR") != "" else 1)
	player.auto = true
	if OS.get_environment("AT_BOSS") != "" and boss_ref != null:
		boss_ref.position.x = player.position.x + 500.0
		boss_ref.aggro = true
		player.max_hp = 99999.0
		player.hp = 99999.0
	Engine.time_scale = float(OS.get_environment("AT_SPEED")) if OS.get_environment("AT_SPEED") != "" else 3.0
	var t0 := Time.get_ticks_msec()
	var next_shot := 3.0
	var n := 0
	# 全スプライトが可視か(透明化バグの検知)
	var bad := 0
	while state == "play" and Time.get_ticks_msec() - t0 < 100000:
		await get_tree().process_frame
		if player.visible and not player.dead and player.spr.modulate.a < 0.5 and player.iframes <= 0.0:
			bad += 1
		if run_time > next_shot and n < 4:
			n += 1
			next_shot += 6.0
			await shot("3_battle_%d" % n)
		if player.dead:
			break
	Engine.time_scale = 1.0
	log.store_line("floor %d kills %d hp %d time %d state %s transparent_frames %d" % [floor_no, kills, int(player.hp), int(run_time), state, bad])
	log.store_line("run gain: %s" % str(run_gain))
	await shot("4_end")
	log.close()
	get_tree().quit()
