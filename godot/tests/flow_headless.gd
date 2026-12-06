extends SceneTree

# 首页 → 选人 → 开战 → 回首页 的状态机回归。
# 运行：godot --headless --path godot --script res://tests/flow_headless.gd

var main = null
var frame := 0
var failures: Array = []


func _init() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	frame += 1
	if frame == 3:
		if main.home == null:
			failures.append("启动后没有首页")
		else:
			if main.home.heroes.size() != 40:
				failures.append("首页英雄数量不是 40，实际 %d" % main.home.heroes.size())
			# 两排视口：默认最后一张在视口外，滚到底后完整可见，底部栏不动。
			if main.home.max_grid_scroll() <= 0.0:
				failures.append("40 人首页没有可滚动内容")
			var grid_vp: Rect2 = main.home._grid_rect()
			if grid_vp.encloses(main.home.card_rect(39)):
				failures.append("第 40 张卡默认就在两排视口内")
			main.home.set_grid_scroll(main.home.max_grid_scroll())
			if not grid_vp.encloses(main.home.card_rect(39)):
				failures.append("滚到底后第 40 张卡不可见")
			main.home.set_grid_scroll(0.0)
			# 网格内上滑应产生滚动，且松手不误触卡片。
			var gc: Vector2 = grid_vp.get_center()
			var step: float = main.home._grid_card_size().y + main.home._grid_gap()
			main.home._press(gc)
			main.home._drag_to(gc + Vector2(0, -50))
			var partial: float = main.home.grid_scroll
			if partial <= 1.0:
				failures.append("小幅拖动没有滚动")
			if absf(partial - roundf(partial / step) * step) < 2.0:
				failures.append("滚动仍按整排吸附")
			main.home._drag_to(gc + Vector2(0, -400))
			main.home._release(gc + Vector2(0, -400))
			if main.home.grid_scroll <= 1.0:
				failures.append("网格上滑没有滚动")
			main.home.set_grid_scroll(0.0)
			main.home._tap(main.home.card_rect(1).get_center())
			if not main.home.detail_open:
				failures.append("选中卡片后没有弹出人物介绍")
			# 4.14.1：弹窗更紧凑后，标题/技能/提示/按钮不得重叠；大招必须带冷却。
			var dr: Rect2 = main.home.detail_rect()
			var pr: Rect2 = main.home.detail_portrait_rect()
			if pr.end.x > main.home.detail_text_x():
				failures.append("详情头像压到正文")
			var last_row: Rect2 = main.home.detail_skill_rect(2)
			var tip: Rect2 = main.home.detail_tip_rect()
			var close_r: Rect2 = main.home.detail_close_rect()
			if last_row.end.y > tip.position.y:
				failures.append("详情技能行压到提示行")
			if tip.end.y > close_r.position.y:
				failures.append("详情提示行压到底部按钮")
			var ult_meta: String = main.home.detail_skill_meta[2].text
			if not ult_meta.contains("冷却"):
				failures.append("大招没有显示冷却：" + ult_meta)
			if not ult_meta.contains("2 级解锁"):
				failures.append("大招没有显示解锁等级：" + ult_meta)
			if dr.end.y > main.home._safe().end.y + 1.0:
				failures.append("详情弹窗超出安全区")
			# 详情页 3D 展示台：必须已构建、显示，并且可以被拖动旋转。
			if main.home.preview_stage == null:
				failures.append("详情页没有 3D 展示台")
			elif str(main.home.preview_stage.hero_id) != str(main.home.heroes[1].get("id", "")):
				failures.append("3D 展示台没有跟随选中英雄")
			elif not main.home.preview_stage.pivots.has("head"):
				failures.append("3D 展示台没有装配英雄部件")
			if main.home.preview_rect == null or not main.home.preview_rect.visible:
				failures.append("3D 展示台没有显示")
			var rot0: float = main.home.preview_stage.rot
			var pc: Vector2 = main.home.detail_portrait_rect().get_center()
			main.home._press(pc)
			main.home._drag_to(pc + Vector2(60, 0))
			main.home._release(pc + Vector2(60, 0))
			if absf(main.home.preview_stage.rot - rot0) < 0.05:
				failures.append("拖动没有旋转 3D 英雄")
	elif frame == 4:
		if main.home != null and main.home.detail_open:
			main.home._tap(main.home.detail_close_rect().get_center())
	elif frame == 6:
		if main.home != null:
			if main.home.preview_rect != null and main.home.preview_rect.visible:
				failures.append("关闭详情后 3D 展示台没有隐藏")
			if main.home.preview_stage != null 					and main.home.preview_stage.render_target_update_mode != SubViewport.UPDATE_DISABLED:
				failures.append("关闭详情后 3D 展示台没有停止更新")
			main.home._tap(main.home.challenge_rect().get_center())
	elif frame == 9:
		if main.home != null:
			main.home._tap(main.home.start_rect().get_center())
	elif frame == 12:
		if main.sim == null or not main.match_active:
			failures.append("点击开始后没有进入战斗")
		elif main.home != null:
			failures.append("进入战斗后首页没有清理")
		elif main.current_hero != "fox" or main.current_difficulty != 1:
			failures.append("选人/难度没有传进战斗：%s/%d" % [main.current_hero, main.current_difficulty])
		# 每个英雄都应该有独立的施法/命中/大招音色。
		for id in main.sim.defs_by_id.keys():
			for prefix in ["cast_", "hit_", "ult_"]:
				if not main.sfx._streams.has(prefix + id):
					failures.append("缺少音效 " + prefix + id)
			var audio: Dictionary = main.sfx.HERO_AUDIO.get(id, {})
			if float(audio.get("shoot", 0.0)) > 0.0 and not main.sfx._streams.has("shoot_" + id):
				failures.append("缺少普攻音效 shoot_" + id)
		_check_palette("3v3")
		_check_roster_art()
		_check_cast_actions()
		_check_base_clear("3v3")
		_check_scatter_height("3v3")
		_check_audio_assets()
		_check_river_buff_fx()
		if main.hud == null:
			failures.append("战斗 HUD 缺失")
		else:
			main.hud.press_skill(0, false)
			if bool(main.hud.skill_press_ok[0]) or float(main.hud.skill_reject_t[0]) <= 0.0:
				failures.append("技能拒绝反馈状态没有记录")
			main.hud.press_skill(0, true)
			if not bool(main.hud.skill_press_ok[0]):
				failures.append("技能可用高亮状态没有记录")
	elif frame == 66:
		# 4.67：headless 帧速快，触摸用例前清掉开场输入锁（真机上锁只持续 0.35 秒）。
		if main.input_hub != null:
			main.input_hub.input_lock_until_ms = 0
		if main.sim != null and main.sim.clock <= 0.0:
			failures.append("战斗没有推进时钟")
		main._toggle_pause()
		if main.hud == null or not main.hud.paused:
			failures.append("暂停没有生效")
	elif frame == 68:
		var ev := InputEventScreenTouch.new()
		ev.index = 0
		ev.pressed = true
		ev.position = main.hud.sound_rect().get_center()
		main.input_hub._handle_touch(ev)
		if main.sfx.enabled:
			failures.append("音效开关没有关闭声音")
		var sfx_bus := AudioServer.get_bus_index("SFX")
		if sfx_bus != -1 and not AudioServer.is_bus_mute(sfx_bus):
			failures.append("音效开关没有静音 3D 音频总线")
		main.input_hub._handle_touch(ev)
		if not main.sfx.enabled:
			failures.append("音效开关没有恢复声音")
		if sfx_bus != -1 and AudioServer.is_bus_mute(sfx_bus):
			failures.append("音效开关没有恢复 3D 音频总线")
		ev.position = main.hud.home_rect().get_center()
		main.input_hub._handle_touch(ev)
	elif frame == 72:
		if main.home == null:
			failures.append("回首页失败")
		if main.sim != null or main.hud != null:
			failures.append("回首页后战斗对象没有释放")
		if main.home != null:
			main.home._tap(main.home.mode5_rect().get_center())
	elif frame == 74:
		if main.home == null:
			failures.append("切换 5v5 后首页消失")
		else:
			if not main.home.mode_5v5:
				failures.append("5v5 模式没有切换")
			if main.home.heroes.size() != 40:
				failures.append("5v5 首页英雄数量不是 40，实际 %d" % main.home.heroes.size())
			if main.home.max_grid_scroll() <= 0.0:
				failures.append("5v5 首页没有可滚动内容")
			main.home._tap(main.home.start_rect().get_center())
	elif frame == 78:
		if main.sim == null or not main.match_active:
			failures.append("5v5 没有进入战斗")
		elif not main.sim.five_v_five:
			failures.append("5v5 标记没有传入战斗")
		elif main.sim.heroes.size() != 10:
			failures.append("5v5 战斗英雄数量不是 10")
		_check_palette("5v5")
		_check_base_clear("5v5")
		if failures.is_empty():
			print("FLOW_OK home->battle->home->5v5")
		else:
			for f in failures:
				print("FLOW_FAIL " + f)
		quit(0 if failures.is_empty() else 1)
	return false


