class_name CaveLava
extends CaveLiquid
## Liquid lava in a cave, poured by its bake (CaveWater with `lava` on). It kills
## whatever gets into it, players and goblins in two seconds, all else at once, and it goes down in it
## slowly: the server asks each body in it, at every tick, to burn (`burn(delta)`), and that is where
## something that protects one from it would be asked for. It lights the cave round it. Not water: nobody
## wades, swims or hides in it.
##
## In the group "lava".

const GROUP: StringName = &"lava"
const LOOK: Shader = preload("res://addons/cave_editor/water/lava.gdshader")
const INSIDE: Shader = preload("res://addons/cave_editor/water/in_lava.gdshader")
const EMBER: Shader = preload("res://addons/cave_editor/water/ember.gdshader")
const HOT_AIR: Shader = preload("res://addons/cave_editor/water/hot_air.gdshader")
## Feet this far under its surface are in it (metres).
const TOUCHES: float = 0.12
## What falls in is under after so long, however large (seconds); and lava stops what moves in it at this
## rate (a second).
const UNDER: float = 4.0
const THICK: float = 25.0
## It runs and falls at this share of the speed water would, on the same bed.
const FLOWS: float = 0.5
## No navmesh lower than this over it (metres), nor closer to its shore than a body is wide.
const CLEAR: float = 0.1
## Creatures that steer by themselves keep this far from it (metres), if it is no further under them than
## the second (shun).
const SHUNS: float = 1.4
const SHUNS_UNDER: float = 2.5
## Where the bodies are that it burns, and what is thrown (the children of ResourceDrops).
const BODIES: Array[StringName] = [&"players", &"creatures", &"wolves"]
const THROWN: StringName = &"resource_drops"
## Lights stand over it so far apart (metres), so high (metres), each as strong as the lava nearest
## to it is large (m2): the least, and where it gets no stronger.
const LIGHTS_APART: float = 7.0
const LIGHT_HIGH: float = 1.4
const LIT_BY := Vector2(4.0, 45.0)
const ENERGY := Vector2(1.1, 3.6)
const REACH := Vector2(9.0, 21.0)
const COLOR := Color(1.0, 0.42, 0.12)
## How far from its edge the lava is told how far that is, for the crust along its shore (metres).
const SHORE: float = 2.0
## The rock of so many pools of it at most is scorched along their shores (cave_rock.gdshader).
const SCORCHES: int = 4
## And its shore as the rock is told it, so far off (metres): with the test textures it is cooled lava there.
const COOLED: float = 4.5
## They and their shadows fade out this far from the camera; the lava glows on.
const LIGHT_FADE := Vector2(95.0, 20.0)
const SHADOW_FADE: float = 65.0
## They swell and sink by this share, slowly.
const FLICKERS: float = 0.12
## The hot air over it, as a fog that the lights shine in: how high (metres), how thick.
const AIR_HIGH: float = 5.0
const AIR_THICK: float = 0.035
## What is seen through that air trembles: up to so high over it (metres), and no further from the camera
## than the second.
const TREMBLES := Vector2(3.5, 60.0)
## Sparks in the air by each light, and what is thrown up when something falls in.
const SPARKS: int = 14
const BLOBS: int = 70
const FLARES: int = 3

## Where it lights the cave from, in this node's space, and how much of the lava each stands for (m2).
## Worked out by the bake (lights_over).
@export var lights: PackedVector3Array = []
@export var areas: PackedFloat32Array = []
## The edges of the slabs of crust afloat on it (x and z, in this node's space): LavaSlab.
@export var slabs: Array[PackedVector2Array] = []
## The rock by it (CaveWater says what for): black and cooled, as it is elsewhere, or of a material so far off,
## ending in a straight line or unevenly.
enum Shore { SCORCHED, AS_IT_IS, MATERIAL }
@export var shore: Shore = Shore.SCORCHED
@export var shore_material: BaseMaterial3D
@export var shore_width: float = 0.5
@export var shore_straight: bool = false

var _look: ShaderMaterial
var _lamps: Array[OmniLight3D] = []
var _strong := PackedFloat32Array()
var _inside: MeshInstance3D
var _flares: Array[GPUParticles3D] = []
var _next: int = 0
## How bright the flare of something burning is still, and at which light.
var _flash: float = 0.0
var _flash_by: int = 0


