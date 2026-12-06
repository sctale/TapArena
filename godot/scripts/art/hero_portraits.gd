class_name HeroPortraits
extends RefCounted

# 4.51：进程级单例——32×32 头像合成与缓存只保留一份。
static var _shared: HeroPortraits = null


static func shared() -> HeroPortraits:
	if _shared == null:
		_shared = HeroPortraits.new()
	return _shared

# 32×32 英雄半身头像：比 HUD 用的 16×16 图标多一层明暗、耳/角/鳃和围巾细节。
# 选人卡片、详情弹窗与应用图标共用同一套形状，保持像素风。

const S := 32
const OUTLINE := Color("221a12")

var _cache: Dictionary = {}


func portrait(hero_id: String, fur: Color, cream: Color, dark: Color, accent: Color,
		with_bg := true) -> ImageTexture:
	var key := "portrait32_" + hero_id + ("_bg" if with_bg else "_nobg")
	if _cache.has(key):
		return _cache[key]
	var ops: Array = []
	if with_bg:
		_bg(ops, dark)
	_bust(ops, hero_id, fur, cream, dark, accent)
	var t := _compose(ops)
	_cache[key] = t
	return t


func _bust(ops: Array, id: String, fur: Color, cream: Color, dark: Color, accent: Color) -> void:
	# 肩/领/脖子/头的基础半身。坐标以 32×32 为画布。
	_add(ops, _rect(5, 25, 22, 7), accent)
	_add(ops, _rect(7, 25, 18, 2), _lighter(accent, 0.12))
	_add(ops, _rect(13, 21, 6, 6), fur)
	_add(ops, _rect(10, 5, 12, 18), fur)
	_add(ops, _rect(8, 8, 2, 11), fur)
	_add(ops, _rect(22, 8, 2, 11), fur)
	_add(ops, _rect(10, 4, 12, 3), _lighter(fur, 0.12))
	_add(ops, _rect(12, 20, 8, 3), _lighter(cream, 0.02))
	_add(ops, _rect(11, 11, 4, 4), Color("fbf8ef"))
	_add(ops, _rect(17, 11, 4, 4), Color("fbf8ef"))
	_add(ops, _rect(12, 12, 2, 2), dark)
	_add(ops, _rect(18, 12, 2, 2), dark)
	_add(ops, _rect(12, 12, 1, 1), Color.WHITE)
	_add(ops, _rect(18, 12, 1, 1), Color.WHITE)
	_add(ops, _rect(12, 17, 8, 5), cream)
	_add(ops, _rect(15, 17, 2, 2), dark)
	_add(ops, _rect(8, 15, 2, 2), _lighter(accent, 0.04))
	_add(ops, _rect(22, 15, 2, 2), _lighter(accent, 0.04))
	# 围巾/领口：按 3D 模型的实际配色（不再一律用 accent）。
	var scarf: Color = {
		"tiger": Color("60a868"), "fox": Color("8060b8"), "rabbit": Color("f6aebc"),
		"bear": Color("60a868"), "frog": Color("6fae4a"), "cat": accent,
		"panda": accent, "owl": Color("485474"), "axolotl": accent,
		"deer": accent, "turtle": Color("e0604f"), "hedgehog": Color("e0604f"),
		"redpanda": Color("f2c14e"), "wolf": Color("485474"), "crane": accent,
		"monkey": Color("e0604f"), "elephant": accent, "penguin": accent,
		"sheep": Color("f6aebc"), "bat": Color("2e2440"),
		"croc": accent, "giraffe": accent, "raccoon": accent, "koala": accent,
		"peacock": Color("B08AE8"), "qilin": Color("F2C14E"),
		"azure_dragon": Color("F2C14E"), "white_tiger": Color("F2C14E"),
		"vermilion_bird": Color("F2C14E"), "black_tortoise": Color("F2C14E"),
		"bee": Color("E8802E"),
		"dolphin": Color("8FE3D9"), "sloth": Color("C9B458"), "octopus": Color("E8A0B8"),
		"spider": Color("E86A6A"), "eagle": Color("F2C14E"),
	}.get(id, accent)
	_add(ops, _rect(8, 24, 16, 3), scarf)
	_add(ops, _rect(13, 26, 6, 2), _lighter(scarf, 0.10))

	match id:
		"tiger":
			_add(ops, _disc(9, 5, 3), _darker(fur, 0.92))
			_add(ops, _disc(23, 5, 3), _darker(fur, 0.92))
			_add(ops, _disc(9, 5, 1.4), cream)
			_add(ops, _disc(23, 5, 1.4), cream)
			for x in [10, 20]:
				_add(ops, _rect(x, 7, 1, 6), dark)
			_add(ops, _rect(13, 6, 1, 3), dark)
			_add(ops, _rect(18, 6, 1, 3), dark)
			_add(ops, _rect(15, 17, 2, 2), Color("5b3a28"))
		"fox":
			_add(ops, _poly([Vector2(10, 6), Vector2(10, 0), Vector2(15, 5)]), fur)
			_add(ops, _poly([Vector2(22, 6), Vector2(22, 0), Vector2(17, 5)]), fur)
			_add(ops, _poly([Vector2(11.5, 4.5), Vector2(11.5, 1.5), Vector2(14, 4.5)]), cream)
			_add(ops, _poly([Vector2(20.5, 4.5), Vector2(20.5, 1.5), Vector2(18, 4.5)]), cream)
			_add(ops, _rect(10, 16, 12, 5), cream)
			_add(ops, _rect(15, 16, 2, 2), dark)
			_add(ops, _diamond(24, 18, 2), accent)
		"rabbit":
			_add(ops, _rect(10, 0, 4, 8), cream)
			_add(ops, _rect(18, 0, 4, 8), cream)
			_add(ops, _rect(11, 1, 2, 6), Color("f2a6c0"))
			_add(ops, _rect(19, 1, 2, 6), Color("f2a6c0"))
			_add(ops, _rect(14, 17, 4, 3), Color("eca0ba"))
			_add(ops, _rect(15, 17, 2, 2), dark)
		"bear":
			_add(ops, _disc(9, 5, 3.2), _darker(fur, 0.9))
			_add(ops, _disc(23, 5, 3.2), _darker(fur, 0.9))
			_add(ops, _disc(9, 5, 1.5), cream)
			_add(ops, _disc(23, 5, 1.5), cream)
			_add(ops, _rect(10, 16, 12, 5), cream)
			_add(ops, _rect(14, 17, 4, 2), Color("3a2a20"))
		"frog":
			_add(ops, _disc(8, 7, 4.2), fur)
			_add(ops, _disc(24, 7, 4.2), fur)
			_add(ops, _disc(8, 7, 2.2), cream)
			_add(ops, _disc(24, 7, 2.2), cream)
			_add(ops, _rect(7, 13, 18, 2), dark)
			_add(ops, _rect(10, 15, 12, 4), cream)
			_add(ops, _rect(12, 17, 8, 2), Color("3a5a34"))
		"cat":
			_add(ops, _poly([Vector2(10, 6), Vector2(10, 0), Vector2(15, 5)]), fur)
			_add(ops, _poly([Vector2(22, 6), Vector2(22, 0), Vector2(17, 5)]), fur)
			_add(ops, _poly([Vector2(11.5, 4.5), Vector2(11.5, 1.5), Vector2(14, 4.5)]), accent)
			_add(ops, _poly([Vector2(20.5, 4.5), Vector2(20.5, 1.5), Vector2(18, 4.5)]), accent)
			for y in [15, 18]:
				_add(ops, _rect(5, y, 5, 1), cream)
				_add(ops, _rect(22, y, 5, 1), cream)
			_add(ops, _rect(15, 17, 2, 2), Color("e888a8"))
		"panda":
			_add(ops, _disc(9, 5, 3.2), dark)
			_add(ops, _disc(23, 5, 3.2), dark)
			_add(ops, _rect(9, 10, 5, 5), dark)
			_add(ops, _rect(18, 10, 5, 5), dark)
			_add(ops, _rect(11, 11, 2, 2), Color.WHITE)
			_add(ops, _rect(19, 11, 2, 2), Color.WHITE)
			_add(ops, _rect(13, 17, 6, 4), cream)
			_add(ops, _rect(15, 17, 2, 2), dark)
		"owl":
			_add(ops, _poly([Vector2(9, 7), Vector2(9, 0), Vector2(14, 5)]), dark)
			_add(ops, _poly([Vector2(23, 7), Vector2(23, 0), Vector2(18, 5)]), dark)
			_add(ops, _disc(11, 11, 4), cream)
			_add(ops, _disc(21, 11, 4), cream)
			_add(ops, _disc(11, 11, 2), dark)
			_add(ops, _disc(21, 11, 2), dark)
			_add(ops, _poly([Vector2(14, 17), Vector2(18, 17), Vector2(16, 21)]), accent)
			_add(ops, _rect(10, 24, 12, 4), cream)
		"axolotl":
			for sx in [-1, 1]:
				for k in range(3):
					var gy := 9 + k * 4
					var gx := 4 - k if sx < 0 else 26 + k
					_add(ops, _rect(gx, gy, 3, 2), _lighter(fur, 0.04 + k * 0.02))
			_add(ops, _rect(10, 6, 12, 2), _lighter(fur, 0.15))
			_add(ops, _rect(13, 17, 6, 4), cream)
			_add(ops, _rect(15, 17, 2, 2), dark)
			_add(ops, _rect(11, 24, 10, 2), _lighter(accent, 0.12))
		"deer":
			for sx in [-1, 1]:
				_add(ops, _rect(10 if sx < 0 else 20, 0, 2, 8), accent)
				_add(ops, _rect(7 if sx < 0 else 23, 2, 4, 2), accent)
				_add(ops, _rect(9 if sx < 0 else 21, 6, 4, 2), accent)
				_add(ops, _rect(9 if sx < 0 else 21, 7, 2, 8), fur)
				_add(ops, _rect(9 if sx < 0 else 21, 8, 1, 5), cream)
			_add(ops, _rect(12, 17, 8, 5), cream)
			_add(ops, _rect(15, 17, 2, 2), dark)
			_add(ops, _rect(7, 20, 2, 2), cream)
			_add(ops, _rect(23, 20, 2, 2), cream)
			_add(ops, _diamond(8, 26, 2), accent)
		"turtle":
			for sx in [-1, 1]:
				_add(ops, _rect(4 if sx < 0 else 25, 10, 3, 9), _darker(fur, 0.8))
				_add(ops, _rect(6 if sx < 0 else 23, 7, 3, 4), accent)
			_add(ops, _rect(9, 5, 14, 4), _darker(fur, 0.86))
			_add(ops, _rect(12, 17, 8, 4), cream)
			_add(ops, _rect(15, 17, 2, 2), dark)
		"hedgehog":
			for sx in [-1, 1]:
				for k in range(3):
					_add(ops, _rect((2 if sx < 0 else 27) - k if sx < 0 else (27 + k), 7 + k * 4, 3, 4), dark)
			_add(ops, _rect(12, 17, 8, 4), cream)
			_add(ops, _rect(15, 17, 2, 2), dark)
		"redpanda":
			_add(ops, _disc(9, 5, 3), dark)
			_add(ops, _disc(23, 5, 3), dark)
			_add(ops, _disc(9, 5, 1.4), cream)
			_add(ops, _disc(23, 5, 1.4), cream)
			_add(ops, _rect(10, 16, 12, 5), cream)
			_add(ops, _rect(15, 16, 2, 2), dark)
			_add(ops, _rect(12, 6, 8, 2), _lighter(fur, 0.12))
		"wolf":
			_add(ops, _poly([Vector2(10, 6), Vector2(10, 0), Vector2(15, 5)]), dark)
			_add(ops, _poly([Vector2(22, 6), Vector2(22, 0), Vector2(17, 5)]), dark)
			_add(ops, _rect(10, 16, 12, 5), cream)
			_add(ops, _rect(15, 16, 2, 2), dark)
			_add(ops, _rect(11, 10, 3, 2), cream)
		"monkey":
			_add(ops, _disc(7, 5, 3), fur)
			_add(ops, _disc(25, 5, 3), fur)
			_add(ops, _disc(7, 5, 1.4), cream)
			_add(ops, _disc(25, 5, 1.4), cream)
			_add(ops, _rect(10, 16, 12, 5), cream)
			_add(ops, _rect(15, 16, 2, 2), dark)
			_add(ops, _rect(9, 6, 14, 2), Color("f2c14e"))
			_add(ops, _rect(15, 5, 2, 3), Color("f2c14e"))
			_add(ops, _rect(23, 24, 3, 6), fur)
			_add(ops, _rect(25, 28, 3, 3), fur)
		"elephant":
			for sx in [-1, 1]:
				_add(ops, _rect(1 if sx < 0 else 25, 8, 6, 14), fur)
				_add(ops, _rect(2 if sx < 0 else 26, 10, 4, 10), cream)
			_add(ops, _rect(14, 18, 4, 10), fur)
			_add(ops, _rect(10, 20, 3, 5), cream)
			_add(ops, _rect(19, 20, 3, 5), cream)
			_add(ops, _rect(10, 24, 12, 3), cream)
			_add(ops, _rect(14, 17, 4, 2), dark)
		"penguin":
			for sx in [-1, 1]:
				_add(ops, _disc(5 if sx < 0 else 27, 9, 3), accent)
				_add(ops, _rect(7 if sx < 0 else 18, 8, 7, 10), cream)
			_add(ops, _rect(14, 0, 4, 3), accent)
			_add(ops, _poly([Vector2(14, 18), Vector2(18, 18), Vector2(16, 21)]), Color("f2a03c"))
			_add(ops, _rect(13, 25, 6, 2), cream)
		"sheep":
			for k in range(6):
				var wa := TAU * float(k) / 6.0
				_add(ops, _disc(16.0 + cos(wa) * 9.0, 8.0 + sin(wa) * 7.0, 3.2), cream)
			_add(ops, _rect(7, 3, 4, 3), Color("b28c5c"))
			_add(ops, _rect(21, 3, 4, 3), Color("b28c5c"))
			_add(ops, _rect(10, 16, 12, 5), cream)
			_add(ops, _rect(15, 17, 2, 2), Color("e888a8"))
			_add(ops, _rect(13, 26, 6, 2), Color("f2c14e"))
		"bat":
			_add(ops, _poly([Vector2(10, 7), Vector2(9, 0), Vector2(15, 6)]), dark)
			_add(ops, _poly([Vector2(22, 7), Vector2(23, 0), Vector2(17, 6)]), dark)
			_add(ops, _rect(3, 12, 4, 14), _darker(fur, 0.8))
			_add(ops, _rect(25, 12, 4, 14), _darker(fur, 0.8))
			_add(ops, _rect(10, 16, 12, 5), cream)
			_add(ops, _rect(13, 18, 2, 3), Color.WHITE)
			_add(ops, _rect(17, 18, 2, 3), Color.WHITE)
			_add(ops, _rect(15, 23, 2, 2), Color("f2c14e"))
		"croc":
			# 小鳄：长吻 + 白牙 + 眉骨。
			_add(ops, _rect(9, 9, 4, 1), _darker(fur, 0.8))
			_add(ops, _rect(19, 9, 4, 1), _darker(fur, 0.8))
			_add(ops, _rect(8, 14, 16, 7), fur)
			_add(ops, _rect(9, 17, 14, 5), cream)
			for k in range(4):
				_add(ops, _rect(10 + k * 4, 20, 2, 2), Color.WHITE)
			_add(ops, _rect(11, 17, 2, 2), dark)
			_add(ops, _rect(19, 17, 2, 2), dark)
		"giraffe":
			# 小长颈鹿：拉长的脸 + 小角 + 斑点。
			_add(ops, _rect(10, 4, 12, 19), fur)
			_add(ops, _rect(8, 5, 2, 4), fur)
			_add(ops, _rect(22, 5, 2, 4), fur)
			_add(ops, _rect(12, 0, 2, 4), accent)
			_add(ops, _rect(18, 0, 2, 4), accent)
			_add(ops, _disc(12, 0, 1.3), _darker(fur, 0.8))
			_add(ops, _disc(20, 0, 1.3), _darker(fur, 0.8))
			_add(ops, _rect(11, 6, 3, 3), Color("fbf8ef"))
			_add(ops, _rect(18, 6, 3, 3), Color("fbf8ef"))
			_add(ops, _rect(12, 7, 2, 2), dark)
			_add(ops, _rect(19, 7, 2, 2), dark)
			_add(ops, _rect(12, 15, 8, 6), cream)
			_add(ops, _rect(13, 17, 2, 2), dark)
			_add(ops, _rect(17, 17, 2, 2), dark)
			for k in range(2):
				_add(ops, _rect(11 + k * 7, 12, 3, 2), _darker(fur, 0.9))
		"raccoon":
			# 小浣熊：圆耳 + 黑眼罩 + 白鼻梁。
			_add(ops, _disc(9, 4, 3), fur)
			_add(ops, _disc(23, 4, 3), fur)
			_add(ops, _disc(9, 4, 1.4), cream)
			_add(ops, _disc(23, 4, 1.4), cream)
			_add(ops, _rect(9, 10, 14, 5), dark)
			_add(ops, _rect(10, 11, 4, 3), Color.WHITE)
			_add(ops, _rect(18, 11, 4, 3), Color.WHITE)
			_add(ops, _rect(11, 12, 2, 2), dark)
			_add(ops, _rect(19, 12, 2, 2), dark)
			_add(ops, _rect(12, 17, 8, 5), cream)
			_add(ops, _rect(15, 17, 2, 2), dark)
		"koala":
			# 小考拉：大圆耳 + 大鼻子 + 半睡眼。
			_add(ops, _disc(5, 8, 4.6), fur)
			_add(ops, _disc(27, 8, 4.6), fur)
			_add(ops, _disc(5, 8, 2.6), cream)
			_add(ops, _disc(27, 8, 2.6), cream)
			_add(ops, _rect(10, 9, 12, 4), fur)
			_add(ops, _rect(11, 12, 4, 1), dark)
			_add(ops, _rect(17, 12, 4, 1), dark)
			_add(ops, _rect(13, 15, 6, 5), dark)
			_add(ops, _rect(14, 16, 2, 1), _lighter(dark, 0.22))
			_add(ops, _rect(12, 20, 8, 3), cream)
		"peacock":
			# 小孔雀：三根翎羽 + 小金喙。
			for k in range(3):
				var pc: Color = [Color("3FA8A0"), Color("B08AE8"), Color("F2C14E")][k]
				_add(ops, _rect(12 + k * 3, 0, 2, 6), pc)
				_add(ops, _disc(13 + k * 3, 0, 1.3), Color("F2E8A8"))
			_add(ops, _rect(10, 6, 12, 2), Color("B08AE8"))
			_add(ops, _rect(13, 16, 6, 4), Color("F2C14E"))
			_add(ops, _poly([Vector2(13, 18), Vector2(19, 18), Vector2(16, 22)]),
				Color("E8A83C"))
		"crane":
			_add(ops, _rect(14, 0, 4, 4), accent)
			_add(ops, _poly([Vector2(14, 16), Vector2(18, 16), Vector2(16, 22)]), accent)
			_add(ops, _rect(5, 16, 4, 3), dark)
			_add(ops, _rect(23, 16, 4, 3), dark)
			_add(ops, _rect(10, 24, 12, 3), cream)
		"qilin":
			# 4.55 金麒麟：翠玉分叉鹿角 + 额心玉（与青龙的直金角分开）。
			for sx in [-1, 1]:
				_add(ops, _rect(9 if sx < 0 else 21, 0, 2, 7), accent)
				_add(ops, _rect(6 if sx < 0 else 22, 1, 4, 2), accent)
				_add(ops, _rect(12 if sx < 0 else 18, 3, 2, 2), _lighter(accent, 0.1))
			_add(ops, _rect(13, 6, 6, 2), _lighter(accent, 0.16))
			_add(ops, _rect(12, 18, 8, 4), cream)
			_add(ops, _rect(15, 19, 2, 2), dark)
			_add(ops, _rect(15, 23, 3, 2), accent)
		"azure_dragon":
			for sx in [-1, 1]:
				_add(ops, _rect(10 if sx < 0 else 20, 0, 2, 7), accent)
				_add(ops, _rect(7 if sx < 0 else 23, 1, 4, 2), accent)
				_add(ops, _rect(3 if sx < 0 else 27, 16, 5, 2), cream)
			_add(ops, _rect(12, 18, 8, 4), cream)
			_add(ops, _rect(15, 19, 2, 2), dark)
			_add(ops, _rect(14, 25, 4, 3), accent)
		"white_tiger":
			for sx in [-1, 1]:
				_add(ops, _rect(10 if sx < 0 else 20, 2, 2, 5), dark)
				_add(ops, _rect(8 if sx < 0 else 22, 6, 3, 2), dark)
				_add(ops, _rect(11 if sx < 0 else 18, 10, 3, 2), accent)
			_add(ops, _rect(12, 18, 8, 4), cream)
			_add(ops, _rect(15, 19, 2, 2), dark)
			_add(ops, _rect(14, 25, 4, 2), dark)
		"vermilion_bird":
			for k in range(3):
				_add(ops, _rect(12 + k * 3, 0, 2, 7), [fur, accent, Color("FF7A4F")][k])
				_add(ops, _disc(13 + k * 3, 0, 1.2), Color("FFD27A"))
			_add(ops, _poly([Vector2(13, 17), Vector2(19, 17), Vector2(16, 22)]), accent)
			_add(ops, _rect(10, 24, 12, 3), fur)
		"black_tortoise":
			_add(ops, _rect(8, 5, 16, 4), dark)
			_add(ops, _rect(11, 8, 10, 3), accent)
			_add(ops, _rect(13, 17, 6, 5), cream)
			_add(ops, _rect(15, 18, 2, 2), dark)
			_add(ops, _rect(8, 24, 16, 3), dark)
		"dolphin":
			# 浪浪：圆额 + 宽吻 + 头顶喷水孔水珠 + 侧鳍。
			_add(ops, _rect(10, 3, 12, 3), _lighter(fur, 0.1))
			_add(ops, _rect(13, 17, 6, 4), cream)
			_add(ops, _rect(15, 18, 2, 2), dark)
			_add(ops, _rect(15, 1, 2, 2), dark)
			_add(ops, _disc(16, 0, 1.3), Color(0.8, 0.96, 1.0))
			_add(ops, _rect(4, 23, 4, 5), _darker(fur, 0.9))
			_add(ops, _rect(24, 23, 4, 5), _darker(fur, 0.9))
		"sloth":
			# 懒懒：深色眼周大眼圈 + 重画的大眼 + 大白吻 + 呆毛。
			for sx in [-1, 1]:
				_add(ops, _rect(9 if sx < 0 else 18, 9, 6, 7), dark)
			for sx in [-1, 1]:
				var ex := 10 if sx < 0 else 18
				_add(ops, _rect(ex, 10, 4, 4), Color("fbf8ef"))
				_add(ops, _rect(ex + 1, 11, 2, 2), dark)
				_add(ops, _rect(ex + 1, 11, 1, 1), Color.WHITE)
			_add(ops, _rect(12, 17, 8, 4), cream)
			_add(ops, _rect(15, 18, 2, 2), dark)
			_add(ops, _rect(15, 2, 2, 3), _darker(fur, 0.88))
			_add(ops, _rect(17, 0, 2, 2), _darker(fur, 0.88))
		"octopus":
			# 墨墨：圆鼓头顶 + 眼周浅盘 + 触手裙摆 + 头顶墨囊口。
			_add(ops, _rect(8, 1, 16, 4), fur)
			for sx in [-1, 1]:
				_add(ops, _rect(9 if sx < 0 else 18, 9, 6, 6), cream)
			for sx in [-1, 1]:
				var ex2 := 10 if sx < 0 else 18
				_add(ops, _rect(ex2, 10, 4, 4), Color("fbf8ef"))
				_add(ops, _rect(ex2 + 1, 11, 2, 2), dark)
				_add(ops, _rect(ex2 + 1, 11, 1, 1), Color.WHITE)
			for k in range(5):
				_add(ops, _rect(6 + k * 4, 25, 4, 5), _darker(fur, 0.9))
				_add(ops, _disc(8 + k * 4, 30, 1.2), cream)
			_add(ops, _rect(15, 0, 2, 2), dark)
		"spider":
			# 丝丝：四眼 + 斜眉 + 小尖牙 + 头顶红点。
			for sx in [-1, 1]:
				var ex3 := 10 if sx < 0 else 19
				_add(ops, _rect(ex3, 10, 3, 3), Color("fbf8ef"))
				_add(ops, _rect(ex3 + 1, 10, 1, 1), dark)
				_add(ops, _rect(8 if sx < 0 else 22, 7, 2, 2), dark)
				_add(ops, _rect(9 if sx < 0 else 19, 8, 4, 1), dark)
			_add(ops, _rect(12, 16, 8, 5), cream)
			_add(ops, _rect(14, 20, 1, 2), cream)
			_add(ops, _rect(17, 20, 1, 2), cream)
			_add(ops, _rect(15, 3, 2, 2), accent)
		"eagle":
			# 凌凌：白首罩 + 重画锐眼黑眉 + 金黄弯喙。
			_add(ops, _rect(10, 4, 12, 19), cream)
			for sx in [-1, 1]:
				_add(ops, _rect(10 if sx < 0 else 20, 8, 4, 2), dark)
				_add(ops, _rect(11 if sx < 0 else 18, 10, 4, 4), Color("fbf8ef"))
				_add(ops, _rect(12 if sx < 0 else 19, 11, 2, 2), dark)
			_add(ops, _poly([Vector2(14, 17), Vector2(18, 17), Vector2(16, 21)]), Color("F2C14E"))
			_add(ops, _rect(15, 20, 2, 2), Color("D9A62E"))

	# 配件层：与 3D 模型一致，按角色补帽子/盾牌/法杖/花环/挎包等，保证选人卡能看出人设。
	match id:
		"tiger":
			_add(ops, _rect(6, 23, 20, 4), Color("60a868"))
			_add(ops, _rect(14, 27, 4, 4), Color("60a868"))
			_add(ops, _disc(5, 27, 3.4), Color("b28c5c"))
			_add(ops, _disc(5, 27, 1.6), Color("60a868"))
		"fox":
			_add(ops, _rect(5, 3, 22, 2), Color("8060b8"))
			_add(ops, _rect(10, 0, 12, 3), Color("8060b8"))
			_add(ops, _rect(13, 0, 6, 1), Color("a486d6"))
			_add(ops, _rect(16, 3, 2, 1), Color("f2c14e"))
			_add(ops, _rect(25, 27, 2, 5), Color("f2c14e"))
			_add(ops, _diamond(26, 24, 2), Color("f2c14e"))
		"rabbit":
			# 花环压在额头前缘，粉/金交替，白花在白毛上看不出来。
			for k in range(4):
				var wx := 9 + k * 4
				var wc: Color = [Color("f6aebc"), Color("f2c14e"), Color("f6aebc"), Color("f2c14e")][k]
				_add(ops, _rect(wx, 5, 2, 2), wc)
			_add(ops, _rect(9, 24, 14, 3), Color("f6aebc"))
			_add(ops, _rect(15, 27, 2, 2), Color.WHITE)
		"bear":
			_add(ops, _rect(7, 23, 18, 4), Color("60a868"))
			_add(ops, _rect(14, 27, 4, 4), Color("60a868"))
			_add(ops, _disc(4, 26, 3.2), Color("b28c5c"))
			_add(ops, _disc(4, 26, 1.4), Color("f2c14e"))
		"frog":
			_add(ops, _rect(5, 1, 22, 3), Color("6fae4a"))
			_add(ops, _rect(4, 3, 24, 1), Color("5c8f3c"))
			_add(ops, _rect(21, 0, 3, 2), Color("f6aebc"))
			_add(ops, _rect(22, 0, 1, 1), Color("f2c14e"))
		"cat":
			_add(ops, _rect(8, 23, 16, 3), accent)
			_add(ops, _disc(16, 27, 2.2), Color("f2c14e"))
		"panda":
			_add(ops, _rect(7, 23, 18, 3), accent)
			_add(ops, _rect(27, 3, 2, 22), Color("7cbf4a"))
			for y in [8, 14, 20]:
				_add(ops, _rect(26, y, 4, 1), Color("4e8c34"))
			_add(ops, _rect(25, 1, 4, 2), Color("9bd968"))
		"owl":
			_add(ops, _rect(7, 22, 18, 4), Color("485474"))
			_add(ops, _rect(25, 24, 2, 4), Color("485474"))
			_add(ops, _diamond(16, 27, 2), Color("f2c14e"))
		"axolotl":
			for sx in [-1, 1]:
				for k in range(3):
					var gy := 9 + k * 4
					var gx := (4 - k) if sx < 0 else (26 + k)
					_add(ops, _rect(gx, gy, 3, 2), Color("f6aebc"))
					_add(ops, _rect(gx + (2 if sx > 0 else 0), gy, 1, 1), Color("f49ea6"))
			_add(ops, _rect(27, 16, 3, 6), Color("f6aebc"))
		"deer":
			_add(ops, _rect(1, 24, 8, 6), Color("f0e8d2"))
			_add(ops, _rect(1, 23, 8, 2), Color("b28c5c"))
			_add(ops, _rect(8, 27, 1, 4), Color("b28c5c"))
		"turtle":
			_add(ops, _rect(7, 23, 18, 4), Color("e0604f"))
			_add(ops, _rect(23, 25, 4, 3), Color("e0604f"))
		"hedgehog":
			_add(ops, _rect(7, 23, 18, 3), Color("e0604f"))
			_add(ops, _rect(23, 21, 2, 7), Color("8a5a3b"))
			_add(ops, _rect(25, 22, 4, 5), Color("b28c5c"))
			_add(ops, _rect(26, 21, 2, 2), Color("d8485a"))
		"redpanda":
			_add(ops, _rect(7, 23, 18, 3), Color("f2c14e"))
			_add(ops, _disc(9, 5, 1.3), Color("fff1dc"))
			_add(ops, _disc(23, 5, 1.3), Color("fff1dc"))
		"wolf":
			_add(ops, _rect(7, 22, 18, 3), Color("485474"))
			for k in range(3):
				_add(ops, _rect(12 + k * 3, 25, 2, 3), Color("f2f4f6"))
		"monkey":
			_add(ops, _rect(6, 23, 20, 3), Color("e0604f"))
			_add(ops, _rect(4, 27, 3, 3), Color("f2c14e"))
		"elephant":
			_add(ops, _rect(8, 23, 16, 3), accent)
			_add(ops, _rect(15, 26, 2, 2), Color("f2c14e"))
		"penguin":
			_add(ops, _rect(9, 23, 14, 2), accent)
			_add(ops, _rect(14, 27, 4, 2), cream)
		"sheep":
			_add(ops, _rect(9, 23, 14, 3), accent)
			_add(ops, _disc(16, 27, 2.2), Color("f2c14e"))
			_add(ops, _rect(15, 26, 2, 1), Color("e8d08a"))
		"bat":
			_add(ops, _rect(7, 22, 18, 3), Color("2e2440"))
			_add(ops, _rect(15, 23, 2, 3), Color("f2c14e"))
			_add(ops, _rect(13, 26, 6, 2), _darker(Color("5a4a78"), 0.8))
		"croc":
			# 背脊 + 牙项链。
			_add(ops, _rect(4, 22, 24, 2), _darker(fur, 0.8))
			for k in range(6):
				_add(ops, _poly([Vector2(5 + k * 4, 22), Vector2(7 + k * 4, 22),
					Vector2(6 + k * 4, 19)]), _darker(fur, 0.72))
			for k in range(4):
				_add(ops, _rect(11 + k * 3, 26, 1, 2), Color.WHITE)
		"giraffe":
			# 肩部斑点 + 树叶结。
			for k in range(3):
				_add(ops, _rect(8 + k * 6, 24 + (k % 2), 3, 2), Color("8a5a3b"))
			_add(ops, _rect(27, 5, 4, 2), Color("7cbf4a"))
			_add(ops, _rect(29, 3, 2, 4), Color("9bd968"))
		"raccoon":
			# 环纹尾 + 金币。
			_add(ops, _rect(26, 20, 4, 9), fur)
			_add(ops, _rect(26, 22, 4, 2), dark)
			_add(ops, _rect(26, 26, 4, 2), dark)
			_add(ops, _disc(5, 27, 2.2), Color("f2c14e"))
		"koala":
			# 桉叶花环 + 小金铃。
			_add(ops, _rect(9, 3, 3, 3), Color("8fc45c"))
			_add(ops, _rect(13, 2, 3, 3), Color("a8d878"))
			_add(ops, _rect(17, 3, 3, 3), Color("8fc45c"))
			_add(ops, _rect(15, 26, 2, 2), Color("f2c14e"))
		"peacock":
			# 两侧开屏 + 胸前宝石。
			for k in range(4):
				var pc: Color = [Color("3FA8A0"), Color("B08AE8"), Color("F2C14E"),
					Color("3FA8A0")][k]
				_add(ops, _rect(1 + k, 8 + k * 4, 4, 2), pc)
				_add(ops, _rect(27 - k, 8 + k * 4, 4, 2), pc)
			_add(ops, _rect(14, 23, 4, 3), Color("F2E8A8"))
		"crane":
			_add(ops, _rect(9, 23, 14, 2), Color("f2c14e"))
			_add(ops, _rect(15, 22, 2, 2), Color("f2c14e"))
		"qilin":
			_add(ops, _rect(8, 24, 16, 3), Color("F2C14E"))
			_add(ops, _diamond(16, 27, 2), Color("63C6B0"))
			_add(ops, _rect(5, 28, 5, 2), cream)
			_add(ops, _rect(22, 28, 5, 2), cream)
		"azure_dragon":
			_add(ops, _rect(7, 24, 18, 3), Color("F2C14E"))
			for k in range(3):
				_add(ops, _rect(11 + k * 4, 20 - k, 2, 5), Color("7CF2E0"))
			_add(ops, _rect(4, 27, 6, 2), fur)
			_add(ops, _rect(22, 27, 6, 2), fur)
		"white_tiger":
			_add(ops, _rect(8, 24, 16, 3), Color("F2C14E"))
			_add(ops, _rect(5, 27, 5, 2), dark)
			_add(ops, _rect(22, 27, 5, 2), dark)
		"vermilion_bird":
			_add(ops, _rect(7, 24, 18, 3), fur)
			for sx in [-1, 1]:
				_add(ops, _rect(2 if sx < 0 else 27, 18 + sx, 4, 7), Color("FF7A4F"))
				_add(ops, _rect(1 if sx < 0 else 28, 16 + sx, 3, 5), accent)
		"black_tortoise":
			_add(ops, _rect(7, 24, 18, 3), dark)
			_add(ops, _rect(10, 21, 12, 3), accent)
			_add(ops, _rect(14, 20, 4, 2), cream)
		"bee":
			# 蜂蜂：蜜蜂。大复眼 + 触角 + 黄黑条纹服 + 白翅 + 尾针点。
			_add(ops, _rect(11, 8, 5, 6), Color("20180f"))
			_add(ops, _rect(17, 8, 5, 6), Color("20180f"))
			_add(ops, _rect(12, 9, 2, 2), Color.WHITE)
			_add(ops, _rect(18, 9, 2, 2), Color.WHITE)
			_add(ops, _rect(12, 0, 1, 5), dark)
			_add(ops, _rect(19, 0, 1, 5), dark)
			_add(ops, _disc(12, 1, 1.2), dark)
			_add(ops, _disc(19, 1, 1.2), dark)
			_add(ops, _rect(5, 21, 22, 2), dark)
			_add(ops, _rect(5, 24, 22, 2), dark)
			_add(ops, _rect(3, 14, 2, 7), Color("fff6dc"))
			_add(ops, _rect(27, 14, 2, 7), Color("fff6dc"))
		"squirrel":
			# 松松：大蓬尾（右侧）+ 腮帮 + 门牙 + 耳尖毛。
			_add(ops, _disc(26, 8, 4.2), fur)
			_add(ops, _disc(27.5, 14, 3.6), _darker(fur, 0.92))
			_add(ops, _rect(5, 17, 4, 4), cream)
			_add(ops, _rect(23, 17, 4, 4), cream)
			_add(ops, _rect(13, 19, 2, 3), Color.WHITE)
			_add(ops, _rect(17, 19, 2, 3), Color.WHITE)
			_add(ops, _disc(9, 4, 2.4), fur)
			_add(ops, _disc(23, 4, 2.4), fur)
			_add(ops, _rect(8, 1, 2, 2), dark)
			_add(ops, _rect(22, 1, 2, 2), dark)
		"chameleon":
			# 彩彩：头冠三角 + 眼环 + 右侧卷尾点 + 变色斑。
			_add(ops, _poly([Vector2(16, 0), Vector2(10, 5), Vector2(22, 5)]), accent)
			_add(ops, _poly([Vector2(16, 2), Vector2(12, 5), Vector2(20, 5)]), _darker(fur, 0.85))
			_add(ops, _disc(9, 13, 4.2), _lighter(fur, 0.1))
			_add(ops, _disc(23, 13, 4.2), _lighter(fur, 0.1))
			_add(ops, _disc(27, 20, 2.2), fur)
			_add(ops, _disc(26, 24, 1.8), _darker(fur, 0.9))
			_add(ops, _disc(23, 26, 1.4), accent)
			_add(ops, _rect(6, 21, 3, 2), accent)
		"firefly":
			# 闪闪：触角 + 额头灯 + 腹部亮斑 + 侧边发光尾。
			_add(ops, _rect(13, 0, 1, 5), Color("f2c14e"))
			_add(ops, _rect(18, 0, 1, 5), Color("f2c14e"))
			_add(ops, _disc(16, 7, 1.6), accent)
			_add(ops, _rect(12, 21, 8, 3), accent)
			_add(ops, _disc(27, 24, 2.6), accent)
			_add(ops, _disc(28, 28, 1.6), Color("fff3a0"))
			_add(ops, _disc(5, 24, 2.2), accent)
		"rhino":
			# 壮壮：鼻端金角 + 眉骨 + 圆耳 + 厚肩。
			_add(ops, _poly([Vector2(16, 20), Vector2(13, 24), Vector2(19, 24)]), Color("f2c14e"))
			_add(ops, _rect(25, 3, 3, 3), fur)
			_add(ops, _rect(5, 3, 3, 3), fur)
			_add(ops, _rect(11, 9, 4, 2), dark)
			_add(ops, _rect(17, 9, 4, 2), dark)
			_add(ops, _rect(6, 24, 4, 3), _darker(fur, 0.9))
			_add(ops, _rect(22, 24, 4, 3), _darker(fur, 0.9))

	# 重装备层：主武器/披风/盾画在左右空白列，不压脸。
	var steel32 := Color("dfe8f0")
	match id:
		"tiger":
			_add(ops, _rect(27, 9, 2, 12), steel32)
			_add(ops, _rect(28, 7, 1, 2), Color("f4f8ff"))
			_add(ops, _rect(25, 21, 6, 1), Color("f2c14e"))
			_add(ops, _rect(27, 22, 2, 3), Color("b28c5c"))
		"fox":
			_add(ops, _rect(3, 24, 3, 7), Color("a486d6"))
			_add(ops, _rect(26, 24, 3, 7), Color("a486d6"))
			_add(ops, _rect(3, 30, 3, 1), Color("f2c14e"))
			_add(ops, _rect(26, 30, 3, 1), Color("f2c14e"))
		"rabbit":
			_add(ops, _rect(28, 8, 2, 16), Color("b28c5c"))
			_add(ops, _rect(26, 5, 6, 2), Color("f2c14e"))
			_add(ops, _rect(25, 7, 2, 2), Color("f2c14e"))
			_add(ops, _rect(31, 7, 1, 2), Color("f2c14e"))
			_add(ops, _rect(0, 22, 4, 8), Color("f0e8d2"))
			_add(ops, _rect(0, 22, 4, 2), Color("f6aebc"))
			_add(ops, _rect(1, 25, 2, 1), Color("58c878"))
			_add(ops, _rect(2, 24, 1, 3), Color("58c878"))
		"bear":
			_add(ops, _rect(28, 10, 2, 18), Color("b28c5c"))
			_add(ops, _rect(24, 7, 8, 6), Color("8a5a3b"))
			_add(ops, _rect(24, 8, 8, 1), Color("9aa39a"))
			_add(ops, _rect(24, 12, 8, 1), Color("9aa39a"))
		"frog":
			_add(ops, _rect(28, 12, 2, 14), Color("b28c5c"))
			_add(ops, _rect(26, 7, 5, 5), Color("9fe8f0"))
			_add(ops, _rect(29, 4, 2, 2), Color("c8f4ff"))
		"cat":
			_add(ops, _rect(2, 8, 1, 16), Color("b28c5c"))
			_add(ops, _rect(0, 7, 3, 1), Color("b28c5c"))
			_add(ops, _rect(0, 24, 3, 1), Color("b28c5c"))
			_add(ops, _rect(4, 8, 1, 16), Color("f5eedc"))
		"panda":
			_add(ops, _rect(7, 3, 18, 1), Color("e8c98a"))
			_add(ops, _rect(12, 0, 8, 3), Color("d8b878"))
			_add(ops, _rect(15, 0, 2, 1), Color("c8a864"))
		"owl":
			_add(ops, _rect(3, 24, 3, 7), Color("485474"))
			_add(ops, _rect(26, 24, 3, 7), Color("485474"))
			_add(ops, _rect(28, 8, 2, 16), Color("b28c5c"))
			_add(ops, _rect(26, 5, 6, 2), Color("f2c14e"))
			_add(ops, _rect(25, 7, 2, 2), Color("f2c14e"))
			_add(ops, _rect(31, 7, 1, 2), Color("f2c14e"))
		"axolotl":
			_add(ops, _rect(0, 21, 5, 9), Color("f0e8d2"))
			_add(ops, _rect(1, 23, 3, 1), Color("f6aebc"))
			_add(ops, _rect(1, 26, 3, 1), Color("f6aebc"))
			_add(ops, _rect(1, 29, 3, 1), Color("f6aebc"))
		"deer":
			_add(ops, _rect(2, 6, 1, 20), Color("b28c5c"))
			_add(ops, _rect(0, 5, 3, 1), Color("b28c5c"))
			_add(ops, _rect(0, 26, 3, 1), Color("b28c5c"))
			_add(ops, _rect(4, 6, 1, 20), Color("f5eedc"))
		"turtle":
			_add(ops, _rect(0, 20, 6, 11), Color("b28c5c"))
			_add(ops, _rect(0, 20, 6, 1), Color("f0e8d2"))
			_add(ops, _rect(2, 24, 2, 4), Color("9aa39a"))
		"hedgehog":
			_add(ops, _rect(2, 10, 2, 7), steel32)
			_add(ops, _rect(2, 17, 2, 3), Color("b28c5c"))
			_add(ops, _rect(28, 10, 2, 7), steel32)
			_add(ops, _rect(28, 17, 2, 3), Color("b28c5c"))
		"redpanda":
			_add(ops, _rect(28, 7, 2, 14), Color("f27a32"))
			_add(ops, _rect(29, 9, 1, 10), Color("ffd08a"))
			_add(ops, _rect(28, 5, 2, 2), Color("ffe0a8"))
		"wolf":
			_add(ops, _rect(2, 12, 1, 5), Color("dfe8f0"))
			_add(ops, _rect(29, 12, 1, 5), Color("dfe8f0"))
			_add(ops, _rect(4, 25, 3, 6), Color("9aa8b8"))
			_add(ops, _rect(25, 25, 3, 6), Color("9aa8b8"))
		"monkey":
			_add(ops, _rect(29, 4, 2, 23), Color("b28c5c"))
			_add(ops, _rect(28, 3, 4, 2), Color("f2c14e"))
			_add(ops, _rect(28, 26, 4, 2), Color("f2c14e"))
		"elephant":
			_add(ops, _rect(28, 12, 2, 14), Color("b28c5c"))
			_add(ops, _rect(24, 5, 8, 7), Color("8a5a3b"))
			_add(ops, _rect(24, 6, 8, 1), Color("9aa39a"))
			_add(ops, _rect(24, 10, 8, 1), Color("9aa39a"))
		"penguin":
			_add(ops, _rect(28, 8, 2, 16), Color("b28c5c"))
			_add(ops, _rect(26, 5, 6, 2), Color("9fe8f0"))
			_add(ops, _rect(28, 4, 2, 5), Color("9fe8f0"))
			_add(ops, _rect(27, 6, 4, 1), Color("c8f4ff"))
		"sheep":
			_add(ops, _rect(28, 9, 2, 15), Color("b28c5c"))
			_add(ops, _rect(24, 5, 7, 5), Color("f5eedc"))
			_add(ops, _rect(26, 3, 4, 3), Color("f5eedc"))
			_add(ops, _rect(27, 6, 2, 2), Color("f6aebc"))
		"bat":
			_add(ops, _rect(2, 10, 2, 12), Color("b08ae8"))
			_add(ops, _rect(29, 10, 2, 12), Color("b08ae8"))
			_add(ops, _rect(1, 8, 1, 4), Color("f0e0ff"))
			_add(ops, _rect(30, 8, 1, 4), Color("f0e0ff"))
		"croc":
			# 骨牙大棒：木柄 + 石块 + 三颗牙。
			_add(ops, _rect(28, 10, 2, 16), Color("b28c5c"))
			_add(ops, _rect(25, 5, 8, 6), Color("8a8f88"))
			_add(ops, _rect(25, 7, 8, 1), Color("c8ccc4"))
			for k in range(3):
				_add(ops, _rect(25, 11, 2, 2), Color.WHITE)
		"giraffe":
			# 树叶长杖。
			_add(ops, _rect(29, 3, 2, 23), Color("b28c5c"))
			_add(ops, _rect(25, 3, 5, 3), Color("7cbf4a"))
			_add(ops, _rect(30, 1, 2, 3), Color("9bd968"))
			_add(ops, _rect(27, 7, 4, 2), Color("c8e878"))
			_add(ops, _disc(4, 27, 2.4), Color("f2c14e"))
		"raccoon":
			# 左手圆盖盾 + 右手短匕。
			_add(ops, _disc(4, 26, 4.2), Color("b28c5c"))
			_add(ops, _disc(4, 26, 2.6), Color("8a8f88"))
			_add(ops, _disc(4, 26, 1.4), Color("c8ccc4"))
			_add(ops, _rect(29, 8, 2, 14), Color("dfe8f0"))
			_add(ops, _rect(29, 20, 2, 3), Color("b28c5c"))
		"koala":
			# 桉树枝。
			_add(ops, _rect(28, 8, 2, 16), Color("b28c5c"))
			_add(ops, _disc(26, 5, 3), Color("8fc45c"))
			_add(ops, _disc(30, 4, 2.6), Color("a8d878"))
			_add(ops, _disc(28, 8, 2.2), Color("7cbf4a"))
		"peacock":
			# 羽扇：五根彩色羽毛从手心展开。
			for k in range(5):
				var pc: Color = [Color("3FA8A0"), Color("B08AE8"), Color("F2C14E"),
					Color("3FA8A0"), Color("B08AE8")][k]
				var a := deg_to_rad(-62.0 + 16.0 * float(k))
				var dir := Vector2(cos(a), sin(a))
				var per := Vector2(-dir.y, dir.x)
				var p0 := Vector2(27.5, 25.0)
				_add(ops, _poly([p0 + per, p0 + dir * 13.0 + per * 0.5,
					p0 + dir * 13.0 - per * 0.5]), pc)
				_add(ops, _disc(27.5 + dir.x * 13.0, 25.0 + dir.y * 13.0, 1.2),
					Color("F2E8A8"))
		"crane":
			_add(ops, _rect(25, 5, 7, 2), Color("f5eedc"))
			_add(ops, _rect(27, 3, 3, 3), Color("9fe8f0"))
		"qilin":
			_add(ops, _rect(28, 12, 2, 16), Color("b28c5c"))
			_add(ops, _rect(26, 8, 6, 3), Color("f2c14e"))
			_add(ops, _disc(29, 6, 3), Color("63C6B0"))
			_add(ops, _rect(29, 5, 1, 1), Color("eaffc0"))
		"azure_dragon":
			_add(ops, _rect(28, 5, 2, 23), Color("b28c5c"))
			_add(ops, _rect(25, 7, 8, 2), Color("f2c14e"))
			_add(ops, _rect(28, 2, 2, 8), Color("7CF2E0"))
			_add(ops, _rect(24, 4, 2, 6), Color("7CF2E0"))
			_add(ops, _rect(32, 4, 2, 6), Color("7CF2E0"))
		"white_tiger":
			for sy in [8, 20]:
				_add(ops, _rect(28, sy, 2, 10), Color("dfe8f0"))
				_add(ops, _rect(29, sy - 1, 1, 3), Color("ffffff"))
				_add(ops, _rect(27, sy + 9, 4, 2), Color("f2c14e"))
		"vermilion_bird":
			for k in range(5):
				var pc: Color = [Color("E85C4A"), Color("FF7A4F"), Color("FFB15A"),
					Color("FF7A4F"), Color("E85C4A")][k]
				var a := deg_to_rad(-70.0 + 18.0 * float(k))
				var dir := Vector2(cos(a), sin(a))
				var per := Vector2(-dir.y, dir.x)
				var p0 := Vector2(27.5, 25.0)
				_add(ops, _poly([p0 + per, p0 + dir * 12.0 + per * 0.5,
					p0 + dir * 12.0 - per * 0.5]), pc)
				_add(ops, _disc(27.5 + dir.x * 12.0, 25.0 + dir.y * 12.0, 1.1),
					Color("FFD27A"))
		"black_tortoise":
			_add(ops, _rect(2, 17, 6, 13), Color("46556B"))
			_add(ops, _rect(3, 19, 4, 9), Color("F2C14E"))
			_add(ops, _rect(4, 21, 2, 5), Color("D8D3B8"))
			_add(ops, _rect(28, 18, 3, 11), Color("46556B"))
			_add(ops, _rect(27, 16, 5, 4), Color("F2C14E"))


