class_name Vfx
extends Node2D
## 加算合成 + HDR発光ベースのVFXレイヤー(Calamity風)。
## 色を1.0超(HDR)で描くと Environment のグローでブルームする。
## 粒子・斬撃の軌跡・リング・稲妻・ゴースト・弾の尾・レアドロップの光柱をここで描く。

var main
var glow_tex: Texture2D
var parts: Array = []
var amb_t: float = 0.0
var tick_t: float = 0.0

const MAX_PARTS := 1500

func _ready() -> void:
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = mat
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.3, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.32), Color(1, 1, 1, 0.0)])
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.width = 128
	gt.height = 128
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	glow_tex = gt

static func hdr(c: Color, gain: float, a: float = 1.0) -> Color:
	var g: float = 1.0 + (gain - 1.0) * 0.22   # まぶしすぎないよう発光量を抑える
	return Color(c.r * g, c.g * g, c.b * g, a)

func _add(d: Dictionary) -> void:
	if parts.size() >= MAX_PARTS:
		parts.pop_front()
	d["max"] = maxf(float(d["t"]), 0.001)
	parts.append(d)

# ============================================================ 生成API
## 火花(速度方向に伸びる光の筋)
func sparks(pos: Vector2, col: Color, n: int, spd: float, life: float = 0.4, w: float = 2.5, dir: float = 0.0, spread: float = TAU, g: float = 900.0) -> void:
	for i in range(n):
		var a: float = dir + randf_range(-spread / 2.0, spread / 2.0)
		var v := Vector2.from_angle(a) * spd * randf_range(0.35, 1.0)
		_add({"k": "streak", "p": pos, "v": v, "g": g, "drag": 2.2, "t": life * randf_range(0.6, 1.1), "w": w, "col": col})

## 光の粒(エンバー)
func embers(pos: Vector2, col: Color, n: int, spd: float, life: float = 0.8, size: float = 10.0, g: float = -120.0, spread_pos: float = 0.0) -> void:
	for i in range(n):
		var v := Vector2.from_angle(randf() * TAU) * spd * randf_range(0.2, 1.0)
		var pp := pos + Vector2(randf_range(-spread_pos, spread_pos), randf_range(-spread_pos, spread_pos) * 0.6)
		_add({"k": "dot", "p": pp, "v": v, "g": g, "drag": 1.6, "t": life * randf_range(0.5, 1.1), "s": size * randf_range(0.5, 1.2), "col": col})

## 拡がるリング。sq<1 で地面に張り付いた楕円(衝撃波)
func ring(pos: Vector2, r0: float, r1: float, col: Color, life: float = 0.4, width: float = 8.0, sq: float = 1.0) -> void:
	_add({"k": "ring", "p": pos, "r0": r0, "r1": r1, "t": life, "w": width, "col": col, "sq": sq})

## 光の玉が膨らんで消える(着弾・撃破の閃光)
func orb(pos: Vector2, r: float, col: Color, life: float = 0.25) -> void:
	_add({"k": "orb", "p": pos, "r": r, "t": life, "col": col})

## 十字の閃光(会心・強打)
func star(pos: Vector2, r: float, col: Color, life: float = 0.25, rays: int = 4, rot: float = 0.0) -> void:
	_add({"k": "star", "p": pos, "r": r, "t": life, "col": col, "rays": rays, "rot": rot})

## 三日月の斬撃軌跡
func crescent(c: Vector2, aim: float, rad: float, arc: float, col: Color, col2: Color, life: float = 0.3, thick: float = 46.0) -> void:
	_add({"k": "cres", "p": c, "aim": aim, "rad": rad, "arc": arc, "t": life, "thick": thick, "col": col, "col2": col2})

## 突き・光線
func beam(a: Vector2, b: Vector2, col: Color, col2: Color, life: float = 0.25, width: float = 30.0) -> void:
	_add({"k": "beam", "p": a, "p2": b, "t": life, "w": width, "col": col, "col2": col2})

## 稲妻(ジグザグ)
func bolt(a: Vector2, b: Vector2, col: Color, life: float = 0.18, width: float = 5.0, jag: float = 26.0) -> void:
	var pts := PackedVector2Array()
	var n := maxi(4, int(a.distance_to(b) / 28.0))
	var dir := (b - a)
	var nrm := dir.normalized().orthogonal()
	for i in range(n + 1):
		var f: float = float(i) / n
		var off := 0.0 if i == 0 or i == n else randf_range(-jag, jag)
		pts.append(a + dir * f + nrm * off)
	_add({"k": "bolt", "pts": pts, "t": life, "w": width, "col": col})

