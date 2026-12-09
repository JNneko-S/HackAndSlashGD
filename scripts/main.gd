extends Node2D
## ハクスラ: 敵を大量に倒して素材を集め、鍛冶場で素材を大量消費して武器を作る

const ARENA := Rect2(-900, -520, 1800, 1040)
const PORTAL_POS := Vector2(0, -40)
const SAVE_PATH := "user://save.json"
const MAX_FLOOR := 5

var save: Dictionary = {}
var state := "hub"   # hub | play | result
var player: Player
var enemies: Array = []
var projs: Array = []
var pickups: Array = []
var slashes: Array = []
var teles: Array = []
var floor_no := 1
var kills := 0
var run_gain: Dictionary = {}
var portal: AnimatedSprite2D
var portal_on := false
var boss_ref: Enemy = null
var shake := 0.0
var run_time := 0.0
var cam: Camera2D
var torches: Array = []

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
	y_sort_enabled = true
	load_game()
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
	portal.visible = false
	add_child(portal)
	portal.play("idle")
	_build_torches()
	var ui := CanvasLayer.new()
	add_child(ui)
	_build_hud(ui)
	_build_forge(ui)
	_build_result(ui)
	show_hub()
	if "--autotest" in OS.get_cmdline_user_args():
		auto_test()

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

var no_save := false   # 自動テスト中はセーブしない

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

func nearest_enemy(p: Vector2):
	var best = null
	var bd := 1e18
	for e in enemies:
		if e.alive:
			var dd: float = p.distance_squared_to(e.position)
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

# ---------------- ワールド ----------------
func _build_torches() -> void:
	var frames := Defs.make_frames({"burn": {"path": "res://Assets/Other/Torch/Torch 16x16.png", "fw": 16, "fh": 16, "n": 6, "fps": 9, "vert": true}})
	for i in range(8):
		var t := AnimatedSprite2D.new()
		t.sprite_frames = frames
		t.scale = Vector2(4, 4)
		t.position = Vector2(ARENA.position.x + 120 + i * (ARENA.size.x - 240) / 7.0, ARENA.position.y + 40)
		t.visible = false
		add_child(t)
		t.play("burn")
		t.frame = randi() % 6
		torches.append(t)

func floor_cols() -> Array:
	var pal := [
		[Color("3a3a4c"), Color("424256")], [Color("4a3638"), Color("543e41")], [Color("34483a"), Color("3b5242")],
		[Color("343850"), Color("3b4060")], [Color("4a344a"), Color("573d57")]]
	return pal[clampi(floor_no - 1, 0, 4)]

