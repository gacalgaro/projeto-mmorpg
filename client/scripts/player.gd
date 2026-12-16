extends Node2D

const TILE_SIZE := 32

var grid_pos := Vector2i(10, 10)
var is_moving := false
var move_duration := 0.14
var facing := Vector2i(0, 1)

var world_ref = null

func setup(start_pos: Vector2i, world) -> void:
	grid_pos = start_pos
	world_ref = world
	position = _grid_to_pixel(grid_pos)
	_build_camera()
	_build_player_light()
	queue_redraw()

func _build_camera() -> void:
	var cam := Camera2D.new()
	cam.zoom = Vector2(2.0, 2.0)
	cam.position_smoothing_enabled = true
	cam.position_smoothing_speed = 8.0
	add_child(cam)
	cam.make_current()

func _build_player_light() -> void:
	var light := PointLight2D.new()
	light.color = Color(0.85, 0.92, 1.0)
	light.energy = 0.75
	light.texture_scale = 1.4
	light.texture = _create_radial_light_texture()
	add_child(light)

func _create_radial_light_texture() -> GradientTexture2D:
	var tex := GradientTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	tex.gradient = grad
	return tex

func _process(_delta: float) -> void:
	if is_moving or world_ref == null:
		return

	var dir := _read_direction()
	if dir == Vector2i.ZERO:
		return

	facing = dir
	queue_redraw()

	var target_tile := grid_pos + dir
	if world_ref.is_walkable(target_tile):
		_move_to(target_tile)

func _read_direction() -> Vector2i:
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		return Vector2i(0, -1)
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		return Vector2i(0, 1)
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		return Vector2i(-1, 0)
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		return Vector2i(1, 0)
	return Vector2i.ZERO

func _move_to(target_tile: Vector2i) -> void:
	is_moving = true
	grid_pos = target_tile
	world_ref.update_hud_position(grid_pos)

	var tween := create_tween()
	var prop := tween.tween_property(self, "position", _grid_to_pixel(target_tile), move_duration)
	prop.set_trans(Tween.TRANS_SINE)
	prop.set_ease(Tween.EASE_OUT)
	tween.finished.connect(_on_move_finished)

func _on_move_finished() -> void:
	is_moving = false

func _grid_to_pixel(tile: Vector2i) -> Vector2:
	return Vector2(tile.x * TILE_SIZE + TILE_SIZE * 0.5, tile.y * TILE_SIZE + TILE_SIZE * 0.5)

func _draw() -> void:
	draw_circle(Vector2(0, 8), 10.0, Color(0, 0, 0, 0.35))
	draw_rect(Rect2(-9, -6, 18, 16), Color(0.16, 0.34, 0.68))
	draw_rect(Rect2(-7, -8, 14, 15), Color(0.68, 0.74, 0.80))
	draw_rect(Rect2(-6, -15, 12, 9), Color(0.80, 0.85, 0.90))
	draw_rect(Rect2(-4, -12, 8, 3), Color(0.12, 0.14, 0.18))
	var tip := Vector2(facing.x * 11, facing.y * 11)
	draw_circle(tip, 3.0, Color(0.95, 0.80, 0.30))
