class_name BattleView
extends Node3D

# 方块体素表现层：读取 BattleSim 状态，不反向修改规则。
# 4.14 起视觉对齐宣传片：太阳光 + 实时阴影 + FILMIC 影调 + 环境点缀；
# 模型仍走像素图集 + 调色板（不写 ALPHA），面明暗只做轻量烘焙避免双重压暗。

const CAST_ACTIONS := ["spin", "twirl", "sweep", "slam", "stomp", "charge", "cast",
	"slash", "roar", "pray", "crouch", "dive", "none"]
# 设计身高：模型按 88 单位人形模板建模时的自然高度。
# 长脖子/高冠等结构会超出模板，必须填实测自然高度，否则 height/88 会二次放大。
const HERO_DESIGN_H := {
	"tiger": 88.0, "fox": 88.0, "rabbit": 88.0, "bear": 88.0, "frog": 88.0, "cat": 88.0,
	"panda": 88.0, "owl": 88.0, "axolotl": 78.0, "deer": 88.0,
	"turtle": 88.0, "hedgehog": 88.0, "redpanda": 88.0, "wolf": 88.0, "crane": 88.0,
	"croc": 88.0, "giraffe": 118.0, "raccoon": 88.0, "koala": 88.0, "peacock": 88.0,
	"monkey": 88.0, "elephant": 88.0, "penguin": 88.0, "sheep": 88.0, "bat": 88.0,
	"qilin": 89.0, "azure_dragon": 89.0, "white_tiger": 88.0,
	"bee": 88.0, "squirrel": 88.0, "chameleon": 88.0, "firefly": 88.0, "rhino": 90.0,
	"vermilion_bird": 90.0, "black_tortoise": 88.0,
	"dolphin": 88.0, "sloth": 88.0, "octopus": 88.0, "spider": 78.0, "eagle": 88.0,
}

var sim = null
var atlas
var icons = null

var hero_nodes: Dictionary = {}
var minion_nodes: Dictionary = {}
var jungle_nodes: Dictionary = {}
var boss_nodes: Dictionary = {}
var river_boss_nodes: Dictionary = {}
var structure_nodes: Dictionary = {}
var shot_nodes: Dictionary = {}
var zone_mesh: CylinderMesh = null
var potion_nodes: Dictionary = {}
var shot_free: Array = []
var zone_nodes: Array = []
var fx_items: Array = []
# FX 池：死亡节点回池复用，避免团战里 MeshInstance3D 反复 new/free。
var fx_free: Array = []
const FX_MAX := 360
var fx_evict_warned := false
var fx_peak := 0
var fx_pool_hits := 0
var fx_pool_misses := 0
var debris_items: Array = []
var sprout_items: Array = []
var shot_mats: Dictionary = {}
var shot_meshes: Dictionary = {}
# 4.54 万蜂风暴：蜂群实体节点（与 sim.swarms 顺序对齐，整队网格跟随推进）。
var swarm_nodes: Array = []
var alpha_mats: Dictionary = {}
var fx_mesh_cache: Dictionary = {}
# 4.51：模型/材质缓存提升为进程级——二次进战斗不再重建图集、网格与调色板纹理。
static var model_cache: Dictionary = {}
static var mesh_mats: Dictionary = {}
static var fade_mats: Dictionary = {}
# 4.51：地面/路/河/山丘材质缓存（tile|tint|alpha|repeat 唯一）。
static var tile_mats: Dictionary = {}
var cloud_nodes: Array = []
# 性能兜底唯一开关：high = 2 级阴影 + 树/石投影 + glow；low = 单级阴影 + 近裁剪 + 树/石不投影。
var shadow_quality := "high"
# 移动端固定调优（无画质档位）：单 split 阴影 + 2048/16bit 阴影图 + 躯干投影优先。
var mobile_tuned := false
var hero_fx_meshes: Dictionary = {}
# 待机武器微光：每 0.55 秒轮转一位英雄，交错闪烁。
var glint_t := 0.0
var glint_idx := 0
# 音频资产（4.42）：30 条大招台词 + 30 条普攻音效，3D 声源。
var audio_atk: Dictionary = {}
var audio_ult: Dictionary = {}
var audio_pool: Array = []
var audio_next := 0
var voice_pool: Array = []
var voice_next := 0
var audio_queue: Array = []
var ult_last_ms: Dictionary = {}
var shot_trail: Dictionary = {}
var flash_rect: ColorRect = null
var flash_tween: Tween = null
var bgm_bus := -1
var bgm_duck_t := 0.0
var rng := RandomNumberGenerator.new()
var sync_us_total := 0
var sync_frames := 0
# 散布点快照（调试/自检用，不参与渲染）。
var scatter_spots: Dictionary = {}

const C_BLUE := Color("4fc3e8")
const C_RED := Color("f0845c")


func attach(s) -> void:
	sim = s
	mobile_tuned = OS.get_name() == "Android"
	if mobile_tuned:
		# 移动端阴影图固定 2048 / 16bit：4.43 温控优化，桌面维持引擎默认 4096。
		RenderingServer.directional_shadow_atlas_set_size(2048, true)
	for arg in OS.get_cmdline_user_args():
		if str(arg) == "--shadow-quality=low":
			shadow_quality = "low"
	atlas = PixelAtlas.shared()
	icons = PixelIcons.shared()
	rng.seed = 7127
	_build_audio()
	_build_world()
	_build_flash_layer()
	sim.fx.connect(_on_fx)
	if sim.has_signal("beam_fx"):
		sim.beam_fx.connect(_on_beam_fx)


func _team_color(team: int) -> Color:
	return C_BLUE if team == sim.BLUE else C_RED


func _tile_material(tile: String, tint: Color, alpha := 1.0,
		repeat := Vector2.ONE) -> StandardMaterial3D:
	# 地面 / 兵线 / 河道 / 路缘 / 山丘走受光材质，能接太阳阴影；alpha 特效另用 _alpha_material。
	# 4.51：按 (tile, tint, alpha, repeat) 缓存共享，不再每段路新建材质。
	var key := "%s|%s|%.3f|%.2f,%.2f" % [tile, tint.to_html(), alpha, repeat.x, repeat.y]
	if tile_mats.has(key):
		return tile_mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_texture = atlas.tile_texture(tile)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	m.albedo_color = Color(tint.r, tint.g, tint.b, alpha)
	m.roughness = 1.0
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	m.uv1_scale = Vector3(repeat.x, repeat.y, 1.0)
	m.uv1_offset = Vector3.ZERO
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	tile_mats[key] = m
	return m


func _tiled_material(tile: String, repeat: Vector2) -> StandardMaterial3D:
	return _tile_material(tile, Color.WHITE, 1.0, repeat)


func _model(key: String, factory: Callable):
	if model_cache.has(key):
		return model_cache[key]
	var mesh = factory.call()
	model_cache[key] = mesh
	return mesh


func _make_instance(mesh: ArrayMesh, cast_shadow := true) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = _mesh_material(mesh)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow \
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


func _mesh_material(mesh: ArrayMesh) -> ShaderMaterial:
	var id := mesh.get_instance_id()
	if mesh_mats.has(id):
		return mesh_mats[id]
	var palette: PackedColorArray = mesh.get_meta("palette", PackedColorArray())
	var mat := VoxelModel.material_for(atlas, palette)
	mesh_mats[id] = mat
	return mat


func _mesh_fade_material(mesh: ArrayMesh) -> ShaderMaterial:
	var id := mesh.get_instance_id()
	if fade_mats.has(id):
		return fade_mats[id]
	var palette: PackedColorArray = mesh.get_meta("palette", PackedColorArray())
	var mat := VoxelModel.fade_material_for(atlas, palette)
	fade_mats[id] = mat
	return mat


func _build_world() -> void:
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	# 宣传片天空：顶部天蓝、地平线近白；环境光用冷色常量（Compatibility 下取天空会被地面绿色污染）。
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("4aa8dc")
	sky_mat.sky_horizon_color = Color("b9e4f5")
	sky_mat.sky_curve = 0.15
	sky_mat.ground_bottom_color = Color("8fa9b8")
	sky_mat.ground_horizon_color = Color("d8e4e6")
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("cfe4f5")
	env.ambient_light_energy = 0.28
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.85
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.12
	env.adjustment_contrast = 1.06
	env.glow_enabled = shadow_quality != "low"
	env.glow_intensity = 0.22
	env.glow_bloom = 0.02
	env.glow_hdr_threshold = 1.25
	env.fog_enabled = true
	env.fog_light_color = Color("CCE7F6")
	env.fog_light_energy = 0.38
	env.fog_density = 0.00002
	env.fog_sky_affect = 0.35
	env_node.environment = env
	add_child(env_node)

	# 主太阳：暖白色，方向按本机俯视镜头微调（比宣传片更偏高）；移动端 2 级阴影，低画质切单级。
	# 能量取 0.55：GL Compatibility 的光照近似是按 sRGB 直出叠加，2.6 会把浅色地面全部打爆。
	var sun := DirectionalLight3D.new()
	sun.light_color = Color("FFE6BC")
	sun.light_energy = 0.55
	sun.shadow_enabled = true
	if shadow_quality == "low":
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		sun.directional_shadow_max_distance = 600.0
	elif mobile_tuned:
		# 4.43：移动端固定单 split + 750，阴影 pass 减半、阴影图像素减到 1/4。
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		sun.directional_shadow_max_distance = 750.0
	else:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		sun.directional_shadow_max_distance = 900.0
	sun.shadow_bias = 0.6
	sun.shadow_normal_bias = 2.0
	add_child(sun)
	sun.look_at_from_position(Vector3(60, 58, 74).normalized() * 700.0, Vector3.ZERO)

	# 冷色补光：压一点暗部，不投影。
	var fill := DirectionalLight3D.new()
	fill.light_color = Color("D6ECFF")
	fill.light_energy = 0.14
	fill.shadow_enabled = false
	add_child(fill)
	fill.look_at_from_position(Vector3(-30, 22, 40).normalized() * 700.0, Vector3.ZERO)

	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(sim.map_w + 600.0, sim.map_h + 600.0)
	ground.mesh = plane
	ground.position = Vector3(sim.map_w * 0.5, 0, sim.map_h * 0.5)
	ground.material_override = _tiled_material("grass_top",
		Vector2((sim.map_w + 600.0) / 64.0, (sim.map_h + 600.0) / 64.0))
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ground)

	var lane_paths: Array = sim.lane_paths if sim.five_v_five else [sim.lane]
	_build_lane_roads(lane_paths)

	_build_river()
	_build_lane_curb()
	_build_hills()
	_build_scatter()
	_build_units()


func _build_lane_roads(lane_paths: Array) -> void:
	# 沿兵线折线逐段铺路：对角/竖直路段都不会画成整幅横条，拐角靠两端各多铺 95 接缝。
	for path in lane_paths:
		if path.size() < 2:
			continue
		for i in range(path.size() - 1):
			var a: Vector2 = path[i]
			var b: Vector2 = path[i + 1]
			var seg: float = a.distance_to(b)
			if seg < 1.0:
				continue
			var mid: Vector2 = (a + b) * 0.5
			var lane := MeshInstance3D.new()
			var lane_plane := PlaneMesh.new()
			lane_plane.size = Vector2(seg + 190.0, 190.0)
			lane.mesh = lane_plane
			lane.position = Vector3(mid.x, 0.6, mid.y)
			lane.rotation.y = -atan2(b.y - a.y, b.x - a.x)
			lane.material_override = _tiled_material("path", Vector2((seg + 190.0) / 48.0, 190.0 / 48.0))
			lane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(lane)


func _build_river() -> void:
	# 河道：与中路垂直的对角浅水带，河蟹营地就在这里。
	if not sim.five_v_five or sim.river.size() < 2:
		return
	var a: Vector2 = sim.river[0]
	var b: Vector2 = sim.river[1]
	var seg: float = a.distance_to(b)
	var mid: Vector2 = (a + b) * 0.5
	var water := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(seg, 260.0)
	water.mesh = plane
	water.position = Vector3(mid.x, 0.3, mid.y)
	water.rotation.y = -atan2(b.y - a.y, b.x - a.x)
	var mat := _tile_material("water", Color(0.92, 0.98, 1.0), 0.9)
	mat.uv1_scale = Vector3(seg / 48.0, 260.0 / 48.0, 1.0)
	water.material_override = mat
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)


func _lane_paths() -> Array:
	return sim.lane_paths if sim.five_v_five else [sim.lane]


func _dist_to_path(p: Vector2, path: Array) -> float:
	var best := 1.0e20
	for i in range(path.size() - 1):
		var a: Vector2 = path[i]
		var b: Vector2 = path[i + 1]
		var ab: Vector2 = b - a
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
		best = minf(best, (a + ab * t).distance_to(p))
	return best


func _near_lane(x: float, z: float, margin := 145.0) -> bool:
	for path in _lane_paths():
		if path.size() >= 2 and _dist_to_path(Vector2(x, z), path) < margin:
			return true
	return false


func _near_structure(x: float, z: float, margin := 260.0, base_margin := -1.0) -> bool:
	# 花草/树木不压建筑：塔与基地可给不同边距，树冠比草大，基地要留得更开。
	for u in sim.units:
		if u.kind == sim.TOWER or u.kind == sim.BASE:
			var m := margin
			if u.kind == sim.BASE and base_margin > 0.0:
				m = base_margin
			if Vector2(x, z).distance_to(u.pos) < m + u.radius:
				return true
	return false


func _near_river(x: float, z: float, margin := 200.0) -> bool:
	if not sim.five_v_five or sim.river.size() < 2:
		return false
	return _dist_to_path(Vector2(x, z), sim.river) < margin


func _build_lane_curb() -> void:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(46, 22, 46)
	var mat := _tile_material("stone", Color(0.90, 0.885, 0.85))
	var spots: Array = []
	for path in _lane_paths():
		if path.size() < 2:
			continue
		for i in range(path.size() - 1):
			var a: Vector2 = path[i]
			var b: Vector2 = path[i + 1]
			var seg: float = a.distance_to(b)
			if seg < 1.0:
				continue
			var dir: Vector2 = (b - a) / seg
			var normal := Vector2(-dir.y, dir.x)
			var steps := int(seg / 56.0)
			for k in range(steps + 1):
				var p: Vector2 = a + dir * (56.0 * float(k))
				for side in [-1.0, 1.0]:
					spots.append(p + normal * (118.0 * float(side)))
	# 拐角接缝处去重，避免两块石头叠在一起。
	var kept: Array = []
	for p in spots:
		var dup := false
		for k in kept:
			if k.distance_to(p) < 40.0:
				dup = true
				break
		if not dup:
			kept.append(p)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = kept.size()
	for i in range(kept.size()):
		var p: Vector2 = kept[i]
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(p.x, 0, p.y)))
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)


func _build_hills() -> void:
	var mesh := VoxelModel.mesh(atlas, [
		VoxelModel.box(Vector3(0, 0, 0), Vector3(240, 240, 200), "grass_side", Color(1, 1, 1),
			{"top": "grass_top"}),
		VoxelModel.box(Vector3(30, 240, 10), Vector3(170, 120, 150), "grass_side", Color(0.96, 0.96, 0.96),
			{"top": "grass_top"}),
	])
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = 12
	for i in range(12):
		var x := 120.0 + float(i) * 300.0 + rng.randf_range(-70.0, 70.0)
		var z := rng.randf_range(-300.0, -90.0)
		var s := rng.randf_range(0.9, 1.7)
		var basis := Basis.IDENTITY.scaled(Vector3(s, s * rng.randf_range(0.8, 1.2), s))
		mm.set_instance_transform(i, Transform3D(basis, Vector3(x, 0, z)))
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = _mesh_material(mesh)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(node)


func _build_scatter() -> void:
	var scatter_shadow := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow_quality != "low" \
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var leaf_tints := [Color(0.86, 0.86, 0.84), Color(1, 1, 1), Color(1.12, 1.16, 1.04)]
	for v in range(3):
		# 4.47：大树替换为低矮灌木（≤36 高，缩放 0.9–1.3），俯视角度不再遮挡英雄与小兵。
		var mesh = _model("bush_%d" % v, func(): return BlockModels.bush(atlas, v, leaf_tints[v]))
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		var spots: Array = []
		for k in range(15):
			for tries in range(8):
				var x := rng.randf_range(140.0, sim.map_w - 140.0)
				var z := rng.randf_range(140.0, sim.map_h - 140.0)
				if _near_lane(x, z, 170.0) or _near_river(x, z, 210.0) \
						or _near_structure(x, z, 300.0, 600.0):
					continue
				spots.append(Vector3(x, 0, z))
				break
		mm.instance_count = spots.size()
		scatter_spots["bush_%d" % v] = spots.duplicate()
		for k in range(spots.size()):
			var s := rng.randf_range(0.9, 1.3)
			mm.set_instance_transform(k, Transform3D(
				Basis.IDENTITY.scaled(Vector3(s, s, s)).rotated(Vector3.UP, rng.randf_range(0.0, TAU)), spots[k]))
		var node := MultiMeshInstance3D.new()
		node.name = "scatter_bush_%d" % v
		node.multimesh = mm
		node.material_override = _mesh_material(mesh)
		node.cast_shadow = scatter_shadow
		add_child(node)

	# 4.55：小玩家反馈地图单调，回加少量高树（每种 4 棵，共 8 棵）。
	# 只放离兵线/河道 ≥340、离建筑 ≥360 的野区深处；树冠宽 44 仅为旧大树的半幅，
	# 俯视时不会盖住兵线上的单位。
	var tree_tints := [Color(0.82, 0.94, 0.74), Color(0.92, 1.0, 0.86)]
	var tree_spots: Array = []
	for v in range(2):
		var tmesh = _model("tall_tree_%d" % v, func(): return BlockModels.tall_tree(atlas, v, tree_tints[v]))
		var tmm := MultiMesh.new()
		tmm.transform_format = MultiMesh.TRANSFORM_3D
		tmm.mesh = tmesh
		var spots: Array = []
		for k in range(4):
			for tries in range(24):
				var x := rng.randf_range(260.0, sim.map_w - 260.0)
				var z := rng.randf_range(260.0, sim.map_h - 260.0)
				if _near_lane(x, z, 340.0) or _near_river(x, z, 340.0) \
						or _near_structure(x, z, 360.0, 760.0):
					continue
				var too_close := false
				for sp in tree_spots:
					if Vector2(sp.x, sp.z).distance_to(Vector2(x, z)) < 420.0:
						too_close = true
						break
				if too_close:
					continue
				spots.append(Vector3(x, 0, z))
				tree_spots.append(Vector3(x, 0, z))
				break
		tmm.instance_count = spots.size()
		for k in range(spots.size()):
			var s := rng.randf_range(0.9, 1.15)
			tmm.set_instance_transform(k, Transform3D(
				Basis.IDENTITY.scaled(Vector3(s, s, s)).rotated(Vector3.UP, rng.randf_range(0.0, TAU)), spots[k]))
		var tnode := MultiMeshInstance3D.new()
		tnode.name = "scatter_tree_%d" % v
		tnode.multimesh = tmm
		tnode.material_override = _mesh_material(tmesh)
		tnode.cast_shadow = scatter_shadow
		add_child(tnode)

	for v in range(2):
		var rmesh = _model("rock_%d" % v, func(): return BlockModels.rock(atlas, v))
		var rmm := MultiMesh.new()
		rmm.transform_format = MultiMesh.TRANSFORM_3D
		rmm.mesh = rmesh
		var rock_spots: Array = []
		for k in range(11):
			for tries in range(8):
				var x := rng.randf_range(180.0, sim.map_w - 180.0)
				var z := rng.randf_range(180.0, sim.map_h - 180.0)
				if _near_lane(x, z, 170.0) or _near_river(x, z, 210.0) \
						or _near_structure(x, z, 260.0, 400.0):
					continue
				rock_spots.append(Vector3(x, 0, z))
				break
		rmm.instance_count = rock_spots.size()
		scatter_spots["rock_%d" % v] = rock_spots.duplicate()
		for k in range(rock_spots.size()):
			rmm.set_instance_transform(k, Transform3D(Basis.IDENTITY, rock_spots[k]))
		var rnode := MultiMeshInstance3D.new()
		rnode.name = "scatter_rock_%d" % v
		rnode.multimesh = rmm
		rnode.material_override = _mesh_material(rmesh)
		rnode.cast_shadow = scatter_shadow
		add_child(rnode)

	var mush = _model("mushroom", func(): return BlockModels.mushroom(atlas))
	var mush_spots := [Vector2(840, 2250), Vector2(2760, 1350), Vector2(1500, 2850), Vector2(2100, 750)]
	for k in range(mush_spots.size()):
		var node := _make_instance(mush)
		var p: Vector2 = mush_spots[k]
		node.position = Vector3(p.x, 0, p.y)
		var s := rng.randf_range(0.7, 1.1)
		node.scale = Vector3(s, s, s)
		add_child(node)

	var sign_mesh = _model("sign", func(): return BlockModels.sign(atlas))
	for p in [Vector3(645, 0, 2205), Vector3(2955, 0, 1395)]:
		var node := _make_instance(sign_mesh)
		node.position = p
		add_child(node)

	_build_ground_decor()


func _build_ground_decor() -> void:
	# 宣传片里的前景点缀：草丛 ~40、小花 ~24、体素云 6–8 朵。
	var tuft = _model("grass_tuft", func(): return BlockModels.grass_tuft(atlas))
	var tmm := MultiMesh.new()
	tmm.transform_format = MultiMesh.TRANSFORM_3D
	tmm.mesh = tuft
	var tuft_spots: Array = []
	for k in range(90):
		for tries in range(10):
			var x := rng.randf_range(90.0, sim.map_w - 90.0)
			var z := rng.randf_range(90.0, sim.map_h - 90.0)
			if _near_lane(x, z, 110.0) or _near_river(x, z, 150.0) or _near_structure(x, z):
				continue
			tuft_spots.append(Vector3(x, 0, z))
			break
	tmm.instance_count = tuft_spots.size()
	for k in range(tuft_spots.size()):
		var s := rng.randf_range(0.8, 1.4)
		tmm.set_instance_transform(k, Transform3D(
			Basis.IDENTITY.scaled(Vector3(s, s * rng.randf_range(0.85, 1.25), s))
			.rotated(Vector3.UP, rng.randf_range(0.0, TAU)), tuft_spots[k]))
	var tnode := MultiMeshInstance3D.new()
	tnode.multimesh = tmm
	tnode.material_override = _mesh_material(tuft)
	tnode.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(tnode)

	var petals := [Color("f6aebc"), Color("f2c14e"), Color("ffffff")]
	for pi in range(3):
		var fmesh = _model("flower_%d" % pi, func(): return BlockModels.flower(atlas, petals[pi]))
		var fmm := MultiMesh.new()
		fmm.transform_format = MultiMesh.TRANSFORM_3D
		fmm.mesh = fmesh
		var fspots: Array = []
		for k in range(18):
			for tries in range(10):
				var x := rng.randf_range(100.0, sim.map_w - 100.0)
				var z := rng.randf_range(100.0, sim.map_h - 100.0)
				if _near_lane(x, z, 120.0) or _near_river(x, z, 160.0) or _near_structure(x, z):
					continue
				fspots.append(Vector3(x, 0, z))
				break
		fmm.instance_count = fspots.size()
		for k in range(fspots.size()):
			var s := rng.randf_range(0.9, 1.5)
			fmm.set_instance_transform(k, Transform3D(
				Basis.IDENTITY.scaled(Vector3(s, s, s)).rotated(Vector3.UP, rng.randf_range(0.0, TAU)),
				fspots[k]))
		var fnode := MultiMeshInstance3D.new()
		fnode.multimesh = fmm
		fnode.material_override = _mesh_material(fmesh)
		fnode.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(fnode)

	if "--top" in OS.get_cmdline_user_args():
		return
	var cloud_mesh = _model("cloud_vox", func(): return BlockModels.cloud(atlas))
	for k in range(10):
		var node := _make_instance(cloud_mesh, false)
		node.position = Vector3(
			rng.randf_range(-200.0, sim.map_w + 200.0),
			rng.randf_range(320.0, 460.0),
			rng.randf_range(-250.0, sim.map_h + 250.0))
		var s := rng.randf_range(0.7, 1.1)
		node.scale = Vector3(s, s, s)
		node.rotation.y = rng.randf_range(0.0, TAU)
		add_child(node)
		cloud_nodes.append({"node": node, "speed": rng.randf_range(8.0, 18.0)})


func _build_units() -> void:
	for u in sim.units:
		if u.kind == sim.HERO:
			_add_hero(u)
		elif u.kind == sim.MINION:
			_add_minion(u)
		elif u.kind == sim.BOSS:
			_add_boss(u)
		elif u.kind == sim.JUNGLE:
			_add_jungle(u)
		elif u.kind == sim.RIVER_BOSS:
			_add_river_boss(u)
		elif u.kind == sim.TOWER or u.kind == sim.BASE:
			_add_structure(u)


func _hero_scale(u) -> float:
	var design: float = float(HERO_DESIGN_H.get(u.hero_id, 88.0))
	return float(u.height) / design


func cast_action_for(hero_id: String, index: int, kind: String) -> String:
	# 每条技能都对应一个全身释放动作：旋转/跳砸/前冲/施法/吼叫/祈祷等。
	if hero_id == "monkey" and index == 1:
		return "sweep"
	if index == 2:
		match hero_id:
			"tiger", "cat", "penguin", "bat", "hedgehog":
				return "spin"
			"fox", "crane":
				return "twirl"
			"rabbit", "axolotl", "sheep":
				return "pray"
			"bear", "panda", "monkey", "elephant", "turtle":
				return "slam"
			"frog":
				return "stomp"
			"owl", "wolf":
				return "dive"
			"deer":
				return "cast"
			"redpanda":
				return "charge"
			"croc":
				return "slam"
			"giraffe", "koala":
				return "pray"
			"raccoon":
				return "spin"
			"peacock":
				return "twirl"
			"azure_dragon":
				return "dive"
			"qilin":
				# 4.57 麒麟转战士：大招「瑞兽踏云」腾云俯冲。
				return "dive"
			"vermilion_bird":
				return "twirl"
			"black_tortoise":
				return "slam"
			"firefly":
				return "twirl"
			"squirrel":
				return "slam"
			"chameleon":
				return "spin"
			"rhino":
				# 4.55 大招改「怒犀狂奔」（冲刺），用前冲姿态；二技能护盾走 kind 兜底 pray。
				return "charge"
			"dolphin":
				# 4.71 巨浪推进：双手前推的施法姿态。
				return "cast"
			"sloth":
				# 4.71 时光黏滞：趴地铺开时间领域。
				return "slam"
			"octopus":
				# 4.71 墨云蔽日：原地转圈喷墨，把云撒满一圈。
				return "twirl"
			"spider":
				# 4.71 天罗地网：下压撒网。
				return "slam"
			"eagle":
				# 4.71 神鹰扑食：俯冲扑杀。
				return "dive"
	match kind:
		"aoe":
			return "spin"
		"cone", "boomerang":
			return "slash"
		"dash", "blink", "backstep":
			return "charge"
		"leap":
			return "none"
		"heal", "shield", "heal_zone":
			return "pray"
		"fear", "taunt":
			return "roar"
		"spin":
			return "spin"
		"vanish":
			return "crouch"
		"pull":
			return "cast"
		_:
			return "cast"


