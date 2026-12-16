class_name Basin
extends RefCounted
## One generated prospect: a 2D cross-section built from a simple geologic
## history (deposition -> folding -> faulting -> charge), plus the oil
## migration result computed with invasion percolation (fill-and-spill).

const W := 120          # columns
const H := 80           # rows
const DX := 100.0       # metres per column
const DZ := 50.0        # metres per row
const MMBBL_PER_CELL := 1.0

enum { SHALE, SAND, SOURCE, LIME, BASE }

const LITH_NAME := ["Shale", "Sandstone", "Source rock", "Limestone", "Basement"]

var rng := RandomNumberGenerator.new()
var seed_value := 0

# Stratigraphy (restored state). Each: {lith, thick (rows), pinch_x (or -1)}
var layers: Array = []
# Structure
var tilt := 0.0          # rows of extra depth per column (regional dip)
var base_offset := 0.0
var fold_amp := 0.0      # rows of uplift at crest
var fold_x := 0.0
var fold_w := 0.0
var fault_x0 := 0.0      # fault column at surface
var fault_slope := 0.0   # columns per row (fault dips to the right)
var fault_throw := 0.0   # rows, hanging wall (right) moved down
# History (Ma; bigger = older)
var age_fold := 0
var age_fault := 0
var age_charge := 0
var oil_window_row := 0

# Present-day results
var lith := PackedByteArray()
var fill := PackedInt32Array()     # spill level per permeable cell
var pool_of := PackedInt32Array()  # pool index or -1
var pools: Array = []
var oil := PackedByteArray()       # 1 = oil-filled cell
var path := PackedByteArray()      # 1 = oil migrated through
var offset_well_x := 0


func generate(s: int) -> void:
	seed_value = s
	rng.seed = s
	_make_stratigraphy()
	_make_structure()
	_make_history()
	lith = _build_lith(true, true)
	var fl := _flood(lith)
	fill = fl
	_find_pools()
	_classify_timing()
	_migrate()
	_pick_offset_well()


# ---------------------------------------------------------------- geology

func _make_stratigraphy() -> void:
	layers.clear()
	# Overburden: alternating shales and leaky sands that reach the surface.
	for i in rng.randi_range(3, 4):
		layers.append({lith = SHALE, thick = rng.randf_range(3.0, 5.0), pinch_x = -1.0})
		layers.append({lith = SAND, thick = rng.randf_range(1.5, 2.5), pinch_x = -1.0})
	# Regional seal with a limestone marker.
	layers.append({lith = SHALE, thick = rng.randf_range(4.0, 6.0), pinch_x = -1.0})
	layers.append({lith = LIME, thick = rng.randf_range(1.2, 2.0), pinch_x = -1.0})
	# Target interval: reservoirs separated by shales.
	var n_res := rng.randi_range(2, 3)
	var pinch_i := rng.randi_range(0, n_res - 1) if rng.randf() < 0.55 else -1
	for i in n_res:
		layers.append({lith = SHALE, thick = rng.randf_range(2.0, 4.0), pinch_x = -1.0})
		var px := rng.randf_range(25.0, 70.0) if i == pinch_i else -1.0
		layers.append({lith = SAND, thick = rng.randf_range(2.2, 3.6), pinch_x = px})
	# Carrier sand directly on the source rock.
	layers.append({lith = SHALE, thick = rng.randf_range(2.0, 3.5), pinch_x = -1.0})
	layers.append({lith = SAND, thick = rng.randf_range(2.0, 3.0), pinch_x = -1.0})
	layers.append({lith = SOURCE, thick = rng.randf_range(4.0, 6.0), pinch_x = -1.0})
	layers.append({lith = LIME, thick = rng.randf_range(2.0, 3.0), pinch_x = -1.0})
	layers.append({lith = SHALE, thick = rng.randf_range(4.0, 8.0), pinch_x = -1.0})
	layers.append({lith = BASE, thick = 999.0, pinch_x = -1.0})


