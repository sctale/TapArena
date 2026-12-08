class_name NetLobby
extends Control
# 5.2 局域网合作大厅（双人 3v3/5v5 打 AI）——明亮派对风。
# 浅青天空渐变 + 阳光白云丘陵 + 奶油白卡片（金描边轻投影）；
# 主按钮彩色填充白字（房主暖金 / 好友青绿），欢快但不喧闹。
# 5.2：英雄卡（头像 + 名称 + 职业 + 简介）、游戏内 IP 数字键盘（不拉起系统输入法）、
# 房间页重排。

signal create_room_pressed
signal join_room_pressed(ip: String)
signal start_match_pressed
signal leave_pressed
# 5.6：房主「解散房间」回到大厅主视图（不再直接回首页）。
signal close_room_pressed
signal hero_changed(hero_id: String)
# 5.7：房间内切换难度（房主可点，同步给队友）。
signal diff_changed(difficulty: int)
# 5.4：房间内切换 3v3 / 5v5（房主可点，同步给队友）。
signal mode_changed(mode_5v5: bool)

const HeroPortraitsScript = preload("res://scripts/art/hero_portraits.gd")

const GOLD := Color("E8A93C")
const GOLD_DEEP := Color("B07A1E")
const DEEP := Color("2C3A2E")
const CARD_BG := Color(1.0, 0.992, 0.958, 0.90)
const CARD_EDGE := Color(0.86, 0.68, 0.32, 0.70)
const FILL_HOST := Color("EFB43C")
const FILL_JOIN := Color("4FAE9C")
const GREEN_TXT := Color("3E8A2E")
const DANGER := Color("C04838")
const SUB := Color(0.27, 0.34, 0.28, 0.66)
const MIDTXT := Color(0.24, 0.31, 0.25, 0.78)
# 5.7：难度分段双选配色，与首页 EASY_ON / CHALLENGE_ON 一致。
const EASY_ON := Color("7fc45c")
const CHALLENGE_ON := Color("e0604f")
const INK := Color("221a12")

var view := "main"
var status_text := ""
var error_text := ""
var host_ips: Array = []
var host_port := 47777
var hero_ids: Array = []
var hero_names: Dictionary = {}
var hero_infos: Dictionary = {}
var my_index := 0
var peer_hero_id := ""
var mode5 := false
# 5.4：只有房主能切模式（队友点击给提示）。
var can_switch_mode := false
# 5.7：房间难度（0=轻松 1=挑战）与房主切换权。
var diff := 0
var can_switch_diff := false
# 5.6：正在连接/已加入的房间 IP（列表里该行按钮变「已加入」并禁用，防重复点击卡死）。
var joining_ip := ""
var joined := false
# 手动输入的房主 IP：用游戏内数字键盘输入，不弹系统软键盘（会挡住输入框）。
var ip_text := ""

var font: Font = null
var anim := 0.0
var portraits = null

var _root: VBoxContainer
var _title_label: Label
var _mode_pill: PanelContainer
var _mode_pill_label: Label
var _mode_switch_btn: Button
var _diff_pill: PanelContainer
var _diff_pill_label: Label
var _diff_btn_easy: Button
var _diff_btn_challenge: Button
var _my_portrait: TextureRect
var _my_placeholder: Label
var _my_name_label: Label
var _my_role_pill: PanelContainer
var _my_role_label: Label
var _my_blurb_label: Label
var _peer_portrait: TextureRect
var _peer_placeholder: Label
var _peer_name_label: Label
var _peer_role_pill: PanelContainer
var _peer_role_label: Label
var _peer_blurb_label: Label
var _conflict_label: Label
var _main_box: HBoxContainer
var _host_box: PanelContainer
var _join_box: HBoxContainer
var _status_label: Label
var _rooms_box: VBoxContainer
var _ip_display: Label
var _start_btn: Button
var _wait_label: Label
var _ip_main_label: Label
var _ip_more_label: Label
var _last_rooms_sig := ""


func _ready() -> void:
	font = load("res://assets/fonts/TapArenaCJK.ttf")
	if font == null:
		font = ThemeDB.fallback_font
	portraits = HeroPortraits.shared()
	# Node3D 父级下 anchor 不跟窗口刷新，显式铺满 viewport 并每帧校正。
	position = Vector2.ZERO
	size = get_viewport_rect().size
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()


func _process(delta: float) -> void:
	var vp_now := get_viewport_rect().size
	if size != vp_now:
		size = vp_now
	if _root != null:
		var want_pos := Vector2(PAD_L, PAD_T)
		var want_size := Vector2(maxf(vp_now.x - PAD_L - PAD_R, 320.0),
			maxf(vp_now.y - PAD_T - PAD_B, 200.0))
		if _root.position != want_pos or _root.size != want_size:
			_root.position = want_pos
			_root.size = want_size
	anim += delta
	if _wait_label != null and _wait_label.is_visible_in_tree():
		_wait_label.modulate.a = 0.6 + 0.4 * sin(anim * 2.2)
	queue_redraw()


