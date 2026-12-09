class_name Defs
extends RefCounted
## ゲームデータ定義(素材・武器・敵・スプライト)

const CH := "res://Assets/Chara/"
const BS := "res://Assets/Chara/Enemy/Boss/Sprites/"

# ---------------- 素材 ----------------
const MAT_ORDER := ["scrap", "bone", "soul", "nectar", "core"]
const MATS := {
	"scrap": {"name": "スクラップ", "col": Color("b4b4c0")},
	"bone": {"name": "骨片", "col": Color("efe6c8")},
	"soul": {"name": "魂片", "col": Color("7fd4ff")},
	"nectar": {"name": "花蜜", "col": Color("ffb040")},
	"core": {"name": "核", "col": Color("ff5a80")},
}

# ---------------- 武器 ----------------
# mult: ダメージ倍率 / cd: 攻撃間隔(秒) / hit: 攻撃判定が出るタイミング(0-1)
const WTYPES := {
	"scythe": {"name": "鎌", "mult": 1.0, "cd": 0.5, "hit": 0.35, "rng": 105.0, "arc": 2.6, "anim": "slash", "kb": 260.0,
		"desc": "前方扇状に薙ぐ。バランス型"},
	"spear": {"name": "槍", "mult": 1.2, "cd": 0.62, "hit": 0.4, "rng": 185.0, "width": 30.0, "anim": "double", "kb": 200.0,
		"desc": "直線に貫通。リーチが長い"},
	"hammer": {"name": "槌", "mult": 2.6, "cd": 1.15, "hit": 0.55, "rng": 85.0, "rad": 120.0, "anim": "smash", "kb": 520.0,
		"desc": "叩きつけて範囲攻撃。遅いが重い"},
}
const TIER_DMG := [14.0, 32.0, 68.0]
const TIER_NAME := ["Ⅰ", "Ⅱ", "Ⅲ"]
const MAX_LVL := 20

# 製作レシピ: 素材を大量に消費する
const RECIPES := [
	{"id": "s1", "type": "scythe", "tier": 1, "name": "錆びた鎌", "cost": {"scrap": 80}},
	{"id": "p1", "type": "spear", "tier": 1, "name": "錆びた槍", "cost": {"scrap": 120, "bone": 30}},
	{"id": "h1", "type": "hammer", "tier": 1, "name": "屑鉄の槌", "cost": {"scrap": 200, "bone": 60}},
	{"id": "s2", "type": "scythe", "tier": 2, "name": "骨喰みの大鎌", "cost": {"scrap": 600, "bone": 400, "soul": 80}},
	{"id": "p2", "type": "spear", "tier": 2, "name": "蜜漬けの槍", "cost": {"scrap": 500, "bone": 200, "nectar": 300}},
	{"id": "h2", "type": "hammer", "tier": 2, "name": "魂喰らいの槌", "cost": {"scrap": 900, "bone": 300, "soul": 300}},
	{"id": "s3", "type": "scythe", "tier": 3, "name": "終焉の大鎌", "cost": {"scrap": 2500, "bone": 1200, "soul": 800, "core": 15}},
	{"id": "p3", "type": "spear", "tier": 3, "name": "終焉の槍", "cost": {"scrap": 2200, "bone": 900, "nectar": 900, "core": 15}},
	{"id": "h3", "type": "hammer", "tier": 3, "name": "終焉の槌", "cost": {"scrap": 3500, "bone": 1500, "soul": 1000, "core": 25}},
]
# 強化コスト(Lv0→1)。以降 x1.35^Lv で増える
const ENH_COST := {
	1: {"scrap": 40},
	2: {"scrap": 120, "bone": 60},
	3: {"scrap": 400, "bone": 200, "soul": 120, "core": 1},
}

# ---------------- スプライト ----------------
static func seq(dir: String, prefix: String, n: int) -> Array:
	var a: Array = []
	for i in range(1, n + 1):
		a.append("%s%s%d.png" % [dir, prefix, i])
	return a

static func make_frames(specs: Dictionary) -> SpriteFrames:
	var sf := SpriteFrames.new()
	sf.remove_animation("default")
	for an in specs:
		var s: Dictionary = specs[an]
		sf.add_animation(an)
		sf.set_animation_speed(an, float(s.get("fps", 10.0)))
		sf.set_animation_loop(an, bool(s.get("loop", true)))
		if s.has("files"):
			for f in s["files"]:
				sf.add_frame(an, load(f))
		else:
			var tex: Texture2D = load(s["path"])
			var fw: int = s["fw"]
			var fh: int = s["fh"]
			for i in range(int(s["n"])):
				var at := AtlasTexture.new()
				at.atlas = tex
				if s.get("vert", false):
					at.region = Rect2(0, i * fh, fw, fh)
				else:
					at.region = Rect2(i * fw, 0, fw, fh)
				sf.add_frame(an, at)
	return sf

