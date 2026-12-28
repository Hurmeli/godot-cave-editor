extends CharacterBody3D
## Somebody who walks through a cave (play_level.tscn), to see how it is from inside: no game, and nothing
## asked of the project (the keys are read as they are, no input actions). It is in the group "players", which
## a cave's streamed cells, water, lava and steam look for.
##
##   mouse        look            W A S D / arrows   walk
##   Shift        run             Space              jump; up in water, or flying
##   L            lamp            Ctrl               down in water, or flying
##   F            fly, through rock too              R  back to the start
##   Esc          the mouse is free; a click takes it again

const WALKS: float = 3.5
const RUNS: float = 7.0
const FLIES: float = 9.0
const JUMPS: float = 5.0
const SWIMS: float = 2.2
const EYES: float = 1.65
const TURNS: float = 0.0022
## How fast it gets to the speed wanted (m/s in a second), on the ground and off it.
const GRIP := Vector2(40.0, 8.0)
## Steps up to this high are walked up (metres), looked for so far ahead.
const STEP: float = 0.45
const STEP_AHEAD: float = 0.3
## Water deeper than this carries it, with its eyes so far over the surface.
const FLOATS: float = 1.35
const EYES_OUT: float = 0.2
## Out of the water over an edge (Space against it), half a metre or so over the surface.
const HOPS: float = 6.2
## So many seconds in lava, and it is back at the start; scalding water takes from the same (health a second,
## CaveSteam.SCALD, of 100), which comes back by itself.
const BURNS: float = 1.2
const HEALS: float = 0.15

## Its feet's place at the start, and which way it looked (turned round the vertical).
var start := Vector3.ZERO
var start_turn: float = 0.0
var flying: bool = false
var lamp := SpotLight3D.new()
var camera := Camera3D.new()
## Told of what befell it.
signal told(what: String)

var _harm: float = 0.0
var _body := CollisionShape3D.new()


func _init() -> void:
	add_to_group(&"players")
	var round_body := CapsuleShape3D.new()
	round_body.radius = 0.35
	round_body.height = 1.8
	_body.shape = round_body
	_body.position.y = 0.9
	add_child(_body)
	camera.position.y = EYES
	camera.near = 0.05
	camera.far = 2000.0
	add_child(camera)
	lamp.position = Vector3(0.12, -0.1, 0.0)
	lamp.light_color = Color(1.0, 0.94, 0.84)
	lamp.light_energy = 4.0
	lamp.spot_range = 32.0
	lamp.spot_angle = 48.0
	lamp.spot_angle_attenuation = 1.6
	lamp.shadow_enabled = true
	camera.add_child(lamp)
	floor_max_angle = deg_to_rad(50.0)
	floor_snap_length = STEP


## Puts it at its start.
func restart() -> void:
	global_position = start
	velocity = Vector3.ZERO
	rotation.y = start_turn
	camera.rotation.x = 0.0
	_harm = 0.0
	get_tree().call_group(&"streamers", &"load_now")  # the rock there, before it falls through


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var moved: Vector2 = (event as InputEventMouseMotion).screen_relative
		rotation.y -= moved.x * TURNS
		camera.rotation.x = clampf(camera.rotation.x - moved.y * TURNS, -PI * 0.49, PI * 0.49)
	elif event is InputEventMouseButton and event.is_pressed():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventKey and event.is_pressed() and not event.is_echo():
		match (event as InputEventKey).physical_keycode:
			KEY_ESCAPE:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			KEY_L:
				lamp.visible = not lamp.visible
			KEY_F:
				flying = not flying
				_body.disabled = flying
				velocity = Vector3.ZERO
			KEY_R:
				restart()


func _physics_process(delta: float) -> void:
	_harm = maxf(_harm - HEALS * delta, 0.0)
	var way := Vector2(_held(KEY_D, KEY_RIGHT) - _held(KEY_A, KEY_LEFT), _held(KEY_S, KEY_DOWN) - _held(KEY_W, KEY_UP)).limit_length()
	var rises: float = _held(KEY_SPACE) - _held(KEY_CTRL)
	move(way, rises, _held(KEY_SHIFT) > 0.0, delta)


## One step of its way: `way` to its right and back (as a stick gives it), `rises` up or down.
func move(way: Vector2, rises: float, runs: bool, delta: float) -> void:
	if flying:
		global_position += (camera.global_basis * Vector3(way.x, 0.0, way.y) + Vector3.UP * rises) * FLIES * (3.0 if runs else 1.0) * delta
		return
	var wanted: Vector3 = global_basis * Vector3(way.x, 0.0, way.y) * (RUNS if runs else WALKS)
	var deep: float = CaveWaterBody.over(get_tree(), global_position)
	if deep > FLOATS - 0.1:
		_swim(wanted.limit_length(SWIMS), rises, deep, delta)
		return
	if deep > 0.0:
		wanted *= lerpf(1.0, 0.5, deep / FLOATS)
	if CaveLava.over(get_tree(), global_position) > 0.0:
		wanted *= 0.2
	var grip: float = (GRIP.x if is_on_floor() else GRIP.y) * delta
	velocity = Vector3(move_toward(velocity.x, wanted.x, grip), velocity.y, move_toward(velocity.z, wanted.z, grip))
	if is_on_floor():
		if rises > 0.0:
			velocity.y = JUMPS
		else:
			_step_up(delta)
	else:
		velocity.y -= 9.8 * delta
	move_and_slide()


## Afloat with its eyes out of the water, or where it is sent; the current takes it along.
func _swim(wanted: Vector3, rises: float, deep: float, delta: float) -> void:
	var to: Vector3 = wanted + CaveWaterBody.current(get_tree(), global_position)
	var under: float = deep - (EYES - EYES_OUT)
	if rises != 0.0 and (rises < 0.0 or under > 0.0):
		to.y = rises * SWIMS
	elif under < 1.0:  # near the surface: up to it
		to.y = clampf(under * 3.0, -SWIMS, SWIMS)
	velocity = velocity.move_toward(to, 9.0 * delta)
	if rises > 0.0 and under < 0.1 and is_on_wall():
		velocity.y = HOPS
	move_and_slide()


## Up a low step in its way.
func _step_up(delta: float) -> void:
	var on := Vector3(velocity.x, 0.0, velocity.z)
	if on.length() < 0.2 or not test_move(global_transform, on * delta):
		return
	var ahead: Vector3 = on.normalized() * maxf(on.length() * delta, STEP_AHEAD)
	if test_move(global_transform, Vector3.UP * STEP) or test_move(global_transform.translated(Vector3.UP * STEP), ahead):
		return
	var lands := KinematicCollision3D.new()
	if test_move(global_transform.translated(Vector3.UP * STEP + ahead), Vector3.DOWN * STEP, lands) \
			and lands.get_angle() < floor_max_angle:
		var rise: float = STEP - lands.get_travel().length()
		if rise > 0.01:
			global_position += Vector3.UP * rise + on * delta


## Lava asks this of whoever is in it (CaveLava), steam of whoever is in boiling water (CaveSteam).
func burn(delta: float) -> void:
	_hurt(delta / BURNS, "Burned in the lava")


func scald(health: float) -> void:
	_hurt(health / 100.0, "Scalded: water boils where it meets lava")


func _hurt(share: float, how: String) -> void:
	if flying:
		return
	_harm += share
	if _harm >= 1.0:
		restart()
		told.emit("%s. Back at the start." % how)


func _held(key: Key, other: Key = KEY_NONE) -> float:
	return 1.0 if Input.is_physical_key_pressed(key) or (other != KEY_NONE and Input.is_physical_key_pressed(other)) else 0.0
