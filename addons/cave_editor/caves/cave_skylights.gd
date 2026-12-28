class_name CaveSkylights
extends Node3D
## Daylight that falls into a cave through holes in its roof, passed on by what it lands on. The sun
## through a hole lights a spot on the floor and hardly anything else: the engine's own bounced light
## (SDFGI) is worth nothing from so small a spot, and with the game's fixed exposure eyes do not get used
## to the dark. So under each hole stand two soft lights with shadows: one where
## the sun lands, which goes round with it, and one for the sky's light at its foot. They are lamps like
## any other: they show things, and creatures see by them (LightLevel), on a server without a picture too.
##
## The bakes find the holes (find). DayNight says what sun, moon and sky are like (shine, group GROUP).

const GROUP: StringName = &"cave_skylights"
## A hole: from here open straight up to the sky, so far down under the ground at least (metres). A mouth
## one walks in by is not as deep.
const DEEP: float = 7.0
## One wider than this share of its depth is a pit under the open sky, light enough as it is.
const WIDEST: float = 0.7
## Looked for on a grid so wide (metres); a long split counts as one hole for each so many metres.
const GRID: float = 1.0
const SPLIT: float = 12.0
## How strong a light is for a hole one metre square, of the sun's and of the sky's own strength: it grows
## with the hole's width. No more than from one this large (square metres).
const FROM_SUN: float = 0.34
const FROM_SKY: float = 0.07
const LARGEST: float = 60.0
## How far they reach, by the hole's width (metres), and how little they thin out on the way.
const REACH := Vector3(14.0, 5.0, 45.0)
const THINS: float = 0.75
## They stand so high over what the light lands on (metres).
const OVER: float = 1.6
## The rock takes this out of the light.
const ROCK := Color(1.0, 0.9, 0.78)
## The sun is looked for again so often (seconds), and moves its light when that is so far off (metres).
const LOOKS: float = 1.0
const MOVES: float = 0.15
const FADE := Vector2(110.0, 30.0)
const SHADOW_FADE: float = 70.0

## Of each hole: its middle at the ground, the place straight under it, and how large it is (m2).
@export var mouths: PackedVector3Array = []
@export var feet: PackedVector3Array = []
@export var areas: PackedFloat32Array = []

var _suns: Array[OmniLight3D] = []
var _skies: Array[OmniLight3D] = []
## Which part of the sun's light gets in through each hole.
var _in := PackedFloat32Array()
var _until: float = 0.0


## The holes over a cave's air, or null if it has none. `ground`: its height at (x, z), empty for 0.
static func find(sky: CaveSky, ground: Callable) -> CaveSkylights:
	var step: int = maxi(roundi(GRID / sky.cell), 1)
	var across: int = ceili(float(sky.whole.x) / step)
	var along: int = ceili(float(sky.whole.z) / step)
	var under: Dictionary[int, Vector2] = {}  # by place on the grid: the ground's height, and how deep it is open
	for j: int in along:
		for i: int in across:
			var top: float = 0.0
			if ground.is_valid():
				top = ground.call(sky.low.x + i * step * sky.cell, sky.low.z + j * step * sky.cell)
			var y: int = sky.whole.y - 1
			while y >= 0 and sky.is_air(Vector3i(i * step, y, j * step)):
				y -= 1
			var foot: float = sky.low.y + (y + 1) * sky.cell
			if top - foot >= DEEP:
				under[j * across + i] = Vector2(top, foot)
	var found := CaveSkylights.new()
	found.name = "Skylights"
	var done: Dictionary[int, bool] = {}
	for start: int in under:
		if done.has(start):
			continue
		done[start] = true
		var pending: Array[int] = [start]
		var places: PackedInt32Array = []
		var low_corner := Vector2i(across, along)
		var high_corner := Vector2i.ZERO
		while not pending.is_empty():
			var at: int = pending.pop_back()
			var place := Vector2i(at % across, floori(float(at) / across))
			places.append(at)
			low_corner = low_corner.min(place)
			high_corner = high_corner.max(place)
			for side: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				var next: Vector2i = place + side
				var k: int = next.y * across + next.x
				if next.x >= 0 and next.x < across and under.has(k) and not done.has(k):
					done[k] = true
					pending.append(k)
		var deep: float = 0.0
		for at: int in places:
			deep += (under[at].x - under[at].y) / places.size()
		if sqrt(places.size()) * GRID > deep * WIDEST:
			continue
		var wide: Vector2 = Vector2(high_corner - low_corner + Vector2i.ONE)
		var share: Vector2 = wide / (wide * GRID / SPLIT).ceil()
		var parts: Dictionary[Vector2i, PackedInt32Array] = {}
		for at: int in places:
			var part := Vector2i((Vector2(Vector2i(at % across, floori(float(at) / across)) - low_corner) / share).floor())
			if not parts.has(part):
				parts[part] = PackedInt32Array()
			parts[part].append(at)
		for part: Vector2i in parts:
			found._add(sky, under, parts[part], across, step)
	if found.areas.is_empty():
		found.free()
		return null
	return found


