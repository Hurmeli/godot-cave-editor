class_name CaveFrame
extends RefCounted
## Frames of masonry that stand in a passage: doorways without doors where it goes into a room, and pillars with an
## arch or a lintel along it. What a passage has is set on it (CavePassage, "Frames"); where they stand and what they
## look like is worked out here, for the bakes (put), the editor's preview and the layout check.
##
## They are not carved out of the rock but stand in it, as exact shapes, a body of the bake of their own (Frames): solid,
## and creatures walk through them. Each reaches a little into the rock round it, so nothing is seen between.

## What it is above: as the passage is, straight across, round, or nothing but the two pillars.
enum Top { AS_PASSAGE, FLAT, ARCHED, NONE }

## All in metres. A doorway covers so much of the room's wall round it, and stands out from that; its sill is so high.
const BORDER: float = 0.2
const STANDS_OUT: float = 0.12
const STANDS_OUT_NATURAL: float = 0.3
const SILL: float = 0.02
## A lintel lies so much of the inset under the vault where that meets the pillars, or they would only touch in the rock.
const UNDER_VAULT: float = 0.5
const UNDER_VAULT_NATURAL: float = 1.0
## So far into the rock behind it, and under the floor.
const BEHIND: float = 0.3
const UNDER: float = 0.4
## Clear of a corner and of a shaft, the frames that come every so often.
const CLEAR: float = 0.3
## A doorway stands in its wall's plane if the passage meets it no more askew than this, and across the passage if it does.
const ASKEW: float = deg_to_rad(40.0)
const PARTS: int = 10  # of a quarter of an arch
const ROUND: float = 0.3  # a vault of less is a flat ceiling
## In a frame's own x and y, where y is up (Vector2.UP is the other way: down the screen).
const UPWARDS := Vector2(0, 1)


## One of them. `at`: the middle of the floor there; x across, y up, z along the passage, a doorway's into the room.
class Frame:
	var at: Transform3D
	## Of the passage there: half its width, its height, the radius of its vault.
	var half: float
	var height: float
	var vault: float
	var wide: float = 1.0  # across the plane of a corner a passage is so much wider
	var from: float
	var to: float
	var behind: float = BEHIND
	var doorway: bool = false
	## How far along the passage.
	var off: float


## Triangles, with the UVs in metres.
class Stuff:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var laid := PackedVector2Array()


static func has_any(passage: CavePassage) -> bool:
	return passage.bridge != CavePassage.Bridge.ONLY and (passage.doorways or passage.frame_every > 0.0 or passage.framed.has(1.0))


## The frames of a passage, in the cave's space. Prepares it.
static func of(rock: CaveRock, passage: CavePassage) -> Array[Frame]:
	var found: Array[Frame] = []
	if not has_any(passage) or passage.curve == null or passage.curve.point_count < 2:
		return found
	passage.prepare(CaveMap.to_rock(passage, rock))
	var length: float = passage.curve.get_baked_length()
	var last: int = passage.curve.point_count - 1
	# What the frames that come every so often keep clear of: [from, to, does one stand right beside it].
	var stops: Array[Array] = []
	for which: int in 2:
		var mine: bool = passage.has_frame(0 if which == 0 else last)
		var there: Frame = null
		if (passage.doorways or mine) and not passage.ends_as_shaft(which):
			there = _doorway(rock, passage, which)
			if there == null and mine:
				there = _across(passage, clampf(0.0 if which == 0 else length, passage.frame_depth * 0.5, length - passage.frame_depth * 0.5))
		var off: float = _goes_in(rock, passage, which)
		off = there.off if there != null else off if which == 0 else length - off
		stops.append([off, off, false])
		if there != null:
			found.append(there)
	for n: int in range(1, last):
		var off: float = passage.curve.get_closest_offset(passage.curve.get_point_position(n))
		if off <= stops[0][1] + 0.1 or off >= stops[1][0] - 0.1 or passage.is_shaft_at(off):
			continue
		if passage.has_frame(n):
			found.append(_across(passage, off))
			stops.append([off, off, false])
		elif passage.turn_at(off) > 0.15:
			var clear: float = passage.turn_at(off) * passage.size_at(off).x * 0.5 + passage.frame_depth * 0.5 + CLEAR
			stops.append([off - clear, off + clear, true])
	if passage.frame_every > 0.0:
		for span: Vector2 in passage.shaft_spans():
			stops.append([span.x - CLEAR, span.y + CLEAR, false])
		var to_rock: Transform3D = CaveMap.to_rock(passage, rock)
		for other: Node in rock.find_children("*", "CavePassage", true, false):
			for joins: Vector2 in _joins(rock, passage, other as CavePassage, to_rock):
				stops.append([joins.x - joins.y, joins.x + joins.y, true])
		stops = _merged(stops)
		for k: int in stops.size() - 1:
			for off: float in _spread(stops[k], stops[k + 1], passage.frame_every, passage.frame_depth):
				var frame: Frame = _across(passage, off)
				if _has_walls(rock, passage, frame, to_rock):
					found.append(frame)
	found.sort_custom(func(a: Frame, b: Frame) -> bool: return a.off < b.off)
	return found


