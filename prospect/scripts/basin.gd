class_name Basin
extends RefCounted
## One generated prospect: a 2D cross-section built from a geologic history
## (deposition, folds, faults, an optional unconformity, regional tilt), then
## oil charge from a mature kitchen with a finite volume, migrated by invasion
## percolation (fill-and-spill). Difficulty rises with `level`.

const W := 120          # columns
const H := 80           # rows
const DX := 100.0       # metres per column
const DZ := 50.0        # metres per row
const MMBBL_PER_CELL := 1.0     # rift & fold belt
const GOT_MMBOE_PER_CELL := 0.012  # Gulf of Thailand: 12 kboe per cell
const MCF_PER_BOE := 5.0         # 160 Mboe ~ 0.8 Bcf
const SEAL_SGR := 0.55  # fault seals where the shale gouge ratio exceeds this

enum { SHALE, SAND, SOURCE, LIME, BASE, COAL }

const LITH_NAME := ["Shale", "Sandstone", "Source rock", "Limestone", "Basement", "Coal"]
enum { NONE, OIL, GAS }   # fluid in a cell

static var force_block := ""   # debug: "horst" or "graben"

var rng := RandomNumberGenerator.new()
var seed_value := 0
var level := 1
var style := "classic"         # "classic" or "got" (Gulf of Thailand)

# Stratigraphy
var old_layers: Array = []     # top down: {lith, thick, pinch_x}
var young_layers: Array = []   # bottom up, above the unconformity: {lith, thick}
var old_offset := 0.0
var target_top := 0.0          # restored depth of the regional seal base
# Structure: youngest first. {type, age, name, idx, ...}
var structs: Array = []
var tilt := 0.0                # regional tilt, youngest, always present
var has_unconf := false
var unconf_level := 0.0
var age_unconf := 0
# Charge
var age_charge := 0
var richness := 1.0
var oil_window_row := 0
var gas_window_row := 999

# Present-day results
var g: Dictionary = {}               # present grid (lith, mask, bh, bv, ...)
var lith := PackedByteArray()
var fill := PackedInt32Array()
var pool_of := PackedInt32Array()
var pools: Array = []
var oil := PackedByteArray()
var path := PackedByteArray()        # oil actually moved through
var reach := PackedByteArray()       # where oil would go with unlimited charge
var n_faults := 0
var block: Dictionary = {}       # horst or graben, if any


func generate(s: int, lvl := 1, st := "classic") -> void:
	seed_value = s
	level = lvl
	style = st
	rng.seed = s
	_make_stratigraphy()
	_make_structure()
	_place_oil_window()
	g = _grid(0.0)
	lith = g.lith
	fill = _flood(g)
	_find_pools()
	_classify()
	_migrate()


# ================================================================ geology

func _make_stratigraphy() -> void:
	old_layers.clear()
	if style == "got":
		_strat_got()
		return
	for i in rng.randi_range(3, 4):
		old_layers.append({lith = SHALE, thick = rng.randf_range(3.0, 5.0), pinch_x = -1.0})
		old_layers.append({lith = SAND, thick = rng.randf_range(1.5, 2.5), pinch_x = -1.0})
	old_layers.append({lith = SHALE, thick = rng.randf_range(3.0, 6.0), pinch_x = -1.0})
	old_layers.append({lith = LIME, thick = rng.randf_range(1.2, 2.0), pinch_x = -1.0})
	target_top = 0.0
	for l in old_layers:
		target_top += l.thick
	var n_res := rng.randi_range(2, 3)
	var pinch_i := rng.randi_range(0, n_res - 1) if rng.randf() < 0.5 else -1
	for i in n_res:
		# Thin, sandy shales make faults leak; thick ones make them seal.
		old_layers.append({lith = SHALE, thick = rng.randf_range(1.2, 4.5), pinch_x = -1.0})
		var px := rng.randf_range(25.0, 90.0) if i == pinch_i else -1.0
		old_layers.append({lith = SAND, thick = rng.randf_range(2.0, 4.0), pinch_x = px})
	old_layers.append({lith = SHALE, thick = rng.randf_range(1.5, 3.5), pinch_x = -1.0})
	old_layers.append({lith = SAND, thick = rng.randf_range(2.0, 3.0), pinch_x = -1.0})
	old_layers.append({lith = SOURCE, thick = rng.randf_range(4.0, 6.0), pinch_x = -1.0})
	old_layers.append({lith = LIME, thick = rng.randf_range(2.0, 3.0), pinch_x = -1.0})
	old_layers.append({lith = SHALE, thick = rng.randf_range(4.0, 8.0), pinch_x = -1.0})
	old_layers.append({lith = BASE, thick = 999.0, pinch_x = -1.0})
	# Package above a possible unconformity, bottom up. Its basal bed decides
	# whether truncated reservoirs are sealed or drained.
	young_layers.clear()
	if rng.randf() < 0.4:
		young_layers.append({lith = SAND, thick = rng.randf_range(1.5, 2.5)})
		young_layers.append({lith = SHALE, thick = rng.randf_range(3.0, 5.0)})
	else:
		young_layers.append({lith = SHALE, thick = rng.randf_range(3.0, 6.0)})
	for i in 8:
		young_layers.append({lith = SAND, thick = rng.randf_range(1.5, 2.5)})
		young_layers.append({lith = SHALE, thick = rng.randf_range(3.0, 5.0)})