func _check_river_buff_fx() -> void:
	# 4.42.2/4.43：河道灵兽增益随身特效——懒创建、各自独立显示、不连带巨兽金环，
	# 计时清零后隐藏；每英雄特效网格数受控（水环 2 + 水泡 4 + 火环 1 + 火舌 3 = 10）。
	if main.sim == null or main.view == null:
		failures.append("河道增益特效检查时没有战斗")
		return
	var h = main.sim.player
	var item = main.view.hero_nodes.get(h.uid)
	if item == null:
		main.view._sync_units(0.016)
		item = main.view.hero_nodes.get(h.uid)
	if item == null:
		failures.append("河道增益特效：玩家英雄节点缺失")
		return
	var team := int(h.team)
	main.sim.team_buff_t[team] = 0.0
	main.sim.tide_buff_t[team] = 0.0
	main.sim.flame_buff_t[team] = 0.0
	main.view._sync_hero(h, 0.016)
	if item.has("tide_fx") or item.has("flame_fx"):
		failures.append("没有增益时不应预创建河道特效节点")
	main.sim.tide_buff_t[team] = 60.0
	main.view._sync_hero(h, 0.016)
	var tide = item.get("tide_fx")
	var flame = item.get("flame_fx")
	var aura = item.get("aura")
	if tide == null or flame == null or aura == null:
		failures.append("河道增益特效节点缺失")
		return
	if not (tide as Node3D).visible or (flame as Node3D).visible or (aura as Node3D).visible:
		failures.append("沧海守护特效显示状态不对")
	main.sim.tide_buff_t[team] = 0.0
	main.sim.flame_buff_t[team] = 60.0
	main.view._sync_hero(h, 0.016)
	if (tide as Node3D).visible or not (flame as Node3D).visible:
		failures.append("炎龙之力特效显示状态不对")
	if (aura as Node3D).visible:
		failures.append("巨兽光环与河道增益混在一起显示")
	var fx_meshes := 0
	for group in [tide, flame]:
		for child in (group as Node3D).get_children():
			if child is MeshInstance3D:
				fx_meshes += 1
	if fx_meshes > 10:
		failures.append("河道增益特效网格过多：%d（应 ≤10）" % fx_meshes)
	main.sim.flame_buff_t[team] = 0.0
	main.view._sync_hero(h, 0.016)
	if (tide as Node3D).visible or (flame as Node3D).visible:
		failures.append("河道增益结束后特效没有消失")
	print("BUFF_FX_OK lazy/tide/flame/giant_distinct/mesh<=10")


