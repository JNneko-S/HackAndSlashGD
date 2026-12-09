class_name Player
extends Node2D
## 操作キャラ(Reaper) 横スクロール
## A/D 移動 / W・↑・Space ジャンプ(2段) / S・↓ 足場をすり抜け / 左クリック or J 攻撃(マウス方向) / Shift ダッシュ
## ダッシュ中に攻撃=ダッシュ攻撃 / 空中で攻撃=ジャンプ攻撃 / 空中でS+攻撃=急降下攻撃

const GRAVITY := 2400.0
const JUMP_V := -900.0
const JUMP2_V := -820.0
const RUN := 300.0

var main
var hp: float = 120.0
var max_hp: float = 120.0
var vel := Vector2.ZERO
var body: Node2D
var spr: AnimatedSprite2D
var face: int = 1
var on_ground := true
var jumps_left: int = 2
var drop_t: float = 0.0
var coyote: float = 0.0
var jump_prev := false
var iframes: float = 0.0
var dash_t: float = 0.0
var dash_cd: float = 0.0
var dash_dir: int = 1
var atk_t: float = -1.0
var atk_dur: float = 0.5
var atk_cd: float = 0.0
var atk_aim: float = 0.0
var atk_hit := false
var hurt_t: float = 0.0
var flash: float = 0.0
var dead := false
var auto := false
var cur_an := ""
var body_scale: float = 3.0
var knock_x: float = 0.0
# アクション拡張
var atk_mode := "normal"      # normal | air | dash | plunge
var dash_atk := false
var da_t: float = 0.0
var da_hit := false
var plunging := false
var air_atk_used := false
var ghost_t: float = 0.0
var was_dash := false
var blocked_x := false
const PHW := 16.0
const PBH := 82.0
var dash_x0: float = 0.0
var counter_cd: float = 0.0
var parry_t: float = 0.0       # パリィ受付(残り秒)
var parry_cd: float = 0.0
var riposte_t: float = 0.0     # パリィ成功後の反撃強化(残り秒)
var ghost_a_t: float = 0.0
var skill_prev := [false, false, false]

func setup(m) -> void:
	main = m
	body = Node2D.new()
	add_child(body)
	spr = AnimatedSprite2D.new()
	spr.sprite_frames = Defs.make_frames(Defs.PLAYER["anims"])
	var cell: Vector2 = Defs.PLAYER["cell"]
	var anc: Vector2 = Defs.PLAYER["anchor"]
	spr.offset = Vector2(cell.x / 2.0 - anc.x, cell.y / 2.0 - anc.y)
	body_scale = Defs.PLAYER["scale"]
	body.scale = Vector2(body_scale, body_scale)
	body.add_child(spr)
	spr.material = Tiles.sprite_mat(2.0)
	_play("idle")

func center() -> Vector2:
	return position + Vector2(0, -40)

func _draw() -> void:
	# 足元の影(常に地面 y=0 に落とす簡易表現)
	var fy: float = main.floor_y_below(position.x, position.y) if main != null else 0.0
	var h: float = clampf(fy - position.y, 0.0, 400.0)
	var sy: float = fy - position.y
	draw_set_transform(Vector2(0, sy), 0.0, Vector2(1.0, 0.3))
	draw_circle(Vector2.ZERO, 26.0 * (1.0 - h / 900.0), Color(0, 0, 0, 0.4))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _play(an: String, scale_to: float = 0.0) -> void:
	cur_an = an
	spr.play(an)
	if scale_to > 0.0:
		spr.speed_scale = Defs.anim_len(spr.sprite_frames, an) / scale_to
	else:
		spr.speed_scale = 1.0

func _key(k: int) -> bool:
	return Input.is_key_pressed(k)

func apply_build() -> void:
	var bs: Dictionary = main.bs
	var ratio: float = hp / max_hp if max_hp > 0.0 else 1.0
	max_hp = (120.0 + float(bs["hp_flat"])) * (1.0 + float(bs["hp"]))
	hp = clampf(max_hp * ratio, 1.0, max_hp)

func reset_state() -> void:
	plunging = false
	dash_atk = false
	was_dash = false
	air_atk_used = false
	apply_build()
	hp = max_hp
	dead = false
	iframes = 1.0
	atk_t = -1.0
	dash_t = 0.0
	vel = Vector2.ZERO
	knock_x = 0.0
	on_ground = true
	jumps_left = 2
	modulate = Color.WHITE
	spr.modulate = Color.WHITE
	_play("idle")

