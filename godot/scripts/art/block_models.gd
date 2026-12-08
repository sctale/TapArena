class_name BlockModels
extends RefCounted

# 方块体素模型库：英雄、小兵、塔、水晶、树、石头、蘑菇、路牌、药瓶、云、脚下队环。
# 全部按「16 单位 ≈ 1 个方块」的比例搭建，保持粗颗粒的方块游戏观感。
# 4.14 起造型与配色对齐宣传片：腮红/眼高光、navy 裤深色鞋、队伍配饰、奶油石建筑。

const SHOE := Color("3a3432")
const SCARF_GREEN := Color("60a868")
const SCARF_RED := Color("e0604f")
const NAVY := Color("485474")
const GOLD := Color("f2c14e")
const PINK := Color("f6aebc")
const BLUSH := Color("f49ea6")
const BERRY := Color("d8485a")


static func _b(boxes: Array, pos: Vector3, size: Vector3, tile: String, tint: Color, faces := {},
		part := "") -> void:
	var b: Dictionary = VoxelModel.box(pos, size, tile, tint, faces)
	if part != "":
		b["part"] = part
	boxes.append(b)


static func _darker(c: Color, k := 0.82) -> Color:
	return Color(c.r * k, c.g * k, c.b * k, c.a)


static func _uf_find(parent: Array, i: int) -> int:
	var root := i
	while int(parent[root]) != root:
		root = int(parent[root])
	var cur := i
	while int(parent[cur]) != root:
		var nxt := int(parent[cur])
		parent[cur] = root
		cur = nxt
	return root


static func floating_issues(id: String, fur: Color, cream: Color, dark: Color, accent: Color,
		pants := "navy") -> Array:
	# 4.72 结构连通性守卫：英雄全部盒子（含装备）按 AABB 膨胀 0.5 做并查集，
	# 与躯干主簇断开的簇逐个报错；特意悬空的装饰在盒子上标 "float": true 豁免
	# （喷泉水珠这类脱离身体的粒子），float 盒既不参与连通也不报错。
	# 坐标语义：盒子 y 是底面高度，x/z 是中心。
	var boxes := _hero_boxes(id, fur, cream, dark, accent, pants)
	var issues: Array = []
	var n := boxes.size()
	if n == 0:
		return issues
	var pad := 0.5
	var aabbs: Array = []
	var floats: Array = []
	var main_idx := 0
	var main_vol := -1.0
	for i in range(n):
		var b: Dictionary = boxes[i]
		var sz: Vector3 = b.get("size", Vector3.ONE)
		var c: Vector3 = b.get("pos", Vector3.ZERO)
		var rot: Vector3 = b.get("rot", Vector3.ZERO)
		if rot.length_squared() > 0.000001:
			# 武器/盾等静态旋转盒：按 8 个角点旋转后求真实 AABB。
			var rb := Basis.from_euler(rot)
			var origin: Vector3 = b.get("rot_origin", Vector3(c.x, c.y + sz.y * 0.5, c.z))
			var mn := Vector3(1.0e9, 1.0e9, 1.0e9)
			var mx := -mn
			for cx in [-0.5, 0.5]:
				for cy in [0.0, 1.0]:
					for cz in [-0.5, 0.5]:
						var v: Vector3 = c + Vector3(sz.x * float(cx), sz.y * float(cy), sz.z * float(cz))
						v = origin + rb * (v - origin)
						mn = Vector3(minf(mn.x, v.x), minf(mn.y, v.y), minf(mn.z, v.z))
						mx = Vector3(maxf(mx.x, v.x), maxf(mx.y, v.y), maxf(mx.z, v.z))
			aabbs.append(AABB(mn - Vector3(pad, pad, pad), (mx - mn) + Vector3(pad * 2.0, pad * 2.0, pad * 2.0)))
		else:
			aabbs.append(AABB(
				Vector3(c.x - sz.x * 0.5 - pad, c.y - pad, c.z - sz.z * 0.5 - pad),
				Vector3(sz.x + pad * 2.0, sz.y + pad * 2.0, sz.z + pad * 2.0)))
		floats.append(bool(b.get("float", false)))
		var vol: float = sz.x * sz.y * sz.z
		if c.y >= 24.0 and c.y <= 30.0 and vol > main_vol:
			main_vol = vol
			main_idx = i
	var parent: Array = []
	for i in range(n):
		parent.append(i)
	for i in range(n):
		if floats[i]:
			continue
		for j in range(i + 1, n):
			if floats[j]:
				continue
			if (aabbs[i] as AABB).intersects(aabbs[j] as AABB):
				var ra := _uf_find(parent, i)
				var rb := _uf_find(parent, j)
				if ra != rb:
					parent[rb] = ra
	var root_main := _uf_find(parent, main_idx)
	var reported: Dictionary = {}
	for i in range(n):
		if floats[i] or i == main_idx:
			continue
		var r := _uf_find(parent, i)
		if r == root_main or reported.has(r):
			continue
		reported[r] = true
		var b2: Dictionary = boxes[i]
		var c2: Vector3 = b2.get("pos", Vector3.ZERO)
		issues.append("%s 有部件悬空未连接（起点 y=%.0f x=%.0f z=%.0f）" % [id, c2.y, c2.x, c2.z])
	return issues


static func _lighter(c: Color, k := 0.14) -> Color:
	return Color(minf(1.0, c.r + k), minf(1.0, c.g + k), minf(1.0, c.b + k), c.a)


const HEAD_PIVOT := Vector3(0, 56, 0)
const ARM_L_PIVOT := Vector3(-20, 52, 0)
const ARM_R_PIVOT := Vector3(20, 52, 0)
const LEG_L_PIVOT := Vector3(-8, 26, 0)
const LEG_R_PIVOT := Vector3(8, 26, 0)
const TAIL_PIVOT := Vector3(0, 34, -12)


static func hero(id: String, atlas: PixelAtlas, fur: Color, cream: Color, dark: Color, accent: Color,
		pants := "navy") -> ArrayMesh:
	return VoxelModel.mesh(atlas, _hero_boxes(id, fur, cream, dark, accent, pants))


static func hero_parts(id: String, atlas: PixelAtlas, fur: Color, cream: Color, dark: Color, accent: Color,
		pants := "navy") -> Dictionary:
	# 把英雄拆成可独立旋转的部件，供战斗表现层摆动四肢。
	var pivots := {
		"body": Vector3.ZERO,
		"head": HEAD_PIVOT,
		"arm_l": ARM_L_PIVOT,
		"arm_r": ARM_R_PIVOT,
		"leg_l": LEG_L_PIVOT,
		"leg_r": LEG_R_PIVOT,
		"tail": TAIL_PIVOT,
	}
	var buckets := {
		"body": [], "head": [], "arm_l": [], "arm_r": [], "leg_l": [], "leg_r": [], "tail": [],
	}
	for b in _hero_boxes(id, fur, cream, dark, accent, pants):
		var part := _part_of(b)
		var pivot: Vector3 = pivots[part]
		var nb: Dictionary = b.duplicate()
		nb["pos"] = (b["pos"] as Vector3) - pivot
		if nb.has("rot_origin"):
			nb["rot_origin"] = (nb["rot_origin"] as Vector3) - pivot
		buckets[part].append(nb)
	var meshes := {}
	for part in buckets:
		meshes[part] = VoxelModel.mesh(atlas, buckets[part])
	return {"mesh": meshes, "pivots": pivots}


static func _part_of(b: Dictionary) -> String:
	# 显式归属优先（背包、背鳍这类跨部件配件），其余按包围盒位置推断。
	if b.has("part"):
		return str(b["part"])
	var pos: Vector3 = b.get("pos", Vector3.ZERO)
	var size: Vector3 = b.get("size", Vector3.ONE)
	if pos.z + size.z * 0.5 <= 0.0 and pos.y < 56.0:
		return "tail"
	if pos.y + size.y <= 27.0 and absf(pos.x) >= 1.0:
		return "leg_l" if pos.x < 0.0 else "leg_r"
	if absf(pos.x) >= 15.0 and pos.y < 56.0:
		return "arm_l" if pos.x < 0.0 else "arm_r"
	if pos.y >= 56.0:
		return "head"
	return "body"