func _check_audio_assets() -> void:
	# 4.21/4.42：60 个音频资产 + SFX/BGM 总线 + 视图音频池。
	var ids: Array = main.sim.defs_by_id.keys() if main.sim != null else []
	for id in ids:
		for kind in ["atk", "ult"]:
			var path := "res://assets/audio/%s/%s_%s.wav" % [kind, kind, id]
			if not ResourceLoader.exists(path):
				failures.append("缺少音频资产 " + path)
	if AudioServer.get_bus_index("SFX") == -1 or AudioServer.get_bus_index("BGM") == -1:
		failures.append("缺少 SFX/BGM 音频总线")
	if main.view == null:
		failures.append("音频检查时没有视图")
		return
	# 4.52：普攻音与大招语音均为全部英雄覆盖（4.71 起 40 位）。
	if main.view.audio_atk.size() != 40 or main.view.audio_ult.size() != 40:
		failures.append("视图音频池未加载完整：atk=%d ult=%d" % [
			main.view.audio_atk.size(), main.view.audio_ult.size()])
	if main.view.audio_pool.is_empty():
		failures.append("视图没有 3D 音频播放器")
	# 台词 manifest：40 条（4.71 新 5 条为 mmx 真语音）、男女 21/19、音色不重复。
	var mpath := "res://assets/audio/ult/manifest.json"
	if not FileAccess.file_exists(mpath):
		failures.append("缺少 ult/manifest.json")
	else:
		var mdata = JSON.parse_string(FileAccess.get_file_as_string(mpath))
		if typeof(mdata) != TYPE_DICTIONARY or not mdata.has("lines"):
			failures.append("ult/manifest.json 解析失败")
		else:
			var lines: Array = mdata["lines"]
			if lines.size() != 40:
				failures.append("台词 manifest 不是 40 条：%d" % lines.size())
			var genders := {"boy": 0, "girl": 0}
			var voices: Dictionary = {}
			for e in lines:
				var g := str(e.get("gender", ""))
				if genders.has(g):
					genders[g] += 1
				else:
					failures.append("台词缺少性别：" + str(e.get("hero", "")))
				if float(e.get("lead", 1.0)) > 0.05:
					failures.append("台词首静音过长：" + str(e.get("hero", "")))
				var v := str(e.get("voice", ""))
				if voices.has(v):
					failures.append("台词音色重复：" + v)
				voices[v] = true
			if genders["boy"] != 19 or genders["girl"] != 21:
				failures.append("台词男女数量不是 19/21：%d/%d" % [genders["boy"], genders["girl"]])
	if main.view.voice_pool.size() != 4:
		failures.append("台词播放器池不是 4 个：%d" % main.view.voice_pool.size())
	else:
		for v in main.view.voice_pool:
			if absf(float(v.attenuation_filter_db)) > 0.01:
				failures.append("台词播放器没有关闭低通滤波")
				break
	# 台词不许被 6 条更近的普攻请求按距离挤掉。
	var voice = main.view.audio_ult.get("tiger")
	if voice != null and not main.view.voice_pool.is_empty() and main.sim != null:
		main.view.audio_queue.clear()
		main.view.audio_queue.append({"stream": voice,
			"pos": Vector3(main.sim.player.pos.x, 34.0, main.sim.player.pos.y + 600.0),
			"pitch": 1.0, "volume": -1.0, "voice": true})
		for i in range(6):
			var st = main.view.audio_atk.get("fox")
			if st == null:
				break
			main.view.audio_queue.append({"stream": st,
				"pos": Vector3(main.sim.player.pos.x, 24.0, main.sim.player.pos.y + float(i + 1) * 10.0),
				"pitch": 1.0, "volume": -9.0})
		main.view._flush_audio()
		var got_voice := false
		for v in main.view.voice_pool:
			if v.stream == voice:
				got_voice = true
				break
		if not got_voice:
			failures.append("台词被 6 条更近的普攻请求挤掉")
		if main.view.bgm_duck_t <= 0.0:
			failures.append("近距台词没有压低 BGM")