func _add(sky: CaveSky, under: Dictionary[int, Vector2], places: PackedInt32Array, across: int, step: int) -> void:
	var middle := Vector2.ZERO
	for k: int in places:
		middle += Vector2(k % across, floori(float(k) / across)) / places.size()
	var nearest: int = places[0]
	for k: int in places:
		if Vector2(k % across, floori(float(k) / across)).distance_to(middle) < Vector2(nearest % across, floori(float(nearest) / across)).distance_to(middle):
			nearest = k
	var x: float = sky.low.x + (nearest % across) * step * sky.cell
	var z: float = sky.low.z + floori(float(nearest) / across) * step * sky.cell
	mouths.append(Vector3(x, under[nearest].x, z))
	feet.append(Vector3(x, under[nearest].y, z))
	areas.append(places.size() * GRID * GRID)


func _ready() -> void:
	add_to_group(GROUP)
	_in.resize(areas.size())
	for k: int in areas.size():
		for of: Array[OmniLight3D] in [_suns, _skies]:
			var lamp := OmniLight3D.new()
			lamp.omni_range = clampf(REACH.x + REACH.y * sqrt(areas[k]), 0.0, REACH.z)
			lamp.omni_attenuation = THINS
			lamp.light_energy = 0.0
			lamp.light_specular = 0.1
			lamp.light_volumetric_fog_energy = 0.3
			lamp.shadow_enabled = true
			lamp.distance_fade_enabled = true
			lamp.distance_fade_begin = FADE.x
			lamp.distance_fade_length = FADE.y
			lamp.distance_fade_shadow = SHADOW_FADE
			lamp.visible = false
			add_child(lamp)
			lamp.position = feet[k] + Vector3.UP * OVER
			of.append(lamp)


## What the hour gives, on every machine: the way to the sun (at night the moon), its light's strength and
## colour, and the sky's (1 by day), every frame (DayNight).
func shine(to_sun: Vector3, sun: float, sun_color: Color, sky: float, sky_color: Color, delta: float) -> void:
	_until -= delta
	if _until <= 0.0:
		_until = LOOKS
		for k: int in areas.size():
			_find_sun(k, to_sun)
			_skies[k].position = _over_water(feet[k] + Vector3.UP * OVER)  # it may have loaded since
	for k: int in areas.size():
		var wide: float = sqrt(minf(areas[k], LARGEST))
		_light_at(_suns[k], sun * _in[k] * wide * FROM_SUN, sun_color * ROCK)
		_light_at(_skies[k], sky * wide * FROM_SKY, sky_color * ROCK)


func _light_at(lamp: OmniLight3D, energy: float, color: Color) -> void:
	lamp.visible = energy > 0.001
	lamp.light_energy = energy
	lamp.light_color = color


## Where the sun through a hole lands, and how much of it gets so far down.
func _find_sun(k: int, to_sun: Vector3) -> void:
	_in[k] = 0.0
	if to_sun.y < 0.05:
		return
	var from: Vector3 = global_transform * (mouths[k] + Vector3.UP * 0.5)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, from - to_sun * 200.0, 1))  # world
	if hit.is_empty():
		return
	var deep: float = from.y - (hit["position"] as Vector3).y
	var down: float = mouths[k].y - feet[k].y
	# On the shaft's own wall most of it goes back up.
	_in[k] = smoothstep(0.15, 0.7, deep / down) * sqrt(to_sun.y)
	var at: Vector3 = _over_water(to_local(hit["position"] + (hit["normal"] as Vector3) * OVER))
	if at.distance_to(_suns[k].position) > MOVES:
		_suns[k].position = at


## Light lands on water, not on what is under it.
func _over_water(at: Vector3) -> Vector3:
	if not is_inside_tree():
		return at
	var world: Vector3 = to_global(at)
	var deep: float = CaveWaterBody.over(get_tree(), world)
	return at + Vector3.UP * (deep + OVER * 0.5 if deep > 0.0 else 0.0)
