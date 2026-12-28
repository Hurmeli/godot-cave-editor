@tool
extends Node
## The cave editor: paints air into a CavePaint (caves/)
## in the 3D view.
##
## Select a CavePaint and turn on Paint in the 3D view's toolbar. Then:
##   left drag            paint air from Floor up Height metres, with the tag picked
##   shift + left drag    put rock back over the same heights
##   page up / page down  Floor up or down a step (a yellow grid shows it, and the
##                        painted floors at that height are yellow)
##   hold G, move mouse   Floor up (mouse forward) or down, a step per STEP_PIXELS
##   hold G, click        Floor to the floor of the block clicked
##   hold C / X, move     Hide above / Hide below up or down (and turns it on)
##   [ / ]                brush smaller or larger (square, in columns)
## The painting is drawn as its faces where air meets rock, with the blocks round the
## brush drawn whole. Hide above / Hide below leave out painted air over / under a height
## (the editor's view only; the bake takes all of it).
## "To surface" paints up through the grass instead (an entrance, a skylight). The roof
## the brush makes is shown; it and the brush turn red when it would leave too little rock
## under the grass (CavePaint.HIGHEST_ROOF). Bake warns if the cave has no way in, if
## the painting changed since Detail was pressed, and about its layout (CaveLayoutCheck.quick;
## the CaveRock's Check layout button adds thin rock). A cave entered only from other caves
## needs a Marker3D named Start (CaveRock.starts) where the player and the checks begin.
## While Paint is on, the baked rock is hidden (CaveRock.show_bake hides it for good).
## Detail adds stones and fallen blocks and writes the cave's map (CavePaint.make_detail);
## Bake bakes the CaveRock it is in. Every stroke is one undo step (Ctrl+Z).
##
## Joining caves: select a CaveRock (a scene of its own that the caves are placed in) and
## a bar shows its open ports (CaveRock.ports, drawn green) and Join cave, which lists the
## caves with a port of about the same size (CaveFiles.joinable) and places the one picked
## so its port meets the chosen one, facing it (CaveRock.port_placement). With no port it
## is Add cave: any drawn cave, at the origin. The caves placed are baked together with the
## CaveRock they are in (CaveRock.is_part). One undo step.
##
## Handles (cave_handles.gd, drawn by this plugin over the 3D view, not a gizmo): a
## selected CavePassage has two at each curve point (width out to the side, height on
## top); a selected CaveRoom one on each side of its outline's box (stretch), one on top
## (height) and, domed, one for the wall height. Clicks anywhere else go to Godot's own
## path editor.
##
## Picking (CavePick): in a cave's scene a click in the 3D view picks the room, passage or pillar
## under the mouse as it is drawn, if Godot finds nothing of its own there; a click again in the
## same place picks the one behind it. The one a click would pick is lit, with its name.
##
## Room and Passage (in the toolbar while a cave is open; cave_adder.gd): with Room on, a click puts a new room there, as
## deep as the one selected, and picks it. With Passage on, clicks draw one point by point: from a room, or from the ground
## for a way in; a click in a room or on a passage ends it there, Esc anywhere. One undo step a click.
##
## Pillars (the button in the toolbar and in the inspector, cave_inspector.gd, with a CaveRoom
## selected): while it is on (the 3D view says so; Esc ends it), each click on the
## room's floor leaves a pillar of rock standing there (CavePillar, a child of the room), no two
## alike. One undo step each. A click on one that is there picks it instead. Move, turn and size one with Godot's tools and the inspector.
##
## Channel (beside it): while it is on, clicks on the room's floor draw a bed cut into it
## (CaveChannel, a child of the room), point by point, from where water came in to where it left;
## the points clicked are ringed. One undo step a point. Turn the button off when done; on again
## begins another. Its curve is edited like any other.
##
## Shaft (beside it): while it is on, each click on the room's floor has a shaft go up from the
## roof over it: a CavePassage like any other, a child of the room, to be drawn on from there.
##
## Water (beside it; cave_waters.gd): while it is on, a press on the room's floor puts a CaveWater there, and pulling
## up or down sets how high it stands before the button is let go; a press where there is water pulls that. How far
## it reaches is shown at once (CaveWaterView), and how deep and large it is written by it, as by any water selected.
##
## River (in the toolbar and the inspector, with a CavePassage selected): a CaveRiver down it, from its higher end; how
## high the water stands follows from the passage. For one that is there already it picks that.
##
## A selected CavePassage is drawn faint with a ring at each curve point, and a selected
## CaveRoom faint, so Godot's own curve handles show; they are edited with them (editing).
##
## Grid (cave_grid.gd): while it is on, what the mouse drags or puts down, points, rooms, passages,
## pillars, handles, goes by steps of so many metres; a patch of it is drawn round the shape selected.
##
## Fit ends (beside it; cave_fitter.gd, CaveFit): while it is on, a passage's end let go of in a room, or by
## its wall, is brought to the wall, the floors level; an end that fits stays so when either is changed. For ends
## drawn before there is a button in the passage's inspector.
##
## Live layout check (cave_live_check.gd): while a drawn cave is the edited scene, the
## quick layout check (CaveLayoutCheck.quick) runs a moment after its shapes stop
## changing. The 3D view's toolbar shows the count (the list in its tooltip; click it to
## print the list to the Output panel; untick to turn it off), and numbered rings mark the
## places in the 3D view while the CaveRock or one of its shapes is selected.

## The plugin itself (cave_editor_plugin.gd): Godot calls that, and it hands the calls on to this.
var plugin: EditorPlugin

var _paint: CavePaint
var _bar: HBoxContainer
var _active: Button
var _floor: SpinBox
var _height: SpinBox
var _brush: SpinBox
var _tag: OptionButton
var _surface: CheckBox
var _roof: Label
var _hide_above: CheckBox
var _above: SpinBox
var _hide_below: CheckBox
var _below: SpinBox
## The height a held key moves with the mouse (&"floor", &"above", &"below" or none), and
## the mouse movement not yet turned into a step.
var _held: StringName = &""
var _drag: float = 0.0

