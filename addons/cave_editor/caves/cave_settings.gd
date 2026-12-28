class_name CaveSettings
extends RefCounted
## What a project sets for its caves: Project Settings, "Cave Editor" (the plugin puts them there,
## register()). Without the plugin, or with nothing set, each is as in DEFAULTS.

## The folder of the cave scenes (CaveFiles) and the one their bakes are saved in, which need not be kept
## in version control: they can be baked again.
const CAVES := "cave_editor/folders/caves"
const BAKES := "cave_editor/folders/bakes"
## The level a cave scene opens in when it is run on its own (F6): it takes the cave from
## CaveRock.play_next. The plugin's own has a sky and somebody who walks. Empty: the cave runs as it is.
const PLAY_LEVEL := "cave_editor/play/level"
## Who the navmesh is for (metres). Caves baked before keep theirs until they are baked again.
const WALKER_RADIUS := "cave_editor/navigation/walker_radius"
const WALKER_HEIGHT := "cave_editor/navigation/walker_height"
## The shaders of the rock, and of rock with rooms and passages of materials of their own on it
## (CaveDressing): spatial ones made from cave_rock_base.gdshaderinc and cave_rock_look.gdshaderinc, as the
## plain ones are. A baked cave keeps the ones it was baked with.
const ROCK_SHADER := "cave_editor/look/rock_shader"
const DRESSED_SHADER := "cave_editor/look/dressed_shader"

const DEFAULTS: Dictionary[String, Variant] = {
	CAVES: "res://world/caves",
	BAKES: "res://world/generated/caves",
	PLAY_LEVEL: "res://addons/cave_editor/play/play_level.tscn",
	WALKER_RADIUS: 0.75,
	WALKER_HEIGHT: 1.5,
	ROCK_SHADER: "res://addons/cave_editor/caves/plain_rock.gdshader",
	DRESSED_SHADER: "res://addons/cave_editor/caves/plain_dressed.gdshader",
}
## How the project settings' window asks for them.
const HINTS: Dictionary[String, Array] = {
	CAVES: [PROPERTY_HINT_DIR, ""],
	BAKES: [PROPERTY_HINT_DIR, ""],
	PLAY_LEVEL: [PROPERTY_HINT_FILE, "*.tscn"],
	WALKER_RADIUS: [PROPERTY_HINT_RANGE, "0.1,5,0.05,suffix:m"],
	WALKER_HEIGHT: [PROPERTY_HINT_RANGE, "0.25,10,0.05,suffix:m"],
	ROCK_SHADER: [PROPERTY_HINT_FILE, "*.gdshader"],
	DRESSED_SHADER: [PROPERTY_HINT_FILE, "*.gdshader"],
}


static func of(setting: String) -> Variant:
	return ProjectSettings.get_setting(setting, DEFAULTS[setting])


## Shows them in the project settings' window. Those left as they are here are not saved.
static func register() -> void:
	for setting: String in DEFAULTS:
		if not ProjectSettings.has_setting(setting):
			ProjectSettings.set_setting(setting, DEFAULTS[setting])
		ProjectSettings.set_initial_value(setting, DEFAULTS[setting])
		ProjectSettings.set_as_basic(setting, true)
		ProjectSettings.add_property_info({"name": setting, "type": typeof(DEFAULTS[setting]),
				"hint": HINTS[setting][0], "hint_string": HINTS[setting][1]})
