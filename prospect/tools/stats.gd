extends SceneTree
func _init():
	for lvl in [1, 2, 3, 5]:
		var t := Time.get_ticks_msec()
		var good := 0
		var kinds := {}
		var oilsum := 0
		var n := 25
		for s in n:
			var b := Basin.new(); b.generate(s * 7 + lvl * 1000, lvl)
			if b.puzzle_score() >= 1.0: good += 1
			oilsum += b.total_oil_cells()
			for p in b.pools:
				if p.cells.size() < 5: continue
				var st = "OIL" if p.charged and p.oil_cells >= p.cells.size() else ("UNDER" if p.charged else ("LATE" if p.late else ("DRAINED" if p.reached else "NOROUTE")))
				var k = p.kind + " " + st
				kinds[k] = kinds.get(k, 0) + 1
		print("level %d: good %d/%d  avg oil %d  ms/basin %d" % [lvl, good, n, oilsum / n, (Time.get_ticks_msec() - t) / n])
		print("   ", kinds)
	quit()