## Mouse movement, in pixels, for one step of a held height key.
const STEP_PIXELS: float = 12.0
## Keys held to move a height with the mouse.
const HELD_KEYS: Dictionary[Key, StringName] = {KEY_G: &"floor", KEY_C: &"above", KEY_X: &"below"}
## The passages and rooms drawn as being edited (the ones selected).
var _editing: Array[Node] = []
## The handles on a selected passage or room (cave_handles.gd).
var _shape_handles: RefCounted
## The join bar, for a selected CaveRock.
var _join_bar: HBoxContainer
var _join_rock: CaveRock
var _join_ports: OptionButton
var _join_button: Button
var _join_menu: PopupMenu
var _ports: Array[Dictionary] = []
var _choices: Array[Dictionary] = []
## The room bar, for a selected CaveRoom: puts pillars in it, draws channels in its floor and has
## shafts go up from its roof.
var _room_bar: HBoxContainer
var _room: CaveRoom
var _pillars: Button
var _channels: Button
var _shafts: Button
var _water: Button
## The buttons that add a room and a passage, and what they do (cave_adder.gd).
var _add_room: Button
var _add_passage: Button
var _adder: RefCounted
## The waters of the cave (cave_waters.gd), and the bar for a selected CavePassage.
var _waters: RefCounted
var _passage_bar: HBoxContainer
## The channel being drawn (null for none yet).
var _channel: CaveChannel
var _rng := RandomNumberGenerator.new()
## Picking with the mouse: where the button went down (INF: not a click), what was selected then, what
## the last click picked and where; what the mouse is over (lit), and what it lies on.
const CLICK_PIXELS: float = 5.0
const GIZMO_PIXELS: float = 90.0
## Round the middle of Godot's move tool its rings reach so far, and its arrows begin; so near a point of the curve is on it.
const RINGS: float = 110.0
const ON_POINT: float = 7.0
## The button went down on a point of the curve that we picked: Godot is told nothing till it is up.
var _took_point: bool = false
const LIT := Color(1.0, 0.95, 0.5, 0.35)
const LOOK_SECONDS: float = 0.08
var _pressed_at := Vector2.INF
var _selected_then: Array[Node] = []
var _points_then: int = 0
var _picked: Node3D
var _picked_at := Vector2.INF
var _over: Node3D
var _lit: StandardMaterial3D
var _mouse := Vector2.INF
var _mouse_camera: Camera3D
var _looked_from := Transform3D()
var _until_look: float = 0.0
var _moved: bool = false
## The event last seen: Godot hands us each one twice while something of ours is selected.
var _event: InputEvent
var _event_answer: int = EditorPlugin.AFTER_GUI_INPUT_PASS
var _inspector: EditorInspectorPlugin
## Against a crash of Godot's path editor (stale_markers.gd); it knows that one's buttons.
var _stale_markers: RefCounted
## Snap to grid (cave_grid.gd) and its toolbar; both kept for the project by the editor.
var _grid: RefCounted
var _grid_bar: HBoxContainer
var _grid_on: CheckBox
var _grid_step: OptionButton
## Fitting passages' ends to their rooms (cave_fitter.gd) and its switch.
var _fitter: RefCounted
var _fit_on: CheckBox
## The live layout check (cave_live_check.gd), its toolbar and the timer that polls it.
var _live: RefCounted
var _live_bar: HBoxContainer
var _live_on: CheckBox
var _live_status: Button
var _live_timer: Timer
## While a stroke is under way: the columns as they were before it, and whether it erases.
var _before: Dictionary = {}
var _stroking: bool = false
var _erasing: bool = false


func _enter_tree() -> void:
	CaveSettings.register()
	_bar = HBoxContainer.new()
	_active = Button.new()
	_active.text = "Paint"
	_active.toggle_mode = true
	_active.tooltip_text = "Paint air into the CavePaint with the mouse (shift: put rock back)"
	_active.toggled.connect(func(_on: bool) -> void:
		_held = &""
		_show_level())
	_bar.add_child(_active)
	_floor = _spin("Floor", -200.0, 20.0, 0.5, -7.0, "Height of the floor painted on, metres (page up / page down)")
	_floor.value_changed.connect(func(_value: float) -> void:
		_show_roof()
		_show_level())
	_height = _spin("Height", 0.5, 60.0, 0.5, 4.0, "Air painted above the floor, metres")
	_height.value_changed.connect(func(_value: float) -> void: _show_roof())
	_roof = Label.new()
	_roof.tooltip_text = "Where the roof will be. Red: too close under the grass (keep it at %.1f m or lower)" \
			% CavePaint.HIGHEST_ROOF
	_bar.add_child(_roof)
	_hide_above = _check("Hide above", "Leave out painted air above this height (editor view only; C + mouse)")
	_above = _spin("", -200.0, 20.0, 0.5, 0.0, "Hide painted air above this height, metres (hold C, move the mouse)")
	_hide_below = _check("Hide below", "Leave out painted air below this height (editor view only; X + mouse)")
	_below = _spin("", -200.0, 20.0, 0.5, -20.0, "Hide painted air below this height, metres (hold X, move the mouse)")
	for control: Range in [_above, _below]:
		control.value_changed.connect(func(_value: float) -> void: _show_level())
	_brush = _spin("Brush", 1.0, 9.0, 1.0, 1.0, "Brush width in columns ([ and ])")
	_tag = OptionButton.new()
	for tag_name: String in CavePaint.TAG_NAMES:
		_tag.add_item(tag_name)
	_tag.tooltip_text = "What the painted air is for: the detail put there"
	_bar.add_child(_tag)
	_surface = CheckBox.new()
	_surface.text = "To surface"
	_surface.tooltip_text = "Paint up through the grass: an entrance or a skylight"
	_surface.toggled.connect(func(_on: bool) -> void: _show_roof())
	_bar.add_child(_surface)
	_show_roof()
	var detail := Button.new()
	detail.text = "Detail"
	detail.tooltip_text = "Add stones and fallen blocks, and write the cave's map"
	detail.pressed.connect(_detail)
	_bar.add_child(detail)
	var bake := Button.new()
	bake.text = "Bake"
	bake.tooltip_text = "Bake the CaveRock this CavePaint is in"
	bake.pressed.connect(_bake)
	_bar.add_child(bake)
	_bar.hide()
	plugin.add_control_to_container(EditorPlugin.CONTAINER_SPATIAL_EDITOR_MENU, _bar)
	_join_bar = HBoxContainer.new()
	var ports_label := Label.new()
	ports_label.text = "Port"
	_join_bar.add_child(ports_label)
	_join_ports = OptionButton.new()
	_join_ports.tooltip_text = "The open passage end (drawn green) to join another cave to"
	_join_bar.add_child(_join_ports)
	_join_button = Button.new()
	_join_button.text = "Join cave"
	_join_button.pressed.connect(_show_choices)
	_join_bar.add_child(_join_button)
	_join_menu = PopupMenu.new()
	_join_menu.id_pressed.connect(_join)
	_join_bar.add_child(_join_menu)
	_join_bar.hide()
	plugin.add_control_to_container(EditorPlugin.CONTAINER_SPATIAL_EDITOR_MENU, _join_bar)
	_room_bar = HBoxContainer.new()
	var one_of := ButtonGroup.new()
	one_of.allow_unpress = true
	_pillars = _room_tool("Pillars", one_of,
			"Click on the room's floor to leave a pillar of rock standing there (floor to roof, no two alike), or on a pillar to pick it")
	_channels = _room_tool("Channel", one_of,
			"Click along the room's floor, from where water came in to where it left, to cut a bed there; turn it off when done")
	_channels.toggled.connect(func(_on: bool) -> void:
		_channel = null
		update_overlays())
	_shafts = _room_tool("Shaft", one_of,
			"Click on the room's floor: a passage goes straight up from the roof over it, no two alike (turn the button off and select it to draw it further)")
	_water = _room_tool("Water", one_of,
			"Press on the room's floor and pull up: water stands there that high (tick Lava in its inspector for lava). Press where there is water to change its height")
	_waters = preload("res://addons/cave_editor/cave_waters.gd").new(plugin.get_undo_redo())
	_room_bar.hide()
	plugin.add_control_to_container(EditorPlugin.CONTAINER_SPATIAL_EDITOR_MENU, _room_bar)
	_passage_bar = HBoxContainer.new()
	var river := Button.new()
	river.text = "River"
	river.tooltip_text = "A river down this passage, from its higher end; how high the water stands follows from the passage's floor. If it has one, that is selected"
	river.pressed.connect(func() -> void:
		if not _editing.is_empty() and _editing[0] is CavePassage:
			_put_river(_editing[0] as CavePassage))
	_passage_bar.add_child(river)
	_passage_bar.hide()
	plugin.add_control_to_container(EditorPlugin.CONTAINER_SPATIAL_EDITOR_MENU, _passage_bar)
	_rng.randomize()
	_lit = CaveField.preview_material(LIT)
	_lit.no_depth_test = true
	plugin.set_input_event_forwarding_always_enabled()
	plugin.set_force_draw_over_forwarding_enabled()
	_inspector = preload("res://addons/cave_editor/cave_inspector.gd").new()
	_inspector.set(&"tools", [_pillars, _channels, _shafts, _water] as Array[Button])
	_inspector.set(&"river", _put_river)
	_inspector.set(&"levels", _write_levels)
	plugin.add_inspector_plugin(_inspector)
	EditorInterface.get_selection().selection_changed.connect(_show_selected_shapes)
	_shape_handles = preload("res://addons/cave_editor/cave_handles.gd").new(plugin.get_undo_redo())
	_shape_handles.scale = EditorInterface.get_editor_scale()
	_stale_markers = preload("res://addons/cave_editor/stale_markers.gd").new()
	_stale_markers.watch.call_deferred()  # Godot's own toolbars are there by then
	_grid = preload("res://addons/cave_editor/cave_grid.gd").new(plugin.get_undo_redo())
	_grid_bar = HBoxContainer.new()
	_add_room = _tool("Room", one_of, "Click in the 3D view to put a new room there, as deep as the one selected")
	_grid_bar.add_child(_add_room)
	_add_passage = _tool("Passage", one_of,
			"Click in the 3D view along a new passage: from a room, or from the ground for a way in. A click in a room or on a passage ends it there, Esc anywhere")
	_add_passage.toggled.connect(func(_on: bool) -> void:
		var drawn: CavePassage = _adder.clear()
		if drawn != null:
			_pick.call_deferred(drawn))
	_grid_bar.add_child(_add_passage)
	_grid_on = CheckBox.new()
	_grid_on.text = "Grid"
	_grid_on.tooltip_text = "What you drag or put down goes by steps of so many metres: points, rooms, passages, pillars, sides. Widths and heights too, by a metre at most"
	_grid_bar.add_child(_grid_on)
	_grid_step = OptionButton.new()
	_grid_step.tooltip_text = "The grid's step"
	_grid_step.fit_to_longest_item = false  # the 3D view's toolbar is long as it is
	for by: float in _grid.STEPS:
		_grid_step.add_item("%s m" % str(by).trim_suffix(".0"))
	_grid_bar.add_child(_grid_step)
	var kept: Array = EditorInterface.get_editor_settings().get_project_metadata("cave_editor", "grid", [false, 1.0])
	_grid_on.button_pressed = kept[0]
	_grid_step.selected = maxi(_grid.STEPS.find(kept[1]), 0)
	_set_grid()
	_grid_on.toggled.connect(func(_on: bool) -> void: _set_grid())
	_grid_step.item_selected.connect(func(_which: int) -> void: _set_grid())
	_fitter = preload("res://addons/cave_editor/cave_fitter.gd").new(plugin.get_undo_redo())
	_fit_on = CheckBox.new()
	_fit_on.text = "Fit ends"
	_fit_on.tooltip_text = "A passage's end you let go of in a room, or near its wall, is brought to the wall with the floors level; built ones meet squarely. Ends that fit stay so when you change the room"
	_fit_on.button_pressed = EditorInterface.get_editor_settings().get_project_metadata("cave_editor", "fit", true)
	_fitter.on = _fit_on.button_pressed
	_fit_on.toggled.connect(func(on: bool) -> void:
		_fitter.on = on
		EditorInterface.get_editor_settings().set_project_metadata("cave_editor", "fit", on))
	_grid_bar.add_child(_fit_on)
	_adder = preload("res://addons/cave_editor/cave_adder.gd").new(plugin.get_undo_redo(), _fitter, _grid)
	_inspector.set(&"fit", _fit)
	_grid_bar.hide()
	plugin.add_control_to_container(EditorPlugin.CONTAINER_SPATIAL_EDITOR_MENU, _grid_bar)
	_live = preload("res://addons/cave_editor/cave_live_check.gd").new()
	_live_bar = HBoxContainer.new()
	_live_on = CheckBox.new()
	_live_on.button_pressed = true
	_live_on.tooltip_text = "Check the drawn cave's layout a moment after each change (CaveLayoutCheck: slopes, widths, joins, reach; not thin rock)"
	_live_on.toggled.connect(func(_on: bool) -> void: _live_tick())
	_live_bar.add_child(_live_on)
	_live_status = Button.new()
	_live_status.flat = true
	_live_status.pressed.connect(_print_live)
	_live_bar.add_child(_live_status)
	_live_bar.hide()
	plugin.add_control_to_container(EditorPlugin.CONTAINER_SPATIAL_EDITOR_MENU, _live_bar)
	_live_timer = Timer.new()
	_live_timer.wait_time = 0.25
	_live_timer.timeout.connect(_live_tick)
	add_child(_live_timer)
	_live_timer.start()


