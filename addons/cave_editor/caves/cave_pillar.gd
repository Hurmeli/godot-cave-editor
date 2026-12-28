@tool
class_name CavePillar
extends Node3D
## Rock left standing in a drawn room (CaveRoom), from its floor to its roof: it breaks up a
## large floor and hides what is behind it. Put it under the room, so
## it goes with it, or straight under the CaveRock; the cave editor's Pillars button puts one
## where the room's floor is clicked.
##
## Only its place across the floor matters: it finds the floor and the roof itself, whatever
## heights the room has there, and goes a little way into both. Move it with Godot's move tool,
## turn it round the vertical to turn its long side, tilt it to make it lean, and size it with
## width and length (or the scale tool).
##
## It is wider at the floor and the roof than between them (`flare`), and uneven
## (`unevenness`): the bumps are read from noise at its place in the cave, so no two are alike,
## a duplicated one either. `shape_seed` picks others.
##
## CaveRock.shapes() puts it right after the last room it stands in, wherever it is in the
## tree: a room added later does not cut it away, and a passage still cuts through it.
##
## Built (`form`): somebody put it up. Square,
## eight-sided or round, straight, with a foot and a head that stand out if wanted, of a material of its own. It is no
## rock then: it stands in the bake as an exact shape beside the frames of passages (CaveFrame.put), so it may be thin,
## and nothing cuts through it.

const COLOR := Color(0.8, 0.5, 0.2, 0.3)
## The cave editor's Pillars button while it is on.
const PRESSED := Color(1.0, 0.65, 0.3)
## How far it goes into the rock under the lowest floor and over the highest roof it meets.
const BURIED: float = 1.0
## The flare reaches this share of the height from the floor and from the roof, at most
## FLARE_REACH metres.
const FLARE_SHARE: float = 0.35
const FLARE_REACH: float = 4.0
## Unevenness takes at most this share of the smaller half width: a waist is always left.
const MOST_UNEVEN: float = 0.55
const BUMP_GAIN: float = 2.0
## A node tipped over further than this (the up axis' y) stands upright instead.
const LEAST_UPRIGHT: float = 0.5
## Where the middle line is, is worked out at heights this far apart.
const WAY_STEP: float = 0.5
## Directions the floor and the roof are read in round the foot and the top.
const LOOKS: int = 8
## What it is across, if it is built.
enum Section { SQUARE, EIGHT_SIDED, ROUND }
## A built one's foot and head are so many times as high as they stand out, no less than the second (metres) and no more
## than a share of the whole.
const PLINTH_HIGH: float = 2.5
const PLINTH_LEAST: float = 0.15
const PLINTH_SHARE: float = 0.2
## How many sides a round one has, and how far apart the floors inside it are that keep creatures' ground out of it.
const ROUND_SIDES: int = 24
const SLABS: float = 1.0
## Settings that came after caves had been baked (CaveRoom.LATER).
const LATER: Dictionary[StringName, Variant] = {
	&"form": CaveForm.Kind.NATURAL, &"section": Section.SQUARE, &"plinth": 0.15, &"material": null,
}
## What only a built one asks for, and what only a natural one does.
const OF_BUILT: Array[StringName] = [&"section", &"plinth", &"material"]
const OF_NATURAL: Array[StringName] = [&"flare", &"unevenness", &"shape_seed", &"roughness", &"blend"]
## The preview's points round and rings up.
const PREVIEW_ROUND: int = 20
const PREVIEW_RINGS: int = 9

## Natural: rock left standing, no two alike. Built: a pillar that somebody put up.
@export var form: CaveForm.Kind = CaveForm.Kind.NATURAL:
	set(value):
		form = value
		notify_property_list_changed()
		refresh()
## What a built one is across.
@export var section: Section = Section.SQUARE:
	set(value):
		section = value
		refresh()
## How far a built one's foot and head stand out all round, in metres. 0: it has none.
@export_range(0.0, 1.0, 0.01, "or_greater", "suffix:m") var plinth: float = 0.15:
	set(value):
		plinth = value
		refresh()
