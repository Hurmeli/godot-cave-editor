class_name LavaSlab
extends AnimatableBody3D
## A slab of cooled crust afloat on lava: carries whoever steps on it,
## sinks slowly under them, the smaller it is the faster, and comes up again when they are off. It does
## not burn anyone: the lava does, once it is over their feet (CaveLava).
##
## A child of its CaveLava on every machine. The server sinks it by who stands on it; a client puts it under
## the feet of who does, as the server sends those, so nothing is sent for it.
##
## Creatures' navmesh does not have it: they do not follow one over slabs.

## Its top is so high over the lava with nobody on it (metres), and it is so thick.
const RIDES: float = 0.4
const THICK: float = 0.9
## Each one on it pushes so much of it under (m3/s): 5 s to the end on one 3 m long and 2.5 wide.
const SINKS: float = 0.6
## It comes up so fast (m/s).
const RISES: float = 0.08
## How quickly a client's goes where the server's must be, as what moves over the network does.
const SMOOTHING: float = 20.0
## And goes under no further than this: the lava is over the feet of who still stands on it.
const UNDER: float = RIDES + 0.2
## Feet are on it if they are so near its top (metres), and no further past its edge than the second.
const ON: float = 0.25
const PAST: float = 0.3
## What is drawn tips toward who stands on it, and always a little (degrees).
const TIPS: float = 3.0
const ROCKS: float = 0.5
const LOOK: Shader = preload("res://addons/cave_editor/water/lava_slab.gdshader")
## Stepped on, stone knocks: a footstep's landing, much slower.
const KNOCKS: int = 5
const DEEPER: float = 0.5

## Its edge seen from above, round its own middle.
var outline: PackedVector2Array
## How far under its place at rest it is now.
var sunk: float = 0.0
var area: float = 0.0
var _rest: float = 0.0
var _view: MeshInstance3D
var _knock: AudioStreamPlayer3D
var _ridden: bool = false


## One in a lava's space, whose edge is this, on the surface at this height.
static func afloat(edge: PackedVector2Array, level: float) -> LavaSlab:
	var made := LavaSlab.new()
	var middle := Vector2.ZERO
	for corner: Vector2 in edge:
		middle += corner / edge.size()
	for corner: Vector2 in edge:
		made.outline.append(corner - middle)
	made.area = area_of(edge)
	made._rest = level + RIDES
	made.position = Vector3(middle.x, made._rest, middle.y)
	return made


## The edge of a broken piece so long (x) and wide (y): seven to nine corners, no two pieces alike.
static func broken(size: Vector2, seed_: int) -> PackedVector2Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed_, "slab"])
	var corners := PackedVector2Array()
	var count: int = rng.randi_range(7, 9)
	for k: int in count:
		corners.append(Vector2.from_angle(TAU * (k + rng.randf_range(-0.32, 0.32)) / count) * size * 0.5 * rng.randf_range(0.82, 1.12))
	var hull: PackedVector2Array = Geometry2D.convex_hull(corners)
	hull.remove_at(hull.size() - 1)  # the first again
	return hull


static func area_of(edge: PackedVector2Array) -> float:
	var twice: float = 0.0
	for k: int in edge.size():
		twice += edge[k].cross(edge[(k + 1) % edge.size()])
	return absf(twice) * 0.5


func _init() -> void:
	sync_to_physics = false
	collision_layer = 1  # world
	collision_mask = 0


func _ready() -> void:
	add_to_group(&"lava_slabs")
	var corners := PackedVector3Array()
	for corner: Vector2 in outline:
		corners.append(Vector3(corner.x, 0.0, corner.y))
		corners.append(Vector3(corner.x, -THICK, corner.y) * Vector3(0.85, 1.0, 0.85))
	var shape := CollisionShape3D.new()
	var hull := ConvexPolygonShape3D.new()
	hull.points = corners  # before it is anybody's: Godot's own physics takes no empty one
	shape.shape = hull
	add_child(shape)
	if DisplayServer.get_name() == "headless":
		set_process(false)
		return
	var look := ShaderMaterial.new()
	look.shader = LOOK
	look.set_shader_parameter("level", global_position.y - RIDES)
	look.set_shader_parameter("pattern", Vector2(global_position.x, global_position.z) * 3.7)
	_view = MeshInstance3D.new()
	_view.name = "Look"
	_view.mesh = shape_of(outline)
	_view.material_override = look
	_view.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(_view)


## Whether these feet are on it: within its edge, and at its top or no further under that than `under`.
func bears(feet: Vector3, under: float = ON) -> bool:
	var at: Vector3 = to_local(feet)
	if at.y > ON or at.y < -under:
		return false
	var here := Vector2(at.x, at.z)
	if Geometry2D.is_point_in_polygon(here, outline):
		return true
	for k: int in outline.size():
		if Geometry2D.get_closest_point_to_segment(here, outline[k], outline[(k + 1) % outline.size()]).distance_to(here) < PAST:
			return true
	return false


## The slab somebody stands on, null if on none.
static func under(tree: SceneTree, feet: Vector3) -> LavaSlab:
	for slab: LavaSlab in tree.get_nodes_in_group(&"lava_slabs"):
		if slab.bears(feet):
			return slab
	return null


