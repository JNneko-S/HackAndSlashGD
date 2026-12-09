class_name Defs
extends RefCounted
## ゲームデータ定義(素材・武器・敵・スプライト)

const CH := "res://Assets/Chara/"
const BS := "res://Assets/Chara/Enemy/Boss/Sprites/"

# ---------------- 素材 ----------------
const MAT_ORDER := ["scrap", "bone", "soul", "nectar", "core", "void"]
const MATS := {
	"scrap": {"name": "スクラップ", "col": Color("b4b4c0")},
	"bone": {"name": "骨片", "col": Color("efe6c8")},
	"soul": {"name": "魂片", "col": Color("7fd4ff")},
	"nectar": {"name": "花蜜", "col": Color("ffb040")},
	"core": {"name": "核", "col": Color("ff5a80")},
	"void": {"name": "虚無の結晶", "col": Color("b45cff")},
}

# ---------------- 錬成(レア素材の生成) ----------------
# 素材を大量に消費してレア素材を作る。レア素材は敵からのドロップでも手に入る
# crit: 大成功(出力2倍)の確率
const TRANSMUTES := [
	{"id": "t_soul", "out": "soul", "n": 4, "cost": {"scrap": 220, "bone": 160}, "crit": 0.08},
	{"id": "t_nectar", "out": "nectar", "n": 4, "cost": {"scrap": 260, "bone": 100}, "crit": 0.08},
	{"id": "t_core", "out": "core", "n": 1, "cost": {"bone": 400, "soul": 120, "nectar": 120}, "crit": 0.06},
	{"id": "t_void", "out": "void", "n": 1, "cost": {"scrap": 1500, "core": 10, "soul": 250, "nectar": 250}, "crit": 0.04},
]

# 敵ごとのレアドロップ(確率抽選)。階層が深いほど確率が上がる
const RARE_DROPS := {
	"grunt": [{"mat": "core", "p": 0.006, "n": 1}],
	"caster": [{"mat": "core", "p": 0.02, "n": 1}],
	"flower": [{"mat": "core", "p": 0.01, "n": 1}],
	"giant": [{"mat": "core", "p": 0.18, "n": 1}, {"mat": "void", "p": 0.03, "n": 1}],
	"boss": [{"mat": "void", "p": 1.0, "n": 3}],
}

