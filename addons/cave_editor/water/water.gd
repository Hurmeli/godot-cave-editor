class_name CaveWaterBody
extends CaveLiquid
## Water in a level: a cave's (CaveWater), a lake (Lakes) or a river (CaveRiverCourse), over a WaterPool. On every
## machine, a server without a picture too: it says how deep someone stands in it (over). Where
## there is a screen it draws the surface (water.gdshader), waves by the wind, rings round whoever
## moves in it (CaveRipples) and drops where something breaks it (splash).
##
## In the group "water".

const LOOK: Shader = preload("res://addons/cave_editor/water/water.gdshader")
const UNDER: Shader = preload("res://addons/cave_editor/water/under_water.gdshader")
const DROP: Shader = preload("res://addons/cave_editor/water/drop.gdshader")
const GROUP: StringName = &"water"
## Who makes rings: the groups of all that walk.
const WALKERS: Array[StringName] = [&"players", &"goblins", &"wolves"]
## From trough to crest (metres) with no wind and in a gale, out on open water.
const WAVES := Vector2(0.03, 0.55)
## Those waves, as water.gdshader has them: the way each goes, its length (metres), its share.
const SWELL: Array[Vector4] = [Vector4(0.91, 0.42, 9, 0.3), Vector4(0.49, 0.87, 6.1, 0.22), Vector4(1, -0.02, 4.3, 0.17), Vector4(0.7, 0.72, 2.9, 0.12),
		Vector4(0.11, 0.99, 1.9, 0.09), Vector4(0.99, 0.17, 1.25, 0.06), Vector4(-0.15, 0.99, 0.8, 0.04)]
## A body is lifted by those longer than about twice this only (metres), and this far down hardly.
const LIFTS: float = 1.7
const LIFTS_DOWN: float = 1.5
## Rings are worked out while the camera is this near the water (metres).
const RINGS_WITHIN: float = 30.0
## A walker's legs are this thick (metres, for a human), and press the water down this much.
const LEGS: float = 0.34
const PRESSES: float = 0.2
## A swimmer, lying along it, presses it down this share of that.
const AFLOAT: float = 0.5
## No rings over one whose feet are deeper than this, for a human (metres): fading out, none.
const TOO_DEEP := Vector2(1.7, 2.6)
## A splash at its hardest: how far from its middle, how deep a dent, how many drops, how fast
## (m/s).
const SPLASH := Vector2(0.55, 0.3)
const DROPS: int = 110
const DROP_SPEED: float = 4.2
const SPLASHES: int = 6
## From above one sees this share as far down into a cave's water as under it: by a lamp it was so
## clear that one hardly saw where it began.
const CAVE_CLEAR: float = 0.55
## Under it: how much of the light round it a lake's water takes up, and a cave's.
const GATHERS := Vector2(2.0, 9.0)
## Running water sounds from places this far apart (metres), from a current of the first speed on,
## wholly at the second (m/s), and louder where it is white from the first share of it on.
const VOICES_APART: float = 3.0
const MURMURS := Vector2(0.5, 2.6)
const ROARS := Vector2(0.25, 1.0)

## How much of the wind reaches it: 1 a lake, 0 in a cave, where no sky does either.
@export_range(0.0, 1.0) var windy: float = 1.0
## Metres each colour is seen through it, and the colour of what floats in it.
@export var clear_to := Vector3(1.7, 3.4, 3.8)
@export var murk := Color(0.14, 0.24, 0.23)

## How hard the wind blows here now (0 to 1). DayNight's.
static var wind: float = 0.0
## The light of the day here (linear). DayNight's; none of it reaches a cave's water.
static var daylight := Vector3.ZERO
## How hard it rains here now (0 to 1). DayNight's; none of it falls on a cave's water.
static var rain: float = 0.0
## The water this machine's camera is under, or null.
static var camera_in: CaveWaterBody

var _look: ShaderMaterial
## Where running water sounds: the places, how loud it runs there and how loud it breaks (0 to 1).
var _voices := PackedVector3Array()
var _runs := PackedFloat32Array()
var _breaks := PackedFloat32Array()
## What a camera under it sees all through; made when one first is.
var _under: MeshInstance3D
var _ripples: CaveRipples
## Where each walker was at the last step.
var _were: Dictionary[int, Vector2] = {}
var _splashes: Array[Array] = []
var _drops: Array[GPUParticles3D] = []
var _next_drops: int = 0
var _blowing: float = -1.0
var _now: float = 0.0