func _check_base_clear(tag: String) -> void:
	# 4.22：水晶前后不许有树/石头遮挡（树 600+半径，石头 400+半径）。
	if main.view == null or main.sim == null:
		failures.append(tag + " 基地植被检查时没有视图")
		return
	var bases: Array = []
	for u in main.sim.units:
		if u.kind == main.sim.BASE:
			bases.append(u)
	for key in main.view.scatter_spots.keys():
		var margin := 400.0
		for p in main.view.scatter_spots[key]:
			for b in bases:
				if Vector2(p.x, p.z).distance_to(b.pos) < margin + b.radius - 0.5:
					failures.append("%s %s 压到基地：%s" % [tag, str(key), str(p)])
					return


func _check_roster_art() -> void:
	# 40 位英雄的模型部件 / 头像 / 大招图标都能生成，调色板 ≤64。
	if main.sim == null or main.view == null:
		failures.append("阵容检查时没有战斗视图")
		return
	var BlockModels = load("res://scripts/art/block_models.gd")
	var Portraits = load("res://scripts/art/hero_portraits.gd")
	var Icons = load("res://scripts/art/pixel_icons.gd")
	var atlas = main.view.atlas
	var portraits = Portraits.new()
	var icons = Icons.new()
	var ids: Array = main.sim.defs_by_id.keys()
	if ids.size() != 40:
		failures.append("英雄定义不是 40 位：%d" % ids.size())
	var checked := 0
	for id in ids:
		var d: Dictionary = main.sim.defs_by_id[id]
		var fur: Color = Color.from_string(str(d.get("fur", "#ffffff")), Color.WHITE)
		var cream: Color = Color.from_string(str(d.get("cream", "#ffffff")), Color.WHITE)
		var dark: Color = Color.from_string(str(d.get("dark", "#000000")), Color.BLACK)
		var accent: Color = Color.from_string(str(d.get("accent", "#ffffff")), Color.WHITE)
		var pants := str(d.get("pants", "navy"))
		var skills: Array = d.get("skills", [])
		if skills.size() != 3:
			failures.append(str(id) + " 技能不是 3 条")
		for sk in skills:
			if str(sk.get("name", "")) == "" or str(sk.get("kind", "")) == "":
				failures.append(str(id) + " 技能缺名称/类型")
		# 4.53 职业规则：远程职业（射手/法师/辅助）持有自中心攻击/控场技能时，
		# 必须配位移手段进场（dash/backstep/blink/leap，或带 dash_dist 前冲的 vanish）。
		if str(d.get("role", "")) in ["射手", "法师", "辅助"]:
			var self_attack := false
			var can_engage := false
			for sk2 in skills:
				var kind2 := str(sk2.get("kind", ""))
				if kind2 in ["aoe", "radial", "spin", "taunt", "fear"]:
					self_attack = true
				if kind2 in ["dash", "backstep", "blink", "leap"]:
					can_engage = true
				if kind2 == "vanish" and float(sk2.get("dash_dist", 0.0)) > 0.0:
					can_engage = true
			if self_attack and not can_engage:
				failures.append(str(id) + " 有自中心技能却没有位移进场")
		var parts = BlockModels.hero_parts(str(id), atlas, fur, cream, dark, accent, pants)
		# 4.72 结构连通性：所有部件必须连在躯干主簇上（特意悬空的装饰标 float 豁免）。
		for fl in BlockModels.floating_issues(str(id), fur, cream, dark, accent, pants):
			failures.append(str(fl))
		for part in parts["mesh"].keys():
			var mesh = parts["mesh"][part]
			var palette: PackedColorArray = mesh.get_meta("palette", PackedColorArray())
			if palette.size() > 64:
				failures.append("%s/%s 调色板 %d 超过 64" % [id, part, palette.size()])
			if int(mesh.get_meta("palette_overflow", 0)) > 0:
				failures.append("%s/%s 调色板溢出" % [id, part])
		if not main.view.HERO_DESIGN_H.has(str(id)):
			failures.append(str(id) + " 缺少设计身高")
		# 视觉身高守卫：装配后的包围盒（身体 + 各枢轴抬升）× height / 设计身高。
		# 新模型加高脖子/冠羽时必须同步改 HERO_DESIGN_H 或 height，避免二次放大。
		var top := 0.0
		var pivots: Dictionary = parts["pivots"]
		for part_key in parts["mesh"].keys():
			var pm: ArrayMesh = parts["mesh"][part_key]
			var lift := 0.0
			if str(part_key) != "body":
				var pv: Vector3 = pivots.get(part_key, Vector3.ZERO)
				lift = pv.y
			top = maxf(top, pm.get_aabb().end.y + lift)
		# 头身相连守卫：body（含脖子）顶端必须接住头底，否则首页详情 3D 展示台
		# 近距离会从头身之间透出背景（4.33.1 修过狐狸/兔子/青蛙/小鹿）。
		var head_bottom: float = (parts["mesh"]["head"] as ArrayMesh).get_aabb().position.y \
			+ (pivots["head"] as Vector3).y
		var body_top: float = (parts["mesh"]["body"] as ArrayMesh).get_aabb().end.y
		if body_top < head_bottom - 0.5:
			failures.append("%s 头身断开：body 顶 %.1f < 头底 %.1f" % [id, body_top, head_bottom])
		var design := float(main.view.HERO_DESIGN_H.get(str(id), 76.0))
		var visual := top * float(d.get("height", 0)) / design
		var limits := {
			"坦克": Vector2(72.0, 110.0), "战士": Vector2(65.0, 96.0),
			"法师": Vector2(55.0, 90.0), "辅助": Vector2(55.0, 108.0),
			"射手": Vector2(50.0, 82.0), "刺客": Vector2(55.0, 82.0),
		}
		var lim: Vector2 = limits.get(str(d.get("role", "")), Vector2(50.0, 110.0))
		if visual < lim.x or visual > lim.y:
			failures.append("%s 视觉身高 %.1f 超出 %s 档 %.0f–%.0f（模型 %.1f）" % [
				id, visual, str(d.get("role", "")), lim.x, lim.y, top])
		if portraits.portrait(str(id), fur, cream, dark, accent) == null:
			failures.append(str(id) + " 头像生成失败")
		if icons.ult_icon(str(id)) == null:
			failures.append(str(id) + " 大招图标生成失败")
		checked += 1
	if checked == 40:
		print("ROSTER_OK art=40 audio=40")