# ---------------- 武器 ----------------
# mult: ダメージ倍率 / cd: 攻撃間隔(秒) / hit: 攻撃判定が出るタイミング(0-1)
const WTYPES := {
	"scythe": {"name": "鎌", "mult": 1.0, "cd": 0.5, "hit": 0.35, "rng": 120.0, "arc": 2.6, "anim": "slash", "kb": 300.0,
		"desc": "マウス方向に扇状に薙ぐ。バランス型"},
	"spear": {"name": "槍", "mult": 1.2, "cd": 0.62, "hit": 0.4, "rng": 210.0, "width": 34.0, "anim": "double", "kb": 220.0,
		"desc": "マウス方向へ直線に貫通。リーチが長い"},
	"hammer": {"name": "槌", "mult": 2.6, "cd": 1.15, "hit": 0.5, "rng": 95.0, "rad": 130.0, "anim": "smash", "kb": 560.0,
		"desc": "足元を叩いて範囲攻撃。遅いが重い"},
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

# ---------------- ビルド(装備) ----------------
# 防具3種 + 護符2枠。同じセットを揃えるとセットボーナスが付く
const SLOTS := ["head", "body", "charm_a", "charm_b"]
const SLOT_NAME := {"head": "兜", "body": "鎧", "charm_a": "護符Ⅰ", "charm_b": "護符Ⅱ"}
const SLOT_CLASS := {"head": "head", "body": "body", "charm_a": "charm", "charm_b": "charm"}

# エレメント色 = ビルドのVFX色
const SETS := {
	"rust": {"name": "錆鉄", "mat": "scrap", "tier": 1, "col": Color("ffa24a"), "col2": Color("ffe2a8"),
		"b2": {"dr": 0.10}, "b2t": "被ダメージ -10%",
		"b4t": "被弾時、周囲へ金属片の反撃衝撃波(1.5秒に1回)",
		"names": {"head": "錆鉄の兜", "body": "錆鉄の鎧", "charm": "錆鉄の護符"}},
	"bone": {"name": "骨牙", "mat": "bone", "tier": 1, "col": Color("f2e9c6"), "col2": Color("ffffff"),
		"b2": {"crit": 0.10}, "b2t": "会心率 +10%",
		"b4t": "会心時、近くの敵3体へ骨の刃が追撃(60%)",
		"names": {"head": "骨牙の兜", "body": "骨牙の鎧", "charm": "骨牙の護符"}},
	"soul": {"name": "魂喰", "mat": "soul", "tier": 2, "col": Color("5fd0ff"), "col2": Color("d8f6ff"),
		"b2": {"heal_kill": 0.02}, "b2t": "撃破時 最大HPの2%回復",
		"b4t": "撃破時、魂が爆ぜて周囲を攻撃(攻撃力の120%)",
		"names": {"head": "魂喰の兜", "body": "魂喰の鎧", "charm": "魂喰の護符"}},
	"nectar": {"name": "蜜炎", "mat": "nectar", "tier": 2, "col": Color("ffb030"), "col2": Color("fff0b0"),
		"b2": {"aspd": 0.12, "spd": 0.10}, "b2t": "攻撃速度 +12% / 移動速度 +10%",
		"b4t": "攻撃が敵を燃やす(3秒間、攻撃力の35%/秒)",
		"names": {"head": "蜜炎の兜", "body": "蜜炎の鎧", "charm": "蜜炎の護符"}},
	"void": {"name": "虚無", "mat": "void", "tier": 3, "col": Color("c060ff"), "col2": Color("ffd0ff"),
		"b2": {"atk": 0.20, "dash_cd": 0.25}, "b2t": "攻撃力 +20% / ダッシュCT -25%",
		"b4t": "ダッシュ軌跡に虚無の亀裂が残り敵を刻む(2秒)",
		"names": {"head": "虚無の兜", "body": "虚無の鎧", "charm": "虚無の護符"}},
}

# アフィックス: base は tier1 の値。lo/hi は乱数幅
const AFFIXES := {
	"atk": {"name": "攻撃力", "base": 0.08, "pct": true},
	"crit": {"name": "会心率", "base": 0.04, "pct": true},
	"crit_dmg": {"name": "会心ダメージ", "base": 0.20, "pct": true},
	"aspd": {"name": "攻撃速度", "base": 0.06, "pct": true},
	"spd": {"name": "移動速度", "base": 0.06, "pct": true},
	"hp": {"name": "最大HP", "base": 0.10, "pct": true},
	"dr": {"name": "被ダメージ軽減", "base": 0.04, "pct": true},
	"lifesteal": {"name": "与ダメ吸収", "base": 0.01, "pct": true},
	"drop": {"name": "素材ドロップ", "base": 0.10, "pct": true},
	"reach": {"name": "攻撃範囲", "base": 0.07, "pct": true},
	"dash_cd": {"name": "ダッシュCT短縮", "base": 0.06, "pct": true},
}
# 部位ごとの基本性能(固定)
const SLOT_BASE := {
	"head": {"hp_flat": 30.0},
	"body": {"hp_flat": 55.0, "dr": 0.03},
	"charm": {"atk": 0.05},
}
# 装備製作コスト(部位係数 × セットtier)。主素材を大量に消費する
const SLOT_COST := {"head": 1.0, "body": 1.4, "charm": 0.8}
# 再錬成(アフィックス振り直し)の基本コスト
const REROLL_BASE := {"scrap": 150, "bone": 60}

static func gear_cost(set_id: String, slot: String) -> Dictionary:
	var st: Dictionary = SETS[set_id]
	var f: float = SLOT_COST[SLOT_CLASS.get(slot, slot)]
	var t: int = int(st["tier"])
	var c := {"scrap": int(300.0 * f * pow(2.2, t - 1)), "bone": int(100.0 * f * t)}
	var m: String = st["mat"]
	match m:
		"scrap":
			c["scrap"] = int(c["scrap"]) + int(250.0 * f)
		"bone":
			c["bone"] = int(c["bone"]) + int(260.0 * f)
		"soul", "nectar":
			c[m] = int(130.0 * f)
		"void":
			c["void"] = int(ceil(5.0 * f))
			c["core"] = int(ceil(8.0 * f))
	return c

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
			for i in range(int(s.get("from", 0)), int(s["n"])):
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
		"jump": {"path": _R + "Jump.png", "fw": 144, "fh": 144, "n": 4, "fps": 12, "loop": false},
		"fall": {"path": _R + "Fall.png", "fw": 144, "fh": 144, "n": 4, "fps": 10},
		"slash": {"path": _R + "Slash.png", "fw": 144, "fh": 144, "n": 10, "fps": 20, "loop": false},
		"double": {"path": _R + "Double Slash.png", "fw": 144, "fh": 144, "n": 13, "fps": 22, "loop": false},
		# Attack.png は前半12フレームがほぼ空(透明)なので後半だけ使う
		"smash": {"path": _R + "Attack.png", "fw": 144, "fh": 144, "n": 23, "from": 12, "fps": 24, "loop": false},
		"dash": {"path": _R + "Dash.png", "fw": 144, "fh": 144, "n": 12, "fps": 30, "loop": false},
		"hurt": {"path": _R + "Hurt.png", "fw": 144, "fh": 144, "n": 3, "fps": 14, "loop": false},
		"death": {"path": _R + "Death.png", "fw": 144, "fh": 144, "n": 11, "fps": 12, "loop": false},
	},
}

