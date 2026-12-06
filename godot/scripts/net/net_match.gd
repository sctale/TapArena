class_name NetMatch
extends RefCounted
# 5.0 局域网合作：输入权威锁步。
# 房主 = 唯一帧生成者与时钟；客户端 = 纯镜像（收到帧才推进模拟）。
# 协议要点：移动走不可靠快照、技能走可靠边沿、帧流带 4 tick 冗余 + NAK 补发、
# 整局帧缓存支持断线重连（断点回放快进）、每 30 tick 状态摘要防分叉。

signal status_changed(text)
signal fatal(text)
signal peer_joined(name_text)
signal peer_left
signal pause_changed(paused)

const NP = preload("res://scripts/net/net_protocol.gd")
const NS = preload("res://scripts/net/net_session.gd")
const SIM_DT := 1.0 / 60.0
const DELAY := 2          # 输入延迟（tick）；真机可调 2/3/4
const REDUNDANT := 4      # 每包携带最近 4 帧
const RESUME_AHEAD := 30  # 重连恢复控制前留的缓冲 tick
# 5.2：客户端拿到首个权威帧之前的宽限。房主发完 START 要同步加载整场战斗
# （体素模型 + HUD），Android 上常超过 6 秒；这期间房主不 poll 不发帧，
# 客户端若按 6 秒判定「房主已离开」就会自己退回首页（真机实测现象）。
const FIRST_FRAME_GRACE_MS := 25000
const GRACE_NOTICE_MS := 2500

enum Role { HOST, CLIENT }


class NetInput extends RefCounted:
	var move := Vector2.ZERO
	var pressed: Array = [false, false, false]

	func press(i: int) -> void:
		if i >= 0 and i < 3:
			pressed[i] = true


var role: int = Role.HOST
var session = null
var sim = null
var net_input: NetInput = NetInput.new()
var running := false

# 房主状态
var host_tick := 0
var slots: Dictionary = {}        # tick -> {p1m,p2m,p1s,p2s}
var local_hist_p1: Dictionary = {} # tick -> Vector2（房主自身输入历史）
var local_hist_p1s: Dictionary = {} # tick -> int（技能位）
var remote_move := Vector2.ZERO
var remote_move_tick := 0
var remote_skill_queue: Array = []
var remote_skill_seen: Dictionary = {}  # seq -> true 去重
var host_frame_cache: Dictionary = {}   # tick -> PackedByteArray
var p2_controlled := true               # 远端玩家当前是否被客户端操控（false=AI）
var pending_resume := {}                # 重连恢复排程

# 客户端状态
var next_frame := 1
var recv_cache: Dictionary = {}   # tick -> Dictionary(frame)
var client_last_sent_move := Vector2.ZERO
var client_skill_seq := 0
var client_digest_hist: Dictionary = {}  # tick -> digest
var client_expected_digest := {}          # tick -> digest（来自房主）
# 5.2：attach 之后是否收到过对端任何包。开局双方都要同步加载整场战斗，
# 加载期间对端不 poll 不发包，这里为 false 时用 FIRST_FRAME_GRACE_MS 宽限。
var peer_rx_seen := false
var grace_notified := false
var catchup_until := 0            # 重连快进目标 tick（0=无）
var catchup_resume_at := 0

var paused := false
var last_heartbeat_ms := 0
var peer_last_rx_ms := 0
var peer = null                   # host: 客户端 peer；client: 服务器 peer
var session_id := 0
var my_app_hash := 0
var status_text := ""
# 房主保存最近一局 START 载荷：断线重连时补发给客户端进入战斗。
var last_start_payload := PackedByteArray()


func _app_hash() -> int:
	var heroes_text := FileAccess.get_file_as_string("res://data/heroes.json")
	var rules_text := FileAccess.get_file_as_string("res://data/rules.json")
	return NP.app_hash(heroes_text, rules_text)


func start_host(battle_sim, port: int) -> bool:
	session = NS.new()
	if not session.host(port):
		session = null
		return false
	attach_host(session, battle_sim)
	return true


