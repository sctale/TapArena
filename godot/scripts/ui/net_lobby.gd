class_name NetLobby
extends Control
# 5.2 局域网合作大厅（双人 3v3/5v5 打 AI）——明亮派对风。
# 浅青天空渐变 + 阳光白云丘陵 + 奶油白卡片（金描边轻投影）；
# 主按钮彩色填充白字（房主暖金 / 好友青绿），欢快但不喧闹。

signal create_room_pressed
signal join_room_pressed(ip: String)
signal start_match_pressed
signal leave_pressed
signal hero_changed(hero_id: String)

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

var view := "main"
var status_text := ""
var error_text := ""
var host_ips: Array = []
var host_port := 47777
var hero_ids: Array = []
var hero_names: Dictionary = {}
var my_index := 0
var peer_hero_id := ""
var mode5 := false

var font: Font = null
var anim := 0.0

var _root: VBoxContainer
var _title_label: Label
var _mode_pill: PanelContainer
var _mode_pill_label: Label
var _my_hero_label: Label
var _peer_hero_label: Label
var _conflict_label: Label
var _main_box: HBoxContainer
var _host_box: PanelContainer
var _join_box: VBoxContainer
var _status_label: Label
var _rooms_box: VBoxContainer
var _ip_edit: LineEdit
var _start_btn: Button
var _wait_label: Label
var _ip_main_label: Label
var _ip_more_label: Label
var _ip_title_pill_placeholder: PanelContainer
var _last_rooms_sig := ""


