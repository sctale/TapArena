extends SceneTree

# 固定种子无头对局：验证 3v3 一局在 5 分钟内结束、5v5 在 8 分钟内结束、先拆塔后破水晶、数值不出现 NaN。
# 运行：godot --headless --path godot --script res://tests/sim_headless.gd

const BattleSimScript = preload("res://scripts/core/battle_sim.gd")
const HERO_IDS := ["tiger", "fox", "rabbit", "bear", "frog", "cat", "panda", "owl", "axolotl", "deer"]
const MATCHES := 10
const DT := 1.0 / 60.0
const MAX_SIM_SECONDS := 320.0


func _init() -> void:
	var failures := 0
	var summaries: Array = []
	# 4.46 综合评分在 draw_epsilon 内判平局（winner=-1）是合法结局；均衡对局（如双方
	# 同灭双塔 4:4）判平属设计内。这里只防「平局泛滥」——半数以上对局平掉说明节奏崩坏。
	var draws := 0

	for i in range(MATCHES):
		var hero_id: String = HERO_IDS[i % HERO_IDS.size()]
		var difficulty := i % 2
		var seed_value := 20261107 + i
		var sim = BattleSimScript.new()
		sim.setup(hero_id, difficulty, seed_value)

		var elapsed := 0.0
		var steps := 0
		var red_outer_down := false
		var red_inner_down := false
		var bypass := ""
		var lane_check := 0.0
		while not sim.over and elapsed < MAX_SIM_SECONDS:
			sim.step(DT)
			elapsed += DT
			steps += 1

			# 建筑顺序：外塔 → 内塔 → 水晶。终极对决会主动解除保护，不在此列。
			if not sim.sudden_death:
				if not sim.towers_red[0].is_alive():
					red_outer_down = true
				if not sim.towers_red[1].is_alive():
					if not red_outer_down:
						bypass = "红方内塔先于外塔被拆"
					red_inner_down = true
				if sim.base_red.hp < sim.base_red.max_hp and not red_inner_down and bypass == "":
					bypass = "红方双塔未拆完水晶就掉血"

			# 前塔存活时，AI 英雄不能跑到敌方水晶脚下罚站。
			lane_check += DT
			if lane_check >= 1.0:
				lane_check = 0.0
				for h in sim.heroes:
					if not h.is_alive() or h.is_player or bypass != "":
						continue
					if h.team == BattleSimScript.BLUE and sim.is_base_protected(sim.base_red):
						if h.pos.distance_to(sim.base_red.pos) < 260.0:
							bypass = "蓝方英雄在水晶护盾期贴脸 x=%.0f" % h.pos.x
					if h.team == BattleSimScript.RED and sim.is_base_protected(sim.base_blue):
						if h.pos.distance_to(sim.base_blue.pos) < 260.0:
							bypass = "红方英雄在水晶护盾期贴脸 x=%.0f" % h.pos.x

		var issues: Array = []
		if not sim.over:
			issues.append("对局没有结束")
		if sim.clock > sim.match_cap + 0.05:
			issues.append("超过对局上限 clock=%.2f cap=%.1f" % [sim.clock, sim.match_cap])
		if sim.winner == -1:
			draws += 1
			if draws > 3:
				issues.append("平局过多（第 %d 局）" % draws)
		elif sim.winner != BattleSimScript.BLUE and sim.winner != BattleSimScript.RED:
			issues.append("胜者无效 winner=%d" % sim.winner)
		if sim.heroes.size() != 6:
			issues.append("英雄数量不是 6，实际 %d" % sim.heroes.size())
		if sim.player == null:
			issues.append("玩家英雄缺失")
		if sim.player != null:
			if sim.player.level2_time <= 0.0:
				issues.append("玩家整局没解锁大招")
			elif sim.player.level2_time > 288.0:
				issues.append("大招解锁过晚 %.1fs" % sim.player.level2_time)

		for u in sim.heroes:
			if is_nan(u.pos.x) or is_nan(u.pos.y) or is_nan(u.hp):
				issues.append("英雄数值 NaN uid=%d" % u.uid)
				break

		# 结算页要显示全员战绩：结束原因与英雄输出必须有值。
		if sim.end_reason == "":
			issues.append("结束原因为空")
		var total_damage := 0.0
		for u in sim.heroes:
			if u.damage_dealt < 0.0 or is_nan(u.damage_dealt):
				issues.append("英雄输出异常 uid=%d" % u.uid)
				break
			total_damage += u.damage_dealt
		if total_damage <= 0.0:
			issues.append("英雄输出统计为 0")

		if bypass != "":
			issues.append(bypass)

		# 非终极对决阶段：水晶被打碎前，必须已经拆掉对方两座塔
		if sim.clock < sim.sudden_death_time:
			if sim.winner == BattleSimScript.BLUE and sim.base_red.hp <= 0.0:
				for t in sim.towers_red:
					if t.is_alive():
						issues.append("蓝方绕过红方塔直接破水晶")
						break
			if sim.winner == BattleSimScript.RED and sim.base_blue.hp <= 0.0:
				for t in sim.towers_blue:
					if t.is_alive():
						issues.append("红方绕过蓝方塔直接破水晶")
						break

		var status := "PASS" if issues.is_empty() else "FAIL"
		if not issues.is_empty():
			failures += 1

		var line := "match %02d %s hero=%s diff=%d seed=%d winner=%d clock=%.1f score=%d:%d steps=%d lv2=%.1f towers_b=%d/%d,%d/%d towers_r=%d/%d,%d/%d base=%d/%d minions=%d" % [
			i + 1, status, hero_id, difficulty, seed_value, sim.winner, sim.clock,
			sim.score_blue, sim.score_red, steps,
			sim.player.level2_time if sim.player != null else -1.0,
			sim.towers_blue[0].hp, sim.towers_blue[0].max_hp,
			sim.towers_blue[1].hp, sim.towers_blue[1].max_hp,
			sim.towers_red[0].hp, sim.towers_red[0].max_hp,
			sim.towers_red[1].hp, sim.towers_red[1].max_hp,
			sim.base_blue.hp, sim.base_red.hp, sim.minions.size(),
		]
		if not issues.is_empty():
			line += " issues=" + ", ".join(issues)
		print(line)
		summaries.append(line)

	print("SIM_SUMMARY")
	for line in summaries:
		print("  " + line)

	var rule_issues := _rule_checks()
	if rule_issues.is_empty():
		print("RULE_OK base_protection/base_heal/ult_cd/potion/dash/boss/boss_skills/boss_flying/5v5")
	else:
		failures += 1
		for issue in rule_issues:
			print("RULE_FAIL " + issue)

	var sig_issues := _signature_skill_checks()
	if sig_issues.is_empty():
		print("SIG_OK blink/beam/chain/mark/taunt/fear/spin/trap/boomerang/heal_zone")
	else:
		failures += 1
		for issue in sig_issues:
			print("SIG_FAIL " + issue)

	var map_issues := _map_checks()
	if map_issues.is_empty():
		print("MAP_OK 3lanes/river/jungle/progress")
	else:
		failures += 1
		for issue in map_issues:
			print("MAP_FAIL " + issue)

	var map3_issues := _map3_checks()
	if map3_issues.is_empty():
		print("MAP3_OK 3600x1600 gap=1100")
	else:
		failures += 1
		for issue in map3_issues:
			print("MAP3_FAIL " + issue)

	var jgl_issues := _jungle_checks()
	if jgl_issues.is_empty():
		print("JGL_OK jungler/camp_buff/assist/respawn")
	else:
		failures += 1
		for issue in jgl_issues:
			print("JGL_FAIL " + issue)

	var fix_issues := _fix_checks()
	if fix_issues.is_empty():
		print("FIX_OK potion/respawn/wave/mark/trap/heal_zone/boomerang/leap/vanish/protection/composition")
	else:
		failures += 1
		for issue in fix_issues:
			print("FIX_FAIL " + issue)

	var pass_issues := _pass_checks()
	if pass_issues.is_empty():
		print("PASS_OK hero_through_minion/hero")
	else:
		failures += 1
		for issue in pass_issues:
			print("PASS_FAIL " + issue)

	var lv_issues := _level_checks()
	if lv_issues.is_empty():
		print("LEVEL_OK xp9/stat_growth/skill_power/3v3_frozen/diagonal_face")
	else:
		failures += 1
		for issue in lv_issues:
			print("LEVEL_FAIL " + issue)

	var boss_issues := _boss_checks()
	if boss_issues.is_empty():
		print("BOSS_OK attack/ai/flying/ground")
	else:
		failures += 1
		for issue in boss_issues:
			print("BOSS_FAIL " + issue)

	var air_issues := _boss_air_checks()
	if air_issues.is_empty():
		print("BOSS_AIR_OK flying_hits_path_enemy")
	else:
		failures += 1
		for issue in air_issues:
			print("BOSS_AIR_FAIL " + issue)

	var roster_issues := _roster_checks()
	if roster_issues.is_empty():
		print("HEROES_OK roster=40 skills=3 range<=500")
	else:
		failures += 1
		for issue in roster_issues:
			print("HEROES_FAIL " + issue)

	var buff_issues := _boss_buff_checks()
	if buff_issues.is_empty():
		print("BUFF_OK boss_counterattack=45s/15%")
	else:
		failures += 1
		for issue in buff_issues:
			print("BUFF_FAIL " + issue)

	var base_issues := _base_collision_checks()
	if base_issues.is_empty():
		print("BASE_OK crystal_solid")
	else:
		failures += 1
		for issue in base_issues:
			print("BASE_FAIL " + issue)

	var comeback_issues := _comeback_checks()
	if comeback_issues.is_empty():
		print("COMEBACK_OK random_boss/respawn60/buff45/shutdown/ai_defend")
	else:
		failures += 1
		for issue in comeback_issues:
			print("COMEBACK_FAIL " + issue)

	var respawn_issues := _respawn_checks()
	if respawn_issues.is_empty():
		print("RESPAWN_OK death_growth=1s cap=30s")
	else:
		failures += 1
		for issue in respawn_issues:
			print("RESPAWN_FAIL " + issue)

	var minion_issues := _minion_checks()
	if minion_issues.is_empty():
		print("MINION_OK lateral_engage")
	else:
		failures += 1
		for issue in minion_issues:
			print("MINION_FAIL " + issue)

	var support_issues := _support_checks()
	if support_issues.is_empty():
		print("SUPPORT_OK spawn/all_lanes/lane/tower_safe/idle/redblue/balance/kill/5v5")
	else:
		failures += 1
		for issue in support_issues:
			print("SUPPORT_FAIL " + issue)

	var river_issues := _river_boss_checks()
	if river_issues.is_empty():
		print("RIVER_OK 5v5_only/spawn90/tide_shield/flame_dmg/respawn120/no_stack/targetable/leash/lane_clear/camp_clear")
	else:
		failures += 1
		for issue in river_issues:
			print("RIVER_FAIL " + issue)

	var new_issues := _new_hero_matches()
	if new_issues.is_empty():
		print("NEW_OK 10hero_matches 3v3")
	else:
		failures += 1
		for issue in new_issues:
			print("NEW_FAIL " + issue)

	var verdict_issues := _verdict_checks()
	if verdict_issues.is_empty():
		print("VERDICT_OK tower_count/tower_hp/base/kills/damage/draw/time_up")
	else:
		failures += 1
		for issue in verdict_issues:
			print("VERDICT_FAIL " + issue)

	var multi_issues := _multikill_checks()
	if multi_issues.is_empty():
		print("MULTIKILL_OK window8s/reset/death_clear/cap3")
	else:
		failures += 1
		for issue in multi_issues:
			print("MULTIKILL_FAIL " + issue)

	var hero71_issues := _hero71_checks()
	if hero71_issues.is_empty():
		print("HERO71_OK wave/delay/field/blind/stun/pierce/behind")
	else:
		failures += 1
		for issue in hero71_issues:
			print("HERO71_FAIL " + issue)

	if failures == 0:
		print("SIM_OK matches=%d dt=%.4f" % [MATCHES, DT])
		quit(0)
	else:
		print("SIM_FAIL failures=%d" % failures)
		quit(1)


