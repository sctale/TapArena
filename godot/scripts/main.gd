extends Node3D

# 入口状态机：首页选人 → 战斗 → 暂停/结算 → 回首页。
const BattleSimScript = preload("res://scripts/core/battle_sim.gd")
const BattleViewScript = preload("res://scripts/view/battle_view.gd")
const CameraRigScript = preload("res://scripts/view/camera_rig.gd")
const HudScript = preload("res://scripts/ui/hud.gd")
const InputHubScript = preload("res://scripts/ui/input_hub.gd")
const HomeScript = preload("res://scripts/ui/home.gd")
const SfxScript = preload("res://scripts/core/sfx.gd")
const NetProto = preload("res://scripts/net/net_protocol.gd")
const NetMatchScript = preload("res://scripts/net/net_match.gd")
const NetSessionScript = preload("res://scripts/net/net_session.gd")
const LanDiscoveryScript = preload("res://scripts/net/lan_discovery.gd")
const NetLobbyScript = preload("res://scripts/ui/net_lobby.gd")
const NetOverlayScript = preload("res://scripts/ui/net_overlay.gd")

const SIM_DT := 1.0 / 60.0

var sim = null
var view = null
var cam = null
var hud = null
var input_hub = null
var home = null
var sfx = null
var match_active := false

var paused := false
var hitstop_until_ms := 0
var current_hero := "tiger"
var current_difficulty := 0
var current_seed := 20261107
var current_mode_5v5 := false
var fps_start_ms := 0
# 4.43 性能探针：--perf 时 HUD 显示 + 每 5 秒 logcat 输出；帧时采样窗口用于 p95。
var perf_on := false
var perf_text := ""
var perf_push_ms := 0
var frame_ms_samples: Array = []
var last_p95_ms := 0.0
var perf_draws := 0
var fps_frames := 0
var last_back_ms := 0
var sim_us_total := 0
var sim_frames := 0
var sim_acc := 0.0
var camera_follow := true
# 4.61 死亡观战：当前镜头跟随的队友 uid（-1 = 未观战）。
var spectate_uid := -1
# 4.68：死亡后镜头先在死亡点停留 1 秒展示被击败，再切到队友视角。
var death_hold_until_ms := 0
var was_alive := true
var auto_run := false
var walk_debug := Vector2.ZERO
var dash_auto := false
var cinematic := false
var cinematic_until_ms := 0
var cinematic_flash_until_ms := 0
# 5.0 局域网合作：大厅会话 / 对局锁步 / 发现。
var net_match = null
var net_session = null
var lan = null
var net_lobby = null
var net_overlay = null
var net_peer_hero := ""
var net_active := false
var net_acc := 0.0
var net_fatal_until_ms := 0
var net_join_deadline_ms := 0
# 5.3：结算后「返回房间」用——本局是房主(1)还是队友(2)、队友连的房主 IP。
var net_role := 0
var net_last_host_ip := ""
var hero_names_cache: Dictionary = {}
var hero_infos_cache: Dictionary = {}
var _pending_start_payload := PackedByteArray()


func _ready() -> void:
	# 4.43 温控：菜单/暂停/结算 30 帧，战斗再提到 60；不在 Android 上强制 3D 原生分辨率。
	Engine.max_fps = 30
	DisplayServer.window_set_title("萌兽峡谷 TapArena · Godot")
	if OS.get_name() == "Android":
		# 固定 0.9：像素块边缘仍清晰，3D 像素数 -19%；UI/字体仍按 1920 canvas 原生渲染。
		get_viewport().scaling_3d_scale = 0.9
	var win := get_window()
	if win.has_signal("go_back_requested"):
		win.go_back_requested.connect(_on_go_back_requested)
	fps_start_ms = Time.get_ticks_msec()

	sfx = SfxScript.new()
	sfx.name = "Sfx"
	add_child(sfx)

	var args := OS.get_cmdline_user_args()
	# 调试：--hero=frog 指定英雄，便于逐个检查技能特效。
	for a in args:
		if str(a).begins_with("--hero="):
			current_hero = str(a).substr(7)
		elif str(a) == "--mode=5v5":
			current_mode_5v5 = true
		elif str(a).begins_with("--difficulty="):
			current_difficulty = clampi(int(str(a).substr(13)), 0, 1)
	perf_on = "--perf" in args
	for a in args:
		if str(a).begins_with("--scale3d="):
			get_viewport().scaling_3d_scale = clampf(float(str(a).substr(10)), 0.5, 1.0)
	if "--skip-home" in args or "--top" in args or "--no-hud" in args:
		# 调试：--coop 带一名 P2 队友（单机 sim，但 hud 走联机分支：结算三按钮 / 小地图队友高亮）。
		if "--coop" in args:
			_start_match(current_hero, current_difficulty, current_seed, current_mode_5v5, "fox", 0)
		else:
			_start_match(current_hero, current_difficulty, current_seed, current_mode_5v5)
	else:
		_show_home()
	# 调试：--net-lobby 直接打开联机大厅（核对 UI 与状态提示）；
	# --net-create 进一步直接创建房间（核对房间页/白屏修复）。
	if "--net-create" in args:
		call_deferred("_debug_net_create")
	elif "--net-join-view" in args:
		call_deferred("_debug_net_join_view")
	elif "--net-lobby" in args:
		call_deferred("_open_net_lobby")
	# 调试：--net-auto-start 房主在队友加入后自动出发（双进程 E2E）；--net-join=IP 自动加入。
	for a in args:
		if str(a).begins_with("--net-join="):
			var jip := str(a).substr(11)
			call_deferred("_debug_net_join", jip)
		# --net-diff= 由 _apply_net_diff_arg() 在处理 --net-create 时应用（大厅会从首页同步难度）。


# ---------------- 5.0 局域网合作：大厅与网络 ----------------

func _apply_net_diff_arg() -> void:
	# 5.7：--net-diff= 需在 _open_net_lobby 从首页同步之后应用（否则被 home.difficulty 覆盖）。
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--net-diff="):
			current_difficulty = 1 if str(a).substr(11) == "challenge" else 0
			if net_lobby != null:
				net_lobby.set_diff(current_difficulty)


func _debug_net_create() -> void:
	_open_net_lobby()
	_apply_net_diff_arg()
	_net_create_room()


func _debug_net_join(ip: String) -> void:
	_open_net_lobby()
	_net_join_room(ip)


func _debug_net_join_view() -> void:
	# 调试：直接进加入视图（核对房间列表与游戏内 IP 键盘布局）。
	_open_net_lobby()
	if net_lobby != null:
		net_lobby.show_join_view()