func _make_death_stars() -> Node3D:
	# 4.69：被击败坐地时的眩晕星星——三颗金色小方块绕头顶转圈（懒建复用）。
	var star_mat := StandardMaterial3D.new()
	star_mat.albedo_color = Color("FFE08A")
	star_mat.emission_enabled = true
	star_mat.emission = Color("FFD24A")
	star_mat.emission_energy_multiplier = 1.2
	var star_box := BoxMesh.new()
	star_box.size = Vector3(5, 5, 5)
	var stars := Node3D.new()
	stars.name = "death_stars"
	stars.position = Vector3(0, 64.0, 4.0)
	for i in range(3):
		var sm := MeshInstance3D.new()
		sm.mesh = star_box
		sm.material_override = star_mat
		sm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var ang := TAU * float(i) / 3.0
		sm.position = Vector3(cos(ang) * 14.0, 0.0, sin(ang) * 14.0)
		stars.add_child(sm)
	stars.visible = false
	return stars


func _sync_status_fx(item: Dictionary, root: Node3D, u) -> void:
	# 4.73 持续状态随身表现：技能生效期间要"看得见状态"，不只是施法一瞬的圈。
	var now := Time.get_ticks_msec() * 0.001
	var alive: bool = u.is_alive()
	# 护盾（熊猫竹叶护盾/开屏/暖云/兽甲…）：8 片斜叶绕身 + 脚底薄环。
	var shielded: bool = alive and float(u.shield) > 0.0 and float(u.shield_t) > 0.0
	if shielded and not item.has("shield_fx"):
		_create_shield_fx(item, u.accent)
	if item.has("shield_fx"):
		var sf: Node3D = item["shield_fx"]
		sf.visible = shielded
		if shielded:
			sf.rotation.y = now * 2.4
			for k in range(sf.get_child_count() - 1):
				var leaf: Node3D = sf.get_child(k)
				leaf.position.y = 20.0 + float(k % 3) * 9.0 + sin(now * 3.4 + float(k) * 0.9) * 3.0
	# 猎杀标记：被狼嚎/声呐标记的敌人头顶三颗红菱旋转。
	var marked: bool = alive and float(u.mark_t) > 0.0
	if marked and not item.has("mark_fx"):
		_create_mark_fx(item, float(u.height))
	if item.has("mark_fx"):
		var mf: Node3D = item["mark_fx"]
		mf.visible = marked
		if marked:
			mf.rotation.y = -now * 3.0
	# 慢半拍：自己的延迟状态头顶挂一圈金色沙粒。
	var delayed: bool = alive and float(u.delay_t) > 0.0
	if delayed and not item.has("delay_fx"):
		_create_delay_fx(item, float(u.height))
	if item.has("delay_fx"):
		var df: Node3D = item["delay_fx"]
		df.visible = delayed
		if delayed:
			df.rotation.y = now * 1.8


