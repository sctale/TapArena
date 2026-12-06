extends Node3D

# 入口状态机：首页选人 → 战斗 → 暂停/结算 → 回首页。
const BattleSimScript = preload("res://scripts/core/battle_sim.gd")
const BattleViewScript = preload("res://scripts/view/battle_view.gd")
const CameraRigScript = preload("res://scripts/view/camera_rig.gd")
const HudScript = preload("res://scripts/ui/hud.gd")
const InputHubScript = preload("res://scripts/ui/input_hub.gd")
const HomeScript = preload("res://scripts/ui/home.gd")
const SfxScript = preload("res://scripts/core/sfx.gd")

const SIM_DT := 1.0 / 60.0

var sim = null
var view = null
var cam = null
var hud = null
var input_hub = null
var home = null
var sfx = null
var match_active := false

var paused := false
var hitstop_until_ms := 0
var current_hero := "tiger"
var current_difficulty := 0
var current_seed := 20261107
var current_mode_5v5 := false
var fps_start_ms := 0
# 4.43 性能探针：--perf 时 HUD 显示 + 每 5 秒 logcat 输出；帧时采样窗口用于 p95。
var perf_on := false
var perf_text := ""
var perf_push_ms := 0
var frame_ms_samples: Array = []
var last_p95_ms := 0.0
var perf_draws := 0
var fps_frames := 0
var last_back_ms := 0
var sim_us_total := 0
var sim_frames := 0
var sim_acc := 0.0
var camera_follow := true
# 4.61 死亡观战：当前镜头跟随的队友 uid（-1 = 未观战）。
var spectate_uid := -1
# 4.68：死亡后镜头先在死亡点停留 1 秒展示被击败，再切到队友视角。
var death_hold_until_ms := 0
var was_alive := true
var auto_run := false
var walk_debug := Vector2.ZERO
var dash_auto := false
var cinematic := false
var cinematic_until_ms := 0
var cinematic_flash_until_ms := 0


func _ready() -> void:
	# 4.43 温控：菜单/暂停/结算 30 帧，战斗再提到 60；不在 Android 上强制 3D 原生分辨率。
	Engine.max_fps = 30
	DisplayServer.window_set_title("萌兽峡谷 TapArena · Godot")
	if OS.get_name() == "Android":
		# 固定 0.9：像素块边缘仍清晰，3D 像素数 -19%；UI/字体仍按 1920 canvas 原生渲染。
		get_viewport().scaling_3d_scale = 0.9
	var win := get_window()
	if win.has_signal("go_back_requested"):
		win.go_back_requested.connect(_on_go_back_requested)
	fps_start_ms = Time.get_ticks_msec()

	sfx = SfxScript.new()
	sfx.name = "Sfx"
	add_child(sfx)

	var args := OS.get_cmdline_user_args()
	# 调试：--hero=frog 指定英雄，便于逐个检查技能特效。
	for a in args:
		if str(a).begins_with("--hero="):
			current_hero = str(a).substr(7)
		elif str(a) == "--mode=5v5":
			current_mode_5v5 = true
		elif str(a).begins_with("--difficulty="):
			current_difficulty = clampi(int(str(a).substr(13)), 0, 1)
	perf_on = "--perf" in args
	for a in args:
		if str(a).begins_with("--scale3d="):
			get_viewport().scaling_3d_scale = clampf(float(str(a).substr(10)), 0.5, 1.0)
	if "--skip-home" in args or "--top" in args or "--no-hud" in args:
		_start_match(current_hero, current_difficulty, current_seed, current_mode_5v5)
	else:
		_show_home()


func _clear_scene() -> void:
	for child in get_children():
		if child == sfx:
			continue
		remove_child(child)
		child.queue_free()
	sim = null
	view = null
	cam = null
	hud = null
	input_hub = null
	home = null


