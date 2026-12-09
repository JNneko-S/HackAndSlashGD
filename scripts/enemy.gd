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
# 足場移動
const GRAV := 2200.0
var vy: float = 0.0
var grounded := true
var jump_vx: float = 0.0
var jump_cd: float = 1.0
# 燃焼
var burn_t: float = 0.0
var poison_t: float = 0.0
var poison_dps: float = 0.0
var poison_stacks := 0
var poison_acc: float = 0.0
var burn_dps: float = 0.0
var burn_acc: float = 0.0
var wall_blocked := false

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
	spr.material = Tiles.sprite_mat(1.5 if k == "boss" else 1.9)
	spr.animation_finished.connect(_on_anim_finished)
	cd = randf_range(0.3, 1.5)
	cd2 = randf_range(1.0, 3.0)
	_play("idle")

func center() -> Vector2:
	return position + Vector2(0, -hh)

var rarity := "normal"   # normal | champion | bright | epic | alternate
var atk_rate := 1.0

## レア度(企画書): チャンピオン=全能力+15% / ブライト=移動・攻撃力+70%・攻撃頻度+50%
func roll_rarity(floor_no: int) -> void:
	var r0 := randf()
	if floor_no >= 2 and r0 < 0.05:
		rarity = "bright"
		spd *= 1.45
		dmg *= 1.7
		atk_rate = 1.5
		max_hp *= 1.1
	elif floor_no >= 3 and r0 < 0.08:
		rarity = "epic"
		max_hp *= 1.3
		dmg *= 1.1
	elif r0 < 0.20:
		rarity = "champion"
		max_hp *= 1.15
		dmg *= 1.15
		spd *= 1.15
	hp = max_hp
	queue_redraw()

func _draw() -> void:
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.3))
	draw_circle(Vector2.ZERO, r * 1.1, Color(0, 0, 0, 0.35))
	if rarity != "normal":
		var rc := Color(0.4, 0.7, 1.0, 0.7) if rarity == "champion" else (Color(0.8, 0.4, 1.0, 0.8) if rarity == "epic" else (Color(1.0, 0.2, 0.3, 0.9) if rarity == "alternate" else Color(1.0, 0.8, 0.2, 0.8)))
		draw_arc(Vector2.ZERO, r * 1.35, 0.0, TAU, 32, rc, 4.0)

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
		spr.modulate = Color(2.8, 0.5, 0.5)
	else:
		spr.modulate = Color.WHITE

func tick(dt: float) -> void:
	if not alive:
		return
	flash -= dt
	cd -= dt
	cd2 -= dt
	jump_cd -= dt
	_burn(dt)
	_poison(dt)
	if not alive:
		return
	var px0 := position.x
	var py0 := position.y
	knock_x = move_toward(knock_x, 0.0, 1500.0 * dt)
	position.x += knock_x * dt
	_physics(dt)
	if dash_t > 0.0:
		dash_t -= dt
		position.x += dash_v * dt
	var pl: Player = main.player
	var dx: float = pl.position.x - position.x
	var dist: float = absf(dx)
	if not aggro:
		if Vector2(dx, pl.position.y - position.y).length() < float(d.get("aggro", 700.0)):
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
	_wall_fix(px0, py0)
	_vis()

## 洞窟の固体タイル: 横に入り込んだら戻す(壁に当たったら小さく跳ぶ)。上昇中の天井も止める
func _wall_fix(px0: float, py0: float) -> void:
	if main.grid.is_empty() or key == "flower" or key == "boss":
		return
	wall_blocked = false
	var hw: float = minf(r, 30.0) * 0.8
	var bh: float = maxf(hh * 2.0 * 0.9, 40.0)
	if main.box_solid(position.x, position.y, hw, bh) and not main.box_solid(px0, position.y, hw, bh):
		var n := 0
		while main.box_solid(position.x, position.y, hw, bh) and n < 300:
			position.x = move_toward(position.x, px0, 2.0)
			n += 1
		wall_blocked = true
		knock_x = 0.0
		jump_vx = 0.0
	if vy < 0.0 and position.y < py0 and main.box_solid(position.x, position.y, hw, bh):
		position.y = py0
		vy = 0.0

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
		main.add_tele(position.x, float(s["slam"]), float(s["hit"]), position.y)