func _rule_checks() -> Array:
	var issues: Array = []
	var sim = BattleSimScript.new()
	sim.setup("tiger", 0, 777)

	if sim.front_structure(sim.BLUE) != sim.towers_red[0]:
		issues.append("蓝方推进目标不是红方外塔")
	if sim.front_structure(sim.RED) != sim.towers_blue[0]:
		issues.append("红方推进目标不是蓝方外塔")

	var base_hp: float = sim.base_red.hp
	sim.deal_damage(sim.base_red, 9999.0, sim.player)
	if sim.base_red.hp != base_hp:
		issues.append("外塔存活时水晶受到伤害")

	sim.deal_damage(sim.towers_red[0], 9999.0, sim.player)
	if sim.towers_red[0].is_alive():
		issues.append("外塔未被击破")

	var mid_hp: float = sim.base_red.hp
	sim.deal_damage(sim.base_red, 9999.0, sim.player)
	if sim.base_red.hp != mid_hp:
		issues.append("内塔存活时水晶受到伤害")

	sim.deal_damage(sim.towers_red[1], 9999.0, sim.player)
	if sim.is_base_protected(sim.base_red):
		issues.append("双塔拆除后水晶仍受保护")

	sim.deal_damage(sim.base_red, 9999.0, sim.player)
	sim.step(0.016)
	if not sim.over or sim.winner != BattleSimScript.BLUE:
		issues.append("破水晶后未判定蓝方胜利")

	var sim2 = BattleSimScript.new()
	sim2.setup("tiger", 0, 778)
	sim2.sudden_death = true
	var sd_hp: float = sim2.base_red.hp
	sim2.deal_damage(sim2.base_red, 500.0, sim2.player)
	if sim2.base_red.hp >= sd_hp:
		issues.append("终极对决时水晶仍受保护")

	# 基地回血：圈内要快，出圈立刻停止。
	var sim3 = BattleSimScript.new()
	sim3.setup("tiger", 0, 779)
	var bh = sim3.player
	bh.hp = bh.max_hp * 0.2
	var bh0: float = bh.hp
	for i in range(60):
		sim3.step(1.0 / 60.0)
	if bh.hp < bh0 + bh.max_hp * 0.10:
		issues.append("基地内回血过慢")
	bh.pos = Vector2(1500, 800)
	bh.prev_pos = bh.pos
	var bh1: float = bh.hp
	for i in range(30):
		sim3.step(1.0 / 60.0)
	if bh.hp > bh1 + 1.0:
		issues.append("离开基地后仍在回血")

	# 回血药剂：踩到回血、30 秒刷新。
	var sim4 = BattleSimScript.new()
	sim4.setup("tiger", 0, 781)
	if sim4.potions.size() != 2:
		issues.append("回血药剂数量不是 2")
	else:
		for p3 in sim4.potions:
			if p3.guard != null and absf(p3.pos.distance_to(p3.guard.pos) - 100.0) > 2.0:
				issues.append("3v3 血瓶离塔 %.0f（应 100）" % p3.pos.distance_to(p3.guard.pos))
		var pot = sim4.potions[0]
		var ph = sim4.player
		ph.pos = pot.pos
		ph.prev_pos = ph.pos
		ph.hp = ph.max_hp * 0.2
		var ph0: float = ph.hp
		sim4.step_potions(0.05)
		if ph.hp <= ph0 + 1.0:
			issues.append("回血药剂未回血")
		if pot.active:
			issues.append("回血药剂未消失")
		ph.pos = Vector2(1500, 800)
		ph.prev_pos = ph.pos
		sim4.step_potions(29.0)
		if pot.active:
			issues.append("回血药剂提前刷新")
		sim4.step_potions(1.5)
		if not pot.active:
			issues.append("回血药剂 30 秒后未刷新")

	# 满血不喝；一塔被拆后不再刷新。
	var sim5 = BattleSimScript.new()
	sim5.setup("tiger", 0, 782)
	var pot5 = sim5.potions[0]
	var full = sim5.player
	full.pos = pot5.pos
	full.prev_pos = full.pos
	sim5.step_potions(0.1)
	if not pot5.active:
		issues.append("满血英雄拿走了回血药剂")
	sim5.towers_blue[0].hp = 0.0
	sim5.step_potions(0.1)
	if pot5.active:
		issues.append("一塔被拆后回血药剂仍存在")
	for i in range(31):
		sim5.step_potions(1.0)
	if pot5.active:
		issues.append("一塔被拆后回血药剂仍刷新")

	# 位移技能必须朝操作方向，不能自动扭头追最近敌人。
	var sim6 = BattleSimScript.new()
	sim6.setup("tiger", 0, 783)
	var dash_hero = sim6.player
	var bait = sim6.heroes[3]
	bait.pos = dash_hero.pos + Vector2(120, 0)
	bait.prev_pos = bait.pos
	sim6.player_move = Vector2(-1, 0)
	dash_hero.move_dir = Vector2(-1, 0)
	var dash_x: float = dash_hero.pos.x
	sim6.try_cast(dash_hero, 0)
	for k in range(30):
		sim6.step_hero(dash_hero, 0.0167)
		if dash_hero.move_skill_t <= 0.0:
			break
	if dash_hero.pos.x > dash_x - 40.0:
		issues.append("位移技能没有朝移动方向")

	# 3 分钟出现峡谷巨兽，随机选边（测试强制蓝方）；被击败后 60 秒复活仍回蓝方。
	var sim7 = BattleSimScript.new()
	sim7.setup("tiger", 0, 784)
	sim7.boss_side_override = BattleSimScript.BLUE
	sim7.clock = 179.9
	sim7.step(0.2)
	if sim7.boss == null or sim7.boss.kind != BattleSimScript.BOSS:
		issues.append("3 分钟后没有出现峡谷巨兽")
	else:
		if sim7.boss.team != BattleSimScript.BLUE:
			issues.append("峡谷巨兽没有按强制选边加入蓝方")
		if sim7.boss.hp <= 0.0:
			issues.append("峡谷巨兽初始血量为 0")
		var foe = sim7.heroes[3] if sim7.boss.team == BattleSimScript.BLUE else sim7.player
		sim7.deal_damage(sim7.boss, 99999.0, foe)
		if sim7.boss.is_alive():
			issues.append("峡谷巨兽无法被击败")
		sim7.step_unit(sim7.boss, 61.0)
		if not sim7.boss.is_alive() or sim7.boss.hp < sim7.boss.max_hp:
			issues.append("峡谷巨兽 60 秒后没有复活")
		if sim7.boss.team != BattleSimScript.BLUE:
			issues.append("巨兽复活后没有回到本局选中的蓝方")

	# 峡谷巨兽技能：有敌方单位时会先起手，伤害命中并进入冷却。
	var sim9 = BattleSimScript.new()
	sim9.setup("tiger", 0, 784)
	sim9.boss_side_override = BattleSimScript.BLUE
	sim9.clock = 179.9
	sim9.step(0.2)
	if sim9.boss == null:
		issues.append("巨兽技能测试没有生成巨兽")
	else:
		var b = sim9.boss
		var foe = sim9.heroes[3] if b.team == BattleSimScript.BLUE else sim9.player
		b.pos = foe.pos + Vector2(-40.0, 0.0)
		b.cds = [0.0, 0.0, 0.0]
		b.atk_timer = 0.0
		foe.invuln_t = 0.0
		var hp0: float = foe.hp
		sim9.step_boss(b, 0.016)
		if b.boss_cast_t <= 0.0:
			issues.append("巨兽技能没有前摇")
		sim9.step_boss(b, 1.0)
		if foe.hp >= hp0:
			issues.append("巨兽技能没有造成伤害")
		if b.cds[0] <= 0.0:
			issues.append("巨兽技能没有进入冷却")

	# 技能最高优先级：移动过程中按技能当帧生效；位移期间不触发顿帧。
	var sim8 = BattleSimScript.new()
	sim8.setup("panda", 0, 785)
	var p8 = sim8.player
	var stop_count: Array = [0]
	sim8.hitstop.connect(func(_s): stop_count[0] += 1)
	p8.prev_pos = p8.pos
	sim8.player_move = Vector2(1, 0)
	sim8.set_skill(0)
	var before_x: float = p8.pos.x
	sim8.step_hero(p8, 0.0167)
	if p8.cds[0] <= 0.0:
		issues.append("移动中的技能输入被丢弃")
	if p8.move_skill_t <= 0.0:
		issues.append("位移没有进入平滑位移状态")
	for k in range(40):
		sim8.step_hero(p8, 0.0167)
		if p8.move_skill_t <= 0.0:
			break
	if p8.pos.x < before_x + 150.0:
		issues.append("平滑位移结束后没有到达目标")
	if p8.dash_t <= 0.0:
		issues.append("位移后没有记录位移状态")
	stop_count[0] = 0
	var dummy = sim8.heroes[3]
	sim8.hit_with_fx(dummy, 120.0, p8)
	if stop_count[0] != 0:
		issues.append("位移期间触发了顿帧")
	p8.dash_t = 0.0
	p8.move_skill_t = 0.0
	sim8.hit_with_fx(dummy, 120.0, p8)
	if stop_count[0] != 1:
		issues.append("位移结束后没有恢复顿帧")

	# ---- 5v5：三路、三塔、野区、两位数的英雄与 8 分钟上限 ----
	var simA = BattleSimScript.new()
	simA.setup("wolf", 0, 9100, true)
	if not simA.five_v_five:
		issues.append("5v5 模式标记没有生效")
	if simA.heroes.size() != 10:
		issues.append("5v5 英雄数量不是 10，实际 %d" % simA.heroes.size())
	if simA.towers_blue.size() != 3 or simA.towers_red.size() != 3:
		issues.append("5v5 每方应有 3 座塔")
	if simA.lane_paths.size() != 3:
		issues.append("5v5 应有 3 条分路")
	var camp_count := 0
	var lane_set: Dictionary = {}
	var junglers := 0
	for u in simA.units:
		if u.kind == BattleSimScript.JUNGLE:
			camp_count += 1
		if u.kind == BattleSimScript.HERO:
			if u.lane_id >= 0:
				lane_set[u.lane_id] = true
			if u.is_jungler:
				junglers += 1
	if camp_count != 6:
		issues.append("5v5 野区营地不是 6，实际 %d" % camp_count)
	if lane_set.size() != 3:
		issues.append("5v5 英雄没有分布到三条路")
	if junglers != 2:
		issues.append("5v5 双方打野位不是各 1 名，实际 %d" % junglers)
	var tower_ys: Dictionary = {}
	for t in simA.towers_blue:
		tower_ys[int(t.pos.y)] = true
	if tower_ys.size() != 3:
		issues.append("5v5 三座塔不在三条路上")
	# 5v5 允许拆掉两座塔后直接进攻水晶；只掉一座时仍受保护。
	simA.deal_damage(simA.towers_red[0], 99999.0, simA.player)
	if not simA.is_base_protected(simA.base_red):
		issues.append("5v5 只掉一座塔时水晶就失去保护")
	simA.deal_damage(simA.towers_red[1], 99999.0, simA.player)
	if simA.is_base_protected(simA.base_red):
		issues.append("5v5 拆掉两座塔后水晶仍受保护")

	var simB = BattleSimScript.new()
	simB.setup("turtle", 0, 9001, true)
	var t5 := 0.0
	while not simB.over and t5 < 540.0:
		simB.step(DT)
		t5 += DT
	if not simB.over:
		issues.append("5v5 对局没有结束")
	if simB.clock > simB.match_cap + 0.05:
		issues.append("5v5 超过对局上限 clock=%.1f cap=%.1f" % [simB.clock, simB.match_cap])
	if simB.heroes.size() != 10:
		issues.append("5v5 对局结束后英雄数量不是 10")
	if camp_count == 0:
		issues.append("5v5 没有野怪")

	# ---- BOSS 第二形态：复活后带翅膀飞行，技能切换为陨石/旋风 ----
	var simf = BattleSimScript.new()
	simf.setup("tiger", 0, 9200)
	simf.boss_side_override = BattleSimScript.RED
	simf.clock = 179.9
	simf.step(0.2)
	if simf.boss == null:
		issues.append("飞行 BOSS 测试没有生成巨兽")
	else:
		var bf = simf.boss
		if bf.boss_flying:
			issues.append("巨兽第一次出现不应是飞行形态")
		var bf_foe = simf.heroes[3] if bf.team == BattleSimScript.BLUE else simf.player
		simf.deal_damage(bf, 99999.0, bf_foe)
		simf.step_unit(bf, 61.0)
		if not bf.boss_flying or bf.boss_phase != 2:
			issues.append("巨兽第二次出现没有切换飞行形态")
		if bf.team != BattleSimScript.RED:
			issues.append("巨兽复活后没有回到本局选中的红方")
		bf_foe = simf.heroes[3] if bf.team == BattleSimScript.BLUE else simf.player
		bf.pos = bf_foe.pos + Vector2(-70.0, 0.0)
		bf.prev_pos = bf.pos
		bf.cds = [0.0, 0.0, 0.0]
		bf.atk_timer = 0.0
		bf.boss_skill = ""
		bf.boss_cast_t = 0.0
		bf.stun_t = 0.0
		bf_foe.invuln_t = 0.0
		var fhp0: float = bf_foe.hp
		simf.step_boss(bf, 0.016)
		if bf.boss_skill != "meteor":
			issues.append("飞行巨兽没有起手陨石")
		simf.step_boss(bf, 2.0)
		if bf_foe.hp >= fhp0:
			issues.append("飞行巨兽的陨石没有造成伤害")
		bf.cds = [3.0, 0.0, 0.0]
		bf.boss_skill = ""
		bf.boss_cast_t = 0.0
		bf_foe.hp = maxf(bf_foe.max_hp * 0.7, 500.0)
		bf_foe.invuln_t = 0.0
		var chp0: float = bf_foe.hp
		simf.step_boss(bf, 0.016)
		if bf.boss_skill != "cyclone":
			issues.append("飞行巨兽没有起手旋风")
		simf.step_boss(bf, 2.0)
		if bf_foe.hp >= chp0:
			issues.append("飞行巨兽的旋风没有造成伤害")

	# 技能输入可用性：set_skill 必须返回真实可用性，供 HUD 做按压/拒绝反馈。
	var simk = BattleSimScript.new()
	simk.setup("tiger", 0, 9410)
	if simk.set_skill(2):
		issues.append("1 级大招未解锁却返回可施放")
	if not simk.set_skill(0):
		issues.append("1 技能可用却返回失败")
	simk.step(0.016)
	if simk.set_skill(0):
		issues.append("1 技能冷却中仍返回成功")

	# 所有英雄的大招都应立刻进入冷却。
	for id in HERO_IDS:
		var simu = BattleSimScript.new()
		simu.setup(id, 0, 780)
		simu.player.level = 2
		simu.player.xp = simu.xp_to_level2
		simu.try_cast(simu.player, 2)
		if simu.player.cds[2] <= 0.0:
			issues.append("%s 大招未立即进入冷却" % id)

	return issues


func _verdict_checks() -> Array:
	# 时间到综合评分：塔数/塔血/水晶/击杀/输出各维度能倾斜评分；全平判 -1（平局）。
	var issues: Array = []

	# A. 拆塔 vs 击杀：蓝方拆光红塔（塔 0/2）但击杀 0:10 落后 → 塔优势方评分仍应领先。
	var s1 = BattleSimScript.new()
	s1.setup("tiger", 0, 6601)
	for t in s1.towers_red:
		t.hp = 0.0
	s1.score_blue = 0
	s1.score_red = 10
	var sc_b: float = s1.team_score(BattleSimScript.BLUE)
	var sc_r: float = s1.team_score(BattleSimScript.RED)
	if sc_b <= sc_r:
		issues.append("拆光对方塔却因击杀落后被判低：%.1f vs %.1f" % [sc_b, sc_r])
	if s1.match_verdict() != BattleSimScript.BLUE:
		issues.append("塔优势方没有被判领先")

	# B. 塔血：塔数相同、对方塔残血 → 本方领先。
	var s2 = BattleSimScript.new()
	s2.setup("tiger", 0, 6602)
	s2.towers_red[0].hp = s2.towers_red[0].max_hp * 0.2
	var b2: float = s2.team_score(BattleSimScript.BLUE)
	var r2: float = s2.team_score(BattleSimScript.RED)
	if b2 <= r2:
		issues.append("对方塔残血却没有计入评分：%.1f vs %.1f" % [b2, r2])

	# C. 水晶：其他全同、蓝水晶残血 → 红方领先。
	var s3 = BattleSimScript.new()
	s3.setup("tiger", 0, 6603)
	s3.base_blue.hp = s3.base_blue.max_hp * 0.3
	var b3: float = s3.team_score(BattleSimScript.BLUE)
	var r3: float = s3.team_score(BattleSimScript.RED)
	if b3 >= r3:
		issues.append("水晶残血没有被扣分：%.1f vs %.1f" % [b3, r3])

	# D. 击杀：其他全同、蓝方击杀领先 → 蓝方评分更高。
	var s4 = BattleSimScript.new()
	s4.setup("tiger", 0, 6604)
	s4.score_blue = 9
	s4.score_red = 3
	if s4.team_score(BattleSimScript.BLUE) <= s4.team_score(BattleSimScript.RED):
		issues.append("击杀领先没有体现在评分")

	# E. 输出：其他全同、蓝方输出更高 → 蓝方评分更高。
	var s5 = BattleSimScript.new()
	s5.setup("tiger", 0, 6605)
	for h in s5.heroes:
		h.damage_dealt = 1000.0 if h.team == BattleSimScript.BLUE else 400.0
	if s5.team_score(BattleSimScript.BLUE) <= s5.team_score(BattleSimScript.RED):
		issues.append("输出领先没有体现在评分")

	# F. 全平：开局双方完全均势 → match_verdict 返回 -1（平局）。
	var s6 = BattleSimScript.new()
	s6.setup("tiger", 0, 6606)
	var v6: int = s6.match_verdict()
	if v6 != -1:
		issues.append("完全均势时没有判平局，verdict=%d" % v6)

	# G. 时间到触发：时钟推到上限，胜者与原因必须来自综合评分。
	var s7 = BattleSimScript.new()
	s7.setup("tiger", 0, 6607)
	for t in s7.towers_red:
		t.hp = 0.0
	s7.clock = s7.match_cap - 0.01
	s7.step(0.02)
	if not s7.over:
		issues.append("时间到没有结束对局")
	if s7.winner != BattleSimScript.BLUE:
		issues.append("时间到判定没有遵循综合评分 winner=%d" % s7.winner)
	if not str(s7.end_reason).begins_with("时间到 · 综合评分"):
		issues.append("时间到原因没有标注综合评分：%s" % s7.end_reason)
	return issues


func _multikill_checks() -> Array:
	# 4.48 连续击败：8 秒窗口计数 / 超时重置 / 被击败清零 / 3v3 封顶 3。
	var issues: Array = []
	var sim = BattleSimScript.new()
	sim.setup("tiger", 0, 6610)
	var foes: Array = []
	for h in sim.heroes:
		if h.team == BattleSimScript.RED:
			foes.append(h)
	if foes.size() < 2:
		issues.append("敌方英雄不足")
		return issues
	var got: Array = []
	sim.multikill.connect(func(_uid, count): got.append(count))
	sim.kill(foes[0], sim.player)
	sim.clock += 3.0
	sim.kill(foes[1], sim.player)
	if got.size() != 1 or int(got[0]) != 2:
		issues.append("8 秒内两连没有触发二连，got=%s" % str(got))
	sim.clock += 9.0
	sim.kill(foes[0], sim.player)
	if got.size() != 1:
		issues.append("窗口超时后仍触发连击")
	sim.player.multi_count = 3
	sim.kill(sim.player, foes[1])
	if sim.player.multi_count != 0:
		issues.append("被击败后连击没有清零")
	var sim2 = BattleSimScript.new()
	sim2.setup("tiger", 0, 6611)
	var got2: Array = []
	sim2.multikill.connect(func(_uid, count): got2.append(count))
	for h in sim2.heroes:
		if h.team == BattleSimScript.RED:
			sim2.clock += 1.0
			sim2.kill(h, sim2.player)
	# 三连的过程会依次触发二连、三连各一次（连续击败逐级上报）。
	if got2.size() != 2 or int(got2[0]) != 2 or int(got2[1]) != 3:
		issues.append("3v3 三连播报异常 got=%s" % str(got2))
	return issues


func _pass_checks() -> Array:
	# 王者荣耀式无碰撞：英雄可以直接穿过友方小兵/友方英雄/敌方英雄，移动不被身体挡住。
	var issues: Array = []
	var sim = BattleSimScript.new()
	sim.setup("tiger", 0, 7300)
	var p = sim.player
	p.pos = Vector2(400, 800)
	p.prev_pos = p.pos
	p.invuln_t = 99.0
	sim.spawn_wave(BattleSimScript.BLUE)
	var ally_minion = null
	for m in sim.minions:
		if m.team == BattleSimScript.BLUE and m.is_alive():
			ally_minion = m
			break
	if ally_minion == null:
		issues.append("穿透测试没有生成友方小兵")
	else:
		ally_minion.pos = Vector2(450, 800)
		ally_minion.prev_pos = ally_minion.pos
	var ally_hero = null
	for h in sim.heroes:
		if h.team == BattleSimScript.BLUE and h != p:
			ally_hero = h
			break
	if ally_hero != null:
		ally_hero.pos = Vector2(490, 800)
		ally_hero.prev_pos = ally_hero.pos
	var foe = null
	for h in sim.heroes:
		if h.team == BattleSimScript.RED:
			foe = h
			break
	if foe != null:
		foe.pos = Vector2(540, 800)
		foe.prev_pos = foe.pos
	sim.player_move = Vector2(1, 0)
	p.move_dir = Vector2(1, 0)
	for i in range(60):
		sim.step(1.0 / 60.0)
	if p.pos.x < 600.0:
		issues.append("英雄没有穿过身前单位 x=%.0f" % p.pos.x)
	return issues