## What a built one is of (any StandardMaterial3D); empty: as the walls of its room. Bake to see it.
@export var material: BaseMaterial3D
## Across its short side, halfway up, in metres.
@export_range(1.0, 20.0, 0.1, "or_greater") var width: float = 4.0:
	set(value):
		width = value
		refresh()
## Across its long side (the node's z), halfway up, in metres.
@export_range(1.0, 40.0, 0.1, "or_greater") var length: float = 5.5:
	set(value):
		length = value
		refresh()
## How much further out it reaches all round at the floor and at the roof, in metres.
@export_range(0.0, 5.0, 0.1) var flare: float = 1.0:
	set(value):
		flare = value
		refresh()
## How far its sides go out and in, and its middle line sideways, in metres.
@export_range(0.0, 5.0, 0.1) var unevenness: float = 1.0:
	set(value):
		unevenness = value
		refresh()
## Another number, other bumps.
@export var shape_seed: int = 1:
	set(value):
		shape_seed = value
		refresh()
## How far the rock's noise pushes its surface in and out, in metres.
@export_range(0.0, 3.0, 0.05) var roughness: float = 0.6
## How softly it meets the floor and the roof, in metres.
@export_range(0.0, 5.0, 0.1) var blend: float = 1.5

## Rock put back, not air (what the baker and CaveMap.shapes_of read).
var fill: bool = true
## The rooms it may stand in, [[CaveRoom, its transform in the cave], ...]: CaveRock.shapes()
## gives them; without, prepare() looks for them under the CaveRock.
var rooms: Array = []

## Set by prepare(), in cave space: whether it stands in a room, the floor and the roof on its
## middle line, its ends, where that line is at each WAY_STEP from the lower end, its half
## widths and turn, and the bumps.
var _stands: bool = false
var _floor: float = 0.0
var _roof: float = 0.0
var _low: float = 0.0
var _high: float = 0.0
var _way := PackedVector2Array()
var _half := Vector2.ONE
var _turn: float = 0.0
var _upright: float = 1.0
var _uneven: float = 0.0
var _flare_reach: float = 1.0
## The highest floor and the lowest roof it meets: a built one's foot and head are seen all round.
var _ground: float = 0.0
var _lid: float = 0.0
var _noise: FastNoiseLite
## The rooms met by its foot, its top or its middle line.
var _met: Array[CaveRoom] = []
var _preview: MeshInstance3D
var _redraw_queued: bool = false


func _enter_tree() -> void:
	add_to_group(&"cave_pillars")
	if Engine.is_editor_hint():
		set_notify_transform(true)
		refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and Engine.is_editor_hint():
		refresh()


func _validate_property(property: Dictionary) -> void:
	if LATER.has(property["name"]) and get(property["name"]) == LATER[property["name"]]:
		property["usage"] &= ~PROPERTY_USAGE_STORAGE
	if property["name"] in (OF_NATURAL if is_built() else OF_BUILT):
		property["usage"] &= ~PROPERTY_USAGE_EDITOR
	if is_built() and property["name"] in [&"width", &"length"]:
		property["hint_string"] = "0.2,10,0.05,or_greater,suffix:m"


func is_built() -> bool:
	return form == CaveForm.Kind.BUILT


## Called by the baker before sampling, with this node's transform in the CaveRock's space.
func prepare(to_cave: Transform3D) -> void:
	_stand(to_cave, _rooms_round(), false)


## Does it stand in a room? Call prepare() first.
func stands() -> bool:
	return _stands


## The rooms it stands in. Call prepare() first.
func holders() -> Array[CaveRoom]:
	return _met