## 地面のひび割れ
func cracks(pos: Vector2, col: Color, length: float = 150.0, life: float = 0.6) -> void:
	for sgn in [-1, 1]:
		for i in range(3):
			var pts := PackedVector2Array()
			var p := pos
			var a: float = (0.0 if sgn > 0 else PI) + randf_range(-0.25, 0.25)
			var segs := 5
			for k in range(segs + 1):
				pts.append(p)
				p += Vector2.from_angle(a + randf_range(-0.5, 0.5)) * length * randf_range(0.12, 0.26) * Vector2(1, 0.25)
			_add({"k": "crack", "pts": pts, "t": life * randf_range(0.8, 1.2), "col": col, "w": randf_range(2.0, 4.0)})

## 残像(スプライトのゴースト)
func ghost(spr: AnimatedSprite2D, pos: Vector2, sc: Vector2, col: Color, life: float = 0.3) -> void:
	var tex: Texture2D = spr.sprite_frames.get_frame_texture(spr.animation, spr.frame)
	if tex == null:
		return
	_add({"k": "ghost", "tex": tex, "off": spr.offset, "p": pos, "sc": sc, "t": life, "col": col})

## 煙・土煙
func dust(pos: Vector2, n: int, col: Color = Color(0.8, 0.75, 0.65), size: float = 26.0) -> void:
	for i in range(n):
		var v := Vector2(randf_range(-160, 160), randf_range(-80, -10))
		_add({"k": "dot", "p": pos + Vector2(randf_range(-20, 20), -4), "v": v, "g": -20.0, "drag": 3.0, "t": randf_range(0.35, 0.6), "s": size * randf_range(0.6, 1.2), "col": Color(col.r, col.g, col.b, 0.18), "soft": true})

# ============================================================ 組み合わせ演出
func hit_fx(pos: Vector2, col: Color, col2: Color, dir: float, crit: bool, big: bool = false) -> void:
	var k := 1.0 + (0.6 if crit else 0.0) + (0.5 if big else 0.0)
	sparks(pos, hdr(col, 2.0), int(9 * k), 620.0 * k, 0.38, 2.5, dir, 1.6)
	sparks(pos, hdr(col2, 2.4), int(5 * k), 420.0, 0.28, 1.8, dir + PI, 2.4)
	orb(pos, 46.0 * k, hdr(col, 1.3), 0.18)
	star(pos, 70.0 * k, hdr(col2, 2.0), 0.18, 4, randf() * PI)
	if crit:
		ring(pos, 6.0, 70.0, hdr(col2, 2.4), 0.28, 5.0)
		star(pos, 120.0, hdr(Color.WHITE, 2.8), 0.28, 6, randf() * PI)

func death_fx(pos: Vector2, col: Color, col2: Color, size: float) -> void:
	orb(pos, 80.0 * size, hdr(col, 1.4), 0.3)
	ring(pos, 10.0, 110.0 * size, hdr(col2, 2.2), 0.45, 7.0)
	sparks(pos, hdr(col, 2.0), int(18 * size), 700.0 * size, 0.7, 2.5)
	embers(pos, hdr(col2, 2.2), int(14 * size), 260.0, 1.2, 12.0, -160.0, 16.0)

func dash_fx(pos: Vector2, dir: int, col: Color) -> void:
	for i in range(6):
		var y := randf_range(-110.0, -10.0)
		_add({"k": "streak", "p": pos + Vector2(-dir * randf_range(0, 80), y), "v": Vector2(-dir * 700.0, 0), "g": 0.0, "drag": 3.0, "t": 0.22, "w": 2.5, "col": hdr(col, 1.8)})
	dust(pos, 5)

# ============================================================ 更新
func update(dt: float) -> void:
	var w := 0
	for i in range(parts.size()):
		var p: Dictionary = parts[i]
		p["t"] -= dt
		if p["t"] <= 0.0:
			continue
		if p.has("v"):
			p["v"] = p["v"] * maxf(0.0, 1.0 - float(p["drag"]) * dt)
			p["v"].y += float(p["g"]) * dt
			p["p"] += p["v"] * dt
		parts[w] = p
		w += 1
	parts.resize(w)
	# 弾の尾
	for q in main.projs:
		if q["delay"] > 0.0:
			continue
		var tr: Array = q["trail"]
		tr.push_front(q["p"])
		if tr.size() > 16:
			tr.pop_back()
	# 環境演出
	amb_t += dt
	if main.state == "play":
		tick_t -= dt
		if tick_t <= 0.0:
			tick_t = 0.07
			_ambient()
	for pk in main.pickups:
		if pk["mat"] in ["core", "void"] and randf() < 0.25:
			var c: Color = pk["col"]
			_add({"k": "dot", "p": pk["p"] + Vector2(randf_range(-10, 10), randf_range(-8, 4)), "v": Vector2(randf_range(-20, 20), -randf_range(60, 190)), "g": -30.0, "drag": 0.5, "t": randf_range(0.5, 1.1), "s": randf_range(5, 10), "col": hdr(c, 2.4)})
	queue_redraw()