func _level_checks() -> Array:
	var issues: Array = []
	# 5v5 九级成长：阈值 110/380/900/1500/2100/2700/3300/3900，
	# 五级 ×1.36/×1.32/×1.40，九级 ×1.72/×1.64/×1.80。
	var s1 = BattleSimScript.new()
	s1.setup("fox", 0, 9900, true)
	var p1 = s1.player
	var base_hp := float(p1.def.get("hp", 900))
	var base_dmg := float(p1.def.get("dmg", 45))
	if s1.level_cap != 9:
		issues.append("5v5 等级上限不是 9，实际 %d" % s1.level_cap)
	s1.add_xp(p1, 1499.0)
	if p1.level != 4:
		issues.append("5v5 1499xp 等级不是 4，实际 %d" % p1.level)
	s1.add_xp(p1, 1.0)
	if p1.level != 5:
		issues.append("5v5 1500xp 等级不是 5，实际 %d" % p1.level)
	if absf(p1.max_hp - base_hp * 1.36) > 0.5:
		issues.append("5v5 五级血量不是 ×1.36，实际 %.1f 基础 %.1f" % [p1.max_hp, base_hp])
	if absf(p1.dmg - base_dmg * 1.32) > 0.01:
		issues.append("5v5 五级普攻不是 ×1.32，实际 %.2f 基础 %.2f" % [p1.dmg, base_dmg])
	if absf(p1.hp - p1.max_hp) > 0.5:
		issues.append("升级没有补回新增血量 hp=%.1f max=%.1f" % [p1.hp, p1.max_hp])
	if absf(s1.skill_power(p1) - 1.4) > 0.001:
		issues.append("5v5 五级技能强度不是 ×1.4，实际 %.3f" % s1.skill_power(p1))
	s1.add_xp(p1, 2399.0)
	if p1.level != 8:
		issues.append("5v5 3899xp 等级不是 8，实际 %d" % p1.level)
	s1.add_xp(p1, 1.0)
	if p1.level != 9:
		issues.append("5v5 3900xp 等级不是 9，实际 %d" % p1.level)
	if absf(p1.max_hp - base_hp * 1.72) > 0.5:
		issues.append("5v5 九级血量不是 ×1.72，实际 %.1f 基础 %.1f" % [p1.max_hp, base_hp])
	if absf(p1.dmg - base_dmg * 1.64) > 0.01:
		issues.append("5v5 九级普攻不是 ×1.64，实际 %.2f 基础 %.2f" % [p1.dmg, base_dmg])
	if absf(s1.skill_power(p1) - 1.8) > 0.001:
		issues.append("5v5 九级技能强度不是 ×1.8，实际 %.3f" % s1.skill_power(p1))
	s1.add_xp(p1, 500.0)
	if p1.level != 9 or absf(p1.max_hp - base_hp * 1.72) > 0.5:
		issues.append("5v5 满级后仍然成长")
	# 3v3 冻结：2 级封顶、零属性成长、技能强度 1.0。
	var s2 = BattleSimScript.new()
	s2.setup("fox", 0, 9901)
	var p2 = s2.player
	var base2_hp := float(p2.def.get("hp", 900))
	var base2_dmg := float(p2.def.get("dmg", 45))
	s2.add_xp(p2, 9999.0)
	if p2.level != 2:
		issues.append("3v3 等级上限不是 2，实际 %d" % p2.level)
	if absf(p2.max_hp - base2_hp) > 0.01 or absf(p2.dmg - base2_dmg) > 0.01:
		issues.append("3v3 升级产生了属性成长")
	if absf(s2.skill_power(p2) - 1.0) > 0.001:
		issues.append("3v3 技能强度不是 1.0")
	# 技能伤害 ×1.4：找一个带伤害的投射类技能实测（任意英雄的任意技能位）。
	var cast_id := ""
	var cast_index := -1
	for hid in HERO_IDS:
		var probe = BattleSimScript.new()
		probe.setup(hid, 0, 9902, true)
		for i in range(probe.player.skills.size()):
			var sk: Dictionary = probe.player.skills[i]
			var kind := str(sk.get("kind", ""))
			if float(sk.get("dmg", 0.0)) > 0.0 \
					and (kind == "projectile" or kind == "radial" or kind == "splash" or kind == "boomerang"):
				cast_id = hid
				cast_index = i
				break
		if cast_index >= 0:
			break
	if cast_index >= 0:
		var l1 = BattleSimScript.new()
		l1.setup(cast_id, 0, 9903, true)
		var b1: int = l1.shots.size()
		l1.try_cast(l1.player, cast_index)
		var dmg1 := 0.0
		for i in range(b1, l1.shots.size()):
			dmg1 = l1.shots[i].dmg
		var l5 = BattleSimScript.new()
		l5.setup(cast_id, 0, 9904, true)
		l5.player.level = 5
		var b5: int = l5.shots.size()
		l5.try_cast(l5.player, cast_index)
		var dmg5 := 0.0
		for i in range(b5, l5.shots.size()):
			dmg5 = l5.shots[i].dmg
		if dmg1 <= 0.0 or absf(dmg5 / dmg1 - 1.4) > 0.01:
			issues.append("5v5 五级技能伤害不是 ×1.4（%s 技能%d：%.1f→%.1f）" % [cast_id, cast_index, dmg1, dmg5])
	# 斜向移动：位置与 face_dir 都按 45° 走。
	var s4 = BattleSimScript.new()
	s4.setup("fox", 0, 9905)
	var p4 = s4.player
	var x0: float = p4.pos.x
	var y0: float = p4.pos.y
	s4.player_move = Vector2(0.7, -0.7)
	for k in range(60):
		s4.step_hero(p4, 1.0 / 60.0)
	var dx: float = p4.pos.x - x0
	var dy: float = p4.pos.y - y0
	if dx <= 0.0 or dy >= 0.0:
		issues.append("斜向移动没有同时改变 x/y dx=%.1f dy=%.1f" % [dx, dy])
	if absf(absf(dx) - absf(dy)) > maxf(0.5, absf(dx) * 0.05):
		issues.append("斜向移动比例不对 dx=%.1f dy=%.1f" % [dx, dy])
	if p4.face_dir.distance_to(Vector2(0.7071, -0.7071)) > 0.01:
		issues.append("face_dir 与斜向移动方向不一致 %s" % str(p4.face_dir))
	# 攻击时 face_dir 指向目标。
	var s5 = BattleSimScript.new()
	s5.setup("fox", 0, 9906)
	var p5 = s5.player
	var e5 = s5.heroes[3]
	e5.pos = p5.pos + Vector2(60.0, -130.0)
	e5.prev_pos = e5.pos
	p5.atk_timer = 0.0
	s5.player_move = Vector2.ZERO
	if p5.attack_range + p5.radius < 150.0:
		e5.pos = p5.pos + Vector2(60.0, -60.0)
		e5.prev_pos = e5.pos
	s5.step_hero(p5, 1.0 / 60.0)
	var want: Vector2 = (e5.pos - p5.pos).normalized()
	if p5.face_dir.distance_to(want) > 0.05:
		issues.append("普攻时 face_dir 没有指向目标 %s vs %s" % [str(p5.face_dir), str(want)])
	# 挥砍期间朝向稳定：攻击帧朝目标，动作结束再回到移动方向。
	var s6 = BattleSimScript.new()
	s6.setup("fox", 0, 9907)
	var p6 = s6.player
	var e6 = s6.heroes[3]
	e6.pos = p6.pos + Vector2(60.0, -40.0)
	e6.prev_pos = e6.pos
	e6.invuln_t = 0.0
	s6.player_move = Vector2(1, 0)
	p6.atk_timer = 0.0
	s6.step_unit(p6, 1.0 / 60.0)
	var want_atk: Vector2 = (e6.pos - p6.pos).normalized()
	if p6.face_dir.distance_to(want_atk) > 0.05:
		issues.append("挥砍帧 face_dir 没有指向目标")
	s6.step_unit(p6, 1.0 / 60.0)
	if p6.face_dir.distance_to(want_atk) > 0.05:
		issues.append("挥砍期间朝向被移动方向覆盖")
	for k in range(30):
		s6.step_unit(p6, 1.0 / 60.0)
	if p6.face_dir.distance_to(Vector2(1, 0)) > 0.2:
		issues.append("挥砍结束后朝向没有回到移动方向 %s" % str(p6.face_dir))
	# 复活后朝向敌方基地。
	var s7 = BattleSimScript.new()
	s7.setup("fox", 0, 9908)
	var p7r = s7.player
	s7.kill(p7r, null)
	p7r.respawn_t = 0.0
	s7.step(0.02)
	var want_r: Vector2 = (s7.base_red.pos - p7r.pos).normalized()
	if p7r.face_dir.distance_to(want_r) > 0.05:
		issues.append("复活后 face_dir 没有朝向敌方基地")
	# 巨兽普攻朝目标。
	var s8 = BattleSimScript.new()
	s8.setup("fox", 0, 9909)
	s8.clock = 179.9
	s8.step(0.2)
	if s8.boss == null:
		issues.append("巨兽朝向测试没有生成巨兽")
	else:
		var bb = s8.boss
		var foe_b = s8.heroes[3] if bb.team == BattleSimScript.BLUE else s8.player
		bb.pos = foe_b.pos + Vector2(-60.0, 0.0)
		bb.prev_pos = bb.pos
		bb.cds = [9.0, 9.0, 9.0]
		bb.atk_timer = 0.0
		bb.stun_t = 0.0
		foe_b.invuln_t = 0.0
		s8.step_boss(bb, 0.016)
		var want_b: Vector2 = (foe_b.pos - bb.pos).normalized()
		if bb.face_dir.distance_to(want_b) > 0.05:
			issues.append("巨兽普攻 face_dir 没有指向目标")
	# 位移/旋转类技能同样吃等级成长。
	var all_ids: Array = HERO_IDS.duplicate()
	for extra in ["wolf", "hedgehog", "redpanda", "turtle", "crane"]:
		if not all_ids.has(extra):
			all_ids.append(extra)
	for gk in ["dash", "leap", "spin"]:
		var gid := ""
		var gidx := -1
		var gunlock := false
		for hid in all_ids:
			var pr = BattleSimScript.new()
			pr.setup(hid, 0, 9950, true)
			for i in range(pr.player.skills.size()):
				var sk: Dictionary = pr.player.skills[i]
				if str(sk.get("kind", "")) == gk and float(sk.get("dmg", 0.0)) > 0.0:
					gid = hid
					gidx = i
					gunlock = bool(sk.get("unlock_at_2", false))
					break
			if gidx >= 0:
				break
		if gidx < 0:
			issues.append("找不到 %s 技能用于成长测试" % gk)
			continue
		var lv_low := 2 if gunlock else 1
		var lo = BattleSimScript.new()
		lo.setup(gid, 0, 9951, true)
		var hi = BattleSimScript.new()
		hi.setup(gid, 0, 9952, true)
		lo.player.level = lv_low
		hi.player.level = 5
		lo.player_move = Vector2(1, 0)
		hi.player_move = Vector2(1, 0)
		var dmg_low := 0.0
		var dmg_high := 0.0
		if gk == "spin":
			lo.try_cast(lo.player, gidx)
			hi.try_cast(hi.player, gidx)
			dmg_low = lo.player.spin_dmg
			dmg_high = hi.player.spin_dmg
		else:
			var fa = null
			var fb = null
			for hh in lo.heroes:
				if hh.team == BattleSimScript.RED:
					fa = hh
					break
			for hh in hi.heroes:
				if hh.team == BattleSimScript.RED:
					fb = hh
					break
			fa.pos = lo.player.pos + Vector2(170.0, 0.0)
			fb.pos = hi.player.pos + Vector2(170.0, 0.0)
			fa.prev_pos = fa.pos
			fb.prev_pos = fb.pos
			fa.invuln_t = 0.0
			fb.invuln_t = 0.0
			lo.player.atk_timer = 99.0
			hi.player.atk_timer = 99.0
			var ha: float = fa.hp
			var hb: float = fb.hp
			lo.try_cast(lo.player, gidx)
			hi.try_cast(hi.player, gidx)
			for k in range(60):
				lo.step_hero(lo.player, 1.0 / 60.0)
				hi.step_hero(hi.player, 1.0 / 60.0)
				if lo.player.move_skill_t <= 0.0 and hi.player.move_skill_t <= 0.0:
					break
			dmg_low = ha - fa.hp
			dmg_high = hb - fb.hp
		var want_ratio: float = 1.4 / (1.0 + 0.10 * float(lv_low - 1))
		if dmg_low <= 0.0 or absf(dmg_high / dmg_low - want_ratio) > 0.02:
			issues.append("%s 技能强度不是 ×%.2f（%.1f→%.1f）" % [gk, want_ratio, dmg_low, dmg_high])
	return issues


func _signature_skill_checks() -> Array:
	var issues: Array = []
	# 幻影闪：不是连续位移，而是一步换位。
	var s1 = BattleSimScript.new()
	s1.setup("fox", 0, 9300)
	var p1 = s1.player
	var x0: float = p1.pos.x
	s1.player_move = Vector2.RIGHT
	p1.move_dir = Vector2.RIGHT
	s1.try_cast(p1, 1)
	if absf(p1.pos.x - x0) < 150.0:
		issues.append("幻影闪没有瞬间换位")

	# 鹤羽贯日：一条直线同时打到多个敌人。
	var s2 = BattleSimScript.new()
	s2.setup("crane", 0, 9301)
	var p2 = s2.player
	var e2 = s2.heroes[3]
	e2.pos = p2.pos + Vector2(180.0, 0.0)
	e2.prev_pos = e2.pos
	e2.invuln_t = 0.0
	var e2hp: float = e2.hp
	s2.try_cast(p2, 1)
	if e2.hp >= e2hp:
		issues.append("鹤羽贯日没有命中直线上的敌人")

	# 月链：第一次命中后可以在敌人之间继续弹。
	var s3 = BattleSimScript.new()
	s3.setup("owl", 0, 9302)
	var p3 = s3.player
	var e3a = s3.heroes[3]
	var e3b = s3.heroes[4]
	e3a.pos = p3.pos + Vector2(180.0, 0.0)
	e3b.pos = e3a.pos + Vector2(160.0, 0.0)
	e3a.prev_pos = e3a.pos
	e3b.prev_pos = e3b.pos
	var a_hp: float = e3a.hp
	var b_hp: float = e3b.hp
	s3.try_cast(p3, 1)
	if e3a.hp >= a_hp or e3b.hp >= b_hp:
		issues.append("月链没有在敌人之间弹跳")

	# 猎杀标记：被标记的目标受到更多伤害。
	var s4 = BattleSimScript.new()
	s4.setup("wolf", 0, 9303)
	var p4 = s4.player
	var e4 = s4.heroes[3]
	e4.pos = p4.pos + Vector2(140.0, 0.0)
	e4.prev_pos = e4.pos
	s4.try_cast(p4, 1)
	if e4.mark_t <= 0.0:
		issues.append("猎杀标记没有生效")
	else:
		e4.invuln_t = 0.0
		var h0: float = e4.hp
		s4.deal_damage(e4, 100.0, p4)
		var marked_dmg: float = h0 - e4.hp
		e4.mark_t = 0.0
		var h1: float = e4.hp
		s4.deal_damage(e4, 100.0, p4)
		if h1 - e4.hp >= marked_dmg:
			issues.append("猎杀标记没有提高伤害")

	# 嘲讽：敌人被强制把目标换成乌龟。
	var s5 = BattleSimScript.new()
	s5.setup("turtle", 0, 9304)
	var p5 = s5.player
	var e5 = s5.heroes[3]
	e5.pos = p5.pos + Vector2(150.0, 0.0)
	e5.prev_pos = e5.pos
	s5.try_cast(p5, 1)
	if e5.taunt_t <= 0.0 or e5.taunt_src != p5:
		issues.append("潮汐嘲讽没有拉住敌人")

	# 震慑咆哮：周围敌人进入恐惧。
	var s6 = BattleSimScript.new()
	s6.setup("tiger", 0, 9305)
	var p6 = s6.player
	var e6 = s6.heroes[3]
	e6.pos = p6.pos + Vector2(150.0, 0.0)
	e6.prev_pos = e6.pos
	s6.try_cast(p6, 1)
	if e6.fear_t <= 0.0 or e6.fear_src != p6:
		issues.append("震慑咆哮没有吓退敌人")

	# 滚动刺球：旋身期间持续伤害身边敌人。
	var s7 = BattleSimScript.new()
	s7.setup("hedgehog", 0, 9306)
	var p7 = s7.player
	p7.level = 2
	var e7 = s7.heroes[3]
	e7.pos = p7.pos + Vector2(90.0, 0.0)
	e7.prev_pos = e7.pos
	e7.invuln_t = 0.0
	s7.try_cast(p7, 2)
	if p7.spin_t <= 0.0:
		issues.append("滚动刺球没有进入旋身状态")
	else:
		var h7: float = e7.hp
		s7.step_hero(p7, 0.35)
		if e7.hp >= h7:
			issues.append("滚动刺球没有造成持续伤害")

	# 竹叶陷阱：延时触发并定身。
	var s8 = BattleSimScript.new()
	s8.setup("redpanda", 0, 9307)
	var p8 = s8.player
	var e8 = s8.heroes[3]
	e8.pos = p8.pos + Vector2(170.0, 0.0)
	e8.prev_pos = e8.pos
	e8.invuln_t = 0.0
	s8.try_cast(p8, 1)
	var h8: float = e8.hp
	s8.step_pending(0.8)
	if e8.hp >= h8 or e8.stun_t <= 0.0:
		issues.append("竹叶陷阱没有定身或伤害")

	# 回旋尖刺：飞出折返后可再次命中。
	var s9 = BattleSimScript.new()
	s9.setup("hedgehog", 0, 9308)
	var p9 = s9.player
	var e9 = s9.heroes[3]
	e9.pos = p9.pos + Vector2(180.0, 0.0)
	e9.prev_pos = e9.pos
	e9.invuln_t = 0.0
	var h9: float = e9.hp
	s9.try_cast(p9, 0)
	for k in range(90):
		s9.step_projectiles(1.0 / 60.0)
	if e9.hp >= h9:
		issues.append("回旋尖刺没有命中")

	# 再生水域：友军站在水里持续回血。
	var s10 = BattleSimScript.new()
	s10.setup("axolotl", 0, 9309)
	var p10 = s10.player
	p10.level = 2
	var a10 = s10.heroes[1]
	a10.hp = a10.max_hp * 0.5
	a10.pos = p10.pos + Vector2(60.0, 0.0)
	a10.prev_pos = a10.pos
	s10.try_cast(p10, 2)
	var z10 = s10.make_zone(a10.pos, 220.0, 4.0, 0.0, p10.team, Color.WHITE)
	z10.heal_pct = 0.05
	s10.zones.append(z10)
	var ahp: float = a10.hp
	s10.step_zones(0.5)
	if a10.hp <= ahp:
		issues.append("再生水域没有治疗友军")

	return issues