## How far under lava a point is (metres), 0 where there is none over it.
static func over(tree: SceneTree, at: Vector3) -> float:
	var lava: CaveLava = here(tree, at)
	return lava.deep_at(at) if lava != null else 0.0


## The lava a point is in, null if in none.
static func here(tree: SceneTree, at: Vector3) -> CaveLava:
	for lava: CaveLava in tree.get_nodes_in_group(GROUP):
		if lava.deep_at(at) > 0.0:
			return lava
	return null


## The speed of something in lava after this tick, that would go at `wanted` in it.
static func slowed(velocity: Vector3, wanted: Vector3, delta: float) -> Vector3:
	return velocity.lerp(wanted, 1.0 - exp(-THICK * delta))


## The flat way of a creature that steers by itself and not along a route (a goblin circling somebody),
## from its feet at `at`: turned along the shore if that is nearer than SHUNS, and a little off it.
static func shun(tree: SceneTree, at: Vector3, way: Vector3) -> Vector3:
	for lava: CaveLava in tree.get_nodes_in_group(GROUP):
		if not lava._land.box().grow(SHUNS).has_point(Vector2(at.x, at.z)) or absf(lava.level_at(at.x, at.z) - at.y) > SHUNS_UNDER:
			continue
		var off := Vector3.ZERO
		for turn: int in 12:
			var side := Vector3.BACK.rotated(Vector3.UP, TAU * turn / 12.0)
			for far: float in [SHUNS * 0.5, SHUNS]:
				if lava.bed_at(at.x + side.x * far, at.z + side.z * far) > 0.0:
					off -= side
		if off.length() < 0.5:
			continue
		off = off.normalized()
		way += off * maxf(0.35 - way.dot(off), 0.0)
	return way


## Something has fallen in at `at`, small (0) or as large as a man (1): lava is thrown up and it flares,
## on this machine only.
static func flare(tree: SceneTree, at: Vector3, large: float) -> void:
	for lava: CaveLava in tree.get_nodes_in_group(GROUP):
		if lava._look != null and lava._land.box().has_point(Vector2(at.x, at.z)) and absf(lava.level_at(at.x, at.z) - at.y) < 4.0:
			lava._flare(Vector3(at.x, lava.level_at(at.x, at.z), at.z), clampf(large, 0.0, 1.0))
			return


## Where to light the cave from over a pool, so that no lava is further than LIGHTS_APART from a light,
## each as far from the shore as may be: [places (their heights over the pool's level), the lava
## nearest to each (m2)].
static func lights_over(of: WaterPool) -> Array:
	var step: int = maxi(roundi(1.0 / of.cell), 1)
	var spots := PackedVector3Array()
	var clear := PackedFloat32Array()  # of each: how much lava is round it
	for j: int in range(floori(step * 0.5), of.along, step):
		for i: int in range(floori(step * 0.5), of.across, step):
			if not of.open_to_air(j * of.across + i):
				continue
			var c: Vector2 = of.middle(i, j)
			var round_it: float = 0.0
			for turn: int in 8:
				var way := Vector2.from_angle(TAU * turn / 8.0)
				for far: float in [1.0, 2.0, 3.0, 4.0]:
					if of.depth_at(c.x + way.x * far, c.y + way.y * far) <= 0.0:
						break
					round_it += 1.0
			spots.append(Vector3(c.x, of.rise_at(c.x, c.y) + LIGHT_HIGH, c.y))
			clear.append(round_it)
	var places := PackedVector3Array()
	var far_off := PackedFloat32Array()  # of each spot: how far the nearest light is
	far_off.resize(spots.size())
	far_off.fill(INF)
	var nearest := PackedInt32Array()
	nearest.resize(spots.size())
	while true:
		var best: int = -1
		for k: int in spots.size():
			if far_off[k] > LIGHTS_APART and (best < 0 or clear[k] > clear[best]):
				best = k
		if best < 0:
			break
		for k: int in spots.size():
			var far: float = spots[k].distance_to(spots[best])
			if far < far_off[k]:
				far_off[k] = far
				nearest[k] = places.size()
		places.append(spots[best])
	var sizes := PackedFloat32Array()
	sizes.resize(places.size())
	for k: int in nearest:
		sizes[k] += pow(step * of.cell, 2.0)
	return [places, sizes]