static func _hero_boxes(id: String, fur: Color, cream: Color, dark: Color, accent: Color,
		pants := "navy") -> Array:
	# 英雄专属分支只放身体/服饰/头饰；主武器、盾、法杖、弓统一放 _gear_boxes。
	# 两边都放会在首页详情 3D 展示台出现「多一把武器」（4.34.1 修过狐狸/熊猫/老虎）。
	var boxes: Array = []
	# 老鹰自带整颗白头（见 eagle 分支），不能再叠默认头：两层头顶面共面会 z-fighting，
	# 俯视相机下棕/白随机交替（5.6.1 修复）。
	_humanoid_base(boxes, fur, cream, dark, accent, pants, id != "giraffe" and id != "eagle")
	match id:
		"tiger":
			# 老虎：黑条纹 + 圆耳 + 上翘长尾 + 绿围巾（短剑/圆盾见 _gear_boxes）。
			for sx in [-1, 1]:
				_b(boxes, Vector3(9.5 * sx, 75, 0), Vector3(8, 10, 8), "fur", fur)
				_b(boxes, Vector3(9.5 * sx, 77, 3.6), Vector3(5, 5, 2), "flat", cream)
				_b(boxes, Vector3(11.4 * sx, 62, 12.7), Vector3(3, 12, 2), "flat", dark)
				_b(boxes, Vector3(20.0 * sx, 40, 0), Vector3(10.6, 3, 10.6), "flat", dark)
				_b(boxes, Vector3(20.0 * sx, 48, 0), Vector3(10.6, 3, 10.6), "flat", dark)
			_b(boxes, Vector3(0, 72, 12.7), Vector3(12, 3, 2), "flat", dark)
			_b(boxes, Vector3(0, 44, 10.2), Vector3(9, 8, 1), "flat", cream)
			# 绿围巾环 + 前垂巾
			_b(boxes, Vector3(0, 52, 0), Vector3(32, 6, 26), "flat", SCARF_GREEN)
			_b(boxes, Vector3(4, 38, 12.4), Vector3(7, 14, 2), "flat", SCARF_GREEN)
			_b(boxes, Vector3(10, 34, -14), Vector3(7, 7, 16), "fur", fur)
			_b(boxes, Vector3(10, 40, -26), Vector3(7, 7, 12), "fur", fur)
			_b(boxes, Vector3(10, 46, -33), Vector3(7, 7, 6), "flat", dark)
		"fox":
			# 狐狸：尖耳 + 白脸颊 + 上翘蓬松大尾 + 紫巫师帽/紫袍 + 星杖。
			for sx in [-1, 1]:
				_b(boxes, Vector3(8.5 * sx, 75, 0), Vector3(7, 14, 7), "fur", fur)
				_b(boxes, Vector3(8.5 * sx, 77, 3.6), Vector3(3, 9, 2), "flat", cream)
				_b(boxes, Vector3(7.5 * sx, 66, 12.7), Vector3(5, 5, 2), "flat", dark)
			_b(boxes, Vector3(0, 58, 12.6), Vector3(24, 7, 2), "flat", cream)
			_b(boxes, Vector3(0, 60, 13.0), Vector3(5, 3, 1), "flat", dark)
			# 巫师帽：檐 37×4×35 / 身 24×18 / 斜顶 16×13 + 金星
			_b(boxes, Vector3(0, 78, 0), Vector3(37, 4, 35), "purple", Color.WHITE)
			_b(boxes, Vector3(0, 82, 0), Vector3(24, 18, 24), "purple", Color.WHITE)
			_b(boxes, Vector3(1.5, 100, -1), Vector3(16, 13, 16), "purple_light", Color.WHITE)
			_b(boxes, Vector3(0, 88, 12.6), Vector3(5, 5, 2), "gold", Color.WHITE)
			# 紫袍摆 + 浅紫边
			_b(boxes, Vector3(0, 26, 0), Vector3(33, 20, 25), "purple", Color.WHITE)
			_b(boxes, Vector3(0, 26, 0), Vector3(35, 5, 27), "purple_light", Color.WHITE)
			_b(boxes, Vector3(9, 32, -14), Vector3(13, 13, 14), "fur", fur)
			_b(boxes, Vector3(9, 36, -25), Vector3(16, 16, 14), "fur", fur)
			_b(boxes, Vector3(9, 42, -34), Vector3(10, 10, 8), "flat", cream)
		"rabbit":
			# 兔子：长耳 + 粉内耳 + 毛球尾 + 花环 + 粉裙 + 蝴蝶结。
			for sx in [-1, 1]:
				_b(boxes, Vector3(6.5 * sx, 75, 0), Vector3(6, 23, 5), "fur", cream)
				_b(boxes, Vector3(6.5 * sx, 77, 2.8), Vector3(3, 17, 2), "flat", Color("f0a8c0"))
				_b(boxes, Vector3(5.5 * sx, 66, 12.7), Vector3(4, 4, 2), "flat", dark)
			_b(boxes, Vector3(0, 60, 13.0), Vector3(4, 3, 2), "flat", Color("e888a8"))
			# 头顶花环：8 朵小花 pink/white/gold 循环
			var wreath_cols := ["pink", "flat", "gold", "pink", "flat", "pink", "pink", "gold"]
			for k in range(8):
				var ang := TAU * float(k) / 8.0
				_b(boxes, Vector3(cos(ang) * 11.5, 78, sin(ang) * 10.0), Vector3(5, 5, 5),
					wreath_cols[k], Color.WHITE)
			# 粉裙 + 白裙摆 + 胸前蝴蝶结
			_b(boxes, Vector3(0, 26, 0), Vector3(33, 18, 25), "pink", Color.WHITE)
			_b(boxes, Vector3(0, 26, 0), Vector3(35, 5, 27), "flat", Color.WHITE)
			_b(boxes, Vector3(-4.5, 46, 10.8), Vector3(7, 5, 2), "pink", Color.WHITE)
			_b(boxes, Vector3(4.5, 46, 10.8), Vector3(7, 5, 2), "pink", Color.WHITE)
			_b(boxes, Vector3(0, 46.5, 11.2), Vector3(4, 4, 2), "flat", Color.WHITE)
			_b(boxes, Vector3(8, 30, -13), Vector3(11, 11, 10), "fur", cream)
		"bear":
			# 熊：圆耳 + 大吻部 + 绿领巾 + 左臂小圆盾 + 短尾 + 粗壮身形。
			for sx in [-1, 1]:
				_b(boxes, Vector3(9.5 * sx, 74, 0), Vector3(10, 10, 9), "fur", _darker(fur, 0.9))
				_b(boxes, Vector3(9.5 * sx, 76, 3.8), Vector3(5, 5, 2), "flat", cream)
				_b(boxes, Vector3(6.5 * sx, 68, 12.7), Vector3(5, 5, 2), "flat", dark)
			_b(boxes, Vector3(0, 58, 12.6), Vector3(20, 11, 2), "flat", cream)
			_b(boxes, Vector3(0, 61, 13.2), Vector3(7, 4, 2), "flat", dark)
			_b(boxes, Vector3(0, 44, 10.2), Vector3(9, 9, 1), "flat", cream)
			# 绿领巾 + 前垂尖
			_b(boxes, Vector3(0, 52, 0), Vector3(33, 7, 26), "flat", SCARF_GREEN)
			_b(boxes, Vector3(0, 43, 13.2), Vector3(10, 10, 2), "flat", SCARF_GREEN)
			_b(boxes, Vector3(0, 38, 13.2), Vector3(6, 6, 2), "flat", SCARF_GREEN)
			# 左臂小圆盾：三层盒子拼出圆盾轮廓 + 金盾心
			_b(boxes, Vector3(-26.5, 36, 1), Vector3(4, 12, 20), "wood", Color.WHITE)
			_b(boxes, Vector3(-26.5, 32, 1), Vector3(4, 20, 12), "wood", Color.WHITE)
			_b(boxes, Vector3(-28.8, 38, 1), Vector3(1.6, 7, 7), "gold", Color.WHITE)
			_b(boxes, Vector3(8, 32, -12), Vector3(9, 9, 8), "fur", cream)
			# 4.58 蜂蜜罐：挂腰小金罐 + 蜜滴（小熊最爱）。
			_b(boxes, Vector3(10, 20, 10), Vector3(6, 7, 6), "flat", Color("E8A845"))
			_b(boxes, Vector3(10, 26.4, 10), Vector3(7, 2.2, 7), "cream", cream)
			_b(boxes, Vector3(15.4, 24, 10), Vector3(1.4, 2.4, 1.4), "flat", Color("F2C14E"))
			_b(boxes, Vector3(12, 28.2, 10.2), Vector3(1, 4, 1), "flat", Color("b28c5c"))

		"frog":
			# 青蛙：头顶大眼 + 宽嘴 + 荷叶帽 + 粉花 + 浅色肚皮。
			for sx in [-1, 1]:
				_b(boxes, Vector3(8.5 * sx, 75, 3), Vector3(12, 10, 12), "fur", cream)
				_b(boxes, Vector3(8.5 * sx, 77, 9.2), Vector3(6, 5, 2), "flat", dark)
			_b(boxes, Vector3(0, 62, 12.7), Vector3(16, 3, 2), "flat", dark)
			_b(boxes, Vector3(0, 30, 10.2), Vector3(24, 16, 2), "flat", cream)
			_b(boxes, Vector3(0, 44, 10.2), Vector3(8, 7, 1), "flat", accent)
			# 荷叶帽 + 粉花
			_b(boxes, Vector3(0, 84, 0), Vector3(32, 4, 28), "leaves", Color("6fae4a"))
			_b(boxes, Vector3(7, 88, 5), Vector3(6, 5, 6), "pink", Color.WHITE)
			_b(boxes, Vector3(7, 92, 5), Vector3(3, 3, 3), "gold", Color.WHITE)
			_b(boxes, Vector3(-8, 88, -4), Vector3(4.5, 4, 4.5), "pink", Color.WHITE)
			_b(boxes, Vector3(-8, 91.5, -4), Vector3(2.4, 2.4, 2.4), "gold", Color.WHITE)
		"cat":
			# 猫：尖耳 + 胡须 + 上翘细尾 + 青围巾 + 金铃。
			for sx in [-1, 1]:
				_b(boxes, Vector3(8.5 * sx, 75, 0), Vector3(7, 11, 6), "fur", fur)
				_b(boxes, Vector3(8.5 * sx, 77, 3.4), Vector3(3, 6, 2), "flat", accent)
				for k in range(3):
					_b(boxes, Vector3(12.3 * sx, 60.0 + float(k) * 2.6, 12.7), Vector3(5, 1, 2), "flat", cream)
			_b(boxes, Vector3(0, 60, 13.0), Vector3(5, 4, 2), "flat", Color("e888a8"))
			_b(boxes, Vector3(0, 52, 0), Vector3(32, 6, 25), "flat", accent)
			_b(boxes, Vector3(0, 44, 13.0), Vector3(6.5, 6.5, 4), "gold", Color.WHITE)
			_b(boxes, Vector3(0, 44, 10.2), Vector3(8, 7, 1), "flat", accent)
			_b(boxes, Vector3(9, 32, -14), Vector3(5, 6, 16), "fur", fur)
			_b(boxes, Vector3(9, 37, -26), Vector3(5, 6, 12), "fur", _darker(fur, 0.7))
		"panda":
			# 熊猫：黑耳朵 + 黑眼圈 + 黑臂环/腿环 + 竹绿围巾（竹竿/斗笠见 _gear_boxes）。
			for sx in [-1, 1]:
				_b(boxes, Vector3(9.5 * sx, 75, 0), Vector3(10, 10, 9), "fur", dark)
				_b(boxes, Vector3(6.0 * sx, 66, 12.7), Vector3(7, 7, 2), "flat", dark)
				_b(boxes, Vector3(20.0 * sx, 30, 0), Vector3(11, 18, 11), "fur", dark)
				_b(boxes, Vector3(8.0 * sx, 0, 0), Vector3(14, 18, 14), "fur", dark)
			_b(boxes, Vector3(0, 60, 13.0), Vector3(8, 4, 2), "flat", cream)
			_b(boxes, Vector3(0, 62, 13.4), Vector3(4, 2, 1), "flat", Color("1a1a1a"))
			_b(boxes, Vector3(0, 52, 0), Vector3(31, 6, 24), "flat", accent)
			_b(boxes, Vector3(0, 40, 10.2), Vector3(14, 12, 1), "flat", cream)
			_b(boxes, Vector3(0, 32, -12), Vector3(9, 9, 8), "fur", dark)
		"owl":
			# 猫头鹰：耳羽 + 大圆眼 + 金色喙 + 深色翅膀 + 学者巾 + 金星徽。
			for sx in [-1, 1]:
				_b(boxes, Vector3(9.0 * sx, 76, 0), Vector3(7, 12, 7), "fur", dark)
				_b(boxes, Vector3(7.0 * sx, 66, 12.9), Vector3(8, 8, 2), "flat", cream)
				_b(boxes, Vector3(6.5 * sx, 69, 13.5), Vector3(4, 4, 1), "flat", dark)
				_b(boxes, Vector3(20.0 * sx, 28, 0), Vector3(12, 24, 14), "fur", dark)
				_b(boxes, Vector3(20.0 * sx, 30, 8), Vector3(6, 6, 2), "flat", cream)
			_b(boxes, Vector3(0, 59, 13.2), Vector3(5, 7, 5), "flat", accent)
			_b(boxes, Vector3(0, 38, 10.2), Vector3(20, 18, 1), "flat", cream)
			_b(boxes, Vector3(0, 52, 0), Vector3(31, 7, 25), "navy", Color.WHITE)
			_b(boxes, Vector3(0, 46, 13.0), Vector3(6, 6, 2), "gold", Color.WHITE)
			_b(boxes, Vector3(12, 44, 11.0), Vector3(2.6, 8, 2.6), "gold", Color.WHITE)
			_b(boxes, Vector3(0, 30, -13), Vector3(12, 12, 10), "fur", dark)
			_b(boxes, Vector3(0, 36, -21), Vector3(8, 8, 8), "fur", _darker(fur, 0.8))
			# 4.58 学者眼镜：金丝方框镜 + 鼻梁。
			for sx in [-1, 1]:
				_b(boxes, Vector3(6.9 * sx - 2.9, 71.6, 14.4), Vector3(5.8, 1.2, 1), "gold", Color.WHITE)
				_b(boxes, Vector3(6.9 * sx - 2.9, 65.4, 14.4), Vector3(5.8, 1.2, 1), "gold", Color.WHITE)
				_b(boxes, Vector3(6.9 * sx - 2.9, 65.6, 14.4), Vector3(1, 6.8, 1), "gold", Color.WHITE)
				_b(boxes, Vector3(6.9 * sx + 1.9, 65.6, 14.4), Vector3(1, 6.8, 1), "gold", Color.WHITE)
			_b(boxes, Vector3(0, 69, 14.6), Vector3(5, 1.1, 0.8), "gold", Color.WHITE)

		"axolotl":
			# 美西螈：两侧三簇粉色外鳃 + 奶油肚皮 + 背部小鳍 + 扁尾鳍。
			for sx in [-1, 1]:
				for k in range(3):
					var gy := 66.0 + float(k) * 3.8
					# 4.60 外鳃整理：三簇主块 + 末端延伸块紧贴（原散块漂浮在外侧上方）。
					_b(boxes, Vector3((15.5 + float(k) * 1.1) * sx, gy, -1.0),
						Vector3(7, 3, 5), "flat", PINK)
					_b(boxes, Vector3((19.6 + float(k) * 1.1) * sx, gy + 0.4, -1.0),
						Vector3(3, 2.2, 3.2), "flat", BLUSH)
				_b(boxes, Vector3(8.5 * sx, 69, 12.7), Vector3(5, 4, 2), "flat", dark)
			_b(boxes, Vector3(0, 58, 12.7), Vector3(19, 7, 2), "flat", cream)
			_b(boxes, Vector3(0, 44, 10.3), Vector3(18, 13, 1), "flat", cream)
			_b(boxes, Vector3(0, 52, 0), Vector3(28, 4, 22), "flat", accent)
			_b(boxes, Vector3(10, 34, -14), Vector3(8, 10, 12), "fur", accent)
			_b(boxes, Vector3(10, 28, -16), Vector3(14, 3, 12), "flat", _lighter(accent, 0.10))
			# 背部小鳍
			_b(boxes, Vector3(0, 40, -13), Vector3(4, 12, 7), "pink", Color.WHITE, {}, "body")
			# 4.58 贝壳项链：金链 + 白贝壳坠（水边小收藏家）。
			_b(boxes, Vector3(0, 47, 10.6), Vector3(14, 2.4, 1), "gold", Color.WHITE)
			_b(boxes, Vector3(0, 43.4, 11.2), Vector3(4.4, 4, 1.6), "cream", cream)
			_b(boxes, Vector3(0, 44.4, 12.2), Vector3(2, 2, 0.6), "pink", PINK)

		"deer":
			# 小鹿：分叉鹿角 + 长耳 + 白斑点 + 左胯奶油挎包 + 短尾。
			for sx in [-1, 1]:
				_b(boxes, Vector3(9.0 * sx, 76, 0), Vector3(4, 8, 4), "flat", accent)
				_b(boxes, Vector3(9.0 * sx, 83, 0), Vector3(3, 7, 3), "flat", _lighter(accent, 0.08))
				_b(boxes, Vector3(13.0 * sx, 81, 0), Vector3(6, 3, 3), "flat", _lighter(accent, 0.08))
				_b(boxes, Vector3(6.0 * sx, 85, 0), Vector3(5, 3, 3), "flat", _lighter(accent, 0.08))
				_b(boxes, Vector3(8.0 * sx, 70, 0), Vector3(6, 13, 5), "fur", fur)
				_b(boxes, Vector3(8.0 * sx, 72, 2.8), Vector3(3, 9, 2), "flat", cream)
				_b(boxes, Vector3(8.0 * sx, 66, 12.7), Vector3(5, 4, 2), "flat", dark)
			_b(boxes, Vector3(0, 59, 12.7), Vector3(17, 6, 2), "flat", cream)
			_b(boxes, Vector3(0, 61, 13.2), Vector3(5, 2, 1), "flat", dark)
			_b(boxes, Vector3(0, 44, 10.2), Vector3(8, 9, 1), "flat", cream)
			for sx in [-1, 1]:
				_b(boxes, Vector3(6.5 * sx, 36, 10.3), Vector3(3, 3, 1), "flat", cream)
				_b(boxes, Vector3(9.5 * sx, 30, 10.3), Vector3(2, 2, 1), "flat", cream)
			# 左胯奶油挎包 + 肩带
			_b(boxes, Vector3(-14, 18, 10), Vector3(9, 12, 9), "cream", Color.WHITE, {}, "body")
			_b(boxes, Vector3(-14, 28, 10.4), Vector3(9.6, 3, 9.4), "wood", Color.WHITE, {}, "body")
			_b(boxes, Vector3(-13, 30, 10.8), Vector3(2, 20, 1.5), "wood", Color.WHITE, {}, "body")
			_b(boxes, Vector3(9, 32, -13), Vector3(7, 7, 9), "fur", cream)
		"turtle":
			# 小龟：背甲 + 腹甲 + 小头 + 蹼手 + 红侦察巾。
			_b(boxes, Vector3(0, 24, -14), Vector3(32, 34, 13), "stone", _darker(fur, 0.72))
			_b(boxes, Vector3(0, 27, -20), Vector3(24, 24, 3), "flat", accent)
			_b(boxes, Vector3(0, 44, 10.3), Vector3(22, 15, 1), "flat", cream)
			for sx in [-1, 1]:
				_b(boxes, Vector3(8.0 * sx, 66, 12.7), Vector3(5, 4, 2), "flat", dark)
				_b(boxes, Vector3(15.0 * sx, 23, 0), Vector3(7, 10, 12), "fur", _darker(fur, 0.88))
			_b(boxes, Vector3(0, 59, 12.9), Vector3(6, 4, 1), "flat", dark)
			_b(boxes, Vector3(0, 52, 0), Vector3(32, 6, 25), "flat", SCARF_RED)
			_b(boxes, Vector3(-11, 46, 11.0), Vector3(5, 5, 3), "flat", SCARF_RED)
			_b(boxes, Vector3(8, 30, -13), Vector3(8, 7, 8), "fur", _darker(fur, 0.8))
			# 4.58 小望远镜：铜筒 + 金口 + 红挂带（侦察兵装备）。
			_b(boxes, Vector3(10, 30, 11), Vector3(4.4, 8, 4.4), "flat", _darker(dark, 0.8))
			_b(boxes, Vector3(10, 37.6, 11), Vector3(5.6, 2.4, 5.6), "gold", Color.WHITE)
			_b(boxes, Vector3(10, 28.2, 11), Vector3(5.2, 2, 5.2), "flat", Color("b28c5c"))
			_b(boxes, Vector3(4, 38, 10.8), Vector3(12, 1.2, 1), "flat", SCARF_RED)

		"hedgehog":
			# 刺猬：头背尖刺 + 奶油脸 + 红围巾 + 浆果背袋。
			for sx in [-1, 1]:
				for k in range(3):
					_b(boxes, Vector3((12.0 + k * 2.0) * sx, 65.0 + k * 5.0, -3.0),
						Vector3(6, 9, 6), "flat", dark)
				_b(boxes, Vector3(13.0 * sx, 34, -8), Vector3(8, 12, 9), "flat", dark)
			for k in range(3):
				_b(boxes, Vector3(float(k - 1) * 11.0, 48.0 + float(k % 2) * 6.0, -14),
					Vector3(8, 10, 8), "flat", _darker(dark, 0.9))
			_b(boxes, Vector3(0, 58, 12.7), Vector3(18, 8, 2), "flat", cream)
			_b(boxes, Vector3(0, 61, 13.2), Vector3(6, 3, 1), "flat", dark)
			_b(boxes, Vector3(0, 52, 0), Vector3(31, 7, 25), "flat", SCARF_RED)
			# 浆果背袋（跟随躯干，不跟尾巴）
			_b(boxes, Vector3(0, 38, -17), Vector3(10, 9, 7), "wood", Color.WHITE, {}, "body")
			_b(boxes, Vector3(0, 40, 10.6), Vector3(3, 14, 1.2), "wood", Color.WHITE, {}, "body")
			_b(boxes, Vector3(-1, 48, -18.5), Vector3(2.6, 2.6, 2.6), "flat", BERRY, {}, "body")
			_b(boxes, Vector3(-3, 46, -18), Vector3(3, 3, 3), "flat", BERRY, {}, "body")
			_b(boxes, Vector3(1, 47, -19), Vector3(2.6, 2.6, 2.6), "flat", BLUSH, {}, "body")
			_b(boxes, Vector3(3, 45.5, -17), Vector3(2.6, 2.6, 2.6), "flat", BERRY, {}, "body")
			_b(boxes, Vector3(8, 30, -13), Vector3(8, 8, 8), "flat", dark)
		"redpanda":
			# 小熊猫：红棕身体 + 深色四肢 + 环纹大尾 + 金围巾 + 奶油尾尖。
			for sx in [-1, 1]:
				_b(boxes, Vector3(9.0 * sx, 74, 0), Vector3(8, 10, 7), "fur", dark)
				_b(boxes, Vector3(9.0 * sx, 76, 3.5), Vector3(4, 4, 2), "flat", cream)
				_b(boxes, Vector3(20.0 * sx, 12, 0), Vector3(10, 18, 10), "flat", dark)
				_b(boxes, Vector3(8.0 * sx, 0, 0), Vector3(13, 16, 13), "flat", dark)
			_b(boxes, Vector3(0, 58, 12.7), Vector3(19, 9, 2), "flat", cream)
			_b(boxes, Vector3(0, 61, 13.2), Vector3(6, 3, 1), "flat", dark)
			_b(boxes, Vector3(0, 52, 0), Vector3(31, 6, 24), "flat", GOLD)
			_b(boxes, Vector3(0, 42, 10.2), Vector3(12, 9, 1), "flat", cream)
			_b(boxes, Vector3(10, 32, -14), Vector3(9, 9, 16), "fur", fur)
			_b(boxes, Vector3(10, 39, -27), Vector3(9, 9, 11), "flat", cream)
			# 4.58 柴火束：三根木枝 + 红绳捆扎（小熊猫的"火"燃料）。
			_b(boxes, Vector3(3, 34, -11.2), Vector3(2.8, 14, 2.8), "wood", Color.WHITE, {}, "body")
			_b(boxes, Vector3(6.4, 36, -11.0), Vector3(2.6, 12, 2.6), "wood", Color.WHITE, {}, "body")
			_b(boxes, Vector3(-0.6, 35, -11.4), Vector3(2.6, 12.5, 2.6), "wood", Color.WHITE, {}, "body")
			_b(boxes, Vector3(-1.5, 40, -10.6), Vector3(10, 1.8, 5), "flat", SCARF_RED, {}, "body")

		"wolf":
			# 小狼：尖耳 + 灰毛 + 深色吻部 + 深蓝围巾 + 白牙项链 + 长尾。
			for sx in [-1, 1]:
				_b(boxes, Vector3(8.5 * sx, 75, 0), Vector3(7, 13, 7), "fur", dark)
				_b(boxes, Vector3(8.5 * sx, 77, 3.6), Vector3(3, 8, 2), "flat", cream)
				_b(boxes, Vector3(8.0 * sx, 66, 12.7), Vector3(4, 4, 2), "flat", dark)
			_b(boxes, Vector3(0, 59, 12.7), Vector3(17, 7, 2), "flat", cream)
			_b(boxes, Vector3(0, 61, 13.2), Vector3(5, 3, 1), "flat", dark)
			_b(boxes, Vector3(0, 52, 0), Vector3(31, 6, 24), "navy", Color.WHITE)
			for k in range(3):
				_b(boxes, Vector3(float(k - 1) * 4.5, 44.6, 11.3), Vector3(3.2, 5.0, 1.8), "flat",
					Color(0.97, 0.97, 0.94))
			_b(boxes, Vector3(12, 46, 11.2), Vector3(5, 5, 3), "navy", Color.WHITE)
			_b(boxes, Vector3(0, 44, 10.2), Vector3(9, 10, 1), "flat", cream)
			_b(boxes, Vector3(9, 34, -14), Vector3(9, 9, 15), "fur", fur)
			_b(boxes, Vector3(9, 38, -27), Vector3(8, 8, 11), "fur", dark)
		"monkey":
			# 小猴：圆耳 + 浅色吻部 + 金头箍 + 红围巾 + 上卷长尾。
			for sx in [-1, 1]:
				_b(boxes, Vector3(9.5 * sx, 72, 0), Vector3(9, 9, 7), "fur", fur)
				_b(boxes, Vector3(9.5 * sx, 74, 3.2), Vector3(5, 5, 2), "flat", cream)
				_b(boxes, Vector3(6.2 * sx, 66, 12.7), Vector3(4, 4, 2), "flat", dark)
			_b(boxes, Vector3(0, 58, 12.6), Vector3(22, 8, 2), "flat", cream)
			_b(boxes, Vector3(0, 60, 13.2), Vector3(5, 3, 1), "flat", dark)
			_b(boxes, Vector3(0, 34, 10.2), Vector3(10, 9, 1), "flat", cream)
			_b(boxes, Vector3(0, 73, 0), Vector3(27, 3, 25), "gold", Color.WHITE)
			_b(boxes, Vector3(0, 73, 12.8), Vector3(7, 4, 2), "gold", Color.WHITE)
			_b(boxes, Vector3(0, 51, 0), Vector3(31, 5, 24), "flat", SCARF_RED)
			# 4.59 虎皮裙背片：背后垂下的红裙 + 两道虎纹 + 金边，背面不再是一片纯毛色。
			_b(boxes, Vector3(0, 20, -10.9), Vector3(18, 12, 1.6), "flat", SCARF_RED, {}, "body")
			_b(boxes, Vector3(0, 28, -11.6), Vector3(18, 2, 0.8), "flat", Color("3a2a18"), {}, "body")
			_b(boxes, Vector3(0, 23, -11.6), Vector3(18, 2, 0.8), "flat", Color("3a2a18"), {}, "body")
			_b(boxes, Vector3(0, 18.6, -10.8), Vector3(18, 2, 1.2), "flat", GOLD, {}, "body")
			_b(boxes, Vector3(0, 30, 10.2), Vector3(20, 14, 2), "flat", accent)
			_b(boxes, Vector3(10, 28, -14), Vector3(7, 7, 16), "fur", fur)
			_b(boxes, Vector3(10, 34, -24), Vector3(7, 10, 7), "fur", fur)
			_b(boxes, Vector3(4, 43, -24), Vector3(12, 6, 7), "flat", cream)
		"elephant":
			# 小象：大耳 + 长鼻 + 象牙 + 蓝围巾 + 宽肚皮。
			for sx in [-1, 1]:
				_b(boxes, Vector3(14 * sx, 66, 0), Vector3(14, 20, 6), "fur", fur)
				_b(boxes, Vector3(16 * sx, 68, 3.2), Vector3(9, 14, 2), "flat", cream)
				_b(boxes, Vector3(6 * sx, 66, 12.7), Vector3(4, 4, 2), "flat", dark)
			_b(boxes, Vector3(0, 56, 15), Vector3(9, 10, 8), "fur", fur)
			_b(boxes, Vector3(0, 48, 18), Vector3(7, 10, 7), "fur", fur)
			_b(boxes, Vector3(0, 41, 20), Vector3(6, 8, 6), "fur", _darker(fur, 0.9))
			for sx in [-1, 1]:
				_b(boxes, Vector3(6 * sx, 52, 17), Vector3(3, 8, 3), "flat", cream)
			_b(boxes, Vector3(0, 30, 10.3), Vector3(24, 18, 1), "flat", cream)
			_b(boxes, Vector3(0, 51, 0), Vector3(33, 5, 26), "flat", accent)
			# 4.59 象鞍毯：背后披挂红毯 + 金边 + 底部流苏，背中央不再是纯灰大平面。
			_b(boxes, Vector3(0, 36, -10.8), Vector3(24, 16, 1.4), "flat", SCARF_RED, {}, "body")
			_b(boxes, Vector3(0, 50, -10.9), Vector3(24, 2.4, 1.8), "flat", GOLD, {}, "body")
			for sx in [-1, 1]:
				_b(boxes, Vector3(4.0 * sx, 32, -10.7), Vector3(3, 4, 1.2), "flat", GOLD, {}, "body")
				_b(boxes, Vector3(8.5 * sx, 32.6, -10.7), Vector3(2.4, 3, 1.2), "flat", Color("f6e4a8"), {}, "body")
		"penguin":
			# 小企鹅：白脸 + 橙喙 + 白肚皮 + 冰蓝耳罩 + 橙脚。
			for sx in [-1, 1]:
				_b(boxes, Vector3(6.5 * sx, 62, 12.8), Vector3(8, 10, 2), "flat", cream)
				_b(boxes, Vector3(5.8 * sx, 66, 13.8), Vector3(3, 3, 1), "flat", dark)
				_b(boxes, Vector3(13 * sx, 70, 0), Vector3(7, 7, 7), "flat", accent)
				_b(boxes, Vector3(8.2 * sx, 0, 6), Vector3(10, 3, 12), "flat", Color("f2a03c"))
			_b(boxes, Vector3(0, 58, 15), Vector3(6, 5, 6), "flat", Color("f2a03c"))
			_b(boxes, Vector3(0, 28, 10.3), Vector3(20, 20, 1), "flat", cream)
			_b(boxes, Vector3(0, 50, 0), Vector3(29, 5, 23), "flat", accent)
			_b(boxes, Vector3(0, 74, 0), Vector3(27, 3, 25), "flat", accent)
			_b(boxes, Vector3(0, 21, -11), Vector3(8, 6, 5), "flat", dark)
			# 4.58 红白毛线帽：奶白帽檐 + 红帽身 + 绒球（企鹅过冬）。
			_b(boxes, Vector3(0, 74, 0), Vector3(28, 4, 26), "flat", cream)
			_b(boxes, Vector3(0, 78, 0), Vector3(22, 6, 20), "flat", SCARF_RED)
			_b(boxes, Vector3(0, 84, 0), Vector3(7, 5, 6), "flat", cream)

		"sheep":
			# 小羊：羊毛卷 + 小弯角 + 粉围巾 + 金铃铛。
			for k in range(6):
				var wa := TAU * float(k) / 6.0
				_b(boxes, Vector3(cos(wa) * 11.0, 73, sin(wa) * 10.0), Vector3(8, 8, 8),
					"cream", Color.WHITE)
			for sx in [-1, 1]:
				_b(boxes, Vector3(9 * sx, 72, 0), Vector3(7, 6, 6), "flat", accent)
				_b(boxes, Vector3(8 * sx, 77, 0), Vector3(4, 7, 4), "flat", Color("b28c5c"))
				_b(boxes, Vector3(12.5 * sx, 80, 0), Vector3(5, 3, 5), "flat", Color("b28c5c"))
				_b(boxes, Vector3(6 * sx, 65, 12.7), Vector3(4, 4, 2), "flat", dark)
				_b(boxes, Vector3(13 * sx, 56, -2), Vector3(10, 14, 10), "cream", Color.WHITE)
			_b(boxes, Vector3(0, 58, 12.6), Vector3(14, 7, 2), "flat", cream)
			_b(boxes, Vector3(0, 60, 13.2), Vector3(4, 3, 1), "flat", Color("e888a8"))
			_b(boxes, Vector3(0, 34, 0), Vector3(28, 20, 22), "cream", Color.WHITE)
			_b(boxes, Vector3(0, 51, 0), Vector3(30, 5, 24), "flat", accent)
			_b(boxes, Vector3(0, 44, 10.6), Vector3(6, 6, 3), "gold", Color.WHITE)
		"bat":
			# 小蝠：尖耳 + 紫毛 + 小獠牙 + 紫围巾 + 两侧蝠翼（跟手臂摆动）。
			for sx in [-1, 1]:
				_b(boxes, Vector3(8 * sx, 73, 0), Vector3(6, 14, 5), "fur", dark)
				_b(boxes, Vector3(8 * sx, 75, 2.8), Vector3(3, 8, 2), "flat", cream)
				_b(boxes, Vector3(6 * sx, 64, 12.7), Vector3(4, 4, 2), "flat", accent)
				_b(boxes, Vector3(3 * sx, 58, 13.2), Vector3(2, 4, 1), "flat", Color.WHITE)
				_b(boxes, Vector3(25 * sx, 30, -8), Vector3(3, 26, 24), "flat", _darker(fur, 0.82),
					{}, "arm_l" if sx < 0 else "arm_r")
				_b(boxes, Vector3(27 * sx, 26, -14), Vector3(3, 20, 16), "fur", fur,
					{}, "arm_l" if sx < 0 else "arm_r")
			_b(boxes, Vector3(0, 60, 12.6), Vector3(18, 8, 2), "flat", cream)
			_b(boxes, Vector3(0, 61, 13.2), Vector3(4, 3, 1), "flat", dark)
			_b(boxes, Vector3(0, 34, 10.3), Vector3(10, 12, 1), "flat", cream)
			_b(boxes, Vector3(0, 51, 0), Vector3(31, 5, 24), "flat", _darker(fur, 0.75))
			_b(boxes, Vector3(0, 44, 10.6), Vector3(5, 5, 3), "gold", Color.WHITE)
			_b(boxes, Vector3(0, 22, -12), Vector3(6, 5, 7), "fur", dark)
		"croc":
			# 小鳄：长吻 + 白牙 + 背脊 + 粗尾 + 水蓝围巾。
			for sx in [-1, 1]:
				_b(boxes, Vector3(9.5 * sx, 72, 0), Vector3(9, 9, 8), "fur", fur)
				_b(boxes, Vector3(9.5 * sx, 74, 3.4), Vector3(5, 5, 2), "flat", cream)
				_b(boxes, Vector3(5.5 * sx, 71, 12.7), Vector3(4, 4, 2), "flat", dark)
				_b(boxes, Vector3(13 * sx, 34, -8), Vector3(8, 12, 9), "flat", _darker(fur, 0.86))
			_b(boxes, Vector3(0, 58, 20), Vector3(18, 7, 12), "fur", fur)
			_b(boxes, Vector3(0, 58, 29), Vector3(14, 5, 8), "fur", _darker(fur, 0.9))
			_b(boxes, Vector3(0, 60, 33), Vector3(4, 2, 1), "flat", dark)
			for sx in [-1, 1]:
				_b(boxes, Vector3(6 * sx, 56, 30), Vector3(3, 4, 2), "flat", cream)
			for k in range(3):
				_b(boxes, Vector3(0, 76 - k * 7, -10 - k * 4), Vector3(8, 7, 8), "flat", _darker(fur, 0.8))
			_b(boxes, Vector3(0, 30, -14), Vector3(9, 8, 16), "fur", fur)
			_b(boxes, Vector3(0, 35, -26), Vector3(9, 8, 10), "fur", _darker(fur, 0.9))
			_b(boxes, Vector3(0, 30, -34), Vector3(6, 6, 8), "flat", dark)
			_b(boxes, Vector3(0, 34, 10.3), Vector3(22, 16, 1), "flat", cream)
			_b(boxes, Vector3(0, 51, 0), Vector3(32, 5, 25), "flat", accent)
		"giraffe":
			# 圆头小长颈鹿：细脖子从围巾直接连到大圆头，中间不再有宽块。
			_b(boxes, Vector3(0, 52, 0), Vector3(14, 38, 14), "fur", fur)
			_b(boxes, Vector3(0, 58, 7.1), Vector3(8, 24, 1.2), "flat", cream)
			_b(boxes, Vector3(0, 88, 0), Vector3(24, 22, 22), "fur", fur)
			_b(boxes, Vector3(0, 88, 11.5), Vector3(14, 8, 5), "flat", cream)
			_b(boxes, Vector3(0, 92, 14.2), Vector3(5, 3, 2), "flat", dark)
			for sx in [-1, 1]:
				_b(boxes, Vector3(6 * sx, 99, 11.2), Vector3(4, 4, 1), "flat", Color("fbf8ef"))
				_b(boxes, Vector3(6.4 * sx, 99.6, 11.8), Vector3(2, 2, 0.8), "flat", dark)
				_b(boxes, Vector3(13 * sx, 99, 0), Vector3(8, 9, 6), "fur", cream)
				_b(boxes, Vector3(13 * sx, 101, 3.2), Vector3(5, 5, 2), "flat", _darker(cream, 0.92))
				_b(boxes, Vector3(5.5 * sx, 108, 0), Vector3(3, 7, 3), "flat", Color("b28c5c"))
				_b(boxes, Vector3(5.5 * sx, 114, 0), Vector3(5, 4, 5), "flat", _darker(fur, 0.86))
				_b(boxes, Vector3(7.2 * sx, 62, 2.2), Vector3(1.8, 7, 5), "flat", _darker(fur, 0.9))
				_b(boxes, Vector3(7.2 * sx, 74, 2.2), Vector3(1.8, 6, 5), "flat", _darker(fur, 0.9))
				_b(boxes, Vector3(4 * sx, 62, -7.1), Vector3(3, 6, 2), "flat", _darker(fur, 0.9))
			for k in range(4):
				_b(boxes, Vector3(0, 58 + k * 9, -7.2), Vector3(4, 8, 3), "flat", _darker(fur, 0.72))
			for sx in [-1, 1]:
				_b(boxes, Vector3(7 * sx, 38, 10.3), Vector3(3, 3, 1), "flat", _darker(fur, 0.9))
				_b(boxes, Vector3(10 * sx, 30, 10.3), Vector3(2, 2, 1), "flat", _darker(fur, 0.9))
			_b(boxes, Vector3(0, 34, 10.3), Vector3(20, 16, 1), "flat", cream)
			_b(boxes, Vector3(0, 51, 0), Vector3(31, 5, 24), "flat", accent)
			_b(boxes, Vector3(0, 30, -12), Vector3(5, 5, 8), "fur", fur)
			_b(boxes, Vector3(0, 34, -17), Vector3(4, 4, 4), "flat", dark)
			# 4.58 树叶领结：两片叶蝴蝶结 + 金结（森林绅士）。
			# 4.58 树叶领结（4.59 修：贴回脖子前缘，原坐标悬空）。
			_b(boxes, Vector3(5.2, 50.5, 7.5), Vector3(6, 5, 1.6), "leaves", Color("8fc45c"))
			_b(boxes, Vector3(-5.2, 50.5, 7.5), Vector3(6, 5, 1.6), "leaves", Color("8fc45c"))
			_b(boxes, Vector3(0, 51.5, 8.1), Vector3(3.4, 3.4, 2), "gold", Color.WHITE)
			_b(boxes, Vector3(0, 48.5, 7.7), Vector3(2.6, 4, 1.4), "flat", Color("6f9e4a"))

		"raccoon":
			# 小浣熊：黑眼罩 + 圆耳 + 环纹尾 + 金围巾。
			for sx in [-1, 1]:
				_b(boxes, Vector3(9.5 * sx, 72, 0), Vector3(9, 9, 8), "fur", fur)
				_b(boxes, Vector3(9.5 * sx, 74, 3.4), Vector3(5, 5, 2), "flat", cream)
			_b(boxes, Vector3(0, 66, 12.9), Vector3(22, 7, 2), "flat", dark)
			for sx in [-1, 1]:
				_b(boxes, Vector3(5.5 * sx, 68, 13.7), Vector3(3, 3, 1), "flat", Color.WHITE)
				_b(boxes, Vector3(5.5 * sx, 68, 14.2), Vector3(1.6, 1.6, 0.6), "flat", dark)
			_b(boxes, Vector3(0, 59, 12.8), Vector3(12, 5, 2), "flat", cream)
			_b(boxes, Vector3(0, 60, 13.5), Vector3(3, 2, 1), "flat", dark)
			_b(boxes, Vector3(0, 34, 10.3), Vector3(18, 14, 1), "flat", cream)
			_b(boxes, Vector3(0, 51, 0), Vector3(31, 5, 24), "flat", accent)
			_b(boxes, Vector3(10, 28, -14), Vector3(7, 7, 14), "fur", fur)
			_b(boxes, Vector3(10, 35, -25), Vector3(8, 8, 8), "fur", dark)
			_b(boxes, Vector3(10, 43, -25), Vector3(8, 8, 8), "fur", fur)
			_b(boxes, Vector3(10, 51, -25), Vector3(7, 7, 7), "fur", dark)
		"koala":
			# 小考拉：大圆耳 + 大鼻子 + 半睡眼 + 灰毛。
			for sx in [-1, 1]:
				_b(boxes, Vector3(13 * sx, 70, 0), Vector3(12, 14, 8), "fur", fur)
				_b(boxes, Vector3(14 * sx, 71, 4.2), Vector3(8, 10, 2), "flat", cream)
				_b(boxes, Vector3(6 * sx, 69, 12.8), Vector3(4, 2, 2), "flat", dark)
			_b(boxes, Vector3(0, 63, 13.2), Vector3(8, 7, 3), "flat", dark)
			_b(boxes, Vector3(0, 58, 12.8), Vector3(14, 5, 2), "flat", cream)
			_b(boxes, Vector3(0, 34, 10.3), Vector3(22, 18, 1), "flat", cream)
			_b(boxes, Vector3(0, 51, 0), Vector3(31, 5, 24), "flat", accent)
			_b(boxes, Vector3(0, 24, -12), Vector3(7, 6, 6), "flat", _darker(fur, 0.8))
			# 4.58 桉叶项圈 + 随身小枕头（考拉睡不醒）。
			_b(boxes, Vector3(0, 49, 0), Vector3(24, 4, 21), "leaves", Color("8fc45c"))
			for sx in [-1, 1]:
				_b(boxes, Vector3(8.5 * sx, 50.5, 10.8), Vector3(3.6, 3.6, 1.6), "leaves", Color("a8d878"))
			_b(boxes, Vector3(0, 40, -12.2), Vector3(14, 9, 5), "cream", cream, {}, "body")
			_b(boxes, Vector3(0, 44.2, -11.9), Vector3(14.4, 1.4, 4), "pink", PINK, {}, "body")

		"peacock":
			# 小孔雀：扇形尾屏 + 头顶三根翎 + 小金喙。
			for k in range(7):
				var fx := float(k - 3) * 10.0
				var fh := 46.0 - absf(float(k - 3)) * 5.0
				var fc: Color = [Color("3FA8A0"), Color("B08AE8"), Color("F2C14E")][k % 3]
				_b(boxes, Vector3(fx, 40, -12), Vector3(10.6, fh, 3), "flat", fc, {}, "tail")
				_b(boxes, Vector3(fx, 40 + fh, -15), Vector3(6, 6, 3), "flat", Color("F2E8A8"),
					{}, "tail")
			for k in range(3):
				var hc: Color = [Color("3FA8A0"), Color("B08AE8"), Color("F2C14E")][k]
				_b(boxes, Vector3(float(k - 1) * 4.0, 78, 2), Vector3(2, 10, 2), "flat", hc)
			_b(boxes, Vector3(0, 58, 14), Vector3(5, 3, 5), "flat", Color("F2C14E"))
			_b(boxes, Vector3(0, 34, 10.3), Vector3(18, 16, 1), "flat", cream)
			_b(boxes, Vector3(0, 51, 0), Vector3(29, 5, 23), "flat", accent)
			# 4.58 金珠项链 + 紫宝石坠（孔雀的华丽）。
			_b(boxes, Vector3(0, 48, 10.7), Vector3(16, 3, 1.2), "gold", Color.WHITE)
			for sx in [-1, 1]:
				_b(boxes, Vector3(8.6 * sx, 50, 8.6), Vector3(2.6, 2.6, 2), "gold", Color.WHITE)
			_b(boxes, Vector3(0, 45, 11.1), Vector3(3.4, 4.4, 1.4), "flat", Color("B08AE8"))
			_b(boxes, Vector3(0, 46.2, 11.9), Vector3(1.4, 2, 0.6), "glow", Color("F2E8A8"))

			_b(boxes, Vector3(0, 30, -12), Vector3(6, 6, 6), "flat", dark)
		"crane":
			# 小鹤：白羽 + 红顶 + 长喙 + 黑翅尖 + 细腿 + 金腿环。
			for sx in [-1, 1]:
				_b(boxes, Vector3(9.0 * sx, 68, 0), Vector3(8, 14, 7), "fur", fur)
				_b(boxes, Vector3(20.0 * sx, 30, 0), Vector3(11, 24, 12), "fur", cream)
				_b(boxes, Vector3(20.0 * sx, 28, 6), Vector3(6, 6, 2), "flat", dark)
				_b(boxes, Vector3(8.0 * sx, 14, 0), Vector3(14.5, 3, 14.5), "gold", Color.WHITE)
			_b(boxes, Vector3(0, 52, 0), Vector3(29, 3, 23), "gold", Color.WHITE)
			_b(boxes, Vector3(0, 78, 2), Vector3(7, 4, 5), "flat", accent)
			_b(boxes, Vector3(0, 60, 14.2), Vector3(5, 3, 7), "flat", accent)
			_b(boxes, Vector3(0, 58, 12.7), Vector3(16, 7, 2), "flat", cream)
			_b(boxes, Vector3(0, 44, 10.2), Vector3(8, 10, 1), "flat", cream)
			_b(boxes, Vector3(0, 30, -13), Vector3(8, 10, 8), "fur", cream)
			# 4.58 金葫芦：仙鹤随身的药葫芦（下球 + 上球 + 藤蔓 + 红绳）。
			_b(boxes, Vector3(9, 26, 9), Vector3(5.4, 5.4, 5.4), "gold", Color.WHITE)
			_b(boxes, Vector3(9, 31, 9), Vector3(3.6, 3.6, 3.6), "gold", Color("F6E4A8"))
			_b(boxes, Vector3(9, 34.2, 9), Vector3(1.2, 2, 1.2), "flat", _darker(dark, 0.8))
			_b(boxes, Vector3(7.4, 36, 9), Vector3(4.4, 1.2, 1.2), "flat", SCARF_RED)
			_b(boxes, Vector3(11.2, 38, 9), Vector3(1.2, 4, 1.2), "flat", SCARF_RED)

		"qilin":
			# 4.57 精细化：金麒麟神兽——三段分叉玉角 + 角根玉环 + 额心玉 + 金眉金鼻 +
			# 祥云披肩带云绦 + 背脊金鳞浪/侧腹玉鳞 + 金蹄白尖 + 四团云尾。
			for sx in [-1, 1]:
				# 翠玉鹿角：角根玉环 + 主枝 + 前叉 + 后叉 + 侧小枝，玉色由深到亮
				_b(boxes, Vector3(7.0 * sx, 76.5, 0), Vector3(5.5, 2.2, 5.5), "flat", _darker(accent, 0.7))
				_b(boxes, Vector3(8.0 * sx, 78, 0), Vector3(3.6, 11, 3.6), "flat", _darker(accent, 0.85))
				_b(boxes, Vector3(5.2 * sx, 84, 0), Vector3(7, 3.2, 3), "flat", accent)
				_b(boxes, Vector3(3.4 * sx, 88, 0), Vector3(2.6, 4, 2.6), "flat", _lighter(accent, 0.12))
				_b(boxes, Vector3(11.0 * sx, 85, 0), Vector3(6, 2.8, 3), "flat", accent)
				_b(boxes, Vector3(12.8 * sx, 88.5, 0.5), Vector3(2, 3, 2), "flat", _lighter(accent, 0.2))
				# 金色眉骨（盖住眼高光，神兽威严）
				_b(boxes, Vector3(4.2 * sx, 70.6, 12.7), Vector3(5.5, 2.2, 3), "flat", _darker(dark, 0.9))
				# 祥云披肩侧团 + 云绦飘带
				_b(boxes, Vector3(6.0 * sx, 47, -11), Vector3(9, 7, 6), "cream", cream)
				_b(boxes, Vector3(10.0 * sx, 42, -6), Vector3(3, 10, 2), "cream", cream)
				_b(boxes, Vector3(11.5 * sx, 36, -6), Vector3(2.4, 5, 1.8), "cream", _lighter(cream, 0.03))
				# 金蹄 + 白蹄尖
				_b(boxes, Vector3(8.0 * sx, 8, 1), Vector3(14, 5, 15), "gold", Color.WHITE)
				_b(boxes, Vector3(8.0 * sx, 8, 14.5), Vector3(7, 3, 2), "cream", cream)
				boxes[boxes.size() - 1]["float"] = true
				# 翠玉鳞纹（胸口两排）+ 侧腹玉鳞点
				_b(boxes, Vector3(6.0 * sx, 42, 10.7), Vector3(5, 5, 1.2), "flat", accent)
				_b(boxes, Vector3(7.0 * sx, 34, 10.7), Vector3(4, 4, 1.2), "flat", _darker(accent, 0.9))
				_b(boxes, Vector3(14.6 * sx, 36, 2), Vector3(1.2, 4, 4), "flat", accent)
				_b(boxes, Vector3(14.6 * sx, 30, -3), Vector3(1.2, 3.2, 3.2), "flat", _darker(accent, 0.9))
			# 祥云披肩中团 + 额心玉 + 金鼻梁 + 胸口玉
			_b(boxes, Vector3(0, 48, -11), Vector3(10, 8, 7), "cream", cream)
			_b(boxes, Vector3(0, 72, 12.8), Vector3(4, 4, 1.6), "glow", _lighter(accent, 0.15))
			_b(boxes, Vector3(0, 62, 13.2), Vector3(3, 5, 1.4), "gold", Color.WHITE)
			_b(boxes, Vector3(0, 47, 10.7), Vector3(6, 6, 1.2), "flat", accent)
			# 背脊金鳞浪（沿后背一排）
			_b(boxes, Vector3(0, 52, -11.4), Vector3(4, 2.5, 1), "gold", Color.WHITE)
			_b(boxes, Vector3(0, 46, -11.5), Vector3(5, 2.5, 1), "gold", Color.WHITE)
			_b(boxes, Vector3(0, 40, -11), Vector3(4, 2.5, 1), "gold", Color.WHITE)
			# 四团云尾
			_b(boxes, Vector3(0, 30, -16), Vector3(12, 9, 12), "cream", cream)
			_b(boxes, Vector3(0, 35, -25), Vector3(9, 8, 10), "cream", cream)
			_b(boxes, Vector3(5, 40, -32), Vector3(7, 6, 7), "flat", _lighter(accent, 0.1))
			_b(boxes, Vector3(-1, 44, -30), Vector3(6, 5, 6), "cream", _lighter(cream, 0.03))
			boxes[boxes.size() - 1]["float"] = true
		"azure_dragon":
			# 青龙：龙角、龙须、背鳍与尾环，青绿主色配金色角爪。
			for sx in [-1, 1]:
				# 4.60 龙角嵌入头顶（原坐标悬空 3）。
				_b(boxes, Vector3(9.0 * sx, 73, -1), Vector3(5, 13, 5), "gold", Color.WHITE)
				_b(boxes, Vector3(12.0 * sx, 79.5, -2), Vector3(7, 3, 4), "gold", Color.WHITE)
				_b(boxes, Vector3(15.0 * sx, 63, 11), Vector3(9, 2, 2), "cream", cream)
				_b(boxes, Vector3(16.0 * sx, 59, 10), Vector3(6, 2, 2), "flat", accent)
				_b(boxes, Vector3(8.0 * sx, 6, 2), Vector3(12, 5, 12), "gold", Color.WHITE)
			for k in range(3):
				_b(boxes, Vector3(0, 40.0 + float(k) * 8.0, -13.0),
					Vector3(7, 10, 6), "flat", accent)
			_b(boxes, Vector3(0, 34, -22), Vector3(10, 10, 14), "fur", fur)
			_b(boxes, Vector3(0, 38, -32), Vector3(8, 8, 10), "flat", accent)
			_b(boxes, Vector3(0, 41, -40), Vector3(5, 5, 7), "gold", Color.WHITE)
			# 4.58 龙珠项链：金链 + 青玉龙珠（沧海龙君的宝物）。
			_b(boxes, Vector3(0, 47, 10.6), Vector3(14, 2.4, 1), "gold", Color.WHITE)
			_b(boxes, Vector3(0, 43.6, 11.4), Vector3(4, 4, 1.8), "glow", Color("7CF2E0"))

		"white_tiger":
			# 白虎：白毛黑纹、金瞳与长尾，刺客轮廓更轻。
			for sx in [-1, 1]:
				# 4.60 虎耳嵌入头顶（原坐标悬空 1）。
				_b(boxes, Vector3(10.0 * sx, 76, 0), Vector3(7, 8, 7), "fur", fur)
				_b(boxes, Vector3(10.0 * sx, 77.5, 3.2), Vector3(4, 4, 1.2), "flat", accent)
				_b(boxes, Vector3(11.0 * sx, 62, 12.8), Vector3(3, 11, 1.2), "flat", dark)
				_b(boxes, Vector3(20.0 * sx, 42, 0), Vector3(10.6, 3, 10.6), "flat", dark)
				_b(boxes, Vector3(20.0 * sx, 50, 0), Vector3(10.6, 3, 10.6), "flat", dark)
				_b(boxes, Vector3(7.0 * sx, 40, 10.7), Vector3(4, 9, 1.2), "flat", dark)
				_b(boxes, Vector3(5.5 * sx, 69, 14.0), Vector3(5, 4, 0.8), "flat", accent)
			_b(boxes, Vector3(0, 73, 12.8), Vector3(12, 3, 1.2), "flat", dark)
			_b(boxes, Vector3(0, 34, -17), Vector3(9, 9, 16), "fur", fur)
			_b(boxes, Vector3(0, 39, -28), Vector3(7, 7, 12), "fur", fur)
			_b(boxes, Vector3(0, 43, -36), Vector3(5, 5, 7), "flat", dark)
		"vermilion_bird":
			# 朱雀：金冠羽、鸟喙、层叠火羽与火焰尾。
			_b(boxes, Vector3(0, 62, 15.0), Vector3(8, 5, 6), "gold", Color.WHITE)
			_b(boxes, Vector3(0, 59, 18.0), Vector3(5, 3, 3), "flat", Color("ffcf6a"))
			for sx in [-1, 1]:
				# 4.60 冠羽嵌入头顶（原坐标悬空 1）。
				_b(boxes, Vector3(7.0 * sx, 76, 0), Vector3(5, 16, 5), "flat", fur)
				_b(boxes, Vector3(10.0 * sx, 82, -1), Vector3(6, 6, 5), "flat", accent)
				_b(boxes, Vector3(13.0 * sx, 85, -2), Vector3(4, 3, 4), "gold", Color.WHITE)
				_b(boxes, Vector3(18.0 * sx, 42, -10), Vector3(6, 22, 8), "flat", fur)
				_b(boxes, Vector3(21.0 * sx, 33, -12), Vector3(5, 16, 7), "flat", Color("ff9a5a"))
				_b(boxes, Vector3(18.0 * sx, 24, -14), Vector3(4, 10, 6), "flat", accent)
			_b(boxes, Vector3(0, 34, -15), Vector3(12, 10, 14), "flat", fur)
			_b(boxes, Vector3(0, 39, -23), Vector3(9, 12, 10), "flat", Color("ff9a5a"))
			_b(boxes, Vector3(0, 47, -24), Vector3(6, 9, 7), "glow", Color("ffd27a"))
		"black_tortoise":
			# 玄武：玄黑巨壳、金色甲纹、厚重肩甲与蛇尾。
			_b(boxes, Vector3(0, 39, -14), Vector3(34, 30, 12), "stone", dark)
			_b(boxes, Vector3(0, 39, -20.5), Vector3(24, 20, 2), "flat", accent)
			_b(boxes, Vector3(0, 39, -21.8), Vector3(12, 10, 1), "flat", cream)
			for sx in [-1, 1]:
				_b(boxes, Vector3(8.0 * sx, 39, -21.8), Vector3(4, 4, 1), "flat", accent)
				_b(boxes, Vector3(21.0 * sx, 52, 0), Vector3(11, 6, 12), "stone", dark)
				_b(boxes, Vector3(8.0 * sx, 72, 0), Vector3(6.4, 6, 6.4), "gold", Color("E8C878"))
				_b(boxes, Vector3(8.6 * sx, 77, -0.6), Vector3(4.6, 8, 4.6), "gold", Color.WHITE)
				_b(boxes, Vector3(9.2 * sx, 84.5, -1.6), Vector3(3, 4.5, 3), "gold", Color("FFF2C8"))
				_b(boxes, Vector3(8.0 * sx, 7, 1), Vector3(14, 6, 15), "stone", dark)
			_b(boxes, Vector3(0, 30, -22), Vector3(9, 9, 16), "fur", fur)
			_b(boxes, Vector3(5, 26, -33), Vector3(7, 7, 12), "flat", cream)
			_b(boxes, Vector3(9, 24, -41), Vector3(5, 5, 7), "flat", accent)
		"bee":
			# 蜂蜂：蜜蜂。黄黑条纹躯干 + 脖子绒毛领 + 大复眼 + 触角 + 两对薄翅 + 尾针。
			for sx in [-1, 1]:
				# 大复眼：两眼分列脸两侧（4.59 修 x 中心偏移导致的重叠），高光贴眼面。
				_b(boxes, Vector3(7.0 * sx, 63, 12.4), Vector3(9, 10, 3), "flat", Color("20180F"))
				_b(boxes, Vector3(9.2 * sx, 70.4, 14.2), Vector3(2.2, 2.2, 0.8), "glow", Color.WHITE)
				_b(boxes, Vector3(5.6 * sx, 65.6, 14.2), Vector3(1.4, 1.4, 0.6), "glow", Color.WHITE)
				# 触角：细杆 + 圆头端球
				_b(boxes, Vector3(2.0 * sx, 78, 5), Vector3(1.8, 7, 1.8), "flat", dark)
				_b(boxes, Vector3(1.4 * sx, 84, 5.2), Vector3(3, 3, 3), "flat", dark)
				# 两对透明薄翅：上扬 V 形三段 + 下翅（显式 arm，随挥臂振翅）
				var wing_part := "arm_l" if sx < 0 else "arm_r"
				_b(boxes, Vector3(9.0 * sx, 59, -6), Vector3(10, 2.6, 13), "leaves", Color("FFF6DC"), {}, wing_part)
				_b(boxes, Vector3(18.0 * sx, 62.5, -4), Vector3(9, 2.2, 9), "leaves", Color("F8EEC8"), {}, wing_part)
				_b(boxes, Vector3(25.0 * sx, 65, -3), Vector3(5, 1.8, 5), "leaves", Color("FFF6DC"), {}, wing_part)
				_b(boxes, Vector3(12.0 * sx, 51, -8), Vector3(7, 2, 9), "leaves", Color("F8EEC8"), {}, wing_part)
			# 腹部黄黑条纹两道（比躯干大 1 圈，环出名副其实的蜜蜂腹）
			_b(boxes, Vector3(0, 31, 0), Vector3(31, 5, 21), "flat", dark)
			_b(boxes, Vector3(0, 40, 0), Vector3(31, 5, 21), "flat", dark)
			# 脖子绒毛领 + 前胸绒毛 + 背部绒毛
			_b(boxes, Vector3(0, 50, 0), Vector3(26, 5, 20), "flat", cream)
			_b(boxes, Vector3(0, 45.5, 10.6), Vector3(16, 6, 1.5), "flat", cream)
			_b(boxes, Vector3(0, 46, -11.4), Vector3(20, 7, 1.2), "flat", cream)
			# 尾针：三段锥形尾刺 + 金属针尖（显式 tail，走路摆动）
			_b(boxes, Vector3(0, 23, -14), Vector3(5, 5, 7), "fur", _darker(fur, 0.35), {}, "tail")
			_b(boxes, Vector3(0, 21, -18), Vector3(3.6, 3.6, 5), "flat", dark, {}, "tail")
			_b(boxes, Vector3(0, 19.5, -21), Vector3(2.2, 2.2, 4), "flat", Color("D8DCE2"), {}, "tail")
			_b(boxes, Vector3(0, 20, -20), Vector3(1, 1, 2), "glow", Color.WHITE, {}, "tail")
			# 4.58 小蜜罐：腰间挂的蜂蜜小罐，采蜜回来装满。
			_b(boxes, Vector3(9, 26, 9), Vector3(5, 5.4, 5), "flat", _darker(fur, 0.25))
			_b(boxes, Vector3(9, 30.4, 9), Vector3(5.4, 1.8, 5.4), "flat", Color("3A2A18"))
			_b(boxes, Vector3(12.4, 26.8, 9), Vector3(1.2, 2, 1.2), "glow", Color("F2C14E"))

		"squirrel":
			# 松松：松鼠。S 形大蓬尾卷到头顶 + 大圆耳 + 大门牙 + 颊囊 + 浅肚皮。
			for sx in [-1, 1]:
				# 大圆耳 + 内耳 + 耳尖毛簇
				_b(boxes, Vector3(8.0 * sx, 75, 0), Vector3(8, 9, 6), "fur", fur)
				_b(boxes, Vector3(9.4 * sx, 77, 4.4), Vector3(4, 5, 2), "flat", cream)
				_b(boxes, Vector3(6.6 * sx, 83, 0.5), Vector3(2.6, 4, 2.6), "fur", _darker(fur, 0.9))
				# 大门牙两颗
				_b(boxes, Vector3(1.5 * sx, 56.2, 14.0), Vector3(2.4, 5, 1.6), "flat", Color.WHITE)
				# 大颊囊
				_b(boxes, Vector3(10.0 * sx, 58, 7.5), Vector3(5.5, 6.5, 5.5), "fur", cream)
			_b(boxes, Vector3(0, 58.8, 13.2), Vector3(3.4, 2.6, 1.2), "flat", dark)
			# 浅色肚皮
			_b(boxes, Vector3(0, 28, 10.2), Vector3(14, 12, 1), "flat", cream)
			# 4.57 蓬松大尾重做：8 段弧线从臀后卷向脑后（尺寸 13→4 渐收），
			# 每段两侧点缀毛束出"炸毛"轮廓，浅深交替 + 奶白尾尖（显式 tail）。
			_b(boxes, Vector3(0, 16, -14), Vector3(13, 11, 13), "fur", fur, {}, "tail")
			_b(boxes, Vector3(0, 23, -24), Vector3(12, 11, 12), "fur", _lighter(fur, 0.06), {}, "tail")
			_b(boxes, Vector3(0, 32, -30), Vector3(11, 11, 11), "fur", fur, {}, "tail")
			_b(boxes, Vector3(0, 42, -32), Vector3(10, 11, 10), "fur", _lighter(fur, 0.08), {}, "tail")
			_b(boxes, Vector3(0, 52, -28), Vector3(9, 10, 9), "fur", fur, {}, "tail")
			_b(boxes, Vector3(0, 61, -21), Vector3(8, 9, 8), "fur", _lighter(fur, 0.05), {}, "tail")
			_b(boxes, Vector3(0, 68, -13), Vector3(6, 8, 6), "fur", cream, {}, "tail")
			_b(boxes, Vector3(0, 73, -8), Vector3(4, 5, 4), "flat", cream, {}, "tail")
			for sx in [-1, 1]:
				_b(boxes, Vector3(6.8 * sx, 20, -21), Vector3(3.4, 4, 3.4), "fur", _lighter(fur, 0.1), {}, "tail")
				_b(boxes, Vector3(6.2 * sx, 29, -27), Vector3(3.2, 3.6, 3.2), "fur", fur, {}, "tail")
				_b(boxes, Vector3(5.6 * sx, 39, -29), Vector3(3, 3.4, 3), "fur", _lighter(fur, 0.1), {}, "tail")
				_b(boxes, Vector3(5.0 * sx, 49, -25), Vector3(2.8, 3.2, 2.8), "fur", fur, {}, "tail")
				_b(boxes, Vector3(4.2 * sx, 58, -18), Vector3(2.6, 3, 2.6), "fur", _lighter(fur, 0.1), {}, "tail")
				_b(boxes, Vector3(3.2 * sx, 66, -11), Vector3(2.2, 2.6, 2.2), "flat", cream, {}, "tail")
		"chameleon":
			# 彩彩：变色龙。炮塔大眼 + 锥形三段头冠 + 宽扁嘴 + 体侧变色斑 + 螺旋卷尾（显式 tail）。
			# 面甲：盖住基础人形眼（变色龙只该有炮塔眼），保留嘴/腮红位置。
			_b(boxes, Vector3(0, 66, 12.4), Vector3(24, 10, 3.4), "flat", fur)
			for sx in [-1, 1]:
				# 4.59 炮塔眼重做：亮绿眼球 + 小深瞳 + 高光（原来整颗深绿大块侧面像黑箱子）。
				_b(boxes, Vector3(13.0 * sx, 62, 9), Vector3(5, 10, 10), "flat", _darker(fur, 0.9))
				_b(boxes, Vector3(17.0 * sx, 63.5, 11.5), Vector3(9, 8, 9), "flat", _lighter(fur, 0.18))
				_b(boxes, Vector3(20.4 * sx, 65.2, 11.5), Vector3(2.8, 5, 8), "flat", Color("2A3430"))
				_b(boxes, Vector3(21.8 * sx, 67.2, 13.6), Vector3(1.2, 1.8, 2.4), "glow", Color.WHITE)
				_b(boxes, Vector3(6.5 * sx, 57.5, 12.7), Vector3(3.6, 2, 2), "flat", _darker(fur, 0.75))
			# 4.59 背脊鬣鳞 + 背部变色斑：背面不再是一整片空白纯色（显式 body，别跟尾巴）。
			_b(boxes, Vector3(0, 44, -11.4), Vector3(3.4, 3.4, 1.4), "flat", accent, {}, "body")
			_b(boxes, Vector3(0, 38, -11.5), Vector3(4, 3.2, 1.4), "flat", _darker(fur, 0.8), {}, "body")
			_b(boxes, Vector3(0, 32, -11.6), Vector3(3, 2.8, 1.4), "flat", accent, {}, "body")
			_b(boxes, Vector3(8, 46, -10.6), Vector3(4, 3, 0.8), "flat", accent, {}, "body")
			_b(boxes, Vector3(-9, 38, -10.7), Vector3(3.5, 3, 0.8), "flat", _darker(fur, 0.85), {}, "body")
			_b(boxes, Vector3(7, 31, -10.7), Vector3(3, 2.6, 0.8), "flat", accent, {}, "body")
			# 锥形头冠三段（向后斜收）
			_b(boxes, Vector3(0, 77, 2), Vector3(9, 4, 9), "flat", fur)
			_b(boxes, Vector3(0, 81, -1), Vector3(7, 3.5, 8), "flat", _darker(fur, 0.85))
			_b(boxes, Vector3(0, 84, -4), Vector3(4.5, 3, 6), "flat", accent)
			# 宽扁嘴
			_b(boxes, Vector3(0, 58.4, 13.0), Vector3(19, 3.2, 1.6), "flat", cream)
			# 体侧变色斑块
			_b(boxes, Vector3(9, 44, 10.3), Vector3(5, 4, 0.8), "flat", accent)
			_b(boxes, Vector3(-13, 35, 10.3), Vector3(4, 4, 0.8), "flat", accent)
			_b(boxes, Vector3(5, 68, 15.9), Vector3(3, 3, 0.8), "flat", accent)
			# 螺旋卷尾：臀后向下再向右上打卷（显式 tail）
			_b(boxes, Vector3(0, 23, -13), Vector3(7, 7, 8), "fur", fur, {}, "tail")
			_b(boxes, Vector3(3, 19, -19), Vector3(6, 6, 7), "fur", _darker(fur, 0.95), {}, "tail")
			_b(boxes, Vector3(8, 17, -20), Vector3(5.5, 5.5, 6), "fur", fur, {}, "tail")
			_b(boxes, Vector3(12, 19, -19), Vector3(5, 5, 5), "fur", _darker(fur, 0.9), {}, "tail")
			_b(boxes, Vector3(14.5, 24, -16), Vector3(4.5, 4.5, 4.5), "fur", fur, {}, "tail")
			_b(boxes, Vector3(12.5, 29, -13), Vector3(4, 4, 4), "fur", _darker(fur, 0.85), {}, "tail")
			_b(boxes, Vector3(9.5, 32.5, -11), Vector3(3, 3, 3), "flat", accent, {}, "tail")
		"firefly":
			# 闪闪：萤火虫。臀后巨型发光灯笼腹（显式 body）+ 深色鞘翅 + 浅色膜翅 + 长触角 + 额头小灯。
			for sx in [-1, 1]:
				# 长触角 + 圆头
				_b(boxes, Vector3(2.4 * sx, 78, 6), Vector3(1.6, 8, 1.6), "gold", Color("F2E14E"))
				_b(boxes, Vector3(1.9 * sx, 85, 6.5), Vector3(2.6, 2.6, 2.6), "glow", Color("F2E14E"))
				# 深色鞘翅两段向后上翘（显式 body，硬壳不随手臂）
				_b(boxes, Vector3(9.0 * sx, 50, -13), Vector3(4, 4, 16), "flat", Color("1E2638"), {}, "body")
				_b(boxes, Vector3(10.5 * sx, 50, -13), Vector3(3, 3, 9), "flat", Color("2A3350"), {}, "body")
				# 浅色膜翅展开（随手臂）
				var mem_part := "arm_l" if sx < 0 else "arm_r"
				_b(boxes, Vector3(13.5 * sx, 45, -7), Vector3(3, 9, 11), "leaves", Color("E8F0C8"), {}, mem_part)
				_b(boxes, Vector3(5.8 * sx, 68, 12.7), Vector3(4, 4, 2), "flat", Color("1E2638"))
				_b(boxes, Vector3(6.4 * sx, 69.4, 14.6), Vector3(1.6, 1.6, 0.6), "glow", Color.WHITE)
			_b(boxes, Vector3(0, 59, 12.7), Vector3(14, 5, 2), "flat", cream)
			_b(boxes, Vector3(0, 46, 10.4), Vector3(10, 8, 1), "flat", accent)
			_b(boxes, Vector3(0, 76, 3), Vector3(3, 3, 2), "glow", accent)
			# 巨型发光灯笼腹：连接段 + 主灯 + 亮核 + 底环 + 腰侧灯珠（正面也露黄光）
			_b(boxes, Vector3(0, 24, -12), Vector3(8, 6, 7), "fur", Color("1E2638"), {}, "body")
			_b(boxes, Vector3(0, 9, -17), Vector3(16, 16, 10), "glow", accent, {}, "body")
			_b(boxes, Vector3(0, 12, -22), Vector3(10, 10, 5), "glow", Color("FFF3A0"), {}, "body")
			_b(boxes, Vector3(0, 6, -17), Vector3(11, 3, 7), "glow", _darker(accent, 0.85), {}, "body")
			for sx in [-1, 1]:
				_b(boxes, Vector3(12.0 * sx, 26, -10), Vector3(4, 5, 5), "glow", Color("FFF3A0"), {}, "body")
		"rhino":
			# 壮壮：犀牛。鼻端三段大金角 + 第二小角 + 宽吻大鼻头 + 小圆耳 + 粗眉压眼 + 肩背厚皮褶。
			for sx in [-1, 1]:
				# 小圆耳 + 内耳
				_b(boxes, Vector3(7.5 * sx, 76, 0), Vector3(5, 5, 4), "fur", _darker(fur, 0.9))
				_b(boxes, Vector3(8.2 * sx, 77.5, 3.4), Vector3(2.6, 2.6, 1), "flat", dark)
				# 粗眉压小眼睛（盖住眼高光，留出下半）
				_b(boxes, Vector3(4.2 * sx, 70.2, 12.6), Vector3(7, 2.6, 3.4), "flat", _darker(dark, 0.9))
				# 鼻孔
				_b(boxes, Vector3(3.4 * sx, 59.5, 19.6), Vector3(2.2, 2.6, 1.2), "flat", _darker(dark, 0.8))
				# 脚趾三颗
				for k in range(3):
					_b(boxes, Vector3((4.5 + float(k) * 3.4) * sx, 0.5, 8.2), Vector3(2.8, 2.2, 4),
						"flat", _darker(SHOE, 0.85))
			# 宽吻大鼻头（奶油色）+ 鼻梁基座
			_b(boxes, Vector3(0, 55, 13.5), Vector3(17, 7, 6), "flat", cream)
			# 主角四段锥形金角：从鼻头上方向前上挑，整根从正面都露在脸前
			_b(boxes, Vector3(0, 61.5, 18), Vector3(8, 10, 8), "gold", Color("F2D88A"))
			_b(boxes, Vector3(0, 69.5, 19), Vector3(6, 8, 6), "gold", Color("F6E4A8"))
			_b(boxes, Vector3(0, 76, 20), Vector3(4, 7, 4), "gold", Color("FFF2C8"))
			_b(boxes, Vector3(0, 81.5, 20.5), Vector3(2.2, 3, 2.2), "gold", Color("FFFAE8"))
			# 鼻尖高光
			_b(boxes, Vector3(0, 60.5, 19.4), Vector3(4, 3, 1), "flat", Color("FFF6E0"))
			# 第二小角
			_b(boxes, Vector3(0, 59, 12), Vector3(4, 4, 4), "gold", Color("E8C878"))
			# 肩背厚皮褶两条
			_b(boxes, Vector3(0, 48, -11.5), Vector3(31, 8, 4), "fur", _darker(fur, 0.92))
			_b(boxes, Vector3(0, 42, -11), Vector3(24, 5, 2), "flat", _darker(fur, 0.8))
			# 下颚厚皮
			_b(boxes, Vector3(0, 53, 10.5), Vector3(19, 5, 2), "flat", _darker(cream, 0.9))
		"dolphin":
			# 浪浪：海豚。圆额 + 前突长吻 + 白肚 + 背鳍 + 水平尾鳍 + 侧鳍 + 头顶喷水孔。
			_b(boxes, Vector3(0, 76, 4), Vector3(22, 8, 20), "fur", fur)
			_b(boxes, Vector3(0, 62, 16.5), Vector3(12, 5, 10), "fur", fur)
			_b(boxes, Vector3(0, 59.5, 17), Vector3(10, 3, 9), "flat", cream)
			# 喷水孔 + 小水珠（水珠是喷出来的，允许悬空）
			_b(boxes, Vector3(0, 82.5, -2), Vector3(4, 2, 3), "flat", dark)
			_b(boxes, Vector3(0, 85.5, -2), Vector3(2, 3, 2), "ice", Color(0.75, 0.95, 1.0))
			boxes[boxes.size() - 1]["float"] = true
			# 白肚皮
			_b(boxes, Vector3(0, 30, 10.4), Vector3(22, 18, 1.2), "flat", cream)
			# 背鳍
			_b(boxes, Vector3(0, 46, -12), Vector3(4, 14, 9), "fur", fur, {}, "body")
			_b(boxes, Vector3(0, 48, -15), Vector3(3, 8, 4), "flat", dark, {}, "body")
			# 水平尾鳍（两片后展）+ 尾柄
			_b(boxes, Vector3(0, 28, -14), Vector3(7, 4, 8), "fur", fur)
			for sx in [-1, 1]:
				_b(boxes, Vector3(9.0 * sx, 28, -21), Vector3(14, 3, 9), "fur", _darker(fur, 0.92))
				_b(boxes, Vector3(12.0 * sx, 29.5, -24), Vector3(8, 2, 5), "flat", dark)
			# 侧鳍（手臂外侧扁鳍）+ 脚蹼
			for sx in [-1, 1]:
				_b(boxes, Vector3(25.5 * sx, 32, 2), Vector3(2.5, 11, 9), "fur", _darker(fur, 0.95))
				_b(boxes, Vector3(8.0 * sx, 0.5, 10), Vector3(12, 2.5, 9), "fur", _darker(fur, 0.9))
			# 贝壳项链：项链绳 + 金螺壳坠
			_b(boxes, Vector3(0, 50, 11), Vector3(17, 2.5, 2), "flat", cream)
			_b(boxes, Vector3(0, 44.5, 12.5), Vector3(5, 6, 3), "gold", Color("F2D88A"))
			_b(boxes, Vector3(0, 45.5, 14.3), Vector3(1.5, 4, 1), "flat", cream)
		"sloth":
			# 懒懒：树懒。深色眼周 + 大白吻微笑 + 头顶呆毛 + 长爪 + 背挂小树枝。
			# 眼罩画在眼睛后面一层，眼睛仍从前面透出。
			for sx in [-1, 1]:
				_b(boxes, Vector3(5.5 * sx, 65.5, 12.2), Vector3(10, 8, 0.8), "flat", dark)
				_b(boxes, Vector3(5.5 * sx, 73, 12.8), Vector3(6, 2, 1), "flat", cream)
			_b(boxes, Vector3(0, 60, 13.5), Vector3(16, 9, 5), "flat", cream)
			_b(boxes, Vector3(0, 62, 16.2), Vector3(6, 1.5, 1), "flat", dark)
			for sx in [-1, 1]:
				_b(boxes, Vector3(2.8 * sx, 64.5, 16.2), Vector3(1.6, 1.6, 1), "flat", _darker(dark, 0.8))
			# 头顶呆毛（贴着头顶长出来）
			_b(boxes, Vector3(2, 77, 0), Vector3(2.5, 5, 2.5), "fur", _darker(fur, 0.9))
			_b(boxes, Vector3(4.5, 81, 0), Vector3(2, 3, 2), "fur", _darker(fur, 0.9))
			# 长爪：每只手前面伸出三根奶油色弯爪
			for sx in [-1, 1]:
				for k in range(3):
					_b(boxes, Vector3((18.0 + float(k) * 2.0) * sx, 27, 7.5),
						Vector3(1.6, 7, 1.6), "flat", cream)
			# 背挂小树枝 + 两片叶子
			_b(boxes, Vector3(0, 54, -12), Vector3(18, 3, 3), "wood", Color.WHITE, {}, "body")
			_b(boxes, Vector3(-4, 57, -12), Vector3(7, 3, 5), "flat", Color("6FAE4A"), {}, "body")
			_b(boxes, Vector3(5, 57.5, -12), Vector3(6, 3, 4.5), "flat", Color("84C05E"), {}, "body")
			# 裤脚毛边
			for sx in [-1, 1]:
				_b(boxes, Vector3(8.0 * sx, 6, 0), Vector3(15, 3, 15), "fur", _darker(fur, 0.94))
		"octopus":
			# 墨墨：章鱼。圆鼓大头 + 六条触手裙摆（带吸盘）+ 头顶墨囊管 + 腕部吸点。
			_b(boxes, Vector3(0, 76, 0), Vector3(23, 9, 21), "fur", fur)
			_b(boxes, Vector3(0, 84, -1), Vector3(15, 4, 14), "fur", _darker(fur, 0.94))
			# 眼周浅色盘
			for sx in [-1, 1]:
				_b(boxes, Vector3(5.5 * sx, 68, 12.1), Vector3(7, 7, 0.8), "flat", cream)
				_b(boxes, Vector3(9.0 * sx, 75, 7), Vector3(3, 3, 3), "flat", _darker(dark, 0.9))
			# 头顶墨囊 + 喷口
			_b(boxes, Vector3(0, 85.5, -6), Vector3(6, 4, 6), "flat", dark)
			_b(boxes, Vector3(0, 89, -6), Vector3(2.5, 2, 2.5), "flat", _darker(dark, 0.8))
			# 六条触手裙摆：上段外弯 + 下段内卷 + 吸盘点
			for k in range(6):
				var ang := TAU * float(k) / 6.0 + 0.26
				var tx: float = cos(ang)
				var tz: float = sin(ang)
				_b(boxes, Vector3(tx * 13.0, 16, tz * 11.0), Vector3(6.5, 11, 6.5), "fur", fur, {}, "body")
				_b(boxes, Vector3(tx * 16.5, 7, tz * 14.0), Vector3(5, 10, 5), "fur", _darker(fur, 0.93), {}, "body")
				_b(boxes, Vector3(tx * 18.5, 1.5, tz * 15.5), Vector3(3.5, 4, 3.5), "flat", dark, {}, "body")
				_b(boxes, Vector3(tx * 19.5, 5, tz * 16.6), Vector3(1.3, 1.3, 1.3), "flat", cream, {}, "body")
			# 腕部吸点
			for sx in [-1, 1]:
				_b(boxes, Vector3(23.0 * sx, 31, 4), Vector3(1.2, 1.2, 1.2), "flat", cream)
				_b(boxes, Vector3(23.0 * sx, 36, 4), Vector3(1.2, 1.2, 1.2), "flat", cream)
		"spider":
			# 丝丝：蜘蛛。四只小眼 + 斜眉 + 背菱形红纹 + 两对侧腿 + 纺器 + 小尖牙。
			for sx in [-1, 1]:
				_b(boxes, Vector3(5.5 * sx, 68.5, 12.7), Vector3(4.6, 4.6, 2), "flat", cream)
				_b(boxes, Vector3(5.5 * sx, 68.5, 14.2), Vector3(2.4, 2.4, 1), "flat", dark)
				_b(boxes, Vector3(5.5 * sx, 68.5, 14.8), Vector3(0.9, 0.9, 0.5), "flat", Color.WHITE)
				_b(boxes, Vector3(10.5 * sx, 72.5, 12.6), Vector3(2.4, 2.4, 1.5), "flat", dark)
				_b(boxes, Vector3(6.0 * sx, 72.8, 12.9), Vector3(5, 1.6, 1), "flat", dark)
				_b(boxes, Vector3(2.5 * sx, 59, 13.5), Vector3(2, 3, 2), "flat", cream)
			# 背菱形花纹
			_b(boxes, Vector3(0, 38, -11), Vector3(8, 11, 1.5), "flat", accent)
			_b(boxes, Vector3(0, 42.5, -11.4), Vector3(4.5, 6, 1.2), "flat", dark)
			# 两对额外侧腿（静态挂 body，形成多足剪影）
			for sx in [-1, 1]:
				# 4.72 腿根从躯干侧面（x=15）长出来，不再悬空。
				_b(boxes, Vector3(21.0 * sx, 38, -4), Vector3(12, 3, 3), "fur", _darker(fur, 0.9), {}, "body")
				_b(boxes, Vector3(27.0 * sx, 30, -4), Vector3(3, 14, 3), "fur", _darker(fur, 0.9), {}, "body")
				_b(boxes, Vector3(27.0 * sx, 27, -4), Vector3(2.6, 3, 2.6), "flat", dark, {}, "body")
				_b(boxes, Vector3(20.5 * sx, 20, -8), Vector3(11, 2.6, 2.6), "fur", _darker(fur, 0.9), {}, "body")
				_b(boxes, Vector3(25.0 * sx, 12, -8), Vector3(2.6, 12, 2.6), "fur", _darker(fur, 0.9), {}, "body")
				_b(boxes, Vector3(25.0 * sx, 10, -8), Vector3(2.2, 2.6, 2.2), "flat", dark, {}, "body")
			# 纺器：贴住躯干底缘
			_b(boxes, Vector3(0, 20, -12), Vector3(6, 6, 5), "flat", dark)
			_b(boxes, Vector3(0, 21, -14.5), Vector3(3, 3, 2), "flat", cream)
		"eagle":
			# 凌凌：鹰。整颗白头（替代人形默认头）+ 黑眉 + 金黄弯喙 + 胸羽 + 肩后翼羽 + 扇形尾羽 + 金爪尖。
			# 5.6.1：默认棕头与白首罩顶面共面（y=78），俯视相机下棕/白 z-fighting 不停闪，
			# 所以这里只保留这一颗头，并把默认头自带的脖子/眼/眼高光/腮红/嘴补齐；
			# 腮红与嘴整体前移到首罩外（不再与首罩前表面 z=12.5 共面）。
			_b(boxes, Vector3(0, 50, 0), Vector3(14, 8, 12), "fur", fur)
			_b(boxes, Vector3(0, 56, 0), Vector3(27, 22, 25), "flat", cream)
			for sx in [-1, 1]:
				_b(boxes, Vector3(5.5 * sx, 68, 12.7), Vector3(4, 4, 2), "flat", dark)
				_b(boxes, Vector3(6.4 * sx, 70.2, 14.75), Vector3(1.6, 1.6, 0.6), "flat", Color.WHITE)
				_b(boxes, Vector3(10.8 * sx, 62.6, 13.0), Vector3(3.6, 2.2, 0.8), "blush", Color.WHITE)
				_b(boxes, Vector3(5.5 * sx, 72, 12.9), Vector3(6, 2, 1.2), "flat", dark)
			_b(boxes, Vector3(0, 61, 13.0), Vector3(6, 2, 0.6), "flat", dark)
			# 金黄弯喙：根 + 上钩 + 下钩
			_b(boxes, Vector3(0, 64, 15), Vector3(5, 6, 6), "gold", Color("F2C14E"))
			_b(boxes, Vector3(0, 61.5, 18.5), Vector3(3.2, 4, 4), "gold", Color("D9A62E"))
			_b(boxes, Vector3(0, 60, 19.5), Vector3(2, 3, 2), "gold", Color("D9A62E"))
			# 白色胸羽 + 羽尾白端
			_b(boxes, Vector3(0, 30, 10.4), Vector3(20, 16, 1.2), "flat", cream)
			# 肩后翼羽（跟随手臂摆动）：外片 + 覆羽 + 暗羽尖
			for sx in [-1, 1]:
				_b(boxes, Vector3(26.5 * sx, 40, -4), Vector3(4, 14, 18), "fur", fur, {}, "arm_l" if sx < 0 else "arm_r")
				_b(boxes, Vector3(27.0 * sx, 46, -12), Vector3(3, 10, 12), "flat", cream, {}, "arm_l" if sx < 0 else "arm_r")
				_b(boxes, Vector3(27.0 * sx, 50, -19), Vector3(2.5, 6, 7), "flat", dark, {}, "arm_l" if sx < 0 else "arm_r")
			# 扇形尾羽
			_b(boxes, Vector3(0, 26, -16), Vector3(10, 3.5, 12), "fur", fur)
			_b(boxes, Vector3(0, 26, -22), Vector3(11, 3, 4), "flat", cream)
			# 金色爪尖
			for sx in [-1, 1]:
				_b(boxes, Vector3(8.0 * sx, 0.5, 9.5), Vector3(9, 2, 5), "gold", Color("E8B93A"))
		_:
			pass
	_gear_boxes(boxes, id, cream, dark)
	return boxes


