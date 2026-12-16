extends Control

var http: HTTPRequest
var current_request := ""

var server_input: LineEdit
var email_input: LineEdit
var password_input: LineEdit
var login_btn: Button
var login_box: VBoxContainer

var chars_box: VBoxContainer
var account_label: Label
var chars_list: VBoxContainer
var status_label: Label

func _ready() -> void:
	_build_ui()
	http = HTTPRequest.new()
	add_child(http)
	http.request_completed.connect(_on_request_completed)

	if Session.token != "":
		_show_characters_panel()
		_fetch_characters()
	else:
		_show_login_panel()

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.07, 0.11)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(560, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.12, 0.17)
	style.border_color = Color(0.82, 0.62, 0.28)
	style.set_border_width_all(1)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	panel.add_child(root)

	var title := Label.new()
	title.text = "PROJETO MMORPG"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(0.92, 0.72, 0.34))
	root.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Use a conta criada no Portal Web para entrar num servidor"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_color_override("font_color", Color(0.60, 0.68, 0.78))
	root.add_child(subtitle)

	var server_lbl := Label.new()
	server_lbl.text = "Endereço do Servidor (API):"
	server_lbl.add_theme_color_override("font_color", Color(0.75, 0.80, 0.88))
	root.add_child(server_lbl)

	server_input = LineEdit.new()
	server_input.text = Session.api_base
	server_input.placeholder_text = "http://localhost:8080"
	root.add_child(server_input)

	login_box = VBoxContainer.new()
	login_box.add_theme_constant_override("separation", 10)
	root.add_child(login_box)

	var email_lbl := Label.new()
	email_lbl.text = "E-mail:"
	login_box.add_child(email_lbl)

	email_input = LineEdit.new()
	email_input.text = Session.email if Session.email != "" else "eldrin@mmorpg.local"
	email_input.placeholder_text = "eldrin@mmorpg.local"
	login_box.add_child(email_input)

	var pass_lbl := Label.new()
	pass_lbl.text = "Palavra-passe:"
	login_box.add_child(pass_lbl)

	password_input = LineEdit.new()
	password_input.secret = true
	password_input.placeholder_text = "Introduza a sua palavra-passe"
	password_input.text_submitted.connect(func(_t: String) -> void: _on_login_pressed())
	login_box.add_child(password_input)

	login_btn = Button.new()
	login_btn.text = "Entrar na Conta"
	login_btn.custom_minimum_size = Vector2(0, 40)
	login_btn.pressed.connect(_on_login_pressed)
	login_box.add_child(login_btn)

	chars_box = VBoxContainer.new()
	chars_box.add_theme_constant_override("separation", 10)
	chars_box.visible = false
	root.add_child(chars_box)

	account_label = Label.new()
	account_label.add_theme_color_override("font_color", Color(0.50, 0.85, 0.65))
	chars_box.add_child(account_label)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 230)
	chars_box.add_child(scroll)

	chars_list = VBoxContainer.new()
	chars_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chars_list.add_theme_constant_override("separation", 8)
	scroll.add_child(chars_list)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	chars_box.add_child(actions)

	var refresh_btn := Button.new()
	refresh_btn.text = "Atualizar Lista"
	refresh_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	refresh_btn.pressed.connect(_fetch_characters)
	actions.add_child(refresh_btn)

	var logout_btn := Button.new()
	logout_btn.text = "Trocar de Conta"
	logout_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	logout_btn.pressed.connect(_on_logout_pressed)
	actions.add_child(logout_btn)

	status_label = Label.new()
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.add_theme_color_override("font_color", Color(0.88, 0.72, 0.42))
	root.add_child(status_label)

func _show_login_panel() -> void:
	login_box.visible = true
	chars_box.visible = false
	login_btn.disabled = false

func _show_characters_panel() -> void:
	login_box.visible = false
	chars_box.visible = true
	account_label.text = "Conta ligada: %s" % Session.email

func _set_status(msg: String, is_error := false) -> void:
	status_label.text = msg
	status_label.add_theme_color_override("font_color", Color(0.95, 0.45, 0.45) if is_error else Color(0.75, 0.85, 0.95))

