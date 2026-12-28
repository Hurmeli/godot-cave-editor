@tool
class_name CaveCrystal
extends Node3D
## A cluster of glowing crystals growing on a cave's rock: a light far
## off in the dark, to see how large a space is and where it goes on. Not to be gathered
## (those are green cubes, ResourceSpot).
##
## Place it anywhere in the air, under the CaveRock; its own down axis points to the rock it
## grows on: as it is for a floor, turned over for a roof, on its side for a wall. The bake
## moves it along that axis to the first rock within REACH and builds the crystals there,
## each cluster a cell of its own (CaveCellBaker) or a part of the whole bake (CaveBaker). In
## the game this node itself shows nothing; the editor draws the cluster where the node is.
##
## The light casts shadows, so that it does not come through the rock beside it.
##
## A crystal is solid from SOLID_FROM on, like a boulder: layers world and obstacle, so creatures
## go round it (physics layer 8, obstacle; the navmesh does not know of it). Smaller ones one walks through.

## How far down its axis rock is looked for, in metres.
const REACH: float = 60.0
## The light's reach in metres: this much, and this much more for each metre of size.
const LIGHT_REACH := Vector2(3.0, 9.0)
## Larger crystals than this give no more light: the largest would drown a hall in it.
const LIGHT_MOST: float = 4.0
## Lights and their shadows fade out this far from the camera; the crystals themselves glow on.
const LIGHT_FADE := Vector2(85.0, 15.0)
const SHADOW_FADE: float = 60.0
const COLOR := Color(0.45, 0.74, 1.0)
## Crystals this long are solid (metres): they are 9 cm across or more, and reach the hips.
const SOLID_FROM: float = 0.9
## The physics layer of what creatures steer round, besides `world`.
const OBSTACLE: int = 1 << 7
const MATERIAL: Material = preload("res://addons/cave_editor/materials/crystal.tres")
## The glow in the air round it, and how far that reaches: so many metres, and a share of its size.
const HALO: Material = preload("res://addons/cave_editor/materials/crystal_halo.tres")
const HALO_REACH := Vector2(0.5, 1.1)
## Its light is followed so many ways across, and as many down, a picture of all ways (shade()).
const HALO_WAYS: int = 48

## How the crystals of a cluster stand (sometimes one alone; of a bunch, chunky ones close to each other in size, their
## heads apart).
enum Form {
	ANY,  ## one of the others, by look_seed
	CLUSTER,  ## some leaning apart from one foot
	SINGLE,  ## one alone
	TWINS,  ## two nearly as long, leaning apart
	BED,  ## many side by side, each leaning outward
	SPRAY,  ## a fan of slender ones
	ROW,  ## along a crack, longest in the middle
}
## Which of them ANY picks: how often each of ten times. The giants are never a bed or a spray.
const PICKS: Array[Form] = [Form.CLUSTER, Form.CLUSTER, Form.CLUSTER, Form.SINGLE, Form.SINGLE, Form.TWINS, Form.BED, Form.SPRAY, Form.ROW, Form.ROW]
const PICKS_GIANT: Array[Form] = [Form.CLUSTER, Form.SINGLE, Form.TWINS, Form.CLUSTER]
const GIANT: float = 3.0
## No crystal of a cluster is shorter than this share of its longest.
const SHORTEST: float = 0.55
## Small ones are thicker for their length: so many times, up to the first length (metres), none from the second on.
const STOUT: float = 1.5
const STOUT_TO := Vector2(0.9, 2.6)
const STOUTEST: float = 0.31  # more of its length than this, and it is a ball
## Two may be one at their feet, so far up (a share of the shorter one's length); above that they stand
## clear of each other, by this share of their widths.
const MERGED: float = 0.4
const CLEAR: float = 0.92
## A place for one that stands clear of the others is looked for so often.
const TRIES: int = 24
## A picture of the crystals' surface (TestTextures.CRYSTAL) is so many times as wide as one is thick.
const PICTURE_WIDE: float = 7.0