func _melee_tick(dt: float) -> void:
	step_t += dt
	var s: Dictionary = steps[step_i]
	warn = not step_hit and step_t >= float(s["hit"]) - 0.3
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
		ok = absf(pl.position.x - position.x) <= float(s["slam"]) and absf(pl.position.y - position.y) < 90.0
		main.shake = maxf(main.shake, 10.0)
		main.add_wave(position.x, float(s["slam"]), position.y)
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
			main.add_tele(tgt.x, 90.0, dur)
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
				main.add_tele(x, 46.0, 1.1 + i * 0.12)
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
	var pl: Player = main.player
	var dy: float = pl.position.y - position.y
	if wall_blocked and grounded and jump_cd <= 0.0:
		vy = -sqrt(2.0 * GRAV * 215.0)
		jump_vx = signf(dx) * 200.0
		grounded = false
		jump_cd = 0.6
		_play("move")
		return
	if grounded:
		if dy < -90.0 and jump_cd <= 0.0 and _try_jump(pl):
			return
		var walk := signf(dx)
		if dy > 100.0 and position.y < -1.0 and dist < 260.0:
			walk = _drop_dir()   # 下にいるプレイヤーへ足場の端から飛び降りる
		if absf(dy) < 140.0 and dist <= reach * 0.75:
			_play("idle")
		else:
			position.x += walk * spd * dt
			_play("move")
	if dist <= reach and cd <= 0.0 and absf(dy) < 140.0:
		cd = float(d["atk_cd"]) / atk_rate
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
		cd = float(d["atk_cd"]) / atk_rate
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
		cd = float(d["atk_cd"]) / atk_rate
		begin_shot(String(d["shot"]["kind"]), d["shot"])

# ================= ボス(炎の弾幕) =================
var phase2 := false
var bp := ""          # 現在のパターン
var bt: float = 0.0
var bs: int = 0       # ステージ
var b_dir: float = 1.0
var b_hit := false
var b_acc: float = 0.0
var b_last := ""

func _ai_boss(dt: float, dx: float, dist: float) -> void:
	# 地上へ戻る(空中パターン以外)
	if state != "atk" and position.y < -1.0:
		position.y = minf(position.y + 600.0 * dt, 0.0)
	if state == "atk":
		match atk_kind:
			"melee":
				_melee_tick(dt)
			"pat":
				_boss_tick(dt)
			_:
				_shot_tick(dt)
		return
	if not phase2 and hp < max_hp * 0.5:
		_boss_begin("change")
		return
	if dist > 170.0:
		position.x += signf(dx) * spd * (1.4 if phase2 else 1.0) * dt
		_play("move")
	else:
		_play("idle")
	if cd <= 0.0:
		cd = 1.1 if phase2 else 1.9
		phase_n += 1
		if dist < 230.0 and randf() < 0.5:
			begin_melee(d["melee"])
			return
		var pool := ["barrage", "meteor", "dash_trail", "aimed"]
		if phase2:
			pool += ["air_charge", "meteor", "barrage"]
		pool.erase(b_last)
		b_last = pool[randi() % pool.size()]
		_boss_begin(b_last)

func _boss_begin(pn: String) -> void:
	state = "atk"
	atk_kind = "pat"
	bp = pn
	bt = 0.0
	bs = 0
	b_hit = false
	b_acc = 0.0
	cur_an = ""
	var pl: Player = main.player
	b_dir = 1.0 if pl.position.x > position.x else -1.0
	face = int(b_dir)
	match pn:
		"change":
			_play("cast", 1.4)
			main.flash_screen(Color(1.0, 0.5, 0.2), 0.3)
			main.shake = maxf(main.shake, 14.0)
		"meteor":
			_play("cast", 1.0)
		"barrage", "aimed":
			_play("cast", 1.0)

