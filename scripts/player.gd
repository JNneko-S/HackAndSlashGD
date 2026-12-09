class_name Player
extends Node2D
## 操作キャラ(Reaper)。WASD移動 / クリック or J 攻撃 / Space or Shift ダッシュ

var main
var hp: float = 120.0
var max_hp: float = 120.0
var spd: float = 270.0
var body: Node2D
var spr: AnimatedSprite2D
var face: int = 1
var iframes: float = 0.0
var dash_t: float = 0.0
var dash_cd: float = 0.0
var dash_dir := Vector2.RIGHT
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

func _draw() -> void:
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.4))
	draw_circle(Vector2.ZERO, 70.0, Color(1.0, 0.85, 0.6, 0.10))
	draw_circle(Vector2.ZERO, 44.0, Color(1.0, 0.85, 0.6, 0.12))
	draw_circle(Vector2.ZERO, 24.0, Color(0, 0, 0, 0.4))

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
	_play("idle")

func tick(dt: float) -> void:
	if dead:
		return
	iframes = maxf(0.0, iframes - dt)
	dash_cd -= dt
	atk_cd -= dt
	hurt_t -= dt
	flash -= dt
	var wp: Dictionary = main.cur_weapon()
	var wt: Dictionary = Defs.WTYPES[wp["type"]]

	var dir := Vector2.ZERO
	var want_atk := false
	var want_dash := false
	var aim_pt: Vector2 = get_global_mouse_position()
	if auto:
		var tgt = main.nearest_enemy(position)
		if tgt != null:
			var to: Vector2 = tgt.position - position
			aim_pt = tgt.position
			var rng: float = wt["rng"] if wp["type"] != "hammer" else 90.0
			if to.length() > rng * 0.7:
				dir = to.normalized()
			else:
				want_atk = true
		elif main.portal_on:
			dir = (main.PORTAL_POS - position).normalized()
	else:
		dir = Vector2(
			float(_key(KEY_D) or _key(KEY_RIGHT)) - float(_key(KEY_A) or _key(KEY_LEFT)),
			float(_key(KEY_S) or _key(KEY_DOWN)) - float(_key(KEY_W) or _key(KEY_UP)))
		if dir.length() > 1.0:
			dir = dir.normalized()
		want_atk = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or _key(KEY_J)
		want_dash = _key(KEY_SPACE) or _key(KEY_SHIFT)

	# ダッシュ開始(攻撃キャンセル可)
	if want_dash and dash_cd <= 0.0 and dash_t <= 0.0:
		dash_t = 0.18
		dash_cd = 0.8
		iframes = maxf(iframes, 0.28)
		dash_dir = dir if dir.length() > 0.1 else Vector2(face, 0)
		atk_t = -1.0
		_play("dash", 0.18)
		if absf(dash_dir.x) > 0.1:
			face = 1 if dash_dir.x > 0 else -1

	if dash_t > 0.0:
		dash_t -= dt
		position += dash_dir * 760.0 * dt
	elif atk_t >= 0.0:
		atk_t += dt
		position += dir * spd * 0.3 * dt
		if not atk_hit and atk_t >= atk_dur * wt["hit"]:
			atk_hit = true
			main.player_attack(self, atk_aim, wp)
		if atk_t >= atk_dur:
			atk_t = -1.0
	else:
		position += dir * spd * dt
		if absf(dir.x) > 0.1:
			face = 1 if dir.x > 0 else -1
		if want_atk and atk_cd <= 0.0:
			atk_dur = wt["cd"] / float(wp["spd"])
			atk_cd = atk_dur
			atk_t = 0.0
			atk_hit = false
			atk_aim = (aim_pt - position).angle()
			if absf(cos(atk_aim)) > 0.15:
				face = 1 if cos(atk_aim) > 0 else -1
			_play(wt["anim"], atk_dur * 1.05)

	# 歩行アニメ
	if dash_t <= 0.0 and atk_t < 0.0:
		var an := "idle"
		if hurt_t > 0.0:
			an = "hurt"
		elif dir.length() > 0.1:
			an = "run"
		if an != cur_an:
			_play(an)

	position = position.clamp(main.ARENA.position + Vector2(40, 60), main.ARENA.end - Vector2(40, 20))
	body.scale = Vector2(face * body_scale, body_scale)
	var col := Color.WHITE
	if flash > 0.0:
		col = Color(2.5, 2.5, 2.5)
	if iframes > 0.0 and int(iframes * 24.0) % 2 == 0:
		col.a = 0.55
	spr.modulate = col

func hurt(dmg: float, src: String) -> void:
	if dead or iframes > 0.0:
		return
	hp -= dmg
	iframes = 0.55
	flash = 0.12
	hurt_t = 0.22
	main.pop(position + Vector2(0, -90), str(int(dmg)), Color(1.0, 0.35, 0.35))
	main.shake = maxf(main.shake, 7.0)
	if hp <= 0.0:
		hp = 0.0
		dead = true
		spr.modulate = Color.WHITE
		_play("death")
		main.on_player_dead(src)