class JungleProbe extends BattleSim:
	var jg_kills := 0

	func kill(target, killer) -> void:
		if target.kind == JUNGLE and killer != null and killer.is_jungler:
			jg_kills += 1
		super(target, killer)


func _dist_to_path(p: Vector2, path: Array) -> float:
	var best := 1.0e20
	for i in range(path.size() - 1):
		var a: Vector2 = path[i]
		var b: Vector2 = path[i + 1]
		var ab: Vector2 = b - a
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
		best = minf(best, (a + ab * t).distance_to(p))
	return best


func _map3_checks() -> Array:
	# 4.31：3v3 地图加宽到 3600×1600，双方外塔拉开到 1100，检查数据全部落位。
	var issues: Array = []
	var sim = BattleSimScript.new()
	sim.setup("fox", 0, 9510)
	if absf(sim.map_w - 3600.0) > 0.1 or absf(sim.map_h - 1600.0) > 0.1:
		issues.append("3v3 地图不是 3600×1600（实际 %.0fx%.0f）" % [sim.map_w, sim.map_h])
	if sim.lane.size() != 7:
		issues.append("3v3 兵线点数不是 7：%d" % sim.lane.size())
	if sim.towers_blue.size() != 2 or sim.towers_red.size() != 2:
		issues.append("3v3 防御塔数量不是 2v2")
	else:
		var b0 = sim.towers_blue[0]
		var b1 = sim.towers_blue[1]
		var r0 = sim.towers_red[0]
		var r1 = sim.towers_red[1]
		var gap: float = b0.pos.distance_to(r0.pos)
		if gap < 1000.0:
			issues.append("3v3 外塔间距 %.0f < 1000" % gap)
		if b0.pos.x <= b1.pos.x:
			issues.append("蓝方外塔没有比内塔更靠前")
		if r0.pos.x >= r1.pos.x:
			issues.append("红方外塔没有比内塔更靠前")
		for t in [b0, b1, r0, r1]:
			if _dist_to_path(t.pos, sim.lane) > 2.0:
				issues.append("3v3 防御塔不在兵线上：%s" % str(t.pos))
	if sim.potions.size() != 2:
		issues.append("3v3 药剂不是 2 瓶")
	else:
		for p in sim.potions:
			if _dist_to_path(p.pos, sim.lane) > 2.0:
				issues.append("3v3 药剂不在兵线上：%s" % str(p.pos))
		if sim.towers_blue.size() == 2 and sim.potions[0].pos.x >= sim.towers_blue[0].pos.x:
			issues.append("蓝方药剂不在外塔后方")
		if sim.towers_red.size() == 2 and sim.potions[1].pos.x <= sim.towers_red[0].pos.x:
			issues.append("红方药剂不在外塔后方")
	return issues


func _map_checks() -> Array:
	var issues: Array = []
	var sim = BattleSimScript.new()
	sim.setup("fox", 0, 9500, true)
	if sim.map_w != 3600.0 or sim.map_h != 3600.0:
		issues.append("5v5 地图不是 3600×3600（实际 %.0fx%.0f）" % [sim.map_w, sim.map_h])
	if sim.lane_paths.size() != 3:
		issues.append("5v5 不是三条路")
	# 塔位置：蓝塔在路径 30-45%，红塔在 55-70%。
	for l in range(mini(3, sim.lane_paths.size())):
		var path: Array = sim.lane_paths[l]
		if path.size() < 7:
			issues.append("第 %d 路点数不足" % l)
			continue
		var total: float = sim.path_length(path)
		var bp: float = sim.lane_progress(l, sim.towers_blue[l].pos) / total
		var rp: float = sim.lane_progress(l, sim.towers_red[l].pos) / total
		if bp < 0.30 or bp > 0.45:
			issues.append("第 %d 路蓝塔位置 %.2f 不在 30-45%%" % [l, bp])
		if rp < 0.55 or rp > 0.70:
			issues.append("第 %d 路红塔位置 %.2f 不在 55-70%%" % [l, rp])
		if absf(sim.lane_progress(l, path[0])) > 1.0:
			issues.append("第 %d 路起点进度不是 0" % l)
		if absf(sim.lane_progress(l, path[path.size() - 1]) - total) > 1.0:
			issues.append("第 %d 路终点进度不是全长" % l)
		var mid: Vector2 = path[3]
		if sim.point_at_progress(l, sim.lane_progress(l, mid)).distance_to(mid) > 2.0:
			issues.append("第 %d 路进度往返不一致" % l)
	# 旋转对称：上路↔下路，中路自对称。
	for l in range(3):
		var pb: Array = sim.lane_paths[l]
		var pr: Array = sim.lane_paths[2 - l]
		for i in range(pb.size()):
			var src: Vector2 = pb[i]
			var mirror := Vector2(sim.map_w - src.x, sim.map_h - src.y)
			var dst: Vector2 = pr[pr.size() - 1 - i]
			if mirror.distance_to(dst) > 1.0:
				issues.append("第 %d 路不满足 180° 旋转对称" % l)
				break
	# 营地：离兵线 ≥220；河蟹在河道、野猪/灰狼离河道 ≥300；镜像成对。
	for u in sim.units:
		if u.kind != BattleSimScript.JUNGLE:
			continue
		var lane_min := 1.0e20
		for l in range(3):
			lane_min = minf(lane_min, _dist_to_path(u.pos, sim.lane_paths[l]))
		if lane_min < 220.0:
			issues.append("%s 离兵线太近 %.0f" % [u.display_name, lane_min])
		var river_d: float = _dist_to_path(u.pos, sim.river)
		if u.jungle_kind == "crab":
			if river_d > 130.0:
				issues.append("河蟹不在河道里 %.0f" % river_d)
		elif river_d < 300.0:
			issues.append("%s 离河道太近 %.0f" % [u.display_name, river_d])
		var mirror_c := Vector2(sim.map_w - u.pos.x, sim.map_h - u.pos.y)
		var found := false
		for o in sim.units:
			if o.kind == BattleSimScript.JUNGLE and o.jungle_kind == u.jungle_kind \
					and o.pos.distance_to(mirror_c) < 1.0:
				found = true
				break
		if not found:
			issues.append("%s 缺少镜像营地" % u.display_name)
	# 30 秒实跑：三路都有小兵，且上/下路确实走了竖直段。
	var sim2 = BattleSimScript.new()
	sim2.setup("fox", 0, 9501, true)
	var top_vertical := false
	var bot_vertical := false
	for k in range(1800):
		sim2.step(1.0 / 60.0)
		for m in sim2.minions:
			if m.lane_id == 0 and m.pos.x < sim2.map_w * 0.18 and m.pos.y < sim2.map_h * 0.60:
				top_vertical = true
			if m.lane_id == 2 and m.pos.y > sim2.map_h * 0.82 and m.pos.x > sim2.map_w * 0.625:
				bot_vertical = true
	if sim2.minions.size() == 0:
		issues.append("5v5 30 秒没有小兵")
	for l in range(3):
		var seen := false
		for m in sim2.minions:
			if m.lane_id == l:
				seen = true
				break
		if not seen:
			issues.append("第 %d 路 30 秒内没有小兵" % l)
	if not top_vertical:
		issues.append("上路小兵没有经过竖直段")
	if not bot_vertical:
		issues.append("下路小兵没有经过竖直段")
	return issues


func _jungle_checks() -> Array:
	var issues: Array = []
	var sim = BattleSimScript.new()
	sim.setup("fox", 0, 9600, true)
	var junglers := 0
	var jg = null
	for h in sim.heroes:
		if h.is_jungler:
			junglers += 1
			if h.team == BattleSimScript.BLUE:
				jg = h
	if junglers != 2 or jg == null:
		issues.append("5v5 打野位配置不对 junglers=%d" % junglers)
		return issues
	# 猎狼 buff：经验、增伤计时、实测伤害。
	var wolf_camp = null
	for u in sim.units:
		if u.kind == BattleSimScript.JUNGLE and u.jungle_kind == "wolf":
			wolf_camp = u
			break
	if wolf_camp == null:
		issues.append("找不到灰狼营地")
		return issues
	sim.deal_damage(wolf_camp, 99999.0, jg)
	if jg.buff_dmg_t < 19.0 or jg.buff_dmg_pct < 0.09:
		issues.append("猎狼增益没有生效 t=%.1f pct=%.2f" % [jg.buff_dmg_t, jg.buff_dmg_pct])
	var foe = null
	for h in sim.heroes:
		if h.team == BattleSimScript.RED:
			foe = h
			break
	foe.invuln_t = 0.0
	foe.shield = 0.0
	foe.mark_t = 0.0
	var fhp: float = foe.hp
	sim.deal_damage(foe, 100.0, jg)
	var dealt: float = fhp - foe.hp
	if dealt < 109.0 or dealt > 111.0:
		issues.append("猎狼增益伤害不是 ×1.10，实际 %.1f" % dealt)
	# 迅捷蟹 buff：移速 ×1.15。
	var crab = null
	for u in sim.units:
		if u.kind == BattleSimScript.JUNGLE and u.jungle_kind == "crab":
			crab = u
			break
	if crab != null:
		sim.deal_damage(crab, 99999.0, jg)
		var spd: float = sim.speed_of(jg)
		if jg.buff_speed_t <= 0.0 or absf(spd - jg.move_speed * 1.15) > 1.0:
			issues.append("迅捷蟹增益移速不对 %.1f" % spd)
	# 助攻经验：700 内队友分一半。
	var ally = null
	for h in sim.heroes:
		if h.team == BattleSimScript.BLUE and h != jg:
			ally = h
			break
	var boar = null
	for u in sim.units:
		if u.kind == BattleSimScript.JUNGLE and u.jungle_kind == "boar" and u.is_alive():
			boar = u
			break
	if boar != null and ally != null:
		ally.pos = boar.pos + Vector2(120, 0)
		var axp: float = ally.xp
		sim.deal_damage(boar, 99999.0, jg)
		if ally.xp - axp < 40.0:
			issues.append("野怪助攻经验没有给到队友 %.0f" % (ally.xp - axp))
	# 营地清状态并按时刷新。
	if boar != null:
		boar.mark_t = 2.0
		sim.step_unit(boar, 46.0)
		if not boar.is_alive() or boar.mark_t > 0.0:
			issues.append("营地 45 秒没有满血刷新或标记没清")
	# 90 秒实跑：打野必须真的刷野。
	var probe = JungleProbe.new()
	probe.setup("fox", 0, 9700, true)
	var blue_jg = null
	for h in probe.heroes:
		if h.team == BattleSimScript.BLUE and h.is_jungler:
			blue_jg = h
	var jungle_samples := 0
	var jungle_ok := 0
	var enemy_half := 0
	for k in range(5400):
		probe.step(1.0 / 60.0)
		if k % 120 == 0 and probe.clock <= 60.0 and blue_jg != null:
			jungle_samples += 1
			var lane_min := 1.0e20
			for l in range(3):
				lane_min = minf(lane_min, _dist_to_path(blue_jg.pos, probe.lane_paths[l]))
			if lane_min > 200.0:
				jungle_ok += 1
			if blue_jg.is_alive() and blue_jg.fear_t <= 0.0 and blue_jg.taunt_t <= 0.0 \
					and blue_jg.pos.distance_to(probe.base_red.pos) + 100.0 < blue_jg.pos.distance_to(probe.base_blue.pos):
				enemy_half += 1
	var ratio: float = float(jungle_ok) / maxf(1.0, float(jungle_samples))
	if probe.jg_kills < 3:
		issues.append("打野 90 秒击杀营地不足 3，实际 %d" % probe.jg_kills)
	# 跨野区转场会经过兵线，取 50% 作为下限；关键是绝不进敌方半场。
	if ratio < 0.5:
		issues.append("打野前 60 秒在野区时间不足 50%%，实际 %.0f%%" % (ratio * 100.0))
	if enemy_half > 0:
		issues.append("打野进入了敌方半场 %d 次采样" % enemy_half)
	if blue_jg != null and blue_jg.level < 2:
		issues.append("打野前 60 秒没有到 2 级")
	return issues