func _make_structure() -> void:
	structs.clear()
	if style == "got":
		_structure_got()
		_finish_structure(24.0)
		return
	var n_folds := 1
	var n_flt := 1
	var unconf := false
	var syncline := false
	match level:
		1:
			pass
		2:
			n_folds = rng.randi_range(1, 2)
			n_flt = 2
		3:
			n_folds = 2
			n_flt = 2
			unconf = rng.randf() < 0.5
		_:
			n_folds = rng.randi_range(2, 3)
			n_flt = rng.randi_range(2, 3)
			unconf = rng.randf() < 0.6
			syncline = rng.randf() < 0.5
	age_charge = rng.randi_range(14, 34)
	richness = 2.0 if level == 1 else rng.randf_range(0.45, 1.3) if level < 4 else rng.randf_range(0.3, 1.0)
	tilt = rng.randf_range(0.04, 0.12) * (1 if rng.randf() < 0.7 else -1)
	var used_ages := [age_charge]
	if unconf:
		has_unconf = true
		age_unconf = _age(age_charge + 6, 60, used_ages)
	# Folds.
	var fold_names := ["A", "B", "C"]
	var xs := _spread(n_folds, 20.0, 100.0)
	for i in n_folds:
		var amp := rng.randf_range(6.0, 13.0) if n_folds == 1 else rng.randf_range(5.0, 9.0)
		if syncline and i == n_folds - 1:
			amp = -rng.randf_range(4.0, 8.0)
		var older := unconf and rng.randf() < 0.5
		var age := _age(age_unconf + 3, 66, used_ages) if older else _age(4, 60 if not unconf else age_unconf - 2, used_ages)
		structs.append({type = "fold", age = age, name = fold_names[i], amp = amp, x = xs[i],
			w = rng.randf_range(12.0, 24.0)})
	# Faults (normal; either dip direction). From difficulty 2 a conjugate pair
	# may form a horst (block between faults dipping away from it stays high)
	# or a graben (block between faults dipping toward it drops).
	n_faults = 0
	block = {}
	var singles := n_flt
	var block_chance := 0.0 if level == 1 else (0.5 if level < 4 else 0.65)
	if force_block != "":
		block_chance = 1.0
	if rng.randf() < block_chance:
		var c := rng.randf_range(38.0, 82.0)
		var hw := rng.randf_range(9.0, 17.0)
		var sl := rng.randf_range(0.2, 0.35)
		var horst := rng.randf() < 0.5 if force_block == "" else force_block == "horst"
		var older := unconf and rng.randf() < 0.35
		var age := _age(age_unconf + 3, 66, used_ages) if older else _age(3, 60 if not unconf else age_unconf - 2, used_ages)
		var kind := "horst" if horst else "graben"
		var label := "%s F%d–F%d" % ["Horst" if horst else "Graben", n_faults + 1, n_faults + 2]
		if horst:
			_add_fault(age, c - hw, -sl, rng.randf_range(3.0, 8.0), 1e9, label)
			_add_fault(age, c + hw, sl, rng.randf_range(3.0, 8.0), 1e9, label)
		else:
			# The antithetic fault ends against the master fault at depth.
			_add_fault(age, c - hw, sl, rng.randf_range(4.0, 9.0), 1e9, label)
			_add_fault(age, c + hw, -sl, rng.randf_range(3.0, 7.0), hw / sl, label)
		block = {kind = kind, c = c, hw = hw, slope = sl, label = label}
		singles = maxi(0, n_flt - 1)
	var fxs := _spread(singles, 22.0, 98.0)
	for i in singles:
		var older := unconf and rng.randf() < 0.35
		var age := _age(age_unconf + 3, 66, used_ages) if older else _age(3, 60 if not unconf else age_unconf - 2, used_ages)
		var dir := 1.0 if rng.randf() < 0.6 else -1.0
		_add_fault(age, fxs[i], dir * rng.randf_range(0.25, 0.5), rng.randf_range(2.0, 9.0), 1e9, "")
	if unconf:
		structs.append({type = "unconf", age = age_unconf, name = "U"})
		structs.append({type = "otilt", age = age_unconf + 1, tilt = rng.randf_range(0.06, 0.16) * (1 if tilt > 0 else -1)})
	_finish_structure(40.0)