func _exit_tree() -> void:
	_light(null)
	plugin.remove_inspector_plugin(_inspector)
	EditorInterface.get_selection().selection_changed.disconnect(_show_selected_shapes)
	_live_timer.queue_free()
	plugin.remove_control_from_container(EditorPlugin.CONTAINER_SPATIAL_EDITOR_MENU, _live_bar)
	_live_bar.queue_free()
	_live = null
	_editing.clear()
	_grid.watch([] as Array[Node])
	plugin.remove_control_from_container(EditorPlugin.CONTAINER_SPATIAL_EDITOR_MENU, _grid_bar)
	_grid_bar.queue_free()
	plugin.remove_control_from_container(EditorPlugin.CONTAINER_SPATIAL_EDITOR_MENU, _room_bar)
	_room_bar.queue_free()
	plugin.remove_control_from_container(EditorPlugin.CONTAINER_SPATIAL_EDITOR_MENU, _passage_bar)
	_passage_bar.queue_free()
	plugin.remove_control_from_container(EditorPlugin.CONTAINER_SPATIAL_EDITOR_MENU, _join_bar)
	_join_bar.queue_free()
	_shape_handles = null
	_stale_markers.stop()
	plugin.remove_control_from_container(EditorPlugin.CONTAINER_SPATIAL_EDITOR_MENU, _bar)
	_bar.queue_free()


## Fits a passage's ends (the button in its inspector).
func _fit(passage: CavePassage) -> void:
	var rock: CaveRock = passage._rock()
	var said: String = _fitter.fit(rock, passage, _grid.now()) if rock != null else "%s is in no cave" % passage.name
	if said != "":
		EditorInterface.get_editor_toaster().push_toast(said)


func _set_grid() -> void:
	_grid.on = _grid_on.button_pressed
	_grid.step = _grid.STEPS[_grid_step.selected]
	_shape_handles.step = _grid.now()
	EditorInterface.get_editor_settings().set_project_metadata("cave_editor", "grid", [_grid.on, _grid.step])
	update_overlays()


## Has the 3D view's overlays drawn again.
func update_overlays() -> void:
	plugin.update_overlays()


## Marks the selected passages and rooms as being edited, and the others not.
func _show_selected_shapes() -> void:
	for shape: Node in _editing:
		if is_instance_valid(shape):
			shape.set(&"editing", false)
	_editing.clear()
	var selected: Array[Node] = EditorInterface.get_selection().get_selected_nodes()
	for node: Node in selected:
		if node is CavePassage or node is CaveRoom:
			node.set(&"editing", true)
			_editing.append(node)
	_grid.watch(_editing)
	var room: CaveRoom = selected[0] as CaveRoom if selected.size() == 1 else null
	if room != _room:
		_pillars.button_pressed = false
		_channels.button_pressed = false
		_shafts.button_pressed = false
		_water.button_pressed = false
	_room = room
	_room_bar.visible = _room != null and not _room.fill
	_passage_bar.visible = selected.size() == 1 and selected[0] is CavePassage
	_join_rock = selected[0] as CaveRock if selected.size() == 1 else null
	if _join_rock != null and _join_rock.is_part():
		_join_rock = null
	_join_bar.visible = _join_rock != null
	if _join_rock != null:
		_list_ports()