func _draw() -> void:
	var vp := size
	# 明亮天空：浅青 → 奶油白 → 浅草绿。
	var c_top := Color("B9E3F2")
	var c_mid := Color("EEF7E9")
	var c_bot := Color("CDE7B4")
	for i in range(12):
		var t := float(i) / 11.0
		var col: Color
		if t < 0.55:
			col = c_top.lerp(c_mid, t / 0.55)
		else:
			col = c_mid.lerp(c_bot, (t - 0.55) / 0.45)
		draw_rect(Rect2(0, vp.y * float(i) / 12.0, vp.x, vp.y / 12.0 + 2.0), col)
	# 右上暖阳光晕
	var sun := Vector2(vp.x * 0.87, vp.y * 0.10)
	draw_circle(sun, vp.y * 0.30, Color(1.0, 0.94, 0.68, 0.16))
	draw_circle(sun, vp.y * 0.19, Color(1.0, 0.95, 0.72, 0.22))
	draw_circle(sun, vp.y * 0.10, Color(1.0, 0.96, 0.78, 0.35))
	# 漂移白云
	for i in range(4):
		var drift := fmod(anim * 9.0 + float(i) * vp.x * 0.31, vp.x * 1.25) - vp.x * 0.15
		var cy := vp.y * (0.07 + float(i % 2) * 0.06)
		draw_rect(Rect2(drift, cy, vp.x * 0.09, vp.y * 0.035), Color(1, 1, 1, 0.55))
		draw_rect(Rect2(drift + vp.x * 0.02, cy - vp.y * 0.022, vp.x * 0.05, vp.y * 0.025), Color(1, 1, 1, 0.55))
	# 两层浅绿丘陵
	var h1 := vp.y * 0.82
	var h2 := vp.y * 0.90
	for i in range(9):
		var cx := vp.x * (float(i) / 8.0) + 40.0
		draw_circle(Vector2(cx, h1 + vp.y * 0.05), vp.y * 0.14, Color("B7DB8E"))
	draw_rect(Rect2(0, h1 + vp.y * 0.05, vp.x, vp.y), Color("B7DB8E"))
	for i in range(8):
		var cx2 := vp.x * (float(i) / 7.0) + sin(anim * 0.2 + float(i)) * 8.0
		draw_circle(Vector2(cx2, h2 + vp.y * 0.06), vp.y * 0.13, Color("9CCB74"))
	draw_rect(Rect2(0, h2 + vp.y * 0.06, vp.x, vp.y), Color("9CCB74"))
	# 彩色光点（金 / 粉 / 青三色漂漂）
	var tint := [Color(1.0, 0.86, 0.42), Color(1.0, 0.70, 0.78), Color(0.55, 0.88, 0.95)]
	for i in range(12):
		var t2 := anim * (0.3 + 0.05 * float(i % 3))
		var px := vp.x * (0.05 + float(i) * 0.082) + sin(t2 * 0.9 + float(i) * 1.7) * vp.x * 0.010
		var py := vp.y * (0.14 + float(i % 4) * 0.16) + cos(t2 * 0.8 + float(i) * 1.1) * vp.y * 0.02
		var a := 0.22 + 0.16 * sin(t2 * 2.0 + float(i))
		var tc: Color = tint[i % 3]
		draw_circle(Vector2(px, py), 3.0, Color(tc.r, tc.g, tc.b, a))



# ---------------- 控件工厂 ----------------

func _mk_label(text: String, size := 24, color := DEEP, align := HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = align
	# 关键：不能用自动换行。autowrap 的 Label 最小宽度是 1，在 HBox 里分不到宽度
	# 就会逐字竖排并把整行撑得极高（真机实测：标题竖排、卡片被顶出屏幕）。
	# 需要换行的地方都已有显式换行符；宽度由父容器或 expand 分配。
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	return l


func _style(bg: Color, border: Color, width := 1.6, radius := 16, margins := 0, shadow := false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(int(round(width)))
	sb.set_corner_radius_all(radius)
	if margins > 0:
		sb.set_content_margin_all(margins)
	if shadow:
		sb.shadow_color = Color(0.12, 0.18, 0.10, 0.14)
		sb.shadow_size = 8
		sb.shadow_offset = Vector2(0, 3)
	return sb


func _primary_btn(text: String, cb: Callable, width := 320.0, height := 84.0, fs := 32,
		fill := FILL_HOST) -> Button:
	# 主按钮：彩色填充 + 白字 + 白色高光描边（欢快、醒目）。
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(width, height)
	b.add_theme_font_override("font", font)
	b.add_theme_font_size_override("font_size", fs)
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color(1, 1, 1, 0.9))
	b.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.6))
	b.add_theme_stylebox_override("normal", _style(fill, Color(1, 1, 1, 0.55), 2.0, 16, 0, true))
	b.add_theme_stylebox_override("hover", _style(fill.lightened(0.12), Color(1, 1, 1, 0.8), 2.0, 16, 0, true))
	b.add_theme_stylebox_override("pressed", _style(fill.darkened(0.10), Color(1, 1, 1, 0.5), 2.0, 16, 0, true))
	b.add_theme_stylebox_override("disabled", _style(Color(0.72, 0.74, 0.68, 0.55),
		Color(1, 1, 1, 0.3), 1.6, 16))
	b.pressed.connect(cb)
	return b