func _draw() -> void:
	var cols := floor_cols()
	draw_rect(ARENA.grow(600), Color(0.02, 0.02, 0.03))
	draw_rect(ARENA, cols[0])
	var ts := 80
	var ix0 := int(ARENA.position.x)
	var iy0 := int(ARENA.position.y)
	for xi in range(int(ARENA.size.x / ts)):
		for yi in range(int(ARENA.size.y / ts) + 1):
			if (xi + yi) % 2 == 0:
				draw_rect(Rect2(ix0 + xi * ts, iy0 + yi * ts, ts, ts).intersection(ARENA), cols[1])
	draw_rect(Rect2(ARENA.position.x - 30, ARENA.position.y - 90, ARENA.size.x + 60, 90), Color("3a3446"))
	draw_rect(Rect2(ARENA.position.x - 30, ARENA.position.y - 90, ARENA.size.x + 60, 90), Color("14121a"), false, 4.0)
	draw_rect(ARENA.grow(30), Color("14121a"), false, 14.0)
	# 危険範囲
	for t in teles:
		var k: float = clampf(1.0 - t["t"] / t["max"], 0.0, 1.0)
		draw_circle(t["p"], t["r"], Color(1, 0.1, 0.1, 0.16))
		draw_circle(t["p"], t["r"] * k, Color(1, 0.15, 0.1, 0.3))
		draw_arc(t["p"], t["r"], 0, TAU, 40, Color(1, 0.3, 0.2, 0.8), 3.0)
	# ドロップ
	for pk in pickups:
		var c: Color = pk["col"]
		var sz: float = clampf(5.0 + log(float(pk["n"]) + 1.0) * 2.2, 5.0, 15.0)
		var p: Vector2 = pk["p"] + Vector2(0, -sin(pk["t"] * 6.0) * 3.0)
		draw_circle(p, sz * 1.8, Color(c.r, c.g, c.b, 0.2))
		draw_colored_polygon(PackedVector2Array([p + Vector2(0, -sz), p + Vector2(sz, 0), p + Vector2(0, sz), p + Vector2(-sz, 0)]), c)
		draw_polyline(PackedVector2Array([p + Vector2(0, -sz), p + Vector2(sz, 0), p + Vector2(0, sz), p + Vector2(-sz, 0), p + Vector2(0, -sz)]), Color.WHITE, 1.5)
	# 斬撃
	for s in slashes:
		var a: float = clampf(s["t"] / s["dur"], 0.0, 1.0)
		var col := Color(1, 1, 1, a * 0.9)
		match s["type"]:
			"scythe":
				var wt: Dictionary = Defs.WTYPES["scythe"]
				draw_arc(s["p"], wt["rng"] * (1.1 - a * 0.1), s["aim"] - wt["arc"] / 2.0, s["aim"] + wt["arc"] / 2.0, 28, col, 10.0 * a + 2.0)
			"spear":
				var dir := Vector2.from_angle(s["aim"])
				draw_line(s["p"] + dir * 20, s["p"] + dir * Defs.WTYPES["spear"]["rng"], col, 14.0 * a + 2.0)
			"hammer":
				var c2: Vector2 = s["p"] + Vector2.from_angle(s["aim"]) * Defs.WTYPES["hammer"]["rng"] * 0.8
				draw_arc(c2, Defs.WTYPES["hammer"]["rad"] * (1.0 - a * 0.25), 0, TAU, 36, col, 12.0 * a + 2.0)
				draw_circle(c2, Defs.WTYPES["hammer"]["rad"] * (1.0 - a * 0.25), Color(1, 0.9, 0.6, a * 0.18))
	# 弾
	for q in projs:
		var c3: Color = q["col"]
		draw_circle(q["p"], q["r"] * 2.0, Color(c3.r, c3.g, c3.b, 0.25))
		draw_circle(q["p"], q["r"], c3)
		draw_circle(q["p"], q["r"] * 0.45, Color.WHITE)

# ---------------- 戦闘ロジック ----------------
func add_tele(p: Vector2, r: float, t: float) -> void:
	teles.append({"p": p, "r": r, "t": t, "max": t})

func add_proj(p: Vector2, v: Vector2, dmg: float, life: float, r: float, col: Color, src: String) -> void:
	projs.append({"p": p, "v": v, "dmg": dmg, "life": life, "r": r, "col": col, "src": src})

func player_attack(p: Player, aim: float, w: Dictionary) -> void:
	var wt: Dictionary = Defs.WTYPES[w["type"]]
	var dir := Vector2.from_angle(aim)
	var base := eff_dmg(w)
	var kb: float = wt["kb"]
	var hit_any := false
	for e in enemies.duplicate():
		if not e.alive:
			continue
		var rel: Vector2 = e.position - p.position
		var hit := false
		match w["type"]:
			"scythe":
				hit = rel.length() <= float(wt["rng"]) + e.r and absf(angle_difference(aim, rel.angle())) <= float(wt["arc"]) / 2.0
			"spear":
				var along: float = rel.dot(dir)
				var perp: float = absf(rel.cross(dir))
				hit = along > -10.0 and along <= float(wt["rng"]) + e.r and perp <= float(wt["width"]) + e.r * 0.6
			"hammer":
				hit = (e.position - (p.position + dir * float(wt["rng"]) * 0.8)).length() <= float(wt["rad"]) + e.r
		if hit:
			hit_any = true
			var crit := randf() < float(w["crit"])
			var dmg := base * randf_range(0.9, 1.1) * (2.0 if crit else 1.0)
			e.take_hit(dmg, p.position, kb, crit)
	slashes.append({"type": w["type"], "p": p.position + Vector2(0, -30), "aim": aim, "t": 0.18, "dur": 0.18})
	if hit_any:
		shake = maxf(shake, 4.0 if w["type"] != "hammer" else 9.0)

