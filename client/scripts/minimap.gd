extends Control

var map_width: int = 24
var map_height: int = 18
var grid_data: Dictionary = {}
var my_char_id: int = 0
var player_positions: Dictionary = {}

func configure(w: int, h: int, grid: Dictionary, local_id: int) -> void:
	map_width = w
	map_height = h
	grid_data = grid
	my_char_id = local_id
	queue_redraw()

func update_players(positions: Dictionary) -> void:
	player_positions = positions
	queue_redraw()

func _draw() -> void:
	var center: Vector2 = size * 0.5
	var radius: float = min(size.x, size.y) * 0.5 - 4.0

	draw_circle(center, radius + 3.0, Color(0.16, 0.18, 0.22, 0.96))
	draw_circle(center, radius, Color(0.10, 0.16, 0.24, 0.95))

	var cell: float = (radius * 1.48) / float(max(map_width, map_height))
	var origin: Vector2 = center - Vector2(float(map_width) * cell * 0.5, float(map_height) * cell * 0.5)

	for raw_pos in grid_data.keys():
		var pos: Vector2i = raw_pos
		var t: int = int(grid_data[pos])
		var px: Vector2 = origin + Vector2(float(pos.x) * cell, float(pos.y) * cell)
		if (px + Vector2(cell * 0.5, cell * 0.5)).distance_to(center) > radius - 2.0:
			continue
		var col: Color = Color(0.24, 0.42, 0.24)
		if t == 1:
			col = Color(0.48, 0.49, 0.52)
		elif t == 2:
			col = Color(0.46, 0.30, 0.20)
		elif t == 3:
			col = Color(0.14, 0.34, 0.54)
		draw_rect(Rect2(px, Vector2(cell + 0.5, cell + 0.5)), col)

	for raw_cid in player_positions.keys():
		var cid: int = int(raw_cid)
		var gpos: Vector2i = player_positions[raw_cid]
		var dot_pos: Vector2 = origin + Vector2((float(gpos.x) + 0.5) * cell, (float(gpos.y) + 0.5) * cell)
		if dot_pos.distance_to(center) <= radius - 3.0:
			if cid == my_char_id:
				draw_circle(dot_pos, 4.2, Color(0.10, 0.10, 0.14))
				draw_circle(dot_pos, 3.0, Color(0.32, 0.78, 1.0))
			else:
				draw_circle(dot_pos, 3.8, Color(0.10, 0.10, 0.14))
				draw_circle(dot_pos, 2.6, Color(0.95, 0.32, 0.28))

	draw_arc(center, radius + 1.0, 0.0, TAU, 64, Color(0.56, 0.52, 0.40), 2.5, true)
	draw_arc(center, radius - 1.5, 0.0, TAU, 64, Color(0.10, 0.11, 0.14), 1.5, true)
