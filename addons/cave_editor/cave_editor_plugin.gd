@tool
extends EditorPlugin
## Turns the cave editor on (cave_editor.gd) and hands on to it what Godot asks of a plugin.
##
## Its shaders use settings of the whole project (Project Settings, Shader Globals) and do not compile
## without them. In a project that has not had it before they are added here, before anything that needs them
## is loaded: so nothing of the caves may be named in this script, not even as a type.

## The settings its shaders need: what is in project.godot of each. They stay when it is turned off, as
## caves that are baked need them too.
const SHADER_GLOBALS: Dictionary[String, Dictionary] = {
	"cave_daylight": {"type": "sampler3D", "value": ""},
	"cave_daylight_place": {"type": "transform", "value": Transform3D.IDENTITY},
	"cave_daylight_on": {"type": "bool", "value": false},
	"cave_sunless": {"type": "float", "value": 0.0},
	"cave_bounce": {"type": "sampler3D", "value": ""},
	"cave_bounce_ways": {"type": "sampler3D", "value": ""},
	"cave_bounce_place": {"type": "transform", "value": Transform3D.IDENTITY},
	"cave_bounce_on": {"type": "bool", "value": false},
	"cave_earth": {"type": "sampler3D", "value": ""},
	"cave_earth_place": {"type": "transform", "value": Transform3D.IDENTITY},
	"cave_earth_on": {"type": "bool", "value": false},
	"debug_surface": {"type": "int", "value": 0},
	"debug_lava": {"type": "int", "value": 0},
	"debug_lava_texture": {"type": "sampler2D", "value": ""},
	"debug_lava_packed": {"type": "sampler2D", "value": ""},
	"debug_crystal": {"type": "int", "value": 0},
	"debug_crystal_texture": {"type": "sampler2D", "value": ""},
	"debug_crystal_packed": {"type": "sampler2D", "value": ""},
}
const TYPES: Dictionary[String, RenderingServer.GlobalShaderParameterType] = {
	"bool": RenderingServer.GLOBAL_VAR_TYPE_BOOL,
	"int": RenderingServer.GLOBAL_VAR_TYPE_INT,
	"float": RenderingServer.GLOBAL_VAR_TYPE_FLOAT,
	"transform": RenderingServer.GLOBAL_VAR_TYPE_TRANSFORM,
	"sampler2D": RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D,
	"sampler3D": RenderingServer.GLOBAL_VAR_TYPE_SAMPLER3D,
}

## The editor itself; made after the settings are there.
var _editor: Node


func _enter_tree() -> void:
	if add_shader_globals() > 0:
		ProjectSettings.save()
	_editor = (load((get_script() as Script).resource_path.get_base_dir() + "/cave_editor.gd") as GDScript).new()
	_editor.set(&"plugin", self)
	add_child(_editor)


func _exit_tree() -> void:
	if _editor != null:
		_editor.queue_free()
		_editor = null


## Adds the ones the project does not have, and says how many.
static func add_shader_globals() -> int:
	var added: int = 0
	for named: String in SHADER_GLOBALS:
		if ProjectSettings.has_setting("shader_globals/" + named):
			continue
		var one: Dictionary = SHADER_GLOBALS[named]
		ProjectSettings.set_setting("shader_globals/" + named, one)
		RenderingServer.global_shader_parameter_add(named, TYPES[one["type"]], null if one["value"] is String else one["value"])
		added += 1
	return added


func _handles(object: Object) -> bool:
	return _editor != null and _editor.call(&"handles", object)


func _edit(object: Object) -> void:
	if _editor != null:
		_editor.call(&"edit", object)


func _make_visible(visible: bool) -> void:
	if _editor != null:
		_editor.call(&"make_visible", visible)


func _forward_3d_draw_over_viewport(overlay: Control) -> void:
	_editor.call(&"forward_3d_draw_over_viewport", overlay)


func _forward_3d_force_draw_over_viewport(overlay: Control) -> void:
	_editor.call(&"forward_3d_force_draw_over_viewport", overlay)


func _forward_3d_gui_input(camera: Camera3D, event: InputEvent) -> int:
	return _editor.call(&"forward_3d_gui_input", camera, event)
