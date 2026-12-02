extends SceneTree

# 胜负判定分布探针（手动运行，不进构建）：
#   godot --headless --path godot --script res://tests/verdict_probe.gd
# 输出 3v3 / 5v5 各 10 局的结局原因、比分、剩余塔数与水晶血量，用于校准时间到判定方案。

const BattleSimScript = preload("res://scripts/core/battle_sim.gd")
const HERO_IDS := ["tiger", "fox", "rabbit", "bear", "frog", "cat", "panda", "owl", "axolotl", "deer"]
const MATCHES := 10
const DT := 1.0 / 60.0
const MAX_SIM_SECONDS := 560.0


func _init() -> void:
	for five_v_five in [false, true]:
		var reasons := {}
		var wins := [0, 0]
		for i in range(MATCHES):
			var sim = BattleSimScript.new()
			sim.setup(HERO_IDS[i % HERO_IDS.size()], i % 2, 30000 + i, five_v_five)
			var elapsed := 0.0
			while not sim.over and elapsed < MAX_SIM_SECONDS:
				sim.step(DT)
				elapsed += DT
			var ab := 0
			for t in sim.towers_blue:
				if t.is_alive():
					ab += 1
			var ar := 0
			for t in sim.towers_red:
				if t.is_alive():
					ar += 1
			var reason := str(sim.end_reason)
			reasons[reason] = int(reasons.get(reason, 0)) + 1
			if sim.winner == sim.BLUE:
				wins[0] += 1
			elif sim.winner == sim.RED:
				wins[1] += 1
			print("%s m%02d winner=%2d clock=%6.1f pts=%4.0f:%4.0f reason=%-28s score=%2d:%2d towers=%d:%d base=%.2f/%.2f" % [
				"5v5" if five_v_five else "3v3", i, sim.winner, sim.clock,
				sim.team_score(sim.BLUE), sim.team_score(sim.RED), reason,
				sim.score_blue, sim.score_red, ab, ar,
				sim.base_blue.hp / sim.base_blue.max_hp, sim.base_red.hp / sim.base_red.max_hp])
		print("SUMMARY %s wins=%d:%d reasons=%s" % [
			"5v5" if five_v_five else "3v3", wins[0], wins[1], str(reasons)])
	quit()
