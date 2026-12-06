class_name NetLobby
extends Control
# 5.0 局域网合作大厅（3v3 合作打 AI）。
# 视图：main（创建/加入）→ host_room（房主等待）→ 加入端自动进入战斗。
# 使用内置控件 + 项目配色，保持快速可靠；房间发现由 LanDiscovery 提供。

signal create_room_pressed
signal join_room_pressed(ip: String)
signal start_match_pressed
signal leave_pressed

const BG := Color(0.10, 0.14, 0.12)
const PANEL := Color(0.16, 0.21, 0.18)
const GOLD := Color("F2C14E")
const CREAM := Color("F5EFE2")
const GREEN := Color("8FB86B")
const RED := Color("E86A5A")

var view := "main"
var status_text := ""
var error_text := ""
var host_ips: Array = []
var host_port := 47777
var host_hero := ""
var peer_hero := ""
var my_hero := ""
var rooms: Array = []

var font: Font = null
var _root: VBoxContainer
var _main_box: VBoxContainer
var _host_box: VBoxContainer
var _join_box: VBoxContainer
var _title_label: Label
var mode5 := false
var _status_label: Label
var _rooms_box: VBoxContainer
var _ip_edit: LineEdit
var _start_btn: Button
var _peer_label: Label
var _ip_label: Label


func _ready() -> void:
	# 内置控件默认字体没有中文字形（会显示方块乱码），统一换项目 CJK 字体。
	font = load("res://assets/fonts/TapArenaCJK.ttf")
	if font == null:
		font = ThemeDB.fallback_font
	# Node3D 父级下 set_anchors_preset 不会刷新尺寸，显式 anchor+offset（与 HUD 同款）。
	anchor_right = 1.0
	anchor_bottom = 1.0
	offset_left = 0.0
	offset_top = 0.0
	offset_right = 0.0
	offset_bottom = 0.0
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()


func _mk_button(text: String, cb: Callable, color := GREEN) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 96)
	b.add_theme_font_override("font", font)
	b.add_theme_font_size_override("font_size", 34)
	var sb := StyleBoxFlat.new()
	sb.bg_color = color.darkened(0.35)
	sb.border_color = color
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(18)
	b.add_theme_stylebox_override("normal", sb)
	var sb2 := sb.duplicate()
	sb2.bg_color = color.darkened(0.2)
	b.add_theme_stylebox_override("hover", sb2)
	b.add_theme_stylebox_override("pressed", sb2)
	# 禁用态保持描边可见（出发按钮在队友加入前是禁用灰，不能像消失）。
	var sb3 := sb.duplicate()
	sb3.bg_color = color.darkened(0.55)
	sb3.border_color = color.darkened(0.25)
	b.add_theme_stylebox_override("disabled", sb3)
	b.add_theme_color_override("font_disabled_color", Color(CREAM, 0.45))
	b.add_theme_color_override("font_color", CREAM)
	b.pressed.connect(cb)
	return b