# 重装备：每人一把主武器/披风/盾，和选人卡头像同步。
static func _w(boxes: Array, pos: Vector3, size: Vector3, tile: String, tint: Color, part: String,
		rot := Vector3.ZERO, origin := Vector3.ZERO) -> void:
	# 带静态旋转的配件盒：绕着 origin（通常是手掌）倾斜，读起来是“握着”。
	var b: Dictionary = VoxelModel.box(pos, size, tile, tint)
	b["part"] = part
	if rot != Vector3.ZERO:
		b["rot"] = rot
		b["rot_origin"] = origin
	boxes.append(b)


static func _wrap(boxes: Array, pos: Vector3, dark: Color, part: String) -> void:
	# 握把遮挡：手套色小块盖在握柄上，视觉上由手握住。
	_b(boxes, pos, Vector3(6.5, 4.2, 6.5), "flat", dark, {}, part)


static func _gear_boxes(boxes: Array, id: String, cream: Color, dark: Color) -> void:
	var steel := Color("dfe8f0")
	var lit := Color("f8fbff")
	var spine := Color("8e9aa6")
	match id:
		"tiger":
			# 右手短剑（刃口高光 + 刃脊）+ 左前臂圆盾（包边/盾心高光）
			_wrap(boxes, Vector3(20, 31, 4), dark, "arm_r")
			var trot := Vector3(deg_to_rad(12.0), 0, deg_to_rad(-16.0))
			var o := Vector3(20, 30, 4)
			_w(boxes, Vector3(20, 26, 4), Vector3(3.4, 10, 3.4), "wood", Color.WHITE, "arm_r", trot, o)
			_w(boxes, Vector3(20, 24, 4), Vector3(4.4, 2, 4.4), "gold", Color.WHITE, "arm_r", trot, o)
			_w(boxes, Vector3(20, 36, 4), Vector3(9, 2.5, 4), "gold", Color.WHITE, "arm_r", trot, o)
			_w(boxes, Vector3(20, 38.5, 4), Vector3(3.4, 26, 2.4), "flat", steel, "arm_r", trot, o)
			_w(boxes, Vector3(20, 38.5, 5.15), Vector3(1.2, 26, 0.8), "flat", lit, "arm_r", trot, o)
			_w(boxes, Vector3(20, 38.5, 2.95), Vector3(1.2, 26, 0.6), "flat", spine, "arm_r", trot, o)
			_w(boxes, Vector3(20, 64.5, 4), Vector3(3.4, 4, 1.6), "flat", lit, "arm_r", trot, o)
			var srot := Vector3(0, deg_to_rad(18.0), deg_to_rad(3.0))
			var so := Vector3(-20, 32, 2)
			_w(boxes, Vector3(-22.6, 33, 2), Vector3(4, 18, 20), "wood", Color.WHITE, "arm_l", srot, so)
			_w(boxes, Vector3(-22.6, 29, 2), Vector3(4, 4, 12), "wood", Color.WHITE, "arm_l", srot, so)
			_w(boxes, Vector3(-22.6, 51, 2), Vector3(4, 4, 12), "wood", Color.WHITE, "arm_l", srot, so)
			_w(boxes, Vector3(-24.3, 37, 2), Vector3(1.6, 8, 8), "flat", SCARF_GREEN, "arm_l", srot, so)
			_w(boxes, Vector3(-24.9, 37, 2), Vector3(0.8, 3, 3), "flat", Color("e8f6ec"), "arm_l", srot, so)
			_w(boxes, Vector3(-24.8, 49, 2), Vector3(1.0, 1.4, 19), "cream", Color.WHITE, "arm_l", srot, so)
			_w(boxes, Vector3(-24.8, 31, 2), Vector3(1.0, 1.4, 19), "cream", Color.WHITE, "arm_l", srot, so)
			_b(boxes, Vector3(-21, 53, 0), Vector3(9, 4, 11), "gold", Color.WHITE, {}, "arm_l")
			_b(boxes, Vector3(0, 28, 10.6), Vector3(6, 4, 1.5), "gold", Color.WHITE)
		"fox":
			# 法杖：杖头星辉放大 + 发光核心
			_wrap(boxes, Vector3(20, 31, 4), dark, "arm_r")
			var rot := Vector3(deg_to_rad(8.0), 0, deg_to_rad(-8.0))
			var o := Vector3(20, 30, 4)
			_w(boxes, Vector3(20, 26, 4), Vector3(3.2, 42, 3.2), "wood", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 68, 4), Vector3(10, 10, 3), "gold", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 71, 4), Vector3(18, 3.5, 3.5), "gold", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 70.5, 5.0), Vector3(3, 3, 2), "glow", Color(1.0, 0.95, 0.7), "arm_r", rot, o)
			_b(boxes, Vector3(0, 36, -13.2), Vector3(26, 16, 2), "purple", Color.WHITE, {}, "body")
			_b(boxes, Vector3(0, 24, -13.8), Vector3(32, 12, 2), "purple_light", Color.WHITE, {}, "body")
			_b(boxes, Vector3(0, 24, -14.2), Vector3(32, 2, 1.6), "gold", Color.WHITE, {}, "body")
		"rabbit":
			# 月亮法杖：月牙 + 发光核心；治愈挎包
			_wrap(boxes, Vector3(20, 31, 5), dark, "arm_r")
			var rot := Vector3(deg_to_rad(8.0), 0, deg_to_rad(-8.0))
			var o := Vector3(20, 30, 5)
			_w(boxes, Vector3(20, 26, 5), Vector3(3.2, 40, 3.2), "wood", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 66, 5), Vector3(10, 4, 3), "gold", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(17, 70, 5), Vector3(4, 6, 3), "gold", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(23, 70, 5), Vector3(4, 6, 3), "gold", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 68, 5.0), Vector3(3, 3, 2), "glow", Color(1.0, 0.95, 0.75), "arm_r", rot, o)
			_b(boxes, Vector3(-14, 18, 10), Vector3(7, 9, 6), "cream", Color.WHITE, {}, "body")
			_b(boxes, Vector3(-14, 26, 10.4), Vector3(7.5, 3, 6.4), "pink", Color.WHITE, {}, "body")
			_b(boxes, Vector3(-14, 19, 12.9), Vector3(2, 6, 1), "flat", Color("58c878"), {}, "body")
			_b(boxes, Vector3(-14, 21, 12.9), Vector3(6, 2, 1), "flat", Color("58c878"), {}, "body")
		"bear":
			# 木桩大锤：顶面高光 + 绳结；双肩护甲
			_wrap(boxes, Vector3(20, 31, 4), dark, "arm_r")
			var rot := Vector3(deg_to_rad(-18.0), 0, deg_to_rad(-6.0))
			var o := Vector3(20, 30, 4)
			_w(boxes, Vector3(20, 22, 4), Vector3(5, 52, 5), "wood", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 68, 4), Vector3(18, 14, 18), "log_side", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 71, 4), Vector3(19, 3, 19), "stone", Color(0.62, 0.63, 0.64), "arm_r", rot, o)
			_w(boxes, Vector3(20, 78, 4), Vector3(19, 3, 19), "stone", Color(0.62, 0.63, 0.64), "arm_r", rot, o)
			_w(boxes, Vector3(20, 81, 4), Vector3(19, 2, 19), "log_side", Color(0.88, 0.83, 0.74), "arm_r", rot, o)
			_w(boxes, Vector3(20, 65.5, 4), Vector3(6, 2.5, 6), "flat", Color("d8c09a"), "arm_r", rot, o)
			for sx in [-1, 1]:
				_b(boxes, Vector3(21.0 * sx, 53, 0), Vector3(9, 4, 11), "stone", Color(0.93, 0.90, 0.83),
					{}, "arm_l" if sx < 0 else "arm_r")
		"frog":
			# 水泡法杖：泡内高光核心 + 小泡
			_wrap(boxes, Vector3(20, 31, 5), dark, "arm_r")
			var rot := Vector3(deg_to_rad(10.0), 0, deg_to_rad(-8.0))
			var o := Vector3(20, 30, 5)
			_w(boxes, Vector3(20, 28, 5), Vector3(3.2, 36, 3.2), "wood", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 62, 5), Vector3(10, 2, 10), "ice", Color(0.75, 0.95, 1.0), "arm_r", rot, o)
			_w(boxes, Vector3(20, 64, 5), Vector3(8, 8, 8), "ice", Color(0.85, 0.97, 1.0), "arm_r", rot, o)
			_w(boxes, Vector3(20, 66.5, 5), Vector3(3, 3, 3), "glow", Color(0.95, 1.0, 1.0), "arm_r", rot, o)
			_w(boxes, Vector3(21, 71, 5), Vector3(4, 4, 4), "ice", Color(0.9, 0.98, 1.0), "arm_r", rot, o)
			_b(boxes, Vector3(9, 28, 10.6), Vector3(4, 5, 3), "ice", Color(0.8, 0.95, 1.0))
			_b(boxes, Vector3(9, 33, 10.6), Vector3(3, 2, 2), "wood", Color.WHITE)
		"cat":
			# 短弓：弓臂加厚 + 搭箭；背部箭袋
			_wrap(boxes, Vector3(-20, 31, 6), dark, "arm_l")
			var rot := Vector3(deg_to_rad(6.0), 0, deg_to_rad(-6.0))
			var o := Vector3(-20, 30, 6)
			_w(boxes, Vector3(-21.5, 26, 6), Vector3(4.6, 10.4, 4.6), "wood", Color.WHITE, "arm_l", rot, o)
			_w(boxes, Vector3(-21, 35, 6), Vector3(4.6, 10.4, 4.6), "wood", Color.WHITE, "arm_l", rot, o)
			_w(boxes, Vector3(-21, 17, 6), Vector3(4.6, 10.4, 4.6), "wood", Color.WHITE, "arm_l", rot, o)
			_w(boxes, Vector3(-20, 44, 6), Vector3(4.8, 3.2, 3.6), "wood", Color.WHITE, "arm_l", rot, o)
			_w(boxes, Vector3(-20, 14, 6), Vector3(4.8, 3.2, 3.6), "wood", Color.WHITE, "arm_l", rot, o)
			_w(boxes, Vector3(-19.2, 14, 6), Vector3(1, 33, 1), "flat", cream, "arm_l", rot, o)
			_w(boxes, Vector3(-19.2, 14, 6.55), Vector3(0.6, 33, 0.5), "flat", lit, "arm_l", rot, o)
			_w(boxes, Vector3(-20, 31, 13), Vector3(1.2, 1.2, 14), "wood", Color.WHITE, "arm_l")
			_w(boxes, Vector3(-20, 31, 21), Vector3(1.6, 1.6, 3), "flat", steel, "arm_l")
			_w(boxes, Vector3(-20, 31, 7), Vector3(2.4, 2.4, 3), "flat", Color("e0604f"), "arm_l")
			_b(boxes, Vector3(10, 30, -14), Vector3(6, 16, 5), "wood", Color.WHITE, {}, "body")
			_b(boxes, Vector3(8, 46, -14), Vector3(2, 4, 1.5), "flat", Color("e0604f"), {}, "body")
			_b(boxes, Vector3(10, 47, -14), Vector3(2, 4, 1.5), "flat", cream, {}, "body")
			_b(boxes, Vector3(12, 46, -14), Vector3(2, 4, 1.5), "flat", Color("e0604f"), {}, "body")
		"panda":
			# 竹斗笠；竹竿（竹节高光）
			_b(boxes, Vector3(0, 78, 0), Vector3(34, 3, 32), "wood", Color(0.98, 0.86, 0.62))
			_b(boxes, Vector3(0, 81, 0), Vector3(18, 6, 18), "wood", Color(0.95, 0.82, 0.58))
			_b(boxes, Vector3(0, 87, 0), Vector3(8, 4, 8), "wood", Color(0.92, 0.78, 0.55))
			_wrap(boxes, Vector3(20, 31, 5), dark, "arm_r")
			var rot := Vector3(deg_to_rad(-8.0), 0, deg_to_rad(-10.0))
			var o := Vector3(20, 30, 5)
			_w(boxes, Vector3(20, 26, 5), Vector3(4, 54, 4), "leaves", Color("7cbf4a"), "arm_r", rot, o)
			_w(boxes, Vector3(20, 40, 5), Vector3(5.4, 3, 5.4), "leaves", Color("4e8c34"), "arm_r", rot, o)
			_w(boxes, Vector3(20, 54, 5), Vector3(5.4, 3, 5.4), "leaves", Color("4e8c34"), "arm_r", rot, o)
			_w(boxes, Vector3(20, 40, 5.4), Vector3(5.6, 0.9, 0.8), "flat", Color("9bd968"), "arm_r", rot, o)
			_w(boxes, Vector3(24, 76, 5), Vector3(10, 4, 3), "leaves", Color("9bd968"), "arm_r", rot, o)
		"owl":
			# 月光法杖：月牙 + 发光核心；披风不变
			_wrap(boxes, Vector3(20, 31, 6), dark, "arm_r")
			var rot := Vector3(deg_to_rad(8.0), 0, deg_to_rad(-8.0))
			var o := Vector3(20, 30, 6)
			_w(boxes, Vector3(20, 26, 6), Vector3(3.2, 44, 3.2), "wood", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 70, 6), Vector3(10, 4, 3), "gold", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(17, 74, 6), Vector3(4, 6, 3), "gold", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(23, 74, 6), Vector3(4, 6, 3), "gold", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 72.5, 6.0), Vector3(3, 3, 2), "glow", Color(1.0, 0.95, 0.72), "arm_r", rot, o)
			_b(boxes, Vector3(0, 36, -13.2), Vector3(26, 16, 2), "navy", Color.WHITE, {}, "body")
			_b(boxes, Vector3(0, 24, -13.8), Vector3(32, 12, 2), "navy", Color.WHITE, {}, "body")
			_b(boxes, Vector3(-8, 30, -14.6), Vector3(2, 2, 1), "gold", Color.WHITE, {}, "body")
			_b(boxes, Vector3(2, 34, -14.6), Vector3(2, 2, 1), "gold", Color.WHITE, {}, "body")
			_b(boxes, Vector3(9, 26, -14.6), Vector3(2, 2, 1), "gold", Color.WHITE, {}, "body")
		"axolotl":
			# 贝壳盾：盾心高光 + 浅色包边；悬浮水球
			var srot := Vector3(0, deg_to_rad(20.0), deg_to_rad(2.0))
			var so := Vector3(-21, 32, 2)
			_w(boxes, Vector3(-23, 32, 2), Vector3(5, 20, 18), "cream", Color.WHITE, "arm_l", srot, so)
			_w(boxes, Vector3(-24.6, 36, 2), Vector3(2, 3, 16), "pink", Color.WHITE, "arm_l", srot, so)
			_w(boxes, Vector3(-24.6, 42, 2), Vector3(2, 3, 16), "pink", Color.WHITE, "arm_l", srot, so)
			_w(boxes, Vector3(-24.6, 48, 2), Vector3(2, 3, 12), "pink", Color.WHITE, "arm_l", srot, so)
			_w(boxes, Vector3(-25.4, 40, 2), Vector3(2, 6, 6), "pink", Color.WHITE, "arm_l", srot, so)
			_w(boxes, Vector3(-25.9, 41, 2), Vector3(0.8, 3, 3), "flat", Color("fff3f5"), "arm_l", srot, so)
			_w(boxes, Vector3(-24.9, 31, 2), Vector3(1.0, 1.2, 19), "flat", Color("fff3f5"), "arm_l", srot, so)
			_w(boxes, Vector3(-24.9, 49, 2), Vector3(1.0, 1.2, 19), "flat", Color("fff3f5"), "arm_l", srot, so)
			_b(boxes, Vector3(30, 60, 4), Vector3(6, 6, 6), "ice", Color(0.8, 0.96, 1.0), {}, "body")
			boxes[boxes.size() - 1]["float"] = true
		"deer":
			# 长弓：弓臂加厚 + 搭箭；箭袋不变
			_wrap(boxes, Vector3(-20, 31, 7), dark, "arm_l")
			var rot := Vector3(deg_to_rad(6.0), 0, deg_to_rad(-6.0))
			var o := Vector3(-20, 30, 7)
			_w(boxes, Vector3(-21.5, 26, 7), Vector3(4.6, 10.4, 4.6), "wood", Color.WHITE, "arm_l", rot, o)
			_w(boxes, Vector3(-21, 36, 7), Vector3(4.6, 12.4, 4.6), "wood", Color.WHITE, "arm_l", rot, o)
			_w(boxes, Vector3(-21, 16, 7), Vector3(4.6, 12.4, 4.6), "wood", Color.WHITE, "arm_l", rot, o)
			_w(boxes, Vector3(-20, 46, 7), Vector3(4.8, 3.2, 3.6), "wood", Color.WHITE, "arm_l", rot, o)
			_w(boxes, Vector3(-20, 12, 7), Vector3(4.8, 3.2, 3.6), "wood", Color.WHITE, "arm_l", rot, o)
			_w(boxes, Vector3(-19.2, 12, 7), Vector3(1, 37, 1), "flat", cream, "arm_l", rot, o)
			_w(boxes, Vector3(-19.2, 12, 7.55), Vector3(0.6, 37, 0.5), "flat", lit, "arm_l", rot, o)
			_w(boxes, Vector3(-20, 31, 15), Vector3(1.2, 1.2, 14), "wood", Color.WHITE, "arm_l")
			_w(boxes, Vector3(-20, 31, 23), Vector3(1.6, 1.6, 3), "flat", steel, "arm_l")
			_w(boxes, Vector3(-20, 31, 9), Vector3(2.4, 2.4, 3), "flat", Color("e0604f"), "arm_l")
			_b(boxes, Vector3(9, 28, -14), Vector3(6, 18, 5), "wood", Color.WHITE, {}, "body")
			_b(boxes, Vector3(7, 46, -14), Vector3(2, 5, 1.5), "flat", cream, {}, "body")
			_b(boxes, Vector3(9, 47, -14), Vector3(2, 5, 1.5), "flat", Color("e0604f"), {}, "body")
			_b(boxes, Vector3(11, 46, -14), Vector3(2, 5, 1.5), "flat", cream, {}, "body")
		"turtle":
			# 大型木盾：包边 + 盾心高光；红肩甲
			var srot := Vector3(0, deg_to_rad(18.0), deg_to_rad(2.0))
			var so := Vector3(-21, 32, 1)
			_w(boxes, Vector3(-23.5, 33, 1), Vector3(4, 18, 20), "wood", Color.WHITE, "arm_l", srot, so)
			_w(boxes, Vector3(-23.5, 29, 1), Vector3(4, 4, 12), "wood", Color.WHITE, "arm_l", srot, so)
			_w(boxes, Vector3(-23.5, 51, 1), Vector3(4, 4, 12), "wood", Color.WHITE, "arm_l", srot, so)
			_w(boxes, Vector3(-25.4, 37, 1), Vector3(2, 8, 8), "stone", Color(0.74, 0.77, 0.79), "arm_l", srot, so)
			_w(boxes, Vector3(-25.9, 38, 1), Vector3(0.8, 3, 3), "flat", Color("f2f5f7"), "arm_l", srot, so)
			_w(boxes, Vector3(-25.65, 50, 1), Vector3(1.0, 1.6, 19), "cream", Color.WHITE, "arm_l", srot, so)
			_w(boxes, Vector3(-25.65, 30, 1), Vector3(1.0, 1.6, 19), "cream", Color.WHITE, "arm_l", srot, so)
			_w(boxes, Vector3(-25.65, 33, 10.2), Vector3(1.0, 18, 1.2), "cream", Color.WHITE, "arm_l", srot, so)
			_w(boxes, Vector3(-25.65, 33, -8.2), Vector3(1.0, 18, 1.2), "cream", Color.WHITE, "arm_l", srot, so)
			for sx in [-1, 1]:
				_b(boxes, Vector3(21.0 * sx, 53, 0), Vector3(9, 4, 11), "flat", SCARF_RED,
					{}, "arm_l" if sx < 0 else "arm_r")
		"hedgehog":
			# 双持短匕：刃口高光 + 握把遮挡
			_wrap(boxes, Vector3(20, 31, 5), dark, "arm_r")
			_wrap(boxes, Vector3(-20, 31, 5), dark, "arm_l")
			for sx in [-1, 1]:
				var part := "arm_l" if sx < 0 else "arm_r"
				var rot := Vector3(deg_to_rad(14.0), 0, deg_to_rad(-14.0 * sx))
				var o := Vector3(20.0 * sx, 30, 5)
				_w(boxes, Vector3(20.0 * sx, 28, 5), Vector3(3.4, 8, 3.4), "wood", Color.WHITE, part, rot, o)
				_w(boxes, Vector3(20.0 * sx, 36, 5), Vector3(3.4, 13.4, 2.2), "flat", steel, part, rot, o)
				_w(boxes, Vector3(20.0 * sx, 36, 6.2), Vector3(1.1, 13.4, 0.7), "flat", lit, part, rot, o)
				_w(boxes, Vector3(20.0 * sx, 49.4, 6.4), Vector3(2.2, 2.2, 0.8), "glow", Color("fff2c8"), part, rot, o)
				_w(boxes, Vector3(20.0 * sx, 48, 5), Vector3(3.4, 4.4, 2.2), "flat", lit, part, rot, o)
			_b(boxes, Vector3(10, 40, 10.5), Vector3(2, 6, 2), "stone", Color(0.55, 0.5, 0.48))
			_b(boxes, Vector3(13, 42, 10.5), Vector3(2, 6, 2), "stone", Color(0.55, 0.5, 0.48))
			_b(boxes, Vector3(16, 40, 10.5), Vector3(2, 6, 2), "stone", Color(0.55, 0.5, 0.48))
		"redpanda":
			# 火焰长刀：刃口高光 + 发光尖；尾焰不变
			_wrap(boxes, Vector3(20, 31, 5), dark, "arm_r")
			var rot := Vector3(deg_to_rad(10.0), 0, deg_to_rad(-15.0))
			var o := Vector3(20, 30, 5)
			_w(boxes, Vector3(20, 26, 5), Vector3(4, 10, 4), "wood", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 36, 5), Vector3(10, 3, 4), "gold", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 38.5, 5), Vector3(4, 26, 3), "flat", Color("f27a32"), "arm_r", rot, o)
			_w(boxes, Vector3(20, 38.5, 5.8), Vector3(1.5, 22, 1), "flat", Color("ffd08a"), "arm_r", rot, o)
			_w(boxes, Vector3(20, 38.5, 6.2), Vector3(1.0, 26, 0.5), "flat", Color("fff4d8"), "arm_r", rot, o)
			_w(boxes, Vector3(20, 64.5, 5), Vector3(4, 4, 2), "glow", Color(1.0, 0.85, 0.5), "arm_r", rot, o)
			_b(boxes, Vector3(10, 48, -30), Vector3(6, 6, 5), "lava", Color.WHITE, {}, "tail")
			_b(boxes, Vector3(10, 54, -30), Vector3(4, 5, 4), "glow", Color(1.0, 0.85, 0.5), {}, "tail")
		"wolf":
			# 双爪刃：刃尖提亮 + 灰毛披风
			for sx in [-1, 1]:
				var part := "arm_l" if sx < 0 else "arm_r"
				var rot := Vector3(deg_to_rad(-8.0), 0, deg_to_rad(-10.0 * sx))
				var o := Vector3(20.0 * sx, 32, 2)
				_b(boxes, Vector3(20.0 * sx, 31, 4), Vector3(5.5, 3.5, 6), "flat", dark, {}, part)
				_w(boxes, Vector3(20.0 * sx, 30, 1), Vector3(2.5, 10, 2), "flat", steel, part, rot, o)
				_w(boxes, Vector3(20.0 * sx, 31, 4), Vector3(2.5, 11, 2), "flat", steel, part, rot, o)
				_w(boxes, Vector3(20.0 * sx, 30, 7), Vector3(2.5, 10, 2), "flat", steel, part, rot, o)
				_w(boxes, Vector3(20.0 * sx, 40, 1), Vector3(2.2, 1.6, 2), "flat", lit, part, rot, o)
				_w(boxes, Vector3(20.0 * sx, 41, 4), Vector3(2.2, 1.6, 2), "flat", lit, part, rot, o)
				_w(boxes, Vector3(20.0 * sx, 40, 7), Vector3(2.2, 1.6, 2), "flat", lit, part, rot, o)
			_b(boxes, Vector3(0, 36, -13.2), Vector3(26, 16, 2), "fur", Color(0.72, 0.76, 0.82), {}, "body")
			_b(boxes, Vector3(0, 24, -13.8), Vector3(32, 12, 2), "fur", Color(0.80, 0.84, 0.90), {}, "body")
			_b(boxes, Vector3(0, 24, -14.2), Vector3(32, 3, 1.6), "flat", cream, {}, "body")
		"monkey":
			# 金箍长棍：木杆 + 两端金环，握在手掌。
			_wrap(boxes, Vector3(20, 31, 4), dark, "arm_r")
			var rot := Vector3(deg_to_rad(14.0), 0, deg_to_rad(-18.0))
			var o := Vector3(20, 30, 4)
			_w(boxes, Vector3(20, 32, 4), Vector3(3.2, 72, 3.2), "wood", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 68, 4), Vector3(5, 6, 5), "gold", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 24, 4), Vector3(5, 6, 5), "gold", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 36, 4), Vector3(4, 2, 4), "gold", Color.WHITE, "arm_r", rot, o)
		"elephant":
			# 重木槌：粗木柄 + 石箍，适合缓慢重击。
			_wrap(boxes, Vector3(20, 31, 4), dark, "arm_r")
			var rot := Vector3(deg_to_rad(-16.0), 0, deg_to_rad(-6.0))
			var o := Vector3(20, 30, 4)
			_w(boxes, Vector3(20, 22, 4), Vector3(5, 50, 5), "wood", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 66, 4), Vector3(20, 16, 20), "log_side", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 69, 4), Vector3(21, 3, 21), "stone", Color(0.62, 0.63, 0.64), "arm_r", rot, o)
			_w(boxes, Vector3(20, 79, 4), Vector3(21, 3, 21), "stone", Color(0.62, 0.63, 0.64), "arm_r", rot, o)
			_w(boxes, Vector3(20, 81, 4), Vector3(21, 2, 21), "log_side", Color(0.88, 0.83, 0.74), "arm_r", rot, o)
			_w(boxes, Vector3(20, 64, 4), Vector3(7, 2.5, 7), "flat", Color("d8c09a"), "arm_r", rot, o)
		"penguin":
			# 冰晶短杖：顶端雪花 + 发光核心。
			_wrap(boxes, Vector3(20, 31, 5), dark, "arm_r")
			var rot := Vector3(deg_to_rad(8.0), 0, deg_to_rad(-8.0))
			var o := Vector3(20, 30, 5)
			_w(boxes, Vector3(20, 27, 5), Vector3(3.2, 38, 3.2), "wood", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 65, 5), Vector3(12, 3, 3), "ice", Color(0.85, 0.97, 1.0), "arm_r", rot, o)
			_w(boxes, Vector3(20, 68, 5), Vector3(3, 9, 3), "ice", Color(0.85, 0.97, 1.0), "arm_r", rot, o)
			_w(boxes, Vector3(17, 70, 5), Vector3(3, 3, 3), "ice", Color(0.75, 0.93, 1.0), "arm_r", rot, o)
			_w(boxes, Vector3(23, 70, 5), Vector3(3, 3, 3), "ice", Color(0.75, 0.93, 1.0), "arm_r", rot, o)
			_w(boxes, Vector3(20, 66.5, 5.2), Vector3(3, 3, 2), "glow", Color(0.95, 1.0, 1.0), "arm_r", rot, o)
		"sheep":
			# 云朵杖：木杆 + 云团 + 粉心；腰间小铃铛。
			_wrap(boxes, Vector3(20, 31, 5), dark, "arm_r")
			var rot := Vector3(deg_to_rad(6.0), 0, deg_to_rad(-8.0))
			var o := Vector3(20, 30, 5)
			_w(boxes, Vector3(20, 27, 5), Vector3(3.2, 38, 3.2), "wood", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(16, 64, 5), Vector3(10, 7, 7), "cream", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(24, 64, 5), Vector3(10, 7, 7), "cream", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 68, 5), Vector3(12, 7, 8), "cream", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 70, 9.2), Vector3(4, 4, 1.4), "pink", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 70, 9.95), Vector3(2.4, 2.4, 1.0), "glow", Color(1.0, 0.86, 0.92), "arm_r", rot, o)
			_b(boxes, Vector3(-14, 20, 10), Vector3(7, 8, 6), "gold", Color.WHITE, {}, "body")
			_b(boxes, Vector3(-14, 24, 10.8), Vector3(2, 2, 1), "flat", Color("e8d08a"), {}, "body")
		"bat":
			# 双持音波短刃：紫刃 + 亮边，左右各一把。
			_wrap(boxes, Vector3(20, 31, 5), dark, "arm_r")
			_wrap(boxes, Vector3(-20, 31, 5), dark, "arm_l")
			for sx in [-1, 1]:
				var part := "arm_l" if sx < 0 else "arm_r"
				var rot := Vector3(deg_to_rad(12.0), 0, deg_to_rad(-14.0 * sx))
				var o := Vector3(20.0 * sx, 30, 5)
				_w(boxes, Vector3(20.0 * sx, 28, 5), Vector3(3.4, 8, 3.4), "wood", Color.WHITE, part, rot, o)
				_w(boxes, Vector3(20.0 * sx, 36, 5), Vector3(3.4, 15.4, 2.2), "flat", Color("b08ae8"), part, rot, o)
				_w(boxes, Vector3(20.0 * sx, 36, 6.2), Vector3(1.1, 13.4, 0.7), "flat", Color("f0e0ff"), part, rot, o)
				_w(boxes, Vector3(20.0 * sx, 50.5, 5), Vector3(3.4, 4.4, 2.2), "glow", Color(0.9, 0.8, 1.0), part, rot, o)
		"croc":
			# 骨牙大棒：木柄 + 石块 + 三颗牙。
			_wrap(boxes, Vector3(20, 31, 4), dark, "arm_r")
			var rot := Vector3(deg_to_rad(10.0), 0, deg_to_rad(-14.0))
			var o := Vector3(20, 30, 4)
			_w(boxes, Vector3(20, 26, 4), Vector3(5, 12, 5), "wood", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 36, 4), Vector3(4.6, 38, 4.6), "wood", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 58, 4), Vector3(18, 16, 16), "log_side", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 68, 4), Vector3(19, 3, 17), "stone", Color(0.7, 0.72, 0.70), "arm_r", rot, o)
			for k in range(3):
				_w(boxes, Vector3(14 + float(k) * 6, 58, 12), Vector3(3, 5, 3), "flat",
					Color.WHITE, "arm_r", rot, o)
		"giraffe":
			# 树叶长杖：木杆 + 三片叶子 + 黄果。
			_wrap(boxes, Vector3(20, 31, 5), dark, "arm_r")
			var rot := Vector3(deg_to_rad(6.0), 0, deg_to_rad(-8.0))
			var o := Vector3(20, 30, 5)
			_w(boxes, Vector3(20, 28, 5), Vector3(3.2, 52, 3.2), "wood", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(17, 70, 5), Vector3(10, 6, 4), "leaves", Color("9bd968"), "arm_r", rot, o)
			_w(boxes, Vector3(23, 68, 5), Vector3(9, 6, 4), "leaves", Color("7cbf4a"), "arm_r", rot, o)
			_w(boxes, Vector3(20, 78, 5), Vector3(8, 6, 4), "leaves", Color("c8e878"), "arm_r", rot, o)
			_w(boxes, Vector3(20, 74, 7.6), Vector3(3, 3, 1.6), "gold", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 74, 8.4), Vector3(2, 2, 0.9), "glow", Color(1.0, 0.94, 0.66), "arm_r", rot, o)
		"raccoon":
			# 左臂圆盖盾 + 右手短匕。
			_wrap(boxes, Vector3(-20, 31, 5), dark, "arm_l")
			_w(boxes, Vector3(-23, 35, 2), Vector3(4, 22, 22), "wood", Color.WHITE, "arm_l")
			_w(boxes, Vector3(-25, 35, 2), Vector3(1.5, 16, 16), "stone", Color(0.72, 0.74, 0.76), "arm_l")
			_wrap(boxes, Vector3(20, 31, 5), dark, "arm_r")
			var rot := Vector3(deg_to_rad(12.0), 0, deg_to_rad(-14.0))
			var o := Vector3(20, 30, 5)
			_w(boxes, Vector3(20, 28, 5), Vector3(3.4, 8, 3.4), "wood", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 37, 5), Vector3(3.4, 15.4, 2.2), "flat", Color("dfe8f0"), "arm_r", rot, o)
			_w(boxes, Vector3(20, 37, 6.2), Vector3(1.1, 13.4, 0.7), "flat", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 52.5, 6.4), Vector3(2.2, 2.2, 0.8), "glow", Color("fff2c8"), "arm_r", rot, o)
		"koala":
			# 桉树枝：木枝 + 三团叶子。
			_wrap(boxes, Vector3(20, 31, 5), dark, "arm_r")
			var rot := Vector3(deg_to_rad(8.0), 0, deg_to_rad(-8.0))
			var o := Vector3(20, 30, 5)
			_w(boxes, Vector3(20, 28, 5), Vector3(3.2, 46, 3.2), "wood", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(16, 66, 5), Vector3(10, 7, 6), "leaves", Color("8fc45c"), "arm_r", rot, o)
			_w(boxes, Vector3(24, 63, 5), Vector3(9, 7, 6), "leaves", Color("a8d878"), "arm_r", rot, o)
			_w(boxes, Vector3(20, 73, 5), Vector3(8, 7, 6), "leaves", Color("7cbf4a"), "arm_r", rot, o)
			_w(boxes, Vector3(20, 75.2, 8.4), Vector3(2.6, 2.6, 1.0), "glow", Color(0.86, 1.0, 0.66), "arm_r", rot, o)
		"peacock":
			# 羽扇：五根彩色羽毛绕手掌展开。
			_wrap(boxes, Vector3(20, 31, 4), dark, "arm_r")
			var o := Vector3(20, 30, 4)
			var cols: Array = [Color("3FA8A0"), Color("B08AE8"), Color("F2C14E"),
				Color("3FA8A0"), Color("B08AE8")]
			for k in range(5):
				var ang := deg_to_rad(-28.0 + 14.0 * float(k))
				_w(boxes, Vector3(20, 42, 4), Vector3(3, 30, 5), "flat", cols[k],
					"arm_r", Vector3(0, 0, ang), o)
				_w(boxes, Vector3(20, 57, 4), Vector3(4, 5, 6), "flat", Color("F2E8A8"),
					"arm_r", Vector3(0, 0, ang), o)
			_w(boxes, Vector3(20, 27, 4), Vector3(4, 10, 4), "wood", Color.WHITE, "arm_r")
		"crane":
			# 鹤羽杖：珠光核心；云带不变
			_wrap(boxes, Vector3(20, 31, 6), dark, "arm_r")
			var rot := Vector3(deg_to_rad(8.0), 0, deg_to_rad(-8.0))
			var o := Vector3(20, 30, 6)
			_w(boxes, Vector3(20, 26, 6), Vector3(3.2, 44, 3.2), "wood", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(17, 70, 6), Vector3(6, 10, 2), "flat", cream, "arm_r", rot, o)
			_w(boxes, Vector3(20, 72, 6), Vector3(6, 10, 2), "flat", Color("fbfaf2"), "arm_r", rot, o)
			_w(boxes, Vector3(23, 70, 6), Vector3(6, 10, 2), "flat", cream, "arm_r", rot, o)
			_w(boxes, Vector3(20, 82, 6), Vector3(5, 5, 5), "ice", Color(0.85, 0.97, 1.0), "arm_r", rot, o)
			_w(boxes, Vector3(20, 83, 6.2), Vector3(2.4, 2.4, 2), "glow", Color(0.95, 1.0, 1.0), "arm_r", rot, o)
			_b(boxes, Vector3(-10, 40, -12), Vector3(14, 4, 3), "ice", Color(0.75, 0.93, 1.0), {}, "body")
			_b(boxes, Vector3(-15, 34, -11), Vector3(10, 4, 3), "ice", Color(0.80, 0.95, 1.0), {}, "body")
			_b(boxes, Vector3(-15, 28, -11), Vector3(8, 4, 3), "ice", Color(0.85, 0.96, 1.0), {}, "body")
		"qilin":
			# 青玉杖：金环托玉，温和的辅助光源。
			_wrap(boxes, Vector3(20, 31, 5), dark, "arm_r")
			var rot := Vector3(deg_to_rad(7.0), 0, deg_to_rad(-8.0))
			var o := Vector3(20, 30, 5)
			_w(boxes, Vector3(20, 27, 5), Vector3(3.4, 42, 3.4), "wood", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 52, 5), Vector3(9, 3, 9), "gold", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 60, 5), Vector3(10, 10, 10), "flat", Color("63C6B0"), "arm_r", rot, o)
			_w(boxes, Vector3(20, 61, 10.2), Vector3(4, 4, 1.2), "glow", Color("eaffc0"), "arm_r", rot, o)
		"azure_dragon":
			# 青龙三叉戟：长杆 + 三枚水色刃。
			_wrap(boxes, Vector3(20, 31, 5), dark, "arm_r")
			var rot := Vector3(deg_to_rad(5.0), 0, deg_to_rad(-7.0))
			var o := Vector3(20, 30, 5)
			_w(boxes, Vector3(20, 30, 5), Vector3(3.6, 62, 3.6), "wood", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 62, 5), Vector3(16, 3, 4), "gold", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 72, 5), Vector3(4, 22, 3), "flat", Color("7CF2E0"), "arm_r", rot, o)
			_w(boxes, Vector3(14, 66, 5), Vector3(4, 16, 3), "flat", Color("7CF2E0"), "arm_r", rot, o)
			_w(boxes, Vector3(24.5, 66, 5), Vector3(4, 16, 3), "flat", Color("7CF2E0"), "arm_r", rot, o)
		"white_tiger":
			# 白虎双爪刃：短而锋利，贴合刺客轮廓。
			for sx in [-1, 1]:
				var part := "arm_l" if sx < 0 else "arm_r"
				_wrap(boxes, Vector3(20.0 * sx, 31, 5), dark, part)
				var rot2 := Vector3(deg_to_rad(10.0), 0, deg_to_rad(-12.0 * sx))
				var o2 := Vector3(20.0 * sx, 30, 5)
				_w(boxes, Vector3(20.0 * sx, 36, 5), Vector3(3, 18, 2.4), "flat", Color("dfe8f0"), part, rot2, o2)
				_w(boxes, Vector3(20.0 * sx, 37, 6.3), Vector3(1.2, 16, 0.8), "flat", Color("ffffff"), part, rot2, o2)
				_w(boxes, Vector3(20.0 * sx, 47, 5), Vector3(4, 4, 3), "gold", Color.WHITE, part, rot2, o2)
		"vermilion_bird":
			# 朱雀火扇：五根渐变火羽。
			_wrap(boxes, Vector3(20, 31, 5), dark, "arm_r")
			var o3 := Vector3(20, 30, 5)
			var cols2: Array = [Color("E85C4A"), Color("FF7A4F"), Color("FFB15A"),
				Color("FF7A4F"), Color("E85C4A")]
			for k in range(5):
				var ang := deg_to_rad(-30.0 + 15.0 * float(k))
				_w(boxes, Vector3(20, 43, 5), Vector3(3, 32, 5), "flat", cols2[k],
					"arm_r", Vector3(0, 0, ang), o3)
				_w(boxes, Vector3(20, 60, 5), Vector3(4, 6, 6), "glow", Color("ffd27a"),
					"arm_r", Vector3(0, 0, ang), o3)
			_w(boxes, Vector3(20, 28, 5), Vector3(4, 10, 4), "wood", Color.WHITE, "arm_r")
		"black_tortoise":
			# 玄武巨盾：玄石盾面 + 金色甲纹。
			_wrap(boxes, Vector3(-20, 31, 4), dark, "arm_l")
			var srot := Vector3(0, deg_to_rad(16.0), deg_to_rad(2.0))
			var so := Vector3(-21, 32, 3)
			_w(boxes, Vector3(-24, 35, 3), Vector3(5, 30, 26), "stone", Color("46556B"), "arm_l", srot, so)
			_w(boxes, Vector3(-26.8, 35, 3), Vector3(1.4, 20, 16), "flat", Color("F2C14E"), "arm_l", srot, so)
			_w(boxes, Vector3(-27.6, 35, 3), Vector3(0.8, 10, 8), "flat", Color("D8D3B8"), "arm_l", srot, so)
			_w(boxes, Vector3(20, 32, 4), Vector3(5, 16, 5), "stone", Color("46556B"), "arm_r")
			_w(boxes, Vector3(20, 42, 4), Vector3(9, 5, 9), "gold", Color.WHITE, "arm_r")
		"dolphin":
			# 潮汐号角：金螺壳 + 浪花环；左腕小水盾。
			_wrap(boxes, Vector3(20, 31, 5), dark, "arm_r")
			var rot := Vector3(deg_to_rad(10.0), 0, deg_to_rad(-8.0))
			var o := Vector3(20, 30, 5)
			_w(boxes, Vector3(20, 26, 5), Vector3(3.4, 30, 3.4), "cream", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 56, 5), Vector3(9, 6, 7), "gold", Color("F2D88A"), "arm_r", rot, o)
			_w(boxes, Vector3(20, 61, 5), Vector3(6, 5, 5), "gold", Color("E8C878"), "arm_r", rot, o)
			_w(boxes, Vector3(20, 64.5, 5), Vector3(3.5, 3, 3.5), "gold", Color("FFFAE0"), "arm_r", rot, o)
			_w(boxes, Vector3(20, 58, 5.6), Vector3(1.2, 4, 1.2), "flat", Color("BFA050"), "arm_r", rot, o)
			_w(boxes, Vector3(-24, 32, 2), Vector3(3.6, 9, 14), "ice", Color(0.85, 0.97, 1.0), "arm_l")
			_w(boxes, Vector3(-24.8, 34, 2), Vector3(1.2, 4, 10), "flat", Color(0.96, 1.0, 1.0), "arm_l")
		"sloth":
			# 树墩盾：圆木纹盾面 + 苔藓边；爪节护手。
			_wrap(boxes, Vector3(-20, 31, 4), dark, "arm_l")
			var srot := Vector3(0, deg_to_rad(18.0), deg_to_rad(3.0))
			var so := Vector3(-21, 32, 3)
			_w(boxes, Vector3(-24, 34, 3), Vector3(5, 24, 24), "log_side", Color(0.86, 0.79, 0.66), "arm_l", srot, so)
			_w(boxes, Vector3(-26.6, 34, 3), Vector3(1.0, 16, 16), "wood", Color(0.93, 0.87, 0.72), "arm_l", srot, so)
			_w(boxes, Vector3(-27.3, 34, 3), Vector3(0.6, 8, 8), "wood", Color(0.80, 0.70, 0.52), "arm_l", srot, so)
			_w(boxes, Vector3(-24.6, 46, 3), Vector3(1.6, 3, 12), "leaves", Color("7cbf4a"), "arm_l", srot, so)
			_w(boxes, Vector3(-24.2, 24, 3), Vector3(2.4, 4, 10), "leaves", Color("8fc45c"), "arm_l", srot, so)
			for sx in [-1, 1]:
				_w(boxes, Vector3(20.0 * sx, 27, 4), Vector3(7, 3, 7), "flat", cream, "arm_r" if sx > 0 else "arm_l")
		"octopus":
			# 墨笔法杖：木杆 + 紫毫笔头 + 墨滴。
			_wrap(boxes, Vector3(20, 31, 5), dark, "arm_r")
			var rot := Vector3(deg_to_rad(8.0), 0, deg_to_rad(-8.0))
			var o := Vector3(20, 30, 5)
			_w(boxes, Vector3(20, 26, 5), Vector3(3.2, 42, 3.2), "wood", Color.WHITE, "arm_r", rot, o)
			_w(boxes, Vector3(20, 66, 5), Vector3(8, 5, 6), "gold", Color("D8B45A"), "arm_r", rot, o)
			_w(boxes, Vector3(20, 72, 5), Vector3(6, 8, 5), "flat", Color("7A3A5E"), "arm_r", rot, o)
			_w(boxes, Vector3(20, 77.5, 5), Vector3(3, 4, 3), "flat", Color("4A2038"), "arm_r", rot, o)
			_w(boxes, Vector3(20, 80, 5.4), Vector3(1.6, 2, 1.6), "glow", Color("E8A0B8"), "arm_r", rot, o)
		"spider":
			# 双丝刃：两把短匕 + 红纹握把。
			for sx in [-1, 1]:
				var part := "arm_r" if sx > 0 else "arm_l"
				_wrap(boxes, Vector3(20.0 * sx, 31, 5), dark, part)
				var rot := Vector3(deg_to_rad(6.0), 0, deg_to_rad(-10.0 * float(sx)))
				var o := Vector3(20.0 * sx, 30, 5)
				_w(boxes, Vector3(20.0 * sx, 26, 5), Vector3(3.2, 9, 3.2), "wood", Color.WHITE, part, rot, o)
				_w(boxes, Vector3(20.0 * sx, 35, 5), Vector3(7, 2, 4), "flat", Color("E86A6A"), part, rot, o)
				_w(boxes, Vector3(20.0 * sx, 37, 5), Vector3(2.6, 18, 1.8), "flat", Color("dfe8f0"), part, rot, o)
				_w(boxes, Vector3(20.0 * sx, 45, 5.8), Vector3(1.0, 6, 0.8), "flat", Color("f8fbff"), part, rot, o)
		"eagle":
			# 长弓：弓臂 + 弓弦 + 金色羽饰。
			_wrap(boxes, Vector3(-20, 31, 7), dark, "arm_l")
			var rot := Vector3(deg_to_rad(6.0), 0, deg_to_rad(-6.0))
			var o := Vector3(-20, 30, 7)
			_w(boxes, Vector3(-21.5, 26, 7), Vector3(4.6, 10.4, 4.6), "wood", Color.WHITE, "arm_l", rot, o)
			_w(boxes, Vector3(-21, 36, 7), Vector3(4.6, 12.4, 4.6), "wood", Color.WHITE, "arm_l", rot, o)
			_w(boxes, Vector3(-21, 16, 7), Vector3(4.6, 12.4, 4.6), "wood", Color.WHITE, "arm_l", rot, o)
			_w(boxes, Vector3(-20, 46, 7), Vector3(4.8, 3.2, 3.6), "wood", Color.WHITE, "arm_l", rot, o)
			_w(boxes, Vector3(-20, 12, 7), Vector3(4.8, 3.2, 3.6), "wood", Color.WHITE, "arm_l", rot, o)
			_w(boxes, Vector3(-19.2, 12, 7), Vector3(1, 37, 1), "flat", cream, "arm_l", rot, o)
			_w(boxes, Vector3(-20, 29, 6.2), Vector3(4, 5, 2), "gold", Color("F2C14E"), "arm_l", rot, o)
			_w(boxes, Vector3(-20, 47, 6.2), Vector3(3, 4, 2), "gold", Color("D9A62E"), "arm_l", rot, o)
			_w(boxes, Vector3(-20, 11.4, 6.2), Vector3(3, 4, 2), "gold", Color("D9A62E"), "arm_l", rot, o)
			_w(boxes, Vector3(-20, 31, 15), Vector3(1.2, 1.2, 14), "wood", Color.WHITE, "arm_l")


