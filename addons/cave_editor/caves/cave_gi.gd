class_name CaveGi
extends Node3D
## Bounce light in a cave baked in cells, and its darkness. Under the CaveRock, on machines that draw.
##
## Shows the VoxelGI box (CaveGiBaker) whose column of cubes the camera is in: inside a box
## VoxelGI stands in for SDFGI, so the torch still lights the rock by bounce. A new box is
## loaded on a thread and shown a few frames before the old one is hidden (a frame with
## neither is a frame without bounce light).
##
## And turns the open-air light off underground: SDFGI lights cave rock as if it stood
## outside, where it scanned the place before the rock streamed in, and VoxelGI lets the
## sun through the rock's one-voxel shell. So the less sky the camera can see, the lower
## SDFGI's energy and the sun's and moon's indirect energy, down to nothing when it sees
## none and stands in a box. Rock beyond the box is then black, as it should be.
## Writes Game.debug_stats["cave gi"].

## Off (a try: box edges showed as light popping in, and the rock in a box was flat and too bright): no box is shown.
## SDFGI stays on underground and carries the torch's bounce as it did before; only what leaks is taken
## from it there, its sky light and the sun's and moon's indirect light.
const USE_BOXES: bool = false
## Seconds between choosing the box.
const UPDATE_INTERVAL: float = 0.2
## The box shown is kept until another is better by this many metres (CaveGiIndex.box_at).
const KEEP: float = 2.0
## Frames the old box stays shown with the new one.
const OVERLAP_FRAMES: int = 3
## Rays cast from the camera to see how much sky it has over it, their length, and how
## steeply the lowest rise (a level ray in a long hall finds no rock either).
const RAYS: int = 16
const RAY_LENGTH: float = 60.0
const RAY_LOWEST: float = 0.35
## Physics ticks between casting them.
const RAY_TICKS: int = 6
## The share of rays reaching the sky at which the open-air light is fully on.
const OPEN_FULL: float = 0.3
## Without boxes: the seconds the open-air light takes to fade all the way in or out
## (3 was too quick).
const FADE_SECONDS: float = 8.0
## How fast the open-air light fades in or out, a second.
const FADE_RATE: float = 1.0 if USE_BOXES else 1.0 / FADE_SECONDS

## The open-air light each CaveGi in the tree asks for (0 none, 1 all); the lowest is used.
static var _asked: Dictionary[int, float] = {}

var index: CaveGiIndex
## Box numbers whose bake is of the cubes as they are now (others are skipped).
var fresh: Dictionary[int, bool] = {}
## The box shown, or -1.
var shown: int = -1
## The box being loaded to be shown next, or -1.
var loading: int = -1
## The share of the camera's rays that reach the sky, 0 to 1.
var openness: float = 1.0
## The open-air light this cave asks for now, 0 to 1.
var open_light: float = 1.0

var _boxes: Array[VoxelGI] = []
var _retire: VoxelGI = null
var _retire_frames: int = 0
var _until_update: float = 0.0
var _ticks: int = 0
var _lights: Array[DirectionalLight3D] = []
var _until_lights: float = 0.0


## The boxes of an index whose keys match the cells as they are baked now.
static func fresh_boxes(gi: CaveGiIndex, cells: CaveCellIndex) -> Dictionary[int, bool]:
	var found: Dictionary[int, bool] = {}
	var keys: Dictionary[String, int] = {}
	for entry: Dictionary in CaveGiBaker.plan(cells):
		keys[entry["file"]] = entry["key"]
	for k: int in gi.size():
		if keys.get(gi.paths[k].get_file().get_basename(), 0) == gi.keys[k]:
			found[k] = true
	return found


## The share of the sky over the camera that is open, from which rays found rock.
static func openness_of(hits: Array[bool]) -> float:
	if hits.is_empty():
		return 1.0
	return float(hits.count(false)) / hits.size()


## The open-air light wanted: all of it outside a box, else by how open the sky is.
static func wanted_light(in_box: bool, open: float) -> float:
	return clampf(open / OPEN_FULL, 0.0, 1.0) if in_box else 1.0


## Ray directions spread over the sky, none lower than RAY_LOWEST (the sine of its rise).
static func ray_directions() -> PackedVector3Array:
	var found: PackedVector3Array = []
	for n: int in RAYS:
		var up: float = lerpf(RAY_LOWEST, 1.0, (n + 0.5) / RAYS)
		var turn: float = n * 2.399963  # the golden angle
		var across: float = sqrt(1.0 - up * up)
		found.append(Vector3(cos(turn) * across, up, sin(turn) * across))
	return found


