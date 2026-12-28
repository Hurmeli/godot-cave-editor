@tool
class_name RuinPiece
extends StaticBody3D
## A built piece of an old ruin (the kit scenes in kit/ruins/): a few large placeholder
## stone pieces with collision, made from its settings when it enters the tree, so nothing
## but the settings is saved in a scene. Under a CaveRock it is also a shape for the bake:
## with `carve` on it cuts a box out of the rock round itself (`margin` to the sides,
## `headroom` above, its base as a flat floor), so the rock is cut back to the masonry;
## with `carve` off the rock is left alone and buries whatever part of it is in the rock.
##
## The origin is the middle of the base, standing on the floor at y = 0; the width runs
## along x and the depth along z. Stairs climb toward -z (forward).

enum Kind { WALL, ARCH, PILLAR, STAIRS, RUBBLE }

const STONE: Material = preload("res://addons/cave_editor/materials/stone.tres")
## A wall is made of slabs about this wide, in metres.
const SLAB: float = 2.0
## An arch's ring is this many pieces.
const RING_PIECES: int = 5
## Broken pieces keep at least this much height.
const MIN_HEIGHT: float = 0.5
## Gap between pieces.
const GAP: float = 0.04
## Rounding of the carved box's edges: at least the bake's cell size, or the edges come out
## as flat facets.
const CARVE_ROUNDING: float = 0.5
## How far below their base stairs fill in rock under themselves.
const STAIRS_FOOTING: float = 3.0

@export var kind: Kind = Kind.WALL:
	set(value):
		kind = value
		_rebuild()
## Width (x), height (y) and depth (z), in metres.
@export var size: Vector3 = Vector3(4, 3, 0.8):
	set(value):
		size = value
		_rebuild()
## 0 is intact; toward 1 tops break off lower and pieces lean more.
@export_range(0.0, 1.0, 0.05) var ruin: float = 0.3:
	set(value):
		ruin = value
		_rebuild()
## Picks a different arrangement of pieces with the same settings.
@export var variation: int = 1:
	set(value):
		variation = value
		_rebuild()
## Cuts the rock back round the piece when the cave is baked.
@export var carve: bool = true
@export var margin: float = 0.3
@export var headroom: float = 0.5
## How softly the carved box merges with the rock, in metres.
@export_range(0.0, 2.0, 0.05) var blend: float = 0.6

## Read by CaveField like any shape's: a ruin piece carves, without noise.
var fill: bool = false
var roughness: float = 0.0

## Set by prepare(): cave-space to local, and the carved box in local space.
var _to_local: Transform3D
var _carve_center: Vector3
var _carve_half: Vector3
var _built: Array[Node] = []


func _ready() -> void:
	collision_mask = 0  # layer world (1), detects nothing
	_rebuild()


## The pieces, as [[Transform3D, Vector3 size], ...] in local space. The same settings
## always give the same pieces.
func parts() -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([variation, kind])
	match kind:
		Kind.WALL:
			return _wall(rng)
		Kind.ARCH:
			return _arch(rng)
		Kind.PILLAR:
			return _pillar(rng)
		Kind.STAIRS:
			return _stairs()
		Kind.RUBBLE:
			return _rubble(rng)
	return []


## Collision faces in the given space (for the navmesh): the pieces, or for stairs the
## ramp that stands in for the steps.
func collision_faces(to_space: Transform3D) -> PackedVector3Array:
	var faces := PackedVector3Array()
	if kind == Kind.STAIRS:
		var wedge: PackedVector3Array = _ramp_points()
		# The walkable slope only, wound clockwise seen from above.
		var a: Vector3 = wedge[0]
		var b: Vector3 = wedge[1]
		var c: Vector3 = wedge[5]
		var d: Vector3 = wedge[4]
		for p: Vector3 in [a, c, b, a, d, c]:
			faces.append(to_space * p)
		return faces
	for part: Array in parts():
		for p: Vector3 in _box_triangles(part[0], part[1]):
			faces.append(to_space * p)
	return faces


