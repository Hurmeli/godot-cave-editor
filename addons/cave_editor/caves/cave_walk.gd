@tool
class_name CaveWalk
extends Node3D
## A cave carved by a random walk (after PhantasyDev's BasicVoxelCaveGen, which does the
## same with godot_voxel at runtime): a walker starts at this node and takes `steps`
## random steps. At each one it carves a sphere of air round itself, then looks for the
## wall in a random direction and puts a smaller blob of rock back there, which keeps
## the walls lumpy. The result is a knot of rounded rooms and squeezes, not a passage:
## an unbiased walk wanders about sqrt(steps) steps from where it started. `drift`
## pulls it one way, which stretches the knot into a winding passage.
##
## Nothing here keeps floors walkable, walls 2 m thick or the walk in one piece: that is
## what the prototype is for.
##
## The spheres are worked out from walk_seed when the cave is baked, in the CaveRock's
## space (only this node's position counts, not its rotation), and the baker samples
## them like other shapes (CaveRock.shapes() lists each one). Same seed and settings,
## same cave.

const CARVE_COLOR := Color(0.3, 0.6, 1.0, 0.18)
const FILL_COLOR := Color(0.8, 0.5, 0.2, 0.25)
## Spheres smaller than this are left out (the random sizes reach 0).
const MIN_RADIUS: float = 0.3
## The wall is looked for in steps this long.
const RAY_STEP: float = 0.25

@export var walk_seed: int = 1:
	set(value):
		walk_seed = value
		_update_preview()
@export_range(1, 2000) var steps: int = 100:
	set(value):
		steps = value
		_update_preview()
@export var step_length: float = 1.0:
	set(value):
		step_length = value
		_update_preview()
## Each step goes to one of the 26 neighbours on a grid (every axis -1, 0 or +1; the
## original's way). Off: any direction, one step_length long.
@export var lattice: bool = true:
	set(value):
		lattice = value
		_update_preview()
## How much of each random step goes up or down (the drift aside): 1 the original's
## walk, 0 a level one. Lower keeps the cave in a flatter band, easier to get round.
@export_range(0.0, 1.0, 0.05) var vertical: float = 1.0:
	set(value):
		vertical = value
		_update_preview()
## Added to every step, in metres: a pull that turns the knot into a passage.
@export var drift: Vector3 = Vector3.ZERO:
	set(value):
		drift = value
		_update_preview()
## The carved spheres' radius, and how far it varies either way (a fraction of it).
## The original: 2 m, all of it (0 to 4 m).
@export var radius: float = 2.0:
	set(value):
		radius = value
		_update_preview()
@export_range(0.0, 1.0, 0.05) var radius_spread: float = 1.0:
	set(value):
		radius_spread = value
		_update_preview()
## Each carved sphere is this many times as high as it is wide: under 1 the passages
## are wider than high, flatter and less like round tubes.
@export_range(0.3, 1.0, 0.05) var squash: float = 1.0:
	set(value):
		squash = value
		_update_preview()
## Chance per carved sphere of a smaller twin carved beside it, to its left or right of
## the step: the passage gets wider and lopsided, less round. The twin's size and how far
## its centre is from the sphere's, as fractions of the sphere's radius (random within
## each range). Twins have their own random numbers: turning them on or off does not
## change the walk's path or its spheres (blobs still land on the wall, wherever the
## twins have moved it).
@export_range(0.0, 1.0, 0.05) var twin_chance: float = 0.0:
	set(value):
		twin_chance = value
		_update_preview()
@export var twin_size: Vector2 = Vector2(0.4, 0.7):
	set(value):
		twin_size = value
		_update_preview()
@export var twin_offset: Vector2 = Vector2(0.6, 1.0):
	set(value):
		twin_offset = value
		_update_preview()
## Chance a twin goes on the same side as the one before: high, and one wall bulges
## for a stretch while the other stays smooth, so the passage is not symmetrical.
@export_range(0.0, 1.0, 0.05) var twin_same_side: float = 0.8:
	set(value):
		twin_same_side = value
		_update_preview()
## How far a twin sits above or below its sphere, a fraction of the sphere's radius
## (random within the range): the cross-section leans instead of staying level.
@export var twin_rise: Vector2 = Vector2(-0.4, 0.3):
	set(value):
		twin_rise = value
		_update_preview()