func _ready() -> void:
	font = load("res://assets/fonts/TapArenaCJK.ttf")
	if font == null:
		font = ThemeDB.fallback_font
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
	_root.add_theme_constant_override("separation", 16)
	add_child(_root)

	# 顶行：右侧模式胶囊
	var top_bar := HBoxContainer.new()
	top_bar.add_child(_spacer())
	_mode_pill = _pill("3v3", FILL_JOIN)
	top_bar.add_child(_mode_pill)
	_root.add_child(top_bar)
	_mode_pill_label = _mode_pill.get_child(0)

	# 标题 + 装饰线
	var title_row := HBoxContainer.new()
	title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	title_row.add_theme_constant_override("separation", 26)
	var line_l := ColorRect.new()
	line_l.color = Color(GOLD_DEEP.r, GOLD_DEEP.g, GOLD_DEEP.b, 0.35)
	line_l.custom_minimum_size = Vector2(86, 2)
	line_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(line_l)
	_title_label = _mk_label("局域网合作 · 3v3 双人推塔", 46, GOLD_DEEP)
	_title_label.add_theme_constant_override("outline_size", 6)
	_title_label.add_theme_color_override("font_outline_color", Color(1, 1, 1, 0.75))
	title_row.add_child(_title_label)
	var line_r := ColorRect.new()
	line_r.color = Color(GOLD_DEEP.r, GOLD_DEEP.g, GOLD_DEEP.b, 0.35)
	line_r.custom_minimum_size = Vector2(86, 2)
	line_r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(line_r)
	_root.add_child(title_row)
	_root.add_child(_mk_label("两人各控一名蓝方英雄，其余交给 AI；断线由 AI 接管，可重连回到本局。",
		21, SUB))

	# 英雄选择条：奶油面板 + 草绿左缘
	var hero_panel := PanelContainer.new()
	var hero_sb := _style(CARD_BG, Color(1, 1, 1, 0.3), 1.0, 14, 14, true)
	hero_sb.border_width_left = 5
	hero_sb.border_color = Color(GREEN_TXT.r, GREEN_TXT.g, GREEN_TXT.b, 0.75)
	hero_panel.add_theme_stylebox_override("panel", hero_sb)
	var hero_bar := HBoxContainer.new()
	hero_bar.add_theme_constant_override("separation", 16)
	hero_panel.add_child(hero_bar)
	_my_hero_label = _mk_label("我的英雄：—", 25, DEEP, HORIZONTAL_ALIGNMENT_LEFT)
	_my_hero_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hero_bar.add_child(_my_hero_label)
	var change_btn := _ghost_btn("换英雄", func(): cycle_my_hero(), GREEN_TXT, 190, 52, 23)
	hero_bar.add_child(change_btn)
	_peer_hero_label = _mk_label("队友：等待加入", 23, MIDTXT, HORIZONTAL_ALIGNMENT_RIGHT)
	_peer_hero_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hero_bar.add_child(_peer_hero_label)
	_root.add_child(hero_panel)
	_conflict_label = _mk_label("", 21, DANGER)
	_root.add_child(_conflict_label)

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

	# ---- 房主等待视图 ----
	_host_box = PanelContainer.new()
	_host_box.add_theme_stylebox_override("panel", _style(CARD_BG, CARD_EDGE, 1.8, 20, 30, true))
	_root.add_child(_host_box)
	var host_v := VBoxContainer.new()
	host_v.add_theme_constant_override("separation", 14)
	_host_box.add_child(host_v)
	var host_title_row := HBoxContainer.new()
	host_title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	host_title_row.add_theme_constant_override("separation", 16)
	host_title_row.add_child(_mk_label("房间已创建", 34, GOLD_DEEP))
	_ip_title_pill_placeholder = _pill("3v3", FILL_JOIN)
	host_title_row.add_child(_ip_title_pill_placeholder)
	host_v.add_child(host_title_row)
	host_v.add_child(_mk_label("让队友点「搜索并加入」，或直接抄下面的地址", 20, MIDTXT))
	_ip_main_label = _mk_label("—", 36, DEEP)
	host_v.add_child(_ip_main_label)
	_ip_more_label = _mk_label("", 19, SUB)
	host_v.add_child(_ip_more_label)
	host_v.add_child(_hssep())
	_wait_label = _mk_label("● 等待队友加入…", 25, GREEN_TXT)
	host_v.add_child(_wait_label)
	var host_btn_row := HBoxContainer.new()
	host_btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	host_btn_row.add_theme_constant_override("separation", 26)
	_start_btn = _primary_btn("出发！", func(): start_match_pressed.emit(), 340, 84)
	_start_btn.disabled = true
	host_btn_row.add_child(_start_btn)
	host_btn_row.add_child(_ghost_btn("解散房间", func(): leave_pressed.emit(), DANGER, 200, 84, 26))
	host_v.add_child(host_btn_row)

	# ---- 加入视图 ----
	_join_box = VBoxContainer.new()
	_join_box.add_theme_constant_override("separation", 12)
	_root.add_child(_join_box)
	var join_head := HBoxContainer.new()
	join_head.add_theme_constant_override("separation", 14)
	join_head.add_child(_mk_label("附近的房间", 24, MIDTXT, HORIZONTAL_ALIGNMENT_LEFT))
	join_head.add_child(_spacer())
	join_head.add_child(_ghost_btn("← 返回", func():
		view = "main"
		_refresh_views(), DEEP, 150, 52, 22))
	_join_box.add_child(join_head)
	_rooms_box = VBoxContainer.new()
	_rooms_box.add_theme_constant_override("separation", 10)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 330)
	scroll.add_child(_rooms_box)
	_join_box.add_child(scroll)
	_join_box.add_child(_hssep())
	var manual_row := HBoxContainer.new()
	manual_row.add_theme_constant_override("separation", 14)
	_ip_edit = LineEdit.new()
	_ip_edit.placeholder_text = "手动输入房主 IP（热点一般是 192.168.43.1）"
	_ip_edit.custom_minimum_size = Vector2(0, 66)
	_ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ip_edit.add_theme_font_override("font", font)
	_ip_edit.add_theme_font_size_override("font_size", 26)
	_ip_edit.add_theme_color_override("font_color", DEEP)
	_ip_edit.add_theme_color_override("font_placeholder_color", Color(0.3, 0.36, 0.3, 0.45))
	_ip_edit.add_theme_stylebox_override("normal", _style(Color(1, 1, 1, 0.75), Color(0.3, 0.36, 0.3, 0.22), 1.2, 12, 12))
	_ip_edit.add_theme_stylebox_override("focus", _style(Color(1, 1, 1, 0.9), Color(GOLD.r, GOLD.g, GOLD.b, 0.7), 1.6, 12, 12))
	manual_row.add_child(_ip_edit)
	manual_row.add_child(_primary_btn("连接", func():
		var ip := _ip_edit.text.strip_edges()
		if ip != "":
			join_room_pressed.emit(ip), 180, 66, 26, FILL_JOIN))
	_join_box.add_child(manual_row)

	# 底部：返回 + 状态
	var bottom_row := HBoxContainer.new()
	bottom_row.add_theme_constant_override("separation", 16)
	bottom_row.add_child(_ghost_btn("← 返回首页", func(): leave_pressed.emit(), DEEP, 190, 52, 22))
	bottom_row.add_child(_spacer())
	_status_label = _mk_label("", 22, GOLD_DEEP)
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom_row.add_child(_status_label)
	_root.add_child(bottom_row)
	_refresh_views()


