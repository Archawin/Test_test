extends SceneTree
# Basin value, biggest accumulation and share of economic pools, per region and level.
# Values: $M per MMboe (oil, gas) and a typical well cost.
const V := {classic = [0.5, 0.3, 12.0], got = [18.75, 18.75, 3.0]}
func _init():
	for st in ["classic", "got"]:
		for lvl in [1, 2, 3, 5]:
			var tot := 0.0; var big := 0.0; var n := 16; var pools := 0; var econ := 0
			for s in n:
				var b := Basin.new(); b.generate(s * 31 + lvl * 911, lvl, st)
				var k := b.boe_per_cell()
				var best := 0.0
				for p in b.pools:
					if p.oil_cells == 0:
						continue
					var v: float = ((p.oil_cells - p.gas_cells) * V[st][0] + p.gas_cells * V[st][1]) * k
					tot += v; best = maxf(best, v); pools += 1
					if v > V[st][2]:
						econ += 1
				big += best
			print("%s L%d: basin $%.1fM, biggest pool $%.1fM, well $%.1fM, economic pools %d/%d"
				% [st, lvl, tot / n, big / n, V[st][2], econ, pools])
	quit()
