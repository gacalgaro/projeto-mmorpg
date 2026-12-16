extends Node3D

const TILE_SIZE := 2.0
const MOVE_SPEED := 7.2
const MOVE_COOLDOWN := 0.14

var character_id: int = 0
var character_name: String = ""
var grid_pos: Vector2i = Vector2i(10, 10)
var is_local: bool = false
var world_ref = null

var target_world_pos: Vector3 = Vector3.ZERO
var move_timer: float = 0.0
var walk_phase: float = 0.0
var target_yaw: float = 0.0

var model_pivot: Node3D = null
var left_leg: MeshInstance3D = null
var right_leg: MeshInstance3D = null
var sword_arm: Node3D = null
var name_label: Label3D = null
var camera_rig: Node3D = null

func setup(cid: int, p_name: String, start_pos: Vector2i, local: bool, world) -> void:
	character_id = cid
	character_name = p_name
	grid_pos = start_pos
	is_local = local
	world_ref = world

	target_world_pos = _tile_to_world(start_pos)
	position = target_world_pos

	_build_knight_mesh()

	name_label = Label3D.new()
	name_label.text = character_name
	name_label.position = Vector3(0.0, 2.35, 0.0)
	name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_label.no_depth_test = true
	name_label.font_size = 38
	name_label.pixel_size = 0.008
	name_label.modulate = Color(0.95, 0.97, 1.0) if is_local else Color(1.0, 0.82, 0.72)
	name_label.outline_size = 10
	name_label.outline_modulate = Color(0.05, 0.05, 0.07, 0.95)
	add_child(name_label)

	if is_local:
		camera_rig = Node3D.new()
		camera_rig.name = "IsoCameraRig"
		add_child(camera_rig)

		var cam := Camera3D.new()
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.size = 16.5
		cam.near = 0.5
		cam.far = 140.0
		var cam_offset := Vector3(16.0, 18.5, 16.0)
		var look_target := Vector3(0.0, 0.7, 0.0)
		cam.transform = Transform3D(Basis.looking_at(look_target - cam_offset, Vector3.UP), cam_offset)
		cam.current = true
		camera_rig.add_child(cam)

func _make_toon_mat(color: Color, roughness: float = 0.7, metallic: float = 0.0, outline_size: float = 0.032) -> StandardMaterial3D:
	var outline := StandardMaterial3D.new()
	outline.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	outline.cull_mode = BaseMaterial3D.CULL_FRONT
	outline.albedo_color = Color(0.05, 0.05, 0.07)
	outline.grow = true
	outline.grow_amount = outline_size

	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	mat.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	mat.specular_mode = BaseMaterial3D.SPECULAR_TOON
	mat.next_pass = outline
	return mat

func _add_part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi

