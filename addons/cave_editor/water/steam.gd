class_name CaveSteam
extends Vapour
## Steam that stands where water runs or falls into lava. The
## cave's bake finds those places by itself (rise_from), ends the water there and lets the lava round
## them cool. It hides as all vapour does (Vapour). The steam harms nobody, but the water near it boils:
## whoever is in that is scalded, the more the nearer they are to the lava.
##
## In the group "steam".

const GROUP: StringName = &"steam"
const HISS: String = "res://addons/cave_editor/sounds/steam.wav"
## Water no further than this over or under the lava's surface runs into it (metres), and where the two
## lie so near each other they touch.
const MEETS: float = 1.5
const TOUCH: float = 0.3
## Water running over lava is drawn until that is this deep.
const ENDS: float = 0.12
## Clouds stand so far apart (metres), each by how much of the shore the two share near it (metres):
## from the first to the second they grow to their full size: how wide from the middle, how high.
const APART: float = 2.6
const BY := Vector2(0.5, 5.0)
const WIDE := Vector2(1.7, 3.4)
const HIGH := Vector2(4.5, 9.0)
## How thick one is in its middle (Vapour.thick).
const THICK: float = 0.5
## A cold light of its own and a colour colder than white: in nothing but the lava's orange light it
## would pass for dust.
const PALE := Vector3(0.04, 0.056, 0.058)
const TINT := Vector3(1.0, 1.25, 1.9)
## Lava within so far of the water is cooled to a skin, all of it and none (metres).
const COOLS := Vector2(1.5, 7.5)
const HISS_REACH: float = 45.0
## Water scalds from so far off where it meets the lava (metres), and takes so much health a second there.
const SCALDS: float = 6.0
const SCALD: float = 30.0
## NoiseBus.WORLD_BUS, which has no name yet while a cave is baked.
const BUS: StringName = &"WorldSounds"

## Where each cloud stands on the lava, in this node's space, and how much of the shore makes it (metres).
@export var places: PackedVector3Array = []
@export var sizes: PackedFloat32Array = []


## For the bake: ends each water where it comes to lava, cools the lava there, and gives the steam;
## null if none meet.
static func rise_from(waters: Array[CaveLiquid]) -> CaveSteam:
	var found: Array[Vector4] = []  # where, and how much of the shore
	for water: CaveLiquid in waters:
		if not water is CaveWaterBody:
			continue
		for lava: CaveLiquid in waters:
			if lava is CaveLava:
				var met: Array[Vector4] = _meet(water as CaveWaterBody, lava as CaveLava)
				_cool(lava as CaveLava, met)
				found.append_array(met)
	if found.is_empty():
		return null
	var steam := CaveSteam.new()
	steam.name = "Steam"
	while not found.is_empty():
		# The place with the most round it first.
		var best: int = 0
		var most: float = 0.0
		for k: int in found.size():
			var near: float = 0.0
			for other: Vector4 in found:
				near += other.w if _far(other, found[k]) < APART else 0.0
			if near > most:
				most = near
				best = k
		var at: Vector4 = found[best]
		steam.places.append(Vector3(at.x, at.y, at.z))
		steam.sizes.append(most)
		found = found.filter(func(other: Vector4) -> bool: return _far(other, at) >= APART)
	for water: CaveLiquid in waters:
		if water is CaveWaterBody:
			print("[cave bake] water meets lava: %d clouds of steam, along %.0f m; %.0f m2 of water left" % [steam.places.size(), steam.along(), water.pool.area()])
	return steam


## Metres of shore the two share.
func along() -> float:
	return Array(sizes).reduce(func(sum: float, size: float) -> float: return sum + size, 0.0)


static func _far(a: Vector4, b: Vector4) -> float:
	return Vector3(a.x - b.x, a.y - b.y, a.z - b.z).length()


## Where a water runs into this lava, and falls into it. What of it lies over the lava is taken away, and
## what that cuts off.
static func _meet(water: CaveWaterBody, lava: CaveLava) -> Array[Vector4]:
	var met: Array[Vector4] = []
	var pool: WaterPool = water.pool
	var hot: WaterPool = lava.pool
	var fall := water.get_node_or_null(^"Fall") as WaterFall
	if fall != null:
		var foot: Vector3 = water.position + fall.position + fall.to
		if hot.depth_at(foot.x, foot.z) > 0.0 and absf(hot.level + hot.rise_at(foot.x, foot.z) - foot.y) < MEETS:
			met.append(Vector4(foot.x, foot.y, foot.z, fall.wide * PI))
	if not pool.box().grow(1.0).intersects(hot.box()):
		return met
	var cut := PackedInt32Array()
	for k: int in pool.depths.size():
		if not pool.open_to_air(k):
			continue
		var c: Vector2 = pool.middle(k % pool.across, floori(float(k) / pool.across))
		if absf(pool.level + pool.rise_at(c.x, c.y) - hot.level - hot.rise_at(c.x, c.y)) < MEETS and hot.depth_at(c.x, c.y) > -TOUCH * 0.2:
			cut.append(k)
	if cut.is_empty():
		return met
	if pool.opens.is_empty():
		pool.opens.resize(pool.depths.size())
		pool.opens.fill(1.0)
	for k: int in cut:
		_dry(pool, k)
		# It is drawn until the lava is ENDS deep (less than 0 is not drawn), so that its edge runs
		# smoothly between the cells.
		var c: Vector2 = pool.middle(k % pool.across, floori(float(k) / pool.across))
		pool.opens[k] = clampf(ENDS - hot.depth_at(c.x, c.y), -1.0, pool.opens[k])
	var kept: PackedByteArray = _largest(pool)
	for k: int in kept.size():
		if kept[k] == 0 and pool.depths[k] > 0.0:
			_dry(pool, k)
	for k: int in cut:
		for way: int in [-1, 1, -pool.across, pool.across]:
			if k + way >= 0 and k + way < kept.size() and kept[k + way] == 1:
				var c: Vector2 = pool.middle(k % pool.across, floori(float(k) / pool.across))
				met.append(Vector4(c.x, hot.level + hot.rise_at(c.x, c.y), c.y, pool.cell))
				if pool.flowing():
					pool.whites[k + way] = 1.0  # it boils
				break
	water.surface = pool.surface(1 if pool.flowing() else CaveWater.STEP)
	return met


