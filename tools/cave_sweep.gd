extends SceneTree
## 洞窟生成のシード掃引: godot --headless --path . --script res://tools/cave_sweep.gd
## 到達不能(再生成が必要)になる率・岩の密度・所要時間を出す。
func _initialize() -> void:
	var fails := 0
	var total_solid := 0.0
	var total_cells := 0.0
	var tries_hist := {}
	var n := 300
	var t0 := Time.get_ticks_msec()
	for seed_v in range(n):
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_v * 7919 + 13
		var cols: int = int(rng.randf_range(2600.0, 3900.0) / Cave.T)
		var nd: int = 1 + seed_v % 3
		var g := {}
		var tries := 0
		for a in range(14):
			tries += 1
			g = Cave.generate_castle(rng, cols, nd)
			if not g.is_empty():
				break
		tries_hist[tries] = int(tries_hist.get(tries, 0)) + 1
		if g.is_empty():
			fails += 1
			continue
		var s := 0
		for c in range(cols):
			for h in range(Cave.R):
				if Cave.solid(g, c, h):
					s += 1
		total_solid += s
		total_cells += cols * Cave.R
	print("seeds=%d  failed(after 14 tries)=%d  rock density=%.1f%%  time=%d ms" % [n, fails, 100.0 * total_solid / maxf(total_cells, 1.0), Time.get_ticks_msec() - t0])
	print("tries histogram: ", tries_hist)
	quit(0 if fails == 0 else 1)
