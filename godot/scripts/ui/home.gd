class_name Home
extends Control

# 像素风首页：标题、10 只英雄选人卡片、难度切换、开始按钮。
# 点卡片弹出人物介绍与三技能详情；头像使用 32×32 半身像。

signal start_requested(hero_id: String, difficulty: int, mode_5v5: bool)
signal net_requested
signal ui_click


class GridCanvas extends Control:
	# 只负责画网格内容；由父 Control 的 clip_contents 裁掉视口外的部分。
	var home = null

	func _draw() -> void:
		if home != null:
			home._draw_grid(self)

const HeroPortraitsScript = preload("res://scripts/art/hero_portraits.gd")
const HeroPreviewStageScript = preload("res://scripts/ui/hero_preview_stage.gd")
const GRID_COLS := 5
const GRID_ROWS_VISIBLE := 2
const GOLD := Color("f5c542")
const CREAM := Color("f5eedc")
const PANEL_FILL := Color("2b3531")
const PANEL_DEEP := Color("1f2824")
const PANEL_LIGHT := Color("e8e0cf")
const PANEL_DARK := Color("0f1512")
const INK := Color("221a12")
const GREEN := Color("5aa83c")
const SKY := Color("9fd9f2")
const MODE3_ON := Color("4fc3e8")
const MODE5_ON := Color("f0845c")
const EASY_ON := Color("7fc45c")
const CHALLENGE_ON := Color("e0604f")
const BTN_OFF := Color("4a5a50")
const GRASS := Color("7fc45c")

var all_heroes: Array = []
var heroes: Array = []
var sel_index := 0
var difficulty := 0
var mode_5v5 := false
var font: Font = null
var icons = null
var portraits = null
var detail_open := false
var grid_scroll := 0.0
var drag_active := false
var drag_start := Vector2.ZERO
var drag_start_scroll := 0.0
var drag_moved := false
var grid_clip: Control = null
var grid_canvas: Control = null
var scroll_track: ColorRect = null
var scroll_thumb: ColorRect = null
var scroll_velocity := 0.0
var momentum_active := false
var drag_last_ms := 0

var lbl_title: Label
var lbl_sub: Label
var lbl_start: Label
var lbl_net: Label
var lbl_easy: Label
var lbl_challenge: Label
var lbl_mode3: Label
var lbl_mode5: Label
var lbl_foot: Label
var lbl_hint: Label
var lbl_mode_tag: Label
var lbl_diff_tag: Label
var hero_name_labels: Array = []
var hero_blurb_labels: Array = []

var lbl_detail_name: Label
var lbl_detail_sub: Label
var lbl_detail_blurb: Label
var lbl_detail_tip: Label
var lbl_detail_mode: Label
var lbl_detail_close: Label
var lbl_detail_start: Label
var detail_skill_names: Array = []
var detail_skill_hints: Array = []
var detail_skill_meta: Array = []

var last_tap_frame := -1

# 详情页 3D 展示台与首页动效时间
var preview_stage = null
var preview_rect: TextureRect = null
var lbl_preview_tag: Label
var lbl_preview_hint: Label
var preview_drag := false
var preview_last_x := 0.0
var bg_t := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_right = 1.0
	anchor_bottom = 1.0
	offset_left = 0.0
	offset_top = 0.0
	offset_right = 0.0
	offset_bottom = 0.0
	font = load("res://assets/fonts/TapArenaCJK.ttf")
	if font == null:
		font = ThemeDB.fallback_font
	icons = PixelIcons.shared()
	portraits = HeroPortraits.shared()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_build_grid_layer()
	# 4.51：详情 3D 展示台懒创建——不打开详情不建 SubViewport/图集/灯光。
	_load_heroes()
	_make_labels()
	# 调试：--sel=N 直接选中第 N 张英雄卡，配合 --detail 检查新英雄详情页。
	# 延后执行：main 在 add_child 后还会按 current_hero 覆盖一次 sel_index。
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--sel="):
			_apply_sel_debug.call_deferred(clampi(int(str(a).substr(6)),
				0, maxi(0, heroes.size() - 1)))
	detail_open = "--detail" in OS.get_cmdline_user_args()
	if detail_open:
		# main 在 add_child 之后还会调一次 _apply_mode()，会关掉弹窗；延后一帧再开。
		_open_detail_debug.call_deferred()
	_refresh_labels()
	if "--grid-bottom" in OS.get_cmdline_user_args():
		_set_grid_bottom.call_deferred()
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--grid-scroll="):
			_apply_scroll_debug.call_deferred(float(str(a).substr(14)))
	set_process(true)


func _apply_scroll_debug(v: float) -> void:
	set_grid_scroll(v)


func _set_grid_bottom() -> void:
	set_grid_scroll(max_grid_scroll())


func viewport_size() -> Vector2:
	return get_viewport_rect().size


func _safe() -> Rect2:
	var vp := viewport_size()
	if OS.get_name() != "Android":
		return Rect2(Vector2.ZERO, vp)
	var win := Vector2(get_window().size)
	var sr := DisplayServer.get_display_safe_area()
	if sr.size.x <= 0 or sr.size.y <= 0 or win.x <= 0.0 or win.y <= 0.0:
		return Rect2(Vector2.ZERO, vp)
	var k := vp / win
	return Rect2(Vector2(sr.position) * k, Vector2(sr.size) * k)


func _load_heroes() -> void:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://data/heroes.json"))
	if parsed == null:
		push_error("首页加载 heroes.json 失败")
		return
	all_heroes = parsed.get("heroes", [])
	for d in all_heroes:
		d["fur_c"] = Color.from_string(str(d.get("fur", "#FFFFFF")), Color.WHITE)
		d["dark_c"] = Color.from_string(str(d.get("dark", "#000000")), Color.BLACK)
		d["cream_c"] = Color.from_string(str(d.get("cream", "#FFFFFF")), Color.WHITE)
		d["accent_c"] = Color.from_string(str(d.get("accent", "#FFFFFF")), Color.WHITE)
	_apply_mode()


func _open_detail_debug() -> void:
	detail_open = true
	_ensure_preview_layer()
	_refresh_labels()
	queue_redraw()


func _apply_sel_debug(idx: int) -> void:
	sel_index = clampi(idx, 0, maxi(0, heroes.size() - 1))
	_refresh_labels()
	queue_redraw()


