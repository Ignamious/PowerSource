## ResearchTreeUI.gd
## ============================================================
## RESEARCH TREE VISUALIZATION
## ============================================================
## Displays the spider-web research tree.
## Player can browse, see requirements, and start researching.
##
## RENDERING:
## ----------
## The tree is drawn on a large canvas (custom Node2D).
## Lines are drawn between connected nodes (prerequisites).
## Nodes are circles/boxes positioned using GameData.RESEARCH positions.
## The camera pans and zooms around the tree.
##
## INTERACTION:
## ------------
## Click a node to see details.
## Double-click (or click "Research" button) to start researching.
## Completed nodes are bright. Available nodes are normal.
## Locked nodes are dark/grayed.
##
## SPIDER-WEB LAYOUT:
## ------------------
## Positions are stored in GameData.RESEARCH[id]["position"] as Vector2.
## The center is the starting research (manual_mining at 0,0).
## Branches spread outward in all directions.
## ============================================================

class_name ResearchTreeUI
extends Control

const COLOR_BG          := Color(0.04, 0.05, 0.09)
const COLOR_NODE_DONE   := Color(0.20, 0.75, 0.45)   # Green: completed
const COLOR_NODE_AVAIL  := Color(0.90, 0.60, 0.08)   # Amber: available
const COLOR_NODE_LOCKED := Color(0.20, 0.22, 0.30)   # Dark: locked
const COLOR_NODE_ACTIVE := Color(0.30, 0.60, 0.90)   # Blue: researching
const COLOR_LINE_DONE   := Color(0.20, 0.55, 0.35, 0.8)
const COLOR_LINE_LOCK   := Color(0.15, 0.18, 0.25, 0.6)
const COLOR_TEXT        := Color(0.88, 0.85, 0.78)

const NODE_RADIUS := 24
const SCALE_BASE  := 1.0

var _is_open: bool = false
var _canvas: Control = null
var _zoom: float = 1.0
var _pan_offset: Vector2 = Vector2(960, 540)  # Start centered
var _selected_node: String = ""

## Reference to ResearchSystem
var _research_system: ResearchSystem = null

## Cached completed research for rendering
var _completed: Array[String] = []
var _active_research: String = ""

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_build_ui()

func _input(event: InputEvent) -> void:
	if not _is_open:
		return

	if event.is_action_pressed("action_research"):
		toggle()

	# Pan with middle mouse or arrow keys
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom = clampf(_zoom * 1.1, 0.3, 3.0)
			_canvas.queue_redraw()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom = clampf(_zoom / 1.1, 0.3, 3.0)
			_canvas.queue_redraw()

func toggle() -> void:
	if _is_open:
		close()
	else:
		open()

func open() -> void:
	_is_open = true
	visible = true
	_refresh()

func close() -> void:
	_is_open = false
	visible = false

func set_research_system(rs: ResearchSystem) -> void:
	_research_system = rs
	if rs:
		_completed = rs.completed_research
		_active_research = rs.active_research_id

## Public alias - called by Game.gd when research state changes
func refresh() -> void:
	_refresh()

func _refresh() -> void:
	if _research_system:
		_completed = _research_system.completed_research
		_active_research = _research_system.active_research_id
	if _canvas:
		_canvas.queue_redraw()

func _build_ui() -> void:
	# Full screen dark background
	var bg := ColorRect.new()
	bg.color = COLOR_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(bg)

	# Canvas for drawing the tree
	_canvas = _ResearchCanvas.new()
	(_canvas as _ResearchCanvas).tree_ui = self
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_canvas)

	# Title
	var title := Label.new()
	title.text = "RESEARCH TREE  [T]"
	title.set_anchors_preset(Control.PRESET_TOP_WIDE)
	title.anchor_bottom = 0.06
	title.offset_left = 20; title.offset_top = 15
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", COLOR_NODE_AVAIL)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(title)

	# Close button
	var close_btn := Button.new()
	close_btn.text = "✕  Close"
	close_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	close_btn.offset_left = -130; close_btn.offset_right = -10
	close_btn.offset_top = 10; close_btn.offset_bottom = 46
	close_btn.pressed.connect(close)
	add_child(close_btn)

	# Progress label
	var prog_label := Label.new()
	prog_label.name = "ProgressLabel"
	prog_label.text = "Progress: 0%"
	prog_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	prog_label.anchor_left = 0.5
	prog_label.offset_top = 16; prog_label.offset_bottom = 44
	prog_label.add_theme_font_size_override("font_size", 16)
	prog_label.add_theme_color_override("font_color", COLOR_TEXT)
	prog_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prog_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(prog_label)

	# Info panel (bottom)
	var info_bg := ColorRect.new()
	info_bg.color = Color(0.06, 0.08, 0.13, 0.95)
	info_bg.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	info_bg.anchor_top = 0.85
	info_bg.offset_left = 10; info_bg.offset_right = -10
	info_bg.offset_top = 5; info_bg.offset_bottom = -5
	add_child(info_bg)

	var info_label := Label.new()
	info_label.name = "InfoLabel"
	info_label.text = "Click a research node to see details"
	info_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	info_label.anchor_top = 0.85
	info_label.offset_left = 20; info_label.offset_right = -200
	info_label.offset_top = 10; info_label.offset_bottom = -5
	info_label.add_theme_font_size_override("font_size", 15)
	info_label.add_theme_color_override("font_color", COLOR_TEXT)
	info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(info_label)

	var research_btn := Button.new()
	research_btn.name = "StartResearchBtn"
	research_btn.text = "Start Research"
	research_btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	research_btn.offset_left = -190; research_btn.offset_right = -10
	research_btn.offset_top = -54; research_btn.offset_bottom = -10
	research_btn.add_theme_font_size_override("font_size", 16)
	research_btn.visible = false
	research_btn.pressed.connect(_on_start_research)
	add_child(research_btn)