func attach_host(sess, battle_sim) -> void:
	# 大厅阶段已建好会话：直接绑定对局（客户端已握手、英雄已确认）。
	role = Role.HOST
	session = sess
	sim = battle_sim
	session_id = randi()
	my_app_hash = _app_hash()
	if session.clients.size() > 0:
		peer = session.clients[0]
	peer_last_rx_ms = Time.get_ticks_msec()
	session.message.connect(_on_host_message)
	session.peer_disconnected.connect(_on_host_peer_disconnected)
	host_tick = 0
	p2_controlled = true
	peer_rx_seen = false
	grace_notified = false
	if sim.player2 != null:
		sim.resume_p2()
	running = true
	status_changed.emit("双人合作开始！")


func start_client(battle_sim, ip: String, port: int) -> bool:
	session = NS.new()
	if not session.join(ip, port):
		session = null
		return false
	attach_client(session, battle_sim)
	return true


func attach_client(sess, battle_sim) -> void:
	role = Role.CLIENT
	session = sess
	sim = battle_sim
	my_app_hash = _app_hash()
	peer = session.server_peer
	peer_last_rx_ms = Time.get_ticks_msec()
	session.message.connect(_on_client_message)
	session.peer_disconnected.connect(_on_client_peer_disconnected)
	next_frame = 1
	peer_rx_seen = false
	grace_notified = false
	running = true
	status_changed.emit("已进入对局")


# ---------------- 房主 ----------------

func _on_host_peer_connected(peer_obj) -> void:
	if p2_controlled or peer != null:
		# v1 只允许一名队友
		session.send_to(peer_obj, NP.pack_msg(NP.MSG_BYE), true)
		peer_obj.peer_disconnect()
		return
	peer = peer_obj
	peer_rx_seen = true
	peer_last_rx_ms = Time.get_ticks_msec()
	status_changed.emit("队友已连接，等待确认…")


func _on_host_peer_disconnected(peer_obj) -> void:
	if peer_obj != peer:
		return
	peer = null
	p2_controlled = false
	pending_resume = {}
	if sim.player2 != null:
		sim.takeover_p2()
	status_changed.emit("队友已离开，AI 接管")
	peer_left.emit()


func _on_host_message(peer_obj, channel: int, data: PackedByteArray) -> void:
	peer_last_rx_ms = Time.get_ticks_msec()
	peer_rx_seen = true
	var t: int = NP.msg_type(data)
	var pl: PackedByteArray = NP.msg_payload(data)
	match t:
		NP.MSG_HELLO:
			if pl.size() < 29:
				return
			var ver: int = pl.decode_u8(0)
			var sid: int = pl.decode_u32(1)
			var last_tick: int = pl.decode_u32(5)
			var ahash: int = pl.decode_u32(25)
			if ver != NP.VER:
				session.send_to(peer_obj, NP.pack_msg(NP.MSG_WELCOME, _welcome_payload(2, 0)), true)
				peer_obj.peer_disconnect()
				peer = null
				return
			if ahash != my_app_hash:
				session.send_to(peer_obj, NP.pack_msg(NP.MSG_WELCOME, _welcome_payload(3, 0)), true)
				peer_obj.peer_disconnect()
				peer = null
				status_changed.emit("双方游戏数据不一致，无法联机（装同一个版本）")
				return
			if host_tick > 0:
				# 断线重连 / 中途重进：从断点（或 1）做权威帧回放，客户端无渲染快进。
				var from_tick: int = maxi(1, last_tick + 1)
				var resume_at: int = host_tick + RESUME_AHEAD
				session.send_to(peer_obj, NP.pack_msg(NP.MSG_WELCOME, _welcome_payload(0, host_tick, resume_at)), true)
				# 补发 START：让客户端重建同一局并进入战斗。
				if last_start_payload.size() > 0:
					session.send_to(peer_obj, NP.pack_msg(NP.MSG_START, last_start_payload), true)
				var begin := PackedByteArray()
				begin.resize(12)
				begin.encode_u32(0, from_tick)
				begin.encode_u32(4, host_tick)
				begin.encode_u32(8, resume_at)
				session.send_to(peer_obj, NP.pack_msg(NP.MSG_RESUME_BEGIN, begin), true)
				_send_resume_frames(peer_obj, from_tick, host_tick)
				pending_resume = {"resume_at": resume_at}
				status_changed.emit("队友正在重连…")
			else:
				session.send_to(peer_obj, NP.pack_msg(NP.MSG_WELCOME, _welcome_payload(0, host_tick, 0)), true)
				p2_controlled = true
				if sim.player2 != null:
					sim.resume_p2()
				status_changed.emit("队友已连接")
				peer_joined.emit()
		NP.MSG_MOVE:
			if pl.size() >= 8 and p2_controlled:
				var seq: int = pl.decode_u32(0)
				if seq >= remote_move_tick:
					remote_move_tick = seq
					remote_move = NP.q_to_move(pl.decode_s16(4), pl.decode_s16(6))
		NP.MSG_SKILL:
			if pl.size() >= 5 and p2_controlled:
				var seq2: int = pl.decode_u32(0)
				if not remote_skill_seen.has(seq2):
					remote_skill_seen[seq2] = true
					remote_skill_queue.append(pl.decode_u8(4))
				var ack := PackedByteArray()
				ack.resize(4)
				ack.encode_u32(0, seq2)
				session.send_to(peer_obj, NP.pack_msg(NP.MSG_SKILL_ACK, ack), true)
		NP.MSG_FRAME_NACK:
			if pl.size() >= 4:
				_resend_frames(peer_obj, pl.decode_u32(0))
		NP.MSG_HEARTBEAT:
			pass
		NP.MSG_PAUSE_REQ:
			if not paused:
				_apply_pause(true)