func _finish_structure(target_row: float) -> void:
	structs.sort_custom(func(a, b): return a.age < b.age)
	# Put the target interval roughly mid-section today.
	var up := 0.0
	for s in structs:
		if s.type == "fold":
			up = maxf(up, s.amp)
	old_offset = rng.randf_range(27.0, 34.0) - target_top - tilt * W * 0.5 + up * 0.4
	# Re-centre: put the average depth of the target top near row 30.
	var sum := 0.0
	var cnt := 0
	for xi in range(4, W - 4, 6):
		for zi in range(-80, H * 3):
			var rr: Array = _restore(xi + 0.5, zi * 0.5, 0.0, true)
			if rr[1] >= target_top:
				sum += zi * 0.5
				cnt += 1
				break
	if cnt > 0:
		old_offset += target_row + rng.randf_range(-3.0, 3.0) - sum / cnt
	if has_unconf:
		# Erode at a level that cuts into the target interval at the highest crest.
		var shallow := 1e9
		for xi in range(4, W - 4, 4):
			for zi in range(0, H * 2):
				var z := zi * 0.5
				var rr: Array = _restore(xi + 0.5, z, age_unconf, true)
				if rr[1] >= target_top:
					shallow = minf(shallow, z - tilt * (xi + 0.5))
					break
		unconf_level = shallow + rng.randf_range(0.5, 4.0)


## Oil window relative to the source rock's average depth today, so some of
## it (usually in the synclines) is mature and some is not.
func _place_oil_window() -> void:
	var src_top := 0.0
	for l in old_layers:
		if l.lith == SOURCE:
			break
		src_top += l.thick
	var sum := 0.0
	var cnt := 0
	for xi in range(4, W - 4, 6):
		for zi in range(0, H * 2):
			var rr: Array = _restore(xi + 0.5, zi * 0.5, 0.0, true)
			if rr[1] >= src_top:
				sum += zi * 0.5
				cnt += 1
				break
	var avg := sum / cnt if cnt > 0 else 55.0
	oil_window_row = clampi(int(avg + rng.randf_range(-6.0, 2.0)), 24, H - 6)
	if style == "got":
		gas_window_row = oil_window_row + rng.randi_range(7, 11)


## Gulf of Thailand style: post-rift marine shales over a thick fluvial
## section of stacked, discontinuous channel sands and coals, over lacustrine
## synrift source shales.
func _strat_got() -> void:
	for i in 2:
		old_layers.append({lith = SHALE, thick = rng.randf_range(3.0, 5.0), pinch_x = -1.0})
		old_layers.append({lith = SAND, thick = rng.randf_range(1.2, 2.0), pinch_x = -1.0})
	old_layers.append({lith = SHALE, thick = rng.randf_range(2.5, 4.0), pinch_x = -1.0})
	target_top = 0.0
	for l in old_layers:
		target_top += l.thick
	var units := 10 + mini(level, 4)
	var wmax := 30.0 - level * 3.0
	for i in units:
		old_layers.append({lith = SHALE, thick = rng.randf_range(1.0, 2.2), pinch_x = -1.0})
		if rng.randf() < 0.3:
			old_layers.append({lith = COAL, thick = rng.randf_range(0.35, 0.6), pinch_x = -1.0})
			old_layers.append({lith = SHALE, thick = rng.randf_range(0.6, 1.2), pinch_x = -1.0})
		var lenses := []
		for k in rng.randi_range(2, 4):
			lenses.append([rng.randf_range(0.0, W), rng.randf_range(8.0, wmax)])
		old_layers.append({lith = SAND, thick = rng.randf_range(1.0, 1.8), pinch_x = -1.0, lenses = lenses})
	old_layers.append({lith = SHALE, thick = rng.randf_range(1.5, 2.5), pinch_x = -1.0})
	old_layers.append({lith = SOURCE, thick = rng.randf_range(3.0, 5.0), pinch_x = -1.0})
	old_layers.append({lith = SAND, thick = rng.randf_range(1.2, 2.0), pinch_x = -1.0})
	old_layers.append({lith = SOURCE, thick = rng.randf_range(4.0, 7.0), pinch_x = -1.0})
	old_layers.append({lith = BASE, thick = 999.0, pinch_x = -1.0})
	young_layers.clear()
	young_layers.append({lith = SHALE, thick = 99.0})


## Closely spaced, mostly N-S normal faults from Oligocene-Early Miocene
## rifting (horsts, grabens and tilted blocks), with late reactivation of a
## few, a gentle late inversion fold, and late charge from a hot basin.
func _structure_got() -> void:
	block = {}
	n_faults = 0
	tilt = rng.randf_range(-0.03, 0.03)
	age_charge = rng.randi_range(4, 10)
	# Level 1 is the tutorial: a basin holds roughly 5x the cost of a well.
	richness = 0.4 if level == 1 else rng.randf_range(0.6, 1.3) if level < 4 else rng.randf_range(0.45, 1.0)
	var nf := clampi(3 + level, 4, 8)
	var step := 104.0 / nf
	var xs := []
	var dirs := []
	for i in nf:
		xs.append(10.0 + step * (i + rng.randf_range(0.25, 0.75)))
		var d := 1.0 if i % 2 == 0 else -1.0
		if rng.randf() < 0.25:
			d = -d
		dirs.append(d)
	var n_late := 0 if level < 3 else rng.randi_range(1, 2)
	for i in nf:
		var sl: float = dirs[i] * rng.randf_range(0.25, 0.42)
		var late := i >= nf - n_late
		var age := rng.randi_range(2, 6) if late else rng.randi_range(18, 32)
		_add_fault(age, xs[i], sl, rng.randf_range(1.5, 6.0), 1e9, "")
		structs[-1].rift = not late
	# Converging neighbours: the smaller fault ends against the larger one.
	var fl := structs.filter(func(t): return t.type == "fault")
	for i in fl.size() - 1:
		var a: Dictionary = fl[i]
		var b: Dictionary = fl[i + 1]
		if a.slope > 0.0 and b.slope < 0.0:
			var zi: float = (b.x0 - a.x0) / (a.slope - b.slope)
			if a.throw < b.throw:
				a.zmax = zi
			else:
				b.zmax = zi
	if level >= 2:
		structs.append({type = "fold", age = rng.randi_range(8, 14), name = "A",
			amp = rng.randf_range(2.0, 4.0), x = rng.randf_range(30.0, 90.0), w = rng.randf_range(20.0, 35.0)})


