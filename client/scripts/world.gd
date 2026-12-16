extends Node3D

const TILE_SIZE := 2.0
const MAP_WIDTH := 24
const MAP_HEIGHT := 18
const MAP_ID := "starter_village"

const PlayerScript := preload("res://scripts/player.gd")
const MinimapScript := preload("res://scripts/minimap.gd")

enum TileType { GRASS, STONE_PATH, WALL, WATER }

var grid: Dictionary = {}
var wall_blocks: Array[Rect2i] = [
	Rect2i(3, 3, 4, 3),
	Rect2i(16, 3, 4, 3),
	Rect2i(3, 12, 3, 3),
	Rect2i(17, 12, 4, 3),
]
var torches: Array[Vector2i] = [
	Vector2i(8, 8),
	Vector2i(13, 8),
	Vector2i(8, 12),
	Vector2i(13, 12),
]

var torch_lights: Array[OmniLight3D] = []
var flicker_time: float = 0.0

var ws := WebSocketPeer.new()
var ws_connected: bool = false
var ws_closed_notified: bool = false

var my_char_id: int = 0
var my_char_name: String = ""
var my_realm_name: String = ""
var my_level: int = 1
var my_hp: int = 100
var my_max_hp: int = 100
var my_mp: int = 50
var my_max_mp: int = 50
var my_gold: int = 0
var my_pos: Vector2i = Vector2i(10, 10)
var players: Dictionary = {}

var name_level_label: Label = null
var realm_status_label: Label = null
var coords_label: Label = null
var gold_label: Label = null
var players_count_label: Label = null
var hp_bar: ProgressBar = null
var mp_bar: ProgressBar = null
var minimap_view = null
var chat_log: RichTextLabel = null
var chat_input: LineEdit = null

func _ready() -> void:
	if Session.token == "" or Session.selected_character.is_empty():
		get_tree().change_scene_to_file("res://scenes/login.tscn")
		return

	var ch: Dictionary = Session.selected_character
	my_char_id = int(ch.get("id", 0))
	my_char_name = str(ch.get("name", "Aventureiro"))
	my_realm_name = str(ch.get("realm_name", ch.get("realm_code", "normal")))
	my_level = int(ch.get("level", 1))
	my_hp = int(ch.get("hp", 100))
	my_max_hp = max(1, int(ch.get("max_hp", 100)))
	my_mp = int(ch.get("mp", 50))
	my_max_mp = max(1, int(ch.get("max_mp", 50)))
	my_gold = int(ch.get("gold", 0))
	my_pos = Vector2i(int(ch.get("pos_x", 10)), int(ch.get("pos_y", 10)))

	_generate_starter_village()
	_setup_environment()
	_build_3d_world()
	_setup_hud()
	_connect_ws()

func _make_toon_mat(color: Color, roughness: float = 0.82, metallic: float = 0.0, with_outline: bool = true, outline_size: float = 0.04) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	mat.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	mat.specular_mode = BaseMaterial3D.SPECULAR_TOON
	if with_outline:
		var outline := StandardMaterial3D.new()
		outline.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		outline.cull_mode = BaseMaterial3D.CULL_FRONT
		outline.albedo_color = Color(0.06, 0.06, 0.08)
		outline.grow = true
		outline.grow_amount = outline_size
		mat.next_pass = outline
	return mat

func _make_emissive_mat(color: Color, energy: float = 2.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = energy
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return mat

func _setup_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.11, 0.15, 0.21)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.32, 0.40, 0.54)
	env.ambient_light_energy = 0.72
	env.tonemap_mode = Environment.TONE_MAPPER_ACES

	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color(0.76, 0.84, 0.98)
	sun.light_energy = 1.05
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.62
	sun.rotation_degrees = Vector3(-50.0, -35.0, 0.0)
	add_child(sun)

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

	for rect in wall_blocks:
		for wy in range(rect.position.y, rect.position.y + rect.size.y):
			for wx in range(rect.position.x, rect.position.x + rect.size.x):
				grid[Vector2i(wx, wy)] = TileType.WALL