## Where another passage's ends come into this one: [how far along, how much it takes to either side].
static func _joins(rock: CaveRock, passage: CavePassage, other: CavePassage, to_rock: Transform3D) -> PackedVector2Array:
	var found := PackedVector2Array()
	if other == passage or other.curve == null or other.curve.point_count < 2 or other.bridge == CavePassage.Bridge.ONLY:
		return found
	for n: int in [0, other.curve.point_count - 1]:
		var at: Vector3 = to_rock.affine_inverse() * (CaveMap.to_rock(other, rock) * other.curve.get_point_position(n))
		if passage.holds_branch(at):
			var size: float = other.size_at(0.0 if n == 0 else other.curve.get_baked_length()).x * 0.5 + BORDER + passage.frame_depth * 0.5 + CLEAR
			found.append(Vector2(passage.curve.get_closest_offset(at), size))
	return found


## The stops in order, those that overlap as one.
static func _merged(stops: Array[Array]) -> Array[Array]:
	stops.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var found: Array[Array] = []
	for stop: Array in stops:
		if not found.is_empty() and stop[0] <= found[-1][1]:
			if stop[1] > found[-1][1]:
				found[-1] = [found[-1][0], stop[1], stop[2]]
		else:
			found.append(stop)
	return found


## Is there rock on both sides for its pillars, and not a room or another passage?
static func _has_walls(rock: CaveRock, passage: CavePassage, frame: Frame, to_rock: Transform3D) -> bool:
	for side: float in [-1.0, 1.0]:
		var place: Vector3 = frame.at * Vector3(side * (frame.half * frame.wide + BORDER), 0.5, 0.0)
		if CaveMap.holder_at(rock, place, passage) != null:
			return false
	return true


## Even places between two stops, about so far apart.
static func _spread(before: Array, after: Array, every: float, depth: float) -> PackedFloat32Array:
	var found := PackedFloat32Array()
	var long: float = after[0] - before[1]
	if long < depth:
		if long > 0.0 and before[2] and after[2]:
			found.append(before[1] + long * 0.5)
		return found
	var parts: int = maxi(1, roundi(long / every))
	for i: int in range(0 if before[2] else 1, parts + 1 if after[2] else parts):
		found.append(before[1] + long * i / parts)
	return found


## One across the passage so far along it; in the plane of a corner there.
static func _across(passage: CavePassage, off: float) -> Frame:
	var frame := Frame.new()
	var place: Transform3D = passage.floor_frame(off)
	var turn: float = passage.turn_at(off)
	frame.at = place
	frame.wide = sqrt(1.0 + turn * turn)
	_measure(frame, passage, off)
	frame.from = -passage.frame_depth * 0.5
	frame.to = passage.frame_depth * 0.5
	# On a slope and round a corner the passage's walls are not where they are in the middle of it.
	frame.behind += (passage.slope_at(off) + turn) * passage.frame_depth * 0.5
	return frame


