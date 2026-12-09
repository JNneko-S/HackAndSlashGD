class_name Tiles
extends RefCounted
## タイルセット素材(Assets/Tileset)と、レンガ壁テクスチャの供給。
## DARK Edition: 岩の天井/床縁・光るキノコ・鎖 / Add on: 苔・滴り / Ancient Rock: 扉(リング)

const SHEET_PATH := "res://Assets/Tileset/DARK Edition Tileset No background.png"
const ADD_PATH := "res://Assets/Tileset/Tileset Add on.png"
const RING_PATH := "res://Assets/Tileset/Ancient Rock Animations 36x51.png"

static var _cache: Dictionary = {}

static func sheet() -> Texture2D:
	return _load(SHEET_PATH)

static func addon() -> Texture2D:
	return _load(ADD_PATH)

static func ring() -> Texture2D:
	return _load(RING_PATH)

const ENTRANCES := [
	"block grassy ancient energy", "blocky grassy skulls", "blocky skull overgrown shader", "dirt overgrown skulls",
	"bloody dirt", "bloody skull dirt", "Block bloody square bloody skulls", "bloody spikes triangle",
	"bones triangle skull and crystals", "skull hex bloody", "triangle overgrown skulls", "triangle shader crystals",
	"dirt shade skulls", "skull hex grassy", "blocky hex ancient energy", "dirty energy shade"]

## 扉(ゲート)用の画像: kind は 0=戻る,1=易,2=難,3=ランダム
static func entrance(kind: int, floor_no: int) -> Texture2D:
	var i: int = (kind * 5 + floor_no * 3) % ENTRANCES.size()
	if kind == 8:
		i = 8   # ボス: 骨と水晶
	return _load("res://Assets/Other/Entrances/%s.png" % ENTRANCES[i])

## キャラ用の明るさ補正+縁取りシェーダ(共有マテリアル)
static func sprite_mat(bright: float) -> ShaderMaterial:
	var key := "sprmat_%.2f" % bright
	if not _cache.has(key):
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/sprite.gdshader")
		m.set_shader_parameter("bright", bright)
		_cache[key] = m
	return _cache[key]

static func _load(p: String) -> Texture2D:
	if not _cache.has(p):
		_cache[p] = load(p)
	return _cache[p]

# 階層ごとの配色(テラリアのダンジョン: 青→赤褐→緑→群青→桃)
static func palette(floor_no: int) -> Dictionary:
	var pal := [
		{"wall": Color("2b3552"), "block": Color("4a5f8a"), "moss": Color(0.6, 1.0, 0.6), "drip": Color(1.0, 1.0, 1.0), "amb": 0.5, "lamp": Color("ffb060")},
		{"wall": Color("4a2a2a"), "block": Color("7d4a44"), "moss": Color(1.0, 0.8, 0.5), "drip": Color(1.0, 0.8, 0.8), "amb": 0.48, "lamp": Color("ff8a50")},
		{"wall": Color("284a34"), "block": Color("4a8058"), "moss": Color(0.7, 1.0, 0.5), "drip": Color(0.9, 1.0, 0.8), "amb": 0.5, "lamp": Color("c8ff90")},
		{"wall": Color("26305a"), "block": Color("485fa8"), "moss": Color(0.5, 0.9, 1.0), "drip": Color(0.8, 0.9, 1.0), "amb": 0.48, "lamp": Color("80b0ff")},
		{"wall": Color("45284f"), "block": Color("80509a"), "moss": Color(1.0, 0.6, 1.0), "drip": Color(1.0, 0.7, 1.0), "amb": 0.46, "lamp": Color("e080ff")},
	]
	return pal[clampi(floor_no - 1, 0, 4)]

static func _h(x: int, y: int, s: int) -> float:
	var n: int = (x * 73856093) ^ (y * 19349663) ^ (s * 83492791)
	n = (n ^ (n >> 13)) * 1274126177
	return float(n & 0xffff) / 65535.0