func _welcome_payload(ok: int, host_tick_now: int, resume_at := 0) -> PackedByteArray:
	var b := PackedByteArray()
	# 14B：offset 10 的 u32 需要 4 字节（原来 13B 会越界写入失败）。
	b.resize(14)
	b.encode_u8(0, ok)
	b.encode_u8(1, 0)
	b.encode_u32(2, session_id)
	b.encode_u32(6, host_tick_now)
	b.encode_u32(10, resume_at)
	return b


func _resend_frames(peer_obj, from_tick: int) -> void:
	# 5.2：补发必须走协议包装。原来直接发裸帧，客户端 msg_type 取到的是 tick 低字节
	# （日志里出现 type=68、69…），被当成未知消息丢弃，缺帧永远补不回来。
	# 单次最多补 512 帧，避免一次 NACK 塞爆可靠通道。
	var chunk := PackedByteArray()
	var count := 0
	var tick := maxi(1, from_tick)
	var sent := 0
	while tick <= host_tick and sent < 512:
		if host_frame_cache.has(tick):
			chunk.append_array(host_frame_cache[tick])
			count += 1
			sent += 1
			if count >= 64:
				_send_frame_chunk(peer_obj, chunk, count)
				chunk = PackedByteArray()
				count = 0
		tick += 1
	if count > 0:
		_send_frame_chunk(peer_obj, chunk, count)


func _send_frame_chunk(peer_obj, chunk: PackedByteArray, count: int) -> void:
	var msg := PackedByteArray()
	msg.resize(2)
	msg.encode_u16(0, count)
	msg.append_array(chunk)
	session.send_to(peer_obj, NP.pack_msg(NP.MSG_RESUME_DATA, msg), true)


func _send_resume_frames(peer_obj, from_tick: int, to_tick: int) -> void:
	var chunk := PackedByteArray()
	var count := 0
	for t in range(from_tick, to_tick + 1):
		if not host_frame_cache.has(t):
			continue
		chunk.append_array(host_frame_cache[t])
		count += 1
		if count >= 64:
			_send_frame_chunk(peer_obj, chunk, count)
			chunk = PackedByteArray()
			count = 0
	if count > 0:
		_send_frame_chunk(peer_obj, chunk, count)


