class_name Player
extends Node2D
## 操作キャラ(Reaper) 横スクロール
## A/D 移動 / W・↑・Space ジャンプ(2段) / S・↓ 足場をすり抜け / 左クリック or J 攻撃(マウス方向) / Shift ダッシュ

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
	_play("idle")

func center() -> Vector2:
	return position + Vector2(0, -40)

func _draw() -> void:
	# 足元の影と光(地面からの高さで薄く)
	var h: float = clampf(-position.y, 0.0, 400.0)
	var sy: float = -position.y
	draw_set_transform(Vector2(0, sy), 0.0, Vector2(1.0, 0.3))
	draw_circle(Vector2.ZERO, 26.0 * (1.0 - h / 900.0), Color(0, 0, 0, 0.4))
	# 注: 影は常に y=0 (地面) に落とす。足場上では足場の高さに落ちない簡易表現
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	draw_circle(Vector2(0, -40), 80.0, Color(1.0, 0.85, 0.6, 0.07))
	draw_circle(Vector2(0, -40), 50.0, Color(1.0, 0.85, 0.6, 0.08))

func _play(an: String, scale_to: float = 0.0) -> void:
	cur_an = an
	spr.play(an)
	if scale_to > 0.0:
		spr.speed_scale = Defs.anim_len(spr.sprite_frames, an) / scale_to
	else:
		spr.speed_scale = 1.0

func _key(k: int) -> bool:
	return Input.is_key_pressed(k)

func reset_state() -> void:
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
	hurt_t -= dt
	flash -= dt
	drop_t -= dt
	var wp: Dictionary = main.cur_weapon()
	var wt: Dictionary = Defs.WTYPES[wp["type"]]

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
			var rng: float = float(wt["rng"]) if wp["type"] != "hammer" else 100.0
			if absf(to.x) > rng * 0.65:
				dirx = signf(to.x)
			else:
				want_atk = true
			want_jump = to.y < -150.0 and jump_prev == false
		elif main.portal_on:
			dirx = signf(main.portal_pos().x - position.x)
	else:
		dirx = float(_key(KEY_D) or _key(KEY_RIGHT)) - float(_key(KEY_A) or _key(KEY_LEFT))
		want_jump = _key(KEY_W) or _key(KEY_UP) or _key(KEY_SPACE)
		want_down = _key(KEY_S) or _key(KEY_DOWN)
		want_atk = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or _key(KEY_J)
		want_dash = _key(KEY_SHIFT) or _key(KEY_K)

	# ---- ジャンプ(押した瞬間のみ) ----
	var jump_press: bool = want_jump and not jump_prev
	jump_prev = want_jump
	if on_ground:
		coyote = 0.1
		jumps_left = 2
	else:
		coyote -= dt
	if jump_press:
		if want_down and on_ground and position.y < -1.0:
			drop_t = 0.25
		elif coyote > 0.0 or jumps_left > 0:
			var first: bool = coyote > 0.0 and jumps_left == 2
			vel.y = JUMP_V if first else JUMP2_V
			jumps_left = 1 if first else 0
			coyote = 0.0
			on_ground = false
			if not first:
				main.puff(position)

	# ---- ダッシュ(攻撃をキャンセル) ----
	if want_dash and dash_cd <= 0.0 and dash_t <= 0.0:
		dash_t = 0.2
		dash_cd = 0.8
		iframes = maxf(iframes, 0.3)
		dash_dir = int(signf(dirx)) if absf(dirx) > 0.1 else face
		atk_t = -1.0
		face = dash_dir
		_play("dash", 0.2)
		main.puff(position)

	# ---- 水平移動 ----
	var move_scale := 1.0
	if atk_t >= 0.0:
		move_scale = 0.45
	knock_x = move_toward(knock_x, 0.0, 1800.0 * dt)
	if dash_t > 0.0:
		dash_t -= dt
		vel.x = dash_dir * 820.0
		vel.y = 0.0
	else:
		vel.x = dirx * RUN * move_scale + knock_x
		vel.y = minf(vel.y + GRAVITY * dt, 1500.0)

	# ---- 攻撃 ----
	if atk_t >= 0.0:
		atk_t += dt
		if not atk_hit and atk_t >= atk_dur * float(wt["hit"]):
			atk_hit = true
			main.player_attack(self, atk_aim, wp)
		if atk_t >= atk_dur:
			atk_t = -1.0
	elif want_atk and atk_cd <= 0.0 and dash_t <= 0.0:
		atk_dur = float(wt["cd"]) / float(wp["spd"])
		atk_cd = atk_dur
		atk_t = 0.0
		atk_hit = false
		atk_aim = (aim_pt - center()).angle()
		if absf(cos(atk_aim)) > 0.1:
			face = 1 if cos(atk_aim) > 0 else -1
		_play(String(wt["anim"]), atk_dur * 1.05)

	# ---- 移動・当たり ----
	var prev_y := position.y
	position += vel * dt
	position.x = clampf(position.x, 30.0, main.W - 30.0)
	on_ground = false
	if position.y >= 0.0:
		position.y = 0.0
		vel.y = 0.0
		on_ground = true
	elif vel.y >= 0.0 and drop_t <= 0.0:
		for pf in main.platforms:
			if position.x >= pf["x"] - 10.0 and position.x <= pf["x"] + pf["w"] + 10.0 and prev_y <= pf["y"] + 2.0 and position.y >= pf["y"]:
				position.y = pf["y"]
				vel.y = 0.0
				on_ground = true
				break

	if absf(dirx) > 0.1 and atk_t < 0.0 and dash_t <= 0.0:
		face = 1 if dirx > 0 else -1

	# ---- アニメ ----
	if dash_t <= 0.0 and atk_t < 0.0:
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
	hp -= dmg
	iframes = 0.6
	flash = 0.12
	hurt_t = 0.22
	if from_x < 1e8:
		knock_x = signf(position.x - from_x) * 380.0
		if on_ground:
			vel.y = -330.0
			on_ground = false
	main.pop(position + Vector2(0, -130), str(int(dmg)), Color(1.0, 0.35, 0.35))
	main.shake = maxf(main.shake, 7.0)
	if hp <= 0.0:
		hp = 0.0
		dead = true
		spr.modulate = Color.WHITE
		_play("death")
		main.on_player_dead(src)
