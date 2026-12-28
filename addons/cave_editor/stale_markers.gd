@tool
extends RefCounted
## Keeps a fault of Godot's own path editor (4.7.2) from ending Godot. It
## draws every Path3D's markers again when a button of its toolbar is pressed, and keeps those the mouse was last
## over (a tangent's) although their scene is no longer the one open: there it asks a path outside the tree for the
## tree. So as such a button goes down, before it is pressed, the markers of paths that are gone are let go.
## Godot 4.8 has it mended (github.com/godotengine/godot/pull/125302); there this finds nothing to do.

## The path toolbar's buttons.
var _buttons: Array[Button] = []


func watch() -> void:
	for node: Node in EditorInterface.get_base_control().find_children("*", "Button", true, false):
		for one: Dictionary in node.get_signal_connection_list(&"pressed"):
			if str(one["callable"]).begins_with("Path3DEditorPlugin::"):
				_buttons.append(node)
				(node as Button).button_down.connect(let_go)
				break


## Is the path toolbar at Select Points, its first button?
func picks_points() -> bool:
	return not _buttons.is_empty() and is_instance_valid(_buttons[0]) and _buttons[0].is_visible_in_tree() and _buttons[0].button_pressed


func stop() -> void:
	for button: Button in _buttons:
		if is_instance_valid(button):
			button.button_down.disconnect(let_go)
	_buttons.clear()


## Lets the markers of paths that are gone go; returns how many times they were hooked to a button.
func let_go() -> int:
	var gone: int = 0
	for button: Button in _buttons:
		for one: Dictionary in button.get_signal_connection_list(&"pressed"):
			var called: Callable = one["callable"]
			var marker := called.get_object() as EditorNode3DGizmo
			if marker != null and (marker.get_node_3d() == null or not marker.get_node_3d().is_inside_tree()):
				button.pressed.disconnect(called)
				gone += 1
	return gone
