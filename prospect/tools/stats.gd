extends SceneTree
func _init():
	var t := Time.get_ticks_msec()
	var n_oil := 0; var n_decoy := 0; var n_late := 0; var good := 0
	var kinds := {}
	for s in 60:
		var b := Basin.new(); b.generate(s)
		var sc := b.puzzle_score()
		if sc >= 1.0: good += 1
		for p in b.pools:
			if p.cells.size() < 4: continue
			var k = p.kind + (" OIL" if p.charged else (" LATE" if p.late else " EMPTY"))
			kinds[k] = kinds.get(k, 0) + 1
		if s < 6:
			print("seed %d score %.1f pools %d oil_cells %d offset %d" % [s, sc, b.pools.size(), b.total_oil_cells(), b.offset_well_x])
	print("good puzzles: ", good, "/60  time ms ", Time.get_ticks_msec() - t)
	print(kinds)
	quit()