func _add_fault(age: int, x0: float, slope: float, throw: float, zmax: float, pair: String) -> void:
	structs.append({type = "fault", age = age, name = "F%d" % (n_faults + 1), idx = n_faults,
		x0 = x0, slope = slope, throw = throw, zmax = zmax, pair = pair})
	n_faults += 1


func _age(lo: int, hi: int, used: Array) -> int:
	lo = clampi(lo, 2, 66)
	hi = clampi(hi, lo, 66)
	var a := rng.randi_range(lo, hi)
	for t in 20:
		var ok := true
		for u in used:
			if abs(a - u) < 3:
				ok = false
		if ok:
			break
		a = rng.randi_range(lo, hi)
	used.append(a)
	return a


func _spread(n: int, lo: float, hi: float) -> Array:
	var out := []
	var span := (hi - lo) / n
	for i in n:
		out.append(lo + span * (i + rng.randf_range(0.2, 0.8)))
	out.shuffle()
	return out


## Undo the history at present (or config-T) position (x, z), youngest first.
## Structures with age <= T have not happened in config T and are skipped.
## Returns [package (0 old, 1 young), restored depth or height, hanging-wall mask].
func _restore(x: float, z: float, T := 0.0, below_unconf_only := false) -> Array:
	var zz := z - tilt * x
	var mask := 0
	for s in structs:
		if s.age <= T:
			continue
		match s.type:
			"fault":
				var xf: float = s.x0 + zz * s.slope
				if zz <= s.zmax and (x - xf) * signf(s.slope) > 0.0:
					zz -= s.throw
					mask |= 1 << s.idx
			"fold":
				zz += s.amp * exp(-pow((x - s.x) / s.w, 2.0))
			"unconf":
				if zz < unconf_level and not below_unconf_only:
					return [1, unconf_level - zz, mask]
			"otilt":
				zz -= s.tilt * x
	return [0, zz - old_offset, mask]


func _old_lith(x: float, r: float) -> int:
	if r < 0.0:
		return SHALE
	var acc := 0.0
	for l in old_layers:
		var t: float = l.thick
		if l.pinch_x >= 0.0:
			t *= clampf((x - l.pinch_x) / 14.0, 0.0, 1.0)
		acc += t
		if r < acc:
			if l.has("lenses"):
				# Channel sand: fills the lower part of the bed, thinning to its edges.
				return SAND if (acc - r) < t * _lens_frac(l.lenses, x) else SHALE
			return l.lith
	return BASE


func _lens_frac(lenses: Array, x: float) -> float:
	var f := 0.0
	for ln in lenses:
		var d: float = (x - ln[0]) / ln[1]
		f = maxf(f, 1.0 - d * d)
	return f


func _young_lith(h: float) -> int:
	var acc := 0.0
	for l in young_layers:
		acc += l.thick
		if h < acc:
			return l.lith
	return SHALE


func lith_at(x: float, z: float, T := 0.0) -> int:
	var rr := _restore(x, z, T)
	return _young_lith(rr[1]) if rr[0] == 1 else _old_lith(x, rr[1])


## Shale gouge ratio at a fault point: share of non-sand in the window of
## strata (one throw long) that slid past it.
func _sgr(x: float, package: int, r: float, throw: float) -> float:
	var n := 0
	for k in 8:
		var d := (k + 0.5) / 8.0 * throw
		var l := _young_lith(r + d) if package == 1 else _old_lith(x, r - d)
		if l != SAND:
			n += 1
	return n / 8.0


func _grid(T: float) -> Dictionary:
	var gl := PackedByteArray()
	var gm := PackedInt32Array()
	var gr := PackedFloat32Array()
	var gp := PackedByteArray()
	gl.resize(W * H)
	gm.resize(W * H)
	gr.resize(W * H)
	gp.resize(W * H)
	for z in H:
		for x in W:
			var i := z * W + x
			var rr := _restore(x + 0.5, z + 0.5, T)
			gp[i] = rr[0]
			gr[i] = rr[1]
			gm[i] = rr[2]
			gl[i] = _young_lith(rr[1]) if rr[0] == 1 else _old_lith(x + 0.5, rr[1])
	# Fault seal: sand-on-sand contacts across a fault leak unless the gouge is shaley.
	var throws := {}
	for s in structs:
		if s.type == "fault":
			throws[s.idx] = s.throw
	var bh := PackedByteArray()
	var bv := PackedByteArray()
	bh.resize(W * H)
	bv.resize(W * H)
	for i in W * H:
		if gl[i] != SAND:
			continue
		var x := i % W
		if x < W - 1 and gl[i + 1] == SAND and gm[i] != gm[i + 1]:
			bh[i] = 1 if _sealing(i, i + 1, gm, gr, gp, throws) else 0
		if i + W < W * H and gl[i + W] == SAND and gm[i] != gm[i + W]:
			bv[i] = 1 if _sealing(i, i + W, gm, gr, gp, throws) else 0
	return {lith = gl, mask = gm, r = gr, pkg = gp, bh = bh, bv = bv}


