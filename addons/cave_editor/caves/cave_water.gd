@tool
class_name CaveWater
extends Node3D
## Still water in a cave. Place it anywhere over the pool, under the CaveRock, its
## height the water's: the bake pours it in there and it spreads until rock stops it (WaterPool).
## Under water it goes on through passages, and stands at the same height wherever they come up.
## Where it runs out over an edge the bake says so: put it lower. In the game this node itself
## shows nothing; what the bake made is a CaveWaterBody of its own, streamed with the cave's cubes. In the editor
## one sees how far it reaches (CaveWaterView).
##
## Two waters joined under water stand at one height, unless the air over the lower one is shut in
## (`shut_in`), as in a diving bell: then it stays down, and each is its own up to where they meet.
##
## With `lava` on it is liquid lava that is poured (CaveLava), a CaveRiver's too.

## Lava instead of water: it glows, lights the cave round it, and kills whatever gets into it.
@export var lava: bool = false:
	set(value):
		lava = value
		notify_property_list_changed()
## Lava: the rock by it is of this, in place of black, cooled lava: any StandardMaterial3D, as for a room's
## walls. For a channel somebody made, of metal say. Bake to see it.
@export var shore_material: BaseMaterial3D
## So far from the lava (metres), down in it and up over it too. By what is built (CaveForm) it ends in a
## straight line, in a natural cave unevenly. 0: the rock stays what it is right to the lava's edge.
@export_range(0.0, 4.0, 0.05, "suffix:m") var shore_width: float = 0.5
## Off: the rock by the lava is as it is elsewhere, neither scorched nor of the shore's material.
@export var changes_shore: bool = true:
	set(value):
		changes_shore = value
		notify_property_list_changed()
## The water is looked for this far from here on every side (metres).
@export_range(5.0, 150.0, 1.0) var reach: float = 60.0
## Metres each colour is seen through it, and the colour of what floats in it: clearer than a
## lake's, which plants grow in.
@export var clear_to := Vector3(2.6, 6.0, 8.0)
@export var murk := Color(0.10, 0.20, 0.23)
## The air over it has no way out but through water, so that it holds up the water that stands higher
## in a shaft leading down here. The room must have no dry way to it.
@export var shut_in: bool = false

## The grid it is poured on (metres), and how many of its cells a square of the surface is wide.
const CELL: float = 0.25
const STEP: int = 2
## A river falls into this water if the height it was given to fall to is no further off (metres).
const LANDS: float = 1.5
## So many places of its shore are looked at to tell what it lies in.
const LOOKS: float = 60.0

## Properties added after caves had been baked (see CaveRoom.LATER).
const LATER: Dictionary[StringName, Variant] = {&"shore_material": null, &"shore_width": 0.5, &"changes_shore": true}

## What the bake leaves on what it poured, for the editor (CaveWaterView.bake).
const POURED: StringName = &"poured"

var _view: CaveWaterView


func _ready() -> void:
	if Engine.is_editor_hint():
		view()


## What the editor shows of it (cave_waters.gd has it look again when something changes).
func view() -> CaveWaterView:
	if _view == null:
		_view = CaveWaterView.new()
		add_child(_view, false, Node.INTERNAL_MODE_BACK)
	return _view


## The places in the cave that say where and how high it is poured: of what the bake poured, too.
func poured_by() -> PackedVector3Array:
	return [CaveMap.to_rock(self, _cave()).origin]


func _validate_property(property: Dictionary) -> void:
	if LATER.has(property["name"]):
		if get(property["name"]) == LATER[property["name"]]:
			property["usage"] &= ~PROPERTY_USAGE_STORAGE
		if not lava or (property["name"] != "changes_shore" and not changes_shore):
			property["usage"] &= ~PROPERTY_USAGE_EDITOR


## What the bake needs of the rock: the triangles within this box (in the cave's space).
func box_at(place: Transform3D) -> AABB:
	return AABB(place.origin - Vector3(reach, WaterPool.DEEPEST, reach), Vector3(2.0 * reach, WaterPool.DEEPEST + 1.0, 2.0 * reach))


## The water in the rock, for the bake; null if there is none. In the cave's space.
func filled(place: Transform3D, faces: PackedVector3Array) -> CaveLiquid:
	var pool: WaterPool = poured(place, faces)
	if pool.spilled:
		push_warning("[cave bake] %s runs out: over an edge, or further than %.0f m" % [name, reach])
	if pool.area() < 1.0:
		push_warning("[cave bake] %s: no room for water at %s" % [name, place.origin])
		return null
	return _made(pool, STEP)