## Called by the baker before sampling, with this node's transform in the CaveRock's space.
func prepare(to_cave: Transform3D) -> void:
	_to_local = to_cave.affine_inverse()
	var low := Vector3(-size.x * 0.5 - margin, 0.0, -size.z * 0.5 - margin)
	var high := Vector3(size.x * 0.5 + margin, size.y + headroom, size.z * 0.5 + margin)
	if kind == Kind.STAIRS:
		high.z += _step_run()  # the ramp starts a step in front of the stairs
	_carve_center = (low + high) * 0.5
	_carve_half = (high - low) * 0.5


## Cave-space box that holds the carved space (and for stairs the rock they rest on).
## Call prepare() first.
func bounds(to_cave: Transform3D) -> AABB:
	var box := AABB(_carve_center - _carve_half, _carve_half * 2.0)
	if kind == Kind.STAIRS:
		box = box.expand(Vector3(0, -STAIRS_FOOTING, 0))
	return to_cave * box


## Stairs bring their own rock: under the steps and as a landing behind the top, so they
## never stand free over a drop (CaveField fills this before carving).
func has_solid() -> bool:
	return kind == Kind.STAIRS


## Signed distance to that rock: the footprint, out to the landing behind the top, from
## STAIRS_FOOTING below the base up to the slope (level with the top beyond it).
func solid_distance(p: Vector3) -> float:
	var local: Vector3 = _to_local * p
	var back: float = -size.z * 0.5 - margin
	var front: float = size.z * 0.5
	var center := Vector3(0.0, 0.0, (front + back) * 0.5)
	var half := Vector3(size.x * 0.5, STAIRS_FOOTING, (front - back) * 0.5)
	var q: Vector3 = (local - center).abs() - half
	var d: float = q.max(Vector3.ZERO).length() + minf(maxf(q.x, maxf(q.y, q.z)), 0.0)
	return maxf(d, local.y - _stairs_floor(local.z))


## Height of the stairs' walking slope (the ramp) at a local z, level with the top beyond.
func _stairs_floor(z: float) -> float:
	var wedge: PackedVector3Array = _ramp_points()
	return size.y * clampf((wedge[0].z - z) / (wedge[0].z - wedge[2].z), 0.0, 1.0)


## Signed distance from a cave-space point to the carved box (rounded): negative inside.
## Stairs carve only above their slope, and level with their top beyond it, so the rock
## meets the top step instead of a trench behind it.
func distance(p: Vector3, _noise: float) -> float:
	var local: Vector3 = _to_local * p
	var q: Vector3 = (local - _carve_center).abs() - _carve_half + Vector3.ONE * CARVE_ROUNDING
	var d: float = q.max(Vector3.ZERO).length() + minf(maxf(q.x, maxf(q.y, q.z)), 0.0) - CARVE_ROUNDING
	if kind == Kind.STAIRS:
		d = maxf(d, _stairs_floor(local.z) - local.y)
	return d


func _rebuild() -> void:
	if not is_inside_tree():
		return
	for node: Node in _built:
		node.queue_free()
	_built.clear()
	var blocks: Array = parts()
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for part: Array in blocks:
		var corners: PackedVector3Array = _box_triangles(part[0], part[1])
		for k: int in range(0, corners.size(), 3):
			var normal: Vector3 = -(corners[k + 1] - corners[k]).cross(corners[k + 2] - corners[k]).normalized()
			for n: int in 3:
				tool.set_normal(normal)
				tool.add_vertex(corners[k + n])
	tool.set_material(STONE)
	var view := MeshInstance3D.new()
	view.name = "Masonry"
	view.mesh = tool.commit()
	add_child(view, false, Node.INTERNAL_MODE_BACK)
	_built.append(view)
	if kind == Kind.STAIRS:
		var ramp := ConvexPolygonShape3D.new()
		ramp.points = _ramp_points()
		_add_collision(ramp, Transform3D.IDENTITY)
	else:
		for part: Array in blocks:
			var box := BoxShape3D.new()
			box.size = part[1]
			_add_collision(box, part[0])