## Those alive on it.
func riders(under_: float = ON) -> Array[Node3D]:
	var found: Array[Node3D] = []
	for group: StringName in CaveLava.BODIES:
		for body: Node in get_tree().get_nodes_in_group(group):
			var health: Variant = body.get(&"health")
			if body is Node3D and not found.has(body) and (health == null or health > 0.0) and bears((body as Node3D).global_position, under_):
				found.append(body)
	return found


func _physics_process(delta: float) -> void:
	var was: float = sunk
	if multiplayer.is_server():
		var on: int = riders().size()
		sunk = clampf(sunk + (SINKS * on / maxf(area, 1.0) if on > 0 else -RISES) * delta, 0.0, UNDER)
	else:
		# As far down as it can be: one who joins late finds somebody standing on it.
		var feet: float = INF
		for body: Node3D in riders(UNDER):
			feet = minf(feet, to_local(body.global_position).y + position.y)
		sunk = clampf(lerpf(sunk, _rest - feet, 1.0 - exp(-SMOOTHING * delta)) if feet < INF else sunk - RISES * delta, 0.0, UNDER)
	if sunk == was:
		return
	if multiplayer.is_server():
		_take_along(was - sunk)
	position.y = _rest - sunk


## What was put down on it goes with it.
func _take_along(up: float) -> void:
	for drops: Node in get_tree().get_nodes_in_group(CaveLava.THROWN):
		for thing: Node in drops.get_children():
			if thing is Node3D and bears((thing as Node3D).global_position, UNDER):
				(thing as Node3D).global_position.y += up


func _process(delta: float) -> void:
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null or camera.global_position.distance_to(global_position) > 80.0:
		return
	var toward := Vector2.ZERO
	var on: Array[Node3D] = riders()
	for body: Node3D in on:
		var at: Vector3 = to_local(body.global_position)
		toward += Vector2(at.x, at.z)
	if not on.is_empty() and not _ridden:
		_sound()
	_ridden = not on.is_empty()
	var now: float = Time.get_ticks_msec() * 0.001
	var tip: Vector2 = (toward / sqrt(maxf(area, 1.0)) * 2.0).limit_length() * deg_to_rad(TIPS)
	tip += Vector2(sin(now * 0.7 + position.x), sin(now * 0.55 + position.z)) * deg_to_rad(ROCKS)
	_view.basis = _view.basis.slerp(Basis.from_euler(Vector3(tip.y, 0.0, -tip.x)), 1.0 - exp(-3.0 * delta)).orthonormalized()


func _sound() -> void:
	if _knock == null:
		_knock = AudioStreamPlayer3D.new()
		_knock.unit_size = 6.0
		_knock.max_distance = 40.0
		_knock.volume_db = -4.0
		add_child(_knock)
	_knock.stream = load("res://addons/cave_editor/sounds/knock_%d.wav" % (randi() % KNOCKS + 1))
	_knock.pitch_scale = DEEPER * randf_range(0.9, 1.1)
	_knock.play()


## What it looks like: uneven above, its edge worn, its sides going in under the lava.
static func shape_of(edge: PackedVector2Array) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(edge)
	var rings: Array[PackedVector3Array] = [[], [], [], []]
	var count: int = edge.size() * 2  # a corner more in each side, off its line
	for k: int in count:
		var out: Vector2 = edge[k >> 1] if k % 2 == 0 else edge[k >> 1].lerp(edge[((k >> 1) + 1) % edge.size()], rng.randf_range(0.35, 0.65)) * rng.randf_range(0.96, 1.03)
		rings[0].append(Vector3(out.x * 0.62, rng.randf_range(-0.02, 0.03), out.y * 0.62))
		rings[1].append(Vector3(out.x * 0.95, rng.randf_range(-0.07, 0.0), out.y * 0.95))
		rings[2].append(Vector3(out.x, rng.randf_range(-0.2, -0.12), out.y))
		rings[3].append(Vector3(out.x * 0.85, -THICK, out.y * 0.85))
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k: int in count:
		var next: int = (k + 1) % count
		_face(tool, [Vector3(0.0, 0.02, 0.0), rings[0][k], rings[0][next]], Vector3.UP)
		for ring: int in 3:
			var side: Vector3 = Vector3.UP if ring == 0 else Vector3(rings[2][k].x, 0.0, rings[2][k].z)
			_face(tool, [rings[ring][k], rings[ring + 1][k], rings[ring + 1][next]], side)
			_face(tool, [rings[ring][k], rings[ring + 1][next], rings[ring][next]], side)
	return tool.commit()


## A flat triangle that faces this way, whichever way round its corners are.
static func _face(tool: SurfaceTool, corners: Array[Vector3], out: Vector3) -> void:
	var normal: Vector3 = (corners[1] - corners[0]).cross(corners[2] - corners[0]).normalized()
	if normal.dot(out) < 0.0:
		normal = -normal
	else:
		corners = [corners[0], corners[2], corners[1]]  # Godot's front is clockwise
	for corner: Vector3 in corners:
		tool.set_normal(normal)
		tool.add_vertex(corner)
