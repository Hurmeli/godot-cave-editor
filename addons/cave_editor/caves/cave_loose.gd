class_name CaveLoose
extends RefCounted
## Rock of a cave that hangs in the air: joined to none of the sides of the cave's grid. The noise,
## and shapes that carve close by each other, leave such pieces. The
## bakes take them out (drop) as they fill sealed bubbles of air. Worked out from rows of rock, each
## joined to the rows beside, over and behind it: of one grid, or of a whole cave baked in cubes, from
## its cubes' air (CaveSky), across their faces.

## Longer than this in any direction (metres) a piece is left, and reported: a cube's grid must hold all
## of it for the cubes to agree (CaveCellBaker.PAD). None has been seen longer than 2 m.
const LONGEST: float = 6.0

var _sky: CaveSky
## Every row of rock: the first and last point (within its cube, along x), and what it is joined to.
var _from := PackedInt32Array()
var _to := PackedInt32Array()
var _joined := PackedInt32Array()
## Each cube's rows: where those of its line (y, z) start, one number more at the end.
var _lines: Dictionary[Vector3i, PackedInt32Array] = {}


## Turns the loose pieces of a grid into air. Returns how many.
static func drop(field: CaveField) -> int:
	var mask := PackedByteArray()
	mask.resize(field.values.size())
	for at: int in field.values.size():
		if field.values[at] <= 0.0:
			mask[at] = 1
	var sky := CaveSky.new(field.origin, field.cell, field.size)
	sky.add_cube(Vector3i.ZERO, Vector3i.ZERO, field.size, mask)
	var dropped: int = 0
	for piece: Dictionary in pieces(sky):
		var size: Vector3 = (piece["box"] as AABB).size
		if maxf(size.x, maxf(size.y, size.z)) > LONGEST:
			continue
		for row: Array in piece["rows"]:
			for i: int in range(row[0].x, row[1] + 1):
				field.values[field.index(i, row[0].y, row[0].z)] = -field.cell * 0.5
		dropped += 1
	return dropped


## Every piece that hangs free: {volume (cubic metres), at (a point in it), box (its points' box), rows
## ([first point in the grid, last x])}, in the cave's space, largest first.
static func pieces(sky: CaveSky) -> Array[Dictionary]:
	var loose := CaveLoose.new()
	loose._sky = sky
	for c: Vector3i in sky.air:
		loose._read(c)
	for c: Vector3i in sky.air:
		loose._join(c)
	return loose._collect()


func _read(c: Vector3i) -> void:
	var mask: PackedByteArray = _sky.air[c]
	var size: Vector3i = _sky.ranges[c][1] - _sky.ranges[c][0]
	var lines := PackedInt32Array()
	lines.resize(size.y * size.z + 1)
	var solid: bool = mask.find(1) < 0
	for line: int in size.y * size.z:
		lines[line] = _from.size()
		var start: int = line * size.x
		var end: int = start + size.x
		var at: int = start
		while at < end:
			var rock: int = at if solid else mask.find(0, at)
			if rock < 0 or rock >= end:
				break
			var air: int = end if solid else mask.find(1, rock)
			if air < 0 or air > end:
				air = end
			_from.append(rock - start)
			_to.append(air - start - 1)
			_joined.append(_joined.size())
			at = air
	lines[size.y * size.z] = _from.size()
	_lines[c] = lines


func _join(c: Vector3i) -> void:
	var size: Vector3i = _sky.ranges[c][1] - _sky.ranges[c][0]
	var lines: PackedInt32Array = _lines[c]
	for line: int in size.y * size.z:
		if line % size.y > 0:
			_join_lines(lines, line - 1, lines, line)
		if line >= size.y:
			_join_lines(lines, line - size.y, lines, line)
	var next: Vector3i = c + Vector3i(1, 0, 0)
	if _lines.has(next):
		for line: int in size.y * size.z:
			var last: int = lines[line + 1] - 1
			var first: int = _lines[next][line]
			if last >= lines[line] and first < _lines[next][line + 1] and _to[last] == size.x - 1 and _from[first] == 0:
				_union(last, first)
	next = c + Vector3i(0, 1, 0)
	if _lines.has(next):
		var high: int = _sky.ranges[next][1].y - _sky.ranges[next][0].y
		for k: int in size.z:
			_join_lines(lines, k * size.y + size.y - 1, _lines[next], k * high)
	next = c + Vector3i(0, 0, 1)
	if _lines.has(next):
		for j: int in size.y:
			_join_lines(lines, (size.z - 1) * size.y + j, _lines[next], j)


func _join_lines(lines_a: PackedInt32Array, line_a: int, lines_b: PackedInt32Array, line_b: int) -> void:
	var a: int = lines_a[line_a]
	var b: int = lines_b[line_b]
	var end_a: int = lines_a[line_a + 1]
	var end_b: int = lines_b[line_b + 1]
	while a < end_a and b < end_b:
		if _from[a] <= _to[b] and _from[b] <= _to[a]:
			_union(a, b)
		if _to[a] < _to[b]:
			a += 1
		else:
			b += 1


func _root(row: int) -> int:
	while _joined[row] != row:
		_joined[row] = _joined[_joined[row]]
		row = _joined[row]
	return row


func _union(a: int, b: int) -> void:
	a = _root(a)
	b = _root(b)
	if a != b:
		_joined[maxi(a, b)] = mini(a, b)


func _collect() -> Array[Dictionary]:
	# What reaches a side of the grid is held; then the rest.
	var held: Dictionary[int, bool] = {}
	var end: Vector3i = _sky.whole - Vector3i.ONE
	for pass_: int in 2:
		var found: Dictionary[int, Dictionary] = {}
		for c: Vector3i in _lines:
			var lo: Vector3i = _sky.ranges[c][0]
			var high: int = _sky.ranges[c][1].y - lo.y
			var lines: PackedInt32Array = _lines[c]
			for line: int in lines.size() - 1:
				if lines[line] == lines[line + 1]:
					continue
				var y: int = lo.y + line % high
				var z: int = lo.z + line / high
				if pass_ == 0:
					var side: bool = y == 0 or z == 0 or y == end.y or z == end.z
					for row: int in range(lines[line], lines[line + 1]):
						if side or lo.x + _from[row] == 0 or lo.x + _to[row] == end.x:
							held[_root(row)] = true
					continue
				for row: int in range(lines[line], lines[line + 1]):
					var root: int = _root(row)
					if held.has(root):
						continue
					var a := Vector3i(lo.x + _from[row], y, z)
					var b := Vector3i(lo.x + _to[row], y, z)
					if not found.has(root):
						found[root] = {"points": 0, "a": a, "b": b, "rows": []}
					var piece: Dictionary = found[root]
					piece["points"] += b.x - a.x + 1
					piece["a"] = (piece["a"] as Vector3i).min(a)
					piece["b"] = (piece["b"] as Vector3i).max(b)
					piece["rows"].append([a, b.x])
		if pass_ == 1:
			return _listed(found)
	return []


func _listed(found: Dictionary[int, Dictionary]) -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for root: int in found:
		var piece: Dictionary = found[root]
		var box := AABB(_sky.low + Vector3(piece["a"]) * _sky.cell, Vector3(piece["b"] - piece["a"]) * _sky.cell)
		list.append({"volume": piece["points"] * pow(_sky.cell, 3.0), "at": _sky.low + Vector3(piece["rows"][0][0]) * _sky.cell, "box": box, "rows": piece["rows"]})
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["volume"] > b["volume"])
	return list