## Cuts every carved sphere (and its twin, with the same planes) flat floor_below under
## its centre and roof_above over it, in metres: a floor to walk on and a flat ceiling.
## Spheres too small to reach a plane are not changed by it.
@export var flat_floor: bool = false:
	set(value):
		flat_floor = value
		_update_preview()
@export var floor_below: float = 1.2:
	set(value):
		floor_below = value
		_update_preview()
@export var flat_roof: bool = false:
	set(value):
		flat_roof = value
		_update_preview()
@export var roof_above: float = 1.8:
	set(value):
		roof_above = value
		_update_preview()
## The floor and ceiling planes lean sideways (about the walk's heading) by up to this
## many degrees. Every step the lean has tilt_chance of picking a new target, and it
## turns towards its target by at most tilt_rate degrees a step, so it changes over a
## stretch and the floor has no ridge. Its own random numbers: the path stays the same.
@export_range(0.0, 45.0, 0.5) var max_tilt: float = 0.0:
	set(value):
		max_tilt = value
		_update_preview()
## Every new lean target is at least this steep, to one side or the other: above 0 the
## passage is always tipping, never level for long.
@export_range(0.0, 45.0, 0.5) var min_tilt: float = 0.0:
	set(value):
		min_tilt = value
		_update_preview()
@export_range(0.0, 1.0, 0.01) var tilt_chance: float = 0.06:
	set(value):
		tilt_chance = value
		_update_preview()
@export_range(0.1, 10.0, 0.1) var tilt_rate: float = 1.5:
	set(value):
		tilt_rate = value
		_update_preview()
## Chance per step of a rock blob on the wall, its mean radius and how far that varies
## (a fraction of it; the original: 1 m, two times, so -1 to 3 m, a quarter of them none).
@export_range(0.0, 1.0, 0.05) var blob_chance: float = 1.0:
	set(value):
		blob_chance = value
		_update_preview()
@export var blob_radius: float = 1.0:
	set(value):
		blob_radius = value
		_update_preview()
@export_range(0.0, 3.0, 0.05) var blob_spread: float = 2.0:
	set(value):
		blob_spread = value
		_update_preview()
## Blobs stay this far clear of the walker's path (every point it stepped to): they can
## narrow a passage but not plug it. 0 lets them plug it (the original's way, harmless in
## a knot, which has ways round, but it seals off parts of a drifting walk).
@export var path_clearance: float = 1.2:
	set(value):
		path_clearance = value
		_update_preview()
## How far the walker looks for the wall to put a blob on.
@export var wall_reach: float = 20.0
## The walker stays this far under the surface plus its largest sphere's radius, so
## every sphere has at least this much rock over it (the original: 5 m under the top).
@export var roof: float = 3.0:
	set(value):
		roof = value
		_update_preview()
## How far the walls are pushed in and out by noise, in metres.
@export_range(0.0, 3.0, 0.05) var roughness: float = 0.4
## How softly each sphere merges with what came before it, in metres.
@export_range(0.0, 5.0, 0.1) var blend: float = 1.0

var _preview: MeshInstance3D