func _apply_mode() -> void:
	# 4.42：3v3 与 5v5 都开放全部英雄（当前 30 位），只是对局人数不同。
	heroes.clear()
	for d in all_heroes:
		heroes.append(d)
	sel_index = clampi(sel_index, 0, maxi(0, heroes.size() - 1))
	grid_scroll = 0.0
	scroll_velocity = 0.0
	momentum_active = false
	preview_drag = false
	detail_open = false


# ---- 布局 ----

func _brand_rect() -> Rect2:
	var safe := _safe()
	return Rect2(safe.position.x + safe.size.x * 0.045, safe.position.y + safe.size.y * 0.022,
		safe.size.x * 0.46, safe.size.y * 0.128)


func _title_rect() -> Rect2:
	var safe := _safe()
	return Rect2(safe.position.x + safe.size.x * 0.062, safe.position.y + safe.size.y * 0.028,
		safe.size.x * 0.42, safe.size.y * 0.082)


func _sub_rect() -> Rect2:
	var safe := _safe()
	return Rect2(safe.position.x + safe.size.x * 0.062, safe.position.y + safe.size.y * 0.110,
		safe.size.x * 0.43, safe.size.y * 0.032)


func _version_rect() -> Rect2:
	var safe := _safe()
	return Rect2(safe.end.x - safe.size.x * 0.235, safe.position.y + safe.size.y * 0.045,
		safe.size.x * 0.19, safe.size.y * 0.036)


func _version_badge_rect() -> Rect2:
	var r := _version_rect()
	return Rect2(r.position - Vector2(10.0, 3.0), r.size + Vector2(20.0, 6.0))


func _grid_rect() -> Rect2:
	var safe := _safe()
	return Rect2(safe.position.x + safe.size.x * 0.045, safe.position.y + safe.size.y * 0.183,
		safe.size.x * 0.91, safe.size.y * 0.545)


func _bar_rect() -> Rect2:
	var safe := _safe()
	return Rect2(safe.position.x + safe.size.x * 0.045, safe.position.y + safe.size.y * 0.750,
		safe.size.x * 0.91, safe.size.y * 0.188)


func _grid_gap() -> float:
	return _grid_rect().size.x * 0.010


func _grid_card_size() -> Vector2:
	# 视口固定两排；第三排起靠滚动，不再把卡片压扁。
	var g := _grid_rect()
	var gap := _grid_gap()
	var cw := (g.size.x - gap * float(GRID_COLS - 1)) / float(GRID_COLS)
	var ch := (g.size.y - gap * float(GRID_ROWS_VISIBLE - 1)) / float(GRID_ROWS_VISIBLE)
	return Vector2(cw, ch)


func _grid_content_h() -> float:
	var cs := _grid_card_size()
	var rows := int(ceil(float(maxi(1, heroes.size())) / float(GRID_COLS)))
	return float(rows) * cs.y + float(maxi(0, rows - 1)) * _grid_gap()


func max_grid_scroll() -> float:
	return maxf(0.0, _grid_content_h() - _grid_rect().size.y)


func _build_grid_layer() -> void:
	# 独立的裁剪层：卡片在子 CanvasItem 里画，视口外的部分由 clip_contents 裁掉。
	grid_clip = Control.new()
	grid_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid_clip.clip_contents = true
	add_child(grid_clip)
	grid_canvas = GridCanvas.new()
	grid_canvas.home = self
	grid_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid_clip.add_child(grid_canvas)
	scroll_track = ColorRect.new()
	scroll_track.color = Color(0, 0, 0, 0.22)
	scroll_track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scroll_track)
	scroll_thumb = ColorRect.new()
	scroll_thumb.color = Color(1, 1, 1, 0.5)
	scroll_thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scroll_thumb)


func _ensure_preview_layer() -> void:
	if preview_stage != null:
		return
	_build_preview_layer()


func _build_preview_layer() -> void:
	# 详情页的 3D 展示台；TextureRect 只负责把 SubViewport 画面贴到弹窗里。
	preview_stage = HeroPreviewStageScript.new()
	preview_stage.name = "HeroPreviewStage"
	add_child(preview_stage)
	preview_rect = TextureRect.new()
	preview_rect.texture = preview_stage.get_texture()
	preview_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview_rect.stretch_mode = TextureRect.STRETCH_SCALE
	preview_rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	preview_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_rect.visible = false
	add_child(preview_rect)


func _layout_grid_layer() -> void:
	if grid_clip == null:
		return
	var g := _grid_rect()
	grid_clip.position = g.position
	grid_clip.size = g.size
	grid_clip.visible = not detail_open
	grid_canvas.size = Vector2(g.size.x, maxf(_grid_content_h(), g.size.y))
	grid_canvas.position = Vector2(0, -grid_scroll)
	grid_canvas.queue_redraw()
	_update_scrollbar()


func _update_scrollbar() -> void:
	if scroll_track == null:
		return
	var g := _grid_rect()
	var ms := max_grid_scroll()
	var show := ms > 0.5 and not detail_open
	scroll_track.visible = show
	scroll_thumb.visible = show
	if not show:
		return
	scroll_track.position = Vector2(g.end.x - 5, g.position.y)
	scroll_track.size = Vector2(4, g.size.y)
	var th := maxf(28.0, g.size.y * g.size.y / maxf(1.0, _grid_content_h()))
	var ty := g.position.y + (g.size.y - th) * clampf(grid_scroll / ms, 0.0, 1.0)
	scroll_thumb.position = Vector2(g.end.x - 5, ty)
	scroll_thumb.size = Vector2(4, th)


func set_grid_scroll(v: float) -> void:
	momentum_active = false
	scroll_velocity = 0.0
	grid_scroll = clampf(v, 0.0, max_grid_scroll())
	if grid_canvas != null:
		grid_canvas.position.y = -grid_scroll
	_update_scrollbar()
	queue_redraw()