func _show_home() -> void:
	_clear_scene()
	Engine.max_fps = 30
	match_active = false
	cinematic = false
	paused = false
	Engine.time_scale = 1.0
	hitstop_until_ms = 0
	sim_acc = 0.0
	home = HomeScript.new()
	add_child(home)
	home.mode_5v5 = current_mode_5v5
	home._apply_mode()
	home.difficulty = current_difficulty
	for i in range(home.heroes.size()):
		if str(home.heroes[i].get("id", "")) == current_hero:
			home.sel_index = i
			break
	home._refresh_labels()
	home.start_requested.connect(_on_home_start)
	home.ui_click.connect(_on_ui_click)


func _on_home_start(hero_id: String, difficulty: int, mode_5v5: bool) -> void:
	_start_match(hero_id, difficulty, int(Time.get_ticks_msec() % 1000000), mode_5v5)


func _on_ui_click() -> void:
	if sfx != null:
		sfx.play("click")


func _start_match(hero_id: String, difficulty: int, seed_value: int, mode_5v5 := false) -> void:
	current_hero = hero_id
	current_difficulty = difficulty
	current_seed = seed_value
	current_mode_5v5 = mode_5v5

	_clear_scene()

	Engine.time_scale = 1.0
	paused = false
	cinematic = false
	hitstop_until_ms = 0
	spectate_uid = -1
	death_hold_until_ms = 0
	was_alive = true
	sim_acc = 0.0
	match_active = true
	Engine.max_fps = 60

	sim = BattleSimScript.new()
	sim.setup(hero_id, difficulty, seed_value, mode_5v5)

	view = BattleViewScript.new()
	view.process_priority = 0
	add_child(view)
	view.attach(sim)
	if sfx != null:
		view.set_audio_enabled(sfx.enabled)

	cam = CameraRigScript.new()
	add_child(cam)
	cam.set_target(Vector3(sim.player.pos.x, 0, sim.player.pos.y))
	cam.snap()

	# 调试：`-- --look-base` 把镜头固定在蓝方基地，用于核对素材颜色。
	camera_follow = true
	auto_run = "--auto-run" in OS.get_cmdline_user_args()
	# 调试：`--walk=up|down|left|right|up-right|down-left...` 按固定方向走，用于核对朝向。
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--walk="):
			match str(a).substr(7):
				"up": walk_debug = Vector2(0, -1)
				"down": walk_debug = Vector2(0, 1)
				"left": walk_debug = Vector2(-1, 0)
				"right": walk_debug = Vector2(1, 0)
				"up-right": walk_debug = Vector2(1, -1)
				"up-left": walk_debug = Vector2(-1, -1)
				"down-right": walk_debug = Vector2(1, 1)
				"down-left": walk_debug = Vector2(-1, 1)
			walk_debug = walk_debug.normalized()
	# 调试：移动中不断放 1 技能，检查位移手感和镜头跟随。
	dash_auto = "--dash" in OS.get_cmdline_user_args()
	if "--look-base" in OS.get_cmdline_user_args():
		camera_follow = false
		cam.set_target(Vector3(230, 0, 800))
		cam.snap()
	if "--look-red" in OS.get_cmdline_user_args():
		camera_follow = false
		cam.set_target(Vector3(2770, 0, 800))
		cam.snap()
	if "--look-lane" in OS.get_cmdline_user_args():
		camera_follow = false
		cam.set_target(Vector3(700, 0, 800))
		cam.snap()
	if "--look-tower" in OS.get_cmdline_user_args():
		camera_follow = false
		cam.set_target(Vector3(1900, 0, 800))
		cam.snap()
	# 调试：--look-at=540,3060 对准任意地图坐标，用于 5v5 基地/河道近景核对。
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--look-at="):
			var parts: PackedStringArray = str(a).substr(10).split(",")
			if parts.size() == 2:
				camera_follow = false
				cam.set_target(Vector3(float(parts[0]), 0.0, float(parts[1])))
				cam.snap()
	# 调试：把玩家放到蓝方内塔后方，检查建筑半透明。
	if "--behind" in OS.get_cmdline_user_args():
		sim.player.pos = Vector2(700, 650)
		sim.player.prev_pos = sim.player.pos
		camera_follow = false
		cam.set_target(Vector3(730, 0, 720))
		cam.snap()
	# 调试：直接触发 3 分钟峡谷巨兽，检查模型与推进。
	# 放在 HUD/相机信号连接之后，这样巨兽播报、震屏与变形都能一起验收。
	# 调试：直接升到 2 级并释放大招，检查冷却显示。
	# 调试：--buff 给自己加满巨兽增益，检查英雄随身光环。
	if "--buff" in OS.get_cmdline_user_args():
		sim.team_buff_t[sim.player.team] = 99.0
	# 调试：--tide-buff / --flame-buff 直接挂河道灵兽增益，检查随身特效。
	if "--tide-buff" in OS.get_cmdline_user_args():
		sim.tide_buff_t[int(sim.player.team)] = 99.0
	if "--flame-buff" in OS.get_cmdline_user_args():
		sim.flame_buff_t[int(sim.player.team)] = 99.0
	# 调试：--status-fx 一次挂齐护盾/猎杀标记/慢半拍，核对持续状态随身表现（4.73）。
	if "--status-fx" in OS.get_cmdline_user_args():
		sim.player.shield = sim.player.max_hp * 0.12
		sim.player.shield_t = 9.0
		sim.player.delay_t = 9.0
		for h in sim.heroes:
			if h.team != sim.player.team:
				h.pos = sim.player.pos + Vector2(120, 30)
				h.prev_pos = h.pos
				h.mark_t = 9.0
				break
	if "--ult" in OS.get_cmdline_user_args():
		sim.player.level = 2
		sim.player.xp = sim.xp_to_level2
		sim.try_cast(sim.player, 2)
	# 调试：--skill=1 直接释放指定小技能，配合 --hero= 逐条看施法动作。
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--skill="):
			sim.player.level = 2
			sim.player.xp = sim.xp_to_level2
			sim.try_cast(sim.player, clampi(int(str(a).substr(8)), 0, 2))
	# 调试：--dead 直接击杀玩家并拉到 9 秒复活，用于核对复活倒计时面板。
	if "--dead" in OS.get_cmdline_user_args() and sim.player != null:
		var dead_foe = null
		for u in sim.heroes:
			if u.team != sim.player.team:
				dead_foe = u
				break
		sim.kill(sim.player, dead_foe)
		sim.player.respawn_t = 9.0
	# 调试：`--lv=3` 直接升到指定等级，经验条停在该级中段，用于核对 HUD 与成长。
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--lv="):
			var want_lv := clampi(int(str(a).substr(5)), 1, sim.level_cap)
			if want_lv >= 2:
				var target_xp: float = float(sim.xp_levels[sim.xp_levels.size() - 1])
				if want_lv < sim.level_cap:
					var lo: float = float(sim.xp_levels[want_lv - 2])
					var hi: float = float(sim.xp_levels[want_lv - 1])
					target_xp = (lo + hi) * 0.5
				sim.add_xp(sim.player, maxf(0.1, target_xp - sim.player.xp))
	# 调试：--fx=<style> 直接播放指定特效（不带值则用玩家大招），用于逐个核对演出。
	var fx_style := ""
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--fx="):
			fx_style = str(a).substr(5)
	if "--fx" in OS.get_cmdline_user_args() or fx_style != "":
		if fx_style == "":
			var s: Dictionary = sim.player.skills[2]
			fx_style = str(s.get("fx", ""))
		view._spawn_style(fx_style, Vector3(sim.player.pos.x, 0.0, sim.player.pos.y),
			sim.player.accent, 180.0)
	if "--top" in OS.get_cmdline_user_args():
		camera_follow = false
		cam.frozen = true
		cam.fov = 58.0
		var cx: float = sim.map_w * 0.5
		var cz: float = sim.map_h * 0.5
		if sim.five_v_five:
			# 5v5 用正俯视核对对角三路与河道；3v3 保持原来的斜俯视。
			cam.position = Vector3(cx, maxf(3000.0, sim.map_h * 1.35), cz + 1.0)
			cam.look_at(Vector3(cx, 0, cz), Vector3(0, 0, -1))
		else:
			cam.position = Vector3(1500, 1450, 2500)
			cam.look_at(Vector3(1500, 0, 820), Vector3.UP)
	# 调试：拆掉双方外塔，检查废墟模型。
	if "--ruins" in OS.get_cmdline_user_args():
		sim.deal_damage(sim.towers_blue[0], 99999.0, sim.player)
		sim.deal_damage(sim.towers_red[0], 99999.0, sim.player)
		if "--top" not in OS.get_cmdline_user_args():
			camera_follow = false
			cam.set_target(Vector3(1180, 0, 800))
			cam.snap()

	hud = HudScript.new()
	hud.process_priority = 10
	add_child(hud)
	hud.attach(sim, cam)
	hud.paused = false
	if "--no-hud" in OS.get_cmdline_user_args():
		hud.visible = false

	input_hub = InputHubScript.new()
	input_hub.process_priority = -10
	add_child(input_hub)
	input_hub.attach(sim, hud)
	input_hub.pause_toggle.connect(_toggle_pause)
	input_hub.restart_requested.connect(_restart)
	input_hub.home_requested.connect(_show_home)
	input_hub.sound_toggle.connect(_toggle_sound)
	hud.sound_on = sfx.enabled if sfx != null else true

	sim.fx.connect(_on_fx)
	sim.sfx.connect(_on_sfx)
	sim.hitstop.connect(_on_hitstop)
	sim.match_ended.connect(_on_match_ended)
	sim.banner.connect(_on_banner)

	# 调试：直接触发峡谷巨兽（5v5 为 4:00，3v3 为 3:00），检查模型与推进。
	if "--boss" in OS.get_cmdline_user_args():
		sim.clock = sim.boss_time - 0.1
		sim.step(0.2)
		for i in range(60):
			sim.step(1.0 / 60.0)
	# 调试：直接生成一只叶灵在身边，检查模型与回血光环。
	if "--support" in OS.get_cmdline_user_args():
		sim.spawn_support_entity(sim.BLUE, 1, sim.player.pos + Vector2(85, 0))
	# 调试：直接苏醒 5v5 河道灵兽（--river），玩家拉到旁边看模型/范围技能与小地图标记。
	if "--river" in OS.get_cmdline_user_args():
		sim.clock = float(sim.river_boss_cfg.get("spawn_at", 90.0)) - 0.1
		sim.step(0.2)
		if not sim.river_bosses.is_empty():
			var rb0 = sim.river_bosses[0]
			# --river=flame / --river=tide 指定就近观察哪一只（默认玄龟）。
			for a in OS.get_cmdline_user_args():
				if str(a).begins_with("--river="):
					var want := str(a).substr(8)
					for rb in sim.river_bosses:
						if str(rb.jungle_kind) == want:
							rb0 = rb
			rb0.cds[0] = minf(float(rb0.cds[0]), 0.4)
			sim.player.pos = rb0.pos + Vector2(150, 0)
			sim.player.prev_pos = sim.player.pos
			if "--top" not in OS.get_cmdline_user_args():
				camera_follow = false
				cam.set_target(Vector3(rb0.pos.x, 0, rb0.pos.y))
				cam.snap()
	# 调试：击杀玄龟看全队护盾与播报（--river-kill，隐含 --river）。
	if "--river-kill" in OS.get_cmdline_user_args():
		if "--river" not in OS.get_cmdline_user_args():
			sim.clock = float(sim.river_boss_cfg.get("spawn_at", 90.0)) - 0.1
			sim.step(0.2)
		if not sim.river_bosses.is_empty():
			var rb1 = sim.river_bosses[0]
			rb1.invuln_t = 0.0
			sim.deal_damage(rb1, 99999.0, sim.player)
			camera_follow = false
			cam.set_target(Vector3(sim.player.pos.x, 0, sim.player.pos.y))
			cam.snap()
	# 调试：直接看巨兽第二形态（翅膀 + 陨石/旋风），不用等它先被打倒一次。
	if "--boss-fly" in OS.get_cmdline_user_args():
		sim.clock = sim.boss_time - 0.1
		sim.step(0.2)
		if sim.boss != null:
			sim.boss.boss_phase = 2
			sim.boss.boss_flying = true
			sim.boss.cds = [0.5, 2.0, 6.0]
		if sim.boss != null:
			camera_follow = false
			cam.set_target(Vector3(sim.boss.pos.x + 120.0, 0, sim.boss.pos.y))
			cam.snap()

	# 开发用：直接查看暂停/结算界面。
	if "--pause" in OS.get_cmdline_user_args():
		_toggle_pause()
	var rargs := OS.get_cmdline_user_args()
	if "--result" in rargs or "--result-red" in rargs or "--result-draw" in rargs:
		if "--result-demo" in rargs:
			# 结算排版压测：填入 4–5 位输出与不同等级，验证十行数字不会被批上限截断。
			for i in range(sim.heroes.size()):
				var u = sim.heroes[i]
				u.kills = 3 + i % 5
				u.deaths = 1 + i % 4
				u.level = 2 + i % 4
				u.damage_dealt = 12345.0 + float(i) * 789.0
		# --result 蓝方胜；--result-red 红方胜；--result-draw 平局（核对三种结算标题）。
		if "--result-score" in rargs:
			# 端到端：直接把时钟推到上限触发真实的综合评分判定（含评分构成行）。
			sim.clock = sim.match_cap - 0.01
			sim.step(0.02)
		elif "--result-draw" in rargs:
			sim.end_match(-1, "时间到 · 综合评分持平（50:50）")
		else:
			sim.end_match(sim.RED if "--result-red" in rargs else sim.BLUE, "调试结算")
	# 调试：--multikill-demo 播放一次"三连击破"大字，核对 HUD 样式与音效。
	if "--multikill-demo" in OS.get_cmdline_user_args():
		get_tree().create_timer(0.8).timeout.connect(func():
			if sim != null and sim.player != null:
				sim.multikill.emit(sim.player.uid, 3)
				sim.sfx.emit("multikill_3", sim.player.pos))
	# 开发用：直接摧毁红方水晶，检查结束动画与结算页。
	var vargs := OS.get_cmdline_user_args()
	if "--victory" in vargs or "--victory-minion" in vargs:
		for t in sim.towers_red:
			t.hp = 0.0
		var killer = sim.player
		if "--victory-minion" in vargs:
			sim.spawn_wave(sim.BLUE)
			if not sim.minions.is_empty():
				killer = sim.minions[0]
		sim.deal_damage(sim.base_red, 99999.0, killer)
		sim.step(0.016)
		hud.queue_redraw()

	if OS.is_debug_build():
		print("[MATCH] hero=%s difficulty=%d seed=%d mode=%s" % [hero_id, difficulty, seed_value, "5v5" if mode_5v5 else "3v3"])