static func _measure(frame: Frame, passage: CavePassage, off: float) -> void:
	var shape: Vector4 = passage.shape_at(off)
	frame.off = off
	frame.half = shape.x * 0.5
	frame.height = shape.y
	if CaveForm.of(passage) == CaveForm.Kind.BUILT:
		var vault: float = minf(clampf(shape.w, 0.0, 1.0) * frame.half, frame.height * 0.5)
		frame.vault = vault if vault >= ROUND else 0.0
	else:
		frame.vault = minf(frame.half, frame.height * 0.5) if shape.w > 0.3 else 0.0
		frame.behind += CaveForm.roughness_of(passage) + 0.3


## The doorway at an end (0 the first, 1 the last) that is in a room or in another passage: in the wall it comes
## through. Null: it is in neither.
static func _doorway(rock: CaveRock, passage: CavePassage, which: int) -> Frame:
	var length: float = passage.curve.get_baked_length()
	var off: float = _goes_in(rock, passage, which)
	if off <= 0.0:
		return null
	var along: float = off if which == 0 else length - off
	var frame := Frame.new()
	frame.doorway = true
	frame.at = passage.floor_frame(along)
	if which == 0:  # z goes into the room
		frame.at.basis = frame.at.basis.rotated(Vector3.UP, PI)
	_measure(frame, passage, along)
	var out: float = STANDS_OUT
	var room: CaveRoom = CaveFit.room_of(rock, passage, which)
	if room != null:
		var to_rock: Transform3D = CaveMap.to_rock(room, rock)
		var wall: CaveFit.Wall = CaveFit.wall_met(passage, which, to_rock.affine_inverse() * CaveMap.to_rock(passage, rock), room.outline())
		var into: Vector3 = (to_rock.basis * Vector3(-wall.out.x, 0.0, -wall.out.y)).normalized() if wall != null else frame.at.basis.z
		var askew: float = into.angle_to(frame.at.basis.z)
		if wall != null and wall.long > frame.half and askew <= ASKEW:
			frame.at.basis = Basis(Vector3.UP.cross(into), Vector3.UP, into)
			frame.wide = 1.0 / cos(askew)
		if CaveForm.of(room) == CaveForm.Kind.NATURAL:
			out = STANDS_OUT_NATURAL
	frame.from = out - passage.frame_depth
	frame.to = out
	return frame


## How far from an end the passage comes through the wall of what that is in; 0 if it is in nothing.
static func _goes_in(rock: CaveRock, passage: CavePassage, which: int) -> float:
	var room: CaveRoom = CaveFit.room_of(rock, passage, which)
	var to_rock: Transform3D = CaveMap.to_rock(passage, rock)
	if room != null:
		var wall: CaveFit.Wall = CaveFit.wall_met(passage, which, CaveMap.to_rock(room, rock).affine_inverse() * to_rock, room.outline())
		return wall.off if wall != null else 0.0
	var length: float = passage.curve.get_baked_length()
	var end: Vector3 = to_rock * passage.curve.sample_baked(0.0 if which == 0 else length, true)
	var other := CaveMap.holder_at(rock, end, passage) as CavePassage
	if other == null:
		return 0.0
	other.prepare(CaveMap.to_rock(other, rock))
	for k: int in range(1, ceili(length / 0.1)):
		var at: Vector3 = to_rock * passage.curve.sample_baked(k * 0.1 if which == 0 else length - k * 0.1, true)
		if other.distance(at + Vector3.UP, 0.0) > 0.0:
			return k * 0.1
	return 0.0


## How wide and how high one can go through it (metres).
static func opening(frame: Frame, passage: CavePassage) -> Vector2:
	return Vector2(2.0 * (frame.half - passage.frame_inset), frame.height if passage.frame_top == Top.NONE else _opens_to(frame, passage))


static func _opens_to(frame: Frame, passage: CavePassage) -> float:
	var top: float = frame.height - passage.frame_inset
	if passage.frame_top != Top.FLAT:
		return top
	var under: float = UNDER_VAULT_NATURAL if CaveForm.of(passage) == CaveForm.Kind.NATURAL else UNDER_VAULT
	return minf(top, _vault_over(frame, frame.half - passage.frame_inset) - passage.frame_inset * under)


## How high the passage is so far off its middle.
static func _vault_over(frame: Frame, across: float) -> float:
	var past: float = clampf(across - (frame.half - frame.vault), 0.0, frame.vault)
	return frame.height - frame.vault + sqrt(maxf(frame.vault * frame.vault - past * past, 0.0))