## How far under water a point is (metres), 0 where there is none over it.
static func over(tree: SceneTree, at: Vector3) -> float:
	for water: CaveWaterBody in tree.get_nodes_in_group(GROUP):
		var deep: float = water.deep_at(at)
		if deep > 0.0:
			return deep
	return 0.0


## The height of the surface over or under a point, no further than `within` (metres) under it;
## -INF where there is no water.
static func level_near(tree: SceneTree, at: Vector3, within: float) -> float:
	for water: CaveWaterBody in tree.get_nodes_in_group(GROUP):
		var level: float = water.level_at(at.x, at.z)
		if at.y - level < within and water.deep_at(Vector3(at.x, minf(at.y, level - 0.01), at.z)) > 0.0:
			return level
	return -INF


## The height of the surface over or under `at`, of the water an eye is in or over, as the waves
## have it here now; -INF where there is none near.
static func surface_for(tree: SceneTree, eye: Vector3, at: Vector3, within: float) -> float:
	for water: CaveWaterBody in tree.get_nodes_in_group(GROUP):
		var level: float = water.level_at(at.x, at.z)
		if absf(at.y - level) < within and water.bed_at(at.x, at.z) > 0.0 and (eye.y > level or water.deep_at(eye) > 0.0):
			return level + water.wave_at(at.x, at.z)
	return -INF


## How far the waves lift something afloat here just now (metres; down where negative), hardly any
## deeper down. Each machine's own; still water on a server without a picture.
static func lift(tree: SceneTree, at: Vector3) -> float:
	for water: CaveWaterBody in tree.get_nodes_in_group(GROUP):
		var down: float = water.level_at(at.x, at.z) - at.y
		if absf(down) < LIFTS_DOWN * 4.0 and water.bed_at(at.x, at.z) > 0.0:
			return water.wave_at(at.x, at.z, LIFTS) * exp(-maxf(down, 0.0) / LIFTS_DOWN)
	return 0.0


## The current at a point under water (m/s), slower near the bed; none in still water or out of it.
static func current(tree: SceneTree, at: Vector3) -> Vector3:
	for water: CaveWaterBody in tree.get_nodes_in_group(GROUP):
		if water.deep_at(at) > 0.0:
			return water.flow_at(at)
	return Vector3.ZERO


## The water whose surface is over or just under this point, null if there is none.
static func here(tree: SceneTree, at: Vector3, above: float = 0.5) -> CaveWaterBody:
	for water: CaveWaterBody in tree.get_nodes_in_group(GROUP):
		if water.deep_at(at + Vector3.DOWN * above) > 0.0 or water.deep_at(at) > 0.0:
			return water
	return null


## Tells these looks (pool_here.gdshaderinc) where the open air's water within `reach` of here is, for
## what falls into it.
static func tell(looks: Array[ShaderMaterial], tree: SceneTree, at: Vector3, reach: float) -> void:
	var found: CaveWaterBody = null
	for water: CaveWaterBody in tree.get_nodes_in_group(GROUP):
		if water.windy > 0.0 and water._look != null and water._land.box().grow(reach).has_point(Vector2(at.x, at.z)):
			found = water
			break
	var told: int = found.get_instance_id() if found != null else 0
	for look: ShaderMaterial in looks:
		if look.get_meta(&"told", -1) == told:
			continue
		look.set_meta(&"told", told)
		look.set_shader_parameter("pool_size", Vector2.ZERO)
		if found == null:
			continue
		look.set_shader_parameter("level", found.global_position.y)
		look.set_shader_parameter("flowing", found._land.flowing())
		for what: String in ["pool", "pool_corner", "pool_size", "current"]:
			look.set_shader_parameter(what, found._look.get_shader_parameter(what))


## Something breaks the surface at `at`, from hardly (0) to a body falling in (1): drops and a
## ring, on this machine only.
static func splash(tree: SceneTree, at: Vector3, how_hard: float) -> void:
	var water: CaveWaterBody = here(tree, at)
	if water != null and water._look != null:
		water._splash(Vector3(at.x, water.level_at(at.x, at.z), at.z), clampf(how_hard, 0.0, 1.0))