func _ambient() -> void:
	var pl: Player = main.player
	if pl.visible and not pl.dead:
		var col: Color = main.build_col
		if randf() < 0.7:
			embers(pl.position + Vector2(randf_range(-26, 26), -randf_range(0, 90)), hdr(col, 2.0), 1, 30.0, randf_range(0.7, 1.3), 7.0, -90.0)
	var b: Enemy = main.boss_ref
	if b != null and b.alive and b.aggro:
		embers(b.position + Vector2(randf_range(-60, 60), -randf_range(0, 190)), hdr(Color("ff7a2a"), 2.2), 2, 40.0, 1.3, 10.0, -140.0)
	for h in main.hazards:
		if h["k"] == "jet":
			var per: float = h["period"]
			if fposmod(float(h["t"]), per) > per - 0.5:
				for i in range(2):
					_add({"k": "dot", "p": Vector2(float(h["x"]) + randf_range(-18, 18), float(h["y"]) - randf_range(0, 240)), "v": Vector2(randf_range(-30, 30), -randf_range(60, 200)), "g": -60.0, "drag": 0.8, "t": randf_range(0.3, 0.7), "s": randf_range(8, 16), "col": hdr(Color("ff8a2a"), 2.4)})
	for t in main.torch_pos:
		if randf() < 0.16:
			_add({"k": "dot", "p": t + Vector2(randf_range(-8, 8), -6), "v": Vector2(randf_range(-16, 16), -randf_range(40, 120)), "g": -20.0, "drag": 0.6, "t": randf_range(0.7, 1.4), "s": randf_range(4, 8), "col": hdr(Color("ffa040"), 2.2)})

# ============================================================ 描画
func _glow(p: Vector2, r: float, col: Color) -> void:
	draw_texture_rect(glow_tex, Rect2(p - Vector2(r, r), Vector2(r * 2.0, r * 2.0)), false, col)