# 人形骨架：腿 / 鞋 / 躯干 / 腰带 / 手臂 / 手套 / 头 / 眼高光 / 腮红 / 嘴
static func _humanoid_base(boxes: Array, fur: Color, cream: Color, dark: Color, accent: Color,
		pants := "navy", with_head := true) -> void:
	for sx in [-1, 1]:
		# 裤子默认 navy，由 heroes.json 的 pants 字段按角色覆盖；鞋统一深色。
		_b(boxes, Vector3(8.0 * sx, 0, 0), Vector3(13, 26, 13), pants, Color.WHITE)
		_b(boxes, Vector3(8.0 * sx, 0, 1), Vector3(14, 7, 14), "flat", SHOE)
		_b(boxes, Vector3(20.0 * sx, 28, 0), Vector3(10, 24, 10), "fur", fur)
		_b(boxes, Vector3(20.0 * sx, 28, 0), Vector3(11, 7, 11), "flat", dark)
	_b(boxes, Vector3(0, 26, 0), Vector3(30, 26, 20), "fur", fur)
	_b(boxes, Vector3(0, 26, 0), Vector3(31, 5, 21), pants, Color(0.84, 0.84, 0.84))
	if with_head:
		# 脖子：躯干顶（y52）到头底（y56）之间必须有实体，否则首页详情 3D 展示台
		# 近距离会从头身之间透出背景。顶端 58 藏进头里，头部左右摆动也不露缝。
		_b(boxes, Vector3(0, 50, 0), Vector3(14, 8, 12), "fur", fur)
		_b(boxes, Vector3(0, 56, 0), Vector3(26, 22, 24), "fur", fur)
		_b(boxes, Vector3(0, 58, 12.6), Vector3(18, 10, 2), "flat", cream)
		for sx in [-1, 1]:
			_b(boxes, Vector3(5.5 * sx, 68, 12.7), Vector3(4, 4, 2), "flat", dark)
			# 眼高光：每只眼上内侧 1 颗白点（贴在眼睛最前面）
			_b(boxes, Vector3(6.4 * sx, 70.2, 14.75), Vector3(1.6, 1.6, 0.6), "flat", Color.WHITE)
			# 腮红：两颊的粉色小块（贴着头皮正面，避开嘴部）
			_b(boxes, Vector3(10.8 * sx, 62.6, 12.1), Vector3(3.6, 2.2, 0.8), "blush", Color.WHITE)
		_b(boxes, Vector3(0, 61, 14.75), Vector3(6, 2, 0.6), "flat", dark)