func _create_shield_fx(item: Dictionary, color: Color) -> void:
	# 护盾叶片环：统一形状（叶片），颜色取英雄 accent——熊猫绿竹叶、羊粉云叶、
	# 孔雀紫羽叶、玄武金甲片、犀牛皮甲片各按本色绕身，盾消失即隐藏。
	var holder := Node3D.new()
	holder.name = "shield_fx"
	var leaf_mesh: Mesh = _box_mesh("shield_leaf", 4.5, 1.6, 11.0)
	var mat := _fx_mat(color, 0.85)
	for i in range(8):
		var leaf := MeshInstance3D.new()
		leaf.mesh = leaf_mesh
		leaf.material_override = mat
		leaf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var ang := TAU * float(i) / 8.0
		leaf.position = Vector3(cos(ang) * 27.0, 20.0 + float(i % 3) * 9.0, sin(ang) * 27.0)
		leaf.rotation = Vector3(0.35, -ang, 0.5)
		holder.add_child(leaf)
	var ring := MeshInstance3D.new()
	var ring_cm := CylinderMesh.new()
	ring_cm.top_radius = 1.0
	ring_cm.bottom_radius = 1.0
	ring_cm.height = 0.8
	ring_cm.radial_segments = 24
	ring_cm.rings = 1
	ring.mesh = ring_cm
	ring.material_override = _alpha_material(Color(color.r, color.g, color.b, 0.22))
	ring.position = Vector3(0, 4.0, 0)
	ring.scale = Vector3(32.0, 1.0, 32.0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(ring)
	holder.visible = false
	(item["root"] as Node3D).add_child(holder)
	item["shield_fx"] = holder


func _create_mark_fx(item: Dictionary, height: float) -> void:
	var holder := Node3D.new()
	holder.name = "mark_fx"
	var mat := _fx_mat(Color(1.0, 0.45, 0.35), 0.9)
	var diamond: Mesh = _box_mesh("mark_diamond", 4.2, 4.2, 1.2)
	for i in range(3):
		var mi := MeshInstance3D.new()
		mi.mesh = diamond
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var ang := TAU * float(i) / 3.0
		mi.position = Vector3(cos(ang) * 13.0, height + 14.0, sin(ang) * 13.0)
		mi.rotation = Vector3(0, ang, 0.785)
		holder.add_child(mi)
	holder.visible = false
	(item["root"] as Node3D).add_child(holder)
	item["mark_fx"] = holder


func _create_delay_fx(item: Dictionary, height: float) -> void:
	# 慢半拍：金色沙粒+慢速沙漏感，绕头顶缓缓转。
	var holder := Node3D.new()
	holder.name = "delay_fx"
	var mat := _fx_mat(Color(0.95, 0.85, 0.5), 0.9)
	var sand: Mesh = _box_mesh("delay_sand", 3.2, 3.2, 3.2)
	for i in range(4):
		var mi := MeshInstance3D.new()
		mi.mesh = sand
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var ang := TAU * float(i) / 4.0
		mi.position = Vector3(cos(ang) * 12.0, height + 12.0 + float(i % 2) * 5.0, sin(ang) * 12.0)
		holder.add_child(mi)
	holder.visible = false
	(item["root"] as Node3D).add_child(holder)
	item["delay_fx"] = holder


func _add_hero(u) -> void:
	var root := Node3D.new()
	root.name = "Hero_%d" % u.uid
	add_child(root)

	var parts: Dictionary = _model("hero_parts_" + u.hero_id, func(): return BlockModels.hero_parts(
		u.hero_id, atlas, u.fur, u.def.get("cream_c", u.fur), u.def.get("dark_c", u.fur), u.accent,
		str(u.def.get("pants", "navy"))))
	var meshes: Dictionary = parts["mesh"]
	var pivots: Dictionary = parts["pivots"]

	var body := _make_instance(meshes["body"])
	root.add_child(body)

	var limbs := {}
	for key in ["head", "arm_l", "arm_r", "leg_l", "leg_r", "tail"]:
		var pivot := Node3D.new()
		pivot.name = key
		pivot.position = pivots[key]
		# 4.43：移动端只让躯干投影，四肢/武器不再各自产生阴影绘制。
		pivot.add_child(_make_instance(meshes[key], not mobile_tuned))
		root.add_child(pivot)
		limbs[key] = pivot

	var s := _hero_scale(u)
	root.scale = Vector3(s, s, s)
	# 巨兽增益的随身光环：金环 + 半透明光柱 + 三颗环绕金点，只在该方 15 秒增益期间显示。
	var aura := Node3D.new()
	aura.visible = false
	var aura_ring := MeshInstance3D.new()
	var atorus := TorusMesh.new()
	atorus.inner_radius = 30.0
	atorus.outer_radius = 37.0
	atorus.rings = 24
	atorus.ring_segments = 4
	aura_ring.mesh = atorus
	aura_ring.material_override = _fx_glow(Color("ffd76a"), 0.65)
	aura_ring.position.y = 4.0
	aura_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	aura.add_child(aura_ring)
	var aura_glow := MeshInstance3D.new()
	var acol := CylinderMesh.new()
	acol.top_radius = 24.0
	acol.bottom_radius = 24.0
	acol.height = 72.0
	acol.radial_segments = 12
	aura_glow.mesh = acol
	aura_glow.material_override = _fx_glow(Color("ffd76a"), 0.10)
	aura_glow.position.y = 36.0
	aura_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	aura.add_child(aura_glow)
	var aura_sparks: Array = []
	for k in range(3):
		var sp := MeshInstance3D.new()
		var sbox := BoxMesh.new()
		sbox.size = Vector3(5, 5, 5)
		sp.mesh = sbox
		sp.material_override = _fx_glow(Color("ffe8a8"), 0.95)
		sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		aura.add_child(sp)
		aura_sparks.append(sp)
	root.add_child(aura)
	var item := {"root": root, "body": body, "limbs": limbs, "scale": s, "atk_active": false,
		"entrance_t": 0.0, "hero_id": u.hero_id,
		"aura": aura, "aura_ring": aura_ring, "aura_sparks": aura_sparks}
	if u.hero_id in ["turtle", "hedgehog", "redpanda", "wolf", "crane"]:
		# 5v5 五位英雄的开局招牌姿势：1.1 秒，仅首次创建时播放。
		item["entrance_t"] = 1.1
		_entrance_fx(u)
	hero_nodes[u.uid] = item


func _add_minion(u) -> void:
	var root := Node3D.new()
	root.name = "Minion_%d" % u.uid
	add_child(root)
	var mesh
	if u.support:
		mesh = _model("support_%d" % u.team, func(): return BlockModels.support_minion(
			atlas, _team_color(u.team), u.team))
	else:
		mesh = _model("minion_%d" % u.team, func(): return BlockModels.minion(
			atlas, _team_color(u.team), u.radius, u.team))
	var body := _make_instance(mesh)
	root.add_child(body)
	minion_nodes[u.uid] = {"root": root, "body": body, "support": bool(u.support)}


func _add_jungle(u) -> void:
	var root := Node3D.new()
	root.name = "Jungle_%d" % u.uid
	add_child(root)
	var mesh = _model("jungle_" + u.jungle_kind, func(): return BlockModels.jungle_monster(
		atlas, u.jungle_kind))
	var body := _make_instance(mesh)
	root.add_child(body)
	jungle_nodes[u.uid] = {"root": root, "body": body}


func _sync_jungle(u, delta: float) -> void:
	var item = jungle_nodes.get(u.uid)
	if item == null:
		_add_jungle(u)
		item = jungle_nodes[u.uid]
	var root: Node3D = item["root"]
	root.visible = u.is_alive()
	if not u.is_alive():
		return
	var rp: Vector2 = sim.render_pos(u)
	root.position = Vector3(rp.x, 0, rp.y)
	_face_yaw(item, u, delta)
	item["body"].rotation.y = sin(Time.get_ticks_msec() * 0.001 + float(u.uid)) * 0.08


func _add_river_boss(u) -> void:
	var root := Node3D.new()
	root.name = "RiverBoss_%d" % u.uid
	add_child(root)
	var mesh = _model("river_boss_" + u.jungle_kind, func(): return BlockModels.river_boss(
		atlas, u.jungle_kind))
	var body := _make_instance(mesh)
	root.add_child(body)
	river_boss_nodes[u.uid] = {"root": root, "body": body, "kind": u.jungle_kind}


func _sync_river_boss(u, delta: float) -> void:
	var item = river_boss_nodes.get(u.uid)
	if item == null:
		_add_river_boss(u)
		item = river_boss_nodes[u.uid]
	var root: Node3D = item["root"]
	root.visible = u.is_alive()
	if not u.is_alive():
		return
	var rp: Vector2 = sim.render_pos(u)
	var bob := sin(Time.get_ticks_msec() * 0.0022 + float(u.uid)) * 3.0
	root.position = Vector3(rp.x, bob, rp.y)
	_face_yaw(item, u, delta)
	var s := 1.0
	if u.cast_anim > 0.0:
		var k: float = clampf(1.0 - u.cast_anim / maxf(u.cast_total, 0.01), 0.0, 1.0)
		s += sin(k * PI) * 0.12
	root.scale = Vector3(s, 1.0, s)
	item["body"].rotation.z = sin(Time.get_ticks_msec() * 0.0018 + float(u.uid)) * 0.025


func _add_boss(u) -> void:
	var root := Node3D.new()
	root.name = "Boss_%d" % u.uid
	add_child(root)
	var flight: bool = u.boss_flying
	var mesh = _model("boss_%d_%s" % [u.team, str(flight)], func(): return BlockModels.boss(
		atlas, _team_color(u.team), u.team, flight))
	var body := _make_instance(mesh)
	root.add_child(body)
	boss_nodes[u.uid] = {"root": root, "body": body, "flight": flight, "team": u.team}


func _sync_boss(u, delta: float) -> void:
	var item = boss_nodes.get(u.uid)
	# 逆风守护兽复活时可能转投落后方：team 变了要按新阵营颜色重建模型。
	if item != null and (bool(item.get("flight", false)) != bool(u.boss_flying) \
			or int(item.get("team", u.team)) != int(u.team)):
		(item["root"] as Node3D).queue_free()
		boss_nodes.erase(u.uid)
		item = null
	if item == null:
		_add_boss(u)
		item = boss_nodes[u.uid]
	var root: Node3D = item["root"]
	root.visible = u.is_alive()
	if not u.is_alive():
		return
	var rp: Vector2 = sim.render_pos(u)
	var wt: float = u.walk_t
	if u.moving:
		wt -= (1.0 - sim.interp_alpha) * (1.0 / 30.0)
	var air := 58.0 if u.boss_flying else 0.0
	var hover := 0.0
	if u.boss_flying:
		# 飞行形态一直悬停，翅膀微微上下起伏；地面形态只在走路时弹跳。
		hover = sin(Time.get_ticks_msec() * 0.0024) * 4.0
	root.position = Vector3(rp.x, air + hover + absf(sin(wt * 6.0)) * (5.0 if u.moving else 0.0), rp.y)
	_face_yaw(item, u, delta)
	root.rotation.z = sin(Time.get_ticks_msec() * 0.0024 + 0.8) * 0.035 if u.boss_flying else 0.0
	var s := 1.0
	if u.atk_anim > 0.0:
		var k: float = 1.0 - u.atk_anim / 0.32
		s = 1.0 + sin(k * PI) * 0.08
	if u.cast_anim > 0.0:
		# 技能前摇：巨兽先吸气鼓起，再砸/吼/撞出去。
		var ck: float = clampf(1.0 - u.cast_anim / 0.70, 0.0, 1.0)
		s += sin(ck * PI) * 0.10
	root.scale = Vector3(s, 1.0, s)


func _add_structure(u) -> void:
	var root := Node3D.new()
	root.name = "Structure_%d" % u.uid
	root.position = Vector3(u.pos.x, 0, u.pos.y)
	add_child(root)
	var team_c := _team_color(u.team)

	if u.kind == sim.TOWER:
		var mesh = _model("tower_%d" % u.team, func(): return BlockModels.tower(
			atlas, team_c, u.radius, u.height, u.team))
		var body := _make_instance(mesh)
		root.add_child(body)
		var ruin_mesh = _model("tower_ruins_%d" % u.team, func(): return BlockModels.tower_ruins(
			atlas, team_c, u.radius, u.team))
		var ruins := _make_instance(ruin_mesh)
		ruins.visible = false
		root.add_child(ruins)
		structure_nodes[u.uid] = {"root": root, "body": body, "crystal": null, "ruins": ruins, "fade": 0.0,
			"body_mat": body.material_override, "body_fade": _mesh_fade_material(mesh)}
	else:
		var ped = _model("base_ped_%d" % u.team, func(): return BlockModels.base_pedestal(
			atlas, u.radius, u.team))
		var ped_node := _make_instance(ped)
		root.add_child(ped_node)
		var cry = _model("base_cry_%d" % u.team, func(): return BlockModels.base_crystal(
			atlas, team_c, u.radius, u.height, u.team))
		var crystal := _make_instance(cry)
		crystal.position = Vector3(0, 40, 0)
		root.add_child(crystal)
		var ruin_mesh = _model("base_ruins_%d" % u.team, func(): return BlockModels.base_ruins(
			atlas, team_c, u.radius, u.height))
		var ruins := _make_instance(ruin_mesh)
		ruins.visible = false
		root.add_child(ruins)
		structure_nodes[u.uid] = {"root": root, "body": ped_node, "crystal": crystal, "ruins": ruins, "fade": 0.0,
			"body_mat": ped_node.material_override, "body_fade": _mesh_fade_material(ped),
			"crystal_mat": crystal.material_override, "crystal_fade": _mesh_fade_material(cry)}


func _process(delta: float) -> void:
	if sim == null:
		return
	var t0 := Time.get_ticks_usec()
	_sync_units(delta)
	_sync_shots(delta)
	_sync_swarms()
	_sync_zones()
	_step_fx(delta)
	_step_debris(delta)
	_step_sprouts(delta)
	_step_clouds(delta)
	_flush_audio()
	_step_bgm_duck(delta)
	if flash_rect != null:
		var fv := get_viewport().get_visible_rect().size
		if flash_rect.size != fv:
			flash_rect.size = fv
	glint_t += delta
	if glint_t >= 0.55:
		glint_t = 0.0
		_spawn_idle_glint()
	sync_us_total += Time.get_ticks_usec() - t0
	sync_frames += 1
	if sync_frames >= 300:
		if OS.is_debug_build():
			var pool_total := fx_pool_hits + fx_pool_misses
			var hit_pct := 0.0 if pool_total == 0 else 100.0 * float(fx_pool_hits) / float(pool_total)
			print("[VIEW] sync_ms=%.2f fx_peak=%d fx_live=%d pool_hit=%.0f%% (%d/%d)" % [
				sync_us_total / 1000.0 / float(sync_frames), fx_peak, fx_items.size(),
				hit_pct, fx_pool_hits, pool_total])
			fx_peak = fx_items.size()
		sync_us_total = 0
		sync_frames = 0


func _sync_units(delta: float) -> void:
	var live: Dictionary = {}
	for u in sim.units:
		live[u.uid] = true
		if u.kind == sim.HERO:
			_sync_hero(u, delta)
		elif u.kind == sim.MINION:
			_sync_minion(u, delta)
		elif u.kind == sim.BOSS:
			_sync_boss(u, delta)
		elif u.kind == sim.JUNGLE:
			_sync_jungle(u, delta)
		elif u.kind == sim.RIVER_BOSS:
			_sync_river_boss(u, delta)
		elif u.kind == sim.TOWER or u.kind == sim.BASE:
			var item = structure_nodes.get(u.uid)
			if item != null:
				var alive: bool = u.is_alive()
				item["root"].visible = true
				if item["body"] != null:
					item["body"].visible = alive
				if item["crystal"] != null:
					var c: Node3D = item["crystal"]
					c.visible = alive
					if alive:
						c.rotation.y += delta * 0.8
						c.position.y = 40.0 + sin(Time.get_ticks_msec() * 0.002) * 5.0
				if item["ruins"] != null:
					item["ruins"].visible = not alive
				# 玩家走到建筑后方时把建筑挖空（抖动裁剪），保证角色轮廓清楚可见。
				var fade_target := 0.0
				var vh = sim.viewer_hero() if sim != null else null
				if alive and vh != null and vh.is_alive():
					var pp: Vector2 = sim.render_pos(vh)
					if pp.y < u.pos.y - 8.0 and absf(pp.x - u.pos.x) < u.radius * 1.15 \
							and (u.pos.y - pp.y) < 240.0:
						fade_target = 0.70
				var fade: float = item.get("fade", 0.0)
				fade = lerpf(fade, fade_target, 1.0 - exp(-12.0 * delta))
				# 5.6：把 fade 量化到 1/16 档（与 shader 的 4×4 Bayer 阈值对齐）。
				# 原来连续渐变时，保留/丢弃的像素会逐帧跳变，角色（尤其老鹰白首+金喙这种
				# 高对比头部）看起来就像颜色一直在变；量化后只在跨档时变化一次。
				fade = floorf(fade * 16.0 + 0.5) / 16.0
				item["fade"] = fade
				if item["body"] != null:
					if fade > 0.02:
						item["body"].material_override = item["body_fade"]
						item["body_fade"].set_shader_parameter("fade", fade)
					else:
						item["body"].material_override = item["body_mat"]
				if item["crystal"] != null:
					if fade > 0.02:
						item["crystal"].material_override = item["crystal_fade"]
						item["crystal_fade"].set_shader_parameter("fade", fade)
					else:
						item["crystal"].material_override = item["crystal_mat"]

	for uid in hero_nodes:
		var item: Dictionary = hero_nodes[uid]
		var u = null
		for x in sim.heroes:
			if x.uid == uid:
				u = x
				break
		var hero_alive: bool = u != null and u.is_alive()
		if u == null:
			item["root"].visible = false
			continue
		# 4.69/4.70「被击败坐地上」：保持人形可见 2 秒（与死亡停留镜头同步）——
		# 瘫坐 + 垂头 + 头顶三颗小星绕圈；之后隐藏，复活恢复。
		if hero_alive:
			if bool(item.get("downed", false)):
				item["downed"] = false
				var st0: Node3D = item.get("death_stars")
				if st0 != null:
					st0.visible = false
		else:
			if not bool(item.get("downed", false)):
				item["downed"] = true
				# 4.70：坐地冒星星维持 2 秒（1 秒太短，刚坐下就消失）。
				item["downed_t"] = 2.0
				var st1: Node3D = item.get("death_stars")
				if st1 == null:
					st1 = _make_death_stars()
					(item["root"] as Node3D).add_child(st1)
					item["death_stars"] = st1
				st1.visible = true
				var brp: Vector2 = sim.render_pos(u)
				_spawn_ring(Vector3(brp.x, 6.0, brp.y), u.accent, 70.0, 0.45)
				_spawn_spark(Vector3(brp.x, 22.0, brp.y), u.accent, 8.0)
			else:
				item["downed_t"] = float(item.get("downed_t", 0.0)) - delta
				var st2: Node3D = item.get("death_stars")
				if st2 != null:
					st2.rotation.y += delta * 3.2
		item["root"].visible = hero_alive or float(item.get("downed_t", 0.0)) > 0.0
		# 4.73 隐身（尖刺伏击/隐身伏击）期间本体快速闪烁，敌人的锁定感被削弱。
		if hero_alive and float(u.vanish_t) > 0.0:
			item["root"].visible = item["root"].visible and int(Time.get_ticks_msec() / 90) % 2 == 0

	var dead_minions: Array = []
	for uid in minion_nodes:
		if not live.has(uid):
			(minion_nodes[uid] as Dictionary)["root"].queue_free()
			dead_minions.append(uid)
	for uid in dead_minions:
		minion_nodes.erase(uid)

	_sync_potions()


func _face_yaw(item: Dictionary, u, delta: float) -> void:
	# 朝向跟随移动/攻击/施法方向（任意角度）；保留水平行走的 20° 露脸偏置，
	# 纯竖直不偏。3v3 水平移动时与旧版 ±(90°-19.5°) 完全一致。
	if not item.has("yaw"):
		var y0 := PI * 0.5 - 0.34
		item["yaw"] = y0 if u.facing >= 0.0 else -y0
	var d: Vector2 = u.face_dir
	if d.length_squared() > 0.0001:
		d = d.normalized()
		var yaw_target := atan2(d.x, d.y) - 0.34 * signf(d.x) * (1.0 - absf(d.y))
		item["yaw"] = lerp_angle(float(item["yaw"]), yaw_target, 1.0 - exp(-12.0 * delta))
	(item["root"] as Node3D).rotation.y = float(item["yaw"])


func _sync_potions() -> void:
	# 一塔后的回血药剂：绿色小药瓶 + 地面光圈，喝掉后隐藏，30 秒后重新出现。
	for p in sim.potions:
		var node: Node3D = potion_nodes.get(p.view_id)
		if node == null:
			node = _make_potion_node()
			add_child(node)
			potion_nodes[p.view_id] = node
		node.visible = p.active
		if not p.active:
			continue
		var bob := sin(Time.get_ticks_msec() * 0.003 + float(p.view_id) * 1.7) * 4.0
		node.position = Vector3(p.pos.x, 2.0 + bob, p.pos.y)
		node.rotation.y += 0.02


func _make_potion_node() -> Node3D:
	# 不透明体素小瓶：绿玻璃 + 浅绿颈 + 木塞 + 白十字；脚下 alpha 光晕环保留。
	var root := Node3D.new()
	var mesh = _model("potion", func(): return BlockModels.potion(atlas))
	var body := _make_instance(mesh)
	root.add_child(body)
	var glow := MeshInstance3D.new()
	var gm := CylinderMesh.new()
	gm.top_radius = 30.0
	gm.bottom_radius = 30.0
	gm.height = 0.6
	gm.radial_segments = 28
	glow.mesh = gm
	glow.position.y = 1.0
	glow.material_override = _alpha_material(Color(0.45, 1.0, 0.6, 0.22))
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(glow)
	return root


func _step_clouds(delta: float) -> void:
	for c in cloud_nodes:
		var node: Node3D = c["node"]
		node.position.x += float(c["speed"]) * delta
		if node.position.x > sim.map_w + 500.0:
			node.position.x = -500.0


func _sync_hero(u, delta: float) -> void:
	var item = hero_nodes.get(u.uid)
	if item == null:
		_add_hero(u)
		item = hero_nodes[u.uid]
	var root: Node3D = item["root"]
	var s: float = item["scale"]
	var rp: Vector2 = sim.render_pos(u)
	root.position = Vector3(rp.x, 0, rp.y)
	_face_yaw(item, u, delta)
	var base_yaw: float = root.rotation.y
	# 冲刺/跳跃/闪现/后跃的残影：王者式位移会留一串速度影。
	var move_kind := str(u.move_skill_kind)
	if u.move_skill_total > 0.0 and (move_kind == "dash" or move_kind == "leap" or move_kind == "blink" or move_kind == "backstep"):
		item["ghost_t"] = float(item.get("ghost_t", 0.0)) + delta
		if float(item["ghost_t"]) >= 0.07:
			item["ghost_t"] = 0.0
			_spawn_ghost(Vector3(rp.x, 0.0, rp.y), u.accent)
	var aura = item.get("aura")
	if aura != null:
		var buffed := float(sim.team_buff_t[int(u.team)]) > 0.0
		aura.visible = buffed
		if buffed:
			var at := Time.get_ticks_msec() * 0.001
			aura.rotation.y = at * 2.4
			var ar = item.get("aura_ring")
			if ar != null:
				ar.scale = Vector3.ONE * (1.0 + sin(at * 6.0) * 0.06)
			var asp: Array = item.get("aura_sparks", [])
			for k in range(asp.size()):
				var ang := at * 3.0 + TAU * float(k) / float(maxi(1, asp.size()))
				(asp[k] as Node3D).position = Vector3(cos(ang) * 28.0,
					30.0 + float(k) * 14.0 + sin(at * 4.0 + float(k)) * 4.0, sin(ang) * 28.0)
	# 沧海守护 / 炎龙之力：只有该英雄第一次拿到对应增益时才创建节点（4.43 懒创建），
	# 之后按团队计时显示；无增益时零节点、零绘制。
	var tide_on := float(sim.tide_buff_t[int(u.team)]) > 0.0
	var flame_on := float(sim.flame_buff_t[int(u.team)]) > 0.0
	if (tide_on or flame_on) and not bool(item.get("buff_fx_ready", false)):
		_create_buff_fx(item, root)
	if item.has("tide_fx"):
		var tide_fx: Node3D = item["tide_fx"]
		tide_fx.visible = tide_on
		if tide_on:
			var wt2 := Time.get_ticks_msec() * 0.001
			var trs: Array = item.get("tide_rings", [])
			for k in range(trs.size()):
				var trk: Node3D = trs[k]
				var base_s := 1.0 if k == 0 else 0.8
				trk.scale = Vector3.ONE * base_s * (1.0 + sin(wt2 * 2.2 + float(k) * 0.8) * 0.05)
			var tbs: Array = item.get("tide_bubbles", [])
			for k in range(tbs.size()):
				var rise := fmod(wt2 * 32.0 + float(k) * 24.0, 98.0)
				var ang2 := wt2 * 1.7 + TAU * float(k) / float(maxi(1, tbs.size()))
				(tbs[k] as Node3D).position = Vector3(cos(ang2) * 26.0, 6.0 + rise,
					sin(ang2) * 26.0)
				(tbs[k] as Node3D).scale = Vector3.ONE * (0.7 + 0.3 * sin(wt2 * 5.0 + float(k)))
	var flame_fx: Node3D = item.get("flame_fx")
	if flame_fx != null:
		flame_fx.visible = flame_on
		if flame_on:
			var ft2 := Time.get_ticks_msec() * 0.001
			var fring: Node3D = item.get("flame_ring")
			if fring != null:
				fring.scale = Vector3.ONE * (1.0 + sin(ft2 * 9.0) * 0.06)
			var tgs: Array = item.get("flame_tongues", [])
			for k in range(tgs.size()):
				var ang3 := ft2 * 2.6 + TAU * float(k) / float(maxi(1, tgs.size()))
				var tn: Node3D = tgs[k]
				tn.position = Vector3(cos(ang3) * 22.0,
					18.0 + sin(ft2 * 7.0 + float(k) * 1.7) * 12.0 + float(k) * 4.0,
					sin(ang3) * 22.0)
				tn.scale = Vector3(1.0, 0.75 + 0.35 * absf(sin(ft2 * 11.0 + float(k) * 2.1)), 1.0)
				tn.rotation.z = sin(ft2 * 6.0 + float(k)) * 0.18
	# 攻击起始帧：按英雄的主武器放一次挥砍/弓弦/法杖闪光。
	var atk_now: bool = u.atk_anim > 0.0
	if atk_now and not bool(item.get("atk_active", false)):
		_weapon_strike(u)
	item["atk_active"] = atk_now
	# 大招台词：cast_total > 0.4 表示第 3 条大招（小技能是 0.34 秒）。
	var cast_now: bool = u.cast_anim > 0.0
	if cast_now and not bool(item.get("cast_active", false)):
		item["cast_action"] = cast_action_for(str(u.hero_id), int(u.cast_index), str(u.cast_kind))
		if int(u.cast_index) == 2:
			_queue_ult(u)
	item["cast_active"] = cast_now
	var step := 1.0 / 30.0
	var wt: float = u.walk_t
	if u.moving:
		wt -= (1.0 - sim.interp_alpha) * step
	var bob := absf(sin(wt * 9.0)) * (4.0 if u.moving else 0.0)
	root.position.y = bob
	if u.move_skill_total > 0.0:
		var mk := 1.0 - clampf(u.move_skill_t / u.move_skill_total, 0.0, 1.0)
		if u.move_skill_kind == "leap":
			root.position.y += sin(mk * PI) * 72.0
		elif u.move_skill_kind == "backstep":
			root.position.y += sin(mk * PI) * 18.0
		elif u.move_skill_kind == "dash":
			# 4.72 海豚逐浪冲：带 arc 的冲刺沿弧线跃起落下。
			var md: Dictionary = u.move_skill_data.get("skill", {})
			if bool(md.get("arc", false)):
				root.position.y += sin(mk * PI) * 66.0
	var sxz := 1.0
	var sy := 1.0
	if u.atk_anim > 0.0:
		var k: float = 1.0 - u.atk_anim / 0.34
		sxz = 1.0 + sin(k * PI) * 0.08
		sy = 1.0 - sin(k * PI) * 0.06
	if u.hurt_anim > 0.0:
		sxz = 0.94
	root.scale = Vector3(s * sxz, s * sy, s * sxz)

	var limbs: Dictionary = item["limbs"]
	var now := Time.get_ticks_msec() * 0.001
	var phase := now + float(u.uid) * 0.7
	var swing := sin(wt * 9.0) if u.moving else 0.0

	# 腿：走路前后摆；待机时轻微屈膝。
	var leg_l: Node3D = limbs["leg_l"]
	var leg_r: Node3D = limbs["leg_r"]
	leg_l.rotation.x = swing * 0.72
	leg_r.rotation.x = -swing * 0.72

	# 手臂：先铺走路摆臂 + 待机呼吸，再叠加攻击/施法姿势。
	var idle := sin(phase * 2.2) * 0.05
	var arm_l: Node3D = limbs["arm_l"]
	var arm_r: Node3D = limbs["arm_r"]
	var arm_l_x := -swing * 0.58 + idle
	var arm_r_x := swing * 0.58 - idle
	var arm_l_z := 0.06 + sin(phase * 1.7) * 0.03
	var arm_r_z := -arm_l_z

	if u.atk_anim > 0.0:
		var k: float = 1.0 - u.atk_anim / 0.34
		var punch := sin(k * PI)
		if u.attack_range > 250.0:
			# 远程按武器分化：弓手拉弦、杖系抬杖，其余保持双手前推。
			if u.hero_id == "cat" or u.hero_id == "deer":
				arm_l_x = -1.15 * punch
				arm_r_x = 0.55 * punch
				arm_r_z = -0.45 * punch
			elif u.hero_id in ["fox", "owl", "rabbit", "frog", "penguin", "sheep",
					"giraffe", "koala", "crane"]:
				arm_r_x = -1.55 * punch
				arm_l_x = -0.95 * punch
			else:
				arm_l_x = -1.25 * punch
				arm_r_x = -1.25 * punch
		else:
			# 近战：右手抡爪，左手后撤。
			arm_r_x = -2.15 * punch
			arm_r_z = -0.35 * punch
			arm_l_x = 0.35 * punch

	if u.cast_anim > 0.0:
		var ck: float = 1.0 - u.cast_anim / maxf(0.01, u.cast_total)
		var raise := sin(ck * PI)
		arm_l_x = -2.35 * raise
		arm_r_x = -2.35 * raise
		arm_l_z = 0.3 * raise
		arm_r_z = -0.3 * raise

	arm_l.rotation.x = arm_l_x
	arm_r.rotation.x = arm_r_x
	arm_l.rotation.z = arm_l_z
	arm_r.rotation.z = arm_r_z

	# 头：走路点头 + 受击后仰 + 施法抬下巴。
	var head: Node3D = limbs["head"]
	var head_x := sin(wt * 9.0) * 0.045 * (1.0 if u.moving else 0.0)
	head_x += sin(phase * 2.0) * 0.02
	if u.hurt_anim > 0.0:
		head_x -= 0.28
	if u.cast_anim > 0.0:
		head_x += 0.18
	head.rotation.x = head_x
	head.rotation.y = sin(phase * 0.9) * 0.10

	# 尾巴：左右甩 + 走路时上下颤。
	var tail: Node3D = limbs["tail"]
	tail.rotation.y = sin(phase * 4.2) * (0.38 + (0.18 if u.moving else 0.0))
	tail.rotation.x = sin(phase * 3.1) * 0.12 - swing * 0.10

	# 入场姿势：1.1 秒内覆盖手臂/头部，之后自然回到常规动画。
	var et: float = float(item.get("entrance_t", 0.0))
	if et > 0.0:
		et = maxf(0.0, et - delta)
		item["entrance_t"] = et
		var ek := sin((1.0 - et / 1.1) * PI)
		match u.hero_id:
			"turtle":
				arm_l.rotation.x = -2.1 * ek
				arm_r.rotation.x = 0.35 * ek
				head.rotation.x = 0.14 * ek
			"hedgehog":
				arm_l.rotation.x = -2.3 * ek
				arm_r.rotation.x = -2.3 * ek
				head.rotation.x = -0.12 * ek
			"redpanda":
				arm_r.rotation.x = -2.6 * ek
				arm_l.rotation.x = 0.5 * ek
				head.rotation.x = -0.20 * ek
				tail.rotation.x = 0.5 * ek
			"wolf":
				head.rotation.x = -0.5 * ek
				arm_l.rotation.x = 0.55 * ek
				arm_r.rotation.x = 0.55 * ek
			"crane":
				arm_l.rotation.z = 1.15 * ek
				arm_r.rotation.z = -1.15 * ek
				arm_r.rotation.x = -1.7 * ek
				head.rotation.x = -0.10 * ek

	# 技能释放动作：整体旋转 / 跳砸 / 前冲 / 施法 / 吼叫 / 祈祷等，
	# 叠在标准施法手臂姿势上方，让每条技能都有像「筋斗跃」那样的全身动作。
	var act_yaw := 0.0
	var act_pitch := 0.0
	var act_roll := 0.0
	var act_lift := 0.0
	var act_sxz := 1.0
	var act_sy := 1.0
	if u.cast_anim > 0.0:
		var ck: float = 1.0 - u.cast_anim / maxf(0.01, u.cast_total)
		var act: String = str(item.get("cast_action", "cast"))
		var env: float = sin(ck * PI)
		var has_move: bool = u.move_skill_total > 0.0
		match act:
			"spin":
				var turns: float = 2.2 if int(u.cast_index) == 2 else 1.2
				act_yaw = TAU * turns * ck
				act_lift = env * 8.0
				arm_l.rotation.x = 0.0
				arm_r.rotation.x = 0.0
				arm_l.rotation.z = env * 1.35
				arm_r.rotation.z = -env * 1.35
				head.rotation.x = env * 0.05
				tail.rotation.y += env * 0.8
			"sweep":
				act_yaw = TAU * ck
				act_lift = env * 6.0
				arm_l.rotation.x = 0.0
				arm_r.rotation.x = 0.0
				arm_l.rotation.z = env * 1.5
				arm_r.rotation.z = -env * 1.5
				head.rotation.x = env * 0.05
				tail.rotation.y += env * 0.9
			"twirl":
				act_yaw = TAU * 1.6 * ck
				act_lift = env * 14.0
				arm_l.rotation.x = -0.6 * env
				arm_r.rotation.x = -0.6 * env
				arm_l.rotation.z = env * 1.2
				arm_r.rotation.z = -env * 1.2
				head.rotation.x = env * 0.10
			"slam":
				var s_up: float = clampf(ck / 0.45, 0.0, 1.0)
				var s_down: float = clampf((ck - 0.45) / 0.2, 0.0, 1.0)
				var s_raise: float = sin(s_up * PI * 0.5) * (1.0 - s_down)
				if not has_move:
					act_lift = s_raise * 50.0
				act_sy = 1.0 - sin(s_down * PI) * 0.16
				arm_l.rotation.x = -2.5 * s_raise + 0.9 * sin(s_down * PI)
				arm_r.rotation.x = arm_l.rotation.x
				arm_l.rotation.z = 0.25
				arm_r.rotation.z = -0.25
				head.rotation.x = -0.12 * sin(s_down * PI)
			"stomp":
				var st_up: float = clampf(ck / 0.4, 0.0, 1.0)
				var st_down: float = clampf((ck - 0.4) / 0.18, 0.0, 1.0)
				var st_raise: float = sin(st_up * PI * 0.5) * (1.0 - st_down)
				if not has_move:
					act_lift = st_raise * 20.0
				act_sy = 1.0 - sin(st_down * PI) * 0.12
				arm_l.rotation.x = -2.2 * st_raise + 0.8 * sin(st_down * PI)
				arm_r.rotation.x = arm_l.rotation.x
				head.rotation.x = -0.10 * sin(st_down * PI)
			"charge":
				act_pitch = 0.24 * env
				act_lift = 5.0 * env
				arm_l.rotation.x = 0.8 * env
				arm_r.rotation.x = 0.8 * env
				head.rotation.x = -0.15 * env
			"cast":
				act_lift = 10.0 * env
				arm_l.rotation.x = -1.4 * env
				arm_r.rotation.x = -1.4 * env
				arm_l.rotation.z = 0.35
				arm_r.rotation.z = -0.35
				head.rotation.x = 0.12 * env
			"slash":
				act_yaw = env * 0.5
				arm_r.rotation.x = -1.9 * env
				arm_r.rotation.z = -0.45 * env
				arm_l.rotation.x = 0.35 * env
				head.rotation.y += -0.25 * env
			"roar":
				act_pitch = -0.18 * env
				arm_l.rotation.x = 0.4 * env
				arm_r.rotation.x = 0.4 * env
				arm_l.rotation.z = env * 1.0
				arm_r.rotation.z = -env * 1.0
				head.rotation.x += -0.25 * env
			"pray":
				act_lift = 10.0 * env
				arm_l.rotation.x = -2.5 * env
				arm_r.rotation.x = -2.5 * env
				arm_l.rotation.z = 0.2
				arm_r.rotation.z = -0.2
				head.rotation.x = 0.18 * env
			"crouch":
				act_sy = 1.0 - 0.12 * env
				arm_l.rotation.x = 0.5 * env
				arm_r.rotation.x = 0.5 * env
				head.rotation.x = -0.2 * env
			"dive":
				if not has_move:
					act_lift = env * 26.0
				act_pitch = 0.35 * env
				arm_l.rotation.z = env * 1.2
				arm_r.rotation.z = -env * 1.2
				arm_l.rotation.x = 0.5
				arm_r.rotation.x = 0.5
				head.rotation.x = -0.2 * env
			_:
				pass
	root.position.y += act_lift
	root.rotation = Vector3(act_pitch, base_yaw + act_yaw, act_roll)
	root.scale = Vector3(s * sxz * act_sxz, s * sy * act_sy, s * sxz * act_sxz)
	# 4.73 持续状态随身表现：护盾环绕 / 猎杀标记 / 慢半拍沙漏。
	_sync_status_fx(item, root, u)
	# 4.69：被击败坐地——身体下沉、双腿前伸、双臂自然垂、垂头摇晃（人形保持原大小）。
	if not u.is_alive():
		var dn := Time.get_ticks_msec() * 0.001 + float(u.uid) * 0.5
		root.position.y = -6.0
		root.rotation = Vector3(0.06, base_yaw, sin(dn * 2.6) * 0.05)
		leg_l.rotation.x = -1.5
		leg_r.rotation.x = -1.25
		arm_l.rotation.x = 0.35
		arm_r.rotation.x = 0.28
		arm_l.rotation.z = 0.3
		arm_r.rotation.z = -0.3
		head.rotation.x = 0.32 + sin(dn * 2.4) * 0.07
		head.rotation.y = sin(dn * 1.7) * 0.12
		tail.rotation.y = sin(dn * 2.0) * 0.14


func _sync_minion(u, delta: float) -> void:
	var item = minion_nodes.get(u.uid)
	if item == null:
		_add_minion(u)
		item = minion_nodes[u.uid]
	var root: Node3D = item["root"]
	root.visible = true
	var rp: Vector2 = sim.render_pos(u)
	if bool(item.get("support", false)):
		# 叶灵漂浮：小幅上下 + 呼吸缩放；放技能时鼓起一圈，不做小兵的弹跳步伐。
		root.position = Vector3(rp.x, 4.0 + sin(Time.get_ticks_msec() * 0.0025 + float(u.uid)) * 1.8, rp.y)
		_face_yaw(item, u, delta)
		var breath := 1.0 + sin(Time.get_ticks_msec() * 0.002 + float(u.uid)) * 0.02
		if u.cast_anim > 0.0:
			var ck := 1.0 - clampf(u.cast_anim / maxf(0.01, u.cast_total), 0.0, 1.0)
			breath += sin(ck * PI) * 0.12
		root.scale = Vector3.ONE * breath
		return
	var step := 1.0 / 30.0
	var wt: float = u.walk_t
	if u.moving:
		wt -= (1.0 - sim.interp_alpha) * step
	root.position = Vector3(rp.x, absf(sin(wt * 8.0)) * (5.0 if u.moving else 0.0), rp.y)
	_face_yaw(item, u, delta)
	var sxz := 1.0
	var sy := 1.0
	if u.atk_anim > 0.0:
		var k: float = 1.0 - u.atk_anim / 0.22
		sxz = 1.0 + sin(k * PI) * 0.16
		sy = 1.0 - sin(k * PI) * 0.14
	root.scale = Vector3(sxz, sy, sxz)


func _shot_material(c: Color) -> StandardMaterial3D:
	var key := c.to_html()
	if shot_mats.has(key):
		return shot_mats[key]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	shot_mats[key] = m
	return m


func _sync_shots(delta: float) -> void:
	var live: Dictionary = {}
	for p in sim.shots:
		live[p.view_id] = true
		var node = shot_nodes.get(p.view_id)
		if node == null:
			if not shot_free.is_empty():
				node = shot_free.pop_back()
			else:
				node = _make_shot_node()
				add_child(node)
			shot_nodes[p.view_id] = node
		node.visible = true
		var rp: Vector2 = p.prev_pos.lerp(p.pos, sim.interp_alpha)
		node.position = Vector3(rp.x, 34.0, rp.y)
		node.mesh = _shot_mesh(p.style)
		node.material_override = _shot_material(Color(p.color.r, p.color.g, p.color.b, 0.95))
		var sz: float = maxf(0.7, p.size / 7.0)
		node.scale = Vector3(sz, sz, sz)
		# 弹道拖尾：每个弹道每 0.08 秒留一颗发光小点，远程技能不再只是一根线。
		var tt: float = float(shot_trail.get(p.view_id, 0.0)) + delta
		if tt >= 0.08:
			tt = 0.0
			var tm := _fx_mesh("fx_shot_trail", func():
				var b := BoxMesh.new()
				b.size = Vector3(7, 7, 7)
				return b)
			_add_fx_mesh(tm, _fx_glow(p.color, 0.65),
				Vector3(rp.x, 34.0, rp.y), 0.16, 0.7, 0.1)
		shot_trail[p.view_id] = tt
		# 箭矢沿飞行方向，其他弹道自旋，让不同英雄的普攻一眼能区分。
		match p.style:
			"arrow":
				node.rotation.y = atan2(p.dir.x, p.dir.y)
				node.rotation.z = 0.0
			"leaf":
				node.rotation.y += 0.16
				node.rotation.z = 0.55
			"star":
				node.rotation.y += 0.30
				node.rotation.z = 0.78
			"moon":
				node.rotation.y += 0.35
				node.rotation.z = 0.2
			"bubble":
				node.rotation.y += 0.06
				node.rotation.z = 0.0
			_:
				node.rotation.y += 0.25
				node.rotation.z = 0.0

	var dead: Array = []
	for vid in shot_nodes:
		if not live.has(vid):
			var node: MeshInstance3D = shot_nodes[vid]
			node.visible = false
			shot_free.append(node)
			dead.append(vid)
	for vid in dead:
		shot_nodes.erase(vid)
		shot_trail.erase(vid)


func _make_shot_node() -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = _shot_mesh("cube")
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


func _shot_mesh(style: String) -> Mesh:
	if shot_meshes.has(style):
		return shot_meshes[style]
	var mesh: Mesh
	match style:
		"arrow":
			var b := BoxMesh.new()
			b.size = Vector3(5, 5, 26)
			mesh = b
		"leaf":
			var b := BoxMesh.new()
			b.size = Vector3(9, 3, 18)
			mesh = b
		"claw":
			var b := BoxMesh.new()
			b.size = Vector3(7, 4, 20)
			mesh = b
		"star":
			var b := BoxMesh.new()
			b.size = Vector3(16, 5, 16)
			mesh = b
		"bubble":
			var s := SphereMesh.new()
			s.radius = 9.0
			s.height = 18.0
			s.radial_segments = 10
			s.rings = 5
			mesh = s
		"ice":
			var b := BoxMesh.new()
			b.size = Vector3(9, 9, 20)
			mesh = b
		"moon":
			var t := TorusMesh.new()
			t.inner_radius = 4.0
			t.outer_radius = 9.0
			t.rings = 10
			t.ring_segments = 4
			mesh = t
		_:
			var b := BoxMesh.new()
			b.size = Vector3(13, 13, 13)
			mesh = b
	shot_meshes[style] = mesh
	return mesh


func _sync_swarms() -> void:
	# 4.54 万蜂风暴：sim.swarms 按序增加/消散，节点按索引对齐建删；整队网格 + 轻微起伏。
	# 4.71 巨浪推进复用同一数组：mode=="wave" 时换成浪墙网格、贴地不浮。
	var live: int = sim.swarms.size() if sim != null else 0
	while swarm_nodes.size() > live:
		var old: Node3D = swarm_nodes.pop_back()
		old.queue_free()
	var swarm_mesh: ArrayMesh = _model("swarm_bees", func(): return BlockModels.swarm_bees(atlas))
	var wave_mesh: ArrayMesh = _model("swarm_wave", func(): return BlockModels.wave_wall(atlas, 0))
	while swarm_nodes.size() < live:
		var n := Node3D.new()
		var mi := MeshInstance3D.new()
		mi.mesh = swarm_mesh
		mi.material_override = _mesh_material(swarm_mesh)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.add_child(mi)
		add_child(n)
		swarm_nodes.append(n)
	var t := float(Time.get_ticks_msec()) * 0.001
	for i in range(live):
		var sw: Dictionary = sim.swarms[i]
		var at: Vector2 = sw["pos"]
		var dir: Vector2 = sw["dir"]
		var nd: Node3D = swarm_nodes[i]
		var is_wave := str(sw.get("mode", "bees")) == "wave"
		var mi: MeshInstance3D = nd.get_child(0)
		var want_mesh: ArrayMesh = wave_mesh if is_wave else swarm_mesh
		if mi.mesh != want_mesh:
			mi.mesh = want_mesh
			mi.material_override = _mesh_material(want_mesh)
		if is_wave:
			nd.position = Vector3(at.x, 0.0, at.y)
		else:
			nd.position = Vector3(at.x, 4.0 + sin(t * 9.0 + float(i) * 1.7) * 2.0, at.y)
		nd.rotation.y = atan2(dir.x, dir.y)


func _sync_zones() -> void:
	if zone_mesh == null:
		# 用扁平圆柱做圆形范围指示，避免方块缩放后变成方形。
		zone_mesh = CylinderMesh.new()
		zone_mesh.top_radius = 1.0
		zone_mesh.bottom_radius = 1.0
		zone_mesh.height = 0.8
		zone_mesh.radial_segments = 32
		zone_mesh.rings = 1
	while zone_nodes.size() < sim.zones.size():
		var node := MeshInstance3D.new()
		node.mesh = zone_mesh
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
		zone_nodes.append(node)
	for i in range(zone_nodes.size()):
		var node: MeshInstance3D = zone_nodes[i]
		if i >= sim.zones.size():
			node.visible = false
			continue
		var z = sim.zones[i]
		node.visible = true
		node.position = Vector3(z.pos.x, 1.2, z.pos.y)
		node.scale = Vector3(z.radius, 1.0, z.radius)
		node.material_override = _alpha_material(Color(z.color.r, z.color.g, z.color.b, 0.30))


func _alpha_material(c: Color, unshaded := true) -> StandardMaterial3D:
	var key := c.to_html() + "_" + str(unshaded)
	if alpha_mats.has(key):
		return alpha_mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if unshaded else BaseMaterial3D.SHADING_MODE_PER_PIXEL
	alpha_mats[key] = m
	return m


func _on_fx(kind: String, pos: Vector3, color: Color, radius: float) -> void:
	if kind.begins_with("cast_"):
		_spawn_cast_flare(pos, color, radius)
		_spawn_style(kind.substr(5), pos, color, radius)
		return
	if kind == "punch":
		_flash_screen(color)
		return
	if kind == "support_pulse":
		# 叶灵回血：叶绿光环 + 五颗上升光点。
		_spawn_ring(pos, color, radius, 0.6)
		for i in range(5):
			var a := TAU * float(i) / 5.0
			var at := pos + Vector3(cos(a) * radius * 0.35, 6.0 + float(i) * 3.0,
				sin(a) * radius * 0.35)
			_spawn_spark(at, Color(0.80, 1.0, 0.70), 6.0)
		return
	if kind == "support_knock":
		# 叶灵技能击退：金色冲击环 + 外圈金点。
		_spawn_ring(pos, color, radius, 0.42)
		for i in range(8):
			var a := TAU * float(i) / 8.0
			var at := pos + Vector3(cos(a) * radius * 0.62, 10.0 + float(i % 3) * 4.0,
				sin(a) * radius * 0.62)
			_spawn_spark(at, Color(1.0, 0.90, 0.60), 7.0)
		return
	match kind:
		"ring":
			_spawn_ring(pos, color, maxf(radius, 30.0), 0.42)
		"burst":
			_spawn_burst(pos, color, 0.36)
		"hit":
			_spawn_burst(pos, color, 0.20)
			_spawn_spark(pos, color, 6.0)
		"slash":
			_spawn_slash(pos, color)
		"muzzle":
			_spawn_burst(pos, color, 0.14)
		"debris":
			_spawn_debris(pos, color, maxi(6, int(radius / 16.0)))
		"potion_spawn":
			_spawn_style("leafheal", pos, color, 110.0)
		"potion_pick":
			_spawn_style("leafheal", pos, color, 90.0)
			_spawn_burst(pos, color, 0.30)
		"arrow_rain":
			_spawn_arrow_rain(pos, color, radius)


func _on_beam_fx(from: Vector3, to: Vector3, color: Color, width: float) -> void:
	# 光柱 / 月链 / 鹤羽：用一根细长盒子连接两点，短暂闪过后消失。
	var delta := to - from
	var length := delta.length()
	if length < 1.0:
		return
	var mesh := _fx_mesh("fx_beam", func():
		var bm := BoxMesh.new()
		bm.size = Vector3(1.0, 1.0, 1.0)
		return bm)
	var node := _acquire_fx_node(mesh, _fx_mat(color, 0.85))
	node.position = from + delta * 0.5
	node.scale = Vector3(length, maxf(width, 8.0), maxf(width, 8.0))
	node.rotation = Vector3(0.0, atan2(-delta.z, delta.x), 0.0)
	_push_fx(node, 0.24, 0.35, 2.2)
	_spawn_burst(to, color, 0.28)


func _spawn_ring(pos: Vector3, color: Color, radius: float, life: float) -> void:
	var rkey := "fx_ring_%d" % int(round(radius))
	var torus: Mesh
	if fx_mesh_cache.has(rkey):
		torus = fx_mesh_cache[rkey]
	else:
		var tm := TorusMesh.new()
		tm.inner_radius = radius * 0.90
		tm.outer_radius = radius
		tm.rings = 32
		tm.ring_segments = 6
		fx_mesh_cache[rkey] = tm
		torus = tm
	var node := _acquire_fx_node(torus, _alpha_material(Color(color.r, color.g, color.b, 0.85)))
	node.position = Vector3(pos.x, 1.6, pos.z)
	_push_fx(node, life, 0.75, 1.15)


func _spawn_burst(pos: Vector3, color: Color, life: float) -> void:
	var cube: Mesh
	if fx_mesh_cache.has("fx_burst"):
		cube = fx_mesh_cache["fx_burst"]
	else:
		var bm := BoxMesh.new()
		bm.size = Vector3(20, 20, 20)
		fx_mesh_cache["fx_burst"] = bm
		cube = bm
	var node := _acquire_fx_node(cube, _alpha_material(Color(color.r, color.g, color.b, 0.92)))
	node.position = Vector3(pos.x, maxf(pos.y, 10.0), pos.z)
	_push_fx(node, life, 0.5, 1.7)


func _spawn_slash(pos: Vector3, color: Color) -> void:
	var box: Mesh
	if fx_mesh_cache.has("fx_slash"):
		box = fx_mesh_cache["fx_slash"]
	else:
		var bm := BoxMesh.new()
		bm.size = Vector3(96, 8, 18)
		fx_mesh_cache["fx_slash"] = bm
		box = bm
	var node := _acquire_fx_node(box, _alpha_material(Color(color.r, color.g, color.b, 0.9)))
	node.position = Vector3(pos.x, 34.0, pos.z)
	node.rotation_degrees = Vector3(0, 0, 22)
	_push_fx(node, 0.13, 0.6, 1.1)


func _fx_mat(c: Color, a := 0.9) -> StandardMaterial3D:
	var key := "fx_" + c.to_html() + "_" + str(a)
	if alpha_mats.has(key):
		return alpha_mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(c.r, c.g, c.b, a)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	alpha_mats[key] = m
	return m


func _fx_mesh(key: String, factory: Callable) -> Mesh:
	if fx_mesh_cache.has(key):
		return fx_mesh_cache[key]
	var m: Mesh = factory.call()
	fx_mesh_cache[key] = m
	return m


func _fx_evict_one() -> bool:
	# 超容时淘汰最旧的非大招粒子（life ≤ 0.5s），节点直接回池。
	for i in range(fx_items.size()):
		var it: Dictionary = fx_items[i]
		if float(it["life"]) <= 0.5:
			var n: MeshInstance3D = it["node"]
			n.visible = false
			n.mesh = null
			n.material_override = null
			fx_free.append(n)
			fx_items.remove_at(i)
			return true
	return false


func _acquire_fx_node(mesh: Mesh, mat: Material) -> MeshInstance3D:
	# 材质按实例复制：共享模板在淡出时会被同色 FX 互相覆盖 alpha。
	var node: MeshInstance3D
	if not fx_free.is_empty():
		node = fx_free.pop_back()
		fx_pool_hits += 1
	else:
		node = MeshInstance3D.new()
		add_child(node)
		fx_pool_misses += 1
	node.visible = true
	node.mesh = mesh
	node.material_override = mat.duplicate() if mat is StandardMaterial3D else mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.position = Vector3.ZERO
	node.rotation = Vector3.ZERO
	node.scale = Vector3.ONE
	return node


func _push_fx(node: MeshInstance3D, life: float, start: float, end: float,
		vel := Vector3.ZERO, spin := Vector3.ZERO) -> void:
	if fx_items.size() >= FX_MAX and not _fx_evict_one():
		if not fx_evict_warned:
			fx_evict_warned = true
			push_warning("[VIEW] fx capacity %d reached, drop new fx" % FX_MAX)
		node.visible = false
		node.mesh = null
		node.material_override = null
		fx_free.append(node)
		return
	var base_a := 1.0
	var m := node.material_override as StandardMaterial3D
	if m != null:
		base_a = m.albedo_color.a
	var item: Dictionary = {"node": node, "t": 0.0, "life": life, "start": start, "end": end,
		"base_a": base_a}
	if vel != Vector3.ZERO:
		item["vel"] = vel
	if spin != Vector3.ZERO:
		item["spin"] = spin
	fx_items.append(item)
	fx_peak = maxi(fx_peak, fx_items.size())


func _add_fx_mesh(mesh: Mesh, mat: Material, at: Vector3, life: float, start: float, end: float,
		vel := Vector3.ZERO, spin := Vector3.ZERO, rot := Vector3.ZERO) -> void:
	var node := _acquire_fx_node(mesh, mat)
	node.position = at
	node.rotation = rot
	_push_fx(node, life, start, end, vel, spin)


func _build_audio() -> void:
	# 资产：assets/audio/atk/atk_<id>.wav、assets/audio/ult/ult_<id>.wav（48k 单声道）。
	# 3D 声源：听者=当前相机，unit_size 按本作镜头距离（约 500）定标，远处自然衰减并静音。
	var bus := "SFX" if AudioServer.get_bus_index("SFX") != -1 else "Master"
	for id in sim.defs_by_id.keys():
		var atk_path := "res://assets/audio/atk/atk_%s.wav" % str(id)
		if ResourceLoader.exists(atk_path):
			audio_atk[str(id)] = load(atk_path)
		var ult_path := "res://assets/audio/ult/ult_%s.wav" % str(id)
		if ResourceLoader.exists(ult_path):
			audio_ult[str(id)] = load(ult_path)
	for i in range(10):
		var p := AudioStreamPlayer3D.new()
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_SQUARE_DISTANCE
		p.unit_size = 600.0
		p.max_distance = 1500.0
		p.max_db = 0.0
		p.bus = bus
		add_child(p)
		audio_pool.append(p)
	# 台词单独成池：普攻每秒约 9 次，会和 1–3 秒的台词抢同一个播放器把话掐断。
	# 低通也要关掉，默认 -24 dB @5 kHz 会把台词的辅音削成闷声。
	for i in range(4):
		var v := AudioStreamPlayer3D.new()
		v.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_SQUARE_DISTANCE
		v.unit_size = 600.0
		v.max_distance = 1500.0
		v.max_db = 0.0
		v.attenuation_filter_db = 0.0
		v.bus = bus
		add_child(v)
		voice_pool.append(v)
	bgm_bus = AudioServer.get_bus_index("BGM")


func _queue_atk(u) -> void:
	var stream = audio_atk.get(u.hero_id)
	if stream == null:
		return
	var rp: Vector2 = sim.render_pos(u)
	audio_queue.append({"stream": stream, "pos": Vector3(rp.x, 24.0, rp.y),
		"pitch": rng.randf_range(0.94, 1.06), "volume": -9.0})


func _queue_ult(u) -> void:
	var id := str(u.hero_id)
	var stream = audio_ult.get(id)
	if stream == null:
		return
	var now := Time.get_ticks_msec()
	# 同一英雄 8 秒内不重播台词。
	if now - int(ult_last_ms.get(id, -99999)) < 8000:
		return
	ult_last_ms[id] = now
	var rp: Vector2 = sim.render_pos(u)
	audio_queue.append({"stream": stream, "pos": Vector3(rp.x, 34.0, rp.y),
		"pitch": 1.0, "volume": -1.0, "voice": true})


func _flush_audio() -> void:
	# 同帧最多 6 个音效源：语音单独成池并先占位（最多 2 条），普攻音效再补满，
	# 不再出现「脚边 6 个普攻把远处队友台词按距离丢掉」。
	if audio_queue.is_empty():
		return
	var listen := Vector2.ZERO
	var vh2 = sim.viewer_hero() if sim != null else null
	if vh2 != null:
		listen = sim.render_pos(vh2)
	var voices: Array = []
	var effects: Array = []
	for req in audio_queue:
		var p: Vector3 = req["pos"]
		var d: float = Vector2(p.x, p.z).distance_to(listen)
		if d > 1500.0:
			continue
		req["d"] = d
		if bool(req.get("voice", false)):
			voices.append(req)
		else:
			effects.append(req)
	audio_queue.clear()
	voices.sort_custom(func(a, b): return float(a["d"]) < float(b["d"]))
	effects.sort_custom(func(a, b): return float(a["d"]) < float(b["d"]))
	var played := 0
	for req in voices:
		if played >= 2:
			break
		_play_voice(req)
		played += 1
	for req in effects:
		if played >= 6:
			break
		_play_effect(req)
		played += 1


func _play_voice(req: Dictionary) -> void:
	var player: AudioStreamPlayer3D = null
	for p in voice_pool:
		if not p.playing:
			player = p
			break
	if player == null and not voice_pool.is_empty():
		player = voice_pool[voice_next]
		voice_next = (voice_next + 1) % voice_pool.size()
	if player == null:
		return
	player.stream = req["stream"]
	player.position = req["pos"]
	player.pitch_scale = float(req.get("pitch", 1.0))
	player.volume_db = float(req["volume"])
	player.play()
	# 近距台词把 BGM 压下去，保证字听得清；远处队友台词只保留 3D 衰减，不打扰音乐。
	if bgm_bus != -1 and float(req["d"]) <= 700.0:
		var length: float = 2.0
		var stream = req["stream"]
		if stream != null:
			length = float(stream.get_length())
		bgm_duck_t = maxf(bgm_duck_t, length + 0.25)


func _play_effect(req: Dictionary) -> void:
	var player: AudioStreamPlayer3D = audio_pool[audio_next]
	audio_next = (audio_next + 1) % audio_pool.size()
	player.stream = req["stream"]
	player.position = req["pos"]
	player.pitch_scale = float(req["pitch"])
	player.volume_db = float(req["volume"])
	player.play()


func _step_bgm_duck(delta: float) -> void:
	if bgm_bus == -1:
		return
	bgm_duck_t = maxf(0.0, bgm_duck_t - delta)
	var target := -9.0 if bgm_duck_t > 0.0 else 0.0
	var cur := AudioServer.get_bus_volume_db(bgm_bus)
	# 压下约 0.12 秒，台词结束后约 0.35 秒恢复。
	var speed := 75.0 if target < cur else 26.0
	AudioServer.set_bus_volume_db(bgm_bus, move_toward(cur, target, speed * delta))


func set_audio_enabled(on: bool) -> void:
	# 声音开关要一并管住 3D 语音/普攻：它们直接播在 SFX 总线上，不走 Sfx.play。
	var bus := AudioServer.get_bus_index("SFX")
	if bus != -1:
		AudioServer.set_bus_mute(bus, not on)


func _exit_tree() -> void:
	# 对局中途退出时把 BGM 总线还原，避免下一局音乐一直是压低的。
	if bgm_bus != -1:
		AudioServer.set_bus_volume_db(bgm_bus, 0.0)


func _weapon_strike(u) -> void:
	# 每次攻击只触发一次，纯表现；不消耗逻辑随机数。
	_queue_atk(u)
	var rp: Vector2 = sim.render_pos(u)
	var at := Vector3(rp.x, 0.0, rp.y)
	match u.hero_id:
		"tiger":
			_spawn_swing_arc(at, u.face_dir, Color("ffffff"))
			_spawn_tip_spark(at, u.face_dir, Color("e8f2ff"))
		"wolf":
			_spawn_swing_arc(at, u.face_dir, Color("f4f8ff"))
			_spawn_tip_spark(at, u.face_dir, Color("e8f2ff"))
		"hedgehog":
			_spawn_swing_arc(at, u.face_dir, Color("ffffff"))
			_spawn_tip_spark(at, u.face_dir, Color("f4f8ff"))
		"bear":
			_spawn_swing_arc(at, u.face_dir, Color("d8c09a"), 54.0)
			_spawn_ring(at, Color("8a6a4a"), 62.0, 0.50)
			_spawn_ring(at, Color("d8c09a"), 44.0, 0.40)
			_spawn_debris(at + Vector3(0, 6, 0), Color("8a6a4a"), 6)
			_spawn_tip_spark(at, u.face_dir, Color("ffe0b0"))
		"turtle":
			_spawn_swing_arc(at, u.face_dir, Color("e8c8a8"), 52.0)
			_spawn_ring(at, Color("e0604f"), 54.0, 0.42)
			_spawn_debris(at + Vector3(0, 4, 0), Color("b28c5c"), 4)
		"panda":
			_spawn_swing_arc(at, u.face_dir, Color("9bd968"), 50.0)
			_spawn_style("leaf", at, Color("9bd968"), 60.0)
		"redpanda":
			_spawn_swing_arc(at, u.face_dir, Color("ff9a4a"), 52.0)
			_spawn_tip_spark(at, u.face_dir, Color("ffd08a"))
		"cat", "deer":
			var line_c := Color("f5eedc") if u.hero_id == "cat" else Color("e8f6c8")
			_spawn_arrow_line(at, u.face_dir, line_c)
			_spawn_burst(at + Vector3(0, 30, 0), line_c, 0.10)
		"fox":
			_spawn_tip_spark(at, u.face_dir, Color("ffe08a"))
			_spawn_burst(at + Vector3(0, 48, 0), Color("c9a6ff"), 0.12)
		"owl":
			_spawn_tip_spark(at, u.face_dir, Color("ffe08a"))
			_spawn_burst(at + Vector3(0, 48, 0), Color("d9c2ff"), 0.12)
		"rabbit":
			_spawn_tip_spark(at, u.face_dir, Color("ffe7a8"))
			_spawn_burst(at + Vector3(0, 44, 0), Color("ffe7a8"), 0.12)
		"frog":
			_spawn_tip_spark(at, u.face_dir, Color("bfe9ff"))
			_spawn_burst(at + Vector3(0, 44, 0), Color("bfe9ff"), 0.14)
		"crane":
			_spawn_tip_spark(at, u.face_dir, Color("e8f8ff"))
			_spawn_burst(at + Vector3(0, 46, 0), Color("e8e4ff"), 0.12)
		"axolotl":
			_spawn_tip_spark(at, u.face_dir, Color("b8f0ff"))
			_spawn_ring(at, Color("8ff0e0"), 38.0, 0.30)
		"monkey":
			_spawn_swing_arc(at, u.face_dir, Color("f2c14e"), 54.0)
			_spawn_tip_spark(at, u.face_dir, Color("ffe08a"))
		"elephant":
			_spawn_swing_arc(at, u.face_dir, Color("a8b8c8"), 56.0)
			_spawn_ring(at, Color("8a9bb0"), 58.0, 0.45)
			_spawn_debris(at + Vector3(0, 4, 0), Color("8a9bb0"), 4)
		"penguin":
			_spawn_tip_spark(at, u.face_dir, Color("bfe9ff"))
			_spawn_burst(at + Vector3(0, 44, 0), Color("dff6ff"), 0.12)
		"sheep":
			_spawn_tip_spark(at, u.face_dir, Color("f6aebc"))
			_spawn_style("heart", at + Vector3(0, 10, 0), Color("f6aebc"), 60.0)
		"bat":
			_spawn_swing_arc(at, u.face_dir, Color("c0a0f0"), 52.0)
			_spawn_tip_spark(at, u.face_dir, Color("e0d0ff"))
		"croc":
			_spawn_swing_arc(at, u.face_dir, Color("3FA8A0"), 58.0)
			_spawn_debris(at + Vector3(0, 4, 0), Color("8a8f88"), 4)
		"giraffe":
			_spawn_tip_spark(at, u.face_dir, Color("c8e878"))
			_spawn_style("leaf", at + Vector3(0, 12, 0), Color("9bd968"), 60.0)
		"raccoon":
			_spawn_swing_arc(at, u.face_dir, Color("f2c14e"), 44.0)
			_spawn_tip_spark(at, u.face_dir, Color("ffe08a"))
		"koala":
			_spawn_tip_spark(at, u.face_dir, Color("a8d878"))
			_spawn_burst(at + Vector3(0, 44, 0), Color("8fc45c"), 0.12)
		"peacock":
			_spawn_style("feather", at + Vector3(0, 8, 0), Color("B08AE8"), 70.0)
			_spawn_tip_spark(at, u.face_dir, Color("F2E8A8"))


func _spawn_swing_arc(center: Vector3, dir: Vector2, c: Color, radius := 46.0) -> void:
	# 近战挥砍：朝向前方铺 3 段弧形亮痕，0.18 秒内放大淡出。
	if dir.length_squared() < 0.001:
		return
	var d := dir.normalized()
	var side := Vector2(-d.y, d.x)
	var mesh := _fx_mesh("fx_swing_arc", func():
		var bm := BoxMesh.new()
		bm.size = Vector3(40, 3, 6)
		return bm)
	var reach := radius * 0.72
	for i in range(3):
		var off := (float(i) - 1.0) * 15.0
		var at := center + Vector3(d.x, 0.0, d.y) * reach + Vector3(side.x, 0.0, side.y) * off
		at.y = 31.0 + float(i) * 5.0
		var yaw := atan2(-side.y, side.x) + 0.5 * (float(i) - 1.0)
		_add_fx_mesh(mesh, _fx_mat(c, 0.9), at, 0.16 + 0.02 * float(i), 0.8, 1.15,
			Vector3.ZERO, Vector3.ZERO, Vector3(0.10, yaw, 0.55))


func _spawn_spark(pos: Vector3, c: Color, size := 7.0) -> void:
	var mesh := _fx_mesh("fx_spark_%d" % int(size), func():
		var bm := BoxMesh.new()
		bm.size = Vector3(size, size, size)
		return bm)
	_add_fx_mesh(mesh, _fx_mat(c, 0.95), pos, 0.14, 0.6, 1.5)


func _spawn_tip_spark(at: Vector3, dir: Vector2, c: Color) -> void:
	var d := dir.normalized() if dir.length_squared() > 0.001 else Vector2(0, 1)
	_spawn_spark(at + Vector3(d.x * 40.0, 40.0, d.y * 40.0), c, 9.0)


func _spawn_idle_glint() -> void:
	# 待机微光：轮转一位存活英雄，在武器尖端闪一颗小星点。
	if hero_nodes.is_empty():
		return
	var keys := hero_nodes.keys()
	glint_idx = (glint_idx + 1) % keys.size()
	var item: Dictionary = hero_nodes[keys[glint_idx]]
	var root: Node3D = item.get("root")
	if root == null or not root.visible:
		return
	var yaw := float(item.get("yaw", 0.0))
	var tip := root.position + Vector3(sin(yaw), 0.0, cos(yaw)) * 30.0 + Vector3(0, 40.0, 0)
	_spawn_spark(tip, _glint_color(str(item.get("hero_id", "tiger"))), 6.0)


func _glint_color(id: String) -> Color:
	match id:
		"tiger", "wolf", "hedgehog":
			return Color("ffffff")
		"fox", "owl", "rabbit":
			return Color("ffe08a")
		"frog", "axolotl", "crane":
			return Color("b8f0ff")
		"bear", "turtle", "panda":
			return Color("ffd9a0")
		"cat", "deer":
			return Color("f5eedc")
		"redpanda":
			return Color("ffb066")
		"monkey":
			return Color("f2c14e")
		"elephant":
			return Color("b8c4d0")
		"penguin":
			return Color("b8f0ff")
		"sheep":
			return Color("f6aebc")
		"bat":
			return Color("b08ae8")
		"croc":
			return Color("7fc4b8")
		"giraffe", "koala":
			return Color("a8d878")
		"raccoon":
			return Color("ffd166")
		"peacock":
			return Color("d8b8ff")
	return Color("ffffff")


func _spawn_arrow_line(pos: Vector3, dir: Vector2, c: Color) -> void:
	# 弓弦箭线：沿朝向拉出一根细亮线，和真实弹道区分开。
	if dir.length_squared() < 0.001:
		return
	var d := dir.normalized()
	var mesh := _fx_mesh("fx_arrow_line", func():
		var bm := BoxMesh.new()
		bm.size = Vector3(46, 2.4, 2.4)
		return bm)
	var at := Vector3(pos.x, 30.0, pos.z) + Vector3(d.x, 0.0, d.y) * 34.0
	_add_fx_mesh(mesh, _fx_mat(c, 0.85), at, 0.16, 1.0, 1.0, Vector3.ZERO, Vector3.ZERO,
		Vector3(0.0, atan2(-d.y, d.x), 0.0))


func _entrance_fx(u) -> void:
	# 5v5 五位英雄的开场小特效。
	var rp: Vector2 = sim.render_pos(u)
	var at := Vector3(rp.x, 0.0, rp.y)
	match u.hero_id:
		"turtle":
			_spawn_ring(at, Color("e0604f"), 46.0, 0.40)
			_spawn_debris(at + Vector3(0, 4, 0), Color("b28c5c"), 3)
		"hedgehog":
			_spawn_ring(at, Color("e0604f"), 40.0, 0.35)
			_spawn_burst(at + Vector3(0, 30, 0), Color("f4f8ff"), 0.22)
		"redpanda":
			_spawn_ring(at, Color("f27a32"), 52.0, 0.45)
			_spawn_slashes(at + Vector3(0, 30, 0), Color("ffb066"), 3, 90.0)
		"wolf":
			_spawn_roar(at, Color("9aa8b8"), 110.0)
		"crane":
			_spawn_ring(at, Color("9fe8f0"), 60.0, 0.45)
			_spawn_feathers(at, Color("c8e8ff"), 100.0)
		"croc":
			_spawn_ring(at, Color("3FA8A0"), 56.0, 0.42)
			_spawn_debris(at + Vector3(0, 4, 0), Color("8a8f88"), 4)
		"giraffe":
			_spawn_ring(at, Color("c8e878"), 52.0, 0.40)
			_spawn_style("leaf", at + Vector3(0, 30, 0), Color("9bd968"), 80.0)
		"raccoon":
			_spawn_ring(at, Color("f2c14e"), 46.0, 0.35)
			_spawn_spark(at + Vector3(0, 40, 0), Color("ffe08a"), 8.0)
		"koala":
			_spawn_ring(at, Color("a8d878"), 56.0, 0.44)
			_spawn_burst(at + Vector3(0, 34, 0), Color("8fc45c"), 0.20)
		"peacock":
			_spawn_ring(at, Color("B08AE8"), 58.0, 0.46)
			_spawn_feathers(at, Color("B08AE8"), 90.0)


func _spawn_arrow_rain(pos: Vector3, color: Color, radius: float) -> void:
	# 林间箭雨：带尾羽和尖头的箭斜着从空中落下，落点有尘环和插地箭。
	var shaft := _fx_mesh("fx_arrow_shaft", func():
		var b := BoxMesh.new()
		b.size = Vector3(2.4, 32, 2.4)
		return b)
	var head := _fx_mesh("fx_arrow_head", func():
		var cone := CylinderMesh.new()
		cone.top_radius = 4.6
		cone.bottom_radius = 0.0
		cone.height = 9.0
		cone.radial_segments = 4
		return cone)
	var tail := _fx_mesh("fx_arrow_tail", func():
		var b := BoxMesh.new()
		b.size = Vector3(7.0, 3.0, 3.0)
		return b)
	var wood := _fx_mat(Color("8a5a3b"), 0.95)
	var tip := _fx_mat(Color("fff2c8"), 0.95)
	var fletch := _fx_mat(Color("e8f6c8"), 0.95)
	for i in range(18):
		var ang := randf() * TAU
		var dist := radius * sqrt(randf()) * 0.72
		var at := pos + Vector3(cos(ang) * dist, 0.0, sin(ang) * dist)
		var h0 := randf_range(50.0, 210.0)
		var yaw := randf_range(0.0, TAU)
		var tilt := Vector3(deg_to_rad(randf_range(-22.0, 22.0)), yaw,
			deg_to_rad(randf_range(-22.0, 22.0)))
		var vel := Vector3(randf_range(-30.0, 30.0), -430.0, randf_range(-30.0, 30.0))
		_add_fx_mesh(shaft, wood, Vector3(at.x, h0, at.z), 0.6, 0.9, 0.9, vel,
			Vector3.ZERO, tilt)
		_add_fx_mesh(head, tip, Vector3(at.x, h0 - 19.0, at.z), 0.6, 0.9, 0.9, vel,
			Vector3.ZERO, tilt)
		_add_fx_mesh(tail, fletch, Vector3(at.x, h0 + 16.0, at.z), 0.6, 0.9, 0.9, vel,
			Vector3.ZERO, tilt)
	for i in range(7):
		var ang := randf() * TAU
		var dist := radius * sqrt(randf()) * 0.70
		var at := pos + Vector3(cos(ang) * dist, 0.0, sin(ang) * dist)
		_spawn_ring(Vector3(at.x, 6.0, at.z), color, 18.0, 0.30)
		var lean := Vector3(deg_to_rad(randf_range(38.0, 58.0)), randf() * TAU,
			deg_to_rad(randf_range(-12.0, 12.0)))
		_add_fx_mesh(shaft, wood, Vector3(at.x, 8.0, at.z), 0.55, 0.8, 0.8,
			Vector3.ZERO, Vector3.ZERO, lean)
		_add_fx_mesh(head, tip, Vector3(at.x, 8.0, at.z), 0.55, 0.8, 0.8,
			Vector3.ZERO, Vector3.ZERO, lean)
	_spawn_ring(Vector3(pos.x, 6.0, pos.z), color, maxf(radius, 170.0), 0.65)


func _spawn_staff_ult(pos: Vector3, color: Color, radius: float) -> void:
	# 定海神针：长棍从空中砸下 + 双层冲击环 + 尘土。
	var staff := _fx_mesh("fx_staff_ult", func():
		var b := BoxMesh.new()
		b.size = Vector3(9, 170, 9)
		return b)
	_add_fx_mesh(staff, _fx_mat(Color("f2c14e"), 0.95),
		Vector3(pos.x + 24.0, 170.0, pos.z), 0.50, 0.7, 1.0,
		Vector3(0.0, -420.0, 0.0), Vector3.ZERO,
		Vector3(deg_to_rad(18.0), 0.0, deg_to_rad(-22.0)))
	_spawn_ring(Vector3(pos.x, 6.0, pos.z), color, maxf(radius, 180.0), 0.55)
	_spawn_ring(Vector3(pos.x, 6.0, pos.z), color.lightened(0.2), maxf(radius, 120.0), 0.40)
	_spawn_debris(Vector3(pos.x, 4.0, pos.z), Color("d8c09a"), 9)
	_spawn_burst(Vector3(pos.x + 24.0, 18.0, pos.z), Color("ffe8a8"), 0.28)
	_spawn_spark(Vector3(pos.x, 20.0, pos.z), Color("ffe8a8"), 12.0)


func _spawn_stomp_ult(pos: Vector3, color: Color, radius: float) -> void:
	# 大地践踏：大脚印 + 三枚脚趾 + 两层震波 + 碎石。
	var pad := _fx_mesh("fx_stomp_pad", func():
		var c := CylinderMesh.new()
		c.top_radius = 44.0
		c.bottom_radius = 44.0
		c.height = 4.0
		c.radial_segments = 18
		return c)
	var toe := _fx_mesh("fx_stomp_toe", func():
		var c := CylinderMesh.new()
		c.top_radius = 11.0
		c.bottom_radius = 11.0
		c.height = 4.0
		c.radial_segments = 10
		return c)
	_add_fx_mesh(pad, _fx_mat(color, 0.35), Vector3(pos.x, 4.0, pos.z), 0.55, 0.7, 1.1)
	for i in range(3):
		_add_fx_mesh(toe, _fx_mat(color, 0.35),
			Vector3(pos.x - 24.0 + 24.0 * float(i), 4.0, pos.z + 40.0), 0.55, 0.7, 1.0)
	_spawn_ring(Vector3(pos.x, 6.0, pos.z), color, maxf(radius, 190.0), 0.60)
	_spawn_ring(Vector3(pos.x, 6.0, pos.z), color.lightened(0.15), maxf(radius, 120.0), 0.45)
	_spawn_debris(Vector3(pos.x, 4.0, pos.z), Color("a8b8c8"), 12)


func _spawn_frost_ult(pos: Vector3, color: Color, radius: float) -> void:
	# 暴风雪：冰晶从空中旋转落下 + 地面雪花 + 双层冰环。
	var shard := _fx_mesh("fx_frost_shard", func():
		var b := BoxMesh.new()
		b.size = Vector3(5, 24, 5)
		return b)
	var ice := _fx_mat(Color("dff6ff"), 0.95)
	for i in range(16):
		var ang := randf() * TAU
		var dist := radius * sqrt(randf()) * 0.70
		var at := pos + Vector3(cos(ang) * dist, randf_range(50.0, 190.0), sin(ang) * dist)
		_add_fx_mesh(shard, ice, at, 0.65, 0.8, 0.8, Vector3(0.0, -380.0, 0.0),
			Vector3(randf_range(-6.0, 6.0), randf_range(-6.0, 6.0), randf_range(-6.0, 6.0)),
			Vector3(randf() * TAU, randf() * TAU, 0.0))
	var bar := _fx_mesh("fx_frost_bar", func():
		var b := BoxMesh.new()
		b.size = Vector3(90, 4, 4)
		return b)
	for k in range(3):
		_add_fx_mesh(bar, ice, pos + Vector3(0, 30, 0), 0.50, 0.6, 1.1,
			Vector3.ZERO, Vector3.ZERO, Vector3(0.0, PI * float(k) / 3.0, 0.0))
	_spawn_ring(Vector3(pos.x, 6.0, pos.z), color, maxf(radius, 190.0), 0.60)
	_spawn_ring(Vector3(pos.x, 6.0, pos.z), Color("eaffff"), maxf(radius, 120.0), 0.45)


func _spawn_pasture_ult(pos: Vector3, color: Color, radius: float) -> void:
	# 暖云牧场：云团升起 + 粉色心形 + 草绿治疗环。
	var puff := _fx_mesh("fx_cloud_puff", func():
		var s := SphereMesh.new()
		s.radius = 22.0
		s.height = 22.0
		s.radial_segments = 10
		s.rings = 6
		return s)
	var cloud := _fx_mat(Color("fff4dc"), 0.55)
	for i in range(6):
		var ang := TAU * float(i) / 6.0
		var at := pos + Vector3(cos(ang) * radius * 0.45, 26.0, sin(ang) * radius * 0.45)
		_add_fx_mesh(puff, cloud, at, 1.0, 0.6, 1.6, Vector3(0.0, 30.0, 0.0))
	_spawn_heart(pos + Vector3(0, 10, 0), color)
	_spawn_ring(Vector3(pos.x, 6.0, pos.z), color, maxf(radius, 180.0), 0.65)


func _spawn_staff_sweep(pos: Vector3, color: Color, radius: float) -> void:
	# 长棍横扫：四道金色棍影 + 一道横向亮痕。
	_spawn_slashes(pos, Color("f2c14e"), 4, maxf(radius, 120.0))
	var trail := _fx_mesh("fx_staff_trail", func():
		var b := BoxMesh.new()
		b.size = Vector3(maxf(radius * 1.1, 130.0), 7, 7)
		return b)
	_add_fx_mesh(trail, _fx_mat(Color("f2c14e"), 0.90), pos + Vector3(0, 38, 0), 0.50, 0.7, 1.15,
		Vector3.ZERO, Vector3(0.0, TAU * 2.0, 0.0), Vector3(0.0, 0.35, 0.0))
	_spawn_ring(Vector3(pos.x, 6.0, pos.z), Color("f2c14e"), maxf(radius, 110.0), 0.40)
	var bar := _fx_mesh("fx_staff_bar", func():
		var b := BoxMesh.new()
		b.size = Vector3(110, 6, 8)
		return b)
	_add_fx_mesh(bar, _fx_mat(Color("ffe08a"), 0.85), pos + Vector3(0, 36, 0), 0.25, 0.5, 1.3,
		Vector3.ZERO, Vector3.ZERO, Vector3(0.2, deg_to_rad(30.0), 0.6))
	_spawn_spark(pos + Vector3(0, 40, 0), color, 10.0)


func _spawn_frost_cast(pos: Vector3, color: Color, radius: float) -> void:
	# 冰锥/冰面起手：几枚冰晶向外散开 + 小冰环。
	var shard := _fx_mesh("fx_frost_shard", func():
		var b := BoxMesh.new()
		b.size = Vector3(5, 24, 5)
		return b)
	var ice := _fx_mat(Color("dff6ff"), 0.95)
	for i in range(6):
		var ang := TAU * float(i) / 6.0
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		_add_fx_mesh(shard, ice, pos + dir * 26.0 + Vector3(0, 34, 0), 0.40, 0.7, 0.9,
			dir * 120.0 + Vector3(0, 30, 0), Vector3.ZERO, Vector3(0.2, ang, 0.0))
	_spawn_ring(Vector3(pos.x, 6.0, pos.z), color, 42.0, 0.30)


func _spawn_arrow_cast(pos: Vector3, color: Color, radius: float) -> void:
	# 弓箭起手：几支箭向前扇形飞出 + 弓弦光。
	var shaft := _fx_mesh("fx_arrow_shaft", func():
		var b := BoxMesh.new()
		b.size = Vector3(2.6, 30, 2.6)
		return b)
	var wood := _fx_mat(Color("d8b878"), 0.95)
	for i in range(4):
		var ang := -0.45 + 0.30 * float(i)
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		var at := pos + dir * 28.0 + Vector3(0, 34, 0)
		_add_fx_mesh(shaft, wood, at, 0.32, 0.6, 1.0, dir * 260.0,
			Vector3.ZERO, Vector3(0.0, atan2(dir.x, dir.z), 0.0))
	_spawn_ring(Vector3(pos.x, 6.0, pos.z), color, maxf(60.0, radius * 0.4), 0.30)


func _spawn_fire_ult(pos: Vector3, color: Color, radius: float) -> void:
	# 烈焰冲锋：火球向外翻滚 + 火星上窜 + 地面火环。
	var flame := _fx_mesh("fx_fire_ball", func():
		var s := SphereMesh.new()
		s.radius = 20.0
		s.height = 36.0
		s.radial_segments = 10
		s.rings = 5
		return s)
	var ember := _fx_mesh("fx_ember", func():
		var b := BoxMesh.new()
		b.size = Vector3(5, 5, 5)
		return b)
	var fire := _fx_mat(Color("ff8a3c"), 0.80)
	var hot := _fx_mat(Color("ffd08a"), 0.95)
	for i in range(10):
		var ang := TAU * float(i) / 10.0
		var at := pos + Vector3(cos(ang) * radius * 0.35, 18.0 + float(i % 3) * 22.0,
			sin(ang) * radius * 0.35)
		_add_fx_mesh(flame, fire, at, 0.60, 0.6 + 0.1 * float(i % 3), 1.4, Vector3(0.0, 40.0, 0.0))
	for i in range(12):
		var ang := randf() * TAU
		var at := pos + Vector3(cos(ang) * radius * 0.5, 20.0 + randf() * 50.0,
			sin(ang) * radius * 0.5)
		_add_fx_mesh(ember, hot, at, 0.55, 0.6, 1.2,
			Vector3(cos(ang) * 40.0, 140.0, sin(ang) * 40.0))
	_spawn_ring(Vector3(pos.x, 6.0, pos.z), Color("ffb36b"), maxf(radius, 160.0), 0.55)


func _fx_glow(c: Color, a := 0.9) -> StandardMaterial3D:
	# 发光叠加材质：火花/拖尾/残影用，让画面更「亮」。
	var key := "glow_" + c.to_html() + "_" + str(a)
	if alpha_mats.has(key):
		return alpha_mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(c.r, c.g, c.b, a)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	alpha_mats[key] = m
	return m


func _fx_tint_solid(c: Color, a := 0.8) -> StandardMaterial3D:
	# 单面剔除的纯色透明材质：用于随身增益的水环/火舌，减少背面填充开销。
	var key := "tintb_" + c.to_html() + "_" + str(a)
	if alpha_mats.has(key):
		return alpha_mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(c.r, c.g, c.b, a)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	alpha_mats[key] = m
	return m


func _hero_fx_mesh(key: String, maker: Callable) -> Mesh:
	if not hero_fx_meshes.has(key):
		hero_fx_meshes[key] = maker.call()
	return hero_fx_meshes[key]


func _create_buff_fx(item: Dictionary, root: Node3D) -> void:
	# 4.43：河道增益随身特效改为懒创建 + 共享网格 + 单面材质。
	# 沧海守护 = 青碧双水环 + 4 颗上升气泡；炎龙之力 = 橙红火环 + 3 道火舌。
	# 与巨兽金环（金环 + 光柱 + 环绕金点）在颜色 / 形状 / 运动上区分。
	var ring_mesh: Mesh = _hero_fx_mesh("tide_ring", func():
		var t := TorusMesh.new()
		t.inner_radius = 24.0
		t.outer_radius = 35.0
		t.rings = 20
		t.ring_segments = 4
		return t)
	var bubble_mesh: Mesh = _hero_fx_mesh("tide_bubble", func():
		var b := SphereMesh.new()
		b.radius = 6.5
		b.height = 13.0
		b.radial_segments = 6
		b.rings = 3
		return b)
	var tide_fx := Node3D.new()
	tide_fx.visible = false
	var tide_rings: Array = []
	for k in range(2):
		var tr := MeshInstance3D.new()
		tr.mesh = ring_mesh
		if k == 0:
			tr.material_override = _fx_tint_solid(Color("19c8b4"), 0.95)
			tr.position.y = 3.0
		else:
			tr.material_override = _fx_tint_solid(Color("5fe8d8"), 0.6)
			tr.position.y = 40.0
			tr.scale = Vector3.ONE * 0.8
		tr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		tide_fx.add_child(tr)
		tide_rings.append(tr)
	var tide_bubbles: Array = []
	for k in range(4):
		var bb := MeshInstance3D.new()
		bb.mesh = bubble_mesh
		bb.material_override = _fx_tint_solid(Color("d8fff6"), 1.0)
		bb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		tide_fx.add_child(bb)
		tide_bubbles.append(bb)
	root.add_child(tide_fx)
	var flame_ring_mesh: Mesh = _hero_fx_mesh("flame_ring", func():
		var t := TorusMesh.new()
		t.inner_radius = 24.0
		t.outer_radius = 36.0
		t.rings = 22
		t.ring_segments = 4
		return t)
	var tongue_mesh: Mesh = _hero_fx_mesh("flame_tongue", func():
		var b := BoxMesh.new()
		b.size = Vector3(11, 38, 11)
		return b)
	var flame_fx := Node3D.new()
	flame_fx.visible = false
	var flame_ring := MeshInstance3D.new()
	flame_ring.mesh = flame_ring_mesh
	flame_ring.material_override = _fx_tint_solid(Color("ff5a1f"), 0.95)
	flame_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flame_ring.position.y = 3.0
	flame_fx.add_child(flame_ring)
	var flame_tongues: Array = []
	var tongue_cols: Array = [Color("ff7a2e"), Color("ffb040"), Color("ff3d1f")]
	for k in range(3):
		var ft := MeshInstance3D.new()
		ft.mesh = tongue_mesh
		ft.material_override = _fx_tint_solid(tongue_cols[k], 0.95)
		ft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flame_fx.add_child(ft)
		flame_tongues.append(ft)
	root.add_child(flame_fx)
	item["buff_fx_ready"] = true
	item["tide_fx"] = tide_fx
	item["tide_rings"] = tide_rings
	item["tide_bubbles"] = tide_bubbles
	item["flame_fx"] = flame_fx
	item["flame_ring"] = flame_ring
	item["flame_tongues"] = flame_tongues


func _spawn_cast_flare(pos: Vector3, color: Color, radius: float) -> void:
	# 所有技能共用的起手光：地面环 + 中心白闪 + 上窜火花；大招再加一圈。
	var bright := color.lightened(0.15)
	var big := radius >= 160.0
	_spawn_ring(Vector3(pos.x, 6.0, pos.z), bright, maxf(radius * 0.9, 80.0),
		0.50 if big else 0.35)
	_spawn_burst(Vector3(pos.x, 28.0, pos.z), Color.WHITE, 0.18)
	var spark := _fx_mesh("fx_cast_spark", func():
		var b := BoxMesh.new()
		b.size = Vector3(6, 6, 6)
		return b)
	var mat := _fx_glow(bright, 0.9)
	var n := 12 if big else 7
	for i in range(n):
		var ang := TAU * float(i) / float(n)
		var at := pos + Vector3(cos(ang) * radius * 0.32, 26.0, sin(ang) * radius * 0.32)
		_add_fx_mesh(spark, mat, at, 0.45, 0.8, 1.4,
			Vector3(cos(ang) * 40.0, 150.0, sin(ang) * 40.0))
	if big:
		_spawn_ring(Vector3(pos.x, 34.0, pos.z), bright, maxf(radius * 0.55, 80.0), 0.40)
		for i in range(8):
			var ang := TAU * float(i) / 8.0
			_add_fx_mesh(spark, _fx_glow(Color.WHITE, 0.85),
				pos + Vector3(cos(ang) * radius * 0.18, 42.0, sin(ang) * radius * 0.18),
				0.35, 0.6, 1.2, Vector3(0.0, 110.0, 0.0))


func _spawn_ghost(pos: Vector3, color: Color) -> void:
	# 位移残影：半透明圆柱，快速淡出。
	var ghost := _fx_mesh("fx_ghost", func():
		var c := CylinderMesh.new()
		c.top_radius = 18.0
		c.bottom_radius = 18.0
		c.height = 62.0
		c.radial_segments = 10
		return c)
	_add_fx_mesh(ghost, _fx_mat(color, 0.22), pos + Vector3(0, 30, 0), 0.20, 0.9, 1.05)


func _build_flash_layer() -> void:
	# 玩家大招的整屏轻闪；画布层在 HUD 之下/之上都只持续 0.3 秒。
	var layer := CanvasLayer.new()
	layer.layer = 1
	add_child(layer)
	flash_rect = ColorRect.new()
	flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash_rect.color = Color(1, 1, 1, 0)
	flash_rect.size = get_viewport().get_visible_rect().size
	layer.add_child(flash_rect)


func _flash_screen(color: Color) -> void:
	if flash_rect == null:
		return
	flash_rect.size = get_viewport().get_visible_rect().size
	flash_rect.color = Color(color.r, color.g, color.b, 0.22)
	flash_rect.modulate = Color(1, 1, 1, 1)
	if flash_tween != null and flash_tween.is_valid():
		flash_tween.kill()
	flash_tween = create_tween()
	flash_tween.tween_property(flash_rect, "modulate:a", 0.0, 0.34).set_ease(Tween.EASE_OUT)


func _box_mesh(key: String, w: float, h: float, d: float) -> Mesh:
	return _fx_mesh(key, func():
		var bm := BoxMesh.new()
		bm.size = Vector3(w, h, d)
		return bm)


func _spawn_signature(style: String, pos: Vector3, color: Color, radius: float) -> bool:
	# 4.50 技能视觉签名：形状 x 运动的专属变体，让同组技能一眼可分。
	var c := Vector3(pos.x, 28.0, pos.z)
	var mat := _fx_mat(color, 0.92)
	match style:
		# ---------- 爪系 8 形 ----------
		"claw_line":
			var m1 := _box_mesh("sig_claw_line", 92, 5, 8)
			for i in range(3):
				_add_fx_mesh(m1, mat, c + Vector3(0, (float(i) - 1.0) * 13.0, 0),
					0.30, 0.55, 1.35, Vector3(0, 10, 30), Vector3.ZERO, Vector3(0, 0, 0.1))
		"claw_fan":
			var m2 := _box_mesh("sig_claw_fan", 54, 5, 9)
			for i in range(3):
				var ang := -0.9 + 0.9 * float(i)
				_add_fx_mesh(m2, mat, c, 0.34, 0.55, 1.35, Vector3.ZERO, Vector3.ZERO,
					Vector3(0, ang, 0.5))
		"claw_bite":
			var m3 := _box_mesh("sig_claw_bite", 16, 4, 7)
			for i in range(4):
				var x := -18.0 + 12.0 * float(i)
				_add_fx_mesh(m3, mat, c + Vector3(x, 9, 0), 0.26, 0.5, 1.1,
					Vector3(0, -10, 0), Vector3.ZERO, Vector3(0, 0, 0.6))
				_add_fx_mesh(m3, mat, c + Vector3(x + 6.0, -9, 0), 0.26, 0.5, 1.1,
					Vector3(0, 10, 0), Vector3.ZERO, Vector3(0, 0, -0.6))
		"claw_ring":
			var m4 := _box_mesh("sig_claw_ring", 36, 5, 8)
			for i in range(8):
				var ang := TAU * float(i) / 8.0
				_add_fx_mesh(m4, mat, c + Vector3(cos(ang), 0, sin(ang)) * 26.0,
					0.34, 0.5, 1.3, Vector3(cos(ang), 0, sin(ang)) * 42.0, Vector3.ZERO,
					Vector3(0, -ang, 0.55))
		"claw_maw":
			var m5 := _box_mesh("sig_claw_maw", 82, 7, 11)
			_add_fx_mesh(m5, mat, c, 0.40, 0.5, 1.4, Vector3.ZERO, Vector3.ZERO, Vector3(0, 0, 0.62))
			_add_fx_mesh(m5, mat, c, 0.40, 0.5, 1.4, Vector3.ZERO, Vector3.ZERO, Vector3(0, 0, -0.62))
		"claw_flick":
			var m6 := _box_mesh("sig_claw_flick", 12, 4, 7)
			for i in range(6):
				var ang := TAU * float(i) / 6.0 + 0.4
				_add_fx_mesh(m6, mat, c + Vector3(cos(ang), 0, sin(ang)) * 16.0,
					0.30, 0.6, 0.9, Vector3(cos(ang) * 34.0, 30.0, sin(ang) * 34.0),
					Vector3(4, 6, 4), Vector3(0, ang, 0.4))
		"claw_dragon":
			var m7 := _box_mesh("sig_claw_dragon", 96, 4, 6)
			var mat_gold := _fx_mat(Color(1.0, 0.95, 0.75), 0.9)
			for i in range(5):
				var off := (float(i) - 2.0) * 9.0
				_add_fx_mesh(m7, mat_gold, c + Vector3(off * 0.4, off, 0), 0.36, 0.55, 1.4,
					Vector3(0, 10, 20), Vector3.ZERO, Vector3(0, 0.03 * float(i), 0.42))
		"claw_x":
			var m8 := _box_mesh("sig_claw_x", 78, 6, 9)
			_add_fx_mesh(m8, mat, c, 0.34, 0.55, 1.35, Vector3.ZERO, Vector3.ZERO, Vector3(0, 0, 0.7))
			_add_fx_mesh(m8, mat, c, 0.34, 0.55, 1.35, Vector3.ZERO, Vector3.ZERO, Vector3(0, 0, -0.7))
		# ---------- 叶疗 / 云 10 形 ----------
		"leaf_spiral":
			var l1 := _box_mesh("sig_leaf_spiral", 11, 3, 19)
			for i in range(7):
				var ang := TAU * float(i) / 7.0
				_add_fx_mesh(l1, mat, Vector3(pos.x + cos(ang) * 16.0, 8.0, pos.z + sin(ang) * 16.0),
					0.8, 0.4, 1.15, Vector3(cos(ang) * 18.0, 62.0, sin(ang) * 18.0),
					Vector3(0, 5, 0), Vector3(0.2, ang, 0.55))
		"leaf_feathers":
			var l2 := _box_mesh("sig_leaf_feath", 10, 3, 22)
			for i in range(7):
				var ang := TAU * float(i) / 7.0
				_add_fx_mesh(l2, mat, pos + Vector3(cos(ang) * 24.0, 10.0, sin(ang) * 24.0),
					0.75, 0.45, 1.1, Vector3(-sin(ang) * 26.0, 48.0, cos(ang) * 26.0),
					Vector3(2, 4, 2), Vector3(0, ang, 0.3))
		"leaf_clouds":
			var l3 := _fx_mesh("sig_leaf_cloud", func():
				var sm := SphereMesh.new()
				sm.radius = 11.0
				sm.height = 20.0
				sm.radial_segments = 10
				sm.rings = 5
				return sm)
			for i in range(4):
				_add_fx_mesh(l3, mat, pos + Vector3(rng.randf_range(-16, 16), 10.0 + float(i) * 6.0,
					rng.randf_range(-16, 16)), 0.8, 0.5, 1.3, Vector3(0, 40, 0), Vector3.ZERO)
		"leaf_canopy":
			var l4 := _box_mesh("sig_leaf_canopy", 24, 3, 32)
			for i in range(3):
				var ang := TAU * float(i) / 3.0
				_add_fx_mesh(l4, mat, Vector3(pos.x + cos(ang) * 14.0, 78.0, pos.z + sin(ang) * 14.0),
					0.55, 0.5, 1.2, Vector3(0, -52, 0), Vector3(1, 3, 1), Vector3(0.4, ang, 0.5))
		"leaf_ring":
			var l5 := _box_mesh("sig_leaf_ring", 10, 3, 16)
			for i in range(6):
				var ang := TAU * float(i) / 6.0
				_add_fx_mesh(l5, mat, pos + Vector3(cos(ang) * 26.0, 16.0, sin(ang) * 26.0),
					0.6, 0.5, 1.1, Vector3(-sin(ang) * 55.0, 16.0, cos(ang) * 55.0),
					Vector3(3, 3, 3), Vector3(0, ang, 0.2))
		"cloud_trail":
			var l6 := _fx_mesh("sig_cloud_trail", func():
				var sm := SphereMesh.new()
				sm.radius = 8.0
				sm.height = 14.0
				sm.radial_segments = 8
				sm.rings = 4
				return sm)
			for i in range(3):
				_add_fx_mesh(l6, mat, pos + Vector3(-8.0 * float(i), 14.0 + float(i) * 4.0, 0),
					0.5, 0.5, 1.2, Vector3(-40, 6, 0), Vector3.ZERO)
		"jade_horn":
			# 玉角挑云（4.57）：三道金色角弧向前扇开 + 玉光点，战士麒麟的挑击。
			var j1 := _box_mesh("sig_jade_horn", 52, 5, 9)
			for i in range(3):
				var ang := -0.55 + 0.55 * float(i)
				_add_fx_mesh(j1, _fx_mat(Color(0.98, 0.84, 0.45), 0.92),
					c + Vector3(0, -4.0 + float(i) * 6.0, -6.0), 0.28, 0.5, 1.3,
					Vector3(0, 10, 110), Vector3.ZERO, Vector3(0.5, ang, 0))
			var j2 := _box_mesh("sig_jade_dot", 4, 4, 4)
			for i in range(4):
				var ang2 := TAU * float(i) / 4.0
				_add_fx_mesh(j2, _fx_mat(Color(0.55, 0.95, 0.72), 0.9),
					c + Vector3(cos(ang2) * 16.0, 0, sin(ang2) * 16.0 - 6.0), 0.3, 0.45, 0.9,
					Vector3(0, 30, 70), Vector3.ZERO)
		"cloud_quake":
			# 瑞兽踏云（4.57）：双层祥云环 + 四团上升云，麒麟落地震地的专属形状。
			_spawn_ring(Vector3(pos.x, 6.0, pos.z), color, maxf(radius, 190.0), 0.6)
			_spawn_ring(Vector3(pos.x, 10.0, pos.z), Color(1.0, 0.94, 0.7), maxf(radius * 0.62, 110.0), 0.5)
			var cq := _fx_mesh("sig_cloud_quake", func():
				var sm := SphereMesh.new()
				sm.radius = 9.0
				sm.height = 16.0
				sm.radial_segments = 8
				sm.rings = 4
				return sm)
			for i in range(4):
				var ang3 := TAU * float(i) / 4.0 + 0.4
				_add_fx_mesh(cq, _fx_mat(Color(1.0, 0.95, 0.75), 0.85),
					pos + Vector3(cos(ang3) * 22.0, 10.0, sin(ang3) * 22.0), 0.55, 0.5, 1.3,
					Vector3(cos(ang3) * 16.0, 52.0, sin(ang3) * 16.0), Vector3.ZERO)
		"cloud_gold":
			_spawn_ring(Vector3(pos.x, 8.0, pos.z), color, maxf(radius, 150.0), 0.6)
			_spawn_ring(Vector3(pos.x, 10.0, pos.z), Color(1.0, 0.92, 0.6), maxf(radius * 0.6, 90.0), 0.5)
			var l7 := _fx_mesh("sig_cloud_gold", func():
				var sm := SphereMesh.new()
				sm.radius = 9.0
				sm.height = 16.0
				sm.radial_segments = 8
				sm.rings = 4
				return sm)
			for i in range(4):
				var ang := TAU * float(i) / 4.0
				_add_fx_mesh(l7, _fx_mat(Color(1.0, 0.94, 0.7), 0.85),
					pos + Vector3(cos(ang) * 20.0, 8.0, sin(ang) * 20.0), 0.8, 0.5, 1.25,
					Vector3(0, 44, 0), Vector3.ZERO)
		"carrot_star":
			var l8 := _box_mesh("sig_carrot", 12, 6, 12)
			for i in range(8):
				var ang := TAU * float(i) / 8.0
				_add_fx_mesh(l8, mat, c, 0.5, 0.5, 1.1, Vector3(cos(ang) * 70.0, 10.0, sin(ang) * 70.0),
					Vector3(5, 7, 5), Vector3(0, ang, 0.5))
		"vine_pillar":
			var l9 := _fx_mesh("sig_vine", func():
				var cm := CylinderMesh.new()
				cm.top_radius = 26.0
				cm.bottom_radius = 34.0
				cm.height = 90.0
				cm.radial_segments = 10
				cm.rings = 1
				return cm)
			_add_fx_mesh(l9, _fx_mat(color, 0.4), Vector3(pos.x, 8.0, pos.z), 0.9, 0.4, 1.05,
				Vector3(0, 10, 0), Vector3.ZERO)
			var vl := _box_mesh("sig_vine_leaf", 9, 3, 14)
			for i in range(5):
				var ang := TAU * float(i) / 5.0
				_add_fx_mesh(vl, mat, Vector3(pos.x + cos(ang) * 26.0, 12.0, pos.z + sin(ang) * 26.0),
					0.8, 0.4, 1.1, Vector3(0, 56, 0), Vector3(1, 4, 1), Vector3(0.3, ang, 0.4))
		"sleep_bubbles":
			var l10 := _fx_mesh("sig_sleep_bub", func():
				var sm := SphereMesh.new()
				sm.radius = 8.0
				sm.height = 15.0
				sm.radial_segments = 8
				sm.rings = 4
				return sm)
			for i in range(5):
				var ang := TAU * float(i) / 5.0
				_add_fx_mesh(l10, _fx_mat(Color(0.72, 0.88, 1.0), 0.55),
					Vector3(pos.x + cos(ang) * 22.0, 62.0, pos.z + sin(ang) * 22.0), 0.9, 0.5, 1.15,
					Vector3(0, -30, 0), Vector3.ZERO)
		# ---------- 震地 5 形 ----------
		"quake_lotus":
			_spawn_ring(Vector3(pos.x, 6.0, pos.z), color, maxf(radius, 150.0), 0.6)
			var q1 := _box_mesh("sig_lotus", 34, 3, 40)
			for i in range(3):
				var ang := -0.7 + 0.7 * float(i)
				_add_fx_mesh(q1, mat, Vector3(pos.x, 10.0, pos.z), 0.55, 0.5, 1.2,
					Vector3(sin(ang) * 60.0, 6.0, cos(ang) * 60.0), Vector3.ZERO, Vector3(0.5, ang, 0))
		"quake_palm":
			var q2 := _box_mesh("sig_palm", 12, 4, 26)
			for i in range(5):
				var ang := -0.6 + 0.3 * float(i)
				_add_fx_mesh(q2, mat, Vector3(pos.x + sin(ang) * 46.0, 8.0, pos.z + cos(ang) * 46.0),
					0.5, 0.6, 0.8, Vector3(-sin(ang) * 80.0, 0, -cos(ang) * 80.0),
					Vector3.ZERO, Vector3(0, ang, 0))
		"quake_shell":
			var q3 := _box_mesh("sig_shell", 30, 4, 8)
			for layer in range(2):
				for i in range(6):
					var ang := TAU * float(i) / 6.0
					_add_fx_mesh(q3, mat, Vector3(pos.x + cos(ang) * (26.0 + 18.0 * float(layer)), 8.0,
						pos.z + sin(ang) * (26.0 + 18.0 * float(layer))), 0.55, 0.5, 1.15,
						Vector3(cos(ang) * 30.0, 0, sin(ang) * 30.0), Vector3.ZERO, Vector3(0, -ang, 0))
		"quake_dust":
			var q4 := _box_mesh("sig_dust", 16, 6, 70)
			for i in range(3):
				_add_fx_mesh(q4, mat, Vector3(pos.x + (float(i) - 1.0) * 18.0, 10.0, pos.z),
					0.5, 0.6, 1.1, Vector3(0, 6, 110), Vector3.ZERO, Vector3(0, 0.25 * float(i) - 0.25, 0))
		"quake_swirl":
			var q5 := _box_mesh("sig_swirl", 8, 4, 34)
			for i in range(8):
				var ang := TAU * float(i) / 8.0
				_add_fx_mesh(q5, mat, Vector3(pos.x + cos(ang) * 20.0, 8.0, pos.z + sin(ang) * 20.0),
					0.55, 0.5, 1.1, Vector3(-sin(ang) * 90.0, 0, cos(ang) * 90.0),
					Vector3(0, 5, 0), Vector3(0, ang, 0))
		# ---------- 尖刺 / 盾 5 形 ----------
		"spike_burst":
			var s1 := _box_mesh("sig_spike", 8, 34, 8)
			for i in range(10):
				var ang := TAU * float(i) / 10.0
				var tilt := 0.6 + 0.3 * float(i % 3)
				_add_fx_mesh(s1, mat, c, 0.4, 0.5, 1.2,
					Vector3(cos(ang) * 50.0, 26.0, sin(ang) * 50.0), Vector3(3, 4, 3),
					Vector3(tilt, -ang, 0))
		"spike_ring":
			var s2 := _box_mesh("sig_spike_ring", 8, 26, 8)
			for i in range(10):
				var ang := TAU * float(i) / 10.0
				_add_fx_mesh(s2, mat, Vector3(pos.x + cos(ang) * 34.0, 12.0, pos.z + sin(ang) * 34.0),
					0.5, 0.5, 1.1, Vector3(-sin(ang) * 80.0, 0, cos(ang) * 80.0),
					Vector3(0, 6, 0), Vector3(0.15, -ang, 0))
		"spike_thrust":
			var s3 := _box_mesh("sig_spike_big", 14, 56, 14)
			_add_fx_mesh(s3, mat, Vector3(pos.x, 6.0, pos.z), 0.35, 0.5, 1.3,
				Vector3(0, 90, 0), Vector3(4, 0, 4))
			_spawn_ring(Vector3(pos.x, 6.0, pos.z), color, 70.0, 0.4)
		"trap_bamboo":
			var s4 := _box_mesh("sig_bamboo", 9, 48, 9)
			for i in range(4):
				var ang := TAU * float(i) / 4.0 + 0.3
				_add_fx_mesh(s4, _fx_mat(Color(0.52, 0.82, 0.42), 0.9),
					Vector3(pos.x + cos(ang) * 18.0, 6.0, pos.z + sin(ang) * 18.0),
					0.45, 0.4, 1.2, Vector3(0, 60, 0), Vector3.ZERO, Vector3(0.1, ang, 0))
		"shell_shield":
			_spawn_ring(Vector3(pos.x, 8.0, pos.z), Color(1.0, 0.9, 0.55), 60.0, 0.5)
			var s5 := _box_mesh("sig_shield_hex", 22, 5, 7)
			for i in range(6):
				var ang := TAU * float(i) / 6.0 + PI / 6.0
				_add_fx_mesh(s5, mat, Vector3(pos.x + cos(ang) * 34.0, 22.0, pos.z + sin(ang) * 34.0),
					0.6, 0.5, 1.05, Vector3(0, 18, 0), Vector3.ZERO, Vector3(0, -ang, 0))
		# ---------- 羽刃 5 形 ----------
		"feather_line":
			var f1 := _box_mesh("sig_feather_line", 8, 3, 26)
			for i in range(5):
				_add_fx_mesh(f1, mat, Vector3(pos.x, 24.0 + float(i) * 4.0, pos.z),
					0.35, 0.5, 1.2, Vector3(0, 4, 150), Vector3.ZERO, Vector3(0.2, 0, 0))
		"feather_spiral":
			var f2 := _box_mesh("sig_feather_spiral", 9, 3, 22)
			for i in range(8):
				var ang := TAU * float(i) / 8.0
				_add_fx_mesh(f2, mat, Vector3(pos.x + cos(ang) * 20.0, 10.0, pos.z + sin(ang) * 20.0),
					0.7, 0.45, 1.1, Vector3(-sin(ang) * 40.0, 52.0, cos(ang) * 40.0),
					Vector3(2, 4, 2), Vector3(0.3, ang, 0.2))
		"feather_fan":
			var f3 := _box_mesh("sig_feather_fan", 9, 3, 24)
			for i in range(7):
				var ang := -0.75 + 0.25 * float(i)
				_add_fx_mesh(f3, mat, Vector3(pos.x, 22.0, pos.z), 0.4, 0.5, 1.2,
					Vector3(sin(ang) * 90.0, 6, cos(ang) * 90.0), Vector3.ZERO, Vector3(0.4, ang, 0))
		"peacock_fan":
			var f4 := _box_mesh("sig_peacock", 11, 3, 26)
			var mat2 := _fx_mat(Color(0.55, 0.9, 0.85), 0.9)
			for i in range(11):
				var ang := -0.9 + 0.18 * float(i)
				_add_fx_mesh(f4, mat if i % 2 == 0 else mat2, Vector3(pos.x, 20.0, pos.z),
					0.5, 0.45, 1.15, Vector3(sin(ang) * 100.0, 10, cos(ang) * 100.0),
					Vector3.ZERO, Vector3(0.5, ang, 0))
		"feather_flame":
			var f5 := _box_mesh("sig_feather_flame", 10, 4, 24)
			var mat_fl := _fx_mat(Color(1.0, 0.55, 0.25), 0.95)
			for i in range(6):
				var ang := -0.5 + 0.2 * float(i)
				_add_fx_mesh(f5, mat_fl, Vector3(pos.x, 24.0, pos.z), 0.4, 0.5, 1.25,
					Vector3(sin(ang) * 100.0, 8, cos(ang) * 100.0), Vector3(2, 3, 2), Vector3(0.45, ang, 0))
		# ---------- 冲天震 4 形 ----------
		"ult_debris":
			_spawn_ring(Vector3(pos.x, 6.0, pos.z), color, maxf(radius, 180.0), 0.7)
			_spawn_debris(Vector3(pos.x, 30.0, pos.z), color, 14)
		"ult_shell":
			var u1 := _box_mesh("sig_ult_shell", 34, 5, 9)
			for layer in range(3):
				var ang0 := PI / 6.0 * float(layer)
				for i in range(6):
					var ang := TAU * float(i) / 6.0 + ang0
					_add_fx_mesh(u1, mat, Vector3(pos.x + cos(ang) * (40.0 + 26.0 * float(layer)), 8.0,
						pos.z + sin(ang) * (40.0 + 26.0 * float(layer))), 0.6, 0.5, 1.2,
						Vector3(cos(ang) * 60.0, 0, sin(ang) * 60.0), Vector3.ZERO, Vector3(0, -ang, 0))
		"ult_geyser":
			var u2 := _fx_mesh("sig_geyser", func():
				var cm := CylinderMesh.new()
				cm.top_radius = 34.0
				cm.bottom_radius = 46.0
				cm.height = 130.0
				cm.radial_segments = 12
				cm.rings = 1
				return cm)
			_add_fx_mesh(u2, _fx_mat(color, 0.5), Vector3(pos.x, 10.0, pos.z), 0.8, 0.4, 1.1)
			_spawn_ring(Vector3(pos.x, 6.0, pos.z), color, maxf(radius, 170.0), 0.6)
		"ult_mountain":
			var u3 := _box_mesh("sig_ult_mtn", 56, 40, 20)
			var mat_gd := _fx_mat(Color(1.0, 0.9, 0.5), 0.95)
			for i in range(3):
				var ang := TAU * float(i) / 3.0
				_add_fx_mesh(u3, mat_gd, Vector3(pos.x + cos(ang) * 26.0, 120.0,
					pos.z + sin(ang) * 26.0), 0.55, 0.5, 1.1, Vector3(0, -160, 0),
					Vector3.ZERO, Vector3(0.15, ang, 0))
			_spawn_ring(Vector3(pos.x, 6.0, pos.z), Color(1.0, 0.92, 0.6), maxf(radius, 180.0), 0.65)
		# ---------- 嘲讽 4 形（之前完全相同，彻底拆分） ----------
		"taunt_tide":
			_spawn_ring(Vector3(pos.x, 6.0, pos.z), color, maxf(radius, 130.0), 0.5)
			var t1 := _fx_mesh("sig_taunt_bub", func():
				var sm := SphereMesh.new()
				sm.radius = 8.0
				sm.height = 15.0
				sm.radial_segments = 8
				sm.rings = 4
				return sm)
			for i in range(6):
				var ang := TAU * float(i) / 6.0
				_add_fx_mesh(t1, _fx_mat(Color(0.62, 0.95, 0.92), 0.6),
					Vector3(pos.x + cos(ang) * 34.0, 10.0, pos.z + sin(ang) * 34.0), 0.8, 0.5, 1.1,
					Vector3(0, 46, 0), Vector3.ZERO)
		"taunt_wave":
			for i in range(2):
				var torus := _fx_mesh("sig_taunt_wave_%d" % i, func():
					var t := TorusMesh.new()
					t.inner_radius = 60.0 + 34.0 * float(i)
					t.outer_radius = 68.0 + 34.0 * float(i)
					t.rings = 32
					t.ring_segments = 4
					return t)
				_add_fx_mesh(torus, _fx_mat(color, 0.5), Vector3(pos.x, 6.0, pos.z),
					0.8 + 0.3 * float(i), 0.6, 1.6)
		"feather_guard":
			# 开屏羽屏护体：九片彩羽绕身展开。4.53 由 taunt_fan 改名（阿翎二技能改为护盾）。
			var t2 := _box_mesh("sig_taunt_fan", 10, 3, 28)
			for i in range(9):
				var ang := -0.8 + 0.2 * float(i)
				_add_fx_mesh(t2, mat, Vector3(pos.x, 22.0, pos.z), 0.55, 0.45, 1.15,
					Vector3(sin(ang) * 70.0, 8, cos(ang) * 70.0), Vector3.ZERO, Vector3(0.5, ang, 0))
		"taunt_pillar":
			var t3 := _fx_mesh("sig_taunt_pillar", func():
				var cm := CylinderMesh.new()
				cm.top_radius = 30.0
				cm.bottom_radius = 38.0
				cm.height = 120.0
				cm.radial_segments = 12
				cm.rings = 1
				return cm)
			_add_fx_mesh(t3, _fx_mat(Color(1.0, 0.88, 0.5), 0.42), Vector3(pos.x, 10.0, pos.z), 0.9, 0.4, 1.05)
			_spawn_ring(Vector3(pos.x, 8.0, pos.z), Color(1.0, 0.9, 0.55), 90.0, 0.6)
		# ---------- 星 / 回旋 / 声波 / 水 细化 ----------
		"star_river":
			var r1 := _box_mesh("sig_star_river", 13, 13, 5)
			for i in range(9):
				_add_fx_mesh(r1, mat, Vector3(pos.x + rng.randf_range(-30, 30), 130.0 + float(i) * 12.0,
					pos.z + rng.randf_range(-30, 30)), 0.55, 0.5, 1.2,
					Vector3(0, -220, 0), Vector3(6, 8, 6), Vector3(0.4, float(i), 0.3))
		"boomerang_box":
			var r2 := _box_mesh("sig_boom_box", 20, 6, 20)
			for i in range(3):
				var ang := TAU * float(i) / 3.0
				_add_fx_mesh(r2, mat, c, 0.5, 0.5, 1.1, Vector3(cos(ang) * 90.0, 30.0, sin(ang) * 90.0),
					Vector3(9, 12, 9), Vector3(0, ang, 0.3))
		"star_flame":
			var r3 := _box_mesh("sig_star_flame", 13, 13, 5)
			var mat_of := _fx_mat(Color(1.0, 0.6, 0.3), 0.95)
			for i in range(6):
				var ang := TAU * float(i) / 6.0
				_add_fx_mesh(r3, mat_of, Vector3(pos.x + cos(ang) * 18.0, 26.0, pos.z + sin(ang) * 18.0),
					0.6, 0.5, 1.2, Vector3(cos(ang) * 30.0, 60.0, sin(ang) * 30.0),
					Vector3(6, 8, 6), Vector3(0, ang, PI * 0.25))
		"mark_crescent":
			var v1 := _box_mesh("sig_mark_crescent", 26, 5, 6)
			for i in range(3):
				var yaw := -0.5 + 0.5 * float(i)
				_add_fx_mesh(v1, mat, c, 0.45, 0.5, 1.2, Vector3(sin(yaw) * 40.0, 6, cos(yaw) * 40.0),
					Vector3.ZERO, Vector3(0, yaw, 0.35))
		"mark_x":
			var v2 := _box_mesh("sig_mark_x", 66, 4, 7)
			var mat_w := _fx_mat(Color(1.0, 0.98, 0.95), 0.95)
			_add_fx_mesh(v2, mat_w, c, 0.4, 0.55, 1.3, Vector3.ZERO, Vector3.ZERO, Vector3(0, 0, 0.75))
			_add_fx_mesh(v2, mat_w, c, 0.4, 0.55, 1.3, Vector3.ZERO, Vector3.ZERO, Vector3(0, 0, -0.75))
		"water_mire":
			var w1 := _fx_mesh("sig_mire", func():
				var torus := TorusMesh.new()
				torus.inner_radius = 46.0
				torus.outer_radius = 54.0
				torus.rings = 32
				torus.ring_segments = 4
				return torus)
			_add_fx_mesh(w1, _fx_mat(Color(0.28, 0.55, 0.42), 0.6), Vector3(pos.x, 6.0, pos.z), 0.8, 0.6, 1.3)
			var w2 := _fx_mesh("sig_mire_bub", func():
				var sm := SphereMesh.new()
				sm.radius = 7.0
				sm.height = 13.0
				sm.radial_segments = 8
				sm.rings = 4
				return sm)
			for i in range(4):
				var ang := TAU * float(i) / 4.0
				_add_fx_mesh(w2, _fx_mat(Color(0.32, 0.6, 0.45), 0.5),
					Vector3(pos.x + cos(ang) * 28.0, 44.0, pos.z + sin(ang) * 28.0), 0.7, 0.5, 1.0,
					Vector3(-cos(ang) * 30.0, -40, -sin(ang) * 30.0), Vector3.ZERO)
		"wave_tide":
			for i in range(2):
				var torus := _fx_mesh("sig_wave_tide_%d" % i, func():
					var t := TorusMesh.new()
					t.inner_radius = 52.0 + 30.0 * float(i)
					t.outer_radius = 58.0 + 30.0 * float(i)
					t.rings = 32
					t.ring_segments = 4
					return t)
				_add_fx_mesh(torus, _fx_mat(color, 0.6), Vector3(pos.x, 6.0, pos.z),
					0.7 + 0.2 * float(i), 0.6, 1.5)
		"water_spring":
			var w3 := _fx_mesh("sig_spring", func():
				var cm := CylinderMesh.new()
				cm.top_radius = 30.0
				cm.bottom_radius = 40.0
				cm.height = 100.0
				cm.radial_segments = 12
				cm.rings = 1
				return cm)
			_add_fx_mesh(w3, _fx_mat(Color(0.55, 0.95, 0.88), 0.4), Vector3(pos.x, 8.0, pos.z), 0.9, 0.4, 1.05)
			_spawn_ring(Vector3(pos.x, 6.0, pos.z), Color(0.6, 0.95, 0.9), maxf(radius, 140.0), 0.6)
		# ---------- 4.52 新英雄 15 个签名 ----------
		"bee_dash":
			var b1 := _box_mesh("sig_bee_dot", 6, 6, 6)
			for i in range(8):
				var ang := TAU * float(i) / 8.0
				_add_fx_mesh(b1, _fx_mat(Color(0.95, 0.8, 0.3), 0.9),
					Vector3(pos.x - cos(ang) * 20.0, 26.0 + float(i % 3) * 6.0, pos.z - sin(ang) * 20.0),
					0.35, 0.6, 0.8, Vector3(-cos(ang) * 50.0, 16.0, -sin(ang) * 50.0),
					Vector3(4, 6, 4))
		"bee_sting":
			var bs := _box_mesh("sig_bee_sting", 34, 2.4, 2.4)
			_add_fx_mesh(bs, _fx_mat(Color(1.0, 0.9, 0.5), 0.95), Vector3(pos.x, 30.0, pos.z),
				0.3, 0.6, 1.2, Vector3(0, 0, 150), Vector3.ZERO, Vector3(0.1, 0, 0))
			var bt := _fx_mesh("sig_bee_tail", func():
				var sm := SphereMesh.new()
				sm.radius = 3.5
				sm.height = 6.0
				sm.radial_segments = 6
				sm.rings = 3
				return sm)
			_add_fx_mesh(bt, _fx_mat(Color(0.95, 0.8, 0.3), 0.8), Vector3(pos.x, 30.0, pos.z),
				0.3, 0.6, 1.0, Vector3(0, 8, 60), Vector3.ZERO)
		"bee_swarm":
			# 万蜂风暴起手（4.54）：蜂点按 V 字队形从英雄身前鱼贯向前（+z）飞出，
			# 随后由持续蜂群实体接棒推进，不再是原地炸一圈。
			var b2 := _box_mesh("sig_bee_swarm", 5, 5, 5)
			var slots: Array = [Vector2(0, 0), Vector2(14, -10), Vector2(-14, -10),
				Vector2(26, -22), Vector2(-26, -22), Vector2(8, -18), Vector2(-8, -18)]
			for i in range(slots.size()):
				var off: Vector2 = slots[i]
				_add_fx_mesh(b2, _fx_mat(Color(0.98, 0.85, 0.35), 0.9),
					c + Vector3(off.x * 0.3, 0, off.y * 0.3 - 10.0), 0.25 + 0.03 * float(i), 0.45, 0.9,
					Vector3(off.x * 2.2, 18.0, 160.0 + off.y * 1.5),
					Vector3(3, 5, 3), Vector3(0, float(i), 0))
			_spawn_ring(Vector3(pos.x, 6.0, pos.z), color, maxf(radius, 90.0), 0.4)
		"acorn_shot":
			var a1 := _box_mesh("sig_acorn", 7, 9, 7)
			for i in range(6):
				var ang := -0.5 + 0.2 * float(i)
				_add_fx_mesh(a1, _fx_mat(Color(0.72, 0.48, 0.24), 0.95),
					Vector3(pos.x, 28.0, pos.z), 0.45, 0.5, 1.1,
					Vector3(sin(ang) * 110.0, 40.0 + float(i) * 8.0, cos(ang) * 110.0),
					Vector3(5, 7, 5), Vector3(0.4, ang, 0))
		"acorn_trap":
			var a2 := _box_mesh("sig_acorn_trap", 8, 8, 8)
			for i in range(3):
				var ang := TAU * float(i) / 3.0
				_add_fx_mesh(a2, _fx_mat(Color(0.55, 0.75, 0.35), 0.9),
					Vector3(pos.x + cos(ang) * 16.0, 10.0, pos.z + sin(ang) * 16.0),
					0.5, 0.4, 1.1, Vector3(0, 60, 0), Vector3(2, 3, 2))
			_spawn_ring(Vector3(pos.x, 6.0, pos.z), color, maxf(radius, 110.0), 0.5)
		"pine_drop":
			var p1 := _box_mesh("sig_pine", 8, 10, 8)
			for i in range(6):
				_add_fx_mesh(p1, _fx_mat(Color(0.62, 0.4, 0.2), 0.95),
					Vector3(pos.x + rng.randf_range(-26, 26), 130.0 + float(i) * 14.0,
						pos.z + rng.randf_range(-26, 26)), 0.5, 0.5, 1.15,
					Vector3(0, -200, 0), Vector3(5, 7, 5), Vector3(0.4, float(i), 0.2))
		"tongue_beam":
			var t1 := _box_mesh("sig_tongue", 80, 3, 3)
			for i in range(3):
				_add_fx_mesh(t1, _fx_mat(Color(0.6, 0.95, 0.7), 0.9 if i == 1 else 0.6),
					Vector3(pos.x, 30.0 + float(i) * 4.0, pos.z), 0.35, 0.5, 1.25,
					Vector3(0, 6, 170), Vector3.ZERO, Vector3(0, 0.03 * float(i), 0))
		"chameleon_veil":
			var ch1 := _fx_mesh("sig_veil_dot", func():
				var sm := SphereMesh.new()
				sm.radius = 5.0
				sm.height = 9.0
				sm.radial_segments = 6
				sm.rings = 3
				return sm)
			for i in range(8):
				var ang := TAU * float(i) / 8.0
				_add_fx_mesh(ch1, _fx_mat(Color(0.7, 0.85, 0.5) if i % 2 == 0 else Color(0.8, 0.65, 1.0), 0.55),
					pos + Vector3(cos(ang) * 14.0, 16.0 + float(i % 3) * 8.0, sin(ang) * 14.0),
					0.6, 0.5, 0.8, Vector3(cos(ang) * 30.0, 24.0, sin(ang) * 30.0), Vector3.ZERO)
		"chameleon_ult":
			_spawn_ring(Vector3(pos.x, 6.0, pos.z), Color(0.8, 0.65, 1.0), maxf(radius, 160.0), 0.6)
			_spawn_ring(Vector3(pos.x, 10.0, pos.z), Color(0.45, 0.85, 0.6), maxf(radius * 0.6, 100.0), 0.5)
			var ch2 := _box_mesh("sig_ch_ult", 6, 6, 6)
			for i in range(8):
				var ang := TAU * float(i) / 8.0
				_add_fx_mesh(ch2, _fx_mat(Color(0.8, 0.65, 1.0) if i % 2 == 0 else Color(0.45, 0.85, 0.6), 0.85),
					c + Vector3(cos(ang) * 20.0, 0, sin(ang) * 20.0), 0.45, 0.5, 1.0,
					Vector3(-sin(ang) * 60.0, 10, cos(ang) * 60.0), Vector3.ZERO, Vector3(0, ang, 0))
		"glow_bolt":
			var g1 := _fx_mesh("sig_glow_core", func():
				var sm := SphereMesh.new()
				sm.radius = 5.0
				sm.height = 10.0
				sm.radial_segments = 8
				sm.rings = 4
				return sm)
			_add_fx_mesh(g1, _fx_mat(Color(1.0, 0.95, 0.5), 0.95), Vector3(pos.x, 28.0, pos.z),
				0.35, 0.6, 1.15, Vector3(0, 6, 150), Vector3.ZERO)
			var g2 := _box_mesh("sig_glow_dot", 4, 4, 4)
			for i in range(4):
				_add_fx_mesh(g2, _fx_mat(Color(0.95, 0.9, 0.4), 0.8),
					Vector3(pos.x, 26.0 + float(i) * 3.0, pos.z - float(i) * 6.0),
					0.3, 0.6, 0.8, Vector3(0, 4, 120), Vector3.ZERO)
		"glow_mark":
			var g3 := _box_mesh("sig_glow_mark", 4, 4, 4)
			for i in range(6):
				var ang := TAU * float(i) / 6.0
				_add_fx_mesh(g3, _fx_mat(Color(1.0, 0.97, 0.6), 0.85),
					pos + Vector3(cos(ang) * 26.0, 12.0, sin(ang) * 26.0), 0.6, 0.5, 1.0,
					Vector3(-sin(ang) * 40.0, 40.0, cos(ang) * 40.0), Vector3.ZERO)
		"glow_storm":
			_spawn_ring(Vector3(pos.x, 6.0, pos.z), Color(1.0, 0.95, 0.5), maxf(radius, 170.0), 0.6)
			var g4 := _box_mesh("sig_glow_storm", 5, 5, 5)
			for i in range(12):
				var ang := TAU * float(i) / 12.0
				_add_fx_mesh(g4, _fx_mat(Color(1.0, 0.92, 0.45), 0.9),
					c + Vector3(cos(ang) * 16.0, 0, sin(ang) * 16.0), 0.45, 0.55, 0.95,
					Vector3(cos(ang) * 80.0, 34.0 + float(i % 3) * 10.0, sin(ang) * 80.0),
					Vector3(4, 6, 4), Vector3(0, ang, 0))
		"poison_tick":
			# 蜂毒跳伤：两颗黄绿毒泡从身上冒起。
			var pt := _fx_mesh("sig_poison_tick", func():
				var sm := SphereMesh.new()
				sm.radius = 3.0
				sm.height = 5.0
				sm.radial_segments = 6
				sm.rings = 3
				return sm)
			for i in range(2):
				_add_fx_mesh(pt, _fx_mat(Color(0.6, 0.95, 0.35), 0.85),
					pos + Vector3(-4.0 + 8.0 * float(i), 4.0 + 5.0 * float(i), 0.0), 0.12, 0.38, 0.8,
					Vector3(0, 26, 0), Vector3.ZERO)
		"claw_dash":
			# 猫扑：三道错开的爪痕沿冲刺方向扫过 + 小尘环，和站桩爪系区分开。
			var m8 := _box_mesh("sig_claw_dash", 38, 5, 7)
			for i in range(3):
				_add_fx_mesh(m8, mat, c + Vector3((float(i) - 1.0) * 10.0, float(i) * 7.0 - 7.0, -14.0),
					0.22, 0.45, 1.25, Vector3(0, 6, 130), Vector3.ZERO, Vector3(0, 0, 0.3))
			_spawn_ring(Vector3(pos.x, 6.0, pos.z), color, maxf(radius, 90.0), 0.35)
		"glow_flash":
			# 萤光闪：起点和落点各亮一颗光核，周围撒一圈光粉。
			var g5 := _fx_mesh("sig_glow_flash", func():
				var sm := SphereMesh.new()
				sm.radius = 6.0
				sm.height = 12.0
				sm.radial_segments = 8
				sm.rings = 4
				return sm)
			for i in range(2):
				_add_fx_mesh(g5, _fx_mat(Color(1.0, 0.96, 0.55), 0.9),
					Vector3(pos.x, 26.0, pos.z - 30.0 + 60.0 * float(i)), 0.25, 0.55,
					1.0 + 0.25 * float(i), Vector3(0, 10, 0), Vector3.ZERO)
			var g6 := _box_mesh("sig_glow_dust", 4, 4, 4)
			for i in range(6):
				var ang := TAU * float(i) / 6.0
				_add_fx_mesh(g6, _fx_mat(Color(0.95, 0.9, 0.45), 0.75),
					c + Vector3(cos(ang) * 20.0, 0, sin(ang) * 20.0), 0.4, 0.5, 0.8,
					Vector3(cos(ang) * 50.0, 26.0, sin(ang) * 50.0), Vector3.ZERO)
			_spawn_ring(Vector3(pos.x, 6.0, pos.z), color, maxf(radius, 90.0), 0.35)
		"horn_charge":
			var h1 := _box_mesh("sig_horn_dust", 12, 5, 40)
			for i in range(4):
				_add_fx_mesh(h1, _fx_mat(Color(0.75, 0.7, 0.6), 0.75),
					Vector3(pos.x + (float(i) - 1.5) * 12.0, 8.0, pos.z - 10.0), 0.4, 0.6, 1.1,
					Vector3(0, 8, 130), Vector3.ZERO, Vector3(0, 0.15 * float(i) - 0.2, 0))
			var h2 := _box_mesh("sig_horn_tip", 6, 6, 14)
			_add_fx_mesh(h2, _fx_mat(Color(0.95, 0.85, 0.5), 0.95), Vector3(pos.x, 30.0, pos.z),
				0.35, 0.6, 1.2, Vector3(0, 6, 140), Vector3.ZERO, Vector3(-0.15, 0, 0))
		"rhino_guard":
			_spawn_ring(Vector3(pos.x, 8.0, pos.z), Color(0.95, 0.85, 0.5), 52.0, 0.55)
			_spawn_ring(Vector3(pos.x, 12.0, pos.z), Color(0.85, 0.7, 0.35), 40.0, 0.45)
			var h3 := _box_mesh("sig_guard_pad", 10, 4, 4)
			for i in range(4):
				var ang := TAU * float(i) / 4.0 + PI / 4.0
				_add_fx_mesh(h3, _fx_mat(Color(0.95, 0.85, 0.5), 0.8),
					Vector3(pos.x + cos(ang) * 40.0, 22.0, pos.z + sin(ang) * 40.0),
					0.5, 0.5, 1.0, Vector3(0, 12, 0), Vector3.ZERO, Vector3(0, -ang, 0))
		"rhino_quake":
			_spawn_ring(Vector3(pos.x, 6.0, pos.z), color, maxf(radius, 180.0), 0.65)
			_spawn_debris(Vector3(pos.x, 26.0, pos.z), color, 10)
			var h4 := _box_mesh("sig_quake_crack", 4, 3, 26)
			for i in range(8):
				var ang := TAU * float(i) / 8.0
				_add_fx_mesh(h4, _fx_mat(Color(0.55, 0.5, 0.42), 0.8),
					Vector3(pos.x + cos(ang) * 26.0, 6.0, pos.z + sin(ang) * 26.0),
					0.5, 0.6, 1.1, Vector3(cos(ang) * 46.0, 0, sin(ang) * 46.0), Vector3.ZERO,
					Vector3(0, -ang, 0))
		# ---------- 4.71 新英雄 15 个签名 ----------
		"echo_ping":
			# 回声浪圈：三圈水环由内向外扩散 + 五颗声波点飞散。
			_spawn_ring(Vector3(pos.x, 6.0, pos.z), Color(0.62, 0.92, 1.0), 46.0, 0.55)
			_spawn_ring(Vector3(pos.x, 9.0, pos.z), Color(0.72, 0.96, 1.0), 78.0, 0.6)
			_spawn_ring(Vector3(pos.x, 12.0, pos.z), Color(0.82, 0.98, 1.0), 112.0, 0.65)
			var ep := _box_mesh("sig_echo_dot", 5, 3, 5)
			for i in range(5):
				var ang := TAU * float(i) / 5.0 + 0.3
				_add_fx_mesh(ep, _fx_mat(Color(0.85, 0.98, 1.0), 0.9),
					c + Vector3(cos(ang) * 14.0, 0, sin(ang) * 14.0), 0.4, 0.5, 1.0,
					Vector3(cos(ang) * 120.0, 18.0, sin(ang) * 120.0), Vector3.ZERO)
		"fin_wake":
			# 逐浪冲：身后斜向三道水痕 + 泡沫点，冲浪尾迹感。
			var fw := _box_mesh("sig_fin_wake", 40, 4, 6)
			for i in range(3):
				_add_fx_mesh(fw, _fx_mat(Color(0.7, 0.94, 1.0), 0.85),
					c + Vector3((float(i) - 1.0) * 12.0, float(i) * 5.0 - 6.0, -16.0),
					0.22, 0.45, 1.25, Vector3(0, 4, 140), Vector3.ZERO, Vector3(0, 0.22, 0.15))
			var fb := _fx_mesh("sig_fin_foam", func():
				var sm := SphereMesh.new()
				sm.radius = 3.5
				sm.height = 6.0
				sm.radial_segments = 6
				sm.rings = 3
				return sm)
			for i in range(5):
				_add_fx_mesh(fb, _fx_mat(Color(0.95, 1.0, 1.0), 0.8),
					c + Vector3(-16.0 + 8.0 * float(i), -6.0, -10.0), 0.3, 0.4, 0.9,
					Vector3(0, 22, 90), Vector3(2, 3, 2))
		"tide_wall":
			# 巨浪推进起手：脚下大水环 + 一排向前上升的白水花。
			_spawn_ring(Vector3(pos.x, 6.0, pos.z), color, maxf(radius, 120.0), 0.6)
			var tw := _fx_mesh("sig_tide_bub", func():
				var sm := SphereMesh.new()
				sm.radius = 6.0
				sm.height = 11.0
				sm.radial_segments = 8
				sm.rings = 4
				return sm)
			for i in range(6):
				var fx_off := -40.0 + 16.0 * float(i)
				_add_fx_mesh(tw, _fx_mat(Color(0.9, 0.99, 1.0), 0.85),
					Vector3(pos.x + fx_off, 8.0, pos.z + 10.0), 0.5, 0.5, 1.15,
					Vector3(fx_off * 0.4, 42.0 + float(i % 3) * 14.0, 80.0), Vector3.ZERO)
		"slow_clock":
			# 慢半拍：头顶三颗沙粒缓缓下落 + 两圈慢缓环。
			_spawn_ring(Vector3(pos.x, 6.0, pos.z), Color(0.9, 0.82, 0.55), 66.0, 0.7)
			_spawn_ring(Vector3(pos.x, 10.0, pos.z), Color(0.85, 0.78, 0.5), 48.0, 0.6)
			var sc := _box_mesh("sig_slow_sand", 3, 3, 3)
			for i in range(3):
				_add_fx_mesh(sc, _fx_mat(Color(0.95, 0.86, 0.55), 0.9),
					Vector3(pos.x - 8.0 + 8.0 * float(i), 64.0 + float(i) * 8.0, pos.z),
					0.5, 0.9, 0.35, Vector3(0, -14, 0), Vector3.ZERO)
		"sloth_swat":
			# 慢慢拍：三根粗短奶油爪痕向前慢扫 + 一圈慢尘。
			var sl := _box_mesh("sig_sloth_claw", 30, 7, 9)
			for i in range(3):
				_add_fx_mesh(sl, _fx_mat(Color(0.92, 0.85, 0.68), 0.9),
					c + Vector3((float(i) - 1.0) * 14.0, 4.0 - float(i) * 3.0, -10.0),
					0.3, 0.6, 1.2, Vector3(0, 6, 110), Vector3.ZERO, Vector3(0, 0, 0.25))
			_spawn_ring(Vector3(pos.x, 6.0, pos.z), color, maxf(radius, 90.0), 0.5)
		"time_drip":
			# 时光黏滞：大环 + 八颗时间滴缓慢外扩下坠，像时间变黏。
			_spawn_ring(Vector3(pos.x, 6.0, pos.z), color, maxf(radius, 200.0), 0.75)
			_spawn_ring(Vector3(pos.x, 10.0, pos.z), Color(0.98, 0.9, 0.62), maxf(radius * 0.6, 120.0), 0.65)
			var td := _box_mesh("sig_time_drop", 4, 7, 4)
			for i in range(8):
				var ang := TAU * float(i) / 8.0
				_add_fx_mesh(td, _fx_mat(Color(0.95, 0.85, 0.5), 0.85),
					c + Vector3(cos(ang) * 22.0, 0, sin(ang) * 22.0), 0.7, 0.85, 1.1,
					Vector3(cos(ang) * 26.0, -18.0, sin(ang) * 26.0), Vector3.ZERO)
		"ink_cone":
			# 墨汁喷溅：扇形深紫墨点前喷 + 前方弧线墨迹（不铺一圈，攻击方向明确向前）。
			var ik := _box_mesh("sig_ink_drop", 6, 6, 6)
			for i in range(7):
				var ang := -0.75 + 0.25 * float(i)
				_add_fx_mesh(ik, _fx_mat(Color(0.55, 0.22, 0.42), 0.9),
					c + Vector3(sin(ang) * 20.0, -4.0 + float(i % 3) * 5.0, 12.0),
					0.4, 0.5, 1.05, Vector3(sin(ang) * 150.0, 10.0, 120.0), Vector3(3, 4, 3))
			var ikb := _box_mesh("sig_ink_arc", 13, 4, 13)
			for i in range(3):
				_add_fx_mesh(ikb, _fx_mat(Color(0.48, 0.18, 0.36), 0.8),
					c + Vector3(-13.0 + 13.0 * float(i), -6.0 + float(i) * 2.0,
						18.0 + float(i) * 16.0), 0.55, 0.55, 1.0,
					Vector3(0, 4, 70.0), Vector3.ZERO, Vector3(0, 0.22 * float(i) - 0.22, 0))
		"ink_jet":
			# 喷墨推进：身后一团深色墨雾向后喷 + 两颗水珠。
			var ij := _fx_mesh("sig_ink_jet", func():
				var sm := SphereMesh.new()
				sm.radius = 7.0
				sm.height = 13.0
				sm.radial_segments = 8
				sm.rings = 4
				return sm)
			for i in range(4):
				_add_fx_mesh(ij, _fx_mat(Color(0.42, 0.18, 0.33), 0.75),
					c + Vector3((float(i) - 1.5) * 8.0, -4.0 + float(i) * 3.0, -14.0),
					0.5, 0.45, 1.3, Vector3(0, 6, -120.0), Vector3.ZERO)
			var ib := _box_mesh("sig_ink_bub", 4, 4, 4)
			for i in range(3):
				_add_fx_mesh(ib, _fx_mat(color, 0.8),
					c + Vector3(-10.0 + 10.0 * float(i), 4.0, -6.0), 0.4, 0.4, 0.9,
					Vector3(0, 30, -60.0), Vector3(2, 3, 2))
		"ink_cloud":
			# 墨云蔽日：一大圈上升的深紫墨雾球 + 双层环。
			_spawn_ring(Vector3(pos.x, 6.0, pos.z), color, maxf(radius, 220.0), 0.7)
			_spawn_ring(Vector3(pos.x, 10.0, pos.z), Color(0.48, 0.24, 0.38), maxf(radius * 0.62, 140.0), 0.6)
			var ic := _fx_mesh("sig_ink_cloud", func():
				var sm := SphereMesh.new()
				sm.radius = 9.0
				sm.height = 17.0
				sm.radial_segments = 8
				sm.rings = 4
				return sm)
			for i in range(7):
				var ang := TAU * float(i) / 7.0
				_add_fx_mesh(ic, _fx_mat(Color(0.38, 0.16, 0.30), 0.7),
					pos + Vector3(cos(ang) * 30.0, 8.0 + float(i % 3) * 10.0, sin(ang) * 30.0),
					0.7, 0.8, 1.25, Vector3(cos(ang) * 14.0, 38.0, sin(ang) * 14.0), Vector3.ZERO)
		"thread_shot":
			# 弹丝：一缕细白丝线笔直前冲 + 端点丝结。
			var ts := _box_mesh("sig_thread", 3, 3, 46)
			_add_fx_mesh(ts, _fx_mat(Color(0.94, 0.9, 1.0), 0.95), c + Vector3(0, -4.0, 14.0),
				0.3, 0.4, 1.1, Vector3(0, 0, 220.0), Vector3.ZERO)
			var tk := _box_mesh("sig_thread_knot", 6, 6, 6)
			_add_fx_mesh(tk, _fx_mat(Color(0.88, 0.82, 1.0), 0.9), c + Vector3(0, -4.0, 34.0),
				0.4, 0.35, 1.0, Vector3(0, 6, 140.0), Vector3.ZERO)
		"web_swing":
			# 荡丝：一条丝线斜向上前方拉出 + 落点丝屑环。
			var ws := _box_mesh("sig_web_line", 3, 3, 60)
			_add_fx_mesh(ws, _fx_mat(Color(0.9, 0.86, 1.0), 0.9), c + Vector3(0, 22.0, 10.0),
				0.3, 0.4, 1.0, Vector3(0, 26, 120.0), Vector3.ZERO, Vector3(0.5, 0, 0))
			_spawn_ring(Vector3(pos.x, 6.0, pos.z), color, maxf(radius, 90.0), 0.4)
			var wd := _box_mesh("sig_web_bit", 4, 3, 4)
			for i in range(5):
				var ang := TAU * float(i) / 5.0
				_add_fx_mesh(wd, _fx_mat(Color(0.82, 0.76, 1.0), 0.8),
					c + Vector3(cos(ang) * 16.0, -4.0, sin(ang) * 16.0), 0.35, 0.5, 0.9,
					Vector3(cos(ang) * 46.0, 10.0, sin(ang) * 46.0), Vector3(2, 4, 2))
		"web_ult":
			# 天罗地网：八向蛛网辐射线 + 大网环 + 网心。
			_spawn_ring(Vector3(pos.x, 6.0, pos.z), color, maxf(radius, 200.0), 0.7)
			_spawn_ring(Vector3(pos.x, 8.0, pos.z), Color(0.82, 0.74, 1.0), maxf(radius * 0.6, 120.0), 0.6)
			var wn := _box_mesh("sig_web_spoke", 4, 3, 56)
			for i in range(8):
				var ang := TAU * float(i) / 8.0
				_add_fx_mesh(wn, _fx_mat(Color(0.9, 0.85, 1.0), 0.8),
					Vector3(pos.x + cos(ang) * 40.0, 6.0, pos.z + sin(ang) * 40.0), 0.45, 0.6, 1.1,
					Vector3(cos(ang) * 90.0, 0, sin(ang) * 90.0), Vector3.ZERO, Vector3(0, -ang, PI * 0.5))
		"feather_fan":
			# 羽刃：五根羽片呈扇形前射。
			var ff := _box_mesh("sig_feather_blade", 4, 3, 34)
			for i in range(5):
				var ang := deg_to_rad(-30.0 + 15.0 * float(i))
				_add_fx_mesh(ff, _fx_mat(Color(1.0, 0.93, 0.7), 0.95),
					c + Vector3(0, -2.0, 10.0), 0.32, 0.42, 1.1,
					Vector3(sin(ang) * 170.0, 0, 170.0 * cos(ang)), Vector3.ZERO,
					Vector3(0, ang, 0.2))
		"wing_flick":
			# 振翅：背后左右各三片翼羽向后展开 + 白羽飘落。
			var wf := _box_mesh("sig_wing_feather", 4, 3, 26)
			for sx in [-1, 1]:
				for i in range(3):
					_add_fx_mesh(wf, _fx_mat(Color(1.0, 0.96, 0.82), 0.9),
						c + Vector3(10.0 * float(sx), 4.0 + float(i) * 6.0, -8.0),
						0.4, 0.55, 1.0, Vector3(60.0 * float(sx), 24.0, -40.0), Vector3.ZERO,
						Vector3(0.3, 0.4 * float(sx), 0.5 * float(sx)))
			var wl := _box_mesh("sig_wing_leaf", 3, 2, 6)
			for i in range(4):
				_add_fx_mesh(wl, _fx_mat(Color(0.97, 0.94, 0.86), 0.75),
					c + Vector3(-8.0 + 6.0 * float(i), 10.0, 2.0), 0.35, 0.7, 0.8,
					Vector3(6.0 - 3.0 * float(i), -12.0, -20.0), Vector3(0, 6, 0))
		"eagle_dive":
			# 神鹰扑食：高空鹰影（V 翼）俯冲下落 + 落地环。
			var ed1 := _box_mesh("sig_eagle_wing_l", 26, 3, 7)
			var ed2 := _box_mesh("sig_eagle_wing_r", 26, 3, 7)
			var edy := 64.0
			_add_fx_mesh(ed1, _fx_mat(Color(0.35, 0.24, 0.14), 0.8),
				Vector3(pos.x - 14.0, edy, pos.z - 8.0), 0.5, 0.42, 1.0,
				Vector3(-6.0, -120.0, 14.0), Vector3.ZERO, Vector3(0.2, -0.5, 0.35))
			_add_fx_mesh(ed2, _fx_mat(Color(0.35, 0.24, 0.14), 0.8),
				Vector3(pos.x + 14.0, edy, pos.z - 8.0), 0.5, 0.42, 1.0,
				Vector3(6.0, -120.0, 14.0), Vector3.ZERO, Vector3(0.2, 0.5, -0.35))
			_spawn_ring(Vector3(pos.x, 6.0, pos.z), color, maxf(radius, 160.0), 0.55)
		_:
			return false
	return true


func _spawn_style(style: String, pos: Vector3, color: Color, radius: float) -> void:
	# 4.50 细粒度技能签名优先（撞脸组拆分的专属形状）。
	if _spawn_signature(style, pos, color, radius):
		return
	# 每个英雄的施法形状不同：爪痕 / 星星 / 叶子 / 竹子 / 水泡 / 月光 / 羽刃…
	match style:
		"claw", "clawstorm":
			_spawn_slashes(pos, color, 6 if style == "clawstorm" else 3, maxf(radius, 120.0))
		"roll":
			_spawn_slashes(pos, color, 4, maxf(radius, 100.0))
		"star", "starfall", "blink":
			_spawn_stars(pos, color, 8 if style == "starfall" else 5, radius)
		"leaf", "leafheal":
			_spawn_leaves(pos, color, maxf(radius, 130.0))
		"bamboo_ult":
			_spawn_bamboo(pos, color, maxf(radius, 190.0))
		"claw_ult":
			_spawn_claw_ult(pos, color, maxf(radius, 180.0))
		"claw_radial":
			_spawn_claw_radial(pos, color, maxf(radius, 180.0))
		"spikes_ult":
			_spawn_spikes_ult(pos, color, maxf(radius, 175.0))
		"starfall_ult":
			_spawn_star_fall(pos, color, maxf(radius, 180.0))
		"moon_ult":
			_spawn_moon_ult(pos, color, maxf(radius, 175.0))
		"quake_ult":
			_spawn_quake_ult(pos, color, maxf(radius, 190.0))
		"waterfall_ult":
			_spawn_waterfall_ult(pos, color, maxf(radius, 175.0))
		"nightfall_ult":
			_spawn_nightfall_ult(pos, color, maxf(radius, 185.0))
		"leafsmash", "quake", "bamboo", "spikes":
			_spawn_ground(pos, color, maxf(radius, 150.0), style)
		"moon", "nightfall":
			_spawn_moon(pos, color, maxf(radius, 150.0))
		"bubble", "waterfall", "wave":
			_spawn_bubbles(pos, color, maxf(radius, 110.0))
		"feather":
			_spawn_feathers(pos, color, maxf(radius, 140.0))
		"heart":
			_spawn_heart(pos, color)
		"roar", "mark", "fear":
			_spawn_roar(pos, color, maxf(radius, 160.0))
		"taunt":
			_spawn_heart(pos, color)
			_spawn_ring(pos, color, maxf(radius, 140.0), 0.55)
		"spin":
			_spawn_spin(pos, color, maxf(radius, 140.0))
		"trap":
			_spawn_ground(pos, color, maxf(radius, 120.0), "spikes")
		"heal_zone":
			_spawn_bubbles(pos, color, maxf(radius, 130.0))
			_spawn_leaves(pos, color, maxf(radius, 130.0))
		"boomerang":
			_spawn_stars(pos, color, 4, maxf(radius, 90.0))
		"sonic":
			_spawn_ring(pos, color, maxf(radius, 150.0), 0.55)
			_spawn_ring(pos, color, maxf(radius, 90.0), 0.35)
			_spawn_burst(pos, color, 0.30)
		"arrow_rain_ult":
			_spawn_arrow_rain(pos, color, radius)
		"staff_ult":
			_spawn_staff_ult(pos, color, radius)
		"stomp_ult":
			_spawn_stomp_ult(pos, color, radius)
		"frost_ult":
			_spawn_frost_ult(pos, color, radius)
		"pasture_ult":
			_spawn_pasture_ult(pos, color, radius)
		"fire_ult":
			_spawn_fire_ult(pos, color, radius)
		"staff":
			_spawn_staff_sweep(pos, color, radius)
		"frost":
			_spawn_frost_cast(pos, color, radius)
		"arrow":
			_spawn_arrow_cast(pos, color, radius)
		"beam", "chain":
			_spawn_burst(pos, color, 0.30)
		_:
			_spawn_burst(pos, color, 0.30)


func _spawn_spikes_ult(pos: Vector3, color: Color, radius: float) -> void:
	# 滚动刺球大招：地面冲击环 + 一圈从土里顶出的尖刺 + 碎块尘埃。
	var ground := TorusMesh.new()
	ground.inner_radius = radius * 0.86
	ground.outer_radius = radius * 0.96
	ground.rings = 32
	ground.ring_segments = 4
	_add_fx_mesh(ground, _fx_mat(color, 0.85), Vector3(pos.x, 6.0, pos.z), 0.9, 0.7, 1.25)
	var spike := _fx_mesh("fx_spike_ult", func():
		var cone := CylinderMesh.new()
		cone.top_radius = 7.5
		cone.bottom_radius = 0.0
		cone.height = 58.0
		cone.radial_segments = 4
		return cone)
	var mat := _fx_mat(color, 0.96)
	for i in range(18):
		var ang := TAU * float(i) / 18.0 + rng.randf_range(-0.09, 0.09)
		var rr := radius * rng.randf_range(0.24, 0.94)
		var at := pos + Vector3(cos(ang), 0.0, sin(ang)) * rr
		at.y = 22.0
		_add_fx_mesh(spike, mat, at, 0.62, 0.35, 1.45,
			Vector3.ZERO, Vector3.ZERO, Vector3(0.0, ang, deg_to_rad(-8.0)))
	_spawn_ring(pos, color, radius * 0.62, 0.55)
	_spawn_debris(pos, color, 8)


func _spawn_spin(pos: Vector3, color: Color, radius: float) -> void:
	# 刺球旋身：一圈贴身圆环 + 四面飞出的短刺。
	_spawn_ring(pos, color, radius * 0.82, 0.48)
	var mat := _fx_mat(color, 0.95)
	var mesh := _fx_mesh("fx_spin_spike", func():
		var bm := BoxMesh.new()
		bm.size = Vector3(10, 10, 34)
		return bm)
	for i in range(8):
		var ang := TAU * float(i) / 8.0
		_add_fx_mesh(mesh, mat, pos + Vector3(cos(ang), 0.0, sin(ang)) * radius * 0.58
			+ Vector3(0.0, 24.0, 0.0), 0.42, 0.35, 1.5,
			Vector3.ZERO, Vector3(0.0, 6.0, 0.0), Vector3(0.0, ang, 0.0))


func _spawn_slashes(pos: Vector3, color: Color, count: int, radius: float) -> void:
	var mat := _fx_mat(color, 0.92)
	var width := maxf(46.0, radius * 0.50)
	var key := "fx_slashes_%d" % int(width)
	var mesh := _fx_mesh(key, func():
		var bm := BoxMesh.new()
		bm.size = Vector3(width, 6, 10)
		return bm)
	for i in range(count):
		var a := -0.95 + (1.9 * float(i) / maxf(1.0, float(count - 1)))
		_add_fx_mesh(mesh, mat, pos + Vector3(0, 30.0, 0), 0.34, 0.55, 1.35,
			Vector3.ZERO, Vector3.ZERO, Vector3(0.0, a, 0.55))


func _spawn_stars(pos: Vector3, color: Color, count: int, radius: float) -> void:
	var mat := _fx_mat(color, 0.95)
	var mesh: Mesh
	if fx_mesh_cache.has("fx_star"):
		mesh = fx_mesh_cache["fx_star"]
	else:
		var bm := BoxMesh.new()
		bm.size = Vector3(15, 15, 4)
		fx_mesh_cache["fx_star"] = bm
		mesh = bm
	for i in range(count):
		var ang := TAU * float(i) / float(count)
		var at := pos + Vector3(cos(ang), 0, sin(ang)) * (18.0 + radius * 0.18)
		at.y = 26.0 + float(i % 3) * 10.0
		_add_fx_mesh(mesh, mat, at, 0.70, 0.5, 1.25,
			Vector3(0, 50, 0), Vector3(0, 3.0, 4.0), Vector3(0, ang, PI * 0.25))


func _spawn_leaves(pos: Vector3, color: Color, radius: float) -> void:
	var mat := _fx_mat(color, 0.90)
	var mesh: Mesh
	if fx_mesh_cache.has("fx_leaf"):
		mesh = fx_mesh_cache["fx_leaf"]
	else:
		var bm := BoxMesh.new()
		bm.size = Vector3(11, 3, 19)
		fx_mesh_cache["fx_leaf"] = bm
		mesh = bm
	for i in range(7):
		var ang := TAU * float(i) / 7.0
		var at := pos + Vector3(cos(ang), 0, sin(ang)) * (radius * 0.45)
		at.y = 12.0
		_add_fx_mesh(mesh, mat, at, 0.85, 0.4, 1.2,
			Vector3(0, 70, 0), Vector3(0, 5, 0), Vector3(0.2, ang, 0.55))


func _spawn_ground(pos: Vector3, color: Color, radius: float, style: String) -> void:
	var torus := TorusMesh.new()
	torus.inner_radius = radius * 0.82
	torus.outer_radius = radius * 0.92
	torus.rings = 32
	torus.ring_segments = 4
	_add_fx_mesh(torus, _fx_mat(color, 0.70), Vector3(pos.x, 6.0, pos.z), 0.70, 0.7, 1.2)
	if style == "quake":
		_spawn_debris(pos, color, 10)
	elif style == "leafsmash":
		_spawn_leaves(pos, color, radius)
	else:
		var mat := _fx_mat(color, 0.90)
		var mesh := BoxMesh.new()
		mesh.size = Vector3(11, 62, 11)
		for i in range(8):
			var ang := TAU * float(i) / 8.0
			var at := pos + Vector3(cos(ang), 0, sin(ang)) * (radius * 0.55)
			at.y = 18.0
			_add_fx_mesh(mesh, mat, at, 0.75, 0.15, 1.25,
				Vector3.ZERO, Vector3.ZERO, Vector3(0.2, ang, 0.15))


func _spawn_bamboo(pos: Vector3, color: Color, radius: float) -> void:
	# 熊猫大招「竹林震地」：一圈竹竿从地里拔起来，带竹节、竹叶和地面冲击环。
	var ground := TorusMesh.new()
	ground.inner_radius = radius * 0.84
	ground.outer_radius = radius * 0.95
	ground.rings = 32
	ground.ring_segments = 4
	_add_fx_mesh(ground, _fx_mat(Color("A8E06A"), 0.85), Vector3(pos.x, 6.0, pos.z), 1.15, 0.55, 1.15)

	var stalk := _fx_mat(Color("7CBF4A"), 0.98)
	var node_mat := _fx_mat(Color("4E8C34"), 0.98)
	var leaf := _fx_mat(Color("9BD968"), 0.96)
	var count := 11
	for i in range(count):
		var ang := TAU * float(i) / float(count) + rng.randf_range(-0.10, 0.10)
		var rr := radius * rng.randf_range(0.20, 0.88)
		var at := pos + Vector3(cos(ang), 0.0, sin(ang)) * rr
		_make_bamboo(at, rng.randf_range(120.0, 190.0), rng.randf_range(12.0, 17.0),
			stalk, node_mat, leaf, float(i) * 0.035, ang)


func _make_pillar(base: Vector3, tall: float, thick: float, a: Material, b: Material,
		delay: float, rot_y: float, segs := 3) -> Node3D:
	# 根节点贴地，整体按 Y 轴拉伸，看起来就是从土里长出来。
	var root := Node3D.new()
	root.position = base
	root.rotation.y = rot_y
	add_child(root)
	var seg_h := tall / float(segs)
	for s in range(segs):
		var seg := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(thick, seg_h * 0.93, thick)
		seg.mesh = box
		seg.position = Vector3(0.0, seg_h * (float(s) + 0.5), 0.0)
		seg.material_override = a if s % 2 == 0 else b
		seg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(seg)
	root.visible = false
	sprout_items.append({"node": root, "t": -delay, "grow": 0.16, "hold": 0.75, "fade": 0.30})
	return root


func _make_bamboo(base: Vector3, tall: float, thick: float, stalk: Material, node_mat: Material,
		leaf: Material, delay: float, ang: float) -> void:
	var root := _make_pillar(base, tall, thick, stalk, node_mat, delay, ang)
	var seg_h := tall / 3.0
	for s in range(2):
		var ring := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(thick * 1.28, thick * 0.22, thick * 1.28)
		ring.mesh = box
		ring.position = Vector3(0.0, seg_h * float(s + 1), 0.0)
		ring.material_override = node_mat
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(ring)
	for l in range(4):
		var lf := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(7.0, 3.0, 30.0)
		lf.mesh = box
		lf.position = Vector3(cos(TAU * float(l) / 4.0) * 16.0, tall - 14.0 + float(l % 2) * 12.0,
			sin(TAU * float(l) / 4.0) * 16.0)
		lf.rotation = Vector3(0.22, TAU * float(l) / 4.0, 0.30)
		lf.material_override = leaf
		lf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(lf)


func _spawn_claw_ult(pos: Vector3, color: Color, radius: float) -> void:
	# 阿狮「旋风爪」：橙色龙卷从脚下卷起，爪痕随旋风上升旋转。
	var base_ring := TorusMesh.new()
	base_ring.inner_radius = radius * 0.72
	base_ring.outer_radius = radius * 0.82
	base_ring.rings = 32
	base_ring.ring_segments = 4
	_add_fx_mesh(base_ring, _fx_mat(color, 0.65), Vector3(pos.x, 8.0, pos.z), 0.85, 0.5, 1.3)
	# 不再加高的风柱：整根黄色圆柱会把英雄的旋身动作盖住，改用贴地环 + 旋转爪痕表达旋风。
	var mat := _fx_mat(color, 0.95)
	var mesh := BoxMesh.new()
	mesh.size = Vector3(64, 7, 10)
	for i in range(12):
		var ang := TAU * float(i) / 12.0
		var at := pos + Vector3(cos(ang), 0.0, sin(ang)) * (radius * 0.42)
		at.y = 18.0 + float(i % 5) * 26.0
		_add_fx_mesh(mesh, mat, at, 0.80, 0.70, 1.25,
			Vector3(0, 210.0, 0), Vector3(0, 7.0, 0), Vector3(0, -ang, 0.55))
	var streak := BoxMesh.new()
	streak.size = Vector3(6, 96, 6)
	var streak_mat := _fx_mat(Color(1.0, 0.82, 0.42), 0.55)
	for i in range(6):
		var ang := TAU * float(i) / 6.0 + 0.3
		var at := pos + Vector3(cos(ang), 0.0, sin(ang)) * (radius * 0.50)
		_add_fx_mesh(streak, streak_mat, Vector3(at.x, 70.0, at.z), 0.75, 0.6, 1.0,
			Vector3(0, 160.0, 0), Vector3(0, 9.0, 0), Vector3(0.10, ang, 0.0))


func _spawn_claw_radial(pos: Vector3, color: Color, radius: float) -> void:
	# 尖尖「万爪齐发」：地面拍出五枚带描边的大爪印，短爪痕贴地向四周炸开。
	var pad_mat := _fx_mat(Color("6B4A22"), 0.95)
	var fill_mat := _fx_mat(color.lightened(0.25), 0.95)
	var pad_outline := BoxMesh.new()
	pad_outline.size = Vector3(36, 2.4, 30)
	var toe_outline := BoxMesh.new()
	toe_outline.size = Vector3(12, 2.4, 12)
	var pad_mesh := BoxMesh.new()
	pad_mesh.size = Vector3(29, 3.0, 23)
	var toe_mesh := BoxMesh.new()
	toe_mesh.size = Vector3(8, 3.0, 8)
	for i in range(5):
		var ang := TAU * float(i) / 5.0 + 0.35
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var paw := pos + dir * (radius * 0.52)
		paw.y = 3.2
		_add_fx_mesh(pad_outline, pad_mat, paw, 1.0, 0.25, 1.05,
			Vector3.ZERO, Vector3.ZERO, Vector3(0.0, -ang, 0.0))
		_add_fx_mesh(pad_mesh, fill_mat, paw + Vector3(0, 1.0, 0), 1.0, 0.25, 1.05,
			Vector3.ZERO, Vector3.ZERO, Vector3(0.0, -ang, 0.0))
		for t in range(3):
			var local := Vector3(22.0, 0.0, (float(t) - 1.0) * 9.0)
			var toe := paw + (Basis(Vector3.UP, -ang) * local)
			_add_fx_mesh(toe_outline, pad_mat, toe, 1.0, 0.2, 1.05,
				Vector3.ZERO, Vector3.ZERO, Vector3(0.0, -ang, 0.0))
			_add_fx_mesh(toe_mesh, fill_mat, toe + Vector3(0, 1.0, 0), 1.0, 0.2, 1.05,
				Vector3.ZERO, Vector3.ZERO, Vector3(0.0, -ang, 0.0))
	var mat := _fx_mat(Color(1.0, 0.97, 0.62), 0.95)
	var claw := BoxMesh.new()
	claw.size = Vector3(34, 5, 8)
	for i in range(10):
		var ang := TAU * float(i) / 10.0
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var at := pos + dir * 30.0
		at.y = 10.0
		_add_fx_mesh(claw, mat, at, 0.40, 0.6, 1.35,
			dir * 420.0, Vector3.ZERO, Vector3(0.0, -ang, 0.0))


func _spawn_star_fall(pos: Vector3, color: Color, radius: float) -> void:
	# 灵灵「星河坠落」：星星拖着长尾从天上砸下来。
	var mat := _fx_mat(color, 0.95)
	var mesh := BoxMesh.new()
	mesh.size = Vector3(18, 52, 8)
	for i in range(8):
		var ang := TAU * float(i) / 8.0
		var at := pos + Vector3(cos(ang), 0, sin(ang)) * (radius * rng.randf_range(0.12, 0.80))
		at.y = 200.0 + float(i % 3) * 30.0
		_add_fx_mesh(mesh, mat, at, 0.55, 0.5, 1.4,
			Vector3(0, -450.0, 0), Vector3(0, 6.0, 0), Vector3(0, ang, 0))
	_spawn_stars(pos, color, 6, radius)
	_spawn_ring(pos, color, radius, 0.55)


func _spawn_moon_ult(pos: Vector3, color: Color, radius: float) -> void:
	# 朵朵「满月祝福」：天上升起大满月，月光柱落到地面。
	var disc := CylinderMesh.new()
	disc.top_radius = radius * 0.52
	disc.bottom_radius = radius * 0.52
	disc.height = 5.0
	disc.radial_segments = 28
	_add_fx_mesh(disc, _fx_mat(Color(1.0, 0.97, 0.72), 0.88), Vector3(pos.x, 165.0, pos.z),
		1.15, 0.25, 1.05, Vector3.ZERO, Vector3.ZERO, Vector3(PI * 0.5, 0.0, 0.0))
	var beam := BoxMesh.new()
	beam.size = Vector3(16, 190, 16)
	var beam_mat := _fx_mat(Color(1.0, 0.98, 0.80), 0.32)
	for i in range(5):
		var ang := TAU * float(i) / 5.0
		var at := pos + Vector3(cos(ang), 0, sin(ang)) * (radius * 0.52)
		_add_fx_mesh(beam, beam_mat, Vector3(at.x, 96.0, at.z), 1.0, 0.85, 0.95)
	_spawn_leaves(pos, color, radius)
	_spawn_ring(pos, color, radius, 0.6)


func _spawn_quake_ult(pos: Vector3, color: Color, radius: float) -> void:
	# 阿岳「山崩地裂」：地面裂开放射状裂缝，巨石从天砸落，扬尘环扩散。
	var crack := _fx_mat(Color("2E2118"), 0.92)
	var crack_mesh := BoxMesh.new()
	crack_mesh.size = Vector3(56, 3.0, 13)
	for i in range(12):
		var ang := TAU * float(i) / 12.0 + rng.randf_range(-0.10, 0.10)
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var base_r := radius * rng.randf_range(0.10, 0.24)
		var near := pos + dir * base_r
		near.y = 2.4
		_add_fx_mesh(crack_mesh, crack, near, 1.05, 0.15, 1.0,
			Vector3.ZERO, Vector3.ZERO, Vector3(0.0, -ang, 0.0))
		var far := pos + dir * (base_r + radius * rng.randf_range(0.26, 0.40))
		far.y = 2.4
		_add_fx_mesh(crack_mesh, crack, far, 1.05, 0.10, 0.9,
			Vector3.ZERO, Vector3.ZERO, Vector3(0.0, -ang + rng.randf_range(-0.35, 0.35), 0.0))
	var boulder := SphereMesh.new()
	boulder.radius = 17.0
	boulder.height = 34.0
	boulder.radial_segments = 7
	boulder.rings = 4
	for i in range(7):
		var ang := TAU * float(i) / 7.0 + rng.randf_range(-0.16, 0.16)
		var at := pos + Vector3(cos(ang), 0.0, sin(ang)) * (radius * rng.randf_range(0.15, 0.80))
		var top := rng.randf_range(120.0, 170.0)
		at.y = top
		_add_fx_mesh(boulder, _fx_mat(Color("8A6A4A") if i % 2 == 0 else Color("6A4E36"), 0.98),
			at, top / 480.0, 1.0, 1.05, Vector3(0, -480.0, 0), Vector3(4.0, 3.0, 2.0))
	var dust := TorusMesh.new()
	dust.inner_radius = radius * 0.62
	dust.outer_radius = radius * 0.80
	dust.rings = 32
	dust.ring_segments = 4
	_add_fx_mesh(dust, _fx_mat(Color("C8A87A"), 0.55), Vector3(pos.x, 7.0, pos.z), 0.85, 0.35, 1.5)
	_spawn_debris(pos, color, 14)


func _spawn_waterfall_ult(pos: Vector3, color: Color, radius: float) -> void:
	# 泡泡「瀑布冲击」：三重浪环向外炸开，白色浪花与气泡四散。
	var wave_a := _fx_mat(Color(0.35, 0.66, 0.95), 0.62)
	var wave_b := _fx_mat(Color(0.62, 0.88, 1.0), 0.50)
	for i in range(3):
		var ring := TorusMesh.new()
		ring.inner_radius = radius * (0.30 + float(i) * 0.12)
		ring.outer_radius = radius * (0.42 + float(i) * 0.12)
		ring.rings = 32
		ring.ring_segments = 4
		_add_fx_mesh(ring, wave_a if i % 2 == 0 else wave_b,
			Vector3(pos.x, 7.0 + float(i) * 4.0, pos.z), 0.85, 0.45, 1.55)
	var foam := BoxMesh.new()
	foam.size = Vector3(26, 9, 12)
	var foam_mat := _fx_mat(Color(0.90, 0.98, 1.0), 0.88)
	for i in range(16):
		var ang := TAU * float(i) / 16.0
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var at := pos + dir * (radius * 0.34)
		at.y = 12.0
		_add_fx_mesh(foam, foam_mat, at, 0.55, 0.7, 1.15,
			dir * 300.0 + Vector3(0, 40.0, 0), Vector3.ZERO, Vector3(0, -ang, 0))
	var drop := SphereMesh.new()
	drop.radius = 8.0
	drop.height = 16.0
	drop.radial_segments = 8
	drop.rings = 4
	var drop_mat := _fx_mat(Color(0.80, 0.95, 1.0), 0.70)
	for i in range(9):
		var ang := TAU * float(i) / 9.0
		var at := pos + Vector3(cos(ang), 0, sin(ang)) * (radius * 0.38)
		_add_fx_mesh(drop, drop_mat, Vector3(at.x, 46.0, at.z), 0.62, 0.6, 1.15, Vector3(0, 270.0, 0))
	_spawn_bubbles(pos, color, radius)


func _spawn_nightfall_ult(pos: Vector3, color: Color, radius: float) -> void:
	# 咕咕「夜枭俯冲」：夜色罩住地面，两只月光眼睁开，羽刃落下。
	var shade := CylinderMesh.new()
	shade.top_radius = radius * 0.95
	shade.bottom_radius = radius * 0.95
	shade.height = 2.0
	shade.radial_segments = 28
	_add_fx_mesh(shade, _fx_mat(Color(0.20, 0.16, 0.38), 0.48), Vector3(pos.x, 2.0, pos.z), 1.05, 0.55, 1.12)
	var eye := CylinderMesh.new()
	eye.top_radius = 26.0
	eye.bottom_radius = 26.0
	eye.height = 3.0
	eye.radial_segments = 16
	var eye_mat := _fx_mat(Color(1.0, 0.94, 0.62), 0.92)
	for sx in [-1.0, 1.0]:
		_add_fx_mesh(eye, eye_mat, Vector3(pos.x + sx * 56.0, 176.0, pos.z), 1.05, 0.08, 0.95,
			Vector3.ZERO, Vector3.ZERO, Vector3(PI * 0.5, 0.0, 0.0))
	var feather := BoxMesh.new()
	feather.size = Vector3(5, 2, 28)
	var fmat := _fx_mat(color, 0.92)
	for i in range(7):
		var ang := TAU * float(i) / 7.0
		var at := pos + Vector3(cos(ang), 0, sin(ang)) * (radius * rng.randf_range(0.15, 0.7))
		at.y = 230.0
		_add_fx_mesh(feather, fmat, at, 0.70, 0.6, 1.25,
			Vector3(0, -420.0, 0), Vector3(0, 9.0, 0), Vector3(0.3, ang, 0.0))
	_spawn_feathers(pos, color, radius)


func _step_sprouts(delta: float) -> void:
	for i in range(sprout_items.size() - 1, -1, -1):
		var item: Dictionary = sprout_items[i]
		item["t"] = float(item["t"]) + delta
		var node: Node3D = item["node"]
		var t: float = float(item["t"])
		if t < 0.0:
			continue
		node.visible = true
		var grow: float = float(item["grow"])
		var hold_end: float = grow + float(item["hold"])
		var total: float = hold_end + float(item["fade"])
		if t >= total:
			node.queue_free()
			sprout_items.remove_at(i)
			continue
		var k := 1.0
		if t < grow:
			var g := t / grow
			k = 1.0 - pow(1.0 - g, 3.0)
		elif t > hold_end:
			k = 1.0 - (t - hold_end) / float(item["fade"])
		node.scale = Vector3(1.0, maxf(0.04, k), 1.0)


func _spawn_moon(pos: Vector3, color: Color, radius: float) -> void:
	var mat := _fx_mat(color, 0.55)
	var torus := TorusMesh.new()
	torus.inner_radius = radius * 0.58
	torus.outer_radius = radius * 0.66
	torus.rings = 32
	torus.ring_segments = 4
	_add_fx_mesh(torus, mat, Vector3(pos.x, 30.0, pos.z), 0.95, 0.5, 1.25)
	var orb_mat := _fx_mat(color, 0.55)
	var orb := SphereMesh.new()
	orb.radius = 8.0
	orb.height = 16.0
	orb.radial_segments = 8
	orb.rings = 4
	for i in range(5):
		var ang := TAU * float(i) / 5.0
		var at := pos + Vector3(cos(ang), 0, sin(ang)) * (radius * 0.50)
		at.y = 36.0 + float(i % 3) * 14.0
		_add_fx_mesh(orb, orb_mat, at, 0.95, 0.4, 1.1,
			Vector3(0, 30, 0), Vector3(0, 2, 0))


func _spawn_bubbles(pos: Vector3, color: Color, radius: float) -> void:
	var mat := _fx_mat(color, 0.50)
	var sphere: Mesh
	if fx_mesh_cache.has("fx_bubble"):
		sphere = fx_mesh_cache["fx_bubble"]
	else:
		var sm := SphereMesh.new()
		sm.radius = 10.0
		sm.height = 20.0
		sm.radial_segments = 10
		sm.rings = 5
		fx_mesh_cache["fx_bubble"] = sm
		sphere = sm
	for i in range(7):
		var ang := TAU * float(i) / 7.0
		var at := pos + Vector3(cos(ang), 0, sin(ang)) * (radius * 0.18 + float(i % 3) * 18.0)
		at.y = 16.0
		_add_fx_mesh(sphere, mat, at, 0.85, 0.5, 1.25,
			Vector3(0, 80 + float(i % 4) * 14, 0))


func _spawn_feathers(pos: Vector3, color: Color, radius: float) -> void:
	var mat := _fx_mat(color, 0.85)
	var mesh := BoxMesh.new()
	mesh.size = Vector3(5, 2, 26)
	for i in range(8):
		var ang := TAU * float(i) / 8.0
		var at := pos + Vector3(cos(ang), 0, sin(ang)) * (radius * 0.52)
		at.y = 36.0
		_add_fx_mesh(mesh, mat, at, 0.75, 0.5, 1.3,
			Vector3(0, 20, 0), Vector3(0, 7, 0), Vector3(0.4, ang, 0))


func _spawn_heart(pos: Vector3, color: Color) -> void:
	var mat := _fx_mat(Color(1.0, 0.55, 0.70), 0.92)
	var mesh := BoxMesh.new()
	mesh.size = Vector3(16, 16, 5)
	for i in range(2):
		_add_fx_mesh(mesh, mat, pos + Vector3(-7.0 + 14.0 * float(i), 42.0, 0.0),
			0.85, 0.4, 1.2, Vector3(0, 45, 0), Vector3(0, 2, 0), Vector3(0, 0, PI * 0.25))
	_spawn_roar(pos, color, 90.0)


func _spawn_roar(pos: Vector3, color: Color, radius: float) -> void:
	for i in range(3):
		var torus := _fx_mesh("fx_roar_%d_%d" % [int(radius), i], func():
			var t := TorusMesh.new()
			t.inner_radius = radius * (0.55 + 0.22 * float(i)) * 0.90
			t.outer_radius = radius * (0.55 + 0.22 * float(i))
			t.rings = 32
			t.ring_segments = 4
			return t)
		_add_fx_mesh(torus, _fx_mat(color, 0.55), Vector3(pos.x, 6.0, pos.z),
			0.55 + 0.15 * float(i), 0.55, 1.45)


func play_victory(base, color: Color) -> void:
	# 水晶破碎演出：大范围扩散环 + 多次爆点 + 方块碎块。
	var center := Vector3(base.pos.x, base.height * 0.45, base.pos.y)
	_spawn_ring(Vector3(base.pos.x, 6.0, base.pos.y), color, base.radius * 2.4, 1.0)
	_spawn_burst(center, Color(1, 1, 1), 0.6)
	_spawn_debris(center, color, 26)
	for i in range(6):
		var p := Vector3(base.pos.x + rng.randf_range(-90.0, 90.0),
			rng.randf_range(20.0, 110.0), base.pos.y + rng.randf_range(-90.0, 90.0))
		_spawn_burst(p, color, 0.45)


func _spawn_debris(pos: Vector3, color: Color, count: int) -> void:
	# 建筑倒塌：方块碎块四散、落地弹跳，纯表现不影响逻辑。
	var tint := Color(minf(1.0, color.r * 0.7 + 0.3), minf(1.0, color.g * 0.7 + 0.3),
		minf(1.0, color.b * 0.7 + 0.3), 0.95)
	var mat := _alpha_material(tint)
	var cube := _fx_mesh("fx_debris_cube", func():
		var b := BoxMesh.new()
		b.size = Vector3.ONE
		return b)
	for i in range(count):
		var node := MeshInstance3D.new()
		var sz := rng.randf_range(9.0, 20.0)
		node.scale = Vector3(sz, sz, sz)
		node.mesh = cube
		node.material_override = mat
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.position = pos + Vector3(rng.randf_range(-42, 42), rng.randf_range(-24, 42), rng.randf_range(-42, 42))
		add_child(node)
		debris_items.append({
			"node": node,
			"vel": Vector3(rng.randf_range(-160, 160), rng.randf_range(150, 340), rng.randf_range(-160, 160)),
			"spin": Vector3(rng.randf_range(-7, 7), rng.randf_range(-7, 7), rng.randf_range(-7, 7)),
			"t": 0.0,
			"life": rng.randf_range(0.75, 1.25),
		})


func _step_debris(delta: float) -> void:
	for i in range(debris_items.size() - 1, -1, -1):
		var item: Dictionary = debris_items[i]
		item["t"] = float(item["t"]) + delta
		var node: MeshInstance3D = item["node"]
		if float(item["t"]) >= float(item["life"]):
			node.queue_free()
			debris_items.remove_at(i)
			continue
		var vel: Vector3 = item["vel"]
		vel.y -= 900.0 * delta
		node.position += vel * delta
		if node.position.y < 5.0:
			node.position.y = 5.0
			vel.y = absf(vel.y) * 0.32
			vel.x *= 0.68
			vel.z *= 0.68
		item["vel"] = vel
		node.rotation += (item["spin"] as Vector3) * delta


func _step_fx(delta: float) -> void:
	for i in range(fx_items.size() - 1, -1, -1):
		var item: Dictionary = fx_items[i]
		item["t"] = float(item["t"]) + delta
		var k: float = float(item["t"]) / float(item["life"])
		var node: MeshInstance3D = item["node"]
		if k >= 1.0:
			node.visible = false
			node.mesh = null
			node.material_override = null
			fx_free.append(node)
			fx_items.remove_at(i)
			continue
		var s: float = lerp(float(item["start"]), float(item["end"]), k)
		node.scale = Vector3.ONE * s
		if item.has("vel"):
			node.position += (item["vel"] as Vector3) * delta
		if item.has("spin"):
			node.rotation += (item["spin"] as Vector3) * delta
		var m := node.material_override as StandardMaterial3D
		if m != null:
			m.albedo_color.a = float(item.get("base_a", 1.0)) * (1.0 - k)