func _sealing(a: int, b: int, gm: PackedInt32Array, gr: PackedFloat32Array, gp: PackedByteArray, throws: Dictionary) -> bool:
	var diff := gm[a] ^ gm[b]
	for j in throws:
		if diff & (1 << j):
			var fw := a if (gm[a] & (1 << j)) == 0 else b
			if _sgr(fw % W + 0.5, gp[fw], gr[fw], throws[j]) > SEAL_SGR:
				return true
	return false


static func perm(l: int) -> bool:
	return l == SAND


# ================================================================ physics

func _nbrs(c: int, gg: Dictionary) -> Array:
	var x := c % W
	var z := c / W
	var bh: PackedByteArray = gg.bh
	var bv: PackedByteArray = gg.bv
	var out := []
	if z > 0 and bv[c - W] == 0: out.append(c - W)
	if x > 0 and bh[c - 1] == 0: out.append(c - 1)
	if x < W - 1 and bh[c] == 0: out.append(c + 1)
	if z < H - 1 and bv[c] == 0: out.append(c + W)
	return out


## Priority flood from outlets (surface, section edges): per sand cell, the
## shallowest depth oil there must pass to escape. fill > row means trapped.
func _flood(gg: Dictionary) -> PackedInt32Array:
	var gl: PackedByteArray = gg.lith
	var f := PackedInt32Array()
	f.resize(W * H)
	f.fill(-1)
	var buckets: Array = []
	for i in H + 1:
		buckets.append([])
	for i in W * H:
		if gl[i] != SAND:
			continue
		var x := i % W
		var z := i / W
		if z == 0 or x == 0 or x == W - 1:
			f[i] = z
			buckets[z].append(i)
	var lv := 0
	while lv < H:
		if buckets[lv].is_empty():
			lv += 1
			continue
		var c: int = buckets[lv].pop_back()
		for n in _nbrs(c, gg):
			if f[n] != -1 or gl[n] != SAND:
				continue
			var nl := maxi(lv, n / W)
			f[n] = nl
			buckets[nl].append(n)
	for i in W * H:
		if gl[i] == SAND and f[i] == -1:
			f[i] = H
	return f


func _find_pools() -> void:
	pools.clear()
	pool_of = PackedInt32Array()
	pool_of.resize(W * H)
	pool_of.fill(-1)
	for i in W * H:
		if pool_of[i] != -1 or lith[i] != SAND or fill[i] <= i / W:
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
			for n in _nbrs(c, g):
				if pool_of[n] == -1 and lith[n] == SAND and fill[n] > n / W and fill[n] == fill[i]:
					pool_of[n] = id
					stack.append(n)
		pools.append({
			cells = cells, crest = crest, spill = fill[i], late = false, formed_by = "",
			oil_cells = 0, gas_cells = 0, reached = false, found = false, kind = "",
		})


## Where does a present-day cell sit in config T (structures younger than T
## undone)? Returns its row there.
func _to_config(x: float, z: float, T: float) -> float:
	var zz := z - tilt * x
	for s in structs:
		if s.age > T:
			break
		match s.type:
			"fault":
				var xf: float = s.x0 + zz * s.slope
				if zz <= s.zmax and (x - xf) * signf(s.slope) > 0.0:
					zz -= s.throw
			"fold":
				zz += s.amp * exp(-pow((x - s.x) / s.w, 2.0))
	return zz + tilt * x


func _exists_in(p: Dictionary, gg: Dictionary, f: PackedInt32Array, T: float) -> bool:
	var gl: PackedByteArray = gg.lith
	for c in p.cells:
		var x: int = c % W
		var zi := int(round(_to_config(x + 0.5, c / W + 0.5, T) - 0.5))
		if zi < 0 or zi >= H:
			continue
		var j := zi * W + x
		if gl[j] == SAND and f[j] > zi:
			return true
	return false