func _draw() -> void:
	if main == null:
		return
	_draw_static()
	for p in parts:
		var u: float = 1.0 - float(p["t"]) / float(p["max"])
		var col: Color = p["col"]
		match p["k"]:
			"dot":
				var s: float = float(p["s"]) * (1.0 - u * 0.7)
				var a: float = (1.0 - u) if not p.get("soft", false) else (1.0 - u) * 0.9
				_glow(p["p"], s * 2.2, Color(col.r, col.g, col.b, col.a * a))
				if not p.get("soft", false):
					draw_circle(p["p"], s * 0.35, Color(col.r * 1.3, col.g * 1.3, col.b * 1.3, a))
			"streak":
				var v: Vector2 = p["v"]
				var ln: float = clampf(v.length() * 0.055, 3.0, 90.0)
				var dir: Vector2 = v.normalized() if v.length() > 1.0 else Vector2.RIGHT
				var a2: float = 1.0 - u
				var tail: Vector2 = p["p"] - dir * ln
				draw_line(tail, p["p"], Color(col.r, col.g, col.b, 0.35 * a2), float(p["w"]) * 3.0)
				draw_line(tail, p["p"], Color(col.r * 1.4, col.g * 1.4, col.b * 1.4, a2), float(p["w"]) * (1.0 - u * 0.6))
			"ring":
				var e: float = 1.0 - pow(1.0 - u, 3.0)
				var r: float = lerpf(float(p["r0"]), float(p["r1"]), e)
				draw_set_transform(p["p"], 0.0, Vector2(1.0, float(p["sq"])))
				var wd: float = float(p["w"]) * (1.0 - u) + 1.0
				draw_arc(Vector2.ZERO, r, 0.0, TAU, 56, Color(col.r, col.g, col.b, col.a * 0.3 * (1.0 - u)), wd * 3.0)
				draw_arc(Vector2.ZERO, r, 0.0, TAU, 56, Color(col.r, col.g, col.b, col.a * (1.0 - u)), wd)
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			"orb":
				var a3: float = pow(1.0 - u, 1.5)
				_glow(p["p"], float(p["r"]) * (0.6 + u * 0.7), Color(col.r, col.g, col.b, col.a * a3))
			"star":
				var a4: float = pow(1.0 - u, 1.4)
				var rr: float = float(p["r"]) * (1.0 - u * 0.4)
				var rays: int = int(p["rays"])
				for i in range(rays):
					var ang: float = float(p["rot"]) + PI * i / rays
					var d2 := Vector2.from_angle(ang) * rr
					draw_line(p["p"] - d2, p["p"] + d2, Color(col.r, col.g, col.b, col.a * a4), 3.0 * (1.0 - u) + 1.0)
				_glow(p["p"], rr * 0.55, Color(col.r, col.g, col.b, col.a * a4 * 0.7))
			"cres":
				_draw_cres(p, u)
			"beam":
				_draw_beam(p, u)
			"bolt":
				var pts: PackedVector2Array = p["pts"]
				var a5: float = 1.0 - u
				var flick: float = 0.6 + 0.4 * sin(u * 60.0)
				draw_polyline(pts, Color(col.r, col.g, col.b, 0.35 * a5), float(p["w"]) * 3.0)
				draw_polyline(pts, Color(col.r * 1.5, col.g * 1.5, col.b * 1.5, a5 * flick), float(p["w"]))
				draw_polyline(pts, Color(2.5, 2.5, 2.5, a5 * flick), maxf(1.0, float(p["w"]) * 0.35))
			"crack":
				var pts2: PackedVector2Array = p["pts"]
				var a6: float = 1.0 - u
				draw_polyline(pts2, Color(col.r, col.g, col.b, 0.3 * a6), float(p["w"]) * 3.0)
				draw_polyline(pts2, Color(col.r * 1.6, col.g * 1.6, col.b * 1.6, a6), float(p["w"]))
			"ghost":
				var tex: Texture2D = p["tex"]
				var sc: Vector2 = p["sc"]
				draw_set_transform(p["p"], 0.0, sc)
				draw_texture(tex, p["off"] - tex.get_size() / 2.0, Color(col.r, col.g, col.b, col.a * (1.0 - u) * 0.8))
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_cres(p: Dictionary, u: float) -> void:
	var col: Color = p["col"]
	var col2: Color = p["col2"]
	var c: Vector2 = p["p"]
	var arc: float = float(p["arc"])
	var aim: float = float(p["aim"])
	var rad: float = float(p["rad"])
	var sweep: float = clampf(u / 0.35, 0.0, 1.0)
	sweep = 1.0 - pow(1.0 - sweep, 3.0)
	var fade: float = 1.0 - clampf((u - 0.3) / 0.7, 0.0, 1.0)
	var a0: float = aim - arc / 2.0
	var head: float = a0 + arc * sweep
	var n := 22
	var span: float = (head - a0)
	if span < 0.02:
		return
	var thick: float = float(p["thick"]) * (0.5 + 0.5 * fade)
	var core_pts := PackedVector2Array()
	var core_cols := PackedColorArray()
	for i in range(n):
		var f0: float = float(i) / n
		var f1: float = float(i + 1) / n
		var an0: float = a0 + span * f0
		var an1: float = a0 + span * f1
		var t0: float = thick * f0
		var t1: float = thick * f1
		var al0: float = f0 * f0 * fade
		var al1: float = f1 * f1 * fade
		var in0 := c + Vector2.from_angle(an0) * (rad - t0 * 0.35)
		var out0 := c + Vector2.from_angle(an0) * (rad + t0 * 0.65)
		var in1 := c + Vector2.from_angle(an1) * (rad - t1 * 0.35)
		var out1 := c + Vector2.from_angle(an1) * (rad + t1 * 0.65)
		var c_in0 := Color(col2.r * 2.0, col2.g * 2.0, col2.b * 2.0, al0)
		var c_in1 := Color(col2.r * 2.0, col2.g * 2.0, col2.b * 2.0, al1)
		var c_out0 := Color(col.r * 1.6, col.g * 1.6, col.b * 1.6, al0 * 0.0)
		var c_out1 := Color(col.r * 1.6, col.g * 1.6, col.b * 1.6, al1 * 0.0)
		draw_polygon(PackedVector2Array([in0, out0, out1, in1]), PackedColorArray([c_in0, c_out0, c_out1, c_in1]))
		# 内側にも色付きの外光
		var in0b := c + Vector2.from_angle(an0) * (rad - t0 * 0.9)
		var in1b := c + Vector2.from_angle(an1) * (rad - t1 * 0.9)
		draw_polygon(PackedVector2Array([in0b, in0, in1, in1b]), PackedColorArray([Color(col.r * 1.6, col.g * 1.6, col.b * 1.6, 0.0), c_in0, c_in1, Color(col.r * 1.6, col.g * 1.6, col.b * 1.6, 0.0)]))
		core_pts.append(c + Vector2.from_angle(an0) * rad)
		core_cols.append(Color(2.6, 2.6, 2.6, al0))
	core_pts.append(c + Vector2.from_angle(head) * rad)
	core_cols.append(Color(3.0, 3.0, 3.0, fade))
	if core_pts.size() >= 2:
		draw_polyline_colors(core_pts, core_cols, 3.0, true)
	# 先端の光
	_glow(c + Vector2.from_angle(head) * rad, 40.0 * fade + 6.0, Color(col2.r * 2.2, col2.g * 2.2, col2.b * 2.2, 0.8 * fade))