func _process(delta: float) -> void:
	# 首页云层/落叶/按钮呼吸与详情页 3D 展示台的逐帧更新。
	bg_t += delta
	if detail_open:
		if preview_stage != null:
			preview_stage.tick(delta)
	else:
		queue_redraw()
	# 松手后的惯性滚动：连续减速，不再整排吸附。
	if not momentum_active or detail_open or grid_canvas == null:
		return
	var ms := max_grid_scroll()
	if ms <= 0.0:
		momentum_active = false
		return
	var next := grid_scroll + scroll_velocity * delta
	if next <= 0.0 or next >= ms:
		grid_scroll = clampf(next, 0.0, ms)
		scroll_velocity = 0.0
		momentum_active = false
	else:
		grid_scroll = next
		scroll_velocity *= exp(-6.0 * delta)
		if absf(scroll_velocity) < 10.0:
			scroll_velocity = 0.0
			momentum_active = false
	grid_canvas.position.y = -grid_scroll
	_update_scrollbar()


func _panel_on(ci: CanvasItem, r: Rect2, fill: Color) -> void:
	ci.draw_rect(r, fill)
	_outline_on(ci, r, PANEL_LIGHT, 2.0)
	ci.draw_rect(Rect2(r.position.x + 2, r.end.y - 4, r.size.x - 4, 2), PANEL_DARK)
	ci.draw_rect(Rect2(r.end.x - 4, r.position.y + 2, 2, r.size.y - 4), PANEL_DARK)


func _outline_on(ci: CanvasItem, r: Rect2, c: Color, t: float) -> void:
	ci.draw_rect(Rect2(r.position.x, r.position.y, r.size.x, t), c)
	ci.draw_rect(Rect2(r.position.x, r.end.y - t, r.size.x, t), c)
	ci.draw_rect(Rect2(r.position.x, r.position.y, t, r.size.y), c)
	ci.draw_rect(Rect2(r.end.x - t, r.position.y, t, r.size.y), c)


func _draw_grid(ci: Control) -> void:
	# 画在可裁剪的画布上：位置本身随 grid_scroll 移动，滚动时不需要重画 20 张卡。
	var cs := _grid_card_size()
	var gap := _grid_gap()
	var fs := int(_safe().size.y * 0.028)
	for i in range(heroes.size()):
		var col := i % GRID_COLS
		var row := i / GRID_COLS
		var card := Rect2(Vector2(float(col) * (cs.x + gap), float(row) * (cs.y + gap)), cs)
		var selected := i == sel_index
		var d: Dictionary = heroes[i]
		var role_c := _role_color(str(d.get("role", "")))
		if selected:
			ci.draw_rect(Rect2(card.position - Vector2(6, 6), card.size + Vector2(12, 12)),
				Color(1.0, 0.86, 0.40, 0.12 + 0.05 * sin(bg_t * 3.0)))
		_panel_on(ci, card, Color("2f4038") if selected else PANEL_DEEP)
		if selected:
			_outline_on(ci, card, GOLD, 4.0)
		ci.draw_rect(Rect2(card.position.x, card.position.y + 4, 4, card.size.y - 8), role_c)
		var pad := card.size.y * 0.055
		var av := minf(card.size.x - pad * 2.0, card.size.y * 0.66)
		var ar := Rect2(card.get_center().x - av * 0.5, card.position.y + pad, av, av)
		ci.draw_rect(Rect2(ar.position - Vector2(4, 4), ar.size + Vector2(8, 8)), PANEL_DARK)
		var portrait: Texture2D = portraits.portrait(str(d.get("id", "tiger")),
			d.get("fur_c", Color.WHITE), d.get("cream_c", Color.WHITE),
			d.get("dark_c", Color.BLACK), d.get("accent_c", Color.WHITE))
		ci.draw_texture_rect(portrait, ar, false)
		_outline_on(ci, Rect2(ar.position - Vector2(2, 2), ar.size + Vector2(4, 4)),
			GOLD if selected else Color(0.86, 0.93, 0.84, 0.35), 2.0)
		ci.draw_rect(Rect2(card.position.x + 8, card.end.y - 8, card.size.x - 16, 3),
			d.get("accent_c", GOLD))
		var nr := Rect2(card.position.x, card.position.y + av + pad * 0.7,
			card.size.x, card.size.y * 0.19)
		ci.draw_rect(Rect2(nr.position.x + 6, nr.position.y - 2,
			nr.size.x - 12, nr.size.y + 4), Color(0.04, 0.07, 0.06, 0.42))
		var label := "%s · %s" % [str(d.get("name", "?")), str(d.get("role", ""))]
		var baseline := nr.position.y + nr.size.y * 0.5 + float(fs) * 0.36
		ci.draw_string(font, Vector2(nr.position.x, baseline), label,
			HORIZONTAL_ALIGNMENT_CENTER, nr.size.x, fs, GOLD if selected else CREAM)
		# 难度小菱点：1–3 颗，金色表示难度。
		var diff := clampi(int(d.get("difficulty", 1)), 1, 3)
		for k in range(3):
			var dx := card.end.x - 12.0 - float(k) * 10.0
			var dy := card.position.y + 13.0
			ci.draw_colored_polygon(PackedVector2Array([
				Vector2(dx, dy - 4), Vector2(dx + 3, dy),
				Vector2(dx, dy + 4), Vector2(dx - 3, dy),
			]), GOLD if k < diff else Color(0, 0, 0, 0.35))
		if selected:
			var tag := Rect2(card.position.x + 8, card.position.y + 8,
				card.size.x * 0.27, card.size.y * 0.075)
			ci.draw_rect(tag, GOLD)
			ci.draw_string(font, Vector2(tag.position.x, tag.position.y + tag.size.y * 0.78),
				"已选", HORIZONTAL_ALIGNMENT_CENTER, tag.size.x, int(float(fs) * 0.60), INK)


func _card_fully_visible(card: Rect2) -> bool:
	var g := _grid_rect()
	return card.position.y >= g.position.y - 0.5 and card.end.y <= g.end.y + 0.5 		and card.position.x >= g.position.x - 0.5 and card.end.x <= g.end.x + 0.5


func card_rect(i: int) -> Rect2:
	var g := _grid_rect()
	var gap := _grid_gap()
	var cs := _grid_card_size()
	var col := i % GRID_COLS
	var row := i / GRID_COLS
	return Rect2(Vector2(g.position.x + float(col) * (cs.x + gap),
		g.position.y + float(row) * (cs.y + gap) - grid_scroll), cs)


func mode3_rect() -> Rect2:
	var b := _bar_rect()
	return Rect2(b.position.x + b.size.x * 0.02, b.position.y + b.size.y * 0.30,
		b.size.x * 0.075, b.size.y * 0.58)


