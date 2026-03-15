## LoadingScreen.gd
## ============================================================
## Pre-generates initial chunks before entering the game.
## Shows a progress bar and game name/seed info.
## ============================================================

extends Control

const CHUNK_RADIUS := 3
const TILE_SIZE := 32

var _progress_bar: ProgressBar = null
var _status_label: Label = null
var _seed_label: Label = null

var _seed: String = ""
var _config: Dictionary = {}
var _gen_thread: Thread = null
var _total_chunks: int = 0
var _chunks_done: int = 0
var _finished: bool = false
var _generated_data: Array = []

const COLOR_BG := Color(0.03, 0.05, 0.09)
const COLOR_ACCENT := Color(0.90, 0.60, 0.08)
const COLOR_TEXT := Color(0.88, 0.85, 0.78)

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_ui()

func setup(params: Dictionary) -> void:
	_seed = params.get("seed", "DEFAULT")
	_config = params.get("world_config", {})

	var game_name: String = _config.get("game_name", "")
	if _seed_label:
		if game_name.is_empty():
			_seed_label.text = "Seed: %s" % _seed
		else:
			_seed_label.text = "%s  |  Seed: %s" % [game_name, _seed]

	_start_generation()

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = COLOR_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_CENTER)
	vbox.offset_left = -200
	vbox.offset_right = 200
	vbox.offset_top = -60
	vbox.offset_bottom = 60
	vbox.add_theme_constant_override("separation", 16)
	add_child(vbox)

	var title := Label.new()
	title.text = "GENERATING WORLD"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", COLOR_ACCENT)
	vbox.add_child(title)

	_seed_label = Label.new()
	_seed_label.text = ""
	_seed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_seed_label.add_theme_font_size_override("font_size", 14)
	_seed_label.add_theme_color_override("font_color", COLOR_TEXT)
	vbox.add_child(_seed_label)

	_progress_bar = ProgressBar.new()
	_progress_bar.min_value = 0.0
	_progress_bar.max_value = 1.0
	_progress_bar.value = 0.0
	_progress_bar.custom_minimum_size = Vector2(400, 24)
	_progress_bar.show_percentage = false
	vbox.add_child(_progress_bar)

	_status_label = Label.new()
	_status_label.text = "Initializing..."
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.add_theme_font_size_override("font_size", 13)
	_status_label.add_theme_color_override("font_color", COLOR_TEXT)
	vbox.add_child(_status_label)

func _start_generation() -> void:
	_total_chunks = (CHUNK_RADIUS * 2 + 1) * (CHUNK_RADIUS * 2 + 1)
	_chunks_done = 0
	_generated_data.clear()
	_finished = false

	_gen_thread = Thread.new()
	_gen_thread.start(_generate_chunks_threaded)

func _generate_chunks_threaded() -> void:
	var gen := WorldGenerator.new()
	gen.initialize(_seed, _config)

	for cy in range(-CHUNK_RADIUS, CHUNK_RADIUS + 1):
		for cx in range(-CHUNK_RADIUS, CHUNK_RADIUS + 1):
			var data := gen.generate_chunk(cx, cy)
			_generated_data.append(data)
			_chunks_done += 1

	call_deferred("_on_generation_complete")

func _on_generation_complete() -> void:
	_finished = true

func _process(_delta: float) -> void:
	if _total_chunks > 0 and _progress_bar:
		_progress_bar.value = float(_chunks_done) / float(_total_chunks)
	if _status_label:
		_status_label.text = "Generating chunk %d / %d..." % [_chunks_done, _total_chunks]

	if _finished:
		_status_label.text = "Done! Loading game..."
		if _gen_thread:
			_gen_thread.wait_to_finish()
			_gen_thread = null
		_transition_to_game()

func _transition_to_game() -> void:
	var main = get_node_or_null("/root/Main")
	if main and main.has_method("_finish_loading"):
		main._finish_loading(_seed, _config, _generated_data)

func _exit_tree() -> void:
	if _gen_thread:
		_gen_thread.wait_to_finish()
		_gen_thread = null