func _ghost_btn(text: String, cb: Callable, color := DEEP, width := 180.0, height := 56.0, fs := 24) -> Button:
	# 次要按钮：白色半透明底 + 细描边 + 深色字。
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(width, height)
	b.add_theme_font_override("font", font)
	b.add_theme_font_size_override("font_size", fs)
	b.add_theme_color_override("font_color", color)
	b.add_theme_color_override("font_hover_color", DEEP)
	b.add_theme_stylebox_override("normal", _style(Color(1, 1, 1, 0.55), Color(color.r, color.g, color.b, 0.30), 1.4, 14))
	b.add_theme_stylebox_override("hover", _style(Color(1, 1, 1, 0.8), Color(color.r, color.g, color.b, 0.55), 1.4, 14))
	b.add_theme_stylebox_override("pressed", _style(Color(1, 1, 1, 0.4), Color(color.r, color.g, color.b, 0.5), 1.4, 14))
	b.pressed.connect(cb)
	return b


func _pill(text: String, color: Color) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _style(color, Color(1, 1, 1, 0.7), 1.2, 999, 10))
	var l := _mk_label(text, 22, Color.WHITE)
	p.add_child(l)
	return p


func _card(margins := 26) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _style(CARD_BG, CARD_EDGE, 1.8, 20, margins, true))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	return panel


func _hssep(color := Color(0.3, 0.36, 0.3, 0.14)) -> ColorRect:
	var r := ColorRect.new()
	r.color = color
	r.custom_minimum_size = Vector2(0, 1.4)
	return r


func _spacer(min_h := 0.0) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, min_h)
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


# ---------------- 布局 ----------------

const PAD_L := 130.0
const PAD_R := 130.0
const PAD_T := 30.0
const PAD_B := 26.0


func _build() -> void:
	# Node3D 父级下锚点不随运行时尺寸重排（真机实证：内容被压成竖排细条）。
	# 布局根直接挂本控件，由 _process 每帧显式同步 position/size，与背景 _draw 同源。
	_root = VBoxContainer.new()
	_root.add_theme_constant_override("separation", 12)
	add_child(_root)

	# 顶行：返回首页 + 模式胶囊
	var top_bar := HBoxContainer.new()
	top_bar.add_child(_ghost_btn("← 返回首页", func(): leave_pressed.emit(), DEEP, 180, 52, 22))
	top_bar.add_child(_spacer())
	top_bar.add_theme_constant_override("separation", 10)
	_diff_pill = _pill("轻松", EASY_ON)
	top_bar.add_child(_diff_pill)
	_mode_pill = _pill("3v3", FILL_JOIN)
	top_bar.add_child(_mode_pill)
	_root.add_child(top_bar)
	_mode_pill_label = _mode_pill.get_child(0)
	_diff_pill_label = _diff_pill.get_child(0)

	# 标题 + 装饰线
	var title_row := HBoxContainer.new()
	title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	title_row.add_theme_constant_override("separation", 26)
	var line_l := ColorRect.new()
	line_l.color = Color(GOLD_DEEP.r, GOLD_DEEP.g, GOLD_DEEP.b, 0.35)
	line_l.custom_minimum_size = Vector2(86, 2)
	line_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(line_l)
	_title_label = _mk_label("局域网合作 · 3v3 双人推塔", 44, GOLD_DEEP)
	_title_label.add_theme_constant_override("outline_size", 6)
	_title_label.add_theme_color_override("font_outline_color", Color(1, 1, 1, 0.75))
	title_row.add_child(_title_label)
	var line_r := ColorRect.new()
	line_r.color = Color(GOLD_DEEP.r, GOLD_DEEP.g, GOLD_DEEP.b, 0.35)
	line_r.custom_minimum_size = Vector2(86, 2)
	line_r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(line_r)
	_root.add_child(title_row)

	# 双方英雄卡：头像 + 名称 + 职业 + 简介（我方带换人按钮），中间是模式切换。
	var hero_row := HBoxContainer.new()
	hero_row.add_theme_constant_override("separation", 16)
	hero_row.add_child(_build_hero_card(true))
	hero_row.add_child(_build_room_settings())
	hero_row.add_child(_build_hero_card(false))
	_root.add_child(hero_row)
	_conflict_label = _mk_label("", 21, DANGER)
	_root.add_child(_conflict_label)

	_build_main_box()
	_build_host_box()
	_build_join_box()

	# 底部状态
	_status_label = _mk_label("", 22, GOLD_DEEP)
	_root.add_child(_status_label)
	_refresh_views()

func _build_main_box() -> void:
	# ---- 主视图：两张卡片并排 ----
	_main_box = HBoxContainer.new()
	_main_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_main_box.add_theme_constant_override("separation", 44)
	_root.add_child(_main_box)

	var card_host := _card(30)
	card_host.custom_minimum_size = Vector2(430, 0)
	var body_h: VBoxContainer = card_host.get_child(0)
	body_h.add_child(_mk_label("房主", 36, GOLD_DEEP))
	body_h.add_child(_mk_label("你创建房间，把地址告诉好友；\n两人一起推掉敌方水晶。", 21, MIDTXT))
	body_h.add_child(_spacer(10))
	body_h.add_child(_primary_btn("创建房间", func(): create_room_pressed.emit(), 340, 84, 32, FILL_HOST))
	_main_box.add_child(card_host)

	var card_join := _card(30)
	card_join.custom_minimum_size = Vector2(430, 0)
	var body_j: VBoxContainer = card_join.get_child(0)
	body_j.add_child(_mk_label("好友", 36, GREEN_TXT))
	body_j.add_child(_mk_label("自动搜索同一 WiFi/热点下的房间，\n点一下就能加入开打。", 21, MIDTXT))
	body_j.add_child(_spacer(10))
	body_j.add_child(_primary_btn("搜索并加入", func():
		view = "join"
		_refresh_views()
		lan_scan_hint(), 340, 84, 32, FILL_JOIN))
	_main_box.add_child(card_join)