## The longest crystal, in metres.
@export_range(0.5, 10.0, 0.1) var size: float = 1.0:
	set(value):
		size = value
		_preview()
@export var form: Form = Form.ANY:
	set(value):
		form = value
		_preview()
## Picks the form, if that is to be any, how many crystals there are, and how each leans.
@export var look_seed: int = 1:
	set(value):
		look_seed = value
		_preview()

## Off for one that stands in another's light: it glows, but lights nothing (each light with
## shadows is drawn again from its own place).
@export var lit: bool = true

var _shown: MeshInstance3D


func _ready() -> void:
	_preview()


func _preview() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	if _shown == null:
		_shown = MeshInstance3D.new()
		add_child(_shown, false, Node.INTERNAL_MODE_BACK)
	_shown.mesh = cluster(size, look_seed, form)


## Where a crystal at `place` (in the cave's space) lands on some triangles: [the point, the
## rock's normal there], or [] if there is none within REACH down its axis. Only where one comes to rock
## out of the air: one placed inside a bridge landed on its top from below, and stood on its head in it.
static func land(place: Transform3D, faces: PackedVector3Array) -> Array:
	var way: Vector3 = -place.basis.y.normalized()
	var nearest: float = REACH
	var found: Array = []
	for k: int in range(0, faces.size(), 3):
		var hit: Variant = Geometry3D.ray_intersects_triangle(place.origin, way, faces[k], faces[k + 1], faces[k + 2])
		if hit == null:
			continue
		var far: float = place.origin.distance_to(hit)
		if far < nearest:
			var inward: Vector3 = (faces[k + 1] - faces[k]).cross(faces[k + 2] - faces[k])  # fronts wind clockwise
			if inward.dot(way) > 0.0:
				nearest = far
				found = [hit, -inward.normalized()]
	return found


## How a cluster stands that grows out of the rock at `at`.
static func stood(at: Vector3, normal: Vector3) -> Transform3D:
	var side: Vector3 = normal.cross(Vector3.RIGHT if absf(normal.x) < 0.8 else Vector3.BACK).normalized()
	return Transform3D(Basis(side, normal, side.cross(normal)), at)


## The cluster on the rock, for the bake: its crystals and its light. `list`: those of them that the rock
## there leaves room for (CaveCrystalFit); all of them if none are given.
func grown(at: Vector3, normal: Vector3, list: Array[Dictionary] = []) -> Node3D:
	if list.is_empty():
		list = crystals(size, look_seed, form)
	var root := Node3D.new()
	root.name = "Crystal"
	root.transform = stood(at, normal)
	var view := MeshInstance3D.new()
	view.name = "Mesh"
	view.mesh = mesh_of(list)
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # its light stands in it
	view.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	root.add_child(view)
	root.add_child(_halo())
	var body: StaticBody3D = _solid(list)
	if body != null:
		root.add_child(body)
	if not lit:
		return root
	var light := OmniLight3D.new()
	light.name = "Light"
	light.position = Vector3.UP * (0.4 + size * 0.9)
	light.light_color = COLOR
	light.light_energy = 0.5 + 0.85 * minf(size, LIGHT_MOST)
	light.omni_range = LIGHT_REACH.x + LIGHT_REACH.y * minf(size, LIGHT_MOST)
	light.shadow_enabled = true
	light.light_bake_mode = Light3D.BAKE_DISABLED  # what the rock throws back of it is baked (CaveBounce)
	light.distance_fade_enabled = true
	light.distance_fade_begin = LIGHT_FADE.x
	light.distance_fade_length = LIGHT_FADE.y
	light.distance_fade_shadow = SHADOW_FADE
	root.add_child(light)
	return root


func _halo() -> MeshInstance3D:
	var halo := MeshInstance3D.new()
	halo.name = "Halo"
	halo.mesh = BoxMesh.new()
	(halo.mesh as BoxMesh).size = Vector3.ONE * 2.0
	(halo.mesh as BoxMesh).material = HALO
	halo.position = Vector3.UP * size * 0.4
	halo.scale = Vector3.ONE * (HALO_REACH.x + HALO_REACH.y * size)
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	halo.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	return halo