func _make_structure() -> void:
	tilt = rng.randf_range(0.06, 0.16)
	fold_amp = rng.randf_range(7.0, 14.0)
	fold_x = rng.randf_range(30.0, 90.0)
	fold_w = rng.randf_range(14.0, 26.0)
	fault_x0 = rng.randf_range(35.0, 85.0)
	fault_slope = rng.randf_range(0.25, 0.5)
	fault_throw = rng.randf_range(2.5, 9.0)
	# Put the target interval roughly mid-section.
	var target_top := 0.0
	for i in layers.size():
		if layers[i].lith == LIME:
			break
		target_top += layers[i].thick
	base_offset = rng.randf_range(26.0, 34.0) - target_top - tilt * W * 0.5 + fold_amp * 0.5


func _make_history() -> void:
	age_charge = rng.randi_range(12, 40)
	age_fold = rng.randi_range(8, 60)
	age_fault = rng.randi_range(5, 50)
	# Keep timing clear-cut: at least 3 Myr from the charge.
	if abs(age_fold - age_charge) < 3:
		age_fold += 4 if rng.randf() < 0.5 else -4
	if abs(age_fault - age_charge) < 3:
		age_fault += 4 if rng.randf() < 0.5 else -4
	age_fold = clampi(age_fold, 4, 65)
	age_fault = clampi(age_fault, 3, 65)
	oil_window_row = rng.randi_range(48, 60)


func uplift(x: float) -> float:
	return fold_amp * exp(-pow((x - fold_x) / fold_w, 2.0))


func fault_col(z: float) -> float:
	return fault_x0 + z * fault_slope


func layer_thick(i: int, x: float) -> float:
	var l: Dictionary = layers[i]
	if l.pinch_x < 0.0:
		return l.thick
	return l.thick * clampf((x - l.pinch_x) / 14.0, 0.0, 1.0)


## Lithology at fractional (column, row), present day or with structures removed.
func lith_at(x: float, z: float, with_fold := true, with_fault := true) -> int:
	var r := z - tilt * x - base_offset
	if with_fold:
		r += uplift(x)
	if with_fault and x > fault_col(z):
		r -= fault_throw
	if r < 0.0:
		return SHALE
	var acc := 0.0
	for i in layers.size():
		acc += layer_thick(i, x)
		if r < acc:
			return layers[i].lith
	return BASE


func _build_lith(with_fold: bool, with_fault: bool) -> PackedByteArray:
	var g := PackedByteArray()
	g.resize(W * H)
	for z in H:
		for x in W:
			g[z * W + x] = lith_at(x + 0.5, z + 0.5, with_fold, with_fault)
	return g


static func perm(l: int) -> bool:
	return l == SAND


# ---------------------------------------------------------------- physics

## Priority flood from outlets (surface and section edges). Returns, for each
## permeable cell, the shallowest depth oil there would have to pass through
## to escape. Cells with fill > row are inside a closed trap. Sealed bodies
## get H (fully closed).
func _flood(g: PackedByteArray) -> PackedInt32Array:
	var f := PackedInt32Array()
	f.resize(W * H)
	f.fill(-1)
	var buckets: Array = []
	for i in H + 1:
		buckets.append([])
	for i in W * H:
		if not perm(g[i]):
			continue
		var x := i % W
		var z := i / W
		if z == 0 or x == 0 or x == W - 1:
			f[i] = z
			buckets[z].append(i)
	var level := 0
	while level < H:
		if buckets[level].is_empty():
			level += 1
			continue
		var c: int = buckets[level].pop_back()
		for n in _nbrs(c):
			if f[n] != -1 or not perm(g[n]):
				continue
			var nl := maxi(level, n / W)
			f[n] = nl
			buckets[nl].append(n)
	for i in W * H:
		if perm(g[i]) and f[i] == -1:
			f[i] = H
	return f


func _nbrs(c: int) -> Array:
	var x := c % W
	var z := c / W
	var out := []
	if z > 0: out.append(c - W)
	if x > 0: out.append(c - 1)
	if x < W - 1: out.append(c + 1)
	if z < H - 1: out.append(c + W)
	return out