## Fills the port list with the selected CaveRock's open ports.
func _list_ports() -> void:
	_ports = _join_rock.ports()
	_join_ports.clear()
	for port: Dictionary in _ports:
		var at: Vector3 = port["position"]
		_join_ports.add_item("%s %s, %.1f x %.1f m at (%.0f, %.0f, %.0f)" % [port["passage"],
				"start" if port["end"] == 0 else "end", port["width"], port["height"], at.x, at.y, at.z])
	_join_ports.visible = not _ports.is_empty()
	_join_button.text = "Join cave" if not _ports.is_empty() else "Add cave"
	_join_button.tooltip_text = "Place a cave with a port of about this size so its port meets this one" \
			if not _ports.is_empty() else "Place a drawn cave at this CaveRock's origin (it has no open port to join at)"


## Lists the caves that can be placed: with a fitting port, or (no port) every drawn one.
func _show_choices() -> void:
	if _join_rock == null or not is_instance_valid(_join_rock):
		return
	_list_ports()
	_choices.clear()
	_join_menu.clear()
	var own: String = EditorInterface.get_edited_scene_root().scene_file_path
	if _ports.is_empty():
		for path: String in CaveFiles.drawn(own):
			_choices.append({"path": path, "name": path.get_file().get_basename()})
	else:
		var target: Dictionary = _ports[maxi(_join_ports.selected, 0)]
		_choices = CaveFiles.joinable(target["width"], target["height"], own)
	for n: int in _choices.size():
		var choice: Dictionary = _choices[n]
		var label: String = choice["name"]
		if choice.has("port"):
			var port: Dictionary = choice["port"]
			label += "  (%s %s, %.1f x %.1f m)" % [port["passage"], "start" if port["end"] == 0 else "end",
					port["width"], port["height"]]
		_join_menu.add_item(label, n)
	if _choices.is_empty():
		_join_menu.add_item("No cave has a port of about this size" if not _ports.is_empty() else "No drawn caves", -1)
		_join_menu.set_item_disabled(0, true)
	_join_menu.position = Vector2i(_join_button.get_screen_position() + Vector2(0, _join_button.size.y))
	_join_menu.reset_size()
	_join_menu.popup()


## Places the cave picked, one undo step.
func _join(id: int) -> void:
	if id < 0 or id >= _choices.size() or _join_rock == null or not is_instance_valid(_join_rock):
		return
	var choice: Dictionary = _choices[id]
	var cave := (load(choice["path"]) as PackedScene).instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE) as Node3D
	cave.name = choice["name"]
	if choice.has("port"):
		cave.transform = CaveRock.port_placement(_ports[maxi(_join_ports.selected, 0)], choice["port"])
	var root: Node = EditorInterface.get_edited_scene_root()
	var undo: EditorUndoRedoManager = plugin.get_undo_redo()
	undo.create_action("Join cave %s" % choice["name"])
	undo.add_do_method(_join_rock, &"add_child", cave, true)
	undo.add_do_method(cave, &"set_owner", root)
	undo.add_do_reference(cave)
	undo.add_undo_method(_join_rock, &"remove_child", cave)
	undo.add_do_method(self, &"_refresh_joined")
	undo.add_undo_method(self, &"_refresh_joined")
	undo.commit_action()


## After a join: the ports have changed, so the passages' port marks and the list.
func _refresh_joined() -> void:
	if _join_rock == null or not is_instance_valid(_join_rock):
		return
	for passage: Node in _join_rock.find_children("*", "CavePassage", true, false):
		(passage as CavePassage).refresh()
	_list_ports()


## Leaves a pillar standing where a click in the 3D view meets the selected room's floor, one
## undo step, or picks the pillar it meets before that. Returns whether it met either.
func _put_pillar(camera: Camera3D, at: Vector2) -> bool:
	var from: Vector3 = camera.project_ray_origin(at)
	var along: Vector3 = camera.project_ray_normal(at)
	var place: Vector3 = _floor_clicked(camera, at)
	var rock: CaveRock = _room._rock()
	if rock != null:
		var to_rock: Transform3D = rock.global_transform.affine_inverse()
		var nearest: float = INF if is_nan(place.x) else from.distance_to(_room.global_transform * place)
		var met: CavePillar = null
		for one: CavePillar in CaveMap.pillars(rock):
			var far: float = one.ray_meets(to_rock * from, to_rock.basis * along) if _room in one.holders() else INF
			if far < nearest:
				nearest = far
				met = one
		if met != null:
			_pick.call_deferred(met)
			return true
	if is_nan(place.x):
		return false
	_put(_room.new_pillar(place, _rng))
	return true


## Has a shaft go up from the selected room's roof over where a click in the 3D view meets its
## floor, one undo step. Returns whether it met it.
func _put_shaft(camera: Camera3D, at: Vector2) -> bool:
	var place: Vector3 = _floor_clicked(camera, at)
	if is_nan(place.x):
		return false
	_put(_room.new_shaft(place, _rng))
	return true


## Where a click in the 3D view meets the selected room's floor, in its space (NAN: nowhere); by the grid.
func _floor_clicked(camera: Camera3D, at: Vector2) -> Vector3:
	var to_room: Transform3D = _room.global_transform.affine_inverse()
	var place: Vector3 = _room.floor_hit(to_room * camera.project_ray_origin(at), to_room.basis * camera.project_ray_normal(at))
	var rock: CaveRock = _room._rock()
	if is_nan(place.x) or not _grid.on or rock == null:
		return place
	var to_rock: Transform3D = CaveMap.to_rock(_room, rock)
	var on_grid: Vector3 = to_rock.affine_inverse() * _grid.placed(Vector3.INF, to_rock * place, _grid.step)
	on_grid = _room.floor_hit(Vector3(on_grid.x, place.y + 100.0, on_grid.z), Vector3.DOWN)
	return place if is_nan(on_grid.x) else on_grid  # right by a wall: where it was clicked


## Adds a node under the selected room, one undo step.
func _put(node: Node3D) -> void:
	var undo: EditorUndoRedoManager = plugin.get_undo_redo()
	undo.create_action("%s in %s" % [node.name, _room.name])
	undo.add_do_method(_room, &"add_child", node, true)
	undo.add_do_method(node, &"set_owner", EditorInterface.get_edited_scene_root())
	undo.add_do_reference(node)
	undo.add_undo_method(_room, &"remove_child", node)
	undo.commit_action()


## A river down a passage, one undo step; the one it has already is picked.
func _put_river(passage: CavePassage) -> void:
	var rock: CaveRock = passage._rock()
	if rock == null:
		return
	for node: Node in rock.find_children("*", "CaveRiver", true, false):
		if node.get_node_or_null((node as CaveRiver).bed) == passage:
			_pick.call_deferred(node)
			return
	var river := CaveRiver.new()
	river.name = "River"
	river.bed = NodePath("../" + passage.name)
	river.depth = snappedf(minf(river.depth, passage.height * 0.3), 0.05)
	var above: Node = passage.get_parent()
	var undo: EditorUndoRedoManager = plugin.get_undo_redo()
	undo.create_action("River down %s" % passage.name)
	undo.add_do_method(above, &"add_child", river, true)
	undo.add_do_method(above, &"move_child", river, passage.get_index() + 1)
	undo.add_do_method(river, &"set_owner", EditorInterface.get_edited_scene_root())
	undo.add_do_method(river, &"stand_at_its_start")
	undo.add_do_reference(river)
	undo.add_undo_method(above, &"remove_child", river)
	undo.commit_action()
	_pick.call_deferred(river)