## One sphere of the walk, carving air or with fill adding rock; with height under 1, a
## sphere squashed to that share of its radius up and down. Has what CaveField needs of
## a shape.
class Stamp:
	extends RefCounted
	var center: Vector3
	var radius: float
	var height: float = 1.0
	var fill: bool
	var roughness: float
	var blend: float
	## Flat cuts (carves only): air only between the planes through plane_at, normal up,
	## floor_below under it and roof_above over it. INF for no cut.
	var plane_at: Vector3
	var up: Vector3 = Vector3.UP
	var floor_below: float = INF
	var roof_above: float = INF

	func prepare(_to_cave: Transform3D) -> void:
		pass

	func bounds(_to_cave: Transform3D) -> AABB:
		var half := Vector3(radius, radius * height, radius)
		return AABB(center - half, half * 2.0)

	func distance(p: Vector3, noise: float) -> float:
		var d: float
		if height >= 1.0:
			d = p.distance_to(center) - radius
		else:
			# Ellipsoid bound, as CaveChamber.distance: near the wall the bound, at the
			# middle (k0 - 1) * the smaller radius, never deeper than that.
			var radii := Vector3(radius, radius * height, radius)
			var local: Vector3 = p - center
			var k0: float = (local / radii).length()
			var k1: float = (local / (radii * radii)).length()
			if k0 >= 1.0:
				d = k0 * (k0 - 1.0) / k1
			else:
				d = (k0 - 1.0) * radii.y
				if k1 > 1e-6:
					d = minf(d, k0 * (k0 - 1.0) / k1)
				d = maxf(d, -radii.y)
		d += roughness * noise
		var along: float = (p - plane_at).dot(up)
		if floor_below < INF:
			d = CaveField.smooth_max(d, -floor_below - along, CaveField.FLOOR_BLEND)
		if roof_above < INF:
			d = CaveField.smooth_max(d, along - roof_above, CaveField.FLOOR_BLEND)
		return d

	func contains(p: Vector3) -> bool:
		var along: float = (p - plane_at).dot(up)
		if along < -floor_below or along > roof_above:
			return false
		var local: Vector3 = p - center
		local.y /= height
		return local.length_squared() < radius * radius


func _ready() -> void:
	if Engine.is_editor_hint():
		_update_preview()


## The walk's spheres in cave space, in the order they apply, for a walk starting at
## to_cave.origin.
func stamps(to_cave: Transform3D) -> Array[Stamp]:
	var rng := RandomNumberGenerator.new()
	rng.seed = walk_seed
	var result: Array[Stamp] = []
	var top: float = -roof - radius * (1.0 + radius_spread)
	var at: Vector3 = to_cave.origin
	at.y = minf(at.y, top)
	var carves: Array[Stamp] = []
	var walked := PackedVector3Array([at])
	var twin_rng := RandomNumberGenerator.new()
	twin_rng.seed = hash("twin:%d" % walk_seed)
	var twin_side: Array[float] = [1.0]  # the last twin's side, kept between calls
	var tilt_rng := RandomNumberGenerator.new()
	tilt_rng.seed = hash("tilt:%d" % walk_seed)
	var tilt: float = 0.0
	var tilt_target: float = 0.0
	# The walk's heading, smoothed: lattice steps zigzag, the lean follows the way it goes.
	var heading := Vector3(drift.x, 0, drift.z)
	for i: int in steps:
		var from: Vector3 = at
		at += _direction(rng) * Vector3(1, vertical, 1) * step_length + drift
		at.y = minf(at.y, top)
		walked.append(at)
		heading = heading.lerp(Vector3(at.x - from.x, 0, at.z - from.z), 0.2)
		if tilt_rng.randf() < tilt_chance:
			var steep: float = tilt_rng.randf_range(minf(min_tilt, max_tilt), max_tilt)
			tilt_target = steep if tilt_rng.randf() < 0.5 else -steep
		tilt = move_toward(tilt, tilt_target, tilt_rate)
		var up := Vector3.UP
		if tilt != 0.0 and heading.length_squared() > 1e-6:
			up = up.rotated(heading.normalized(), deg_to_rad(tilt))
		var r: float = radius * (1.0 + rng.randf_range(-radius_spread, radius_spread))
		if r >= MIN_RADIUS:
			var carve: Stamp = _stamp(at, r, false)
			carve.height = squash
			_cut(carve, at, up)
			result.append(carve)
			carves.append(carve)
			var twin: Stamp = _twin(twin_rng, carve, at - from, twin_side)
			if twin != null:
				_cut(twin, at, up)
				result.append(twin)
				carves.append(twin)
		if rng.randf() < blob_chance:
			var way := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
			var b: float = blob_radius * (1.0 + rng.randf_range(-blob_spread, blob_spread))
			if way.length_squared() > 1e-6 and b >= MIN_RADIUS:
				var hit: Variant = _wall(at, way.normalized(), carves)
				if hit != null:
					result.append(_stamp(hit, b, true))
	if path_clearance <= 0.0:
		return result
	var kept: Array[Stamp] = []
	for stamp: Stamp in result:
		if not stamp.fill or _clear_of(stamp, walked):
			kept.append(stamp)
	return kept