func _bg(ops: Array, dark: Color) -> void:
	# 深色底 + 上方一点主题色光晕，卡片/弹窗缩放时仍能看清轮廓。
	var base := Color(dark.r * 0.30, dark.g * 0.30, dark.b * 0.30, 1.0)
	_add(ops, _rect(0, 0, S, S), base)
	_add(ops, _disc(16, 12, 15), Color(base.r * 1.22, base.g * 1.22, base.b * 1.22, 1.0))
	_add(ops, _rect(0, 27, S, 5), Color(base.r * 0.72, base.g * 0.72, base.b * 0.72, 1.0))


func _compose(ops: Array) -> ImageTexture:
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var union := _empty()
	for op in ops:
		var mask: PackedByteArray = op["mask"]
		for i in range(S * S):
			if mask[i] == 1:
				union[i] = 1
	for y in range(S):
		for x in range(S):
			var i := y * S + x
			if union[i] != 1:
				continue
			var color := Color(0, 0, 0, 0)
			for op in ops:
				var mask: PackedByteArray = op["mask"]
				if mask[i] == 1:
					color = op["color"]
			img.set_pixel(x, y, color)
	for y in range(S):
		for x in range(S):
			var i := y * S + x
			if union[i] == 1:
				continue
			if (x > 0 and union[i - 1] == 1) or (x < S - 1 and union[i + 1] == 1) \
					or (y > 0 and union[i - S] == 1) or (y < S - 1 and union[i + S] == 1):
				img.set_pixel(x, y, OUTLINE)
	return ImageTexture.create_from_image(img)