func _build_host_box() -> void:
	# ---- 房主等待视图 ----
	_host_box = PanelContainer.new()
	_host_box.add_theme_stylebox_override("panel", _style(CARD_BG, CARD_EDGE, 1.8, 20, 26, true))
	_root.add_child(_host_box)
	var host_v := VBoxContainer.new()
	host_v.add_theme_constant_override("separation", 12)
	_host_box.add_child(host_v)
	host_v.add_child(_mk_label("房间已创建", 34, GOLD_DEEP))
	host_v.add_child(_mk_label("让队友点「搜索并加入」，或直接抄下面的地址", 20, MIDTXT))
	# 5.5：IP 大字旁加「复制」，点一下进剪贴板（省得手抄）。
	var ip_row := HBoxContainer.new()
	ip_row.alignment = BoxContainer.ALIGNMENT_CENTER
	ip_row.add_theme_constant_override("separation", 14)
	_ip_main_label = _mk_label("—", 36, DEEP)
	ip_row.add_child(_ip_main_label)
	ip_row.add_child(_ghost_btn("复制", func(): _copy_ip(), DEEP, 120, 56, 22))
	host_v.add_child(ip_row)
	_ip_more_label = _mk_label("", 19, SUB)
	host_v.add_child(_ip_more_label)
	host_v.add_child(_hssep())
	_wait_label = _mk_label("● 等待队友加入…", 25, GREEN_TXT)
	host_v.add_child(_wait_label)
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 26)
	_start_btn = _primary_btn("出发！", func(): start_match_pressed.emit(), 340, 84)
	_start_btn.disabled = true
	btn_row.add_child(_start_btn)
	btn_row.add_child(_ghost_btn("解散房间", func(): close_room_pressed.emit(), DANGER, 200, 84, 26))
	host_v.add_child(btn_row)


func _build_join_box() -> void:
	# ---- 加入视图：左「附近的房间」列表 / 右「手动输入房主 IP」整块，左右等宽对称 ----
	_join_box = HBoxContainer.new()
	_join_box.add_theme_constant_override("separation", 28)
	_root.add_child(_join_box)

	# 左列：房间列表
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 10)
	var left_head := HBoxContainer.new()
	left_head.add_theme_constant_override("separation", 14)
	left_head.add_child(_mk_label("附近的房间", 26, MIDTXT, HORIZONTAL_ALIGNMENT_LEFT))
	left_head.add_child(_spacer())
	left_head.add_child(_ghost_btn("← 返回", func(): show_main_view(), DEEP, 150, 52, 22))
	left.add_child(left_head)
	_rooms_box = VBoxContainer.new()
	_rooms_box.add_theme_constant_override("separation", 10)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 300)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(_rooms_box)
	left.add_child(scroll)
	_join_box.add_child(left)

	# 右列：手动 IP（显示框 + 4 列数字键盘 + 热点 IP / 连接）。
	# 不用 LineEdit——真机上系统软键盘会把输入框整个挡住。
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 10)
	right.add_child(_mk_label("手动输入房主 IP", 26, MIDTXT, HORIZONTAL_ALIGNMENT_LEFT))
	var ip_panel := PanelContainer.new()
	ip_panel.add_theme_stylebox_override("panel",
		_style(Color(1, 1, 1, 0.88), Color(GOLD.r, GOLD.g, GOLD.b, 0.7), 1.6, 12, 8))
	_ip_display = _mk_label("", 26, DEEP, HORIZONTAL_ALIGNMENT_LEFT)
	ip_panel.add_child(_ip_display)
	right.add_child(ip_panel)
	var kb := GridContainer.new()
	kb.columns = 4
	kb.add_theme_constant_override("h_separation", 10)
	kb.add_theme_constant_override("v_separation", 10)
	for key in ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0", ".", "⌫", "清空"]:
		kb.add_child(_key_btn(str(key)))
	right.add_child(kb)
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 14)
	btn_row.add_child(_ghost_btn("热点 IP", func(): _ip_fill("192.168.43.1"), DEEP, 160, 66, 24))
	btn_row.add_child(_primary_btn("连接", func(): _ip_connect(), 200, 66, 28, FILL_JOIN))
	right.add_child(btn_row)
	_join_box.add_child(right)
	_refresh_ip_display()


func _key_btn(text: String) -> Button:
	var b := _ghost_btn(text, func(): pass, DEEP, 0, 64, 28)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if text == "⌫":
		b.pressed.connect(_ip_back)
	elif text == "清空":
		b.pressed.connect(_ip_clear)
	else:
		b.pressed.connect(_ip_key.bind(text))
	return b


# ---------------- 英雄卡 ----------------