func _host_step(delta: float) -> void:
	# 每 1/60 秒推进一个权威 tick：采样输入 → 封帧 → 广播 → 应用并模拟。
	host_tick += 1
	var t: int = host_tick
	# 采样本 tick 的本地输入（进入延迟槽）
	var slot_tick: int = t + DELAY
	if not slots.has(slot_tick):
		slots[slot_tick] = {"p1m": Vector2.ZERO, "p2m": Vector2.ZERO, "p1s": 0, "p2s": 0}
	var slot: Dictionary = slots[slot_tick]
	slot["p1m"] = net_input.move
	var p1s := 0
	for i in range(3):
		if net_input.pressed[i]:
			net_input.pressed[i] = false
			p1s |= (1 << i)
	if p1s != 0:
		local_hist_p1s[t] = p1s
	slot["p1s"] = int(slot["p1s"]) | p1s
	if p2_controlled:
		slot["p2m"] = remote_move
		if not remote_skill_queue.is_empty():
			var p2s := 0
			for sk in remote_skill_queue:
				p2s |= (1 << int(sk))
			remote_skill_queue.clear()
			slot["p2s"] = int(slot["p2s"]) | p2s
	# 组装当前 tick 帧（使用到期槽；超时槽兜底用最近值）
	var use: Dictionary = slots.get(t, {"p1m": Vector2.ZERO, "p2m": Vector2.ZERO, "p1s": 0, "p2s": 0})
	var p1_move: Vector2 = use["p1m"]
	var p2_move: Vector2 = use["p2m"]
	var p1_skills: int = int(use["p1s"])
	var p2_skills: int = int(use["p2s"])
	slots.erase(t)
	var flags := 0
	if not p2_controlled:
		flags |= NP.FLAG_P2_AI
	if paused:
		flags |= NP.FLAG_PAUSE
	# 5.2：两端必须吃同一个量化后的输入。房主原来用原始浮点、客户端用帧里解码出的
	# 1/10000 量化值，微小误差会让两端模拟分叉（摘要比对此前因键错位从未生效，
	# 所以一直没暴露）。先量化再模拟与封帧，两端就完全一致了。
	var q1 := NP.move_to_q(p1_move)
	var q2 := NP.move_to_q(p2_move)
	p1_move = NP.q_to_move(q1.x, q1.y)
	p2_move = NP.q_to_move(q2.x, q2.y)
	var frame_bytes: PackedByteArray = NP.encode_frame(t, flags, p1_move, p2_move, p1_skills, p2_skills)
	host_frame_cache[t] = frame_bytes
	while host_frame_cache.size() > NP.FRAME_CACHE_MAX:
		var oldest := 0x7FFFFFFF
		for k in host_frame_cache:
			if k < oldest:
				oldest = k
		host_frame_cache.erase(oldest)
	if not paused:
		# 应用权威输入并模拟
		sim.player_move = p1_move
		sim.skill_pressed[0] = (p1_skills & 1) != 0
		sim.skill_pressed[1] = (p1_skills & 2) != 0
		sim.skill_pressed[2] = (p1_skills & 4) != 0
		sim.player2_move = p2_move
		sim.skill2_pressed[0] = (p2_skills & 1) != 0
		sim.skill2_pressed[1] = (p2_skills & 2) != 0
		sim.skill2_pressed[2] = (p2_skills & 4) != 0
		sim.step(SIM_DT)
	# 广播帧（带最近 REDUNDANT 帧冗余，不可靠通道）
	_broadcast_frames(t)
	# 摘要
	if t % NP.DIGEST_EVERY == 0 and peer != null:
		var d := PackedByteArray()
		d.resize(8)
		d.encode_u32(0, t)
		d.encode_u32(4, sim.state_digest())
		session.send_to(peer, NP.pack_msg(NP.MSG_DIGEST, d), true)
	# 重连排程：到达 resume_at 恢复 P2 控制
	if not pending_resume.is_empty() and t >= int(pending_resume.get("resume_at", 0)):
		pending_resume = {}
		if peer != null:
			p2_controlled = true
			remote_move = Vector2.ZERO
			remote_move_tick = 0
			sim.resume_p2()
			status_changed.emit("队友已重连")