## Finds the floor and the roof and works out the pillar between them. rough: read the rooms
## as their previews do (in the editor, while something is being dragged).
func _stand(to_cave: Transform3D, among: Array, rough: bool) -> void:
	_stands = false
	_met.clear()
	for entry: Array in among:
		if rough:
			(entry[0] as CaveRoom).prepare(Transform3D.IDENTITY, CaveRoom.PREVIEW_LATTICE, CaveRoom.PREVIEW_REACH)
		else:
			(entry[0] as CaveRoom).prepare(entry[1])
	var at: Vector3 = to_cave.origin
	var middle := Vector2(at.x, at.z)
	var span: Vector2 = _open_at(among, middle, at.y, INF)
	if is_nan(span.x):
		return
	var up: Vector3 = to_cave.basis.y.normalized()
	_upright = up.y if up.y >= LEAST_UPRIGHT else 1.0
	var sideways: Vector2 = Vector2(up.x, up.z) / up.y if up.y >= LEAST_UPRIGHT else Vector2.ZERO
	var across := Vector2(to_cave.basis.x.x, to_cave.basis.x.z)
	_turn = across.angle() if across.length() > 0.01 else 0.0
	_half = Vector2(width * to_cave.basis.x.length(), length * to_cave.basis.z.length()) * 0.5
	_uneven = minf(unevenness, minf(_half.x, _half.y) * MOST_UNEVEN) if not is_built() else 0.0
	_noise = FastNoiseLite.new()
	_noise.seed = shape_seed
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.fractal_octaves = 2
	_noise.frequency = 1.0 / clampf((_half.x + _half.y) * 1.3, 2.5, 12.0)
	_floor = span.x
	_roof = span.y
	# A leaning one's foot and top are elsewhere than its node.
	for again: int in 2 if sideways != Vector2.ZERO else 0:
		var foot: Vector2 = _open_at(among, middle + sideways * (_floor - at.y), _floor, BURIED)
		var top: Vector2 = _open_at(among, middle + sideways * (_roof - at.y), _roof, BURIED)
		_floor = _floor if is_nan(foot.x) else foot.x
		_roof = _roof if is_nan(top.x) else top.y
	# The lowest floor and the highest roof under and over all of it.
	var low: float = _floor
	var high: float = _roof
	_ground = _floor
	_lid = _roof
	var out: float = plinth if is_built() else flare + _uneven
	for ring: float in [0.5, 1.0]:
		for k: int in LOOKS:
			var off: Vector2 = Vector2.from_angle(TAU * k / LOOKS) * (_half + Vector2.ONE * out) * ring
			off = off.rotated(_turn)
			var foot: Vector2 = _open_at(among, middle + sideways * (_floor - at.y) + off, _floor, BURIED)
			var top: Vector2 = _open_at(among, middle + sideways * (_roof - at.y) + off, _roof, BURIED)
			low = low if is_nan(foot.x) else minf(low, foot.x)
			high = high if is_nan(top.x) else maxf(high, top.y)
			_ground = _ground if is_nan(foot.x) else maxf(_ground, foot.x)
			_lid = _lid if is_nan(top.x) else minf(_lid, top.y)
	_low = low - BURIED
	_high = high + BURIED
	_flare_reach = clampf((_roof - _floor) * FLARE_SHARE, 0.5, FLARE_REACH)
	# The middle line: leaning, and wandering from side to side (not at the floor: it stands
	# where it is put).
	_way.clear()
	var from: Vector2 = _wander(_floor, at)
	for k: int in ceili((_high - _low) / WAY_STEP) + 2:
		var y: float = _low + k * WAY_STEP
		_way.append(middle + sideways * (y - at.y) + _wander(y, at) - from)
	_stands = true


func _wander(y: float, at: Vector3) -> Vector2:
	return Vector2(_bump(at.x + 311.0, y * 0.6, at.z), _bump(at.x, y * 0.6, at.z + 173.0)) * _uneven


## The noise at a place, stretched to use the whole of -1 to 1: unevenness is then in metres.
func _bump(x: float, y: float, z: float) -> float:
	return tanh(BUMP_GAIN * _noise.get_noise_3d(x, y, z))