func _find_pools() -> void:
	pools.clear()
	pool_of = PackedInt32Array()
	pool_of.resize(W * H)
	pool_of.fill(-1)
	for i in W * H:
		if pool_of[i] != -1 or not perm(lith[i]) or fill[i] <= i / W:
			continue
		var id := pools.size()
		var cells := []
		var stack := [i]
		pool_of[i] = id
		var crest := i
		while not stack.is_empty():
			var c: int = stack.pop_back()
			cells.append(c)
			if c / W < crest / W:
				crest = c
			for n in _nbrs(c):
				if pool_of[n] == -1 and perm(lith[n]) and fill[n] > n / W and fill[n] == fill[i]:
					pool_of[n] = id
					stack.append(n)
		pools.append({
			cells = cells, crest = crest, spill = fill[i], charged = false,
			late = false, needs_fold = false, needs_fault = false,
			oil_cells = 0, found = false, kind = "",
		})


## Which structures a trap needs, and whether it existed at peak charge.
## We rebuild the section with the fold and/or fault removed and check
## whether the same rock is still inside a closure.
func _classify_timing() -> void:
	var variants := {}
	for key in [[false, true], [true, false], [false, false]]:
		var g := _build_lith(key[0], key[1])
		variants[key] = [g, _flood(g)]
	var fold_early := age_fold > age_charge
	var fault_early := age_fault > age_charge
	for p in pools:
		var t_nofold := _still_trapped(p, variants[[false, true]], true, false)
		var t_nofault := _still_trapped(p, variants[[true, false]], false, true)
		var t_none := _still_trapped(p, variants[[false, false]], true, true)
		var existed := true
		if not (fold_early and fault_early):
			if fold_early:
				existed = t_nofault
			elif fault_early:
				existed = t_nofold
			else:
				existed = t_none
		p.late = not existed and not t_none
		p.needs_fold = not t_nofold or (not t_none and not fault_early)
		p.needs_fault = not t_nofault or (not t_none and not fold_early)
		if t_none:
			p.kind = "Stratigraphic trap"
		elif not t_nofold and t_nofault:
			p.kind = "Anticline"
		elif t_nofold and not t_nofault:
			p.kind = "Fault trap"
		else:
			p.kind = "Faulted anticline"


func _still_trapped(p: Dictionary, v: Array, no_fold: bool, no_fault: bool) -> bool:
	var g: PackedByteArray = v[0]
	var f: PackedInt32Array = v[1]
	for c in p.cells:
		var x: int = c % W
		var z: int = c / W
		var zz := float(z)
		if no_fault and x + 0.5 > fault_col(z + 0.5):
			zz -= fault_throw
		if no_fold:
			zz += uplift(x + 0.5)
		var zi := int(round(zz))
		if zi < 0 or zi >= H:
			continue
		var j := zi * W + x
		if perm(g[j]) and f[j] > zi:
			return true
	return false


## Invasion percolation: oil always invades the shallowest reachable cell,
## filling traps top-down until it spills, and stops once it escapes.
func _migrate() -> void:
	oil = PackedByteArray()
	oil.resize(W * H)
	path = PackedByteArray()
	path.resize(W * H)
	var entries := []
	for x in W:
		for z in range(1, H):
			var i := z * W + x
			if lith[i] == SOURCE and lith[i - W] != SOURCE:
				if z >= oil_window_row and perm(lith[i - W]):
					entries.append(i - W)
				break
	for e in entries:
		if path[e] == 1:
			continue
		var queued := {}
		var buckets: Array = []
		for k in H:
			buckets.append([])
		buckets[e / W].append(e)
		queued[e] = true
		var level := 0
		var steps := 0
		while level < H and steps < W * H:
			if buckets[level].is_empty():
				level += 1
				continue
			steps += 1
			var c: int = buckets[level].pop_back()
			if path[c] == 1 and c != e:
				break  # joined an earlier migration route
			path[c] = 1
			var x := c % W
			var z := c / W
			if z == 0 or x == 0 or x == W - 1:
				break  # escaped
			for n in _nbrs(c):
				if queued.has(n) or not perm(lith[n]):
					continue
				queued[n] = true
				var nz: int = n / W
				buckets[nz].append(n)
				if nz < level:
					level = nz
	for p in pools:
		var reached := false
		for c in p.cells:
			if path[c] == 1:
				reached = true
				break
		p.charged = reached and not p.late
		if p.charged:
			for c in p.cells:
				oil[c] = 1
			p.oil_cells = p.cells.size()