func _build_hero_card(mine: bool) -> PanelContainer:
	# 头像 + 名称 + 职业胶囊 + 一句话简介；我方多一个「换英雄」按钮。
	var panel := PanelContainer.new()
	var sb := _style(CARD_BG, Color(1, 1, 1, 0.3), 1.0, 16, 14, true)
	sb.border_width_left = 5
	var edge: Color = GREEN_TXT if mine else FILL_JOIN
	sb.border_color = Color(edge.r, edge.g, edge.b, 0.75)
	panel.add_theme_stylebox_override("panel", sb)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 16)
	panel.add_child(hb)
	# 5.5：头像与首页统一——「深色底板 + 描边」的方形卡片（原来裸贴图，比例和风格都对不上）。
	var pr_wrap := PanelContainer.new()
	pr_wrap.add_theme_stylebox_override("panel",
		_style(Color("0f1512"), Color(0.86, 0.93, 0.84, 0.45), 2.0, 0, 4))
	pr_wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var pr := TextureRect.new()
	pr.custom_minimum_size = Vector2(120, 120)
	pr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pr.stretch_mode = TextureRect.STRETCH_SCALE
	pr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	pr_wrap.add_child(pr)
	# 等待队友时的占位头像（灰色问号）。
	var ph := _mk_label("?", 56, Color(1, 1, 1, 0.26))
	pr_wrap.add_child(ph)
	hb.add_child(pr_wrap)
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 6)
	hb.add_child(vb)
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 10)
	var name_l := _mk_label("—", 28, DEEP, HORIZONTAL_ALIGNMENT_LEFT)
	name_row.add_child(name_l)
	var role_p := _pill("", FILL_JOIN)
	name_row.add_child(role_p)
	var role_l: Label = role_p.get_child(0)
	vb.add_child(name_row)
	var blurb := _mk_label("", 20, MIDTXT, HORIZONTAL_ALIGNMENT_LEFT)
	blurb.clip_text = true
	vb.add_child(blurb)
	if mine:
		# 5.3：换人加速——「换职业」跳到下一个职业的第一位，「换英雄」在当前职业内循环。
		# 5.4：按钮加大到 200×66 / 字号 27（真机上原来 150×50 太小不好点）。
		var btn_col := VBoxContainer.new()
		btn_col.alignment = BoxContainer.ALIGNMENT_CENTER
		btn_col.add_theme_constant_override("separation", 10)
		btn_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		btn_col.add_child(_ghost_btn("换职业", func(): cycle_my_role(), GREEN_TXT, 260, 84, 32))
		btn_col.add_child(_ghost_btn("换英雄", func(): cycle_my_hero(), GREEN_TXT, 260, 84, 32))
		hb.add_child(btn_col)
		_my_portrait = pr
		_my_placeholder = ph
		_my_name_label = name_l
		_my_role_pill = role_p
		_my_role_label = role_l
		_my_blurb_label = blurb
	else:
		_peer_portrait = pr
		_peer_placeholder = ph
		_peer_name_label = name_l
		_peer_role_pill = role_p
		_peer_role_label = role_l
		_peer_blurb_label = blurb
	return panel


func _build_room_settings() -> Control:
	# 5.4/5.7：房间设置列（模式 + 难度），两张英雄卡中间；房主可点，队友只读。
	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 12)
	vb.custom_minimum_size = Vector2(200, 0)
	vb.add_child(_mk_label("模式", 22, MIDTXT))
	_mode_switch_btn = _ghost_btn("3v3", func(): _on_mode_switch_pressed(), DEEP, 180, 66, 28)
	vb.add_child(_mode_switch_btn)
	vb.add_child(_mk_label("房主可切换", 18, SUB))
	vb.add_child(_hssep())
	vb.add_child(_mk_label("难度", 22, MIDTXT))
	var dh := HBoxContainer.new()
	dh.alignment = BoxContainer.ALIGNMENT_CENTER
	dh.add_theme_constant_override("separation", 8)
	_diff_btn_easy = _ghost_btn("轻松", func(): _on_diff_pressed(0), DEEP, 96, 60, 24)
	dh.add_child(_diff_btn_easy)
	_diff_btn_challenge = _ghost_btn("挑战", func(): _on_diff_pressed(1), DEEP, 96, 60, 24)
	dh.add_child(_diff_btn_challenge)
	vb.add_child(dh)
	vb.add_child(_mk_label("房主可切换", 18, SUB))
	return vb


func _on_mode_switch_pressed() -> void:
	if not can_switch_mode:
		set_error("模式由房主切换")
		return
	mode_changed.emit(not mode5)


func _on_diff_pressed(d: int) -> void:
	# 5.7：分段双选——难度只有两档，一眼看出当前档位。
	if not can_switch_diff:
		set_error("难度由房主切换")
		return
	diff_changed.emit(clampi(d, 0, 1))