func _add(ops: Array, mask: PackedByteArray, color: Color) -> void:
	ops.append({"mask": mask, "color": color})


func _empty() -> PackedByteArray:
	var m := PackedByteArray()
	m.resize(S * S)
	m.fill(0)
	return m


func _plot(m: PackedByteArray, x: int, y: int) -> void:
	if x < 0 or y < 0 or x >= S or y >= S:
		return
	m[y * S + x] = 1


func _rect(x0: int, y0: int, w: int, h: int) -> PackedByteArray:
	var m := _empty()
	for y in range(y0, y0 + h):
		for x in range(x0, x0 + w):
			_plot(m, x, y)
	return m


func _disc(cx: float, cy: float, r: float) -> PackedByteArray:
	var m := _empty()
	for y in range(S):
		for x in range(S):
			var dx := float(x) + 0.5 - cx
			var dy := float(y) + 0.5 - cy
			if dx * dx + dy * dy <= r * r:
				_plot(m, x, y)
	return m


func _poly(pts: Array) -> PackedByteArray:
	var m := _empty()
	for y in range(S):
		for x in range(S):
			if _inside(Vector2(float(x) + 0.5, float(y) + 0.5), pts):
				_plot(m, x, y)
	return m


func _diamond(cx: int, cy: int, r: int) -> PackedByteArray:
	var m := _empty()
	for y in range(cy - r, cy + r + 1):
		for x in range(cx - r, cx + r + 1):
			if absi(x - cx) + absi(y - cy) <= r:
				_plot(m, x, y)
	return m


func _inside(p: Vector2, pts: Array) -> bool:
	var inside := false
	var j := pts.size() - 1
	for i in range(pts.size()):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[j]
		if ((a.y > p.y) != (b.y > p.y)) and (p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x):
			inside = not inside
		j = i
	return inside


func _lighter(c: Color, k: float) -> Color:
	return Color(minf(1.0, c.r + k), minf(1.0, c.g + k), minf(1.0, c.b + k), c.a)


func _darker(c: Color, k: float) -> Color:
	return Color(c.r * k, c.g * k, c.b * k, c.a)