## The flat cuts, through the walk's point at, leaning to up.
func _cut(stamp: Stamp, at: Vector3, up: Vector3) -> void:
	stamp.plane_at = at
	stamp.up = up
	stamp.floor_below = floor_below if flat_floor else INF
	stamp.roof_above = roof_above if flat_roof else INF


## A smaller sphere beside the carve, left or right of the step's way, or null this time.
## Always draws the same random numbers, so twin_chance changes nothing else.
func _twin(twin_rng: RandomNumberGenerator, carve: Stamp, step: Vector3, last_side: Array[float]) -> Stamp:
	var roll: float = twin_rng.randf()
	var size: float = twin_rng.randf_range(twin_size.x, twin_size.y)
	var offset: float = twin_rng.randf_range(twin_offset.x, twin_offset.y)
	var switch: bool = twin_rng.randf() >= twin_same_side
	var rise: float = twin_rng.randf_range(twin_rise.x, twin_rise.y)
	var angle: float = twin_rng.randf() * TAU
	if roll >= twin_chance or carve.radius * size < MIN_RADIUS:
		return null
	if switch:
		last_side[0] = -last_side[0]
	var side_sign: float = last_side[0]
	var flat := Vector3(step.x, 0, step.z)
	var side: Vector3 = Vector3(-flat.z, 0, flat.x).normalized() if flat.length_squared() > 1e-6 \
			else Vector3(cos(angle), 0, sin(angle))
	var twin: Stamp = _stamp(carve.center + side * side_sign * carve.radius * offset
			+ Vector3.UP * rise * carve.radius * carve.height, carve.radius * size, false)
	twin.height = squash
	return twin


func _clear_of(blob: Stamp, walked: PackedVector3Array) -> bool:
	var reach: float = blob.radius + path_clearance
	for p: Vector3 in walked:
		if p.distance_squared_to(blob.center) < reach * reach:
			return false
	return true


func _direction(rng: RandomNumberGenerator) -> Vector3:
	if lattice:
		return Vector3(rng.randi_range(-1, 1), rng.randi_range(-1, 1), rng.randi_range(-1, 1))
	var way := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
	return way.normalized() if way.length_squared() > 1e-6 else Vector3.ZERO


## The first point along the ray outside every sphere carved so far (the wall, give or
## take the noise), or null if there is none within wall_reach.
func _wall(from: Vector3, way: Vector3, carves: Array[Stamp]) -> Variant:
	var near: Array[Stamp] = []
	for carve: Stamp in carves:
		if carve.center.distance_to(from) < wall_reach + carve.radius:
			near.append(carve)
	var t: float = 0.0
	while t <= wall_reach:
		var p: Vector3 = from + way * t
		var inside: bool = false
		for carve: Stamp in near:
			if carve.contains(p):
				inside = true
				break
		if not inside:
			return p
		t += RAY_STEP
	return null


func _stamp(center: Vector3, r: float, fill: bool) -> Stamp:
	var stamp := Stamp.new()
	stamp.center = center
	stamp.radius = r
	stamp.fill = fill
	stamp.roughness = roughness
	stamp.blend = blend
	return stamp


## Editor only: every sphere as a see-through ball (blue air, orange rock).
func _update_preview() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	if _preview == null:
		_preview = CaveField.make_preview(self)
	var to_cave: Transform3D = global_transform
	var rock: Node = get_parent()
	while rock != null and not rock is CaveRock:
		rock = rock.get_parent()
	if rock != null:
		to_cave = (rock as Node3D).global_transform.affine_inverse() * global_transform
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ball := SphereMesh.new()
	ball.radial_segments = 8
	ball.rings = 4
	var arrays: Array = ball.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var to_local: Transform3D = to_cave.affine_inverse()
	var base: int = 0
	for stamp: Stamp in stamps(to_cave):
		tool.set_color(FILL_COLOR if stamp.fill else CARVE_COLOR)
		var center: Vector3 = to_local * stamp.center
		for v: Vector3 in vertices:
			# The ball's radius is 0.5.
			tool.add_vertex(center + v * 2.0 * stamp.radius * Vector3(1, stamp.height, 1))
		for index: int in indices:
			tool.add_index(base + index)
		base += vertices.size()
	_preview.mesh = tool.commit()
	var material: StandardMaterial3D = CaveField.preview_material(Color.WHITE)
	material.vertex_color_use_as_albedo = true
	_preview.material_override = material


