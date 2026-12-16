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

var ws := WebSocketPeer.new()
var ws_connected := false
var ws_closed_notified := false

var my_char_id := 0
var my_char_name := ""
var my_realm_name := ""
var my_pos := Vector2i(10, 10)
var players: Dictionary = {}

var hud_label: Label = null
var chat_log: RichTextLabel = null
var chat_input: LineEdit = null

func _ready() -> void:
	if Session.token == "" or Session.selected_character.is_empty():
		get_tree().change_scene_to_file("res://scenes/login.tscn")
		return

	my_char_id = int(Session.selected_character.get("id", 0))
	my_char_name = str(Session.selected_character.get("name", "Aventureiro"))
	my_realm_name = str(Session.selected_character.get("realm_name", Session.selected_character.get("realm_code", "normal")))
	my_pos = Vector2i(
		int(Session.selected_character.get("pos_x", 10)),
		int(Session.selected_character.get("pos_y", 10))
	)

	_generate_starter_village()
	_setup_atmosphere()
	_spawn_torches()
	_setup_hud()
	_connect_ws()
	queue_redraw()

func _connect_ws() -> void:
	var ws_url := "%s/ws?token=%s&character_id=%d" % [
		Session.get_ws_url(),
		Session.token.uri_encode(),
		my_char_id
	]
	_append_chat("[Sistema] A ligar a %s..." % my_realm_name)
	var err := ws.connect_to_url(ws_url)
	if err != OK:
		_append_chat("[Sistema] Erro ao iniciar ligação WebSocket (%d)." % err)

func _process(_delta: float) -> void:
	ws.poll()
	var state := ws.get_ready_state()

	if state == WebSocketPeer.STATE_OPEN:
		if not ws_connected:
			ws_connected = true
			_update_hud()
		while ws.get_available_packet_count() > 0:
			var raw := ws.get_packet().get_string_from_utf8()
			var parsed = JSON.parse_string(raw)
			if parsed is Dictionary:
				_handle_server_message(parsed)
	elif state == WebSocketPeer.STATE_CLOSED and not ws_closed_notified:
		ws_closed_notified = true
		ws_connected = false
		_append_chat("[Sistema] Ligação encerrada pelo servidor.")
		_update_hud()

func _handle_server_message(msg: Dictionary) -> void:
	var msg_type := str(msg.get("type", ""))
	match msg_type:
		"welcome":
			for cid in players.keys():
				players[cid].queue_free()
			players.clear()

			var self_data = msg.get("self", {})
			if self_data is Dictionary:
				my_pos = Vector2i(int(self_data.get("pos_x", my_pos.x)), int(self_data.get("pos_y", my_pos.y)))

			var list = msg.get("players", [])
			if list is Array:
				for p in list:
					if p is Dictionary:
						_spawn_or_update_player(p)

			if not players.has(my_char_id) and self_data is Dictionary:
				_spawn_or_update_player(self_data)

			_append_chat("[Sistema] Bem-vindo a %s! Prima Enter para conversar." % my_realm_name)
			_update_hud()

		"player_joined":
			var p = msg.get("player", {})
			if p is Dictionary:
				_spawn_or_update_player(p)
				var p_name := str(p.get("name", "Jogador"))
				_append_chat("[Sistema] %s entrou no mundo." % p_name)
				_update_hud()

		"player_moved":
			var cid := int(msg.get("character_id", 0))
			var pos := Vector2i(int(msg.get("pos_x", 10)), int(msg.get("pos_y", 10)))
			if players.has(cid):
				players[cid].move_to_server_pos(pos)
			if cid == my_char_id:
				my_pos = pos
				_update_hud()

		"player_left":
			var cid := int(msg.get("character_id", 0))
			if players.has(cid):
				var p_name: String = players[cid].character_name
				players[cid].queue_free()
				players.erase(cid)
				_append_chat("[Sistema] %s saiu do mundo." % p_name)
				_update_hud()

		"chat":
			var sender := str(msg.get("name", "???"))
			var text := str(msg.get("text", ""))
			_append_chat("[%s]: %s" % [sender, text])