static func anim_len(sf: SpriteFrames, an: String) -> float:
	return float(sf.get_frame_count(an)) / maxf(0.1, sf.get_animation_speed(an))

const _R := CH + "Player/Luneblade - Little Reaper v1.1/Sprite Sheet/"
const PLAYER := {
	"scale": 3.0, "cell": Vector2(144, 144), "anchor": Vector2(66.5, 79),
	"anims": {
		"idle": {"path": _R + "Idle.png", "fw": 144, "fh": 144, "n": 9, "fps": 8},
		"run": {"path": _R + "Run.png", "fw": 144, "fh": 144, "n": 8, "fps": 13},
		"slash": {"path": _R + "Slash.png", "fw": 144, "fh": 144, "n": 10, "fps": 20, "loop": false},
		"double": {"path": _R + "Double Slash.png", "fw": 144, "fh": 144, "n": 13, "fps": 22, "loop": false},
		"smash": {"path": _R + "Attack.png", "fw": 144, "fh": 144, "n": 23, "fps": 24, "loop": false},
		"dash": {"path": _R + "Dash.png", "fw": 144, "fh": 144, "n": 12, "fps": 30, "loop": false},
		"hurt": {"path": _R + "Hurt.png", "fw": 144, "fh": 144, "n": 3, "fps": 14, "loop": false},
		"death": {"path": _R + "Death.png", "fw": 144, "fh": 144, "n": 17, "fps": 12, "loop": false},
	},
}

const _T := CH + "Enemy/Toaster Bot/"
const _S := CH + "Enemy/Sorcerer Bot/"
const _G := CH + "Enemy/polargiant_76x50/"
const _F := CH + "Enemy/Flower Enemy/"
const _B := CH + "Enemy/Blinding Spider/"