## Presses it down at (x, z), so far from there and so deep (metres), for the rings that makes; on
## this machine, and only while its rings are worked out.
func dent(at: Vector2, wide: float, deep: float) -> void:
	if _ripples != null and _splashes.size() < CaveRipples.MOST / 2:
		_splashes.append([Vector2.INF, at, wide, deep])


## The height of the waves in this wind (0 to 1), from trough to crest.
static func waves_in(wind_now: float) -> float:
	return lerpf(WAVES.x, WAVES.y, pow(clampf(wind_now, 0.0, 1.0), 1.6))


func _ready() -> void:
	super()
	add_to_group(GROUP)
	if DisplayServer.get_name() == "headless":
		set_process(false)
		set_physics_process(false)
		return
	_look = ShaderMaterial.new()
	_look.shader = LOOK
	_look.set_shader_parameter("level", global_position.y)
	_look.set_shader_parameter("open_sky", 1.0 if windy > 0.0 else 0.0)
	_look.set_shader_parameter("gathers", GATHERS.x if windy > 0.0 else GATHERS.y)
	_look.set_shader_parameter("clear_to", clear_to)
	_look.set_shader_parameter("clear_down", clear_to * lerpf(CAVE_CLEAR, 1.0, windy))
	_look.set_shader_parameter("murk", murk)
	_draw_surface(_look)
	if _land.flowing():
		_find_voices()


func _exit_tree() -> void:
	if camera_in == self:
		camera_in = null


## How high the waves drawn are at (x, z) just now (metres over still water), without those shorter
## than about twice `finest`. As wave_height and vertex in water.gdshader.
func wave_at(x: float, z: float, finest: float = 0.0) -> float:
	if _blowing <= 0.0:
		return 0.0
	var up: float = 0.0
	var bend := Vector2(sin(z * 0.19 + 1.3 * sin(x * 0.11)), sin(x * 0.16 + 1.7 + 1.1 * sin(z * 0.13)))
	var at: Vector2 = Vector2(x, z) + bend * 1.6
	for k: int in SWELL.size():
		var wave: Vector4 = SWELL[k]
		var n: float = TAU / wave.z
		var phase: float = at.dot(Vector2(wave.x, wave.y).normalized()) * n - sqrt(9.8 * n) * _now
		up += (exp(sin(phase) - 1.0) - 0.45) * wave.w * (smoothstep(finest, finest * 2.0, wave.z) if finest > 0.0 else 1.0) \
				* (1.0 + 0.45 * (bend.x if k % 2 == 0 else -bend.y))
	return up * _blowing * smoothstep(0.0, 1.5, bed_at(x, z)) * _land.open_at(x, z)


## Where this water is loudest to one at `at`, and how loud it is there (0 to 1): its running, or
## where it breaks. `share` says how much of a sound is left so far off. Empty: not heard.
func loudest(at: Vector3, breaks: bool, share: Callable) -> Array:
	var most: float = 0.0
	var found: int = -1
	var loud: PackedFloat32Array = _breaks if breaks else _runs
	for k: int in _voices.size():
		if loud[k] > most:
			var heard: float = loud[k] * float(share.call(at.distance_to(_voices[k])))
			if heard > most:
				most = heard
				found = k
	return [_voices[found], loud[found]] if found >= 0 else []


func _find_voices() -> void:
	for fall: Vector3 in _land.falls:
		_voices.append(Vector3(fall.x, level_at(fall.x, fall.y), fall.y))
		_runs.append(0.0)
		_breaks.append(fall.z)
	var step: int = maxi(roundi(VOICES_APART / _land.cell), 1)
	for j: int in range(0, _land.along - step + 1, step):
		for i: int in range(0, _land.across - step + 1, step):
			var fastest: float = 0.0
			var white: float = 0.0
			var wet := Vector2i(-1, -1)
			for n: int in step * step:
				var cell: int = (j + floori(float(n) / step)) * _land.across + i + n % step
				if _land.depths[cell] > 0.0:
					wet = Vector2i(cell % _land.across, floori(float(cell) / _land.across))
					fastest = maxf(fastest, _land.flows[cell].length())
					white += _land.whites[cell] / (step * step)
			if fastest > MURMURS.x:
				var at: Vector2 = _land.corner + (Vector2(wet) + Vector2.ONE * 0.5) * _land.cell
				_voices.append(Vector3(at.x, level_at(at.x, at.y), at.y))
				_runs.append(smoothstep(MURMURS.x, MURMURS.y, fastest))
				_breaks.append(smoothstep(ROARS.x, ROARS.y, white))