## レンガ(低解像度で生成 → 3倍に拡大)。wall=true: 奥の壁(暗め・低コントラスト) / false: 手前のブロック
static func bricks(floor_no: int, wall: bool) -> Texture2D:
	var key := "brick_%d_%s" % [floor_no, wall]
	if _cache.has(key):
		return _cache[key]
	var pal := palette(floor_no)
	var base: Color = pal["wall"] if wall else pal["block"]
	var bw := 16
	var bh := 8
	var w := 32
	var hgt := 32
	var img := Image.create(w, hgt, false, Image.FORMAT_RGBA8)
	for y in range(hgt):
		var row: int = y / bh
		var off: int = (bw / 2) * (row % 2)
		for x in range(w):
			var bx: int = (x + off) % w
			var col_i: int = bx / bw
			var in_x: int = bx % bw
			var in_y: int = y % bh
			var v: float = 0.82 + 0.3 * _h(col_i, row, floor_no)
			var c := base * v
			c.a = 1.0
			# モルタル(暗い目地)
			if in_y == bh - 1 or in_x == 0:
				c = base * (0.45 if wall else 0.5)
				c.a = 1.0
			elif in_y == 0 or in_x == 1:
				c = base * (v * (1.12 if wall else 1.25))
				c.a = 1.0
			# 粒状のノイズ
			var nz: float = (_h(x, y, 5 + floor_no) - 0.5) * 0.12
			c = Color(clampf(c.r + nz, 0, 1), clampf(c.g + nz, 0, 1), clampf(c.b + nz, 0, 1), 1.0)
			img.set_pixel(x, y, c)
	img.resize(w * 3, hgt * 3, Image.INTERPOLATE_NEAREST)
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex

## 洞窟の岩タイル用 TileSet。アトラス = 横16(開口マスク: 1上 2右 4下 8左) × 縦4(レンガ4象限)。
## 開いた辺には、ギザギザの黒い岩の縁(シルエット)と細いハイライトを入れる。
static func _edge_noise(t: int, k: int) -> float:
	var u: float = TAU * float(t) / 48.0
	return sin(u * 2.0 + k * 1.3) * 1.6 + sin(u * 5.0 + k * 2.1) * 1.0 + sin(u * 9.0 + k * 0.7) * 0.6

static func cave_tileset(floor_no: int) -> TileSet:
	var key := "cave_ts_%d" % floor_no
	if _cache.has(key):
		return _cache[key]
	var pal := palette(floor_no)
	var base_img: Image = bricks(floor_no, false).get_image()
	var rim := Color(0.012, 0.012, 0.03)
	var blk: Color = pal["block"]
	var hi := Color(minf(blk.r * 1.7, 1.0), minf(blk.g * 1.7, 1.0), minf(blk.b * 1.7, 1.0), 1.0)
	var atlas := Image.create(16 * 48, 4 * 48, false, Image.FORMAT_RGBA8)
	for mask in range(16):
		for q in range(4):
			var qx: int = (q % 2) * 48
			var qy: int = (q / 2) * 48
			for y in range(48):
				for x in range(48):
					var col: Color = base_img.get_pixel(qx + x, qy + y)
					col = col * 0.85
					col.a = 1.0
					var dmin := 999.0
					if mask & 1:
						dmin = minf(dmin, float(y) + _edge_noise(x, 0))
					if mask & 2:
						dmin = minf(dmin, float(47 - x) + _edge_noise(y, 1))
					if mask & 4:
						dmin = minf(dmin, float(47 - y) + _edge_noise(x, 2))
					if mask & 8:
						dmin = minf(dmin, float(x) + _edge_noise(y, 3))
					if dmin < 7.0:
						col = rim
					elif dmin < 9.5:
						col = col.lerp(hi, 0.55)
					elif dmin < 16.0:
						col = col * (0.72 + 0.28 * (dmin - 9.5) / 6.5)
						col.a = 1.0
					atlas.set_pixel(mask * 48 + x, q * 48 + y, col)
	var ts := TileSet.new()
	ts.tile_size = Vector2i(48, 48)
	var src := TileSetAtlasSource.new()
	src.texture = ImageTexture.create_from_image(atlas)
	src.texture_region_size = Vector2i(48, 48)
	ts.add_source(src, 0)
	for mask in range(16):
		for q in range(4):
			src.create_tile(Vector2i(mask, q))
	_cache[key] = ts
	return ts