## The floor and the roof (cave space) of the space open at a place across the cave, at about
## a height (at most `off` over or under it: INF for the nearest): the rooms open into each
## other there count as one. NAN when there is none.
func _open_at(among: Array, across: Vector2, y: float, off: float) -> Vector2:
	var spans: Array[Vector2] = []
	var owners: Array[CaveRoom] = []
	for entry: Array in among:
		var place: Transform3D = entry[1]
		var local: Vector3 = place.affine_inverse() * Vector3(across.x, place.origin.y, across.y)
		var span: Vector2 = (entry[0] as CaveRoom).open_span(Vector2(local.x, local.z))
		if not is_nan(span.x):
			spans.append(span + Vector2.ONE * place.origin.y)
			owners.append(entry[0])
	var best: int = -1
	var nearest: float = off
	for n: int in spans.size():
		var gap: float = maxf(maxf(spans[n].x - y, y - spans[n].y), 0.0)
		if gap < nearest or (best < 0 and gap <= nearest):
			best = n
			nearest = gap
	if best < 0:
		return Vector2(NAN, NAN)
	var whole: Vector2 = spans[best]
	var used: Array[int] = [best]
	var grown: bool = true
	while grown:
		grown = false
		for n: int in spans.size():
			if not n in used and spans[n].x <= whole.y and spans[n].y >= whole.x:
				whole = Vector2(minf(whole.x, spans[n].x), maxf(whole.y, spans[n].y))
				used.append(n)
				grown = true
	for n: int in used:
		if not owners[n] in _met:
			_met.append(owners[n])
	return whole


## The rooms it may stand in: those given, or every room of the CaveRock it is under.
func _rooms_round() -> Array:
	if not rooms.is_empty():
		return rooms
	var rock: CaveRock = _rock()
	var found: Array = []
	if rock != null:
		for room: Node in CaveMap.shapes_of(rock, "CaveRoom"):
			found.append([room, CaveMap.to_rock(room as Node3D, rock)])
	return found


func _rock() -> CaveRock:
	var node: Node = get_parent()
	while node != null and not node is CaveRock:
		node = node.get_parent()
	return node as CaveRock


## Cave-space box that holds the shape (without roughness or blend). Call prepare() first.
func bounds(_to_cave: Transform3D) -> AABB:
	if not _stands:
		return AABB()
	var reach: float = maxf(_half.x, _half.y) + flare + _uneven if not is_built() else _half.length() + plinth
	var box := AABB(Vector3(_way[0].x, _low, _way[0].y), Vector3.ZERO)
	for at: Vector2 in _way:
		box = box.expand(Vector3(at.x, _high, at.y))
	return AABB(box.position - Vector3(reach, 0.0, reach), box.size + Vector3(reach, 0.0, reach) * 2.0)


## Signed distance (approximate) from a cave-space point to the pillar's surface: negative
## inside. noise is the CaveRock's, -1..1.
func distance(p: Vector3, noise: float) -> float:
	if not _stands:
		return INF
	return maxf(_beside(p) * _upright + (roughness * noise if not is_built() else 0.0), maxf(_low - p.y, p.y - _high))


## How far a point is outside the pillar's side at its own height, level (negative inside).
func _beside(p: Vector3) -> float:
	var middle: Vector2 = middle_at(p.y)
	var off: Vector2 = Vector2(p.x, p.z) - middle
	var q: Vector2 = off.rotated(-_turn)
	if is_built():
		return _beside_built(q, _half + Vector2.ONE * _stands_out(p.y))
	# An ellipse (Inigo Quilez' bound).
	var share: float = (q / _half).length()
	var rate: float = (q / (_half * _half)).length()
	if rate < 1e-5:
		return -minf(_half.x, _half.y)
	# Less for how fast the flare closes there, so it stays about a distance.
	var closing: float = 2.0 * flare * _near_end(p.y) / _flare_reach
	return (share * (share - 1.0) / rate - _out(middle + off / share, p.y)) / sqrt(1.0 + closing * closing)