func _fix_checks() -> Array:
	var issues: Array = []
	# 药剂守卫：拆上路塔只影响上路药剂。
	var s1 = BattleSimScript.new()
	s1.setup("fox", 0, 9800, true)
	s1.kill(s1.towers_blue[0], null)
	s1.step_potions(0.02)
	var active := 0
	for p in s1.potions:
		if p.team == BattleSimScript.BLUE and p.active:
			active += 1
	if active != 2:
		issues.append("拆上路塔后蓝方仍活跃药剂不是 2，实际 %d" % active)
	# 5v5 血瓶贴到塔后半个路段（上下 450 / 中 318），不再离塔 636–900。
	for p in s1.potions:
		if p.guard == null:
			continue
		var lid := int(p.guard.lane_id)
		var path: Array = s1.lane_paths[lid]
		if path.size() < 3:
			continue
		var half: float = 0.0
		if p.team == BattleSimScript.BLUE:
			half = path[1].distance_to(path[2]) * 0.5
		else:
			half = path[path.size() - 2].distance_to(path[path.size() - 3]) * 0.5
		var pd: float = p.pos.distance_to(p.guard.pos)
		if absf(pd - half) > 2.0:
			issues.append("5v5 %d 路血瓶离塔 %.0f（应 %.0f）" % [lid, pd, half])
	# 复活清状态。
	var s2 = BattleSimScript.new()
	s2.setup("hedgehog", 0, 9801, true)
	var hh = s2.player
	hh.spin_t = 2.0
	hh.mark_t = 3.0
	hh.fear_t = 1.0
	hh.taunt_t = 1.0
	hh.buff_dmg_t = 5.0
	hh.buff_speed_t = 5.0
	s2.kill(hh, null)
	hh.respawn_t = 0.0
	s2.step(0.02)
	if hh.spin_t > 0.0 or hh.mark_t > 0.0 or hh.fear_t > 0.0 or hh.taunt_t > 0.0 \
			or hh.buff_dmg_t > 0.0 or hh.buff_speed_t > 0.0:
		issues.append("复活没有清干净状态")
	# 兵线加速时机：5v5 最后 45 秒（435s）才加速。
	var s3 = BattleSimScript.new()
	s3.setup("fox", 0, 9802, true)
	s3.clock = 430.0
	s3.wave_t = 0.001
	s3.step(0.01)
	if absf(s3.wave_t - 18.0) > 0.5:
		issues.append("5v5 430s 兵线提前加速 wave_t=%.1f" % s3.wave_t)
	s3.clock = 440.0
	s3.wave_t = 0.001
	s3.step(0.01)
	if absf(s3.wave_t - 9.0) > 0.5:
		issues.append("5v5 440s 兵线没有加速 wave_t=%.1f" % s3.wave_t)
	# 5v5 节奏：4:00 出巨兽、5:00 终极对决、8:00 结算；3v3 保持 3:00 / 4:45。
	if absf(s3.match_cap - 480.0) > 0.01 or absf(s3.sudden_death_time - 300.0) > 0.01 \
			or absf(s3.boss_time - 240.0) > 0.01:
		issues.append("5v5 节奏不是 240/300/480 boss=%.1f cap=%.1f sd=%.1f" %
			[s3.boss_time, s3.match_cap, s3.sudden_death_time])
	var s3b = BattleSimScript.new()
	s3b.setup("fox", 0, 9812, true)
	s3b.clock = 239.0
	s3b.step(0.2)
	if s3b.boss != null or s3b.sudden_death:
		issues.append("5v5 239s 提前出现巨兽/终极对决")
	var s3c = BattleSimScript.new()
	s3c.setup("fox", 0, 9813, true)
	s3c.clock = 239.9
	s3c.step(0.2)
	if s3c.boss == null:
		issues.append("5v5 240s 没有出现巨兽")
	if s3c.sudden_death:
		issues.append("5v5 240s 巨兽与终极对决没有解耦")
	s3c.clock = 299.9
	var boss_before = s3c.boss
	s3c.step(0.2)
	if not s3c.sudden_death:
		issues.append("5v5 300s 没有进入终极对决")
	if s3c.boss != boss_before:
		issues.append("5v5 终极对决重复生成巨兽")
	# 狼嚎只标记单位，不打塔。
	var s4 = BattleSimScript.new()
	s4.setup("wolf", 0, 9803, true)
	var p4 = s4.player
	var rt = s4.towers_red[0]
	p4.pos = rt.pos + Vector2(-150, 0)
	var near_4 = null
	for h in s4.heroes:
		if h.team == BattleSimScript.RED:
			near_4 = h
			break
	near_4.pos = rt.pos + Vector2(60, 0)
	near_4.prev_pos = near_4.pos
	p4.cds = [0.0, 0.0, 0.0]
	var thp: float = rt.hp
	s4.try_cast(p4, 1)
	if absf(rt.hp - thp) > 0.01 or rt.mark_t > 0.0:
		issues.append("狼嚎打到了塔 hp %.0f->%.0f mark=%.1f" % [thp, rt.hp, rt.mark_t])
	var marked_hero = null
	for h in s4.heroes:
		if h.team == BattleSimScript.RED and h.mark_t > 0.0:
			marked_hero = h
			break
	if marked_hero == null:
		issues.append("狼嚎没有标记到英雄")
	# 陷阱预判：移动目标也能踩中。
	var s5 = BattleSimScript.new()
	s5.setup("redpanda", 0, 9804, true)
	var p5 = s5.player
	var v5 = null
	for h in s5.heroes:
		if h.team == BattleSimScript.RED:
			v5 = h
			break
	v5.pos = p5.pos + Vector2(300, 0)
	v5.prev_pos = v5.pos
	v5.move_dir = Vector2(0, 1)
	p5.cds = [0.0, 0.0, 0.0]
	s5.try_cast(p5, 1)
	var vhp: float = v5.hp
	v5.pos += Vector2(0, v5.move_speed * 0.55 * 0.8)
	s5.step_pending(0.6)
	if v5.hp >= vhp:
		issues.append("陷阱预判后仍打不中移动目标")
	# 再生水域放在残血队友脚下。
	var s6 = BattleSimScript.new()
	s6.setup("axolotl", 0, 9805, true)
	var p6 = s6.player
	p6.level = 2
	var a6 = null
	for h in s6.heroes:
		if h.team == BattleSimScript.BLUE and h != p6:
			a6 = h
			break
	a6.hp = a6.max_hp * 0.4
	a6.pos = p6.pos + Vector2(300, 0)
	a6.prev_pos = a6.pos
	p6.cds = [0.0, 0.0, 0.0]
	s6.try_cast(p6, 2)
	if s6.zones.is_empty() or s6.zones[s6.zones.size() - 1].pos.distance_to(a6.pos) > 20.0:
		issues.append("再生水域没有落在残血队友脚下")
	# 回旋尖刺三连。
	var s7 = BattleSimScript.new()
	s7.setup("hedgehog", 0, 9806, true)
	var p7 = s7.player
	var boom_count := 0
	s7.try_cast(p7, 0)
	for p in s7.shots:
		if p.boom:
			boom_count += 1
	if boom_count != 3:
		issues.append("回旋尖刺一次只飞出 %d 把" % boom_count)
	# 狼跃身后。
	var s8 = BattleSimScript.new()
	s8.setup("wolf", 0, 9807, true)
	var p8 = s8.player
	p8.level = 2
	var e8 = null
	for h in s8.heroes:
		if h.team == BattleSimScript.RED:
			e8 = h
			break
	e8.pos = p8.pos + Vector2(220, 0)
	e8.prev_pos = e8.pos
	s8.try_cast(p8, 2)
	for k in range(40):
		s8.step_hero(p8, 1.0 / 60.0)
		if p8.move_skill_t <= 0.0:
			break
	if p8.pos.x < e8.pos.x + 60.0 or p8.pos.x > e8.pos.x + 130.0:
		issues.append("猎影突袭没有落到目标身后 x=%.0f" % (p8.pos.x - e8.pos.x))
	# 尖刺伏击：无敌 + 下一击强化。
	var s9 = BattleSimScript.new()
	s9.setup("hedgehog", 0, 9808, true)
	var p9 = s9.player
	s9.try_cast(p9, 1)
	if p9.invuln_t <= 0.0 or p9.vanish_t <= 0.0:
		issues.append("尖刺伏击没有无敌窗口")
	s9.step_unit(p9, 0.9)
	if p9.ambush_t <= 0.0:
		issues.append("伏击结束后没有强化窗口")
	var dummy9 = null
	for h in s9.heroes:
		if h.team == BattleSimScript.RED:
			dummy9 = h
			break
	dummy9.invuln_t = 0.0
	var dhp: float = dummy9.hp
	s9.hit_with_fx(dummy9, 100.0, p9)
	var ambush_dmg: float = dhp - dummy9.hp
	if ambush_dmg < 175.0 or ambush_dmg > 185.0:
		issues.append("伏击首击不是 ×1.8，实际 %.1f" % ambush_dmg)
	# 5v5 终极对决仍保护水晶；拆两塔后才开放。
	var s10 = BattleSimScript.new()
	s10.setup("fox", 0, 9809, true)
	s10.sudden_death = true
	s10.clock = 181.0
	var bhp: float = s10.base_red.hp
	s10.deal_damage(s10.base_red, 500.0, s10.player)
	if s10.base_red.hp < bhp - 0.01:
		issues.append("5v5 终极对决水晶保护失效")
	s10.deal_damage(s10.towers_red[0], 99999.0, s10.player)
	s10.deal_damage(s10.towers_red[1], 99999.0, s10.player)
	s10.deal_damage(s10.base_red, 500.0, s10.player)
	if s10.base_red.hp >= bhp - 0.01:
		issues.append("5v5 拆两塔后水晶仍免疫")
	# 5v5 水晶射程/攻击与 3v3 不同。
	if s10.base_red.attack_range != 360.0 or s10.base_red.dmg != 90.0:
		issues.append("5v5 水晶数值不是 90/360")
	var s11 = BattleSimScript.new()
	s11.setup("fox", 0, 9810)
	if s11.base_red.attack_range != 400.0 or s11.base_red.dmg != 120.0:
		issues.append("3v3 水晶数值被误改")
	# 阵容多样性：10 个 seed 至少 5 种蓝方阵容。
	var comps: Dictionary = {}
	for seed_value in range(10):
		var s12 = BattleSimScript.new()
		s12.setup("fox", 0, 9820 + seed_value, true)
		var ids: Array = []
		for h in s12.heroes:
			if h.team == BattleSimScript.BLUE:
				ids.append(h.hero_id)
		ids.sort()
		comps[",".join(ids)] = true
	if comps.size() < 5:
		issues.append("10 局只有 %d 种蓝方阵容" % comps.size())
	# 刺刺与尖尖不再同模。
	var s13 = BattleSimScript.new()
	s13.setup("cat", 0, 9811, true)
	var cat_def: Dictionary = s13.defs_by_id.get("cat", {})
	var hedge_def: Dictionary = s13.defs_by_id.get("hedgehog", {})
	var diff_count := 0
	for field in ["hp", "dmg", "range", "atk_interval", "move_speed"]:
		if absf(float(cat_def.get(field, 0)) - float(hedge_def.get(field, 0))) > 0.001:
			diff_count += 1
	if diff_count < 4:
		issues.append("刺刺与尖尖属性仍然雷同，仅 %d 项不同" % diff_count)
	if str(hedge_def.get("skills", [])[1].get("kind", "")) != "vanish":
		issues.append("刺刺二技能不是尖刺伏击")
	issues += _targeting_checks()
	issues += _role_skill_checks()
	issues += _composition_checks()
	return issues


func _composition_checks() -> Array:
	# 4.56 职业唯一阵容（参考王者荣耀）：玩家职业不进队友池、同队职业互不重复、
	# 英雄不重复、5v5 双方各恰好一名打野（刺客→战士→坦克兜底）。
	var issues: Array = []
	var all_ids := ["tiger", "fox", "rabbit", "bear", "frog", "cat", "panda", "owl", "axolotl",
		"deer", "turtle", "hedgehog", "redpanda", "wolf", "crane",
		"monkey", "elephant", "penguin", "sheep", "bat",
		"croc", "giraffe", "raccoon", "koala", "peacock",
		"qilin", "azure_dragon", "white_tiger", "vermilion_bird", "black_tortoise",
		"bee", "squirrel", "chameleon", "firefly", "rhino",
		"dolphin", "sloth", "octopus", "spider", "eagle"]
	for mode5 in [false, true]:
		var want := 5 if mode5 else 3
		var tag := "5v5" if mode5 else "3v3"
		for id in all_ids:
			var sim = BattleSimScript.new()
			sim.setup(str(id), 0, 9910, mode5)
			var mine := str(sim.defs_by_id.get(str(id), {}).get("role", ""))
			var blue_roles: Dictionary = {}
			var red_roles: Dictionary = {}
			var seen: Dictionary = {}
			var jg_b := 0
			var jg_r := 0
			for h in sim.heroes:
				if seen.has(h.hero_id):
					issues.append("%s %s 英雄重复 %s" % [tag, id, h.hero_id])
				seen[h.hero_id] = true
				var r := str(h.def.get("role", ""))
				if h.team == BattleSimScript.BLUE:
					blue_roles[r] = true
					if h.hero_id != str(id) and r == mine:
						issues.append("%s %s 同队还有同职业 %s" % [tag, id, h.hero_id])
				else:
					red_roles[r] = true
				if h.is_jungler:
					if h.team == BattleSimScript.BLUE:
						jg_b += 1
					else:
						jg_r += 1
			if blue_roles.size() != want:
				issues.append("%s %s 蓝方职业未全不重复（%d/%d 种）" % [tag, id, blue_roles.size(), want])
			if red_roles.size() != want:
				issues.append("%s %s 红方职业未全不重复（%d/%d 种）" % [tag, id, red_roles.size(), want])
			if mode5 and (jg_b != 1 or jg_r != 1):
				issues.append("%s %s 打野位不对 蓝 %d 红 %d" % [tag, id, jg_b, jg_r])
	return issues


func _role_skill_checks() -> Array:
	# 4.53 技能职业匹配：射手补位移、法师改远程后的机制真效校验。
	var issues: Array = []
	# 尖尖猫扑：冲刺位移，结束时确实朝面向方向带出一截。
	var s1 = BattleSimScript.new()
	s1.setup("cat", 0, 9400)
	var p1 = s1.player
	var x1: float = p1.pos.x
	s1.player_move = Vector2.RIGHT
	p1.move_dir = Vector2.RIGHT
	s1.try_cast(p1, 1)
	for k in range(140):
		s1.step_hero(p1, DT)
		if p1.cds[1] > 0.0 and p1.move_skill_t <= 0.0:
			break
	if p1.pos.x <= x1 + 80.0:
		issues.append("尖尖猫扑没有朝面向冲刺")
	# 彩彩隐身伏击：释放即前窜一截并进入无敌。
	var s2 = BattleSimScript.new()
	s2.setup("chameleon", 0, 9401)
	var p2 = s2.player
	var x2: float = p2.pos.x
	s2.player_move = Vector2.RIGHT
	p2.move_dir = Vector2.RIGHT
	s2.try_cast(p2, 1)
	for k in range(140):
		s2.step_hero(p2, DT)
		if p2.cds[1] > 0.0:
			break
	if p2.pos.x <= x2 + 100.0:
		issues.append("彩彩隐身伏击没有前冲")
	if p2.invuln_t <= 0.0:
		issues.append("彩彩隐身伏击没有无敌")
	# 闪闪萤光闪：一步换位的瞬移距离。
	var s3 = BattleSimScript.new()
	s3.setup("firefly", 0, 9402)
	var p3 = s3.player
	var x3: float = p3.pos.x
	s3.player_move = Vector2.RIGHT
	p3.move_dir = Vector2.RIGHT
	s3.try_cast(p3, 1)
	for k in range(140):
		s3.step_hero(p3, DT)
		if p3.cds[1] > 0.0:
			break
	if absf(p3.pos.x - x3) < 150.0:
		issues.append("闪闪萤光闪没有瞬间换位")
	# 冰冰暴风雪：落点型 multi，施法后排出多个待落点。
	var s4 = BattleSimScript.new()
	s4.setup("penguin", 0, 9403)
	var p4 = s4.player
	p4.level = 2
	var foe4 = s4.heroes[3]
	foe4.pos = p4.pos + Vector2(220, 0)
	foe4.prev_pos = foe4.pos
	s4.try_cast(p4, 2)
	for k in range(100):
		s4.step_hero(p4, DT)
		if s4.pending.size() > 0:
			break
	if s4.pending.size() < 3:
		issues.append("冰冰暴风雪不是多段落点（%d）" % s4.pending.size())
	# 阿翎开屏：护盾与反伤即时生效。
	var s5 = BattleSimScript.new()
	s5.setup("peacock", 0, 9404)
	var p5 = s5.player
	s5.try_cast(p5, 1)
	if p5.shield <= 0.0:
		issues.append("阿翎开屏没有护盾")
	# 怒犀狂奔（4.55）：长距离冲刺，落点撞飞眩晕并留下裂谷。
	var s7 = BattleSimScript.new()
	s7.setup("rhino", 0, 9406)
	var p7 = s7.player
	p7.level = 2
	var e7 = s7.heroes[3]
	e7.pos = p7.pos + Vector2(430, 0)
	e7.prev_pos = e7.pos
	e7.invuln_t = 0.0
	e7.stun_t = 10.0
	var z7: int = s7.zones.size()
	var x7: float = p7.pos.x
	s7.player_move = Vector2.RIGHT
	p7.move_dir = Vector2.RIGHT
	s7.try_cast(p7, 2)
	if p7.move_skill_t <= 0.0:
		issues.append("怒犀狂奔没有进入冲刺")
	var hp7: float = e7.hp
	for k in range(90):
		s7.step_hero(p7, DT)
		if p7.move_skill_t <= 0.0 and p7.cds[2] > 0.0:
			break
	if p7.pos.x < x7 + 500.0:
		issues.append("怒犀狂奔冲刺距离不足")
	if s7.zones.size() <= z7:
		issues.append("怒犀狂奔没有留下裂谷")
	if e7.hp >= hp7:
		issues.append("怒犀狂奔落点没有伤害")
	# 万蜂风暴（4.54）：蜂群列队前推，路径敌人吃初次伤害并中毒跳伤，超程后消散。
	var s6 = BattleSimScript.new()
	s6.setup("bee", 0, 9405)
	var p6 = s6.player
	p6.level = 2
	var e6 = s6.heroes[3]
	e6.pos = p6.pos + Vector2(180, 0)
	e6.prev_pos = e6.pos
	e6.invuln_t = 0.0
	e6.stun_t = 12.0
	s6.player_move = Vector2.RIGHT
	p6.move_dir = Vector2.RIGHT
	s6.try_cast(p6, 2)
	if s6.swarms.size() != 1:
		issues.append("万蜂风暴没有生成蜂群")
	else:
		var hp0: float = e6.hp
		for k in range(46):
			s6.step(DT)
		if e6.hp >= hp0:
			issues.append("蜂群没有造成初次伤害")
		if e6.poison_t <= 0.0:
			issues.append("蜂群没有挂毒")
		var hp1: float = e6.hp
		for k in range(40):
			s6.step(DT)
		if e6.hp >= hp1:
			issues.append("蜂毒没有持续跳伤")
		for k in range(220):
			s6.step(DT)
		if s6.swarms.size() != 0:
			issues.append("蜂群超程后没有消散")
	return issues


func _targeting_checks() -> Array:
	var issues: Array = []
	# 1) 普攻优先英雄，其次补残血小兵，并有目标粘性。
	var s = BattleSimScript.new()
	s.setup("fox", 0, 9955)
	var p = s.player
	p.pos = Vector2(1000, 1200)
	p.prev_pos = p.pos
	var foe = null
	for h in s.heroes:
		if h.team == BattleSimScript.RED:
			foe = h
			break
	foe.pos = p.pos + Vector2(180, 0)
	foe.prev_pos = foe.pos
	foe.invuln_t = 0.0
	var mins: Array = []
	s.spawn_wave(BattleSimScript.RED)
	for m in s.minions:
		if m.is_alive() and m.team == BattleSimScript.RED and m.kind == BattleSimScript.MINION:
			mins.append(m)
		if mins.size() >= 2:
			break
	if mins.size() < 2:
		issues.append("目标测试没有生成小兵")
	else:
		for m in mins:
			m.pos = Vector2(400, 300)
			m.prev_pos = m.pos
		mins[0].pos = p.pos + Vector2(60, 20)
		mins[0].prev_pos = mins[0].pos
		mins[1].pos = p.pos + Vector2(90, -20)
		mins[1].prev_pos = mins[1].pos
		var pick = s.pick_attack_target(p)
		if pick != foe:
			issues.append("普攻没有优先敌方英雄")
		foe.pos = p.pos + Vector2(1400, 0)
		foe.prev_pos = foe.pos
		mins[0].hp = mins[0].max_hp * 0.2
		mins[1].hp = mins[1].max_hp * 0.9
		pick = s.pick_attack_target(p)
		if pick != mins[0]:
			issues.append("普攻没有先补残血小兵")
		mins[0].hp = mins[0].max_hp * 0.5
		mins[1].hp = mins[1].max_hp * 0.5
		p.atk_target = mins[1]
		pick = s.pick_attack_target(p)
		if pick != mins[1]:
			issues.append("普攻锁定目标没有粘性")
	# 2) 远程普攻弹道追踪移动目标。
	var s2 = BattleSimScript.new()
	s2.setup("rabbit", 0, 9956)
	var p2 = s2.player
	p2.pos = Vector2(900, 1200)
	p2.prev_pos = p2.pos
	var e2 = null
	for h in s2.heroes:
		if h.team == BattleSimScript.RED:
			e2 = h
			break
	e2.pos = p2.pos + Vector2(240, 0)
	e2.prev_pos = e2.pos
	e2.invuln_t = 0.0
	e2.move_dir = Vector2(0, 1)
	for m in s2.minions:
		m.pos = Vector2(200, 200)
		m.prev_pos = m.pos
	var hp_before: float = e2.hp
	p2.atk_timer = 0.0
	s2.step_hero(p2, 0.016)
	if s2.shots.is_empty():
		issues.append("远程普攻没有发射弹道")
	else:
		for i in range(40):
			s2.step_projectiles(0.016)
		if e2.hp >= hp_before - 0.01:
			issues.append("远程普攻弹道没有追踪命中")
	# 3) 技能优先瞄英雄，并对移动目标做提前量。
	var s3 = BattleSimScript.new()
	s3.setup("fox", 0, 9957)
	var p3 = s3.player
	p3.pos = Vector2(900, 1200)
	p3.prev_pos = p3.pos
	p3.move_dir = Vector2(0, 1)
	var e3 = null
	for h in s3.heroes:
		if h.team == BattleSimScript.RED:
			e3 = h
			break
	e3.pos = p3.pos + Vector2(320, 0)
	e3.prev_pos = e3.pos
	e3.invuln_t = 0.0
	var m3 = null
	for m in s3.minions:
		if m.is_alive() and m.team == BattleSimScript.RED and m.kind == BattleSimScript.MINION:
			m3 = m
			break
	if m3 != null:
		m3.pos = p3.pos + Vector2(100, 0)
		m3.prev_pos = m3.pos
	var sk: Dictionary = p3.skills[0]
	var n0: int = s3.shots.size()
	e3.move_dir = Vector2.ZERO
	s3.cast(p3, sk, 0)
	if s3.shots.size() <= n0:
		issues.append("技能没有生成弹道")
	else:
		var d: Vector2 = s3.shots[n0].dir
		var want: Vector2 = (e3.pos - p3.pos).normalized()
		if d.dot(want) < 0.95:
			issues.append("技能没有优先瞄准英雄")
		e3.move_dir = Vector2(0, 1)
		var n1: int = s3.shots.size()
		s3.cast(p3, sk, 0)
		if s3.shots.size() <= n1:
			issues.append("移动目标技能没有生成弹道")
		elif s3.shots[n1].dir.y < 0.05:
			issues.append("技能没有对移动目标做提前量")
	# 4) 月链首跳优先英雄。
	var s4 = BattleSimScript.new()
	s4.setup("owl", 0, 9958)
	var p4 = s4.player
	var e4 = null
	for h in s4.heroes:
		if h.team == BattleSimScript.RED:
			e4 = h
			break
	e4.pos = p4.pos + Vector2(240, 0)
	e4.prev_pos = e4.pos
	if s4._chain_target(p4, p4.pos, 320.0, []) != e4:
		issues.append("月链首跳没有优先英雄")
	return issues