## 城壁タイル(直線的な石積み)。開いた上辺は明るい笠石、横は暗い縁、下は影。
static func castle_tileset(floor_no: int) -> TileSet:
	var key := "castle_ts_%d" % floor_no
	if _cache.has(key):
		return _cache[key]
	var pal := palette(floor_no)
	var base_img: Image = bricks(floor_no, false).get_image()
	var stone := Color(0.62, 0.64, 0.66)
	var cap: Color = (pal["block"] as Color).lerp(stone, 0.55)
	cap = Color(minf(cap.r * 1.55, 1.0), minf(cap.g * 1.55, 1.0), minf(cap.b * 1.55, 1.0), 1.0)
	var atlas := Image.create(16 * 48, 4 * 48, false, Image.FORMAT_RGBA8)
	for mask in range(16):
		for q in range(4):
			var qx: int = (q % 2) * 48
			var qy: int = (q / 2) * 48
			for y in range(48):
				for x in range(48):
					var col: Color = base_img.get_pixel(qx + x, qy + y)
					col = col.lerp(stone * 0.7, 0.4) * 1.05
					col.a = 1.0
					if (mask & 1) and y < 14:
						# 笠石: 明るい石の段(縦目地は24pxごと)
						col = cap * (0.92 if (x / 24) % 2 == 0 else 1.05)
						if y >= 11:
							col = cap * 0.55
						elif x % 24 == 0:
							col = cap * 0.6
						col.a = 1.0
					if (mask & 4) and y > 40:
						col = col * (0.55 - 0.04 * float(y - 40))
						col.a = 1.0
					if (mask & 2) and x > 43:
						col = col * 0.45
						col.a = 1.0
					if (mask & 8) and x < 4:
						col = col * 0.45
						col.a = 1.0
					atlas.set_pixel(mask * 48 + x, q * 48 + y, col)
	var ts := TileSet.new()
	ts.tile_size = Vector2i(48, 48)
	var src := TileSetAtlasSource.new()
	src.texture = ImageTexture.create_from_image(atlas)
	src.texture_region_size = Vector2i(48, 48)
	ts.add_source(src, 0)
	for mask in range(16):
		for q in range(4):
			src.create_tile(Vector2i(mask, q))
	_cache[key] = ts
	return ts

# ---- 領域(ネイティブ座標) ----
static func ceil_rect(i: int) -> Rect2:
	return Rect2(32 + 16 * (i % 12), 0, 16, 16)

static func stalac_rect(i: int) -> Rect2:
	return Rect2(128 + 16 * (i % 6), 16, 16, 16)

static func mush_rect(i: int) -> Rect2:
	return Rect2(80 + 16 * (i % 3), 16, 16, 16)

static func crystal_rect(i: int) -> Rect2:
	return Rect2(32 + 16 * (i % 3), 16, 16, 16)

static func chain_rect() -> Rect2:
	return Rect2(16, 0, 16, 16)

static func moss_rect() -> Rect2:
	return Rect2(224, 160, 80, 22)

static func drip_rect(i: int) -> Rect2:
	return [Rect2(224, 224, 80, 36), Rect2(224, 272, 80, 36), Rect2(224, 320, 80, 36)][i % 3]

static func ring_rect(frame: int) -> Rect2:
	return Rect2(36 * (frame % 14), 102, 36, 51)

static func rock_rect() -> Rect2:
	return Rect2(0, 0, 36, 51)