func mode5_rect() -> Rect2:
	var r := mode3_rect()
	return Rect2(r.end.x + r.size.x * 0.10, r.position.y, r.size.x, r.size.y)


func easy_rect() -> Rect2:
	var b := _bar_rect()
	return Rect2(b.position.x + b.size.x * 0.30, b.position.y + b.size.y * 0.30,
		b.size.x * 0.095, b.size.y * 0.58)


func challenge_rect() -> Rect2:
	var r := easy_rect()
	return Rect2(r.end.x + r.size.x * 0.08, r.position.y, r.size.x, r.size.y)


func start_rect() -> Rect2:
	var b := _bar_rect()
	var w := b.size.x * 0.22
	return Rect2(b.end.x - b.size.x * 0.02 - w, b.position.y + b.size.y * 0.30,
		w, b.size.y * 0.58)


func net_rect() -> Rect2:
	# 5.0 局域网合作入口：模式与难度按钮之间的空白带。
	var b := _bar_rect()
	return Rect2(b.position.x + b.size.x * 0.195, b.position.y + b.size.y * 0.30,
		b.size.x * 0.095, b.size.y * 0.58)


func hint_rect() -> Rect2:
	var b := _bar_rect()
	return Rect2(b.position.x + b.size.x * 0.515, b.position.y + b.size.y * 0.36,
		b.size.x * 0.225, b.size.y * 0.46)


func mode_tag_rect() -> Rect2:
	var b := _bar_rect()
	return Rect2(b.position.x + b.size.x * 0.02, b.position.y + b.size.y * 0.06,
		b.size.x * 0.15, b.size.y * 0.20)


func diff_tag_rect() -> Rect2:
	var b := _bar_rect()
	return Rect2(b.position.x + b.size.x * 0.30, b.position.y + b.size.y * 0.06,
		b.size.x * 0.15, b.size.y * 0.20)


func detail_rect() -> Rect2:
	# 4.14.1：弹窗收窄到 0.62，整体更紧凑，仍保证 1080p 下三行技能不叠字。
	var safe := _safe()
	var w := safe.size.x * 0.62
	var h := safe.size.y * 0.64
	return Rect2(safe.position.x + (safe.size.x - w) * 0.5,
		safe.position.y + safe.size.y * 0.14, w, h)


func detail_portrait_rect() -> Rect2:
	var d := detail_rect()
	var side := minf(d.size.x * 0.32, d.size.y * 0.58)
	return Rect2(d.position.x + d.size.x * 0.035, d.position.y + d.size.y * 0.10,
		side, side)


func detail_text_x() -> float:
	var d := detail_rect()
	return detail_portrait_rect().end.x + d.size.x * 0.035


func detail_skill_rect(i: int) -> Rect2:
	var d := detail_rect()
	var x := detail_text_x()
	var w := d.end.x - x - d.size.x * 0.035
	var rh := d.size.y * 0.105
	return Rect2(x, d.position.y + d.size.y * (0.335 + float(i) * 0.125), w, rh)


func detail_tip_rect() -> Rect2:
	var d := detail_rect()
	return Rect2(detail_text_x(), d.end.y - d.size.y * 0.195,
		d.end.x - detail_text_x() - d.size.x * 0.035, d.size.y * 0.042)


func detail_close_rect() -> Rect2:
	# 底部左侧次级按钮「返回列表」。
	var d := detail_rect()
	return Rect2(d.position.x + d.size.x * 0.035, d.end.y - d.size.y * 0.125,
		d.size.x * 0.28, d.size.y * 0.105)


func detail_start_rect() -> Rect2:
	# 底部右侧主按钮「带它出发」。
	var d := detail_rect()
	return Rect2(d.end.x - d.size.x * 0.035 - d.size.x * 0.37, d.end.y - d.size.y * 0.125,
		d.size.x * 0.37, d.size.y * 0.105)


func detail_mode_rect() -> Rect2:
	var d := detail_rect()
	var x0 := detail_close_rect().end.x + d.size.x * 0.012
	var x1 := detail_start_rect().position.x - d.size.x * 0.012
	return Rect2(x0, d.end.y - d.size.y * 0.118, maxf(20.0, x1 - x0), d.size.y * 0.095)


# ---- 文本 ----

func _mk_label(size: int, color: Color, align := HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0.05, 0.04, 0.03, 0.8))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(l)
	return l


func _make_labels() -> void:
	var h := _safe().size.y
	lbl_title = _mk_label(int(h * 0.072), GOLD, HORIZONTAL_ALIGNMENT_LEFT)
	lbl_sub = _mk_label(int(h * 0.026), Color(1, 0.97, 0.88, 0.92), HORIZONTAL_ALIGNMENT_LEFT)
	lbl_start = _mk_label(int(h * 0.040), INK)
	lbl_net = _mk_label(int(h * 0.030), CREAM)
	lbl_easy = _mk_label(int(h * 0.028), INK)
	lbl_challenge = _mk_label(int(h * 0.028), INK)
	lbl_mode3 = _mk_label(int(h * 0.022), INK)
	lbl_mode5 = _mk_label(int(h * 0.022), INK)
	lbl_hint = _mk_label(int(h * 0.019), Color(1, 1, 1, 0.68))
	lbl_mode_tag = _mk_label(int(h * 0.020), Color(1, 1, 1, 0.62), HORIZONTAL_ALIGNMENT_LEFT)
	lbl_diff_tag = _mk_label(int(h * 0.020), Color(1, 1, 1, 0.62), HORIZONTAL_ALIGNMENT_LEFT)
	lbl_foot = _mk_label(int(h * 0.020), Color(1, 1, 1, 0.72), HORIZONTAL_ALIGNMENT_RIGHT)
	# 详情弹窗文字：人物标题 / 定位 / 介绍 / 三技能。
	lbl_detail_name = _mk_label(int(h * 0.038), GOLD, HORIZONTAL_ALIGNMENT_LEFT)
	lbl_detail_sub = _mk_label(int(h * 0.022), CREAM, HORIZONTAL_ALIGNMENT_LEFT)
	lbl_detail_blurb = _mk_label(int(h * 0.020), Color(0.95, 0.98, 0.92, 0.88), HORIZONTAL_ALIGNMENT_LEFT)
	lbl_detail_blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl_detail_tip = _mk_label(int(h * 0.019), Color(1, 0.94, 0.78, 0.62), HORIZONTAL_ALIGNMENT_LEFT)
	lbl_detail_mode = _mk_label(int(h * 0.021), Color(0.88, 0.95, 0.88, 0.80))
	lbl_detail_close = _mk_label(int(h * 0.026), CREAM, HORIZONTAL_ALIGNMENT_CENTER)
	lbl_detail_start = _mk_label(int(h * 0.036), INK, HORIZONTAL_ALIGNMENT_CENTER)
	lbl_preview_tag = _mk_label(int(h * 0.018), GOLD, HORIZONTAL_ALIGNMENT_LEFT)
	lbl_preview_tag.text = "3D 展示"
	lbl_preview_hint = _mk_label(int(h * 0.017), Color(0.94, 0.98, 0.90, 0.90))
	lbl_preview_hint.text = "拖动旋转 · 自动展示"
	for i in range(3):
		detail_skill_names.append(_mk_label(int(h * 0.026), GOLD, HORIZONTAL_ALIGNMENT_LEFT))
		var hint := _mk_label(int(h * 0.020), Color(0.93, 0.97, 0.91, 0.84), HORIZONTAL_ALIGNMENT_LEFT)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		detail_skill_hints.append(hint)
		detail_skill_meta.append(_mk_label(int(h * 0.0165), Color(0.82, 0.96, 0.88, 0.72),
			HORIZONTAL_ALIGNMENT_RIGHT))