## The same for a built one: q from its middle, its long side along y, `half` as wide as it is there.
func _beside_built(q: Vector2, half: Vector2) -> float:
	if section == Section.ROUND:
		var share: float = (q / half).length()
		var rate: float = (q / (half * half)).length()
		return share * (share - 1.0) / rate if rate > 1e-5 else -minf(half.x, half.y)
	var past: Vector2 = q.abs() - half
	var off: float = minf(maxf(past.x, past.y), 0.0) + past.max(Vector2.ZERO).length()
	if section == Section.EIGHT_SIDED:
		off = maxf(off, (q.abs() - Vector2(half.x, half.y * tan(PI / 8.0))).dot(Vector2(half.y, half.x).normalized()))
	return off


## How high a built one's foot and head are.
func _plinth_high() -> float:
	return minf(maxf(plinth * PLINTH_HIGH, PLINTH_LEAST), (_lid - _ground) * PLINTH_SHARE) if plinth > 0.005 else 0.0


## How far a built one's foot or head stands out at a height.
func _stands_out(y: float) -> float:
	var high: float = _plinth_high()
	return plinth if high > 0.0 and (y < _ground + high or y > _lid - high) else 0.0


## A built one's corners at a height, in the cave's space, `out` further out than its half widths.
func _corners(y: float, out: float) -> PackedVector3Array:
	var half: Vector2 = _half + Vector2.ONE * out
	var round_it := PackedVector2Array()
	match section:
		Section.SQUARE:
			round_it = [Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1)]
		Section.EIGHT_SIDED:
			var t: float = tan(PI / 8.0)
			round_it = [Vector2(1, -t), Vector2(1, t), Vector2(t, 1), Vector2(-t, 1), Vector2(-1, t), Vector2(-1, -t), Vector2(-t, -1), Vector2(t, -1)]
		Section.ROUND:
			for k: int in ROUND_SIDES:
				round_it.append(Vector2.from_angle(TAU * k / ROUND_SIDES))
	var middle: Vector2 = middle_at(y)
	var found := PackedVector3Array()
	for corner: Vector2 in round_it:
		var at: Vector2 = middle + (corner * half).rotated(_turn)
		found.append(Vector3(at.x, y, at.y))
	return found


## A built one's triangles, in the cave's space, the UVs in metres: from under the floor to over the roof, its picture
## going round it a whole number of times. Call prepare() first.
func stuff() -> CaveFrame.Stuff:
	var made := CaveFrame.Stuff.new()
	if not _stands or not is_built():
		return made
	var high: float = _plinth_high()
	var at: Array[Vector2] = [Vector2(_low, plinth if high > 0.0 else 0.0)]  # [how high, how far out], going up
	if high > 0.0:
		at.append_array([Vector2(_ground + high, plinth), Vector2(_ground + high, 0.0), Vector2(_lid - high, 0.0), Vector2(_lid - high, plinth)] as Array[Vector2])
	at.append(Vector2(_high, at[0].y))
	var of_it: BaseMaterial3D = made_of()
	var repeat: float = of_it.uv1_scale.x if of_it != null else 1.0
	for n: int in at.size() - 1:
		var below: PackedVector3Array = _corners(at[n].x, at[n].y)
		var above: PackedVector3Array = _corners(at[n + 1].x, at[n + 1].y)
		var level: bool = is_equal_approx(at[n].x, at[n + 1].x)
		var middle: Vector2 = middle_at(at[n].x)
		var whole: float = 0.0
		for k: int in below.size():
			whole += below[k].distance_to(below[(k + 1) % below.size()])
		var wide: float = maxf(roundf(whole * repeat), 1.0) / (whole * repeat) if repeat > 0.0 else 1.0
		var along: float = 0.0
		for k: int in below.size():
			var next: int = (k + 1) % below.size()
			var on: float = along + below[k].distance_to(below[next])
			var corners: Array[Vector3] = [below[k], below[next], above[next], above[k]]
			var ways: Array[Vector3] = []
			var laid: Array[Vector2] = []
			if level:  # the top of the foot, the underside of the head
				ways.resize(4)
				ways.fill(Vector3.UP if at[n].y > at[n + 1].y else Vector3.DOWN)
				for corner: Vector3 in corners:
					laid.append((Vector2(corner.x, corner.z) - middle).rotated(-_turn))
			else:
				var flat: Vector3 = (above[k] - below[k]).cross(below[next] - below[k]).normalized()
				for corner: int in 4:
					var out: Vector2 = (Vector2(corners[corner].x, corners[corner].z) - middle_at(corners[corner].y)).rotated(-_turn) / (_half * _half)
					ways.append(flat if section != Section.ROUND else Vector3(out.rotated(_turn).x, 0.0, out.rotated(_turn).y).normalized())
				laid = [Vector2(along * wide, _floor - at[n].x), Vector2(on * wide, _floor - at[n].x), Vector2(on * wide, _floor - at[n + 1].x), Vector2(along * wide, _floor - at[n + 1].x)]
			for t: Array in [[0, 1, 2], [0, 2, 3]]:
				var facing: Vector3 = (corners[t[2]] - corners[t[0]]).cross(corners[t[1]] - corners[t[0]])
				for c: int in (t if facing.dot(ways[t[0]]) > 0.0 else [t[0], t[2], t[1]]):
					made.vertices.append(corners[c])
					made.normals.append(ways[c])
					made.laid.append(laid[c])
			along = on
	return made