func _p95_ms(samples: Array) -> float:
	if samples.is_empty():
		return 0.0
	var sorted: Array = samples.duplicate()
	sorted.sort()
	return float(sorted[clampi(int(ceil(float(sorted.size()) * 0.95)) - 1, 0, sorted.size() - 1)])


func _process(delta: float) -> void:
	if sim == null:
		return

	fps_frames += 1
	var now_ms := Time.get_ticks_msec()
	if not paused and not sim.over:
		frame_ms_samples.append(delta * 1000.0)
		if frame_ms_samples.size() > 240:
			frame_ms_samples.pop_front()
	if sim.over and Engine.max_fps != 30:
		Engine.max_fps = 30
	if now_ms - fps_start_ms >= 5000:
		var sim_ms := sim_us_total / 1000.0 / maxf(1.0, float(sim_frames))
		var fps_5s := float(fps_frames) * 1000.0 / float(maxi(1, now_ms - fps_start_ms))
		if OS.is_debug_build():
			print("[FPS] %.1f sim_ms=%.2f" % [fps_5s, sim_ms])
		last_p95_ms = _p95_ms(frame_ms_samples)
		if perf_on:
			perf_draws = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
			var prims := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
			var fx_live: int = 0 if view == null else int(view.fx_items.size())
			print("[PERF] fps=%.1f p95=%.1fms draws=%d prims=%d fx=%d scale=%.2f" % [
				fps_5s, last_p95_ms, perf_draws, prims, fx_live,
				get_viewport().scaling_3d_scale])
		fps_start_ms = now_ms
		fps_frames = 0
		sim_us_total = 0
		sim_frames = 0
	if perf_on and hud != null and now_ms - perf_push_ms >= 250:
		perf_push_ms = now_ms
		var fx_now: int = 0 if view == null else int(view.fx_items.size())
		perf_text = "FPS %d · p95 %.1fms · DC %d · FX %d · 3D %.2f" % [
			int(round(Engine.get_frames_per_second())), last_p95_ms,
			int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
			fx_now, get_viewport().scaling_3d_scale]
		hud.perf_text = perf_text

	if not paused:
		if walk_debug.length_squared() > 0.01 and sim.player != null:
			sim.player_move = walk_debug
		if auto_run and walk_debug.length_squared() < 0.01 and sim.player != null:
			sim.player_move = Vector2(1, 0)
			if dash_auto and sim.player.cds[0] <= 0.0:
				sim.set_skill(0)
		var t0 := Time.get_ticks_usec()
		sim_acc += delta
		var steps := 0
		while sim_acc >= SIM_DT and steps < 6:
			sim.step(SIM_DT)
			sim_acc -= SIM_DT
			steps += 1
		sim.interp_alpha = clampf(sim_acc / SIM_DT, 0.0, 1.0)
		sim_us_total += Time.get_ticks_usec() - t0
		sim_frames += steps
		if sim.player != null and camera_follow:
			# 4.61 死亡观战：玩家倒下后镜头切到最近的存活队友，机位与视角参数和玩家一致。
			var cam_unit = sim.player
			if sim.player.is_alive():
				was_alive = true
				spectate_uid = -1
				if hud != null:
					hud.spectate_name = ""
			else:
				if was_alive:
					# 4.68/4.70：刚倒下——镜头在死亡点停留 2 秒，与坐地冒星星的表现时长对齐。
					was_alive = false
					death_hold_until_ms = Time.get_ticks_msec() + 2000
				if Time.get_ticks_msec() < death_hold_until_ms:
					if hud != null:
						hud.spectate_name = ""
				else:
					var st = _spectate_target()
					if st != null:
						cam_unit = st
						if hud != null:
							hud.spectate_name = str(st.display_name)
					elif hud != null:
						hud.spectate_name = ""
			var rp: Vector2 = sim.render_pos(cam_unit)
			cam.set_target(Vector3(rp.x, 0, rp.y))

	if hitstop_until_ms > 0 and Time.get_ticks_msec() >= hitstop_until_ms:
		hitstop_until_ms = 0
		if not paused:
			Engine.time_scale = 1.0

	if cinematic:
		var now := Time.get_ticks_msec()
		if now >= cinematic_flash_until_ms and Engine.time_scale < 1.0:
			Engine.time_scale = 1.0
		if now >= cinematic_until_ms:
			cinematic = false
			if hud != null:
				hud.finish_cinematic()