func _ready() -> void:
	super()
	add_to_group(GROUP)
	for k: int in lights.size():
		_light(lamp(lights[k], areas[k]), areas[k])  # a server without a picture has them too: creatures see by them
	for k: int in slabs.size():
		var middle: Vector2 = slabs[k][0].lerp(slabs[k][floori(slabs[k].size() * 0.5)], 0.5)
		var slab: LavaSlab = LavaSlab.afloat(slabs[k], pool.rise_at(middle.x, middle.y))
		slab.name = "Slab%d" % k
		add_child(slab)
	if DisplayServer.get_name() == "headless":
		set_process(false)
		return
	_look = ShaderMaterial.new()
	_look.shader = LOOK
	_look.set_shader_parameter("cools", not pool.opens.is_empty() and not pool.flowing())
	if not _land.courses.is_empty():
		_look.set_shader_parameter("course", ImageTexture.create_from_image(_land.course()))
		_look.set_shader_parameter("pace", _land.pace * FLOWS)
	_look.set_shader_parameter("shore", ImageTexture.create_from_image(_land.shore(SHORE)))
	_draw_surface(_look)
	_draw_hot_air()
	_scorch.call_deferred()  # once all of them are here


## Tells the rock of the cave where the shores of all the lava in it are, and what it is there: black, if
## nothing else. The first of them does it for all.
func _scorch() -> void:
	var rock := get_parent().get_node_or_null(^"Rock/Mesh") as MeshInstance3D
	var looks: Array[ShaderMaterial] = CaveDressing.looks_of(rock)
	var all: Array[Node] = get_parent().get_children().filter(func(node: Node) -> bool: return node is CaveLava)
	if looks.is_empty() or all[0] != self:
		return
	var shores: Array[Texture2D] = []
	var boxes := PackedVector4Array()
	for lava: CaveLava in all.slice(0, SCORCHES):
		var over: Rect2 = lava._land.box()
		shores.append(ImageTexture.create_from_image(lava._land.bank(COOLED, lava.global_position.y)))
		boxes.append(Vector4(over.position.x, over.position.y, over.size.x, over.size.y))
	var plain := ImageTexture.create_from_image(Image.create_from_data(1, 1, false, Image.FORMAT_RGB8, [255, 255, 255]))  # a list of pictures has no picture of its own for none
	var widths := PackedVector4Array()  # which Shore, how wide, 1 if straight
	var lists: Dictionary[String, Array] = {"picture": [], "normal": [], "tint": [], "bumps": [], "rough": [], "metal": [], "repeat": []}
	for lava: CaveLava in all.slice(0, SCORCHES):
		var of: BaseMaterial3D = lava.shore_material if lava.shore == Shore.MATERIAL else null
		widths.append(Vector4(lava.shore if of != null or lava.shore != Shore.MATERIAL else Shore.AS_IT_IS, lava.shore_width, float(lava.shore_straight), 0.0))
		var told: Dictionary[String, Variant] = CaveDressing.told(of)
		var tint: Color = (told["tint"] as Color).srgb_to_linear()
		told["tint"] = Vector3(tint.r, tint.g, tint.b)
		for what: String in lists:
			lists[what].append(plain if told[what] == null else told[what])
	for look: ShaderMaterial in looks:
		look.set_shader_parameter("lavas", shores.size())
		look.set_shader_parameter("lava_banks", shores)
		look.set_shader_parameter("lava_boxes", boxes)
		look.set_shader_parameter("lava_shores", widths)
		for what: String in lists:
			look.set_shader_parameter("shore_" + what, lists[what])


func wades() -> float:
	return -CLEAR


func flow_at(at: Vector3) -> Vector3:
	return super(at) * FLOWS


## Server: whatever got into it burns.
func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	for group: StringName in BODIES:
		for body: Node in get_tree().get_nodes_in_group(group):
			_touch(body, delta)
	for thrown: Node in get_tree().get_nodes_in_group(THROWN):
		for body: Node in thrown.get_children():
			_touch(body, delta)


func _touch(body: Node, delta: float) -> void:
	if body is Node3D and body.has_method(&"burn") and not body.is_queued_for_deletion() and deep_at((body as Node3D).global_position) > TOUCHES:
		body.call(&"burn", delta)