## Floors inside a built one, so close together that nobody stands between them: a navmesh would lay ground in it.
func slabs() -> PackedVector3Array:
	var found := PackedVector3Array()
	if not _stands or not is_built():
		return found
	for n: int in ceili((_high - _low) / SLABS):
		var ring: PackedVector3Array = _corners(_low + n * SLABS, 0.0)
		for k: int in range(1, ring.size() - 1):
			found.append_array([ring[0], ring[k], ring[k + 1]])
	return found


## What a built one is of; null: the cave's own rock.
func made_of() -> BaseMaterial3D:
	return material if material != null else _met[0].wall_material if not _met.is_empty() else null


## The middle of its foot, in the cave's space. Call prepare() first.
func foot() -> Vector3:
	var at: Vector2 = middle_at(_floor)
	return Vector3(at.x, _floor, at.y)


## How much further out than its half widths the side is at a height, by a place on the ellipse.
func _out(at: Vector2, y: float) -> float:
	var near_end: float = _near_end(y)
	return flare * near_end * near_end + _uneven * _bump(at.x, y * 0.7, at.y)


## How far into the flare a height is: 1 at the floor and the roof, 0 between the flares.
func _near_end(y: float) -> float:
	return clampf(1.0 - minf(y - _floor, _roof - y) / _flare_reach, 0.0, 1.0)


## Where its middle line is at a height, across the cave. Call prepare() first.
func middle_at(y: float) -> Vector2:
	var step: float = clampf((y - _low) / WAY_STEP, 0.0, _way.size() - 1.001)
	return _way[int(step)].lerp(_way[int(step) + 1], step - int(step))


## Its outline at a height, in cave space (x, z). Call prepare() first.
func ring_at(y: float, points: int = PREVIEW_ROUND) -> PackedVector2Array:
	var ring := PackedVector2Array()
	var middle: Vector2 = middle_at(y)
	for k: int in points:
		var way: Vector2 = (Vector2.from_angle(TAU * k / points) * _half).normalized().rotated(_turn)
		var reach: float = 1.0 / (way.rotated(-_turn) / _half).length()
		for again: int in 6:
			var at: Vector2 = middle + way * reach
			reach = maxf(reach - _beside(Vector3(at.x, y, at.y)), 0.1)
		ring.append(middle + way * reach)
	return ring


## The floor and the roof on its middle line, in cave space. Call prepare() first.
func floor_and_roof() -> Vector2:
	return Vector2(_floor, _roof)