static func swarm_bees(atlas: PixelAtlas) -> ArrayMesh:
	# 4.54 万蜂风暴：V 字队形的一队迷你蜜蜂，合并成一个网格整队飞（1 次 draw call）。
	var boxes: Array = []
	var body := Color("F2C14E")
	var dark := Color("3A2A18")
	var wing := Color("FFF6DC")
	var slots := [
		Vector3(0, 0, 44),
		Vector3(14, 4, 20), Vector3(-14, 4, 20),
		Vector3(0, 8, 24),
		Vector3(27, 0, -8), Vector3(-27, 0, -8),
		Vector3(13, 6, -4), Vector3(-13, 6, -4),
		Vector3(0, 2, 0),
	]
	for sl in slots:
		var bp: Vector3 = sl + Vector3(0, 30, 0)
		_b(boxes, bp, Vector3(5, 3.5, 7), "flat", body)
		_b(boxes, bp + Vector3(0, 0.6, -1.6), Vector3(5.4, 1.2, 1.6), "flat", dark)
		_b(boxes, bp + Vector3(0, 0.4, 1.8), Vector3(5.4, 1.2, 1.2), "flat", dark)
		_b(boxes, bp + Vector3(0, 0.3, 4.0), Vector3(3.4, 3, 3), "flat", dark)
		_b(boxes, bp + Vector3(2.8, 2.8, -0.5), Vector3(3, 0.6, 4), "flat", wing)
		_b(boxes, bp + Vector3(-2.8, 2.8, -0.5), Vector3(3, 0.6, 4), "flat", wing)
	return VoxelModel.mesh(atlas, boxes)