func spawn_enemy(key: String, pos: Vector2, mult: float, aggro_now: bool = false) -> Enemy:
	var e := Enemy.new()
	add_child(e)
	e.setup(self, key, mult)
	e.position = pos
	e.aggro = aggro_now
	enemies.append(e)
	return e

func rand_arena_pos(min_dist: float) -> Vector2:
	for i in range(30):
		var p := Vector2(randf_range(ARENA.position.x + 80, ARENA.end.x - 80), randf_range(ARENA.position.y + 100, ARENA.end.y - 60))
		if p.distance_to(player.position) >= min_dist:
			return p
	return Vector2(0, -300)

func enemy_killed(e: Enemy) -> void:
	enemies.erase(e)
	kills += 1
	var d: Dictionary = e.d
	var mult := 1.0 + 0.3 * (floor_no - 1)
	for m in d["drops"]:
		var range_: Array = d["drops"][m]
		var n := int(round(randi_range(int(range_[0]), int(range_[1])) * mult))
		if n > 0:
			_spawn_pickup(e.position, m, n)
	if randf() < 0.07:
		_spawn_pickup(e.position, "heal", 1)
	if e.key == "boss":
		boss_ref = null
		for o in enemies.duplicate():
			if o.alive:
				o.take_hit(99999.0, o.position, 0.0, false)
		unlock("clear", "終了集団")
		get_tree().create_timer(2.2).timeout.connect(func(): show_result(true))
	elif e.key == "flower" or e.key == "caster":
		pass

func _spawn_pickup(p: Vector2, m: String, n: int) -> void:
	var col: Color = Color("ff4060") if m == "heal" else Defs.MATS[m]["col"]
	pickups.append({"p": p + Vector2(0, -20), "v": Vector2.from_angle(randf() * TAU) * randf_range(80, 220), "mat": m, "n": n, "t": 0.0, "col": col})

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
	portal.position = PORTAL_POS
	toast("階段が開いた")

func next_floor() -> void:
	floor_no += 1
	save["best"] = maxi(int(save["best"]), floor_no)
	player.hp = minf(player.max_hp, player.hp + player.max_hp * 0.35)
	start_floor()