func _process(delta: float) -> void:
	_flash = move_toward(_flash, 0.0, delta * 1.6)
	var now: float = Time.get_ticks_msec() * 0.001
	for k: int in _lamps.size():
		var swells: float = sin(now * 0.9 + k * 2.1) * 0.5 + sin(now * 2.3 + k * 4.7) * 0.3 + sin(now * 5.1 + k) * 0.2
		_lamps[k].light_energy = _strong[k] * (1.0 + FLICKERS * swells + (_flash if k == _flash_by else 0.0))
	var camera: Camera3D = get_viewport().get_camera_3d()
	var within: bool = camera != null and deep_at(camera.global_position) > 0.0
	if within and _inside == null:
		_inside = _curtain()
	if _inside != null:
		_inside.visible = within


## 0 to 1 by how much lava (m2) there is round one of its lights.
static func share_of(area: float) -> float:
	return sqrt(clampf(inverse_lerp(LIT_BY.x, LIT_BY.y, area), 0.0, 1.0))


## The lights over some of these pools, for the bake of what the rock throws back of them.
static func lamps_of(pools: Array[CaveLiquid]) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for lava: CaveLiquid in pools:
		if lava is CaveLava:
			for k: int in (lava as CaveLava).lights.size():
				var shines: OmniLight3D = lamp(lava.lights[k], lava.areas[k])
				found.append(CaveBounceBaker.lamp(shines, lava.transform * shines.position))
				shines.free()
	return found


## Whether a place lies under the lava of one of these pools, not in the tree yet.
static func hides(pools: Array[CaveLiquid], at: Vector3) -> bool:
	for lava: CaveLiquid in pools:
		if lava is CaveLava:
			var own: Vector3 = lava.transform.affine_inverse() * at
			if lava.pool.depth_at(own.x, own.z) > 0.0 and own.y < lava.pool.rise_at(own.x, own.z):
				return true
	return false


## A light over so much of it.
static func lamp(at: Vector3, area: float) -> OmniLight3D:
	var made := OmniLight3D.new()
	made.position = at
	made.light_color = COLOR
	made.light_energy = lerpf(ENERGY.x, ENERGY.y, share_of(area))
	made.omni_range = lerpf(REACH.x, REACH.y, share_of(area))
	made.light_specular = 0.2
	made.shadow_enabled = true
	made.light_bake_mode = Light3D.BAKE_DISABLED  # what the rock throws back of it is baked (CaveBounce)
	made.distance_fade_enabled = true
	made.distance_fade_begin = LIGHT_FADE.x
	made.distance_fade_length = LIGHT_FADE.y
	made.distance_fade_shadow = SHADOW_FADE
	return made


func _light(shines: OmniLight3D, area: float) -> void:
	add_child(shines)
	_lamps.append(shines)
	_strong.append(shines.light_energy)
	if DisplayServer.get_name() == "headless":
		return
	var at: Vector3 = shines.position
	var wide: float = sqrt(area / PI)
	var air := FogVolume.new()
	air.shape = RenderingServer.FOG_VOLUME_SHAPE_ELLIPSOID
	air.size = Vector3(2.0 * wide + 5.0, AIR_HIGH * 2.0, 2.0 * wide + 5.0)
	air.position = at + Vector3.DOWN * LIGHT_HIGH
	var thick := FogMaterial.new()
	thick.density = AIR_THICK
	thick.albedo = Color(1.0, 0.75, 0.55)
	thick.edge_fade = 0.8
	air.material = thick
	add_child(air)
	add_child(_make_sparks(at + Vector3.DOWN * LIGHT_HIGH, clampf(wide * 0.8, 0.6, 3.0), share_of(area)))


## The air over it, a box round it all: the shader finds the lava in it by the surface's own pictures.
func _draw_hot_air() -> void:
	var look := ShaderMaterial.new()
	look.shader = HOT_AIR
	look.render_priority = -127  # before anything else see-through: it takes the picture as it is without
	for what: StringName in [&"pool", &"pool_corner", &"pool_size", &"flowing", &"current", &"cools"]:
		look.set_shader_parameter(what, _look.get_shader_parameter(what))
	var lowest: float = 0.0
	for rise: float in _land.rises:
		lowest = minf(lowest, rise)
	var heights := Vector2(global_position.y + lowest - 0.2, global_position.y + _land.highest() + TREMBLES.x)
	look.set_shader_parameter("heights", heights)
	look.set_shader_parameter("level", global_position.y)
	look.set_shader_parameter("reach", TREMBLES.y)
	var over: Rect2 = _land.box()
	var box := BoxMesh.new()
	box.size = Vector3(over.size.x, heights.y - heights.x, over.size.y)
	var drawn := MeshInstance3D.new()
	drawn.name = "HotAir"
	drawn.mesh = box
	drawn.material_override = look
	drawn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	drawn.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	drawn.visibility_range_end = TREMBLES.y + box.size.length() * 0.5
	add_child(drawn)
	drawn.global_transform = Transform3D(Basis.IDENTITY, Vector3(over.get_center().x, (heights.x + heights.y) * 0.5, over.get_center().y))