func _boss_tick(dt: float) -> void:
	bt += dt
	var pl: Player = main.player
	var fire := Color("ff7a2a")
	match bp:
		"change":
			warn = bt < 1.0
			main.vfx.embers(center() + Vector2(randf_range(-60, 60), randf_range(-60, 60)), Vfx.hdr(fire, 2.0), 2, 120.0, 0.7, 9.0, -220.0)
			if bt > 0.6 and bs == 0:
				bs = 1
				phase2 = true
				main.add_wave(position.x, 300.0, position.y)
				_ring_shot(center(), 16, 0.0, 280.0, 0.5)
			if bt > 1.5:
				warn = false
				end_boss()
		"meteor":
			warn = bt < 0.5
			if bt >= 0.5 and bs == 0:
				bs = 1
				_meteor_row(0.0, 0.0)
			if phase2 and bt >= 1.3 and bs == 1:
				bs = 2
				_meteor_row(65.0, 0.0)
			if bt > (2.4 if phase2 else 1.6):
				end_boss()
		"barrage":
			position.y = lerpf(position.y, -140.0, minf(dt * 3.0, 1.0))
			warn = false
			b_acc += dt
			var step := 0.7 if phase2 else 0.9
			if bt > 0.9 and b_acc >= step and bt < 4.2:
				b_acc = 0.0
				bs += 1
				var n := 12 if phase2 else 9
				# 交互に半ピッチずらして、毎回かならず通り抜けられる隙間を作る
				_ring_shot(center(), n, (bs % 2) * PI / n, 230.0, 3.4)
			if bt > 5.2:
				end_boss()
		"aimed":
			position.y = lerpf(position.y, -90.0, minf(dt * 3.0, 1.0))
			b_acc += dt
			warn = bt < 0.6
			if bt > 0.6 and b_acc >= 0.9 and bt < 3.4:
				b_acc = 0.0
				_aim_fan(8 if phase2 else 6, 0.3)
			if bt > 4.4:
				end_boss()
		"dash_trail":
			_dash_pat(dt, pl, false)
		"air_charge":
			_dash_pat(dt, pl, true)

func end_boss() -> void:
	warn = false
	end_attack()

## 突進(炎の軌跡)。air=true で空中に上がり、折り返してもう一度突進する
func _dash_pat(dt: float, pl: Player, air: bool) -> void:
	var W: float = main.W
	match bs:
		0:  # 予備動作
			warn = true
			_play("idle")
			if air:
				var ty: float = clampf(pl.position.y - 60.0, -main.H + 130.0, -90.0)
				position.y = lerpf(position.y, ty, minf(dt * 5.0, 1.0))
			if bt >= (0.9 if air else 0.7):
				bs = 1
				bt = 0.0
				warn = false
				b_hit = false
				b_dir = 1.0 if pl.position.x > position.x else -1.0
				face = int(b_dir)
				_play("dash")
				main.vfx.ring(center(), 10.0, 150.0, Vfx.hdr(Color("ff9a3a"), 2.0), 0.3, 5.0)
				main.shake = maxf(main.shake, 6.0)
		1, 3:  # 突進
			var sp := 1250.0
			position.x += b_dir * sp * dt
			b_acc += dt
			if b_acc >= 0.045:
				b_acc = 0.0
				var p := center() if air else Vector2(position.x, position.y - 26.0)
				main.add_proj(p, [{"to": p, "dur": 1.2, "trans": Tween.TRANS_LINEAR, "ease": Tween.EASE_IN}], dmg * 0.5, 15.0, Color("ff7a2a"), key)
				main.projs.back()["quiet"] = true
				main.vfx.embers(p, Vfx.hdr(Color("ff8a2a"), 2.0), 2, 60.0, 0.8, 11.0, -160.0)
			if not b_hit and not pl.dead and center().distance_to(pl.center()) < 95.0:
				b_hit = true
				pl.hurt(dmg * 1.4, key, position.x)
			if position.x < 110.0 or position.x > W - 110.0:
				position.x = clampf(position.x, 110.0, W - 110.0)
				bs += 1
				bt = 0.0
				main.add_wave(position.x, 160.0, minf(position.y, 0.0))
		2:  # 折り返し前の溜め
			warn = true
			_play("idle")
			if bt >= (0.35 if air else 0.5):
				warn = false
				if air:
					bs = 3
					bt = 0.0
					b_hit = false
					b_dir = -b_dir
					face = int(b_dir)
					_play("dash")
				else:
					end_boss()
		_:
			end_boss()
	if bs == 4 or (bs == 2 and not air and bt > 0.8):
		end_boss()