func _build_3d_world() -> void:
	var world_w: float = float(MAP_WIDTH) * TILE_SIZE
	var world_h: float = float(MAP_HEIGHT) * TILE_SIZE
	var center_x: float = (float(MAP_WIDTH) - 1.0) * 0.5 * TILE_SIZE
	var center_z: float = (float(MAP_HEIGHT) - 1.0) * 0.5 * TILE_SIZE

	# Floresta externa ao redor da ilha (moldura escura)
	var outer_ground := MeshInstance3D.new()
	var outer_plane := PlaneMesh.new()
	outer_plane.size = Vector2(world_w + 48.0, world_h + 48.0)
	outer_ground.mesh = outer_plane
	outer_ground.material_override = _make_toon_mat(Color(0.15, 0.25, 0.16), 0.95, 0.0, false)
	outer_ground.position = Vector3(center_x, -0.45, center_z)
	add_child(outer_ground)

	# Plano da agua (canal ao redor da vila)
	var water_mesh := PlaneMesh.new()
	water_mesh.size = Vector2(world_w + 6.0, world_h + 6.0)
	var water_mat := StandardMaterial3D.new()
	water_mat.albedo_color = Color(0.14, 0.30, 0.42, 0.92)
	water_mat.roughness = 0.16
	water_mat.metallic = 0.25
	var water := MeshInstance3D.new()
	water.mesh = water_mesh
	water.material_override = water_mat
	water.position = Vector3(center_x, -0.24, center_z)
	add_child(water)

	# Ilha principal de grama elevada sobre o rio
	var island_mesh := BoxMesh.new()
	island_mesh.size = Vector3(float(MAP_WIDTH - 2) * TILE_SIZE + 0.6, 0.5, float(MAP_HEIGHT - 2) * TILE_SIZE + 0.6)
	var island := MeshInstance3D.new()
	island.mesh = island_mesh
	island.material_override = _make_toon_mat(Color(0.24, 0.36, 0.21), 0.92, 0.0, false)
	island.position = Vector3(center_x, -0.25, center_z)
	add_child(island)

	# Margens de terra/pedra da ilha
	var bank_mesh := BoxMesh.new()
	bank_mesh.size = Vector3(float(MAP_WIDTH - 2) * TILE_SIZE + 1.1, 0.36, float(MAP_HEIGHT - 2) * TILE_SIZE + 1.1)
	var bank := MeshInstance3D.new()
	bank.mesh = bank_mesh
	bank.material_override = _make_toon_mat(Color(0.28, 0.23, 0.17), 0.95, 0.0, false)
	bank.position = Vector3(center_x, -0.34, center_z)
	add_child(bank)

	# Lajes organicas de pedra para praca e estradas (MultiMesh = 1 draw call)
	var stone_transforms: Array[Transform3D] = []
	var stone_colors: Array[Color] = []
	var tuft_transforms: Array[Transform3D] = []
	var tuft_colors: Array[Color] = []

	for raw_pos in grid.keys():
		var pos: Vector2i = raw_pos
		var t: int = int(grid[pos])
		var wx: float = float(pos.x) * TILE_SIZE
		var wz: float = float(pos.y) * TILE_SIZE
		var h: int = (pos.x * 73 + pos.y * 37) % 19

		if t == TileType.STONE_PATH:
			var dirt_base := MeshInstance3D.new()
			var dbox := BoxMesh.new()
			dbox.size = Vector3(TILE_SIZE + 0.06, 0.04, TILE_SIZE + 0.06)
			dirt_base.mesh = dbox
			dirt_base.material_override = _make_toon_mat(Color(0.29, 0.25, 0.20), 0.95, 0.0, false)
			dirt_base.position = Vector3(wx, 0.01, wz)
			add_child(dirt_base)

			var offsets: Array[Vector2] = [
				Vector2(-0.46, -0.44),
				Vector2(0.45, -0.42),
				Vector2(-0.42, 0.46),
				Vector2(0.44, 0.44),
			]
			for i in range(offsets.size()):
				var off: Vector2 = offsets[i]
				var seed_val: int = (pos.x * 31 + pos.y * 17 + i * 13) % 11
				var sx: float = 0.78 + float(seed_val % 3) * 0.06
				var sz: float = 0.76 + float((seed_val + 1) % 3) * 0.06
				var sy: float = 0.07 + float(seed_val % 2) * 0.02
				var yaw: float = float((seed_val % 5) - 2) * 0.045
				var basis := Basis.from_euler(Vector3(0.0, yaw, 0.0)).scaled(Vector3(sx, sy, sz))
				var origin := Vector3(wx + off.x, 0.04, wz + off.y)
				stone_transforms.append(Transform3D(basis, origin))
				var shade: float = 0.44 + float(seed_val % 4) * 0.035
				stone_colors.append(Color(shade, shade + 0.01, shade + 0.03))
		elif t == TileType.GRASS and h < 6:
			var yaw_g: float = float(h) * 0.8
			var basis_g := Basis.from_euler(Vector3(0.0, yaw_g, 0.0)).scaled(Vector3(0.55, 0.14, 0.55))
			var ox: float = float((h % 3) - 1) * 0.35
			var oz: float = float(((h + 1) % 3) - 1) * 0.35
			tuft_transforms.append(Transform3D(basis_g, Vector3(wx + ox, 0.05, wz + oz)))
			if h == 0:
				tuft_colors.append(Color(0.32, 0.48, 0.25))
			else:
				tuft_colors.append(Color(0.20, 0.33, 0.18))

	_spawn_multimesh_boxes(stone_transforms, stone_colors, 0.88)
	_spawn_multimesh_boxes(tuft_transforms, tuft_colors, 0.95)

	# Casas medievais 3D nos blocos de parede
	for i in range(wall_blocks.size()):
		_build_medieval_house(wall_blocks[i], i)

	# 4 Braseiros na praca central
	for t_pos in torches:
		_build_brazier(t_pos)

	# Pontes de madeira nas saidas da estrada (visual de conexao)
	_build_bridge(Vector3(10.5 * TILE_SIZE, -0.02, 0.0), Vector3(4.2, 0.22, 3.0))
	_build_bridge(Vector3(10.5 * TILE_SIZE, -0.02, float(MAP_HEIGHT - 1) * TILE_SIZE), Vector3(4.2, 0.22, 3.0))
	_build_bridge(Vector3(0.0, -0.02, 10.0 * TILE_SIZE), Vector3(3.0, 0.22, 2.8))
	_build_bridge(Vector3(float(MAP_WIDTH - 1) * TILE_SIZE, -0.02, 10.0 * TILE_SIZE), Vector3(3.0, 0.22, 2.8))

	# Floresta de pinheiros nordicos ao redor da ilha (fora da area andavel)
	_build_outer_forest()