## Inner class: draws the tree on a Node2D canvas
class _ResearchCanvas extends Control:
	var tree_ui: ResearchTreeUI = null

	func _draw() -> void:
		if tree_ui == null:
			return

		var pan := tree_ui._pan_offset
		var zoom := tree_ui._zoom

		## Draw connection lines first (behind nodes)
		for research_id in GameData.RESEARCH:
			var node_data: Dictionary = GameData.RESEARCH[research_id]
			var pos_raw: Vector2 = node_data.get("position", Vector2.ZERO)
			var pos := pan + pos_raw * zoom

			for prereq_id in node_data.get("prerequisites", []):
				var prereq_data: Dictionary = GameData.RESEARCH.get(prereq_id, {})
				var prereq_pos_raw: Vector2 = prereq_data.get("position", Vector2.ZERO)
				var prereq_pos := pan + prereq_pos_raw * zoom

				var both_done = (research_id in tree_ui._completed) and (prereq_id in tree_ui._completed)
				var line_color = COLOR_LINE_DONE if both_done else COLOR_LINE_LOCK
				draw_line(prereq_pos, pos, line_color, 2.0)

		## Draw nodes on top
		for research_id in GameData.RESEARCH:
			var node_data: Dictionary = GameData.RESEARCH[research_id]
			var pos_raw: Vector2 = node_data.get("position", Vector2.ZERO)
			var pos := pan + pos_raw * zoom
			var r := NODE_RADIUS * zoom

			## Pick color based on state
			var node_color: Color
			if research_id == tree_ui._active_research:
				node_color = COLOR_NODE_ACTIVE
			elif research_id in tree_ui._completed:
				node_color = COLOR_NODE_DONE
			elif tree_ui._research_system and tree_ui._research_system.can_research(research_id):
				node_color = COLOR_NODE_AVAIL
			else:
				node_color = COLOR_NODE_LOCKED

			## Highlight selected
			var is_selected = (research_id == tree_ui._selected_node)
			if is_selected:
				draw_circle(pos, r + 4, Color.WHITE)

			draw_circle(pos, r, node_color)
			draw_arc(pos, r, 0, TAU, 32, node_color.lightened(0.3), 2.0)

			## Node name
			var font := ThemeDB.get_default_theme().default_font
			var name_text: String = node_data.get("name", research_id)
			var font_size = max(8, int(11 * zoom))
			draw_string(font, pos - Vector2(r, -4), name_text,
				HORIZONTAL_ALIGNMENT_CENTER, r * 2, font_size, Color.WHITE)

	func _gui_input(event: InputEvent) -> void:
		if tree_ui == null:
			return
		# Pan
		if event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
			tree_ui._pan_offset += event.relative
			queue_redraw()
		# Click node
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			_check_node_click(event.position)

	func _check_node_click(click_pos: Vector2) -> void:
		var pan := tree_ui._pan_offset
		var zoom := tree_ui._zoom
		var r := NODE_RADIUS * zoom

		for research_id in GameData.RESEARCH:
			var node_data: Dictionary = GameData.RESEARCH[research_id]
			var pos_raw: Vector2 = node_data.get("position", Vector2.ZERO)
			var pos := pan + pos_raw * zoom
			if (click_pos - pos).length() <= r:
				tree_ui._on_node_clicked(research_id)
				return

func _on_node_clicked(research_id: String) -> void:
	_selected_node = research_id
	var node_data: Dictionary = GameData.get_research(research_id)

	# Update info panel
	var info_label := get_node_or_null("InfoLabel") as Label
	if info_label:
		var cost: int = node_data.get("cost", 0)
		var prereqs: Array = node_data.get("prerequisites", [])
		var prereq_names: Array = []
		for p in prereqs:
			prereq_names.append(GameData.get_research(p).get("name", p))

		var unlocks_text := ""
		var unlocks: Dictionary = node_data.get("unlocks", {})
		if unlocks.has("buildings"):
			unlocks_text += "Buildings: " + ", ".join(unlocks["buildings"]) + "\n"
		if unlocks.has("recipes"):
			unlocks_text += "Recipes: " + str(unlocks["recipes"].size()) + " new\n"
		if unlocks.has("player"):
			unlocks_text += "Player: " + ", ".join(unlocks["player"])

		info_label.text = "%s\n%s\nCost: %d points\nRequires: %s\nUnlocks:\n%s" % [
			node_data.get("name", research_id),
			node_data.get("description", ""),
			cost,
			", ".join(prereq_names) if not prereq_names.is_empty() else "Nothing",
			unlocks_text,
		]

	# Show/hide start research button
	var start_btn := get_node_or_null("StartResearchBtn") as Button
	if start_btn and _research_system:
		start_btn.visible = _research_system.can_research(research_id)

	if _canvas:
		_canvas.queue_redraw()

func _on_start_research() -> void:
	if _selected_node != "" and _research_system:
		_research_system.start_research(_selected_node)
		_refresh()