## 全方位リング弾(回転オフセット付き)
func _ring_shot(c: Vector2, n: int, off: float, spd_px: float, life: float) -> void:
	for i in range(n):
		var a: float = off + TAU * i / n
		var far: Vector2 = c + Vector2.from_angle(a) * spd_px * life
		main.add_proj(c, [{"to": far, "dur": life, "trans": Tween.TRANS_LINEAR, "ease": Tween.EASE_IN}], dmg * 0.45, 11.0, Color("ff6a2a"), key)
		main.projs.back()["quiet"] = true
	main.vfx.ring(c, 8.0, 90.0, Vfx.hdr(Color("ff8a3a"), 1.8), 0.3, 4.0)

func _aim_fan(n: int, spread: float) -> void:
	var c := center()
	var a0: float = (main.player.center() - c).angle()
	for i in range(n):
		var a: float = a0 + (i - (n - 1) / 2.0) * spread   # nは偶数: 狙った線上は必ず隙間
		var far: Vector2 = c + Vector2.from_angle(a) * 1500.0
		main.add_proj(c, [{"to": far, "dur": 3.0, "trans": Tween.TRANS_LINEAR, "ease": Tween.EASE_IN}], dmg * 0.5, 12.0, Color("ffaa3a"), key)
		main.projs.back()["quiet"] = true

## 上から等間隔にメテオを降らせる。プレイヤー付近に避けられる隙間を空ける
func _meteor_row(x_off: float, delay0: float) -> void:
	var W: float = main.W
	var sp := 140.0
	var n: int = int((W - 160.0) / sp)
	var pxx: float = main.player.position.x
	for i in range(n + 1):
		if absf(80.0 + x_off + i * sp - pxx) < sp * 1.3:
			continue
		var x: float = 80.0 + x_off + i * sp
		if x > W - 60.0:
			continue
		main.add_tele(x, 74.0, 1.0 + delay0)
		var top := Vector2(x, -main.H - 80.0)
		main.add_proj(top, [{"to": Vector2(x, -14.0), "dur": 1.0, "trans": Tween.TRANS_EXPO, "ease": Tween.EASE_IN}], dmg * 0.8, 20.0, Color("ff5a1a"), key, delay0, 80.0)
		main.vfx.orb(top + Vector2(0, 80), 150.0, Vfx.hdr(Color("ff8a3a"), 1.6), 0.5)
		main.vfx.ring(top + Vector2(0, 80), 6.0, 60.0, Vfx.hdr(Color("ffaa4a"), 1.8), 0.4, 4.0)

# ================= 足場移動 =================
func _cur_plat() -> Dictionary:
	for pf in main.platforms:
		if absf(float(pf["y"]) - position.y) < 3.0 and position.x >= float(pf["x"]) - 6.0 and position.x <= float(pf["x"]) + float(pf["w"]) + 6.0:
			return pf
	return {}

func _drop_dir() -> float:
	var pf := _cur_plat()
	if pf.is_empty():
		return 1.0
	var l: float = position.x - float(pf["x"])
	var rr: float = float(pf["x"]) + float(pf["w"]) - position.x
	return -1.0 if l < rr else 1.0

func _physics(dt: float) -> void:
	if key == "boss":
		return
	if key == "flower":
		position.y = 0.0
		return
	if grounded:
		if position.y < -0.5 and _cur_plat().is_empty():
			grounded = false
		else:
			return
	vy = minf(vy + GRAV * dt, 1400.0)
	var prev := position.y
	position.y += vy * dt
	position.x += jump_vx * dt
	if position.y >= 0.0:
		position.y = 0.0
		_land()
		return
	if vy >= 0.0:
		for pf in main.platforms:
			if position.x >= float(pf["x"]) - 6.0 and position.x <= float(pf["x"]) + float(pf["w"]) + 6.0 and prev <= float(pf["y"]) + 2.0 and position.y >= float(pf["y"]):
				position.y = float(pf["y"])
				_land()
				return

func _land() -> void:
	vy = 0.0
	jump_vx = 0.0
	grounded = true
	main.vfx.dust(position, 3, Color(0.8, 0.75, 0.65), 18.0)