func _spectate_target():
	# 4.61 死亡观战目标：优先保持当前观战对象，死了/失效就换离玩家倒下点最近的存活队友；
	# 全队倒下时返回 null（镜头停在原处）。只选同队英雄，不与敌方观战混淆。
	if sim == null or sim.player == null:
		return null
	var alive: Array = []
	for h in sim.heroes:
		if h != sim.player and h.team == sim.player.team and h.is_alive():
			alive.append(h)
	if alive.is_empty():
		return null
	for h in alive:
		if h.uid == spectate_uid:
			return h
	var from: Vector2 = sim.player.pos
	var best = alive[0]
	for h in alive:
		if h.pos.distance_to(from) < best.pos.distance_to(from):
			best = h
	spectate_uid = best.uid
	return best


func _on_hitstop(seconds: float) -> void:
	# 重入保护：两段顿帧重叠会把 time_scale 卡在 0.18。
	if hitstop_until_ms > Time.get_ticks_msec():
		return
	Engine.time_scale = 0.35
	hitstop_until_ms = Time.get_ticks_msec() + int(seconds * 1000.0)


func _toggle_pause() -> void:
	if sim == null or sim.over:
		return
	paused = not paused
	hud.paused = paused
	Engine.max_fps = 30 if paused else 60
	# 不用 time_scale=0，否则 HUD 的 delta 变 0，暂停面板文字不会刷新。
	Engine.time_scale = 1.0
	if paused:
		input_hub._zero_move()
	hud.queue_redraw()