static func _dry(pool: WaterPool, k: int) -> void:
	pool.depths[k] = -TOUCH
	if not pool.roofs.is_empty():
		pool.roofs[k] = 0.0
		pool.downs[k] = 0.0
	if pool.flowing():
		pool.flows[k] = Vector2.ZERO


## The cells of the largest water that hangs together, 1 for each.
static func _largest(pool: WaterPool) -> PackedByteArray:
	var part := PackedInt32Array()
	part.resize(pool.depths.size())
	var best: int = 0
	var most: int = 0
	var parts: int = 0
	for first: int in part.size():
		if part[first] != 0 or pool.depths[first] <= 0.0:
			continue
		parts += 1
		part[first] = parts
		var queue := PackedInt32Array([first])
		var next: int = 0
		while next < queue.size():
			var k: int = queue[next]
			next += 1
			for way: int in [-1, 1, -pool.across, pool.across]:
				if k + way >= 0 and k + way < part.size() and part[k + way] == 0 and pool.depths[k + way] > 0.0:
					part[k + way] = parts
					queue.append(k + way)
		if queue.size() > most:
			most = queue.size()
			best = parts
	var kept := PackedByteArray()
	kept.resize(part.size())
	for k: int in part.size():
		kept[k] = int(best > 0 and part[k] == best)
	return kept


## Still lava round these places has a skin on it (WaterPool.opens: 1 hot, 0 cooled).
static func _cool(lava: CaveLava, met: Array[Vector4]) -> void:
	var pool: WaterPool = lava.pool
	if met.is_empty() or pool.flowing():
		return
	if pool.opens.is_empty():
		pool.opens.resize(pool.depths.size())
		pool.opens.fill(1.0)
	for k: int in pool.opens.size():
		var c: Vector2 = pool.middle(k % pool.across, floori(float(k) / pool.across))
		var near: float = INF
		for at: Vector4 in met:
			near = minf(near, c.distance_squared_to(Vector2(at.x, at.z)))
		pool.opens[k] = minf(pool.opens[k], smoothstep(COOLS.x, COOLS.y, sqrt(near)))


## How much the water scalds at a place, 0 to 1.
func scalds_at(at: Vector3) -> float:
	var most: float = 0.0
	for place: Vector3 in places:
		most = maxf(most, 1.0 - to_global(place).distance_to(at) / SCALDS)
	return most * most


## Server: whoever is in the water (`scald()` asks that).
func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	for body: Node in get_tree().get_nodes_in_group(&"players"):
		var share: float = scalds_at((body as Node3D).global_position)
		if share > 0.0 and body.has_method(&"scald"):
			body.call(&"scald", SCALD * share * delta)


func _init() -> void:
	thick = THICK
	pale = PALE
	tint = TINT


func _ready() -> void:
	super()
	add_to_group(GROUP)
	var loud: float = 0.0
	var heard := Vector3.ZERO
	for k: int in places.size():
		var share: float = sqrt(clampf(inverse_lerp(BY.x, BY.y, sizes[k]), 0.0, 1.0))
		var radii := Vector2(lerpf(WIDE.x, WIDE.y, share), lerpf(HIGH.x, HIGH.y, share) * 0.6)
		add_cloud(places[k], radii, share)
		loud += sizes[k]
		heard += places[k] * sizes[k]
	if DisplayServer.get_name() != "headless" and loud > 0.0:
		_sound(heard / loud, clampf(loud / 12.0, 0.2, 1.0))


func _sound(at: Vector3, loud: float) -> void:
	var hiss: AudioStreamWAV = load(HISS)
	hiss.loop_mode = AudioStreamWAV.LOOP_FORWARD
	hiss.loop_end = roundi(hiss.get_length() * hiss.mix_rate)
	var player := AudioStreamPlayer3D.new()
	player.stream = hiss
	player.bus = BUS
	player.volume_db = linear_to_db(loud) - 8.0
	player.unit_size = 5.0
	player.max_distance = HISS_REACH
	player.position = at + Vector3.UP
	add_child(player)
	player.play(randf() * hiss.get_length())
