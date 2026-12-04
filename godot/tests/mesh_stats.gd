extends SceneTree

# 体素网格构建统计（手动运行，不进构建）：
#   godot --headless --path godot --script res://tests/mesh_stats.gd
# 输出每个模型的面数 / 被剔除面数 / 剔除率；剔除率异常高（>90%）需人工复核保守判定。

func _init() -> void:
	var atlas: PixelAtlas = PixelAtlas.new()
	var rows: Array = []
	var t_begin := Time.get_ticks_usec()
	var f := FileAccess.open("res://data/heroes.json", FileAccess.READ)
	var heroes: Array = JSON.parse_string(f.get_as_text())["heroes"]
	f.close()
	var blue := Color("4fa8e0")
	var red := Color("f07a63")
	for h in heroes:
		var t0 := Time.get_ticks_usec()
		var id := str(h["id"])
		var fur := Color(str(h.get("fur", "#9daabc")))
		var dark := Color(str(h.get("dark", "#4a5260")))
		var cream := Color(str(h.get("cream", "#f2f4f6")))
		var accent := Color(str(h.get("accent", "#7b54c7")))
		var pants := str(h.get("pants", "navy"))
		var parts: Dictionary = BlockModels.hero_parts(id, atlas, fur, cream, dark, accent, pants)
		var t := 0
		var c := 0
		var v := 0
		for key in parts["mesh"]:
			var m: ArrayMesh = parts["mesh"][key]
			t += int(m.get_meta("faces_total", 0))
			c += int(m.get_meta("faces_culled", 0))
			v += _verts(m)
		rows.append(["hero/" + id, t, c, v,
			(Time.get_ticks_usec() - t0) / 1000.0])
	rows.append(_stat("minion/blue", BlockModels.minion(atlas, blue, 30.0, 0)))
	rows.append(_stat("minion/red", BlockModels.minion(atlas, red, 30.0, 1)))
	rows.append(_stat("support/blue", BlockModels.support_minion(atlas, blue, 0)))
	rows.append(_stat("support/red", BlockModels.support_minion(atlas, red, 1)))
	for kind in ["boar", "wolf", "crab"]:
		rows.append(_stat("jungle/" + kind, BlockModels.jungle_monster(atlas, kind)))
	rows.append(_stat("river/tide", BlockModels.river_boss(atlas, "tide")))
	rows.append(_stat("river/flame", BlockModels.river_boss(atlas, "flame")))
	rows.append(_stat("boss/ground", BlockModels.boss(atlas, blue, 0, false)))
	rows.append(_stat("boss/fly", BlockModels.boss(atlas, blue, 0, true)))
	rows.append(_stat("tower", BlockModels.tower(atlas, blue, 58.0, 130.0, 0)))
	rows.append(_stat("base_pedestal", BlockModels.base_pedestal(atlas, 70.0, 0)))
	rows.append(_stat("base_crystal", BlockModels.base_crystal(atlas, blue, 40.0, 90.0, 0)))
	rows.append(_stat("tree", BlockModels.tree(atlas, 0, Color("6fae4a"))))
	rows.append(_stat("rock", BlockModels.rock(atlas, 0)))
	rows.append(_stat("mushroom", BlockModels.mushroom(atlas)))
	rows.append(_stat("potion", BlockModels.potion(atlas)))
	var total_t := 0
	var total_c := 0
	var total_v := 0
	for r in rows:
		total_t += int(r[1])
		total_c += int(r[2])
		total_v += int(r[3])
		print("%-18s faces=%4d culled=%4d verts=%5d (%5.1f%%) %6.2fms" % [r[0], r[1], r[2], r[3],
			100.0 * float(r[2]) / maxf(1.0, float(r[1] + r[2])), float(r[4]) if r.size() > 4 else 0.0])
	print("MESH_STATS_OK models=%d kept=%d culled=%d verts=%d (%.2f v/face) rate=%.1f%% build_total=%.1fms" % [
		rows.size(), total_t, total_c, total_v,
		float(total_v) / maxf(1.0, float(total_t)),
		100.0 * float(total_c) / maxf(1.0, float(total_t + total_c)),
		(Time.get_ticks_usec() - t_begin) / 1000.0])
	quit()


func _stat(name: String, m: ArrayMesh) -> Array:
	return [name, int(m.get_meta("faces_total", 0)), int(m.get_meta("faces_culled", 0)), _verts(m)]


func _verts(m: ArrayMesh) -> int:
	if m.get_surface_count() == 0:
		return 0
	return (m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
