class_name NetOverlay
extends Control
# 5.0 联机对局顶部网络状态胶囊（同步中/等待/接管/异常）。
# 全屏但鼠标穿透，不遮挡摇杆与技能；无消息时零绘制。

var message := ""
var color := Color("F2C14E")
var font: Font = null


func _ready() -> void:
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
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_msg(text: String, c := Color("F2C14E")) -> void:
	if text == message and c == color:
		return
	message = text
	color = c
	queue_redraw()


func _draw() -> void:
	if message == "":
		return
	var vp := size
	var f: Font = font if font != null else ThemeDB.fallback_font
	var fs := int(maxf(22.0, vp.y * 0.024))
	var tw := f.get_string_size(message, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var w := tw + 64.0
	var h := float(fs) * 1.9
	var r := Rect2((vp.x - w) * 0.5, vp.y * 0.035, w, h)
	draw_rect(r, Color(0.06, 0.08, 0.07, 0.82))
	draw_rect(r, Color(color.r, color.g, color.b, 0.85), false, 2.0)
	draw_string(f, Vector2(r.position.x + 32.0, r.position.y + h * 0.5 + float(fs) * 0.36),
		message, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)