## Has its halo end where the crystals' light meets rock (triangles in the cave's space): it lit the air on
## the far side of a wall or a boulder too. For the bake.
static func shade(cluster_: Node3D, rocks: Array[TriangleMesh]) -> void:
	var halo: MeshInstance3D = cluster_.get_node(^"Halo")
	var from: Vector3 = cluster_.transform * halo.position
	var far: float = halo.scale.x
	var picture := Image.create_empty(HALO_WAYS, HALO_WAYS, false, Image.FORMAT_R8)
	for y: int in HALO_WAYS:
		for x: int in HALO_WAYS:
			var to: Vector3 = from + cluster_.basis * way_of(Vector2(x + 0.5, y + 0.5) / HALO_WAYS) * far
			var gets: float = 1.0
			for rock: TriangleMesh in rocks:
				var hit: Dictionary = rock.intersect_segment(from, to)
				if not hit.is_empty():
					gets = minf(gets, from.distance_to(hit["position"]) / far)
			picture.set_pixel(x, y, Color(gets, 0.0, 0.0))
	var look: ShaderMaterial = HALO.duplicate()
	look.set_shader_parameter("reach", ImageTexture.create_from_image(picture))
	halo.material_override = look


## The way a place on the picture of all ways (0 to 1) stands for (crystal_halo.gdshader has the inverse).
static func way_of(place: Vector2) -> Vector3:
	var on: Vector2 = place * 2.0 - Vector2.ONE
	var up: float = 1.0 - absf(on.x) - absf(on.y)
	if up < 0.0:
		on = Vector2((1.0 - absf(on.y)) * (1.0 if on.x >= 0.0 else -1.0), (1.0 - absf(on.x)) * (1.0 if on.y >= 0.0 else -1.0))
	return Vector3(on.x, up, on.y).normalized()


## The light in a cluster (grown), if it has one, for the bake of what the rock throws back of it.
static func lamps_of(cluster_: Node3D) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var light := cluster_.get_node_or_null(^"Light") as OmniLight3D
	if light != null:
		found.append(CaveBounceBaker.lamp(light, cluster_.transform * light.position))
		found[-1]["crystal"] = true
	return found


## What one runs into: a shape for every crystal that is large enough; null if none is.
static func _solid(list: Array[Dictionary]) -> StaticBody3D:
	var body: StaticBody3D = null
	for crystal: Dictionary in list:
		if crystal["long"] < SOLID_FROM:
			continue
		if body == null:
			body = StaticBody3D.new()
			body.name = "Solids"
			body.collision_layer = 1 | OBSTACLE  # world, obstacle
			body.collision_mask = 0
		var corners := PackedVector3Array([crystal["place"] * _point(crystal)])
		for k: int in 6:
			corners.append(crystal["place"] * _corner(crystal, k, false))
			corners.append(crystal["place"] * _corner(crystal, k, true))
		var shape := CollisionShape3D.new()
		var hull := ConvexPolygonShape3D.new()
		hull.points = corners  # before it is anybody's: Godot's own physics takes no empty one
		shape.shape = hull
		body.add_child(shape)
	return body


## What a cluster of `form_` is where it says ANY.
static func form_of(form_: Form, size_: float, seed_: int) -> Form:
	if form_ != Form.ANY:
		return form_
	var picks: Array[Form] = PICKS_GIANT if size_ >= GIANT else PICKS
	return picks[posmod(hash([seed_, "form"]), picks.size())]