func _style_diff_btn(b: Button, on: bool, on_color: Color) -> void:
	# 未选中：深底白字；选中：高亮 + 深字 + 底部 4px 白色高光条（与首页选中条一致）。
	if b == null:
		return
	var bg := on_color if on else Color(0.29, 0.35, 0.31, 0.55)
	var border := Color(1, 1, 1, 0.38) if on else Color(1, 1, 1, 0.28)
	var normal := _style(bg, border, 1.6, 16, 0, on)
	if on:
		normal.border_width_bottom = 4
	b.add_theme_stylebox_override("normal", normal)
	var hover := _style(bg.lightened(0.08), Color(1, 1, 1, 0.55), 1.6, 16, 0, on)
	if on:
		hover.border_width_bottom = 4
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed",
		_style(bg.darkened(0.06), Color(1, 1, 1, 0.5), 1.6, 16, 0))
	b.add_theme_stylebox_override("disabled",
		_style(Color(0.30, 0.35, 0.31, 0.34), Color(1, 1, 1, 0.16), 1.2, 16, 0))
	var txt := INK if on else Color(1, 1, 1, 0.92)
	b.add_theme_color_override("font_color", txt)
	b.add_theme_color_override("font_hover_color", txt)
	b.add_theme_color_override("font_pressed_color", txt)
	b.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.4))


func _refresh_diff_buttons() -> void:
	if _diff_btn_easy != null:
		_diff_btn_easy.disabled = not can_switch_diff
	if _diff_btn_challenge != null:
		_diff_btn_challenge.disabled = not can_switch_diff


func set_diff(d: int) -> void:
	# 5.7：更新难度选中态、顶部难度胶囊与按钮可用性（仿 set_mode）。
	diff = clampi(d, 0, 1)
	if _diff_pill_label != null:
		_diff_pill_label.text = "挑战" if diff == 1 else "轻松"
	if _diff_pill != null:
		_diff_pill.add_theme_stylebox_override("panel",
			_style(CHALLENGE_ON if diff == 1 else EASY_ON, Color(1, 1, 1, 0.7), 1.2, 999, 10))
	_style_diff_btn(_diff_btn_easy, diff == 0, EASY_ON)
	_style_diff_btn(_diff_btn_challenge, diff == 1, CHALLENGE_ON)
	_refresh_diff_buttons()


func _role_color(role: String) -> Color:
	match role:
		"坦克":
			return Color("e0a04f")
		"战士":
			return Color("e0604f")
		"法师":
			return Color("b08ae8")
		"辅助":
			return Color("7fc45c")
		"射手":
			return Color("f2c14e")
		"刺客":
			return Color("c86a9a")
	return FILL_JOIN


# ---------------- 游戏内 IP 键盘 ----------------

func _ip_key(ch: String) -> void:
	if ip_text.length() >= 15:
		return
	if ch == ".":
		if ip_text == "" or ip_text.ends_with(".") or ip_text.count(".") >= 3:
			return
	else:
		var seg := ip_text.get_slice(".", ip_text.get_slice_count(".") - 1)
		if seg.length() >= 3:
			return
	ip_text += ch
	_refresh_ip_display()


func _ip_back() -> void:
	if ip_text.length() > 0:
		ip_text = ip_text.substr(0, ip_text.length() - 1)
		_refresh_ip_display()


func _ip_clear() -> void:
	ip_text = ""
	_refresh_ip_display()


func _ip_fill(text: String) -> void:
	ip_text = text
	_refresh_ip_display()


func _ip_connect() -> void:
	var ip := ip_text.strip_edges()
	if ip == "":
		set_error("先用下方数字键输入房主 IP（热点一般是 192.168.43.1）")
		return
	if not _valid_ip(ip):
		set_error("IP 格式不对：需要 4 段数字，例如 192.168.43.1")
		return
	# 5.6：标记正在连接，主流程会忽略重复请求。
	joining_ip = ip
	join_room_pressed.emit(ip)


static func _valid_ip(ip: String) -> bool:
	var parts: PackedStringArray = ip.split(".")
	if parts.size() != 4:
		return false
	for p in parts:
		if p == "" or p.length() > 3 or not p.is_valid_int():
			return false
		if int(p) > 255:
			return false
	return true


func _refresh_ip_display() -> void:
	if _ip_display == null:
		return
	if ip_text == "":
		_ip_display.text = "点下方数字键输入房主 IP"
		_ip_display.add_theme_color_override("font_color", Color(0.3, 0.36, 0.3, 0.45))
	else:
		_ip_display.text = ip_text
		_ip_display.add_theme_color_override("font_color", DEEP)


# ---------------- 英雄选择 ----------------

func set_hero_choices(ids: Array, names: Dictionary, infos: Dictionary, current_id: String) -> void:
	hero_ids = ids
	hero_names = names
	hero_infos = infos
	my_index = maxi(0, ids.find(current_id))
	_update_hero_labels()
	_refresh_conflict()


func _peer_role() -> String:
	return _role_of(peer_hero_id) if peer_hero_id != "" else ""


func _blocked(hero_id: String) -> bool:
	# 5.4：队友已选的英雄、以及队友已选英雄的职业，都不能再选（房间内互斥）。
	if peer_hero_id == "":
		return false
	if hero_id == peer_hero_id:
		return true
	var r := _role_of(hero_id)
	return r != "" and r == _peer_role()