func _restart() -> void:
	_start_match(current_hero, current_difficulty, current_seed + 1, current_mode_5v5)


func _on_match_ended(winner: int) -> void:
	if hud == null or sim == null:
		return
	var loser_base = sim.base_red if winner == sim.BLUE else sim.base_blue
	# 不论最后一击来自玩家、AI 英雄还是小兵，只要水晶被摧毁就播结束动画。
	if loser_base != null and sim.end_reason == "水晶被摧毁":
		var now := Time.get_ticks_msec()
		cinematic = true
		cinematic_until_ms = now + 2600
		cinematic_flash_until_ms = now + 900
		hud.start_cinematic()
		camera_follow = false
		if cam != null:
			cam.set_target(Vector3(loser_base.pos.x, 0, loser_base.pos.y))
			cam.set_zoom(0.72)
			cam.add_shake(10.0)
			cam.add_punch(1.4)
		if view != null:
			var col := Color(0.42, 0.72, 0.95) if winner == sim.BLUE else Color(0.92, 0.44, 0.38)
			view.play_victory(loser_base, col)
		Engine.time_scale = 0.35
	else:
		hud.finish_cinematic()


func _on_banner(text: String, _duration: float) -> void:
	if cam != null and text.begins_with("终极对决"):
		cam.set_zoom(0.82)