func _spawn_multimesh_boxes(transforms: Array[Transform3D], colors: Array[Color], roughness: float) -> void:
	if transforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.instance_count = transforms.size()
	var box := BoxMesh.new()
	box.size = Vector3(1.0, 1.0, 1.0)
	mm.mesh = box
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_color(i, colors[i])

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = roughness
	mat.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON

	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)

func _add_mesh(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi

func _build_medieval_house(rect: Rect2i, idx: int) -> void:
	var house := Node3D.new()
	var cx: float = (float(rect.position.x) + float(rect.size.x - 1) * 0.5) * TILE_SIZE
	var cz: float = (float(rect.position.y) + float(rect.size.y - 1) * 0.5) * TILE_SIZE
	house.position = Vector3(cx, 0.0, cz)
	add_child(house)

	var w: float = float(rect.size.x) * TILE_SIZE - 0.55
	var d: float = float(rect.size.y) * TILE_SIZE - 0.55
	var wall_h: float = 2.6

	var stone_base_mat := _make_toon_mat(Color(0.36, 0.37, 0.41), 0.9, 0.0, true, 0.045)
	var plaster_mat := _make_toon_mat(Color(0.68, 0.62, 0.52), 0.88, 0.0, true, 0.045)
	var timber_mat := _make_toon_mat(Color(0.24, 0.16, 0.11), 0.85, 0.0, true, 0.03)
	var roof_col: Color = Color(0.26, 0.29, 0.35) if idx % 2 == 0 else Color(0.36, 0.23, 0.20)
	var roof_mat := _make_toon_mat(roof_col, 0.85, 0.0, true, 0.05)
	var door_mat := _make_toon_mat(Color(0.34, 0.21, 0.12), 0.85, 0.0, true, 0.025)
	var win_glow := _make_emissive_mat(Color(1.0, 0.74, 0.30), 2.4)

	# Fundacao de pedra
	var base_box := BoxMesh.new()
	base_box.size = Vector3(w + 0.18, 0.65, d + 0.18)
	_add_mesh(house, base_box, stone_base_mat, Vector3(0.0, 0.325, 0.0))

	# Corpo da casa (reboco)
	var body_box := BoxMesh.new()
	body_box.size = Vector3(w, wall_h, d)
	_add_mesh(house, body_box, plaster_mat, Vector3(0.0, 0.65 + wall_h * 0.5, 0.0))

	# Vigas de enxaimel nos 4 cantos
	var post := BoxMesh.new()
	post.size = Vector3(0.22, wall_h + 0.1, 0.22)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_add_mesh(house, post, timber_mat, Vector3(sx * (w * 0.5), 0.65 + wall_h * 0.5, sz * (d * 0.5)))

	# Telhado de duas aguas (PrismMesh)
	var roof := PrismMesh.new()
	roof.size = Vector3(d + 0.85, 2.25, w + 0.95)
	_add_mesh(house, roof, roof_mat, Vector3(0.0, 0.65 + wall_h + 1.05, 0.0), Vector3(0.0, 90.0, 0.0))

	# Chamine de pedra
	var chim := BoxMesh.new()
	chim.size = Vector3(0.75, 1.85, 0.75)
	_add_mesh(house, chim, stone_base_mat, Vector3(-w * 0.28, 0.65 + wall_h + 1.5, -d * 0.18))

	# Porta e janelas quentes voltadas para a praca (+Z e +X)
	var door := BoxMesh.new()
	door.size = Vector3(1.05, 1.75, 0.14)
	_add_mesh(house, door, door_mat, Vector3(0.0, 0.92, d * 0.5 + 0.04))

	var win_mesh := BoxMesh.new()
	win_mesh.size = Vector3(0.72, 0.78, 0.12)
	var frame_mesh := BoxMesh.new()
	frame_mesh.size = Vector3(0.88, 0.94, 0.10)

	_add_mesh(house, frame_mesh, timber_mat, Vector3(-w * 0.28, 1.85, d * 0.5 + 0.02))
	_add_mesh(house, win_mesh, win_glow, Vector3(-w * 0.28, 1.85, d * 0.5 + 0.05))
	_add_mesh(house, frame_mesh, timber_mat, Vector3(w * 0.28, 1.85, d * 0.5 + 0.02))
	_add_mesh(house, win_mesh, win_glow, Vector3(w * 0.28, 1.85, d * 0.5 + 0.05))

	_add_mesh(house, frame_mesh, timber_mat, Vector3(w * 0.5 + 0.02, 1.85, 0.0), Vector3(0.0, 90.0, 0.0))
	_add_mesh(house, win_mesh, win_glow, Vector3(w * 0.5 + 0.05, 1.85, 0.0), Vector3(0.0, 90.0, 0.0))

	# Barril e caixa de madeira encostados na lateral da casa
	var barrel := CylinderMesh.new()
	barrel.top_radius = 0.28
	barrel.bottom_radius = 0.26
	barrel.height = 0.72
	_add_mesh(house, barrel, door_mat, Vector3(-w * 0.36, 0.36, d * 0.5 + 0.30))

	var crate := BoxMesh.new()
	crate.size = Vector3(0.62, 0.62, 0.62)
	_add_mesh(house, crate, timber_mat, Vector3(w * 0.34, 0.31, d * 0.5 + 0.32), Vector3(0.0, 12.0, 0.0))

	var win_light := OmniLight3D.new()
	win_light.position = Vector3(0.0, 1.9, d * 0.5 + 1.2)
	win_light.light_color = Color(1.0, 0.68, 0.30)
	win_light.light_energy = 1.65
	win_light.omni_range = 7.5
	house.add_child(win_light)

func _build_brazier(tile_pos: Vector2i) -> void:
	var root := Node3D.new()
	root.position = Vector3(float(tile_pos.x) * TILE_SIZE, 0.0, float(tile_pos.y) * TILE_SIZE)
	add_child(root)

	var stone_mat := _make_toon_mat(Color(0.38, 0.40, 0.44), 0.85, 0.0, true, 0.03)
	var iron_mat := _make_toon_mat(Color(0.16, 0.17, 0.20), 0.5, 0.6, true, 0.025)
	var fire_mat := _make_emissive_mat(Color(1.0, 0.58, 0.14), 3.0)

	var ped := CylinderMesh.new()
	ped.top_radius = 0.28
	ped.bottom_radius = 0.38
	ped.height = 0.75
	_add_mesh(root, ped, stone_mat, Vector3(0.0, 0.375, 0.0))

	var bowl := CylinderMesh.new()
	bowl.top_radius = 0.42
	bowl.bottom_radius = 0.22
	bowl.height = 0.30
	_add_mesh(root, bowl, iron_mat, Vector3(0.0, 0.88, 0.0))

	var flame := SphereMesh.new()
	flame.radius = 0.26
	flame.height = 0.58
	_add_mesh(root, flame, fire_mat, Vector3(0.0, 1.15, 0.0))

	var light := OmniLight3D.new()
	light.position = Vector3(0.0, 1.85, 0.0)
	light.light_color = Color(1.0, 0.62, 0.24)
	light.light_energy = 2.8
	light.omni_range = 9.5
	root.add_child(light)
	torch_lights.append(light)

	var embers := CPUParticles3D.new()
	embers.position = Vector3(0.0, 1.25, 0.0)
	var pmesh := BoxMesh.new()
	pmesh.size = Vector3(0.09, 0.09, 0.09)
	pmesh.material = _make_emissive_mat(Color(1.0, 0.76, 0.25), 2.5)
	embers.mesh = pmesh
	embers.amount = 14
	embers.lifetime = 1.15
	embers.direction = Vector3(0.0, 1.0, 0.0)
	embers.spread = 24.0
	embers.gravity = Vector3(0.0, 0.6, 0.0)
	embers.initial_velocity_min = 0.7
	embers.initial_velocity_max = 1.6
	root.add_child(embers)

func _build_bridge(pos: Vector3, sz: Vector3) -> void:
	var wood_mat := _make_toon_mat(Color(0.38, 0.25, 0.15), 0.88, 0.0, true, 0.035)
	var deck := BoxMesh.new()
	deck.size = sz
	_add_mesh(self, deck, wood_mat, pos)

func _build_outer_forest() -> void:
	var trunk_mat := _make_toon_mat(Color(0.28, 0.19, 0.12), 0.9, 0.0, true, 0.035)
	var pine_mat_1 := _make_toon_mat(Color(0.14, 0.29, 0.19), 0.88, 0.0, true, 0.05)
	var pine_mat_2 := _make_toon_mat(Color(0.18, 0.34, 0.22), 0.88, 0.0, true, 0.05)

	var tree_coords: Array[Vector2] = []
	for gx in range(-2, MAP_WIDTH + 3, 2):
		if gx < 9 or gx > 12:
			tree_coords.append(Vector2(float(gx), -1.8))
			tree_coords.append(Vector2(float(gx) + 0.6, float(MAP_HEIGHT) + 0.9))
	for gy in range(0, MAP_HEIGHT, 2):
		if gy < 8 or gy > 12:
			tree_coords.append(Vector2(-1.8, float(gy)))
			tree_coords.append(Vector2(float(MAP_WIDTH) + 0.9, float(gy) + 0.4))

	for i in range(tree_coords.size()):
		var c: Vector2 = tree_coords[i]
		var tree := Node3D.new()
		var scale_f: float = 0.85 + float(i % 4) * 0.15
		tree.position = Vector3(c.x * TILE_SIZE, -0.45, c.y * TILE_SIZE)
		tree.scale = Vector3(scale_f, scale_f, scale_f)
		add_child(tree)

		var trunk := CylinderMesh.new()
		trunk.top_radius = 0.22
		trunk.bottom_radius = 0.30
		trunk.height = 1.4
		_add_mesh(tree, trunk, trunk_mat, Vector3(0.0, 0.7, 0.0))

		var pmat: Material = pine_mat_1 if i % 2 == 0 else pine_mat_2
		var cone1 := CylinderMesh.new()
		cone1.top_radius = 0.05
		cone1.bottom_radius = 1.35
		cone1.height = 2.0
		_add_mesh(tree, cone1, pmat, Vector3(0.0, 2.0, 0.0))

		var cone2 := CylinderMesh.new()
		cone2.top_radius = 0.05
		cone2.bottom_radius = 1.0
		cone2.height = 1.7
		_add_mesh(tree, cone2, pmat, Vector3(0.0, 3.1, 0.0))

func _connect_ws() -> void:
	var ws_url: String = "%s/ws?token=%s&character_id=%d" % [
		Session.get_ws_url(),
		Session.token.uri_encode(),
		my_char_id
	]
	_append_chat("[Sistema] A ligar a %s..." % my_realm_name)
	var err: int = ws.connect_to_url(ws_url)
	if err != OK:
		_append_chat("[Sistema] Erro ao iniciar ligacao WebSocket (%d)." % err)

func _process(delta: float) -> void:
	flicker_time += delta
	for i in range(torch_lights.size()):
		var light: OmniLight3D = torch_lights[i]
		light.light_energy = 2.7 + sin(flicker_time * 7.0 + float(i) * 1.7) * 0.35 + sin(flicker_time * 13.5 + float(i)) * 0.12

	ws.poll()
	var state: int = ws.get_ready_state()

	if state == WebSocketPeer.STATE_OPEN:
		if not ws_connected:
			ws_connected = true
			_update_hud()
		while ws.get_available_packet_count() > 0:
			var raw: String = ws.get_packet().get_string_from_utf8()
			var parsed = JSON.parse_string(raw)
			if parsed is Dictionary:
				_handle_server_message(parsed)
	elif state == WebSocketPeer.STATE_CLOSED and not ws_closed_notified:
		ws_closed_notified = true
		ws_connected = false
		_append_chat("[Sistema] Ligacao encerrada pelo servidor.")
		_update_hud()

func _handle_server_message(msg: Dictionary) -> void:
	var msg_type: String = str(msg.get("type", ""))
	match msg_type:
		"welcome":
			for raw_cid in players.keys():
				players[raw_cid].queue_free()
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
				var p_name: String = str(p.get("name", "Jogador"))
				_append_chat("[Sistema] %s entrou no mundo." % p_name)
				_update_hud()

		"player_moved":
			var cid: int = int(msg.get("character_id", 0))
			var pos := Vector2i(int(msg.get("pos_x", 10)), int(msg.get("pos_y", 10)))
			if players.has(cid):
				players[cid].move_to_server_pos(pos)
			if cid == my_char_id:
				my_pos = pos
				_update_hud()
			else:
				_refresh_minimap()

		"player_left":
			var cid: int = int(msg.get("character_id", 0))
			if players.has(cid):
				var p_name: String = players[cid].character_name
				players[cid].queue_free()
				players.erase(cid)
				_append_chat("[Sistema] %s saiu do mundo." % p_name)
				_update_hud()

		"chat":
			var sender: String = str(msg.get("name", "???"))
			var text: String = str(msg.get("text", ""))
			_append_chat("[%s]: %s" % [sender, text])

func _spawn_or_update_player(p: Dictionary) -> void:
	var cid: int = int(p.get("character_id", 0))
	if cid == 0:
		return
	var pos := Vector2i(int(p.get("pos_x", 10)), int(p.get("pos_y", 10)))
	if players.has(cid):
		players[cid].move_to_server_pos(pos)
		return

	var p_name: String = str(p.get("name", "Jogador"))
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
	var clean: String = text.strip_edges()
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

func _make_panel_style(bg: Color, border: Color, radius: int = 8) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = bg
	st.border_color = border
	st.set_border_width_all(2)
	st.set_corner_radius_all(radius)
	st.set_content_margin_all(10)
	return st

func _make_bar_style(col: Color) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = col
	st.set_corner_radius_all(4)
	return st

func _setup_hud() -> void:
	var canvas := CanvasLayer.new()
	canvas.layer = 10
	add_child(canvas)

	var frame_style := _make_panel_style(Color(0.07, 0.08, 0.11, 0.88), Color(0.46, 0.42, 0.32), 8)
	var dark_bg := _make_bar_style(Color(0.11, 0.12, 0.15, 0.95))

	# 1. TOPO ESQUERDO: Retrato + Nome/Nivel + HP/MP + Realm
	var unit_panel := PanelContainer.new()
	unit_panel.position = Vector2(16, 16)
	unit_panel.custom_minimum_size = Vector2(290, 88)
	unit_panel.add_theme_stylebox_override("panel", frame_style)
	canvas.add_child(unit_panel)

	var unit_row := HBoxContainer.new()
	unit_row.add_theme_constant_override("separation", 12)
	unit_panel.add_child(unit_row)

	var portrait := PanelContainer.new()
	portrait.custom_minimum_size = Vector2(60, 60)
	portrait.add_theme_stylebox_override("panel", _make_panel_style(Color(0.14, 0.22, 0.34, 1.0), Color(0.74, 0.62, 0.36), 30))
	var p_lbl := Label.new()
	p_lbl.text = my_char_name.substr(0, 1).to_upper()
	p_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	p_lbl.add_theme_font_size_override("font_size", 24)
	p_lbl.add_theme_color_override("font_color", Color(0.96, 0.90, 0.72))
	portrait.add_child(p_lbl)
	unit_row.add_child(portrait)

	var bars_col := VBoxContainer.new()
	bars_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bars_col.add_theme_constant_override("separation", 4)
	unit_row.add_child(bars_col)

	name_level_label = Label.new()
	name_level_label.add_theme_font_size_override("font_size", 14)
	name_level_label.add_theme_color_override("font_color", Color(0.96, 0.94, 0.88))
	bars_col.add_child(name_level_label)

	hp_bar = ProgressBar.new()
	hp_bar.custom_minimum_size = Vector2(0, 14)
	hp_bar.show_percentage = false
	hp_bar.max_value = my_max_hp
	hp_bar.value = my_hp
	hp_bar.add_theme_stylebox_override("background", dark_bg)
	hp_bar.add_theme_stylebox_override("fill", _make_bar_style(Color(0.76, 0.16, 0.16)))
	bars_col.add_child(hp_bar)

	mp_bar = ProgressBar.new()
	mp_bar.custom_minimum_size = Vector2(0, 11)
	mp_bar.show_percentage = false
	mp_bar.max_value = my_max_mp
	mp_bar.value = my_mp
	mp_bar.add_theme_stylebox_override("background", dark_bg)
	mp_bar.add_theme_stylebox_override("fill", _make_bar_style(Color(0.18, 0.46, 0.84)))
	bars_col.add_child(mp_bar)

	realm_status_label = Label.new()
	realm_status_label.add_theme_font_size_override("font_size", 11)
	realm_status_label.add_theme_color_override("font_color", Color(0.68, 0.84, 0.68))
	bars_col.add_child(realm_status_label)

	# 2. TOPO DIREITO: Minimapa circular + Coordenadas + Zona + Sair
	var right_col := VBoxContainer.new()
	right_col.anchor_left = 1.0
	right_col.anchor_right = 1.0
	right_col.offset_left = -205
	right_col.offset_top = 14
	right_col.offset_right = -16
	right_col.offset_bottom = 290
	right_col.add_theme_constant_override("separation", 8)
	canvas.add_child(right_col)

	var map_center := CenterContainer.new()
	right_col.add_child(map_center)

	minimap_view = MinimapScript.new()
	minimap_view.custom_minimum_size = Vector2(148, 148)
	minimap_view.configure(MAP_WIDTH, MAP_HEIGHT, grid, my_char_id)
	map_center.add_child(minimap_view)

	var info_panel := PanelContainer.new()
	info_panel.add_theme_stylebox_override("panel", frame_style)
	right_col.add_child(info_panel)

	var info_box := VBoxContainer.new()
	info_box.add_theme_constant_override("separation", 4)
	info_panel.add_child(info_box)

	var zone_title := Label.new()
	zone_title.text = "STARTER VILLAGE"
	zone_title.add_theme_font_size_override("font_size", 12)
	zone_title.add_theme_color_override("font_color", Color(0.95, 0.80, 0.42))
	info_box.add_child(zone_title)

	coords_label = Label.new()
	coords_label.add_theme_font_size_override("font_size", 11)
	info_box.add_child(coords_label)

	players_count_label = Label.new()
	players_count_label.add_theme_font_size_override("font_size", 11)
	players_count_label.add_theme_color_override("font_color", Color(0.76, 0.82, 0.90))
	info_box.add_child(players_count_label)

	var exit_btn := Button.new()
	exit_btn.text = "Sair para Personagens"
	exit_btn.focus_mode = Control.FOCUS_NONE
	exit_btn.pressed.connect(_on_disconnect_pressed)
	info_box.add_child(exit_btn)

	# 3. BASE ESQUERDA: Chat escuro estilo ARPG
	var chat_panel := PanelContainer.new()
	chat_panel.anchor_top = 1.0
	chat_panel.anchor_bottom = 1.0
	chat_panel.offset_left = 16
	chat_panel.offset_top = -195
	chat_panel.offset_right = 370
	chat_panel.offset_bottom = -14
	chat_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.05, 0.06, 0.08, 0.80), Color(0.32, 0.34, 0.38), 6))
	canvas.add_child(chat_panel)

	var chat_box := VBoxContainer.new()
	chat_box.add_theme_constant_override("separation", 6)
	chat_panel.add_child(chat_box)

	chat_log = RichTextLabel.new()
	chat_log.bbcode_enabled = false
	chat_log.scroll_following = true
	chat_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	chat_log.add_theme_font_size_override("normal_font_size", 12)
	chat_box.add_child(chat_log)

	chat_input = LineEdit.new()
	chat_input.placeholder_text = "Prima Enter para escrever no chat..."
	chat_input.text_submitted.connect(_send_chat)
	chat_box.add_child(chat_input)

	# 4. BASE CENTRAL: Barra de XP + Hotbar estilo WoW (pronta para a Fase 4)
	var hotbar_wrap := PanelContainer.new()
	hotbar_wrap.anchor_left = 0.5
	hotbar_wrap.anchor_right = 0.5
	hotbar_wrap.anchor_top = 1.0
	hotbar_wrap.anchor_bottom = 1.0
	hotbar_wrap.offset_left = -225
	hotbar_wrap.offset_right = 225
	hotbar_wrap.offset_top = -76
	hotbar_wrap.offset_bottom = -12
	hotbar_wrap.add_theme_stylebox_override("panel", frame_style)
	canvas.add_child(hotbar_wrap)

	var hb_col := VBoxContainer.new()
	hb_col.add_theme_constant_override("separation", 5)
	hotbar_wrap.add_child(hb_col)

	var xp_bar := ProgressBar.new()
	xp_bar.custom_minimum_size = Vector2(0, 6)
	xp_bar.show_percentage = false
	xp_bar.max_value = 100
	xp_bar.value = 15
	xp_bar.add_theme_stylebox_override("background", dark_bg)
	xp_bar.add_theme_stylebox_override("fill", _make_bar_style(Color(0.24, 0.72, 0.34)))
	hb_col.add_child(xp_bar)

	var slots_row := HBoxContainer.new()
	slots_row.alignment = BoxContainer.ALIGNMENT_CENTER
	slots_row.add_theme_constant_override("separation", 6)
	hb_col.add_child(slots_row)

	var slot_labels: Array[String] = ["1\nEsp", "2\nRuna", "3\nCura", "4", "5", "6", "7", "8", "9", "0"]
	for i in range(slot_labels.size()):
		var slot := PanelContainer.new()
		slot.custom_minimum_size = Vector2(36, 36)
		var border_col: Color = Color(0.76, 0.62, 0.32) if i < 3 else Color(0.32, 0.34, 0.38)
		slot.add_theme_stylebox_override("panel", _make_panel_style(Color(0.10, 0.12, 0.16, 0.95), border_col, 4))
		var slbl := Label.new()
		slbl.text = slot_labels[i]
		slbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		slbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		slbl.add_theme_font_size_override("font_size", 9)
		slbl.add_theme_color_override("font_color", Color(0.92, 0.88, 0.76) if i < 3 else Color(0.55, 0.58, 0.64))
		slot.add_child(slbl)
		slots_row.add_child(slot)

	# 5. BASE DIREITA: Ouro (GP)
	var gold_panel := PanelContainer.new()
	gold_panel.anchor_left = 1.0
	gold_panel.anchor_right = 1.0
	gold_panel.anchor_top = 1.0
	gold_panel.anchor_bottom = 1.0
	gold_panel.offset_left = -135
	gold_panel.offset_right = -16
	gold_panel.offset_top = -54
	gold_panel.offset_bottom = -14
	gold_panel.add_theme_stylebox_override("panel", frame_style)
	canvas.add_child(gold_panel)

	gold_label = Label.new()
	gold_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gold_label.add_theme_font_size_override("font_size", 14)
	gold_label.add_theme_color_override("font_color", Color(0.96, 0.80, 0.34))
	gold_panel.add_child(gold_label)

	_update_hud()

