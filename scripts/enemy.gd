class_name Enemy
extends Node2D
## 敵(横スクロール)。ai: walker(近接/コンボ) / caster(遠距離) / plant(固定) / boss

var main
var key: String
var d: Dictionary
var hp: float
var max_hp: float
var dmg: float
var spd: float
var r: float
var hh: float
var body: Node2D
var spr: AnimatedSprite2D
var alive := true
var aggro := false
var state := "move"   # move | atk | dead
var atk_kind := "melee"
var steps: Array = []
var step_i: int = 0
var step_t: float = 0.0
var step_hit := false
var one_anim := false
var melee_anim := "attack"
var shot_t: float = 0.0
var shot_dur: float = 1.0
var shot_at: float = 0.5
var shot_done := false
var shot_kind := ""
var cd: float = 1.0
var cd2: float = 2.0
var dash_v: float = 0.0
var dash_t: float = 0.0
var knock_x: float = 0.0
var flash: float = 0.0
var face: int = 1
var cur_an := ""
var phase_n: int = 0
var base_scale: float = 3.0
var warn := false

func setup(m, k: String, mult: float) -> void:
	main = m
	key = k
	d = Defs.ENEMIES[k]
	max_hp = float(d["hp"]) * mult
	hp = max_hp
	dmg = float(d["dmg"]) * (1.0 + (mult - 1.0) * 0.5)
	spd = float(d["spd"])
	r = float(d["r"])
	hh = float(d["hh"])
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

func center() -> Vector2:
	return position + Vector2(0, -hh)

func _draw() -> void:
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.3))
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

func _vis() -> void:
	body.scale = Vector2(face * base_scale, base_scale)
	if flash > 0.0:
		spr.modulate = Color(3, 3, 3)
	elif warn:
		spr.modulate = Color(2.0, 0.55, 0.55)
	else:
		spr.modulate = Color.WHITE

func tick(dt: float) -> void:
	if not alive:
		return
	flash -= dt
	cd -= dt
	cd2 -= dt
	knock_x = move_toward(knock_x, 0.0, 1500.0 * dt)
	position.x += knock_x * dt
	if dash_t > 0.0:
		dash_t -= dt
		position.x += dash_v * dt
	var pl: Player = main.player
	var dx: float = pl.position.x - position.x
	var dist: float = absf(dx)
	if not aggro:
		if dist < float(d.get("aggro", 700.0)):
			aggro = true
		_vis()
		return
	if state != "atk" and absf(dx) > 6.0:
		face = 1 if dx > 0 else -1
	if pl.dead:
		_play("idle")
		_vis()
		return
	match d["ai"]:
		"walker":
			_ai_walker(dt, dx, dist)
		"plant":
			_ai_plant(dt, dx, dist)
		"caster":
			_ai_caster(dt, dx, dist)
		"boss":
			_ai_boss(dt, dx, dist)
	position.x = clampf(position.x, 40.0, main.W - 40.0)
	position.y = 0.0
	_vis()

# ================= 近接(コンボ) =================
func begin_melee(spec: Dictionary) -> void:
	state = "atk"
	atk_kind = "melee"
	steps = spec["steps"]
	step_i = 0
	step_t = 0.0
	step_hit = false
	one_anim = bool(spec.get("one_anim", false))
	melee_anim = String(spec["anim"])
	cur_an = ""
	if one_anim:
		var total := 0.0
		for s in steps:
			total += float(s["dur"])
		_play(melee_anim, total)
	else:
		_play(melee_anim, float(steps[0]["dur"]))
	_step_start()

func _step_start() -> void:
	var s: Dictionary = steps[step_i]
	if s.has("slam"):
		main.add_tele(position.x, float(s["slam"]), float(s["hit"]))

func _melee_tick(dt: float) -> void:
	step_t += dt
	var s: Dictionary = steps[step_i]
	warn = not step_hit and step_t >= float(s["hit"]) - 0.16
	if not step_hit and step_t >= float(s["hit"]):
		step_hit = true
		warn = false
		var lunge: float = float(s.get("lunge", 0.0))
		if lunge > 0.0:
			dash_v = face * lunge
			dash_t = 0.16
		_melee_hit(s)
	if step_t >= float(s["dur"]):
		step_i += 1
		step_t = 0.0
		step_hit = false
		if step_i >= steps.size():
			end_attack()
		else:
			var pl: Player = main.player
			if absf(pl.position.x - position.x) > 6.0:
				face = 1 if pl.position.x > position.x else -1
			if not one_anim:
				cur_an = ""
				_play(melee_anim, float(steps[step_i]["dur"]))
			_step_start()