func _open_net_lobby() -> void:
	# 进联机前从首页实时同步：英雄（当前选中卡）、难度、模式——外面选什么就联机什么。
	if home != null:
		current_mode_5v5 = home.mode_5v5
		current_difficulty = home.difficulty
		if home.sel_index >= 0 and home.sel_index < home.heroes.size():
			current_hero = str(home.heroes[home.sel_index].get("id", current_hero))
	_stop_net()
	_clear_scene()
	Engine.max_fps = 30
	match_active = false
	paused = false
	net_lobby = NetLobbyScript.new()
	add_child(net_lobby)
	net_lobby.set_mode(current_mode_5v5)
	net_lobby.set_diff(current_difficulty)
	net_lobby.can_switch_diff = false
	var choices := _hero_choices()
	net_lobby.set_hero_choices(choices["ids"], choices["names"], choices["infos"], current_hero)
	net_lobby.create_room_pressed.connect(_net_create_room)
	net_lobby.join_room_pressed.connect(_net_join_room)
	net_lobby.start_match_pressed.connect(_net_host_start)
	net_lobby.leave_pressed.connect(_show_home)
	net_lobby.close_room_pressed.connect(_net_close_room)
	net_lobby.hero_changed.connect(_net_my_hero_changed)
	net_lobby.mode_changed.connect(_net_mode_changed)
	net_lobby.diff_changed.connect(_net_diff_changed)
	# 5.2：进大厅就开始 UDP 房间发现（此前客户端从未启动发现，列表永远空）。
	_start_lan_client()


func _start_lan_client() -> void:
	if lan != null:
		lan.stop()
	lan = LanDiscoveryScript.new()
	if not lan.start_client():
		lan = null


func _load_hero_cache() -> void:
	if not hero_names_cache.is_empty():
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://data/heroes.json"))
	if parsed == null:
		return
	for d in parsed.get("heroes", []):
		var id := str(d.get("id", ""))
		hero_names_cache[id] = str(d.get("name", ""))
		hero_infos_cache[id] = {
			"name": str(d.get("name", "")),
			"title": str(d.get("title", "")),
			"role": str(d.get("role", "")),
			"blurb": str(d.get("blurb", "")),
			"fur": Color(str(d.get("fur", "#FFFFFF"))),
			"cream": Color(str(d.get("cream", "#FFFFFF"))),
			"dark": Color(str(d.get("dark", "#000000"))),
			"accent": Color(str(d.get("accent", "#FFFFFF"))),
		}


func _hero_choices() -> Dictionary:
	_load_hero_cache()
	var ids: Array = []
	var names: Dictionary = {}
	var infos: Dictionary = {}
	for id in hero_names_cache:
		ids.append(id)
		names[id] = hero_names_cache[id]
		infos[id] = hero_infos_cache.get(id, {})
	return {"ids": ids, "names": names, "infos": infos}


func _hero_name_of(id: String) -> String:
	_load_hero_cache()
	return str(hero_names_cache.get(id, id))


func _hero_role_of(id: String) -> String:
	_load_hero_cache()
	var info: Dictionary = hero_infos_cache.get(id, {})
	return str(info.get("role", ""))


func _net_mode_changed(m5: bool) -> void:
	# 5.4：房主在房间内切换 3v3 / 5v5——更新本机、UDP 房间宣告，并同步给队友。
	current_mode_5v5 = m5
	if net_lobby != null:
		net_lobby.set_mode(m5)
	if lan != null:
		lan.room_info["mode"] = "5v5" if m5 else "3v3"
	if net_session == null:
		return
	var pl := PackedByteArray()
	pl.resize(1)
	pl.encode_u8(0, 1 if m5 else 0)
	var msg := NetProto.pack_msg(NetProto.MSG_MODE, pl)
	if net_session.server_peer != null:
		net_session.send_to(net_session.server_peer, msg, true)
	for p in net_session.clients:
		net_session.send_to(p, msg, true)


func _net_diff_changed(d: int) -> void:
	# 5.7：房主在房间内切换难度——更新本机、UDP 房间宣告，并同步给队友。
	current_difficulty = clampi(d, 0, 1)
	if net_lobby != null:
		net_lobby.set_diff(current_difficulty)
	if lan != null:
		lan.room_info["diff"] = "challenge" if current_difficulty == 1 else "easy"
	if net_session == null:
		return
	var pl := PackedByteArray()
	pl.resize(1)
	pl.encode_u8(0, current_difficulty)
	var msg := NetProto.pack_msg(NetProto.MSG_DIFF, pl)
	if net_session.server_peer != null:
		net_session.send_to(net_session.server_peer, msg, true)
	for p in net_session.clients:
		net_session.send_to(p, msg, true)


func _net_my_hero_changed(hero_id: String) -> void:
	current_hero = hero_id
	if net_session == null:
		return
	var pl := PackedByteArray()
	pl.resize(NetProto.HERO_BYTES)
	_write_hero8(pl, 0, hero_id)
	var msg := NetProto.pack_msg(NetProto.MSG_HERO, pl)
	if net_session.server_peer != null:
		net_session.send_to(net_session.server_peer, msg, true)
	for p in net_session.clients:
		net_session.send_to(p, msg, true)


func _net_create_room() -> void:
	_stop_net_core()
	net_role = 1
	if net_lobby != null:
		net_lobby.can_switch_mode = true
		net_lobby.can_switch_diff = true
	lan = LanDiscoveryScript.new()
	lan.start_host({"name": "萌兽峡谷 · 局域网房间", "port": NetProto.DEFAULT_PORT,
		"state": "waiting", "ver": NetProto.VER,
		"mode": "5v5" if current_mode_5v5 else "3v3",
		"diff": "challenge" if current_difficulty == 1 else "easy"})
	net_session = NetSessionScript.new()
	if not net_session.host(NetProto.DEFAULT_PORT):
		net_session = null
		net_lobby.set_error("创建房间失败：端口被占用，请重试")
		return
	if OS.is_debug_build():
		print("[NET] host ready port=", NetProto.DEFAULT_PORT)
	net_session.message.connect(_net_lobby_message)
	net_session.peer_connected.connect(func(_p):
		if OS.is_debug_build():
			print("[NET] host peer_connected")
		net_lobby.set_status("检测到设备，正在握手…"))
	net_session.peer_disconnected.connect(func(_p):
		net_peer_hero = ""
		if net_lobby != null and net_lobby.view == "host_room":
			net_lobby.show_host_room(LanDiscoveryScript.local_ips(), NetProto.DEFAULT_PORT,
				_hero_name_of(current_hero)))
	net_lobby.show_host_room(LanDiscoveryScript.local_ips(), NetProto.DEFAULT_PORT,
		_hero_name_of(current_hero), current_mode_5v5)


