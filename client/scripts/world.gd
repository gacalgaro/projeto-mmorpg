extends Node2D

const TILE_SIZE := 32
const MAP_WIDTH := 24
const MAP_HEIGHT := 18
const MAP_ID := "starter_village"

const PlayerScript := preload("res://scripts/player.gd")

enum TileType { GRASS, STONE_PATH, WALL, WATER }

var grid: Dictionary = {}
var torches: Array[Vector2i] = [
	Vector2i(8, 8),
	Vector2i(13, 8),
	Vector2i(8, 12),
	Vector2i(13, 12),
]
var hud_label: Label = null

func _ready() -> void:
	_generate_starter_village()
	_setup_atmosphere()
	_spawn_torches()
	_setup_hud()
	_spawn_player(Vector2i(10, 10))
	queue_redraw()

func _generate_starter_village() -> void:
	for y in range(MAP_HEIGHT):
		for x in range(MAP_WIDTH):
			var pos := Vector2i(x, y)
			if x == 0 or y == 0 or x == MAP_WIDTH - 1 or y == MAP_HEIGHT - 1:
				grid[pos] = TileType.WATER
			elif x >= 7 and x <= 14 and y >= 7 and y <= 13:
				grid[pos] = TileType.STONE_PATH
			elif (x == 10 or x == 11) and y > 1 and y < MAP_HEIGHT - 1:
				grid[pos] = TileType.STONE_PATH
			elif y == 10 and x > 1 and x < MAP_WIDTH - 1:
				grid[pos] = TileType.STONE_PATH
			else:
				grid[pos] = TileType.GRASS

	var wall_blocks := [
		Rect2i(3, 3, 4, 3),
		Rect2i(16, 3, 4, 3),
		Rect2i(3, 12, 3, 3),
		Rect2i(17, 12, 4, 3),
	]
	for rect in wall_blocks:
		for wy in range(rect.position.y, rect.position.y + rect.size.y):
			for wx in range(rect.position.x, rect.position.x + rect.size.x):
				grid[Vector2i(wx, wy)] = TileType.WALL

func _setup_atmosphere() -> void:
	var dusk := CanvasModulate.new()
	dusk.color = Color(0.52, 0.56, 0.70)
	add_child(dusk)

func _spawn_torches() -> void:
	var light_tex := _create_torch_texture()
	for t_pos in torches:
		var light := PointLight2D.new()
		light.position = Vector2(t_pos.x * TILE_SIZE + TILE_SIZE * 0.5, t_pos.y * TILE_SIZE + TILE_SIZE * 0.5)
		light.color = Color(1.0, 0.68, 0.30)
		light.energy = 1.45
		light.texture_scale = 1.6
		light.texture = light_tex
		add_child(light)

func _create_torch_texture() -> GradientTexture2D:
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

func _setup_hud() -> void:
	var canvas := CanvasLayer.new()
	canvas.layer = 10
	add_child(canvas)

	var panel := ColorRect.new()
	panel.color = Color(0.08, 0.10, 0.14, 0.82)
	panel.position = Vector2(16, 16)
	panel.size = Vector2(360, 56)
	canvas.add_child(panel)

	hud_label = Label.new()
	hud_label.position = Vector2(28, 24)
	hud_label.text = "Mapa: %s | Grid: (10, 10)\nControlos: WASD ou Setas" % MAP_ID
	canvas.add_child(hud_label)

func _spawn_player(start_pos: Vector2i) -> void:
	var player = PlayerScript.new()
	player.name = "Player"
	add_child(player)
	player.setup(start_pos, self)
	update_hud_position(start_pos)

func is_walkable(tile: Vector2i) -> bool:
	if not grid.has(tile):
		return false
	if tile in torches:
		return false
	var t: int = grid[tile]
	return t == TileType.GRASS or t == TileType.STONE_PATH

func update_hud_position(tile: Vector2i) -> void:
	if hud_label != null:
		hud_label.text = "Mapa: %s | Grid: (%d, %d)\nControlos: WASD ou Setas" % [MAP_ID, tile.x, tile.y]

func _draw() -> void:
	for pos in grid.keys():
		var rect := Rect2(pos.x * TILE_SIZE, pos.y * TILE_SIZE, TILE_SIZE, TILE_SIZE)
		var t: int = grid[pos]
		var color := Color(0.22, 0.36, 0.22)
		match t:
			TileType.GRASS:
				color = Color(0.22, 0.36, 0.22) if (pos.x + pos.y) % 2 == 0 else Color(0.20, 0.33, 0.20)
			TileType.STONE_PATH:
				color = Color(0.36, 0.38, 0.41) if (pos.x + pos.y) % 2 == 0 else Color(0.32, 0.34, 0.37)
			TileType.WALL:
				color = Color(0.18, 0.16, 0.15)
			TileType.WATER:
				color = Color(0.12, 0.28, 0.44)
		draw_rect(rect, color)
		draw_rect(rect, Color(0, 0, 0, 0.15), false, 1.0)

		if t == TileType.WALL:
			draw_rect(Rect2(rect.position + Vector2(3, 3), Vector2(TILE_SIZE - 6, TILE_SIZE - 10)), Color(0.30, 0.25, 0.22))

	for t_pos in torches:
		var center := Vector2(t_pos.x * TILE_SIZE + TILE_SIZE * 0.5, t_pos.y * TILE_SIZE + TILE_SIZE * 0.5)
		draw_circle(center, 6.0, Color(0.24, 0.18, 0.14))
		draw_circle(center, 3.5, Color(1.0, 0.72, 0.20))