func _on_fx(kind: String, _pos: Vector3, _color: Color, radius: float) -> void:
	if cam == null:
		return
	if kind == "punch":
		cam.add_punch(3.4)
		cam.add_shake(5.5)
	elif kind == "ring" and radius >= 170.0:
		cam.add_shake(3.0)


func _on_sfx(key: String, pos: Vector2) -> void:
	var listener := Vector2.ZERO
	if sim != null and sim.player != null:
		listener = sim.render_pos(sim.player)
	if sfx != null:
		sfx.play(key, 0.0, pos, listener)
	if key == "boom" and cam != null:
		cam.add_shake(9.0)


func _toggle_sound() -> void:
	if sfx == null:
		return
	sfx.set_enabled(not sfx.enabled)
	if view != null:
		view.set_audio_enabled(sfx.enabled)
	if hud != null:
		hud.sound_on = sfx.enabled
		hud.queue_redraw()
	sfx.play("click")


func _on_go_back_requested() -> void:
	# 通知和 Window 信号可能同时到达，250ms 内只处理一次。
	var now := Time.get_ticks_msec()
	if now - last_back_ms < 250:
		return
	last_back_ms = now
	if not match_active or sim == null:
		get_tree().quit()
		return
	if sim.over:
		_show_home()
		return
	_toggle_pause()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_on_go_back_requested()
	elif what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		# 自动跑图/录制时窗口通常不在前台，失焦不自动暂停，否则会录到暂停面板。
		if auto_run:
			return
		if match_active and sim != null and not sim.over and not paused:
			_toggle_pause()