## Trap type from its surroundings, and whether it already existed at peak charge.
func _classify() -> void:
	var g_charge := _grid(age_charge)
	var f_charge := _flood(g_charge)
	var gm: PackedInt32Array = g.mask
	var gp: PackedByteArray = g.pkg
	var young := []
	for s in structs:
		if s.age < age_charge and s.type in ["fold", "fault"]:
			young.append(s)
	young.reverse()  # oldest first
	for p in pools:
		var fault := false
		var trunc := false
		var pinch := false
		var channel := false
		for c in p.cells:
			for n in [c - 1, c + 1, c - W, c + W]:
				if n < 0 or n >= W * H:
					continue
				if gm[n] != gm[c]:
					fault = true
				if gp[n] != gp[c]:
					trunc = true
			if gp[c] == 0:
				var r: float = g.r[c]
				var acc := 0.0
				for l in old_layers:
					acc += l.thick
					if r < acc:
						if l.pinch_x >= 0.0 and absf(c % W - l.pinch_x) < 18.0:
							pinch = true
						if l.has("lenses"):
							channel = true
						break
		if trunc:
			p.kind = "Truncation trap"
		elif fault and _in_block(p.crest, "horst"):
			p.kind = "Horst trap"
		elif fault and _in_block(p.crest, "graben"):
			p.kind = "Graben trap"
		elif fault:
			p.kind = "Fault-block trap" if style == "got" else "Fault trap"
		elif channel:
			p.kind = "Channel-sand trap"
		elif pinch:
			p.kind = "Pinch-out trap"
		else:
			p.kind = "Anticline"
		if p.cells.size() < 4:
			continue
		if not _exists_in(p, g_charge, f_charge, age_charge):
			p.late = true
			# Which later event completed the closure?
			for s in young:
				var t: float = s.age - 0.5
				var gt := _grid(t)
				if _exists_in(p, gt, _flood(gt), t):
					p.formed_by = "%s %s at %d Ma" % ["fault" if s.type == "fault" else ("syncline" if s.amp < 0 else "anticline"), s.name, s.age]
					break


func _in_block(c: int, kind: String) -> bool:
	if block.is_empty() or block.kind != kind:
		return false
	var x := c % W + 0.5
	var z := c / W + 0.5 - tilt * x
	var spread: float = z * block.slope * (1.0 if kind == "horst" else -1.0)
	return absf(x - block.c) < block.hw + spread


## Invasion percolation from the mature kitchen. Hydrocarbons always take
## the shallowest reachable cell, so traps fill top-down and spill onward.
## The charge is finite. Gas (from the deepest, hottest kitchen) is placed
## first, so it fills the nearest traps and pushes later oil further along
## the route (differential entrapment); oil can still sit as a rim below a
## gas cap.
func _migrate() -> void:
	oil = PackedByteArray()
	oil.resize(W * H)
	path = PackedByteArray()
	path.resize(W * H)
	reach = PackedByteArray()
	reach.resize(W * H)
	var entries := []
	var mature_oil := 0
	var mature_gas := 0
	for x in W:
		for z in range(1, H):
			var i := z * W + x
			if lith[i] == SOURCE:
				if z >= gas_window_row:
					mature_gas += 1
				elif z >= oil_window_row:
					mature_oil += 1
			if lith[i] == SOURCE and lith[i - W] != SOURCE and z >= oil_window_row and lith[i - W] == SAND:
				entries.append([i - W, GAS if z >= gas_window_row else OIL])
	if style == "got":
		entries.append_array(_fault_entries())
	var runs := []            # each run's full route, continuation included
	var run_at := {}          # cell -> [run, position]
	var seq_gas := []
	var seq_oil := []
	for e in entries:
		var start: int = e[0]
		var own := []
		if run_at.has(start):
			var hit: Array = run_at[start]
			own = runs[hit[0]].slice(hit[1])
		else:
			var queued := {start: true}
			var buckets: Array = []
			for k in H:
				buckets.append([])
			buckets[start / W].append(start)
			var lv := 0
			var steps := 0
			while lv < H and steps < W * H:
				if buckets[lv].is_empty():
					lv += 1
					continue
				steps += 1
				var c: int = buckets[lv].pop_back()
				if run_at.has(c):
					var hit: Array = run_at[c]
					own.append_array(runs[hit[0]].slice(hit[1]))
					break
				own.append(c)
				var x := c % W
				var z := c / W
				if z == 0 or x == 0 or x == W - 1:
					break
				for n in _nbrs(c, g):
					if queued.has(n) or lith[n] != SAND:
						continue
					queued[n] = true
					var nz: int = n / W
					buckets[nz].append(n)
					if nz < lv:
						lv = nz
			var ri := runs.size()
			runs.append(own)
			for k in own.size():
				if not run_at.has(own[k]):
					run_at[own[k]] = [ri, k]
		for c in own:
			reach[c] = 1
		if e[1] == GAS:
			seq_gas.append_array(own)
		else:
			seq_oil.append_array(own)
	_fill(seq_gas, mature_gas * richness * 0.3, GAS)
	_fill(seq_oil, mature_oil * richness * 0.3, OIL)
	for p in pools:
		p.charged = p.oil_cells > 0
		for c in p.cells:
			if reach[c] == 1:
				p.reached = true
				break


## Gulf of Thailand: faults that cut mature source rock act as vertical
## conduits while charge is active and feed every sand along them, deepest
## first. Faults that moved after peak charge were not there to do it.
func _fault_entries() -> Array:
	var gm: PackedInt32Array = g.mask
	var out := []
	for st in structs:
		if st.type != "fault" or st.age < age_charge:
			continue
		var bit: int = 1 << st.idx
		var trace := []
		var deepest_src := -1
		for z in H:
			for x in W - 1:
				var i := z * W + x
				if (gm[i] & bit) != (gm[i + 1] & bit):
					trace.append(i)
					for c in [i, i + 1]:
						if lith[c] == SOURCE and z >= oil_window_row:
							deepest_src = maxi(deepest_src, z)
		if deepest_src < 0:
			continue
		var phase := GAS if deepest_src >= gas_window_row else OIL
		var sands := []
		for i in trace:
			for c in [i, i + 1]:
				if lith[c] == SAND and c / W < deepest_src:
					sands.append(c)
		sands.sort_custom(func(a, b): return a > b)  # deepest first
		for c in sands:
			out.append([c, phase])
	return out