func _check_cast_actions() -> void:
	# 30 人 × 3 技能都要映射到一个全身释放动作；大招不允许 none。
	if main.view == null or main.sim == null:
		failures.append("施法动作检查时没有战斗视图")
		return
	var seen: Dictionary = {}
	for id in main.sim.defs_by_id.keys():
		var d: Dictionary = main.sim.defs_by_id[id]
		var skills: Array = d.get("skills", [])
		for i in range(skills.size()):
			var kind := str(skills[i].get("kind", ""))
			var act := str(main.view.cast_action_for(str(id), i, kind))
			if not main.view.CAST_ACTIONS.has(act):
				failures.append("%s 技能%d 动作无效：%s" % [id, i, act])
			if i == 2 and act == "none":
				failures.append(str(id) + " 大招没有释放动作")
			seen[act] = true
	if not seen.has("spin"):
		failures.append("没有旋转类施法动作")
	print("CAST_OK actions=%d" % seen.size())


func _check_scatter_height(tag: String) -> void:
	# 4.47 灌木为主 / 4.55 回加少量细高树：灌木 AABB 高 × 最大实例缩放（1.31）必须
	# < 48（低于小兵 56）；细高树（tall_tree_）高 × 1.16 必须 < 160、冠窄不压兵线，
	# 且旧大树模型（tree_）不允许复活。
	var checked := 0
	var tall_trees := 0
	if main.view != null:
		for key in main.view.model_cache:
			var mesh = main.view.model_cache[key]
			if str(key).begins_with("tree_"):
				failures.append("%s 场景仍生成了大树模型 %s" % [tag, key])
			if str(key).begins_with("tall_tree_") and mesh is ArrayMesh:
				tall_trees += 1
				var th: float = (mesh as ArrayMesh).get_aabb().size.y * 1.16
				if th > 160.0:
					failures.append("%s 细高树过高 %.1f（应 <160）" % [tag, th])
			if str(key).begins_with("bush_") and mesh is ArrayMesh:
				checked += 1
				var h: float = (mesh as ArrayMesh).get_aabb().size.y * 1.31
				if h > 48.0:
					failures.append("%s 灌木过高 %.1f（应 <48）" % [tag, h])
	if checked < 3:
		failures.append("%s 灌木模型过少 %d" % [tag, checked])
	if tall_trees > 2:
		failures.append("%s 细高树模型种类过多 %d（应 ≤2）" % [tag, tall_trees])


func _check_palette(tag: String) -> void:
	# 调色板纪律：每个模型 ≤64 色，且不允许溢出（溢出说明配色被压近似色）。
	if main.view == null:
		failures.append("%s 调色板检查时没有视图" % tag)
		return
	var checked := 0
	for key in main.view.model_cache:
		var mesh = main.view.model_cache[key]
		if not (mesh is ArrayMesh):
			continue
		var palette: PackedColorArray = mesh.get_meta("palette", PackedColorArray())
		if palette.size() > 64:
			failures.append("%s 模型 %s 调色板 %d 超过 64" % [tag, key, palette.size()])
		if int(mesh.get_meta("palette_overflow", 0)) > 0:
			failures.append("%s 模型 %s 调色板溢出 %d 次" % [tag, key, int(mesh.get_meta("palette_overflow", 0))])
		checked += 1
	if checked < 15:
		failures.append("%s 调色板检查模型过少 %d" % [tag, checked])