## Writes a river's heights out as they follow from its passage, to be changed by hand, or has them follow again.
func _write_levels(river: CaveRiver) -> void:
	var undo: EditorUndoRedoManager = plugin.get_undo_redo()
	undo.create_action("River's levels")
	undo.add_do_property(river, &"levels", river.heights() if river.levels.is_empty() else PackedFloat32Array())
	undo.add_undo_property(river, &"levels", river.levels)
	undo.commit_action()


func _room_tool(text: String, one_of: ButtonGroup, tip: String) -> Button:
	var button: Button = _tool(text, one_of, tip)
	_room_bar.add_child(button)
	return button


## A button that says what a click in the 3D view does while it is on; one of them at a time.
func _tool(text: String, one_of: ButtonGroup, tip: String) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.button_group = one_of
	button.tooltip_text = tip
	button.toggled.connect(func(_on: bool) -> void:
		_light(null)
		update_overlays())
	button.add_theme_color_override(&"font_pressed_color", CavePillar.PRESSED)
	button.add_theme_color_override(&"font_hover_pressed_color", CavePillar.PRESSED)
	return button


## Takes the channel being drawn on to where a click meets the selected room's floor, or begins
## one there; one undo step.
func _draw_channel(camera: Camera3D, at: Vector2) -> void:
	var place: Vector3 = _floor_clicked(camera, at)
	if is_nan(place.x):
		return
	var undo: EditorUndoRedoManager = plugin.get_undo_redo()
	if _channel == null or not is_instance_valid(_channel) or _channel.get_parent() != _room:
		_channel = CaveChannel.new()
		_channel.name = "Channel"
		_channel.shape_seed = _rng.randi_range(1, 999)
		_channel.set_line([place])
		undo.create_action("Channel in %s" % _room.name)
		undo.add_do_method(_room, &"add_child", _channel, true)
		undo.add_do_method(_channel, &"set_owner", EditorInterface.get_edited_scene_root())
		undo.add_do_reference(_channel)
		undo.add_undo_method(_room, &"remove_child", _channel)
	else:
		var before: PackedVector3Array = _channel.line_points()
		undo.create_action("Channel point")
		undo.add_do_method(_channel, &"set_line", before + PackedVector3Array([place]))
		undo.add_undo_method(_channel, &"set_line", before)
	undo.add_do_method(self, &"update_overlays")
	undo.add_undo_method(self, &"update_overlays")
	undo.commit_action()


## Rings the points of the channel being drawn.
func _show_channel(overlay: Control) -> void:
	if not _channels.button_pressed or _channel == null or not is_instance_valid(_channel) or not _channel.is_inside_tree():
		return
	var camera: Camera3D = EditorInterface.get_editor_viewport_3d(0).get_camera_3d()
	for at: Vector3 in _channel.line_points():
		var place: Vector3 = _room.global_transform * at
		if not camera.is_position_behind(place):
			overlay.draw_arc(camera.unproject_position(place), 7.0, 0.0, TAU, 20, CavePillar.PRESSED, 2.5)


func _pick(node: Node) -> void:
	EditorInterface.get_selection().clear()
	EditorInterface.get_selection().add_node(node)
	EditorInterface.edit_node(node)


func handles(object: Object) -> bool:
	# The CaveRock too, so the live check's rings are drawn while it is selected.
	return object is CavePaint or object is CavePassage or object is CaveRoom or object is CaveRock


func edit(object: Object) -> void:
	if _shape_handles == null:
		return  # the editor is closing
	if _paint != null and is_instance_valid(_paint):
		_paint.edit_level = NAN
		_paint.cursor = AABB()
		_hide_bake(false)
	_paint = object as CavePaint
	_held = &""
	_shape_handles.shape = object as Node3D if object is CavePassage or object is CaveRoom else null
	_bar.visible = _bar.visible and _paint != null
	_show_level()
	update_overlays()


func make_visible(visible: bool) -> void:
	if _shape_handles == null:
		return
	_bar.visible = visible and _paint != null
	_held = &""
	if not visible:
		_shape_handles.shape = null
		update_overlays()
	if not visible and _paint != null and is_instance_valid(_paint):
		_paint.edit_level = NAN
		_paint.view_low = -INF
		_paint.view_high = INF
		_paint.cursor = AABB()
		_hide_bake(false)


func forward_3d_draw_over_viewport(overlay: Control) -> void:
	if _shape_handles.shape != null:
		_grid.draw(overlay, EditorInterface.get_editor_viewport_3d(0).get_camera_3d(), _shape_handles.shape as Path3D)
		_shape_handles.draw(overlay)
	_show_channel(overlay)
	if _live_on.button_pressed:
		_live.draw(overlay, EditorInterface.get_editor_viewport_3d(0).get_camera_3d())


## Polls the live layout check (the timer): the edited scene, if it is a drawn cave. The waters too.
func _live_tick() -> void:
	var root := EditorInterface.get_edited_scene_root() as CaveRock
	if _waters.poll(root):
		update_overlays()
	var drawn: bool = root != null and root.is_drawn()
	_grid_bar.visible = root != null
	if root == null:
		_add_room.button_pressed = false
		_add_passage.button_pressed = false
	_live_bar.visible = drawn
	if not drawn or not _live_on.button_pressed:
		if _live.rock != null:
			_live.clear()
			update_overlays()
		_live_status.text = "Layout check" if drawn else ""
		_live_status.tooltip_text = ""
		return
	if _live.poll(root):
		_live_status.text = _live.summary()
		_live_status.tooltip_text = _live.details()
		var problems: bool = CaveLayoutCheck.has_problems(_live.found)
		_live_status.add_theme_color_override(&"font_color", Color(1, 0.55, 0.3) if problems else Color(0.75, 0.75, 0.75))
		update_overlays()
	elif _live_status.text.is_empty() or _live_status.text == "Layout check":
		_live_status.text = "Layout: checking..."


## Prints the live check's findings to the Output panel (the toolbar's status clicked).
func _print_live() -> void:
	print("[cave check] %s: %s" % [_live.rock.name if _live.rock != null else "", _live.summary()])
	for line: String in CaveLayoutCheck.describe(_live.found):
		print("  " + line)


func forward_3d_gui_input(camera: Camera3D, event: InputEvent) -> int:
	if event != _event:
		_event = event
		_event_answer = _take(camera, event)
	return _event_answer


## What the room bar's button that is on does, for the 3D view; "" if none is.
func _tool_hint() -> String:
	if _add_room.button_pressed:
		return "Click where the new room goes. Esc to leave it." if _cave() != null else ""
	if _add_passage.button_pressed:
		if _cave() == null:
			return ""
		return "Click along the passage; in a room it ends. Esc: done." if _adder.is_drawing(_cave()) \
				else "Click in a room, or beside it for a way in. Esc: leave."
	if _room == null or not is_instance_valid(_room):
		return ""
	if _pillars.button_pressed:
		return "Click on the floor of %s to leave a pillar there. Esc when done." % _room.name
	if _channels.button_pressed:
		return "Click along the floor of %s to draw a channel, from where the water came in. Esc when done." % _room.name
	if _shafts.button_pressed:
		return "Click on the floor of %s to have a shaft go up over it. Esc when done." % _room.name
	if _water.button_pressed:
		return "Press on the floor of %s and pull up to have water stand there. Esc when done." % _room.name
	return ""