func _fill(seq: Array, budget: float, fluid: int) -> void:
	for c in seq:
		if budget <= 0.0:
			break
		path[c] = 1
		if oil[c] != NONE:
			continue  # already full (gas got here first): pass through
		var pid := pool_of[c]
		if pid >= 0 and not pools[pid].late:
			oil[c] = fluid
			pools[pid].oil_cells += 1
			if fluid == GAS:
				pools[pid].gas_cells += 1
			budget -= 1.0
		else:
			budget -= 0.05


func boe_per_cell() -> float:
	return GOT_MMBOE_PER_CELL if style == "got" else MMBBL_PER_CELL


func pool_mmbbl(p: Dictionary) -> float:
	return p.oil_cells * boe_per_cell()


## Total volume in field units: MMboe, or Mboe below 1 MMboe.
static func fmt_boe(mmboe: float) -> String:
	if mmboe <= 0.0:
		return "0 boe"
	if mmboe < 1.0:
		return "%d Mboe" % int(round(mmboe * 1000.0))
	if mmboe < 10.0:
		return "%.1f MMboe" % mmboe
	return "%d MMboe" % int(round(mmboe))


static func fmt_bcf(mmboe: float) -> String:
	return "%.1f Bcf" % (mmboe * MCF_PER_BOE)


## Pool volume as a geologist would quote it: oil in boe, gas in Bcf (Gulf of Thailand).
func pool_vol_text(p: Dictionary) -> String:
	if style != "got":
		return fmt_boe(pool_mmbbl(p))
	var gas: float = p.gas_cells * boe_per_cell()
	var oil: float = (p.oil_cells - p.gas_cells) * boe_per_cell()
	if gas <= 0.0:
		return fmt_boe(oil)
	if oil < 0.01:
		return fmt_bcf(gas)
	return "%s + %s" % [fmt_bcf(gas), fmt_boe(oil)]


## "Oil", "Gas", or "Gas with an oil rim".
func fluid_text(p: Dictionary) -> String:
	if p.gas_cells == 0:
		return "Oil"
	if p.gas_cells >= p.oil_cells:
		return "Gas"
	return "Gas with an oil rim"


func total_oil_cells() -> int:
	var n := 0
	for p in pools:
		n += p.oil_cells
	return n


## How interesting this basin is as a puzzle (used to reject dull seeds).
func puzzle_score() -> float:
	var big := 0
	var decoys := 0
	for p in pools:
		if p.oil_cells >= 5:
			big += 1
		if p.cells.size() >= 5 and (p.oil_cells == 0 or p.oil_cells < p.cells.size() * 0.6):
			decoys += 1
	if big == 0:
		return 0.5 if decoys > 0 else 0.0
	if level >= 2 and decoys == 0:
		return 0.6
	return 1.0 + big * 0.5 + decoys * 0.7


func source_quality() -> String:
	if style == "got":
		if richness >= 1.2:
			return "rich lacustrine shale (TOC ~4%, Type I)"
		if richness >= 0.7:
			return "fair lacustrine shale (TOC ~2%, Type I/II)"
		return "lean lacustrine shale (TOC ~1%)"
	if richness >= 1.2:
		return "rich (TOC ~5%, Type II)"
	if richness >= 0.7:
		return "fair (TOC ~2.5%, Type II)"
	return "lean (TOC ~1%, mixed Type II/III)"


## Events for the basin-history strip, oldest first.
func events() -> Array:
	var out := []
	for s in structs:
		match s.type:
			"fold":
				out.append({age = s.age, text = "%s %s" % ["Anticline" if s.amp > 0 else "Syncline", s.name], kind = "fold"})
			"fault":
				if s.get("rift", false):
					continue
				if s.pair == "":
					out.append({age = s.age, text = "Fault %s" % s.name, kind = "fault"})
				elif not out.any(func(e): return e.text == s.pair):
					out.append({age = s.age, text = s.pair, kind = "fault"})
			"unconf":
				out.append({age = s.age, text = "Erosion", kind = "unconf"})
	var rift := structs.filter(func(t): return t.get("rift", false))
	if not rift.is_empty():
		var a0 := 0
		var a1 := 999
		for t in rift:
			a0 = maxi(a0, t.age)
			a1 = mini(a1, t.age)
		out.append({age = a0, age2 = a1, text = "Rifting, %d faults," % rift.size(), kind = "fault"})
	out.append({age = age_charge, text = "Peak charge", kind = "charge"})
	out.sort_custom(func(a, b): return a.age > b.age)
	return out