func _draw_beam(p: Dictionary, u: float) -> void:
	var col: Color = p["col"]
	var col2: Color = p["col2"]
	var a: Vector2 = p["p"]
	var b: Vector2 = p["p2"]
	var ext: float = clampf(u / 0.25, 0.0, 1.0)
	var tip: Vector2 = a.lerp(b, 1.0 - pow(1.0 - ext, 3.0))
	var fade: float = 1.0 - clampf((u - 0.2) / 0.8, 0.0, 1.0)
	var w: float = float(p["w"]) * fade
	var nrm: Vector2 = (b - a).normalized().orthogonal()
	# 三角形の貫通光(根本が細く先端が太い槍状)
	var base := a.lerp(tip, 0.0)
	var poly := PackedVector2Array([base + nrm * w * 0.15, base - nrm * w * 0.15, tip, base])
	draw_polygon(PackedVector2Array([base + nrm * w * 0.5, tip, base - nrm * w * 0.5]), PackedColorArray([Color(col.r * 1.6, col.g * 1.6, col.b * 1.6, 0.0), Color(col.r * 1.8, col.g * 1.8, col.b * 1.8, 0.9 * fade), Color(col.r * 1.6, col.g * 1.6, col.b * 1.6, 0.0)]))
	draw_line(base, tip, Color(col2.r * 2.4, col2.g * 2.4, col2.b * 2.4, fade), maxf(2.0, w * 0.16))
	draw_line(base, tip, Color(col.r * 1.6, col.g * 1.6, col.b * 1.6, 0.35 * fade), w * 0.55)
	_glow(tip, w * 1.4 + 10.0, Color(col2.r * 2.2, col2.g * 2.2, col2.b * 2.2, 0.8 * fade))
	if poly.size() > 0:
		pass