func _net_host_start() -> void:
	if net_session == null or net_peer_hero == "":
		net_lobby.set_error("还没有队友加入")
		return
	if net_lobby != null and net_lobby.my_hero_id() != "":
		current_hero = net_lobby.my_hero_id()
	if net_peer_hero == current_hero:
		net_lobby.set_error("双方英雄重复了，请一方点「换英雄」")
		return
	# 5.4：职业也必须互斥（房间内已提示，这里兜底拦截）。
	var my_role := _hero_role_of(current_hero)
	if my_role != "" and my_role == _hero_role_of(net_peer_hero):
		net_lobby.set_error("双方职业重复了（都是%s），请一方点「换职业」" % my_role)
		return
	if lan != null:
		lan.stop()
		lan = null
	var seedv := int(Time.get_ticks_msec() % 1000000)
	# START：seed u32 + diff u8 + mode u8 + p1 hero 16B + p2 hero 16B = 38B
	var pl := PackedByteArray()
	pl.resize(38)
	pl.encode_u32(0, seedv)
	pl.encode_u8(4, current_difficulty)
	pl.encode_u8(5, 1 if current_mode_5v5 else 0)
	_write_hero8(pl, 6, current_hero)
	_write_hero8(pl, 22, net_peer_hero)
	for p in net_session.clients:
		net_session.send_to(p, NetProto.pack_msg(NetProto.MSG_START, pl), true)
	net_active = true
	_pending_start_payload = pl
	if OS.is_debug_build():
		print("[NET] host starting match p2=", net_peer_hero, " mode5=", current_mode_5v5)
	_start_match(current_hero, current_difficulty, seedv, current_mode_5v5, net_peer_hero, 1)


func _net_close_room() -> void:
	# 5.6：房主解散房间 → 回到大厅主视图（可以重新创建房间），不再直接回首页。
	_stop_net_core()
	_start_lan_client()
	if net_lobby != null:
		net_lobby.can_switch_mode = true
		net_lobby.can_switch_diff = false
		net_lobby.show_main_view()
		net_lobby.set_status("房间已解散，可以重新创建房间")


func _net_join_room(ip: String) -> void:
	# 5.6：忽略重复点击——重复建会话会关掉旧连接，房主侧状态错乱，进游戏后会卡死。
	# 注意不能检查 joining_ip（大厅点击时就已置位），只看「已加入」与「正在连接」。
	if net_lobby != null and net_lobby.joined:
		return
	if net_session != null and net_join_deadline_ms > 0:
		return
	_stop_net_core()
	if net_lobby == null:
		return
	net_role = 2
	net_last_host_ip = ip
	if net_lobby != null:
		net_lobby.can_switch_mode = false
		net_lobby.can_switch_diff = false
	# 保持房间发现继续跑（连接失败时列表还在）。
	_start_lan_client()
	net_session = NetSessionScript.new()
	if not net_session.join(ip, NetProto.DEFAULT_PORT):
		net_session = null
		# 5.5：连接失败要回到加入视图（否则键盘/列表被收起，用户无法重试）。
		net_lobby.show_join_view()
		net_lobby.set_error("连接失败：检查 IP 与同一 WiFi / 热点")
		return
	if OS.is_debug_build():
		print("[NET] client joining ", ip)
	net_session.message.connect(_net_lobby_message)
	net_session.peer_connected.connect(func(_p):
		if OS.is_debug_build():
			print("[NET] client connected, sending hello")
		_net_client_send_hello())
	net_session.peer_disconnected.connect(func(_p):
		if net_lobby == null:
			return
		# 5.5：断开后回到加入视图，用户可以重试。
		net_lobby.show_join_view()
		if net_join_deadline_ms > 0:
			net_lobby.set_error("连接失败：确认两端在同一 WiFi/热点、IP 输入正确")
		else:
			net_lobby.set_error("与房主断开连接，可重新加入"))
	net_join_deadline_ms = Time.get_ticks_msec() + 10000
	net_lobby.enter_joining()


func _net_client_send_hello() -> void:
	if net_session == null or net_session.server_peer == null:
		return
	# HELLO：ver u8 + session u32 + last u32 + hero 16B + hash u32 = 29B
	var pl := PackedByteArray()
	pl.resize(29)
	pl.encode_u8(0, NetProto.VER)
	pl.encode_u32(1, 0)
	pl.encode_u32(5, 0)
	_write_hero8(pl, 9, current_hero)
	pl.encode_u32(25, _app_hash())
	net_session.send_to(net_session.server_peer, NetProto.pack_msg(NetProto.MSG_HELLO, pl), true)


func _write_hero8(buf: PackedByteArray, off: int, hero_id: String) -> void:
	# 5.2：英雄 id 字段 8B → 16B（chameleon 等 9+ 字节 id 之前会被截断）。
	var raw := hero_id.to_utf8_buffer()
	for i in range(NetProto.HERO_BYTES):
		buf[off + i] = raw[i] if i < raw.size() else 0


func _read_hero8(buf: PackedByteArray, off: int) -> String:
	return buf.slice(off, off + NetProto.HERO_BYTES).get_string_from_utf8().strip_edges()


func _app_hash() -> int:
	return NetProto.app_hash(FileAccess.get_file_as_string("res://data/heroes.json"),
		FileAccess.get_file_as_string("res://data/rules.json"))