# ---------------- 英雄选择 ----------------

func set_hero_choices(ids: Array, names: Dictionary, current_id: String) -> void:
	hero_ids = ids
	hero_names = names
	my_index = maxi(0, ids.find(current_id))
	_update_hero_labels()
	_refresh_conflict()


func cycle_my_hero() -> void:
	if hero_ids.is_empty():
		return
	my_index = (my_index + 1) % hero_ids.size()
	_update_hero_labels()
	_refresh_conflict()
	hero_changed.emit(my_hero_id())


func my_hero_id() -> String:
	if hero_ids.is_empty():
		return ""
	return str(hero_ids[my_index])


func set_peer_hero(id: String) -> void:
	peer_hero_id = id
	_update_hero_labels()
	_refresh_conflict()


func _update_hero_labels() -> void:
	if _my_hero_label == null:
		return
	var mine := my_hero_id()
	_my_hero_label.text = "我的英雄：%s" % str(hero_names.get(mine, mine))
	if peer_hero_id == "":
		_peer_hero_label.text = "队友：等待加入"
	else:
		_peer_hero_label.text = "队友：%s" % str(hero_names.get(peer_hero_id, peer_hero_id))


func _refresh_conflict() -> void:
	if _conflict_label == null:
		return
	var conflict: bool = peer_hero_id != "" and peer_hero_id == my_hero_id()
	_conflict_label.text = "双方选了同一英雄，请一方点「换英雄」" if conflict else ""
	if _start_btn != null:
		_start_btn.disabled = peer_hero_id == "" or conflict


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


func lan_scan_hint() -> void:
	status_text = "正在搜索附近的房间… 搜不到就手动输入房主 IP（热点地址一般是 192.168.43.1）"
	_refresh_views()


func _refresh_views() -> void:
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
		_rooms_box.add_child(_mk_label("暂未发现房间。确认双方在同一 WiFi/热点，\n或用手动 IP 连接（热点一般是 192.168.43.1）。", 21, SUB))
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
		info.add_child(name_row)
		info.add_child(_mk_label(str(r["ip"]), 20, SUB, HORIZONTAL_ALIGNMENT_LEFT))
		hb.add_child(info)
		var jb := _primary_btn("加入", Callable(), 150, 64, 26, FILL_JOIN)
		jb.pressed.connect(_on_room_pressed.bind(str(r["ip"])))
		hb.add_child(jb)
		_rooms_box.add_child(row)


func _on_room_pressed(ip: String) -> void:
	join_room_pressed.emit(ip)


func enter_joining() -> void:
	view = "join"
	status_text = "正在连接房主…"
	_refresh_views()