func _add_collision(shape: Shape3D, place: Transform3D) -> void:
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.transform = place
	add_child(collision, false, Node.INTERNAL_MODE_BACK)
	_built.append(collision)


## A wall of a few large slabs, about SLAB wide, standing on the floor side by side. With
## `ruin` their tops break off at different heights and they lean a little.
func _wall(rng: RandomNumberGenerator) -> Array:
	var w: float = size.x
	var h: float = size.y
	var slabs: Array = []
	var count: int = maxi(1, roundi(w / SLAB))
	# Split points jittered round even spacing, so slabs differ in width.
	var edges := PackedFloat32Array([-w * 0.5])
	for k: int in range(1, count):
		edges.append(-w * 0.5 + w * (k + rng.randf_range(-0.25, 0.25)) / count)
	edges.append(w * 0.5)
	for k: int in count:
		var width: float = edges[k + 1] - edges[k]
		var height: float = maxf(MIN_HEIGHT, h * (1.0 - ruin * rng.randf()))
		var lean: float = ruin * 0.02 * rng.randf_range(-1.0, 1.0)
		slabs.append([Transform3D(Basis(Vector3.UP, lean),
				Vector3((edges[k] + edges[k + 1]) * 0.5, height * 0.5, 0.0)),
				Vector3(width - GAP, height, size.z)])
	return slabs


## Two piers, a round arch of RING_PIECES pieces, and a beam over it to the full height.
## With `ruin` the beam may be gone and the piers' tops lower.
func _arch(rng: RandomNumberGenerator) -> Array:
	var w: float = size.x
	var pier: float = clampf(w * 0.22, 0.6, 1.2)
	var radius: float = (w - 2.0 * pier) * 0.5
	var ring: float = 0.55
	var spring: float = maxf(1.0, size.y - radius - ring)
	var pieces: Array = []
	# Piers: from the floor to the springing, and on above it beside the ring.
	for side: float in [-1.0, 1.0]:
		var top: float = maxf(spring, size.y * (1.0 - ruin * 0.5 * rng.randf()))
		pieces.append([Transform3D(Basis.IDENTITY, Vector3(side * (w - pier) * 0.5, top * 0.5, 0.0)),
				Vector3(pier - GAP, top, size.z)])
	# The ring: pieces round the half circle, each turned to face the centre.
	var mid: float = radius + ring * 0.5
	var chord: float = 2.0 * mid * sin(PI / (2.0 * RING_PIECES))
	for i: int in RING_PIECES:
		var angle: float = PI * (i + 0.5) / RING_PIECES
		pieces.append([Transform3D(Basis(Vector3.BACK, angle),
				Vector3(cos(angle) * mid, spring + sin(angle) * mid, 0.0)),
				Vector3(ring - GAP, chord - GAP, size.z)])
	# The beam across the top, if there is room and it has not fallen.
	var crown: float = spring + radius + ring
	if size.y - crown > 0.2 and rng.randf() >= ruin:
		pieces.append([Transform3D(Basis.IDENTITY, Vector3(0.0, (crown + size.y) * 0.5, 0.0)),
				Vector3(2.0 * radius - GAP, size.y - crown, size.z)])
	return pieces