func _broadcast_frames(t: int) -> void:
	if peer == null:
		return
	var group := PackedByteArray()
	var count := 0
	for k in range(maxi(1, t - REDUNDANT + 1), t + 1):
		if host_frame_cache.has(k):
			group.append_array(host_frame_cache[k])
			count += 1
	if count == 0:
		return
	var msg := PackedByteArray()
	msg.resize(1)
	msg.encode_u8(0, count)
	msg.append_array(group)
	session.send_to(peer, NP.pack_msg(NP.MSG_FRAME, msg), false)


# ---------------- 客户端 ----------------

func _on_client_peer_connected(peer_obj) -> void:
	peer = peer_obj
	peer_last_rx_ms = Time.get_ticks_msec()
	status_changed.emit("已连接房主，正在握手…")
	# HELLO：协议版本 + 会话 + 已模拟到的 tick + 数据哈希（英雄 id 16B）
	var pl := PackedByteArray()
	pl.resize(29)
	pl.encode_u8(0, NP.VER)
	pl.encode_u32(1, session_id)
	pl.encode_u32(5, next_frame - 1)
	pl.encode_u32(9, 0)
	pl.encode_u32(13, 0)
	pl.encode_u32(17, 0)
	pl.encode_u32(21, 0)
	pl.encode_u32(25, my_app_hash)
	session.send_to(peer_obj, NP.pack_msg(NP.MSG_HELLO, pl), true)


func _on_client_peer_disconnected(peer_obj) -> void:
	if peer_obj == peer:
		peer = null
		running = false
		fatal.emit("房主已离开，本局结束")


func _on_client_message(peer_obj, channel: int, data: PackedByteArray) -> void:
	peer_last_rx_ms = Time.get_ticks_msec()
	peer_rx_seen = true
	var t: int = NP.msg_type(data)
	var pl: PackedByteArray = NP.msg_payload(data)
	match t:
		NP.MSG_WELCOME:
			if pl.size() >= 13:
				var ok: int = pl.decode_u8(0)
				session_id = pl.decode_u32(2)
				if ok == 2:
					fatal.emit("协议版本不一致，请更新到同一版本")
				elif ok == 3:
					fatal.emit("双方游戏数据不一致，请安装同一版本")
				else:
					status_changed.emit("已加入房间")
		NP.MSG_FRAME:
			if pl.size() < 1:
				return
			var count: int = pl.decode_u8(0)
			var off := 1
			while off + NP.FRAME_BYTES <= 1 + count * NP.FRAME_BYTES and off + NP.FRAME_BYTES <= pl.size():
				var f: Dictionary = NP.decode_frame(pl, off)
				off += NP.FRAME_BYTES
				var ft: int = int(f["tick"])
				if ft >= next_frame and not recv_cache.has(ft):
					recv_cache[ft] = f
		NP.MSG_DIGEST:
			if pl.size() >= 8:
				client_expected_digest[pl.decode_u32(0)] = pl.decode_u32(4)
		NP.MSG_PAUSE:
			if pl.size() >= 5:
				# 5.4：房主裁决结果直接应用（原来会被当成「客户端自己请求暂停」）。
				_apply_pause(pl.decode_u8(0) != 0)
		NP.MSG_HEARTBEAT:
			pass
		NP.MSG_BYE:
			fatal.emit("房主已离开，本局结束")
		NP.MSG_RESUME_BEGIN:
			if pl.size() >= 12:
				var from_tick: int = pl.decode_u32(0)
				var to_tick: int = pl.decode_u32(4)
				catchup_resume_at = pl.decode_u32(8)
				recv_cache.clear()
				next_frame = from_tick
				catchup_until = to_tick
				status_changed.emit("正在追赶对局…")
		NP.MSG_RESUME_DATA:
			if pl.size() >= 2:
				var count2: int = pl.decode_u16(0)
				var off2 := 2
				for i in range(count2):
					if off2 + NP.FRAME_BYTES > pl.size():
						break
					var f2: Dictionary = NP.decode_frame(pl, off2)
					off2 += NP.FRAME_BYTES
					var ft2: int = int(f2["tick"])
					if ft2 >= next_frame:
						recv_cache[ft2] = f2


