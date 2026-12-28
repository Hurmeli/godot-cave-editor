class_name CaveBounce
extends CavePicture
## The light of a cave's own lamps (its crystals', its lava's) that its rock throws back: how much of it
## there is in the air of the whole cave, and from which side, a value every STEP metres. Worked out by
## the bake (CaveBounceBaker), read by the shaders of the rock and of bodies (bounce.gdshaderinc), and by
## creatures' eyes (LightLevel), on a server too. The engine's own bounced light (SDFGI) is left to what
## moves, a headlight and the sun: of a cave that streams in it sees little, and far off it goes through
## rock.

const KIND: StringName = &"cave_bounce"
## As far from a crystal as this it is known how far (metres), for the moss by it (bounce.gdshaderinc).
const CRYSTALS_KNOWN: float = 8.0
## Bytes a value in `light` and in `ways`.
const LIGHT_BYTES: int = 8
const WAY_BYTES: int = 4

## The light there from all sides (linear red, green and blue, in the energy of lamps) times the share of
## the value that is air, and that share; half floats.
@export var light: PackedByteArray = []
## Which side it comes from, as far as it comes from one: a vector no longer than 1, halved and put over
## 0.5, times that share; and last how near the nearest crystal is, 1 at it, 0 CRYSTALS_KNOWN from it, times
## that share too.
@export var ways: PackedByteArray = []

var _light: ImageTexture3D = null
var _ways: ImageTexture3D = null


## The light from all sides at a place in the cave's space; none in rock and outside.
func light_at(at: Vector3) -> Color:
	var n: int = LIGHT_BYTES * value_at(at)
	if n < 0:
		return Color.BLACK
	var air: float = light.decode_half(n + 6)
	return Color(light.decode_half(n), light.decode_half(n + 2), light.decode_half(n + 4)) / air if air > 0.0 else Color.BLACK


## How far the nearest crystal is from a place in the cave's space; CRYSTALS_KNOWN if further, or in rock.
func crystal_off(at: Vector3) -> float:
	var n: int = value_at(at)
	var air: float = light.decode_half(n * LIGHT_BYTES + 6) if n >= 0 else 0.0
	return CRYSTALS_KNOWN * (1.0 - ways[n * WAY_BYTES + 3] / 255.0 / air) if air > 0.0 else CRYSTALS_KNOWN


## The same light at a place in the world, in the caves that are loaded there.
static func light_in_world(at: Vector3) -> Color:
	var sum := Color.BLACK
	for cave: CaveBounce in _all.get(KIND, []):
		sum += cave.light_at(cave.global_transform.affine_inverse() * at)
	return sum


func _kind() -> StringName:
	return KIND


func _give() -> void:
	if _light == null:
		_light = _texture_of(light, Image.FORMAT_RGBAH, LIGHT_BYTES)
		_ways = _texture_of(ways, Image.FORMAT_RGBA8, WAY_BYTES)
	RenderingServer.global_shader_parameter_set(KIND, _light)
	RenderingServer.global_shader_parameter_set(&"cave_bounce_ways", _ways)