## Settings for make_cave(), by name: the original's numbers, a longer walk of them, and
## one pulled along (a winding passage).
const PRESETS: Dictionary = {
	"original": {"path_clearance": 0.0},
	"long": {"steps": 400},
	"drift": {"steps": 300, "drift": Vector3(0, -0.03, -0.45)},
	"flat": {"steps": 250, "vertical": 0.25},
	"flat_drift": {"steps": 300, "vertical": 0.25, "drift": Vector3(0, -0.03, -0.45)},
	"flat_drift_twin": {"steps": 300, "vertical": 0.25, "drift": Vector3(0, -0.03, -0.45), "twin_chance": 0.7},
	"flat_drift_wide": {"steps": 300, "vertical": 0.25, "drift": Vector3(0, -0.03, -0.45), "twin_chance": 0.7, "squash": 0.75},
	"flat_drift_cut": {"steps": 300, "vertical": 0.25, "drift": Vector3(0, -0.03, -0.45), "twin_chance": 0.7, "squash": 0.75,
			"flat_floor": true, "flat_roof": true},
	"flat_drift_tilt": {"steps": 300, "vertical": 0.25, "drift": Vector3(0, -0.03, -0.45), "twin_chance": 0.7, "squash": 0.75,
			"flat_floor": true, "flat_roof": true, "max_tilt": 12.0},
	"flat_drift_steep": {"steps": 300, "vertical": 0.25, "drift": Vector3(0, -0.03, -0.45), "twin_chance": 0.7, "squash": 0.75,
			"flat_floor": true, "flat_roof": true, "min_tilt": 18.0, "max_tilt": 28.0, "tilt_chance": 0.05, "tilt_rate": 3.0},
}


static func cave_name(preset: String, seed_value: int) -> String:
	return "walk_%s_%d" % [preset, seed_value]


## A cave scene (world/caves/walk/walk_<preset>_<seed>.tscn): the usual hill and entrance
## (CaveLayout) into one small chamber, and a walk from that chamber with a preset's
## settings. Metadata "cave" as CaveLayout.build gives it, so cave_trial3 loads it; its
## teleport point is the walk's sphere furthest from the chamber.
static func make_cave(preset: String, seed_value: int) -> CaveRock:
	if not PRESETS.has(preset):
		push_error("CaveWalk: unknown preset %s (%s)" % [preset, ", ".join(PRESETS.keys())])
		return null
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("walk:%d" % seed_value)
	var layout := CaveLayout.new()
	var way_in: PackedVector3Array = layout.make_entrance(rng)
	var room := CaveLayout.Room.new()
	room.number = 1
	room.size = Vector3(12, 6, 12)
	room.base = layout.mouth.base + Vector3(0, -4, -18)
	room.radius = 6.0
	room.inner = 4.0
	room.clear = 4.5
	room.roughness = 0.5
	layout.rooms.append(room)
	layout.link(layout.join(CaveLayout.port_of(layout.mouth), CaveLayout.port_of(room), "entrance", rng, way_in))
	layout.pieces.append({"type": "walk", "size": preset})
	var rock: CaveRock = layout.build(cave_name(preset, seed_value), seed_value, ["Start"],
			{"seed": seed_value, "recipe": "walk_%s" % preset, "variant": 0, "attempt": 0, "style": "rough"})

	var walk := CaveWalk.new()
	walk.name = "Walk"
	walk.walk_seed = seed_value
	walk.position = room.base + Vector3.UP * 2.0
	for key: String in PRESETS[preset]:
		walk.set(key, PRESETS[preset][key])
	rock.add_child(walk)
	walk.owner = rock

	var far: Vector3 = walk.position
	for stamp: Stamp in walk.stamps(Transform3D(Basis.IDENTITY, walk.position)):
		if not stamp.fill and stamp.center.distance_to(walk.position) > far.distance_to(walk.position):
			far = stamp.center
	var meta: Dictionary = rock.get_meta(&"cave")
	meta["teleport"] = far
	rock.set_meta(&"cave", meta)
	return rock