func _client_send_inputs() -> void:
	if peer == null:
		return
	# 移动快照（不可靠，每 tick 发送）
	var mv := net_input.move
	var mb := PackedByteArray()
	mb.resize(8)
	client_skill_seq += 1
	mb.encode_u32(0, client_skill_seq)
	var q := NP.move_to_q(mv)
	mb.encode_s16(4, q.x)
	mb.encode_s16(6, q.y)
	session.send_to(peer, NP.pack_msg(NP.MSG_MOVE, mb), false)
	# 技能边沿（可靠）
	for i in range(3):
		if net_input.pressed[i]:
			net_input.pressed[i] = false
			var sb := PackedByteArray()
			sb.resize(5)
			sb.encode_u32(0, client_skill_seq + 1000000 + i)
			sb.encode_u8(4, i)
			session.send_to(peer, NP.pack_msg(NP.MSG_SKILL, sb), true)


func _client_consume(max_steps: int) -> void:
	var steps := 0
	while steps < max_steps and recv_cache.has(next_frame):
		var f: Dictionary = recv_cache[next_frame]
		recv_cache.erase(next_frame)
		next_frame += 1
		if paused:
			continue
		# P2 AI 标志同步
		var ai: bool = (int(f["flags"]) & NP.FLAG_P2_AI) != 0
		if ai and sim.player2 != null and sim.player2.is_player2:
			sim.takeover_p2()
		elif not ai and catchup_until == 0 and sim.player2 != null and not sim.player2.is_player2:
			sim.resume_p2()
		sim.player_move = f["p1_move"]
		sim.player2_move = f["p2_move"]
		var p1s: int = int(f["p1_skills"])
		var p2s: int = int(f["p2_skills"])
		sim.skill_pressed[0] = (p1s & 1) != 0
		sim.skill_pressed[1] = (p1s & 2) != 0
		sim.skill_pressed[2] = (p1s & 4) != 0
		sim.skill2_pressed[0] = (p2s & 1) != 0
		sim.skill2_pressed[1] = (p2s & 2) != 0
		sim.skill2_pressed[2] = (p2s & 4) != 0
		sim.step(SIM_DT)
		steps += 1
		# 摘要键必须与房主一致：房主在 tick t（t%30==0）发 digest(t)，
		# 这里刚消费完 tick t（next_frame-1 == t），按 t 记录才能真正比对。
		var done_tick: int = next_frame - 1
		if done_tick % NP.DIGEST_EVERY == 0:
			client_digest_hist[done_tick] = sim.state_digest()
			while client_digest_hist.size() > 12:
				var oldest := 0x7FFFFFFF
				for k in client_digest_hist:
					if k < oldest:
						oldest = k
				client_digest_hist.erase(oldest)
	# 摘要核对
	for dt in client_expected_digest.keys():
		if client_digest_hist.has(dt):
			if int(client_digest_hist[dt]) != int(client_expected_digest[dt]):
				var rep := PackedByteArray()
				rep.resize(4)
				rep.encode_u32(0, dt)
				if peer != null:
					session.send_to(peer, NP.pack_msg(NP.MSG_DESYNC, rep), true)
				fatal.emit("同步异常（tick %d），本局结束" % dt)
				running = false
				return
			client_expected_digest.erase(dt)
	# 缺帧 NACK
	if not recv_cache.is_empty() and not paused:
		var max_recv := 0
		for k in recv_cache:
			max_recv = maxi(max_recv, int(k))
		if max_recv > next_frame + 2:
			var nb := PackedByteArray()
			nb.resize(4)
			nb.encode_u32(0, next_frame)
			session.send_to(peer, NP.pack_msg(NP.MSG_FRAME_NACK, nb), true)


# ---------------- 公共 ----------------