func _boss_checks() -> Array:
	# 4.22：巨兽（含飞行形态）必须进入英雄普攻/AI 选敌，并真的掉血。
	var issues: Array = []
	for flying in [false, true]:
		var tag: String = "飞行" if flying else "地面"
		var sim = BattleSimScript.new()
		sim.setup("tiger", 0, 880)
		# 巨兽属于领先方；给红方，蓝方玩家与队友就是它的敌人。
		sim.spawn_boss(BattleSimScript.RED)
		var boss = sim.boss
		if boss == null:
			issues.append(tag + "巨兽没有生成")
			continue
		boss.boss_phase = 2 if flying else 1
		boss.boss_flying = flying
		boss.stun_t = 4.0
		boss.invuln_t = 0.0
		# 清掉红方英雄/小兵：巨兽刷在红方基地旁，不清场会被优先打英雄，测不到选敌分支。
		for u in sim.heroes:
			if u.team == BattleSimScript.RED:
				u.hp = 0.0
		for m in sim.minions:
			if m.team == BattleSimScript.RED:
				m.hp = 0.0
		var h = sim.player
		h.pos = boss.pos + Vector2(60, 0)
		h.prev_pos = h.pos
		h.hp = h.max_hp
		h.atk_timer = 0.0
		if sim.pick_attack_target(h) != boss:
			issues.append(tag + "巨兽普攻选不中")
		var before: float = boss.hp
		sim.step(1.0 / 60.0)
		if boss.hp >= before:
			issues.append(tag + "巨兽贴脸一步后没有掉血")
		# AI 英雄：红方英雄已清场，巨兽是唯一敌方目标，验证 ai_target 会集火。
		var ally = null
		for u in sim.heroes:
			if u != h and u.team == h.team:
				ally = u
				break
		if ally == null:
			issues.append(tag + "缺少蓝方 AI 队友")
		else:
			ally.pos = boss.pos + Vector2(0, 70)
			ally.prev_pos = ally.pos
			if sim.ai_target(ally) != boss:
				issues.append(tag + "巨兽 AI 不集火")
	return issues


func _boss_air_checks() -> Array:
	# 4.24：飞行巨兽在前塔很远时也要攻击路径上的敌人，不能直接飞过去。
	var issues: Array = []
	for flying in [true, false]:
		var tag: String = "飞行" if flying else "地面"
		var sim = BattleSimScript.new()
		sim.setup("tiger", 0, 881)
		sim.spawn_boss(BattleSimScript.RED)
		var boss = sim.boss
		if boss == null:
			issues.append(tag + "巨兽没有生成")
			continue
		boss.boss_phase = 2 if flying else 1
		boss.boss_flying = flying
		boss.cds = [99.0, 99.0, 99.0]
		boss.atk_timer = 0.0
		boss.stun_t = 0.0
		# 玩家站在巨兽身边 100px（巨兽是红方，玩家是蓝方）；前塔远在另一头。
		var h = sim.player
		h.pos = boss.pos + Vector2(100, 0)
		h.prev_pos = h.pos
		h.hp = h.max_hp
		h.invuln_t = 0.0
		var before: float = h.hp
		var start_x: float = boss.pos.x
		for i in range(90):
			sim.step(1.0 / 60.0)
		if h.hp >= before:
			issues.append(tag + "巨兽没有攻击路径上的敌人")
		if absf(boss.pos.x - start_x) > 60.0:
			issues.append(tag + "巨兽没有停下来打人（位移 %.1f）" % absf(boss.pos.x - start_x))
	return issues


func _hero71_checks() -> Array:
	# 4.71 五位新英雄机制真效：巨浪/慢半拍/黏滞/墨云/蛛网/羽刃穿透/神鹰身后落点。
	var issues: Array = []
	# 巨浪推进：生成浪墙、伤敌推退减速、超程消散。
	var sw = BattleSimScript.new()
	sw.setup("dolphin", 0, 9410)
	var pw = sw.player
	pw.level = 2
	pw.invuln_t = 0.0
	var ew = sw.heroes[3]
	ew.pos = pw.pos + Vector2(150, 0)
	ew.prev_pos = ew.pos
	ew.invuln_t = 0.0
	ew.stun_t = 10.0
	sw.player_move = Vector2.RIGHT
	pw.move_dir = Vector2.RIGHT
	var wx0: float = ew.pos.x
	var whp0: float = ew.hp
	sw.try_cast(pw, 2)
	if sw.swarms.size() != 1 or str(sw.swarms[0].get("mode", "")) != "wave":
		issues.append("巨浪推进没有生成浪墙")
	else:
		for k in range(80):
			sw.step(DT)
		if ew.hp >= whp0:
			issues.append("巨浪没有伤到路径敌人")
		if ew.pos.x <= wx0 + 12.0:
			issues.append("巨浪没有推退敌人")
		if ew.slow_t <= 0.0:
			issues.append("巨浪没有减速")
		for k in range(160):
			sw.step(DT)
		if sw.swarms.size() != 0:
			issues.append("巨浪超程后没有消散")
	# 慢半拍：伤害大半入池、延迟缓慢结算。
	var sd = BattleSimScript.new()
	sd.setup("sloth", 0, 9411)
	var pd = sd.player
	pd.level = 2
	pd.invuln_t = 0.0
	sd.try_cast(pd, 0)
	if pd.delay_t <= 0.0:
		issues.append("慢半拍没有开启")
	var dhp0: float = pd.hp
	sd.deal_damage(pd, 200.0, sd.heroes[3])
	if pd.hp < dhp0 - 120.0:
		issues.append("慢半拍没有延后大部分伤害")
	if pd.delay_pool <= 0.0:
		issues.append("慢半拍没有进入延迟池")
	var pool0: float = pd.delay_pool
	for k in range(80):
		sd.step(DT)
	if pd.delay_pool >= pool0:
		issues.append("延迟池没有缓慢结算")
	# 4.72 小额延迟必须清零，不能永远 "-0" 飘字。
	pd.delay_pool = 0.0
	sd.deal_damage(pd, 3.0, sd.heroes[3])
	if pd.delay_pool <= 0.0:
		issues.append("小额伤害没有进入延迟池")
	for k in range(70):
		sd.step(DT)
	if pd.delay_pool > 0.0:
		issues.append("小额延迟伤害没有清零")
	# 海豚逐浪冲：带 arc 的冲刺时长放慢（弧线看得清）。
	var sa = BattleSimScript.new()
	sa.setup("dolphin", 0, 9417)
	var pa = sa.player
	sa.player_move = Vector2.RIGHT
	pa.move_dir = Vector2.RIGHT
	sa.try_cast(pa, 1)
	if str(pa.move_skill_kind) != "dash":
		issues.append("逐浪冲没有进入冲刺")
	elif pa.move_skill_total < 0.2:
		issues.append("逐浪冲弧线时长不足（%.2f）" % pa.move_skill_total)
	# 章鱼喷墨弹跃：向后弹开（远离最近敌人），落地前射三团墨弹。
	var sb = BattleSimScript.new()
	sb.setup("octopus", 0, 9418)
	var pb = sb.player
	var eb = sb.heroes[3]
	eb.pos = pb.pos + Vector2(200, 0)
	eb.prev_pos = eb.pos
	var bx0: float = pb.pos.x
	sb.try_cast(pb, 1)
	if str(pb.move_skill_kind) != "backstep":
		issues.append("喷墨弹跃不是后跃")
	else:
		for k in range(30):
			sb.step(DT)
		if pb.pos.x >= bx0 - 80.0:
			issues.append("喷墨弹跃没有向后拉开")
	# 时光黏滞：领域生成、敌人吃强减速。
	var sf_ = BattleSimScript.new()
	sf_.setup("sloth", 0, 9412)
	var pf = sf_.player
	pf.level = 2
	var ef = sf_.heroes[3]
	ef.pos = pf.pos + Vector2(100, 0)
	ef.prev_pos = ef.pos
	ef.stun_t = 10.0
	var zc: int = sf_.zones.size()
	sf_.try_cast(pf, 2)
	if sf_.zones.size() <= zc:
		issues.append("时光黏滞没有生成领域")
	elif float(sf_.zones[zc].sticky) <= 0.0:
		issues.append("时光黏滞领域缺少强减速标记")
	else:
		for k in range(30):
			sf_.step(DT)
		if ef.sticky_t <= 0.0:
			issues.append("敌人没有吃到黏滞强减速")
	# 墨云蔽日：领域生成、敌方 AI 英雄迷茫。
	var so = BattleSimScript.new()
	so.setup("octopus", 0, 9413)
	var po = so.player
	po.level = 2
	var eo = so.heroes[3]
	eo.pos = po.pos + Vector2(100, 0)
	eo.prev_pos = eo.pos
	eo.stun_t = 10.0
	so.try_cast(po, 2)
	for k in range(30):
		so.step(DT)
	if eo.blind_t <= 0.0:
		issues.append("墨云没有让敌方英雄迷茫")
	# 天罗地网：范围内敌人被定身一秒以上。
	var ss = BattleSimScript.new()
	ss.setup("spider", 0, 9414)
	var ps = ss.player
	ps.level = 2
	var es = ss.heroes[3]
	es.pos = ps.pos + Vector2(90, 0)
	es.prev_pos = es.pos
	es.stun_t = 0.0
	es.invuln_t = 0.0
	ss.try_cast(ps, 2)
	if es.stun_t < 1.0:
		issues.append("天罗地网定身不足 1 秒（%.2f）" % es.stun_t)
	# 羽刃：弹道带穿透。
	var se = BattleSimScript.new()
	se.setup("eagle", 0, 9415)
	se.try_cast(se.player, 0)
	if se.shots.is_empty() or int(se.shots[se.shots.size() - 1].pierce) < 2:
		issues.append("羽刃没有穿透属性")
	# 神鹰扑食：跃向目标身后。
	var se2 = BattleSimScript.new()
	se2.setup("eagle", 0, 9416)
	var pe = se2.player
	pe.level = 2
	var ee = se2.heroes[3]
	ee.pos = pe.pos + Vector2(260, 10)
	ee.prev_pos = ee.pos
	ee.invuln_t = 0.0
	ee.stun_t = 10.0
	var ex2: float = ee.pos.x
	se2.try_cast(pe, 2)
	if str(pe.move_skill_kind) != "leap":
		issues.append("神鹰扑食没有起跳")
	else:
		for k in range(60):
			se2.step(DT)
		if pe.pos.x <= ex2 + 40.0:
			issues.append("神鹰扑食没有落到敌人身后")
	return issues


func _roster_checks() -> Array:
	# 4.30/4.42：30 位英雄都能建局，三条技能都能释放且不产生 NaN。
	var issues: Array = []
	var ids := ["tiger", "fox", "rabbit", "bear", "frog", "cat", "panda", "owl", "axolotl",
		"deer", "turtle", "hedgehog", "redpanda", "wolf", "crane",
		"monkey", "elephant", "penguin", "sheep", "bat",
		"croc", "giraffe", "raccoon", "koala", "peacock",
		"qilin", "azure_dragon", "white_tiger", "vermilion_bird", "black_tortoise",
		"bee", "squirrel", "chameleon", "firefly", "rhino",
		"dolphin", "sloth", "octopus", "spider", "eagle"]
	for id in ids:
		var sim = BattleSimScript.new()
		sim.setup(id, 0, 660)
		var h = sim.player
		if h == null or str(h.hero_id) != id:
			issues.append(id + " 建局失败")
			continue
		if h.skills.size() != 3:
			issues.append(id + " 技能不是 3 条")
			continue
		# 4.40：地图尺寸不变，远程普攻最长 500；近战 ≤170，不允许落在中间空档。
		if h.attack_range > 500.0:
			issues.append("%s 射程 %.0f 超过 500" % [id, h.attack_range])
		if h.attack_range > 170.0 and h.attack_range < 270.0:
			issues.append("%s 射程 %.0f 落在近战/远程空档" % [id, h.attack_range])
		h.level = 2
		h.xp = sim.xp_to_level2
		var foe = null
		for u in sim.heroes:
			if u.team != h.team:
				foe = u
				break
		if foe != null:
			foe.pos = h.pos + Vector2(160, 0)
			foe.prev_pos = foe.pos
			# 4.71：40 人池里红方可能刷出蜘蛛/犀牛这类带硬控的英雄，近身会抢先
			# 控住玩家导致后续 try_cast 全部失败。测试期间让对手站着不动（stun），
			# 只当靶子，不干预玩家施法。
			foe.stun_t = 12.0
		for i in range(3):
			h.stun_t = 0.0
			h.cds[i] = 0.0
			sim.try_cast(h, i)
			if h.cast_index != i or str(h.cast_kind) != str(h.skills[i].get("kind", "")):
				issues.append("%s 技能%d 施法索引/类型没有写入" % [id, i])
			var want_cast: float = 0.5 if i < 2 else 1.2
			if absf(h.cast_total - want_cast) > 0.01:
				issues.append("%s 技能%d 施法时长 %.2f，期望 %.2f" % [id, i, h.cast_total, want_cast])
			for k in range(10):
				sim.step(1.0 / 60.0)
		if is_nan(h.hp) or is_nan(h.pos.x) or is_nan(h.pos.y):
			issues.append(id + " 技能后出现 NaN")
	return issues


func _new_hero_matches() -> Array:
	# 4.24/4.30 新增 10 位英雄：各跑一局 3v3，确认对局能收束、能升 2 级。
	var issues: Array = []
	for id in ["monkey", "elephant", "penguin", "sheep", "bat",
			"croc", "giraffe", "raccoon", "koala", "peacock"]:
		var sim = BattleSimScript.new()
		sim.setup(id, 0, 770)
		var elapsed := 0.0
		while not sim.over and elapsed < 320.0:
			sim.step(DT)
			elapsed += DT
		if not sim.over:
			issues.append(id + " 对局没有结束")
			continue
		# 4.46 综合评分平局（winner=-1）是合法结局；只有其他非法值才算失败。
		if sim.winner != -1 and sim.winner != BattleSimScript.BLUE \
				and sim.winner != BattleSimScript.RED:
			issues.append(id + " 胜者无效")
		if sim.player == null or sim.player.level2_time <= 0.0:
			issues.append(id + " 没有解锁大招")
	return issues


func _minion_checks() -> Array:
	# 4.26.1：两波小兵横向错开 90px 时也要互相靠近并开打，不能擦肩而过。
	var issues: Array = []
	var sim = BattleSimScript.new()
	sim.setup("tiger", 0, 882)
	sim.spawn_wave_lane(BattleSimScript.BLUE, 1)
	sim.spawn_wave_lane(BattleSimScript.RED, 1)
	var blue = null
	var red = null
	for m in sim.minions:
		if m.team == BattleSimScript.BLUE and blue == null:
			blue = m
		elif m.team == BattleSimScript.RED and red == null:
			red = m
	if blue == null or red == null:
		issues.append("没有生成测试小兵")
		return issues
	blue.pos = Vector2(1500, 760)
	blue.prev_pos = blue.pos
	blue.atk_timer = 0.0
	red.pos = Vector2(1500, 850)
	red.prev_pos = red.pos
	red.atk_timer = 0.0
	var hp0: float = blue.hp
	var hp1: float = red.hp
	for i in range(240):
		sim.step(DT)
	if blue.hp >= hp0 and red.hp >= hp1:
		issues.append("错位小兵互相不攻击")
	return issues