func tick(dt: float) -> void:
	if dead:
		return
	iframes = maxf(0.0, iframes - dt)
	dash_cd -= dt
	atk_cd -= dt
	counter_cd -= dt
	parry_t -= dt
	parry_cd -= dt
	riposte_t -= dt
	ghost_a_t -= dt
	hurt_t -= dt
	flash -= dt
	drop_t -= dt
	ghost_t -= dt
	var wp: Dictionary = main.cur_weapon()
	var wt: Dictionary = Defs.WTYPES[wp["type"]]
	var bs: Dictionary = main.bs

	var dirx := 0.0
	var want_atk := false
	var want_dash := false
	var want_jump := false
	var want_down := false
	var aim_pt: Vector2 = get_global_mouse_position()
	if auto:
		var tgt = main.nearest_enemy(position)
		if tgt != null:
			var to: Vector2 = tgt.center() - center()
			aim_pt = tgt.center()
			if to.length() < 260.0 and randf() < 0.05:
				main.use_skill(randi() % 3)
			var rng: float = float(wt["rng"]) if wp["type"] != "hammer" else 100.0
			if absf(to.x) > rng * 0.65:
				dirx = signf(to.x)
				if absf(to.x) > 220.0 and absf(to.x) < 480.0 and absf(to.y) < 120.0:
					want_dash = true
					want_atk = true
			else:
				want_atk = true
			want_jump = (to.y < -150.0 or (blocked_x and on_ground)) and jump_prev == false
			if to.y > 100.0:
				want_down = true
				if on_ground and position.y < -1.0:
					if main.standing_on_solid(position):
						dirx = main.solid_edge_dir(position)   # 固体の足場は降りられないので端から歩いて降りる
						want_atk = false
					else:
						want_jump = true
		elif main.doors_open and not main.doors.is_empty():
			dirx = signf(float(main.doors[0]["x"]) - position.x)
	else:
		dirx = float(_key(KEY_D) or _key(KEY_RIGHT)) - float(_key(KEY_A) or _key(KEY_LEFT))
		want_jump = _key(KEY_W) or _key(KEY_UP) or _key(KEY_SPACE)
		want_down = _key(KEY_S) or _key(KEY_DOWN)
		want_atk = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or _key(KEY_J)
		want_dash = _key(KEY_SHIFT) or _key(KEY_K)
		for si in range(3):
			var kd: bool = _key(KEY_1 + si)
			if kd and not skill_prev[si]:
				main.use_skill(si)
			skill_prev[si] = kd
		if (Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) or _key(KEY_L) or _key(KEY_Q)) and parry_cd <= 0.0 and dash_t <= 0.0:
			parry_t = 0.2
			parry_cd = 0.55
			main.vfx.ring(position + Vector2(face * 34.0, -60.0), 6.0, 64.0, Color(1, 1, 1, 0.8), 0.2, 4.0)

	if main.charging():
		dirx = 0.0
		want_atk = false
		want_dash = false
		want_jump = false
		want_down = false
	if auto and blocked_x and absf(dirx) > 0.1:
		# ボット: 壁に当たったら跳び、頂点で2段ジャンプ
		if on_ground and not jump_prev:
			want_jump = true
		elif not on_ground and vel.y > -150.0 and jumps_left > 0 and not jump_prev:
			want_jump = true
	# ---- ジャンプ(押した瞬間のみ) ----
	var jump_press: bool = want_jump and not jump_prev
	jump_prev = want_jump
	if on_ground:
		coyote = 0.1
		jumps_left = 2
		air_atk_used = false
	else:
		coyote -= dt
	if jump_press and not plunging:
		if want_down and on_ground and position.y < -1.0 and not main.standing_on_solid(position):
			drop_t = 0.25
		elif coyote > 0.0 or jumps_left > 0:
			var first: bool = coyote > 0.0 and jumps_left == 2
			vel.y = JUMP_V if first else JUMP2_V
			jumps_left = 1 if first else 0
			coyote = 0.0
			on_ground = false
			main.vfx.dust(position, 4)
			if not first:
				main.puff(position)
				main.vfx.ring(position + Vector2(0, -6), 8.0, 70.0, Vfx.hdr(main.build_col, 2.0), 0.3, 5.0, 0.3)

	# ---- ダッシュ(攻撃をキャンセル) ----
	if want_dash and dash_cd <= 0.0 and dash_t <= 0.0:
		dash_t = 0.2
		dash_cd = 0.8 * (1.0 - minf(0.6, float(bs["dash_cd"])))
		iframes = maxf(iframes, 0.3)
		dash_dir = int(signf(dirx)) if absf(dirx) > 0.1 else face
		dash_x0 = position.x
		dash_atk = false
		plunging = false
		atk_t = -1.0
		face = dash_dir
		_play("dash", 0.2)
		main.puff(position)
		main.vfx.dash_fx(position, dash_dir, main.build_col)
		main.ca_kick = maxf(main.ca_kick, 0.014)

	# ---- ダッシュ攻撃(ダッシュ中に攻撃) ----
	if dash_t > 0.0 and want_atk and not dash_atk:
		dash_atk = true
		da_t = 0.0
		da_hit = false
		dash_t = 0.32
		iframes = maxf(iframes, 0.4)
		atk_t = -1.0
		atk_cd = 0.42
		_play(String(wt["anim"]), 0.3)

	# ---- 水平移動 ----
	var run: float = RUN * (1.0 + float(bs["spd"]))
	var move_scale := 1.0
	if atk_t >= 0.0:
		move_scale = 0.45
	if plunging:
		move_scale = 0.25
	knock_x = move_toward(knock_x, 0.0, 1800.0 * dt)
	if dash_t > 0.0:
		dash_t -= dt
		was_dash = true
		vel.x = dash_dir * (1050.0 if dash_atk else 820.0)
		vel.y = 0.0
		if dash_atk:
			da_t += dt
			if not da_hit and da_t >= 0.07:
				da_hit = true
				main.player_attack(self, 0.0 if dash_dir > 0 else PI, wp, "dash")
		if ghost_t <= 0.0:
			ghost_t = 0.03
			main.vfx.ghost(spr, position, body.scale, Vfx.hdr(main.build_col, 1.9), 0.32)
	else:
		vel.x = dirx * run * move_scale + knock_x
		if plunging:
			vel.y = 1500.0
		else:
			vel.y = minf(vel.y + GRAVITY * dt, 1500.0)
		if was_dash:
			was_dash = false
			main.on_dash_end(dash_x0, position.x)
	if ghost_a_t > 0.0 and ghost_t <= 0.0:
		# 技の残像(透明度 20〜40%、通常は白・燃焼ビルドは赤)
		ghost_t = 0.045
		var gc := Color(1.0, 0.3, 0.25, 0.32) if main.has_set("nectar", 4) else Color(1, 1, 1, 0.28)
		main.vfx.ghost(spr, position, body.scale, gc, 0.28)
	if plunging and ghost_t <= 0.0:
		ghost_t = 0.03
		main.vfx.ghost(spr, position, body.scale, Vfx.hdr(main.build_col, 1.9), 0.25)
	if dash_t <= 0.0 and dash_atk:
		dash_atk = false

	# ---- 攻撃 ----
	if atk_t >= 0.0:
		atk_t += dt
		if not atk_hit and atk_t >= atk_dur * float(wt["hit"]):
			atk_hit = true
			main.player_attack(self, atk_aim, wp, atk_mode)
		if atk_t >= atk_dur:
			atk_t = -1.0
	elif want_atk and atk_cd <= 0.0 and dash_t <= 0.0:
		atk_dur = float(wt["cd"]) / (float(wp["spd"]) * (1.0 + float(bs["aspd"])))
		atk_aim = (aim_pt - center()).angle()
		if absf(cos(atk_aim)) > 0.1:
			face = 1 if cos(atk_aim) > 0 else -1
		if not on_ground and want_down:
			# 急降下攻撃: 真下へ叩きつけ、着地で範囲衝撃波
			plunging = true
			atk_cd = 0.3
			atk_mode = "plunge"
			vel.y = 1500.0
			_play("smash", 0.5)
			main.vfx.ring(position + Vector2(0, -50), 10.0, 90.0, Vfx.hdr(main.build_col, 2.2), 0.25, 5.0)
		else:
			atk_mode = "normal" if on_ground else "air"
			if not on_ground:
				atk_dur *= 0.85
				if not air_atk_used:
					air_atk_used = true
					vel.y = minf(vel.y, -260.0)   # 空中攻撃で少し浮く
			atk_cd = atk_dur
			ghost_a_t = atk_dur
			atk_t = 0.0
			atk_hit = false
			_play(String(wt["anim"]), atk_dur * 1.05)

	# ---- 移動・当たり ----
	var prev_y := position.y
	var was_air := not on_ground
	# 横移動(洞窟の固体タイルに当たったら止まる。1タイル程度の段差は自動で登る)
	var px0 := position.x
	blocked_x = false
	position.x += vel.x * dt
	position.x = clampf(position.x, 30.0, main.W - 30.0)
	if main.box_solid(position.x, position.y, PHW, PBH) and not main.box_solid(px0, position.y, PHW, PBH):
		var stepped := false
		if on_ground and vel.y >= 0.0:
			for st in [14.0, 28.0, 42.0, 52.0]:
				if not main.box_solid(position.x, position.y - st, PHW, PBH):
					var ny: float = position.y - st
					for pf in main.platforms:
						if position.x >= pf["x"] - 6.0 and position.x <= pf["x"] + pf["w"] + 6.0 and pf["y"] >= ny - 2.0 and pf["y"] <= position.y - 1.0:
							ny = pf["y"]
					position.y = ny
					prev_y = ny
					stepped = true
					break
		if not stepped:
			var n := 0
			while main.box_solid(position.x, position.y, PHW, PBH) and n < 300:
				position.x = move_toward(position.x, px0, 2.0)
				n += 1
			blocked_x = true
			vel.x = 0.0
			knock_x = 0.0
	var py1 := position.y
	position.y += vel.y * dt
	position.y = maxf(position.y, -main.H + 24.0)
	if vel.y < 0.0 and main.box_solid(position.x, position.y, PHW, PBH):
		var n2 := 0
		while main.box_solid(position.x, position.y, PHW, PBH) and n2 < 300:
			position.y = move_toward(position.y, py1, 2.0)
			n2 += 1
		vel.y = 0.0
	on_ground = false
	if position.y >= 0.0:
		position.y = 0.0
		vel.y = 0.0
		on_ground = true
	elif vel.y >= 0.0:
		for pf in main.platforms:
			if drop_t > 0.0 and not pf.get("solid", false):
				continue
			if position.x >= pf["x"] - 10.0 and position.x <= pf["x"] + pf["w"] + 10.0 and prev_y <= pf["y"] + 2.0 and position.y >= pf["y"]:
				position.y = pf["y"]
				vel.y = 0.0
				on_ground = true
				break
	if on_ground and was_air:
		if plunging:
			plunging = false
			atk_t = -1.0
			main.player_attack(self, PI / 2.0, wp, "plunge")
			_play("idle")
		else:
			main.vfx.dust(position, 3, Color(0.8, 0.75, 0.65), 18.0)

	if absf(dirx) > 0.1 and atk_t < 0.0 and dash_t <= 0.0:
		face = 1 if dirx > 0 else -1

	# ---- アニメ ----
	if dash_t <= 0.0 and atk_t < 0.0 and not plunging:
		var an := "idle"
		if hurt_t > 0.0:
			an = "hurt"
		elif not on_ground:
			an = "jump" if vel.y < 0.0 else "fall"
		elif absf(dirx) > 0.1:
			an = "run"
		if an != cur_an:
			_play(an)

	body.scale = Vector2(face * body_scale, body_scale)
	var col := Color.WHITE
	if flash > 0.0:
		col = Color(2.5, 2.5, 2.5)
	if iframes > 0.0 and int(iframes * 24.0) % 2 == 0:
		col.a = 0.6
	spr.modulate = col
	queue_redraw()