static func wave_wall(atlas: PixelAtlas, variant: int = 0) -> ArrayMesh:
	# 巨浪推进（4.71）：一道向前行进的浪墙，合并成单网格（1 次 draw call）。
	var boxes: Array = []
	var water := Color("7FD8F0")
	var deep := Color("4FA8C8")
	var foam := Color("EAF9FF")
	for i in range(9):
		var x := -80.0 + float(i) * 20.0
		var h := 26.0 + float((i * 7 + variant * 3) % 3) * 8.0
		_b(boxes, Vector3(x, 2, 0), Vector3(22, h, 14), "water", water)
		_b(boxes, Vector3(x, 2 + h - 3, 0), Vector3(20, 6, 12), "water", deep)
		# 浪花顶：错落的小团白沫
		_b(boxes, Vector3(x + 3, 2 + h + 2, 2), Vector3(14, 5, 8), "cream", foam)
		_b(boxes, Vector3(x - 4, 2 + h + 6, -2), Vector3(8, 3, 5), "cream", foam)
	# 底部白浪带
	_b(boxes, Vector3(0, 0, 0), Vector3(202, 3, 18), "cream", Color(0.94, 0.99, 1.0))
	return VoxelModel.mesh(atlas, boxes)


static func jungle_monster(atlas: PixelAtlas, kind: String) -> ArrayMesh:
	var boxes: Array = []
	if kind == "crab":
		# 河蟹：亮橙红甲壳 + 奶油吻部 + 眼高光。
		_b(boxes, Vector3(0, 4, 0), Vector3(32, 18, 28), "stone", Color("e07850"))
		_b(boxes, Vector3(0, 8, 0), Vector3(24, 12, 22), "flat", Color("f59a70"))
		for sx in [-1, 1]:
			_b(boxes, Vector3(20 * sx, 8, 4), Vector3(12, 8, 8), "stone", Color("c9653f"))
			_b(boxes, Vector3(10 * sx, 20, 12), Vector3(5, 5, 5), "flat", Color("1c1b1a"))
			_b(boxes, Vector3(10 * sx + 1.2, 23.0, 14.0), Vector3(1.8, 1.8, 1.2), "flat", Color.WHITE)
		_b(boxes, Vector3(0, 4, 15), Vector3(8, 3, 4), "flat", Color("f5d08a"))
	elif kind == "wolf":
		# 灰狼：亮灰身体 + 奶油吻部 + 眼高光。
		_b(boxes, Vector3(0, 8, 0), Vector3(24, 20, 42), "fur", Color("a8b2be"))
		_b(boxes, Vector3(0, 22, 18), Vector3(18, 16, 16), "fur", Color("bcc4ce"))
		_b(boxes, Vector3(0, 25, 27), Vector3(10, 8, 8), "flat", Color("e8edf3"))
		_b(boxes, Vector3(0, 28, 30), Vector3(4, 3, 3), "flat", Color("1c1b1a"))
		for sx in [-1, 1]:
			_b(boxes, Vector3(6 * sx, 32, 18), Vector3(5, 8, 5), "fur", Color("6b7685"))
			_b(boxes, Vector3(6 * sx, 0, 12), Vector3(5, 10, 5), "fur", Color("6b7685"))
			_b(boxes, Vector3(6 * sx, 0, -12), Vector3(5, 10, 5), "fur", Color("6b7685"))
			_b(boxes, Vector3(5.0 * sx, 26, 30), Vector3(3, 3, 2), "flat", Color("1c1b1a"))
			_b(boxes, Vector3(5.8 * sx, 27.4, 31.0), Vector3(1.4, 1.4, 0.6), "flat", Color.WHITE)
		_b(boxes, Vector3(0, 18, -22), Vector3(8, 8, 16), "fur", Color("8a94a2"))
	else:
		# 野猪：暖棕身体 + 奶油吻部 + 眼高光。
		_b(boxes, Vector3(0, 4, 0), Vector3(36, 22, 30), "fur", Color("b08050"))
		_b(boxes, Vector3(0, 20, 13), Vector3(18, 16, 14), "fur", Color("c08f60"))
		_b(boxes, Vector3(0, 22, 22), Vector3(10, 7, 6), "flat", Color("e8c69a"))
		_b(boxes, Vector3(0, 24, 25), Vector3(4, 3, 3), "flat", Color("1c1b1a"))
		for sx in [-1, 1]:
			_b(boxes, Vector3(6 * sx, 24, 20), Vector3(4, 4, 4), "flat", Color("1c1b1a"))
			_b(boxes, Vector3(6 * sx + 1.0, 27.0, 22.0), Vector3(1.6, 1.6, 0.6), "flat", Color.WHITE)
			_b(boxes, Vector3(12 * sx, 5, 8), Vector3(8, 3, 3), "flat", Color("f5eedc"))
			_b(boxes, Vector3(7 * sx, 0, 12), Vector3(5, 8, 5), "fur", Color("8a5a3a"))
			_b(boxes, Vector3(7 * sx, 0, -12), Vector3(5, 8, 5), "fur", Color("8a5a3a"))
		_b(boxes, Vector3(0, 20, -16), Vector3(5, 5, 8), "fur", Color("8a5a3a"))
	return VoxelModel.mesh(atlas, boxes)