func _process(delta: float) -> void:
	var wanted: float = lerpf(WAVES.x * 0.25, waves_in(wind), windy)
	_blowing = wanted if _blowing < 0.0 else lerpf(_blowing, wanted, 1.0 - exp(-delta * 0.3))  # waves take their time
	_look.set_shader_parameter("waves", _blowing)
	_now = Time.get_ticks_msec() * 0.001
	_look.set_shader_parameter("now", _now)
	_look.set_shader_parameter("rain", rain if windy > 0.0 else 0.0)
	_look.set_shader_parameter("daylight", daylight if windy > 0.0 else Vector3.ZERO)
	_see_under()
	_see_own()
	if _ripples != null:
		_look.set_shader_parameter("ripples", _ripples.picture())
		_look.set_shader_parameter("ripples_corner", _ripples.corner)


## Tells the look where the body of this machine's player is, if it is in here.
func _see_own() -> void:
	var here: bool = false
	for player: Node3D in get_tree().get_nodes_in_group(&"players"):
		if player.has_method(&"head_and_feet") and player.call(&"is_local"):
			var body: PackedVector3Array = player.call(&"head_and_feet")
			here = body.size() == 2 and (deep_at(body[1]) > 0.0 or deep_at(body[0]) > 0.0)
			if here:
				_look.set_shader_parameter("own_head", body[0])
				_look.set_shader_parameter("own_feet", body[1])
	_look.set_shader_parameter("own_here", here)


## Fog and blur while the camera is under water.
func _see_under() -> void:
	var camera: Camera3D = get_viewport().get_camera_3d()
	var at: Vector3 = camera.global_position if camera != null else Vector3.INF
	var under: bool = camera != null and at.y < level_at(at.x, at.z) + WAVES.y and deep_at(at + Vector3.DOWN * wave_at(at.x, at.z)) > 0.0
	if under:
		camera_in = self
	elif camera_in == self:
		camera_in = null
	# In another water, joined to this one further down (CaveWater.shut_in), it sees this one from below too.
	_look.set_shader_parameter("eye_under", under or camera_in != null and camera_in != self and at.y < level_at(at.x, at.z))
	if under and _land.flowing():
		_look.set_shader_parameter("level", level_at(at.x, at.z))
		if _under != null:
			((_under.mesh as QuadMesh).material as ShaderMaterial).set_shader_parameter("level", level_at(at.x, at.z))
	if _under == null:
		if not under:
			return
		var look := ShaderMaterial.new()
		look.shader = UNDER
		look.render_priority = -126  # over the haze of the open air (Haze), under the surface
		look.set_shader_parameter("gathers", GATHERS.x if windy > 0.0 else GATHERS.y)
		look.set_shader_parameter("clear_to", clear_to)
		look.set_shader_parameter("murk", murk)
		look.set_shader_parameter("level", global_position.y)
		var quad := QuadMesh.new()
		quad.size = Vector2(2.0, 2.0)  # the shader puts it over the picture as it is
		quad.material = look
		_under = MeshInstance3D.new()
		_under.name = "Under"
		_under.mesh = quad
		_under.custom_aabb = AABB(Vector3.ONE * -1e5, Vector3.ONE * 2e5)
		_under.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_under.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		add_child(_under)
	_under.visible = under
	((_under.mesh as QuadMesh).material as ShaderMaterial).set_shader_parameter("daylight", daylight if windy > 0.0 else Vector3.ZERO)