func forward_3d_force_draw_over_viewport(overlay: Control) -> void:
	var font: Font = overlay.get_theme_default_font()
	var size: int = overlay.get_theme_default_font_size()
	var hint: String = _tool_hint()
	if hint != "":
		var wide: float = font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var at := Vector2((overlay.size.x - wide) * 0.5, 44.0)
		overlay.draw_rect(Rect2(at + Vector2(-12, -size - 6), Vector2(wide + 24, size + 18)), Color(0, 0, 0, 0.7))
		overlay.draw_string(font, at, hint, HORIZONTAL_ALIGNMENT_LEFT, -1, size, CavePillar.PRESSED)
	if hint != "" and _add_room.button_pressed and _mouse.is_finite():
		_adder.draw_room(overlay, EditorInterface.get_editor_viewport_3d(0).get_camera_3d(), _cave(), _mouse, _new_level())
	elif hint != "" and _add_passage.button_pressed:
		_adder.draw_passage(overlay, EditorInterface.get_editor_viewport_3d(0).get_camera_3d(), _cave(), _mouse)
	elif hint == "" and _over != null and is_instance_valid(_over) and _mouse.is_finite():
		var at: Vector2 = _mouse + Vector2(18, 6)
		overlay.draw_string_outline(font, at, _over.name, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, Color(0, 0, 0, 0.8))
		overlay.draw_string(font, at, _over.name, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(LIT, 1.0))


	var water: CaveWater = _waters.dragged if is_instance_valid(_waters.dragged) else null
	if water == null:
		var selected: Array[Node] = EditorInterface.get_selection().get_selected_nodes()
		water = selected[0] as CaveWater if selected.size() == 1 else null
	var camera: Camera3D = EditorInterface.get_editor_viewport_3d(0).get_camera_3d()
	if water != null and is_instance_valid(water) and water.is_inside_tree() and not camera.is_position_behind(water.global_position):
		var at: Vector2 = camera.unproject_position(water.global_position) + Vector2(24, 24)
		overlay.draw_string_outline(font, at, water.view().says(), HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, Color(0, 0, 0, 0.8))
		overlay.draw_string(font, at, water.view().says(), HORIZONTAL_ALIGNMENT_LEFT, -1, size, CaveWaterView.SHORE)


## The cave that is the edited scene (null: another kind of scene).
func _cave() -> CaveRock:
	return EditorInterface.get_edited_scene_root() as CaveRock


## Looks what the mouse is over, now and then, when it or the view has moved, and not while a button is
## held.
func _process(delta: float) -> void:
	_grid.follow()
	if _waters.follow(_cave()):
		update_overlays()
	_until_look -= delta
	if _until_look > 0.0 or _mouse_camera == null:
		return
	_until_look = LOOK_SECONDS
	var view: Control = _mouse_camera.get_viewport().get_parent() as Control if is_instance_valid(_mouse_camera) else null
	var hovered: Control = view.get_viewport().gui_get_hovered_control() if view != null else null
	if hovered == null or not view.get_parent().is_ancestor_of(hovered):
		_mouse_camera = null
		_light(null)
		return
	if not _moved and _looked_from == _mouse_camera.global_transform:
		return
	_moved = false
	_looked_from = _mouse_camera.global_transform
	_light(_would_pick(_mouse_camera, _mouse) if _cave() != null and _tool_hint() == "" and not _painting() and _mouse.is_finite() else null)


func _painting() -> bool:
	return _paint != null and is_instance_valid(_paint) and _active.button_pressed


func _would_pick(camera: Camera3D, at: Vector2) -> Node3D:
	var found: Array[Node3D] = []
	for off: Vector2 in [Vector2.ZERO, Vector2(2, 1), Vector2(-1, 2)]:  # a line right along an edge between triangles meets neither
		if found.is_empty():
			found = CavePick.under(_cave(), camera.project_ray_origin(at + off), camera.project_ray_normal(at + off))
	return CavePick.next(found, _picked if is_instance_valid(_picked) and _picked_at.distance_to(at) < CLICK_PIXELS else null)


## Lights the shape a click would pick (null: none).
func _light(shape: Node3D) -> void:
	if not is_instance_valid(_over):
		_over = null  # its scene was closed while it was lit
	if shape == _over:
		return
	for one: Node3D in [_over, shape]:
		if one != null:
			for preview: MeshInstance3D in CavePick.previews_of(one):
				preview.material_overlay = _lit if one == shape else null
	_over = shape
	update_overlays()


## Godot's move tool stands at a passage's origin, or at the point of it that is picked, and takes every press within its
## rings: a point under it could not be picked. Here the points come first,
## while Godot's path tools are at picking points; not out where the arrows are. Returns whether one was picked.
func _pick_point(camera: Camera3D, at: Vector2) -> bool:
	var path := _shape_handles.shape as Path3D
	if path == null or path.curve == null or not _stale_markers.picks_points() or _tool_hint() != "" or _shape_handles.handle_at(camera, at) >= 0:
		return false
	var scale: float = EditorInterface.get_editor_scale()
	var gizmo: EditorNode3DGizmo = null
	for one: Node3DGizmo in path.get_gizmos():
		gizmo = one as EditorNode3DGizmo if gizmo == null else gizmo
	if gizmo == null:
		return false
	var picked: PackedInt32Array = gizmo.get_subgizmo_selection()
	var tool: Vector3 = Vector3.ZERO if picked.is_empty() else path.curve.get_point_position(mini(picked[0], path.curve.point_count - 1))
	if camera.unproject_position(path.global_transform * tool).distance_to(at) > RINGS * scale:
		return false  # Godot finds it
	var nearest: int = -1
	var off: float = ON_POINT * scale
	for n: int in path.curve.point_count:
		var place: Vector3 = path.global_transform * path.curve.get_point_position(n)
		if not camera.is_position_behind(place) and camera.unproject_position(place).distance_to(at) < off:
			off = camera.unproject_position(place).distance_to(at)
			nearest = n
	if nearest < 0 or nearest in picked:
		return false
	path.set_subgizmo_selection(gizmo, nearest, Transform3D(Basis(), path.curve.get_point_position(nearest)))
	return true


## Whether a click was for the node selected: on its gizmo (and not beside the node, on another), on a point of its
## curve or on a handle of ours, or it put a point on the curve.
func _was_meant_for(node: Node3D, camera: Camera3D, at: Vector2) -> bool:
	var on_gizmo: float = GIZMO_PIXELS * EditorInterface.get_editor_scale()
	if not camera.is_position_behind(node.global_position) and camera.unproject_position(node.global_position).distance_to(at) < on_gizmo:
		if not node is CavePassage:
			return true
		# A passage lies under it from end to end when seen from afar: what is beside it is picked all the same, and
		# with another click on the same spot the next one behind it.
		if _picked_at.distance_to(at) >= CLICK_PIXELS and node in CavePick.under(_cave(), camera.project_ray_origin(at), camera.project_ray_normal(at)):
			return true
	var path := node as Path3D
	if path == null or path.curve == null:
		return false
	if path.curve.point_count != _points_then or _shape_handles.handle_at(camera, at) >= 0:
		return true
	for n: int in path.curve.point_count:
		var place: Vector3 = path.global_transform * path.curve.get_point_position(n)
		if not camera.is_position_behind(place) and camera.unproject_position(place).distance_to(at) < CLICK_PIXELS * 3.0:
			return true
	return false