## A frame's triangles, in the cave's space.
static func stuff(frame: Frame, passage: CavePassage) -> Stuff:
	var made := Stuff.new()
	var inner: float = maxf(frame.half - passage.frame_inset, 0.2)
	var outer: float = frame.half + (BORDER if frame.doorway else frame.behind)
	var top: float = frame.height + (BORDER if frame.doorway else frame.behind)
	var foot: float = -UNDER - frame.behind
	var ends := Vector2(frame.from, frame.to)
	if passage.frame_top == Top.NONE:
		var high: float = _vault_over(frame, inner) + 0.15 if not frame.doorway else top
		for side: float in [-1.0, 1.0]:
			var post := PackedVector2Array([Vector2(inner, foot), Vector2(inner, high), Vector2(outer, high), Vector2(outer, foot)])
			for n: int in post.size():
				post[n].x *= side
			_caps(made, frame, post, ends)
			_across_it(made, frame, [post[0], post[1]], Vector2(-side, 0), ends)
			if frame.doorway:
				_across_it(made, frame, [post[2], post[3]], Vector2(side, 0), ends)
				_across_it(made, frame, [post[1], post[2]], Vector2.UP * -1.0, ends)
	else:
		var opens: float = _opens_to(frame, passage)
		var vault: float = 0.0
		if passage.frame_top == Top.ARCHED and frame.vault == 0.0:
			vault = minf(inner, opens * 0.5)
		elif passage.frame_top != Top.FLAT:
			vault = maxf(frame.vault - passage.frame_inset, 0.0)
		var within: Array[PackedVector2Array] = _arch(inner, opens, vault, foot)
		var round_it: bool = vault > 0.0 and frame.vault > 0.0
		if round_it:  # its stones go round it with the vault
			var without: Array[PackedVector2Array] = _arch(outer, top, frame.vault + outer - frame.half, foot)
			var up: PackedFloat32Array = _from_floor(within[0])
			for n: int in within[0].size() - 1:
				var deep := Vector2(within[0][n].distance_to(without[0][n]), within[0][n + 1].distance_to(without[0][n + 1]))
				for z: float in [ends.x, ends.y]:
					_quad(made, frame, [_at(within[0][n], z), _at(within[0][n + 1], z), _at(without[0][n + 1], z), _at(without[0][n], z)],
							[Vector3(0, 0, signf(z - ends.x - 0.001))], [Vector2(0, -up[n]), Vector2(0, -up[n + 1]), Vector2(deep.y, -up[n + 1]), Vector2(deep.x, -up[n])])
				_band(made, frame, within, up, n, ends, -1.0)
				if frame.doorway:
					_band(made, frame, without, up, n, ends, 1.0)
		else:
			var sides := PackedVector2Array([Vector2(outer, foot), Vector2(outer, top), Vector2(-outer, top), Vector2(-outer, foot)])
			var face := PackedVector2Array(sides)
			for n: int in range(within[0].size() - 1, -1, -1):
				face.append(within[0][n])
			_caps(made, frame, face, ends)
			var up: PackedFloat32Array = _from_floor(within[0])
			for n: int in within[0].size() - 1:
				if vault > 0.0:
					_band(made, frame, within, up, n, ends, -1.0)
				elif not within[0][n].is_equal_approx(within[0][n + 1]):
					_across_it(made, frame, [within[0][n], within[0][n + 1]], -within[1][n], ends)
			if frame.doorway:
				_across_it(made, frame, [sides[0], sides[1]], Vector2.RIGHT, ends)
				_across_it(made, frame, [sides[1], sides[2]], Vector2(0, 1), ends)
				_across_it(made, frame, [sides[2], sides[3]], Vector2.LEFT, ends)
	if frame.doorway:
		_across_it(made, frame, [Vector2(-inner, SILL), Vector2(inner, SILL)], Vector2(0, 1), ends)
		_caps(made, frame, PackedVector2Array([Vector2(-inner, -UNDER), Vector2(-inner, SILL), Vector2(inner, SILL), Vector2(inner, -UNDER)]), ends)
	return made


static func _at(p: Vector2, z: float) -> Vector3:
	return Vector3(p.x, p.y, z)