func _place(l: Label, r: Rect2) -> void:
	l.position = r.position
	l.size = r.size


func _place_preview(pr: Rect2) -> void:
	_ensure_preview_layer()
	var h := _safe().size.y
	preview_stage.set_hero(str(heroes[sel_index].get("id", "tiger")), heroes[sel_index])
	preview_stage.set_active(detail_open)
	preview_rect.visible = detail_open
	if preview_rect.visible:
		var inner := pr.grow(-5.0)
		preview_rect.position = inner.position
		preview_rect.size = inner.size
	lbl_preview_tag.visible = detail_open
	_place(lbl_preview_tag, Rect2(pr.position + Vector2(14, 10),
		Vector2(pr.size.x - 28, h * 0.028)))
	lbl_preview_hint.visible = detail_open
	_place(lbl_preview_hint, Rect2(pr.position + Vector2(8, pr.size.y - h * 0.044),
		Vector2(pr.size.x - 16, h * 0.034)))


func _refresh_labels() -> void:
	var safe := _safe()
	var h := safe.size.y
	_place(lbl_title, _title_rect())
	lbl_title.text = "萌兽峡谷"
	_place(lbl_sub, _sub_rect())
	lbl_sub.text = "选一只小动物 · 点开卡片看技能 · 推掉对面的蘑菇塔"

	_place(lbl_mode3, mode3_rect())
	lbl_mode3.text = "3v3"
	lbl_mode3.add_theme_color_override("font_color", INK if not mode_5v5 else CREAM)
	_place(lbl_mode5, mode5_rect())
	lbl_mode5.text = "5v5"
	lbl_mode5.add_theme_color_override("font_color", INK if mode_5v5 else CREAM)
	_place(lbl_easy, easy_rect())
	lbl_easy.text = "轻松"
	lbl_easy.add_theme_color_override("font_color", INK if difficulty == 0 else CREAM)
	_place(lbl_challenge, challenge_rect())
	lbl_challenge.text = "挑战"
	lbl_challenge.add_theme_color_override("font_color", INK if difficulty == 1 else CREAM)
	_place(lbl_mode_tag, mode_tag_rect())
	lbl_mode_tag.text = "模式"
	_place(lbl_diff_tag, diff_tag_rect())
	lbl_diff_tag.text = "难度"
	_place(lbl_net, net_rect())
	lbl_net.text = "联机"
	_place(lbl_start, start_rect())
	lbl_start.text = "开始冒险"
	_place(lbl_hint, hint_rect())
	lbl_hint.text = "%d 位英雄 · 点卡片看技能（上滑看更多）" % heroes.size()
	_place(lbl_foot, _version_rect())
	lbl_foot.text = "v%s · Godot 4.7.2" % str(
		ProjectSettings.get_setting("application/config/version", "dev"))

	var dsel: Dictionary = heroes[sel_index]
	var dr := detail_rect()
	var pr := detail_portrait_rect()
	if detail_open:
		_place_preview(pr)
	else:
		preview_drag = false
		if preview_stage != null:
			preview_stage.set_active(false)
		if preview_rect != null:
			preview_rect.visible = false
		lbl_preview_tag.visible = false
		lbl_preview_hint.visible = false
	var tx := detail_text_x()
	var right_w := dr.end.x - tx - dr.size.x * 0.035
	_place(lbl_detail_name, Rect2(tx, dr.position.y + dr.size.y * 0.045, right_w, h * 0.055))
	lbl_detail_name.text = "%s · %s" % [str(dsel.get("name", "?")), str(dsel.get("title", ""))]
	_place(lbl_detail_sub, Rect2(tx, dr.position.y + dr.size.y * 0.115, right_w, h * 0.035))
	lbl_detail_sub.text = "%s · 生命 %d · 攻击 %d · 射程 %d" % [
		str(dsel.get("role", "")), int(dsel.get("hp", 0)), int(dsel.get("dmg", 0)),
		int(dsel.get("range", 0))]
	_place(lbl_detail_blurb, Rect2(tx, dr.position.y + dr.size.y * 0.165, right_w, h * 0.052))
	lbl_detail_blurb.text = str(dsel.get("blurb", ""))
	_place(lbl_detail_tip, detail_tip_rect())
	lbl_detail_tip.text = "点其他卡片换英雄 · 看完技能再出发"

	var skills: Array = dsel.get("skills", [])
	for i in range(3):
		if i < skills.size():
			var s: Dictionary = skills[i]
			var r := detail_skill_rect(i)
			var icon_w := r.size.y * 0.72
			var sx := r.position.x + icon_w + r.size.y * 0.18
			var text_w := r.end.x - sx - r.size.x * 0.03
			_place(detail_skill_names[i], Rect2(sx, r.position.y + 2.0, text_w * 0.62, r.size.y * 0.40))
			detail_skill_names[i].text = str(s.get("name", ""))
			_place(detail_skill_hints[i], Rect2(sx, r.position.y + r.size.y * 0.42, text_w, r.size.y * 0.52))
			detail_skill_hints[i].text = str(s.get("hint", ""))
			_place(detail_skill_meta[i], Rect2(r.end.x - r.size.x * 0.34, r.position.y,
				r.size.x * 0.32, r.size.y * 0.40))
			# 大招也要显示冷却：2 级解锁 + 实际 CD（整数不显示 .0）。
			var cd_val := float(s.get("cd", 0.0))
			var cd_text := ("冷却 %d 秒" % int(cd_val)) if absf(cd_val - roundf(cd_val)) < 0.05 				else ("冷却 %.1f 秒" % cd_val)
			detail_skill_meta[i].text = ("2 级解锁 · " + cd_text) if s.get("unlock_at_2", false) else cd_text
			for l in [detail_skill_names[i], detail_skill_hints[i], detail_skill_meta[i]]:
				l.visible = detail_open
		else:
			for l in [detail_skill_names[i], detail_skill_hints[i], detail_skill_meta[i]]:
				l.visible = false

	_place(lbl_detail_close, detail_close_rect())
	lbl_detail_close.text = "返回列表"
	_place(lbl_detail_mode, detail_mode_rect())
	lbl_detail_mode.text = ("轻松" if difficulty == 0 else "挑战") + " · " + ("5v5" if mode_5v5 else "3v3")
	_place(lbl_detail_start, detail_start_rect())
	lbl_detail_start.text = "带它出发"

	var main_visible := not detail_open
	for l in [lbl_title, lbl_sub, lbl_start, lbl_easy, lbl_challenge, lbl_mode3, lbl_mode5,
			lbl_hint, lbl_foot, lbl_mode_tag, lbl_diff_tag]:
		l.visible = main_visible
	for l in [lbl_detail_name, lbl_detail_sub, lbl_detail_blurb, lbl_detail_tip,
			lbl_detail_mode, lbl_detail_close, lbl_detail_start]:
		l.visible = detail_open
	_layout_grid_layer()