## All an eye in it sees.
func _curtain() -> MeshInstance3D:
	var look := ShaderMaterial.new()
	look.shader = INSIDE
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	quad.material = look
	var drawn := MeshInstance3D.new()
	drawn.name = "Inside"
	drawn.mesh = quad
	drawn.custom_aabb = AABB(Vector3.ONE * -1e5, Vector3.ONE * 2e5)
	drawn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	drawn.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(drawn)
	return drawn


func _flare(at: Vector3, large: float) -> void:
	if _flares.is_empty():
		for k: int in FLARES:
			var blobs: GPUParticles3D = particles(BLOBS, 1.3, 0.11)
			blobs.one_shot = true
			blobs.explosiveness = 0.95
			blobs.emitting = false
			var flight: ParticleProcessMaterial = blobs.process_material
			flight.gravity = Vector3.DOWN * 9.8
			flight.spread = 32.0
			add_child(blobs)
			_flares.append(blobs)
	var thrown: GPUParticles3D = _flares[_next]
	_next = (_next + 1) % FLARES
	thrown.global_position = at
	thrown.amount_ratio = lerpf(0.15, 1.0, large)
	var way: ParticleProcessMaterial = thrown.process_material
	way.initial_velocity_min = lerpf(0.8, 1.6, large)
	way.initial_velocity_max = lerpf(2.4, 6.5, large)
	way.emission_ring_radius = lerpf(0.1, 0.5, large)
	thrown.restart()
	var nearest: float = INF
	for k: int in _lamps.size():
		if _lamps[k].global_position.distance_to(at) < nearest:
			nearest = _lamps[k].global_position.distance_to(at)
			_flash_by = k
	_flash = maxf(_flash, lerpf(0.15, 0.9, large))


func _make_sparks(at: Vector3, wide: float, share: float) -> GPUParticles3D:
	var sparks: GPUParticles3D = particles(maxi(roundi(SPARKS * lerpf(0.4, 1.0, share)), 1), 3.4, 0.028)
	sparks.position = at
	sparks.preprocess = 3.4
	var flight: ParticleProcessMaterial = sparks.process_material
	flight.emission_ring_radius = wide
	flight.spread = 25.0
	flight.initial_velocity_min = 0.4
	flight.initial_velocity_max = 1.5
	flight.gravity = Vector3.UP * 0.12
	flight.turbulence_enabled = true
	flight.turbulence_noise_strength = 0.6
	flight.turbulence_noise_scale = 2.0
	return sparks


## Glowing specks so large (metres) that rise from a ring and cool as they go.
static func particles(count: int, lasts: float, large: float) -> GPUParticles3D:
	var made := GPUParticles3D.new()
	made.amount = count
	made.lifetime = lasts
	made.visibility_aabb = AABB(Vector3(-5, -1, -5), Vector3(10, 8, 10))
	made.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var flight := ParticleProcessMaterial.new()
	flight.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	flight.emission_ring_axis = Vector3.UP
	flight.emission_ring_height = 0.0
	flight.emission_ring_radius = 0.3
	flight.emission_ring_inner_radius = 0.0
	flight.direction = Vector3.UP
	flight.scale_min = 0.35
	flight.scale_max = 1.0
	var cools := Gradient.new()
	cools.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	cools.colors = PackedColorArray([Color(1.0, 0.62, 0.2), Color(1.0, 0.3, 0.05), Color(0.12, 0.015, 0.0)])
	var ramp := GradientTexture1D.new()
	ramp.gradient = cools
	flight.color_ramp = ramp
	made.process_material = flight
	var speck := QuadMesh.new()
	speck.size = Vector2(large, large)
	var look := ShaderMaterial.new()
	look.shader = EMBER
	speck.material = look
	made.draw_pass_1 = speck
	return made