func _melee_hit(s: Dictionary) -> void:
	var pl: Player = main.player
	var ok := false
	if s.has("slam"):
		ok = absf(pl.position.x - position.x) <= float(s["slam"]) and pl.position.y > -80.0
		main.shake = maxf(main.shake, 10.0)
		main.add_wave(position.x, float(s["slam"]))
	else:
		var fx: float = (pl.position.x - position.x) * face
		ok = fx >= -30.0 and fx <= float(s["reach"]) + 18.0 and absf(pl.position.y - position.y) < 120.0
	if ok:
		pl.hurt(dmg * float(s["dmg"]), key, position.x)

func end_attack() -> void:
	state = "move"
	warn = false
	cur_an = ""

# ================= 遠距離(イージング弾) =================
func begin_shot(kind: String, spec: Dictionary) -> void:
	state = "atk"
	atk_kind = "shot"
	shot_kind = kind
	shot_t = 0.0
	shot_dur = float(spec["dur"])
	shot_at = float(spec["t"])
	shot_done = false
	cur_an = ""
	_play(String(spec["anim"]), shot_dur)

func _shot_tick(dt: float) -> void:
	shot_t += dt
	if not shot_done and shot_t >= shot_at:
		shot_done = true
		_fire_shot()
	if shot_t >= shot_dur:
		end_attack()

func _fire_shot() -> void:
	var pl: Player = main.player
	var c := center()
	match shot_kind:
		"accel":
			# 一旦ふわっと浮いて(BACK/OUT)、そこから一気に加速して突っ込む(EXPO/IN)
			for i in range(3):
				var hover := c + Vector2(face * (80.0 + i * 55.0), -70.0 - i * 45.0 + (i % 2) * 40.0)
				main.add_proj(c + Vector2(face * 30.0, -10.0), [
					{"to": hover, "dur": 0.4, "trans": Tween.TRANS_BACK, "ease": Tween.EASE_OUT},
					{"to": null, "dur": 0.75, "trans": Tween.TRANS_EXPO, "ease": Tween.EASE_IN},
				], dmg, 13.0, Color("b070ff"), key, i * 0.2)
		"lob":
			# 放物線で投げる。着弾で範囲爆発(SINE/IN_OUT)
			var tgt := Vector2(pl.position.x + pl.vel.x * 0.35, 0.0)
			var dur: float = clampf(absf(tgt.x - position.x) / 420.0, 0.7, 1.5)
			main.add_proj(c + Vector2(face * 10.0, -40.0), [
				{"to": tgt + Vector2(0, -16), "dur": dur, "trans": Tween.TRANS_SINE, "ease": Tween.EASE_IN_OUT, "arc": 320.0},
			], dmg * 0.7, 14.0, Color("8be04a"), key, 0.0, 90.0)
		"burst":
			# 全方位に弾けて(BACK/OUT)、少し止まり、プレイヤーへ急加速(EXPO/IN)
			var n := 10 if hp > max_hp * 0.5 else 14
			for i in range(n):
				var a: float = TAU * i / n
				var hov := c + Vector2(cos(a) * 320.0, sin(a) * 240.0)
				hov.y = minf(hov.y, -20.0)
				main.add_proj(c, [
					{"to": hov, "dur": 0.6, "trans": Tween.TRANS_BACK, "ease": Tween.EASE_OUT},
					{"to": hov, "dur": 0.45, "trans": Tween.TRANS_LINEAR, "ease": Tween.EASE_IN_OUT},
					{"to": null, "dur": 0.7, "trans": Tween.TRANS_EXPO, "ease": Tween.EASE_IN},
				], dmg * 0.6, 12.0, Color("ff6a3a"), key, 0.0)
		"rain":
			# 頭上から落下してバウンド(BOUNCE/OUT)
			for i in range(6):
				var x: float = pl.position.x + (i - 2.5) * 150.0
				x = clampf(x, 60.0, main.W - 60.0)
				main.add_proj(Vector2(x, -720.0), [
					{"to": Vector2(x, -20.0), "dur": 1.1, "trans": Tween.TRANS_BOUNCE, "ease": Tween.EASE_OUT},
				], dmg * 0.6, 16.0, Color("ffb040"), key, i * 0.12)
		"fan":
			var a0: float = (pl.center() - c).angle()
			for i in range(5):
				var a: float = a0 + (i - 2) * 0.22
				main.add_proj(c, [
					{"to": c + Vector2.from_angle(a) * 1000.0, "dur": 1.1, "trans": Tween.TRANS_CUBIC, "ease": Tween.EASE_IN},
				], dmg * 0.6, 12.0, Color("c070ff"), key, i * 0.05)
		"summon":
			if main.enemies.size() < 14:
				for i in range(3):
					main.spawn_enemy("spider", position + Vector2((i - 1) * 110.0, 0), main.hp_mult(), true)