# ---- 绘制 ----

func _draw() -> void:
	var vp := viewport_size()
	var horizon := vp.y * 0.70
	# 粉彩渐变天空：顶部青蓝 → 地平线近白，贴合参考图的柔和背景。
	for i in range(6):
		var t := float(i) / 5.0
		draw_rect(Rect2(0, horizon * t, vp.x, horizon / 5.0 + 1.0), SKY.lerp(Color("e6f7fd"), t))
	draw_rect(Rect2(0, horizon, vp.x, vp.y - horizon), GRASS)
	draw_rect(Rect2(0, horizon - 8.0, vp.x, 8.0), Color("5f9e45"))
	# 远处的暖阳与缓慢漂移的云层。
	var sun_c := Vector2(vp.x * 0.88, vp.y * 0.085)
	draw_circle(sun_c, vp.y * 0.115, Color(1.0, 0.95, 0.75, 0.14))
	draw_circle(sun_c, vp.y * 0.078, Color(1.0, 0.93, 0.66, 0.28))
	draw_circle(sun_c, vp.y * 0.044, Color(1.0, 0.91, 0.60, 0.60))
	var drift := fmod(bg_t * 8.0, vp.x * 1.15)
	for i in range(7):
		var cx := fmod(vp.x * (0.06 + float(i) * 0.145) + drift, vp.x * 1.10) - vp.x * 0.04
		var cy := vp.y * (0.10 + float(i % 3) * 0.035)
		draw_rect(Rect2(cx, cy, vp.x * 0.075, vp.y * 0.035), Color(1, 1, 1, 0.72))
		draw_rect(Rect2(cx + vp.x * 0.018, cy - vp.y * 0.022, vp.x * 0.042, vp.y * 0.025),
			Color(1, 1, 1, 0.72))
	# 空中漂浮的小叶片，给首页一点生气（画在卡片下层）。
	for i in range(9):
		var lt := bg_t * 0.35 + float(i) * 1.7
		var lx := vp.x * (0.05 + float(i) * 0.112) + sin(lt * 0.8) * vp.x * 0.014
		var ly := vp.y * (0.25 + float(i % 4) * 0.065) + cos(lt * 1.1) * vp.y * 0.020
		draw_colored_polygon(PackedVector2Array([
			Vector2(lx, ly - vp.y * 0.006), Vector2(lx + vp.x * 0.004, ly),
			Vector2(lx, ly + vp.y * 0.006), Vector2(lx - vp.x * 0.004, ly),
		]), Color(0.42, 0.66, 0.30, 0.30))
	# 底部草方块装饰
	for i in range(10):
		var bx := vp.x * (0.03 + float(i) * 0.10)
		var by := horizon + vp.y * (0.03 + float(i % 2) * 0.04)
		draw_rect(Rect2(bx, by, vp.x * 0.035, vp.y * 0.03), Color("6fb84f"))
		draw_rect(Rect2(bx, by, vp.x * 0.035, vp.y * 0.008), Color("7fbf5a"))

	var safe := _safe()
	var brand := _brand_rect()
	_panel(brand, PANEL_FILL)
	draw_rect(Rect2(brand.position.x, brand.position.y, 6, brand.size.y), GOLD)
	draw_rect(Rect2(brand.position.x + 6, brand.position.y, 2, brand.size.y), Color(0.05, 0.08, 0.06, 0.30))
	_panel(_version_badge_rect(), PANEL_DEEP)

	_panel(_bar_rect(), PANEL_DEEP)

	var nr := net_rect()
	draw_rect(nr, Color("3f7d8c"))
	_outline(nr, PANEL_DARK, 3.0)
	draw_rect(Rect2(nr.position + Vector2(4, 4), Vector2(nr.size.x - 8, 3)),
		Color(1, 1, 1, 0.30))
	var start := start_rect()
	draw_rect(Rect2(start.position - Vector2(6, 6), start.size + Vector2(12, 12)),
		Color(1.0, 0.86, 0.40, 0.10 + 0.06 * sin(bg_t * 2.6)))
	draw_rect(start, GOLD)
	_outline(start, PANEL_DARK, 4.0)
	draw_rect(Rect2(start.position + Vector2(4, 4), Vector2(start.size.x - 8, 3)),
		Color(1, 1, 1, 0.45))
	var play_c := Vector2(start.position.x + start.size.x * 0.10, start.get_center().y)
	var tri := PackedVector2Array([
		play_c + Vector2(-8, -11), play_c + Vector2(-8, 11), play_c + Vector2(12, 0),
	])
	draw_colored_polygon(tri, PANEL_DARK)

	var m3 := mode3_rect()
	draw_rect(m3, BTN_OFF if mode_5v5 else MODE3_ON)
	_outline(m3, PANEL_DARK, 3.0)
	var m5 := mode5_rect()
	draw_rect(m5, MODE5_ON if mode_5v5 else BTN_OFF)
	_outline(m5, PANEL_DARK, 3.0)
	var er := easy_rect()
	draw_rect(er, EASY_ON if difficulty == 0 else BTN_OFF)
	_outline(er, PANEL_DARK, 3.0)
	var cr := challenge_rect()
	draw_rect(cr, CHALLENGE_ON if difficulty == 1 else BTN_OFF)
	_outline(cr, PANEL_DARK, 3.0)
	for pair in [[m3, not mode_5v5], [m5, mode_5v5], [er, difficulty == 0], [cr, difficulty == 1]]:
		if bool(pair[1]):
			var br: Rect2 = pair[0]
			draw_rect(Rect2(br.position.x + 4, br.end.y - 6, br.size.x - 8, 4),
				Color(1, 1, 1, 0.38))

	if detail_open:
		_draw_detail()