func hurt(dmg: float, src: String, from_x: float = 1e9) -> void:
	if dead or iframes > 0.0:
		return
	if parry_t > 0.0 and src != "trap":
		_parry_success(from_x)
		return
	dmg *= 1.0 - minf(0.7, float(main.bs["dr"]))
	hp -= dmg
	iframes = 0.6
	flash = 0.12
	hurt_t = 0.22
	plunging = false
	if from_x < 1e8:
		knock_x = signf(position.x - from_x) * 380.0
		if on_ground:
			vel.y = -330.0
			on_ground = false
	main.pop(position + Vector2(0, -130), str(int(dmg)), Color(1.0, 0.35, 0.35))
	main.shake = maxf(main.shake, 7.0)
	main.ca_kick = maxf(main.ca_kick, 0.035)
	main.flash_screen(Color(1.0, 0.15, 0.1), 0.35)
	main.hitstop(0.08)
	main.vfx.sparks(center(), Vfx.hdr(Color("ff4a3a"), 2.0), 12, 520.0, 0.4, 2.5)
	main.vfx.orb(center(), 90.0, Vfx.hdr(Color("ff3a2a"), 2.0), 0.3)
	main.on_player_hurt()
	if hp <= 0.0:
		hp = 0.0
		dead = true
		spr.modulate = Color.WHITE
		_play("death")
		main.on_player_dead(src)

## パリィ成功: 被弾を無効化し、周囲を弾き、短時間の反撃強化を得る
func _parry_success(from_x: float) -> void:
	parry_t = 0.0
	parry_cd = 0.0
	iframes = 0.45
	riposte_t = 1.6
	main.hitstop(0.067)
	main.shake = maxf(main.shake, 8.0)
	main.ca_kick = maxf(main.ca_kick, 0.02)
	main.pop(position + Vector2(0, -150), "PARRY!", Color(1.0, 0.95, 0.6))
	main.vfx.ring(center(), 10.0, 150.0, Color(1.6, 1.6, 1.8), 0.3, 6.0)
	main.vfx.sparks(center(), Color(1.6, 1.6, 1.8), 14, 520.0, 0.35, 2.0)
	var wp: Dictionary = main.cur_weapon()
	for e in main.enemies.duplicate():
		if e.alive and e.center().distance_to(center()) < 200.0:
			main.hit_enemy(e, main.eff_dmg(wp) * 0.8, wp, self, 520.0, 0.0 if e.position.x > position.x else PI)