func _respawn_checks() -> Array:
	# 4.48：3v3 基础 8.0 秒 + 每次死亡 +1.2 秒；同路 6 秒内【不同英雄】连死才 +1.5 秒（上限 30）。
	# 同一英雄连续死亡不触发惩罚（复活时间本身已≥6 秒，语义对齐"不同英雄"）。
	# 期望序列：同一英雄三连死 = 9.2 / 10.4 / 11.6。
	var issues: Array = []
	var sim = BattleSimScript.new()
	sim.setup("tiger", 0, 883)
	var h = sim.player
	var expects := [9.2, 10.4, 11.6]
	for i in range(3):
		var expect: float = expects[i]
		sim.score_blue = 0
		sim.score_red = 0
		h.invuln_t = 0.0
		sim.deal_damage(h, 99999.0, null)
		if absf(h.respawn_t - expect) > 0.01:
			issues.append("第 %d 次死亡复活 %.2f，期望 %.2f" % [i + 1, h.respawn_t, expect])
		sim.respawn(h)
	# 不同英雄同路 6 秒内连死：第 2 位英雄的复活 +1.5 秒（同路团战被打崩，推进窗口变长）。
	var sim2 = BattleSimScript.new()
	sim2.setup("tiger", 0, 884)
	var ally = null
	for hh in sim2.heroes:
		if hh.team == BattleSimScript.BLUE and hh != sim2.player:
			ally = hh
			break
	if ally == null:
		issues.append("3v3 没有找到蓝方队友")
	else:
		sim2.player.invuln_t = 0.0
		sim2.deal_damage(sim2.player, 99999.0, null)
		ally.invuln_t = 0.0
		sim2.deal_damage(ally, 99999.0, null)
		# 8.0 + 1.2（首死）+ 1.5（同路不同英雄）− 0.35（红方 1 分落后减免）= 10.35。
		if absf(ally.respawn_t - 10.35) > 0.01:
			issues.append("同路不同英雄连死惩罚异常 respawn=%.2f 期望 10.35" % ally.respawn_t)

	sim.score_blue = 0
	sim.score_red = 0
	h.deaths = 40
	h.invuln_t = 0.0
	sim.deal_damage(h, 99999.0, null)
	if h.respawn_t > 30.01:
		issues.append("复活时间超过上限：%.2f" % h.respawn_t)
	return issues


func _boss_buff_checks() -> Array:
	# 4.36：击败巨兽的一方全员 45 秒伤害 +15%。
	var issues: Array = []
	var sim = BattleSimScript.new()
	sim.setup("tiger", 0, 884)
	sim.spawn_boss(BattleSimScript.RED)
	var boss = sim.boss
	var killer = sim.player
	boss.hp = 1.0
	boss.invuln_t = 0.0
	sim.deal_damage(boss, 99999.0, killer)
	if absf(float(sim.team_buff_t[BattleSimScript.BLUE]) - 45.0) > 0.05:
		issues.append("蓝方巨兽增益计时不是 45 秒：%.2f" % sim.team_buff_t[BattleSimScript.BLUE])
	if float(sim.team_buff_t[BattleSimScript.RED]) > 0.01:
		issues.append("红方不应获得巨兽增益")
	var red = null
	for u in sim.heroes:
		if u.team == BattleSimScript.RED:
			red = u
			break
	if red == null:
		issues.append("缺少红方英雄")
		return issues
	red.hp = red.max_hp
	red.invuln_t = 0.0
	red.shield = 0.0
	var before: float = red.hp
	sim.deal_damage(red, 100.0, killer)
	var got: float = before - red.hp
	if absf(got - 115.0) > 1.0:
		issues.append("巨兽增益伤害不是 115：%.1f" % got)
	for i in range(2760):
		sim.step(DT)
	if float(sim.team_buff_t[BattleSimScript.BLUE]) > 0.01:
		issues.append("巨兽增益 46 秒后没有结束")
	return issues


func _base_collision_checks() -> Array:
	# 4.29：水晶底座实体，英雄/小兵不能从正中穿过去。
	var issues: Array = []
	var sim = BattleSimScript.new()
	sim.setup("tiger", 0, 885)
	var b = sim.base_blue
	var h = sim.player
	h.pos = b.pos + Vector2(300, 0)
	h.prev_pos = h.pos
	sim.move_to(h, b.pos)
	var need: float = b.radius + h.radius * 0.8
	if h.pos.distance_to(b.pos) < need - 0.5:
		issues.append("英雄穿过了水晶：d=%.1f need=%.1f" % [h.pos.distance_to(b.pos), need])
	var m = null
	for u in sim.minions:
		if u.team == BattleSimScript.BLUE:
			m = u
			break
	if m != null:
		m.pos = b.pos + Vector2(200, 0)
		m.prev_pos = m.pos
		sim.move_to(m, b.pos)
		var need_m: float = b.radius + m.radius * 0.8
		if m.pos.distance_to(b.pos) < need_m - 0.5:
			issues.append("小兵穿过了水晶：d=%.1f need=%.1f" % [m.pos.distance_to(b.pos), need_m])
	return issues


func _comeback_checks() -> Array:
	# 4.36：巨兽随机选边（本局锁定）+ 终结赏金 + AI 回防。
	var issues: Array = []

	# 0) 随机选边：20 个 seed 里蓝/红都出现；override 可强制。
	var seen_sides: Dictionary = {}
	for i in range(20):
		var sr = BattleSimScript.new()
		sr.setup("tiger", 0, 9500 + i)
		seen_sides[sr.boss_side_for_match()] = true
	if not (seen_sides.has(BattleSimScript.BLUE) and seen_sides.has(BattleSimScript.RED)):
		issues.append("20 个 seed 中巨兽没有出现蓝红两种选边")
	var so = BattleSimScript.new()
	so.setup("tiger", 0, 9600)
	so.boss_side_override = BattleSimScript.RED
	if so.boss_side_for_match() != BattleSimScript.RED:
		issues.append("boss_side_override 没有强制阵营")

	# 1) 强制蓝方后，击杀/复活都回蓝方；即使蓝方反超也不换边。
	var sim = BattleSimScript.new()
	sim.setup("tiger", 0, 9401)
	sim.boss_side_override = BattleSimScript.BLUE
	sim.base_blue.hp = sim.base_blue.max_hp * 0.72
	sim.clock = sim.boss_time - 0.1
	sim.step(0.2)
	if sim.boss == null:
		issues.append("翻盘测试没有生成巨兽")
	else:
		if sim.boss.team != BattleSimScript.BLUE:
			issues.append("强制蓝方时巨兽没有帮蓝方")
		var red_hero = sim.heroes[3]
		sim.deal_damage(sim.boss, 99999.0, red_hero)
		sim.step_unit(sim.boss, 61.0)
		if not sim.boss.is_alive() or sim.boss.team != BattleSimScript.BLUE:
			issues.append("巨兽 60 秒复活后没有回到本局选中的蓝方")
		# 红方水晶掉到 50%：蓝方反超，巨兽仍然忠于本局选中的蓝方。
		sim.base_red.hp = sim.base_red.max_hp * 0.5
		sim.deal_damage(sim.boss, 99999.0, red_hero)
		sim.step_unit(sim.boss, 61.0)
		if not sim.boss.is_alive() or sim.boss.team != BattleSimScript.BLUE:
			issues.append("反超后巨兽换边了（应忠于本局选中的一方）")

	# 2) 终结赏金：落后方击杀领先方英雄 1.5 倍经验；领先方击杀不变。
	for behind in [true, false]:
		var s = BattleSimScript.new()
		s.setup("tiger", 0, 9402)
		if behind:
			s.base_blue.hp = s.base_blue.max_hp * 0.72
		else:
			s.base_red.hp = s.base_red.max_hp * 0.72
		var killer = s.player
		killer.level = 1
		killer.xp = 0.0
		var target = s.heroes[3]
		target.hp = target.max_hp
		s.kill(target, killer)
		var want: float = float(s.xp_hero_kill) * (1.5 if behind else 1.0)
		if absf(killer.xp - want) > 0.5:
			issues.append("%s击杀经验 %.0f，应为 %.0f" % [
				"落后方" if behind else "领先方", killer.xp, want])

	# 3) AI 回防：敌方巨兽压到己方前塔附近时，ai_target 应选巨兽。
	var simd = BattleSimScript.new()
	simd.setup("tiger", 0, 9403)
	simd.spawn_boss(BattleSimScript.RED)
	var bd = simd.boss
	for h in simd.heroes:
		if h.team == BattleSimScript.RED:
			h.hp = 0.0
	for m in simd.minions:
		if m.team == BattleSimScript.RED:
			m.hp = 0.0
	var own = simd.own_front_structure(BattleSimScript.BLUE)
	var hb = simd.player
	hb.pos = own.pos + Vector2(-60, 0)
	hb.prev_pos = hb.pos
	bd.pos = own.pos + Vector2(40, 0)
	bd.prev_pos = bd.pos
	if simd.ai_target(hb) != bd:
		issues.append("巨兽压到己方前塔时 AI 没有回防")
	bd.pos = Vector2(200, 200)
	bd.prev_pos = bd.pos
	if simd.ai_target(hb) == bd:
		issues.append("巨兽远离己方建筑时 AI 仍在追它")
	return issues


func _support_checks() -> Array:
	# 4.38：叶灵随兵线/死亡重排/躲在兵线后/远程叶弹/脉冲击退。
	var issues: Array = []
	var sim = BattleSimScript.new()
	sim.setup("tiger", 0, 9700)
	var outer = sim.towers_red[0]
	var blue_hero = sim.player
	sim.deal_damage(outer, 99999.0, blue_hero)
	var key := sim.support_key(BattleSimScript.BLUE, int(outer.lane_id))
	if not bool(sim.support_pending.get(key, false)):
		issues.append("推塔后没有排队叶灵")
	for m in sim.minions:
		if m.support:
			issues.append("推塔瞬间就生成了叶灵")
			break
	# 下一波兵线：叶灵从基地随兵线出现
	sim.spawn_wave_lane(BattleSimScript.BLUE, int(outer.lane_id))
	var supports: Array = []
	for m in sim.minions:
		if m.support and m.team == BattleSimScript.BLUE:
			supports.append(m)
	if supports.size() != 1:
		issues.append("下一波兵线没有生成 1 只叶灵（实际 %d）" % supports.size())
	else:
		var sup = supports[0]
		if int(sup.lane_id) != int(outer.lane_id):
			issues.append("叶灵没有生成在推塔的那一路")
		if sup.pos.distance_to(outer.pos) < 300.0:
			issues.append("叶灵没有随兵线从基地出发")
		if absf(sup.height - 56.0) > 0.1 or sup.attack_range < 250.0:
			issues.append("叶灵身高/射程不对：h=%.1f r=%.1f" % [sup.height, sup.attack_range])
		if absf(sup.max_hp - 420.0) > 0.5:
			issues.append("叶灵生命不是 420：%.0f" % sup.max_hp)
		var cfg_pulse := float(sim.minion_cfg.get("support_pulse", 0.0))
		var cfg_buff := float(sim.minion_cfg.get("support_buff_time", 0.0))
		if cfg_buff >= cfg_pulse:
			issues.append("叶灵祝福时长 %.1f 不应覆盖脉冲间隔 %.1f" % [cfg_buff, cfg_pulse])
		# 只走兵线：出生就在折线上
		var lid2 := int(sup.lane_id)
		if sim.lane_distance(lid2, sup.pos) > 1.0:
			issues.append("叶灵出生点不在兵线路径上：%.1f" % sim.lane_distance(lid2, sup.pos))
		# 跟随最前小兵：沿折线推进，拐弯不抄近路
		var total2: float = sim.path_length(sim.path_of(lid2))
		var lead = null
		for m in sim.minions:
			if m.is_alive() and not m.support and m.team == BattleSimScript.BLUE:
				lead = m
				break
		if lead != null and total2 > 400.0:
			sup.pos = sim.point_at_progress(lid2, total2 * 0.12)
			sup.prev_pos = sup.pos
			lead.pos = sim.point_at_progress(lid2, total2 * 0.30)
			lead.prev_pos = lead.pos
			sup.support_pulse_t = 999.0
			var p0: float = sim.lane_progress(lid2, sup.pos)
			var max_off := 0.0
			for step_i in range(160):
				sim.step_support(sup, 0.05)
				max_off = maxf(max_off, sim.lane_distance(lid2, sup.pos))
			var p1: float = sim.lane_progress(lid2, sup.pos)
			if max_off > 30.0:
				issues.append("叶灵跟随小兵时离路 %.1f（应 ≤30）" % max_off)
			if p1 <= p0 + 60.0:
				issues.append("叶灵没有沿兵线跟上小兵：%.0f→%.0f" % [p0, p1])
		# 侧面有敌人：只沿兵线后撤，不横向进野区
		if total2 > 900.0:
			var red = sim.heroes[3]
			sup.pos = sim.point_at_progress(lid2, total2 * 0.45)
			sup.prev_pos = sup.pos
			sup.support_pulse_t = 999.0
			var s_start: float = sim.lane_progress(lid2, sup.pos)
			var off_max := 0.0
			for step_i in range(40):
				var ss: float = sim.lane_progress(lid2, sup.pos)
				var tan: Vector2 = (sim.point_at_progress(lid2, ss + 20.0)
					- sim.point_at_progress(lid2, ss - 20.0)).normalized()
				var side := Vector2(-tan.y, tan.x)
				red.pos = sup.pos + side * 120.0
				red.prev_pos = red.pos
				sim.step_support(sup, 0.05)
				off_max = maxf(off_max, sim.lane_distance(lid2, sup.pos))
			var s_end: float = sim.lane_progress(lid2, sup.pos)
			if off_max > 30.0:
				issues.append("叶灵被侧面敌人带离兵线 %.1f（应 ≤30）" % off_max)
			if s_end > s_start - 60.0:
				issues.append("叶灵没有沿兵线后撤：%.0f→%.0f" % [s_start, s_end])
		# 没有己方小兵：不原地发呆，沿兵线向己方慢慢回撤
		for m in sim.minions:
			if m != sup and m.team == BattleSimScript.BLUE and not m.support:
				m.hp = 0.0
		sup.pos = sim.point_at_progress(lid2, total2 * 0.5)
		sup.prev_pos = sup.pos
		sup.support_pulse_t = 999.0
		var s_n0: float = sim.lane_progress(lid2, sup.pos)
		var off_n := 0.0
		for step_i in range(40):
			sim.step_support(sup, 0.05)
			off_n = maxf(off_n, sim.lane_distance(lid2, sup.pos))
		var s_n1: float = sim.lane_progress(lid2, sup.pos)
		if s_n1 > s_n0 - 40.0:
			issues.append("没有己方小兵时叶灵原地发呆：%.0f→%.0f" % [s_n0, s_n1])
		if off_n > 30.0:
			issues.append("叶灵无兵回撤时离路 %.1f（应 ≤30）" % off_n)
		# 敌塔射程内不站桩：沿兵线退回安全距离
		var inner = sim.towers_red[1]
		var tower_s: float = sim.lane_progress(lid2, inner.pos)
		sup.pos = sim.point_at_progress(lid2, clampf(tower_s - 300.0, 0.0, total2))
		sup.prev_pos = sup.pos
		sup.support_pulse_t = 999.0
		var s_t0: float = sim.lane_progress(lid2, sup.pos)
		var off_t := 0.0
		for step_i in range(30):
			sim.step_support(sup, 0.05)
			off_t = maxf(off_t, sim.lane_distance(lid2, sup.pos))
		var s_t1: float = sim.lane_progress(lid2, sup.pos)
		if s_t1 > s_t0 - 80.0:
			issues.append("叶灵站在敌塔射程内没有沿兵线后撤：%.0f→%.0f" % [s_t0, s_t1])
		if off_t > 30.0:
			issues.append("叶灵躲塔时离路 %.1f（应 ≤30）" % off_t)
		# 同一路再推内塔：存活时不叠，只补满血
		sup.hp = sup.max_hp * 0.5
		sim.deal_damage(sim.towers_red[1], 99999.0, blue_hero)
		var same_lane := 0
		for m in sim.minions:
			if m.support and m.team == BattleSimScript.BLUE and int(m.lane_id) == int(outer.lane_id):
				same_lane += 1
		if same_lane != 1 or sup.hp < sup.max_hp - 0.5:
			issues.append("同路再推塔叠了叶灵/没有补满血：%d / %.0f" % [same_lane, sup.hp])
		# 回血 + 攻防祝福
		blue_hero.hp = blue_hero.max_hp * 0.5
		blue_hero.guard_t = 0.0
		blue_hero.guard_pct = 0.0
		blue_hero.buff_dmg_t = 0.0
		blue_hero.buff_dmg_pct = 0.0
		sup.pos = blue_hero.pos + Vector2(40, 0)
		sup.support_pulse_t = 0.01
		var hp0: float = blue_hero.hp
		sim.step_support(sup, 0.02)
		if blue_hero.hp <= hp0:
			issues.append("叶灵脉冲没有回血")
		var heal_expect: float = blue_hero.max_hp * 0.02
		if absf((blue_hero.hp - hp0) - heal_expect) > heal_expect * 0.15 + 1.0:
			issues.append("叶灵回血不是 2%%：%.0f（应 %.0f）" % [blue_hero.hp - hp0, heal_expect])
		if blue_hero.guard_t < 2.4 or blue_hero.buff_dmg_t < 2.4:
			issues.append("叶灵攻防祝福没有挂上 / 时长不是 2.5s")
		if blue_hero.buff_dmg_pct < 0.059 or blue_hero.guard_pct < 0.059:
			issues.append("叶灵祝福倍率不是 6%%")
		# 减伤：同源 100 伤害，带祝福时是平时的 88%（难度增伤在两边同一系数）。
		var red = sim.heroes[3]
		blue_hero.hp = blue_hero.max_hp
		blue_hero.shield = 0.0
		blue_hero.invuln_t = 0.0
		blue_hero.guard_t = 0.0
		blue_hero.guard_pct = 0.0
		var bhp: float = blue_hero.hp
		sim.deal_damage(blue_hero, 100.0, red)
		var base_taken: float = bhp - blue_hero.hp
		blue_hero.hp = blue_hero.max_hp
		blue_hero.guard_t = 2.5
		blue_hero.guard_pct = 0.06
		bhp = blue_hero.hp
		sim.deal_damage(blue_hero, 100.0, red)
		var guarded_taken: float = bhp - blue_hero.hp
		if base_taken <= 0.0 or absf(guarded_taken / base_taken - 0.94) > 0.01:
			issues.append("叶灵减伤比例不是 6%%：%.1f/%.1f" % [guarded_taken, base_taken])
		# 攻击祝福：100 伤害变 106
		red.hp = red.max_hp
		red.shield = 0.0
		red.guard_t = 0.0
		var rhp: float = red.hp
		sim.deal_damage(red, 100.0, blue_hero)
		var dealt: float = rhp - red.hp
		if absf(dealt - 106.0) > 1.0:
			issues.append("叶灵攻击祝福后 100 伤害应剩 106，实际 %.1f" % dealt)
		# 远程叶弹：200 距离不等近战
		red.pos = sup.pos + Vector2(200, 0)
		red.prev_pos = red.pos
		red.hp = red.max_hp
		sup.atk_timer = 0.0
		var shots0: int = sim.shots.size()
		sim.step_support(sup, 0.02)
		if sim.shots.size() <= shots0:
			issues.append("叶灵 200 距离没有发出远程叶弹")
		# 脉冲击退：150 距离（不触发 130 内后撤），推开约 55
		red.pos = sup.pos + Vector2(150, 0)
		red.prev_pos = red.pos
		red.hp = red.max_hp
		sup.support_pulse_t = 0.01
		var knock0: float = red.pos.distance_to(sup.pos)
		sim.step_support(sup, 0.02)
		var knock1: float = red.pos.distance_to(sup.pos)
		if knock1 < knock0 + 25.0:
			issues.append("叶灵脉冲击退没有生效：%.0f→%.0f" % [knock0, knock1])
		# 击杀叶灵：60 经验；下一波该路兵线重出
		red.level = 1
		red.xp = 0.0
		sup.hp = 1.0
		sim.deal_damage(sup, 99999.0, red)
		if sup.is_alive():
			issues.append("叶灵无法被击杀")
		if absf(red.xp - 60.0) > 0.5:
			issues.append("击杀叶灵经验不是 60，实际 %.0f" % red.xp)
		if not bool(sim.support_pending.get(key, false)):
			issues.append("叶灵死亡后没有排下一波")
		sim.spawn_wave_lane(BattleSimScript.BLUE, int(outer.lane_id))
		var reborn := 0
		for m in sim.minions:
			if m.support and m.is_alive() and m.team == BattleSimScript.BLUE:
				reborn += 1
		if reborn != 1:
			issues.append("叶灵死亡后下一波没有重出（%d）" % reborn)
	# 5v5 全路：推掉任意一路塔，三路下一波都带叶灵
	var sim5 = BattleSimScript.new()
	sim5.setup("tiger", 0, 9701, true)
	var lane_tower = null
	for t in sim5.towers_red:
		if int(t.lane_id) == 2:
			lane_tower = t
			break
	if lane_tower == null:
		issues.append("5v5 找不到下路红塔")
	else:
		sim5.deal_damage(lane_tower, 99999.0, sim5.player)
		for lid3 in range(3):
			if not bool(sim5.support_pending.get(sim5.support_key(BattleSimScript.BLUE, lid3), false)):
				issues.append("5v5 推一路塔后第 %d 路没有排队叶灵" % lid3)
		for lid3 in range(3):
			sim5.spawn_wave_lane(BattleSimScript.BLUE, lid3)
		var per_lane := {}
		for m in sim5.minions:
			if m.support and m.team == BattleSimScript.BLUE:
				var l3 := int(m.lane_id)
				per_lane[l3] = int(per_lane.get(l3, 0)) + 1
		for lid3 in range(3):
			if int(per_lane.get(lid3, 0)) != 1:
				issues.append("5v5 第 %d 路叶灵数量 %d（应 1）" % [lid3, int(per_lane.get(lid3, 0))])
		var sup5 = null
		for m in sim5.minions:
			if m.support and m.team == BattleSimScript.BLUE and int(m.lane_id) == 2:
				sup5 = m
				break
		if sup5 == null:
			issues.append("5v5 下路兵线没有带出叶灵")
		else:
			if sim5.lane_distance(2, sup5.pos) > 1.0:
				issues.append("5v5 叶灵出生点不在下路路径上")
			var t5: float = sim5.path_length(sim5.path_of(2))
			var lead5 = null
			for m in sim5.minions:
				if m.is_alive() and not m.support and m.team == BattleSimScript.BLUE 						and int(m.lane_id) == 2:
					lead5 = m
					break
			if lead5 != null and t5 > 400.0:
				sup5.pos = sim5.point_at_progress(2, t5 * 0.15)
				sup5.prev_pos = sup5.pos
				lead5.pos = sim5.point_at_progress(2, t5 * 0.35)
				lead5.prev_pos = lead5.pos
				sup5.support_pulse_t = 999.0
				var off5 := 0.0
				for step_i in range(120):
					sim5.step_support(sup5, 0.05)
					off5 = maxf(off5, sim5.lane_distance(2, sup5.pos))
				if off5 > 30.0:
					issues.append("5v5 叶灵移动离路 %.1f（应 ≤30）" % off5)
	# 模型调色板与高度：红蓝两队独立配色（参考小兵），调色板 ≤64、高度 <60
	var atlas = PixelAtlas.new()
	var palettes: Array = []
	for team in [BattleSimScript.BLUE, BattleSimScript.RED]:
		var tc: Color = Color(0.42, 0.72, 0.95) if team == BattleSimScript.BLUE \
			else Color(0.92, 0.44, 0.38)
		var smesh: ArrayMesh = BlockModels.support_minion(atlas, tc, team)
		var pal: PackedColorArray = smesh.get_meta("palette", PackedColorArray())
		palettes.append(pal)
		if pal.size() > 64 or int(smesh.get_meta("palette_overflow", 0)) > 0:
			issues.append("叶灵（队%d）调色板超 64 / 溢出" % team)
		var sab: AABB = smesh.get_aabb()
		if sab.end.y > 60.0 or sab.end.y >= 88.0:
			issues.append("叶灵（队%d）模型自然高度 %.1f 不符合小体型" % [team, sab.end.y])
	if palettes.size() == 2 and palettes[0] == palettes[1]:
		issues.append("红蓝叶灵模型配色相同")
	return issues