const _T := CH + "Enemy/Toaster Bot/"
const _S := CH + "Enemy/Sorcerer Bot/"
const _G := CH + "Enemy/polargiant_76x50/"
const _F := CH + "Enemy/Flower Enemy/"
const _B := CH + "Enemy/Blinding Spider/"

# ai: walker(近接) / caster(遠距離) / plant(固定) / boss
# melee.steps: 連続攻撃(コンボ)。dur=その段の長さ, hit=判定が出る時刻, dmg=倍率, reach=リーチ, lunge=踏み込み速度, slam=範囲叩きつけ半径
# shot.kind: accel / lob / burst / rain (弾の軌道は main.gd の add_proj + イージングで表現)
static var ENEMIES: Dictionary = {
	"grunt": {
		"name": "トースターボット", "hp": 40.0, "spd": 110.0, "dmg": 9.0, "r": 22.0, "hh": 30.0, "scale": 3.0,
		"ai": "walker", "reach": 64.0, "atk_cd": 1.2,
		"melee": {"anim": "attack", "steps": [{"dur": 0.85, "hit": 0.45, "dmg": 1.0, "reach": 70.0, "lunge": 200.0}]},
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
		"name": "ブラインドスパイダー", "hp": 13.0, "spd": 175.0, "dmg": 4.0, "r": 16.0, "hh": 16.0, "scale": 3.0,
		"ai": "walker", "reach": 38.0, "atk_cd": 0.8, "aggro": 800.0, "jump": 300.0,
		"melee": {"anim": "attack", "steps": [{"dur": 0.4, "hit": 0.2, "dmg": 1.0, "reach": 44.0, "lunge": 260.0}]},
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
		"name": "プランテラ", "hp": 90.0, "spd": 0.0, "dmg": 20.0, "r": 26.0, "hh": 45.0, "scale": 2.8,
		"ai": "plant", "reach": 110.0, "atk_cd": 1.8,
		"melee": {"anim": "attack", "steps": [{"dur": 1.0, "hit": 0.5, "dmg": 1.0, "reach": 120.0, "lunge": 0.0}]},
		"shot": {"kind": "lob", "anim": "attack", "dur": 1.0, "t": 0.45, "range": 720.0},
		"cell": Vector2(32, 32), "anchor": Vector2(16, 30),
		"anims": {
			"idle": {"path": _F + "move 32x32.png", "fw": 32, "fh": 32, "n": 5, "fps": 7, "vert": true},
			"attack": {"path": _F + "attack 32x32.png", "fw": 32, "fh": 32, "n": 12, "fps": 12, "vert": true, "loop": false},
			"death": {"path": _F + "death 32x32.png", "fw": 32, "fh": 32, "n": 4, "fps": 8, "vert": true, "loop": false},
		},
		"drops": {"nectar": [4, 12], "scrap": [0, 3]},
	},
	"caster": {
		"name": "ソーサラーボット", "hp": 55.0, "spd": 95.0, "dmg": 10.0, "r": 22.0, "hh": 36.0, "scale": 1.7,
		"ai": "caster", "reach": 0.0, "atk_cd": 2.6, "min": 300.0, "max": 480.0,
		"shot": {"kind": "accel", "anim": "attack", "dur": 0.9, "t": 0.5, "range": 760.0},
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
		"name": "ポーラージャイアント", "hp": 260.0, "spd": 70.0, "dmg": 24.0, "r": 40.0, "hh": 60.0, "scale": 3.2,
		"ai": "walker", "reach": 170.0, "atk_cd": 2.2, "jump": 150.0,
		"melee": {"anim": "attack", "steps": [
			{"dur": 0.9, "hit": 0.48, "dmg": 1.0, "reach": 180.0, "lunge": 260.0},
			{"dur": 0.9, "hit": 0.48, "dmg": 1.0, "reach": 180.0, "lunge": 260.0},
			{"dur": 1.4, "hit": 0.72, "dmg": 1.8, "reach": 200.0, "lunge": 0.0, "slam": 170.0},
		]},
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
		"name": "サラマンダーウィッチ", "hp": 1800.0, "spd": 110.0, "dmg": 18.0, "r": 55.0, "hh": 80.0, "scale": 3.6,
		"ai": "boss", "reach": 200.0, "atk_cd": 1.6, "aggro": 3000.0,
		"melee": {"anim": "combo", "one_anim": true, "steps": [
			{"dur": 0.5, "hit": 0.42, "dmg": 1.0, "reach": 210.0, "lunge": 300.0},
			{"dur": 0.4, "hit": 0.34, "dmg": 1.0, "reach": 210.0, "lunge": 300.0},
			{"dur": 0.4, "hit": 0.34, "dmg": 1.0, "reach": 210.0, "lunge": 300.0},
			{"dur": 0.7, "hit": 0.55, "dmg": 1.7, "reach": 230.0, "lunge": 0.0, "slam": 190.0},
		]},
		"shots": {
			"burst": {"anim": "cast", "dur": 1.0, "t": 0.5},
			"rain": {"anim": "cast", "dur": 1.0, "t": 0.5},
			"fan": {"anim": "cast", "dur": 1.0, "t": 0.5},
			"summon": {"anim": "cast", "dur": 1.1, "t": 0.6},
		},
		"cell": Vector2(64, 64), "anchor": Vector2(34, 56),
		"anims": {
			"idle": {"files": seq(BS + "Idle/", "Idle", 9), "fps": 8},
			"move": {"files": seq(BS + "Move/Full/", "Move", 13), "fps": 12},
			"cast": {"files": seq(BS + "Casts/FastCast/NoGlow/", "FastCast", 14), "fps": 14, "loop": false},
			"dash": {"files": seq(BS + "Dash/Dashing/", "Dashing", 3), "fps": 12},
			"combo": {"files": seq(BS + "Attacks/ComboAtk/Full/", "ComboAtk", 28), "fps": 24, "loop": false},
			"death": {"files": seq(BS + "Death/", "Die", 30), "fps": 12, "loop": false},
		},
		"drops": {"scrap": [200, 300], "bone": [100, 160], "soul": [80, 140], "nectar": [60, 100], "core": [12, 20]},  # + RARE_DROPS: void
	},
}