static func river_boss(atlas: PixelAtlas, kind: String) -> ArrayMesh:
	# 5v5 上下河道中立灵兽（4.44 美感重塑）。
	# 潮汐玄龟：三层穹顶壳 + 金甲纹 + 龙龟头（下颚/眉骨/金须/双角）+ 白爪尖。
	# 烈焰锦鲤：纺锤三段身 + 白肚 + 立背鳍 + V 形分叉火尾 + 金鳞金须。
	var boxes: Array = []
	if kind == "flame":
		var body := Color("E85C4A")
		var body_dark := Color("C24434")
		var fin := Color("FF9A5A")
		var fin_dark := Color("E06A3A")
		var gold := Color("F2C14E")
		# 纺锤躯干三段：胸（最宽）→ 腰 → 尾柄（收窄）+ 白肚纵条。
		_b(boxes, Vector3(0, 20, 12), Vector3(34, 30, 26), "flat", body)
		_b(boxes, Vector3(0, 20, -10), Vector3(26, 24, 20), "flat", body)
		_b(boxes, Vector3(0, 15, -26), Vector3(16, 14, 14), "flat", body_dark)
		_b(boxes, Vector3(0, 14, 6), Vector3(20, 6, 30), "cream", Color("FFE8C8"))
		# 宽圆头 + 凸圆嘴 + 大眼高光 + 金须。
		_b(boxes, Vector3(0, 26, 30), Vector3(26, 22, 18), "flat", fin)
		_b(boxes, Vector3(0, 22, 41), Vector3(12, 9, 7), "flat", Color("FFD27A"))
		for sx in [-1, 1]:
			_b(boxes, Vector3(8.0 * sx, 33, 36), Vector3(6, 6, 4), "flat", Color("2A2420"))
			_b(boxes, Vector3(8.6 * sx, 34.4, 38.4), Vector3(2, 2, 1), "glow", Color.WHITE)
			_b(boxes, Vector3(12.0 * sx, 22, 39), Vector3(1.6, 9, 1.6), "gold", Color.WHITE)
		# 立背鳍三片渐小 + 金鳍尖。
		_b(boxes, Vector3(0, 42, 8), Vector3(4, 12, 10), "flat", fin_dark)
		_b(boxes, Vector3(0, 38, -4), Vector3(3.5, 10, 9), "flat", fin_dark)
		_b(boxes, Vector3(0, 34, -15), Vector3(3, 8, 8), "flat", fin_dark)
		for p in [Vector3(0, 53, 8), Vector3(0, 47.5, -4), Vector3(0, 41.5, -15)]:
			_b(boxes, p, Vector3(2, 2, 6), "gold", Color.WHITE)
		# 胸鳍两段下压 + 腹鳍小片。
		for sx in [-1, 1]:
			_b(boxes, Vector3(19.0 * sx, 14, 18), Vector3(17, 4, 12), "flat", fin_dark)
			_b(boxes, Vector3(26.0 * sx, 10, 14), Vector3(8, 3, 9), "flat", fin)
			_b(boxes, Vector3(9.0 * sx, 8, -8), Vector3(8, 3, 6), "flat", fin_dark)
		# V 形分叉尾：上尾叶（橙→红→金尖）与下尾叶（深橙），中间火焰尾核。
		_b(boxes, Vector3(0, 26, -38), Vector3(10, 9, 10), "flat", fin)
		_b(boxes, Vector3(0, 32, -46), Vector3(8, 8, 9), "flat", body)
		_b(boxes, Vector3(0, 37.5, -53), Vector3(6, 7, 8), "flat", gold)
		_b(boxes, Vector3(0, 12, -38), Vector3(8, 7, 8), "flat", fin)
		_b(boxes, Vector3(0, 8, -45), Vector3(6, 6, 7), "flat", fin_dark)
		_b(boxes, Vector3(0, 21, -46), Vector3(10, 12, 8), "glow", Color("FF7A4F"))
		_b(boxes, Vector3(0, 23, -51), Vector3(6, 8, 6), "glow", Color("FFD27A"))
		# 身侧金鳞点。
		for sx in [-1, 1]:
			_b(boxes, Vector3(17.5 * sx, 28, 14), Vector3(2, 2, 2), "flat", gold)
			_b(boxes, Vector3(17.5 * sx, 24, 5), Vector3(2, 2, 2), "flat", gold)
			_b(boxes, Vector3(13.5 * sx, 26, -12), Vector3(2, 2, 2), "flat", gold)
	else:
		var shell := Color("3E8E8A")
		var shell_deep := Color("2F6F6C")
		var shell_light := Color("54A8A2")
		var shell_bright := Color("6EC0B8")
		var skin := Color("7FE6D8")
		var gold := Color("F2C14E")
		# 三层穹顶壳：裙边（最宽深青）→ 壳身 → 壳顶 → 顶心小穹。
		_b(boxes, Vector3(0, 14, -5), Vector3(64, 10, 54), "stone", shell_deep)
		_b(boxes, Vector3(0, 20, -5), Vector3(56, 20, 46), "stone", shell)
		_b(boxes, Vector3(0, 38, -5), Vector3(44, 12, 36), "stone", shell_light)
		_b(boxes, Vector3(0, 48, -5), Vector3(26, 8, 20), "stone", shell_bright)
		# 金甲纹：顶心"+"纹与壳顶外圈金线，组成俯视可读的龟甲格；中央金核。
		_b(boxes, Vector3(0, 56, -5), Vector3(28, 1.6, 3), "gold", Color.WHITE)
		for gx in [-9.0, 0.0, 9.0]:
			_b(boxes, Vector3(gx, 56, -5), Vector3(3, 1.6, 16), "gold", Color.WHITE)
		for sx in [-1, 1]:
			_b(boxes, Vector3(16.0 * sx, 40, 5), Vector3(12, 1.6, 3), "gold", Color.WHITE)
			_b(boxes, Vector3(16.0 * sx, 40, -15), Vector3(12, 1.6, 3), "gold", Color.WHITE)
		_b(boxes, Vector3(0, 50, -5), Vector3(10, 6, 8), "gold", Color.WHITE)
		# 潮汐水光核：壳顶后缘的发光水珠。
		_b(boxes, Vector3(0, 56, -18), Vector3(6, 5, 6), "glow", Color("9FF0E4"))
		# 尾部壳板：深青背板 + 金环 + 发光核。
		_b(boxes, Vector3(0, 24, -33), Vector3(24, 16, 3), "flat", shell_deep)
		_b(boxes, Vector3(0, 28, -34.5), Vector3(12, 8, 1), "flat", gold)
		_b(boxes, Vector3(0, 28, -35.3), Vector3(4, 4, 0.8), "flat", skin)
		# 龙龟头：宽头 + 吻部/下颚 + 眉骨 + 眼高光 + 金须 + 额角/后角双角。
		_b(boxes, Vector3(0, 26, 32), Vector3(32, 24, 24), "flat", skin)
		_b(boxes, Vector3(0, 20, 44), Vector3(22, 8, 10), "cream", Color("E8F4D8"))
		_b(boxes, Vector3(0, 16, 40), Vector3(18, 5, 8), "cream", Color("D8E8C8"))
		for sx in [-1, 1]:
			_b(boxes, Vector3(9.0 * sx, 34, 42), Vector3(6, 6, 4), "flat", Color("2A2420"))
			_b(boxes, Vector3(9.6 * sx, 35.6, 44.2), Vector3(2, 2, 1), "glow", Color.WHITE)
			_b(boxes, Vector3(9.0 * sx, 38.5, 41), Vector3(8, 3, 3), "flat", shell_deep)
			_b(boxes, Vector3(13.0 * sx, 22, 42), Vector3(1.6, 10, 1.6), "gold", Color.WHITE)
			_b(boxes, Vector3(6.5 * sx, 47, 30), Vector3(5, 11, 5), "gold", Color.WHITE)
			_b(boxes, Vector3(11.0 * sx, 44, 22), Vector3(4, 8, 4), "gold", Color("D8A63A"))
		# 四肢：前腿加三枚白爪尖，后腿收小。
		for sx in [-1, 1]:
			_b(boxes, Vector3(24.0 * sx, 6, 20), Vector3(22, 9, 18), "flat", skin)
			_b(boxes, Vector3(19.0 * sx, 4, -18), Vector3(17, 8, 15), "flat", shell)
			for k in range(3):
				_b(boxes, Vector3((17.0 + float(k) * 7.0) * sx, 2, 31), Vector3(3, 3, 5),
					"flat", Color("F0F4E8"))
		# 尾：皮肤尾 + 金环 + 金尾尖。
		_b(boxes, Vector3(0, 10, -36), Vector3(10, 9, 14), "flat", skin)
		_b(boxes, Vector3(0, 13.5, -40), Vector3(11, 3, 3), "gold", Color.WHITE)
		_b(boxes, Vector3(0, 8, -46), Vector3(6, 6, 8), "flat", gold)
	return VoxelModel.mesh(atlas, boxes)


static func support_minion(atlas: PixelAtlas, team_color: Color, team := 0) -> ArrayMesh:
	# 叶灵：推塔奖励的漂浮辅助兵；约 56 高，大圆头/叶芽帽/叶翼/发光短杖/小挎包。
	# 红蓝参考小兵做区分：蓝方嫩绿叶芽 + 双叶翼；红方秋叶橙红 + 单尖芽 + 刺叶翼。
	var boxes: Array = []
	var red := team == 1
	var leaf := Color("e8a24a") if red else Color("a8d878")
	var leaf_dark := Color("c06a2e") if red else Color("7cbf4a")
	var leaf_light := Color("f4c878") if red else Color("c8e878")
	var glow_c := Color("ffd9a0") if red else Color("eaffc0")
	var wood := Color("8a5a3b")
	# 漂浮尾光
	_b(boxes, Vector3(0, 6, 0), Vector3(10, 3, 10), "glow", glow_c)
	_b(boxes, Vector3(0, 9, 0), Vector3(6, 3, 6), "glow", Color("d8ffb0"))
	# 小袍 + 队伍色围巾/披风
	_b(boxes, Vector3(0, 14, 0), Vector3(16, 14, 14), "cream", Color.WHITE)
	# 叶绿小袍前襟 + 金腰带，避免正面只剩一块白
	_b(boxes, Vector3(0, 15, 7.4), Vector3(14, 12, 1.4), "leaves", leaf)
	_b(boxes, Vector3(0, 16, 8.2), Vector3(14, 2, 0.8), "gold", Color.WHITE)
	_b(boxes, Vector3(0, 20, 8.7), Vector3(2.4, 2.4, 0.8), "gold", Color.WHITE)
	_b(boxes, Vector3(0, 26, 0), Vector3(20, 5, 17), "flat", team_color)
	_b(boxes, Vector3(0, 19, 8.2), Vector3(6, 10, 1.4), "flat", team_color)
	# 小手
	for sx in [-1, 1]:
		_b(boxes, Vector3(9.0 * sx, 20, 0), Vector3(4, 9, 4), "cream", Color.WHITE)
	# 大圆头 + 眼睛/高光/腮红/嘴
	_b(boxes, Vector3(0, 30, 0), Vector3(22, 20, 20), "cream", Color.WHITE)
	for sx in [-1, 1]:
		_b(boxes, Vector3(5.2 * sx, 38, 10.2), Vector3(4, 5, 1), "flat", Color("2a2420"))
		_b(boxes, Vector3(6.0 * sx, 40.4, 10.9), Vector3(1.5, 1.5, 0.6), "flat", Color.WHITE)
		_b(boxes, Vector3(8.0 * sx, 34.5, 9.9), Vector3(3.5, 2.2, 0.8), "blush", Color.WHITE)
	_b(boxes, Vector3(0, 33.2, 10.6), Vector3(5, 1.8, 0.6), "flat", Color("6a4a3a"))
	# 叶芽帽：蓝方双叶芽，红方单尖芽 + 两侧短刺叶
	_b(boxes, Vector3(0, 49, 0), Vector3(4, 5, 4), "leaves", leaf_dark)
	_b(boxes, Vector3(0, 53, 0), Vector3(12, 3, 8), "leaves", leaf)
	if red:
		_b(boxes, Vector3(0, 55.5, 0), Vector3(4, 4, 4), "leaves", leaf_light)
		_b(boxes, Vector3(6.5, 52, 0), Vector3(6, 1.6, 3), "leaves", leaf_dark)
		_b(boxes, Vector3(-6.5, 52, 0), Vector3(6, 1.6, 3), "leaves", leaf_dark)
	else:
		_b(boxes, Vector3(6, 54, 0), Vector3(5, 2, 4), "leaves", leaf_light)
		_b(boxes, Vector3(-6, 53, 0), Vector3(4, 2, 3), "leaves", leaf_dark)
	# 叶翼：红方更尖、多一小段刺叶
	for sx in [-1, 1]:
		_b(boxes, Vector3(12.5 * sx, 31, -4), Vector3(2, 12, 10), "leaves", leaf)
		if red:
			_b(boxes, Vector3(14.0 * sx, 37, -5), Vector3(1.2, 7, 5), "leaves", leaf_dark)
			_b(boxes, Vector3(13.0 * sx, 26, -4), Vector3(1.2, 5, 4), "leaves", leaf_light)
		else:
			_b(boxes, Vector3(13.5 * sx, 34, -5), Vector3(1.2, 6, 6), "leaves", leaf_light)
	# 小挎包
	_b(boxes, Vector3(-9, 16, 8), Vector3(6, 7, 4), "wood", wood)
	_b(boxes, Vector3(-9, 18, 10.2), Vector3(2, 2, 1), "gold", Color.WHITE)
	# 发光短杖（右手）
	_b(boxes, Vector3(12, 15, 7), Vector3(2, 20, 2), "wood", wood)
	_b(boxes, Vector3(12, 35, 7), Vector3(8, 2, 8), "gold", Color.WHITE)
	_b(boxes, Vector3(12, 37, 7), Vector3(6, 6, 6), "glow", glow_c)
	_b(boxes, Vector3(12, 38.5, 8.2), Vector3(2.2, 2.2, 1.2), "glow", Color.WHITE)
	return VoxelModel.mesh(atlas, boxes)


static func minion(atlas: PixelAtlas, color: Color, radius: float, team: int) -> ArrayMesh:
	# 蓝方：圆润小果冻 + 头顶嫩芽；红方：高瘦尖刺怪 + 怒脸。
	var boxes: Array = []
	var tint := _lighter(color, 0.06)
	if team == 1:
		var body := radius * 1.9
		var bh := radius * 2.15
		var warm := Color("6a4a3a")
		_b(boxes, Vector3(0, 2, 0), Vector3(body, bh, body), "flat", tint, {"front": "face_angry"})
		_b(boxes, Vector3(0, 0, 0), Vector3(body * 0.9, 3, body * 0.9), "flat", _darker(color, 0.72))
		for i in range(3):
			var sx := float(i - 1) * radius * 0.62
			var sh := 10.0 + float(i % 2) * 6.0
			_b(boxes, Vector3(sx, bh + 2.0, 0), Vector3(8, sh, 8), "stone", warm)
			_b(boxes, Vector3(sx, bh + 2.0 + sh, 0), Vector3(6, 4, 6), "glow", Color("ffb36b"))
		for sx in [-1, 1]:
			_b(boxes, Vector3(sx * radius * 1.08, 8.0, 0), Vector3(6, radius * 0.9, radius * 1.25),
				"stone", warm)
		# 双爪 + 脚
		for sx in [-1, 1]:
			_b(boxes, Vector3(sx * body * 0.62, 12, 2), Vector3(7, 14, 7), "flat", _darker(tint, 0.82))
			_b(boxes, Vector3(sx * body * 0.66, 9, 5), Vector3(8, 4, 8), "stone", warm)
			_b(boxes, Vector3(sx * body * 0.30, 0, body * 0.24), Vector3(9, 4, 9), "stone", warm)
		# 背部尖刺 + 胸口熔岩核心
		for i in range(3):
			_b(boxes, Vector3(float(i - 1) * 9.0, 18.0 + float(i % 2) * 8.0, -body * 0.55),
				Vector3(7, 12, 7), "stone", warm)
		_b(boxes, Vector3(0, 9, body * 0.5 + 0.8), Vector3(9, 8, 2), "glow", Color("ff9a4a"))
	else:
		var body := radius * 1.85
		_b(boxes, Vector3(0, 2, 0), Vector3(body, body, body), "flat", tint, {"front": "face_slime"})
		_b(boxes, Vector3(0, 0, 0), Vector3(body * 0.86, 3, body * 0.86), "flat", _darker(color, 0.8))
		_b(boxes, Vector3(0, body + 2.0, 0), Vector3(5, 10, 5), "log_side", Color("6fae4a"))
		_b(boxes, Vector3(0, body + 12.0, 0), Vector3(15, 6, 9), "leaves", Color("7fcf5a"))
		# 小手臂 + 白手套
		for sx in [-1, 1]:
			_b(boxes, Vector3(sx * body * 0.60, 10, 1), Vector3(6, 12, 6), "flat", _darker(tint, 0.92))
			_b(boxes, Vector3(sx * body * 0.60, 8, 3), Vector3(7, 4, 7), "flat", Color(0.96, 0.99, 1.0))
			_b(boxes, Vector3(sx * body * 0.30, 0, body * 0.22), Vector3(9, 4, 8), "flat", _darker(color, 0.76))
		# 侧芽 + 金色小花
		_b(boxes, Vector3(4, body + 13, 0), Vector3(5, 8, 7), "leaves", Color("8fdf6a"))
		_b(boxes, Vector3(-4, body + 9, 0), Vector3(4, 6, 5), "leaves", Color("6fbf4a"))
		_b(boxes, Vector3(0, body + 18, 0), Vector3(6, 4, 6), "gold", Color("ffd76a"))
		# 眼高光：贴着脸部两只眼睛上缘
		for sx in [-1, 1]:
			_b(boxes, Vector3(sx * body * 0.16, body * 0.64, body * 0.5 + 0.6), Vector3(3, 3, 1.0),
				"flat", Color.WHITE)
	return VoxelModel.mesh(atlas, boxes)


static func boss(atlas: PixelAtlas, color: Color, team: int, flight := false) -> ArrayMesh:
	# 峡谷巨兽（4.44 美感重塑）：头加大 + 下颚獠牙 + 双排金角 + 眉骨压暗，胸甲板/腹饰线，
	# 手臂加长、巨拳指节、脚趾；飞行形态改分段翼骨 + 翼膜 + 苔藓翼缘 + 翼尖金爪。逻辑身高 132 不变。
	var boxes: Array = []
	var stone := Color.WHITE
	var dark := Color(0.62, 0.60, 0.57)
	var dark2 := Color(0.50, 0.48, 0.46)
	var glow := Color("ffd76a") if team == 0 else Color("ff8a5a")
	var gold := Color("f5cb55")
	# 腿：大脚 + 三枚脚趾 + 膝环。
	for sx in [-1, 1]:
		_b(boxes, Vector3(20.0 * sx, 4, 0), Vector3(30, 10, 36), "boss_stone", dark)
		_b(boxes, Vector3(18.0 * sx, 22, 0), Vector3(24, 34, 24), "boss_stone", stone)
		_b(boxes, Vector3(18.0 * sx, 38, 0), Vector3(25, 6, 25), "flat", color)
		for k in range(3):
			_b(boxes, Vector3((11.0 + float(k) * 9.0) * sx, 0, 13), Vector3(7, 6, 9),
				"boss_stone", dark2)
	# 躯干 + 胸甲板 + 队色横条 + glow 核心 + 金饰线 + 裙甲。
	_b(boxes, Vector3(0, 58, 0), Vector3(58, 46, 38), "boss_stone", stone)
	_b(boxes, Vector3(0, 86, 20), Vector3(44, 18, 4), "boss_stone", dark)
	_b(boxes, Vector3(0, 58, 19.6), Vector3(34, 8, 3), "flat", color)
	_b(boxes, Vector3(0, 66, 20.2), Vector3(14, 14, 2), "glow", glow)
	_b(boxes, Vector3(0, 82, 20.5), Vector3(20, 2, 2), "gold", Color("d8a63a"))
	_b(boxes, Vector3(0, 42, 20.0), Vector3(20, 4, 2), "gold", Color("d8a63a"))
	# 肩甲双层 + 金钉 + 苔藓。
	for sx in [-1, 1]:
		_b(boxes, Vector3(37.0 * sx, 80, 0), Vector3(28, 22, 30), "boss_stone", dark)
		_b(boxes, Vector3(35.0 * sx, 96, 0), Vector3(24, 8, 26), "boss_stone", stone)
		_b(boxes, Vector3(36.0 * sx, 104, 0), Vector3(20, 4, 22), "moss", Color.WHITE)
		for k in [-1, 1]:
			_b(boxes, Vector3(37.0 * sx, 92, 12.0 * float(k)), Vector3(3, 3, 3), "gold", gold)
	# 手臂加长 + 巨拳 + 拳环 + 指节。
	for sx in [-1, 1]:
		_b(boxes, Vector3(45.0 * sx, 52, 0), Vector3(24, 36, 22), "boss_stone", stone)
		_b(boxes, Vector3(47.0 * sx, 26, 0), Vector3(34, 26, 30), "boss_stone", dark)
		_b(boxes, Vector3(47.0 * sx, 26, 0), Vector3(35, 5, 31), "flat", color)
		for k in [-1, 1]:
			_b(boxes, Vector3(47.0 * sx + 9.0 * float(k), 30, 16), Vector3(5, 7, 5),
				"boss_stone", dark2)
	# 头加大 + 下颚獠牙 + 眼窝 glow 眼 + 眉骨 + 双排金角 + 眉心金核 + 苔藓。
	_b(boxes, Vector3(0, 99, 0), Vector3(34, 26, 30), "boss_stone", stone)
	_b(boxes, Vector3(0, 94, 12), Vector3(26, 10, 16), "boss_stone", dark2)
	for sx in [-1, 1]:
		_b(boxes, Vector3(8.0 * sx, 100, 19), Vector3(3, 5, 3), "flat", Color("F0ECE0"))
	_b(boxes, Vector3(0, 96, 15.3), Vector3(22, 5, 2), "flat", dark)
	for sx in [-1, 1]:
		_b(boxes, Vector3(7.5 * sx, 99, 16.2), Vector3(6, 6, 2), "glow", glow)
		_b(boxes, Vector3(8.0 * sx, 103.5, 15.5), Vector3(11, 3, 3), "flat", dark)
		_b(boxes, Vector3(11.0 * sx, 117, 0), Vector3(8, 14, 8), "gold", gold)
		_b(boxes, Vector3(14.5 * sx, 110, 7), Vector3(4, 7, 4), "gold", Color("d8a63a"))
	_b(boxes, Vector3(0, 110, 13), Vector3(10, 8, 4), "gold", gold)
	_b(boxes, Vector3(0, 125, -2), Vector3(22, 4, 20), "moss", Color.WHITE)
	_b(boxes, Vector3(0, 104, -20), Vector3(30, 6, 8), "moss", Color.WHITE)
	# 背部尖刺（加高）+ glow 尖。
	for i in range(3):
		_b(boxes, Vector3(float(i - 1) * 16.0, 78.0 + float(i % 2) * 10.0, -21.0),
			Vector3(9, 20, 9), "boss_stone", dark)
		_b(boxes, Vector3(float(i - 1) * 16.0, 93.0 + float(i % 2) * 10.0, -21.0),
			Vector3(5, 5, 5), "glow", glow)
	if flight:
		# 第二形态：分段翼骨 + 翼膜 + 苔藓翼缘 + 翼尖金爪。
		for sx in [-1, 1]:
			_b(boxes, Vector3(32.0 * sx, 62, -12), Vector3(26, 6, 20), "stone", Color("c8c2d2"))
			_b(boxes, Vector3(54.0 * sx, 68, -18), Vector3(22, 5, 18), "stone", Color("d8d2e2"))
			_b(boxes, Vector3(40.0 * sx, 56, -16), Vector3(18, 3, 14), "flat", Color("bfb8ca"))
			_b(boxes, Vector3(60.0 * sx, 62, -24), Vector3(16, 3, 12), "flat", Color("cfc8da"))
			_b(boxes, Vector3(60.0 * sx, 71, -20), Vector3(24, 3, 14), "moss", Color.WHITE)
			_b(boxes, Vector3(72.0 * sx, 74, -24), Vector3(30, 4, 24), "flat", Color("dcd6e4"))
			_b(boxes, Vector3(86.0 * sx, 76, -28), Vector3(6, 8, 6), "gold", gold)
			_b(boxes, Vector3(34.0 * sx, 66, -10), Vector3(20, 2, 2), "flat", Color("ffd76a"))
	return VoxelModel.mesh(atlas, boxes)


