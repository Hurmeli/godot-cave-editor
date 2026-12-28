@tool
extends EditorInspectorPlugin
## The cave editor's part of the inspector: at the top of a CaveRoom's, the buttons that put a pillar, a
## channel or a shaft in it. They are the toolbar's (each turns its one there on and off), which are easily missed.
## At the top of a CavePassage's, the one that fits its ends to
## their rooms (CaveFit), and the one that has a river run down it; at the top of a CaveRiver's, the one that writes
## its heights out.

## The toolbar's buttons.
var tools: Array[Button] = []
## Fits a passage's ends to their rooms (cave_editor.gd).
var fit: Callable
## Has a river run down a passage; writes a river's heights out, or has them follow from its passage again.
var river: Callable
var levels: Callable


func _can_handle(object: Object) -> bool:
	return object is CavePassage or object is CaveRiver or (object is CaveRoom and not (object as CaveRoom).fill)


func _parse_begin(object: Object) -> void:
	if object is CavePassage:
		var button := Button.new()
		button.text = "Fit its ends to their rooms"
		button.tooltip_text = "Brings each end that is in a room, or near its wall, to the wall, the floors level; a built passage meets a built room squarely"
		button.pressed.connect(fit.bind(object))
		add_custom_control(button)
		var run := Button.new()
		run.text = "River down it"
		run.tooltip_text = "Water that runs from its higher end to its lower one; how high it stands follows from the passage's floor. If it has a river, that is selected"
		run.pressed.connect(river.bind(object))
		add_custom_control(run)
		return
	if object is CaveRiver:
		var write := Button.new()
		var follows: bool = (object as CaveRiver).levels.is_empty()
		write.text = "Write its levels out" if follows else "Levels by its passage again"
		write.tooltip_text = "Puts the height of the water at each of the passage's points into Levels, to be changed there by hand" if follows \
				else "Clears Levels: how high the water stands follows from the passage's floor and Depth again"
		write.pressed.connect(levels.bind(object))
		add_custom_control(write)
		return
	var box := VBoxContainer.new()
	var title := Label.new()
	title.text = "Add to this room, by clicks on its floor:"
	box.add_child(title)
	var row := HBoxContainer.new()
	for tool: Button in tools:
		var button := Button.new()
		button.text = tool.text
		button.tooltip_text = tool.tooltip_text
		button.toggle_mode = true
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.set_pressed_no_signal(tool.button_pressed)
		button.add_theme_color_override(&"font_pressed_color", CavePillar.PRESSED)
		button.toggled.connect(func(on: bool) -> void: tool.button_pressed = on)
		var follow: Callable = func(on: bool) -> void: button.set_pressed_no_signal(on)
		tool.toggled.connect(follow)
		button.tree_exiting.connect(func() -> void: tool.toggled.disconnect(follow))
		row.add_child(button)
	box.add_child(row)
	if not tools.is_empty():
		tools[0].tree_exiting.connect(box.queue_free)  # the plugin is being turned off
	add_custom_control(box)