# ---- 技(スキル): 敵のDriveを解析すると覚える。技スロット1〜3に装備して 1/2/3 キーで発動 ----
const DRIVE_NEED := 10
const SKILLS := {
	"whirl": {"name": "旋風", "src": "grunt", "cd": 5.0, "col": Color("ffb060"), "desc": "周囲を薙ぎ払う全方位斬り"},
	"shadow": {"name": "影縫い", "src": "spider", "cd": 6.0, "col": Color("b080ff"), "desc": "無敵で前方へ踏み込み、軌道上の敵を斬る"},
	"bloom": {"name": "再生の花", "src": "flower", "cd": 12.0, "col": Color("a0ff90"), "desc": "HPを18%回復し、花粉で周囲を傷つける"},
	"beam": {"name": "星屑の光線", "src": "caster", "cd": 7.0, "col": Color("80d0ff"), "desc": "狙った方向へ貫通する光線"},
	"samidare": {"name": "五月雨空間切断", "src": "boss", "cd": 18.0, "need": 1, "col": Color("9ac8ff"), "desc": "溜めて横一閃。空間ごと断ち、五月雨の斬撃のあと断裂が閉じて爆ぜる"},
	"quake": {"name": "大地割り", "src": "giant", "cd": 10.0, "col": Color("ff8050"), "desc": "足元から衝撃波を走らせ、大きく吹き飛ばす"},
}
const SKILL_ORDER := ["whirl", "shadow", "bloom", "beam", "quake", "samidare"]
