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
var H: float = 720.0                # 部屋の高さ(地面から上)
var nodes: Dictionary = {}          # マップのノード id -> node
var layers: Array = []
var first_layer := 0
var cur_node := -1
var room: Dictionary = {}
var doors: Array = []
var back_door: Dictionary = {}
var seal_pos := Vector2(-9999, 0)
var hazards: Array = []
var chests: Array = []
var doors_open := false
var map_open := false
var map_view: MapView
var force_style := ""
var room_t := 0.0
var e_prev := false
var tab_prev := false
var hp_diff := 1.0
var diff_drop := 1.0
var transition := false
var pending_waves: Array = []
var deco: Node2D
var auto_enter := false
var decor_items: Array = []
var grid: Dictionary = {}              # 洞窟の固体タイル(空なら従来の平地+足場)
var cave_layer: TileMapLayer = null
var lp: Array = []
var lc: Array = []
var boss_ref: Enemy = null
var shake := 0.0
var run_time := 0.0
var cam: Camera2D
var back: Node2D
var ground: Node2D
var decor: Node2D
var fx: Node2D
var vfx: Vfx
var post_mat: ShaderMaterial
var build_col := Color("e8d49a")
var build_col2 := Color("ffffff")
var torch_pos: Array = []
var rifts: Array = []
var bs: Dictionary = {}
var set_cnt: Dictionary = {}
var base_ts := 1.0
var hs_end := 0
var ca_kick := 0.0
var flash_a := 0.0
var flash_col := Color.WHITE
var rust_cd := 0.0
var chain_depth := 0
var build_box: VBoxContainer
var gcraft_box: VBoxContainer
var tm_box: VBoxContainer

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
	deco = _layer("deco", -20)
	cam = Camera2D.new()
	add_child(cam)
	cam.make_current()
	player = Player.new()
	add_child(player)
	player.setup(self)
	player.visible = false
	fx = _layer("fx", 100)
	vfx = Vfx.new()
	vfx.main = self
	vfx.z_index = 110
	vfx.modulate = Color(1, 1, 1, 0.6)
	add_child(vfx)
	_setup_post()
	var ui := CanvasLayer.new()
	ui.layer = 5
	add_child(ui)
	_build_hud(ui)
	_build_forge(ui)
	_build_result(ui)
	map_view = MapView.new()
	map_view.main = self
	map_view.visible = false
	ui.add_child(map_view)
	recalc_build()
	show_hub()
	if "--autotest" in OS.get_cmdline_user_args():
		auto_test()

func _setup_post() -> void:
	# HDR 2D + グロー(1.0を超える色だけがブルームする) + 色収差/ビネットのポストエフェクト
	get_viewport().use_hdr_2d = true
	var env := Environment.new()
	env.background_mode = Environment.BG_CANVAS
	env.glow_enabled = true
	env.glow_intensity = 0.15
	env.glow_strength = 1.0
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.7
	env.glow_hdr_scale = 1.5
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	for i in range(1, 7):
		env.set_glow_level(i, 1.0 if i >= 2 else 0.5)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var cl := CanvasLayer.new()
	cl.layer = 1
	add_child(cl)
	var cr := ColorRect.new()
	cr.set_anchors_preset(Control.PRESET_FULL_RECT)
	cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	post_mat = ShaderMaterial.new()
	post_mat.shader = load("res://shaders/post.gdshader")
	cr.material = post_mat
	cl.add_child(cr)

func _add_light(wp: Vector2, rad: float, col: Color, inten: float) -> void:
	if lp.size() >= 24:
		return
	var vs := get_viewport().get_visible_rect().size
	var sp: Vector2 = get_viewport().get_canvas_transform() * wp
	if sp.x < -rad or sp.x > vs.x + rad or sp.y < -rad or sp.y > vs.y + rad:
		return
	lp.append(Vector4(sp.x / vs.x, sp.y / vs.y, rad / vs.y, 0.0))
	lc.append(Vector4(col.r, col.g, col.b, inten))

## 洞窟の暗闇: プレイヤー・松明・扉・罠・キノコだけが周囲を照らす(ポストシェーダで合成)
func _update_lights() -> void:
	lp.clear()
	lc.clear()
	var pal := Tiles.palette(floor_no)
	var tm: float = Time.get_ticks_msec() / 1000.0
	var amb: float = float(pal["amb"]) if state == "play" else 0.8
	if state == "play" and room.get("castle", false):
		amb = minf(0.9, amb + 0.36)
	if not charge.is_empty():
		amb *= lerpf(1.0, 0.55, clampf(float(charge["t"]) / 0.4, 0.0, 1.0))
	if state == "play":
		if player.visible and not player.dead:
			_add_light(player.center() + Vector2(0, -20.0), 950.0, Color(1.0, 0.93, 0.8).lerp(build_col, 0.15), 1.25)
		var b: Enemy = boss_ref
		if b != null and b.alive:
			_add_light(b.center(), 520.0, Color(1.0, 0.5, 0.25), 0.8)
		if doors_open:
			for d in doors:
				_add_light(Vector2(d["x"], float(d["y"]) - 60.0), 260.0, door_col(d), 0.85)
		for h in hazards:
			if h["k"] == "saw":
				_add_light(Vector2(h["x"], float(h["y"]) - 30.0), 190.0, Color(1.0, 0.55, 0.3), 0.7)
			elif h["k"] == "jet":
				var per: float = h["period"]
				if fposmod(float(h["t"]), per) > per - 0.5:
					_add_light(Vector2(h["x"], float(h["y"]) - 120.0), 320.0, Color(1.0, 0.6, 0.2), 1.0)
		for ch in chests:
			if not ch["open"]:
				_add_light(Vector2(ch["x"], float(ch["y"]) - 20.0), 170.0, Color(1.0, 0.85, 0.4), 0.7)
		for pk in pickups:
			if pk["mat"] in ["core", "void"]:
				_add_light(pk["p"], 150.0, pk["col"], 0.8)
		for e in enemies:
			if e.alive and e.burn_t > 0.0:
				_add_light(e.center(), 190.0, Color(1.0, 0.6, 0.2), 0.7)
	for tp in torch_pos:
		var fl: float = 0.88 + 0.12 * sin(tm * 9.0 + tp.x) + 0.05 * sin(tm * 23.0 + tp.x * 2.0)
		_add_light(tp, 480.0 * fl, pal["lamp"], 1.15)
	for it in decor_items:
		if it["k"] == "mush" or it["k"] == "crystal":
			_add_light(Vector2(it["x"], float(it["y"]) - 20.0), 170.0, Color(0.55, 0.85, 1.0), 0.55)
	while lp.size() < 24:
		lp.append(Vector4(0, 0, 1, 0))
		lc.append(Vector4(0, 0, 0, 0))
	post_mat.set_shader_parameter("ambient", amb)
	post_mat.set_shader_parameter("aspect", get_viewport().get_visible_rect().size.x / get_viewport().get_visible_rect().size.y)
	post_mat.set_shader_parameter("L_pos", PackedVector4Array(lp))
	post_mat.set_shader_parameter("L_col", PackedVector4Array(lc))

func hitstop(sec: float) -> void:
	if state != "play":
		return
	Engine.time_scale = 0.04
	hs_end = maxi(hs_end, Time.get_ticks_msec() + int(sec * 1000.0))

func flash_screen(col: Color, a: float) -> void:
	flash_col = col
	flash_a = maxf(flash_a, a)

func _layer(kind: String, z: int) -> Node2D:
	var l: Node2D = preload("res://scripts/layer.gd").new()
	l.main = self
	l.kind = kind
	l.z_index = z
	l.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	add_child(l)
	return l

# ---------------- セーブ ----------------
func load_game() -> void:
	save = {"mats": {}, "weapons": [], "equipped": 1, "best": 1, "ach": {}, "plant": 0, "next_id": 2, "runs": 0, "gear": [], "equip": {}, "next_gid": 1}
	if FileAccess.file_exists(SAVE_PATH):
		var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
		var data = JSON.parse_string(f.get_as_text())
		if data is Dictionary:
			for k in data:
				save[k] = data[k]
	for m in Defs.MAT_ORDER:
		save["mats"][m] = int(save["mats"].get(m, 0))
	if not save["equip"] is Dictionary:
		save["equip"] = {}
	if not save.get("atlas") is Dictionary:
		save["atlas"] = {"xp": 0, "glut": 0.0}
	save["elixir"] = int(save.get("elixir", 0))
	save["tower_tier"] = int(save.get("tower_tier", 0))
	if not save.get("drive") is Dictionary:
		save["drive"] = {}
	if not save.get("skills") is Array:
		save["skills"] = []
	if not save.get("slots") is Array or save["slots"].size() != 3:
		save["slots"] = ["", "", ""]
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
	return float(w["dmg"]) * float(Defs.WTYPES[w["type"]]["mult"]) * (1.0 + 0.12 * int(w["lvl"])) * (1.0 + float(bs.get("atk", 0.0)))

func weapon_name(w: Dictionary) -> String:
	var lv := "" if int(w["lvl"]) == 0 else " +%d" % int(w["lvl"])
	var mk := ""
	if int(w.get("mk", 1)) >= 2:
		mk = " Mk-%d・%s" % [int(w["mk"]), "火傷" if w.get("elem", "") == "burn" else "毒"]
	return "%s%s%s" % [w["name"], mk, lv]

## 亜種(Mk-2/3)の状態異常。火傷=継続ダメージ、毒=重ね掛けで増える。Mk-3 は威力 1.8倍で、倒れた敵から周囲へ感染する
func _apply_variant(e: Enemy, w: Dictionary) -> void:
	var mk: int = int(w.get("mk", 1))
	if mk < 2:
		return
	var k: float = 1.8 if mk >= 3 else 1.0
	if w.get("elem", "") == "burn":
		e.ignite(eff_dmg(w) * 0.4 * k)
	elif w.get("elem", "") == "poison":
		e.poison(eff_dmg(w) * 0.16 * k)

func _spread_variant(e: Enemy) -> void:
	var w := cur_weapon()
	if int(w.get("mk", 1)) < 3 or (e.burn_t <= 0.0 and e.poison_t <= 0.0):
		return
	for o in enemies:
		if o.alive and o != e and o.center().distance_to(e.center()) < 240.0:
			_apply_variant(o, w)
			vfx.bolt(e.center(), o.center(), Color(1.0, 0.6, 0.3, 0.8) if w.get("elem", "") == "burn" else Color(0.5, 1.0, 0.4, 0.8), 0.25, 3.0)

func weapon_text(w: Dictionary) -> String:
	var wt: Dictionary = Defs.WTYPES[w["type"]]
	return "[b]%s[/b]  %s %s  攻撃力 %d  速度 x%.2f  会心 %d%%" % [weapon_name(w), Defs.TIER_NAME[int(w["tier"]) - 1], wt["name"], int(eff_dmg(w)), float(w["spd"]) * (1.0 + float(bs.get("aspd", 0.0))), int((float(w["crit"]) + float(bs.get("crit", 0.0))) * 100)]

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
	return (1.0 + 0.45 * (floor_no - 1)) * hp_diff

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
	l.add_theme_font_size_override("font_size", 36 if big else 22)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0.1, 0.0, 0.0) if not big else Color("5a1a00"))
	l.add_theme_constant_override("outline_size", 8)
	l.scale = Vector2(1.7, 1.7) if big else Vector2(1.3, 1.3)
	add_child(l)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "scale", Vector2.ONE, 0.12)
	tw.tween_property(l, "position:y", l.position.y - (70 if big else 46), 0.7).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.3).set_delay(0.45)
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
			# 奥の壁(暗いレンガ) + 柱の影
			c.draw_texture_rect(Tiles.bricks(floor_no, true), Rect2(-2600, -H - 1100.0, W + 5200, H + 2000.0), true)
			if room.get("castle", false):
				_draw_castle_back(c)
				return
			var rng := RandomNumberGenerator.new()
			rng.seed = 1234 + floor_no
			for i in range(36):
				var x: float = -1200.0 + i * 230.0 + rng.randf_range(-40, 40)
				var h: float = rng.randf_range(320, 820) + maxf(0.0, H - 720.0) * rng.randf_range(0.5, 1.0)
				var w: float = rng.randf_range(70, 150)
				c.draw_rect(Rect2(x, 300.0 - h, w, h + 600.0), Color(0.0, 0.0, 0.02, 0.38))
				c.draw_rect(Rect2(x - 12, 300.0 - h - 18, w + 24, 18), Color(0.0, 0.0, 0.02, 0.5))
				c.draw_rect(Rect2(x + w - 6.0, 300.0 - h, 6.0, h + 600.0), Color(0.0, 0.0, 0.0, 0.25))
		"ground":
			var blk := Tiles.bricks(floor_no, false)
			var sheet := Tiles.sheet()
			var pal := Tiles.palette(floor_no)
			var dark := Color(0.0, 0.0, 0.03, 1.0)
			# 地面本体(レンガ) + 下へ向けて暗く
			c.draw_texture_rect(blk, Rect2(-700, 0, W + 1400, 800), true)
			c.draw_rect(Rect2(-700, 30, W + 1400, 800), Color(0, 0, 0.03, 0.4))
			c.draw_rect(Rect2(-700, 0, W + 1400, 8), Color(pal["block"].r * 1.5, pal["block"].g * 1.5, pal["block"].b * 1.5, 1.0))
			var ti := 0
			# 天井・左右の壁(岩の塊)
			c.draw_texture_rect(blk, Rect2(-700, -H - 1400, W + 1400, 1400), true)
			c.draw_rect(Rect2(-700, -H - 1400, W + 1400, 1400), Color(0, 0, 0.03, 0.55))
			for x in range(-720, int(W) + 740, 48):
				if room.get("castle", false):
					break
				c.draw_texture_rect_region(sheet, Rect2(x, -H, 48, 48), Tiles.ceil_rect((ti * 7) % 12), Color(pal["block"].r * 0.7, pal["block"].g * 0.7, pal["block"].b * 0.7))
				ti += 1
			c.draw_texture_rect(blk, Rect2(-700, -H - 1400, 700, H + 2200), true)
			c.draw_rect(Rect2(-700, -H - 1400, 700, H + 2200), Color(0, 0, 0.03, 0.6))
			c.draw_texture_rect(blk, Rect2(W, -H - 1400, 700, H + 2200), true)
			c.draw_rect(Rect2(W, -H - 1400, 700, H + 2200), Color(0, 0, 0.03, 0.6))
			c.draw_rect(Rect2(-18, -H - 1400, 18, H + 1400), Color(pal["block"].r * 1.2, pal["block"].g * 1.2, pal["block"].b * 1.2, 1.0))
			c.draw_rect(Rect2(W, -H - 1400, 18, H + 1400), Color(pal["block"].r * 1.2, pal["block"].g * 1.2, pal["block"].b * 1.2, 1.0))
			# 足場(レンガの板)
			for pf in platforms:
				if pf.get("solid", false):
					continue
				var px: float = pf["x"]
				var py: float = pf["y"]
				var pw: float = pf["w"]
				c.draw_texture_rect(blk, Rect2(px, py, pw, 30.0), true)
				c.draw_rect(Rect2(px, py, pw, 6.0), Color(pal["block"].r * 1.6, pal["block"].g * 1.6, pal["block"].b * 1.6, 1.0))
				c.draw_rect(Rect2(px, py + 22.0, pw, 8.0), Color(0, 0, 0.03, 0.45))
				c.draw_rect(Rect2(px - 3.0, py, 3.0, 30.0), dark)
				c.draw_rect(Rect2(px + pw, py, 3.0, 30.0), dark)
			# ボス闘技場: 床の魔法陣と左右の柱
			if bool(room.get("boss_arena", false)):
				var cxm: float = W / 2.0
				var pulse2: float = 0.6 + 0.4 * sin(Time.get_ticks_msec() / 500.0)
				c.draw_set_transform(Vector2(cxm, 2.0), 0.0, Vector2(1.0, 0.16))
				for rr in [760.0, 560.0, 330.0]:
					c.draw_arc(Vector2.ZERO, rr, 0.0, TAU, 64, Color(1.0, 0.25, 0.3, 0.35 + 0.25 * pulse2), 9.0)
				for k2 in range(12):
					var an: float = TAU * k2 / 12.0
					c.draw_line(Vector2.from_angle(an) * 330.0, Vector2.from_angle(an + 2.0) * 760.0, Color(1.0, 0.3, 0.3, 0.22), 6.0)
				c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			# 飾り(苔・滴り・鎖・光るキノコ・つらら)
			var addon := Tiles.addon()
			for it in decor_items:
				var ix: float = it["x"]
				var iy: float = it["y"]
				match it["k"]:
					"moss", "drip":
						var off := 0.0
						var wtot: float = it["w"]
						while off < wtot - 4.0:
							var dw: float = minf(128.0, wtot - off)
							var sr: Rect2 = Tiles.moss_rect() if it["k"] == "moss" else Tiles.drip_rect(int(it["v"]))
							var src := Rect2(sr.position.x, sr.position.y, sr.size.x * dw / 128.0, sr.size.y)
							if it["k"] == "moss":
								c.draw_texture_rect_region(addon, Rect2(ix + off, iy - 24.0, dw, 36.0), src, pal["moss"])
							else:
								c.draw_texture_rect_region(addon, Rect2(ix + off, iy + 26.0, dw, 58.0), src, pal["drip"])
							off += 128.0
					"banner":
						var bc: Color = it["col"]
						var bl: float = it["len"]
						c.draw_rect(Rect2(ix - 22.0, iy, 44.0, 6.0), Color(0.55, 0.45, 0.25))
						c.draw_colored_polygon(PackedVector2Array([Vector2(ix - 19.0, iy + 6.0), Vector2(ix + 19.0, iy + 6.0), Vector2(ix + 19.0, iy + bl), Vector2(ix, iy + bl - 18.0), Vector2(ix - 19.0, iy + bl)]), bc)
						c.draw_rect(Rect2(ix - 19.0, iy + 6.0, 4.0, bl - 10.0), bc * 0.7)
						c.draw_rect(Rect2(ix - 6.0, iy + 22.0, 12.0, 12.0), Color(0.9, 0.75, 0.35, 0.8))
					"chain":
						for j in range(int(it["n"])):
							c.draw_texture_rect_region(sheet, Rect2(ix - 16.0, iy + 26.0 + j * 30.0, 32.0, 32.0), Tiles.chain_rect(), Color(0.65, 0.65, 0.72))
					"mush":
						c.draw_texture_rect_region(sheet, Rect2(ix - 24.0, iy - 46.0, 48.0, 48.0), Tiles.mush_rect(int(it["i"])), Color(1.5, 1.6, 1.7))
					"crystal":
						c.draw_texture_rect_region(sheet, Rect2(ix - 24.0, iy - 44.0, 48.0, 48.0), Tiles.crystal_rect(int(it["i"])), Color(1.3, 1.4, 1.6))
					"stalac":
						c.draw_texture_rect_region(sheet, Rect2(ix, iy, 48.0, 48.0), Tiles.stalac_rect(int(it["i"])), Color(0.6, 0.6, 0.68))
		"fx":
			_draw_fx(c)
		"deco":
			_draw_deco(c)