func _ready() -> void:
	for n: int in 2:
		var box := VoxelGI.new()
		box.visible = false
		add_child(box)
		_boxes.append(box)


func _exit_tree() -> void:
	_asked.erase(get_instance_id())
	_apply()


func _physics_process(_delta: float) -> void:
	_ticks += 1
	if _ticks % RAY_TICKS != 0:
		return
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null:
		return
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var from: Vector3 = camera.global_position
	var hits: Array[bool] = []
	for way: Vector3 in ray_directions():
		var query := PhysicsRayQueryParameters3D.create(from, from + way * RAY_LENGTH, 1)  # world
		hits.append(not space.intersect_ray(query).is_empty())
	openness = openness_of(hits)


func _process(delta: float) -> void:
	if index == null:
		return
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null:
		return
	var at: Vector3 = to_local(camera.global_position)
	_until_update -= delta
	if _until_update <= 0.0:
		_until_update = UPDATE_INTERVAL
		if USE_BOXES:
			_choose(at)
	_finish_load()
	if _retire != null:
		_retire_frames -= 1
		if _retire_frames <= 0:
			_retire.visible = false
			_retire.data = null
			_retire = null
	var in_box: bool = shown >= 0 and index.inside_across(shown, at) >= 0.0
	if not USE_BOXES:
		in_box = index.box_at(at, -1, 0.0, fresh) >= 0  # under the grass, in the cave
	open_light = move_toward(open_light, wanted_light(in_box, openness), FADE_RATE * delta)
	_asked[get_instance_id()] = open_light
	_until_lights -= delta
	if _until_lights <= 0.0:
		_until_lights = 2.0
		_lights.assign(get_tree().root.find_children("*", "DirectionalLight3D", true, false))
	_apply()
	var game: Node = get_node_or_null(^"/root/Game")
	if game != null:
		game.debug_stats["cave gi"] = "box %s of %d, sky %d%%, open light %d%%" % [
				str(shown) if shown >= 0 else "none", index.size(), roundi(openness * 100.0), roundi(open_light * 100.0)]


func _choose(at: Vector3) -> void:
	var best: int = index.box_at(at, shown, KEEP, fresh) if not fresh.is_empty() else -1
	if best == shown or (best >= 0 and best == loading):
		return
	if best < 0:
		_show(-1, null)
		return
	loading = best
	ResourceLoader.load_threaded_request(index.paths[best], "VoxelGIData")


func _finish_load() -> void:
	if loading < 0:
		return
	var status: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(index.paths[loading])
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return
	var box: int = loading
	loading = -1
	if status != ResourceLoader.THREAD_LOAD_LOADED:
		push_error("CaveGi: failed to load %s" % index.paths[box])
		fresh.erase(box)
		return
	_show(box, ResourceLoader.load_threaded_get(index.paths[box]))


## Shows a box (or none): on the VoxelGI node not in use, the other hidden a few frames later.
func _show(box: int, data: VoxelGIData) -> void:
	var current: VoxelGI = _boxes[0] if _boxes[0].visible and _boxes[0] != _retire else _boxes[1]
	var next: VoxelGI = _boxes[1] if current == _boxes[0] else _boxes[0]
	if _retire != null and _retire != current:
		_retire.visible = false
		_retire.data = null
	_retire = current if current.visible else null
	_retire_frames = OVERLAP_FRAMES
	shown = box
	if box < 0:
		return
	next.size = index.boxes[box].size
	next.position = index.boxes[box].get_center()
	next.data = data
	next.visible = true


## Sets the open-air light: SDFGI's energy and the sun's and moon's indirect energy.
func _apply() -> void:
	if not is_inside_tree():
		return
	var light: float = 1.0
	for asked: float in _asked.values():
		light = minf(light, asked)
	var world: World3D = get_viewport().find_world_3d()
	var environment: Environment = world.environment if world != null else null
	if environment != null and USE_BOXES and not is_equal_approx(environment.sdfgi_energy, light):
		environment.sdfgi_energy = light
	if environment != null and not USE_BOXES and environment.sdfgi_read_sky_light != (light > 0.02):
		environment.sdfgi_read_sky_light = light > 0.02  # off once the fade is all the way down
	for sun: DirectionalLight3D in _lights:
		if is_instance_valid(sun) and not is_equal_approx(sun.light_indirect_energy, light):
			sun.light_indirect_energy = light