func _net_lobby_message(peer_obj, _ch: int, data: PackedByteArray) -> void:
	var t: int = NetProto.msg_type(data)
	if OS.is_debug_build():
		print("[NET] lobby msg type=", t)
	var pl: PackedByteArray = NetProto.msg_payload(data)
	if t == NetProto.MSG_HELLO and net_lobby != null:
		# 房主大厅：校验版本/数据，记录队友英雄。
		if pl.size() < 29:
			return
		var ver: int = pl.decode_u8(0)
		var ahash: int = pl.decode_u32(25)
		var hero := _read_hero8(pl, 9)
		if ver != NetProto.VER or ahash != _app_hash():
			net_lobby.set_error("对方游戏版本不一致，请安装同一版本后重试")
			return
		net_peer_hero = hero
		net_lobby.set_peer_hero(hero)
		net_lobby.set_peer_joined(_hero_name_of(hero))
		net_lobby.set_status("")
		# 大厅应答 WELCOME：客户端据此清除连接超时并进入"等待出发"。
		# 载荷 14B（原来 13B 时 offset 10 的 u32 越界，写入失败）。
		var welcome := PackedByteArray()
		welcome.resize(14)
		welcome.encode_u8(0, 0)
		welcome.encode_u32(2, 0)
		welcome.encode_u32(6, 0)
		welcome.encode_u32(10, 0)
		net_session.send_to(peer_obj, NetProto.pack_msg(NetProto.MSG_WELCOME, welcome), true)
		# 5.4：把自己的英雄也告诉队友——客户端据此在右侧显示房主头像/名称/职业/简介。
		var my_pl := PackedByteArray()
		my_pl.resize(NetProto.HERO_BYTES)
		_write_hero8(my_pl, 0, net_lobby.my_hero_id())
		net_session.send_to(peer_obj, NetProto.pack_msg(NetProto.MSG_HERO, my_pl), true)
		# 5.4：把当前模式也告诉队友（房间内可切换，队友后加入也要同步到最新模式）。
		var mode_pl := PackedByteArray()
		mode_pl.resize(1)
		mode_pl.encode_u8(0, 1 if current_mode_5v5 else 0)
		net_session.send_to(peer_obj, NetProto.pack_msg(NetProto.MSG_MODE, mode_pl), true)
		# 5.7：当前难度也发给队友（后加入也要拿到最新难度）。
		var diff_pl := PackedByteArray()
		diff_pl.resize(1)
		diff_pl.encode_u8(0, current_difficulty)
		net_session.send_to(peer_obj, NetProto.pack_msg(NetProto.MSG_DIFF, diff_pl), true)
		if OS.is_debug_build():
			print("[NET] host got HELLO hero=", hero)
		if "--net-auto-start" in OS.get_cmdline_user_args():
			get_tree().create_timer(2.5).timeout.connect(func():
				if net_lobby != null and net_peer_hero != "":
					_net_host_start())
	elif t == NetProto.MSG_HERO and net_lobby != null:
		if pl.size() >= NetProto.HERO_BYTES:
			net_peer_hero = _read_hero8(pl, 0)
			net_lobby.set_peer_hero(net_peer_hero)
			if OS.is_debug_build():
				print("[NET] peer hero updated=", net_peer_hero)
	elif t == NetProto.MSG_WELCOME and net_lobby != null:
		net_join_deadline_ms = 0
		if pl.size() >= 3:
			var ok: int = pl.decode_u8(0)
			if ok == 2:
				net_lobby.set_error("协议版本不一致，请更新到同一版本")
			elif ok == 3:
				net_lobby.set_error("双方游戏数据不一致，请安装同一版本")
			else:
				net_lobby.set_status("已加入房间，等待房主出发…")
				# 5.5：加入成功后收起房间列表与 IP 键盘，避免误触。
				net_lobby.set_joined()
				if "--net-cycle-hero" in OS.get_cmdline_user_args():
					get_tree().create_timer(1.5).timeout.connect(func():
						if net_lobby != null:
							net_lobby.cycle_my_hero())
	elif t == NetProto.MSG_MODE and net_lobby != null:
		# 5.4：房主在房间内切换了 3v3 / 5v5。
		if pl.size() >= 1:
			current_mode_5v5 = pl.decode_u8(0) == 1
			net_lobby.set_mode(current_mode_5v5)
			if OS.is_debug_build():
				print("[NET] peer mode -> ", "5v5" if current_mode_5v5 else "3v3")
	elif t == NetProto.MSG_DIFF and net_lobby != null:
		# 5.7：房主在房间内切换了难度（仅显示；真正开局以 MSG_START 载荷为准）。
		if pl.size() >= 1:
			current_difficulty = clampi(pl.decode_u8(0), 0, 1)
			net_lobby.set_diff(current_difficulty)
			net_lobby.set_status("")
			if OS.is_debug_build():
				print("[NET] peer diff -> ", "challenge" if current_difficulty == 1 else "easy")
	elif t == NetProto.MSG_START and net_lobby != null:
		# 客户端收到出发：按同一参数开局，自己作为 P2。
		if pl.size() < 38:
			return
		var seedv: int = pl.decode_u32(0)
		var diff: int = pl.decode_u8(4)
		var mode5: bool = pl.decode_u8(5) == 1
		var p1 := _read_hero8(pl, 6)
		var p2 := _read_hero8(pl, 22)
		if p2 != current_hero:
			# 房主记录的 P2 与本地不一致（双方数据不同步），拒绝进入。
			net_lobby.set_error("房间英雄信息不一致，请重新加入")
			return
		# 5.4：职业互斥兜底（与房主出发前校验一致）。
		var p2_role := _hero_role_of(p2)
		if p2_role != "" and p2_role == _hero_role_of(p1):
			net_lobby.set_error("双方职业重复了（都是%s），请一方点「换职业」" % p2_role)
			return
		net_active = true
		net_join_deadline_ms = 0
		current_mode_5v5 = mode5
		# 5.7：开局难度以 START 载荷为权威，界面与实际保持一致。
		current_difficulty = clampi(diff, 0, 1)
		if net_lobby != null:
			net_lobby.set_diff(current_difficulty)
		if OS.is_debug_build():
			print("[NET] client starting match p1=", p1, " mode5=", mode5)
		_start_match(p1, diff, seedv, mode5, p2, 2)


func _on_net_status(text: String, color := Color("F2C14E")) -> void:
	if net_overlay != null:
		net_overlay.set_msg(text, color)


func _on_net_fatal(text: String) -> void:
	if OS.is_debug_build():
		print("[NET] FATAL ", text)
	if net_overlay != null:
		net_overlay.set_msg(text, Color("E86A5A"))
	# 5.2：给足时间看清原因（原来 2.2 秒一闪就回首页）。
	net_fatal_until_ms = Time.get_ticks_msec() + 4000


func _on_net_pause(v: bool) -> void:
	if OS.is_debug_build():
		print("[NET] pause=", v)
	paused = v
	if hud != null:
		hud.paused = v
	Engine.max_fps = 30 if v else 60
	Engine.time_scale = 1.0
	if v and net_overlay != null:
		net_overlay.set_msg("已暂停（双方同步）", Color("9BD9F0"))
	elif net_overlay != null:
		net_overlay.set_msg("")


func _stop_net_core() -> void:
	# 只清理网络资源，保留大厅界面（创建/加入房间时复用）。
	if net_match != null:
		net_match.close()
		net_match = null
	if net_session != null:
		net_session.close()
		net_session = null
	if lan != null:
		lan.stop()
		lan = null
	net_overlay = null
	net_active = false
	net_peer_hero = ""
	net_acc = 0.0
	net_fatal_until_ms = 0


func _stop_net() -> void:
	_stop_net_core()
	if net_lobby != null:
		net_lobby.queue_free()
		net_lobby = null


func _clear_scene() -> void:
	for child in get_children():
		if child == sfx:
			continue
		remove_child(child)
		child.queue_free()
	sim = null
	view = null
	cam = null
	hud = null
	input_hub = null
	home = null


func _show_home() -> void:
	_stop_net()
	_clear_scene()
	Engine.max_fps = 30
	match_active = false
	cinematic = false
	paused = false
	Engine.time_scale = 1.0
	hitstop_until_ms = 0
	sim_acc = 0.0
	home = HomeScript.new()
	add_child(home)
	home.mode_5v5 = current_mode_5v5
	home._apply_mode()
	home.difficulty = current_difficulty
	for i in range(home.heroes.size()):
		if str(home.heroes[i].get("id", "")) == current_hero:
			home.sel_index = i
			break
	home._refresh_labels()
	home.start_requested.connect(_on_home_start)
	home.net_requested.connect(_open_net_lobby)
	home.ui_click.connect(_on_ui_click)


func _on_home_start(hero_id: String, difficulty: int, mode_5v5: bool) -> void:
	_start_match(hero_id, difficulty, int(Time.get_ticks_msec() % 1000000), mode_5v5)


func _on_ui_click() -> void:
	if sfx != null:
		sfx.play("click")