func cycle_my_hero() -> void:
	# 5.3：只在当前职业内循环下一位（原来 40 位全循环，换人太慢）。
	# 5.4：跳过队友已占用的英雄/职业；当前职业被队友占满时自动跳到下一个可用职业。
	if hero_ids.is_empty():
		return
	var cur_role := _role_of(my_hero_id())
	var n := hero_ids.size()
	var found := -1
	for step in range(1, n + 1):
		var idx := (my_index + step) % n
		var hid := str(hero_ids[idx])
		if _blocked(hid) or _role_of(hid) != cur_role:
			continue
		found = idx
		break
	if found < 0:
		for step in range(1, n + 1):
			var idx2 := (my_index + step) % n
			if not _blocked(str(hero_ids[idx2])):
				found = idx2
				break
	if found >= 0:
		my_index = found
	_update_hero_labels()
	_refresh_conflict()
	hero_changed.emit(my_hero_id())


func cycle_my_role() -> void:
	# 5.3：切到下一个职业，并落在该职业的第一位英雄。
	# 5.4：跳过队友已占用的职业；该职业第一位英雄也避开队友已选的英雄。
	if hero_ids.is_empty():
		return
	var roles := _role_order()
	if roles.is_empty():
		return
	var pos := maxi(0, roles.find(_role_of(my_hero_id())))
	for step in range(1, roles.size() + 1):
		var next_role := str(roles[(pos + step) % roles.size()])
		if next_role == _peer_role():
			continue
		for i in range(hero_ids.size()):
			var hid := str(hero_ids[i])
			if _role_of(hid) == next_role and not _blocked(hid):
				my_index = i
				_update_hero_labels()
				_refresh_conflict()
				hero_changed.emit(my_hero_id())
				return


func _role_of(hero_id: String) -> String:
	var info: Dictionary = hero_infos.get(hero_id, {})
	return str(info.get("role", ""))


func _role_order() -> Array:
	# 固定职业顺序（与 heroes.json 的 6 类一致），只保留本局实际存在的职业。
	var out: Array = []
	for r in ["坦克", "战士", "刺客", "射手", "法师", "辅助"]:
		for id in hero_ids:
			if _role_of(str(id)) == r:
				out.append(r)
				break
	return out


func my_hero_id() -> String:
	if hero_ids.is_empty():
		return ""
	return str(hero_ids[my_index])


func set_peer_hero(id: String) -> void:
	peer_hero_id = id
	_update_hero_labels()
	_refresh_conflict()


func _update_hero_labels() -> void:
	if _my_name_label == null:
		return
	_fill_hero_card(_my_portrait, _my_placeholder, _my_name_label, _my_role_pill, _my_role_label,
		_my_blurb_label, my_hero_id(), "我")
	_fill_hero_card(_peer_portrait, _peer_placeholder, _peer_name_label, _peer_role_pill,
		_peer_role_label, _peer_blurb_label, peer_hero_id, "队友")


func _fill_hero_card(pr: TextureRect, ph: Label, name_l: Label, role_p: PanelContainer,
		role_l: Label, blurb_l: Label, hero_id: String, who: String) -> void:
	if hero_id == "":
		pr.texture = null
		if ph != null:
			ph.visible = true
		name_l.text = "%s：等待加入…" % who
		role_p.visible = false
		blurb_l.text = "队友点「搜索并加入」或输入你的 IP 就能进来。"
		return
	if ph != null:
		ph.visible = false
	var info: Dictionary = hero_infos.get(hero_id, {})
	var name_txt := str(info.get("name", hero_names.get(hero_id, hero_id)))
	name_l.text = "%s：%s" % [who, name_txt]
	var role := str(info.get("role", ""))
	role_p.visible = role != ""
	role_l.text = role
	role_p.add_theme_stylebox_override("panel",
		_style(_role_color(role), Color(1, 1, 1, 0.7), 1.2, 999, 10))
	blurb_l.text = str(info.get("blurb", ""))
	if portraits != null:
		pr.texture = portraits.portrait(hero_id, info.get("fur", Color.WHITE),
			info.get("cream", Color.WHITE), info.get("dark", Color.BLACK),
			info.get("accent", Color.WHITE))


func _refresh_conflict() -> void:
	if _conflict_label == null:
		return
	# 5.4：英雄与职业都必须互斥（原来只查同英雄）。
	var conflict := ""
	if peer_hero_id != "":
		if peer_hero_id == my_hero_id():
			conflict = "双方选了同一英雄，请一方点「换英雄」"
		else:
			var my_role := _role_of(my_hero_id())
			if my_role != "" and my_role == _peer_role():
				conflict = "双方职业重复（都是%s），请一方点「换职业」" % my_role
	_conflict_label.text = conflict
	if _start_btn != null:
		_start_btn.disabled = peer_hero_id == "" or conflict != ""


# ---------------- 视图与状态 ----------------

func set_mode(m5: bool) -> void:
	mode5 = m5
	if _title_label != null:
		_title_label.text = "局域网合作 · %s 双人推塔" % ("5v5" if m5 else "3v3")
	if _mode_pill_label != null:
		_mode_pill_label.text = "5v5" if m5 else "3v3"
	if _mode_pill != null:
		_mode_pill.add_theme_stylebox_override("panel",
			_style(Color("E8894A") if m5 else FILL_JOIN, Color(1, 1, 1, 0.7), 1.2, 999, 10))
	if _mode_switch_btn != null:
		_mode_switch_btn.text = "5v5" if m5 else "3v3"