## Up one side, over and down the other: [the points, which way out is there]. Without a vault its two corners are
## there twice, for each way.
static func _arch(half: float, top: float, vault: float, foot: float) -> Array[PackedVector2Array]:
	var points := PackedVector2Array([Vector2(half, foot)])
	var ways := PackedVector2Array([Vector2.RIGHT])
	for side: int in 2:
		for k: int in PARTS + 1:
			var angle: float = PI * 0.5 * (side + float(k) / PARTS)
			var way := Vector2(cos(angle), sin(angle))
			points.append(Vector2((half - vault) * (1.0 if side == 0 else -1.0), top - vault) + way * vault)
			if vault == 0.0:
				way = Vector2.RIGHT if side == 0 and k == 0 else Vector2.LEFT if side == 1 and k == PARTS else UPWARDS
			ways.append(way)
	points.append(Vector2(-half, foot))
	ways.append(Vector2.LEFT)
	return [points, ways]


## How far each point of an arch is from the floor along it, on its own side: the rows of its stones are the same on both.
static func _from_floor(points: PackedVector2Array) -> PackedFloat32Array:
	var along := PackedFloat32Array([points[0].y])
	for n: int in range(1, points.size()):
		along.append(along[-1] + points[n].distance_to(points[n - 1]))
	var whole: float = along[-1] + points[-1].y
	for n: int in along.size():
		along[n] = minf(along[n], whole - along[n])
	return along


## The stretch of an arch from its n-th point, from the one end of the frame to the other: its inside (-1) or outside (1).
static func _band(made: Stuff, frame: Frame, arch: Array[PackedVector2Array], up: PackedFloat32Array, n: int, ends: Vector2, out: float) -> void:
	var a: Vector2 = arch[0][n]
	var b: Vector2 = arch[0][n + 1]
	if a.is_equal_approx(b):
		return
	var from: Vector2 = arch[1][n] * out
	var to: Vector2 = arch[1][n + 1] * out
	_quad(made, frame, [_at(a, ends.x), _at(b, ends.x), _at(b, ends.y), _at(a, ends.y)], [_at(from, 0), _at(to, 0), _at(to, 0), _at(from, 0)],
			[Vector2(ends.x, -up[n]), Vector2(ends.x, -up[n + 1]), Vector2(ends.y, -up[n + 1]), Vector2(ends.y, -up[n])])


## A straight side from the one end of the frame to the other.
static func _across_it(made: Stuff, frame: Frame, side: Array[Vector2], way: Vector2, ends: Vector2) -> void:
	var laid: Array[Vector2] = []
	for corner: Vector3 in [_at(side[0], ends.x), _at(side[1], ends.x), _at(side[1], ends.y), _at(side[0], ends.y)]:
		laid.append(Vector2(corner.x, corner.z) if absf(way.y) > 0.5 else Vector2(corner.z, -corner.y))
	_quad(made, frame, [_at(side[0], ends.x), _at(side[1], ends.x), _at(side[1], ends.y), _at(side[0], ends.y)], [_at(way, 0)], laid)


## A face at both ends of the frame.
static func _caps(made: Stuff, frame: Frame, face: PackedVector2Array, ends: Vector2) -> void:
	var parts: PackedInt32Array = Geometry2D.triangulate_polygon(face)
	for z: float in [ends.x, ends.y]:
		var way := Vector3(0, 0, signf(z - ends.x - 0.001))
		for t: int in range(0, parts.size(), 3):
			var corners: Array[Vector2] = [face[parts[t]], face[parts[t + 1]], face[parts[t + 2]]]
			_triangle(made, frame, [_at(corners[0], z), _at(corners[1], z), _at(corners[2], z)], [way, way, way],
					[Vector2(corners[0].x, -corners[0].y), Vector2(corners[1].x, -corners[1].y), Vector2(corners[2].x, -corners[2].y)])


static func _quad(made: Stuff, frame: Frame, at: Array[Vector3], ways: Array[Vector3], laid: Array[Vector2]) -> void:
	var each: Array[Vector3] = ways.duplicate()
	while each.size() < 4:  # flat: one for all of it
		each.append(ways[0])
	_triangle(made, frame, [at[0], at[1], at[2]], [each[0], each[1], each[2]], [laid[0], laid[1], laid[2]])
	_triangle(made, frame, [at[0], at[2], at[3]], [each[0], each[2], each[3]], [laid[0], laid[2], laid[3]])


