extends SceneTree
func _init():
	for lvl in [1, 3, 5]:
		var t := Time.get_ticks_msec()
		var good := 0; var hc := 0; var gas := 0; var kinds := {}
		var n := 20
		for s in n:
			var b := Basin.new(); b.generate(s * 11 + lvl * 777, lvl, "got")
			if b.puzzle_score() >= 1.0: good += 1
			for p in b.pools:
				hc += p.oil_cells; gas += p.gas_cells
				if p.cells.size() >= 4:
					var st = ("GAS" if p.gas_cells > 0 else "OIL") if p.charged else ("LATE" if p.late else ("DRAINED" if p.reached else "NOROUTE"))
					var k = p.kind + " " + st
					kinds[k] = kinds.get(k, 0) + 1
		print("got level %d: good %d/%d avg HC %d (gas %d) ms %d" % [lvl, good, n, hc / n, gas / n, (Time.get_ticks_msec() - t) / n])
		print("   ", kinds)
	quit()