func start_floor() -> void:
	for e in enemies:
		e.queue_free()
	enemies.clear()
	projs.clear()
	pickups.clear()
	teles.clear()
	slashes.clear()
	boss_ref = null
	portal_on = false
	portal.visible = false
	player.position = Vector2(0, 380)
	player.iframes = 1.0
	var f := floor_no
	var m := hp_mult()
	if f >= MAX_FLOOR:
		boss_ref = spawn_enemy("boss", Vector2(0, -260), m)
		for i in range(10):
			spawn_enemy("spider", rand_arena_pos(500), m)
		for i in range(5):
			spawn_enemy("grunt", rand_arena_pos(500), m)
		toast("最深部")
	else:
		for i in range(8 + f * 3):
			spawn_enemy("grunt", rand_arena_pos(450), m)
		for i in range(8 + f * 4):
			spawn_enemy("spider", rand_arena_pos(450), m)
		for i in range(2 + f):
			spawn_enemy("flower", rand_arena_pos(350), m)
		if f >= 2:
			for i in range(1 + f):
				spawn_enemy("caster", rand_arena_pos(450), m)
		if f >= 3:
			for i in range(f - 1):
				spawn_enemy("giant", rand_arena_pos(500), m)
		toast("地下 %d 階" % f)
	for t in torches:
		t.visible = true
	queue_redraw()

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
	player.visible = false
	portal.visible = false
	for t in torches:
		t.visible = false
	hud.visible = false
	result.visible = false
	forge.visible = true
	cam.position = Vector2.ZERO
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
	queue_redraw()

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
	# 弾
	for q in projs.duplicate():
		q["p"] += q["v"] * dt
		q["life"] -= dt
		if q["life"] <= 0.0 or not ARENA.grow(60).has_point(q["p"]):
			projs.erase(q)
		elif not player.dead and q["p"].distance_to(player.position + Vector2(0, -30)) < q["r"] + 18.0:
			player.hurt(q["dmg"], q["src"])
			projs.erase(q)
	for t in teles.duplicate():
		t["t"] -= dt
		if t["t"] <= 0.0:
			teles.erase(t)
	for s in slashes.duplicate():
		s["t"] -= dt
		if s["t"] <= 0.0:
			slashes.erase(s)
	# ドロップ回収
	for pk in pickups.duplicate():
		pk["t"] += dt
		if pk["t"] < 0.45:
			pk["p"] += pk["v"] * dt
			pk["v"] *= 0.92
		else:
			var to: Vector2 = player.position + Vector2(0, -30) - pk["p"]
			var sp: float = 380.0 + (pk["t"] - 0.45) * 900.0
			pk["p"] += to.normalized() * minf(sp * dt, to.length())
			if to.length() < 24.0:
				_collect(pk)
				pickups.erase(pk)
	# クリア判定
	if not portal_on and enemies.is_empty() and floor_no < MAX_FLOOR and state == "play":
		open_portal()
	if portal_on and not player.dead and player.position.distance_to(PORTAL_POS) < 60.0:
		next_floor()
	# カメラ
	cam.position = cam.position.lerp(player.position + Vector2(0, -40), 1.0 - pow(0.001, dt))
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
			var d: Vector2 = a.position - b.position
			var rr: float = (a.r + b.r) * 0.8
			if d.length_squared() < rr * rr and d.length_squared() > 0.01:
				var push := d.normalized() * (rr - d.length()) * 0.5
				a.position += push
				b.position -= push

func _collect(pk: Dictionary) -> void:
	if pk["mat"] == "heal":
		player.hp = minf(player.max_hp, player.hp + player.max_hp * 0.2)
		pop(player.position + Vector2(0, -100), "+回復", Color("7fff9f"))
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
	help.text = "WASD 移動 / 左クリック or J 攻撃 / Space or Shift ダッシュ / Esc 拠点へ戻る"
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
	info_lbl.text = "HP %d/%d   地下%d階   残敵 %d   討伐 %d\n%s" % [int(player.hp), int(player.max_hp), floor_no, enemies.size(), kills, weapon_name(w).replace("[b]", "")]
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
	var sep := HSeparator.new()
	box.add_child(sep)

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
	await shot("1_forge_craft")
	craft(Defs.RECIPES[3])   # 骨喰みの大鎌
	enhance(10)
	log.store_line("weapon: %s" % weapon_text(cur_weapon()))
	log.store_line("mats after craft: %s" % str(save["mats"]))
	tabs.current_tab = 1
	await shot("2_forge_enhance")
	start_run(int(OS.get_environment("AT_FLOOR")) if OS.get_environment("AT_FLOOR") != "" else 1)
	player.auto = true
	if OS.get_environment("AT_BOSS") != "" and boss_ref != null:
		boss_ref.position = player.position + Vector2(260, -140)
		boss_ref.aggro = true
		player.max_hp = 99999.0
		player.hp = 99999.0
	Engine.time_scale = 3.0
	var t0 := Time.get_ticks_msec()
	var shot_done := false
	while state == "play" and Time.get_ticks_msec() - t0 < 90000:
		await get_tree().process_frame
		if not shot_done and run_time > 4.0:
			shot_done = true
			await shot("3_battle")
		if player.dead:
			break
	Engine.time_scale = 1.0
	log.store_line("floor %d kills %d hp %d time %d state %s" % [floor_no, kills, int(player.hp), int(run_time), state])
	log.store_line("run gain: %s" % str(run_gain))
	await shot("4_end")
	log.close()
	get_tree().quit()