func _draw_static() -> void:
	var tm: float = amb_t
	# プレイヤーのオーラ
	var pl: Player = main.player
	if pl.visible and not pl.dead and main.state == "play":
		var bc: Color = main.build_col
		var pulse: float = 0.85 + 0.15 * sin(tm * 3.0)
		_glow(pl.center(), 140.0 * pulse, Color(bc.r, bc.g, bc.b, 0.12))
		_glow(pl.center(), 60.0, Color(bc.r, bc.g, bc.b, 0.08))
	# 松明の光
	for t in main.torch_pos:
		var fl: float = 0.8 + 0.2 * sin(tm * 9.0 + t.x) + 0.08 * sin(tm * 23.0 + t.x * 2.0)
		_glow(t + Vector2(0, -8), 150.0 * fl, Color(1.2, 0.6, 0.25, 0.14))
		_glow(t + Vector2(0, -8), 45.0 * fl, Color(1.8, 1.2, 0.6, 0.22))
	# ボスの発光
	var b: Enemy = main.boss_ref
	if b != null and b.alive and b.aggro:
		var rage: float = 1.0 if b.hp < b.max_hp * 0.5 else 0.0
		_glow(b.center(), 260.0 + sin(tm * 4.0) * 20.0, Color(1.6, 0.5 + rage * 0.1, 0.15, 0.16 + rage * 0.1))
	# 燃焼中の敵
	for e in main.enemies:
		if e.alive and e.burn_t > 0.0:
			_glow(e.center(), e.r * 2.6, Color(1.8, 0.7, 0.2, 0.28))
	# 虚無の亀裂
	for r in main.rifts:
		var a: float = clampf(r["t"] / 0.5, 0.0, 1.0)
		var p0: Vector2 = r["a"]
		var p1: Vector2 = r["b"]
		var pts := PackedVector2Array()
		var n := maxi(3, int(p0.distance_to(p1) / 30.0))
		var seed_ := int(r["seed"])
		for i in range(n + 1):
			var f: float = float(i) / n
			var off: float = sin(f * 31.0 + seed_ + tm * 12.0) * 10.0
			pts.append(p0.lerp(p1, f) + Vector2(0, off - 6.0))
		_glow(p0.lerp(p1, 0.5) + Vector2(0, -20), p0.distance_to(p1) * 0.55 + 40.0, Color(1.0, 0.3, 1.8, 0.16 * a))
		draw_polyline(pts, Color(1.4, 0.4, 2.2, 0.5 * a), 14.0)
		draw_polyline(pts, Color(2.2, 1.2, 3.0, a), 4.0)
		for k in range(3):
			var hx: float = p0.x + (p1.x - p0.x) * fposmod(float(k) * 0.37 + tm * 0.6 + seed_ * 0.01, 1.0)
			draw_line(Vector2(hx, -4), Vector2(hx + 4, -60 - 40 * k), Color(1.6, 0.6, 2.4, 0.6 * a), 3.0)
	# ドロップ(宝石 + 光 + レアは光柱)
	for pk in main.pickups:
		var c: Color = pk["col"]
		var sz: float = clampf(5.0 + log(float(pk["n"]) + 1.0) * 2.2, 5.0, 15.0)
		var p: Vector2 = pk["p"]
		var rare: bool = pk["mat"] in ["core", "void"]
		var pul: float = 0.8 + 0.2 * sin(tm * 8.0 + p.x)
		_glow(p, sz * 3.4 * pul, Color(c.r * 1.5, c.g * 1.5, c.b * 1.5, 0.5))
		var poly := PackedVector2Array([p + Vector2(0, -sz), p + Vector2(sz, 0), p + Vector2(0, sz), p + Vector2(-sz, 0)])
		draw_colored_polygon(poly, Color(c.r * 1.8, c.g * 1.8, c.b * 1.8, 1.0))
		draw_circle(p, sz * 0.4, Color(2.5, 2.5, 2.5, 1.0))
		if rare and pk["t"] > 0.4:
			var h: float = 300.0 if pk["mat"] == "void" else 220.0
			var wd: float = 16.0 * pul
			draw_polygon(PackedVector2Array([p + Vector2(-wd, 0), p + Vector2(wd, 0), p + Vector2(wd * 0.2, -h), p + Vector2(-wd * 0.2, -h)]),
				PackedColorArray([Color(c.r * 2.0, c.g * 2.0, c.b * 2.0, 0.55), Color(c.r * 2.0, c.g * 2.0, c.b * 2.0, 0.55), Color(c.r, c.g, c.b, 0.0), Color(c.r, c.g, c.b, 0.0)]))
	# 弾(尾 + 多層の光)
	for q in main.projs:
		var c2: Color = q["col"]
		var al: float = 0.5 if q["delay"] > 0.0 else 1.0
		var r: float = q["r"]
		var tr: Array = q["trail"]
		for i in range(tr.size() - 1):
			var f: float = 1.0 - float(i) / tr.size()
			var wdt: float = r * 1.5 * f
			var d: Vector2 = tr[i] - tr[i + 1]
			if d.length() < 0.5:
				continue
			var nr: Vector2 = d.normalized().orthogonal() * wdt
			draw_polygon(PackedVector2Array([tr[i] + nr, tr[i] - nr, tr[i + 1] - nr * 0.85, tr[i + 1] + nr * 0.85]),
				PackedColorArray([Color(c2.r * 2.0, c2.g * 2.0, c2.b * 2.0, 0.7 * f * al), Color(c2.r * 2.0, c2.g * 2.0, c2.b * 2.0, 0.7 * f * al), Color(c2.r, c2.g, c2.b, 0.5 * f * al), Color(c2.r, c2.g, c2.b, 0.5 * f * al)]))
		_glow(q["p"], r * 4.2, Color(c2.r * 1.6, c2.g * 1.6, c2.b * 1.6, 0.45 * al))
		draw_circle(q["p"], r, Color(c2.r * 2.0, c2.g * 2.0, c2.b * 2.0, al))
		draw_circle(q["p"], r * 0.5, Color(3, 3, 3, al))