## The crystals of a cluster, the longest first: how each stands (its foot at the origin, its
## point up), its length and thickness, how flat it is (its width one way, a share of the other), where its
## foot and its shoulder are along it, and how far off its middle its point is. None grows through
## another: one that finds no place among those before it is left out.
static func crystals(size_: float, seed_: int, form_: Form = Form.ANY) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed_, "crystal"])
	var form: Form = form_of(form_, size_, seed_)
	var count: int = 1
	match form:
		Form.TWINS: count = 2
		Form.BED: count = rng.randi_range(7, 11)
		Form.SPRAY: count = rng.randi_range(6, 9)
		Form.ROW: count = rng.randi_range(3, 5)
		Form.CLUSTER: count = rng.randi_range(3, 6)
	var turn: float = rng.randf() * TAU
	var found: Array[Dictionary] = []
	for n: int in count:
		for try: int in TRIES:
			var one: Dictionary = _grow(rng, form, size_, n, count, turn)
			if found.all(func(other: Dictionary) -> bool: return stand_clear(one, other)):
				found.append(one)
				break
	return found


## A place and a shape for the n-th of `count` crystals.
static func _grow(rng: RandomNumberGenerator, form: Form, size_: float, n: int, count: int, turn: float) -> Dictionary:
	var long: float = size_ * (1.0 if n == 0 else rng.randf_range(SHORTEST, 0.95))
	match form:
		Form.SINGLE:
			return _one(rng, long, rng.randf_range(0.17, 0.25), turn, rng.randf_range(0.0, 0.45), 0.0)
		Form.TWINS:
			if n > 0:
				long = maxf(long, size_ * rng.randf_range(0.7, 0.95))
			return _one(rng, long, rng.randf_range(0.16, 0.22), turn + PI * n + rng.randf_range(-0.3, 0.3), rng.randf_range(0.3, 0.6), size_ * 0.12)
		Form.BED:
			var out: float = sqrt(n / float(count)) * 0.68
			return _one(rng, long, rng.randf_range(0.15, 0.21), turn + n * 2.4 + rng.randf_range(-0.4, 0.4), out * rng.randf_range(0.7, 1.1), size_ * out)
		Form.SPRAY:
			return _one(rng, long, rng.randf_range(0.1, 0.13), turn + n * 2.4 + rng.randf_range(-0.6, 0.6),
					rng.randf_range(0.0, 0.2) if n == 0 else rng.randf_range(0.35, 1.05), size_ * (0.02 if n == 0 else rng.randf_range(0.06, 0.16)))
		Form.ROW:
			# 0, then one to each side and further out by turns, each leaning away from the middle.
			var side: float = 1.0 if n % 2 == 0 else -1.0
			var out: float = ceilf(n / 2.0) * rng.randf_range(0.3, 0.42)
			long = size_ if n == 0 else size_ * clampf(rng.randf_range(0.8, 1.05) - out * 0.3, SHORTEST, 0.95)
			var one: Dictionary = _one(rng, long, rng.randf_range(0.14, 0.2), turn + (0.0 if side > 0.0 else PI) + rng.randf_range(-0.5, 0.5),
					rng.randf_range(-0.12, 0.12) if n == 0 else 0.15 + out * rng.randf_range(0.4, 0.7), size_ * out)
			var crack := Vector3(cos(turn), 0.0, -sin(turn)) * size_ * rng.randf_range(-0.08, 0.08)
			one["place"] = (one["place"] as Transform3D).translated(crack)
			return one
	return _one(rng, long, rng.randf_range(0.18, 0.25), turn + TAU * (n + rng.randf_range(-0.3, 0.3)) / maxf(count - 1, 1),
			rng.randf_range(0.0, 0.2) if n == 0 else rng.randf_range(0.5, 1.0), 0.0 if n == 0 else size_ * rng.randf_range(0.1, 0.22))


## Whether two crystals only meet at their feet, if at all, and point away from each other.
static func stand_clear(one: Dictionary, other: Dictionary) -> bool:
	var merged: float = minf(one["long"], other["long"]) * MERGED
	var a: Transform3D = one["place"]
	var b: Transform3D = other["place"]
	# The point is thin: it is where the crystal's shoulder is that they would touch.
	var ends: Array[Vector3] = [a * (Vector3.UP * merged), a * (Vector3.UP * float(one["shoulder"])), b * (Vector3.UP * merged), b * (Vector3.UP * float(other["shoulder"]))]
	var nearest: PackedVector3Array = Geometry3D.get_closest_points_between_segments(ends[0], ends[1], ends[2], ends[3])
	if nearest[0].distance_to(nearest[1]) < (float(one["thick"]) + float(other["thick"])) * CLEAR:
		return false
	return (a * _point(one)).distance_to(b * _point(other)) > a.origin.distance_to(b.origin)


