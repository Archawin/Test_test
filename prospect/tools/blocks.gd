extends SceneTree
func _init():
	var counts := {}
	for s in 40:
		var b := Basin.new(); b.generate(s * 13 + 5000, 4)
		var k = b.block.get("kind", "none")
		counts[k] = counts.get(k, 0) + 1
		for p in b.pools:
			if p.cells.size() >= 5 and (p.kind == "Horst trap" or p.kind == "Graben trap"):
				var key = p.kind + (" OIL" if p.charged else "")
				counts[key] = counts.get(key, 0) + 1
	print(counts)
	quit()