func _build_knight_mesh() -> void:
	model_pivot = Node3D.new()
	model_pivot.name = "KnightModel"
	add_child(model_pivot)

	var steel := _make_toon_mat(Color(0.56, 0.62, 0.70), 0.35, 0.55)
	var steel_dark := _make_toon_mat(Color(0.30, 0.34, 0.40), 0.5, 0.35)
	var gold := _make_toon_mat(Color(0.86, 0.68, 0.24), 0.3, 0.7)
	var leather := _make_toon_mat(Color(0.32, 0.21, 0.13), 0.85, 0.0)
	var horn_mat := _make_toon_mat(Color(0.88, 0.84, 0.74), 0.65, 0.0, 0.022)
	var cloak_col: Color = Color(0.18, 0.44, 0.82) if is_local else Color(0.76, 0.22, 0.22)
	var cloak_mat := _make_toon_mat(cloak_col, 0.85, 0.0)
	var blade_mat := _make_toon_mat(Color(0.74, 0.86, 0.96), 0.2, 0.8, 0.02)

	var leg_mesh := BoxMesh.new()
	leg_mesh.size = Vector3(0.24, 0.52, 0.26)
	left_leg = _add_part(model_pivot, leg_mesh, steel_dark, Vector3(-0.18, 0.26, 0.0))
	right_leg = _add_part(model_pivot, leg_mesh, steel_dark, Vector3(0.18, 0.26, 0.0))

	var torso := BoxMesh.new()
	torso.size = Vector3(0.68, 0.72, 0.44)
	_add_part(model_pivot, torso, steel, Vector3(0.0, 0.86, 0.0))

	var belt := BoxMesh.new()
	belt.size = Vector3(0.72, 0.14, 0.48)
	_add_part(model_pivot, belt, leather, Vector3(0.0, 0.56, 0.0))

	var buckle := BoxMesh.new()
	buckle.size = Vector3(0.18, 0.16, 0.08)
	_add_part(model_pivot, buckle, gold, Vector3(0.0, 0.56, 0.24))

	var pauldron := SphereMesh.new()
	pauldron.radius = 0.22
	pauldron.height = 0.36
	_add_part(model_pivot, pauldron, steel, Vector3(-0.44, 1.12, 0.0))
	_add_part(model_pivot, pauldron, steel, Vector3(0.44, 1.12, 0.0))

	var cloak := BoxMesh.new()
	cloak.size = Vector3(0.64, 0.84, 0.10)
	_add_part(model_pivot, cloak, cloak_mat, Vector3(0.0, 0.76, -0.28), Vector3(12.0, 0.0, 0.0))

	var helm := SphereMesh.new()
	helm.radius = 0.29
	helm.height = 0.56
	_add_part(model_pivot, helm, steel, Vector3(0.0, 1.50, 0.0))

	var visor := BoxMesh.new()
	visor.size = Vector3(0.36, 0.11, 0.14)
	_add_part(model_pivot, visor, _make_toon_mat(Color(0.08, 0.10, 0.14), 0.9, 0.0, 0.01), Vector3(0.0, 1.48, 0.24))

	var horn := CylinderMesh.new()
	horn.top_radius = 0.02
	horn.bottom_radius = 0.08
	horn.height = 0.34
	_add_part(model_pivot, horn, horn_mat, Vector3(-0.28, 1.68, 0.0), Vector3(0.0, 0.0, 38.0))
	_add_part(model_pivot, horn, horn_mat, Vector3(0.28, 1.68, 0.0), Vector3(0.0, 0.0, -38.0))

	sword_arm = Node3D.new()
	sword_arm.position = Vector3(0.46, 0.96, 0.08)
	model_pivot.add_child(sword_arm)

	var hilt := CylinderMesh.new()
	hilt.top_radius = 0.04
	hilt.bottom_radius = 0.04
	hilt.height = 0.26
	_add_part(sword_arm, hilt, leather, Vector3(0.0, -0.10, 0.18), Vector3(72.0, 0.0, 0.0))

	var guard := BoxMesh.new()
	guard.size = Vector3(0.28, 0.07, 0.08)
	_add_part(sword_arm, guard, gold, Vector3(0.0, -0.05, 0.32), Vector3(0.0, 0.0, 0.0))

	var blade := BoxMesh.new()
	blade.size = Vector3(0.09, 0.04, 0.88)
	_add_part(sword_arm, blade, blade_mat, Vector3(0.0, -0.02, 0.78), Vector3(-12.0, 0.0, 0.0))

	var shadow_disc := CylinderMesh.new()
	shadow_disc.top_radius = 0.56
	shadow_disc.bottom_radius = 0.56
	shadow_disc.height = 0.02
	var shadow_mat := StandardMaterial3D.new()
	shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shadow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shadow_mat.albedo_color = Color(0.0, 0.0, 0.0, 0.35)
	var shadow_mi := MeshInstance3D.new()
	shadow_mi.mesh = shadow_disc
	shadow_mi.material_override = shadow_mat
	shadow_mi.position = Vector3(0.0, 0.03, 0.0)
	shadow_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(shadow_mi)

func move_to_server_pos(new_pos: Vector2i) -> void:
	var diff: Vector2i = new_pos - grid_pos
	if diff != Vector2i.ZERO:
		target_yaw = atan2(float(diff.x), float(diff.y))
	grid_pos = new_pos
	target_world_pos = _tile_to_world(new_pos)

func _tile_to_world(tile: Vector2i) -> Vector3:
	return Vector3(float(tile.x) * TILE_SIZE, 0.0, float(tile.y) * TILE_SIZE)

func _process(delta: float) -> void:
	var dist: float = position.distance_to(target_world_pos)
	var moving: bool = dist > 0.03
	if moving:
		position = position.move_toward(target_world_pos, MOVE_SPEED * delta)
		walk_phase += delta * 14.0
		if model_pivot != null:
			model_pivot.position.y = abs(sin(walk_phase)) * 0.10
		if left_leg != null and right_leg != null:
			left_leg.rotation.x = sin(walk_phase) * 0.55
			right_leg.rotation.x = -sin(walk_phase) * 0.55
		if sword_arm != null:
			sword_arm.rotation.x = -sin(walk_phase) * 0.25
	else:
		position = target_world_pos
		walk_phase = 0.0
		if model_pivot != null:
			model_pivot.position.y = lerpf(model_pivot.position.y, 0.0, delta * 12.0)
		if left_leg != null and right_leg != null:
			left_leg.rotation.x = lerpf(left_leg.rotation.x, 0.0, delta * 12.0)
			right_leg.rotation.x = lerpf(right_leg.rotation.x, 0.0, delta * 12.0)
		if sword_arm != null:
			sword_arm.rotation.x = lerpf(sword_arm.rotation.x, 0.0, delta * 12.0)

	if model_pivot != null:
		model_pivot.rotation.y = lerp_angle(model_pivot.rotation.y, target_yaw, delta * 14.0)

	if not is_local or world_ref == null:
		return

	if move_timer > 0.0:
		move_timer -= delta
		return

	if world_ref.is_chat_focused():
		return

	var dir: Vector2i = _read_move_input()
	if dir != Vector2i.ZERO:
		target_yaw = atan2(float(dir.x), float(dir.y))
		var next_tile: Vector2i = grid_pos + dir
		if world_ref.is_walkable(next_tile):
			world_ref.send_move(dir)
			move_timer = MOVE_COOLDOWN

func _read_move_input() -> Vector2i:
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		return Vector2i(0, -1)
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		return Vector2i(0, 1)
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		return Vector2i(-1, 0)
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		return Vector2i(1, 0)
	return Vector2i.ZERO