func _mk_label(text: String, size := 26, color := CREAM) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _build() -> void:
	var bg := ColorRect.new()
	bg.color = BG
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	add_child(bg)
	var margin := MarginContainer.new()
	margin.anchor_right = 1.0
	margin.anchor_bottom = 1.0
	margin.add_theme_constant_override("margin_left", 80)
	margin.add_theme_constant_override("margin_right", 80)
	margin.add_theme_constant_override("margin_top", 60)
	margin.add_theme_constant_override("margin_bottom", 60)
	add_child(margin)
	_root = VBoxContainer.new()
	_root.add_theme_constant_override("separation", 22)
	margin.add_child(_root)

	_title_label = _mk_label("局域网合作 · 3v3 双人推塔", 44, GOLD)
	_root.add_child(_title_label)
	_root.add_child(_mk_label("两人各控一名蓝方英雄，其余交给 AI；断线由 AI 接管，可重连回到本局。",
		24, Color(CREAM, 0.75)))

	# 主视图
	_main_box = VBoxContainer.new()
	_main_box.add_theme_constant_override("separation", 18)
	_main_box.add_child(_mk_button("创建房间（我来开房）", func(): create_room_pressed.emit(), GOLD))
	_main_box.add_child(_mk_button("加入房间（搜索房间）", func():
		view = "join"
		_refresh_views()
		lan_scan_hint()))
	_main_box.add_child(_mk_button("返回首页", func(): leave_pressed.emit(), RED))
	_root.add_child(_main_box)

	# 房主等待视图
	_host_box = VBoxContainer.new()
	_host_box.add_theme_constant_override("separation", 14)
	_ip_label = _mk_label("", 30, CREAM)
	_host_box.add_child(_ip_label)
	_peer_label = _mk_label("等待队友加入…（让队友在同一 WiFi 或你的热点下，选「加入房间」）", 24, Color(CREAM, 0.8))
	_host_box.add_child(_peer_label)
	_start_btn = _mk_button("出发！（进入战斗）", func(): start_match_pressed.emit(), GOLD)
	_start_btn.disabled = true
	_host_box.add_child(_start_btn)
	_host_box.add_child(_mk_button("解散房间", func(): leave_pressed.emit(), RED))
	_root.add_child(_host_box)

	# 加入视图
	_join_box = VBoxContainer.new()
	_join_box.add_theme_constant_override("separation", 14)
	_rooms_box = VBoxContainer.new()
	_rooms_box.add_theme_constant_override("separation", 10)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 360)
	scroll.add_child(_rooms_box)
	_join_box.add_child(scroll)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	_ip_edit = LineEdit.new()
	_ip_edit.placeholder_text = "手动输入房主 IP（如 192.168.43.1）"
	_ip_edit.custom_minimum_size = Vector2(0, 84)
	_ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ip_edit.add_theme_font_override("font", font)
	_ip_edit.add_theme_font_size_override("font_size", 30)
	hb.add_child(_ip_edit)
	var join_btn := _mk_button("连接", func():
		var ip := _ip_edit.text.strip_edges()
		if ip != "":
			join_room_pressed.emit(ip), GOLD)
	join_btn.custom_minimum_size = Vector2(220, 84)
	hb.add_child(join_btn)
	_join_box.add_child(hb)
	_join_box.add_child(_mk_button("返回", func():
		view = "main"
		_refresh_views(), RED))
	_root.add_child(_join_box)

	_status_label = _mk_label("", 26, GOLD)
	_root.add_child(_status_label)
	_refresh_views()


func lan_scan_hint() -> void:
	status_text = "正在搜索附近的房间… 搜不到就手动输入房主 IP（热点地址一般是 192.168 开头）"
	_refresh_views()


func _refresh_views() -> void:
	_main_box.visible = view == "main"
	_host_box.visible = view == "host_room"
	_join_box.visible = view == "join"
	_status_label.text = error_text if error_text != "" else status_text
	_status_label.add_theme_color_override("font_color", RED if error_text != "" else GOLD)


func set_mode(m5: bool) -> void:
	mode5 = m5
	if _title_label != null:
		_title_label.text = "局域网合作 · %s 双人推塔" % ("5v5" if m5 else "3v3")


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
	host_hero = hero
	mode5 = m5
	set_mode(m5)
	var ip_lines := "
".join(PackedStringArray(ips))
	_ip_label.text = "房间已创建（%s）· 端口 %d
本机 IP（让队友抄 192.168 开头的那个）：
%s" % [
		"5v5" if m5 else "3v3", port, ip_lines]
	_peer_label.text = "等待队友加入…（同一 WiFi 或你的热点下，让队友选「加入房间」）"
	_start_btn.disabled = true
	_refresh_views()


func set_peer_joined(hero: String) -> void:
	peer_hero = hero
	_peer_label.text = "队友已加入：%s · 你的英雄：%s" % [hero, host_hero]
	if hero == host_hero:
		_peer_label.text = "队友和你选了同一个英雄（%s），请一方回首页换英雄后再出发" % hero
		_start_btn.disabled = true
	else:
		_start_btn.disabled = false


var _last_rooms_sig := ""


func set_rooms(list: Array) -> void:
	var sig := JSON.stringify(list)
	if sig == _last_rooms_sig:
		return
	_last_rooms_sig = sig
	rooms = list
	for c in _rooms_box.get_children():
		c.queue_free()
	if list.is_empty():
		_rooms_box.add_child(_mk_label("暂未发现房间，可手动输入房主 IP，或确认双方在同一 WiFi。", 22,
			Color(CREAM, 0.6)))
		return
	for r in list:
		var label := "%s（%s）· %s · 端口 %d" % [str(r["name"]), str(r.get("mode", "3v3")),
			str(r["ip"]), int(r["port"])]
		var btn := _mk_button(label, Callable(), GREEN)
		btn.pressed.connect(_on_room_pressed.bind(str(r["ip"])))
		_rooms_box.add_child(btn)


func _on_room_pressed(ip: String) -> void:
	join_room_pressed.emit(ip)


func set_my_hero(hero: String) -> void:
	my_hero = hero


func enter_joining() -> void:
	view = "join"
	status_text = "正在连接房主…"
	_refresh_views()