## The pool alone. Where a shut-in one lies further down it ends, and says so if it gets to the air
## over that one.
func poured(place: Transform3D, faces: PackedVector3Array) -> WaterPool:
	var rock: CaveRock = _cave()
	var below: Array[WaterPool] = []
	var under: Array[Node] = []
	for node: Node in rock.find_children("*", "CaveWater", true, false) if rock != null else []:
		var other := node as CaveWater
		if other != self and other.shut_in and rock._to_cave(other).origin.y < place.origin.y - 0.1:
			below.append(other.poured(rock._to_cave(other), faces))
			under.append(other)
	var rivers: Array[Callable] = []
	for node: Node in rock.find_children("*", "CaveRiver", true, false) if rock != null and not self is CaveRiver else []:
		var leads: Callable = (node as CaveRiver).leads_off(self)
		if leads.is_valid():
			rivers.append(leads)
	var leaves: Callable = func(at: Vector2, stretch: Vector2) -> bool: return rivers.any(func(leads: Callable) -> bool: return leads.call(at, stretch))
	var pool: WaterPool = WaterPool.from_faces(place.origin, faces, reach, CELL, shut_in, below, leaves if not rivers.is_empty() else Callable()).trimmed()
	for other: Node in under:
		var at: Vector3 = rock._to_cave(other).origin + Vector3.UP * 0.3
		if pool.holds(at.x, at.z, pool.level - at.y):
			push_warning("[cave bake] the air over %s is not shut in: %s gets to it by another way" % [other.name, name])
	return pool


func _made(pool: WaterPool, step: int) -> CaveLiquid:
	_churn(pool)
	var made: CaveLiquid
	if lava:
		made = CaveLava.new()
		var over_it: Array = CaveLava.lights_over(pool)
		(made as CaveLava).lights = over_it[0]
		(made as CaveLava).areas = over_it[1]
		(made as CaveLava).shore = CaveLava.Shore.AS_IT_IS if not changes_shore or (shore_material != null and shore_width <= 0.0) \
				else CaveLava.Shore.SCORCHED if shore_material == null else CaveLava.Shore.MATERIAL
		(made as CaveLava).shore_material = shore_material if changes_shore else null
		(made as CaveLava).shore_width = shore_width
		if _cave() != null:
			(made as CaveLava).slabs = CaveSlab.on(_cave(), pool)
			(made as CaveLava).shore_straight = _is_built_here(pool)
	else:
		var water := CaveWaterBody.new()
		water.windy = 0.0
		water.clear_to = clear_to
		water.murk = murk
		made = water
	made.name = "Lava" if lava else "Water"
	made.position = Vector3.UP * pool.level
	made.pool = pool
	made.surface = pool.surface(step)
	if _cave() != null:
		var at: Vector3 = CaveMap.to_rock(self, _cave()).origin
		made.set_meta(POURED, {"of": _cave().get_path_to(self), "river": self is CaveRiver, "by": poured_by(), "area": pool.area(), "spilled": pool.spilled,
				"deep": maxf(pool.depth_at(at.x, at.z), 0.0)})
	print("[cave bake] %s: %.0f m2 of %s, %.1f m at the deepest%s" % [name, pool.area(), "lava" if lava else "water", pool.deepest(),
			", %.0f m2 more under rock" % pool.roofed_area() if not pool.roofs.is_empty() else ""])
	return made


## Is what it lies in built (CaveForm)? By which shape's surface most of its shore is.
func _is_built_here(pool: WaterPool) -> bool:
	var shore := PackedVector3Array()
	for j: int in range(1, pool.along - 1):
		for i: int in range(1, pool.across - 1):
			var k: int = j * pool.across + i
			if pool.depths[k] > 0.0 and minf(minf(pool.depths[k - 1], pool.depths[k + 1]), minf(pool.depths[k - pool.across], pool.depths[k + pool.across])) <= 0.0:
				var at: Vector2 = pool.middle(i, j)
				shore.append(Vector3(at.x, pool.level + pool.rise_at(at.x, at.y), at.y))
	var shapes: Array = _cave().shapes()
	for entry: Array in shapes:
		entry[0].prepare(entry[1])
	var built: int = 0
	var step: int = maxi(1, floori(shore.size() / LOOKS))
	for n: int in range(0, shore.size(), step):
		var best: float = INF
		var by_built: bool = false
		for entry: Array in shapes:
			var off: float = absf(entry[0].distance(shore[n], 0.0))
			if off < best:
				best = off
				by_built = CaveForm.of(entry[0]) == CaveForm.Kind.BUILT
		built += 1 if by_built else -1
	return built > 0


## Where a river falls into it (CaveRiver.landing) it is white, and runs out from there all round.
func _churn(pool: WaterPool) -> void:
	var rock: CaveRock = _cave()
	if rock == null:
		return
	for node: Node in rock.find_children("*", "CaveRiver", true, false):
		var river := node as CaveRiver
		var at: Vector3 = river.landing()
		if at == Vector3.INF or river.lava != lava or pool.depth_at(at.x, at.z) <= 0.0 or absf(pool.level + pool.rise_at(at.x, at.z) - at.y) > LANDS:
			continue
		var brings: float = river.brings()
		pool.churn(Vector2(at.x, at.z), WaterFall.foot(brings), WaterFall.loud(brings, river.drop()))


## The cave it is in, or null.
func _cave() -> CaveRock:
	var rock: Node = get_parent()
	while rock != null and not rock is CaveRock:
		rock = rock.get_parent()
	return rock as CaveRock
