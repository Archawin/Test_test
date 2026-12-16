extends SceneTree
# Average basin value and biggest single accumulation, per region and level.
const V := {classic = [0.5, 0.3, 12.0], got = [0.55, 0.35, 7.0]}
func _init():
	for st in ["classic", "got"]:
		for lvl in [1, 2, 3, 5]:
			var tot := 0.0; var big := 0.0; var n := 16
			for s in n:
				var b := Basin.new(); b.generate(s * 31 + lvl * 911, lvl, st)
				var best := 0.0
				for p in b.pools:
					var v: float = (p.oil_cells - p.gas_cells) * V[st][0] + p.gas_cells * V[st][1]
					tot += v; best = maxf(best, v)
				big += best
			print("%s L%d: basin $%dM, biggest pool $%dM, well $%dM" % [st, lvl, tot / n, big / n, V[st][2]])
	quit()
