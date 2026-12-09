class_name Enemy
extends Node2D
## 敵。ai: chase / plant / caster / boss

var main
var key: String
var d: Dictionary
var hp: float
var max_hp: float
var dmg: float
var spd: float
var r: float
var body: Node2D
var spr: AnimatedSprite2D
var alive := true
var aggro := false
var state := "move"   # move | atk
var atk_t: float = 0.0
var atk_hit := false
var atk_kind := "melee"
var atk_dur: float = 1.0
var atk_hit_at: float = 0.5
var atk_to := Vector2.ZERO
var cd: float = 1.0
var cd2: float = 2.0
var knock := Vector2.ZERO
var flash: float = 0.0
var face: int = 1
var cur_an := ""
var phase_n: int = 0
var base_scale: float = 3.0

func setup(m, k: String, mult: float) -> void:
	main = m
	key = k
	d = Defs.ENEMIES[k]
	max_hp = float(d["hp"]) * mult
	hp = max_hp
	dmg = float(d["dmg"]) * (1.0 + (mult - 1.0) * 0.5)
	spd = float(d["spd"])
	r = float(d["r"])
	body = Node2D.new()
	add_child(body)
	spr = AnimatedSprite2D.new()
	spr.sprite_frames = Defs.make_frames(d["anims"])
	var cell: Vector2 = d["cell"]
	var anc: Vector2 = d["anchor"]
	spr.offset = Vector2(cell.x / 2.0 - anc.x, cell.y / 2.0 - anc.y)
	base_scale = float(d["scale"])
	body.scale = Vector2(base_scale, base_scale)
	body.add_child(spr)
	spr.animation_finished.connect(_on_anim_finished)
	cd = randf_range(0.3, 1.5)
	cd2 = randf_range(1.0, 3.0)
	_play("idle")

func _draw() -> void:
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.4))
	draw_circle(Vector2.ZERO, r * 1.1, Color(0, 0, 0, 0.35))

func _play(an: String, fit: float = 0.0) -> void:
	if not spr.sprite_frames.has_animation(an):
		an = "idle"
	if an == cur_an and fit <= 0.0:
		return
	cur_an = an
	spr.play(an)
	if fit > 0.0:
		spr.speed_scale = Defs.anim_len(spr.sprite_frames, an) / fit
	else:
		spr.speed_scale = 1.0

func _on_anim_finished() -> void:
	if not alive:
		var tw := create_tween()
		tw.tween_property(self, "modulate:a", 0.0, 1.2)
		tw.tween_callback(queue_free)

func tick(dt: float) -> void:
	if not alive:
		return
	flash -= dt
	cd -= dt
	cd2 -= dt
	knock = knock.move_toward(Vector2.ZERO, 1100.0 * dt)
	position += knock * dt
	var pl: Player = main.player
	var to: Vector2 = pl.position - position
	var dist: float = to.length()
	if not aggro:
		if dist < float(d.get("aggro", 650.0)):
			aggro = true
		_vis()
		return
	if absf(to.x) > 4.0 and state != "atk":
		face = 1 if to.x > 0 else -1
	if pl.dead:
		_play("idle")
		_vis()
		return
	match d["ai"]:
		"chase":
			_ai_chase(dt, to, dist)
		"plant":
			_ai_plant(dt, to, dist)
		"caster":
			_ai_caster(dt, to, dist)
		"boss":
			_ai_boss(dt, to, dist)
	position = position.clamp(main.ARENA.position + Vector2(30, 50), main.ARENA.end - Vector2(30, 10))
	_vis()

func _vis() -> void:
	body.scale = Vector2(face * base_scale, base_scale)
	spr.modulate = Color(3, 3, 3) if flash > 0.0 else Color.WHITE

# ---- 攻撃の共通処理 ----
func begin_attack(kind: String, to: Vector2) -> void:
	atk_kind = kind
	var info: Array = d.get("kinds", {}).get(kind, ["attack", d["atk_dur"], d["hit_at"]])
	atk_dur = float(info[1])
	atk_hit_at = float(info[2])
	state = "atk"
	atk_t = 0.0
	atk_hit = false
	atk_to = to
	_play(String(info[0]), atk_dur * 1.02)
	if kind == "slam":
		main.add_tele(position, float(d["slam_r"]), atk_hit_at)