func _on_login_pressed() -> void:
	Session.api_base = server_input.text.strip_edges().trim_suffix("/")
	var email := email_input.text.strip_edges()
	var password := password_input.text
	if email == "" or password == "":
		_set_status("Preencha o e-mail e a palavra-passe.", true)
		return

	login_btn.disabled = true
	_set_status("A autenticar em %s..." % Session.api_base)
	current_request = "login"
	var headers := PackedStringArray(["Content-Type: application/json"])
	var payload := JSON.stringify({"email": email, "password": password})
	var err := http.request(Session.api_base + "/api/login", headers, HTTPClient.METHOD_POST, payload)
	if err != OK:
		login_btn.disabled = false
		_set_status("Erro ao iniciar pedido HTTP (%d)." % err, true)

func _fetch_characters() -> void:
	Session.api_base = server_input.text.strip_edges().trim_suffix("/")
	_set_status("A carregar personagens...")
	current_request = "characters"
	var headers := PackedStringArray([
		"Content-Type: application/json",
		"Authorization: Bearer " + Session.token
	])
	var err := http.request(Session.api_base + "/api/characters", headers, HTTPClient.METHOD_GET)
	if err != OK:
		_set_status("Erro ao carregar personagens (%d)." % err, true)

func _on_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	login_btn.disabled = false
	if result != HTTPRequest.RESULT_SUCCESS:
		_set_status("Não foi possível ligar ao servidor. Verifique se o backend Go está ativo.", true)
		return

	var text := body.get_string_from_utf8()
	var parsed = JSON.parse_string(text)

	if current_request == "login":
		if response_code != 200 or not (parsed is Dictionary) or not parsed.has("token"):
			var err_msg := "Credenciais inválidas."
			if parsed is Dictionary and parsed.has("error"):
				err_msg = str(parsed["error"])
			_set_status(err_msg, true)
			return

		Session.token = str(parsed["token"])
		Session.email = str(parsed.get("email", email_input.text.strip_edges()))
		password_input.text = ""
		_show_characters_panel()
		_fetch_characters()
		return

	if current_request == "characters":
		if response_code == 401:
			Session.clear()
			_show_login_panel()
			_set_status("Sessão expirada. Inicie sessão novamente.", true)
			return
		if response_code != 200 or not (parsed is Array):
			_set_status("Erro ao obter lista de personagens (HTTP %d)." % response_code, true)
			return

		_populate_characters(parsed)
		_set_status("Escolha um personagem para entrar no mundo.")

func _populate_characters(chars: Array) -> void:
	for child in chars_list.get_children():
		child.queue_free()

	if chars.is_empty():
		var empty := Label.new()
		empty.text = "Nenhum personagem encontrado. Crie um no Portal Web (localhost:3000)."
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		chars_list.add_child(empty)
		return

	for item in chars:
		if not (item is Dictionary):
			continue
		var c: Dictionary = item
		var row_panel := PanelContainer.new()
		var row_style := StyleBoxFlat.new()
		row_style.bg_color = Color(0.13, 0.17, 0.24)
		row_style.border_color = Color(0.24, 0.32, 0.44)
		row_style.set_border_width_all(1)
		row_style.set_corner_radius_all(8)
		row_style.set_content_margin_all(10)
		row_panel.add_theme_stylebox_override("panel", row_style)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		row_panel.add_child(row)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info)

		var c_name := str(c.get("name", "Sem Nome"))
		var c_level := int(c.get("level", 1))
		var realm_name := str(c.get("realm_name", ""))
		var px := int(c.get("pos_x", 10))
		var py := int(c.get("pos_y", 10))
		var is_alive := bool(c.get("is_alive", true))

		var name_lbl := Label.new()
		name_lbl.text = "%s (Nv. %d)" % [c_name, c_level]
		name_lbl.add_theme_font_size_override("font_size", 16)
		info.add_child(name_lbl)

		var meta_lbl := Label.new()
		meta_lbl.text = "%s • Posição (%d, %d)" % [realm_name, px, py]
		meta_lbl.add_theme_color_override("font_color", Color(0.68, 0.76, 0.86))
		meta_lbl.add_theme_font_size_override("font_size", 12)
		info.add_child(meta_lbl)

		var play_btn := Button.new()
		play_btn.custom_minimum_size = Vector2(110, 36)
		if is_alive:
			play_btn.text = "Jogar"
			play_btn.pressed.connect(_on_play_character.bind(c))
		else:
			play_btn.text = "Caído"
			play_btn.disabled = true
		row.add_child(play_btn)

		chars_list.add_child(row_panel)

func _on_play_character(character_data: Dictionary) -> void:
	Session.selected_character = character_data
	get_tree().change_scene_to_file("res://scenes/world.tscn")

func _on_logout_pressed() -> void:
	Session.clear()
	_show_login_panel()
	_set_status("Sessão terminada.")