func _start_match(hero_id: String, difficulty: int, seed_value: int, mode_5v5 := false,
		p2_hero := "", net_mode := 0) -> void:
	# 5.5：客户端本机英雄是 P2（自己的选择）。沿用 hero_id（房主英雄）会让返回房间后
	# 双方变成同一个英雄。
	current_hero = p2_hero if (net_mode == 2 and p2_hero != "") else hero_id
	current_difficulty = difficulty
	current_seed = seed_value
	current_mode_5v5 = mode_5v5

	_clear_scene()

	Engine.time_scale = 1.0
	paused = false
	cinematic = false
	hitstop_until_ms = 0
	spectate_uid = -1
	death_hold_until_ms = 0
	was_alive = true
	sim_acc = 0.0
	match_active = true
	Engine.max_fps = 60

	sim = BattleSimScript.new()
	sim.setup(hero_id, difficulty, seed_value, mode_5v5, p2_hero)
	if net_mode == 2:
		# 客户端以 P2（自己的英雄）为本机视角。
		sim.set_viewer(sim.player2)

	view = BattleViewScript.new()
	view.process_priority = 0
	add_child(view)
	view.attach(sim)
	if sfx != null:
		view.set_audio_enabled(sfx.enabled)

	cam = CameraRigScript.new()
	add_child(cam)
	var v0 = sim.viewer_hero()
	cam.set_target(Vector3(v0.pos.x, 0, v0.pos.y))
	cam.snap()

	# 调试：`-- --look-base` 把镜头固定在蓝方基地，用于核对素材颜色。
	camera_follow = true
	auto_run = "--auto-run" in OS.get_cmdline_user_args()
	# 调试：`--walk=up|down|left|right|up-right|down-left...` 按固定方向走，用于核对朝向。
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--walk="):
			match str(a).substr(7):
				"up": walk_debug = Vector2(0, -1)
				"down": walk_debug = Vector2(0, 1)
				"left": walk_debug = Vector2(-1, 0)
				"right": walk_debug = Vector2(1, 0)
				"up-right": walk_debug = Vector2(1, -1)
				"up-left": walk_debug = Vector2(-1, -1)
				"down-right": walk_debug = Vector2(1, 1)
				"down-left": walk_debug = Vector2(-1, 1)
			walk_debug = walk_debug.normalized()
	# 调试：移动中不断放 1 技能，检查位移手感和镜头跟随。
	dash_auto = "--dash" in OS.get_cmdline_user_args()
	if "--look-base" in OS.get_cmdline_user_args():
		camera_follow = false
		cam.set_target(Vector3(230, 0, 800))
		cam.snap()
	if "--look-red" in OS.get_cmdline_user_args():
		camera_follow = false
		cam.set_target(Vector3(2770, 0, 800))
		cam.snap()
	if "--look-lane" in OS.get_cmdline_user_args():
		camera_follow = false
		cam.set_target(Vector3(700, 0, 800))
		cam.snap()
	if "--look-tower" in OS.get_cmdline_user_args():
		camera_follow = false
		cam.set_target(Vector3(1900, 0, 800))
		cam.snap()
	# 调试：--look-at=540,3060 对准任意地图坐标，用于 5v5 基地/河道近景核对。
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--look-at="):
			var parts: PackedStringArray = str(a).substr(10).split(",")
			if parts.size() == 2:
				camera_follow = false
				cam.set_target(Vector3(float(parts[0]), 0.0, float(parts[1])))
				cam.snap()
	# 调试：把玩家放到蓝方内塔后方，检查建筑半透明。
	if "--behind" in OS.get_cmdline_user_args():
		sim.player.pos = Vector2(700, 650)
		sim.player.prev_pos = sim.player.pos
		camera_follow = false
		cam.set_target(Vector3(730, 0, 720))
		cam.snap()
	# 调试：直接触发 3 分钟峡谷巨兽，检查模型与推进。
	# 放在 HUD/相机信号连接之后，这样巨兽播报、震屏与变形都能一起验收。
	# 调试：直接升到 2 级并释放大招，检查冷却显示。
	# 调试：--buff 给自己加满巨兽增益，检查英雄随身光环。
	if "--buff" in OS.get_cmdline_user_args():
		sim.team_buff_t[sim.player.team] = 99.0
	# 调试：--tide-buff / --flame-buff 直接挂河道灵兽增益，检查随身特效。
	if "--tide-buff" in OS.get_cmdline_user_args():
		sim.tide_buff_t[int(sim.player.team)] = 99.0
	if "--flame-buff" in OS.get_cmdline_user_args():
		sim.flame_buff_t[int(sim.player.team)] = 99.0
	# 调试：--status-fx 一次挂齐护盾/猎杀标记/慢半拍，核对持续状态随身表现（4.73）。
	if "--status-fx" in OS.get_cmdline_user_args():
		sim.player.shield = sim.player.max_hp * 0.12
		sim.player.shield_t = 9.0
		sim.player.delay_t = 9.0
		for h in sim.heroes:
			if h.team != sim.player.team:
				h.pos = sim.player.pos + Vector2(120, 30)
				h.prev_pos = h.pos
				h.mark_t = 9.0
				break
	if "--ult" in OS.get_cmdline_user_args():
		sim.player.level = 2
		sim.player.xp = sim.xp_to_level2
		sim.try_cast(sim.player, 2)
	# 调试：--skill=1 直接释放指定小技能，配合 --hero= 逐条看施法动作。
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--skill="):
			sim.player.level = 2
			sim.player.xp = sim.xp_to_level2
			sim.try_cast(sim.player, clampi(int(str(a).substr(8)), 0, 2))
	# 调试：--dead 直接击杀玩家并拉到 9 秒复活，用于核对复活倒计时面板。
	if "--dead" in OS.get_cmdline_user_args() and sim.player != null:
		var dead_foe = null
		for u in sim.heroes:
			if u.team != sim.player.team:
				dead_foe = u
				break
		sim.kill(sim.player, dead_foe)
		sim.player.respawn_t = 9.0
	# 调试：`--lv=3` 直接升到指定等级，经验条停在该级中段，用于核对 HUD 与成长。
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--lv="):
			var want_lv := clampi(int(str(a).substr(5)), 1, sim.level_cap)
			if want_lv >= 2:
				var target_xp: float = float(sim.xp_levels[sim.xp_levels.size() - 1])
				if want_lv < sim.level_cap:
					var lo: float = float(sim.xp_levels[want_lv - 2])
					var hi: float = float(sim.xp_levels[want_lv - 1])
					target_xp = (lo + hi) * 0.5
				sim.add_xp(sim.player, maxf(0.1, target_xp - sim.player.xp))
	# 调试：--fx=<style> 直接播放指定特效（不带值则用玩家大招），用于逐个核对演出。
	var fx_style := ""
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--fx="):
			fx_style = str(a).substr(5)
	if "--fx" in OS.get_cmdline_user_args() or fx_style != "":
		if fx_style == "":
			var s: Dictionary = sim.player.skills[2]
			fx_style = str(s.get("fx", ""))
		view._spawn_style(fx_style, Vector3(sim.player.pos.x, 0.0, sim.player.pos.y),
			sim.player.accent, 180.0)
	if "--top" in OS.get_cmdline_user_args():
		camera_follow = false
		cam.frozen = true
		cam.fov = 58.0
		var cx: float = sim.map_w * 0.5
		var cz: float = sim.map_h * 0.5
		if sim.five_v_five:
			# 5v5 用正俯视核对对角三路与河道；3v3 保持原来的斜俯视。
			cam.position = Vector3(cx, maxf(3000.0, sim.map_h * 1.35), cz + 1.0)
			cam.look_at(Vector3(cx, 0, cz), Vector3(0, 0, -1))
		else:
			cam.position = Vector3(1500, 1450, 2500)
			cam.look_at(Vector3(1500, 0, 820), Vector3.UP)
	# 调试：拆掉双方外塔，检查废墟模型。
	if "--ruins" in OS.get_cmdline_user_args():
		sim.deal_damage(sim.towers_blue[0], 99999.0, sim.player)
		sim.deal_damage(sim.towers_red[0], 99999.0, sim.player)
		if "--top" not in OS.get_cmdline_user_args():
			camera_follow = false
			cam.set_target(Vector3(1180, 0, 800))
			cam.snap()

	hud = HudScript.new()
	hud.process_priority = 10
	add_child(hud)
	hud.attach(sim, cam)
	hud.paused = false
	if "--no-hud" in OS.get_cmdline_user_args():
		hud.visible = false

	input_hub = InputHubScript.new()
	input_hub.process_priority = -10
	add_child(input_hub)
	input_hub.attach(sim, hud)
	input_hub.pause_toggle.connect(_toggle_pause)
	input_hub.restart_requested.connect(_restart)
	input_hub.home_requested.connect(_show_home)
	input_hub.room_requested.connect(_back_to_room)
	input_hub.sound_toggle.connect(_toggle_sound)
	hud.sound_on = sfx.enabled if sfx != null else true

	sim.fx.connect(_on_fx)
	sim.sfx.connect(_on_sfx)
	sim.hitstop.connect(_on_hitstop)
	sim.match_ended.connect(_on_match_ended)
	sim.banner.connect(_on_banner)

	# 5.0 联机装配：输入走 NetMatch 代理，帧驱动交给 _process 的联机分支。
	if net_mode != 0 and net_session != null:
		if net_lobby != null:
			net_lobby.queue_free()
			net_lobby = null
		net_match = NetMatchScript.new()
		net_match.status_changed.connect(_on_net_status)
		net_match.fatal.connect(_on_net_fatal)
		net_match.peer_left.connect(func(): _on_net_status("队友已离开，AI 接管", Color("FFB15A")))
		net_match.pause_changed.connect(_on_net_pause)
		input_hub.net_input = net_match.net_input
		if net_mode == 1:
			net_match.attach_host(net_session, sim)
			if _pending_start_payload.size() > 0:
				net_match.last_start_payload = _pending_start_payload
			_pending_start_payload = PackedByteArray()
		else:
			net_match.attach_client(net_session, sim)
		net_overlay = NetOverlayScript.new()
		hud.add_child(net_overlay)
		net_acc = 0.0
		net_active = true
		# 调试：--net-auto-pause 房主进局 3 秒后暂停、6 秒后恢复（核对暂停同步与「卡住退出」回归）。
		if net_mode == 1 and "--net-auto-pause" in OS.get_cmdline_user_args():
			get_tree().create_timer(3.0).timeout.connect(func():
				if net_match != null:
					net_match.request_pause())
			get_tree().create_timer(6.0).timeout.connect(func():
				if net_match != null:
					net_match.request_pause())

	# 调试：直接触发峡谷巨兽（5v5 为 4:00，3v3 为 3:00），检查模型与推进。
	if "--boss" in OS.get_cmdline_user_args():
		sim.clock = sim.boss_time - 0.1
		sim.step(0.2)
		for i in range(60):
			sim.step(1.0 / 60.0)
	# 调试：直接生成一只叶灵在身边，检查模型与回血光环。
	if "--support" in OS.get_cmdline_user_args():
		sim.spawn_support_entity(sim.BLUE, 1, sim.player.pos + Vector2(85, 0))
	# 调试：直接苏醒 5v5 河道灵兽（--river），玩家拉到旁边看模型/范围技能与小地图标记。
	if "--river" in OS.get_cmdline_user_args():
		sim.clock = float(sim.river_boss_cfg.get("spawn_at", 90.0)) - 0.1
		sim.step(0.2)
		if not sim.river_bosses.is_empty():
			var rb0 = sim.river_bosses[0]
			# --river=flame / --river=tide 指定就近观察哪一只（默认玄龟）。
			for a in OS.get_cmdline_user_args():
				if str(a).begins_with("--river="):
					var want := str(a).substr(8)
					for rb in sim.river_bosses:
						if str(rb.jungle_kind) == want:
							rb0 = rb
			rb0.cds[0] = minf(float(rb0.cds[0]), 0.4)
			sim.player.pos = rb0.pos + Vector2(150, 0)
			sim.player.prev_pos = sim.player.pos
			if "--top" not in OS.get_cmdline_user_args():
				camera_follow = false
				cam.set_target(Vector3(rb0.pos.x, 0, rb0.pos.y))
				cam.snap()
	# 调试：击杀玄龟看全队护盾与播报（--river-kill，隐含 --river）。
	if "--river-kill" in OS.get_cmdline_user_args():
		if "--river" not in OS.get_cmdline_user_args():
			sim.clock = float(sim.river_boss_cfg.get("spawn_at", 90.0)) - 0.1
			sim.step(0.2)
		if not sim.river_bosses.is_empty():
			var rb1 = sim.river_bosses[0]
			rb1.invuln_t = 0.0
			sim.deal_damage(rb1, 99999.0, sim.player)
			camera_follow = false
			cam.set_target(Vector3(sim.player.pos.x, 0, sim.player.pos.y))
			cam.snap()
	# 调试：直接看巨兽第二形态（翅膀 + 陨石/旋风），不用等它先被打倒一次。
	if "--boss-fly" in OS.get_cmdline_user_args():
		sim.clock = sim.boss_time - 0.1
		sim.step(0.2)
		if sim.boss != null:
			sim.boss.boss_phase = 2
			sim.boss.boss_flying = true
			sim.boss.cds = [0.5, 2.0, 6.0]
		if sim.boss != null:
			camera_follow = false
			cam.set_target(Vector3(sim.boss.pos.x + 120.0, 0, sim.boss.pos.y))
			cam.snap()

	# 开发用：直接查看暂停/结算界面。
	if "--pause" in OS.get_cmdline_user_args():
		_toggle_pause()
	var rargs := OS.get_cmdline_user_args()
	if "--result" in rargs or "--result-red" in rargs or "--result-draw" in rargs:
		if "--result-demo" in rargs:
			# 结算排版压测：填入 4–5 位输出与不同等级，验证十行数字不会被批上限截断。
			for i in range(sim.heroes.size()):
				var u = sim.heroes[i]
				u.kills = 3 + i % 5
				u.deaths = 1 + i % 4
				u.level = 2 + i % 4
				u.damage_dealt = 12345.0 + float(i) * 789.0
		# --result 蓝方胜；--result-red 红方胜；--result-draw 平局（核对三种结算标题）。
		if "--result-score" in rargs:
			# 端到端：直接把时钟推到上限触发真实的综合评分判定（含评分构成行）。
			sim.clock = sim.match_cap - 0.01
			sim.step(0.02)
		elif "--result-draw" in rargs:
			sim.end_match(-1, "时间到 · 综合评分持平（50:50）")
		else:
			sim.end_match(sim.RED if "--result-red" in rargs else sim.BLUE, "调试结算")
	# 调试：--multikill-demo 播放一次"三连击破"大字，核对 HUD 样式与音效。
	if "--multikill-demo" in OS.get_cmdline_user_args():
		get_tree().create_timer(0.8).timeout.connect(func():
			if sim != null and sim.player != null:
				sim.multikill.emit(sim.player.uid, 3)
				sim.sfx.emit("multikill_3", sim.player.pos))
	# 开发用：直接摧毁红方水晶，检查结束动画与结算页。
	var vargs := OS.get_cmdline_user_args()
	if "--victory" in vargs or "--victory-minion" in vargs:
		for t in sim.towers_red:
			t.hp = 0.0
		var killer = sim.player
		if "--victory-minion" in vargs:
			sim.spawn_wave(sim.BLUE)
			if not sim.minions.is_empty():
				killer = sim.minions[0]
		sim.deal_damage(sim.base_red, 99999.0, killer)
		sim.step(0.016)
		hud.queue_redraw()

	if OS.is_debug_build():
		print("[MATCH] hero=%s current=%s difficulty=%d seed=%d mode=%s" % [hero_id, current_hero,
			difficulty, seed_value, "5v5" if mode_5v5 else "3v3"])