func lan_scan_hint() -> void:
	status_text = "正在搜索附近的房间… 搜不到就用下方数字键输入房主 IP"
	_refresh_views()


func show_join_view() -> void:
	# 调试/入口：直接切到加入视图（房间列表 + IP 键盘）；同时清掉加入标记，允许重试。
	view = "join"
	joining_ip = ""
	joined = false
	lan_scan_hint()


func _refresh_views() -> void:
	_refresh_diff_buttons()
	_main_box.visible = view == "main"
	_host_box.visible = view == "host_room"
	_join_box.visible = view == "join"
	_status_label.text = error_text if error_text != "" else status_text
	_status_label.add_theme_color_override("font_color", DANGER if error_text != "" else GOLD_DEEP)
	_refresh_conflict()


func set_status(text: String) -> void:
	status_text = text
	error_text = ""
	_refresh_views()


func set_error(text: String) -> void:
	error_text = text
	_refresh_views()


func show_host_room(ips: Array, port: int, hero: String, m5 := false) -> void:
	view = "host_room"
	host_ips = ips
	host_port = port
	mode5 = m5
	set_mode(m5)
	if ips.is_empty():
		_ip_main_label.text = "—"
		_ip_more_label.text = ""
	else:
		_ip_main_label.text = "%s:%d" % [str(ips[0]), port]
		var more: Array = []
		for i in range(1, ips.size()):
			more.append(str(ips[i]))
		_ip_more_label.text = ("其他地址：" + " / ".join(PackedStringArray(more))) if more.size() > 0 else ""
	_wait_label.text = "● 等待队友加入…"
	_start_btn.disabled = true
	_refresh_views()


func set_peer_joined(hero_name: String) -> void:
	_wait_label.text = "● 队友已加入"
	_refresh_views()


func set_rooms(list: Array) -> void:
	var sig := JSON.stringify(list)
	if sig == _last_rooms_sig:
		return
	_last_rooms_sig = sig
	for c in _rooms_box.get_children():
		c.queue_free()
	if list.is_empty():
		_rooms_box.add_child(_mk_label("暂未发现房间。确认双方在同一 WiFi/热点，\n或用下方数字键输入房主 IP（热点一般是 192.168.43.1）。", 21, SUB))
		return
	for r in list:
		var row := PanelContainer.new()
		row.add_theme_stylebox_override("panel", _style(CARD_BG, Color(1, 1, 1, 0.3), 1.0, 14, 14, true))
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 16)
		row.add_child(hb)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 4)
		var name_row := HBoxContainer.new()
		name_row.add_theme_constant_override("separation", 10)
		name_row.add_child(_mk_label(str(r["name"]), 24, DEEP, HORIZONTAL_ALIGNMENT_LEFT))
		var mtext := str(r.get("mode", "3v3"))
		name_row.add_child(_pill(mtext, Color("E8894A") if mtext == "5v5" else FILL_JOIN))
		var dtext := "挑战" if str(r.get("diff", "easy")) == "challenge" else "轻松"
		name_row.add_child(_pill(dtext, CHALLENGE_ON if dtext == "挑战" else EASY_ON))
		info.add_child(name_row)
		info.add_child(_mk_label(str(r["ip"]), 20, SUB, HORIZONTAL_ALIGNMENT_LEFT))
		hb.add_child(info)
		var ip_str := str(r["ip"])
		# 5.6：正在连接/已加入时该行显示「已加入」并禁用，其它行也禁用（防重复点击卡死）。
		var is_mine: bool = joining_ip != "" and ip_str == joining_ip
		var jb := _primary_btn("已加入" if is_mine else "加入", func(): pass, 150, 64, 26, FILL_JOIN)
		jb.disabled = joining_ip != ""
		jb.set_meta("ip", ip_str)
		jb.pressed.connect(_on_room_pressed.bind(ip_str))
		hb.add_child(jb)
		_rooms_box.add_child(row)


func _find_join_btn(n: Node) -> Button:
	if n is Button:
		return n
	for c in n.get_children():
		var r := _find_join_btn(c)
		if r != null:
			return r
	return null


func _on_room_pressed(ip: String) -> void:
	if joining_ip != "":
		return
	# 5.6：点击后立即禁用所有加入按钮，防止重复点击（重复建会话会让对局卡死）。
	joining_ip = ip
	for c in _rooms_box.get_children():
		var jb := _find_join_btn(c)
		if jb != null:
			jb.disabled = true
			if str(jb.get_meta("ip", "")) == ip:
				jb.text = "已加入"
	_refresh_views()
	join_room_pressed.emit(ip)


func enter_joining() -> void:
	view = "join"
	status_text = "正在连接房主…"
	_refresh_views()


func set_joined() -> void:
	# 5.5：加入成功后收起房间列表与 IP 键盘，只留双方英雄卡 + 状态，避免误触。
	view = "joined"
	joined = true
	_refresh_views()


func show_main_view() -> void:
	# 5.6：回到大厅主视图（房主解散房间 / 加入者返回）。
	view = "main"
	joining_ip = ""
	joined = false
	_refresh_views()


func _copy_ip() -> void:
	var txt := _ip_main_label.text if _ip_main_label != null else ""
	if txt == "" or txt == "—":
		return
	DisplayServer.clipboard_set(txt)
	set_status("已复制：%s" % txt)