func _append_chat(line: String) -> void:
	if chat_log != null:
		chat_log.add_text(line + "\n")

func _refresh_minimap() -> void:
	if minimap_view == null:
		return
	var positions: Dictionary = {}
	for raw_cid in players.keys():
		var cid: int = int(raw_cid)
		positions[cid] = players[raw_cid].grid_pos
	minimap_view.update_players(positions)

func _update_hud() -> void:
	var status: String = "Online" if ws_connected else "A ligar..."
	if ws_closed_notified:
		status = "Desligado"

	if name_level_label != null:
		name_level_label.text = "%s - Nv. %d" % [my_char_name, my_level]
	if realm_status_label != null:
		realm_status_label.text = "%s (%s)" % [my_realm_name, status]
	if coords_label != null:
		coords_label.text = "X: %d, Y: %d  (Zona Segura)" % [my_pos.x, my_pos.y]
	if players_count_label != null:
		players_count_label.text = "Jogadores online: %d" % players.size()
	if gold_label != null:
		gold_label.text = "%d GP" % my_gold
	_refresh_minimap()

func is_walkable(tile: Vector2i) -> bool:
	if not grid.has(tile):
		return false
	if tile in torches:
		return false
	var t: int = int(grid[tile])
	return t == TileType.GRASS or t == TileType.STONE_PATH