static func _triangle(made: Stuff, frame: Frame, at: Array[Vector3], ways: Array[Vector3], laid: Array[Vector2]) -> void:
	var facing: Vector3 = (at[2] - at[0]).cross(at[1] - at[0])
	if facing.length_squared() < 1e-9:
		return
	for n: int in ([0, 1, 2] if facing.dot(ways[0] + ways[1] + ways[2]) > 0.0 else [0, 2, 1]):
		made.vertices.append(frame.at * (at[n] * Vector3(frame.wide, 1, 1)))
		made.normals.append((frame.at.basis * (ways[n] * Vector3(1.0 / frame.wide, 1, 1))).normalized())
		made.laid.append(laid[n] * Vector2(frame.wide if absf(ways[n].x) < 0.5 else 1.0, 1.0))


## Of two boxes side by side a point between them is in one only.
static func _is_in(at: Vector3, box: AABB) -> bool:
	var on: Vector3 = at - box.position
	return on.x >= 0.0 and on.y >= 0.0 and on.z >= 0.0 and on.x < box.size.x and on.y < box.size.y and on.z < box.size.z


## All the frames of a cave, [passage, Frame] each, and its built pillars, [pillar, null]. Before its shapes are
## prepared for a bake: this prepares some of them otherwise.
static func all(rock: CaveRock) -> Array[Array]:
	var found: Array[Array] = []
	for node: Node in rock.find_children("*", "CavePassage", true, false):
		for frame: Frame in of(rock, node as CavePassage):
			found.append([node, frame])
	for pillar: CavePillar in CaveMap.pillars(rock):
		if pillar.is_built():
			found.append([pillar, null])
	return found


## Puts the frames and built pillars (those whose foot is in `within`, if it has a size) under a bake's root: a body with
## a mesh, a surface for each material, and what is solid of it. Returns its triangles, for the navmesh.
static func put(frames: Array[Array], root: Node3D, bare: ShaderMaterial, within: AABB = AABB()) -> PackedVector3Array:
	var faces := PackedVector3Array()
	var sets: Dictionary[BaseMaterial3D, Stuff] = {}
	for entry: Array in frames:
		var pillar := entry[0] as CavePillar
		var passage := entry[0] as CavePassage
		var frame: Frame = entry[1]
		if within.has_volume() and not _is_in(pillar.foot() if pillar != null else frame.at.origin, within):
			continue
		var of_it: BaseMaterial3D
		if pillar != null:
			of_it = pillar.made_of()
			faces.append_array(pillar.slabs())
		else:
			of_it = passage.frame_material if passage.frame_material != null else passage.wall_material
		if not sets.has(of_it):
			sets[of_it] = Stuff.new()
		var made: Stuff = pillar.stuff() if pillar != null else stuff(frame, passage)
		sets[of_it].vertices.append_array(made.vertices)
		sets[of_it].normals.append_array(made.normals)
		sets[of_it].laid.append_array(made.laid)
		faces.append_array(made.vertices)
	if faces.is_empty():
		return faces
	var mesh := ArrayMesh.new()
	for of_it: BaseMaterial3D in sets:
		var colors := PackedColorArray()
		colors.resize(sets[of_it].vertices.size())
		colors.fill(Color(0.0, 1.0, 1.0, 1.0))  # under the ground, all of the material, by the UVs
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = sets[of_it].vertices
		arrays[Mesh.ARRAY_NORMAL] = sets[of_it].normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_TEX_UV] = sets[of_it].laid
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, CaveDressing.look_all_of(bare, of_it) if of_it != null else bare)
	var body := StaticBody3D.new()  # layer world (1), detects nothing
	body.name = "Frames"
	body.collision_mask = 0
	var view := MeshInstance3D.new()
	view.name = "Mesh"
	view.mesh = mesh
	body.add_child(view)
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var collision := CollisionShape3D.new()
	collision.name = "Collision"
	collision.shape = shape
	body.add_child(collision)
	root.add_child(body)
	return faces