func _physics_process(_delta: float) -> void:
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null:
		return
	var eye := Vector2(camera.global_position.x, camera.global_position.z)
	var box: Rect2 = _land.box()
	var near: Vector2 = eye.clamp(box.position, box.end)
	if near.distance_to(eye) > RINGS_WITHIN or absf(camera.global_position.y - level_at(near.x, near.y)) > RINGS_WITHIN:
		if _ripples != null:
			_ripples = null
			_look.set_shader_parameter("ripples_side", 0.0)
			_look.set_shader_parameter("ripples", null)
			_were.clear()
		return
	if _ripples == null:
		_ripples = CaveRipples.new(_picture, box)
		_look.set_shader_parameter("ripples_side", CaveRipples.SIDE)
	# A little ahead of the camera: that is where one looks.
	var ahead: Vector3 = -camera.global_basis.z
	_ripples.step(near + Vector2(ahead.x, ahead.z) * CaveRipples.SIDE * 0.25, _bodies(eye))


## Who is in it near the camera: [before, now, radius, how far each presses it down].
func _bodies(eye: Vector2) -> Array[Array]:
	var found: Array[Array] = _splashes
	_splashes = []
	var were: Dictionary[int, Vector2] = {}
	for group: StringName in WALKERS:
		for walker: Node3D in get_tree().get_nodes_in_group(group):
			var at: Vector3 = walker.global_position
			var now := Vector2(at.x, at.z)
			if now.distance_to(eye) > CaveRipples.SIDE:
				continue
			var deep: float = deep_at(at)
			if deep <= 0.0:
				continue
			var large: float = walker.get("stature") if "stature" in walker else 0.8  # not by its class: the cave bake loads this file, without autoloads
			var near: float = 1.0 - smoothstep(TOO_DEEP.x, TOO_DEEP.y, deep / large)
			if near <= 0.0:
				continue
			var id: int = walker.get_instance_id()
			were[id] = now
			var before: Vector2 = _were.get(id, now)
			if before.distance_to(now) > 1.0:
				before = now  # put somewhere else
			found.append([before, now, LEGS * large, PRESSES * minf(deep / 0.5, 1.0) * near * large * (AFLOAT if walker.get("swimming") else 1.0)])
	_were = were
	return found


func _splash(at: Vector3, how_hard: float) -> void:
	_splashes.append([Vector2.INF, Vector2(at.x, at.z), lerpf(0.12, SPLASH.x, how_hard), lerpf(0.02, SPLASH.y, how_hard)])
	if _drops.is_empty():
		for k: int in SPLASHES:
			_drops.append(_make_drops())
	var drops: GPUParticles3D = _drops[_next_drops]
	((drops.draw_pass_1 as QuadMesh).material as ShaderMaterial).set_shader_parameter("level", at.y)
	_next_drops = (_next_drops + 1) % SPLASHES
	drops.global_position = at
	drops.amount_ratio = lerpf(0.12, 1.0, how_hard)
	var flight: ParticleProcessMaterial = drops.process_material
	var speed: float = lerpf(0.45, 1.0, how_hard) * DROP_SPEED
	flight.initial_velocity_min = speed * 0.35
	flight.initial_velocity_max = speed
	flight.emission_ring_radius = lerpf(0.12, 0.45, how_hard)
	drops.restart()


func _make_drops() -> GPUParticles3D:
	var drops := GPUParticles3D.new()
	drops.amount = DROPS
	drops.lifetime = 0.9
	drops.one_shot = true
	drops.explosiveness = 0.93
	drops.emitting = false
	drops.visibility_aabb = AABB(Vector3(-3, -1, -3), Vector3(6, 4, 6))
	drops.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var flight := ParticleProcessMaterial.new()
	flight.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	flight.emission_ring_axis = Vector3.UP
	flight.emission_ring_height = 0.0
	flight.emission_ring_radius = 0.2
	flight.emission_ring_inner_radius = 0.0
	flight.direction = Vector3.UP
	flight.spread = 38.0
	flight.gravity = Vector3.DOWN * 9.8
	flight.scale_min = 0.25
	flight.scale_max = 1.0
	drops.process_material = flight
	var drop := QuadMesh.new()
	drop.size = Vector2(0.035, 0.035)
	var look := ShaderMaterial.new()
	look.shader = DROP
	look.set_shader_parameter("level", global_position.y)
	drop.material = look
	drops.draw_pass_1 = drop
	add_child(drops)
	return drops