func _river_boss_checks() -> Array:
	# 4.42：5v5 上下河道灵兽 BOSS（潮汐玄龟 / 烈焰锦鲤）。
	var issues: Array = []

	# 0) 3v3 永不生成。
	var s3 = BattleSimScript.new()
	s3.setup("tiger", 0, 8801)
	s3.clock = 120.0
	s3.step(DT)
	if s3.river_boss_spawned or not s3.river_bosses.is_empty():
		issues.append("3v3 生成了河道灵兽")

	# 1) 5v5 90 秒同时苏醒两只，位置 / HP / 中立阵营正确。
	var sim = BattleSimScript.new()
	sim.setup("tiger", 0, 8802, true)
	sim.clock = float(sim.river_boss_cfg.get("spawn_at", 90.0)) - 0.1
	sim.step(0.2)
	if sim.river_bosses.size() != 2:
		issues.append("5v5 90 秒没有生成两只河道灵兽（%d）" % sim.river_bosses.size())
		return issues
	var tide = null
	var flame = null
	for rb in sim.river_bosses:
		if str(rb.jungle_kind) == "tide":
			tide = rb
		elif str(rb.jungle_kind) == "flame":
			flame = rb
	if tide == null or flame == null:
		issues.append("缺少潮汐玄龟或烈焰锦鲤")
		return issues
	for rb in [tide, flame]:
		var cfg: Dictionary = sim.river_boss_cfg.get("kinds", {}).get(rb.jungle_kind, {})
		if rb.team != BattleSimScript.NEUTRAL:
			issues.append("%s 不是中立阵营" % rb.display_name)
		var raw: Array = cfg.get("pos", [0, 0])
		if rb.pos.distance_to(Vector2(float(raw[0]), float(raw[1]))) > 1.0:
			issues.append("%s 没有生成在规定位置" % rb.display_name)
		if absf(rb.hp - float(cfg.get("hp", 0.0))) > 0.5:
			issues.append("%s HP 与 rules 不一致" % rb.display_name)
	# 4.42.1 几何守卫：灵兽不能贴兵线（仇恨 360 + 技能 230 会吃到路过的兵），也不能压野区营地。
	for rb in [tide, flame]:
		var lane_min := 1.0e20
		for lid in range(sim.lane_paths.size()):
			lane_min = minf(lane_min, sim.lane_distance(lid, rb.pos))
		if lane_min < 450.0:
			issues.append("%s 离兵线太近：%.0f" % [rb.display_name, lane_min])
		var camp_min := 1.0e20
		for u in sim.units:
			if u.kind == BattleSimScript.JUNGLE:
				camp_min = minf(camp_min, rb.pos.distance_to(u.pos))
		if camp_min < 300.0:
			issues.append("%s 压到野区营地：%.0f" % [rb.display_name, camp_min])

	# 2) 击杀玄龟：全队 20% 护盾 + 每秒 2% 回血，持续期内复活重新补护盾。
	var blue_heroes: Array = []
	for h in sim.heroes:
		if h.team == BattleSimScript.BLUE:
			h.shield = 0.0
			h.shield_t = 0.0
			h.hp = h.max_hp
			blue_heroes.append(h)
	var killer = sim.player
	killer.level = 2
	killer.xp = 0.0
	var mate = null
	for h in blue_heroes:
		if h != killer:
			mate = h
			break
	if mate != null:
		mate.level = 2
		mate.xp = 0.0
		mate.pos = tide.pos + Vector2(220, 0)
		mate.prev_pos = mate.pos
	tide.invuln_t = 0.0
	tide.hp = 1.0
	sim.deal_damage(tide, 99999.0, killer)
	if tide.is_alive():
		issues.append("玄龟没有被击杀")
	if absf(float(sim.tide_buff_t[BattleSimScript.BLUE]) - 60.0) > 0.05:
		issues.append("沧海守护计时不是 60 秒：%.2f" % sim.tide_buff_t[BattleSimScript.BLUE])
	if float(sim.tide_buff_t[BattleSimScript.RED]) > 0.01:
		issues.append("红方不应获得沧海守护")
	for h in blue_heroes:
		if absf(h.shield - h.max_hp * 0.20) > 0.01:
			issues.append("%s 没有获得 20%% 最大生命护盾" % h.display_name)
	if absf(killer.xp - 120.0) > 0.5:
		issues.append("击杀玄龟经验不是 120：%.0f" % killer.xp)
	if mate != null and absf(mate.xp - 60.0) > 0.5:
		issues.append("700 内队友经验不是 60：%.0f" % mate.xp)
	# 每秒回血 2%（放到地图外，排除基地回血与战斗干扰）。
	var h0 = blue_heroes[0]
	h0.pos = Vector2(-5000, -5000)
	h0.prev_pos = h0.pos
	h0.hp = h0.max_hp * 0.5
	var regen_before: float = h0.hp
	sim.step_unit(h0, 1.0)
	var regen_got: float = h0.hp - regen_before
	if absf(regen_got - h0.max_hp * 0.02) > h0.max_hp * 0.004:
		issues.append("沧海守护每秒回血不是 2%%：%.1f" % regen_got)
	# 4.49：回血飘字节流每 3 秒一个周期（回血速率本身保持 2%/秒不削弱）。
	sim.step_unit(h0, 3.0)
	if h0.tide_tick > 0.1:
		issues.append("沧海守护回血飘字周期异常 tick=%.2f" % h0.tide_tick)
	h0.shield = 0.0
	h0.hp = 0.0
	sim.respawn(h0)
	if absf(h0.shield - h0.max_hp * 0.20) > 0.01:
		issues.append("沧海守护持续期间复活没有补护盾")

	# 3) 120 秒在原位满血重生。
	sim.step_unit(tide, 121.0)
	if not tide.is_alive() or tide.pos.distance_to(tide.respawn_home) > 1.0 \
			or absf(tide.hp - tide.max_hp) > 0.5:
		issues.append("玄龟 120 秒没有在原位满血重生")

	# 4) 击杀锦鲤：全队伤害 +12%，持续 60 秒。
	flame.invuln_t = 0.0
	flame.hp = 1.0
	sim.deal_damage(flame, 99999.0, killer)
	if absf(float(sim.flame_buff_t[BattleSimScript.BLUE]) - 60.0) > 0.05:
		issues.append("炎龙之力计时不是 60 秒：%.2f" % sim.flame_buff_t[BattleSimScript.BLUE])
	if float(sim.flame_buff_t[BattleSimScript.RED]) > 0.01:
		issues.append("红方不应获得炎龙之力")
	var red = null
	for h in sim.heroes:
		if h.team == BattleSimScript.RED:
			red = h
			break
	if red != null:
		red.hp = red.max_hp
		red.invuln_t = 0.0
		red.shield = 0.0
		var red_before: float = red.hp
		sim.deal_damage(red, 100.0, killer)
		var got: float = red_before - red.hp
		if absf(got - 112.0) > 1.0:
			issues.append("炎龙之力伤害不是 112：%.1f" % got)

	# 5) 重复击杀只刷新到 60 秒，不叠加。
	sim.step_unit(flame, 121.0)
	if not flame.is_alive():
		issues.append("锦鲤 120 秒没有重生")
	sim.flame_buff_t[BattleSimScript.BLUE] = 25.0
	flame.invuln_t = 0.0
	flame.hp = 1.0
	sim.deal_damage(flame, 99999.0, killer)
	if absf(float(sim.flame_buff_t[BattleSimScript.BLUE]) - 60.0) > 0.05:
		issues.append("重复击杀后炎龙之力没有回到 60 秒：%.2f" % sim.flame_buff_t[BattleSimScript.BLUE])

	# 4.49 炎龙之力三环：每第 3 次普攻附加 60% 普攻伤害的"炎爆"；对塔不触发；获得时清零。
	if red != null:
		killer.flame_hits = 0
		killer.dmg = 50.0
		red.hp = red.max_hp
		red.invuln_t = 0.0
		sim._maybe_flame_burst(killer, red)
		sim._maybe_flame_burst(killer, red)
		if killer.flame_hits != 2:
			issues.append("炎龙三环计数异常 %d" % killer.flame_hits)
		var hp0: float = red.hp
		sim._maybe_flame_burst(killer, red)
		var burst_got: float = hp0 - red.hp
		# 额外伤害 60% × 锦鲤 1.12 加成 ≈ 33.6。
		if absf(burst_got - 50.0 * 0.6 * 1.12) > 1.5:
			issues.append("炎爆伤害异常 %.1f" % burst_got)
		var tower = null
		for t in sim.towers_red:
			if t.is_alive():
				tower = t
				break
		if tower != null:
			var thp0: float = tower.hp
			var hits_before: int = killer.flame_hits
			sim._maybe_flame_burst(killer, tower)
			if killer.flame_hits != hits_before or absf(tower.hp - thp0) > 0.01:
				issues.append("炎爆对塔触发了")
		killer.flame_hits = 5
		sim._grant_river_buff(BattleSimScript.BLUE, "flame")
		if killer.flame_hits != 0:
			issues.append("获得炎龙之力没有清零三环计数")

	# 6) 玩家普攻 / AI 都能选中；技能 0.8 秒前摇命中并减速；守护范围不可拖远。
	var simK = BattleSimScript.new()
	simK.setup("tiger", 0, 8803, true)
	simK.clock = 89.9
	simK.step(0.2)
	var tideK = null
	for rb in simK.river_bosses:
		if str(rb.jungle_kind) == "tide":
			tideK = rb
	if tideK == null:
		issues.append("选中测试里没有生成玄龟")
		return issues
	for h in simK.heroes:
		if h.team == BattleSimScript.RED:
			h.hp = 0.0
	for m in simK.minions:
		m.hp = 0.0
	var ph = simK.player
	ph.pos = tideK.pos + Vector2(-100, 0)
	ph.prev_pos = ph.pos
	ph.atk_target = null
	if simK.pick_attack_target(ph) != tideK:
		issues.append("玩家普攻选不中河道灵兽")
	var ai_hero = null
	for h in simK.heroes:
		if h.team == BattleSimScript.BLUE and not h.is_player:
			ai_hero = h
			break
	if ai_hero != null:
		ai_hero.pos = tideK.pos + Vector2(0, -110)
		ai_hero.prev_pos = ai_hero.pos
		ai_hero.ai_target = null
		if simK.ai_target(ai_hero) != tideK:
			issues.append("AI 在灵兽附近不选中它")
	var hp_before: float = ph.hp
	ph.pos = tideK.pos + Vector2(-150, 0)
	ph.prev_pos = ph.pos
	tideK.cds[0] = 0.0
	tideK.atk_timer = 5.0
	for i in range(70):
		simK.step_river_boss(tideK, DT)
	if ph.hp >= hp_before:
		issues.append("河道灵兽范围技能没有命中玩家")
	if ph.slow_t <= 0.0:
		issues.append("河道灵兽技能没有减速")
	var home: Vector2 = tideK.respawn_home
	ph.pos = home + Vector2(520, 0)
	ph.prev_pos = ph.pos
	for i in range(150):
		simK.step_river_boss(tideK, DT)
	if tideK.pos.distance_to(home) > 360.0:
		issues.append("河道灵兽被拖出守护范围：%.0f" % tideK.pos.distance_to(home))
	if ai_hero != null:
		ai_hero.pos = simK.base_blue.pos
		ai_hero.prev_pos = ai_hero.pos
		ai_hero.ai_target = null
		if simK.ai_target(ai_hero) == tideK:
			issues.append("AI 在远处仍跨图追河道灵兽")
	return issues