## How far along a ray (cave space, `along` one metre long) its side is met, INF if it is not:
## for picking it with the mouse. Call prepare() first.
func ray_meets(from: Vector3, along: Vector3) -> float:
	if not _stands:
		return INF
	var box: AABB = bounds(Transform3D.IDENTITY)
	var enters: Variant = from if box.has_point(from) else box.intersects_ray(from, along)
	if enters == null:
		return INF
	var far: float = from.distance_to(enters)
	var last: float = far + box.size.length()
	while far < last:
		var off: float = distance(from + along * far, 0.0)
		if off < 0.05:
			return far
		far += maxf(off * 0.5, 0.05)
	return INF


## Where it stands, for the key of a cell's bake (CaveCellBaker._state): the room it stands in
## may change without anything stored here changing.
func bake_state() -> Array:
	return [_stands, _floor, _roof, _low, _high]


## Redraws the preview once at the end of the frame (editor), however many changes came in it.
func refresh() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree() or _redraw_queued:
		return
	_redraw_queued = true
	_redraw.call_deferred()


func _redraw() -> void:
	_redraw_queued = false
	var rock: CaveRock = _rock()
	if not is_inside_tree() or rock == null:
		return
	if _preview == null:
		_preview = CaveField.make_preview(self)
	_preview.mesh = null
	var to_cave: Transform3D = CaveMap.to_rock(self, rock)
	rooms = []
	_stand(to_cave, _rooms_round(), true)
	if not _stands:
		return
	var to_local: Transform3D = to_cave.affine_inverse()
	if is_built():
		var drawn := SurfaceTool.new()
		drawn.begin(Mesh.PRIMITIVE_TRIANGLES)
		for at: Vector3 in stuff().vertices:
			drawn.add_vertex(to_local * Vector3(at.x, clampf(at.y, _ground, _lid), at.z))
		var seen: ArrayMesh = drawn.commit()
		seen.surface_set_material(0, CaveRoom._material(COLOR))
		_preview.mesh = seen
		return
	var rings: Array[PackedVector3Array] = []
	for r: int in PREVIEW_RINGS:
		var y: float = lerpf(_floor, _roof, float(r) / (PREVIEW_RINGS - 1))
		var ring := PackedVector3Array()
		for at: Vector2 in ring_at(y):
			ring.append(to_local * Vector3(at.x, y, at.y))
		rings.append(ring)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r: int in rings.size() - 1:
		for n: int in PREVIEW_ROUND:
			var next: int = (n + 1) % PREVIEW_ROUND
			for at: Vector3 in [rings[r][n], rings[r][next], rings[r + 1][next], rings[r][n], rings[r + 1][next], rings[r + 1][n]]:
				tool.add_vertex(at)
	var mesh: ArrayMesh = tool.commit()
	mesh.surface_set_material(0, CaveRoom._material(COLOR))
	_preview.mesh = mesh


## A built one for a built room of such a size: all of them alike, square to its longest wall.
static func plain(reach: float, turn: float) -> CavePillar:
	var pillar := CavePillar.new()
	pillar.name = "Pillar"
	pillar.form = CaveForm.Kind.BUILT
	pillar.width = snappedf(clampf(reach * 0.2, 0.6, 1.6), 0.1)
	pillar.length = pillar.width
	pillar.rotation.y = turn
	return pillar


## A pillar for a room some `reach` metres from its middle to its walls: of a size to suit it,
## no two the same.
static func rolled(rng: RandomNumberGenerator, reach: float) -> CavePillar:
	var pillar := CavePillar.new()
	pillar.name = "Pillar"
	pillar.width = snappedf(clampf(reach * rng.randf_range(0.35, 0.6), 2.0, 7.0), 0.1)
	pillar.length = snappedf(pillar.width * rng.randf_range(1.1, 1.8), 0.1)
	pillar.flare = snappedf(pillar.width * rng.randf_range(0.15, 0.3), 0.1)
	pillar.unevenness = snappedf(pillar.width * rng.randf_range(0.2, 0.35), 0.1)
	pillar.shape_seed = rng.randi_range(1, 999)
	pillar.rotation.y = snappedf(rng.randf_range(-PI, PI), 0.01)
	return pillar
