extends SceneTree
# 5.0 局域网合作：双模拟器确定性回归（NETSIM_OK）。
# 同 seed + 同双人输入脚本 → 两个 BattleSim 逐 tick 摘要必须全等；
# 覆盖整局至结算、AI 接管后仍全等、摘要灵敏度。
# 运行：godot --headless --path godot --script res://tests/net_sync_sim.gd

const BattleSimScript = preload("res://scripts/core/battle_sim.gd")
const DT := 1.0 / 60.0


func _scripted_input(tick: int) -> Array:
	# 确定性输入脚本：绕圈走 + 周期性技能，覆盖移动/技能/撤退。
	var ph := float(tick) * 0.03
	var m1 := Vector2(cos(ph), sin(ph * 0.7)) * (0.6 + 0.4 * sin(ph * 0.3))
	var m2 := Vector2(cos(ph + 1.3), sin(ph * 0.9 + 0.4)) * (0.5 + 0.5 * cos(ph * 0.5))
	var s1 := (tick % 97 == 0) or (tick % 151 == 40)
	var s2 := (tick % 113 == 0) or (tick % 173 == 70)
	return [m1, m2, s1, s2]


func _apply(a, b, tick: int) -> void:
	var inp := _scripted_input(tick)
	a.player_move = inp[0]
	a.player2_move = inp[1]
	b.player_move = inp[0]
	b.player2_move = inp[1]
	if inp[2]:
		a.set_skill(tick % 3)
		b.set_skill(tick % 3)
	if inp[3]:
		a.skill2_pressed[(tick / 7) % 3] = true
		b.skill2_pressed[(tick / 7) % 3] = true


func _run_match(seed_value: int, max_ticks: int, takeover_at: int) -> Array:
	var issues: Array = []
	var a = BattleSimScript.new()
	var b = BattleSimScript.new()
	a.setup("tiger", 0, seed_value, false, "fox")
	b.setup("tiger", 0, seed_value, false, "fox")
	if a.player2 == null or b.player2 == null:
		issues.append("seed %d 没有生成 P2" % seed_value)
		return issues
	var tick := 0
	while tick < max_ticks and not a.over and not b.over:
		tick += 1
		_apply(a, b, tick)
		if tick == takeover_at:
			a.takeover_p2()
			b.takeover_p2()
		a.step(DT)
		b.step(DT)
		if tick % 30 == 0:
			var da: int = a.state_digest()
			var db: int = b.state_digest()
			if da != db:
				issues.append("seed %d tick %d 摘要分叉 %d != %d" % [seed_value, tick, da, db])
				break
	# 终局也要一致
	if a.state_digest() != b.state_digest():
		issues.append("seed %d 终局摘要不一致" % seed_value)
	if not a.over or not b.over:
		issues.append("seed %d 在 %d tick 内没有收束" % [seed_value, max_ticks])
	print("  [%d] ticks=%d over=%s winner=%d digest=%d" % [seed_value, tick, str(a.over), a.winner, a.state_digest()])
	return issues


func _run_match5(seed_value: int) -> Array:
	var issues: Array = []
	var a = BattleSimScript.new()
	var b = BattleSimScript.new()
	a.setup("tiger", 0, seed_value, true, "fox")
	b.setup("tiger", 0, seed_value, true, "fox")
	if a.player2 == null or b.player2 == null:
		issues.append("5v5 合作没有生成 P2")
		return issues
	var tick := 0
	while tick < 40000 and not a.over and not b.over:
		tick += 1
		_apply(a, b, tick)
		a.step(DT)
		b.step(DT)
		if tick % 60 == 0 and a.state_digest() != b.state_digest():
			issues.append("5v5 seed %d tick %d 摘要分叉" % [seed_value, tick])
			break
	if a.state_digest() != b.state_digest():
		issues.append("5v5 终局摘要不一致")
	print("  [5v5 %d] ticks=%d over=%s digest=%d" % [seed_value, tick, str(a.over), a.state_digest()])
	return issues


func _init() -> void:
	var issues: Array = []
	# 1) 两局整局对照（含一次接管后仍一致）。
	issues += _run_match(20261201, 20000, 6000)
	issues += _run_match(20261202, 20000, 0)
	# 2) 摘要灵敏度：任何一处数值不同都必须变摘要。
	var s1 = BattleSimScript.new()
	var s2 = BattleSimScript.new()
	s1.setup("panda", 0, 777, false, "rabbit")
	s2.setup("panda", 0, 777, false, "rabbit")
	for i in range(120):
		s1.step(DT)
		s2.step(DT)
	var d0: int = s1.state_digest()
	if d0 != s2.state_digest():
		issues.append("相同输入摘要不一致")
	s2.player2.hp += 1.0
	if s1.state_digest() == s2.state_digest():
		issues.append("hp+1 摘要没有变化（灵敏度不足）")
	s2.player2.hp -= 1.0
	s1.player_move = Vector2(1, 0)
	s1.step(DT)
	s2.step(DT)
	if s1.state_digest() == s2.state_digest():
		issues.append("单侧移动后摘要没有变化")
	# 3) 5v5 双人整局对照（联机同样支持 5v5）。
	issues += _run_match5(20261204)
	# 4) 玩家职业与队友职业唯一性（合作模式）。
	var s3 = BattleSimScript.new()
	s3.setup("cat", 0, 555, false, "panda")
	var roles := {}
	for h in s3.heroes:
		if h.team == BattleSimScript.BLUE:
			roles[str(h.def.get("role", ""))] = true
	if roles.size() != 3:
		issues.append("合作模式蓝方职业不唯一：%d 种（应 3 人 3 职业）" % roles.size())
	if s3.player2.hero_id == s3.player.hero_id:
		issues.append("合作模式出现同英雄")
	if issues.is_empty():
		print("NETSIM_OK coop_digest/takeover/sensitivity")
	else:
		for i in issues:
			print("NETSIM_FAIL " + str(i))
	quit(0 if issues.is_empty() else 1)