func _pick_offset_well() -> void:
	var best := 6
	var best_score := -1.0
	for tries in 40:
		var x := rng.randi_range(6, W - 7)
		var hits_oil := false
		var sands := 0
		for z in H:
			var i := z * W + x
			if oil[i] == 1:
				hits_oil = true
			if lith[i] == SAND:
				sands += 1
		if hits_oil:
			continue
		var score := sands + rng.randf()
		if score > best_score:
			best_score = score
			best = x
	offset_well_x = best


# ---------------------------------------------------------------- queries

func total_oil_cells() -> int:
	var n := 0
	for p in pools:
		n += p.oil_cells
	return n


func pool_mmbbl(p: Dictionary) -> float:
	return p.oil_cells * MMBBL_PER_CELL


## How interesting this basin is as a puzzle (used to reject dull seeds).
func puzzle_score() -> float:
	var big_oil := 0
	var decoys := 0
	for p in pools:
		if p.oil_cells >= 6:
			big_oil += 1
		elif not p.charged and p.cells.size() >= 6:
			decoys += 1
	if big_oil == 0:
		return 0.5 if decoys > 0 else 0.0
	return 1.0 + big_oil * 0.6 + decoys * 0.8


## Result of drilling a vertical well at column x.
func drill(x: int) -> Dictionary:
	var found := []
	var reasons := []
	var sands_hit := 0
	for z in H:
		var i := z * W + x
		if lith[i] != SAND:
			continue
		sands_hit += 1
		var pid := pool_of[i]
		if oil[i] == 1:
			if not found.has(pid):
				found.append(pid)
		elif pid >= 0 and pools[pid].cells.size() >= 4:
			var p: Dictionary = pools[pid]
			if p.late:
				reasons.append({prio = 3, text = _late_text(p)})
			else:
				reasons.append({prio = 2, text = "%s at %s m is closed but empty: no migration route from the kitchen reaches it." % [p.kind, _m(p.crest / W)]})
		else:
			reasons.append({prio = 1, text = "Sands are water-wet: no closure at this location (outside the trap or below the spill point)."})
	var new_mmbbl := 0.0
	var new_pools := []
	for pid in found:
		var p: Dictionary = pools[pid]
		if not p.found:
			p.found = true
			new_mmbbl += pool_mmbbl(p)
			new_pools.append(p)
	var reason := "No reservoir sand encountered."
	if sands_hit > 0 and not reasons.is_empty():
		reasons.sort_custom(func(a, b): return a.prio > b.prio)
		reason = reasons[0].text
	return {
		discovery = not found.is_empty(),
		repeat = not found.is_empty() and new_pools.is_empty(),
		mmbbl = new_mmbbl, pools = new_pools, reason = reason,
	}


func _late_text(p: Dictionary) -> String:
	var parts := []
	if p.needs_fold and age_fold < age_charge:
		parts.append("the fold grew at %d Ma" % age_fold)
	if p.needs_fault and age_fault < age_charge:
		parts.append("the fault moved at %d Ma" % age_fault)
	if parts.is_empty():
		parts.append("its closure only completed at %d Ma" % mini(age_fold, age_fault))
	return "%s formed too late: %s, after peak charge at %d Ma." % [p.kind, " and ".join(parts), age_charge]


func _m(row: int) -> String:
	return str(int(row * DZ))