func _draw_detail() -> void:
	var vp := viewport_size()
	draw_rect(Rect2(Vector2.ZERO, vp), Color(0.02, 0.05, 0.04, 0.76))
	var d := detail_rect()
	_panel(d, PANEL_FILL)
	_outline(d, GOLD, 3.0)

	var dsel: Dictionary = heroes[sel_index]
	var pr := detail_portrait_rect()
	# 3D 舞台：TextureRect 会盖住 pr 内部，深色底与金边画在外圈。
	var stage_glow := Color(1.0, 0.86, 0.46, 0.18 + 0.06 * sin(bg_t * 2.2))
	draw_rect(Rect2(pr.position - Vector2(12, 12), pr.size + Vector2(24, 24)), stage_glow)
	draw_rect(Rect2(pr.position - Vector2(9, 9), pr.size + Vector2(18, 18)), PANEL_DARK)
	draw_rect(Rect2(pr.position - Vector2(4, 4), pr.size + Vector2(8, 8)),
		Color(1.0, 0.86, 0.46, 0.42))
	_outline(Rect2(pr.position - Vector2(4, 4), pr.size + Vector2(8, 8)), GOLD, 3.0)
	for corner in [[0, 0], [1, 0], [0, 1], [1, 1]]:
		var lx := pr.position.x - 8.0 if int(corner[0]) == 0 else pr.end.x + 2.0
		var ly := pr.position.y - 8.0 if int(corner[1]) == 0 else pr.end.y + 2.0
		draw_rect(Rect2(lx, ly, 16, 2), GOLD)
		draw_rect(Rect2(lx if int(corner[0]) == 0 else lx + 14, ly if int(corner[1]) == 0 else ly - 14, 2, 16), GOLD)

	var tx := detail_text_x()
	var right_w := d.end.x - tx - d.size.x * 0.035
	# 定位药丸：角色色左条 + 半透明底，让「生命/攻击/射程」一眼分组。
	var role_c := _role_color(str(dsel.get("role", "")))
	var sub_px := int(vp.y * 0.022)
	var sub_w := minf(right_w + 4.0, font.get_string_size(lbl_detail_sub.text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, sub_px).x + 26.0)
	var pill := Rect2(tx - 4, d.position.y + d.size.y * 0.112, sub_w, vp.y * 0.041)
	draw_rect(pill, Color(role_c.r, role_c.g, role_c.b, 0.18))
	draw_rect(Rect2(pill.position.x, pill.position.y, 4, pill.size.y), role_c)
	_outline(pill, Color(role_c.r, role_c.g, role_c.b, 0.48), 1.0)
	draw_rect(Rect2(tx - 10, d.position.y + d.size.y * 0.04, 3,
		d.size.y * 0.56), Color(0.95, 0.84, 0.54, 0.55))
	# 技能小节标题：填住介绍与技能行之间的空白，层级更清楚。
	var sec_y := d.position.y + d.size.y * 0.245
	draw_rect(Rect2(tx, sec_y, right_w, 1), Color(1, 1, 1, 0.10))
	draw_string(font, Vector2(tx, sec_y + vp.y * 0.026), "技能",
		HORIZONTAL_ALIGNMENT_LEFT, -1, int(vp.y * 0.020), Color(0.96, 0.85, 0.55, 0.92))

	var skills: Array = dsel.get("skills", [])
	for i in range(3):
		var r := detail_skill_rect(i)
		draw_rect(r, Color(0.10, 0.20, 0.17, 0.92))
		_outline(r, Color(0.72, 0.82, 0.70, 0.22), 1.0)
		if i < skills.size():
			var s: Dictionary = skills[i]
			var isz := r.size.y * 0.72
			var ir := Rect2(r.position.x + r.size.y * 0.12, r.position.y + (r.size.y - isz) * 0.5,
				isz, isz)
			var sc: Color = Color.from_string(str(s.get("color", "#FFFFFF")), GOLD)
			draw_rect(Rect2(r.position.x, r.position.y, 4, r.size.y),
				Color(sc.r, sc.g, sc.b, 0.88))
			draw_circle(ir.get_center(), isz * 0.58, Color(sc.r, sc.g, sc.b, 0.22))
			var icon_tex: Texture2D = icons.ult_icon(str(dsel.get("id", "tiger"))) if i == 2 \
				else icons.tex("skill_" + str(s.get("kind", "aoe")))
			draw_texture_rect(icon_tex, ir, false)

	var close := detail_close_rect()
	draw_rect(Rect2(d.position.x + d.size.x * 0.035, close.position.y - d.size.y * 0.028,
		d.size.x * 0.93, 2.0), Color(1, 1, 1, 0.12))
	draw_rect(close, PANEL_DEEP)
	_outline(close, Color(0.80, 0.86, 0.76, 0.42), 2.0)
	draw_rect(Rect2(close.position.x + 3, close.position.y + 3, close.size.x - 6, 2),
		Color(1, 1, 1, 0.12))
	var go := detail_start_rect()
	draw_rect(go, GOLD)
	_outline(go, PANEL_DARK, 3.0)
	draw_rect(Rect2(go.position + Vector2(5, 4), Vector2(go.size.x - 10, 3)),
		Color(1, 1, 1, 0.45))
	var ts := d.size.y * 0.018
	var play_c := Vector2(go.position.x + go.size.x * 0.10, go.get_center().y)
	draw_colored_polygon(PackedVector2Array([
		play_c + Vector2(-ts, -ts * 1.2), play_c + Vector2(-ts, ts * 1.2),
		play_c + Vector2(ts * 1.4, 0),
	]), PANEL_DARK)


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
		"控制":
			return Color("4fc3e8")
		"射手":
			return Color("f2c14e")
		"刺客":
			return Color("c86a9a")
		"打野":
			return Color("8a9bb0")
		"法坦":
			return Color("5aa8a0")
	return GOLD