func _spawn_or_update_player(p: Dictionary) -> void:
	var cid := int(p.get("character_id", 0))
	if cid == 0:
		return
	var pos := Vector2i(int(p.get("pos_x", 10)), int(p.get("pos_y", 10)))
	if players.has(cid):
		players[cid].move_to_server_pos(pos)
		return

	var p_name := str(p.get("name", "Jogador"))
	var player = PlayerScript.new()
	player.name = "Player_%d" % cid
	add_child(player)
	player.setup(cid, p_name, pos, cid == my_char_id, self)
	players[cid] = player

func send_move(dir: Vector2i) -> void:
	if ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	ws.send_text(JSON.stringify({
		"type": "move",
		"dx": dir.x,
		"dy": dir.y
	}))

func _send_chat(text: String) -> void:
	var clean := text.strip_edges()
	if clean == "":
		chat_input.release_focus()
		return
	if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		ws.send_text(JSON.stringify({
			"type": "chat",
			"text": clean
		}))
	chat_input.text = ""
	chat_input.release_focus()

func is_chat_focused() -> bool:
	return chat_input != null and chat_input.has_focus()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if (event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER) and not is_chat_focused():
			chat_input.grab_focus()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_ESCAPE and is_chat_focused():
			chat_input.release_focus()
			get_viewport().set_input_as_handled()

func _on_disconnect_pressed() -> void:
	if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		ws.close(1000, "logout")
	get_tree().change_scene_to_file("res://scenes/login.tscn")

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
	dusk.color = Color(0.56, 0.60, 0.72)
	add_child(dusk)

func _spawn_torches() -> void:
	var light_tex := _create_torch_texture()
	for t_pos in torches:
		var light := PointLight2D.new()
		light.position = Vector2(t_pos.x * TILE_SIZE + TILE_SIZE * 0.5, t_pos.y * TILE_SIZE + TILE_SIZE * 0.5)
		light.color = Color(1.0, 0.70, 0.34)
		light.energy = 0.85
		light.texture_scale = 1.4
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

	var top_panel := PanelContainer.new()
	top_panel.position = Vector2(16, 16)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.09, 0.13, 0.85)
	style.border_color = Color(0.28, 0.36, 0.48)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(10)
	top_panel.add_theme_stylebox_override("panel", style)
	canvas.add_child(top_panel)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 16)
	top_panel.add_child(top_row)

	hud_label = Label.new()
	top_row.add_child(hud_label)

	var exit_btn := Button.new()
	exit_btn.text = "Sair"
	exit_btn.focus_mode = Control.FOCUS_NONE
	exit_btn.pressed.connect(_on_disconnect_pressed)
	top_row.add_child(exit_btn)

	var chat_panel := PanelContainer.new()
	chat_panel.anchor_top = 1.0
	chat_panel.anchor_bottom = 1.0
	chat_panel.offset_left = 16
	chat_panel.offset_top = -220
	chat_panel.offset_right = 440
	chat_panel.offset_bottom = -16
	chat_panel.add_theme_stylebox_override("panel", style)
	canvas.add_child(chat_panel)

	var chat_box := VBoxContainer.new()
	chat_box.add_theme_constant_override("separation", 6)
	chat_panel.add_child(chat_box)

	chat_log = RichTextLabel.new()
	chat_log.bbcode_enabled = false
	chat_log.scroll_following = true
	chat_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	chat_box.add_child(chat_log)

	chat_input = LineEdit.new()
	chat_input.placeholder_text = "Prima Enter para escrever no chat..."
	chat_input.text_submitted.connect(_send_chat)
	chat_box.add_child(chat_input)

	_update_hud()

func _append_chat(line: String) -> void:
	if chat_log != null:
		chat_log.add_text(line + "\n")

func _update_hud() -> void:
	if hud_label == null:
		return
	var status := "Online" if ws_connected else "A ligar..."
	if ws_closed_notified:
		status = "Desligado"
	hud_label.text = "%s | %s (%s)\nMapa: %s | Grid: (%d, %d) | Jogadores neste servidor: %d" % [
		my_char_name, my_realm_name, status, MAP_ID, my_pos.x, my_pos.y, players.size()
	]

func is_walkable(tile: Vector2i) -> bool:
	if not grid.has(tile):
		return false
	if tile in torches:
		return false
	var t: int = grid[tile]
	return t == TileType.GRASS or t == TileType.STONE_PATH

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