## 城の奥壁: 柱(付け柱)・アーチ窓・彫り込みパネル。壁は暗く、柱で区切って構造に見せる
func _draw_castle_back(c: CanvasItem) -> void:
	var pal := Tiles.palette(floor_no)
	var blk: Color = pal["block"]
	var bay := 288.0
	c.draw_rect(Rect2(-2600, -H - 200.0, W + 5200, H + 400.0), Color(0.55, 0.6, 0.75, 0.13))
	var top := -H
	var n := int(W / bay) + 2
	for i in range(n):
		var x0: float = i * bay
		var inner := Rect2(x0 + 36.0, top + 60.0, bay - 72.0, H - 60.0)
		if i % 3 == 1:
			# アーチ窓(緑がかった暗い景色が見える)
			var wr := Rect2(x0 + 74.0, top + 130.0, bay - 148.0, 170.0)
			c.draw_rect(wr, Color(0.03, 0.09, 0.07))
			c.draw_circle(Vector2(wr.position.x + wr.size.x / 2.0, wr.position.y), wr.size.x / 2.0, Color(0.03, 0.09, 0.07))
			c.draw_rect(Rect2(wr.position.x, wr.position.y + 90.0, wr.size.x, 80.0), Color(0.05, 0.16, 0.1, 0.9))
			c.draw_arc(Vector2(wr.position.x + wr.size.x / 2.0, wr.position.y), wr.size.x / 2.0, PI, TAU, 24, Color(blk.r * 1.3, blk.g * 1.3, blk.b * 1.3, 0.9), 6.0)
			c.draw_rect(Rect2(wr.position.x - 6.0, wr.position.y, 6.0, wr.size.y), Color(blk.r * 1.3, blk.g * 1.3, blk.b * 1.3, 0.9))
			c.draw_rect(Rect2(wr.end.x, wr.position.y, 6.0, wr.size.y), Color(blk.r * 1.3, blk.g * 1.3, blk.b * 1.3, 0.9))
			c.draw_rect(Rect2(wr.position.x - 12.0, wr.end.y, wr.size.x + 24.0, 10.0), Color(blk.r * 1.4, blk.g * 1.4, blk.b * 1.4, 0.95))
		else:
			# 彫り込みの入れ子パネル
			for k in range(3):
				var inset: float = 40.0 + k * 22.0
				c.draw_rect(Rect2(inner.position.x + inset - 40.0 + 18.0, top + 120.0 + k * 22.0, inner.size.x - (inset - 40.0 + 18.0) * 2.0, 220.0 - k * 44.0), Color(0, 0, 0.03, 0.26 - k * 0.04), false, 4.0)
			c.draw_rect(Rect2(inner.position.x + 18.0, top + 118.0, inner.size.x - 36.0, 4.0), Color(1, 1, 1, 0.05))
		# 付け柱
		var pw := 52.0
		c.draw_rect(Rect2(x0 - pw / 2.0, top, pw, H), Color(0.0, 0.0, 0.03, 0.42))
		c.draw_rect(Rect2(x0 - pw / 2.0, top, 6.0, H), Color(blk.r * 1.1, blk.g * 1.1, blk.b * 1.1, 0.55))
		c.draw_rect(Rect2(x0 - pw / 2.0 - 8.0, top + 40.0, pw + 16.0, 18.0), Color(blk.r * 1.3, blk.g * 1.3, blk.b * 1.3, 0.8))
		c.draw_rect(Rect2(x0 - pw / 2.0 - 8.0, -26.0, pw + 16.0, 26.0), Color(blk.r * 1.1, blk.g * 1.1, blk.b * 1.1, 0.8))
	# 床に近いほど暗く(奥行き)

func door_col(d: Dictionary) -> Color:
	var tn: Dictionary = nodes[int(d["to"])]
	if tn["boss"]:
		return Color("c01840")
	return Color("b8b0c8")   # 難易度は伏せる

func door_to_boss(d: Dictionary) -> bool:
	return bool(nodes[int(d["to"])]["boss"])

## ボスへ続くゲートの禍々しいパーティクル
func _boss_gate_fx(dt: float) -> void:
	if state != "play" or not doors_open:
		return
	for d in doors:
		if not door_to_boss(d):
			continue
		var p := Vector2(d["x"], float(d["y"]) - 70.0)
		if randf() < dt * 40.0:
			vfx.embers(p + Vector2(randf_range(-90, 90), randf_range(-40, 60)), Vfx.hdr(Color("ff1a3a"), 1.8), 1, 40.0, 1.3, 9.0, -170.0)
		if randf() < dt * 22.0:
			vfx.embers(p + Vector2(randf_range(-100, 100), randf_range(20, 80)), Vfx.hdr(Color("8a20ff"), 1.8), 1, 30.0, 1.6, 12.0, -120.0)
		if randf() < dt * 3.0:
			vfx.sparks(p + Vector2(randf_range(-60, 60), 30), Vfx.hdr(Color("ff2040"), 2.0), 5, 220.0, 0.5, 2.0, -PI / 2.0, 1.2)
		if randf() < dt * 1.1:
			vfx.ring(p + Vector2(0, 30), 10.0, 130.0, Vfx.hdr(Color("a01030"), 1.8), 0.9, 3.0, 0.4)

func _draw_deco(c: CanvasItem) -> void:
	var font := ThemeDB.fallback_font
	var tm: float = Time.get_ticks_msec() / 1000.0
	if state != "play":
		return
	# 罠
	for h in hazards:
		match h["k"]:
			"spike":
				var n := int(float(h["w"]) / 24.0)
				for i in range(n):
					var bx: float = float(h["x"]) + i * 24.0
					var by: float = float(h["y"])
					c.draw_colored_polygon(PackedVector2Array([Vector2(bx, by), Vector2(bx + 24.0, by), Vector2(bx + 12.0, by - 30.0)]), Color(0.72, 0.74, 0.8))
					c.draw_colored_polygon(PackedVector2Array([Vector2(bx + 8.0, by - 20.0), Vector2(bx + 16.0, by - 20.0), Vector2(bx + 12.0, by - 32.0)]), Color(2.0, 0.35, 0.3))
				c.draw_rect(Rect2(float(h["x"]), float(h["y"]) - 3.0, n * 24.0, 5.0), Color(0.35, 0.36, 0.42))
			"saw":
				var r: float = h["r"]
				var cc := Vector2(h["x"], float(h["y"]) - r * 0.9)
				c.draw_line(Vector2(h["x0"], float(h["y"]) - 2.0), Vector2(h["x1"], float(h["y"]) - 2.0), Color(0.25, 0.22, 0.2), 6.0)
				var pts := PackedVector2Array()
				var teeth := 12
				for i in range(teeth * 2):
					var a: float = TAU * i / (teeth * 2) + float(h.get("rot", 0.0))
					var rr: float = r * (1.0 if i % 2 == 0 else 0.72)
					pts.append(cc + Vector2.from_angle(a) * rr)
				c.draw_colored_polygon(pts, Color(0.8, 0.82, 0.88))
				c.draw_circle(cc, r * 0.45, Color(0.35, 0.36, 0.42))
				c.draw_circle(cc, r * 0.18, Color(2.0, 0.5, 0.3))
				c.draw_arc(cc, r * 1.02, 0.0, TAU, 28, Color(1.8, 0.5, 0.3, 0.6), 2.0)
			"jet":
				var per: float = h["period"]
				var ph: float = fposmod(float(h["t"]), per)
				var x: float = h["x"]
				var y: float = h["y"]
				c.draw_rect(Rect2(x - 22.0, y - 10.0, 44.0, 12.0), Color(0.3, 0.3, 0.36))
				c.draw_rect(Rect2(x - 12.0, y - 14.0, 24.0, 6.0), Color(0.15, 0.15, 0.18))
				if ph > per - 1.2 and ph <= per - 0.5:
					var k: float = (ph - (per - 1.2)) / 0.7
					var bl: float = 0.5 + 0.5 * sin(tm * 30.0)
					c.draw_colored_polygon(PackedVector2Array([Vector2(x - 30.0, y), Vector2(x + 30.0, y), Vector2(x + 30.0, y - 260.0), Vector2(x - 30.0, y - 260.0)]), Color(1, 0.2, 0.1, 0.08 + 0.12 * k))
					c.draw_string_outline(font, Vector2(x - 8.0, y - 150.0), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 44, 8, Color(0.2, 0, 0))
					c.draw_string(font, Vector2(x - 8.0, y - 150.0), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 44, Color(1.0, 0.3 + 0.4 * bl, 0.1))
				elif ph > per - 0.5:
					var fl: float = 0.8 + 0.2 * sin(tm * 40.0)
					c.draw_colored_polygon(PackedVector2Array([Vector2(x - 34.0, y), Vector2(x + 34.0, y), Vector2(x + 18.0 * fl, y - 270.0), Vector2(x - 18.0 * fl, y - 270.0)]), Color(2.2, 0.9, 0.2, 0.75))
					c.draw_colored_polygon(PackedVector2Array([Vector2(x - 16.0, y), Vector2(x + 16.0, y), Vector2(x + 6.0, y - 220.0 * fl), Vector2(x - 6.0, y - 220.0 * fl)]), Color(3.0, 2.4, 1.2, 0.9))
	# 宝箱
	for ch in chests:
		var x2: float = ch["x"]
		var y2: float = ch["y"]
		var opened: bool = ch["open"]
		c.draw_rect(Rect2(x2 - 24.0, y2 - 26.0, 48.0, 26.0), Color(0.42, 0.26, 0.12) if not opened else Color(0.25, 0.17, 0.1))
		c.draw_rect(Rect2(x2 - 24.0, y2 - 36.0, 48.0, 12.0) if not opened else Rect2(x2 - 24.0, y2 - 50.0, 48.0, 8.0), Color(0.55, 0.35, 0.16))
		c.draw_rect(Rect2(x2 - 26.0, y2 - 26.0, 52.0, 4.0), Color(1.8, 1.4, 0.4))
		c.draw_rect(Rect2(x2 - 5.0, y2 - 24.0, 10.0, 12.0), Color(1.8, 1.4, 0.4))
		if not opened:
			c.draw_circle(Vector2(x2 + 14.0 * sin(tm * 3.0), y2 - 40.0 - 6.0 * sin(tm * 4.0)), 3.0, Color(3, 2.6, 1.2, 0.9))
	# 崩れた退路
	if seal_pos.x > -9000.0:
		for i in range(7):
			var rx: float = seal_pos.x - 60.0 + i * 20.0
			var rh: float = 30.0 + (i * 37 % 41)
			c.draw_colored_polygon(PackedVector2Array([Vector2(rx, seal_pos.y), Vector2(rx + 26.0, seal_pos.y), Vector2(rx + 10.0, seal_pos.y - rh)]), Color(0.2, 0.2, 0.24))
		c.draw_string_outline(font, Vector2(seal_pos.x - 30.0, seal_pos.y - 100.0), "封鎖", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, 6, Color.BLACK)
		c.draw_string(font, Vector2(seal_pos.x - 30.0, seal_pos.y - 100.0), "封鎖", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(0.7, 0.4, 0.4))
	# 退路の扉
	if not back_door.is_empty():
		_draw_door(c, font, tm, Vector2(back_door["x"], back_door["y"]), Color("7fa0c8"), true, "戻る", back_door.get("near", false), 0)
	# 先へ進む扉
	for d in doors:
		var dc := door_col(d)
		var tn: Dictionary = nodes[int(d["to"])]
		var lab: String = "主" if tn["boss"] else ""
		_draw_door(c, font, tm, Vector2(d["x"], d["y"]), dc, doors_open, lab, d.get("near", false), 8 if tn["boss"] else int(d["to"]) % 4 + 1)