## Where to tag each fault and fold along the top of the section.
func tags() -> Array:
	var out := []
	var gm: PackedInt32Array = g.mask
	for s in structs:
		if s.type == "fault":
			var bit: int = 1 << s.idx
			var found := false
			for z in H:
				for x in W - 1:
					if (gm[z * W + x] & bit) != (gm[z * W + x + 1] & bit):
						out.append({text = s.name, x = x + 1.0, z = z, kind = "fault"})
						found = true
						break
				if found:
					break
		elif s.type == "fold":
			out.append({text = s.name, x = s.x, z = 0, kind = "fold"})
	if not block.is_empty():
		out.append({text = "Horst" if block.kind == "horst" else "Graben", x = block.c, z = 0, kind = "block"})
	return out


# ================================================================ wells

const KOP_ROWS := 8.0          # kick-off point: 400 m below the surface
const MAX_INC_DEG := 60.0


## Well path in cell coordinates: vertical to the kick-off point, then a
## straight slant to the target (TD). Vertical if the surface is above it.
static func well_path(surface_col: float, target: Vector2) -> PackedVector2Array:
	if absf(target.x - surface_col) < 0.5 or target.y <= KOP_ROWS + 1.0:
		return PackedVector2Array([Vector2(target.x, 0.0), target])
	return PackedVector2Array([Vector2(surface_col, 0.0), Vector2(surface_col, KOP_ROWS), target])


## Furthest the surface location may sit from the target (in columns).
static func max_offset(target_row: float) -> float:
	if target_row <= KOP_ROWS + 1.0:
		return 0.0
	return tan(deg_to_rad(MAX_INC_DEG)) * (target_row - KOP_ROWS) * DZ / DX


static func md_m(pts: PackedVector2Array) -> float:
	var md := 0.0
	for i in range(1, pts.size()):
		var d := pts[i] - pts[i - 1]
		md += Vector2(d.x * DX, d.y * DZ).length()
	return md


static func inclination_deg(pts: PackedVector2Array) -> float:
	var d := pts[-1] - pts[-2]
	return rad_to_deg(atan2(absf(d.x * DX), d.y * DZ))


## Cells the bore passes through, in drilling order.
static func path_cells(pts: PackedVector2Array) -> Array:
	var out := []
	var seen := {}
	for i in range(1, pts.size()):
		var a := pts[i - 1]
		var b := pts[i]
		var n := int(ceil((b - a).length() / 0.2)) + 1
		for k in n + 1:
			var p := a.lerp(b, float(k) / n)
			var x := clampi(int(p.x), 0, W - 1)
			var z := clampi(int(p.y), 0, H - 1)
			var c := z * W + x
			if not seen.has(c):
				seen[c] = true
				out.append(c)
	return out


## Result of drilling a well through the given cells (vertical or deviated).
func drill(cells: Array) -> Dictionary:
	var found := []
	var reasons := []
	var sands_hit := 0
	for i in cells:
		if lith[i] != SAND:
			continue
		sands_hit += 1
		var pid := pool_of[i]
		if oil[i] != NONE:
			if not found.has(pid):
				found.append(pid)
			continue
		if pid < 0 or pools[pid].cells.size() < 4:
			reasons.append({prio = 1, text = "Sands are water-wet: no closure here. Outside the trap, below its spill point, or a leaking fault."})
			continue
		var p: Dictionary = pools[pid]
		var depth := _m(p.crest / W)
		if p.late and p.reached:
			var by: String = p.formed_by if p.formed_by != "" else "a later movement"
			reasons.append({prio = 5, text = "%s at %s m formed too late: closure completed with %s, after peak charge at %d Ma." % [p.kind, depth, by, age_charge]})
		elif p.oil_cells > 0:
			reasons.append({prio = 4, text = "Below the hydrocarbon-water contact: the %s at %s m is underfilled. The charge ran out before filling it to spill." % [p.kind.to_lower(), depth]})
		elif p.reached:
			reasons.append({prio = 3, text = "%s at %s m is on the migration route but empty: traps nearer the kitchen took all the charge." % [p.kind, depth]})
		else:
			reasons.append({prio = 2, text = "%s at %s m is closed but empty: no migration route from the kitchen reaches it." % [p.kind, depth]})
	var new_mmbbl := 0.0
	var new_gas := 0.0
	var new_pools := []
	for pid in found:
		var p: Dictionary = pools[pid]
		if not p.found:
			p.found = true
			new_mmbbl += pool_mmbbl(p)
			new_gas += p.gas_cells * boe_per_cell()
			new_pools.append(p)
	var reason := "No reservoir sand encountered."
	if sands_hit > 0 and not reasons.is_empty():
		reasons.sort_custom(func(a, b): return a.prio > b.prio)
		reason = reasons[0].text
	var gas_hit := false
	for pid in found:
		if pools[pid].gas_cells * 2 >= pools[pid].oil_cells:
			gas_hit = true
	return {
		fluid = "" if found.is_empty() else ("Gas" if gas_hit else "Oil"),
		discovery = not found.is_empty(),
		repeat = not found.is_empty() and new_pools.is_empty(),
		mmbbl = new_mmbbl, gas = new_gas, pools = new_pools, reason = reason,
	}


func _m(row: int) -> String:
	return str(int(row * DZ))