func _p95_ms(samples: Array) -> float:
	if samples.is_empty():
		return 0.0
	var sorted: Array = samples.duplicate()
	sorted.sort()
	return float(sorted[clampi(int(ceil(float(sorted.size()) * 0.95)) - 1, 0, sorted.size() - 1)])


func _process(delta: float) -> void:
	if sim == null:
		# 5.0 大厅阶段：驱动房间发现与 fatal 计时（无战斗模拟）。
		if net_lobby != null:
			var now_l := Time.get_ticks_msec()
			# 大厅阶段必须驱动 ENet 事件（连接/握手/消息），否则永远收不到 HELLO/START。
			if net_session != null:
				net_session.poll()
			net_acc += delta
			if net_acc >= 0.1:
				net_acc = 0.0
				if lan != null:
					lan.poll(now_l)
					net_lobby.set_rooms(lan.live_rooms())
			if net_fatal_until_ms > 0 and now_l >= net_fatal_until_ms:
				net_fatal_until_ms = 0
				_show_home()
			if net_join_deadline_ms > 0 and now_l >= net_join_deadline_ms:
				net_join_deadline_ms = 0
				if net_session != null:
					net_session.close()
					net_session = null
				if net_lobby != null:
					net_lobby.show_join_view()
					net_lobby.set_error("连接超时：确认房主已开房间、两端在同一 WiFi/热点，IP 优先用 192.168 开头的地址")
		return

	fps_frames += 1
	var now_ms := Time.get_ticks_msec()
	if not paused and not sim.over:
		frame_ms_samples.append(delta * 1000.0)
		if frame_ms_samples.size() > 240:
			frame_ms_samples.pop_front()
	if net_fatal_until_ms > 0 and net_match != null and Time.get_ticks_msec() >= net_fatal_until_ms:
		net_fatal_until_ms = 0
		_show_home()
		return
	if sim.over and Engine.max_fps != 30:
		Engine.max_fps = 30
	if now_ms - fps_start_ms >= 5000:
		var sim_ms := sim_us_total / 1000.0 / maxf(1.0, float(sim_frames))
		var fps_5s := float(fps_frames) * 1000.0 / float(maxi(1, now_ms - fps_start_ms))
		if OS.is_debug_build():
			print("[FPS] %.1f sim_ms=%.2f" % [fps_5s, sim_ms])
		last_p95_ms = _p95_ms(frame_ms_samples)
		if perf_on:
			perf_draws = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
			var prims := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
			var fx_live: int = 0 if view == null else int(view.fx_items.size())
			print("[PERF] fps=%.1f p95=%.1fms draws=%d prims=%d fx=%d scale=%.2f" % [
				fps_5s, last_p95_ms, perf_draws, prims, fx_live,
				get_viewport().scaling_3d_scale])
		fps_start_ms = now_ms
		fps_frames = 0
		sim_us_total = 0
		sim_frames = 0
	if perf_on and hud != null and now_ms - perf_push_ms >= 250:
		perf_push_ms = now_ms
		var fx_now: int = 0 if view == null else int(view.fx_items.size())
		perf_text = "FPS %d · p95 %.1fms · DC %d · FX %d · 3D %.2f" % [
			int(round(Engine.get_frames_per_second())), last_p95_ms,
			int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
			fx_now, get_viewport().scaling_3d_scale]
		hud.perf_text = perf_text

	# 5.4：联机暂停期间也必须继续收发（心跳/控制/帧）。否则房主恢复暂停后客户端收不到
	# MSG_PAUSE 会永远停在暂停；客户端收不到心跳还会误判「房主已离开」而退出（真机现象）。
	if net_match != null:
		net_match.poll_session()
	if not paused:
		if walk_debug.length_squared() > 0.01 and sim.player != null and net_match == null:
			sim.player_move = walk_debug
		if auto_run and walk_debug.length_squared() < 0.01 and sim.player != null and net_match == null:
			sim.player_move = Vector2(1, 0)
			if dash_auto and sim.player.cds[0] <= 0.0:
				sim.set_skill(0)
		var t0 := Time.get_ticks_usec()
		if net_match != null:
			# 5.0 联机：房主按固定步进生成权威帧；客户端按收到帧推进。
			if net_match.role == net_match.Role.HOST:
				sim_acc += delta
				var hs := 0
				while sim_acc >= SIM_DT and hs < 6:
					sim_acc -= SIM_DT
					hs += 1
					net_match.host_step()
				sim.interp_alpha = clampf(sim_acc / SIM_DT, 0.0, 1.0)
				sim_frames += hs
			else:
				net_match.client_frame()
				net_acc += delta
				var ci := 0
				while net_acc >= SIM_DT and ci < 6:
					net_acc -= SIM_DT
					ci += 1
					net_match.client_input_tick()
				sim.interp_alpha = 1.0
				sim_frames += 1
			sim_us_total += Time.get_ticks_usec() - t0
		else:
			sim_acc += delta
			var steps := 0
			while sim_acc >= SIM_DT and steps < 6:
				sim.step(SIM_DT)
				sim_acc -= SIM_DT
				steps += 1
			sim.interp_alpha = clampf(sim_acc / SIM_DT, 0.0, 1.0)
			sim_us_total += Time.get_ticks_usec() - t0
			sim_frames += steps
		var cam_viewer = sim.viewer_hero()
		if cam_viewer != null and camera_follow:
			# 4.61 死亡观战：本机视角英雄倒下后镜头切到最近的存活队友，机位参数一致。
			var cam_unit = cam_viewer
			if cam_viewer.is_alive():
				was_alive = true
				spectate_uid = -1
				if hud != null:
					hud.spectate_name = ""
			else:
				if was_alive:
					# 4.68/4.70：刚倒下——镜头在死亡点停留 2 秒，与坐地冒星星的表现时长对齐。
					was_alive = false
					death_hold_until_ms = Time.get_ticks_msec() + 2000
				if Time.get_ticks_msec() < death_hold_until_ms:
					if hud != null:
						hud.spectate_name = ""
				else:
					var st = _spectate_target()
					if st != null:
						cam_unit = st
						if hud != null:
							hud.spectate_name = str(st.display_name)
					elif hud != null:
						hud.spectate_name = ""
			var rp: Vector2 = sim.render_pos(cam_unit)
			cam.set_target(Vector3(rp.x, 0, rp.y))

	if hitstop_until_ms > 0 and Time.get_ticks_msec() >= hitstop_until_ms:
		hitstop_until_ms = 0
		if not paused:
			Engine.time_scale = 1.0

	if cinematic:
		var now := Time.get_ticks_msec()
		if now >= cinematic_flash_until_ms and Engine.time_scale < 1.0:
			Engine.time_scale = 1.0
		if now >= cinematic_until_ms:
			cinematic = false
			if hud != null:
				hud.finish_cinematic()