# ai: chase / plant / caster / boss
# kinds: 攻撃種別 -> [アニメ名, 全体の長さ(秒), 判定タイミング(秒)]
static var ENEMIES: Dictionary = {
	"grunt": {
		"name": "トースターボット", "hp": 40.0, "spd": 105.0, "dmg": 9.0, "r": 18.0, "scale": 3.0,
		"ai": "chase", "kind": "melee", "reach": 52.0, "atk_dur": 0.85, "hit_at": 0.45, "atk_cd": 1.1,
		"cell": Vector2(106, 22), "anchor": Vector2(16.5, 18),
		"anims": {
			"idle": {"path": _T + "idle.png", "fw": 106, "fh": 22, "n": 5, "fps": 8},
			"move": {"path": _T + "run.png", "fw": 106, "fh": 22, "n": 8, "fps": 12},
			"attack": {"path": _T + "attack.png", "fw": 106, "fh": 22, "n": 11, "fps": 14, "loop": false},
			"death": {"path": _T + "death.png", "fw": 106, "fh": 22, "n": 5, "fps": 10, "loop": false},
		},
		"drops": {"scrap": [3, 8], "bone": [0, 2]},
	},
	"spider": {
		"name": "ブラインドスパイダー", "hp": 13.0, "spd": 165.0, "dmg": 4.0, "r": 11.0, "scale": 3.0,
		"ai": "chase", "kind": "melee", "reach": 26.0, "atk_dur": 0.4, "hit_at": 0.2, "atk_cd": 0.7, "aggro": 800.0,
		"cell": Vector2(16, 16), "anchor": Vector2(8, 14),
		"anims": {
			"idle": {"path": _B + "static idle.png", "fw": 16, "fh": 16, "n": 1, "fps": 1},
			"move": {"path": _B + "walk 16x16.png", "fw": 16, "fh": 16, "n": 6, "fps": 14, "vert": true},
			"attack": {"path": _B + "walk 16x16.png", "fw": 16, "fh": 16, "n": 6, "fps": 20, "vert": true},
			"death": {"path": _B + "deah 16x16.png", "fw": 16, "fh": 16, "n": 6, "fps": 14, "vert": true, "loop": false},
		},
		"drops": {"scrap": [1, 4]},
	},
	"flower": {
		"name": "プランテラ", "hp": 90.0, "spd": 0.0, "dmg": 20.0, "r": 22.0, "scale": 2.8,
		"ai": "plant", "kind": "melee", "reach": 95.0, "atk_dur": 1.0, "hit_at": 0.5, "atk_cd": 1.6,
		"cell": Vector2(32, 32), "anchor": Vector2(16, 30),
		"anims": {
			"idle": {"path": _F + "move 32x32.png", "fw": 32, "fh": 32, "n": 5, "fps": 7, "vert": true},
			"attack": {"path": _F + "attack 32x32.png", "fw": 32, "fh": 32, "n": 12, "fps": 12, "vert": true, "loop": false},
			"death": {"path": _F + "death 32x32.png", "fw": 32, "fh": 32, "n": 4, "fps": 8, "vert": true, "loop": false},
		},
		"kinds": {"melee": ["attack", 1.0, 0.5], "spit": ["attack", 1.0, 0.45]},
		"drops": {"nectar": [4, 12], "scrap": [0, 3]},
	},
	"caster": {
		"name": "ソーサラーボット", "hp": 55.0, "spd": 90.0, "dmg": 9.0, "r": 20.0, "scale": 1.7,
		"ai": "caster", "kind": "fan", "reach": 600.0, "atk_dur": 0.9, "hit_at": 0.5, "atk_cd": 2.4,
		"cell": Vector2(118, 107), "anchor": Vector2(52.5, 101),
		"anims": {
			"idle": {"path": _S + "idle.png", "fw": 118, "fh": 107, "n": 5, "fps": 7},
			"move": {"path": _S + "walk.png", "fw": 118, "fh": 107, "n": 5, "fps": 8},
			"attack": {"path": _S + "attack 1.png", "fw": 118, "fh": 107, "n": 8, "fps": 10, "loop": false},
			"death": {"path": _S + "death.png", "fw": 118, "fh": 107, "n": 6, "fps": 10, "loop": false},
		},
		"drops": {"soul": [3, 9], "scrap": [1, 4]},
	},
	"giant": {
		"name": "ポーラージャイアント", "hp": 260.0, "spd": 62.0, "dmg": 26.0, "r": 34.0, "scale": 3.2,
		"ai": "chase", "kind": "slam", "reach": 120.0, "atk_dur": 1.5, "hit_at": 1.0, "atk_cd": 2.0, "slam_r": 130.0,
		"cell": Vector2(76, 50), "anchor": Vector2(38, 36),
		"anims": {
			"idle": {"path": _G + "polargiant_idle.png", "fw": 76, "fh": 50, "n": 4, "fps": 6},
			"move": {"path": _G + "polargiant_move.png", "fw": 76, "fh": 50, "n": 8, "fps": 8},
			"attack": {"path": _G + "polargiant_attack.png", "fw": 76, "fh": 50, "n": 20, "fps": 13, "loop": false},
			"death": {"path": _G + "polargiant_death.png", "fw": 76, "fh": 50, "n": 5, "fps": 8, "loop": false},
		},
		"drops": {"bone": [10, 26], "soul": [0, 6], "core": [0, 1], "scrap": [5, 12]},
	},
	"boss": {
		"name": "サラマンダーウィッチ", "hp": 1800.0, "spd": 95.0, "dmg": 18.0, "r": 46.0, "scale": 3.6,
		"ai": "boss", "kind": "melee", "reach": 170.0, "atk_dur": 1.2, "hit_at": 0.6, "atk_cd": 1.6, "aggro": 2000.0,
		"cell": Vector2(64, 64), "anchor": Vector2(34, 56),
		"anims": {
			"idle": {"files": seq(BS + "Idle/", "Idle", 9), "fps": 8},
			"move": {"files": seq(BS + "Move/Full/", "Move", 13), "fps": 12},
			"cast": {"files": seq(BS + "Casts/FastCast/NoGlow/", "FastCast", 14), "fps": 14, "loop": false},
			"combo": {"files": seq(BS + "Attacks/ComboAtk/Full/", "ComboAtk", 28), "fps": 24, "loop": false},
			"death": {"files": seq(BS + "Death/", "Die", 30), "fps": 12, "loop": false},
		},
		"kinds": {"melee": ["combo", 1.2, 0.6], "ring": ["cast", 1.0, 0.55], "fan": ["cast", 1.0, 0.55], "summon": ["cast", 1.1, 0.6]},
		"drops": {"scrap": [200, 300], "bone": [100, 160], "soul": [80, 140], "nectar": [60, 100], "core": [12, 20]},
	},
}