func _draw_door(c: CanvasItem, font: Font, tm: float, p: Vector2, col: Color, open: bool, label: String, near: bool, kind: int = 1) -> void:
	var tex := Tiles.entrance(kind, floor_no)
	var sc := 1.6
	var dw: float = tex.get_width() * sc
	var dh: float = tex.get_height() * sc
	var dst := Rect2(p.x - dw / 2.0, p.y - dh + 8.0, dw, dh)
	var mid := Vector2(p.x, p.y - dh * 0.3)
	if open:
		var pulse: float = 0.85 + 0.15 * sin(tm * 3.0 + p.x)
		c.draw_circle(mid, 60.0 * pulse, Color(col.r * 0.6, col.g * 0.6, col.b * 0.6, 0.35))
		c.draw_texture_rect(tex, dst, false, Color(1, 1, 1))
		c.draw_rect(Rect2(p.x - 26.0, p.y - 56.0, 52.0, 6.0), Color(col.r, col.g, col.b, 0.8 * pulse))
	else:
		c.draw_texture_rect(tex, dst, false, Color(0.45, 0.45, 0.5))
		c.draw_line(Vector2(p.x - 34.0, mid.y - 24.0), Vector2(p.x + 34.0, mid.y + 24.0), Color(0.55, 0.55, 0.6, 0.9), 4.0)
		c.draw_line(Vector2(p.x + 34.0, mid.y - 24.0), Vector2(p.x - 34.0, mid.y + 24.0), Color(0.55, 0.55, 0.6, 0.9), 4.0)
	var a := 1.0 if open else 0.45
	c.draw_string_outline(font, Vector2(p.x - 14.0, p.y - dh - 6.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 28, 8, Color.BLACK)
	c.draw_string(font, Vector2(p.x - 14.0, p.y - dh - 6.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 28, Color(col.r * a * 1.2, col.g * a * 1.2, col.b * a * 1.2))
	if near and open:
		c.draw_string_outline(font, Vector2(p.x - 36.0, p.y - dh - 40.0), "[E] 入る", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, 6, Color.BLACK)
		c.draw_string(font, Vector2(p.x - 36.0, p.y - dh - 40.0), "[E] 入る", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color.WHITE)

func _draw_fx(c: CanvasItem) -> void:
	_draw_space_cuts(c)
	# 危険範囲(地面) ― 外周が点滅し、内側が満ちていく
	var blink: float = 0.6 + 0.4 * sin(Time.get_ticks_msec() / 60.0)
	for t in teles:
		var k: float = clampf(1.0 - t["t"] / t["max"], 0.0, 1.0)
		c.draw_set_transform(Vector2(t["x"], float(t.get("y", 0.0)) - 4.0), 0.0, Vector2(1.0, 0.22))
		c.draw_circle(Vector2.ZERO, t["r"], Color(1, 0.1, 0.1, 0.18))
		c.draw_circle(Vector2.ZERO, t["r"] * k, Color(1, 0.2, 0.1, 0.45))
		c.draw_arc(Vector2.ZERO, t["r"], 0, TAU, 40, Color(1, 0.35, 0.2, 0.5 + 0.5 * blink), 7.0)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# 近接攻撃の予兆: 当たる範囲を赤で示し、発生に向けて満ちる + 頭上に「!」
	var font := ThemeDB.fallback_font
	for e in enemies:
		var tr: Dictionary = e.tele_rect()
		var ck: float = e.charge_k()
		if tr.is_empty() and ck < 0.0:
			continue
		if not tr.is_empty():
			var k2: float = tr["k"]
			var fc: float = float(tr["face"])
			var x0: float = e.position.x - fc * 10.0
			var x1: float = e.position.x + fc * float(tr["reach"])
			var y0: float = e.position.y - e.hh * 2.0
			var y1: float = e.position.y
			var xm: float = lerpf(x0, x1, k2)
			c.draw_colored_polygon(PackedVector2Array([Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]), Color(1, 0.15, 0.1, 0.12))
			c.draw_colored_polygon(PackedVector2Array([Vector2(x0, y0), Vector2(xm, y0), Vector2(xm, y1), Vector2(x0, y1)]), Color(1, 0.2, 0.1, 0.1 + 0.3 * k2))
			c.draw_polyline(PackedVector2Array([Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1), Vector2(x0, y0)]), Color(1, 0.4, 0.3, 0.5 + 0.5 * blink), 3.0)
		var hx: float = e.position.x - 8.0
		var hy: float = e.position.y - e.hh * 2.0 - 36.0
		c.draw_string_outline(font, Vector2(hx, hy), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 52, 10, Color(0.2, 0, 0))
		c.draw_string(font, Vector2(hx, hy), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 52, Color(1.0, 0.25 + 0.5 * blink, 0.1))

# ---------------- 戦闘ロジック ----------------
func add_tele(x: float, r: float, t: float, y: float = 0.0) -> void:
	teles.append({"x": x, "r": r, "t": t, "max": maxf(t, 0.05), "y": y})

func add_wave(x: float, r: float, y: float = 0.0) -> void:
	vfx.ring(Vector2(x, y - 6.0), 10.0, r, Vfx.hdr(Color(1.0, 0.75, 0.4), 2.2), 0.4, 9.0, 0.28)
	vfx.ring(Vector2(x, y - 6.0), 6.0, r * 0.7, Vfx.hdr(Color.WHITE, 2.6), 0.3, 5.0, 0.28)
	vfx.dust(Vector2(x, y), 8, Color(0.8, 0.7, 0.6), 34.0)
	vfx.cracks(Vector2(x, y - 2.0), Vfx.hdr(Color(1.0, 0.6, 0.3), 1.8), r * 0.9)
	vfx.sparks(Vector2(x, y - 6.0), Vfx.hdr(Color(1.0, 0.8, 0.5), 2.0), 12, 520.0, 0.5, 2.5, -PI / 2.0, 2.2)

func puff(pos: Vector2) -> void:
	vfx.dust(pos, 4)
	vfx.ring(pos + Vector2(0, -4), 6.0, 52.0, Vfx.hdr(Color.WHITE, 1.6), 0.25, 4.0, 0.3)

## 弾を追加する。segs はイージング付きの区間列:
##   {"to": Vector2 か null(=その区間の開始時のプレイヤー位置), "dur": 秒, "trans": Tween.TRANS_*, "ease": Tween.EASE_*, "arc": 山なりの高さ(任意)}
func add_proj(p: Vector2, segs: Array, dmg: float, r: float, col: Color, src: String, delay: float = 0.0, boom: float = 0.0) -> void:
	projs.append({"p": p, "segs": segs, "i": 0, "t": 0.0, "started": false, "p0": p, "p1": p, "delay": delay,
		"dmg": dmg, "r": r, "col": col, "src": src, "boom": boom, "trail": []})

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
		if not player.dead and pos.distance_to(player.center()) < float(q["r"]) + 12.0:
			player.hurt(q["dmg"], q["src"], pos.x - signf(player.position.x - pos.x))
			_explode(q)
			projs.erase(q)
			continue
		if q["t"] >= dur:
			q["i"] += 1
			q["started"] = false
			if q["i"] >= q["segs"].size():
				if not q.get("quiet", false):
					_explode(q)
				projs.erase(q)

func _explode(q: Dictionary) -> void:
	var rad: float = float(q["boom"])
	if rad > 0.0:
		add_wave(q["p"].x, rad)
		if not player.dead and absf(player.position.x - q["p"].x) <= rad and absf(player.position.y - 0.0) < 90.0:
			player.hurt(float(q["dmg"]), String(q["src"]), q["p"].x)
	else:
		vfx.orb(q["p"], 80.0, Vfx.hdr(q["col"], 2.0), 0.25)
		vfx.ring(q["p"], 6.0, 46.0, Vfx.hdr(q["col"], 2.2), 0.28, 5.0)
		vfx.sparks(q["p"], Vfx.hdr(q["col"], 2.0), 8, 380.0, 0.35, 2.0)

func crit_chance(w: Dictionary) -> float:
	return float(w["crit"]) + float(bs["crit"])

func player_attack(p: Player, aim: float, w: Dictionary, mode: String = "normal") -> void:
	var wt: Dictionary = Defs.WTYPES[w["type"]]
	var dir := Vector2.from_angle(aim)
	var c := p.center()
	var base := eff_dmg(w)
	var kb: float = wt["kb"]
	var rm: float = 1.0 + float(bs["reach"])
	var mult := 1.0
	if p.riposte_t > 0.0:
		mult = 1.8   # パリィ後の反撃
		p.riposte_t = 0.0
	match mode:
		"air":
			mult *= 1.15
		"dash":
			mult *= 1.5
		"plunge":
			mult *= 2.1
			kb = 620.0
	var hit_any := false
	for e in enemies.duplicate():
		if not e.alive:
			continue
		var rel: Vector2 = e.center() - c
		var hit := false
		if mode == "dash":
			var along: float = rel.dot(dir)
			hit = along > -40.0 and along <= 330.0 * rm + e.r and absf(rel.cross(dir)) <= 70.0 + e.hh * 0.8
		elif mode == "plunge":
			hit = absf(e.position.x - p.position.x) <= 175.0 * rm + e.r and absf(e.position.y - p.position.y) < 110.0
		else:
			match w["type"]:
				"scythe":
					hit = rel.length() <= float(wt["rng"]) * rm + e.r + 10.0 and absf(angle_difference(aim, rel.angle())) <= float(wt["arc"]) / 2.0 + 0.15
				"spear":
					var along2: float = rel.dot(dir)
					var perp: float = absf(rel.cross(dir))
					hit = along2 > -10.0 and along2 <= float(wt["rng"]) * rm + e.r and perp <= float(wt["width"]) + e.hh * 0.8
				"hammer":
					var hc := Vector2(p.position.x + p.face * float(wt["rng"]) * 0.8, -20.0 + p.position.y)
					hit = (absf(e.position.x - hc.x) <= float(wt["rad"]) * rm + e.r and absf(e.position.y - p.position.y) < 90.0) or (e.center() - hc).length() <= float(wt["rad"]) * rm + e.r
		if hit:
			hit_any = true
			hit_enemy(e, base * mult * randf_range(0.9, 1.1), w, p, kb, aim)
	_slash_vfx(p, aim, w, mode, c, hit_any)
	if hit_any:
		shake = maxf(shake, 4.0 if w["type"] != "hammer" else 9.0)
		if mode == "plunge":
			shake = maxf(shake, 12.0)

## 敵1体へ命中させる。会心・吸収・燃焼・セット効果もここ
func hit_enemy(e: Enemy, dmg_in: float, w: Dictionary, p: Player, kb: float, aim: float) -> void:
	var crit := randf() < crit_chance(w)
	var dmg := dmg_in * ((2.0 + float(bs["crit_dmg"])) if crit else 1.0)
	e.take_hit(dmg, p.position, kb, crit)
	vfx.hit_fx(e.center(), build_col, build_col2, aim, crit, e.key == "boss" or e.key == "giant")
	hitstop(0.09 if crit else 0.067)   # 4f 止める
	ca_kick = maxf(ca_kick, 0.012 if crit else 0.006)
	if crit:
		shake = maxf(shake, 6.0)
	if float(bs["lifesteal"]) > 0.0:
		p.hp = minf(p.max_hp, p.hp + dmg * float(bs["lifesteal"]))
	if has_set("nectar", 4):
		e.ignite(eff_dmg(w) * 0.35)
	_apply_variant(e, w)
	if crit and has_set("bone", 4):
		_bone_blades(e, eff_dmg(w) * 0.6)

func has_set(id: String, n: int) -> bool:
	return int(set_cnt.get(id, 0)) >= n

func _bone_blades(src: Enemy, dmg: float) -> void:
	var cand: Array = []
	for o in enemies:
		if o.alive and o != src and o.center().distance_to(src.center()) < 420.0:
			cand.append(o)
	cand.sort_custom(func(a, b): return a.center().distance_to(src.center()) < b.center().distance_to(src.center()))
	for i in range(mini(3, cand.size())):
		var o: Enemy = cand[i]
		vfx.beam(src.center(), o.center(), build_col, build_col2, 0.22, 16.0)
		o.take_hit(dmg * randf_range(0.9, 1.1), src.position, 0.0, false)
		vfx.hit_fx(o.center(), build_col, build_col2, (o.center() - src.center()).angle(), false)

func _slash_vfx(p: Player, aim: float, w: Dictionary, mode: String, c: Vector2, hit_any: bool) -> void:
	var wt: Dictionary = Defs.WTYPES[w["type"]]
	var col := build_col
	var col2 := build_col2
	var tier: int = int(w["tier"])
	var tk: float = 1.0 + 0.25 * (tier - 1)
	var rm: float = 1.0 + float(bs["reach"])
	var dir := Vector2.from_angle(aim)
	if mode == "plunge":
		var gp := Vector2(p.position.x, p.position.y - 4.0)
		vfx.ring(gp, 10.0, 190.0 * rm, Vfx.hdr(col, 2.4), 0.5, 12.0, 0.28)
		vfx.ring(gp, 6.0, 130.0 * rm, Vfx.hdr(col2, 2.8), 0.35, 6.0, 0.28)
		vfx.orb(gp + Vector2(0, -20), 220.0, Vfx.hdr(col, 2.0), 0.3)
		vfx.cracks(gp, Vfx.hdr(col, 1.9), 190.0)
		vfx.dust(gp, 10, Color(0.8, 0.72, 0.6), 38.0)
		vfx.sparks(gp, Vfx.hdr(col, 2.2), 24, 760.0, 0.7, 2.6, -PI / 2.0, 2.6)
		shake = maxf(shake, 12.0)
		hitstop(0.07)
		return
	if mode == "dash":
		var a0 := c - dir * 60.0
		var a1 := c + dir * 330.0 * rm
		vfx.beam(a0, a1, col, col2, 0.3, 74.0 * tk)
		vfx.beam(a0 + Vector2(0, -22), a1 + Vector2(0, -22), col, col2, 0.22, 30.0)
		vfx.beam(a0 + Vector2(0, 22), a1 + Vector2(0, 22), col, col2, 0.22, 30.0)
		vfx.star(a1, 120.0, Vfx.hdr(col2, 2.6), 0.3, 6, aim)
		vfx.sparks(a1, Vfx.hdr(col, 2.2), 14, 700.0, 0.45, 2.6, aim, 1.4)
		vfx.ring(a1, 6.0, 80.0, Vfx.hdr(col2, 2.4), 0.3, 6.0)
		shake = maxf(shake, 6.0)
		return
	match w["type"]:
		"scythe":
			var arc: float = float(wt["arc"]) * (1.25 if mode == "air" else 1.0)
			var rad: float = float(wt["rng"]) * rm * (1.05 if mode == "air" else 1.0)
			vfx.crescent(c, aim, rad, arc, col, col2, 0.32, 58.0 * tk)
			vfx.sparks(c + dir * rad, Vfx.hdr(col, 2.0), 7, 420.0, 0.35, 2.2, aim, 1.8)
			if mode == "air":
				vfx.crescent(c + Vector2(0, 8), aim, rad * 0.8, arc, col, col2, 0.26, 36.0)
		"spear":
			var rng: float = float(wt["rng"]) * rm
			vfx.beam(c + dir * 20.0, c + dir * rng, col, col2, 0.28, 44.0 * tk)
			var nrm := dir.orthogonal()
			vfx.beam(c + dir * 30.0 + nrm * 20.0, c + dir * rng * 0.85 + nrm * 14.0, col, col2, 0.2, 16.0)
			vfx.beam(c + dir * 30.0 - nrm * 20.0, c + dir * rng * 0.85 - nrm * 14.0, col, col2, 0.2, 16.0)
			vfx.star(c + dir * rng, 90.0 * tk, Vfx.hdr(col2, 2.6), 0.22, 4, aim)
			vfx.ring(c + dir * rng, 4.0, 46.0, Vfx.hdr(col, 2.2), 0.25, 5.0)
		"hammer":
			var hc := Vector2(p.position.x + p.face * float(wt["rng"]) * 0.8, p.position.y - 6.0)
			var rr: float = float(wt["rad"]) * rm
			vfx.ring(hc, 10.0, rr * 1.15, Vfx.hdr(col, 2.4), 0.45, 12.0 * tk, 0.28)
			vfx.ring(hc, 6.0, rr * 0.8, Vfx.hdr(col2, 2.8), 0.32, 6.0, 0.28)
			vfx.orb(hc + Vector2(0, -20), rr * 1.4, Vfx.hdr(col, 2.0), 0.28)
			vfx.cracks(hc, Vfx.hdr(col, 1.9), rr * 1.1)
			vfx.dust(hc, 8, Color(0.8, 0.72, 0.6), 36.0)
			vfx.sparks(hc, Vfx.hdr(col, 2.2), 18, 640.0, 0.6, 2.6, -PI / 2.0, 2.4)
			shake = maxf(shake, 9.0)
			hitstop(0.06)

func spawn_enemy(key: String, pos: Vector2, mult: float, aggro_now: bool = false) -> Enemy:
	var e := Enemy.new()
	add_child(e)
	e.setup(self, key, mult)
	if key != "boss" and not bool(room.get("boss_arena", false)):
		e.roll_rarity(floor_no)
	if tower:
		var tm: float = 1.0 + 0.3 * int(save.get("tower_tier", 0))
		e.max_hp *= tm
		e.hp = e.max_hp
		e.dmg *= 1.0 + 0.15 * int(save.get("tower_tier", 0))
		if key == "boss" and int(save.get("tower_tier", 0)) >= 1:
			e.rarity = "alternate"   # オルタネイト: ボスのみの強化個体
			e.max_hp *= 1.5
			e.hp = e.max_hp
			e.dmg *= 1.25
			e.queue_redraw()
	e.position = pos
	e.aggro = aggro_now
	enemies.append(e)
	return e

## 敵の出現位置。足場に乗せる確率 plat_p
func spawn_pos(min_dist: float, plat_p: float) -> Vector2:
	if randf() < plat_p and not platforms.is_empty():
		for i in range(12):
			var pf: Dictionary = platforms[randi() % platforms.size()]
			var x: float = float(pf["x"]) + randf_range(40.0, maxf(41.0, float(pf["w"]) - 40.0))
			if absf(x - player.position.x) >= min_dist and not box_solid(x, float(pf["y"]), 22.0, 90.0):
				return Vector2(x, float(pf["y"]))
	return Vector2(rand_x(min_dist), 0.0)

func rand_x(min_dist: float) -> float:
	for i in range(30):
		var x := randf_range(420.0, W - 260.0)
		if absf(x - player.position.x) >= min_dist and not box_solid(x, 0.0, 22.0, 90.0):
			return x
	return W - 300.0

func enemy_killed(e: Enemy) -> void:
	enemies.erase(e)
	kills += 1
	_spread_variant(e)
	_gain_drive(e)
	var d: Dictionary = e.d
	var mult := (1.0 + 0.3 * (floor_no - 1)) * (1.0 + float(bs["drop"])) * diff_drop * (1.5 if e.rarity == "champion" else (2.2 if e.rarity == "bright" else (2.6 if e.rarity == "epic" else 1.0)))
	for m in d["drops"]:
		var range_: Array = d["drops"][m]
		var n := int(round(randi_range(int(range_[0]), int(range_[1])) * mult))
		if n > 0:
			_spawn_pickup(e.center(), m, n)
	# レアドロップ(錬成でも作れるが、ドロップでも落ちる)
	for rd in Defs.RARE_DROPS.get(e.key, []):
		var pr: float = float(rd["p"]) * (1.0 + 0.25 * (floor_no - 1)) * (1.0 + float(bs["drop"]))
		if randf() < pr:
			_spawn_pickup(e.center(), rd["mat"], int(rd["n"]))
	if randf() < 0.07:
		_spawn_pickup(e.center(), "heal", 1)
	var big: float = 2.0 if e.key == "boss" else (1.4 if e.key == "giant" else 0.9)
	vfx.death_fx(e.center(), build_col, build_col2, big)
	if player != null and not player.dead:
		if float(bs["heal_kill"]) > 0.0:
			player.hp = minf(player.max_hp, player.hp + player.max_hp * float(bs["heal_kill"]))
		if has_set("soul", 4) and chain_depth < 3:
			_soul_burst(e)
	if e.key == "boss":
		boss_ref = null
		projs.clear()
		hitstop(0.3)
		flash_screen(Color(1, 1, 1), 0.35)
		ca_kick = 0.05
		vfx.ring(e.center(), 20.0, 600.0, Vfx.hdr(Color("ffb060"), 2.5), 0.9, 16.0)
		vfx.orb(e.center(), 500.0, Vfx.hdr(Color("ff8a3a"), 2.2), 0.8)
		for o in enemies.duplicate():
			if o.alive:
				o.take_hit(99999.0, o.position, 0.0, false)
		unlock("clear", "終了集団")
		get_tree().create_timer(2.4).timeout.connect(func(): show_result(true))

func _soul_burst(src: Enemy) -> void:
	chain_depth += 1
	var w := cur_weapon()
	var dmg := eff_dmg(w) * 1.2
	var c := src.center()
	var col := Defs.SETS["soul"]["col"] as Color
	vfx.ring(c, 8.0, 190.0, Vfx.hdr(col, 2.6), 0.4, 8.0)
	vfx.orb(c, 200.0, Vfx.hdr(col, 2.2), 0.3)
	for i in range(5):
		vfx.bolt(c, c + Vector2.from_angle(TAU * i / 5.0 + randf()) * 170.0, Vfx.hdr(col, 2.4), 0.2, 4.0)
	for o in enemies.duplicate():
		if o.alive and o.center().distance_to(c) < 190.0:
			o.take_hit(dmg * randf_range(0.9, 1.1), c, 120.0, false)
	chain_depth -= 1

func _spawn_pickup(p: Vector2, m: String, n: int) -> void:
	var col: Color = Color("ff4060") if m == "heal" else Defs.MATS[m]["col"]
	pickups.append({"p": p, "v": Vector2(randf_range(-260, 260), -randf_range(350, 650)), "mat": m, "n": n, "t": 0.0, "col": col})

func on_player_hurt() -> void:
	if has_set("rust", 4) and rust_cd <= 0.0:
		rust_cd = 1.5
		var c := player.center()
		var col := Defs.SETS["rust"]["col"] as Color
		var dmg := eff_dmg(cur_weapon()) * 2.0
		vfx.ring(c, 10.0, 240.0, Vfx.hdr(col, 2.6), 0.45, 10.0)
		vfx.sparks(c, Vfx.hdr(col, 2.4), 26, 800.0, 0.6, 2.8)
		vfx.orb(c, 220.0, Vfx.hdr(col, 2.0), 0.3)
		for o in enemies.duplicate():
			if o.alive and o.center().distance_to(c) < 250.0:
				o.take_hit(dmg, player.position, 420.0, false)

func on_dash_end(x0: float, x1: float) -> void:
	if has_set("void", 4) and absf(x1 - x0) > 60.0:
		var y: float = player.position.y
		rifts.append({"a": Vector2(minf(x0, x1), y), "b": Vector2(maxf(x0, x1), y), "t": 2.0, "tick": 0.1, "seed": randi() % 100})

func on_player_dead(src: String) -> void:
	if src == "flower":
		save["plant"] = int(save["plant"]) + 1
		if int(save["plant"]) >= 5:
			unlock("plant", "植物連鎖")
	save_game()
	get_tree().create_timer(1.6).timeout.connect(func(): show_result(false, src))

# ---------------- ダンジョン進行 ----------------
func layer_floor(layer: int) -> int:
	return clampi(1 + layer / 2, 1, 5)

func can_back_from(node: Dictionary) -> bool:
	var depth: int = int(node["layer"]) - first_layer
	return int(node["from"]) >= 0 and depth >= 1 and depth <= Dungeon.BACK_DEPTH

func _clear_entities() -> void:
	charge = {}
	space_cuts.clear()
	pending_cuts.clear()
	for e in enemies:
		e.queue_free()
	enemies.clear()
	projs.clear()
	pickups.clear()
	teles.clear()
	slashes.clear()
	booms.clear()
	rifts.clear()
	pending_waves.clear()
	boss_ref = null

## 部屋データを世界に反映(足場・扉・罠・松明・背景)
func _apply_room(rm: Dictionary) -> void:
	room = rm
	W = float(rm["W"])
	H = float(rm["H"])
	platforms = rm["platforms"]
	hazards = rm["hazards"]
	for h in hazards:
		if h["k"] == "saw":
			h["rot"] = 0.0
	for ch in decor.get_children():
		ch.queue_free()
	torch_pos.clear()
	rifts.clear()
	grid = rm.get("grid", {})
	_build_cave_layer()
	var frames := Defs.make_frames({"burn": {"path": "res://Assets/Other/Torch/Torch 16x16.png", "fw": 16, "fh": 16, "n": 6, "fps": 9, "vert": true}})
	for tp in rm["torches"]:
		var t := AnimatedSprite2D.new()
		t.sprite_frames = frames
		t.scale = Vector2(4, 4)
		t.position = tp
		torch_pos.append(tp)
		decor.add_child(t)
		t.play("burn")
		t.frame = randi() % 6
	_gen_decor(rm)
	back.queue_redraw()
	ground.queue_redraw()

## 固体タイルを TileMapLayer に敷く(開口方向でマスクを選ぶ)
## カメラ縦位置の上限。横長の部屋は天井まで全体が映る高さに固定する
func _cam_hi() -> float:
	if room.get("vertical", false):
		return -190.0
	return minf(-190.0, -H + 360.0)

func _build_cave_layer() -> void:
	if cave_layer != null:
		cave_layer.queue_free()
		cave_layer = null
	if grid.is_empty():
		return
	cave_layer = TileMapLayer.new()
	cave_layer.tile_set = Tiles.castle_tileset(floor_no) if room.get("castle", false) else Tiles.cave_tileset(floor_no)
	cave_layer.z_index = -45
	cave_layer.position = Vector2(0, -H)
	add_child(cave_layer)
	var cols: int = grid["cols"]
	for h in range(Cave.R):
		for c in range(cols):
			if not Cave.solid(grid, c, h):
				continue
			var m := 0
			if h + 1 < Cave.R and not Cave.solid(grid, c, h + 1):
				m |= 1
			if c + 1 < cols and not Cave.solid(grid, c + 1, h):
				m |= 2
			if h - 1 >= 0 and not Cave.solid(grid, c, h - 1):
				m |= 4
			if c - 1 >= 0 and not Cave.solid(grid, c - 1, h):
				m |= 8
			var r: int = Cave.R - 1 - h
			cave_layer.set_cell(Vector2i(c, r), 0, Vector2i(m, (c % 2) + 2 * (r % 2)))

## 体の箱 [x±hw, y-bh .. y] が固体タイルに重なるか(足元ちょうどの接地は重ならない)
func box_solid(x: float, y: float, hw: float, bh: float) -> bool:
	if grid.is_empty():
		return false
	var c0 := int(floorf((x - hw) / 48.0))
	var c1 := int(floorf((x + hw) / 48.0))
	var h0 := int(floorf(-(y - 1.0) / 48.0))
	var h1 := int(floorf(-(y - bh) / 48.0))
	for c in range(c0, c1 + 1):
		for h in range(h0, h1 + 1):
			if Cave.solid(grid, c, h):
				return true
	return false

## x の列で y より下にある最も高い床(足場の上面/基準の地面)
func floor_y_below(x: float, y: float) -> float:
	var best := 0.0
	for pf in platforms:
		var py: float = pf["y"]
		if py >= y - 2.0 and py < best and x >= float(pf["x"]) - 4.0 and x <= float(pf["x"]) + float(pf["w"]) + 4.0:
			best = py
	return best

func standing_on_solid(p: Vector2) -> bool:
	for pf in platforms:
		if pf.get("solid", false) and absf(float(pf["y"]) - p.y) < 3.0 and p.x >= float(pf["x"]) - 6.0 and p.x <= float(pf["x"]) + float(pf["w"]) + 6.0:
			return true
	return false

## 固体の足場の上で、近い方の端へ向かう向き(-1/+1)
func solid_edge_dir(p: Vector2) -> float:
	for pf in platforms:
		if pf.get("solid", false) and absf(float(pf["y"]) - p.y) < 3.0 and p.x >= float(pf["x"]) - 6.0 and p.x <= float(pf["x"]) + float(pf["w"]) + 6.0:
			return -1.0 if p.x - float(pf["x"]) < float(pf["x"]) + float(pf["w"]) - p.x else 1.0
	return 1.0

func surface_y(x: float) -> float:
	if grid.is_empty():
		return 0.0
	return -Cave.floor_h(grid, clampi(int(x / 48.0), 0, int(grid["cols"]) - 1)) * 48.0

func _gen_decor(rm: Dictionary) -> void:
	decor_items.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(rm.get("seed", 1)) + 99
	if rm.get("castle", false):
		var bx := 260.0
		var bcols: Array = [Color("7a1c2c"), Color("1c3a6a"), Color("5a2a6a")]
		var bcol: Color = bcols[floor_no % 3]
		while bx < W - 200.0:
			var cy: float = -H + Cave.ceil_h(grid, clampi(int(bx / 48.0), 0, int(grid["cols"]) - 1)) * 48.0
			if rng.randf() < 0.6:
				decor_items.append({"k": "banner", "x": bx, "y": cy, "len": rng.randf_range(110.0, 190.0), "col": bcol})
			elif rng.randf() < 0.5:
				decor_items.append({"k": "chain", "x": bx, "y": cy - 24.0, "n": rng.randi_range(2, 5)})
			bx += 288.0
		for pf in platforms:
			if rng.randf() < 0.3:
				decor_items.append({"k": "moss", "x": pf["x"], "y": pf["y"], "w": pf["w"]})
		return
	var x := 160.0
	while x < W - 100.0:
		var r := rng.randf()
		if r < 0.45:
			decor_items.append({"k": "mush", "x": x, "y": surface_y(x), "i": rng.randi() % 3})
		elif r < 0.75:
			decor_items.append({"k": "crystal", "x": x, "y": surface_y(x), "i": rng.randi() % 3})
		x += rng.randf_range(170.0, 380.0)
	for pf in platforms:
		var px: float = pf["x"]
		var py: float = pf["y"]
		var pw: float = pf["w"]
		if rng.randf() < 0.6:
			decor_items.append({"k": "moss", "x": px, "y": py, "w": pw})
		var is_solid: bool = pf.get("solid", false)
		if rng.randf() < 0.5 and not is_solid:
			decor_items.append({"k": "drip", "x": px, "y": py, "w": pw, "v": rng.randi() % 3})
		if rng.randf() < 0.4 and not is_solid:
			decor_items.append({"k": "chain", "x": px + rng.randf_range(20.0, pw - 20.0), "y": py, "n": rng.randi_range(2, 5)})
		if rng.randf() < 0.25:
			decor_items.append({"k": "mush", "x": px + rng.randf_range(30.0, pw - 30.0), "y": py, "i": rng.randi() % 3})
	var sx := 100.0
	while sx < W - 60.0:
		if rng.randf() < 0.7:
			var sy: float = -H + 40.0
			if not grid.is_empty():
				sy = -H + Cave.ceil_h(grid, clampi(int(sx / 48.0), 0, int(grid["cols"]) - 1)) * 48.0 - 12.0
			decor_items.append({"k": "stalac", "x": sx, "y": sy, "i": rng.randi() % 6})
		sx += rng.randf_range(70.0, 220.0)

func enter_node(id: int, from_id: int) -> void:
	transition = false
	var node: Dictionary = nodes[id]
	var backward: bool = from_id >= 0 and int(nodes[from_id]["layer"]) > int(node["layer"])
	if from_id >= 0 and not backward:
		node["from"] = from_id
	cur_node = id
	node["visited"] = true
	floor_no = layer_floor(int(node["layer"]))
	save["best"] = maxi(int(save["best"]), floor_no)
	_clear_entities()
	var cb := can_back_from(node)
	var rm := Dungeon.build_room(node, cb)
	_apply_room(rm)
	var dd: Dictionary = Dungeon.DIFF[node["real"]]
	hp_diff = float(dd["hp"]) if not node["boss"] else 1.0
	diff_drop = float(dd["drop"]) if not node["boss"] else 1.0
	# 扉 → 行き先
	doors = rm["doors"]
	for k in range(doors.size()):
		doors[k]["to"] = int(node["next"][k])
	back_door = rm["back"]
	seal_pos = Vector2(-9999, 0)
	if not cb and int(node["from"]) >= 0:
		seal_pos = rm["start"]
	chests = []
	for ch in rm["chests"]:
		if not (int(ch["idx"]) in node["chests_taken"]):
			ch["open"] = false
			chests.append(ch)
	# プレイヤー配置
	var sp: Vector2 = rm["start"]
	if backward:
		for d in doors:
			if int(d["to"]) == from_id:
				sp = Vector2(float(d["x"]), float(d["y"]))
	player.position = sp
	player.vel = Vector2.ZERO
	player.iframes = 1.2
	player.plunging = false
	cam.position = Vector2(clampf(sp.x, 640.0, maxf(640.0, W - 640.0)), clampf(sp.y - 100.0, -H + 360.0, _cam_hi()))
	room_t = 0.0
	doors_open = bool(node["cleared"])
	if not node["cleared"]:
		_spawn_room_enemies(node)
		doors_open = false
		if enemies.is_empty() and pending_waves.is_empty() and not node["boss"]:
			node["cleared"] = true
			doors_open = true
	var depth: int = int(node["layer"]) - first_layer
	if not backward and depth == Dungeon.BACK_DEPTH + 1:
		toast("背後の道が崩れ落ちた… もう戻れない")
	else:
		toast("地下%d階 ― %s" % [floor_no, Dungeon.STYLE_NAME[node["style"]]])
	if node["boss"]:
		toast("最深部 ― サラマンダーウィッチ")

func _spawn_room_enemies(node: Dictionary) -> void:
	var f := floor_no
	var m := hp_mult()
	var k: float = float(Dungeon.DIFF[node["real"]]["cnt"]) if not node["boss"] else 1.0
	var style: String = node["style"]
	var sz: float = clampf(W / 3200.0, 0.6, 1.2)
	if style == "trap":
		k *= 0.45
	elif room["vertical"]:
		k *= 0.75
	var plat_p := 0.7 if room["vertical"] else 0.3
	var list: Array = []
	if node["boss"]:
		boss_ref = spawn_enemy("boss", Vector2(W - 400.0, 0), m)
		list = []   # ボス戦は雑魚なし
	else:
		list = [["grunt", int(round((8 + f * 3) * k * sz * 0.8))], ["spider", int(round((8 + f * 4) * k * sz * 0.8))], ["flower", int(round((2 + f) * k * sz))]]
		if f >= 2:
			list.append(["caster", int(round((1 + f) * k * sz))])
		if f >= 3:
			list.append(["giant", int(round((f - 1) * k * sz))])
	if style == "arena":
		# 2波に分けて出現
		var w1: Array = []
		var w2: Array = []
		for e in list:
			var half: int = int(e[1]) / 2
			w1.append([e[0], int(e[1]) - half])
			w2.append([e[0], half])
		list = w1
		pending_waves.append(w2)
	_spawn_list(list, plat_p)

func _spawn_list(list: Array, plat_p: float) -> void:
	var m := hp_mult()
	for e in list:
		for i in range(int(e[1])):
			var key: String = e[0]
			var pos: Vector2
			match key:
				"flower":
					pos = Vector2(rand_x(350), 0)
				"caster":
					pos = spawn_pos(450, 0.7)
				"giant":
					pos = spawn_pos(500, 0.2)
				_:
					pos = spawn_pos(450, plat_p)
			spawn_enemy(key, pos, m)

func open_doors() -> void:
	doors_open = true
	nodes[cur_node]["cleared"] = true
	for d in doors:
		var col := door_col(d)
		vfx.ring(Vector2(d["x"], float(d["y"]) - 60.0), 8.0, 90.0, Vfx.hdr(col, 2.0), 0.45, 3.0)
		vfx.orb(Vector2(d["x"], float(d["y"]) - 60.0), 120.0, Vfx.hdr(col, 1.4), 0.4)
		vfx.sparks(Vector2(d["x"], float(d["y"]) - 40.0), Vfx.hdr(col, 2.2), 14, 520.0, 0.6, 2.5, -PI / 2.0, 2.2)
	if not doors.is_empty():
		toast("扉が開いた ― 好きな扉を選べ [E]")

func go_door(d: Dictionary) -> void:
	_do_transition(int(d["to"]), cur_node)

func go_back() -> void:
	var node: Dictionary = nodes[cur_node]
	_do_transition(int(node["from"]), cur_node)

func _do_transition(to_id: int, from_id: int) -> void:
	if transition:
		return
	transition = true
	flash_screen(Color.BLACK, 1.0)
	get_tree().create_timer(0.22, true, false, true).timeout.connect(func():
		if state == "play":
			enter_node(to_id, from_id))

var tower := false
var tower_limit := 600.0

func atlas_level() -> int:
	return mini(20, int(sqrt(float(save["atlas"]["xp"]) / 60.0)))

func atlas_glutton() -> bool:
	return float(save["atlas"]["glut"]) >= 60.0

func atlas_mult() -> float:
	return 2.0 if atlas_glutton() else 1.0

const ATLAS_VAL := {"scrap": 1.0, "bone": 2.0, "soul": 4.0, "nectar": 4.0, "core": 25.0, "void": 60.0}

func atlas_feed(m: String, n: int) -> void:
	n = mini(n, mat(m))
	if n <= 0:
		return
	save["mats"][m] = mat(m) - n
	var v: float = float(ATLAS_VAL[m]) * n
	save["atlas"]["xp"] = float(save["atlas"]["xp"]) + v
	save["atlas"]["glut"] = minf(100.0, float(save["atlas"]["glut"]) + v * 0.03)
	recalc_build()
	save_game()
	refresh_forge()

func mk2_cost(w: Dictionary, elem: String) -> Dictionary:
	var t: int = int(w["tier"])
	if elem == "burn":
		return {"scrap": 400 * t * t, "nectar": 120 * t * t, "core": t}
	return {"scrap": 400 * t * t, "bone": 150 * t * t, "soul": 80 * t * t, "core": t}

func mk3_cost(w: Dictionary) -> Dictionary:
	var t: int = int(w["tier"])
	return {"scrap": 1500 * t, "core": 6 * t, "void": 4 * t}

func make_variant(wid: int, elem: String, mk: int) -> void:
	for w in save["weapons"]:
		if int(w["id"]) != wid:
			continue
		var cost: Dictionary = mk3_cost(w) if mk == 3 else mk2_cost(w, elem)
		if not can_afford(cost):
			return
		pay(cost)
		w["mk"] = mk
		if mk == 2:
			w["elem"] = elem
			w["dmg"] = float(w["dmg"]) * 1.1
		else:
			w["dmg"] = float(w["dmg"]) * 1.15
		save_game()
		refresh_forge()
		return

func _refresh_variant_tab() -> void:
	_clear(variant_box)
	var info := RichTextLabel.new()
	info.bbcode_enabled = true
	info.fit_content = true
	info.scroll_active = false
	info.text = "[b]武器亜種[/b]  武器を Mk-2 に改造すると、命中した敵に状態異常を与えます。
[color=#ff9a3a]火傷[/color]: 攻撃力の40%/秒を3秒   [color=#8aff60]毒[/color]: 重ね掛け(最大5)で増える継続ダメージ
Mk-3 に改造すると効果が1.8倍になり、倒れた敵から周囲へ感染します。"
	variant_box.add_child(info)
	for w in save["weapons"]:
		var wid: int = int(w["id"])
		var mk: int = int(w.get("mk", 1))
		var txt := weapon_text(w)
		if mk <= 1:
			var cb: Dictionary = mk2_cost(w, "burn")
			var cp: Dictionary = mk2_cost(w, "poison")
			_row(variant_box, txt + "
火傷化: " + cost_text(cb) + "
毒化: " + cost_text(cp), [
				{"text": "Mk-2 火傷", "disabled": not can_afford(cb), "fn": make_variant.bind(wid, "burn", 2)},
				{"text": "Mk-2 毒", "disabled": not can_afford(cp), "fn": make_variant.bind(wid, "poison", 2)}])
		elif mk == 2:
			var c3: Dictionary = mk3_cost(w)
			_row(variant_box, txt + "
Mk-3化: " + cost_text(c3), [{"text": "Mk-3 へ", "disabled": not can_afford(c3), "fn": make_variant.bind(wid, "", 3)}])
		else:
			_row(variant_box, txt + "   [color=#e8d49a][Mk-3 完成][/color]", [])

func _refresh_atlas_tab() -> void:
	_clear(atlas_box)
	var lv: int = atlas_level()
	var gl: float = float(save["atlas"]["glut"])
	var t := "[b]大喰らいのアトラス[/b]  Lv %d   喰らった量 %d\n" % [lv, int(save["atlas"]["xp"])]
	t += "恩寵: 攻撃力 +%d%% / 素材ドロップ +%d%% / 最大HP +%d%%  [color=#888](レベルごとに各+1.5%%)[/color]\n" % [int(lv * 1.5 * atlas_mult()), int(lv * 1.5 * atlas_mult()), int(lv * 1.5 * atlas_mult())]
	t += "暴食ゲージ: %d / 100   " % int(gl)
	if atlas_glutton():
		t += "[color=#ff6060][b]暴食化![/b][/color]  恩寵が2倍になるが、被ダメージ +30%\n"
	else:
		t += "[color=#aaa]60を超えると暴食化(祝福2倍・被ダメージ+30%)。出撃ごとに25ずつ落ち着く[/color]\n"
	t += "エリクサー %d個(攻撃力・最大HP 各+2%%/個)   タワー難度 +%d" % [int(save["elixir"]), int(save["tower_tier"])]
	var info := RichTextLabel.new()
	info.bbcode_enabled = true
	info.fit_content = true
	info.scroll_active = false
	info.text = t
	atlas_box.add_child(info)
	for m in Defs.MAT_ORDER:
		var mm: String = m
		_row(atlas_box, "[color=#%s]%s[/color]  所持 %s   [color=#888]1個 = 恩寵 %d[/color]" % [Defs.MATS[m]["col"].to_html(false), Defs.MATS[m]["name"], fmt(mat(m)), int(ATLAS_VAL[m])], [
			{"text": "×10", "disabled": mat(m) < 1, "fn": func(): atlas_feed(mm, 10)},
			{"text": "×100", "disabled": mat(m) < 1, "fn": func(): atlas_feed(mm, 100)},
			{"text": "全部", "disabled": mat(m) < 1, "fn": func(): atlas_feed(mm, mat(mm))}])

func start_run(start_floor_no: int) -> void:
	tower = tower_check != null and tower_check.button_pressed
	save["atlas"]["glut"] = maxf(0.0, float(save["atlas"]["glut"]) - 25.0)
	recalc_build()
	state = "play"
	kills = 0
	run_time = 0.0
	run_gain = {}
	save["runs"] = int(save["runs"]) + 1
	forge.visible = false
	result.visible = false
	hud.visible = true
	player.visible = true
	map_open = false
	map_view.visible = false
	player.reset_state()
	first_layer = 0 if tower else (start_floor_no - 1) * 2
	var mp := Dungeon.gen_map(first_layer, force_style)
	nodes = mp["nodes"]
	layers = mp["layers"]
	enter_node(int(mp["start"]), -1)

func show_hub() -> void:
	state = "hub"
	Engine.time_scale = base_ts
	_clear_entities()
	player.visible = false
	hud.visible = false
	result.visible = false
	map_view.visible = false
	map_open = false
	forge.visible = true
	floor_no = 1
	hp_diff = 1.0
	doors = []
	back_door = {}
	chests = []
	seal_pos = Vector2(-9999, 0)
	var hub_node := {"seed": 7, "style": "arena", "next": [], "diff": "easy", "real": "easy", "boss": false, "layer": 0}
	var rm := Dungeon.build_room(hub_node, false)
	rm["chests"] = []
	rm["hazards"] = []
	_apply_room(rm)
	cam.position = Vector2(W / 2.0, -190)
	save_game()
	refresh_forge()

func show_result(win: bool, src: String = "") -> void:
	if state != "play":
		return
	state = "result"
	save["best"] = maxi(int(save["best"]), floor_no)
	save_game()
	var t := "[center][font_size=34][b]%s[/b][/font_size][/center]\n" % ("クリア！ サラマンダーウィッチを倒した" if win else ("時間切れ" if src == "time" else "死亡"))
	if tower and win:
		save["elixir"] = int(save["elixir"]) + 1 + int(save["tower_tier"]) / 2
		save["tower_tier"] = int(save["tower_tier"]) + 1
		t += "[center][color=#c080ff]Tower of Rewind 制覇! エリクサー獲得 (所持 %d)  次の難度 +%d[/color][/center]\n" % [int(save["elixir"]), int(save["tower_tier"])]
		recalc_build()
		save_game()
	if not win and src != "" and src != "time":
		t += "[center]%s に倒された[/center]\n" % (Defs.ENEMIES[src]["name"] if Defs.ENEMIES.has(src) else "罠")
	t += "[center]到達 地下%d階 / 討伐 %d / %d秒[/center]\n\n[center][b]獲得素材[/b][/center]\n" % [floor_no, kills, int(run_time)]
	for m in Defs.MAT_ORDER:
		t += "[center][color=#%s]%s +%s[/color][/center]\n" % [Defs.MATS[m]["col"].to_html(false), Defs.MATS[m]["name"], fmt(run_gain.get(m, 0))]
	result_lbl.text = t
	result.visible = true

# ---------------- 毎フレーム ----------------
func _process(dt: float) -> void:
	if hs_end > 0 and Time.get_ticks_msec() >= hs_end:
		hs_end = 0
		Engine.time_scale = base_ts
	if state == "play":
		_update_play(dt)
	elif state == "hub":
		cam.position.x = W / 2.0 + sin(Time.get_ticks_msec() / 4000.0) * 300.0
	back.position.x = cam.position.x * 0.5
	deco.queue_redraw()
	vfx.update(dt)
	_update_lights()
	_boss_gate_fx(dt)
	fx.queue_redraw()
	ca_kick = clampf(ca_kick - dt * 0.12, 0.0, 0.03)
	flash_a = maxf(0.0, flash_a - dt * 2.2)
	post_mat.set_shader_parameter("ca", minf(ca_kick * 0.3, 0.006))
	post_mat.set_shader_parameter("flash", Color(flash_col.r, flash_col.g, flash_col.b, flash_a))

func _update_play(dt: float) -> void:
	dt = minf(dt, 0.05)
	if map_open:
		if Input.is_key_pressed(KEY_ESCAPE):
			map_open = false
			map_view.visible = false
		map_view.queue_redraw()
		return
	run_time += dt
	if tower and state == "play" and run_time > tower_limit and not player.dead:
		player.iframes = 0.0
		player.parry_t = 0.0
		player.hurt(999999.0, "time")
	if Input.is_key_pressed(KEY_ESCAPE) and run_time > 0.5:
		show_result(false)
		return
	rust_cd -= dt
	player.tick(dt)
	for e in enemies.duplicate():
		e.tick(dt)
	_separate()
	_update_projs(dt)
	_update_rifts(dt)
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
			var fy: float = floor_y_below(pk["p"].x, pk["p"].y - 20.0) - 12.0
			if pk["p"].y > fy:
				pk["p"].y = fy
				pk["v"].y *= -0.35
				pk["v"].x *= 0.7
		else:
			var to: Vector2 = player.center() - pk["p"]
			var sp: float = 420.0 + (pk["t"] - 0.55) * 1000.0
			pk["p"] += to.normalized() * minf(sp * dt, to.length())
			if to.length() < 26.0:
				_collect(pk)
				pickups.erase(pk)
	# 部屋の進行
	room_t += dt
	var node: Dictionary = nodes[cur_node]
	if not doors_open and enemies.is_empty() and not node["boss"] and state == "play":
		if not pending_waves.is_empty():
			var wv: Array = pending_waves.pop_front()
			toast("第2波!")
			_spawn_list(wv, 0.3)
		else:
			open_doors()
	_update_hazards(dt)
	_update_interact()
	_update_skills(dt)
	# カメラ(縦長の部屋は縦にも追従)
	var tx: float = clampf(player.position.x, 640.0, maxf(640.0, W - 640.0))
	var ty: float = clampf(player.position.y - 110.0, -H + 360.0, _cam_hi())
	cam.position = cam.position.lerp(Vector2(tx, ty), 1.0 - pow(0.0005, dt))
	shake = maxf(0.0, shake - 40.0 * dt)
	cam.offset = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * shake
	_update_hud()

func trap_dmg() -> float:
	return 12.0 + 5.0 * floor_no

func _update_hazards(dt: float) -> void:
	if player.dead:
		return
	var pc := player.center()
	for h in hazards:
		match h["k"]:
			"saw":
				h["rot"] = float(h["rot"]) + 9.0 * dt
				h["x"] = float(h["x"]) + float(h["dir"]) * 210.0 * dt
				if h["x"] >= h["x1"]:
					h["x"] = h["x1"]
					h["dir"] = -1.0
				elif h["x"] <= h["x0"]:
					h["x"] = h["x0"]
					h["dir"] = 1.0
				var cc := Vector2(h["x"], float(h["y"]) - float(h["r"]) * 0.9)
				if randf() < dt * 6.0 and cc.distance_to(pc) < 700.0:
					vfx.sparks(Vector2(cc.x, float(h["y"])), Vfx.hdr(Color("ffb060"), 2.0), 2, 260.0, 0.3, 2.0, -PI / 2.0, 1.6)
				if cc.distance_to(pc) < float(h["r"]) + 22.0:
					player.hurt(trap_dmg(), "trap", cc.x)
			"spike":
				if player.position.x > float(h["x"]) - 6.0 and player.position.x < float(h["x"]) + float(h["w"]) + 6.0 and player.position.y >= float(h["y"]) - 8.0 and player.position.y <= float(h["y"]) + 8.0:
					player.hurt(trap_dmg(), "trap", float(h["x"]) + float(h["w"]) / 2.0)
			"jet":
				var per: float = h["period"]
				h["t"] = float(h["t"]) + dt
				var ph: float = fposmod(float(h["t"]), per)
				if ph > per - 0.5:
					if absf(player.position.x - float(h["x"])) < 40.0 and player.position.y <= float(h["y"]) + 6.0 and player.position.y >= float(h["y"]) - 270.0:
						player.hurt(trap_dmg() * 1.3, "trap", float(h["x"]))
	# 宝箱
	for ch in chests:
		if not ch["open"] and absf(player.position.x - float(ch["x"])) < 50.0 and absf(player.position.y - float(ch["y"])) < 80.0:
			_open_chest(ch)

func _open_chest(ch: Dictionary) -> void:
	ch["open"] = true
	var node: Dictionary = nodes[cur_node]
	node["chests_taken"].append(int(ch["idx"]))
	var pos := Vector2(float(ch["x"]), float(ch["y"]) - 30.0)
	var f := floor_no
	var hard: bool = node["real"] == "hard"
	var mult: float = (1.6 if hard else 1.0) * (1.0 + float(bs["drop"]))
	_spawn_pickup(pos, "scrap", int(randi_range(60, 120) * f * mult))
	_spawn_pickup(pos, "bone", int(randi_range(20, 60) * f * mult))
	if f >= 2:
		_spawn_pickup(pos, "soul", int(randi_range(8, 20) * mult))
		_spawn_pickup(pos, "nectar", int(randi_range(8, 20) * mult))
	if randf() < (0.45 if hard else 0.25) * (1.0 + 0.2 * f):
		_spawn_pickup(pos, "core", randi_range(1, 2))
	if randf() < (0.06 if hard else 0.02) * f:
		_spawn_pickup(pos, "void", 1)
	vfx.orb(pos, 200.0, Vfx.hdr(Color("ffd060"), 1.8), 0.4)
	vfx.ring(pos, 6.0, 120.0, Vfx.hdr(Color("ffe090"), 2.4), 0.4, 6.0)
	vfx.sparks(pos, Vfx.hdr(Color("ffd060"), 2.4), 20, 600.0, 0.6, 2.5, -PI / 2.0, 2.6)
	vfx.star(pos, 140.0, Vfx.hdr(Color.WHITE, 2.4), 0.3, 6, 0.0)
	pop(pos + Vector2(-30, -60), "宝箱!", Color("ffd060"), true)

func _update_interact() -> void:
	var press: bool = (Input.is_key_pressed(KEY_E) and not e_prev) or auto_enter
	e_prev = Input.is_key_pressed(KEY_E)
	auto_enter = false
	if transition or player.dead:
		return
	var pc := player.position
	for d in doors:
		d["near"] = absf(pc.x - float(d["x"])) < 55.0 and absf(pc.y - float(d["y"])) < 90.0
		if d["near"] and doors_open and press:
			go_door(d)
			return
	if not back_door.is_empty():
		back_door["near"] = absf(pc.x - float(back_door["x"])) < 55.0 and absf(pc.y - float(back_door["y"])) < 90.0
		if back_door["near"] and press:
			go_back()

func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and not ev.echo and ev.keycode == KEY_TAB and state == "play":
		map_open = not map_open
		map_view.visible = map_open
		get_viewport().set_input_as_handled()

func _update_rifts(dt: float) -> void:
	for r in rifts.duplicate():
		r["t"] -= dt
		r["tick"] -= dt
		if r["tick"] <= 0.0:
			r["tick"] = 0.25
			var dmg := eff_dmg(cur_weapon()) * 0.45
			for e in enemies.duplicate():
				if e.alive and e.position.x >= r["a"].x - 60.0 and e.position.x <= r["b"].x + 60.0 and absf(e.position.y - r["a"].y) < 100.0:
					e.take_hit(dmg * randf_range(0.9, 1.1), e.position, 0.0, false)
					vfx.bolt(Vector2(e.position.x, r["a"].y), e.center(), Vfx.hdr(Color("c060ff"), 2.4), 0.2, 4.0)
		if r["t"] <= 0.0:
			rifts.erase(r)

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
			if absf(dx) < rr and absf(a.position.y - b.position.y) < 60.0:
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
	var pc: Color = pk["col"]
	var rare: bool = m in ["core", "void"]
	vfx.sparks(player.center(), Vfx.hdr(pc, 2.2), 8 if rare else 3, 360.0, 0.4, 2.0)
	vfx.orb(player.center(), 90.0 if rare else 40.0, Vfx.hdr(pc, 2.2), 0.25)
	if rare:
		vfx.ring(player.center(), 8.0, 110.0, Vfx.hdr(pc, 2.4), 0.4, 6.0)
		pop(player.position + Vector2(0, -150), "%s +%d" % [Defs.MATS[m]["name"], int(pk["n"])], pc, true)
		flash_screen(pc, 0.06)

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
	help.text = "A/D 移動 / W・Space ジャンプ(2段) / S+ジャンプ 足場を降りる / 左クリック or J 攻撃 / Shift ダッシュ(中に攻撃=ダッシュ攻撃) / 空中で攻撃=ジャンプ攻撃 / 空中でS+攻撃=急降下 / 1/2/3 技 / 右クリック or Q パリィ / E 扉に入る / Tab マップ / Esc 拠点へ"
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
	var nd: Dictionary = nodes[cur_node]
	var tw := ("[Tower of Rewind 難度+%d] 残り %d秒\n" % [int(save["tower_tier"]), maxi(0, int(tower_limit - run_time))]) if tower else ""
	info_lbl.text = tw + skill_hud() + "HP %d/%d   地下%d階 (%d/%d室目)   残敵 %d   討伐 %d\n%s\n%s" % [int(player.hp), int(player.max_hp), floor_no, int(nd["layer"]) - first_layer + 1, Dungeon.LAYERS - first_layer, enemies.size(), kills, weapon_name(w), build_summary()]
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

# ---------------- ビルド(装備) ----------------
func gear_by_id(id: int) -> Dictionary:
	for g in save["gear"]:
		if int(g["id"]) == id:
			return g
	return {}

func recalc_build() -> void:
	bs = {"atk": 0.0, "crit": 0.0, "crit_dmg": 0.0, "aspd": 0.0, "spd": 0.0, "hp": 0.0, "hp_flat": 0.0, "dr": 0.0,
		"lifesteal": 0.0, "drop": 0.0, "reach": 0.0, "dash_cd": 0.0, "heal_kill": 0.0}
	set_cnt = {}
	for slot in Defs.SLOTS:
		var g := gear_by_id(int(save["equip"].get(slot, 0)))
		if g.is_empty():
			continue
		set_cnt[g["set"]] = int(set_cnt.get(g["set"], 0)) + 1
		for k in g["base"]:
			bs[k] = float(bs[k]) + float(g["base"][k])
		for a in g["aff"]:
			bs[a["k"]] = float(bs[a["k"]]) + float(a["v"])
	var best := ""
	var bn := 0
	for sid in set_cnt:
		if int(set_cnt[sid]) >= 2:
			for k in Defs.SETS[sid]["b2"]:
				bs[k] = float(bs[k]) + float(Defs.SETS[sid]["b2"][k])
		if int(set_cnt[sid]) > bn:
			bn = int(set_cnt[sid])
			best = sid
	if best != "":
		build_col = Defs.SETS[best]["col"]
		build_col2 = Defs.SETS[best]["col2"]
	else:
		build_col = Color("e8d49a")
		build_col2 = Color("ffffff")
	# アトラスの恩寵(レベル)と暴食化(2倍の祝福 + 被ダメージ増の呪い)、エリクサー
	var gl: float = atlas_mult()
	bs["atk"] = float(bs["atk"]) + atlas_level() * 0.015 * gl + int(save["elixir"]) * 0.02
	bs["drop"] = float(bs["drop"]) + atlas_level() * 0.015 * gl
	bs["hp"] = float(bs["hp"]) + atlas_level() * 0.015 * gl + int(save["elixir"]) * 0.02
	if atlas_glutton():
		bs["dr"] = float(bs["dr"]) - 0.3
	if player != null:
		player.apply_build()

func build_summary() -> String:
	var parts: Array = []
	for sid in set_cnt:
		parts.append("%s%d" % [Defs.SETS[sid]["name"], int(set_cnt[sid])])
	return "ビルド: " + (" / ".join(parts) if not parts.is_empty() else "なし")

func roll_affixes(tier: int) -> Array:
	var keys: Array = Defs.AFFIXES.keys()
	keys.shuffle()
	var n := 2 if tier == 1 else 3
	var out: Array = []
	for i in range(n):
		var k: String = keys[i]
		var v: float = float(Defs.AFFIXES[k]["base"]) * (1.0 + 0.55 * (tier - 1)) * randf_range(0.75, 1.3)
		out.append({"k": k, "v": snappedf(v, 0.001)})
	return out

func make_gear(set_id: String, cls: String) -> Dictionary:
	var st: Dictionary = Defs.SETS[set_id]
	var t: int = int(st["tier"])
	var base := {}
	for k in Defs.SLOT_BASE[cls]:
		base[k] = float(Defs.SLOT_BASE[cls][k]) * (1.0 + 0.6 * (t - 1))
	var g := {"id": int(save["next_gid"]), "cls": cls, "set": set_id, "name": st["names"][cls], "base": base, "aff": roll_affixes(t), "rr": 0}
	save["next_gid"] = int(save["next_gid"]) + 1
	return g

func stat_text(k: String, v: float) -> String:
	if k == "hp_flat":
		return "最大HP +%d" % int(v)
	if k == "heal_kill":
		return "撃破時回復 %d%%" % int(round(v * 100.0))
	var nm: String = Defs.AFFIXES[k]["name"] if Defs.AFFIXES.has(k) else k
	return "%s +%.1f%%" % [nm, v * 100.0]

func gear_text(g: Dictionary) -> String:
	var st: Dictionary = Defs.SETS[g["set"]]
	var col: String = (st["col"] as Color).to_html(false)
	var t := "[color=#%s][b]%s[/b][/color]  [color=#888]%s / %s[/color]\n" % [col, g["name"], st["name"], "護符" if g["cls"] == "charm" else Defs.SLOT_NAME[g["cls"]]]
	var lines: Array = []
	for k in g["base"]:
		lines.append("[color=#aaa]%s[/color]" % stat_text(k, float(g["base"][k])))
	for a in g["aff"]:
		lines.append("[color=#9fe0ff]%s[/color]" % stat_text(a["k"], float(a["v"])))
	return t + "   ".join(lines)

func reroll_cost(g: Dictionary) -> Dictionary:
	var st: Dictionary = Defs.SETS[g["set"]]
	var t: int = int(st["tier"])
	var f: float = pow(1.5, int(g["rr"]))
	var c := {}
	for m in Defs.REROLL_BASE:
		c[m] = int(ceil(float(Defs.REROLL_BASE[m]) * t * f))
	if t >= 2:
		c[st["mat"]] = int(ceil(12.0 * t * f))
	return c

func equip_gear(id: int, slot: String) -> void:
	for k in save["equip"].keys():
		if int(save["equip"][k]) == id:
			save["equip"].erase(k)
	save["equip"][slot] = id
	recalc_build()
	save_game()
	refresh_forge()

func unequip_slot(slot: String) -> void:
	save["equip"].erase(slot)
	recalc_build()
	save_game()
	refresh_forge()

func craft_gear(set_id: String, cls: String) -> void:
	var cost := Defs.gear_cost(set_id, cls)
	if not can_afford(cost):
		return
	pay(cost)
	var g := make_gear(set_id, cls)
	save["gear"].append(g)
	save_game()
	toast("製作: " + String(g["name"]))
	refresh_forge()

func reroll_gear(id: int) -> void:
	var g := gear_by_id(id)
	if g.is_empty():
		return
	var c := reroll_cost(g)
	if not can_afford(c):
		return
	pay(c)
	g["aff"] = roll_affixes(int(Defs.SETS[g["set"]]["tier"]))
	g["rr"] = int(g["rr"]) + 1
	recalc_build()
	save_game()
	refresh_forge()

func dismantle_gear(id: int) -> void:
	var g := gear_by_id(id)
	if g.is_empty():
		return
	var cost := Defs.gear_cost(g["set"], g["cls"])
	for m in cost:
		save["mats"][m] = mat(m) + int(int(cost[m]) * 0.4)
	for k in save["equip"].keys():
		if int(save["equip"][k]) == id:
			save["equip"].erase(k)
	save["gear"].erase(g)
	recalc_build()
	save_game()
	refresh_forge()

func transmute(rec: Dictionary, times: int) -> void:
	var made := 0
	var crits := 0
	for i in range(times):
		if not can_afford(rec["cost"]):
			break
		pay(rec["cost"])
		var n: int = int(rec["n"])
		if randf() < float(rec["crit"]):
			n *= 2
			crits += 1
		save["mats"][rec["out"]] = mat(rec["out"]) + n
		made += n
	if made > 0:
		save_game()
		toast("錬成: %s +%d%s" % [Defs.MATS[rec["out"]]["name"], made, ("  (大成功 x%d)" % crits) if crits > 0 else ""])
	refresh_forge()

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
	build_box = _tab_box("ビルド(装備)")
	gcraft_box = _tab_box("防具製作")
	tm_box = _tab_box("錬成")
	rec_box = _tab_box("武器製作")
	enh_box = _tab_box("武器強化")
	wep_box = _tab_box("所持武器")
	skill_box = _tab_box("技スロット")
	variant_box = _tab_box("武器亜種")
	atlas_box = _tab_box("アトラス")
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
	tower_check = CheckBox.new()
	tower_check.text = "Tower of Rewind(10階・制限時間600秒・難度が上がり続ける)"
	bottom.add_child(tower_check)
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

var skill_box: VBoxContainer
var variant_box: VBoxContainer
var atlas_box: VBoxContainer
var tower_check: CheckBox
var skill_cd := {}

func _gain_drive(e: Enemy) -> void:
	if not Defs.SKILLS.values().any(func(s): return s["src"] == e.key):
		return
	var dv: Dictionary = save["drive"]
	var before: int = int(dv.get(e.key, 0))
	var after: int = before + (3 if e.rarity != "normal" else 1)
	dv[e.key] = after
	for sid in Defs.SKILL_ORDER:
		var need: int = int(Defs.SKILLS[sid].get("need", Defs.DRIVE_NEED))
		if before < need and after >= need:
			if Defs.SKILLS[sid]["src"] == e.key and not save["skills"].has(sid):
				save["skills"].append(sid)
				var slot: int = save["slots"].find("")
				if slot >= 0:
					save["slots"][slot] = sid
				toast("Drive解析完了 ― 技「%s」を習得!%s" % [Defs.SKILLS[sid]["name"], ("  [%d]に装備" % (slot + 1)) if slot >= 0 else ""])
				save_game()

func _update_skills(dt: float) -> void:
	_update_samidare(dt)
	for k in skill_cd.keys():
		skill_cd[k] = maxf(0.0, float(skill_cd[k]) - dt)

func skill_hud() -> String:
	var t := ""
	for i in range(3):
		var sid: String = save["slots"][i]
		if sid == "":
			t += "[%d] ―   " % (i + 1)
		else:
			var cdv: float = float(skill_cd.get(sid, 0.0))
			t += "[%d] %s %s   " % [i + 1, Defs.SKILLS[sid]["name"], ("%.1f" % cdv) if cdv > 0.0 else "OK"]
	return t + "\n"

## 技スロット i(0〜2)を発動
func use_skill(i: int) -> void:
	if state != "play" or player.dead:
		return
	var sid: String = save["slots"][i]
	if sid == "" or float(skill_cd.get(sid, 0.0)) > 0.0 or not charge.is_empty():
		return
	var sk: Dictionary = Defs.SKILLS[sid]
	skill_cd[sid] = float(sk["cd"])
	var p := player
	var w := cur_weapon()
	var base := eff_dmg(w)
	var col: Color = sk["col"]
	var c := p.center()
	var f: float = float(p.face)
	if sid != "samidare":
		toast_small(String(sk["name"]))
	match sid:
		"samidare":
			charge = {"t": 0.0, "dur": 0.95, "face": p.face, "y": p.position.y - 70.0}
			toast_small("…溜め")
		"whirl":
			p.iframes = maxf(p.iframes, 0.25)
			vfx.ring(c, 20.0, 190.0, Vfx.hdr(col, 1.8), 0.3, 8.0)
			vfx.sparks(c, Vfx.hdr(col, 1.8), 20, 600.0, 0.4, 2.5)
			for e in enemies.duplicate():
				if e.alive and e.center().distance_to(c) <= 190.0 + e.r:
					hit_enemy(e, base * 1.6, w, p, 450.0, (e.center() - c).angle())
			shake = maxf(shake, 6.0)
		"shadow":
			p.iframes = maxf(p.iframes, 0.4)
			var x0 := p.position.x
			var x1 := x0
			for st in range(1, 9):
				var nx: float = x0 + f * 48.0 * st
				if nx < 40.0 or nx > W - 40.0 or box_solid(nx, p.position.y, Player.PHW, Player.PBH):
					break
				x1 = nx
			for k in range(6):
				vfx.ghost(p.spr, Vector2(lerpf(x0, x1, k / 5.0), p.position.y), p.body.scale, Color(col.r, col.g, col.b, 0.35), 0.35)
			p.position.x = x1
			vfx.ring(Vector2(x1, p.position.y - 60.0), 8.0, 90.0, Vfx.hdr(col, 1.8), 0.25, 5.0)
			for e in enemies.duplicate():
				if e.alive and e.position.x >= minf(x0, x1) - e.r and e.position.x <= maxf(x0, x1) + e.r and absf(e.position.y - p.position.y) < 110.0:
					hit_enemy(e, base * 1.8, w, p, 300.0, 0.0 if f > 0.0 else PI)
		"bloom":
			p.hp = minf(p.max_hp, p.hp + p.max_hp * 0.18)
			pop(p.position + Vector2(0, -150), "+%d" % int(p.max_hp * 0.18), Color(0.5, 1.0, 0.5))
			vfx.ring(c, 20.0, 220.0, Vfx.hdr(col, 1.6), 0.5, 7.0)
			vfx.embers(c, Vfx.hdr(col, 1.6), 24, 220.0, 1.0, 8.0, -120.0)
			for e in enemies.duplicate():
				if e.alive and e.center().distance_to(c) <= 220.0 + e.r:
					hit_enemy(e, base * 1.0, w, p, 200.0, (e.center() - c).angle())
		"beam":
			var aim: float = 0.0 if f > 0.0 else PI
			if not p.auto:
				aim = (p.get_global_mouse_position() - c).angle()
			var dir := Vector2.from_angle(aim)
			for k in range(0, 15):
				var bp: Vector2 = c + dir * (k * 50.0)
				vfx.orb(bp, 70.0, Vfx.hdr(col, 1.8), 0.25)
				vfx.sparks(bp, Vfx.hdr(col, 1.8), 3, 160.0, 0.3, 2.0)
			for e in enemies.duplicate():
				var rel: Vector2 = e.center() - c
				if e.alive and rel.dot(dir) > -20.0 and rel.dot(dir) < 740.0 and absf(rel.cross(dir)) <= 45.0 + e.hh * 0.6:
					hit_enemy(e, base * 2.4, w, p, 260.0, aim)
			shake = maxf(shake, 5.0)
		"quake":
			add_wave(p.position.x, 300.0, p.position.y)
			vfx.ring(Vector2(p.position.x, p.position.y - 6.0), 10.0, 300.0, Vfx.hdr(col, 1.8), 0.35, 9.0, 0.25)
			vfx.dust(p.position, 10, Color(0.8, 0.7, 0.6), 34.0)
			shake = maxf(shake, 12.0)
			hitstop(0.067)
			for e in enemies.duplicate():
				if e.alive and absf(e.position.x - p.position.x) <= 300.0 + e.r and absf(e.position.y - p.position.y) < 120.0:
					hit_enemy(e, base * 3.0, w, p, 700.0, 0.0 if e.position.x > p.position.x else PI)

func toast_small(txt: String) -> void:
	pop(player.position + Vector2(0, -190), txt, Color(1.0, 0.95, 0.7))

# ---------------- 五月雨空間切断(溜め → 横一閃 → 五月雨 → 断裂が閉じて爆ぜる) ----------------
var charge := {}
var space_cuts: Array = []     # {kind: line|streak, y/p0/p1, t, life}
var pending_cuts: Array = []   # 五月雨の予約 {at, ...}

func charging() -> bool:
	return not charge.is_empty()

func _update_samidare(dt: float) -> void:
	var p := player
	if state != "play" or p.dead:
		charge = {}
	if not charge.is_empty():
		charge["t"] = float(charge["t"]) + dt
		var k: float = float(charge["t"]) / float(charge["dur"])
		p.iframes = maxf(p.iframes, 0.15)
		charge["y"] = p.position.y - 70.0
		var c := p.center()
		# 剣気が渦を巻いて集まる(控えめな色)
		if fmod(float(charge["t"]), 0.14) < dt:
			vfx.ring(c + Vector2(0, 10), 300.0 * (1.0 - k * 0.4), 40.0, Color(0.3, 0.6, 1.0, 0.75), 0.45, 4.0, 0.28)
			vfx.ring(c + Vector2(0, -20), 220.0, 30.0, Color(0.55, 0.8, 1.0, 0.6), 0.4, 3.0, 0.22)
		if randf() < dt * 30.0:
			vfx.embers(c + Vector2(randf_range(-40, 40), 30), Color(1.0, 0.85, 0.5, 0.6), 1, 40.0, 0.9, 5.0, -260.0)
		if float(charge["t"]) >= float(charge["dur"]):
			_samidare_release()
			charge = {}
	# 予約された五月雨の斬撃
	for pc in pending_cuts.duplicate():
		pc["at"] = float(pc["at"]) - dt
		if float(pc["at"]) <= 0.0:
			pending_cuts.erase(pc)
			_samidare_streak(pc)
	for sc in space_cuts.duplicate():
		sc["t"] = float(sc["t"]) + dt
		if sc["kind"] == "line" and not sc.get("closed", false) and float(sc["t"]) >= float(sc["life"]):
			sc["closed"] = true
			_samidare_close(sc)
		if float(sc["t"]) >= float(sc["life"]) + (0.25 if sc["kind"] == "line" else 0.0):
			space_cuts.erase(sc)

func _samidare_release() -> void:
	var p := player
	var w := cur_weapon()
	var base := eff_dmg(w)
	var y: float = float(charge["y"])
	p.face = int(charge["face"])
	p._play("slash", 0.3)
	space_cuts.append({"kind": "line", "y": y, "t": 0.0, "life": 1.5, "seed": randi()})
	flash_screen(Color(0.2, 0.5, 1.0), 0.3)
	shake = maxf(shake, 14.0)
	ca_kick = maxf(ca_kick, 0.03)
	hitstop(0.12)
	vfx.ring(Vector2(p.position.x, y), 10.0, 420.0, Color(0.25, 0.6, 1.0, 0.85), 0.35, 12.0, 0.3)
	vfx.ring(Vector2(p.position.x, y), 6.0, 240.0, Color(0.7, 0.9, 1.0, 0.9), 0.25, 5.0, 0.3)
	var sx := 0.0
	while sx < W:
		vfx.sparks(Vector2(sx, y), Color(0.3, 0.68, 1.0, 1.0), 6, 700.0, 0.55, 3.0, -PI / 2.0, PI, 500.0)
		vfx.sparks(Vector2(sx, y), Color(0.7, 0.9, 1.0, 1.0), 3, 900.0, 0.4, 2.0, PI / 2.0, 1.2, 500.0)
		sx += 110.0
	vfx.embers(Vector2(p.position.x, y), Color(0.3, 0.65, 1.0, 0.7), 18, 300.0, 1.2, 12.0, -60.0, 120.0)
	for e in enemies.duplicate():
		if e.alive and absf(e.center().y - y) <= 120.0 + e.hh * 0.5:
			hit_enemy(e, base * 4.0, w, p, 120.0, 0.0 if p.face > 0 else PI)
	# 五月雨: 細かな斬撃が連なる
	for i in range(9):
		pending_cuts.append({"at": 0.18 + i * 0.09})

func _samidare_streak(pc: Dictionary) -> void:
	var w := cur_weapon()
	var tgt: Enemy = null
	var alive: Array = enemies.filter(func(e): return e.alive)
	if not alive.is_empty():
		tgt = alive[randi() % alive.size()]
	var cpos: Vector2 = tgt.center() if tgt != null else player.center() + Vector2(randf_range(-400, 400), randf_range(-160, 40))
	var ang: float = randf_range(-0.5, 0.5) + (PI if randf() < 0.5 else 0.0) + [0.0, 0.9, -0.9][randi() % 3]
	var d := Vector2.from_angle(ang)
	space_cuts.append({"kind": "streak", "p0": cpos - d * 170.0, "p1": cpos + d * 170.0, "t": 0.0, "life": 0.3})
	vfx.sparks(cpos, Color(0.35, 0.72, 1.0, 1.0), 10, 560.0, 0.35, 2.4, ang, 0.7)
	if tgt != null:
		hit_enemy(tgt, eff_dmg(w) * 0.9, w, player, 90.0, ang)

func _samidare_close(sc: Dictionary) -> void:
	# 断裂が閉じて爆ぜる
	var w := cur_weapon()
	var y: float = sc["y"]
	flash_screen(Color(0.6, 0.75, 1.0), 0.15)
	shake = maxf(shake, 10.0)
	hitstop(0.067)
	var x := 0.0
	while x < W:
		vfx.sparks(Vector2(x, y), Color(0.3, 0.68, 1.0, 1.0), 6, 520.0, 0.5, 2.6, -PI / 2.0, PI, 400.0)
		x += 130.0
	for e in enemies.duplicate():
		if e.alive and absf(e.center().y - y) <= 150.0 + e.hh * 0.5:
			hit_enemy(e, eff_dmg(w) * 2.0, w, player, 260.0, -PI / 2.0)

## 空間の断裂の描画(控えめな色。暗い裂け目 + 細い芯 + ひび)
func _draw_space_cuts(c: CanvasItem) -> void:
	for sc in space_cuts:
		var t: float = sc["t"]
		if sc["kind"] == "streak":
			var k: float = clampf(t / float(sc["life"]), 0.0, 1.0)
			var a: float = 1.0 - k
			c.draw_line(sc["p0"], sc["p1"], Color(0.15, 0.5, 1.0, 0.4 * a), 16.0 * a + 1.0)
			c.draw_line(sc["p0"], sc["p1"], Color(0.8, 0.95, 1.0, 0.95 * a), 3.0 * a + 0.5)
			continue
		var life: float = sc["life"]
		var y: float = sc["y"]
		var open_k: float = clampf(t / 0.12, 0.0, 1.0)             # 一瞬で裂ける
		var close_k: float = clampf((t - (life - 0.3)) / 0.3, 0.0, 1.0)   # 最後に閉じる
		var th: float = 26.0 * open_k * (1.0 - close_k) + 2.0
		var a2: float = 1.0 - close_k * 0.6
		var x0 := -200.0
		var x1: float = W + 200.0
		# 暗い裂け目(レンズ形)
		var pts := PackedVector2Array()
		var n := 24
		for i in range(n + 1):
			var u: float = float(i) / n
			pts.append(Vector2(lerpf(x0, x1, u), y - th * sin(PI * u) * 0.5 - 2.0))
		for i in range(n, -1, -1):
			var u2: float = float(i) / n
			pts.append(Vector2(lerpf(x0, x1, u2), y + th * sin(PI * u2) * 0.5 + 2.0))
		c.draw_colored_polygon(pts, Color(0.04, 0.22, 0.85, 0.55 * a2))
		c.draw_line(Vector2(x0, y), Vector2(x1, y), Color(0.1, 0.4, 1.0, 0.14 * a2), 64.0 * open_k)
		c.draw_line(Vector2(x0, y), Vector2(x1, y), Color(0.15, 0.5, 1.0, 0.28 * a2), 28.0 * open_k)
		c.draw_line(Vector2(x0, y), Vector2(x1, y), Color(0.4, 0.75, 1.0, 0.6 * a2), 10.0)
		c.draw_line(Vector2(x0, y), Vector2(x1, y), Color(0.92, 0.98, 1.0, 0.95 * a2), 3.0)
		# ひび割れ(シード固定)
		var rng := RandomNumberGenerator.new()
		rng.seed = int(sc["seed"])
		var cx := 0.0
		while cx < W:
			var dirv: float = -1.0 if rng.randf() < 0.5 else 1.0
			var ln: float = rng.randf_range(30.0, 110.0) * open_k * (1.0 - close_k * 0.7)
			var kink: float = rng.randf_range(-24.0, 24.0)
			var p0 := Vector2(cx, y)
			var p1 := p0 + Vector2(kink, dirv * ln * 0.5)
			var p2 := p1 + Vector2(-kink * 0.8, dirv * ln * 0.5)
			c.draw_line(p0, p1, Color(0.35, 0.7, 1.0, 0.85 * a2), 3.0)
			c.draw_line(p1, p2, Color(0.5, 0.8, 1.0, 0.6 * a2), 2.0)
			cx += rng.randf_range(40.0, 120.0)

func _refresh_skill_tab() -> void:
	_clear(skill_box)
	var info := RichTextLabel.new()
	info.bbcode_enabled = true
	info.fit_content = true
	info.scroll_active = false
	info.text = "[b]技スロット[/b]  敵を倒すと Drive が貯まり、%d個で解析が完了して技を覚えます(チャンピオン/ブライトは3個分)。覚えた技はここで装備し、戦闘中は [b]1 / 2 / 3[/b] キーで発動します。" % Defs.DRIVE_NEED
	skill_box.add_child(info)
	for i in range(3):
		var sid: String = save["slots"][i]
		var txt := "[b]スロット%d[/b]  " % (i + 1)
		if sid == "":
			txt += "[color=#666]― 空 ―[/color]"
		else:
			var sk: Dictionary = Defs.SKILLS[sid]
			txt += "[color=#%s]%s[/color]  [color=#aaa]CT %ds ― %s[/color]" % [(sk["col"] as Color).to_html(false), sk["name"], int(sk["cd"]), sk["desc"]]
		var idx := i
		_row(skill_box, txt, [{"text": "切替 ▶", "disabled": save["skills"].is_empty(), "fn": func():
			var opts: Array = [""]
			opts.append_array(save["skills"])
			var cur: int = opts.find(save["slots"][idx])
			var nxt: String = opts[(cur + 1) % opts.size()]
			var other: int = save["slots"].find(nxt)
			if nxt != "" and other >= 0:
				save["slots"][other] = save["slots"][idx]
			save["slots"][idx] = nxt
			save_game()
			refresh_forge()}])
	var prog := "\n[b]Drive 解析の進行[/b]\n"
	for sid in Defs.SKILL_ORDER:
		var sk2: Dictionary = Defs.SKILLS[sid]
		var n: int = int(save["drive"].get(sk2["src"], 0))
		var known: bool = save["skills"].has(sid)
		prog += "  %s ← %s:  %s\n" % [("[color=#%s]%s[/color]" % [(sk2["col"] as Color).to_html(false), sk2["name"]]) if known else "[color=#666]？？？[/color]", Defs.ENEMIES[sk2["src"]]["name"], "[color=#8f8]解析済[/color]" if known else "%d / %d" % [mini(n, int(sk2.get("need", Defs.DRIVE_NEED))), int(sk2.get("need", Defs.DRIVE_NEED))]]
	var pl := RichTextLabel.new()
	pl.bbcode_enabled = true
	pl.fit_content = true
	pl.scroll_active = false
	pl.text = prog
	skill_box.add_child(pl)

func refresh_forge() -> void:
	var sv := {}
	for sc in tabs.get_children():
		sv[sc] = sc.scroll_vertical
	_refresh_forge_body()
	_refresh_build_tabs()
	_refresh_skill_tab()
	_refresh_atlas_tab()
	_refresh_variant_tab()
	await get_tree().process_frame
	await get_tree().process_frame
	for sc in sv:
		sc.scroll_vertical = sv[sc]

func _refresh_build_tabs() -> void:
	# ---- ビルド(装備スロット + セット効果 + 所持防具) ----
	_clear(build_box)
	var head := "[b]現在のビルド[/b]\n"
	for slot in Defs.SLOTS:
		var g := gear_by_id(int(save["equip"].get(slot, 0)))
		head += "  [color=#888]%s[/color]  %s\n" % [Defs.SLOT_NAME[slot], ("[color=#%s]%s[/color]" % [(Defs.SETS[g["set"]]["col"] as Color).to_html(false), g["name"]]) if not g.is_empty() else "[color=#555]―[/color]"]
	head += "\n[b]合計ステータス[/b]  "
	var stats: Array = []
	for k in bs:
		if float(bs[k]) != 0.0:
			stats.append(stat_text(k, float(bs[k])))
	head += "   ".join(stats) if not stats.is_empty() else "なし"
	head += "\n\n[b]セット効果[/b]\n"
	for sid in Defs.SETS:
		var st: Dictionary = Defs.SETS[sid]
		var n: int = int(set_cnt.get(sid, 0))
		var c2 := (st["col"] as Color).to_html(false)
		head += "[color=#%s][b]%s[/b] %d/4[/color]\n   %s %s\n   %s %s\n" % [c2, st["name"], n,
			"[color=#7fff9f]●2[/color]" if n >= 2 else "[color=#666]○2[/color]", st["b2t"],
			"[color=#7fff9f]●4[/color]" if n >= 4 else "[color=#666]○4[/color]", st["b4t"]]
	_row(build_box, head, [])
	var slot_btns: Array = []
	for slot in Defs.SLOTS:
		if save["equip"].has(slot):
			slot_btns.append({"text": "%sを外す" % Defs.SLOT_NAME[slot], "fn": unequip_slot.bind(slot)})
	if not slot_btns.is_empty():
		_row(build_box, "[color=#888]装備を外す[/color]", slot_btns)
	var lbl := Label.new()
	lbl.text = "― 所持防具 ―"
	build_box.add_child(lbl)
	if save["gear"].is_empty():
		var none := Label.new()
		none.text = "防具が無い。「防具製作」タブで素材を大量に注いで作ろう"
		none.modulate = Color(1, 1, 1, 0.6)
		build_box.add_child(none)
	for g2 in save["gear"]:
		var eqs := ""
		for k in save["equip"]:
			if int(save["equip"][k]) == int(g2["id"]):
				eqs = Defs.SLOT_NAME[k]
		var txt := gear_text(g2) + ("   [color=#7fff9f][%s 装備中][/color]" % eqs if eqs != "" else "") + "\n再錬成: " + cost_text(reroll_cost(g2))
		var btns: Array = []
		if g2["cls"] == "charm":
			btns.append({"text": "護符Ⅰに装備", "fn": equip_gear.bind(int(g2["id"]), "charm_a")})
			btns.append({"text": "護符Ⅱに装備", "fn": equip_gear.bind(int(g2["id"]), "charm_b")})
		else:
			btns.append({"text": "装備", "disabled": eqs != "", "fn": equip_gear.bind(int(g2["id"]), g2["cls"])})
		btns.append({"text": "再錬成", "disabled": not can_afford(reroll_cost(g2)), "fn": reroll_gear.bind(int(g2["id"]))})
		btns.append({"text": "分解", "fn": dismantle_gear.bind(int(g2["id"]))})
		_row(build_box, txt, btns)
	# ---- 防具製作 ----
	_clear(gcraft_box)
	var note2 := Label.new()
	note2.text = "同じセットを2つ/4つ揃えるとボーナス。アフィックスは製作時にランダム、再錬成で振り直せる(素材を大量消費)"
	note2.modulate = Color(1, 1, 1, 0.6)
	gcraft_box.add_child(note2)
	for sid in Defs.SETS:
		var st2: Dictionary = Defs.SETS[sid]
		for cls in ["head", "body", "charm"]:
			var cost := Defs.gear_cost(sid, cls)
			var nm: String = st2["names"][cls]
			var tx := "[color=#%s][b]%s[/b][/color]  [color=#888]%s Tier%d[/color]\n%s" % [(st2["col"] as Color).to_html(false), nm, st2["name"], int(st2["tier"]), cost_text(cost)]
			_row(gcraft_box, tx, [{"text": "製作", "disabled": not can_afford(cost), "fn": craft_gear.bind(sid, cls)}])
	# ---- 錬成 ----
	_clear(tm_box)
	var note3 := Label.new()
	note3.text = "素材を大量に消費してレア素材を生み出す(大成功で出力2倍)。レア素材は敵からのドロップでも手に入る"
	note3.modulate = Color(1, 1, 1, 0.6)
	tm_box.add_child(note3)
	for rec in Defs.TRANSMUTES:
		var om: Dictionary = Defs.MATS[rec["out"]]
		var tx2 := "[color=#%s][b]%s x%d[/b][/color]  [color=#888]大成功 %d%%[/color]\n%s" % [(om["col"] as Color).to_html(false), om["name"], int(rec["n"]), int(float(rec["crit"]) * 100), cost_text(rec["cost"])]
		var mx := 0
		var tmp := {}
		for m2 in rec["cost"]:
			var q: int = mat(m2) / maxi(1, int(rec["cost"][m2]))
			mx = q if mx == 0 and tmp.is_empty() else mini(mx, q)
			tmp[m2] = 1
		_row(tm_box, tx2, [
			{"text": "錬成 x1", "disabled": not can_afford(rec["cost"]), "fn": transmute.bind(rec, 1)},
			{"text": "錬成 x10", "disabled": mx < 10, "fn": transmute.bind(rec, 10)},
			{"text": "錬成 MAX", "disabled": mx < 1, "fn": transmute.bind(rec, maxi(1, mx))},
		])

func _refresh_forge_body() -> void:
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
	save["mats"] = {"scrap": 60000, "bone": 30000, "soul": 15000, "nectar": 12000, "core": 400, "void": 40}
	var asets: Array = (OS.get_environment("AT_SET") if OS.get_environment("AT_SET") != "" else "nectar").split(",")
	for cls in ["head", "body", "charm", "charm"]:
		var gg := make_gear(asets[0], cls)
		save["gear"].append(gg)
	equip_gear(int(save["gear"][0]["id"]), "head")
	equip_gear(int(save["gear"][1]["id"]), "body")
	equip_gear(int(save["gear"][2]["id"]), "charm_a")
	equip_gear(int(save["gear"][3]["id"]), "charm_b")
	transmute(Defs.TRANSMUTES[2], 2)
	save["best"] = 5
	if OS.get_environment("AT_MK") != "":
		var wv: Dictionary = save["weapons"][0]
		wv["mk"] = int(OS.get_environment("AT_MK"))
		wv["elem"] = "poison" if OS.get_environment("AT_ELEM") == "poison" else "burn"
	if OS.get_environment("AT_TOWER") != "":
		tower_check.button_pressed = true
		save["tower_tier"] = 1
		atlas_feed("scrap", 20000)
		atlas_feed("core", 300)
	if OS.get_environment("AT_SKILLS") != "":
		save["skills"] = Defs.SKILL_ORDER.duplicate()
		save["slots"] = ["whirl", "shadow", "quake"] if OS.get_environment("AT_SKILLS") == "1" else (["samidare", "", ""] if OS.get_environment("AT_SKILLS") == "3" else ["beam", "bloom", "shadow"])
		save["drive"] = {"grunt": 4, "spider": 10}
	refresh_forge()
	await shot("1_forge")
	craft(Defs.RECIPES[3])   # 骨喰みの大鎌
	enhance(10)
	if OS.get_environment("AT_WEAPON") != "":
		craft(Defs.RECIPES[int(OS.get_environment("AT_WEAPON"))])
	log.store_line("weapon: %s" % weapon_text(cur_weapon()))
	log.store_line("mats after craft: %s" % str(save["mats"]))
	force_style = OS.get_environment("AT_STYLE")
	start_run(int(OS.get_environment("AT_FLOOR")) if OS.get_environment("AT_FLOOR") != "" else 1)
	player.auto = true
	if OS.get_environment("AT_BOSS") != "":
		for nid in nodes:
			if nodes[nid]["boss"]:
				enter_node(int(nid), -1)
				break
	if OS.get_environment("AT_BOSS") != "" and boss_ref != null:
		boss_ref.position.x = player.position.x + 500.0
		boss_ref.aggro = true
		boss_ref.max_hp *= 12.0
		boss_ref.hp = boss_ref.max_hp * (0.45 if OS.get_environment("AT_P2") != "" else 1.0)
		player.max_hp = 99999.0
		player.hp = 99999.0
	base_ts = float(OS.get_environment("AT_SPEED")) if OS.get_environment("AT_SPEED") != "" else 3.0
	Engine.time_scale = base_ts
	var t0 := Time.get_ticks_msec()
	var next_shot := 3.0
	var n := 0
	var bad := 0
	var rooms := 0
	var last_node := -1
	var last_pat := ""
	var budget := int(OS.get_environment("AT_MS")) if OS.get_environment("AT_MS") != "" else 100000
	while state == "play" and Time.get_ticks_msec() - t0 < budget:
		await get_tree().process_frame
		if player.visible and not player.dead and player.spr.modulate.a < 0.5 and player.iframes <= 0.0:
			bad += 1
		if cur_node != last_node:
			last_node = cur_node
			rooms += 1
			var nn: Dictionary = nodes[cur_node]
			log.store_line("room %d: layer %d style %s diff %s/%s W %d H %d doors %d plats %d hazards %d chests %d" % [rooms, nn["layer"], nn["style"], nn["diff"], nn["real"], W, H, doors.size(), platforms.size(), hazards.size(), chests.size()])
			await shot("room_%02d_%s" % [rooms, nn["style"]])
			if OS.get_environment("AT_SKILLS") == "3" and rooms == 1:
				player.auto = false
				use_skill(0)
				await get_tree().create_timer(0.3, true, false, true).timeout
				await shot("samidare_charge")
				await get_tree().create_timer(0.75, true, false, true).timeout
				await shot("samidare_cut")
				await get_tree().create_timer(0.9, true, false, true).timeout
				await shot("samidare_end")
				player.auto = true
			if rooms == 3:
				map_open = true
				map_view.visible = true
				map_view.queue_redraw()
				await shot("map")
				map_open = false
				map_view.visible = false
		if boss_ref != null and boss_ref.alive and boss_ref.state == "atk" and boss_ref.atk_kind == "pat" and (boss_ref.bt > 0.9 or (boss_ref.bs == 1 and boss_ref.bt > 0.25)) and boss_ref.bp != last_pat:
			last_pat = boss_ref.bp
			log.store_line("boss pat %s p2=%s hp=%d" % [boss_ref.bp, str(boss_ref.phase2), int(boss_ref.hp)])
			await shot("boss_%s_%d" % [boss_ref.bp, n])
			n += 1
		if boss_ref != null and boss_ref.state != "atk":
			last_pat = ""
		if OS.get_environment("AT_TRACE") != "" and Engine.get_process_frames() % 90 == 0:
			var tg2 = nearest_enemy(player.position)
			log.store_line("trace p=(%d,%d) v=(%d,%d) blk=%s gnd=%s en=%d tgt=%s" % [player.position.x, player.position.y, player.vel.x, player.vel.y, str(player.blocked_x), str(player.on_ground), enemies.size(), str(tg2.position) if tg2 != null else "-"])
		# ボット: 敵が残る間は戦い、扉が開いたら適当な扉へ(テスト用に直接移動)
		if doors_open and not player.dead and not doors.is_empty():
			var d: Dictionary = doors[randi() % doors.size()]
			player.position = Vector2(d["x"], d["y"])
			auto_enter = true
		if room_t > 40.0 and not enemies.is_empty() and not player.dead:
			var tg = nearest_enemy(player.position)
			if tg != null:
				player.position = Vector2(tg.position.x - 80.0, tg.position.y)
		if player.dead:
			break
		base_ts = 1.0
	Engine.time_scale = 1.0
	log.store_line("floor %d kills %d hp %d time %d state %s transparent_frames %d" % [floor_no, kills, int(player.hp), int(run_time), state, bad])
	log.store_line("run gain: %s" % str(run_gain))
	await shot("4_end")
	log.close()
	get_tree().quit()