func _apply_pause(v: bool) -> void:
	# 5.4：权威暂停状态（房主裁决结果）——两端直接应用，只有房主负责广播。
	# 旧实现把房主下发的 MSG_PAUSE 误当成「客户端自己请求暂停」，客户端永远不进暂停态；
	# 房主暂停后停发帧与心跳，客户端就卡住并在 6 秒后判「房主已离开」退出（真机现象）。
	paused = v
	if role == Role.HOST and peer != null:
		var b := PackedByteArray()
		b.resize(5)
		b.encode_u8(0, 1 if v else 0)
		b.encode_u32(1, host_tick)
		session.send_to(peer, NP.pack_msg(NP.MSG_PAUSE, b), true)
	pause_changed.emit(v)


func request_pause() -> void:
	if role == Role.HOST:
		_apply_pause(not paused)
	elif peer != null:
		# 客户端只能请求，由房主裁决后广播回来。
		session.send_to(peer, NP.pack_msg(NP.MSG_PAUSE_REQ), true)


func poll_session() -> void:
	# 每个渲染帧调用一次：收发消息 + 心跳 + 超时。
	if not running or session == null:
		return
	session.poll()
	var now := Time.get_ticks_msec()
	if now - last_heartbeat_ms >= NP.HEARTBEAT_MS:
		last_heartbeat_ms = now
		if peer != null:
			session.send_to(peer, NP.pack_msg(NP.MSG_HEARTBEAT), false)
	if peer != null:
		var limit: int = NP.TIMEOUT_MS
		if not peer_rx_seen:
			# 开局对端还在同步加载整场战斗：给足宽限，别把队友判成「已离开」。
			limit = FIRST_FRAME_GRACE_MS
			if not grace_notified and now - peer_last_rx_ms > GRACE_NOTICE_MS:
				grace_notified = true
				status_changed.emit("等待队友加载对局…" if role == Role.HOST else "等待房主加载对局…")
		if now - peer_last_rx_ms > limit:
			if role == Role.HOST:
				_on_host_peer_disconnected(peer)
			else:
				_on_client_peer_disconnected(peer)


func host_step() -> void:
	# 房主每 1/60 秒调用一次：推进一个权威 tick。
	if not running or role != Role.HOST:
		return
	_host_step(SIM_DT)


func client_frame() -> void:
	# 客户端每个渲染帧调用一次：消费帧、NACK、摘要核对、断点回放快进。
	if not running or role != Role.CLIENT:
		return
	if catchup_until > 0:
		var guard := 0
		while next_frame <= catchup_until + 1 and guard < 40000:
			guard += 1
			if not recv_cache.has(next_frame):
				break
			var f: Dictionary = recv_cache[next_frame]
			recv_cache.erase(next_frame)
			next_frame += 1
			# 快进期间 P2 一律 AI（与房主一致）
			if sim.player2 != null and sim.player2.is_player2:
				sim.takeover_p2()
			sim.player_move = f["p1_move"]
			sim.player2_move = f["p2_move"]
			var p1s: int = int(f["p1_skills"])
			var p2s: int = int(f["p2_skills"])
			sim.skill_pressed[0] = (p1s & 1) != 0
			sim.skill_pressed[1] = (p1s & 2) != 0
			sim.skill_pressed[2] = (p1s & 4) != 0
			sim.skill2_pressed[0] = (p2s & 1) != 0
			sim.skill2_pressed[1] = (p2s & 2) != 0
			sim.skill2_pressed[2] = (p2s & 4) != 0
			sim.step(SIM_DT)
		if next_frame > catchup_until:
			catchup_until = 0
			if catchup_resume_at > 0:
				status_changed.emit("已追上对局，等待恢复操作…")
			else:
				status_changed.emit("已重新加入对局")
		return
	_client_consume(4)
	if recv_cache.size() > 12:
		_client_consume(12)


func client_input_tick() -> void:
	# 由 main 按 60Hz 调用的客户端输入节拍（与真实时间同步，而不是帧驱动）。
	if role == Role.CLIENT and running:
		_client_send_inputs()


func close() -> void:
	running = false
	if session != null:
		session.close()
		session = null