## A plinth, one shaft broken off by `ruin`, and a capital if it is nearly whole.
func _pillar(rng: RandomNumberGenerator) -> Array:
	var pieces: Array = []
	pieces.append([Transform3D(Basis.IDENTITY, Vector3(0, 0.15, 0)), Vector3(size.x * 1.3, 0.3, size.z * 1.3)])
	var whole: bool = ruin < 0.15
	var top: float = maxf(0.3 + MIN_HEIGHT, size.y * (1.0 - ruin * rng.randf_range(0.5, 1.0)))
	var shaft: float = top - 0.3 - (0.3 if whole else 0.0)
	pieces.append([Transform3D(Basis(Vector3.UP, rng.randf_range(-0.05, 0.05)), Vector3(0, 0.3 + shaft * 0.5, 0)),
			Vector3(size.x, shaft, size.z)])
	if whole:
		pieces.append([Transform3D(Basis.IDENTITY, Vector3(0, 0.3 + shaft + 0.15, 0)),
				Vector3(size.x * 1.2, 0.3, size.z * 1.2)])
	return pieces


## Solid steps, each a block from the floor up.
func _stairs() -> Array:
	var blocks: Array = []
	var steps: int = _step_count()
	var rise: float = size.y / steps
	var run: float = _step_run()
	for k: int in steps:
		var height: float = (k + 1) * rise
		blocks.append([Transform3D(Basis.IDENTITY, Vector3(0, height * 0.5, size.z * 0.5 - (k + 0.5) * run)),
				Vector3(size.x, height - GAP, run - GAP)])
	return blocks


## A few large fallen chunks over the footprint, some tipped over.
func _rubble(rng: RandomNumberGenerator) -> Array:
	var chunks: Array = []
	var count: int = maxi(2, roundi(size.x * size.z * 0.5))
	for i: int in count:
		var extent := Vector3(rng.randf_range(0.6, 1.4), rng.randf_range(0.4, 0.7), rng.randf_range(0.5, 1.0))
		var basis := Basis(Vector3.UP, rng.randf() * TAU) 				* Basis(Vector3.RIGHT, rng.randf_range(-0.3, 0.3)) 				* Basis(Vector3.BACK, rng.randf_range(-0.3, 0.3))
		var at := Vector3(rng.randf_range(-0.5, 0.5) * size.x, extent.y * 0.5 - 0.08, rng.randf_range(-0.5, 0.5) * size.z)
		chunks.append([Transform3D(basis, at), extent])
	return chunks


func _step_count() -> int:
	return maxi(1, roundi(size.y / 0.25))


func _step_run() -> float:
	return size.z / _step_count()


## The stairs' collision: a wedge from the floor one step in front of the bottom step up to
## the top step's back edge, so feet slide up instead of catching on each step.
## Points: 0, 1 front at the floor (left, right); 2, 3 back at the floor; 4, 5 back at the top.
func _ramp_points() -> PackedVector3Array:
	var half: float = size.x * 0.5
	var front: float = size.z * 0.5 + _step_run()
	var back: float = -size.z * 0.5
	return PackedVector3Array([Vector3(-half, 0, front), Vector3(half, 0, front),
			Vector3(-half, 0, back), Vector3(half, 0, back),
			Vector3(-half, size.y, back), Vector3(half, size.y, back)])


## A box's 12 triangles, wound clockwise seen from outside (Godot's front face).
static func _box_triangles(place: Transform3D, extent: Vector3) -> PackedVector3Array:
	var triangles := PackedVector3Array()
	var half: Vector3 = extent * 0.5
	for axis: int in 3:
		var u := Vector3.ZERO
		var v := Vector3.ZERO
		u[(axis + 1) % 3] = half[(axis + 1) % 3]
		v[(axis + 2) % 3] = half[(axis + 2) % 3]
		for side: float in [-1.0, 1.0]:
			var c := Vector3.ZERO
			c[axis] = side * half[axis]
			var p00: Vector3 = place * (c - u - v)
			var p10: Vector3 = place * (c + u - v)
			var p11: Vector3 = place * (c + u + v)
			var p01: Vector3 = place * (c - u + v)
			# u x v points along +axis: keep that order on the -axis side, flip it on +axis.
			if side > 0.0:
				triangles.append_array([p00, p11, p10, p00, p01, p11])
			else:
				triangles.append_array([p00, p10, p11, p00, p11, p01])
	return triangles