func _atk_update(dt: float) -> bool:
	## 攻撃中の進行。攻撃中ならtrueを返す
	if state != "atk":
		return false
	atk_t += dt
	if not atk_hit and atk_t >= atk_hit_at:
		atk_hit = true
		_fire()
	if atk_t >= atk_dur:
		state = "move"
		cur_an = ""
	return state == "atk"

func _fire() -> void:
	var pl: Player = main.player
	var to: Vector2 = pl.position - position
	match atk_kind:
		"melee":
			if to.length() <= float(d["reach"]) + 28.0:
				pl.hurt(dmg, key)
		"slam":
			if to.length() <= float(d["slam_r"]) + 14.0:
				pl.hurt(dmg * 1.4, key)
			main.shake = maxf(main.shake, 9.0)
		"spit":
			main.add_proj(position + Vector2(0, -50), to.normalized() * 260.0, dmg * 0.5, 4.0, 9.0, Color("8be04a"), key)
		"fan":
			var n := 3 if key != "boss" else 5
			var a0 := to.angle()
			for i in range(n):
				var a := a0 + (i - (n - 1) / 2.0) * 0.28
				main.add_proj(position + Vector2(0, -40), Vector2.from_angle(a) * 300.0, dmg * 0.6, 4.0, 9.0, Color("b070ff"), key)
		"ring":
			var n := 18 if hp > max_hp * 0.5 else 28
			var off := randf() * TAU
			for i in range(n):
				main.add_proj(position + Vector2(0, -40), Vector2.from_angle(off + TAU * i / n) * 230.0, dmg * 0.55, 5.0, 10.0, Color("ff6a3a"), key)
		"summon":
			for i in range(4):
				main.spawn_enemy("spider", position + Vector2.from_angle(TAU * i / 4.0) * 90.0, main.hp_mult(), true)

# ---- AI ----
func _ai_chase(dt: float, to: Vector2, dist: float) -> void:
	if _atk_update(dt):
		return
	if dist > float(d["reach"]) * 0.8:
		position += to.normalized() * spd * dt
		_play("move")
	else:
		_play("idle")
	if dist <= float(d["reach"]) and cd <= 0.0:
		cd = float(d["atk_cd"])
		begin_attack(String(d["kind"]), to)

func _ai_plant(dt: float, to: Vector2, dist: float) -> void:
	if _atk_update(dt):
		return
	_play("idle")
	if dist <= float(d["reach"]) and cd <= 0.0:
		cd = float(d["atk_cd"])
		begin_attack("melee", to)
	elif dist < 560.0 and cd2 <= 0.0:
		cd2 = 3.0
		begin_attack("spit", to)

func _ai_caster(dt: float, to: Vector2, dist: float) -> void:
	if _atk_update(dt):
		return
	if dist > 400.0:
		position += to.normalized() * spd * dt
		_play("move")
	elif dist < 240.0:
		position -= to.normalized() * spd * dt
		_play("move")
	else:
		_play("idle")
	if cd <= 0.0 and dist < 600.0:
		cd = float(d["atk_cd"])
		begin_attack("fan", to)

func _ai_boss(dt: float, to: Vector2, dist: float) -> void:
	var enraged: bool = hp < max_hp * 0.5
	if _atk_update(dt):
		return
	if dist > 140.0:
		position += to.normalized() * spd * (1.25 if enraged else 1.0) * dt
		_play("move")
	else:
		_play("idle")
	if cd <= 0.0:
		cd = 1.7 if enraged else 2.4
		phase_n += 1
		if dist < 190.0:
			begin_attack("melee", to)
		else:
			match phase_n % 4:
				0: begin_attack("ring", to)
				1: begin_attack("fan", to)
				2: begin_attack("summon", to)
				_: begin_attack("fan", to)

# ---- 被弾・死亡 ----
func take_hit(amount: float, from: Vector2, kb: float, crit: bool) -> void:
	if not alive:
		return
	hp -= amount
	flash = 0.09
	aggro = true
	var resist := 0.15 if key == "boss" else (0.4 if key == "giant" else 1.0)
	knock = (position - from).normalized() * kb * resist
	main.pop(position + Vector2(0, -60 * base_scale / 3.0 - 20), str(int(amount)), Color(1.0, 0.85, 0.2) if crit else Color.WHITE, crit)
	if hp <= 0.0:
		die()

func die() -> void:
	alive = false
	state = "dead"
	main.enemy_killed(self)
	spr.speed_scale = 1.0
	cur_an = ""
	_play("death")
	if not spr.sprite_frames.has_animation("death"):
		queue_free()