func _try_jump(pl: Player) -> bool:
	var max_h: float = float(d.get("jump", 270.0))
	var best := {}
	var bd := 1e9
	for pf in main.platforms:
		var h: float = position.y - float(pf["y"])
		if h < 50.0 or h > max_h:
			continue
		if absf(float(pf["y"]) - pl.position.y) > 150.0:
			continue
		var cx: float = clampf(position.x, float(pf["x"]) + 40.0, float(pf["x"]) + float(pf["w"]) - 40.0)
		var dd: float = absf(cx - position.x)
		if dd < bd and dd < 330.0:
			bd = dd
			best = pf
	if best.is_empty():
		jump_cd = 0.6
		return false
	var h2: float = position.y - float(best["y"])
	vy = -sqrt(2.0 * GRAV * (h2 + 70.0))
	var T: float = -vy / GRAV + sqrt(2.0 * 70.0 / GRAV)
	var tx: float = clampf(position.x, float(best["x"]) + 40.0, float(best["x"]) + float(best["w"]) - 40.0)
	jump_vx = clampf((tx - position.x) / T, -460.0, 460.0)
	grounded = false
	jump_cd = randf_range(1.2, 2.4)
	_play("move")
	return true

# ================= 燃焼 =================
## 毒: 重ね掛け(最大5)で毒ダメージが増える。毒の間は動きが少し鈍る
func poison(dps: float) -> void:
	poison_t = 5.0
	poison_stacks = mini(5, poison_stacks + 1)
	poison_dps = maxf(poison_dps, dps)

func _poison(dt: float) -> void:
	if poison_t <= 0.0 or not alive:
		return
	poison_t -= dt
	poison_acc += dt
	if randf() < dt * 10.0:
		main.vfx.embers(center() + Vector2(randf_range(-r, r) * 0.6, randf_range(-hh, hh) * 0.6), Color(0.5, 1.0, 0.35, 0.8), 1, 20.0, 0.8, 7.0, -90.0)
	if poison_acc >= 0.5:
		poison_acc = 0.0
		var tick: float = poison_dps * poison_stacks * 0.5
		hp -= tick
		main.pop(position + Vector2(0, -hh * 2.0 - 10.0), str(int(tick)), Color(0.55, 1.0, 0.4))
		if hp <= 0.0:
			die()
	if poison_t <= 0.0:
		poison_dps = 0.0
		poison_stacks = 0

func ignite(dps: float) -> void:
	burn_t = 3.0
	burn_dps = maxf(burn_dps, dps)

func _burn(dt: float) -> void:
	if burn_t <= 0.0 or not alive:
		return
	burn_t -= dt
	burn_acc += dt
	if randf() < dt * 14.0:
		main.vfx.embers(center() + Vector2(randf_range(-r, r) * 0.6, randf_range(-hh, hh) * 0.6), Vfx.hdr(Color("ff8a2a"), 2.3), 1, 25.0, 0.7, 9.0, -150.0)
	if burn_acc >= 0.4:
		burn_acc = 0.0
		hp -= burn_dps * 0.4
		main.pop(position + Vector2(0, -hh * 2.0 - 10.0), str(int(burn_dps * 0.4)), Color("ff9a3a"))
		if hp <= 0.0:
			die()
	if burn_t <= 0.0:
		burn_dps = 0.0

# ================= 予兆(攻撃を分かりやすく) =================
## 近接の予兆。無ければ空
func tele_rect() -> Dictionary:
	if not alive or state != "atk" or atk_kind != "melee" or step_hit:
		return {}
	var s: Dictionary = steps[step_i]
	if s.has("slam"):
		return {}
	return {"k": clampf(step_t / float(s["hit"]), 0.0, 1.0), "reach": float(s["reach"]) + 18.0, "face": face}

## 遠距離のチャージ度(0-1)。チャージ中でなければ -1
func charge_k() -> float:
	if key == "boss" and alive and state == "atk" and atk_kind == "pat" and (bp == "dash_trail" or bp == "air_charge") and (bs == 0 or bs == 2):
		return clampf(bt / 0.7, 0.0, 1.0)
	if not alive or state != "atk" or atk_kind != "shot" or shot_done:
		return -1.0
	return clampf(shot_t / maxf(shot_at, 0.01), 0.0, 1.0)

# ================= 被弾・死亡 =================
func take_hit(amount: float, from: Vector2, kb: float, crit: bool) -> void:
	if not alive:
		return
	if rarity == "epic":
		amount *= 0.7   # エピック: 属性耐性(ダメージ3割カット)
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