# ================= AI =================
func _ai_walker(dt: float, dx: float, dist: float) -> void:
	if state == "atk":
		_melee_tick(dt)
		return
	var reach: float = float(d["reach"])
	if dist > reach * 0.75:
		position.x += signf(dx) * spd * dt
		_play("move")
	else:
		_play("idle")
	if dist <= reach and cd <= 0.0 and absf(main.player.position.y - position.y) < 140.0:
		cd = float(d["atk_cd"])
		begin_melee(d["melee"])

func _ai_plant(dt: float, dx: float, dist: float) -> void:
	if state == "atk":
		if atk_kind == "melee":
			_melee_tick(dt)
		else:
			_shot_tick(dt)
		return
	_play("idle")
	if dist <= float(d["reach"]) and cd <= 0.0:
		cd = float(d["atk_cd"])
		begin_melee(d["melee"])
	elif dist < float(d["shot"]["range"]) and cd2 <= 0.0:
		cd2 = 3.2
		begin_shot(String(d["shot"]["kind"]), d["shot"])

func _ai_caster(dt: float, dx: float, dist: float) -> void:
	if state == "atk":
		_shot_tick(dt)
		return
	if dist > float(d["max"]):
		position.x += signf(dx) * spd * dt
		_play("move")
	elif dist < float(d["min"]):
		position.x -= signf(dx) * spd * dt
		_play("move")
	else:
		_play("idle")
	if cd <= 0.0 and dist < float(d["shot"]["range"]):
		cd = float(d["atk_cd"])
		begin_shot(String(d["shot"]["kind"]), d["shot"])

func _ai_boss(dt: float, dx: float, dist: float) -> void:
	var enraged: bool = hp < max_hp * 0.5
	if state == "atk":
		if atk_kind == "melee":
			_melee_tick(dt)
		else:
			_shot_tick(dt)
		return
	if dist > 160.0:
		position.x += signf(dx) * spd * (1.3 if enraged else 1.0) * dt
		_play("move")
	else:
		_play("idle")
	if cd <= 0.0:
		cd = 1.4 if enraged else 2.2
		phase_n += 1
		if dist < 240.0:
			begin_melee(d["melee"])
		else:
			var kinds := ["burst", "rain", "summon", "fan"]
			var k: String = kinds[phase_n % 4]
			begin_shot(k, d["shots"][k])

# ================= 被弾・死亡 =================
func take_hit(amount: float, from: Vector2, kb: float, crit: bool) -> void:
	if not alive:
		return
	hp -= amount
	flash = 0.09
	aggro = true
	var resist := 0.15 if key == "boss" else (0.4 if key == "giant" else 1.0)
	if state != "atk" or key == "spider":
		knock_x = signf(position.x - from.x) * kb * resist
	main.pop(position + Vector2(0, -hh * 2.0 - 20.0), str(int(amount)), Color(1.0, 0.85, 0.2) if crit else Color.WHITE, crit)
	if hp <= 0.0:
		die()

func die() -> void:
	alive = false
	state = "dead"
	warn = false
	main.enemy_killed(self)
	spr.speed_scale = 1.0
	cur_an = ""
	_play("death")
	if not spr.sprite_frames.has_animation("death"):
		queue_free()