## A click that Godot did nothing with: the shape under it is picked.
func _after_click(camera: Camera3D, at: Vector2, before: Array[Node]) -> void:
	# Now, before Godot picks: with another node selected the toolbar has other buttons, which can make the view wider
	# or narrower, and the pointer lies over something else then.
	var cave: CaveRock = _cave()
	var shape: Node3D = _would_pick(camera, at) if cave != null else null
	await get_tree().process_frame
	if cave == null or not is_instance_valid(cave) or cave != _cave() or not is_instance_valid(camera):
		return
	var now: Array[Node] = EditorInterface.get_selection().get_selected_nodes()
	# Another node of the scene than before: Godot found it. (The cave itself is what it finds where the
	# baked rock is.)
	if now != before and now.any(func(node: Node) -> bool: return node != cave and node.owner != null):
		return
	if now == before and now.any(func(node: Node) -> bool: return node is Node3D and _was_meant_for(node as Node3D, camera, at)):
		return
	_picked = shape if is_instance_valid(shape) else null
	_picked_at = at
	if _picked != null:
		_pick(shape)


func _watch_click(camera: Camera3D, event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion != null:
		_mouse = motion.position if motion.button_mask == 0 else Vector2.INF
		_mouse_camera = camera
		_moved = true
		if _over != null:
			update_overlays()
	var button := event as InputEventMouseButton
	if button == null or button.button_index != MOUSE_BUTTON_LEFT:
		return
	if button.pressed:
		_pressed_at = button.position if button.get_modifiers_mask() == 0 else Vector2.INF
		_selected_then = EditorInterface.get_selection().get_selected_nodes()
		var path := _selected_then[0] as Path3D if _selected_then.size() == 1 else null
		_points_then = path.curve.point_count if path != null and path.curve != null else 0
	elif _pressed_at.distance_to(button.position) < CLICK_PIXELS:
		_after_click(camera, button.position, _selected_then)


func _fit_after() -> void:
	await get_tree().process_frame
	_fitter.let_go(_cave(), _grid.now())


func _take(camera: Camera3D, event: InputEvent) -> int:
	if _cave() == null:
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	var stop := event as InputEventKey
	if stop != null and stop.pressed and stop.keycode == KEY_ESCAPE and _tool_hint() != "":
		if _waters.dragged != null:
			_waters.give_up()
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		for tool: Button in [_pillars, _channels, _shafts, _water, _add_room, _add_passage]:
			tool.button_pressed = false
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _add_room.button_pressed or _add_passage.button_pressed:
		return _add_shape(camera, event)
	var left := event as InputEventMouseButton
	if left != null and left.button_index == MOUSE_BUTTON_LEFT:
		if left.pressed:
			_took_point = left.get_modifiers_mask() == 0 and _pick_point(camera, left.position)
			_grid.press(EditorInterface.get_selection().get_selected_nodes())
			_fitter.press(_cave(), EditorInterface.get_selection().get_selected_nodes(), _grid.now())
		else:
			_grid.let_go()  # before Godot takes down where it all is
			_fit_after()
	if _tool_hint() == "" and not _painting():
		_watch_click(camera, event)
	if _water.button_pressed and _room != null and is_instance_valid(_room) and _pull_water(camera, event):
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if (_pillars.button_pressed or _channels.button_pressed or _shafts.button_pressed) and _room != null and is_instance_valid(_room):
		var click := event as InputEventMouseButton
		if click != null and click.button_index == MOUSE_BUTTON_LEFT:
			if click.pressed and _pillars.button_pressed:
				_put_pillar(camera, click.position)
			elif click.pressed and _shafts.button_pressed:
				_put_shaft(camera, click.position)
			elif click.pressed:
				_draw_channel(camera, click.position)
			return EditorPlugin.AFTER_GUI_INPUT_STOP  # a miss does not deselect the room or add a curve point
	if _shape_handles.shape != null:
		var ours: bool = _shape_handles.input(camera, event)
		_grid.paused = _shape_handles.is_dragging()
		update_overlays()
		if _took_point and event is InputEventMouse:
			_took_point = (event as InputEventMouse).button_mask & MOUSE_BUTTON_MASK_LEFT != 0
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		return EditorPlugin.AFTER_GUI_INPUT_STOP if ours else EditorPlugin.AFTER_GUI_INPUT_PASS
	if _paint == null or not is_instance_valid(_paint) or not _active.button_pressed:
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	var key := event as InputEventKey
	if key != null and key.keycode in HELD_KEYS:
		if key.pressed and not key.echo and not key.ctrl_pressed and not key.alt_pressed:
			_held = HELD_KEYS[key.keycode]
			_drag = 0.0
		elif not key.pressed and _held == HELD_KEYS[key.keycode]:
			_held = &""
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if key != null and key.pressed:
		match key.keycode:
			KEY_PAGEUP:
				_floor.value += _paint.step
			KEY_PAGEDOWN:
				_floor.value -= _paint.step
			KEY_BRACKETLEFT:
				_brush.value -= 1.0
			KEY_BRACKETRIGHT:
				_brush.value += 1.0
			_:
				return EditorPlugin.AFTER_GUI_INPUT_PASS
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	var button := event as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		if button.pressed and _held == &"floor":
			_pick_floor(camera, button.position)
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		if button.pressed:
			_stroking = true
			_erasing = button.shift_pressed
			_before = _paint.columns.duplicate(true)
			_apply(camera, button.position)
		elif _stroking:
			_stroking = false
			_commit()
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	var motion := event as InputEventMouseMotion
	if motion != null and _held != &"" and not _stroking:
		_move_held(-motion.relative.y)
		_show_cursor(_cells_at(camera, motion.position))
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if motion != null:
		var cells: Array[Vector2i] = _cells_at(camera, motion.position)
		_show_cursor(cells)
		if _stroking:
			_apply(camera, motion.position)
			return EditorPlugin.AFTER_GUI_INPUT_STOP
	return EditorPlugin.AFTER_GUI_INPUT_PASS


## How deep the Room button puts one.
func _new_level() -> float:
	var selected: Array[Node] = EditorInterface.get_selection().get_selected_nodes()
	return _adder.level(_cave(), selected[0] if selected.size() == 1 else null)


## The Room and Passage buttons' part of the mouse. The view is turned and moved as ever.
func _add_shape(camera: Camera3D, event: InputEvent) -> int:
	var motion := event as InputEventMouseMotion
	if motion != null:
		_mouse = motion.position if motion.button_mask == 0 else Vector2.INF
		_mouse_camera = camera
		update_overlays()
	var click := event as InputEventMouseButton
	if click == null or click.button_index != MOUSE_BUTTON_LEFT:
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	if not click.pressed:
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	var rock: CaveRock = _cave()
	var from: Vector3 = camera.project_ray_origin(click.position)
	var along: Vector3 = camera.project_ray_normal(click.position)
	var met: Array = [_adder.on_level(rock, from, along, _new_level(), _grid.now()), null] if _add_room.button_pressed \
			else _adder.next(rock, from, along)
	if is_nan((met[0] as Vector3).x):
		EditorInterface.get_editor_toaster().push_toast("Look down on the cave to put it there (7 on the number pad: from above)")
	elif _add_room.button_pressed:
		_pick.call_deferred(_adder.add_room(rock, met[0]))
		_add_room.button_pressed = false
	elif _adder.add_point(rock, met[0], met[1]):
		_add_passage.button_pressed = false
	update_overlays()
	return EditorPlugin.AFTER_GUI_INPUT_STOP


## The Water button's part of the mouse: whether the event was for it.
func _pull_water(camera: Camera3D, event: InputEvent) -> bool:
	var button := event as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		var root: Node = EditorInterface.get_edited_scene_root()
		if button.pressed:
			var place: Vector3 = _floor_clicked(camera, button.position)
			if not is_nan(place.x):
				_waters.press(camera, button.position, _room, place, minf(_grid.now(), _grid.SIZES), root)
		elif _waters.dragged != null:
			var picked: CaveWater = _waters.let_go(root)
			if picked != null:
				_pick.call_deferred(picked)
		update_overlays()
		return true  # a miss does not deselect the room
	var motion := event as InputEventMouseMotion
	if motion == null or _waters.dragged == null:
		return false
	_waters.drag(motion.position, minf(_grid.now(), _grid.SIZES))
	update_overlays()
	return true


## Moves the held key's height a step per STEP_PIXELS of mouse movement (forward is up).
func _move_held(pixels: float) -> void:
	_drag += pixels
	var steps: int = int(_drag / STEP_PIXELS)
	if steps == 0:
		return
	_drag -= steps * STEP_PIXELS
	match _held:
		&"floor":
			_floor.value += steps * _paint.step
		&"above":
			_hide_above.button_pressed = true
			_above.value += steps * _paint.step
		&"below":
			_hide_below.button_pressed = true
			_below.value += steps * _paint.step


## Floor to the floor of the painted block under the mouse (one not hidden).
func _pick_floor(camera: Camera3D, at: Vector2) -> void:
	var origin: Vector3 = camera.project_ray_origin(at) - _paint.global_position
	var hit: Dictionary = _paint.pick(origin, camera.project_ray_normal(at), _paint.view_low, _paint.view_high)
	if not hit.is_empty():
		_floor.value = hit["floor"]


## The columns under the brush where the mouse ray meets the floor height (none if it
## misses).
func _cells_at(camera: Camera3D, at: Vector2) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var origin: Vector3 = camera.project_ray_origin(at) - _paint.global_position
	var direction: Vector3 = camera.project_ray_normal(at)
	if absf(direction.y) < 1e-4:
		return cells
	var t: float = (_floor.value - origin.y) / direction.y
	if t < 0.0:
		return cells
	var hit: Vector3 = origin + direction * t
	var center := Vector2i(floori(hit.x / _paint.block), floori(hit.z / _paint.block))
	var size: int = int(_brush.value)
	var start: Vector2i = center - Vector2i(size / 2, size / 2)
	for dz: int in size:
		for dx: int in size:
			cells.append(start + Vector2i(dx, dz))
	return cells


func _apply(camera: Camera3D, at: Vector2) -> void:
	var roof: float = _roof_height()
	for cell: Vector2i in _cells_at(camera, at):
		if _erasing:
			_paint.erase(cell, _floor.value, roof)
		else:
			_paint.paint(cell, _floor.value, roof, _tag.selected)


## One undo step for the stroke just finished.
func _commit() -> void:
	var undo: EditorUndoRedoManager = plugin.get_undo_redo()
	undo.create_action("Paint cave" if not _erasing else "Put cave rock back")
	undo.add_do_property(_paint, &"columns", _paint.columns.duplicate(true))
	undo.add_undo_property(_paint, &"columns", _before)
	undo.commit_action(false)
	_before = {}


func _show_level() -> void:
	if _paint == null or not is_instance_valid(_paint):
		return
	var on: bool = _active.button_pressed
	_paint.edit_level = _floor.value if on else NAN
	_paint.view_low = _below.value if on and _hide_below.button_pressed else -INF
	_paint.view_high = _above.value if on and _hide_above.button_pressed else INF
	_hide_bake(_active.button_pressed)
	if not _active.button_pressed:
		_paint.cursor = AABB()


## Hides the baked rock round the CavePaint while painting, so the painting shows.
func _hide_bake(hidden: bool) -> void:
	var rock := _paint.get_parent() as CaveRock
	if rock != null:
		rock.hide_bake_for_editing = hidden


func _show_cursor(cells: Array[Vector2i]) -> void:
	if cells.is_empty():
		_paint.cursor = AABB()
		return
	var block: float = _paint.block
	var first: Vector2i = cells[0]
	var last: Vector2i = cells[cells.size() - 1]
	var roof: float = _roof_height()
	_paint.cursor_warn = _roof_too_high()
	_paint.cursor = AABB(Vector3(first.x * block, _floor.value, first.y * block),
			Vector3((last.x - first.x + 1) * block, roof - _floor.value, (last.y - first.y + 1) * block))


func _roof_height() -> float:
	return maxf(_floor.value + _height.value, _grass() + CavePaint.SKY) if _surface.button_pressed \
			else _floor.value + _height.value


## A roof under the grass but with too little rock over it (an opening is fine).
func _roof_too_high() -> bool:
	var roof: float = _roof_height()
	var grass: float = _grass()
	return roof > grass + CavePaint.HIGHEST_ROOF and roof < grass


## The grass's height in the painted group's space (0 with none selected).
func _grass() -> float:
	return _paint.grass() if _paint != null and is_instance_valid(_paint) else 0.0


func _show_roof() -> void:
	var roof: float = _roof_height()
	_roof.text = "Roof: open" if roof >= 0.0 else "Roof: %.1f m" % roof
	_roof.add_theme_color_override(&"font_color", Color(1, 0.35, 0.3) if _roof_too_high() else Color(0.75, 0.75, 0.75))


func _detail() -> void:
	if _paint == null or not is_instance_valid(_paint):
		return
	var shapes: int = _paint.make_detail()
	EditorInterface.mark_scene_as_unsaved()
	print("Cave editor: %d detail shape(s) added under %s/Detail" % [shapes, _paint.name])


func _bake() -> void:
	if _paint == null or not is_instance_valid(_paint):
		return
	var rock := _paint.get_parent() as CaveRock
	if rock == null:
		push_warning("Cave editor: the CavePaint is not directly under a CaveRock")
		return
	for paint: Node in CaveMap.shapes_of(rock, "CavePaint"):
		if (paint as CavePaint).detail_stale():
			push_warning("Cave editor: %s changed since Detail was pressed: its stones, blocks and map are out of date (press Detail with it selected)" % paint.name)
	if not rock.has_way_in() and rock.starts().is_empty():
		push_warning("Cave editor: nothing reaches the grass and there is no port, so the cave has no way in (paint with To surface, take a passage up to the grass, leave a passage end open as a port, or add a Marker3D named Start where it is entered from another cave)")
	var stats: Dictionary = rock.bake()
	print(CaveBaker.summary(rock.name, stats))


func _check(label_text: String, tip: String) -> CheckBox:
	var check := CheckBox.new()
	check.text = label_text
	check.tooltip_text = tip
	check.toggled.connect(func(_on: bool) -> void: _show_level())
	_bar.add_child(check)
	return check


func _spin(label_text: String, low: float, high: float, step: float, value: float, tip: String) -> SpinBox:
	if not label_text.is_empty():
		var label := Label.new()
		label.text = label_text
		_bar.add_child(label)
	var spin := SpinBox.new()
	spin.min_value = low
	spin.max_value = high
	spin.step = step
	spin.value = value
	spin.allow_lesser = false
	spin.tooltip_text = tip
	_bar.add_child(spin)
	return spin
