extends Node2D

const TILE_SIZE := 32

var character_id := 0
var character_name := ""
var is_local := false
var grid_pos := Vector2i(10, 10)
var facing := Vector2i(0, 1)
var move_cooldown := 0.0
var move_tween: Tween = null
var world_ref = null

func setup(p_id: int, p_name: String, start_pos: Vector2i, local_player: bool, world) -> void:
	character_id = p_id
	character_name = p_name
	grid_pos = start_pos
	is_local = local_player
	world_ref = world
	position = _grid_to_pixel(grid_pos)

	_build_name_label()
	if is_local:
		_build_camera()
		_build_player_light()
	queue_redraw()

func _build_name_label() -> void:
	var lbl := Label.new()
	lbl.text = character_name
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.size = Vector2(180, 26)
	lbl.position = Vector2(-45, -28)
	lbl.scale = Vector2(0.5, 0.5)
	lbl.add_theme_font_size_override("font_size", 18)
	lbl.add_theme_color_override("font_color", Color(0.98, 0.92, 0.65) if is_local else Color(0.65, 0.90, 1.0))
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	lbl.add_theme_constant_override("outline_size", 4)
	add_child(lbl)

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
	light.energy = 0.55
	light.texture_scale = 1.25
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

func _process(delta: float) -> void:
	if not is_local or world_ref == null:
		return

	if move_cooldown > 0.0:
		move_cooldown -= delta
		return

	if world_ref.is_chat_focused():
		return

	var dir := _read_direction()
	if dir == Vector2i.ZERO:
		return

	facing = dir
	queue_redraw()

	if world_ref.is_walkable(grid_pos + dir):
		move_cooldown = 0.13
		world_ref.send_move(dir)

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

func move_to_server_pos(target_tile: Vector2i) -> void:
	var delta_tile := target_tile - grid_pos
	if delta_tile != Vector2i.ZERO:
		facing = Vector2i(signi(delta_tile.x), signi(delta_tile.y))
		queue_redraw()

	grid_pos = target_tile
	if move_tween != null and move_tween.is_valid():
		move_tween.kill()

	move_tween = create_tween()
	var prop := move_tween.tween_property(self, "position", _grid_to_pixel(target_tile), 0.11)
	prop.set_trans(Tween.TRANS_SINE)
	prop.set_ease(Tween.EASE_OUT)

func _grid_to_pixel(tile: Vector2i) -> Vector2:
	return Vector2(tile.x * TILE_SIZE + TILE_SIZE * 0.5, tile.y * TILE_SIZE + TILE_SIZE * 0.5)

func _draw() -> void:
	var cloak_color := Color(0.16, 0.34, 0.68) if is_local else Color(0.68, 0.22, 0.24)
	draw_circle(Vector2(0, 8), 10.0, Color(0, 0, 0, 0.35))
	draw_rect(Rect2(-9, -6, 18, 16), cloak_color)
	draw_rect(Rect2(-7, -8, 14, 15), Color(0.68, 0.74, 0.80))
	draw_rect(Rect2(-6, -15, 12, 9), Color(0.80, 0.85, 0.90))
	draw_rect(Rect2(-4, -12, 8, 3), Color(0.12, 0.14, 0.18))
	var tip := Vector2(facing.x * 11, facing.y * 11)
	draw_circle(tip, 3.0, Color(0.95, 0.80, 0.30))