func _spectate_target():
	# 4.61 死亡观战目标：优先保持当前观战对象，死了/失效就换离玩家倒下点最近的存活队友；
	# 全队倒下时返回 null（镜头停在原处）。只选同队英雄，不与敌方观战混淆。
	var vh = sim.viewer_hero() if sim != null else null
	if vh == null:
		return null
	var alive: Array = []
	for h in sim.heroes:
		if h != vh and h.team == vh.team and h.is_alive():
			alive.append(h)
	if alive.is_empty():
		return null
	for h in alive:
		if h.uid == spectate_uid:
			return h
	var from: Vector2 = vh.pos
	var best = alive[0]
	for h in alive:
		if h.pos.distance_to(from) < best.pos.distance_to(from):
			best = h
	spectate_uid = best.uid
	return best


func _on_hitstop(seconds: float) -> void:
	# 重入保护：两段顿帧重叠会把 time_scale 卡在 0.18。
	if hitstop_until_ms > Time.get_ticks_msec():
		return
	Engine.time_scale = 0.35
	hitstop_until_ms = Time.get_ticks_msec() + int(seconds * 1000.0)


func _toggle_pause() -> void:
	if sim == null or sim.over:
		return
	if net_match != null:
		# 联机暂停走协议（房主裁决，双端在 tick 边界同步）。
		net_match.request_pause()
		return
	paused = not paused
	hud.paused = paused
	Engine.max_fps = 30 if paused else 60
	# 不用 time_scale=0，否则 HUD 的 delta 变 0，暂停面板文字不会刷新。
	Engine.time_scale = 1.0
	if paused:
		input_hub._zero_move()
	hud.queue_redraw()


