extends SceneTree

# 生成图标与图集预览，供人工核对像素风一致性。
# 运行：godot --headless --path godot --script res://tests/icon_sheet.gd

const PixelIconsScript = preload("res://scripts/art/pixel_icons.gd")
const PixelAtlasScript = preload("res://scripts/art/pixel_atlas.gd")
const HeroPortraitsScript = preload("res://scripts/art/hero_portraits.gd")

const SKILLS := [
	"skill_dash", "skill_aoe", "skill_splash", "skill_cone", "skill_shield", "skill_heal",
	"skill_pull", "skill_leap", "skill_multi", "skill_radial", "skill_projectile",
	"ui_heart", "ui_sword", "ui_clock", "ui_tower", "ui_gem", "ui_star",
]


func _hero_rows() -> Array:
	var rows: Array = []
	for h in heroes_data:
		rows.append({
			"id": str(h["id"]),
			"fur": Color(str(h.get("fur", "#9daabc"))),
			"cream": Color(str(h.get("cream", "#f2f4f6"))),
			"dark": Color(str(h.get("dark", "#4a5260"))),
			"accent": Color(str(h.get("accent", "#7b54c7"))),
		})
	return rows


var heroes_data: Array = []


func _init() -> void:
	DirAccess.make_dir_recursive_absolute("res://build")
	var icons = PixelIconsScript.new()
	var f := FileAccess.open("res://data/heroes.json", FileAccess.READ)
	heroes_data = JSON.parse_string(f.get_as_text())["heroes"]
	f.close()

	# 4.51：全量预览——UI/技能图标 + 30 位英雄 16×16 头像 + 30 位大招图标。
	var entries: Array = []
	for k in SKILLS:
		entries.append({"tex": icons.tex(k), "name": k})
	for row in _hero_rows():
		entries.append({
			"tex": icons.hero_portrait(row["id"], row["fur"], row["cream"], row["dark"], row["accent"]),
			"name": "hero16_" + str(row["id"]),
		})
		entries.append({"tex": icons.ult_icon(str(row["id"])), "name": "ult_" + str(row["id"])})
	_sheet(entries, 16, 4, 8, "res://build/icon-sheet.png")

	# 30 位英雄 32×32 头像（与首页一致），用于人工核对与 16×16 降采样对照。
	var portraits = HeroPortraitsScript.new()
	var p32: Array = []
	for row in _hero_rows():
		p32.append({
			"tex": portraits.portrait(row["id"], row["fur"], row["cream"], row["dark"], row["accent"]),
			"name": "hero32_" + str(row["id"]),
		})
	_sheet(p32, 32, 2, 8, "res://build/hero32-sheet.png")

	var atlas = PixelAtlasScript.new()
	var atlas_entries: Array = []
	var atlas_img: Image = atlas.texture.get_image()
	for i in range(20):
		var col: int = i % 16
		var row: int = i / 16
		var tile: Image = atlas_img.get_region(Rect2i(col * 16, row * 16, 16, 16))
		atlas_entries.append({"img": tile, "name": "tile_%d" % i})
	_image_sheet(atlas_entries, 16, 6, 6, "res://build/atlas-sheet.png")
	print("SHEET_OK icons=%d" % entries.size())
	quit(0)


func _sheet(entries: Array, src_size: int, scale: int, cols: int, path: String) -> void:
	var imgs: Array = []
	for e in entries:
		imgs.append({"img": (e["tex"] as ImageTexture).get_image(), "name": str(e["name"])})
	_image_sheet(imgs, src_size, scale, cols, path)


func _image_sheet(entries: Array, src_size: int, scale: int, cols: int, path: String) -> void:
	var cell := src_size * scale
	var pad := 8
	var rows := int(ceil(float(entries.size()) / float(cols)))
	var sheet := Image.create(cols * (cell + pad) + pad, rows * (cell + pad) + pad, false, Image.FORMAT_RGBA8)
	sheet.fill(Color("1e2a26"))
	for i in range(entries.size()):
		var img: Image = entries[i]["img"]
		var col := i % cols
		var row := i / cols
		var ox := pad + col * (cell + pad)
		var oy := pad + row * (cell + pad)
		for y in range(cell):
			for x in range(cell):
				var c := img.get_pixel(x / scale, y / scale)
				if c.a > 0.05:
					sheet.set_pixel(ox + x, oy + y, c)
	sheet.save_png(ProjectSettings.globalize_path(path))