static func tower(atlas: PixelAtlas, color: Color, radius: float, height: float, team: int) -> ArrayMesh:
	# 卡通蘑菇塔：奶油菌柄 + 队伍色多层菌盖 + 顶部旗杆与队旗。
	var boxes: Array = []
	var cap_tile := "mushroom_blue" if team == 0 else "mushroom"
	var cap_tint := Color(0.99, 1.0, 1.0) if team == 0 else Color(1, 0.99, 0.97)
	var stalk_tint := Color.WHITE
	var gill_tint := Color(0.99, 0.97, 0.90)

	# 奶油石底座 + 四角晶石 + 绿植点缀
	_b(boxes, Vector3(0, 0, 0), Vector3(radius * 2.35, 10, radius * 2.35), "stone",
		Color(0.96, 0.94, 0.87))
	for i in range(4):
		var ang := float(i) * PI * 0.5 + 0.4
		var px := cos(ang) * radius * 1.15
		var pz := sin(ang) * radius * 1.15
		if team == 0:
			_b(boxes, Vector3(px, 10, pz), Vector3(12, 10, 12), "crystal", Color(0.72, 0.94, 1.0))
		else:
			_b(boxes, Vector3(px, 10, pz), Vector3(13, 8, 13), "crystal", Color(1.0, 0.55, 0.36))
	for i in range(3):
		var a := 0.9 + float(i) * 2.0
		_b(boxes, Vector3(cos(a) * radius * 1.38, 10, sin(a) * radius * 1.38),
			Vector3(10, 7, 10), "leaves", Color("6fbf4a"))

	# 菌柄：三段，越往上越细（两队统一奶油色）
	var stalk_y := 10.0
	var stalks := [
		[radius * 2.0, 22.0, radius * 1.0],
		[radius * 1.85, 20.0, radius * 0.9],
		[radius * 1.7, 18.0, radius * 0.8],
	]
	for s in stalks:
		var w: float = s[0]
		var hh: float = s[1]
		_b(boxes, Vector3(0, stalk_y, 0), Vector3(w, hh, w), "cream", stalk_tint)
		stalk_y += hh

	# 菌褶 + 四层菌盖（逐层收窄，形成圆顶轮廓）
	_b(boxes, Vector3(0, stalk_y, 0), Vector3(radius * 1.9, 10, radius * 1.9), "cream", gill_tint)
	var cap_y := stalk_y + 10.0
	_b(boxes, Vector3(0, cap_y, 0), Vector3(radius * 2.25, 10, radius * 2.25), cap_tile, cap_tint)
	_b(boxes, Vector3(0, cap_y + 10, 0), Vector3(radius * 1.98, 12, radius * 1.98), cap_tile,
		_lighter(cap_tint, 0.03))
	_b(boxes, Vector3(0, cap_y + 22, 0), Vector3(radius * 1.56, 14, radius * 1.56), cap_tile,
		_lighter(cap_tint, 0.06))
	_b(boxes, Vector3(0, cap_y + 36, 0), Vector3(radius * 1.02, 12, radius * 1.02), cap_tile,
		_lighter(cap_tint, 0.10))
	# 顶部：小发光核心 + 金色旗杆 + 队伍色旗
	_b(boxes, Vector3(0, cap_y + 48, 0), Vector3(radius * 0.42, 10, radius * 0.42), "glow",
		Color(0.75, 0.95, 1.0) if team == 0 else Color(1.0, 0.80, 0.45))
	_b(boxes, Vector3(0, cap_y + 58, 0), Vector3(3, 30, 3), "gold", Color.WHITE)
	_b(boxes, Vector3(11, cap_y + 74, 0), Vector3(20, 12, 2.5), cap_tile, cap_tint)
	return VoxelModel.mesh(atlas, boxes)


static func base_pedestal(atlas: PixelAtlas, radius: float, team: int) -> ArrayMesh:
	# 宣传片同款奶油石祭坛：三层砖台 + 四角队色晶柱 + 队色能量环（两队同底座）。
	var boxes: Array = []
	var stone := Color(0.95, 0.93, 0.86)
	var tile := "stone_brick"
	var widths := [radius * 2.7, radius * 2.2, radius * 1.7]
	var heights := [14.0, 14.0, 12.0]
	var tops := [0.0, 14.0, 28.0]
	for layer in range(3):
		var w: float = widths[layer]
		var cell := w / 3.0
		for ix in range(3):
			for iz in range(3):
				var px := -w * 0.5 + cell * (float(ix) + 0.5)
				var pz := -w * 0.5 + cell * (float(iz) + 0.5)
				var tint := stone if layer > 0 else _darker(stone, 0.9)
				_b(boxes, Vector3(px, tops[layer], pz), Vector3(cell, heights[layer], cell), tile, tint)
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			if team == 0:
				_b(boxes, Vector3(radius * 1.05 * sx, 40, radius * 1.05 * sz), Vector3(14, 26, 14),
					"crystal", Color(0.72, 0.94, 1.0))
				_b(boxes, Vector3(radius * 1.05 * sx, 66, radius * 1.05 * sz), Vector3(8, 12, 8),
					"ice", Color(0.95, 1.0, 1.0))
			else:
				_b(boxes, Vector3(radius * 1.05 * sx, 40, radius * 1.05 * sz), Vector3(14, 26, 14),
					"crystal", Color(1.0, 0.55, 0.36))
				_b(boxes, Vector3(radius * 1.05 * sx, 66, radius * 1.05 * sz), Vector3(8, 12, 8),
					"crystal", Color(1.0, 0.80, 0.60))
	# 能量环：四条细边围出方环，避免整块亮色盖住祭坛。
	var ring_tile := "ice" if team == 0 else "crystal"
	var ring_tint := Color(0.72, 0.94, 1.0) if team == 0 else Color(1.0, 0.55, 0.36)
	var rr := radius * 1.02
	_b(boxes, Vector3(0, 40, rr), Vector3(radius * 2.15, 1, 7), ring_tile, ring_tint)
	_b(boxes, Vector3(0, 40, -rr), Vector3(radius * 2.15, 1, 7), ring_tile, ring_tint)
	_b(boxes, Vector3(rr, 40, 0), Vector3(7, 1, radius * 2.15), ring_tile, ring_tint)
	_b(boxes, Vector3(-rr, 40, 0), Vector3(7, 1, radius * 2.15), ring_tile, ring_tint)
	return VoxelModel.mesh(atlas, boxes)


static func base_crystal(atlas: PixelAtlas, color: Color, radius: float, height: float, team: int) -> ArrayMesh:
	var boxes: Array = []
	if team == 0:
		# 高而尖的月光水晶（亮天蓝），两侧小晶体 + 顶部悬浮星。
		var gem := Color("92e4f8")
		var core := Color("b8f0ff")
		_b(boxes, Vector3(0, 0, 0), Vector3(radius * 1.0, height * 0.22, radius * 1.0), "crystal", gem)
		_b(boxes, Vector3(0, height * 0.22, 0), Vector3(radius * 0.72, height * 0.32, radius * 0.72),
			"crystal", gem)
		_b(boxes, Vector3(0, height * 0.54, 0), Vector3(radius * 0.44, height * 0.28, radius * 0.44),
			"crystal", core)
		_b(boxes, Vector3(0, height * 0.82, 0), Vector3(radius * 0.20, height * 0.16, radius * 0.20),
			"glow", Color(0.90, 0.98, 1.0))
		for sx in [-1, 1]:
			_b(boxes, Vector3(radius * 0.62 * sx, 0, radius * 0.1),
				Vector3(radius * 0.30, height * 0.30, radius * 0.30), "crystal", gem)
			_b(boxes, Vector3(radius * 0.42 * sx, height * 0.30, radius * 0.1),
				Vector3(radius * 0.20, height * 0.12, radius * 0.20), "glow", Color(0.9, 0.98, 1.0))
		_b(boxes, Vector3(0, height * 1.02, 0), Vector3(10, 10, 10), "glow", Color(0.9, 1.0, 1.0))
	else:
		# 熔岩水晶改亮橙晶体：晶体底座 + 三根高低晶柱 + 暖光顶。
		var gem := Color(1.0, 0.58, 0.40)
		var core := Color(1.0, 0.72, 0.50)
		_b(boxes, Vector3(0, 0, 0), Vector3(radius * 1.18, height * 0.16, radius * 1.18), "crystal", gem)
		_b(boxes, Vector3(0, height * 0.16, 0), Vector3(radius * 0.92, height * 0.20, radius * 0.92),
			"crystal", core)
		for i in range(3):
			var sx := float(i - 1) * radius * 0.42
			var hh := height * (0.24 + 0.07 * float(i))
			_b(boxes, Vector3(sx, height * 0.34, float(i % 2) * 6.0 - 3.0),
				Vector3(radius * 0.28, hh, radius * 0.28), "crystal", gem)
			_b(boxes, Vector3(sx, height * 0.34 + hh, float(i % 2) * 6.0 - 3.0),
				Vector3(radius * 0.16, height * 0.08, radius * 0.16), "glow", Color(1.0, 0.84, 0.60))
		_b(boxes, Vector3(0, height * 0.34, 0), Vector3(radius * 0.22, height * 0.44, radius * 0.22),
			"crystal", core)
	return VoxelModel.mesh(atlas, boxes)


static func tower_ruins(atlas: PixelAtlas, color: Color, radius: float, team: int) -> ArrayMesh:
	# 蘑菇塔废墟：奶油断柄 + 倒地碎菌盖 + 散落白斑与碎石。
	var boxes: Array = []
	var cap_tile := "mushroom_blue" if team == 0 else "mushroom"
	var cap_tint := Color(0.96, 1.0, 1.0) if team == 0 else Color(1, 0.99, 0.97)
	var stalk_tint := Color.WHITE
	_b(boxes, Vector3(0, 0, 0), Vector3(radius * 2.2, 8, radius * 2.2), "stone",
		Color(0.88, 0.86, 0.79))
	# 断裂的菌柄（高低两截，奶油色）
	_b(boxes, Vector3(-radius * 0.22, 8, radius * 0.1), Vector3(radius * 1.15, 24, radius * 0.95),
		"cream", stalk_tint)
	_b(boxes, Vector3(radius * 0.38, 8, -radius * 0.18), Vector3(radius * 0.72, 14, radius * 0.68),
		"cream", _darker(stalk_tint, 0.92))
	_b(boxes, Vector3(radius * 0.38, 22, -radius * 0.18), Vector3(radius * 0.52, 7, radius * 0.5),
		"cream", stalk_tint)
	# 倒地的碎菌盖
	_b(boxes, Vector3(radius * 0.95, 3, radius * 0.45), Vector3(radius * 1.5, 7, radius * 1.15),
		cap_tile, cap_tint)
	_b(boxes, Vector3(-radius * 0.65, 2, radius * 0.85), Vector3(radius * 0.85, 5, radius * 0.7),
		cap_tile, _darker(cap_tint, 0.95))
	# 散落白斑与碎石
	for i in range(4):
		_b(boxes, Vector3(-radius * 1.1 + float(i) * radius * 0.72, 0, radius * 1.2),
			Vector3(7, 5, 7), "cream", Color(0.96, 0.94, 0.84))
	for i in range(3):
		var ang := float(i) * 1.7 + 0.5
		_b(boxes, Vector3(cos(ang) * radius * 1.45, 0, sin(ang) * radius * 1.35),
			Vector3(radius * 0.24, 6 + float(i % 2) * 4.0, radius * 0.22), "stone",
			Color(0.76, 0.75, 0.70))
	# 残余微光
	_b(boxes, Vector3(0, 26, 0), Vector3(8, 6, 8), "glow",
		Color(0.7, 0.92, 1.0) if team == 0 else Color(1.0, 0.76, 0.40))
	return VoxelModel.mesh(atlas, boxes)


static func base_ruins(atlas: PixelAtlas, color: Color, radius: float, height: float) -> ArrayMesh:
	var boxes: Array = []
	var stone := Color(0.90, 0.88, 0.81)
	_b(boxes, Vector3(0, 0, 0), Vector3(radius * 2.5, 9, radius * 2.5), "stone", Color(0.82, 0.80, 0.73))
	_b(boxes, Vector3(-radius * 0.55, 9, radius * 0.2), Vector3(radius * 1.2, 15, radius * 1.1),
		"stone_brick", stone)
	_b(boxes, Vector3(radius * 0.55, 9, -radius * 0.25), Vector3(radius * 0.95, 24, radius * 0.85),
		"stone_brick", _darker(stone, 0.90))
	# 碎水晶残片：高低错落，仍带队伍色（提亮）
	_b(boxes, Vector3(-radius * 0.28, 16, radius * 0.35), Vector3(radius * 0.32, height * 0.20, radius * 0.32),
		"crystal", _lighter(color, 0.18))
	_b(boxes, Vector3(radius * 0.35, 12, -radius * 0.28), Vector3(radius * 0.26, height * 0.26, radius * 0.26),
		"crystal", _lighter(color, 0.10))
	_b(boxes, Vector3(radius * 0.05, 8, radius * 0.55), Vector3(radius * 0.22, height * 0.13, radius * 0.22),
		"crystal", _lighter(color, 0.04))
	# 地面裂痕
	_b(boxes, Vector3(0, 0, radius * 1.1), Vector3(radius * 1.5, 1, radius * 0.3), "lava",
		Color(0.95, 0.66, 0.40))
	# 周围碎块
	for i in range(4):
		var ang := 0.4 + float(i) * 1.35
		_b(boxes, Vector3(cos(ang) * radius * 1.5, 0, sin(ang) * radius * 1.4),
			Vector3(radius * 0.22, 6 + float(i % 2) * 5.0, radius * 0.22), "stone",
			Color(0.72, 0.70, 0.66))
	return VoxelModel.mesh(atlas, boxes)


static func tree(atlas: PixelAtlas, variant: int, leaf: Color) -> ArrayMesh:
	var boxes: Array = []
	var trunk_h := 64.0 + float(variant % 3) * 18.0
	_b(boxes, Vector3(0, 0, 0), Vector3(22, trunk_h, 22), "log_side", Color.WHITE,
		{"top": "log_top"})
	var y0 := trunk_h - 12.0
	_b(boxes, Vector3(0, y0, 0), Vector3(80, 30, 80), "leaves", _darker(leaf, 0.88))
	_b(boxes, Vector3(0, y0 + 24.0, 0), Vector3(58, 26, 58), "leaves", leaf)
	_b(boxes, Vector3(0, y0 + 46.0, 0), Vector3(32, 22, 32), "leaves", _lighter(leaf, 0.08))
	return VoxelModel.mesh(atlas, boxes)


static func tall_tree(atlas: PixelAtlas, variant: int, leaf: Color) -> ArrayMesh:
	# 4.55 回加的高树：细高窄冠（最宽 44，不到 4.47 前大树 80 的一半），
	# 只放野区深处（离兵线 ≥340），点缀地图层次而不压俯视视野。
	var boxes: Array = []
	if variant == 1:
		# 圆冠树：短粗干 + 两段圆冠。
		_b(boxes, Vector3(0, 0, 0), Vector3(18, 66, 18), "log_side", Color.WHITE,
			{"top": "log_top"})
		_b(boxes, Vector3(0, 56, 0), Vector3(40, 24, 40), "leaves", _darker(leaf, 0.9))
		_b(boxes, Vector3(0, 76, 0), Vector3(26, 18, 26), "leaves", leaf)
	else:
		# 高杉树：细高干 + 三层窄锥冠。
		_b(boxes, Vector3(0, 0, 0), Vector3(16, 86, 16), "log_side", Color.WHITE,
			{"top": "log_top"})
		_b(boxes, Vector3(0, 70, 0), Vector3(44, 20, 44), "leaves", _darker(leaf, 0.9))
		_b(boxes, Vector3(0, 88, 0), Vector3(32, 18, 32), "leaves", leaf)
		_b(boxes, Vector3(0, 104, 0), Vector3(20, 16, 20), "leaves", _lighter(leaf, 0.08))
	return VoxelModel.mesh(atlas, boxes)


static func bush(atlas: PixelAtlas, variant: int, leaf: Color) -> ArrayMesh:
	# 场景低矮灌木（4.47 起替代大树）：全部 ≤36 高，远低于小兵 56 / 英雄 88，
	# 从俯视角度不可能遮挡单位；三种变体给野区与兵线两侧提供层次感。
	var boxes: Array = []
	if variant == 1:
		# 花丛灌木：圆丘 + 三朵小花（粉/白/黄）。
		_b(boxes, Vector3(0, 0, 0), Vector3(26, 12, 24), "leaves", _darker(leaf, 0.9))
		_b(boxes, Vector3(0, 10, 0), Vector3(18, 9, 17), "leaves", leaf)
		var petals := [Color("f2a0c0"), Color("f5eedc"), Color("f2c14e")]
		for k in range(3):
			var a := TAU * float(k) / 3.0 + 0.5
			var fx := cos(a) * 7.0
			var fz := sin(a) * 6.5
			_b(boxes, Vector3(fx, 17, fz), Vector3(1.6, 6, 1.6), "flat", Color("6c9852"))
			_b(boxes, Vector3(fx, 22, fz), Vector3(4.6, 3.4, 4.6), "flat", petals[k])
	elif variant == 2:
		# 浆果丛：深绿窄丘 + 四颗红浆果。
		_b(boxes, Vector3(0, 0, 0), Vector3(22, 10, 20), "leaves", _darker(leaf, 0.8))
		_b(boxes, Vector3(0, 8, 0), Vector3(15, 9, 14), "leaves", _darker(leaf, 0.92))
		for k in range(4):
			var a := TAU * float(k) / 4.0
			_b(boxes, Vector3(cos(a) * 7.5, 12 + float(k % 2) * 3.0, sin(a) * 7.0),
				Vector3(3, 3, 3), "flat", Color("d8485a"))
	else:
		# 圆冠灌木：两层圆丘 + 顶部小冠。
		_b(boxes, Vector3(0, 0, 0), Vector3(30, 14, 28), "leaves", _darker(leaf, 0.9))
		_b(boxes, Vector3(0, 12, 0), Vector3(24, 12, 22), "leaves", leaf)
		_b(boxes, Vector3(0, 22, 0), Vector3(13, 10, 13), "leaves", _lighter(leaf, 0.08))
	return VoxelModel.mesh(atlas, boxes)


static func rock(atlas: PixelAtlas, variant: int) -> ArrayMesh:
	var boxes: Array = []
	var stone := Color(0.95, 0.93, 0.88)
	var w := 34.0 + float(variant % 3) * 14.0
	_b(boxes, Vector3(0, 0, 0), Vector3(w, w * 0.62, w * 0.9), "stone", stone)
	_b(boxes, Vector3(w * 0.32, 0, w * 0.22), Vector3(w * 0.55, w * 0.44, w * 0.55), "stone",
		_darker(stone, 0.94))
	return VoxelModel.mesh(atlas, boxes)


static func mushroom(atlas: PixelAtlas) -> ArrayMesh:
	var boxes: Array = []
	_b(boxes, Vector3(0, 0, 0), Vector3(16, 28, 16), "cream", Color.WHITE)
	_b(boxes, Vector3(0, 28, 0), Vector3(46, 18, 46), "mushroom", Color(0.94, 0.90, 1.0))
	_b(boxes, Vector3(0, 46, 0), Vector3(30, 10, 30), "mushroom", Color(0.90, 0.86, 1.0))
	return VoxelModel.mesh(atlas, boxes)


static func sign(atlas: PixelAtlas) -> ArrayMesh:
	var boxes: Array = []
	_b(boxes, Vector3(0, 0, 0), Vector3(9, 62, 9), "log_side", Color.WHITE)
	_b(boxes, Vector3(0, 44, 0), Vector3(56, 24, 7), "planks", Color(1.0, 1.0, 1.0))
	_b(boxes, Vector3(-14, 52, 4.0), Vector3(18, 5, 2), "flat", Color(0.30, 0.22, 0.16))
	_b(boxes, Vector3(12, 52, 4.0), Vector3(12, 5, 2), "flat", Color(0.30, 0.22, 0.16))
	return VoxelModel.mesh(atlas, boxes)


static func potion(atlas: PixelAtlas) -> ArrayMesh:
	# 回血药剂：不透明体重素小瓶（绿玻璃 + 浅绿颈 + 木塞 + 白十字），脚下光圈由表现层另加。
	var boxes: Array = []
	var glass := Color("58c878")
	var neck := Color("8fe0a8")
	_b(boxes, Vector3(0, 0, 0), Vector3(20, 24, 20), "flat", glass)
	_b(boxes, Vector3(0, 22, 0), Vector3(15, 5, 15), "flat", neck)
	_b(boxes, Vector3(0, 27, 0), Vector3(10, 9, 10), "flat", neck)
	_b(boxes, Vector3(0, 36, 0), Vector3(12, 5, 12), "wood", Color.WHITE)
	_b(boxes, Vector3(0, 8, 10.2), Vector3(5, 14, 2), "flat", Color.WHITE)
	_b(boxes, Vector3(0, 12, 10.2), Vector3(14, 5, 2), "flat", Color.WHITE)
	return VoxelModel.mesh(atlas, boxes)


static func cloud(atlas: PixelAtlas) -> ArrayMesh:
	# 体素云：几块错落的云团，表现层悬空摆放并缓慢漂移。
	var boxes: Array = []
	_b(boxes, Vector3(-160, 0, 0), Vector3(260, 110, 110), "cloud", Color.WHITE)
	_b(boxes, Vector3(0, 50, 20), Vector3(300, 130, 140), "cloud", Color.WHITE)
	_b(boxes, Vector3(180, 10, -10), Vector3(220, 100, 90), "cloud", Color.WHITE)
	_b(boxes, Vector3(20, -10, -70), Vector3(200, 80, 90), "cloud", Color.WHITE)
	return VoxelModel.mesh(atlas, boxes)


static func grass_tuft(atlas: PixelAtlas) -> ArrayMesh:
	# 前景草丛：2–3 片亮绿草叶。
	var boxes: Array = []
	var blades := [Color(1.15, 1.25, 1.02), Color(1.0, 1.12, 0.9), Color(1.3, 1.4, 1.1)]
	for i in range(3):
		var x := float(i - 1) * 7.0
		var h := 16.0 + float(i % 2) * 8.0
		_b(boxes, Vector3(x, 0, float(i % 2) * 5.0 - 2.5), Vector3(4.5, h, 4.5), "leaves",
			blades[i])
	return VoxelModel.mesh(atlas, boxes)


static func flower(atlas: PixelAtlas, petal: Color) -> ArrayMesh:
	# 小花：绿茎 + 四瓣 + 金色花心。
	var boxes: Array = []
	_b(boxes, Vector3(0, 0, 0), Vector3(2.5, 18, 2.5), "leaves", Color("5f9e46"))
	for i in range(4):
		var ang := TAU * float(i) / 4.0
		_b(boxes, Vector3(cos(ang) * 5.5, 17, sin(ang) * 5.5), Vector3(6, 4, 6), "flat", petal)
	_b(boxes, Vector3(0, 18, 0), Vector3(4, 4, 4), "gold", Color.WHITE)
	return VoxelModel.mesh(atlas, boxes)