## A crystal `thick` times as thick (from its middle to an edge) as it is long, a small one more, `out` from the middle toward
## `turn` and leaning that way.
static func _one(rng: RandomNumberGenerator, long: float, thick: float, turn: float, lean: float, out: float) -> Dictionary:
	var place := Transform3D(Basis(Vector3.UP, turn) * Basis(Vector3.RIGHT, lean) * Basis(Vector3.UP, rng.randf() * TAU),
			Vector3(sin(turn), 0.0, cos(turn)) * out)
	var width: float = long * minf(thick * lerpf(STOUT, 1.0, smoothstep(STOUT_TO.x, STOUT_TO.y, long)), STOUTEST)
	# So deep that no edge of its cut-off foot shows, aslant as it stands, and deeper further out: rock is not even.
	var foot: float = -(long * 0.12 + width * 0.8 * sin(absf(lean))) / maxf(cos(lean), 0.3) - out * 0.2
	return {"place": place, "long": long, "thick": width, "flat": rng.randf_range(0.7, 1.0), "foot": foot,
			"shoulder": long - long * thick * rng.randf_range(1.1, 2.1), "off": Vector3(rng.randf_range(-0.35, 0.35), 0.0, rng.randf_range(-0.35, 0.35)) * width}


## Its corners, six round its foot and six round its shoulder, and its point, as it stands by itself.
static func _corner(crystal: Dictionary, k: int, upper: bool) -> Vector3:
	var out := Vector3(sin(TAU * k / 6.0) * float(crystal["flat"]), 0.0, cos(TAU * k / 6.0)) * float(crystal["thick"])
	return out + Vector3.UP * float(crystal["shoulder"]) if upper else out * 0.8 + Vector3.UP * float(crystal["foot"])


static func _point(crystal: Dictionary) -> Vector3:
	return Vector3.UP * float(crystal["long"]) + (crystal["off"] as Vector3)


## All of them, six-sided and pointed, the longest `size` long. Laid out for a picture of their surface:
## round each and along it, as wide as PICTURE_WIDE says, so that a large one has large marks.
static func cluster(size_: float, seed_: int, form_: Form = Form.ANY) -> ArrayMesh:
	return mesh_of(crystals(size_, seed_, form_))


static func mesh_of(list: Array[Dictionary]) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var places := PackedVector2Array()
	var tangents := PackedFloat32Array()
	var number: int = 0
	for crystal: Dictionary in list:
		var place: Transform3D = crystal["place"]
		var wide: float = float(crystal["thick"]) * PICTURE_WIDE
		number += 1
		var start := Vector2(fposmod(number * 0.618, 1.0), fposmod(number * 0.381, 1.0))
		for k: int in 6:
			var a: Vector3 = _corner(crystal, k, false)
			var b: Vector3 = _corner(crystal, k + 1, false)
			var c: Vector3 = _corner(crystal, k + 1, true)
			var d: Vector3 = _corner(crystal, k, true)
			var across: Vector3 = (c - d).normalized()
			for corners: Array in [[a, b, c], [a, c, d], [d, c, _point(crystal)]]:
				var normal: Vector3 = (corners[1] - corners[0]).cross(corners[2] - corners[0]).normalized()
				var side: Vector3 = place.basis * across
				for corner: Vector3 in [corners[0], corners[2], corners[1]]:  # Godot's front is clockwise
					vertices.append(place * corner)
					normals.append(place.basis * normal)
					# Each face from a place of its own on the picture; down it is down the crystal.
					places.append(start + Vector2(k * 0.27 + (corner - d).dot(across) / wide, -corner.y / wide))
					tangents.append_array([side.x, side.y, side.z, -1.0])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_TEX_UV] = places
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, MATERIAL)
	return mesh