func _restart() -> void:
	if net_match != null:
		_show_home()
		return
	_start_match(current_hero, current_difficulty, current_seed + 1, current_mode_5v5)


func _back_to_room() -> void:
	# 5.3：联机结算后回房间——房主重新开房等队友，队友按原 IP 重连。
	var was_host: bool = net_role == 1
	var ip := net_last_host_ip
	_open_net_lobby()
	cinematic = false
	Engine.time_scale = 1.0
	hitstop_until_ms = 0
	sim_acc = 0.0
	if was_host:
		_net_create_room()
	elif ip != "":
		_net_join_room(ip)


func _on_match_ended(winner: int) -> void:
	if hud == null or sim == null:
		return
	var loser_base = sim.base_red if winner == sim.BLUE else sim.base_blue
	# 不论最后一击来自玩家、AI 英雄还是小兵，只要水晶被摧毁就播结束动画。
	if loser_base != null and sim.end_reason == "水晶被摧毁":
		var now := Time.get_ticks_msec()
		cinematic = true
		cinematic_until_ms = now + 2600
		cinematic_flash_until_ms = now + 900
		hud.start_cinematic()
		camera_follow = false
		if cam != null:
			cam.set_target(Vector3(loser_base.pos.x, 0, loser_base.pos.y))
			cam.set_zoom(0.72)
			cam.add_shake(10.0)
			cam.add_punch(1.4)
		if view != null:
			var col := Color(0.42, 0.72, 0.95) if winner == sim.BLUE else Color(0.92, 0.44, 0.38)
			view.play_victory(loser_base, col)
		Engine.time_scale = 0.35
	else:
		hud.finish_cinematic()


func _on_banner(text: String, _duration: float) -> void:
	if cam != null and text.begins_with("终极对决"):
		cam.set_zoom(0.82)


func _on_fx(kind: String, _pos: Vector3, _color: Color, radius: float) -> void:
	if cam == null:
		return
	if kind == "punch":
		cam.add_punch(3.4)
		cam.add_shake(5.5)
	elif kind == "ring" and radius >= 170.0:
		cam.add_shake(3.0)


func _on_sfx(key: String, pos: Vector2) -> void:
	var listener := Vector2.ZERO
	var vh2 = sim.viewer_hero() if sim != null else null
	if vh2 != null:
		listener = sim.render_pos(vh2)
	if sfx != null:
		sfx.play(key, 0.0, pos, listener)
	if key == "boom" and cam != null:
		cam.add_shake(9.0)


func _toggle_sound() -> void:
	if sfx == null:
		return
	sfx.set_enabled(not sfx.enabled)
	if view != null:
		view.set_audio_enabled(sfx.enabled)
	if hud != null:
		hud.sound_on = sfx.enabled
		hud.queue_redraw()
	sfx.play("click")


func _on_go_back_requested() -> void:
	# 通知和 Window 信号可能同时到达，250ms 内只处理一次。
	var now := Time.get_ticks_msec()
	if now - last_back_ms < 250:
		return
	last_back_ms = now
	if not match_active or sim == null:
		get_tree().quit()
		return
	if sim.over:
		_show_home()
		return
	_toggle_pause()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_on_go_back_requested()
	elif what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		# 自动跑图/录制时窗口通常不在前台，失焦不自动暂停，否则会录到暂停面板。
		if auto_run:
			return
		# 5.4：联机对局不自动暂停——暂停必须双方同步（房主裁决），自动暂停会把队友一起拖进
		# 暂停，真机上表现为「队友进局就卡住然后退出」。手动暂停键仍可用。
		if net_match != null:
			return
		if match_active and sim != null and not sim.over and not paused:
			_toggle_pause()