func _panel(r: Rect2, fill: Color) -> void:
	draw_rect(r, fill)
	_outline(r, PANEL_LIGHT, 2.0)
	draw_rect(Rect2(r.position.x + 2, r.end.y - 4, r.size.x - 4, 2), PANEL_DARK)
	draw_rect(Rect2(r.end.x - 4, r.position.y + 2, 2, r.size.y - 4), PANEL_DARK)


func _outline(r: Rect2, c: Color, t: float) -> void:
	draw_rect(Rect2(r.position.x, r.position.y, r.size.x, t), c)
	draw_rect(Rect2(r.position.x, r.end.y - t, r.size.x, t), c)
	draw_rect(Rect2(r.position.x, r.position.y, t, r.size.y), c)
	draw_rect(Rect2(r.end.x - t, r.position.y, t, r.size.y), c)


# ---- 输入 ----

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_press(event.position)
		else:
			_release(event.position)
	elif event is InputEventScreenDrag:
		_drag_to(event.position)
	elif event is InputEventMouseButton:
		# Android 上鼠标事件是从触摸模拟出来的，坐标空间可能不同，直接忽略。
		if OS.get_name() == "Android":
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_press(event.position)
			else:
				_release(event.position)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			set_grid_scroll(grid_scroll - _grid_card_size().y * 0.45)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			set_grid_scroll(grid_scroll + _grid_card_size().y * 0.45)
	elif event is InputEventMouseMotion and drag_active:
		_drag_to(event.position)


func _press(pos: Vector2) -> void:
	if detail_open:
		if detail_portrait_rect().has_point(pos):
			preview_drag = true
			preview_last_x = pos.x
			if preview_stage != null:
				preview_stage.dragging = true
			return
		_tap(pos)
		return
	# 只有从网格里按下才可能是滚动；按钮仍按下即生效，保持原来的手感。
	momentum_active = false
	scroll_velocity = 0.0
	drag_active = _grid_rect().has_point(pos)
	drag_start = pos
	drag_start_scroll = grid_scroll
	drag_last_ms = Time.get_ticks_msec()
	drag_moved = false
	if not drag_active:
		_tap(pos)


func _drag_to(pos: Vector2) -> void:
	if preview_drag:
		if preview_stage != null:
			preview_stage.drag(pos.x - preview_last_x)
		preview_last_x = pos.x
		return
	if not drag_active:
		return
	var dy := pos.y - drag_start.y
	if absf(dy) > 6.0:
		drag_moved = true
	if not drag_moved:
		return
	var prev := grid_scroll
	grid_scroll = clampf(drag_start_scroll - dy, 0.0, max_grid_scroll())
	var now := Time.get_ticks_msec()
	var dt := maxf(0.001, float(now - drag_last_ms) / 1000.0)
	if now > drag_last_ms:
		var inst := (grid_scroll - prev) / dt
		scroll_velocity = clampf(lerpf(scroll_velocity, inst, 0.5), -4000.0, 4000.0)
	drag_last_ms = now
	if grid_canvas != null:
		grid_canvas.position.y = -grid_scroll
	_update_scrollbar()


func _release(pos: Vector2) -> void:
	if preview_drag:
		preview_drag = false
		if preview_stage != null:
			preview_stage.dragging = false
		return
	if not drag_active:
		return
	drag_active = false
	if drag_moved:
		momentum_active = absf(scroll_velocity) > 120.0
		if not momentum_active:
			scroll_velocity = 0.0
	else:
		_tap(pos)


func _tap(pos: Vector2) -> void:
	# 同一次物理触摸可能同时产生触摸与模拟鼠标事件，同一帧只处理一次。
	var frame := Engine.get_process_frames()
	if frame == last_tap_frame:
		return
	last_tap_frame = frame

	if detail_open:
		if detail_close_rect().has_point(pos) or not detail_rect().has_point(pos):
			detail_open = false
			ui_click.emit()
			_refresh_labels()
			queue_redraw()
			return
		if detail_start_rect().has_point(pos):
			ui_click.emit()
			start_requested.emit(str(heroes[sel_index].get("id", "tiger")), difficulty, mode_5v5)
			return
		# 弹窗内的技能区不响应点击，避免误触关闭。
		return

	var grid_r := _grid_rect()
	for i in range(heroes.size()):
		var cr := card_rect(i)
		if grid_r.has_point(pos) and cr.has_point(pos) and cr.intersection(grid_r).size.x > 0.0:
			if sel_index != i:
				sel_index = i
				ui_click.emit()
			detail_open = true
			_ensure_preview_layer()
			_refresh_labels()
			queue_redraw()
			return

	if net_rect().has_point(pos):
		ui_click.emit()
		net_requested.emit()
		return
	if mode3_rect().has_point(pos):
		if mode_5v5:
			mode_5v5 = false
			_apply_mode()
			ui_click.emit()
			_refresh_labels()
			queue_redraw()
		return
	if mode5_rect().has_point(pos):
		if not mode_5v5:
			mode_5v5 = true
			_apply_mode()
			ui_click.emit()
			_refresh_labels()
			queue_redraw()
		return
	if easy_rect().has_point(pos):
		if difficulty != 0:
			difficulty = 0
			ui_click.emit()
			_refresh_labels()
			queue_redraw()
		return
	if challenge_rect().has_point(pos):
		if difficulty != 1:
			difficulty = 1
			ui_click.emit()
			_refresh_labels()
			queue_redraw()
		return
	if start_rect().has_point(pos):
		ui_click.emit()
		start_requested.emit(str(heroes[sel_index].get("id", "tiger")), difficulty, mode_5v5)
